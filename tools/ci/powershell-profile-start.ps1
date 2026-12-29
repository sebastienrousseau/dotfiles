#!/usr/bin/env pwsh
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# Start PowerShell with the profile of this checkout, twice, each time with a
# folder on PATH that the other start does not have, and look at what the
# sessions got: no error, a shortcut for a program found by its ending (a .cmd
# on Windows), and with mise a PATH of their own although the second start
# reads what the first one cached. On Windows the same is asked of Windows
# PowerShell 5.1: the profile is written for 7.5 and later, but must not fail
# there. Needs chezmoi and mise on PATH; everything is written to a throw-away
# folder. reliability-gate.yml runs this on a Windows runner.
#
#   pwsh -NoProfile -File tools/ci/powershell-profile-start.ps1 -RepoRoot .
[CmdletBinding()]
param([string]$RepoRoot = (Join-Path $PSScriptRoot '../..'))

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = (Resolve-Path $RepoRoot).Path
$Work = Join-Path ([IO.Path]::GetTempPath()) "dot-profile-$([IO.Path]::GetRandomFileName())"
$Separator = [IO.Path]::PathSeparator
$Failures = [Collections.Generic.List[string]]::new()

function New-Folder {
    param([string]$Name)
    return (New-Item -ItemType Directory -Force -Path (Join-Path $Work $Name)).FullName
}

# Write-Fixture: the profile as chezmoi writes it, a stand-in for just, and the
# script each session runs.
function Write-Fixture {
    $settings = Join-Path $Work 'chezmoi.toml'
    New-Item -ItemType File -Path $settings | Out-Null
    $source = Join-Path $RepoRoot 'defaults/dot_config/powershell/Microsoft.PowerShell_profile.ps1.tmpl'
    $text = & chezmoi --config $settings --source $RepoRoot --destination (New-Folder 'home') `
        --cache (New-Folder 'chezmoi') --persistent-state (Join-Path $Work 'state.db') execute-template --file $source
    if ($LASTEXITCODE -ne 0) { throw 'chezmoi could not render the profile' }
    $text | Set-Content (Join-Path $Work 'profile.ps1')

    $tools = New-Folder 'tools'
    if ($IsWindows) {
        '@echo just %*' | Set-Content (Join-Path $tools 'just.cmd')
    } else {
        "#!/bin/sh`necho `"just `$*`"" | Set-Content (Join-Path $tools 'just')
        & chmod +x (Join-Path $tools 'just')
    }
    @'
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "profile.ps1")
"path=$env:PATH"
"shell=$env:MISE_SHELL"
"j=$(j build)"
"nx=$(Test-Path function:nx)"
'@ | Set-Content (Join-Path $Work 'session.ps1')
}

# Start-Session: what a new session of that PowerShell prints, with one folder
# more on PATH, and whether it ended well.
function Start-Session {
    param([string]$Program, [string]$Folder)
    $env:PATH = (Join-Path $Work 'tools'), (New-Folder $Folder), $PathBefore -join $Separator
    $options = @('-NoProfile', '-NonInteractive')
    if ($IsWindows) { $options += '-ExecutionPolicy', 'Bypass' }
    $errors = Join-Path $Work 'errors.txt'
    $lines = & $Program @options -File (Join-Path $Work 'session.ps1') 2>$errors | Out-String
    return @{ Exit = $LASTEXITCODE; Output = $lines; Errors = "$(Get-Content -Raw $errors)".Trim() }
}

function Assert-That {
    param([bool]$Condition, [string]$What, $Got)
    if ($Condition) { Write-Host "[ok] $What"; return }
    $Failures.Add($What)
    Write-Host "[FAIL] $What`n  exit: $($Got.Exit)`n  output: $($Got.Output)`n  errors: $($Got.Errors)"
}

# Test-Program: two starts of one PowerShell, with a cache of their own.
function Test-Program {
    param([string]$Program)
    $name = Split-Path -Leaf $Program
    $env:XDG_CACHE_HOME = New-Folder "cache-$name"
    foreach ($folder in 'dot-one', 'dot-two') {
        $got = Start-Session -Program $Program -Folder $folder
        $other = if ($folder -eq 'dot-one') { 'dot-two' } else { 'dot-one' }
        # The names only: Windows has two ways to write the temporary folder.
        $path = ($got.Output -split '\r?\n' | Where-Object { $_ -like 'path=*' }) -join '' -split $Separator |
            ForEach-Object { ($_ -split '[\\/]')[-1] }
        Assert-That ($got.Exit -eq 0 -and -not $got.Errors) "$name, start ${folder}: no error" $got
        Assert-That ($got.Output -match 'j=just build') "$name, start ${folder}: finds just" $got
        Assert-That ($got.Output -match 'shell=pwsh') "$name, start ${folder}: mise is active" $got
        Assert-That ($path -contains $folder) "$name, start ${folder}: has its own PATH" $got
        Assert-That ($path -notcontains $other) "$name, start ${folder}: and not the other one's" $got
        Assert-That ($got.Output -notmatch 'dotfiles_cached_path') "$name, start ${folder}: no trace of the stand-in PATH" $got
    }
    $kept = @(Get-ChildItem -Recurse -File $env:XDG_CACHE_HOME -Filter 'mise-init-*.ps1')
    Assert-That ($kept.Count -eq 1) "${name}: the second start read what the first one cached" $got
}

$PathBefore = $env:PATH
$names = @('PATH', 'XDG_CONFIG_HOME', 'XDG_CACHE_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME', 'MISE_DATA_DIR', 'MISE_SHELL')
$names += [Environment]::GetEnvironmentVariables().Keys | Where-Object { $_ -like '__MISE_*' }
$saved = @{}
foreach ($name in $names) { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
$folder = Get-Location
try {
    $null = Get-Command mise -CommandType Application # stops here without it
    Set-Location (New-Folder 'empty')
    # PowerShell makes $null "", and the variable would stay.
    foreach ($name in $names -ne 'PATH') { [Environment]::SetEnvironmentVariable($name, [NullString]::Value) }
    foreach ($name in 'CONFIG', 'DATA', 'STATE') { Set-Item "Env:XDG_${name}_HOME" (New-Folder $name.ToLower()) }
    $env:MISE_DATA_DIR = New-Folder 'mise'
    Write-Fixture
    Test-Program (Get-Process -Id $PID).Path
    if ($IsWindows) { Test-Program (Get-Command powershell.exe -CommandType Application | Select-Object -First 1).Source }
} finally {
    Set-Location $folder
    foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name] ?? [NullString]::Value) }
    if (Test-Path $Work) { Remove-Item -Recurse -Force $Work -ErrorAction SilentlyContinue }
}

if ($Failures.Count -gt 0) { exit 1 }
Write-Host 'powershell-profile-start: every start has its programs and its own PATH'
# Its own answer: GitHub ends the step with the exit code of the last program.
exit 0

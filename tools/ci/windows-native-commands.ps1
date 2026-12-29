#!/usr/bin/env pwsh
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# Run every command that bin/dot.ps1 answers by itself, with no bash on PATH,
# as tools/ci/windows-parity.json lists them. Fails when one does not exit as
# listed, or when dot.ps1 names other commands than the list does. The table
# in docs/reference/POWERSHELL_PARITY.md says "without bash" for these only.
# reliability-gate.yml runs this on a Windows runner; it needs chezmoi and git,
# and gives them a throw-away home.
#
#   pwsh -NoProfile -File tools/ci/windows-native-commands.ps1 -RepoRoot .
[CmdletBinding()]
param([string]$RepoRoot = (Join-Path $PSScriptRoot '../..'))

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = (Resolve-Path $RepoRoot).Path
$DotPs1 = Join-Path $RepoRoot 'bin/dot.ps1'
$Listed = (Get-Content -Raw (Join-Path $RepoRoot 'tools/ci/windows-parity.json') | ConvertFrom-Json).native
$Pwsh = (Get-Process -Id $PID).Path
$Work = Join-Path ([System.IO.Path]::GetTempPath()) "dot-native-$([System.IO.Path]::GetRandomFileName())"
$Failures = [System.Collections.Generic.List[string]]::new()

# Remove-BashFromPath: PATH without the folders that hold a bash: Git's, and
# System32, whose bash starts WSL. The templates ask System32's hostname, so
# that one is copied to a folder of its own first. WindowsApps goes whole: its
# bash.exe is an alias that starts WSL, and Test-Path did not always see it
# (one run in five on 2026-12-29 ended in WSL).
function Remove-BashFromPath {
    $separator = [System.IO.Path]::PathSeparator
    $tools = New-Item -ItemType Directory -Force -Path (Join-Path $Work 'tools')
    Copy-Item (Get-Command hostname -CommandType Application | Select-Object -First 1).Source $tools
    $kept = $env:PATH -split $separator | Where-Object {
        $_ -and $_ -notmatch '[\\/]WindowsApps[\\/]?$' -and
        -not (Test-Path (Join-Path $_ 'bash.exe')) -and -not (Test-Path (Join-Path $_ 'bash'))
    }
    $env:PATH = (@($tools.FullName) + $kept) -join $separator
}

# Set-EmptyHome: chezmoi reads this source and writes to an empty folder.
function Set-EmptyHome {
    $config = Join-Path $Work 'config/chezmoi'
    $target = Join-Path $Work 'home'
    New-Item -ItemType Directory -Force -Path $config, $target | Out-Null
    "sourceDir = '$RepoRoot'", "destDir = '$target'" | Set-Content (Join-Path $config 'chezmoi.toml')
    $env:XDG_CONFIG_HOME = Join-Path $Work 'config'
    $env:XDG_CACHE_HOME = Join-Path $Work 'cache'
}

function Invoke-Dot {
    param([string[]]$Words)
    $output = & $Pwsh -NoProfile -NonInteractive -File $DotPs1 @Words 2>&1 | Out-String
    return @{ Exit = $LASTEXITCODE; Output = $output }
}

function Test-ListedCommand {
    param($Entry)
    $words = @($Entry.run -split ' ')
    if ($Entry.PSObject.Properties['with']) { $words += $Entry.with }
    $got = Invoke-Dot -Words $words
    if ($got.Exit -eq $Entry.exit) {
        Write-Host "[OK] dot $($Entry.run) exits $($got.Exit)"
        return
    }
    $Failures.Add("dot $($Entry.run) exits $($got.Exit), not $($Entry.exit):`n$($got.Output)")
}

# Test-NamedCommand: for a command it cannot run, dot.ps1 names those it can;
# they must be the listed ones.
function Test-NamedCommand {
    $got = Invoke-Dot -Words @('no-such-command')
    if ($got.Exit -ne 2) {
        $Failures.Add("dot no-such-command exits $($got.Exit), not 2: is there still a bash on PATH?`n$($got.Output)")
        return
    }
    $named = $got.Output -split '\r?\n' | Where-Object { $_ -match '^  dot (.+)$' } |
        ForEach-Object { $_.Substring(6).Trim() -split ' \| ' }
    $difference = Compare-Object @($named) @($Listed.run)
    if ($difference) {
        $Failures.Add("dot.ps1 and windows-parity.json name different commands: $($difference.InputObject -join ', ')")
    }
}

$saved = @{ PATH = $env:PATH; XDG_CONFIG_HOME = $env:XDG_CONFIG_HOME; XDG_CACHE_HOME = $env:XDG_CACHE_HOME }
try {
    Remove-BashFromPath
    Set-EmptyHome
    foreach ($entry in $Listed) { Test-ListedCommand -Entry $entry }
    Test-NamedCommand
}
finally {
    # PowerShell makes $null "", and the variable would stay.
    foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name] ?? [NullString]::Value) }
    if (Test-Path $Work) { Remove-Item -Recurse -Force $Work -ErrorAction SilentlyContinue }
}

if ($Failures.Count -gt 0) {
    $Failures | ForEach-Object { Write-Host "[FAIL] $_" }
    exit 1
}
Write-Host "windows-native-commands: $($Listed.Count) commands answer without bash"
# Its own answer: GitHub ends the step with the exit code of the last program,
# which is the 2 of the command nobody knows.
exit 0

#!/usr/bin/env pwsh
# dot.ps1 — Windows-native PowerShell dispatcher for the dotfiles CLI.
#
# Routes daily commands to the native PowerShell module and uses an
# explicit bash bridge for Unix-specific orchestration.
#
# Goals: zero-bash UX for the supported subcommands; transparent
# bash fallback for the rest (mirrors the existing
# windows-smoke-test.ps1 behaviour).
#
# Subcommand routing
#   version, -V, --version      →  Get-DotVersion      (native)
#   help, -h, --help            →  Invoke-DotHelp      (native)
#   status/diff/apply/sync/cd   →  native chezmoi calls
#   doctor, tool list, fleet status, agent context check|show
#                               →  native PowerShell views
#   <anything else>             →  bash bin/dot        (fallback)
#
# A native view answers exactly the words above. One word or option more
# (`dot doctor score show`, `dot tool list --help`) is for bin/dot, which
# knows every command, so nothing given is ignored.
#
# Only ADR-020 spellings are native. Old names (agents, env, add, init,
# -v, …) and `dot update` (dot system update) go to the bash dispatcher,
# so they warn, expire and behave exactly as they do on macOS and Linux.
#
# Exit codes
#   0   command succeeded
#   1   a native command failed
#   2   bash not on PATH AND command isn't natively supported
#   *   bin/dot's own, for the commands it runs

#requires -Version 7.0

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Locate this script's repo root so module-import + bash-fallback
# both use the same anchor. Post-Phase 2 (v0.2.503) the dispatcher
# lives at bin/dot.ps1 — repo root is one level up. Legacy install
# location is dot_local/bin/executable_dot.ps1 — two levels up.
# Probe both so chezmoi-deployed and source-tree invocations work.
$ScriptPath = $MyInvocation.MyCommand.Path
$ScriptDir  = Split-Path $ScriptPath
$RepoRoot   = $null
foreach ($candidate in @('..', '..\..')) {
    $probe = (Resolve-Path (Join-Path $ScriptDir $candidate)).Path
    if (Test-Path (Join-Path $probe 'scripts/dot/powershell/Dot.psm1')) {
        $RepoRoot = $probe
        break
    }
}
if (-not $RepoRoot) {
    throw "dot.ps1: could not locate repo root from $ScriptDir"
}
$env:DOT_REPO_ROOT = $RepoRoot

Import-Module (Join-Path $RepoRoot 'scripts/dot/powershell/Dot.psm1') -Force

function Write-DotError {
    param([Parameter(Mandatory)][string]$Message)
    [Console]::Error.WriteLine("dot: $Message")
}

function Invoke-BashFallback {
    param([string[]]$Words)
    if (-not (Get-Command bash -ErrorAction SilentlyContinue)) {
        Write-DotError @"
'dot $($Words -join ' ')' needs bash (Git for Windows or WSL), and there is none on PATH. [dot.cli.E0009]
Without bash:
  dot version | help | status | diff | apply | sync | cd | doctor
  dot tool list | fleet status | agent context check | agent context show
For everything else, install Git: scoop install git
"@
        exit 2
    }
    & bash (Join-Path $RepoRoot 'bin/dot') @Words
    exit $LASTEXITCODE
}

function Invoke-ContextCheck {
    if (Test-DotAgentsSync -Verbose:$VerbosePreference) {
        Write-Host '[OK] AGENTS.md in sync with CLAUDE.md'
        exit 0
    }
    Write-DotError 'AGENTS.md is stale. Run: bash bin/dot agent context apply'
    exit 1
}

# As bin/dot does: chezmoi gave no answer, so neither does the exit status.
function Invoke-FleetStatus {
    param([switch]$AsJson)
    $status = Get-DotFleetStatus -AsJson:$AsJson
    if ($AsJson) { $status; $drift = ($status | ConvertFrom-Json).drift }
    else { $status | Format-List | Out-Host; $drift = $status.Drift }
    exit [int]($drift -eq 'unknown')
}

# Dispatch -------------------------------------------------------------------

# Force-wrap with @() so they stay arrays under Set-StrictMode -Latest:
# PowerShell unwraps an array of one, which then has no .Count.
$words = @($args)
$rest = @($words | Select-Object -Skip 1)
$asksHelp = [bool]($words | Where-Object { $_ -in '-h', '--help' })

try {
    switch ($words -join ' ') {
        { $_ -in '', 'help', '-h', '--help' } { Invoke-DotHelp; exit 0 }
        'version' { Get-DotVersion; exit 0 }
        { $_ -in '-V', '--version' } { "dot $(Get-DotVersion)"; exit 0 }
        { $_ -in 'version --json', 'version -j' } { Get-DotVersion -AsJson; exit 0 }
        'agent context check' { Invoke-ContextCheck }
        { $_ -in 'agent context', 'agent context show' } { Get-DotAgents | Format-Table -AutoSize; exit 0 }
        'status' { Get-DotStatus; exit 0 }
        'cd' { Get-DotSourcePath; exit 0 }
        'doctor' { if (Invoke-DotDoctor) { exit 0 } else { exit 1 } }
        { $_ -in 'tool', 'tool list' } { Get-DotEnvironment; exit 0 }
        { $_ -in 'tool list --json', 'tool list -j' } { Get-DotEnvironment -AsJson; exit 0 }
        { $_ -in 'fleet', 'fleet status' } { Invoke-FleetStatus }
        { $_ -in 'fleet status --json', 'fleet status -j' } { Invoke-FleetStatus -AsJson }
    }
    if ($words[0] -in 'diff', 'apply', 'sync' -and -not $asksHelp) {
        $operation = if ($words[0] -eq 'diff') { 'diff' } else { 'apply' }
        Invoke-DotChezmoi -Operation $operation -Arguments $rest
        exit 0
    }
}
catch {
    Write-DotError $_.Exception.Message
    exit 1
}
Invoke-BashFallback -Words $words

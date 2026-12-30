# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# DotCompletion.ps1 -Root <checkout> [-CacheDir <dir>]
#
# Tab completion for dot in PowerShell. The completion script is generated
# from the command table by tools/docs/gen_completions.py and is not
# committed (WP-B3.2). Dot-sourced by the profile: a start only registers what
# follows, since reading the script took 100 to 200 ms of every start. The
# first Tab after dot regenerates <CacheDir>/dot.ps1 when that copy is missing
# or older than the command table or the generator, loads it, and answers.
# Windows runs no chezmoi .sh script, so this is how it gets the completion
# too. Without python the copy is not refreshed; an existing one still loads.
param(
    [Parameter(Mandatory)][string]$Root,
    [string]$CacheDir = "$HOME/.local/share/dot/completions"
)

Register-ArgumentCompleter -Native -CommandName dot -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    $file = Join-Path $CacheDir "dot.ps1"
    $inputs = @(
        (Join-Path $Root "lib/dot/data/commands.txt"),
        (Join-Path $Root "tools/docs/gen_completions.py")
    )
    $stale = $false
    if (-not ($inputs | Where-Object { -not (Test-Path $_) })) {
        if (-not (Test-Path $file)) {
            $stale = $true
        } else {
            $age = (Get-Item $file).LastWriteTime
            $stale = [bool]($inputs | Where-Object { (Get-Item $_).LastWriteTime -gt $age })
        }
    }
    if ($stale) {
        # The WindowsApps python3 and python are Store installers, not Python.
        # A shim of mise fails in a folder mise does not trust: try the next.
        $pythons = Get-Command python3, python -All -CommandType Application -ErrorAction SilentlyContinue |
            Where-Object { $_.Source -notmatch 'WindowsApps' }
        foreach ($python in $pythons) {
            & $python.Source $inputs[1] --root $Root --shell pwsh --outdir $CacheDir *> $null
            if ($LASTEXITCODE -eq 0) { break }
        }
    }
    # Nothing to load: this block stays, and the next Tab tries again.
    if (-not (Test-Path $file)) { return }

    # dot.ps1 registers its own completer in this one's place.
    Register-ArgumentCompleter -Native -CommandName dot -ScriptBlock { }
    # A module of its own: what dot.ps1 defines has to outlive this block.
    $null = New-Module -Name DotCompletion -ArgumentList $file -ScriptBlock { param($file) . $file }
    $line = $commandAst.Extent.StartScriptPosition.GetFullScript()
    [System.Management.Automation.CommandCompletion]::CompleteInput($line, $cursorPosition, $null).CompletionMatches
}.GetNewClosure()

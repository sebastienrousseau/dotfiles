# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# DotCompletion.ps1 -Root <checkout> [-CacheDir <dir>]
#
# Tab completion for dot in PowerShell. The completion script is generated
# from the command table by tools/docs/gen_completions.py and is not
# committed (WP-B3.2). Dot-sourced by the profile: it regenerates
# <CacheDir>/dot.ps1 only when that copy is missing or older than the command
# table or the generator (one stat per shell start, a generation per change),
# then loads it. Windows runs no chezmoi .sh script, so this is how it gets
# the completion too. Without python the copy is not refreshed; an existing
# one still loads.
param(
    [Parameter(Mandatory)][string]$Root,
    [string]$CacheDir = (Join-Path $HOME ".local/share/dot/completions")
)

$dotCompletionFile = Join-Path $CacheDir "dot.ps1"
$dotCompletionInputs = @(
    (Join-Path $Root "lib/dot/data/commands.txt"),
    (Join-Path $Root "tools/docs/gen_completions.py")
)
$dotCompletionStale = $false
if (-not ($dotCompletionInputs | Where-Object { -not (Test-Path $_) })) {
    if (-not (Test-Path $dotCompletionFile)) {
        $dotCompletionStale = $true
    } else {
        $dotCompletionAge = (Get-Item $dotCompletionFile).LastWriteTime
        $dotCompletionStale = [bool]($dotCompletionInputs | Where-Object { (Get-Item $_).LastWriteTime -gt $dotCompletionAge })
    }
}
if ($dotCompletionStale) {
    # The WindowsApps python3 and python are Store installers, not Python.
    $dotPython = Get-Command python3, python -CommandType Application -ErrorAction SilentlyContinue |
        Where-Object { $_.Source -notmatch 'WindowsApps' } | Select-Object -First 1
    if ($dotPython) {
        & $dotPython.Source $dotCompletionInputs[1] --root $Root --shell pwsh --outdir $CacheDir *> $null
    }
}
if (Test-Path $dotCompletionFile) { . $dotCompletionFile }

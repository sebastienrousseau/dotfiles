#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
## `dot cli completion show <shell>` (old name: `dot completion <shell>`) —
## print the completion script for bash, zsh, fish, nu or pwsh.
##
## The scripts are generated from the plugin manifests by
## tools/docs/gen_completions.py and are not committed (WP-B3.2). In a
## checkout this generates the script; a packaged tree has no generator and
## prints the copy staged under share/completions/<shell>/.
##
## Usage:
##   dot cli completion show bash  > ~/.local/share/bash-completion/completions/dot
##   dot cli completion show zsh   > "${fpath[1]}/_dot"
##   dot cli completion show fish  > ~/.config/fish/completions/dot.fish
##   dot cli completion show nu    > ~/.config/nushell/completions.nu
##   dot cli completion show pwsh  >> $PROFILE
set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"

# _completion_shell SHELL: the generator's name for SHELL, and the staged
# copy's path under share/completions.
_completion_shell() {
  case "$1" in
    bash) echo "bash bash/dot" ;;
    zsh) echo "zsh zsh/_dot" ;;
    fish) echo "fish fish/dot.fish" ;;
    nu | nushell) echo "nu nushell/completions.nu" ;;
    pwsh | powershell) echo "pwsh powershell/dot.ps1" ;;
    *) return 1 ;;
  esac
}

usage() {
  cat <<'USAGE'
Usage: dot cli completion show <bash|zsh|fish|nu|pwsh>

Print the completion script for a shell, generated from the plugin manifests.

  dot cli completion show bash  > ~/.local/share/bash-completion/completions/dot
  dot cli completion show zsh   > "${fpath[1]}/_dot"
  dot cli completion show fish  > ~/.config/fish/completions/dot.fish
  dot cli completion show nu    > ~/.config/nushell/completions.nu
  dot cli completion show pwsh  >> $PROFILE
USAGE
}

# Dispatch: $1 is the route ("completion"); $2 is the target shell.
case "${2:-}" in
  "" | -h | --help | help) usage ;;
  *)
    if ! spec="$(_completion_shell "$2")"; then
      echo "dot cli completion show: unknown shell '$2' (want: bash|zsh|fish|nu|pwsh)" >&2
      exit 1
    fi
    root="$(resolve_source_dir)"
    gen="$root/tools/docs/gen_completions.py"
    if [[ -f "$gen" ]] && command -v python3 >/dev/null 2>&1; then
      exec python3 "$gen" --root "$root" --shell "${spec%% *}" --stdout
    fi
    staged="$root/share/completions/${spec#* }"
    if [[ -f "$staged" ]]; then
      cat "$staged"
    else
      echo "dot cli completion show: no generator (python3 and tools/docs/gen_completions.py) and no staged $staged" >&2
      exit 1
    fi
    ;;
esac

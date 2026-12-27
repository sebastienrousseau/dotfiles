#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Same-runner A/B of interactive shell startup between two dotfiles trees.
#
# Usage: perf-ab-shells.sh <base-tree> <head-tree> <report.json> <shell>...
#   MAX_RATIO, MIN_DELTA_MS, ITERS override the perf-ab.py thresholds.
# Exit: 0 no regression, 1 at least one shell regressed, 2 could not measure.
#
# Each tree is applied to its own home. The XDG directories are set along with
# HOME: GitHub's runners export XDG_CONFIG_HOME, and with HOME alone chezmoi
# read the runner's config and applied the same tree to both homes (#1555).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

die() {
  echo "perf-ab-shells: $1" >&2
  exit 2
}

# Print the env(1) prefix that isolates a command in home $1.
home_env() {
  printf "env -u ZDOTDIR HOME='%s' XDG_CONFIG_HOME='%s' XDG_CACHE_HOME='%s' XDG_DATA_HOME='%s' XDG_STATE_HOME='%s'" \
    "$1" "$1/.config" "$1/.cache" "$1/.local/share" "$1/.local/state"
}

# Print the command that starts shell $1 with its interactive profile.
shell_cmd() {
  case "$1" in
    zsh | bash | fish) echo "$1 -i -c 'exit 0' </dev/null" ;;
    pwsh) echo "pwsh -Command 'exit 0' </dev/null" ;;
    *) die "unsupported shell: $1" ;;
  esac
}

# Apply tree $1 to home $2. --keep-going leaves out what a bare runner cannot
# render, so the check is that the shell files arrived, not the exit status.
apply_tree() {
  mkdir -p "$2"
  bash -c "$(home_env "$2") chezmoi apply --source '$1' --destination '$2' --exclude=scripts --keep-going" >&2 || true
  [[ -s "$2/.bashrc" ]] || die "chezmoi deployed no .bashrc from $1"
}

# Compare shell $1 between homes $2 and $3; print its JSON report.
compare_shell() {
  local cmd report
  cmd="$(shell_cmd "$1")" || exit 2
  report="$(python3 "$SCRIPT_DIR/perf-ab.py" run \
    --base-cmd "$(home_env "$2") $cmd" --head-cmd "$(home_env "$3") $cmd" \
    --iters "${ITERS:-20}" --max-ratio "${MAX_RATIO:-1.15}" --min-delta-ms "${MIN_DELTA_MS:-10}")" || true
  jq -e 'has("regressed")' <<<"$report" >/dev/null 2>&1 || die "no measurement for $1"
  printf '%s\n' "$report"
}

main() {
  [[ $# -ge 4 ]] || die "usage: perf-ab-shells.sh <base-tree> <head-tree> <report.json> <shell>..."
  local base head out="$3" shell report
  base="$(cd "$1" && pwd -P)" || die "no tree at $1"
  head="$(cd "$2" && pwd -P)" || die "no tree at $2"
  shift 3
  WORK="$(mktemp -d)"
  trap 'rm -rf "$WORK"' EXIT
  apply_tree "$base" "$WORK/base"
  apply_tree "$head" "$WORK/head"
  echo '{}' >"$WORK/shells.json"
  for shell in "$@"; do
    report="$(compare_shell "$shell" "$WORK/base" "$WORK/head")" || exit 2
    jq --arg s "$shell" --argjson r "$report" '.[$s] = $r' "$WORK/shells.json" >"$WORK/next.json"
    mv "$WORK/next.json" "$WORK/shells.json"
  done
  jq '{regression_count: ([.[] | select(.regressed)] | length), shells: .}' "$WORK/shells.json" >"$out"
  cat "$out"
  [[ "$(jq .regression_count "$out")" == 0 ]]
}

main "$@"

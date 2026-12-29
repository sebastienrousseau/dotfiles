#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2317,SC2329,SC2034
# proofs/Dotfiles/Hooks.lean says what `dot cli hook install` and `remove`
# make of an agent's settings. Here hi_json_edit and hi_codex make it of the
# same files (no `hooks` at all says the same as an empty one).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/proof-hooks.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home"
mkdir -p "$HOME"
source "$REPO_ROOT/plugins/cli/libexec/hook-install.sh"
hi_dot() { printf '/d/dot\n'; }

json_row() {
  local after
  printf '{"hooks":%s,"model":"m"}\n' "$3" >"$WORK/settings.json"
  after="$(hi_json_edit "$1" "$WORK/settings.json" '["Stop","Pre"]' "$2" '["Pre"]' | jq -c 'if .model == "m" then .hooks // {} else "model lost" end')"
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$after"
}
test_start "settings_keep_what_the_model_keeps"
proof_replay hooks json_row

# The file is read back whole: what was said is not what was done.
codex_row() {
  local file="$WORK/config.toml" after
  : >"$file"
  [[ "$2" == "-none-" ]] || printf '%s\n' "$2" | tr '|' '\n' >"$file"
  cp "$file" "$WORK/before"
  LEFT=0
  hi_codex "$file" "$1" >/dev/null 2>&1
  after="$(tr '\n' '|' <"$file")"
  after="${after%|}"
  if [[ "$3" == left ]] && cmp -s "$file" "$WORK/before"; then after=left; fi
  printf '%s\t%s\t%s\n' "$1" "$2" "${after:--none-}"
}
test_start "codex_changes_what_the_model_changes"
proof_replay hooks-codex codex_row

print_summary

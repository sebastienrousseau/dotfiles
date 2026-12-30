#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2329
# proofs/Dotfiles/Host.lean says what is in the settings of this computer
# after `dot config profile set` and `dot secret init`. Here the real commands
# change them in a home of this test, with a stand-in for age-keygen.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/tests/framework/cli_sandbox.sh"

FOLDER="$SANDBOX_HOME/.config/chezmoi"
SETTINGS="$FOLDER/chezmoi.toml"

sandbox_stub age-keygen <<'EOF'
case "$1" in
  -o) [ "$(cat "$WORK/makes")" != none ] && cat "$WORK/makes" >"$2" ;;
  -y) [ "$(cat "$WORK/tells")" = yes ] && echo age1standin ;;
esac
EOF

# settings TEXT: a home with only that in its settings, lines ended by `;`.
settings() {
  rm -rf "${FOLDER:?}" && mkdir -p "$FOLDER"
  [[ -z "$1" ]] || printf '%s\n' "${1//;/$'\n'}" >"$SETTINGS"
}
# settled: the settings, written as in the vectors.
settled() { [[ ! -f "$SETTINGS" ]] || paste -sd';' "$SETTINGS"; }

profile_row() {
  local after
  settings "$2"
  sandbox_dot config profile set "$1"
  after="$(settled)"
  if [[ "$RC" -ne 0 ]]; then
    [[ "$after" == "$2" ]] && after=refused || after="refused, but changed: $after"
  fi
  printf '%s\t%s\t%s\n' "$1" "$2" "$after"
}
test_start "a_profile_is_set_and_nothing_else"
proof_replay host-profile profile_row

init_row() {
  local key=none after fails=no path="$FOLDER/key.txt"
  settings "$4"
  [[ "$1" == none ]] || printf '%s' "$1" >"$FOLDER/key.txt"
  printf '%s' "$2" >"$WORK/makes"
  printf '%s' "$3" >"$WORK/tells"
  sandbox_dot secret init
  [[ "$RC" -eq 0 ]] || fails=yes
  [[ ! -s "$FOLDER/key.txt" ]] || key="$(cat "$FOLDER/key.txt")"
  after="$(settled)"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$key" "${after//$path/KEY}" "$fails"
}
test_start "a_key_is_kept_or_made_and_the_settings_name_it"
proof_replay host-init init_row

print_summary

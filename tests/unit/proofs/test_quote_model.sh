#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034,SC2317,SC2329
# proofs/Dotfiles/Quote.lean says how `dot secret export` quotes a value for
# sh, fish and Nushell, and proves that each reads it back. Here the real
# writers quote, and the real shells that are installed read.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-quote.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
NU="$(mise which nu 2>/dev/null || command -v nu || true)"
export HOME="$WORK/home" ZDOTDIR="$WORK/home" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_STATE_HOME="$WORK/state" XDG_CACHE_HOME="$WORK/cache"
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME"
# Its functions, without running a command: `help` only prints.
source "$REPO_ROOT/plugins/secret/libexec/secrets.sh" help >/dev/null
set +e

to_hex() { printf '%s' "$1" | od -An -v -tx1 | tr -d ' \n'; }
# from_hex HEX: set value to the bytes.
from_hex() {
  local rest="$1" escaped=""
  while [[ -n "$rest" ]]; do
    escaped+="\\x${rest:0:2}"
    rest="${rest:2}"
  done
  printf -v value '%b' "$escaped"
}

keys=() values=()
quote_row() {
  local value posix fish nu
  from_hex "$1"
  keys=(K) values=("$value")
  posix="$(_env_print_posix)"
  posix="$(to_hex "${posix#export K=}")"
  fish="$(_env_print_fish)"
  nu="$(_env_print_nu)"
  nu="${nu#*: }"
  printf '%s\t%s\t%s\t%s\n' "$1" "$posix" "$(to_hex "${fish#set -gx K }")" "$(to_hex "${nu%$'\n'\}}")"
}
test_start "values_are_quoted_as_the_model_quotes_them"
proof_replay quote quote_row

# Every value at once, as one bucket, through each shell and back.
keys=() values=()
n=0
while IFS=$'\t' read -r hex _; do
  from_hex "$hex"
  n=$((n + 1))
  keys+=("K$n") values+=("$value")
done <"$PROOF_VECTORS/quote.tsv"
for i in "${!keys[@]}"; do printf '%s=%s\0' "${keys[$i]}" "${values[$i]}"; done | sort -z >"$WORK/want"
_env_print_posix >"$WORK/posix"
_env_print_fish >"$WORK/fish"
_env_print_nu >"$WORK/nu"

# reads_back SHELL COMMAND...: the shell, having read them, hands them on.
reads_back() {
  local shell="$1"
  shift
  test_start "${shell}_reads_every_value_back"
  if ! "$1" -c 'exit 0' >/dev/null 2>&1; then
    echo "  - SKIP $shell is not installed"
    return 0
  fi
  "$@" 2>"$WORK/err" | sort -z | grep -z '^K[0-9]*=' >"$WORK/got"
  assert_equals "same" "$(cmp "$WORK/want" "$WORK/got" >"$WORK/cmp" 2>&1 && echo same || cat "$WORK/cmp" "$WORK/err")" \
    "$n values reach a program $shell starts"
}
reads_back sh sh -c '. "$1"; env -0' _ "$WORK/posix"
reads_back bash bash -c '. "$1"; env -0' _ "$WORK/posix"
reads_back zsh zsh -f -c '. "$1"; env -0' _ "$WORK/posix"
reads_back fish fish --no-config -c 'source $argv[1]; env -0' "$WORK/fish"
reads_back nushell "${NU:-nu}" -n -c "open --raw '$WORK/nu' | from nuon | load-env; ^env -0"

print_summary

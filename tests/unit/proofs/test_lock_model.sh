#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2317,SC2329
# proofs/Dotfiles/Lock.lean says who gets a lock, given whom its link and the
# links renamed by other runs name. Here lib/dot/lock.sh answers; what
# several runs do at once is in tests/unit/dot-cli/test_dot_lock.sh.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/lib/dot/lock.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-lock.XXXXXX")"
sleep 300 &
LIVE=$!
trap 'kill "$LIVE" 2>/dev/null; rm -rf "${WORK:?}"' EXIT
DEAD=999999999

pid_of() { case "$1" in live) echo "$LIVE" ;; dead) echo "$DEAD" ;; esac; }
name_of() {
  case "$(readlink "$1" 2>/dev/null)" in "$$") echo me ;; "$LIVE") echo live ;; "$DEAD") echo dead ;; *) echo none ;; esac
}
lock_row() {
  local link="$WORK/row/lock" name n=0 answer=busy after=""
  rm -rf "${WORK:?}/row"
  mkdir "$WORK/row"
  [[ "$1" == none ]] || ln -s "$(pid_of "$1")" "$link"
  for name in $2; do
    n=$((n + 1))
    ln -s "$(pid_of "$name")" "$link.stale.1.$n"
  done
  ! dot_lock_link "$link" || answer=taken
  for name in "$link".stale.*; do
    [[ ! -L "$name" ]] || after+="${after:+ }$(name_of "$name")"
  done
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$answer" "$(name_of "$link")" "$after"
}
test_start "a_lock_is_taken_when_the_model_says"
proof_replay lock lock_row

print_summary

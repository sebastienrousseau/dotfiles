#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# proofs/Dotfiles/Find.lean says where the program of an AI tool is found, and
# when its installation is called broken. Here the real dot-agent-session looks
# for one in a home of this test, in every state of its folders.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-find.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
SESSION="$REPO_ROOT/defaults/dot_local/bin/executable_dot-agent-session"
# Three of the folders it knows, in the order it looks.
KNOWN=(.local/bin .claude/local .local/share/mise/shims)

# put STATE FILE WORD: the tool in that state; it says WORD when it runs.
put() {
  rm -f "${2:?}"
  case "$1" in
    dead) ln -s "$WORK/gone/far-agent" "$2" ;;
    plain | runs) printf '#!/bin/sh\necho "%s"\n' "$3" >"$2" ;;
  esac
  [[ "$1" != runs ]] || chmod +x "${2:?}"
}

look() { # HOME PATH-STATE STATE STATE STATE
  local home="$1" i said
  shift
  mkdir -p "$home/path"
  put "$1" "$home/path/far-agent" path
  for i in 0 1 2; do
    mkdir -p "$home/${KNOWN[i]}"
    put "${@:i+2:1}" "$home/${KNOWN[i]}/far-agent" "known $i"
  done
  said="$(env -i HOME="$home" PATH="$home/path:/usr/bin:/bin" bash "$SESSION" far-agent --version 2>&1)"
  for i in 0 1 2; do
    [[ "$said" != *"$home/${KNOWN[i]}/far-agent leads to a program that is gone"* ]] || said="repair $i"
  done
  [[ "$said" != *"far-agent: command not found"* ]] || said=missing
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$said"
}

# part N: each eighth row from the Nth, in a home of its own.
part() {
  local at=0
  while IFS= read -r line; do
    proof_columns "$line"
    ((at++ % 8 != $1)) || look "$WORK/home$1" "${cols[@]}" </dev/null
  done <"$PROOF_VECTORS/find.tsv" >"$WORK/part$1"
}

test_start "an_ai_tool_is_found_where_the_model_says"
for n in 0 1 2 3 4 5 6 7; do part "$n" & done
wait
paste -d '\n' "$WORK"/part[0-7] >"$WORK/said"
proof_differences find "$WORK/said"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

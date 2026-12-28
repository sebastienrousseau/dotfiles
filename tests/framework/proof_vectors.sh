#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# proof_vectors.sh: replay the answers of the Lean models (proofs/vectors/)
# against the real functions. A test names a function that turns a row's
# inputs into the row the real code gives; the two files must be the same.

PROOF_VECTORS="${REPO_ROOT:?}/proofs/vectors"

# proof_differences NAME ACTUAL: assert that the file ACTUAL holds exactly the
# rows of vectors/NAME.tsv, and show the first that differ. No vectors is a
# failure: two empty lists are alike.
proof_differences() {
  local differ
  if [[ -s "$PROOF_VECTORS/$1.tsv" ]]; then
    differ="$(diff "$PROOF_VECTORS/$1.tsv" "$2" | grep '^[<>]' | head -n 12)"
  else
    differ="proofs/vectors/$1.tsv is missing or empty"
  fi
  assert_equals "" "$differ" "the code answers every row of $1.tsv as the model does"
}

# proof_replay NAME FUNCTION: call FUNCTION with the columns of each row; it
# prints the whole row, with the real answer where the model's was.
proof_replay() {
  local actual
  local -a cols
  actual="$(mktemp "${TMPDIR:-/tmp}/proof-$1.XXXXXX")"
  while IFS= read -r line; do
    proof_columns "$line"
    "$2" ${cols[@]+"${cols[@]}"} </dev/null
  done <"$PROOF_VECTORS/$1.tsv" >"$actual"
  proof_differences "$1" "$actual"
  rm -f "${actual:?}"
}

# proof_columns LINE: the TAB-separated columns of LINE in cols, empty ones
# included (read drops them, since TAB is blank).
proof_columns() {
  local rest="$1"
  cols=()
  while [[ "$rest" == *$'\t'* ]]; do
    cols+=("${rest%%$'\t'*}")
    rest="${rest#*$'\t'}"
  done
  cols+=("$rest")
}

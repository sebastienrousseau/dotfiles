#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# tools/ci/check-rust-supply-chain.py: a crate nobody accepted fails, also when
# it takes the place of another and the number of crates stays the same.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/rust-supply-chain.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
REGISTRY="registry+https://github.com/rust-lang/crates.io-index"
SUM="0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

mkdir -p "$WORK/supply-chain"
cat >"$WORK/supply-chain/rust-policy.toml" <<TOML
registry = "$REGISTRY"
own = ["ours"]
denied = ["good@6.6.6"]
crates = ["good", "fine"]
TOML

# crate NAME VERSION [SOURCE] [CHECKSUM]: one entry of a Cargo.lock.
crate() {
  printf '[[package]]\nname = "%s"\nversion = "%s"\n' "$1" "$2"
  [[ -z "${3:-}" ]] || printf 'source = "%s"\n' "$3"
  [[ -z "${4:-}" ]] || printf 'checksum = "%s"\n' "$4"
}
# check: run it on the Cargo.lock given on stdin; sets OUT and RC.
check() {
  cat >"$WORK/Cargo.lock"
  RC=0
  OUT="$(python3 "$REPO_ROOT/tools/ci/check-rust-supply-chain.py" --root "$WORK" 2>&1)" || RC=$?
}
ours_and() {
  crate ours 0.1.0
  crate good 1.0.0 "$REGISTRY" "$SUM"
  "$@"
}

test_start "accepted_crates_pass"
check < <(ours_and crate fine 1.0.0 "$REGISTRY" "$SUM")
assert_equals "0" "$RC" "the lockfile holds what was accepted: $OUT"
check < <(ours_and crate fine 2.0.0 "$REGISTRY" "$SUM")
assert_equals "0" "$RC" "a new version of an accepted crate needs no second review"

test_start "a_swapped_crate_fails"
check < <(ours_and crate evil 1.0.0 "$REGISTRY" "$SUM")
assert_equals "1" "$RC" "one crate for another, the count unchanged"
assert_contains "evil 1.0.0 is a new crate" "$OUT" "the new one is named"
assert_contains 'add "evil" to `crates` in supply-chain/rust-policy.toml' "$OUT" "with how to accept it"
assert_contains "fine is accepted but no Cargo.lock uses it" "$OUT" "and the one that left"

test_start "an_accepted_name_from_elsewhere_fails"
check < <(ours_and crate fine 1.0.0 "git+https://example.com/fine#abc")
assert_equals "1" "$RC" "same name, another source"
assert_contains "fine 1.0.0 comes from git+https://example.com/fine#abc" "$OUT" "the source is named"
assert_contains "has no SHA-256 checksum" "$OUT" "and the checksum is missing"
check < <(ours_and crate fine 1.0.0)
assert_equals "1" "$RC" "a path crate that is not ours"

test_start "a_denied_version_fails"
check < <(
  crate ours 0.1.0
  crate good 6.6.6 "$REGISTRY" "$SUM"
  crate fine 1.0.0 "$REGISTRY" "$SUM"
)
assert_equals "1" "$RC" "denied"
assert_contains "good 6.6.6 is denied" "$OUT" "and named"

test_start "no_lockfile_is_not_a_pass"
rm "$WORK/Cargo.lock"
RC=0
python3 "$REPO_ROOT/tools/ci/check-rust-supply-chain.py" --root "$WORK" >/dev/null 2>&1 || RC=$?
assert_equals "1" "$RC" "nothing to check is a failure"

test_start "this_repository_passes"
RC=0
OUT="$(python3 "$REPO_ROOT/tools/ci/check-rust-supply-chain.py" --root "$REPO_ROOT" 2>&1)" || RC=$?
assert_equals "0" "$RC" "$OUT"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

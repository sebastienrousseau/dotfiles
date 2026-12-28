#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# hashsum: the hash of a string, a line of stdin and a file with each
# algorithm, --all, --check, and each refusal; and that it uses shasum and
# md5 where the coreutils commands are missing.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/hashsum.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK"
printf 'hello' >"$WORK/hello"

# Of "hello", published with each algorithm, and SHA-256 of nothing.
MD5=5d41402abc4b2a76b9719d911017c592                                                                                                    # pragma: allowlist secret
SHA1=aaf4c61ddcc5e8a2dabede0f3b482cd9aea9434d                                                                                           # pragma: allowlist secret
SHA256=2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824                                                                 # pragma: allowlist secret
SHA512=9b71d224bd62f3785d96d46ad3ea3d73319bfbc2890caadae2dff72519673ca72323c3d99ba5c11d7c7acc6e14b8c5da0c4663475c2e5c3adef46f73bcdec043 # pragma: allowlist secret
NOTHING=e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855                                                                # pragma: allowlist secret

# hashsum STDIN ARGS...: its exit status and output without colour, in GOT.
hashsum() {
  local text="$1" out rc=0
  shift
  out="$(printf '%s' "$text" | PATH="${TOOLS:-$PATH}" "$BASH" "$REPO_ROOT/defaults/dot_local/bin/executable_hashsum" "$@" 2>&1)" || rc=$?
  GOT="$rc $(sed $'s/\033\\[[0-9;]*m//g' <<<"$out")"
}

test_start "hashsum_each_algorithm"
while read -r options want; do
  for option in ${options//,/ }; do
    hashsum "" "$option" hello
    assert_equals "0 $want" "$GOT" "$option of a string"
    hashsum "" "$option" -f "$WORK/hello"
    assert_equals "0 $want" "$GOT" "$option of a file"
  done
done <<ALGORITHMS
-m,--md5 $MD5
-1,--sha1 $SHA1
-2,--sha256 $SHA256
-5,--sha512 $SHA512
ALGORITHMS

test_start "hashsum_input"
hashsum "other" hello
assert_equals "0 $SHA256" "$GOT" "SHA-256 by default, of the argument and not stdin"
hashsum $'hello\nmore\n'
assert_equals "0 $SHA256" "$GOT" "the first line of stdin without one"
hashsum hello
assert_equals "0 $SHA256" "$GOT" "a line that has no newline at its end"
hashsum ""
assert_equals "0 $NOTHING" "$GOT" "empty stdin"
hashsum "" ""
assert_equals "0 $NOTHING" "$GOT" "an empty string"
hashsum "$WORK/hello" --file
assert_equals "0 $SHA256" "$GOT" "a file named on stdin"
hashsum "-n"
assert_not_equals "0 $NOTHING" "$GOT" "-n is text, not an option of echo"

test_start "hashsum_all"
for option in -a --all; do
  hashsum "" "$option" hello
  assert_equals "0 md5:     $MD5
sha1:    $SHA1
sha256:  $SHA256
sha512:  $SHA512" "$GOT" "$option prints the four"
done

test_start "hashsum_check"
for option in -c --check; do
  hashsum "" "$option" "$SHA256" hello
  assert_equals "0 Hash matches" "$GOT" "$option with the right hash"
done
hashsum "" -c "$(tr '[:lower:]' '[:upper:]' <<<"$SHA256")" hello
assert_equals "0 Hash matches" "$GOT" "written in capitals"
hashsum "" -1 -c "$SHA1" -f "$WORK/hello"
assert_equals "0 Hash matches" "$GOT" "of a file, with another algorithm"
hashsum "" -c "BAD" hello
assert_equals "1 Hash mismatch
  Expected: BAD
  Got:      $SHA256" "$GOT" "the wrong hash exits 1 and shows both"
hashsum "" -c "" hello
assert_equals "1 Hash mismatch" "${GOT%%$'\n'*}" "an empty hash matches nothing"

test_start "hashsum_refuses"
hashsum "" -f "$WORK/missing"
assert_equals "1 File not found: $WORK/missing" "$GOT" "a file that is not there"
hashsum "" "$WORK/missing"
assert_equals "0" "${GOT%% *}" "without --file it is only a string"
hashsum "" --bogus hello
assert_equals "1 Unknown option: --bogus" "${GOT%%$'\n'*}" "an unknown option"
assert_contains "Usage: hashsum" "$GOT" "with the usage"
hashsum "" -c
assert_equals "1" "${GOT%% *}" "--check without a hash"
for option in -h --help; do
  hashsum "" "$option"
  assert_equals "0 Usage: hashsum [options] [input]" "${GOT%%$'\n'*}" "$option is no failure"
done

# As on macOS: no coreutils, but md5 and shasum, which here print how they
# were called.
test_start "hashsum_without_coreutils"
mkdir -p "$WORK/mac"
for tool in awk tr sed cat; do ln -s "$(command -v "$tool")" "$WORK/mac/$tool"; done
for tool in md5 shasum; do
  printf '#!/bin/sh\necho "%s$(echo "$*" | tr -d " ")=$(cat) -"\n' "$tool" >"$WORK/mac/$tool"
  chmod +x "${WORK:?}/mac/$tool"
done
TOOLS="$WORK/mac" hashsum "" -a hello
assert_equals "0 md5:     md5-q=hello
sha1:    shasum-a1=hello
sha256:  shasum-a256=hello
sha512:  shasum-a512=hello" "$GOT" "it calls md5 -q and shasum -a"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

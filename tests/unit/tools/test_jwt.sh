#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# jwt: the decoded header and payload, whether the token has expired, and
# what it does with a token that is unsigned, malformed or not JSON. Tokens
# are made here from plain JSON, so no secret-looking text is in this file.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/jwt.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK" TZ=UTC LC_ALL=C

# part TEXT: as base64url, without padding.
part() { printf '%s' "$1" | base64 | tr '+/' '-_' | tr -d '=\n'; }

# jwt STDIN ARGS...: its exit status and output, in GOT.
jwt() {
  local text="$1" out rc=0
  shift
  out="$(printf '%s' "$text" | PATH="${TOOLS:-$PATH}" "$BASH" "$REPO_ROOT/defaults/dot_local/bin/executable_jwt" "$@" 2>&1)" || rc=$?
  GOT="$rc $out"
}

HEADER="$(part '{"alg":"none"}')"
# Its base64 has a character of the URL-safe alphabet.
PAYLOAD="$(part '{"sub":"a?>~b"}')"
SHOWN='0 === Header ===
{
  "alg": "none"
}

=== Payload ===
{
  "sub": "a?>~b"
}


=== Signature ==='

if ! command -v jq >/dev/null 2>&1; then
  echo "  jq not installed: skipped"
  echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
  exit 0
fi

test_start "jwt_decodes"
assert_true "[[ '$PAYLOAD' == *[-_]* ]]" "the payload needs the URL-safe alphabet"
SIGNED="$SHOWN
(4 characters, verification requires secret key)"
jwt "" "$HEADER.$PAYLOAD.abcd"
assert_equals "$SIGNED" "$GOT" "a token"
for prefix in Bearer bearer; do
  jwt "" "$prefix $HEADER.$PAYLOAD.abcd"
  assert_equals "$SIGNED" "$GOT" "after $prefix"
done
jwt "$HEADER.$PAYLOAD.abcd"$'\n'
assert_equals "$SIGNED" "$GOT" "on stdin"
jwt "Bearer $HEADER.$PAYLOAD.abcd"
assert_equals "$SIGNED" "$GOT" "on stdin without a newline at its end"

test_start "jwt_pads_each_length"
for name in a ab abc abcd; do
  jwt "" "$HEADER.$(part "{\"n\":\"$name\"}").x"
  assert_contains "\"n\": \"$name\"" "$GOT" "a payload that ends in ${#name} characters"
done

test_start "jwt_unsigned"
for token in "$HEADER.$PAYLOAD." "$HEADER.$PAYLOAD"; do
  jwt "" "$token"
  assert_equals "$SHOWN
(0 characters, verification requires secret key)" "$GOT" "${token##*[A-Za-z0-9_-]}: no signature"
done

test_start "jwt_dates"
jwt "" "$HEADER.$(part '{"exp":1000,"iat":100}').x"
assert_contains "Token EXPIRED at: Thu Jan  1 00:16:40" "$GOT" "a time that has passed"
assert_contains "  Issued at: Thu Jan  1 00:01:40" "$GOT" "and when it was issued"
jwt "" "$HEADER.$(part '{"exp":4102444800}').x"
assert_contains "Token expires at: Fri Jan  1 00:00:00" "$GOT" "a time to come"
assert_not_contains "Issued at" "$GOT" "no issue time, no line for it"
jwt "" "$HEADER.$PAYLOAD.x"
assert_not_contains "Token" "$GOT" "nor one for the expiry"
jwt "" "$HEADER.$(part '{"exp":1000.5}').x"
assert_contains "Token EXPIRED at: Thu Jan  1 00:16:40" "$GOT" "a fraction of a second is dropped"
jwt "" "$HEADER.$(part "{\"exp\":\"PARTS[\$(echo x >$WORK/ran)0]\",\"iat\":\"soon\"}").x"
assert_equals "0" "${GOT%% *}" "a time that is no number is not an error"
assert_not_contains "Token" "$GOT" "and is not shown"
assert_file_not_exists "$WORK/ran" "nor run, whatever it holds"

test_start "jwt_payload_that_is_not_json"
jwt "" "$HEADER.$(part 'plain text').x"
assert_equals '0 === Header ===
{
  "alg": "none"
}

=== Payload ===
plain text


=== Signature ===
(1 characters, verification requires secret key)' "$GOT" "is printed as it is"

test_start "jwt_refuses"
for token in "" onepart; do
  jwt "" "$token"
  assert_equals "1 Error: Invalid JWT format" "$GOT" "'$token' has no payload"
  jwt "$token"
  assert_equals "1 Error: Invalid JWT format" "$GOT" "nor on stdin"
done
jwt "" "$HEADER.!!!!.x"
assert_not_equals "0" "${GOT%% *}" "a payload that is not base64 fails"

test_start "jwt_without_jq"
mkdir -p "$WORK/none" "$WORK/python"
for tool in base64 cat tr; do
  ln -s "$(command -v "$tool")" "$WORK/none/$tool"
  ln -s "$(command -v "$tool")" "$WORK/python/$tool"
done
printf '#!/bin/sh\n[ "$*" = "-m json.tool" ] && echo "json.tool: $(cat)"\n' >"$WORK/python/python3"
chmod +x "${WORK:?}/python/python3"
TOOLS="$WORK/python" jwt "" "$HEADER.$PAYLOAD.x"
assert_contains 'json.tool: {"sub":"a?>~b"}' "$GOT" "python3 formats it"
TOOLS="$WORK/none" jwt "" "$HEADER.$PAYLOAD.x"
assert_equals '0 === Header ===
{"alg":"none"}

=== Payload ===
{"sub":"a?>~b"}


=== Signature ===
(1 characters, verification requires secret key)' "$GOT" "without either it is printed as it is"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

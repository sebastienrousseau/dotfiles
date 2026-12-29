#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# apiload with a curl that answers from a file: how many requests it makes
# and how, what it counts as a success, and what it refuses before any.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/apiload.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK"
URL=https://example.test/x
mkdir -p "$WORK/bin"
# The answers are the lines of $HOME/codes, one for each request.
cat >"$WORK/bin/curl" <<'EOF'
#!/bin/sh
echo "curl $*" >>"$HOME/calls"
sed -n "$(grep -c '^curl' "$HOME/calls")p" "$HOME/codes" | tr -d '\n'
EOF
cat >"$WORK/bin/sleep" <<'EOF'
#!/bin/sh
echo "sleep $*" >>"$HOME/calls"
EOF
chmod +x "${WORK:?}/bin/curl" "${WORK:?}/bin/sleep"

# apiload ARGS...: its status and output without colour in GOT, and the
# commands it ran in CALLS.
apiload() {
  local out rc=0
  : >"$WORK/calls"
  out="$(PATH="$WORK/bin:$PATH" "$BASH" -c 'source "$1"; shift; apiload "$@"' _ \
    "$REPO_ROOT/defaults/.chezmoitemplates/functions/api/apiload.sh" "$@" 2>&1)" || rc=$?
  GOT="$rc $(sed $'s/\033\\[[0-9;]*m//g' <<<"$out")"
  CALLS="$(cat "$WORK/calls")"
}

test_start "apiload_counts_what_the_endpoint_answers"
printf '200\n500\n000\n200\n' >"$WORK/codes"
apiload "$URL" 4 0.5
assert_equals "0 [INFO] Running load test on $URL
[INFO] Total Requests: 4, Delay Between Requests: 0.5 seconds
[Request 1] Success (HTTP 200)
[Request 2] Failed (HTTP 500)
[Request 3] Failed (HTTP 000)
[Request 4] Success (HTTP 200)

[SUMMARY]
Total Requests: 4
Successful: 2
Failed: 2
Success Rate: 50%

[SUCCESS] Load test completed." "$GOT" "each request and the summary"
REQUEST="curl -s --connect-timeout 5 --max-time 30 -o /dev/null -w %{http_code} $URL
sleep 0.5"
assert_equals "$REQUEST
$REQUEST
$REQUEST
$REQUEST" "$CALLS" "four requests, each followed by the delay"

test_start "apiload_defaults"
for _ in $(seq 100); do echo 200; done >"$WORK/codes"
apiload "$URL"
assert_contains "Success Rate: 100%" "$GOT" "all succeed"
assert_equals "100 100" "$(grep -c '^curl' <<<"$CALLS") $(grep -c '^sleep 0.1$' <<<"$CALLS")" \
  "100 requests, 0.1 seconds apart"

test_start "apiload_refuses"
while IFS='|' read -r url requests delay why; do
  apiload "$url" "$requests" "$delay"
  assert_equals "1 [ERROR] $why" "${GOT%%$'\n'*}" "'$url' '$requests' '$delay'"
  assert_equals "" "$CALLS" "before any request"
done <<'EOF'
|1|1|Missing required URL argument.
ftp://example.test|1|1|Invalid URL format. Must start with http:// or https://
example.test|1|1|Invalid URL format. Must start with http:// or https://
http://example.test|0|1|REQUESTS must be a positive integer.
http://example.test|-1|1|REQUESTS must be a positive integer.
http://example.test|1.5|1|REQUESTS must be a positive integer.
http://example.test|many|1|REQUESTS must be a positive integer.
http://example.test|1|soon|DELAY must be a positive number.
http://example.test|1|1.|DELAY must be a positive number.
http://example.test|1|-1|DELAY must be a positive number.
EOF
apiload
assert_contains "Usage: apiload URL [REQUESTS] [DELAY]" "$GOT" "no URL shows the usage"

test_start "apiload_help_and_version_are_no_failure"
for option in -h --help; do
  apiload "$option"
  assert_equals "0 Usage: apiload URL [REQUESTS] [DELAY]" "${GOT%%$'\n'*}" "$option"
done
for option in -v --version; do
  apiload "$option"
  assert_equals "0 apiload version 0.0.1" "$GOT" "$option"
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

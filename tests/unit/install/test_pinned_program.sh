#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# A program with a repository of its own is installed from its release, when the
# file is the one whose SHA-256 this release of the dotfiles names. Nothing else
# is installed, and nothing is asked of the network for a program without one.
# curl is a stand-in; the archive, its digest and the checks are real.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pinned.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/bin" "$WORK/in"
source "$REPO_ROOT/tests/framework/trace_env.sh"
trace_copy "$REPO_ROOT/lib" "$WORK/lib" # with pins of its own
source "$WORK/lib/dot/install-go-helper.sh"
SYSTEM="$(_dot_helper_platform)"
URL="https://github.com/o/dot-x/releases/download/v1.2.3/dot-x-1.2.3-$SYSTEM.tar.gz"
printf 'the program\n' >"$WORK/in/dot-x"
tar -czf "$WORK/good.tar.gz" -C "$WORK/in" dot-x
SUM="$(_dot_sha256_file "$WORK/good.tar.gz")"
cat >"$WORK/bin/curl" <<'STUB'
#!/usr/bin/env bash
echo "${*: -1}" >>"$CALLS"
[[ -z "${CURL_RC:-}" ]] || exit "$CURL_RC"
while [[ $# -gt 0 ]]; do
  [[ "$1" == -o ]] && { cat "$ARCHIVE" >"$2"; break; }
  shift
done
STUB
chmod +x "${WORK:?}/bin/curl"

# install PINS ARCHIVE [VAR=value...]: sets RC and OUT; calls land in $WORK/calls.
install() {
  printf '%s\n' "$1" >"$WORK/lib/dot/programs.sha256"
  local archive="$2"
  shift 2
  : >"$WORK/calls"
  RC=0
  OUT="$(env PATH="$WORK/bin:$PATH" CALLS="$WORK/calls" ARCHIVE="$archive" TMPDIR="$WORK" \
    "$@" bash -c '
      source "$2/lib/dot/install-go-helper.sh"
      dot_install_pinned_program dot-x "$2/home/bin/dot-x"' _ "$REPO_ROOT" "$WORK" 2>&1)" || RC=$?
}

test_start "pinned_file_is_installed"
install "$SUM  $URL" "$WORK/good.tar.gz"
assert_equals "0:$URL" "$RC:$(cat "$WORK/calls")" "one download, of the named file"
assert_equals "the program" "$(cat "$WORK/home/bin/dot-x")" "and the program is there"
test_start "installed_program_can_be_started"
[[ -x "$WORK/home/bin/dot-x" ]]
assert_equals "0" "$?" "it may be run"

test_start "changed_file_is_refused"
printf 'another\n' >"$WORK/in/dot-x"
tar -czf "$WORK/bad.tar.gz" -C "$WORK/in" dot-x
install "$SUM  $URL" "$WORK/bad.tar.gz"
assert_equals "1:the program" "$RC:$(cat "$WORK/home/bin/dot-x")" "the one that was there stays"
assert_contains "checksum mismatch" "$OUT" "and it says why"

test_start "failed_download_is_said"
install "$SUM  $URL" "$WORK/good.tar.gz" CURL_RC=22
assert_equals "1:the program" "$RC:$(cat "$WORK/home/bin/dot-x")" "the one that was there stays"
assert_contains "could not be downloaded" "$OUT" "with the reason"

test_start "program_without_a_pin_asks_nothing"
install "# none yet" "$WORK/good.tar.gz"
assert_equals "2::" "$RC:$OUT:$(cat "$WORK/calls")" "no word and no download"

test_start "pin_of_another_system_does_not_count"
install "$SUM  ${URL/$SYSTEM/plan9-mips}" "$WORK/good.tar.gz"
assert_equals "2:" "$RC:$(cat "$WORK/calls")" "nothing is downloaded"

test_start "address_that_is_not_https_is_no_pin"
install "$SUM  ${URL/https/http}" "$WORK/good.tar.gz"
assert_equals "2:" "$RC:$(cat "$WORK/calls")" "nothing is downloaded"

test_start "archive_without_the_program_is_refused"
printf 'x\n' >"$WORK/readme"
tar -czf "$WORK/empty.tar.gz" -C "$WORK" readme
install "$(_dot_sha256_file "$WORK/empty.tar.gz")  $URL" "$WORK/empty.tar.gz"
assert_equals "1:the program" "$RC:$(cat "$WORK/home/bin/dot-x")" "the one that was there stays"
assert_contains "has no dot-x" "$OUT" "and it says so"

test_start "nothing_is_left_behind"
assert_equals "dot-x" "$(ls -A "$WORK/home/bin")" "beside the program is no other file"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

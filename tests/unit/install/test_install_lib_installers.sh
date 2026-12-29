#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# install/lib/installers.sh where a machine or a release is not as expected:
# no sudo, no checksum tool, another architecture, an archive with an unsafe
# path, a repeated one or no such binary. Each stops with its reason and
# installs nothing.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

WORK="$(mktemp -d -t dot-installers.XXXXXX)"
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
SYS="$(host_path_without "$WORK/sys" sudo sha256sum shasum curl id uname)"
REAL_SHA="$(command -v sha256sum || command -v shasum)"

# new_case: an empty bin directory, first on PATH before the system without
# sudo, checksum tools, curl, id and uname, and an empty TMPDIR.
CASES=0
new_case() {
  CASES=$((CASES + 1))
  BIN="$WORK/bin$CASES" TMP="$WORK/tmp$CASES"
  mkdir -p "$BIN" "$TMP"
}

# stub <name> <body>: a command in the case's bin.
stub() {
  printf '#!/usr/bin/env bash\n%s\n' "$2" >"$BIN/$1"
  chmod +x "$BIN/$1"
}

# lib FUNCTION ARGS...: call a library function; stdout in OUT, stderr in
# ERR, status in RC. $TOKEN, when set, is its GITHUB_TOKEN.
TOKEN=""
lib() {
  RC=0
  OUT="$(env -u GITHUB_TOKEN ${TOKEN:+"GITHUB_TOKEN=$TOKEN"} TMPDIR="$TMP" CURL_LOG="$WORK/curl.log" \
    PATH="$BIN:$SYS" bash -c 'source "$1/logging.sh"; source "$1/installers.sh"; shift; "$@"' _ \
    "$REPO_ROOT/install/lib" "$@" 2>"$WORK/err")" || RC=$?
  ERR="$(cat "$WORK/err")"
}

# ── the machine ─────────────────────────────────────────────────────────

test_start "sudo_only_when_it_is_needed"
new_case
stub id 'echo 0'
lib resolve_sudo
assert_equals "0|" "$RC|$OUT" "root needs none"
stub id 'echo 1000'
lib resolve_sudo
assert_equals "1" "$RC" "a user without sudo is stopped"
assert_contains "This script requires root privileges or sudo for system installs." "$ERR" "with the reason"
stub sudo 'exit 0'
lib resolve_sudo
assert_equals "0|sudo" "$RC|$OUT" "a user with it gets it"

test_start "the_checksum_tool"
new_case
printf 'abc' >"$WORK/abc"
lib sha256_file "$WORK/abc"
assert_equals "1" "$RC" "with neither tool the download is refused"
assert_contains "sha256sum or shasum is required for verified downloads." "$ERR" "with the reason"
stub shasum '[[ "$1 $2" == "-a 256" ]] && echo "from-shasum  $3"'
lib sha256_file "$WORK/abc"
assert_equals "0|from-shasum" "$RC|$OUT" "shasum serves where sha256sum is missing"
stub sha256sum 'echo "from-sha256sum  $1"'
lib sha256_file "$WORK/abc"
assert_equals "0|from-sha256sum" "$RC|$OUT" "sha256sum comes first"

test_start "the_architecture"
new_case
for pair in "amd64 x86_64" "x86_64 x86_64" "arm64 aarch64" "aarch64 aarch64"; do
  stub uname "echo ${pair% *}"
  lib resolve_arch
  assert_equals "0|${pair#* }" "$RC|$OUT" "${pair% *} is ${pair#* }"
done
stub uname 'echo riscv64'
lib resolve_arch
assert_equals "1" "$RC" "an architecture without a pin is refused"
assert_contains "Unsupported architecture: riscv64" "$ERR" "and named"

# ── the release API ─────────────────────────────────────────────────────

test_start "release_requests"
new_case
stub curl 'printf "%s\n" "$@" >"$CURL_LOG"; echo "{}"'
TOKEN=secret-token
lib github_release_json owner/repo v1.2.3
assert_equals "0|{}" "$RC|$OUT" "the release's JSON is printed"
assert_file_contains "$WORK/curl.log" "Authorization: Bearer secret-token" "GITHUB_TOKEN authorises the request"
assert_file_contains "$WORK/curl.log" "https://api.github.com/repos/owner/repo/releases/tags/v1.2.3" "for the tag"
lib github_release_json owner/repo
assert_file_contains "$WORK/curl.log" "https://api.github.com/repos/owner/repo/releases/latest" "or the latest release"
TOKEN=""

test_start "a_failed_install_leaves_nothing_behind"
new_case
ln -s "$REAL_SHA" "$BIN/${REAL_SHA##*/}"
stub curl 'exit 22'
lib install_from_tarball https://example.invalid/tool.tar.gz "" tool "$WORK/none" "$(printf '%064d' 0)"
assert_equals "22|" "$RC|$(ls -A "$TMP")" "a tarball that cannot be downloaded"
lib install_from_zip https://example.invalid/tool.zip "" "$WORK/none" "$(printf '%064d' 0)" tool
assert_equals "22|" "$RC|$(ls -A "$TMP")" "a zip that cannot be downloaded"
stub curl 'while [[ "$1" != -o ]]; do shift; done; echo tampered >"$2"'
lib install_from_tarball https://example.invalid/tool.tar.gz "" tool "$WORK/none" "$(printf '%064d' 0)"
assert_equals "1|" "$RC|$(ls -A "$TMP")" "a tarball that is not the pinned one"
assert_dir_not_exists "$WORK/none" "nothing is installed"

# ── the archive ─────────────────────────────────────────────────────────

# listing NAMES: a tar that lists NAMES (a printf format), which tar itself
# would not create on every system, as plain files.
listing() {
  printf '%s' "$1" >"$BIN/names"
  stub tar 'case "$1" in -tf) printf "$(cat "${0%/*}/names")\n" ;; *) echo "-rw-r--r-- x" ;; esac'
}

test_start "unsafe_archives_are_refused"
new_case
lib archive_paths_are_safe rar "$WORK/abc"
assert_equals "1" "$RC" "an unknown kind is refused"
assert_contains "Unsupported archive type: rar" "$ERR" "and named"
for entry in /etc/passwd ../up a/../../up a//b c:evil; do
  listing "ok\\n$entry"
  lib archive_paths_are_safe tar "$WORK/abc"
  assert_equals "1" "$RC" "$entry is refused"
  assert_contains "Archive contains unsafe path: $entry" "$ERR" "and named"
done
listing 'bad\001name'
lib archive_paths_are_safe tar "$WORK/abc"
assert_equals "1" "$RC" "a name with a control character is refused"
assert_contains "Archive contains control characters." "$ERR" "with the reason"
listing 'tool\n./tool'
lib archive_paths_are_safe tar "$WORK/abc"
assert_equals "1" "$RC" "one path twice is refused, whatever its spelling"
assert_contains "Archive contains duplicate paths" "$ERR" "with the reason"
listing 'dir/\ndir/tool'
lib archive_paths_are_safe tar "$WORK/abc"
assert_equals "0|" "$RC|$ERR" "a plain archive is accepted"

# serve FILE: curl downloads FILE, but no checksum file, and PIN is its
# checksum.
serve() {
  stub curl "while [[ \$# -gt 0 ]]; do
  case \"\$1\" in -o) out=\"\$2\"; shift ;; *.sha256) exit 22 ;; esac
  shift
done
cp '$1' \"\$out\""
  if [[ "${REAL_SHA##*/}" == shasum ]]; then
    PIN="$("$REAL_SHA" -a 256 "$1" | awk '{print $1}')"
  else
    PIN="$("$REAL_SHA" "$1" | awk '{print $1}')"
  fi
}

test_start "a_tarball_with_the_binary_in_a_directory"
new_case
ln -s "$REAL_SHA" "$BIN/${REAL_SHA##*/}"
mkdir -p "$WORK/pkg/tool-1.0"
printf '#!/bin/sh\necho hi\n' >"$WORK/pkg/tool-1.0/tool"
chmod +x "$WORK/pkg/tool-1.0/tool"
tar -czf "$WORK/tool.tar.gz" -C "$WORK/pkg" tool-1.0
serve "$WORK/tool.tar.gz"
lib install_from_tarball https://example.invalid/tool.tar.gz https://example.invalid/tool.tar.gz.sha256 \
  tool "$WORK/dest" "$PIN"
assert_equals "0" "$RC" "it is found and installed, though the release has no checksum file"
assert_equals "hi" "$("$WORK/dest/tool")" "and runs"
assert_equals "" "$(ls -A "$TMP")" "nothing is left behind"

test_start "a_tarball_without_the_binary"
lib install_from_tarball https://example.invalid/tool.tar.gz "" other "$WORK/dest" "$PIN"
assert_equals "1" "$RC" "the install fails"
assert_contains "Expected binary other not found in archive." "$ERR" "and names what is missing"
assert_file_not_exists "$WORK/dest/other" "nothing is installed"
assert_equals "" "$(ls -A "$TMP")" "nor left behind"

test_start "a_zip_without_one_of_the_binaries"
if command -v zip >/dev/null 2>&1 && command -v unzip >/dev/null 2>&1 && command -v zipinfo >/dev/null 2>&1; then
  (cd "$WORK/pkg/tool-1.0" && zip -q "$WORK/tool.zip" tool)
  serve "$WORK/tool.zip"
  lib install_from_zip https://example.invalid/tool.zip "" "$WORK/zipdest" "$PIN" tool other
  assert_equals "0" "$RC" "the install goes on"
  assert_equals "hi" "$("$WORK/zipdest/tool")" "with the binary that is there"
  assert_contains "[WARN] other not found in zip archive." "$ERR" "and warns about the other"
else
  echo "  SKIP: zip, unzip or zipinfo is not installed"
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ $TESTS_FAILED -eq 0 ]]

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/release/build-go-helpers.sh (P1.11). What installs its
# archives is tested in tests/unit/install/test_go_helper_release_binary.sh.
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

BUILD_SCRIPT="$REPO_ROOT/tools/release/build-go-helpers.sh"
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/go-helpers-test.XXXXXX")" && pwd)"
trap 'rm -rf "$WORK"' EXIT
export TMPDIR="$WORK"

test_start "build_go_helpers_help_and_validation"
out="$(bash "$BUILD_SCRIPT" --help 2>&1)"
assert_equals 0 $? "--help exits 0"
assert_contains "--targets" "$out" "help documents --targets"

rc=0
bash "$BUILD_SCRIPT" >/dev/null 2>&1 || rc=$?
assert_equals 2 "$rc" "missing --version exits 2"

rc=0
bash "$BUILD_SCRIPT" --bogus >/dev/null 2>&1 || rc=$?
assert_equals 2 "$rc" "unknown flag exits 2"

# Missing go binary on PATH fails cleanly with exit 1
mkdir -p "$WORK/nogo"
for t in bash uname dirname mkdir rm; do
  ln -sf "$(command -v "$t")" "$WORK/nogo/$t"
done
rc=0
PATH="$WORK/nogo" /bin/bash "$BUILD_SCRIPT" --version 0.2.571 --output "$WORK/dist" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "missing go toolchain exits 1"

# With a stub go that writes what it was asked to build: no compiler runs.
# Its modules: one with a licence, one that states its licence in its README.
mkdir -p "$WORK/gobin" "$WORK/mod/licensed" "$WORK/mod/readme" "$WORK/mod/silent" "$WORK/goroot"
echo "Go terms" >"$WORK/goroot/LICENSE"
echo "terms of licensed" >"$WORK/mod/licensed/LICENSE.txt"
printf 'readme\n\n## License\n\nMIT\n' >"$WORK/mod/readme/README.md"
echo "says nothing" >"$WORK/mod/silent/README.md"
export MODULES="$WORK/mod"
cat >"$WORK/gobin/go" <<'SH'
#!/usr/bin/env bash
[[ "${GO_FAILS:-}" != "${PWD##*/}" ]] || { echo "compile error" >&2; exit 1; }
case "$1" in
  env) printf '%s\n' "${MODULES%/mod}/goroot"; exit ;;
  list)
    printf 'example.com/licensed@v1.0.0 %s\n\n' "$MODULES/licensed"
    [[ "$GOOS" != windows ]] || printf 'example.com/readme@v0.1.0 %s\n' "$MODULES/readme"
    [[ -z "${GO_SILENT:-}" ]] || printf 'example.com/silent@v0.1.0 %s\n' "$MODULES/silent"
    exit
    ;;
esac
args="$*"
while [[ "$1" != -o ]]; do shift; done
printf '%s %s/%s cgo=%s %s\n' "${PWD##*/}" "$GOOS" "$GOARCH" "$CGO_ENABLED" "${args%% -o *}" >"$2"
SH
chmod +x "$WORK/gobin/go"
# go_build DIR ARGS...: build into DIR; sets rc and out.
go_build() {
  local dir="$1"
  shift
  rc=0
  out="$(PATH="$WORK/gobin:$PATH" bash "$BUILD_SCRIPT" --version 1.2.3 --output "$dir" "$@" 2>&1)" || rc=$?
}

test_start "build_go_helpers_makes_an_archive_per_target"
go_build "$WORK/dist" --targets "linux/amd64 darwin/arm64"
assert_equals "0" "$rc" "both targets build"
assert_equals "built $WORK/dist/dot-helpers-1.2.3-linux-amd64.tar.gz
built $WORK/dist/dot-helpers-1.2.3-darwin-arm64.tar.gz" "$out" "and are named"
mkdir -p "$WORK/unpacked"
tar -xzf "$WORK/dist/dot-helpers-1.2.3-darwin-arm64.tar.gz" -C "$WORK/unpacked"
assert_equals "LICENSE-APACHE LICENSE-MIT SOURCES THIRD-PARTY-LICENSES.txt dot-ai-tui dot-mcp dot-policy dot-ui" \
  "$(LC_ALL=C ls "$WORK/unpacked" | paste -sd' ' -)" "an archive has the four helpers their licences and SOURCES"
assert_equals "dot-mcp darwin/arm64 cgo=0 build -trimpath -ldflags=-s -w -X main.version=1.2.3" "$(cat "$WORK/unpacked/dot-mcp")" \
  "each built from its own module for that target and version"
assert_true '[[ -x "$WORK/unpacked/dot-ui" ]]' "and executable"

test_start "build_go_helpers_records_what_it_built"
assert_equals "dot-ui dot-ai-tui dot-mcp dot-policy" "$(awk '{ print $2 }' "$WORK/unpacked/SOURCES" | paste -sd' ' -)" "a digest for each helper"
source "$REPO_ROOT/lib/dot/install-go-helper.sh"
assert_equals "$(dot_go_source_digest "$REPO_ROOT/defaults/dot_local/share/dot-mcp")" \
  "$(awk '$2 == "dot-mcp" { print $1 }' "$WORK/unpacked/SOURCES")" "of its source"
cp -R "$REPO_ROOT/defaults/dot_local/share/dot-mcp" "$WORK/mcp-copy"
rm "$WORK"/mcp-copy/*_test.go
assert_equals "$(awk '$2 == "dot-mcp" { print $1 }' "$WORK/unpacked/SOURCES")" "$(dot_go_source_digest "$WORK/mcp-copy")" \
  "which an apply, leaving the tests out, deploys unchanged"
echo "// edited" >>"$WORK/mcp-copy/main.go"
assert_not_equals "$(awk '$2 == "dot-mcp" { print $1 }' "$WORK/unpacked/SOURCES")" "$(dot_go_source_digest "$WORK/mcp-copy")" \
  "and an edit changes"

test_start "build_go_helpers_for_windows"
go_build "$WORK/win" --targets windows/arm64
assert_equals "0" "$rc" "the target builds"
mkdir -p "$WORK/unpacked-win"
tar -xzf "$WORK/win/dot-helpers-1.2.3-windows-arm64.tar.gz" -C "$WORK/unpacked-win"
assert_equals "dot-ai-tui.exe dot-mcp.exe dot-policy.exe dot-ui.exe" "$(cd "$WORK/unpacked-win" && ls dot-* | paste -sd' ' -)" \
  "its programs are named .exe, in the same layout"
assert_equals "dot-ui windows/arm64 cgo=0 build -trimpath -ldflags=-s -w -X main.version=1.2.3" "$(cat "$WORK/unpacked-win/dot-ui.exe")" \
  "and are built for Windows"

test_start "build_go_helpers_carries_the_terms_of_what_is_linked"
assert_true 'cmp -s "$REPO_ROOT/LICENSE-MIT" "$WORK/unpacked/LICENSE-MIT"' "this project's licence, whole"
notices="$WORK/unpacked/THIRD-PARTY-LICENSES.txt"
assert_equals "1" "$(grep -c '^Go terms$' "$notices")" "the Go standard library's"
assert_equals "1" "$(grep -c '^terms of licensed$' "$notices")" "a module's, once, though four programs link it"
assert_equals "0" "$(grep -c 'example.com/readme' "$notices")" "and none of a module only Windows links"
assert_equals "1" "$(grep -c '^MIT$' "$WORK/unpacked-win/THIRD-PARTY-LICENSES.txt")" "a module without a licence file gives its README's"
GO_SILENT=1 go_build "$WORK/silent" --targets linux/amd64
assert_equals "1" "$rc" "a module that states no terms stops the build"
assert_contains "no licence text in example.com/silent@v0.1.0" "$out" "and is named"
assert_equals "" "$(ls "$WORK/silent")" "with no archive written"

test_start "build_go_helpers_default_targets"
go_build "$WORK/all"
assert_equals "0" "$rc" "every target builds"
targets="darwin-amd64 darwin-arm64 linux-amd64 linux-arm64 windows-amd64 windows-arm64"
assert_equals "$targets" "$(cd "$WORK/all" && ls ./*.tar.gz | sed 's/.*1\.2\.3-//; s/\.tar\.gz//' | paste -sd' ' -)" "an archive for each system and processor"
assert_equals "6" "$(wc -l <"$WORK/all/dot-helpers-1.2.3.SHA256SUMS" | tr -d ' ')" "each with a checksum"
for target in $targets; do
  assert_contains "${target/-//}" "$(bash "$BUILD_SCRIPT" --help)" "--help names ${target/-//}"
done

test_start "build_go_helpers_checksums"
sums() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }
assert_equals "2" "$(wc -l <"$WORK/dist/dot-helpers-1.2.3.SHA256SUMS" | tr -d ' ')" "one for each archive"
assert_true '(cd "$WORK/dist" && sums -c dot-helpers-1.2.3.SHA256SUMS >/dev/null 2>&1)' "that verify where the files are"

test_start "build_go_helpers_is_reproducible"
sha="$(command -v sha256sum || command -v shasum)"
[[ "$sha" != *shasum ]] || sha="$sha -a 256"
printf '#!/bin/sh\necho "shasum $*" >>"%s"\nshift 2\nexec %s "$@"\n' "$WORK/shasum.log" "$sha" >"$WORK/gobin/shasum"
chmod +x "$WORK/gobin/shasum"
rc=0
(umask 077 && PATH="$WORK/gobin:$(path_without "$WORK/no-sha256sum" sha256sum go shasum)" \
  bash "$BUILD_SCRIPT" --version 1.2.3 --output "$WORK/again" --targets linux/amd64 >/dev/null 2>&1) || rc=$?
assert_equals "0" "$rc" "a second build succeeds"
assert_true 'cmp -s "$WORK/dist/dot-helpers-1.2.3-linux-amd64.tar.gz" "$WORK/again/dot-helpers-1.2.3-linux-amd64.tar.gz"' \
  "the same input gives the same archive, whatever the umask"
assert_equals "shasum -a 256 dot-helpers-1.2.3-linux-amd64.tar.gz" "$(tail -n 1 "$WORK/shasum.log")" "macOS makes the checksums with shasum"

test_start "build_go_helpers_stops_at_a_failed_build"
rc=0
GO_FAILS=dot-mcp go_build "$WORK/failed" --targets linux/amd64
assert_equals "1" "$rc" "a helper that does not compile fails the command"
assert_contains "compile error" "$out" "with the compiler's message"
assert_equals "" "$(ls "$WORK/failed")" "and leaves no archive"

assert_equals "" "$(find "$WORK" -maxdepth 1 -name 'dot-helpers-build.*')" "no build, good or failed, leaves its work folder"

test_start "build_go_helpers_needs_every_module"
mkdir -p "$WORK/tree/tools" "$WORK/tree/defaults/dot_local/share/dot-ui"
ln -s "$REPO_ROOT/tools/release" "$WORK/tree/tools/release"
ln -s "$REPO_ROOT/lib" "$WORK/tree/lib"
: >"$WORK/tree/defaults/dot_local/share/dot-ui/go.mod"
rc=0
out="$(cd "$WORK/tree" && PATH="$WORK/gobin:$PATH" bash tools/release/build-go-helpers.sh --version 1.2.3 --targets linux/amd64 2>&1)" || rc=$?
assert_equals "1" "$rc" "a tree without one of the helpers fails"
assert_contains "missing Go module: $WORK/tree/defaults/dot_local/share/dot-ai-tui" "$out" "and names it"

print_summary

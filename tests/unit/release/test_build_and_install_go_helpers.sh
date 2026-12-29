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
# A stub cargo and rustc: the same for dot-ui, which is Rust. Its crates: one
# that is linked in, with one of its own, and one for its tests.
mkdir -p "$WORK/mod/crate" "$WORK/mod/inner" "$WORK/mod/for-tests" "$WORK/rust/share/doc/rust"
echo "terms of crate" >"$WORK/mod/crate/LICENSE-MIT"
echo "terms of inner" >"$WORK/mod/inner/NOTICE"
echo "terms of the Rust library" >"$WORK/rust/share/doc/rust/COPYRIGHT-library.html"
printf '#!/bin/sh\necho "%s"\n' "$WORK/rust" >"$WORK/gobin/rustc"
cat >"$WORK/gobin/cargo" <<'SH'
#!/usr/bin/env bash
[[ "${RUST_FAILS:-}" != "${PWD##*/}" ]] || { echo "error: aborting" >&2; exit 1; }
if [[ "$1" == metadata ]]; then
  package() { printf '{"id": "%s", "name": "%s", "version": "%s", "manifest_path": "%s/Cargo.toml"}' "$1" "$1" "$2" "$MODULES/$1"; }
  need() { printf '{"pkg": "%s", "dep_kinds": [{"kind": %s}]}' "$1" "$2"; }
  printf '{"packages": [%s, %s, %s, %s], ' "$(package it 0.0.0)" "$(package crate 1.0.0)" "$(package inner 2.0.0)" "$(package for-tests 3.0.0)"
  printf '"resolve": {"root": "it", "nodes": [{"id": "it", "deps": [%s, %s]}, ' "$(need crate null)" "$(need for-tests '"dev"')"
  printf '{"id": "crate", "deps": [%s]}, {"id": "inner", "deps": []}, {"id": "for-tests", "deps": []}]}}\n' "$(need inner null)"
  exit
fi
for target; do :; done
mkdir -p "$CARGO_TARGET_DIR/$target/release"
printf '%s %s version=%s wrapper=%s %s\n' "${PWD##*/}" "$*" "$DOT_VERSION" "$RUSTC_WRAPPER" "$RUSTFLAGS" >"$CARGO_TARGET_DIR/$target/release/${PWD##*/}"
SH
printf '#!/bin/sh\n[ "$1" = -s ] && echo "${SYSTEM:-Darwin}" || exec /usr/bin/uname "$@"\n' >"$WORK/gobin/uname"
chmod +x "${WORK:?}"/gobin/*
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
assert_equals "LICENSE-APACHE LICENSE-MIT RUST-LIBRARY-LICENSES.html SOURCES THIRD-PARTY-LICENSES.txt dot-ai-tui dot-mcp dot-policy dot-ui" \
  "$(LC_ALL=C ls "$WORK/unpacked" | paste -sd' ' -)" "an archive has the four helpers their licences and SOURCES"
assert_equals "dot-mcp darwin/arm64 cgo=0 build -trimpath -ldflags=-s -w -X main.version=1.2.3" "$(cat "$WORK/unpacked/dot-mcp")" \
  "each built from its own module for that target and version"
assert_true '[[ -x "$WORK/unpacked/dot-ui" ]]' "and executable"
rust="$(cat "$WORK/unpacked/dot-ui")"
assert_contains "dot-ui build --quiet --release --locked --target aarch64-apple-darwin version=1.2.3 wrapper= " "$rust" "a Rust one by cargo, for the same"
assert_contains "--remap-path-prefix=$REPO_ROOT/defaults/dot_local/share/dot-ui=/dot" "$rust" "without the folder it was built in"
assert_false "[[ '$rust' == *linker* ]]" "with Apple's linker"
mkdir -p "$WORK/unpacked-linux"
tar -xzf "$WORK/dist/dot-helpers-1.2.3-linux-amd64.tar.gz" -C "$WORK/unpacked-linux"
rust="$(cat "$WORK/unpacked-linux/dot-ui")"
assert_contains "--target x86_64-unknown-linux-musl" "$rust" "a static one for Linux"
assert_contains "-Clinker=rust-lld -Clinker-flavor=ld.lld -Clink-self-contained=yes" "$rust" "with Rust's own linker"

test_start "build_go_helpers_for_macos_needs_a_mac"
SYSTEM=Linux go_build "$WORK/no-mac" --targets "linux/amd64 darwin/arm64"
assert_equals "1" "$rc" "elsewhere it stops"
assert_contains "darwin/arm64 needs a Mac" "$out" "and says why"
assert_equals "" "$(ls "$WORK/no-mac")" "before it builds anything"

test_start "build_go_helpers_records_what_it_built"
assert_equals "dot-ui dot-ai-tui dot-mcp dot-policy" "$(awk '{ print $2 }' "$WORK/unpacked/SOURCES" | paste -sd' ' -)" "a digest for each helper"
source "$REPO_ROOT/lib/dot/install-go-helper.sh"
assert_equals "$(dot_helper_source_digest "$REPO_ROOT/defaults/dot_local/share/dot-mcp")" \
  "$(awk '$2 == "dot-mcp" { print $1 }' "$WORK/unpacked/SOURCES")" "of its source"
cp -R "$REPO_ROOT/defaults/dot_local/share/dot-mcp" "$WORK/mcp-copy"
rm "$WORK"/mcp-copy/*_test.go
assert_equals "$(awk '$2 == "dot-mcp" { print $1 }' "$WORK/unpacked/SOURCES")" "$(dot_helper_source_digest "$WORK/mcp-copy")" \
  "which an apply, leaving the tests out, deploys unchanged"
echo "// edited" >>"$WORK/mcp-copy/main.go"
assert_not_equals "$(awk '$2 == "dot-mcp" { print $1 }' "$WORK/unpacked/SOURCES")" "$(dot_helper_source_digest "$WORK/mcp-copy")" \
  "and an edit changes"

test_start "build_go_helpers_for_windows"
go_build "$WORK/win" --targets windows/arm64
assert_equals "0" "$rc" "the target builds"
mkdir -p "$WORK/unpacked-win"
tar -xzf "$WORK/win/dot-helpers-1.2.3-windows-arm64.tar.gz" -C "$WORK/unpacked-win"
assert_equals "LICENSE-APACHE LICENSE-MIT SOURCES THIRD-PARTY-LICENSES.txt dot-mcp.exe dot-policy.exe" \
  "$(LC_ALL=C ls "$WORK/unpacked-win" | paste -sd' ' -)" "only the two programs that run there, named .exe"
assert_equals "dot-mcp windows/arm64 cgo=0 build -trimpath -ldflags=-s -w -X main.version=1.2.3" "$(cat "$WORK/unpacked-win/dot-mcp.exe")" \
  "and are built for Windows"

test_start "build_go_helpers_carries_the_terms_of_what_is_linked"
assert_true 'cmp -s "$REPO_ROOT/LICENSE-MIT" "$WORK/unpacked/LICENSE-MIT"' "this project's licence, whole"
notices="$WORK/unpacked/THIRD-PARTY-LICENSES.txt"
assert_equals "1" "$(grep -c '^Go terms$' "$notices")" "the Go standard library's"
assert_equals "1" "$(grep -c '^terms of licensed$' "$notices")" "a module's, once, though three programs link it"
assert_equals "1 1" "$(grep -c '^terms of crate$' "$notices") $(grep -c '^terms of inner$' "$notices")" "a crate's, and those of what it needs"
assert_equals "0" "$(grep -c 'for-tests' "$notices")" "but none of a crate only the tests use"
assert_equals "terms of the Rust library" "$(cat "$WORK/unpacked/RUST-LIBRARY-LICENSES.html")" "and those of Rust's library"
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
mkdir "$WORK/joined"
cp "$WORK"/dist/*.tar.gz "$WORK"/win/*.tar.gz "$WORK/joined/"
rc=0
PATH="$WORK/nogo:/usr/bin:/bin" bash "$BUILD_SCRIPT" --version 1.2.3 --output "$WORK/joined" --checksums || rc=$?
assert_equals "0 3" "$rc $(wc -l <"$WORK/joined/dot-helpers-1.2.3.SHA256SUMS" | tr -d ' ')" "--checksums makes one file for archives of several computers"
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

RUST_FAILS=dot-ui go_build "$WORK/failed-rust" --targets linux/amd64
assert_equals "1:" "$rc:$(ls "$WORK/failed-rust")" "nor does one that cargo cannot compile"

test_start "build_go_helpers_needs_every_program"
mkdir -p "$WORK/tree/tools" "$WORK/tree/defaults/dot_local/share/dot-ui"
ln -s "$REPO_ROOT/tools/release" "$WORK/tree/tools/release"
ln -s "$REPO_ROOT/lib" "$WORK/tree/lib"
: >"$WORK/tree/defaults/dot_local/share/dot-ui/go.mod"
rc=0
out="$(cd "$WORK/tree" && PATH="$WORK/gobin:$PATH" bash tools/release/build-go-helpers.sh --version 1.2.3 --targets linux/amd64 2>&1)" || rc=$?
assert_equals "1" "$rc" "a tree without one of the helpers fails"
assert_contains "no source of a program: $WORK/tree/defaults/dot_local/share/dot-ai-tui" "$out" "and names it"

print_summary

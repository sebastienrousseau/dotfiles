#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/release/build-go-helpers.sh and lib/dot/install-go-helper.sh
# (P1.11 + P1.16).
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

BUILD_SCRIPT="$REPO_ROOT/tools/release/build-go-helpers.sh"
INSTALL_LIB="$REPO_ROOT/lib/dot/install-go-helper.sh"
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
assert_equals "LICENSE-APACHE LICENSE-MIT THIRD-PARTY-LICENSES.txt dot-ai-tui dot-mcp dot-policy dot-ui" \
  "$(LC_ALL=C ls "$WORK/unpacked" | paste -sd' ' -)" "an archive has the four helpers and their licences"
assert_equals "dot-mcp darwin/arm64 cgo=0 build -trimpath -ldflags=-s -w -X main.version=1.2.3" "$(cat "$WORK/unpacked/dot-mcp")" \
  "each built from its own module for that target and version"
assert_true '[[ -x "$WORK/unpacked/dot-ui" ]]' "and executable"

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
printf '#!/bin/sh\necho "shasum $*" >>"%s"\n' "$WORK/shasum.log" >"$WORK/gobin/shasum"
chmod +x "$WORK/gobin/shasum"
rc=0
PATH="$WORK/gobin:$(path_without "$WORK/no-sha256sum" sha256sum go shasum)" \
  bash "$BUILD_SCRIPT" --version 1.2.3 --output "$WORK/again" --targets linux/amd64 >/dev/null 2>&1 || rc=$?
assert_equals "0" "$rc" "a second build succeeds"
assert_true 'cmp -s "$WORK/dist/dot-helpers-1.2.3-linux-amd64.tar.gz" "$WORK/again/dot-helpers-1.2.3-linux-amd64.tar.gz"' \
  "the same input gives the same archive"
assert_equals "shasum -a 256 dot-helpers-1.2.3-linux-amd64.tar.gz" "$(cat "$WORK/shasum.log")" "macOS makes the checksums with shasum"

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
: >"$WORK/tree/defaults/dot_local/share/dot-ui/go.mod"
rc=0
out="$(cd "$WORK/tree" && PATH="$WORK/gobin:$PATH" bash tools/release/build-go-helpers.sh --version 1.2.3 --targets linux/amd64 2>&1)" || rc=$?
assert_equals "1" "$rc" "a tree without one of the helpers fails"
assert_contains "missing Go module: $WORK/tree/defaults/dot_local/share/dot-ai-tui" "$out" "and names it"

test_start "install_prebuilt_respects_source_override_and_installs_verified_archive"
source "$INSTALL_LIB"

# DOT_BUILD_FROM_SOURCE=1 must skip pre-built download immediately.
rc=0
DOT_BUILD_FROM_SOURCE=1 dot_install_prebuilt_go_helper "dot-ui" "0.2.571" "$WORK/out/dot-ui" || rc=$?
assert_equals 1 "$rc" "DOT_BUILD_FROM_SOURCE=1 forces source build"
assert_file_not_exists "$WORK/out/dot-ui" "no binary written when source override set"

# dev version or empty args must return 1
rc=0
dot_install_prebuilt_go_helper "dot-ui" "dev" "$WORK/out/dot-ui" || rc=$?
assert_equals 1 "$rc" "dev version skips pre-built download"

# Build a synthetic verified tarball and stub curl + cosign to test happy path + tamper fail-closed.
mkdir -p "$WORK/pkg" "$WORK/stubs"
printf '#!/usr/bin/env bash\necho "dot-ui 0.2.571"\n' >"$WORK/pkg/dot-ui"
chmod 0755 "$WORK/pkg/dot-ui"
tar -czf "$WORK/archive.tar.gz" -C "$WORK/pkg" dot-ui
printf 'not-a-tarball' >"$WORK/bad.tar.gz"
printf 'other\n' >"$WORK/pkg/other"
tar -czf "$WORK/wrong.tar.gz" -C "$WORK/pkg" other

for t in bash uname tar gzip chmod mkdir dirname mv mktemp rm wc tr cp; do
  p="$(command -v "$t")"
  ln -sf "$p" "$WORK/stubs/$t"
done
cat >"$WORK/stubs/curl" <<SH
#!/usr/bin/env bash
out=""
while [[ \$# -gt 0 ]]; do
  case "\$1" in
    -o) out="\$2"; shift 2 ;;
    *) shift ;;
  esac
done
cp "\${ARCHIVE_SRC:-$WORK/archive.tar.gz}" "\$out"
SH
cat >"$WORK/stubs/cosign" <<'SH'
#!/usr/bin/env bash
exit "${COSIGN_RC:-0}"
SH
chmod +x "$WORK/stubs/curl" "$WORK/stubs/cosign"

# Tampered bundle fails closed
rc=0
COSIGN_RC=1 PATH="$WORK/stubs" dot_install_prebuilt_go_helper "dot-ui" "0.2.571" "$WORK/out/dot-ui-bad" || rc=$?
assert_equals 1 "$rc" "tampered Sigstore bundle fails closed"
assert_file_not_exists "$WORK/out/dot-ui-bad" "unverified binary is not installed"

# Corrupt tarball fails closed
rc=0
COSIGN_RC=0 ARCHIVE_SRC="$WORK/bad.tar.gz" PATH="$WORK/stubs" dot_install_prebuilt_go_helper "dot-ui" "0.2.571" "$WORK/out/dot-ui-corrupt" || rc=$?
assert_equals 1 "$rc" "corrupt tarball returns 1"

# Tarball missing expected binary fails closed
rc=0
COSIGN_RC=0 ARCHIVE_SRC="$WORK/wrong.tar.gz" PATH="$WORK/stubs" dot_install_prebuilt_go_helper "dot-ui" "0.2.571" "$WORK/out/dot-ui-missing" || rc=$?
assert_equals 1 "$rc" "tarball without expected binary returns 1"

# Unsupported OS/arch in _dot_helper_platform returns 1
mkdir -p "$WORK/bad-os" "$WORK/bad-arch"
printf '#!/usr/bin/env bash\necho FreeBSD\n' >"$WORK/bad-os/uname"
printf '#!/usr/bin/env bash\nif [[ "$1" == "-s" ]]; then echo Linux; else echo s390x; fi\n' >"$WORK/bad-arch/uname"
chmod +x "$WORK/bad-os/uname" "$WORK/bad-arch/uname"
rc=0
PATH="$WORK/bad-os:$WORK/stubs" dot_install_prebuilt_go_helper "dot-ui" "0.2.571" "$WORK/out/dot-ui-os" || rc=$?
assert_equals 1 "$rc" "unsupported OS returns 1"
printf '#!/usr/bin/env bash\nif [[ "$1" == "-s" ]]; then echo MINGW64_NT-10.0; else echo x86_64; fi\n' >"$WORK/bad-os/uname"
rc=0
PATH="$WORK/bad-os:$WORK/stubs" dot_install_prebuilt_go_helper "dot-ui" "0.2.571" "$WORK/out/dot-ui-win" || rc=$?
assert_equals 1 "$rc" "nor does bash on Windows get one: the archive's programs have other names there"
for system in "Linux aarch64 linux-arm64" "Darwin arm64 darwin-arm64" "Darwin x86_64 darwin-amd64"; do
  read -r os arch plat <<<"$system"
  printf '#!/usr/bin/env bash\nif [[ "$1" == "-s" ]]; then echo %s; else echo %s; fi\n' "$os" "$arch" >"$WORK/bad-os/uname"
  assert_equals "$plat" "$(PATH="$WORK/bad-os:$PATH" _dot_helper_platform)" "$os on $arch takes the $plat archive"
done
rc=0
PATH="$WORK/bad-arch:$WORK/stubs" dot_install_prebuilt_go_helper "dot-ui" "0.2.571" "$WORK/out/dot-ui-arch" || rc=$?
assert_equals 1 "$rc" "unsupported arch returns 1"

# Valid bundle installs atomically and executes
COSIGN_RC=0 PATH="$WORK/stubs" dot_install_prebuilt_go_helper "dot-ui" "0.2.571" "$WORK/out/dot-ui-ok"
assert_equals 0 $? "verified pre-built helper installs cleanly"
assert_file_exists "$WORK/out/dot-ui-ok" "binary placed at destination"
assert_equals "dot-ui 0.2.571" "$("$WORK/out/dot-ui-ok")" "installed binary executes"

print_summary

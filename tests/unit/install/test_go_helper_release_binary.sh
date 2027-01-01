#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# An apply takes dot's compiled helpers from the release's signed archive, with or
# without a compiler, and otherwise says why it compiles one or leaves it out. It used
# to skip them all on a machine without Go, though a binary was published, and
# to compile without a word where the archive could not be checked.
#
# The apply script is the shipped one, rendered by chezmoi. curl, mise, cosign
# and go are stand-ins; the archive, its digests and the checks are real.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"
source "$SCRIPT_DIR/../../framework/module_fixture.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/go-release-binary.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/cz" "$WORK/archive" "$WORK/curl" "$WORK/mise" "$WORK/cosign" "$WORK/go" "$WORK/cargo"
dot_fixture_basebin "$WORK/base"
for tool in tar gzip find sha256sum shasum; do
  ! command -v "$tool" >/dev/null || ln -sf "$(command -v "$tool")" "$WORK/base/$tool"
done
printf '[data]\ndotfiles_version = "9.9.9"\n' >"$WORK/cz/chezmoi.toml"
# What is tested is the archive of the dotfiles' own release, so the list of the
# programs that come from their own repositories is empty here.
trace_copy "$REPO_ROOT/lib" "$WORK/unpinned"
: >"$WORK/unpinned/dot/programs.sha256"
render() {
  env -i HOME="$WORK/cz" PATH="$PATH" chezmoi --config "$WORK/cz/chezmoi.toml" \
    --source "$REPO_ROOT/defaults" --persistent-state "$WORK/cz/state" execute-template <"$REPO_ROOT/defaults/$1" |
    sed "s#^DOT_HELPER_LIB=.*#DOT_HELPER_LIB=$WORK/unpinned/dot/install-go-helper.sh#"
}
render run_onchange_24-build-dot-ui.sh.tmpl >"$WORK/ui.sh"
render run_onchange_25-build-dot-ai.sh.tmpl >"$WORK/ai.sh"
render run_onchange_26-build-dot-mcp.sh.tmpl >"$WORK/mcp.sh"
render run_onchange_27-build-dot-policy.sh.tmpl >"$WORK/policy.sh"
HELPERS="dot-ui dot-ai dot-mcp dot-policy"

# The deployed source, and a release archive built from the same source.
SOURCE_HOME="$WORK/deployed"
for name in $HELPERS; do
  mkdir -p "$SOURCE_HOME/.local/share/$name"
  case "$name" in
    dot-ui | dot-ai)
      mkdir "$SOURCE_HOME/.local/share/$name/src"
      : >"$SOURCE_HOME/.local/share/$name/Cargo.toml"
      printf 'fn main() { draw() }\n' >"$SOURCE_HOME/.local/share/$name/src/main.rs"
      ;;
    *) printf 'package main // %s\n' "$name" >"$SOURCE_HOME/.local/share/$name/main.go" ;;
  esac
  printf 'signed %s\n' "$name" >"$WORK/archive/$name"
done
source "$REPO_ROOT/lib/dot/install-go-helper.sh"
for name in $HELPERS; do
  printf '%s  %s\n' "$(dot_helper_source_digest "$SOURCE_HOME/.local/share/$name")" "$name"
done >"$WORK/archive/SOURCES"
tar -czf "$WORK/release.tar.gz" -C "$WORK/archive" .
ASSET="dot-helpers-9.9.9-$(_dot_helper_platform).tar.gz"

cat >"$WORK/curl/curl" <<'STUB'
#!/usr/bin/env bash
echo "curl ${*: -1}" >>"$CALLS"
[[ -z "${CURL_RC:-}" ]] || exit "$CURL_RC"
while [[ $# -gt 0 ]]; do
  [[ "$1" == -o ]] && { cat "$ARCHIVE" >"$2"; break; }
  shift
done
STUB
# mise lock records the attested digest, and only an attested one's provenance.
cat >"$WORK/mise/mise" <<'STUB'
#!/usr/bin/env bash
echo "mise $1" >>"$CALLS"
{
  printf '[tools."github:o/r"."platforms.x"]\nchecksum = "sha256:%s"\n' "$ATTESTED"
  printf 'url = "https://github.com/o/r/releases/download/v9.9.9/%s"\n' "$ASSET"
  [[ -n "${UNATTESTED:-}" ]] || printf 'provenance = "github-attestations"\n'
} >"$MISE_CONFIG_DIR/mise.lock"
STUB
printf '#!/usr/bin/env bash\necho "cosign $*" >>"$CALLS"\nexit "${COSIGN_RC:-0}"\n' >"$WORK/cosign/cosign"
cat >"$WORK/go/go" <<'STUB'
#!/usr/bin/env bash
echo go >>"$CALLS"
while [[ $# -gt 0 ]]; do
  [[ "$1" == -o ]] && { echo compiled >"$2"; break; }
  shift
done
STUB
cat >"$WORK/cargo/cargo" <<'STUB'
#!/usr/bin/env bash
echo cargo >>"$CALLS"
mkdir -p "$CARGO_TARGET_DIR/release"
echo compiled >"$CARGO_TARGET_DIR/release/${PWD##*/}"
STUB
chmod +x "${WORK:?}"/{curl/curl,mise/mise,cosign/cosign,go/go,cargo/cargo}

# apply SCRIPT TOOLS [VAR=value...]: run a rendered script in $H with the named
# stand-ins on PATH. Sets RC and OUT; calls land in $WORK/calls.
apply() {
  local script="$1" path="$WORK/curl" tool
  for tool in $2; do path="$path:$WORK/$tool"; done
  shift 2
  : >"$WORK/calls"
  RC=0
  OUT="$(env -i ${BASH_ENV:+BASH_ENV="$BASH_ENV"} ${PS4:+PS4="$PS4"} ${COV_TRACE_FILE:+COV_TRACE_FILE="$COV_TRACE_FILE"} ${COV_ROOT:+COV_ROOT="$COV_ROOT"} \
    HOME="$H" PATH="$path:$WORK/base" TMPDIR="$WORK" CALLS="$WORK/calls" ASSET="$ASSET" ARCHIVE="$WORK/release.tar.gz" \
    ATTESTED="$(_dot_sha256_file "$WORK/release.tar.gz")" "$@" bash "$WORK/$script" 2>&1 </dev/null)" || RC=$?
}
fresh() { H="$(mktemp -d "$WORK/home.XXXXXX")" && cp -R "$SOURCE_HOME/.local" "$H/"; }
installed() { cat "$H/.local/bin/$1" 2>/dev/null || echo none; }
called() { grep -c "^$1" "$WORK/calls"; }

test_start "the_signed_binary_needs_no_compiler"
fresh
apply ui.sh mise
assert_equals "0|signed dot-ui" "$RC|$(installed dot-ui)" "installed: $OUT"
assert_true "[[ -x '$H/.local/bin/dot-ui' ]]" "and executable"
assert_contains "installed the signed release binary" "$OUT" "and it says which one"
for name in ai mcp policy; do
  apply "$name.sh" mise DOTFILES_AI=1
  assert_equals "signed dot-$name|0" "$(installed "dot-$name")|$(called curl)" "dot-$name comes from the same download"
done

test_start "the_signed_binary_comes_before_a_compile"
fresh
apply ui.sh "mise cargo"
assert_equals "signed dot-ui|0" "$(installed dot-ui)|$(called cargo)" "with cargo there too"
apply policy.sh "mise go"
assert_equals "signed dot-policy|0" "$(installed dot-policy)|$(called go)" "or Go, for one that needs that"
apply ui.sh "mise cargo" DOT_BUILD_FROM_SOURCE=1
assert_equals "compiled" "$(installed dot-ui)" "unless a compile is asked for"
assert_contains "DOT_BUILD_FROM_SOURCE=1 is set" "$OUT" "which it says"

test_start "a_program_of_its_own_repository_comes_from_there"
fresh
cp -R "$REPO_ROOT/lib" "$WORK/lib" # with a pin of its own
sed "s#^DOT_HELPER_LIB=.*#DOT_HELPER_LIB=$WORK/lib/dot/install-go-helper.sh#" "$WORK/ui.sh" >"$WORK/own.sh"
own="https://github.com/o/dot-ui/releases/download/v1.2.3/dot-ui-1.2.3-$(_dot_helper_platform).tar.gz"
tar -czf "$WORK/own.tar.gz" -C "$WORK/archive" dot-ui
printf '%s  %s\n' "$(_dot_sha256_file "$WORK/own.tar.gz")" "$own" >"$WORK/lib/dot/programs.sha256"
apply own.sh "" ARCHIVE="$WORK/own.tar.gz"
assert_equals "0|signed dot-ui" "$RC|$(installed dot-ui)" "with neither mise, cosign nor a compiler: $OUT"
assert_equals "curl $own" "$(cat "$WORK/calls")" "and nothing else is downloaded"
apply own.sh mise
assert_contains "checksum mismatch" "$OUT" "a file that is not the named one is refused"
apply own.sh cargo DOT_BUILD_FROM_SOURCE=1
assert_equals "compiled" "$(installed dot-ui)" "and it is compiled when that is asked for"

test_start "an_unreleased_version_is_compiled_and_says_so"
fresh
apply ui.sh "mise cargo" CURL_RC=22
assert_equals "0|compiled" "$RC|$(installed dot-ui)" "from source"
assert_contains "v9.9.9 has no $ASSET (is that version released yet?)" "$OUT" "with the reason"
assert_contains "dot-ui: compiling it instead" "$OUT" "and what it does about it"

test_start "without_a_compiler_it_is_left_out_and_says_so"
fresh
apply ui.sh mise CURL_RC=6
assert_equals "0|none" "$RC|$(installed dot-ui)" "the apply goes on"
assert_contains "could not be downloaded (curl exit 6)" "$OUT" "the reason"
assert_contains "dot-ui: NOT installed" "$OUT" "the result"
assert_contains "prints plain output" "$OUT" "and what that means"

test_start "nothing_unverified_is_installed"
fresh
apply ui.sh mise ATTESTED=0000
assert_equals "none" "$(installed dot-ui)" "an archive that is not the attested one"
assert_contains "NOT the file its build attestation names" "$OUT" "and it says so"
apply ui.sh mise UNATTESTED=1
assert_equals "none" "$(installed dot-ui)" "a release without an attestation, which mise accepts"
assert_contains "no valid build attestation" "$OUT" "and it says so"
apply ui.sh ""
assert_equals "none|0" "$(installed dot-ui)|$(called curl)" "nothing here to check it with"
assert_contains "neither mise nor cosign" "$OUT" "and it says so"
assert_equals "" "$(ls -A "$H/.cache/dot/go-helpers")" "and nothing is kept"

test_start "cosign_checks_it_where_mise_is_missing"
fresh
apply ui.sh cosign
assert_equals "signed dot-ui" "$(installed dot-ui)" "installed: $OUT"
signer="$(sed -n 's/.*--certificate-identity-regexp \([^ ]*\).*/\1/p' "$WORK/calls" | head -1)"
may_sign() { grep -qE -- "$signer" <<<"https://github.com/sebastienrousseau/dotfiles/.github/workflows/$1" && echo yes || echo no; }
assert_equals "yes yes" "$(may_sign release-package-dot.yml@refs/tags/v9.9.9) $(may_sign release-build.yml@refs/tags/v9.9.9)" \
  "signed by that release's workflow, or by the one that builds for it"
for who in ci.yml@refs/tags/v9.9.9 release-build.yml@refs/heads/main release-build.yml@refs/tags/v9.9.8 \
  release-build.yml@refs/tags/v9.9.99 my-release-build.yml@refs/tags/v9.9.9 release-buildxyml@refs/tags/v9.9.9; do
  assert_equals "no" "$(may_sign "$who")" "and not by $who"
done
fresh
apply ui.sh cosign COSIGN_RC=1
assert_equals "none" "$(installed dot-ui)" "a bad signature"
assert_contains "wrong signer or tampered asset" "$OUT" "and it says so"

test_start "a_source_that_moved_on_is_compiled"
fresh
echo "// edited" >>"$H/.local/share/dot-ui/src/main.rs"
apply ui.sh "mise cargo"
assert_equals "compiled" "$(installed dot-ui)" "not the release's older binary"
assert_contains "was built from other source" "$OUT" "and it says so"

test_start "the_insecure_override_is_loud_and_kept_apart"
fresh
apply ui.sh mise DOTFILES_INSECURE=1
assert_contains "WARNING: DOTFILES_INSECURE=1" "$OUT" "it warns"
assert_equals "signed dot-ui" "$(installed dot-ui)" "and installs"
apply policy.sh mise ATTESTED=0000
assert_equals "none" "$(installed dot-policy)" "but the unchecked download is not used by a later, checked apply"

test_start "each_platform_has_its_own_archive"
mkdir -p "$WORK/platform"
while read -r kernel cpu platform; do
  printf '#!/bin/sh\n[ "$1" = -s ] && echo %s || echo %s\n' "$kernel" "$cpu" >"$WORK/platform/uname"
  chmod +x "${WORK:?}/platform/uname"
  assert_equals "${platform/none/}" "$(PATH="$WORK/platform:$PATH" _dot_helper_platform)" "$kernel on $cpu: $platform"
done <<'EOF'
Linux x86_64 linux-amd64
Linux aarch64 linux-arm64
Darwin arm64 darwin-arm64
Darwin x86_64 darwin-amd64
FreeBSD amd64 none
Linux riscv64 none
EOF
fresh
apply ui.sh "mise platform"
assert_equals "none|0" "$(installed dot-ui)|$(called curl)" "nothing is asked for where there is none"
assert_contains "none is made for Linux on riscv64" "$OUT" "and it says so"

test_start "an_archive_or_a_place_that_does_not_work"
fresh
cp "$WORK/release.tar.gz" "$WORK/whole.tar.gz"
echo "no archive" >"$WORK/release.tar.gz"
apply ui.sh mise
assert_equals "none" "$(installed dot-ui)" "an attested file that is no archive"
assert_contains "its archive could not be unpacked" "$OUT" "is named"
assert_equals "" "$(ls -A "$H/.cache/dot/go-helpers")" "and nothing is kept"
mv "$WORK/whole.tar.gz" "$WORK/release.tar.gz"
printf '#!/bin/sh\nexit 1\n' >"$WORK/platform/mv"
chmod +x "${WORK:?}/platform/mv"
rm "$WORK/platform/uname"
apply ui.sh mise
rm -rf "${H:?}/.local/bin"
apply ui.sh "mise platform"
assert_equals "none" "$(installed dot-ui)" "a binary that cannot be moved into place"
assert_equals "" "$(ls -A "$H/.local/bin")" "leaves no half-made file"

print_summary

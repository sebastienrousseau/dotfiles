#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# tools/ci/check-scoop-update.sh compares what Scoop made of the manifest with
# the published release. pwsh (Scoop's updater) and curl are stand-ins.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/scoop-update.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
STUBS="${WORK:?}/stubs"
mkdir "$STUBS"
SHA="$(printf 'a%.0s' {1..64})"
RELEASES=https://github.com/sebastienrousseau/dotfiles/releases

# pwsh -NoProfile -File CHECKVER -App dot -Dir FOLDER -Update
cat >"$STUBS/pwsh" <<'EOF'
#!/bin/sh
cp "$WORK/updated.json" "$7/dot.json"
EOF
cat >"$STUBS/curl" <<'EOF'
#!/bin/sh
case "$*" in
  */latest) printf 'https://github.com/x/releases/%s' "$LATEST" ;;
  *.SHA256SUMS) printf 'bbbb  dot-1.2.3.tar.gz\n%s  dot-1.2.3.zip\n' "$SHA" ;;
esac
EOF
chmod +x "${STUBS:?}/pwsh" "${STUBS:?}/curl"
touch "$WORK/checkver.ps1"

# updated VERSION SHA: what Scoop's updater writes.
updated() {
  local arch='{"url":"'"$RELEASES/download/v1.2.3/dot-1.2.3.zip"'","hash":"'"$2"'","extract_dir":"dot-1.2.3"}'
  printf '{"version":"%s","architecture":{"64bit":%s,"arm64":%s}}' "$1" "$arch" "$arch" >"$WORK/updated.json"
}
check() {
  RC=0
  OUT="$(WORK="$WORK" SHA="$SHA" LATEST="${LATEST:-tag/v1.2.3}" PATH="$STUBS:$PATH" \
    bash "$REPO_ROOT/tools/ci/check-scoop-update.sh" "$@" 2>&1)" || RC=$?
}

test_start "an_update_that_matches_the_release"
updated 1.2.3 "$SHA"
check "$WORK/checkver.ps1"
assert_equals "0 check-scoop-update: OK (Scoop updates the manifest to 1.2.3)" "$RC $OUT" "passes"

test_start "one_that_does_not"
updated 1.2.2 "sha256:bbbb"
check "$WORK/checkver.ps1"
assert_equals "1" "$RC" "fails"
assert_contains "version is 1.2.2, the latest release is 1.2.3" "$OUT" "an old version"
assert_contains "arm64 hash is bbbb, want $SHA" "$OUT" "the checksum of another file"

test_start "no_release_and_no_updater"
LATEST=releases check "$WORK/checkver.ps1"
assert_contains "no latest release" "$OUT" "a project without a release"
check "$WORK/none.ps1"
assert_equals "2" "$RC" "Scoop's script is needed"

print_summary

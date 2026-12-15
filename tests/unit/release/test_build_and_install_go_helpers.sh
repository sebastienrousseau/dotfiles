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
WORK="$(mktemp -d "${TMPDIR:-/tmp}/go-helpers-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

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

test_start "install_prebuilt_respects_source_override_and_installs_verified_archive"
source "$INSTALL_LIB"

# DOT_BUILD_FROM_SOURCE=1 must skip pre-built download immediately.
rc=0
DOT_BUILD_FROM_SOURCE=1 dot_install_prebuilt_go_helper "dot-ui" "0.2.571" "$WORK/out/dot-ui" || rc=$?
assert_equals 1 "$rc" "DOT_BUILD_FROM_SOURCE=1 forces source build"
assert_file_not_exists "$WORK/out/dot-ui" "no binary written when source override set"

# Build a synthetic verified tarball and stub curl + cosign to test happy path + tamper fail-closed.
mkdir -p "$WORK/pkg" "$WORK/stubs"
printf '#!/usr/bin/env bash\necho "dot-ui 0.2.571"\n' >"$WORK/pkg/dot-ui"
chmod 0755 "$WORK/pkg/dot-ui"
tar -czf "$WORK/archive.tar.gz" -C "$WORK/pkg" dot-ui

for t in bash uname tar chmod mkdir dirname mv mktemp rm wc tr cp; do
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
cp "$WORK/archive.tar.gz" "\$out"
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

# Valid bundle installs atomically and executes
COSIGN_RC=0 PATH="$WORK/stubs" dot_install_prebuilt_go_helper "dot-ui" "0.2.571" "$WORK/out/dot-ui-ok"
assert_equals 0 $? "verified pre-built helper installs cleanly"
assert_file_exists "$WORK/out/dot-ui-ok" "binary placed at destination"
assert_equals "dot-ui 0.2.571" "$("$WORK/out/dot-ui-ok")" "installed binary executes"

print_summary

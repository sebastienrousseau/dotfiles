#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for fail-closed Sigstore verification in lib/dot/verified-download.sh (P1.17 / F42).
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/verified-dl-tamper.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/stubs" "$WORK/nocosign"
for t in bash wc tr rm mktemp; do
  p="$(command -v "$t")"
  ln -s "$p" "$WORK/stubs/$t"
  ln -s "$p" "$WORK/nocosign/$t"
done

cat >"$WORK/stubs/curl" <<'SH'
#!/usr/bin/env bash
out=""
url=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    https://*|http://*) url="$1"; shift ;;
    *) shift ;;
  esac
done
if [[ -n "${CURL_FAIL_PATTERN:-}" && "$url" == *"$CURL_FAIL_PATTERN"* ]]; then
  exit 22
fi
printf 'payload-bytes\n' >"$out"
SH
chmod +x "$WORK/stubs/curl"
cp "$WORK/stubs/curl" "$WORK/nocosign/curl"

cat >"$WORK/stubs/cosign" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >"${COSIGN_LOG:-/dev/null}"
exit "${COSIGN_RC:-0}"
SH
chmod +x "$WORK/stubs/cosign"

source "$REPO_ROOT/lib/dot/verified-download.sh"

test_start "sigstore_rejects_non_https_urls"
PATH="$WORK/stubs" download_verified_sigstore_asset "http://example.com/a" "https://example.com/a.sigstore.json" "$WORK/out1" >/dev/null 2>&1
assert_equals 2 $? "non-HTTPS URL exits 2"

test_start "sigstore_fails_closed_when_cosign_missing"
PATH="$WORK/nocosign" download_verified_sigstore_asset "https://example.com/a" "https://example.com/a.sigstore.json" "$WORK/out2" >/dev/null 2>&1
assert_equals 1 $? "missing cosign fails closed"
assert_file_not_exists "$WORK/out2" "unverified asset is deleted"

test_start "sigstore_fails_closed_on_tampered_or_wrong_signer"
COSIGN_RC=1 PATH="$WORK/stubs" download_verified_sigstore_asset "https://example.com/a" "https://example.com/a.sigstore.json" "$WORK/out3" >/dev/null 2>&1
assert_equals 1 $? "cosign verify failure fails closed"
assert_file_not_exists "$WORK/out3" "tampered asset is deleted"

test_start "sigstore_passes_with_pinned_identity_and_oidc_issuer"
COSIGN_RC=0 COSIGN_LOG="$WORK/cosign.log" PATH="$WORK/stubs" \
  download_verified_sigstore_asset "https://example.com/a" "https://example.com/a.sigstore.json" "$WORK/out4" >/dev/null 2>&1
assert_equals 0 $? "valid bundle passes"
assert_file_exists "$WORK/out4" "verified asset is kept"
assert_file_contains "$WORK/cosign.log" "sebastienrousseau" "identity pinned to sebastienrousseau"
assert_file_contains "$WORK/cosign.log" "https://token.actions.githubusercontent.com" "OIDC issuer pinned to GitHub Actions"

test_start "sigstore_insecure_override_logs_warning"
err="$(DOTFILES_INSECURE=1 PATH="$WORK/nocosign" \
  download_verified_sigstore_asset "https://example.com/a" "https://example.com/a.sigstore.json" "$WORK/out5" 2>&1)"
assert_equals 0 $? "explicit DOTFILES_INSECURE=1 succeeds"
assert_contains "DOTFILES_INSECURE=1" "$err" "warning is logged to stderr"

test_start "sigstore_fails_closed_on_download_or_size_or_bundle_error"
CURL_FAIL_PATTERN="/a" PATH="$WORK/stubs" \
  download_verified_sigstore_asset "https://example.com/a" "https://example.com/b.sigstore.json" "$WORK/out6" >/dev/null 2>&1
assert_equals 1 $? "asset curl failure returns 1"
assert_file_not_exists "$WORK/out6" "failed asset is removed"

PATH="$WORK/stubs" \
  download_verified_sigstore_asset "https://example.com/a" "https://example.com/b.sigstore.json" "$WORK/out7" "" 4 >/dev/null 2>&1
assert_equals 1 $? "oversized asset returns 1"
assert_file_not_exists "$WORK/out7" "oversized asset is removed"

CURL_FAIL_PATTERN=".sigstore.json" PATH="$WORK/stubs" \
  download_verified_sigstore_asset "https://example.com/a" "https://example.com/b.sigstore.json" "$WORK/out8" >/dev/null 2>&1
assert_equals 1 $? "bundle curl failure returns 1"
assert_file_not_exists "$WORK/out8" "asset removed when bundle download fails"

test_summary

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Negative + positive tests for tools/ci/install-chezmoi-verified.sh.
# Confirms the SHA256 verification step actually catches a tampered
# tarball (the only thing standing between a user and an arbitrary
# binary if get.chezmoi.io / the GitHub CDN is compromised).
#
# Regression for: GH-858
# Why: a verified installer that silently accepts bad hashes is worse
# than no verification — gives the user false confidence.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$REPO_ROOT/tests/framework/assertions.sh"

INSTALLER="$REPO_ROOT/tools/ci/install-chezmoi-verified.sh"

# -----------------------------------------------------------------------------
# Structural
# -----------------------------------------------------------------------------

test_start "installer_exists"
assert_file_exists "$INSTALLER" "verified chezmoi installer should exist"

test_start "installer_uses_pipefail"
assert_file_contains "$INSTALLER" "set -euo pipefail" "installer must enforce strict mode"

test_start "installer_uses_sha256"
# Either shasum -a 256 or sha256sum — accept both.
if grep -Eq 'shasum[[:space:]]+-a[[:space:]]+256|sha256sum' "$INSTALLER"; then
  assert_exit_code 0 "true"
else
  assert_exit_code 0 "false  # installer must use SHA256 verification"
fi

# -----------------------------------------------------------------------------
# Negative behavioural test: simulate a tampered tarball and confirm
# the verification step aborts. We mock the network by intercepting
# curl via a PATH override that serves controlled fixtures.
# -----------------------------------------------------------------------------

if ! command -v shasum >/dev/null 2>&1 && ! command -v sha256sum >/dev/null 2>&1; then
  echo "::warning::neither shasum nor sha256sum on PATH; skipping behavioural tests" >&2
  echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
  exit 0
fi

# Use shasum (BSD) by default, fall back to sha256sum.
sha256_of() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    sha256sum "$1" | awk '{print $1}'
  fi
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# 1. Fake tarball + checksum.
fake_asset="$tmp/chezmoi_999.999.999_linux_amd64.tar.gz"
echo "this is not really chezmoi" >"$fake_asset"
real_sha=$(sha256_of "$fake_asset")

# 2. Build a fake mirror server. Use Python http.server in a subshell.
mirror_dir="$tmp/mirror"
mkdir -p "$mirror_dir"
cp "$fake_asset" "$mirror_dir/"

# Negative case: checksum file with the WRONG hash.
wrong_sha="0000000000000000000000000000000000000000000000000000000000000000"
printf '%s  chezmoi_999.999.999_linux_amd64.tar.gz\n' "$wrong_sha" \
  >"$mirror_dir/chezmoi_999.999.999_checksums.txt"

# Stub `uname` so the installer always resolves to linux/amd64 regardless
# of the host. Lets the same fixture asset work on macOS dev boxes and CI.
uname_shim="$tmp/uname"
cat >"$uname_shim" <<'SH'
#!/usr/bin/env bash
case "${1:-}" in
  -s) echo "Linux" ;;
  -m) echo "x86_64" ;;
  *)  echo "Linux x86_64" ;;
esac
SH
chmod +x "$uname_shim"

# Curl-shim that serves files from the mirror directory.
curl_shim="$tmp/curl"
cat >"$curl_shim" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
# Minimal curl-compat: -fsSL -o <dst> <url> — extract the basename
# from the URL and serve from $MIRROR_DIR.
out=""
url=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    -fsSL|-f|-s|-S|-L) shift ;;
    *) url="$1"; shift ;;
  esac
done
asset="${url##*/}"
if [[ -z "$out" ]]; then
  cat "$MIRROR_DIR/$asset"
else
  if [[ ! -f "$MIRROR_DIR/$asset" ]]; then
    echo "curl-shim: no fixture for $asset" >&2
    exit 22  # curl HTTP error code
  fi
  cp "$MIRROR_DIR/$asset" "$out"
fi
SH
chmod +x "$curl_shim"

# 3. Run the installer with the curl-shim on PATH. Force a Linux
#    arch so the asset name matches what the shim serves regardless
#    of the host OS.
test_start "verification_rejects_wrong_hash"
set +e
MIRROR_DIR="$mirror_dir" CHEZMOI_SHA256="$wrong_sha" \
  PATH="$tmp:$PATH" \
  bash "$INSTALLER" "999.999.999" "$tmp/install-target" >"$tmp/log.out" 2>&1 </dev/null
rc=$?
set -e

if [[ $rc -ne 0 ]] && grep -qi "checksum\|verification\|sha" "$tmp/log.out"; then
  assert_exit_code 0 "true"
else
  echo "Installer should have failed with a checksum error; rc=$rc" >&2
  cat "$tmp/log.out" >&2 || true
  assert_exit_code 0 "false  # installer accepted the wrong-hash tarball"
fi

# 4. Positive case: same fixture but with the CORRECT hash.
printf '%s  chezmoi_999.999.999_linux_amd64.tar.gz\n' "$real_sha" \
  >"$mirror_dir/chezmoi_999.999.999_checksums.txt"

test_start "verification_accepts_correct_hash"
set +e
MIRROR_DIR="$mirror_dir" CHEZMOI_SHA256="$real_sha" \
  PATH="$tmp:$PATH" \
  bash "$INSTALLER" "999.999.999" "$tmp/install-target" >"$tmp/log_ok.out" 2>&1 </dev/null
rc=$?
set -e

# The installer will fail later (tar extract on a non-tarball), but
# the checksum step itself should have passed. We grep the log for
# evidence we got past the checksum gate.
if grep -qi "no pinned\|checksum verification failed\|disagrees" "$tmp/log_ok.out"; then
  echo "Checksum step rejected a correct hash. rc=$rc, log:" >&2
  cat "$tmp/log_ok.out" >&2 || true
  assert_exit_code 0 "false"
else
  assert_exit_code 0 "true"
fi

# 5. Windows without unzip. The windows-2025 runner image of 2026-12-07 ships
#    Git Bash with no unzip, and PowerShell Contract failed with "unzip:
#    command not found". The zip must still install, through Windows' own
#    bsdtar (WINDOWS_TAR, C:\Windows\System32\tar.exe on a runner), and a
#    machine with neither must fail naming both.
win_mirror="$tmp/win-mirror"
mkdir -p "$win_mirror" "$tmp/winbin"
python3 - "$win_mirror/chezmoi_999.999.999_windows_amd64.zip" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as z:
    z.writestr("chezmoi.exe", "#!/bin/sh\necho fake-chezmoi\n")
    z.writestr("README.md", "not installed\n")
PY
win_sha=$(sha256_of "$win_mirror/chezmoi_999.999.999_windows_amd64.zip")
# Only the tools the installer needs, and no unzip.
for tool in bash env tr cp cat sha256sum shasum awk mktemp rm mkdir install; do
  path="$(command -v "$tool" 2>/dev/null)" && ln -sf "$path" "$tmp/winbin/$tool"
done
cp "$curl_shim" "$tmp/winbin/curl"
cat >"$tmp/winbin/uname" <<'SH'
#!/usr/bin/env bash
case "${1:-}" in
  -s) echo "MINGW64_NT-10.0-26100" ;;
  -m) echo "x86_64" ;;
  *)  echo "MINGW64_NT-10.0-26100 x86_64" ;;
esac
SH
chmod +x "$tmp/winbin/uname"
# Stands in for C:\Windows\System32\tar.exe, which reads zip archives.
cat >"$tmp/windows-tar" <<'SH'
#!/usr/bin/env bash
exec "$REAL_BSDTAR" "$@"
SH
chmod +x "$tmp/windows-tar"

if real_bsdtar="$(command -v bsdtar)" && command -v python3 >/dev/null 2>&1; then
  test_start "windows_zip_installs_without_unzip_through_windows_tar"
  set +e
  MIRROR_DIR="$win_mirror" CHEZMOI_SHA256="$win_sha" REAL_BSDTAR="$real_bsdtar" \
    WINDOWS_TAR="$tmp/windows-tar" PATH="$tmp/winbin" \
    "$tmp/winbin/bash" "$INSTALLER" "999.999.999" "$tmp/win-target" >"$tmp/log_win.out" 2>&1 </dev/null
  rc=$?
  set -e
  assert_equals "0" "$rc" "the installer succeeds without unzip: $(tr '\n' ' ' <"$tmp/log_win.out")"
  assert_equals "fake-chezmoi" "$("$tmp/win-target/chezmoi.exe" 2>/dev/null || true)" "chezmoi.exe is installed from the zip"

  test_start "windows_zip_without_any_extractor_fails_naming_both"
  set +e
  MIRROR_DIR="$win_mirror" CHEZMOI_SHA256="$win_sha" \
    WINDOWS_TAR="$tmp/no-such-tar.exe" PATH="$tmp/winbin" \
    "$tmp/winbin/bash" "$INSTALLER" "999.999.999" "$tmp/win-none" >"$tmp/log_none.out" 2>&1 </dev/null
  rc=$?
  set -e
  assert_equals "1" "$rc" "the installer fails"
  assert_contains "neither unzip nor" "$(cat "$tmp/log_none.out")" "and says which extractors it looked for"
  assert_equals "absent" "$([[ -e "$tmp/win-none/chezmoi.exe" ]] && echo present || echo absent)" "nothing is installed"

  test_start "extract_zip_reports_failure_itself_when_no_extractor_exists"
  rc=0
  PATH="$tmp/winbin" WINDOWS_TAR="$tmp/no-such-tar.exe" "$tmp/winbin/bash" -c \
    "source \"\$1\" && extract_zip \"\$2\" chezmoi.exe \"\$3\"" _ \
    "$INSTALLER" "$win_mirror/chezmoi_999.999.999_windows_amd64.zip" "$tmp/x" \
    >/dev/null 2>&1 || rc=$?
  assert_equals "1" "$rc" "extract_zip returns 1, not only the install after it"

  test_start "sourcing_the_installer_runs_nothing"
  out="$( (
    set --
    source "$INSTALLER"
    echo sourced
  ) 2>&1)"
  assert_equals "sourced" "$out" "sourcing defines the functions and installs nothing"
else
  echo "::warning::bsdtar or python3 missing; skipping the Windows zip tests" >&2
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034
# tools/ci/install-chezmoi-verified.sh trusts a SHA-256 pinned in the repo,
# not the checksums file shipped next to the archive: a replaced release
# carries a checksums file that matches its own tampered archive. Windows
# (Git Bash) goes through the same pinned path instead of get.chezmoi.io.
#
# No case reaches the network: curl serves files from a fixture release.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

INSTALLER="$REPO_ROOT/tools/ci/install-chezmoi-verified.sh"

WORK="$(mktemp -d -t chezmoi-pin.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
REL="$WORK/release"
STUBS="$WORK/stubs"
mkdir -p "$REL/pkg" "$STUBS"

sha_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

# curl -o <dest> <url>: copy the release file named by the URL's last part;
# record every URL fetched.
cat >"$STUBS/curl" <<EOF
#!/bin/sh
out=''; url=''
while [ \$# -gt 0 ]; do case "\$1" in -o) out="\$2"; shift ;; https://*) url="\$1" ;; esac; shift; done
echo "\$url" >>"$WORK/urls.log"
[ -f "$REL/\${url##*/}" ] || exit 22
cp "$REL/\${url##*/}" "\$out"
EOF
chmod +x "$STUBS/curl"

# set_uname <kernel> <machine>
set_uname() {
  printf '#!/bin/sh\ncase "$1" in -s) echo %s ;; -m) echo %s ;; esac\n' "$1" "$2" >"$STUBS/uname"
  chmod +x "$STUBS/uname"
}

# run_installer <version> <dest> [VAR=value ...]: prints the exit status.
run_installer() {
  local version="$1" dest="$2" rc=0
  shift 2
  : >"$WORK/urls.log"
  env PATH="$STUBS:$PATH" "$@" bash "$INSTALLER" "$version" "$dest" >"$WORK/out.txt" 2>&1 </dev/null || rc=$?
  printf '%s' "$rc"
}

# A tampered linux/amd64 archive for the pinned 2.75.0, with a checksums
# file that agrees with it.
set_uname Linux x86_64
printf '#!/bin/sh\necho tampered-chezmoi\n' >"$REL/pkg/chezmoi"
chmod +x "$REL/pkg/chezmoi"
tar -czf "$REL/chezmoi_2.75.0_linux_amd64.tar.gz" -C "$REL/pkg" chezmoi
printf '%s  chezmoi_2.75.0_linux_amd64.tar.gz\n' "$(sha_of "$REL/chezmoi_2.75.0_linux_amd64.tar.gz")" \
  >"$REL/chezmoi_2.75.0_checksums.txt"

test_start "tampered_release_with_matching_checksums_refused"
rc="$(run_installer 2.75.0 "$WORK/bin1")"
assert_equals "1|absent" "$rc|$([[ -e "$WORK/bin1/chezmoi" ]] && echo present || echo absent)" \
  "an archive matching only its own release checksums file is not installed"

# An unlisted version needs an explicit pin.
cp "$REL/chezmoi_2.75.0_linux_amd64.tar.gz" "$REL/chezmoi_9.9.9_linux_amd64.tar.gz"
GOOD_SHA="$(sha_of "$REL/chezmoi_9.9.9_linux_amd64.tar.gz")"
printf '%s  chezmoi_9.9.9_linux_amd64.tar.gz\n' "$GOOD_SHA" >"$REL/chezmoi_9.9.9_checksums.txt"

test_start "unpinned_version_refused"
rc="$(run_installer 9.9.9 "$WORK/bin2")"
assert_equals "1|absent" "$rc|$([[ -e "$WORK/bin2/chezmoi" ]] && echo present || echo absent)" \
  "a version with no pinned hash is refused, whatever its checksums file says"

test_start "unpinned_version_never_downloaded"
assert_equals "" "$(cat "$WORK/urls.log")" "nothing is fetched before a pin is known"

test_start "explicit_pin_installs"
rc="$(run_installer 9.9.9 "$WORK/bin3" CHEZMOI_SHA256="$GOOD_SHA")"
assert_equals "0|tampered-chezmoi" "$rc|$("$WORK/bin3/chezmoi" 2>/dev/null)" \
  "an archive matching the pin is installed"

test_start "malformed_explicit_pin_refused"
rc="$(run_installer 9.9.9 "$WORK/bin8" CHEZMOI_SHA256="x$GOOD_SHA")"
assert_equals "1|" "$rc|$(cat "$WORK/urls.log")" \
  "a CHEZMOI_SHA256 that is not exactly 64 hex digits is refused before any download"

test_start "missing_version_refused"
rc="$(run_installer "" "$WORK/bin9")"
assert_equals "1|" "$rc|$(cat "$WORK/urls.log")" "without a version the installer stops with its usage"

test_start "unsupported_os_refused"
set_uname FreeBSD x86_64
rc="$(run_installer 9.9.9 "$WORK/bin10" CHEZMOI_SHA256="$GOOD_SHA")"
assert_equals "1|" "$rc|$(cat "$WORK/urls.log")" "an OS chezmoi ships no build for is refused"

test_start "unsupported_arch_refused"
set_uname Linux riscv64
rc="$(run_installer 9.9.9 "$WORK/bin11" CHEZMOI_SHA256="$GOOD_SHA")"
assert_equals "1|" "$rc|$(cat "$WORK/urls.log")" "a CPU chezmoi ships no build for is refused"
set_uname Linux x86_64

test_start "checksums_file_disagreeing_with_pin_refused"
printf '%s  chezmoi_9.9.9_linux_amd64.tar.gz\n' "$(printf '%064d' 7)" >"$REL/chezmoi_9.9.9_checksums.txt"
rc="$(run_installer 9.9.9 "$WORK/bin4" CHEZMOI_SHA256="$GOOD_SHA")"
assert_equals "1|absent" "$rc|$([[ -e "$WORK/bin4/chezmoi" ]] && echo present || echo absent)" \
  "a release checksums file that disagrees with the pin stops the install"

test_start "missing_checksums_file_still_installs_on_pin"
rm -f "$REL/chezmoi_9.9.9_checksums.txt"
rc="$(run_installer 9.9.9 "$WORK/bin5" CHEZMOI_SHA256="$GOOD_SHA")"
assert_equals "0" "$rc" "the pin alone is enough when the cross-check file is absent"

# The pinned release has an archive for each system and CPU, and each has its
# own pin: a file served in its place is refused.
test_start "each_platform_has_its_own_archive_and_pin"
pins=""
while read -r kernel machine asset; do
  set_uname "$kernel" "$machine"
  echo "not $asset" >"$REL/$asset"
  rc="$(run_installer 2.75.0 "$WORK/bin12")"
  assert_equals "1|https://github.com/twpayne/chezmoi/releases/download/v2.75.0/$asset" "$rc|$(cat "$WORK/urls.log")" \
    "$kernel $machine gets $asset, and a wrong one is refused"
  assert_contains "Checksum verification failed for $asset" "$(cat "$WORK/out.txt")" "by its checksum"
  pins="$pins$(sed -n 's/^  pinned: //p' "$WORK/out.txt")"$'\n'
done <<'EOF'
Linux aarch64 chezmoi_2.75.0_linux_arm64.tar.gz
Darwin x86_64 chezmoi_2.75.0_darwin_amd64.tar.gz
Darwin arm64 chezmoi_2.75.0_darwin_arm64.tar.gz
MINGW64_NT-10.0 x86_64 chezmoi_2.75.0_windows_amd64.zip
MINGW64_NT-10.0 arm64 chezmoi_2.75.0_windows_arm64.zip
EOF
assert_equals "5" "$(printf '%s' "$pins" | sort -u | wc -l | tr -d ' ')" "five different pins"
assert_dir_not_exists "$WORK/bin12" "nothing is installed"
set_uname Linux x86_64

test_start "shasum_verifies_where_there_is_no_sha256sum"
SHASUM="$WORK/shasum"
mkdir -p "$SHASUM"
command -v shasum >/dev/null 2>&1 ||
  printf '#!/bin/sh\nshift 2\nexec "%s" "$@"\n' "$(command -v sha256sum)" >"$SHASUM/shasum"
chmod +x "$SHASUM"/* 2>/dev/null || true
rc="$(PATH="$SHASUM:$(path_without "$WORK/nosha" sha256sum)" run_installer 9.9.9 "$WORK/bin13" CHEZMOI_SHA256="$GOOD_SHA")"
assert_equals "0|tampered-chezmoi" "$rc|$("$WORK/bin13/chezmoi" 2>/dev/null)" "macOS has shasum: the same pin is accepted"

# Windows (Git Bash): the zip release, verified the same way.
if command -v python3 >/dev/null 2>&1 && command -v unzip >/dev/null 2>&1; then
  set_uname MINGW64_NT-10.0-20348 x86_64
  printf 'MZ fake exe\n' >"$REL/pkg/chezmoi.exe"
  python3 -c 'import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as z: z.write(sys.argv[2], "chezmoi.exe")' \
    "$REL/chezmoi_9.9.9_windows_amd64.zip" "$REL/pkg/chezmoi.exe"
  WIN_SHA="$(sha_of "$REL/chezmoi_9.9.9_windows_amd64.zip")"

  test_start "windows_zip_installed_on_pin"
  rc="$(run_installer 9.9.9 "$WORK/bin6" CHEZMOI_SHA256="$WIN_SHA")"
  assert_equals "0|MZ fake exe" "$rc|$(cat "$WORK/bin6/chezmoi.exe" 2>/dev/null)" \
    "Git Bash installs chezmoi.exe from the pinned zip"

  test_start "windows_zip_wrong_pin_refused"
  rc="$(run_installer 9.9.9 "$WORK/bin7" CHEZMOI_SHA256="$GOOD_SHA")"
  assert_equals "1|absent" "$rc|$([[ -e "$WORK/bin7/chezmoi.exe" ]] && echo present || echo absent)" \
    "a zip that does not match the pin is not installed"
else
  echo "SKIP: zip/unzip unavailable; Windows cases not run"
fi

print_summary

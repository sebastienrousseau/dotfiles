#!/usr/bin/env bash
# Copyright (c) 2015-2026 Dotfiles. All rights reserved.
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Unit tests for dual-license packaging parity and native .deb/.rpm recipes.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

test_start "dual_license_parity_across_all_package_recipes"
assert_file_contains "$REPO_ROOT/pkg/brew/dot.rb" 'license any_of: ["Apache-2.0", "MIT"]' "Homebrew formula declares Apache-2.0 OR MIT"
assert_file_contains "$REPO_ROOT/pkg/scoop/dot.json" '"license": "Apache-2.0 OR MIT"' "Scoop manifest declares Apache-2.0 OR MIT"
assert_file_contains "$REPO_ROOT/pkg/aur/PKGBUILD" "license=('Apache-2.0 OR MIT')" "AUR PKGBUILD declares Apache-2.0 OR MIT"
assert_file_contains "$REPO_ROOT/pkg/rpm/dot.spec" 'License:        Apache-2.0 OR MIT' "RPM spec declares Apache-2.0 OR MIT"
assert_file_contains "$REPO_ROOT/pkg/deb/build-deb.sh" 'Apache-2.0 OR MIT' "Debian build script declares Apache-2.0 OR MIT"

test_start "build_deb_help_and_validation"
out="$(bash "$REPO_ROOT/pkg/deb/build-deb.sh" --help 2>&1)"
assert_equals 0 $? "build-deb.sh --help exits 0"
assert_contains "--stage-only" "$out" "help documents --stage-only"

rc=0
bash "$REPO_ROOT/pkg/deb/build-deb.sh" --source "$WORK/missing" --version 0.2.570 >/dev/null 2>&1 || rc=$?
assert_not_equals 0 "$rc" "missing source directory rejected"

rc=0
bash "$REPO_ROOT/pkg/deb/build-deb.sh" --bogus >/dev/null 2>&1 || rc=$?
assert_equals 2 "$rc" "unknown flag exits 2"

rc=0
bash "$REPO_ROOT/pkg/deb/build-deb.sh" --source "$WORK" >/dev/null 2>&1 || rc=$?
assert_equals 2 "$rc" "missing --version exits 2"

rc=0
bash "$REPO_ROOT/pkg/deb/build-deb.sh" --version 0.2.570 >/dev/null 2>&1 || rc=$?
assert_equals 2 "$rc" "missing --source exits 2"

rc=0
bash "$REPO_ROOT/pkg/deb/build-deb.sh" --source "$WORK" --version "v0.2.570" >/dev/null 2>&1 || rc=$?
assert_equals 2 "$rc" "leading v in Debian version exits 2"

rc=0
bash "$REPO_ROOT/pkg/deb/build-deb.sh" --source "$WORK" --version "bad version!" >/dev/null 2>&1 || rc=$?
assert_equals 2 "$rc" "invalid Debian version exits 2"

test_start "build_deb_stage_only_produces_valid_fhs_and_control"
mkdir -p "$WORK/src"
cat >"$WORK/src/Makefile" <<'EOF'
install:
	mkdir -p "$(DESTDIR)$(PREFIX)/bin" "$(DESTDIR)$(PREFIX)/share/doc/dotfiles"
	printf '#!/usr/bin/env bash\necho 0.2.570\n' >"$(DESTDIR)$(PREFIX)/bin/dot"
	chmod 0755 "$(DESTDIR)$(PREFIX)/bin/dot"
EOF
staged="$(bash "$REPO_ROOT/pkg/deb/build-deb.sh" --source "$WORK/src" --version 0.2.570 --output "$WORK/out" --stage-only)"
assert_equals 0 $? "build-deb.sh --stage-only succeeds"
assert_file_exists "$staged/DEBIAN/control" "DEBIAN/control generated"
assert_file_contains "$staged/DEBIAN/control" "Package: dotfiles-cli" "control names dotfiles-cli"
assert_file_contains "$staged/DEBIAN/control" "Version: 0.2.570" "control sets version"
assert_file_contains "$staged/DEBIAN/control" "Architecture: all" "control sets Architecture: all"
assert_file_exists "$staged/usr/bin/dot" "usr/bin/dot installed into package root"

test_start "build_deb_fails_when_dpkg_deb_missing"
nodpkg="$WORK/nodpkg"
mkdir -p "$nodpkg"
for t in bash make mkdir cp du awk chmod mktemp rm printf cat; do
  p="$(command -v "$t")"
  ln -s "$p" "$nodpkg/$t"
done
rc=0
err="$(PATH="$nodpkg" bash "$REPO_ROOT/pkg/deb/build-deb.sh" --source "$WORK/src" --version 0.2.570 --output "$WORK/out2" 2>&1)" || rc=$?
assert_equals 1 "$rc" "missing dpkg-deb exits 1"
assert_contains "dpkg-deb is required" "$err" "reports missing dpkg-deb"

test_start "rpm_spec_declares_required_sections_and_noarch"
assert_file_contains "$REPO_ROOT/pkg/rpm/dot.spec" "BuildArch:      noarch" "RPM spec is noarch"
assert_file_contains "$REPO_ROOT/pkg/rpm/dot.spec" "%license LICENSE-APACHE LICENSE-MIT" "RPM spec ships both license files"
assert_file_contains "$REPO_ROOT/pkg/rpm/dot.spec" 'make install PREFIX=%{_prefix} DESTDIR=%{buildroot}' "RPM spec delegates to make install"

print_summary

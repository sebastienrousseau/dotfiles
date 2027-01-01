#!/usr/bin/env bash
# Copyright (c) 2015-2026 Sebastien Rousseau
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Unit tests for dual-license packaging parity and native .deb/.rpm recipes.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# The licence each recipe gives its package manager; the .rpm's and the
# formula's are asked for in test_pkg_recipes.sh, the .deb's below.
test_start "dual_license_parity_across_all_package_recipes"
assert_equals "Apache-2.0 OR MIT" "$(jq -r .license "$REPO_ROOT/pkg/scoop/dot.json")" "Scoop"
assert_equals "Apache-2.0 OR MIT" "$(source "$REPO_ROOT/pkg/aur/PKGBUILD" && printf '%s\n' "${license[@]}")" "AUR"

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
cp "$REPO_ROOT/LICENSE-MIT" "$WORK/src/"
cat >"$WORK/src/Makefile" <<'EOF'
COMMAND ?= dot
BASHCOMPDIR ?= $(PREFIX)/share/bash-completion/completions
install:
	mkdir -p "$(DESTDIR)$(PREFIX)/bin" "$(DESTDIR)$(DOCDIR)" "$(DESTDIR)$(BASHCOMPDIR)" "$(DESTDIR)$(PREFIX)/share/man/man1"
	printf '#!/usr/bin/env bash\necho 0.2.570\n' >"$(DESTDIR)$(PREFIX)/bin/$(COMMAND)"
	chmod 0755 "$(DESTDIR)$(PREFIX)/bin/$(COMMAND)"
	echo page >"$(DESTDIR)$(PREFIX)/share/man/man1/$(COMMAND).1"
	echo page >"$(DESTDIR)$(PREFIX)/share/man/man1/dot-ai.1dot"
	echo complete >"$(DESTDIR)$(BASHCOMPDIR)/$(COMMAND)"
	cp LICENSE-MIT "$(DESTDIR)$(DOCDIR)/"
	echo changes >"$(DESTDIR)$(DOCDIR)/CHANGELOG.md"
EOF
staged="$(SOURCE_DATE_EPOCH=1700000000 bash "$REPO_ROOT/pkg/deb/build-deb.sh" --source "$WORK/src" --version 0.2.570 --output "$WORK/out" --stage-only)"
assert_equals 0 $? "build-deb.sh --stage-only succeeds"
assert_file_exists "$staged/DEBIAN/control" "DEBIAN/control generated"
assert_file_contains "$staged/DEBIAN/control" "Package: dotfiles-cli" "control names dotfiles-cli"
assert_file_contains "$staged/DEBIAN/control" "Version: 0.2.570" "control sets version"
assert_file_contains "$staged/DEBIAN/control" "Architecture: all" "control sets Architecture: all"
assert_file_contains "$staged/DEBIAN/control" "Dual-licensed under Apache-2.0 OR MIT." "control names both licences"
assert_file_exists "$staged/usr/bin/dot" "usr/bin/dot installed into package root"

test_start "build_deb_has_what_debian_policy_asks_for"
doc="$staged/usr/share/doc/dotfiles-cli"
assert_equals "CHANGELOG.md.gz changelog.gz copyright" "$(LC_ALL=C ls "$doc" | paste -sd' ' -)" "its documents"
assert_equals "dotfiles-cli (0.2.570) unstable; urgency=medium" "$(gzip -dc "$doc/changelog.gz" | head -n 1)" "a changelog that names the release"
assert_equals " -- Sebastien Rousseau <sebastienrousseau@users.noreply.github.com>  Tue, 14 Nov 2023 22:13:20 +0000" \
  "$(gzip -dc "$doc/changelog.gz" | tail -n 1)" "dated by the commit, not the build"
assert_equals "$(sed -n '/^Permission is hereby/,$p' "$REPO_ROOT/LICENSE-MIT")" \
  "$(sed -n '/^License: Expat$/,$p' "$doc/copyright" | sed '1d; s/^ \.$//; s/^ //')" "and the whole of the MIT licence"
assert_equals "dot-ai.1dot.gz dot.1.gz" "$(LC_ALL=C ls "$staged/usr/share/man/man1" | paste -sd' ' -)" "man pages are compressed"
assert_equals "/etc/bash_completion.d/dot" "$(cat "$staged/DEBIAN/conffiles")" "an edit to the file in /etc outlives an upgrade"
assert_true '[[ -f "$staged/etc/bash_completion.d/dot" ]]' "which the package has"
size="$(sed -n 's/^Installed-Size: //p' "$staged/DEBIAN/control")"
assert_equals "$((($(find "$staged/usr" -type f -exec cat {} + | wc -c) + 1023) / 1024))" "$size" "its size is that of its files, on any file system"

test_start "a_distribution_gets_a_source_package"
debian="$(SOURCE_DATE_EPOCH=1700000000 bash "$REPO_ROOT/pkg/deb/build-deb.sh" --source "$WORK/src" --version 0.2.570 --output "$WORK/source" --debian-dir)"
assert_equals "$WORK/source/debian" "$debian" "the folder is named"
assert_equals "changelog control copyright rules source watch" "$(LC_ALL=C ls "$debian" | paste -sd' ' -)" "with what Debian asks for"
assert_equals "dotfiles-cli (0.2.570-1) unstable; urgency=medium" "$(head -n 1 "$debian/changelog")" "a revision of the package"
assert_equals "$(sed -n '/^Recommends/,$p' "$staged/DEBIAN/control")" "$(sed -n '/^Recommends/,/^ Dual-licensed/p' "$debian/control")" "it needs what our own package needs"
assert_contains "The command is dot-cli, since graphviz has dot." "$(cat "$debian/control")" "and says how the command is called"
assert_contains 'git (>= 2.34), ${misc:Depends}' "$(cat "$debian/control")" "the helper's needs are left to the helper"
# make reads the rules; dh and dpkg, which a Mac or an Arch does not have, are
# stand-ins, and the install is the archive's own.
mkdir -p "$WORK/debhelper" "$WORK/build/debian"
printf '#!/bin/sh\necho "dh $*"\n' >"$WORK/debhelper/dh"
printf '#!/bin/sh\necho 0.2.570-1\n' >"$WORK/debhelper/dpkg-parsechangelog"
chmod +x "${WORK:?}/debhelper/dh" "${WORK:?}/debhelper/dpkg-parsechangelog"
cp -R "$WORK/src/." "$debian" "$WORK/build/" 2>/dev/null
assert_equals "dh binary" "$(cd "$WORK/build" && PATH="$WORK/debhelper:$PATH" make -s -f debian/rules binary)" "every target goes to dh"
assert_exit_code 0 "cd '$WORK/build' && PATH='$WORK/debhelper:$PATH' make -s -f debian/rules override_dh_auto_install"
assert_equals "" "$(find "$WORK/build/debian/dotfiles-cli" -name 'LICENSE-*')" "Debian has the licences already"
assert_file_exists "$WORK/build/debian/dotfiles-cli/usr/share/bash-completion/completions/dot-cli" "the completion is beside that of Graphviz"

test_start "a_distribution_gets_a_spec_that_names_the_release"
: >"$WORK/dot-0.2.570.tar.gz"
spec="$(SOURCE_DATE_EPOCH=1700000000 bash "$REPO_ROOT/tools/ci/render-route.sh" rpm "$REPO_ROOT/pkg/rpm/dot.spec" "$WORK/dot-0.2.570.tar.gz")"
assert_contains "Version:        0.2.570" "$spec" "its version"
assert_not_contains "pkg_version" "$spec" "with nothing to pass in"
assert_contains "%changelog
* Tue Nov 14 2023 Sebastien Rousseau <sebastienrousseau@users.noreply.github.com> - 0.2.570-1" "$spec" "and an entry for it first"
rc=0
echo "Name: x" >"$WORK/other.spec"
bash "$REPO_ROOT/tools/ci/render-route.sh" rpm "$WORK/other.spec" "$WORK/dot-0.2.570.tar.gz" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "another spec is refused"

test_start "build_deb_fails_when_dpkg_deb_missing"
nodpkg="$WORK/nodpkg"
mkdir -p "$nodpkg"
for t in bash make mkdir cp find gzip date wc awk chmod mktemp rm printf cat; do
  p="$(command -v "$t")"
  ln -s "$p" "$nodpkg/$t"
done
rc=0
err="$(PATH="$nodpkg" bash "$REPO_ROOT/pkg/deb/build-deb.sh" --source "$WORK/src" --version 0.2.570 --output "$WORK/out2" 2>&1)" || rc=$?
assert_equals 1 "$rc" "missing dpkg-deb exits 1"
assert_contains "dpkg-deb is required" "$err" "reports missing dpkg-deb"

test_start "build_deb_leaves_no_temporary_folder"
mkdir -p "$WORK/stub" "$WORK/tmp"
printf '#!/usr/bin/env bash\ntouch "${@: -1}"\n' >"$WORK/stub/dpkg-deb"
chmod +x "$WORK/stub/dpkg-deb"
deb="$(TMPDIR="$WORK/tmp" PATH="$WORK/stub:$PATH" bash "$REPO_ROOT/pkg/deb/build-deb.sh" \
  --source "$WORK/src" --version 0.2.570 --output "$WORK/out3" 2>/dev/null)"
assert_equals "$WORK/out3/dotfiles-cli_0.2.570_all.deb" "$deb" "prints the package it built"
assert_equals "" "$(ls "$WORK/tmp")" "and removes its work folder"

test_start "build_rpm_rejects_wrong_input"
rpm() {
  RC=0
  OUT="$(TMPDIR="$WORK/tmp" PATH="$WORK/stub:$PATH" bash "$REPO_ROOT/pkg/rpm/build-rpm.sh" "$@" 2>&1)" || RC=$?
}
rpm --help
assert_equals "0" "$RC" "--help exits 0"
rpm --bogus
assert_equals "2" "$RC" "an unknown option exits 2"
rpm --archive "$WORK/a.tar.gz"
assert_equals "2" "$RC" "no version exits 2"
rpm --archive "$WORK/a.tar.gz" --version v0.2.570
assert_equals "2" "$RC" "a leading v exits 2"
rpm --archive "$WORK/a.tar.gz" --version 0.2.570
assert_contains "archive not found" "$OUT" "a missing archive is named"

test_start "build_rpm_builds_one_package_for_every_fedora"
cat >"$WORK/stub/rpmbuild" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >"$RPM_LOG"
while [[ $# -gt 0 ]]; do
  [[ "$1" != --define || "$2" != _topdir* ]] || top="${2#_topdir }"
  shift
done
cat "$top"/SOURCES/dot-0.2.570.tar.gz >&2 || exit 1
mkdir -p "$top/RPMS/noarch"
echo rpm >"$top/RPMS/noarch/dotfiles-cli-0.2.570-1.noarch.rpm"
EOF
chmod +x "$WORK/stub/rpmbuild"
echo archive >"$WORK/a.tar.gz"
export RPM_LOG="$WORK/rpm.log"
rpm --archive "$WORK/a.tar.gz" --version 0.2.570 --output "$WORK/rpms"
assert_equals "0" "$RC" "it builds"
assert_contains "$WORK/rpms/dotfiles-cli-0.2.570-1.noarch.rpm" "$OUT" "and prints the package"
assert_file_exists "$WORK/rpms/dotfiles-cli-0.2.570-1.noarch.rpm" "which is there"
assert_contains "pkg_version 0.2.570" "$(cat "$RPM_LOG")" "with the version it was given"
assert_contains 'dist %{nil}' "$(cat "$RPM_LOG")" "and no Fedora release in the name"
assert_equals "" "$(ls "$WORK/tmp")" "and removes its work folder"

print_summary

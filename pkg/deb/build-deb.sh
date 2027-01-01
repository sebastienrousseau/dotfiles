#!/usr/bin/env bash
# Copyright (c) 2015-2026 Sebastien Rousseau
# SPDX-License-Identifier: Apache-2.0 OR MIT
#
# Build a Debian binary package (.deb) for the `dot` CLI from a staged
# release tree (dot-<version>/) using native dpkg-deb and `make install`.
# Zero third-party packaging dependencies. The same tree and the same
# SOURCE_DATE_EPOCH give the same bytes.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: build-deb.sh --source <dir> --version <X.Y.Z> [--output <dir>] [--stage-only | --debian-dir]

Options:
  --source <dir>    Path to extracted dot-<version> release directory
  --version <ver>   SemVer version (e.g., 0.2.570)
  --output <dir>    Output directory for the .deb (default: current directory)
  --stage-only      Stage the package tree and DEBIAN/control without invoking dpkg-deb
  --debian-dir      Write only <output>/debian, for a source package: what a
                    distribution builds the package from itself
  -h, --help        Show this help text
EOF
}

MAINTAINER="Sebastien Rousseau <sebastienrousseau@users.noreply.github.com>"
SOURCE_DIR=""
VERSION=""
OUT_DIR="."
STAGE_ONLY=0
DEBIAN_DIR=0

_parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --source)
        SOURCE_DIR="${2:-}"
        shift 2
        ;;
      --version)
        VERSION="${2:-}"
        shift 2
        ;;
      --output)
        OUT_DIR="${2:-}"
        shift 2
        ;;
      --stage-only)
        STAGE_ONLY=1
        shift
        ;;
      --debian-dir)
        DEBIAN_DIR=1
        shift
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      *)
        printf 'build-deb.sh: unknown option: %s\n' "$1" >&2
        usage >&2
        exit 2
        ;;
    esac
  done
}

_validate_inputs() {
  if [[ -z "$SOURCE_DIR" || -z "$VERSION" ]]; then
    printf 'build-deb.sh: --source and --version are required\n' >&2
    usage >&2
    exit 2
  fi
  if [[ ! -d "$SOURCE_DIR" ]]; then
    printf 'build-deb.sh: source directory not found: %s\n' "$SOURCE_DIR" >&2
    exit 1
  fi
  if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([~+-][0-9A-Za-z.+-]+)?$ ]]; then
    printf 'build-deb.sh: invalid Debian version: %s\n' "$VERSION" >&2
    exit 2
  fi
}

# _rfc_date <epoch>: as a Debian changelog writes it. GNU date, or BSD's.
_rfc_date() {
  local format='+%a, %d %b %Y %H:%M:%S +0000'
  LC_ALL=C date -u -d "@$1" "$format" 2>/dev/null || LC_ALL=C date -u -r "$1" "$format"
}

# _copyright <LICENSE-MIT>: in Debian's machine-readable form. The licence's
# own words are indented, with a dot for an empty line, and without the title
# and copyright lines above them.
_copyright() {
  cat <<'EOF'
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: dotfiles
Source: https://github.com/sebastienrousseau/dotfiles

Files: *
Copyright: 2015-2026 Sebastien Rousseau
License: Apache-2.0 or Expat

License: Apache-2.0
 The full text is in /usr/share/common-licenses/Apache-2.0.

License: Expat
EOF
  awk '/^Permission is hereby granted/ { on = 1 } on { print ($0 == "" ? " ." : " " $0) }' "$1"
}

# _changelog [revision]: Debian's own, which names the release; the project's is beside it.
_changelog() {
  printf 'dotfiles-cli (%s) unstable; urgency=medium\n\n' "$VERSION${1:-}"
  printf '  * Release %s. CHANGELOG.md.gz in this folder says what changed.\n\n' "$VERSION"
  printf ' -- %s  %s\n' "$MAINTAINER" "$(_rfc_date "${SOURCE_DATE_EPOCH:-$(date +%s)}")"
}

# _debian_files <package root>: what Debian policy asks for beyond
# `make install`: copyright and changelog, compressed man pages, and the one
# file under /etc declared as the administrator's to change.
_debian_files() {
  local doc="$1/usr/share/doc/dotfiles-cli"
  _copyright "$SOURCE_DIR/LICENSE-MIT" >"$doc/copyright"
  _changelog | gzip -9n >"$doc/changelog.gz"
  rm -f "$doc/LICENSE-APACHE" "$doc/LICENSE-MIT"
  gzip -9n "$doc/CHANGELOG.md" "$1"/usr/share/man/man1/*.1*
  echo /etc/bash_completion.d/dot >"$1/DEBIAN/conffiles"
}

# _installed_kib <folder>: the size of its files. Not du, whose answer
# depends on the file system the package is built on.
_installed_kib() {
  local bytes
  bytes="$(find "$1" -type f -exec cat {} + | wc -c)"
  echo $(((bytes + 1023) / 1024))
}

# _needs: what the package needs and is, the same however it is built.
_needs() {
  cat <<'EOF'
Recommends: curl, jq, python3, zsh
Suggests: chezmoi, fish, fzf
Description: Declarative dotfiles CLI for macOS, Linux, WSL, and PowerShell
 dot is a cross-platform dotfiles control plane built on chezmoi, providing
 diagnostics, security audits, theming, AI tool orchestration, and shell
 configuration management.
 .
 Applying a configuration needs chezmoi, which Debian and Ubuntu do not
 package: see https://www.chezmoi.io/install/.
 .
 Dual-licensed under Apache-2.0 OR MIT.
EOF
}

# _source_control: debian/control of the source package.
_source_control() {
  cat <<EOF
Source: dotfiles-cli
Section: utils
Priority: optional
Maintainer: ${MAINTAINER}
Build-Depends: debhelper-compat (= 13)
Standards-Version: 4.7.2
Homepage: https://github.com/sebastienrousseau/dotfiles
Rules-Requires-Root: no

Package: dotfiles-cli
Architecture: all
Depends: bash (>= 3.2), git (>= 2.34), \${misc:Depends}
$(_needs)
 .
 The command is dot-cli, since graphviz has dot. Applying a configuration adds
 dot to your own ~/.local/bin.
EOF
}

# _rules: the archive's own `make install`, with the command as dot-cli: Debian
# takes no two packages with one /usr/bin/dot, and Graphviz has it.
_rules() {
  cat <<'EOF'
#!/usr/bin/make -f
%:
	dh $@

# Nothing is compiled; the test is that the installed command starts.
override_dh_auto_build override_dh_auto_clean override_dh_auto_test:

override_dh_auto_install:
	$(MAKE) install COMMAND=dot-cli PREFIX=/usr \
	  DOCDIR=/usr/share/doc/dotfiles-cli DESTDIR=$(CURDIR)/debian/dotfiles-cli
	rm -f debian/dotfiles-cli/usr/share/doc/dotfiles-cli/LICENSE-*
	HOME=$(CURDIR)/debian/.debhelper/home DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 \
	  debian/dotfiles-cli/usr/bin/dot-cli --version | grep -F "$(shell dpkg-parsechangelog -SVersion | sed s/-.*//)"
EOF
}

# _debian_dir <folder>: write it, for `dpkg-buildpackage` beside the archive.
_debian_dir() {
  mkdir -p "$1/source"
  echo '3.0 (quilt)' >"$1/source/format"
  _source_control >"$1/control"
  _changelog -1 >"$1/changelog"
  _copyright "$SOURCE_DIR/LICENSE-MIT" >"$1/copyright"
  _rules >"$1/rules"
  chmod 0755 "${1:?}/rules"
  cat >"$1/watch" <<'EOF'
version=4
opts="searchmode=plain" https://api.github.com/repos/sebastienrousseau/dotfiles/releases?per_page=100 \
  https://github.com/sebastienrousseau/dotfiles/releases/download/v[\d.]+/dot-@ANY_VERSION@@ARCHIVE_EXT@
EOF
}

_write_control() {
  local pkg_root="$1" installed_size="$2"
  cat >"$pkg_root/DEBIAN/control" <<EOF
Package: dotfiles-cli
Version: ${VERSION}
Section: utils
Priority: optional
Architecture: all
Maintainer: ${MAINTAINER}
Homepage: https://github.com/sebastienrousseau/dotfiles
Installed-Size: ${installed_size}
Depends: bash (>= 3.2), git (>= 2.34)
$(_needs)
EOF
  chmod 0755 "${pkg_root:?}/DEBIAN"
  chmod 0644 "${pkg_root:?}"/DEBIAN/*
}

main() {
  _parse_args "$@"
  _validate_inputs

  umask 022
  mkdir -p "$OUT_DIR"
  if [[ "$DEBIAN_DIR" -eq 1 ]]; then
    _debian_dir "$OUT_DIR/debian"
    printf '%s\n' "$OUT_DIR/debian"
    return
  fi
  local pkg_root installed_size deb_path
  work="$(mktemp -d)" # not local: the trap runs after main returns
  trap 'rm -rf "${work:?}"' EXIT

  pkg_root="$work/dotfiles-cli_${VERSION}_all"
  mkdir -p "$pkg_root/DEBIAN"

  # Avoid colliding with Ubuntu/Debian's bash-completion package, which owns
  # /usr/share/bash-completion/completions/dot (for Graphviz).
  make -C "$SOURCE_DIR" install PREFIX=/usr BASHCOMPDIR=/etc/bash_completion.d \
    DOCDIR=/usr/share/doc/dotfiles-cli DESTDIR="$pkg_root" >&2
  _debian_files "$pkg_root"
  installed_size="$(_installed_kib "$pkg_root/usr")"
  _write_control "$pkg_root" "$installed_size"

  if [[ "$STAGE_ONLY" -eq 1 ]]; then
    cp -R "$pkg_root" "$OUT_DIR/"
    printf '%s\n' "$OUT_DIR/dotfiles-cli_${VERSION}_all"
    exit 0
  fi

  command -v dpkg-deb >/dev/null 2>&1 || {
    printf 'build-deb.sh: dpkg-deb is required to build a .deb package\n' >&2
    exit 1
  }

  deb_path="$OUT_DIR/dotfiles-cli_${VERSION}_all.deb"
  # xz whatever the builder's default: Ubuntu's is zstd, which Debian 11
  # cannot read. With SOURCE_DATE_EPOCH set, dpkg-deb dates every file by it.
  dpkg-deb --root-owner-group -Zxz --build "$pkg_root" "$deb_path" >/dev/null
  printf '%s\n' "$deb_path"
}

main "$@"

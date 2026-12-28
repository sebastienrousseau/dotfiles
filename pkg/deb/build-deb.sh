#!/usr/bin/env bash
# Copyright (c) 2015-2026 Sebastien Rousseau
# SPDX-License-Identifier: Apache-2.0 OR MIT
#
# Build a Debian binary package (.deb) for the `dot` CLI from a staged
# release tree (dot-<version>/) using native dpkg-deb and `make install`.
# Zero third-party packaging dependencies.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: build-deb.sh --source <dir> --version <X.Y.Z> [--output <dir>] [--stage-only]

Options:
  --source <dir>    Path to extracted dot-<version> release directory
  --version <ver>   SemVer version (e.g., 0.2.570)
  --output <dir>    Output directory for the .deb (default: current directory)
  --stage-only      Stage the package tree and DEBIAN/control without invoking dpkg-deb
  -h, --help        Show this help text
EOF
}

SOURCE_DIR=""
VERSION=""
OUT_DIR="."
STAGE_ONLY=0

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

_write_control() {
  local pkg_root="$1" installed_size="$2"
  cat >"$pkg_root/DEBIAN/control" <<EOF
Package: dotfiles-cli
Version: ${VERSION}
Section: utils
Priority: optional
Architecture: all
Maintainer: Sebastien Rousseau <sebastienrousseau@users.noreply.github.com>
Homepage: https://github.com/sebastienrousseau/dotfiles
Installed-Size: ${installed_size}
Depends: bash (>= 3.2), git (>= 2.34)
Recommends: jq, zsh
Suggests: fish, fzf
Description: Declarative dotfiles CLI for macOS, Linux, WSL, and PowerShell
 dot is a cross-platform dotfiles control plane built on chezmoi, providing
 diagnostics, security audits, theming, AI tool orchestration, and shell
 configuration management.
 .
 Dual-licensed under Apache-2.0 OR MIT.
EOF
  chmod 0755 "$pkg_root/DEBIAN"
  chmod 0644 "$pkg_root/DEBIAN/control"
}

main() {
  _parse_args "$@"
  _validate_inputs

  mkdir -p "$OUT_DIR"
  local pkg_root installed_size deb_path
  work="$(mktemp -d)" # not local: the trap runs after main returns
  trap 'rm -rf "${work:?}"' EXIT

  pkg_root="$work/dotfiles-cli_${VERSION}_all"
  mkdir -p "$pkg_root/DEBIAN"

  # Avoid colliding with Ubuntu/Debian's bash-completion package, which owns
  # /usr/share/bash-completion/completions/dot (for Graphviz).
  make -C "$SOURCE_DIR" install PREFIX=/usr BASHCOMPDIR=/etc/bash_completion.d DESTDIR="$pkg_root" >&2
  installed_size="$(du -sk "$pkg_root/usr" | awk '{print $1}')"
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
  dpkg-deb --root-owner-group --build "$pkg_root" "$deb_path" >/dev/null
  printf '%s\n' "$deb_path"
}

main "$@"

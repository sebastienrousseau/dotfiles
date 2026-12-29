#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Cross-compile the 4 Go helper binaries (dot-ui, dot-ai-tui, dot-mcp,
# dot-policy) into deterministic per-OS/arch tarballs + SHA256SUMS (P1.11), with
# the licence texts of what is in them.
# Zero third-party release tooling required.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: build-go-helpers.sh --version <X.Y.Z> [--output <dir>] [--targets "os/arch ..."]

Options:
  --version <ver>       Release version injected as main.version (required)
  --output <dir>        Output directory for tarballs + SHA256SUMS (default: dist)
  --targets "<list>"    Space-separated GOOS/GOARCH targets
                        (default: "linux/amd64 linux/arm64 darwin/amd64 darwin/arm64
                        windows/amd64 windows/arm64")

  -h, --help            Show this help text

Each archive holds the four programs, named <helper>.exe for Windows, whose
own tar (Windows 10 and later) unpacks it, SOURCES (a digest of the source
of each) and the licence texts.
EOF
}

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=../../lib/dot/install-go-helper.sh
source "$REPO_ROOT/lib/dot/install-go-helper.sh"
HELPERS=(dot-ui dot-ai-tui dot-mcp dot-policy)
VERSION=""
OUT_DIR="dist"
TARGETS="linux/amd64 linux/arm64 darwin/amd64 darwin/arm64 windows/amd64 windows/arm64"

_parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --version)
        VERSION="${2:-}"
        shift 2
        ;;
      --output)
        OUT_DIR="${2:-}"
        shift 2
        ;;
      --targets)
        TARGETS="${2:-}"
        shift 2
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      *)
        printf 'build-go-helpers.sh: unknown option: %s\n' "$1" >&2
        usage >&2
        exit 2
        ;;
    esac
  done
}

# _build_helpers <goos> <goarch> <folder>: the four programs.
_build_helpers() {
  local goos="$1" goarch="$2" stage="$3" exe="" helper src_dir
  [[ "$goos" != windows ]] || exe=.exe
  for helper in "${HELPERS[@]}"; do
    src_dir="$REPO_ROOT/defaults/dot_local/share/$helper"
    [[ -f "$src_dir/go.mod" ]] || {
      printf 'build-go-helpers.sh: missing Go module: %s\n' "$src_dir" >&2
      return 1
    }
    (
      cd "$src_dir"
      CGO_ENABLED=0 GOOS="$goos" GOARCH="$goarch" GOROOT="" GOTOOLCHAIN=local \
        go build -trimpath -ldflags="-s -w -X main.version=${VERSION}" \
        -o "$stage/$helper$exe" .
    )
    # What it is built from, for lib/dot/install-go-helper.sh to compare.
    printf '%s  %s\n' "$(dot_go_source_digest "$src_dir")" "$helper" >>"$stage/SOURCES"
    chmod 0755 "${stage:?}/$helper$exe"
  done
}

# _linked_modules <goos> <goarch>: "<module>@<version> <folder>" for each
# module linked into a helper for that target.
_linked_modules() {
  local helper
  for helper in "${HELPERS[@]}"; do
    (
      cd "$REPO_ROOT/defaults/dot_local/share/$helper"
      CGO_ENABLED=0 GOOS="$1" GOARCH="$2" GOROOT="" GOTOOLCHAIN=local go list -deps \
        -f '{{with .Module}}{{if not .Main}}{{.Path}}@{{.Version}} {{.Dir}}{{end}}{{end}}' .
    ) || return 1
  done | sed '/^$/d' | LC_ALL=C sort -u
}

# _licence_files <folder>: the licence and notice files in it or, where a
# module has none, the README that states its licence.
_licence_files() {
  local file found=0
  for file in "$1"/LICENSE* "$1"/LICENCE* "$1"/COPYING* "$1"/NOTICE*; do
    [[ -f "$file" ]] || continue
    found=1
    printf '%s\n' "$file"
  done
  [[ "$found" -eq 1 ]] || grep -liE '^#+ *licen[cs]e' "$1"/README* 2>/dev/null
}

# _licence_texts <name> <folder>: those files' text. A module without any
# stops the build: its terms would go unsaid.
_licence_texts() {
  local file files
  files="$(_licence_files "$2")" || {
    printf 'build-go-helpers.sh: no licence text in %s\n' "$1" >&2
    return 1
  }
  while IFS= read -r file; do
    printf '\n==== %s: %s ====\n\n' "$1" "${file##*/}"
    cat "$file"
  done <<<"$files"
}

# _add_licences <goos> <goarch> <folder>: this project's two licences, and
# those of the Go standard library and modules the programs contain, which
# ask to go with every copy.
_add_licences() {
  local modules name dir out="$3/THIRD-PARTY-LICENSES.txt"
  install -m 0644 "$REPO_ROOT/LICENSE-APACHE" "$REPO_ROOT/LICENSE-MIT" "$3/"
  modules="$(_linked_modules "$1" "$2")"
  printf 'The programs in this archive contain the Go standard library and these modules.\n' >"$out"
  _licence_texts "Go standard library" "$(GOROOT="" GOTOOLCHAIN=local go env GOROOT)" >>"$out"
  while read -r name dir; do
    [[ -z "$name" ]] || _licence_texts "$name" "$dir" >>"$out"
  done <<<"$modules"
  chmod 0644 "${out:?}"
}

# _archive <folder> <file>: the folder's files, sorted, with no owner, one date
# and plain modes. gzip makes the bytes, not Python: its zlib differs between systems.
_archive() {
  python3 - "$1" <<'PY' | gzip -n -9 >"$2"
import pathlib, sys, tarfile

with tarfile.open(fileobj=sys.stdout.buffer, mode="w|", format=tarfile.GNU_FORMAT) as tf:
    for entry in sorted(pathlib.Path(sys.argv[1]).iterdir(), key=lambda p: p.name):
        ti = tf.gettarinfo(str(entry), arcname=entry.name)
        ti.uid = ti.gid = 0
        ti.uname = ti.gname = ""
        ti.mtime = 315532800
        ti.mode = 0o755 if ti.mode & 0o100 else 0o644  # not the builder's umask
        with entry.open("rb") as f:
            tf.addfile(ti, f)
PY
}

_build_target() {
  local target="$1" work="$2" goos goarch name
  goos="${target%/*}"
  goarch="${target#*/}"
  name="dot-helpers-${VERSION}-${goos}-${goarch}"
  mkdir -p "$work/$name"
  _build_helpers "$goos" "$goarch" "$work/$name"
  _add_licences "$goos" "$goarch" "$work/$name"
  _archive "$work/$name" "$OUT_DIR/$name.tar.gz"
  printf 'built %s\n' "$OUT_DIR/$name.tar.gz"
}

main() {
  _parse_args "$@"
  if [[ -z "$VERSION" ]]; then
    printf 'build-go-helpers.sh: --version is required\n' >&2
    usage >&2
    exit 2
  fi
  command -v go >/dev/null 2>&1 || {
    printf 'build-go-helpers.sh: go toolchain not found on PATH\n' >&2
    exit 1
  }

  mkdir -p "$OUT_DIR"
  local target
  # work is global: the EXIT trap runs after main has returned.
  work="$(mktemp -d "${TMPDIR:-/tmp}/dot-helpers-build.XXXXXX")"
  trap 'rm -rf "${work:?}"' EXIT

  for target in $TARGETS; do
    _build_target "$target" "$work"
  done

  (
    cd "$OUT_DIR"
    if command -v sha256sum >/dev/null 2>&1; then
      sha256sum dot-helpers-"${VERSION}"-*.tar.gz >"dot-helpers-${VERSION}.SHA256SUMS"
    else
      shasum -a 256 dot-helpers-"${VERSION}"-*.tar.gz >"dot-helpers-${VERSION}.SHA256SUMS"
    fi
  )
}

main "$@"

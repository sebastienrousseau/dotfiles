#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Cross-compile the 4 Go helper binaries (dot-ui, dot-ai-tui, dot-mcp,
# dot-policy) into deterministic per-OS/arch tarballs + SHA256SUMS (P1.11).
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

Each archive holds the four programs, named <helper>.exe for Windows, whose
own tar (Windows 10 and later) unpacks it, and SOURCES, a digest of the source
of each.
  -h, --help            Show this help text
EOF
}

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=../../lib/dot/install-go-helper.sh
source "$REPO_ROOT/lib/dot/install-go-helper.sh"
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

_build_target() {
  local target="$1" work="$2" goos goarch exe="" stage helper src_dir
  goos="${target%/*}"
  goarch="${target#*/}"
  [[ "$goos" != windows ]] || exe=.exe
  stage="$work/dot-helpers-${VERSION}-${goos}-${goarch}"
  mkdir -p "$stage"

  for helper in dot-ui dot-ai-tui dot-mcp dot-policy; do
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
    chmod 0755 "$stage/$helper$exe"
  done

  local archive="$OUT_DIR/dot-helpers-${VERSION}-${goos}-${goarch}.tar.gz"
  python3 - "$stage" "$archive" <<'PY'
import gzip, io, pathlib, sys, tarfile

stage = pathlib.Path(sys.argv[1])
archive = pathlib.Path(sys.argv[2])
buf = io.BytesIO()
with tarfile.open(fileobj=buf, mode="w", format=tarfile.GNU_FORMAT) as tf:
    for entry in sorted(stage.iterdir(), key=lambda p: p.name):
        ti = tf.gettarinfo(str(entry), arcname=entry.name)
        ti.uid = ti.gid = 0
        ti.uname = ti.gname = ""
        ti.mtime = 315532800
        with entry.open("rb") as f:
            tf.addfile(ti, f)
with archive.open("wb") as raw, gzip.GzipFile("", "wb", fileobj=raw, compresslevel=9, mtime=0) as gz:
    gz.write(buf.getvalue())
PY
  printf 'built %s\n' "$archive"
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

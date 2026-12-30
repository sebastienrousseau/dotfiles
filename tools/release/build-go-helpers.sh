#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Compile the helpers (dot-ui and dot-ai-tui, terminal programs in Rust;
# dot-mcp and dot-policy, in Go) into deterministic per-OS/arch tarballs +
# SHA256SUMS (P1.11), with the licence texts of what is in them.
# Zero third-party release tooling required: Rust's own linker makes the
# static programs for Linux. Only Apple's makes those for macOS, so their
# archives are built on a Mac (release-build.yml).
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: build-go-helpers.sh --version <X.Y.Z> [--output <dir>] [--targets "os/arch ..."]
       build-go-helpers.sh --version <X.Y.Z> [--output <dir>] --checksums

Options:
  --version <ver>       Release version that the programs print (required)
  --output <dir>        Output directory for tarballs + SHA256SUMS (default: dist)
  --targets "<list>"    Space-separated GOOS/GOARCH targets
                        (default: "linux/amd64 linux/arm64 darwin/amd64 darwin/arm64
                        windows/amd64 windows/arm64"). darwin needs a Mac.
  --checksums           Build nothing: write SHA256SUMS for the archives that
                        are in <dir>, whichever computers built them

  -h, --help            Show this help text

Each archive holds dot-ui, dot-ai-tui, dot-mcp and dot-policy, SOURCES (a
digest of the source of each) and the licence texts. One for Windows, whose own
tar (Windows 10 and later) unpacks it, holds dot-mcp.exe and dot-policy.exe:
the other two draw on macOS and Linux terminals only.
EOF
}

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=../../lib/dot/install-go-helper.sh
source "$REPO_ROOT/lib/dot/install-go-helper.sh"
SHARE="$REPO_ROOT/defaults/dot_local/share"
VERSION=""
CHECKSUMS_ONLY=0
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
      --checksums)
        CHECKSUMS_ONLY=1
        shift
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

# _helpers <goos>: the programs that system gets.
_helpers() {
  [[ "$1" == windows ]] || printf '%s\n' dot-ui dot-ai-tui
  printf '%s\n' dot-mcp dot-policy
}

# _rust_target <goos> <goarch>: Rust's name for it. musl: a program that runs
# on every Linux, whatever C library that has.
_rust_target() {
  local cpu=x86_64
  [[ "$2" != arm64 ]] || cpu=aarch64
  case "$1" in
    linux) printf '%s-unknown-linux-musl\n' "$cpu" ;;
    darwin) printf '%s-apple-darwin\n' "$cpu" ;;
    *) return 1 ;;
  esac
}

# _compile_go <folder> <goos> <goarch> <file>
_compile_go() (
  cd "$1"
  CGO_ENABLED=0 GOOS="$2" GOARCH="$3" GOROOT="" GOTOOLCHAIN=local \
    go build -trimpath -ldflags="-s -w -X main.version=${VERSION}" -o "$4" .
)

# _compile_rust <folder> <goos> <goarch> <file>: the folders of this computer
# are not named in the program, so that any computer makes the same bytes. The
# settings a user may have for cargo (a wrapper, a linker, flags) do not count.
_compile_rust() (
  cd "$1"
  target="$(_rust_target "$2" "$3")"
  flags="--remap-path-prefix=$PWD=/dot --remap-path-prefix=${CARGO_HOME:-$HOME/.cargo}=/cargo"
  if [[ "$2" == linux ]]; then
    flags="$flags -Clinker=rust-lld -Clinker-flavor=ld.lld -Clink-self-contained=yes"
  fi
  DOT_VERSION="$VERSION" RUSTFLAGS="$flags" RUSTC_WRAPPER="" CARGO_INCREMENTAL=0 \
    CARGO_TARGET_DIR="$work/cargo" \
    cargo build --quiet --release --locked --target "$target"
  install -m 0755 "$work/cargo/$target/release/$(basename "$1")" "$4"
)

# _build_helpers <goos> <goarch> <folder>: the programs of that system.
_build_helpers() {
  local goos="$1" goarch="$2" stage="$3" exe="" helper src_dir compile
  [[ "$goos" != windows ]] || exe=.exe
  for helper in $(_helpers "$goos"); do
    src_dir="$SHARE/$helper"
    [[ -f "$src_dir/go.mod" || -f "$src_dir/Cargo.toml" ]] || {
      printf 'build-go-helpers.sh: no source of a program: %s\n' "$src_dir" >&2
      return 1
    }
    compile=_compile_go
    if dot_helper_is_rust "$src_dir"; then compile=_compile_rust; fi
    "$compile" "$src_dir" "$goos" "$goarch" "$stage/$helper$exe"
    # What it is built from, for lib/dot/install-go-helper.sh to compare.
    printf '%s  %s\n' "$(dot_helper_source_digest "$src_dir")" "$helper" >>"$stage/SOURCES"
    chmod 0755 "${stage:?}/$helper$exe"
  done
}

# _go_modules <folder> <goos> <goarch>: "<module>@<version> <folder>" for each
# module linked into the program there.
_go_modules() (
  cd "$1"
  CGO_ENABLED=0 GOOS="$2" GOARCH="$3" GOROOT="" GOTOOLCHAIN=local go list -deps \
    -f '{{with .Module}}{{if not .Main}}{{.Path}}@{{.Version}} {{.Dir}}{{end}}{{end}}' .
)

# _rust_crates <folder> <goos> <goarch>: the same for crates. What only tests
# or a build script need is not in the program.
_rust_crates() (
  cd "$1"
  cargo metadata --format-version 1 --locked --filter-platform "$(_rust_target "$2" "$3")" |
    python3 -c '
import json, os, sys

metadata = json.load(sys.stdin)
nodes = {node["id"]: node["deps"] for node in metadata["resolve"]["nodes"]}
linked, waiting = set(), [metadata["resolve"]["root"]]
while waiting:
    for dep in nodes[waiting.pop()]:
        if dep["pkg"] not in linked and any(k["kind"] is None for k in dep["dep_kinds"]):
            linked.add(dep["pkg"])
            waiting.append(dep["pkg"])
for package in metadata["packages"]:
    if package["id"] in linked:
        print(package["name"] + "@" + package["version"], os.path.dirname(package["manifest_path"]))
'
)

# _linked_modules <goos> <goarch>: what is linked into the programs of that
# system, each once.
_linked_modules() {
  local helper list
  for helper in $(_helpers "$1"); do
    list=_go_modules
    if dot_helper_is_rust "$SHARE/$helper"; then list=_rust_crates; fi
    "$list" "$SHARE/$helper" "$1" "$2" || return 1
  done | sed '/^$/d' | LC_ALL=C sort -u
}

# _has_rust <goos>: whether a program of that system is a Rust one.
_has_rust() {
  local helper
  for helper in $(_helpers "$1"); do
    if dot_helper_is_rust "$SHARE/$helper"; then return 0; fi
  done
  return 1
}

# _licence_files <folder>: the licence and notice files in it or, where a
# module has none, the README that states its licence.
_licence_files() {
  local file found=0
  for file in "$1"/LICENSE* "$1"/LICENCE* "$1"/COPYING* "$1"/NOTICE* "$1"/THIRD-PARTY*; do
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
# those of the standard libraries, modules and crates the programs contain,
# which ask to go with every copy. Rust keeps those of its library, and of the
# C library in a static program, in one page.
_add_licences() {
  local modules name dir page out="$3/THIRD-PARTY-LICENSES.txt"
  install -m 0644 "$REPO_ROOT/LICENSE-APACHE" "$REPO_ROOT/LICENSE-MIT" "$3/"
  modules="$(_linked_modules "$1" "$2")"
  printf 'The programs in this archive contain the Go standard library and these modules and crates.\n' >"$out"
  _licence_texts "Go standard library" "$(GOROOT="" GOTOOLCHAIN=local go env GOROOT)" >>"$out"
  while read -r name dir; do
    [[ -z "$name" ]] || _licence_texts "$name" "$dir" >>"$out"
  done <<<"$modules"
  chmod 0644 "${out:?}"
  if _has_rust "$1"; then
    page="$(rustc --print sysroot)/share/doc/rust/COPYRIGHT-library.html"
    printf '\nThe licences of the Rust standard library: RUST-LIBRARY-LICENSES.html.\n' >>"$out"
    install -m 0644 "$page" "$3/RUST-LIBRARY-LICENSES.html"
  fi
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

# _write_checksums: of every archive of this version in the output folder.
_write_checksums() (
  cd "$OUT_DIR"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum dot-helpers-"${VERSION}"-*.tar.gz >"dot-helpers-${VERSION}.SHA256SUMS"
  else
    shasum -a 256 dot-helpers-"${VERSION}"-*.tar.gz >"dot-helpers-${VERSION}.SHA256SUMS"
  fi
)

# _need <command>...: stop unless each is there.
_need() {
  local tool
  for tool in "$@"; do
    command -v "$tool" >/dev/null 2>&1 || {
      printf 'build-go-helpers.sh: %s not found on PATH\n' "$tool" >&2
      exit 1
    }
  done
}

# _check_targets: say at once what this computer cannot build.
_check_targets() {
  local target
  for target in $TARGETS; do
    _has_rust "${target%/*}" || continue
    _need cargo rustc
    [[ "$target" != darwin/* || "$(uname -s)" == Darwin ]] || {
      printf 'build-go-helpers.sh: %s needs a Mac: only Apple'"'"'s linker makes its programs. Name the others with --targets.\n' "$target" >&2
      exit 1
    }
  done
}

main() {
  _parse_args "$@"
  if [[ -z "$VERSION" ]]; then
    printf 'build-go-helpers.sh: --version is required\n' >&2
    usage >&2
    exit 2
  fi
  mkdir -p "$OUT_DIR"
  if [[ "$CHECKSUMS_ONLY" -eq 1 ]]; then
    _write_checksums
    return
  fi
  _need go
  _check_targets

  local target
  # work is global: the EXIT trap runs after main has returned.
  work="$(mktemp -d "${TMPDIR:-/tmp}/dot-helpers-build.XXXXXX")"
  trap 'rm -rf "${work:?}"' EXIT

  for target in $TARGETS; do
    _build_target "$target" "$work"
  done
  _write_checksums
}

main "$@"

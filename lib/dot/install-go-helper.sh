#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The compiled helpers (dot-ui and dot-ai-tui, which are Rust; dot-mcp and
# dot-policy, which are Go) from the release's signed archive, so an apply
# compiles nothing (P1.16). Sourced by the go-build-command template,
# install/provision/run_onchange_27-go-tools.sh and
# tools/release/build-go-helpers.sh. Whenever the archive is not used, one
# line on stderr says why.
#
# Sourced by the above; inherits set -euo pipefail. Bash 3.2 compatible;
# defines functions only.

# shellcheck source=verified-download.sh
source "${BASH_SOURCE[0]%/*}/verified-download.sh"

# dot_go_path: where Go keeps its folder (GOPATH) while a helper is compiled.
# The user's, when there is one; else the cache, so that a user who never uses
# Go gets no ~/go, whose files are read-only besides. For a subshell.
dot_go_path() {
  local path
  path="$(go env GOPATH 2>/dev/null)" || return 0
  [[ "$path" == "$HOME/go" && ! -e "$path" ]] || return 0
  export GOPATH="${XDG_CACHE_HOME:-$HOME/.cache}/dot/go" GOFLAGS="${GOFLAGS:+$GOFLAGS }-modcacherw"
}

_dot_helper_platform() {
  local os arch
  case "$(uname -s)" in
    Linux) os="linux" ;;
    Darwin) os="darwin" ;;
    *) return 1 ;;
  esac
  case "$(uname -m)" in
    x86_64 | amd64) arch="amd64" ;;
    arm64 | aarch64) arch="arm64" ;;
    *) return 1 ;;
  esac
  printf '%s-%s\n' "$os" "$arch"
}

# dot_helper_is_rust <dir>: whether the helper in <dir> is a Rust program.
dot_helper_is_rust() {
  [[ -f "$1/Cargo.toml" ]]
}

# dot_helper_compiler <dir>: cargo or go, whichever compiles the helper there.
dot_helper_compiler() {
  if dot_helper_is_rust "$1"; then echo cargo; else echo go; fi
}

# dot_cargo_path: find the cargo that a first setup has just installed, which
# no shell has on PATH yet. Last, so it overrides nothing. For a subshell.
dot_cargo_path() {
  export PATH="$PATH:${CARGO_HOME:-$HOME/.cargo}/bin"
}

# dot_compile_rust_helper <dir> <version>: compile it, and print the path of
# the binary. All of it goes into the cache, none beside the source.
dot_compile_rust_helper() (
  name="$(basename "$1")"
  target="${XDG_CACHE_HOME:-$HOME/.cache}/dot/rust/$name"
  dot_cargo_path
  cd "$1" || return 1
  DOT_VERSION="$2" CARGO_TARGET_DIR="$target" cargo build --quiet --release --locked >&2 || return 1
  printf '%s\n' "$target/release/$name"
)

# dot_helper_source_digest <dir>: one SHA-256 for all a helper is built from. The
# archive records it, so a checkout that moved on since the release, or was
# edited, gets a build of its own source and not the release's binary. Tests do
# not count: an apply leaves them out (defaults/.chezmoiignore.tmpl).
dot_helper_source_digest() (
  set -o pipefail
  cd "$1" || return 1
  export LC_ALL=C # for sort too: the order is part of the digest
  if dot_helper_is_rust .; then
    files="$(find src -type f | sort)"
    files="$files"$'\n'"Cargo.toml"$'\n'"Cargo.lock"
  else
    files="$(printf '%s\n' *.go go.mod go.sum)"
  fi
  while IFS= read -r f; do
    case "$f" in
      *_test.go | */tests/* | */tests.rs | *_tests.rs) continue ;;
      */testing.rs | */test_folder.rs | */fuzzing.rs) continue ;;
    esac
    [[ -f "$f" ]] || continue
    printf '%s %s\n' "$f" "$(_dot_sha256_file "$f")"
  done <<<"$files" | _dot_sha256_file -
)

# _dot_no_release_binary <reason>: say it; always fails.
_dot_no_release_binary() {
  printf 'The release binary is not used: %s.\n' "$1" >&2
  return 1
}

# _dot_helpers_by_mise <url> <version> <asset> <file>: download the archive and
# hold it to the SHA-256 in GitHub's build attestation, which mise checks.
_dot_helpers_by_mise() {
  local rc=0 want
  _dot_fetch "$1" "$4" 2>/dev/null || rc=$?
  case "$rc" in
    0) ;;
    22) _dot_no_release_binary "v$2 has no $3 (is that version released yet?)" || return 1 ;;
    *) _dot_no_release_binary "$1 could not be downloaded (curl exit $rc)" || return 1 ;;
  esac
  want="$(dot_attested_sha256 "$DOT_HELPER_REPO" "$2" "$3")" ||
    _dot_no_release_binary "mise found no valid build attestation for $3" || return 1
  [[ "$(_dot_sha256_file "$4")" == "$want" ]] ||
    _dot_no_release_binary "$3 is NOT the file its build attestation names, so it was changed" || return 1
}

# _dot_helpers_archive <version> <asset> <file>: the archive, its signature
# checked by mise, which a set-up machine has, or else by cosign. The workflow
# that publishes it signed it or, for SLSA level 3, the one that builds it.
_dot_helpers_archive() {
  local url
  url="${DOTFILES_RELEASE_BASE_URL:-https://github.com/$DOT_HELPER_REPO/releases/download/v$1}/$2"
  if [[ "${DOTFILES_INSECURE:-0}" != "1" ]] && command -v mise >/dev/null 2>&1; then
    _dot_helpers_by_mise "$url" "$1" "$2" "$3"
  elif [[ "${DOTFILES_INSECURE:-0}" == "1" ]] || command -v cosign >/dev/null 2>&1; then
    download_verified_sigstore_asset "$url" "$url.sigstore.json" "$3" \
      "^https://github\\.com/$DOT_HELPER_REPO/\\.github/workflows/release-(package-dot|build)\\.yml@refs/tags/v${1//./\\.}\$" ||
      _dot_no_release_binary "$2 could not be downloaded and verified"
  else
    _dot_no_release_binary "neither mise nor cosign is here to check its signature"
  fi
}

# _dot_fetch_helpers <version> <platform> <dir>: unpack the verified archive
# into <dir>, which exists only once it is complete, and drop older versions.
_dot_fetch_helpers() (
  root="$(dirname "$3")"
  mkdir -p "$root" && work="$(mktemp -d "$root/.fetch.XXXXXX")" || return 1
  trap 'rm -rf "${work:?}"' EXIT
  _dot_helpers_archive "$1" "dot-helpers-$1-$2.tar.gz" "$work/archive" || return 1
  mkdir "$work/unpacked"
  tar -xzf "$work/archive" -C "$work/unpacked" 2>/dev/null ||
    _dot_no_release_binary "its archive could not be unpacked" || return 1
  find "${root:?}" -mindepth 1 -maxdepth 1 ! -name '.fetch.*' -exec rm -rf {} +
  mv "${work:?}/unpacked" "${3:?}"
)

# _dot_helpers_dir <version>: print the folder of the unpacked, verified archive
# of <version>, downloaded once and kept in the user's cache. What
# DOTFILES_INSECURE=1 lets through unverified is kept apart.
_dot_helpers_dir() {
  local plat dir
  if [[ "${DOT_BUILD_FROM_SOURCE:-0}" == "1" ]]; then
    _dot_no_release_binary "DOT_BUILD_FROM_SOURCE=1 is set" || return 1
  fi
  plat="$(_dot_helper_platform)" ||
    _dot_no_release_binary "none is made for $(uname -s) on $(uname -m)" || return 1
  dir="${XDG_CACHE_HOME:-$HOME/.cache}/dot/go-helpers/$1-$plat"
  [[ "${DOTFILES_INSECURE:-0}" != "1" ]] || dir="$dir-unverified"
  [[ -d "$dir" ]] || _dot_fetch_helpers "$1" "$plat" "$dir" || return 1
  printf '%s\n' "$dir"
}

# dot_prebuilt_go_helper <name> <version> <source_dir>: print the path of a
# verified release binary built from exactly the source in <source_dir>, or
# fail having said why there is none.
dot_prebuilt_go_helper() (
  DOT_HELPER_REPO="${DOTFILES_RELEASE_REPO:-sebastienrousseau/dotfiles}"
  umask 077
  dir="$(_dot_helpers_dir "$2")" || return 1
  grep -qxF "$(dot_helper_source_digest "$3")  $1" "$dir/SOURCES" 2>/dev/null ||
    _dot_no_release_binary "v$2 was built from other source than $3" || return 1
  [[ -f "$dir/$1" ]] || _dot_no_release_binary "v$2 has no $1" || return 1
  printf '%s\n' "$dir/$1"
)

# dot_install_prebuilt_go_helper <name> <version> <dest> <source_dir>: put that
# binary at <dest>, in one step.
dot_install_prebuilt_go_helper() (
  binary="$(dot_prebuilt_go_helper "$1" "$2" "$4")" || return 1
  mkdir -p "$(dirname "$3")" && tmp="$(mktemp "$3.XXXXXX")" || return 1
  if ! { cp "$binary" "$tmp" && chmod 0755 "${tmp:?}" && mv -f "${tmp:?}" "${3:?}"; }; then
    rm -f "${tmp:?}"
    return 1
  fi
)

# _dot_program_pin <name>: "<sha256>  <address>" of the archive of that program
# for this computer in programs.sha256. Fails without a word when it has none.
_dot_program_pin() {
  local pins="${BASH_SOURCE[0]%/*}/programs.sha256" platform
  [[ -r "$pins" && "$(<"$pins")" == *"/$1-"* ]] || return 1
  platform="$(_dot_helper_platform)" || return 1
  awk -v name="$1" -v end="-$platform.tar.gz" '
    length($1) == 64 && $2 ~ /^https:/ {
      file = $2; sub(/.*\//, "", file)
      at = length(file) - length(end)
      if (index(file, name "-") == 1 && substr(file, at + 1) == end &&
          substr(file, length(name) + 2, at - length(name) - 1) ~ /^[0-9.]+$/) { print; found = 1; exit }
    }
    END { exit !found }' "$pins"
}

# _dot_fetch_pinned <pin> <file>: that archive, when it has that digest.
_dot_fetch_pinned() {
  local url="${1##* }"
  _dot_fetch "$url" "$2" 2>/dev/null ||
    _dot_no_release_binary "$url could not be downloaded" || return 1
  _dot_asset_verified "$2" "${1%% *}" 104857600 "$url" "${url##*/}"
}

# dot_install_pinned_program <name> <destination>: install the program from the
# release of its own repository. Status 2, without a word or a download, when
# this release of the dotfiles names no file of it; 1, with the reason, when the
# file is not that one. What was installed before then stays.
dot_install_pinned_program() (
  pin="$(_dot_program_pin "$1")" || exit 2
  url="${pin##* }"
  umask 077
  mkdir -p "$(dirname "$2")" && work="$(mktemp -d "$2.XXXXXX")" || exit 1
  trap 'rm -rf "${work:?}"' EXIT
  _dot_fetch_pinned "$pin" "$work/archive" || exit 1
  tar -xzOf "$work/archive" "$1" >"$work/program" 2>/dev/null ||
    _dot_no_release_binary "${url##*/} has no $1" || exit 1
  chmod 0755 "$work/program" && mv -f "$work/program" "$2"
)

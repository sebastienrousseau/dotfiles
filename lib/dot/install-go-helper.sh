#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The Go helpers (dot-ui, dot-ai-tui, dot-mcp, dot-policy) from the release's
# signed archive, so an apply compiles nothing (P1.16). Sourced by the
# go-build-command template, install/provision/run_onchange_27-go-tools.sh and
# tools/release/build-go-helpers.sh. Whenever the archive is not used, one
# line on stderr says why.
#
# Sourced by the above; inherits set -euo pipefail. Bash 3.2 compatible;
# defines functions only.

# shellcheck source=verified-download.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/verified-download.sh"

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

# dot_go_source_digest <dir>: one SHA-256 for all a helper is built from. The
# archive records it, so a checkout that moved on since the release, or was
# edited, gets a build of its own source and not the release's binary.
dot_go_source_digest() (
  set -o pipefail
  cd "$1" || return 1
  LC_ALL=C
  for f in *.go go.mod go.sum; do
    [[ -f "$f" && "$f" != *_test.go ]] || continue
    printf '%s %s\n' "$f" "$(_dot_sha256_file "$f")"
  done | _dot_sha256_file -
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
# checked by mise, which a set-up machine has, or else by cosign.
_dot_helpers_archive() {
  local url
  url="${DOTFILES_RELEASE_BASE_URL:-https://github.com/$DOT_HELPER_REPO/releases/download/v$1}/$2"
  if [[ "${DOTFILES_INSECURE:-0}" != "1" ]] && command -v mise >/dev/null 2>&1; then
    _dot_helpers_by_mise "$url" "$1" "$2" "$3"
  elif [[ "${DOTFILES_INSECURE:-0}" == "1" ]] || command -v cosign >/dev/null 2>&1; then
    download_verified_sigstore_asset "$url" "$url.sigstore.json" "$3" \
      "^https://github\\.com/$DOT_HELPER_REPO/\\.github/workflows/release-package-dot\\.yml@refs/tags/v${1//./\\.}\$" ||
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
  grep -qxF "$(dot_go_source_digest "$3")  $1" "$dir/SOURCES" 2>/dev/null ||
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

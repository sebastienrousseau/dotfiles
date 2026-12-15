#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Fail-closed installer for pre-built Go helper binaries (P1.16 / WP-B3.3).
# Sourced by go-build-command or tests. Uses download_verified_sigstore_asset
# from lib/dot/verified-download.sh so no unverified binary is ever executed.
#
# Bash 3.2 compatible.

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

_dot_helper_args_ok() {
  [[ "${DOT_BUILD_FROM_SOURCE:-0}" != "1" ]] && [[ -n "$1" && -n "$2" && -n "$3" && "$2" != "dev" ]]
}

# dot_install_prebuilt_go_helper <name> <version> <dest_path>
# Returns 0 when verified pre-built binary is atomically installed at <dest_path>.
# Returns 1 when DOT_BUILD_FROM_SOURCE=1, platform unsupported, or download/verify fails.
dot_install_prebuilt_go_helper() (
  set -euo pipefail
  local name="$1" version="$2" dest="$3"
  _dot_helper_args_ok "$name" "$version" "$dest" || return 1

  local plat repo base_url archive_url bundle_url work tmp_tar tmp_bin
  plat="$(_dot_helper_platform)" || return 1
  repo="${DOTFILES_RELEASE_REPO:-sebastienrousseau/dotfiles}"
  base_url="${DOTFILES_RELEASE_BASE_URL:-https://github.com/${repo}/releases/download/v${version}}"
  archive_url="${base_url}/dot-helpers-${version}-${plat}.tar.gz"
  bundle_url="${archive_url}.sigstore.json"

  local self_dir
  self_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  # shellcheck source=verified-download.sh
  source "$self_dir/verified-download.sh"

  umask 077
  work="$(mktemp -d "${TMPDIR:-/tmp}/dot-helper-dl.XXXXXX")"
  trap 'rm -rf "$work"' EXIT
  tmp_tar="$work/helpers.tar.gz"

  download_verified_sigstore_asset "$archive_url" "$bundle_url" "$tmp_tar" >/dev/null 2>&1 || return 1
  tar -xzf "$tmp_tar" -C "$work" "$name" >/dev/null 2>&1 || return 1
  tmp_bin="$work/$name"
  [[ -f "$tmp_bin" ]] || return 1
  chmod 0755 "$tmp_bin"
  mkdir -p "$(dirname "$dest")"
  mv -f "$tmp_bin" "$dest"
)

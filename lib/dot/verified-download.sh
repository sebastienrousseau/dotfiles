#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by installer and provisioning scripts; inherits set -euo pipefail

[[ "${_DOT_VERIFIED_DOWNLOAD_LOADED:-0}" == "1" ]] && return 0
_DOT_VERIFIED_DOWNLOAD_LOADED=1

_dot_sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    printf 'SHA-256 verifier not found (need sha256sum or shasum) [dot.cli.E0009]\n' >&2
    return 127
  fi
}

_dot_installer_manifest() {
  if [[ -n "${DOTFILES_INSTALLER_MANIFEST:-}" ]]; then
    printf '%s\n' "$DOTFILES_INSTALLER_MANIFEST"
    return
  fi
  local lib_dir
  lib_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  printf '%s/security/remote-installers.sha256\n' "$(cd "$lib_dir/../.." && pwd)"
}

# _dot_fetch <url> <file> [curl option]...: HTTPS only, TLS 1.2 or newer.
_dot_fetch() {
  local url="$1" file="$2"
  shift 2
  curl --proto '=https' --tlsv1.2 -fsSL "$@" -o "$file" "$url"
}

# _dot_size_allowed <file> <max bytes> <what> <url>: false, after saying so,
# for an empty file or one over the limit.
_dot_size_allowed() {
  local size
  size="$(wc -c <"$1" | tr -d '[:space:]')"
  if ((size == 0 || size > $2)); then
    printf '%s size outside allowed range: %s bytes (%s) [dot.security.E0001]\n' "$3" "$size" "$4" >&2
    return 1
  fi
}

# _dot_installer_digest <url>: the SHA-256 the manifest pins for it; false,
# after saying why, when there is none.
_dot_installer_digest() {
  local url="$1" manifest expected
  manifest="$(_dot_installer_manifest)"
  [[ -r "$manifest" ]] || {
    printf 'Installer checksum manifest not readable: %s [dot.security.E0002]\n' "$manifest" >&2
    return 1
  }
  expected="$(awk -v url="$url" '$2 == url {print $1; exit}' "$manifest")"
  [[ "$expected" =~ ^[0-9a-f]{64}$ ]] || {
    printf 'Installer URL is not checksum-pinned: %s [dot.security.E0002]\n' "$url" >&2
    return 1
  }
  printf '%s\n' "$expected"
}

# _dot_script_verified <file> <sha256> <max bytes> <url>: the downloaded
# installer has the pinned size and digest and starts with a #! line.
_dot_script_verified() {
  local file="$1" expected="$2" url="$4" actual
  _dot_size_allowed "$file" "$3" "Installer" "$url" || return 1
  actual="$(_dot_sha256_file "$file")" || return 1
  if [[ "$actual" != "$expected" ]]; then
    printf 'Installer checksum mismatch: %s [dot.security.E0001]\nExpected: %s\nActual:   %s\n' "$url" "$expected" "$actual" >&2
    return 1
  fi
  if [[ "$(LC_ALL=C head -c 2 "$file" | tr -d '\0')" != '#!' ]]; then
    printf 'Verified artifact is not an executable script: %s [dot.security.E0001]\n' "$url" >&2
    return 1
  fi
}

# download_verified_script <url> <destination> [max_bytes] [user_agent]:
# Download an installer whose SHA-256 is pinned in
# security/remote-installers.sha256. Nothing is left at the destination when
# a check fails.
download_verified_script() (
  local url="$1"
  local destination="$2"
  local max_bytes="${3:-524288}"
  local user_agent="${4:-dotfiles-verified-bootstrap/1}"
  local expected

  [[ "$url" == https://* ]] || {
    printf 'Refusing non-HTTPS installer URL: %s [dot.security.E0003]\n' "$url" >&2
    return 2
  }
  expected="$(_dot_installer_digest "$url")" || return 2

  umask 077
  if ! _dot_fetch "$url" "$destination" -A "$user_agent" ||
    ! _dot_script_verified "$destination" "$expected" "$max_bytes" "$url"; then
    rm -f "$destination"
    return 1
  fi
)

# _dot_asset_digest <checksum_url> <asset_name> <file>: fetch the release's
# checksum list into <file> and print the asset's SHA-256; false unless the
# list names it exactly once.
_dot_asset_digest() {
  local file="$3" expected
  _dot_fetch "$1" "$file" || return 1
  if (($(wc -c <"$file" | tr -d '[:space:]') > 2097152)); then
    printf 'Checksum manifest exceeds the 2 MiB safety limit [dot.security.E0002]\n' >&2
    return 1
  fi
  # Accept sha256sum's binary marker (*name) and ./name entries; every
  # match is printed, so a duplicated asset fails the single-hash check.
  expected="$(awk -v asset="$2" '{ name=$2; sub(/^\*/, "", name); sub(/^\.\//, "", name); if (name == asset) print $1 }' "$file")"
  [[ "$expected" =~ ^[0-9a-f]{64}$ ]] || {
    printf 'Release asset is absent or ambiguous in checksum manifest: %s [dot.security.E0002]\n' "$2" >&2
    return 1
  }
  printf '%s\n' "$expected"
}

# _dot_asset_verified <file> <sha256> <max bytes> <url> <asset_name>
_dot_asset_verified() {
  local actual
  _dot_size_allowed "$1" "$3" "Release asset" "$4" || return 1
  actual="$(_dot_sha256_file "$1")" || return 1
  if [[ "$actual" != "$2" ]]; then
    printf 'Release asset checksum mismatch: %s [dot.security.E0001]\n' "$5" >&2
    return 1
  fi
}

# download_verified_asset <url> <checksum_url> <asset_name> <destination> [max_bytes]:
# Download a release asset and check it against the release's checksum list.
# Nothing is left at the destination when a check fails.
download_verified_asset() (
  local url="$1"
  local checksum_url="$2"
  local asset_name="$3"
  local destination="$4"
  local max_bytes="${5:-104857600}"
  local checksum_file expected

  [[ "$url" == https://* && "$checksum_url" == https://* ]] || {
    printf 'Refusing non-HTTPS release asset URL [dot.security.E0003]\n' >&2
    return 2
  }
  [[ "$asset_name" != */* && -n "$asset_name" ]] || {
    printf 'Invalid release asset name: %s\n' "$asset_name" >&2
    return 2
  }

  checksum_file="$(mktemp -t dot-checksums.XXXXXX)"
  trap 'rm -f "$checksum_file"' EXIT
  umask 077
  if ! expected="$(_dot_asset_digest "$checksum_url" "$asset_name" "$checksum_file")" ||
    ! _dot_fetch "$url" "$destination" ||
    ! _dot_asset_verified "$destination" "$expected" "$max_bytes" "$url" "$asset_name"; then
    rm -f "$destination"
    return 1
  fi
)

# download_verified_sigstore_asset <url> <bundle_url> <destination> [id_regexp] [max_bytes]:
# Download an asset and verify its Sigstore bundle with cosign fail-closed,
# pinned to sebastienrousseau/* GitHub Actions OIDC identity. Setting
# DOTFILES_INSECURE=1 skips verification with an explicit stderr warning.
download_verified_sigstore_asset() (
  local url="$1"
  local bundle_url="$2"
  local destination="$3"
  local id_regexp="${4:-^https://github\\.com/sebastienrousseau/[^/]+/\\.github/workflows/.*@refs/tags/v}"
  local max_bytes="${5:-104857600}"
  local bundle_file

  [[ "$url" == https://* && "$bundle_url" == https://* ]] || {
    printf 'Refusing non-HTTPS release asset or bundle URL [dot.security.E0003]\n' >&2
    return 2
  }
  umask 077
  if ! _dot_fetch "$url" "$destination" ||
    ! _dot_size_allowed "$destination" "$max_bytes" "Release asset" "$url"; then
    rm -f "$destination"
    return 1
  fi
  if [[ "${DOTFILES_INSECURE:-0}" == "1" ]]; then
    printf 'WARNING: DOTFILES_INSECURE=1 — skipping Sigstore verification for %s\n' "$url" >&2
    return 0
  fi
  if ! command -v cosign >/dev/null 2>&1; then
    printf 'Sigstore verification failed closed: cosign not found on PATH (pass DOTFILES_INSECURE=1 to override) [dot.cli.E0009]\n' >&2
    rm -f "$destination"
    return 1
  fi
  bundle_file="$(mktemp -t dot-sigstore.XXXXXX)"
  trap 'rm -f "$bundle_file"' EXIT
  if ! _dot_fetch "$bundle_url" "$bundle_file"; then
    rm -f "$destination"
    return 1
  fi
  if ! cosign verify-blob \
    --bundle "$bundle_file" \
    --certificate-identity-regexp "$id_regexp" \
    --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
    "$destination" >/dev/null 2>&1; then
    printf 'Sigstore verification failed closed for %s (wrong signer or tampered asset) [dot.security.E0001]\n' "$url" >&2
    rm -f "$destination"
    return 1
  fi
)

# _dot_mise_platform: this machine as mise names it.
_dot_mise_platform() {
  local arch=x64
  case "$(uname -m)" in arm64 | aarch64) arch=arm64 ;; esac
  if [[ "$(uname -s)" == Darwin ]]; then printf 'macos-%s\n' "$arch"; else printf 'linux-%s\n' "$arch"; fi
}

# _dot_attest <work> <owner/repo> <version> <asset> [pattern]: in <work>/config,
# write a mise configuration of its own, away from the user's, and lock the
# asset there. Print its SHA-256 if it has a valid GitHub build attestation
# from <owner/repo>. mise downloads the asset, checks the attestation and
# records it as the asset's provenance. For a release with no attestation mise
# records none and succeeds, so the record is what counts, not mise's exit
# status. [pattern] is how mise is to find the asset, if not by its name.
_dot_attest() {
  local work="$1"
  mkdir "$work/config" && cd "$work" || return 1
  printf '[tools]\n"github:%s" = { version = "%s", asset_pattern = "%s", minimum_release_age = "0s" }\n' \
    "$2" "$3" "${5:-$4}" >config/config.toml
  MISE_CONFIG_DIR="$work/config" MISE_GLOBAL_CONFIG_FILE="$work/config/config.toml" \
    MISE_DATA_DIR="$work/data" MISE_CACHE_DIR="$work/cache" MISE_STATE_DIR="$work/state" \
    MISE_LOCKFILE=1 mise lock --global --platform "$(_dot_mise_platform)" >/dev/null 2>&1 || return 1
  awk -v asset="$4" -F '"' '
    /^\[/ { sum = url = "" }
    /^checksum = / { sum = $2 }
    /^url = / { url = $2 }
    /^provenance = "github-attestations"/ && sum ~ /^sha256:[0-9a-f]+$/ && substr(url, length(url) - length(asset)) == "/" asset {
      print substr(sum, 8)
      found = 1
      exit
    }
    END { exit !found }
  ' config/mise.lock
}

# dot_attested_sha256 <owner/repo> <version> <asset>: print the SHA-256 that the
# asset's build attestation vouches for, or fail.
dot_attested_sha256() (
  work="$(umask 077 && mktemp -d "${TMPDIR:-/tmp}/dot-attested.XXXXXX")" || return 1
  trap 'rm -rf "${work:?}"' EXIT
  _dot_attest "$work" "$@"
)

# dot_mise_install_attested <owner/repo> <version> <asset> <pattern>: have mise
# install a release asset, but only the very file its build attestation vouches
# for: the install runs from the lock _dot_attest made, which mise enforces.
dot_mise_install_attested() (
  work="$(umask 077 && mktemp -d "${TMPDIR:-/tmp}/dot-attested.XXXXXX")" || return 1
  trap 'rm -rf "${work:?}"' EXIT
  _dot_attest "$work" "$@" >/dev/null || return 1
  cd "$work" && MISE_CONFIG_DIR="$work/config" MISE_GLOBAL_CONFIG_FILE="$work/config/config.toml" \
    MISE_LOCKFILE=1 MISE_LOCKED=1 mise install >&2
)

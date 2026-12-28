#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# Shared installer functions for binary downloads with SHA256 verification.
# Source this file after logging.sh.

set -euo pipefail

# Guard against double-sourcing
if [[ -n "${_DOTFILES_INSTALLERS_LOADED:-}" ]]; then
  return 0
fi
_DOTFILES_INSTALLERS_LOADED=1

# Resolve sudo command (empty string if already root)
resolve_sudo() {
  if [[ "$(id -u)" -ne 0 ]]; then
    if command -v sudo >/dev/null; then
      echo "sudo"
    else
      die "This script requires root privileges or sudo for system installs."
    fi
  fi
}

# Compute SHA256 checksum of a file
sha256_file() {
  local file="$1"
  if command -v sha256sum >/dev/null; then
    sha256sum "$file" | awk '{print $1}'
  elif command -v shasum >/dev/null; then
    shasum -a 256 "$file" | awk '{print $1}'
  else
    die "sha256sum or shasum is required for verified downloads."
  fi
}

# apt_keyring_holds_only <keyring> <fingerprint>: apt's signed-by trusts
# every primary key in a keyring, so it must hold exactly one, the pinned one
# (subkeys are fine).
apt_keyring_holds_only() {
  local keys
  keys="$(gpg --no-default-keyring --keyring "$1" --list-keys --with-colons 2>/dev/null || true)"
  [[ "$(grep -c '^pub:' <<<"$keys" || true)" == 1 ]] &&
    [[ "$(awk -F: '/^pub:/ { p = 1; next } p && /^fpr:/ { print $10; exit }' <<<"$keys")" == "$2" ]]
}

# pinned_sha256 <TOOL>: the SHA-256 versions.env pins for this machine's
# architecture, from <TOOL>_SHA256_X86_64 or <TOOL>_SHA256_AARCH64.
pinned_sha256() {
  local var
  var="${1}_SHA256_$(resolve_arch | tr '[:lower:]' '[:upper:]')"
  printf '%s\n' "${!var:-}"
}

# verify_pinned_sha256 <file> <pin> <asset-name> [checksum-file]: the file
# must match the pin from the repo. The release's checksum file, when there
# is one, is only a cross-check: it ships beside the archive, so a replaced
# release carries one that matches. A different hash for the asset there
# still stops the install.
verify_pinned_sha256() {
  local file="$1" pin="$2" name="$3" sums="${4:-}" actual published
  actual="$(sha256_file "$file")"
  [[ "$actual" == "$pin" ]] || die "Checksum verification failed for $name (pinned $pin, got $actual)."
  [[ -n "$sums" && -s "$sums" ]] || return 0
  published="$(awk -v f="$name" '{ n = $2; sub(/^\*/, "", n); sub(/.*\//, "", n) }
    NF == 1 || n == f { print $1; exit }' "$sums")"
  if [[ -n "$published" && "$published" != "$pin" ]]; then
    die "Release checksum for $name ($published) disagrees with the pinned SHA-256."
  fi
}

# Download a file and verify it against its pinned SHA-256; <checksum_url>
# (may be empty) names the release's checksum file for the cross-check.
download_and_verify_sha256() {
  local url="$1"
  local checksum_url="$2"
  local dest="$3"
  local pin="${4:-}"
  local name="${url##*/}"

  [[ "$pin" =~ ^[0-9a-f]{64}$ ]] || die "No pinned SHA-256 for $name; add it to versions.env."
  curl --proto '=https' --tlsv1.2 -fsSL -o "$dest" "$url"
  rm -f "${dest}.sha256"
  if [[ -n "$checksum_url" ]]; then
    curl --proto '=https' --tlsv1.2 -fsSL -o "${dest}.sha256" "$checksum_url" 2>/dev/null ||
      rm -f "${dest}.sha256"
  fi
  verify_pinned_sha256 "$dest" "$pin" "$name" "${dest}.sha256"
}

# list_archive <kind> <archive>: one entry name per line.
list_archive() {
  case "$1" in
    tar) tar -tf "$2" ;;
    zip) unzip -Z -1 "$2" ;;
  esac
}

# reject_unsafe_entry <entry>: an absolute, parent, ambiguous or drive path,
# or a control character, ends the install.
reject_unsafe_entry() {
  case "$1" in
    /* | .. | ../* | */../* | */.. | *//* | */./* | */. | *\\* | *:*) die "Archive contains unsafe path: $1" ;;
  esac
  if LC_ALL=C grep -q '[^ -~]' <<<"$1"; then
    die "Archive contains control characters."
  fi
}

# reject_tar_links <archive>: only regular files and directories.
reject_tar_links() {
  local metadata
  metadata="$(tar -tvf "$1")" || die "Cannot inspect archive metadata."
  if printf '%s\n' "$metadata" | awk 'substr($1,1,1) != "-" && substr($1,1,1) != "d" { found=1 } END { exit !found }'; then
    die "Archive contains links or special files; refusing extraction."
  fi
}

reject_zip_links() {
  local metadata
  command -v zipinfo >/dev/null 2>&1 || die "zipinfo is required for safe ZIP extraction."
  metadata="$(zipinfo -l "$1")" || die "Cannot inspect ZIP metadata."
  if printf '%s\n' "$metadata" | awk '$1 ~ /^[lbcps?][-rwxstST?]{9}$/ { found=1 } END { exit !found }'; then
    die "ZIP archive contains links or special files; refusing extraction."
  fi
}

# archive_paths_are_safe <tar|zip> <archive>: ends the install unless every
# entry is a plain file or folder that stays inside the target folder.
archive_paths_are_safe() {
  local kind="$1" archive="$2" entry listing
  case "$kind" in
    tar | zip) ;;
    *) die "Unsupported archive type: $kind" ;;
  esac
  # Capture status explicitly: process substitution does not propagate a corrupt
  # archive's listing failure to the loop. Reject ambiguous/control-character names.
  listing="$(list_archive "$kind" "$archive")" || die "Cannot list archive; refusing extraction."
  [[ -n "$listing" ]] || die "Empty archive; refusing extraction."
  while IFS= read -r entry; do
    [[ -z "$entry" ]] || reject_unsafe_entry "$entry"
  done <<<"$listing"
  if [[ -n "$(printf '%s\n' "$listing" | sed 's|^\./||;s|/$||' | LC_ALL=C sort | uniq -d)" ]]; then
    die "Archive contains duplicate paths; refusing extraction."
  fi
  "reject_${kind}_links" "$archive"
}

# Fetch GitHub release JSON for a repo/tag
github_release_json() {
  local repo="$1"
  local tag="${2:-latest}"
  local auth_header=() # bash 3.2 calls an empty array unset, hence the +
  if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    auth_header=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
  fi
  if [[ "$tag" = "latest" ]]; then
    curl --proto '=https' --tlsv1.2 -fsSL ${auth_header[@]+"${auth_header[@]}"} "https://api.github.com/repos/$repo/releases/latest"
  else
    curl --proto '=https' --tlsv1.2 -fsSL ${auth_header[@]+"${auth_header[@]}"} "https://api.github.com/repos/$repo/releases/tags/$tag"
  fi
}

# Resolve the download URL for a GitHub release asset by its exact name. The
# release JSON also holds the release notes, so a regex over the whole
# document could pick a link from them, or a longer asset name.
github_asset_url() {
  local repo="$1"
  local suffix="$2"
  local tag="${3:-latest}"
  local url=""
  if command -v jq >/dev/null 2>&1; then
    url="$(github_release_json "$repo" "$tag" 2>/dev/null |
      jq -r --arg n "$suffix" '.assets[]? | select(.name == $n) | .browser_download_url' 2>/dev/null |
      head -n1 || true)"
  fi
  if [[ -n "$url" ]]; then
    echo "$url"
    return 0
  fi
  if [[ "$tag" = "latest" ]]; then
    echo "https://github.com/${repo}/releases/latest/download/${suffix}"
  else
    echo "https://github.com/${repo}/releases/download/${tag}/${suffix}"
  fi
}

# Fail if a version tag is unpinned (latest/nightly)
warn_unpinned() {
  local name="$1"
  local tag="$2"
  local var_name="$3"
  if [[ "$tag" = "latest" ]] || [[ "$tag" = "nightly" ]]; then
    die "${name} uses moving tag '${tag}'. Pin by setting ${var_name}."
  fi
}

# Download, verify against <pin>, extract a tarball and install one binary.
# A subshell, here and for a zip: its trap removes the download however it ends.
# <checksum_url> may be empty: it is only the cross-check.
install_from_tarball() (
  local url="$1"
  local checksum_url="$2"
  local bin_name="$3"
  local install_dir="$4"
  local pin="${5:-}"

  tmp_dir="$(umask 077 && mktemp -d)"
  trap 'rm -rf "$tmp_dir"' EXIT
  download_and_verify_sha256 "$url" "$checksum_url" "$tmp_dir/archive.tar.gz" "$pin"
  archive_paths_are_safe tar "$tmp_dir/archive.tar.gz"
  tar -xzf "$tmp_dir/archive.tar.gz" -C "$tmp_dir"

  local bin_path
  bin_path="$tmp_dir/$bin_name"
  if [[ ! -f "$bin_path" ]]; then
    bin_path="$(find "$tmp_dir" -type f -name "$bin_name" -perm -u+x 2>/dev/null | head -n1)"
  fi
  if [[ -z "$bin_path" ]] || [[ ! -f "$bin_path" ]]; then
    die "Expected binary $bin_name not found in archive."
  fi
  mkdir -p "$install_dir"
  install -m 0755 "$bin_path" "$install_dir/$bin_name"
)

# Same, for releases that publish one multi-file checksums.txt: the archive's
# line in it is the cross-check, the pin is what is trusted.
install_from_tarball_checksums() {
  install_from_tarball "$@"
}

# Download, verify against <pin>, extract a zip archive and install binaries
install_from_zip() (
  local url="$1"
  local checksum_url="$2"
  local install_dir="$3"
  local pin="$4"
  shift 4
  local bin_names=("$@")

  tmp_dir="$(umask 077 && mktemp -d)"
  trap 'rm -rf "$tmp_dir"' EXIT
  download_and_verify_sha256 "$url" "$checksum_url" "$tmp_dir/archive.zip" "$pin"
  archive_paths_are_safe zip "$tmp_dir/archive.zip"
  unzip -o "$tmp_dir/archive.zip" -d "$tmp_dir"
  mkdir -p "$install_dir"

  local bin_name bin_path
  for bin_name in "${bin_names[@]}"; do
    bin_path="$(find "$tmp_dir" -type f -name "$bin_name" -perm -u+x 2>/dev/null | head -n1)"
    if [[ -n "$bin_path" ]]; then
      install -m 0755 "$bin_path" "$install_dir/$bin_name"
    else
      log_warn "$bin_name not found in zip archive."
    fi
  done
)

# Resolve architecture to a target triple fragment
resolve_arch() {
  local arch
  arch="$(uname -m)"
  case "$arch" in
    x86_64 | amd64) echo "x86_64" ;;
    aarch64 | arm64) echo "aarch64" ;;
    *) die "Unsupported architecture: $arch" ;;
  esac
}

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Create an offline bundle of the dotfiles environment for air-gapped systems.

set -euo pipefail

_cleanup_files=()
trap 'set +u; rm -f "${_cleanup_files[@]}" 2>/dev/null; set -u' EXIT

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../lib/dot/ui.sh"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../lib/dot/log.sh"
# shellcheck source=../../lib/dot/source-tree.sh
source "$SCRIPT_DIR/../lib/dot/source-tree.sh"
export DOT_COMMAND="bundle"

usage() {
  cat <<'EOF'
Usage: bundle.sh [output-dir]

Create an offline dotfiles bundle as a .tar.zst archive.
EOF
}

case "${1:-}" in
  --help | -h)
    usage
    exit 0
    ;;
  -*)
    printf 'Unknown option: %s\n' "$1" >&2
    usage >&2
    exit 2
    ;;
esac

# acquire_bundle_lock: one bundle at a time (flock on fd 9 where available);
# a second run exits 0.
acquire_bundle_lock() {
  local lock_dir="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}"
  if [[ ! -d "$lock_dir" || ! -w "$lock_dir" ]]; then
    lock_dir="${TMPDIR:-/tmp}"
  fi
  command -v flock >/dev/null 2>&1 || return 0
  exec 9>"$lock_dir/dotfiles-bundle.lock"
  if ! flock -n 9; then
    ui_warn "Already running" "Another bundle instance is active; none was made"
    exit 75
  fi
}

acquire_bundle_lock

OUTPUT_DIR="${1:-$HOME/Downloads}"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
BUNDLE_FILE="$OUTPUT_DIR/dotfiles_offline_bundle_$TIMESTAMP.tar.zst"

dot_log info "bundle_start"
ui_header "Creating Offline Bundle (Zero-Network Mode)"

ui_info "Gathering artifacts..."
# We use zstd for much faster compression of binary artifacts compared to gzip/xz
if ! command -v tar >/dev/null || ! command -v zstd >/dev/null; then
  ui_err "tar and zstd are required for bundling."
  exit 1
fi
mkdir -p "$OUTPUT_DIR"

# _bundle_tree: print the tree chezmoi applies from, as the user spells its
# path, since the archive keeps the names (chezmoi's answer has links resolved).
_bundle_tree() {
  local tree dir mise="$HOME/.local/share/mise"
  tree="$(dot_applied_tree "$(cd "$SCRIPT_DIR/.." && pwd)")" || tree="${DOTFILES_DIR:-$HOME/.dotfiles}"
  if [[ -d "$mise" ]]; then
    dir="$(cd "$mise" && pwd -P)"
    [[ "$tree/" != "$dir/"* ]] || tree="$mise${tree#"$dir"}"
  fi
  for dir in "${DOTFILES_DIR:-}" "$HOME/.dotfiles"; do
    if [[ -n "$dir" && "$dir" -ef "$tree" ]]; then tree="$dir" && break; fi
  done
  printf '%s\n' "$tree"
}

TREE="$(_bundle_tree)"
declare -a paths_to_bundle=("$HOME/.config/chezmoi" "$HOME/.local/share/mise")
# A release that mise installed is in mise's folder already.
[[ "$TREE/" == "$HOME/.local/share/mise/"* ]] || paths_to_bundle=("$TREE" "${paths_to_bundle[@]}")

# _bundle_nix: add the Nix store, when it is there and asked for.
_bundle_nix() {
  [[ -d "/nix/store" && "${DOTFILES_BUNDLE_NIX:-0}" == "1" ]] || return 0
  ui_warn "Including Nix store. This will be very large."
  paths_to_bundle+=("/nix/store" "/nix/var/nix" "$HOME/.nix-profile")
}
_bundle_nix

# _existing_paths: fill valid_paths with the paths_to_bundle that exist.
_existing_paths() {
  local p
  valid_paths=()
  for p in "${paths_to_bundle[@]}"; do
    if [[ -e "$p" ]]; then
      valid_paths+=("$p")
      ui_bullet "Adding: $p"
    fi
  done
}

# _age_keys: fill keys with the age identities in chezmoi's config. They
# stay out of the bundle: whoever holds the archive could decrypt every
# secret in it. A file with an AGE-SECRET-KEY line is one, whatever its
# name; the user carries it to the offline host separately. Ends the script
# when the files cannot all be listed, since a key not seen would go in: the
# list is whole when it ends in "//", which is no file.
_age_keys() {
  local f
  keys=()
  [[ -d "$HOME/.config/chezmoi" ]] || return 0
  while IFS= read -r -d '' f; do
    [[ "$f" != "//" ]] || return 0
    if grep -q '^AGE-SECRET-KEY-' "$f" 2>/dev/null; then keys+=("$f"); fi
  done < <(find "$HOME/.config/chezmoi" ! -type d -print0 && printf '//\0')
  ui_err "Cannot look for your age keys in every file of chezmoi's settings, so no bundle is made."
  exit 1
}

# _bundle_tar: archive valid_paths to BUNDLE_FILE without the keys. Paths
# are absolute and stored relative to / to preserve the structure.
_bundle_tar() {
  local f
  local -a excludes=()
  for f in ${keys[@]+"${keys[@]}"}; do excludes+=("--exclude=$f"); done
  tar --zstd -cf "$BUNDLE_FILE" -P ${excludes[@]+"${excludes[@]}"} "${valid_paths[@]}" 2>/dev/null
}

# _bundle_report: the bundle's size and path, the keys left out of it, and
# how to restore it.
_bundle_report() {
  local size key
  size=$(stat -c '%s' "$BUNDLE_FILE" 2>/dev/null || stat -f '%z' "$BUNDLE_FILE" 2>/dev/null || echo 0)
  dot_log info "bundle_end" "file=$BUNDLE_FILE"
  dot_metric "bundle_size" "$size" "bytes"
  ui_ok "Bundle created" "$BUNDLE_FILE"
  for key in ${keys[@]+"${keys[@]}"}; do
    ui_warn "Not in the bundle" "$key (your age key): copy it to the offline host yourself to decrypt the secrets there"
  done
  ui_info "To restore on an offline machine:"
  ui_bullet "tar --zstd -xf $BUNDLE_FILE -P"
  ui_bullet "cd $TREE && ./install.sh --force"
}

declare -a valid_paths=() keys=()
_existing_paths
[[ ${#valid_paths[@]} -gt 0 ]] || {
  ui_err "Nothing to bundle" "$(dot_no_source_hint)"
  exit 1
}
_age_keys
ui_info "Compressing artifacts (this may take a while)..."
_bundle_tar || {
  ui_err "Failed to create bundle."
  exit 1
}

_bundle_report

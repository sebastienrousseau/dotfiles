#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034,SC2154,SC2317,SC2329
# proofs/Dotfiles/Download.lean says which downloads are kept and what is
# installed. Here lib/dot/verified-download.sh and install.sh decide, with
# curl, cosign and git replaced by functions that do what the row says.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/lib/dot/verified-download.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-download.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" TMPDIR="$WORK" DOTFILES_INSTALLER_MANIFEST="$WORK/pins" GIT_CONFIG_GLOBAL=/dev/null
mkdir -p "$HOME"
OTHER="$(printf '%064d' 0)"

# curl: writes what SERVE_<last part of the URL> names, or half of it and an
# error when that is empty.
curl() {
  local file="" url="" what
  while (($#)); do
    case "$1" in
      -o) file="$2" && shift ;;
      https://*) url="$1" ;;
    esac
    shift
  done
  what="SERVE_${url##*/}"
  if [[ -z "${!what:-}" ]]; then
    echo half >"$file"
    return 22
  fi
  cat "${!what}" >"$file"
}

# served WANTED FILE: FILE, or nothing when the row says it cannot be had.
served() { [[ "$1" != yes ]] || echo "$2"; }

script_case() { # https pinned fetched size digest script
  local url=https://x/file limit=100 digest SERVE_file
  [[ "$1" == yes ]] || url=http://x/file
  if [[ "$6" == yes ]]; then echo '#!/bin/sh' >"$WORK/body"; else echo 'not one' >"$WORK/body"; fi
  digest="$(_dot_sha256_file "$WORK/body")"
  [[ "$5" == yes ]] || digest="$OTHER"
  [[ "$4" == yes ]] || limit=3
  if [[ "$2" == yes ]]; then echo "$digest  $url" >"$WORK/pins"; else echo "$digest  https://y/file" >"$WORK/pins"; fi
  SERVE_file="$(served "$3" "$WORK/body")"
  download_verified_script "$url" "$WORK/dest" "$limit"
}

asset_case() { # https plain-name list-fetched list-small fetched size digest named
  local url=https://x/file name=file limit=100 digest i SERVE_file SERVE_sums
  [[ "$1" == yes ]] || url=http://x/file
  [[ "$2" == yes ]] || name=a/file
  echo body >"$WORK/body"
  digest="$(_dot_sha256_file "$WORK/body")"
  [[ "$7" == yes ]] || digest="$OTHER"
  [[ "$6" == yes ]] || limit=3
  echo "$OTHER  other" >"$WORK/sums"
  for ((i = 0; i < $8; i++)); do echo "$digest *$name" >>"$WORK/sums"; done
  [[ "$4" == yes ]] || cat "$WORK/large" >>"$WORK/sums"
  SERVE_file="$(served "$5" "$WORK/body")" SERVE_sums="$(served "$3" "$WORK/sums")"
  download_verified_asset "$url" https://x/sums "$name" "$WORK/dest" "$limit"
}
head -c 2097153 /dev/zero | tr '\0' '\n' >"$WORK/large"

signed_case() { # https fetched size insecure cosign bundle signature
  local url=https://x/file limit=100 path="$WORK/with" SERVE_file SERVE_bundle
  [[ "$1" == yes ]] || url=http://x/file
  [[ "$3" == yes ]] || limit=3
  [[ "$5" == yes ]] || path="$WORK/without"
  echo body >"$WORK/body"
  SERVE_file="$(served "$2" "$WORK/body")" SERVE_bundle="$(served "$6" "$WORK/body")"
  SIGNED="$7" DOTFILES_INSECURE="$([[ "$4" != yes ]] || echo 1)" PATH="$path" \
    download_verified_sigstore_asset "$url" https://x/bundle "$WORK/dest" '' "$limit"
}
mkdir "$WORK/with" "$WORK/without"
for tool in cat wc tr rm mktemp bash; do
  ln -s "$(command -v "$tool")" "$WORK/with/$tool"
  ln -s "$(command -v "$tool")" "$WORK/without/$tool"
done
printf '#!/usr/bin/env bash\n[[ "$1" == verify-blob && "$SIGNED" == yes ]]\n' >"$WORK/with/cosign"
chmod +x "$WORK/with/cosign"
ln -s "$(command -v env)" "$WORK/with/env"

download_row() {
  local rc=0 left=nothing
  echo before >"$WORK/dest"
  # shellcheck disable=SC2086 # the answers of a row are words
  "${1}_case" $2 >/dev/null 2>&1 || rc=$?
  [[ ! -e "$WORK/dest" ]] || left=new
  [[ "$left" != new || "$(cat "$WORK/dest")" != before ]] || left=before
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$rc" "$left"
}
test_start "a_download_is_kept_only_when_the_model_keeps_it"
proof_replay download download_row

# The installer's functions; its main runs only when it is the program.
source "$REPO_ROOT/install.sh"
set +e +u
trap 'rm -rf "${WORK:?}"' EXIT

chezmoi_case() { # pinned fetched list-fetched list-agrees digest unpacked
  local SERVE_asset SERVE_sums digest member=chezmoi asset
  [[ "$6" == yes ]] || member=other
  echo program >"$WORK/$member"
  tar -czf "$WORK/asset" -C "$WORK" "$member"
  digest="$(_dot_sha256_file "$WORK/asset")"
  [[ "$5" == yes ]] || digest="$OTHER"
  asset="chezmoi_9.9.9_$(chezmoi_platform).tar.gz"
  if [[ "$4" == yes ]]; then echo "$digest  $asset"; else echo "${OTHER/0/1}  $asset"; fi >"$WORK/sums"
  SERVE_asset="$(served "$2" "$WORK/asset")" SERVE_sums="$(served "$3" "$WORK/sums")"
  CHEZMOI_SHA256="$([[ "$1" != yes ]] || echo "$digest")" install_chezmoi_verified_embedded 9.9.9 "$WORK/placed"
}

source_case() { # shallow full signature named same-commit free
  mkdir -p "$WORK/placed"
  [[ "$6" == yes ]] || echo mine >"$WORK/placed/file"
  git() {
    case "$*" in
      "clone --depth"*) [[ "$SHALLOW" == yes ]] && mkdir -p "${@: -1}" ;;
      clone*) [[ "$FULL" == yes ]] && mkdir -p "${@: -1}" ;;
      checkout*) : ;;
      *verify-tag*) [[ "$SIGNATURE" == yes ]] ;;
      "cat-file tag"*) if [[ "$NAMED" == yes ]]; then echo "tag v1.2.3"; else echo "tag v1.2.2"; fi ;;
      "rev-parse HEAD") echo commit ;;
      rev-parse*) [[ "$SAME" == yes ]] && echo commit || echo another ;;
    esac
  }
  (SHALLOW="$1" FULL="$2" SIGNATURE="$3" NAMED="$4" SAME="$5" && clone_verified_source v1.2.3 "$WORK/placed")
}

installer_row() {
  local rc=0 placed=no
  rm -rf "${WORK:?}/placed"
  # The file names of a release, as the curl above looks them up.
  curl_name() { case "$1" in *checksums.txt) echo sums ;; *) echo asset ;; esac; }
  # shellcheck disable=SC2086 # the answers of a row are words
  "${1}_case" $2 >/dev/null 2>&1 || rc=$?
  [[ "$rc" != 0 ]] || placed=yes
  # What is in place agrees with the status.
  if [[ "$1" == chezmoi ]]; then
    [[ -x "$WORK/placed/chezmoi" ]] || [[ "$placed" == no ]] || placed="missing"
    [[ ! -e "$WORK/placed/chezmoi" ]] || [[ "$placed" == yes ]] || placed="left behind"
  fi
  [[ ! -e "$WORK/placed/file" || "$(cat "$WORK/placed/file")" == mine ]] || placed=overwritten
  printf '%s\t%s\t%s\n' "$1" "$2" "$placed"
}
# curl_real: the stub above, asked by the name curl_name gives.
eval "real_$(declare -f curl)"
curl() {
  local -a args=()
  local arg
  for arg in "$@"; do
    [[ "$arg" != https://* ]] || arg="https://x/$(curl_name "$arg")"
    args+=("$arg")
  done
  real_curl "${args[@]}"
}
test_start "the_installer_uses_only_what_the_model_uses"
proof_replay installer installer_row
assert_equals "" "$(find "$WORK" -maxdepth 1 -name 'placed.clone.*')" "a refused clone is not left behind"

print_summary

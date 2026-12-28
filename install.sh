#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Universal Dotfiles Installer (Zero-Dependency)
# Usage: gh repo clone sebastienrousseau/dotfiles && cd dotfiles && ./install.sh
# (or ./install.sh locally)

# Needs bash (pipefail, arrays, [[ ]]). Under sh/dash, fail with a clear message
# instead of "set: Illegal option -o pipefail"; this guard is strictly POSIX.
if [ -z "${BASH_VERSION:-}" ]; then
  echo "install.sh requires bash. Run:  bash install.sh" >&2
  echo "  clone: gh repo clone sebastienrousseau/dotfiles && cd dotfiles && ./install.sh" >&2
  exit 1
fi

set -euo pipefail

# Bootstrap writes secret-adjacent files (chezmoi config, age keys, ssh tooling,
# archives) under $HOME: 077 keeps other accounts out; call sites chmod to relax.
# The dotfiles are applied under their shells' umask (dot_profile): chezmoi
# takes target modes from it, and 077 or 002 showed every file as drifted.
DOTFILES_APPLY_UMASK=0022
umask 077

RED='\033[0;31m' GREEN='\033[0;32m' BLUE='\033[0;34m' CYAN='\033[0;36m' BOLD='\033[1m' NC='\033[0m'

# Without SOURCE_DIR: the release mise installed, when this script is in one, else
# ~/.dotfiles. Any other copy (npx, an unpacked archive) may be temporary.
self_dir="$(cd "$(dirname "${BASH_SOURCE[0]:-}")" && pwd || true)"
[[ "$self_dir" == */installs/github-sebastienrousseau-dotfiles/* && -f "$self_dir/.chezmoiroot" ]] ||
  self_dir="$HOME/.dotfiles"
SOURCE_DIR="${SOURCE_DIR:-$self_dir}"
LEGACY_SOURCE_DIR="$HOME/.local/share/chezmoi"
CHEZMOI_CONFIG_DIR="$HOME/.config/chezmoi"
CHEZMOI_CONFIG_FILE="$CHEZMOI_CONFIG_DIR/chezmoi.toml"

step() { [[ "${DOTFILES_SILENT:-0}" == "1" ]] || printf '%b\n' "${BOLD}${BLUE}==>${NC} ${BOLD}$1${NC}"; }
error() {
  printf '%b\n' "${RED}Error:${NC} $1" >&2
  exit 1
}
success() { [[ "${DOTFILES_SILENT:-0}" == "1" ]] || printf '%b\n' "${GREEN}Success!${NC} $1"; }

toml_escape() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }

# Rewrite $CHEZMOI_CONFIG_FILE through an awk program, atomically.
# Values reach awk via the environment, so no sed/awk escaping applies.
_chezmoi_config_rewrite() {
  local prog="$1" tmp
  tmp=$(mktemp "$CHEZMOI_CONFIG_FILE.XXXXXX") || return 1
  if awk "$prog" "$CHEZMOI_CONFIG_FILE" >"$tmp"; then
    mv "$tmp" "$CHEZMOI_CONFIG_FILE"
  else
    rm -f "$tmp"
    return 1
  fi
}

# Point chezmoi at the source dir. Existing config (data, git settings)
# is preserved: only the top-level sourceDir key is set or inserted.
ensure_chezmoi_source() {
  local line
  line="sourceDir = \"$(toml_escape "$1")\""
  mkdir -p "$CHEZMOI_CONFIG_DIR"
  if [[ ! -f "$CHEZMOI_CONFIG_FILE" ]]; then
    printf '%s\n' "$line" >"$CHEZMOI_CONFIG_FILE"
    return
  fi
  # shellcheck disable=SC2016
  DOT_LINE="$line" _chezmoi_config_rewrite '
    !done && /^[[:space:]]*\[/ { print ENVIRON["DOT_LINE"]; done = 1 }
    !done && /^[[:space:]]*sourceDir[[:space:]]*=/ { print ENVIRON["DOT_LINE"]; done = 1; next }
    { print }
    END { if (!done) print ENVIRON["DOT_LINE"] }'
}

# Select the minimal profile in the per-host chezmoi config ([data]
# overrides .chezmoidata.toml), never in the tracked source tree.
apply_minimal_profile_overrides() {
  [[ -f "$CHEZMOI_CONFIG_FILE" ]] || printf '' >"$CHEZMOI_CONFIG_FILE"
  # shellcheck disable=SC2016
  _chezmoi_config_rewrite '
    /^[[:space:]]*\[/ {
      if (in_data && !done) { print "profile = \"minimal\""; done = 1 }
      in_data = ($0 ~ /^[[:space:]]*\[data\][[:space:]]*$/)
      print
      next
    }
    in_data && !done && /^[[:space:]]*profile[[:space:]]*=/ { print "profile = \"minimal\""; done = 1; next }
    { print }
    END {
      if (in_data && !done) { print "profile = \"minimal\""; done = 1 }
      if (!done) printf "\n[data]\nprofile = \"minimal\"\n"
    }'
}

# Charm apt key, pinned against a swapped gpg.key: primary fingerprint read from
# https://repo.charm.sh/apt/gpg.key on 2026-10-08 (the old C026D31B... pin
# matched no served key). If Charm rotates, update it and note it in CHANGELOG.md.
CHARM_GPG_EXPECTED_FPR="ED927B38BE981E53CA09153D03BBF595D4DFD35C" # pragma: allowlist secret

# charm_keyring_verify <keyring>: apt trusts every primary key in a signed-by
# file, so it must hold exactly the pinned one; else say why, remove it, return 1.
charm_keyring_verify() {
  local keyring="$1" keys pub_count primary_fpr h why
  h="$(mktemp -d)" # throwaway GnuPG home: with a broken ~/.gnupg, gpg listed 0 keys
  keys="$(GNUPGHOME="$h" gpg --batch --no-default-keyring --keyring "$keyring" --with-colons --list-keys 2>"$h/err" || true)"
  pub_count="$(grep -c '^pub:' <<<"$keys" || true)"
  primary_fpr="$(awk -F: '/^pub:/ { pub = 1; next } pub && /^fpr:/ { print $10; exit }' <<<"$keys")"
  why="$(grep -v -m 1 'trustdb created' "$h/err" || true)"
  rm -rf "$h"
  [[ "$pub_count" != 1 || "$primary_fpr" != "$CHARM_GPG_EXPECTED_FPR" ]] || return 0
  echo "Error: Charm keyring must hold only $CHARM_GPG_EXPECTED_FPR (found ${pub_count:-0} key(s), first ${primary_fpr:-none})" >&2
  echo "  keyring: $(stat -c '%A owner %u:%g, %s bytes' "$keyring" 2>/dev/null ||
    stat -f '%Sp owner %u:%g, %z bytes' "$keyring" 2>&1)" >&2
  [[ -z "$why" ]] || echo "  $why" >&2
  sudo rm -f "$keyring"
  return 1
}

# chezmoi_release_sha256 <asset>: reviewed SHA-256 (else $CHEZMOI_SHA256), in step
# with tools/ci/install-chezmoi-verified.sh; from chezmoi_2.75.0_checksums.txt.
chezmoi_release_sha256() {
  local sha
  case "$1" in
    chezmoi_2.75.0_linux_amd64.tar.gz) sha=b98d9f3b398399417924a8f999b36a3bad6f970d0758897f7299abf437e18f84 ;;
    chezmoi_2.75.0_linux_arm64.tar.gz) sha=e591b245c90a553ca7c5cdf124db4f91fecce93a7e1d8ebdb7bc9cca07143133 ;;
    chezmoi_2.75.0_darwin_amd64.tar.gz) sha=a18794438c8ab013783aeaab29fe88469829afbb87ac8ce83afd4bd53cfa37f1 ;;
    chezmoi_2.75.0_darwin_arm64.tar.gz) sha=685845cb4018e9c99c6ab3aa8d14bef095f2d3eef74daf18bf88001bd69de013 ;;
    *) sha="${CHEZMOI_SHA256:-}" ;;
  esac
  if [[ "$sha" =~ ^[0-9a-f]{64}$ ]]; then
    echo "$sha"
    return 0
  fi
  echo "No pinned SHA-256 for $1; export CHEZMOI_SHA256 after reviewing the release" >&2
  return 1
}

# chezmoi_checksums_agree <file> <asset> <pin>: the release's checksums are only a
# cross-check (a replaced release matches its own), but a mismatch stops us.
chezmoi_checksums_agree() {
  local published
  published="$(awk -v f="$2" '$2 == f { print $1; exit }' "$1")"
  [[ -z "$published" || "$published" == "$3" ]] && return 0
  echo "Release checksums file disagrees with the pinned SHA-256 for $2" >&2
  return 1
}

# Print macos, wsl2, debian, fedora, arch, linux or unknown. $1: fixture root.
detect_target_os() {
  local root="${1:-}" os="linux"
  case "$(uname -s)" in
    Darwin) os="macos" ;;
    Linux) # Later checks win: wsl2 > debian > fedora > arch > linux.
      [ -f "$root/etc/arch-release" ] && os="arch"
      [ -f "$root/etc/fedora-release" ] && os="fedora"
      [ -f "$root/etc/debian_version" ] && os="debian"
      grep -qi microsoft "$root/proc/version" 2>/dev/null && os="wsl2"
      ;;
    *) os="unknown" ;;
  esac
  echo "$os"
}

# Succeed in a devcontainer, Codespace or Docker container. $1: a fixture root.
detect_container_env() {
  [[ -f "${1:-}/.dockerenv" || -n "${CODESPACES:-}" || -n "${REMOTE_CONTAINERS:-}" ]]
}

# apply_source <want_minimal>: seed the git identity, the minimal overrides if 1, apply.
apply_source() {
  seed_git_identity
  if [[ "$1" -eq 1 ]]; then
    step "Applying minimal profile overrides..."
    apply_minimal_profile_overrides
  fi
  chezmoi_apply
}

# chezmoi_apply [args]: apply as the dotfiles' shells will see it (umask 022,
# DOTFILES_AI=1, from dot_profile), or a fresh install shows as drift.
chezmoi_apply() {
  local -a flags=("$@")
  [[ "${DOTFILES_NONINTERACTIVE:-0}" != "1" ]] || flags+=(--force --no-tty)
  (
    umask "$DOTFILES_APPLY_UMASK"
    DOTFILES_AI=1 chezmoi apply ${flags[@]+"${flags[@]}"}
  )
}

# _backup_one <path>: copy a file or symlink to BACKUP_DIR at its $HOME-relative
# path; false if absent. Real directories are skipped (their files are copied one
# by one; `cp -a` would hit ssh-agent sockets, "is a socket (not copied)").
_backup_one() {
  local rel="${1#"$HOME"/}"
  [[ -n "$1" && -e "$1" ]] || return 1
  [[ ! -d "$1" || -L "$1" ]] || return 1
  mkdir -p "$BACKUP_DIR/$(dirname "$rel")"
  cp -a "$1" "$BACKUP_DIR/$rel"
}

# backup_managed_files: copy every existing file chezmoi manages (and would
# overwrite) to BACKUP_DIR. Needs a chezmoi config; a re-run overwrites the copies.
backup_managed_files() {
  local file count=0
  command -v chezmoi >/dev/null && [[ -f "$CHEZMOI_CONFIG_FILE" ]] || {
    echo "   No chezmoi source yet: the backup runs once the source is in place."
    return 0
  }
  while IFS= read -r file; do
    if _backup_one "$file"; then count=$((count + 1)); fi
  done < <(chezmoi managed --path-style=absolute 2>/dev/null || true)
  if [[ "$count" -gt 0 ]]; then
    echo "   Backed up $count files to $BACKUP_DIR"
  else
    echo "   No existing dotfiles to back up."
    rm -rf "$BACKUP_DIR" 2>/dev/null || true
  fi
}

# run_migration SCRIPT WARNING [NOTICE]: run the first checkout's install/migrate/SCRIPT.
run_migration() {
  local src script
  for src in "$SOURCE_DIR" "$LEGACY_SOURCE_DIR"; do
    script="$src/install/migrate/$1"
    [[ -f "$script" ]] || continue
    [[ -z "${3:-}" ]] || echo "   $3"
    bash "$script" || echo "   $2"
    return 0
  done
}

show_help() {
  cat <<EOF
Usage: install.sh [version] [options]

Arguments:
  version       The version (tag or branch) to install (default: v0.2.575)

Options:
  --help        Show this help message
  --force       Non-interactive mode (sets DOTFILES_NONINTERACTIVE=1)
  --silent      Quiet mode (sets DOTFILES_SILENT=1)
  --minimal     Select the minimal profile (written to this host's chezmoi config)
  --provision   After applying configs, install the toolchain (packages,
                fonts, language tools) via the install/provision scripts.
                Also enabled by DOTFILES_PROVISION=1. Opt-in because it
                installs packages and may change OS defaults. Runs only the
                scripts changed since their last successful run.
  --all         With --provision, run every provisioning script.

EOF
}

# Bootstrap gum for a better UI if available or install it
bootstrap_gum() {
  if command -v gum >/dev/null 2>&1; then return 0; fi
  if [[ "${DOTFILES_SILENT:-0}" == "1" ]]; then return 0; fi

  echo "   Bootstrapping UI components (gum)..."
  if [[ "$OS" == "Darwin" ]] && command -v brew >/dev/null; then
    brew install gum >/dev/null 2>&1
  elif [[ "$target_os" == "debian" || "$target_os" == "wsl2" ]]; then
    sudo install -d -m 0755 /etc/apt/keyrings
    charm_key_tmp="$(mktemp -t charm-key.XXXXXX)"
    if ! curl --proto '=https' --tlsv1.2 -fsSL -o "$charm_key_tmp" https://repo.charm.sh/apt/gpg.key; then
      rm -f "$charm_key_tmp"
      return 1
    fi
    sudo gpg --batch --yes --dearmor -o "$charm_key_tmp.gpg" "$charm_key_tmp"
    sudo install -m 0644 "$charm_key_tmp.gpg" /etc/apt/keyrings/charm.gpg # readable whatever root's umask
    sudo rm -f "$charm_key_tmp" "$charm_key_tmp.gpg"
    charm_keyring_verify /etc/apt/keyrings/charm.gpg || return 1
    echo "deb [signed-by=/etc/apt/keyrings/charm.gpg] https://repo.charm.sh/apt/ * *" | sudo tee /etc/apt/sources.list.d/charm.list
    # Charm's index alone: all of them took 39 s on a slow mirror.
    sudo apt-get update -o Dir::Etc::sourcelist=sources.list.d/charm.list -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0 && sudo apt-get install gum -y >/dev/null 2>&1
  fi
}

# chezmoi_platform: the release's <os>_<arch> for this machine, or fail saying why.
chezmoi_platform() {
  local os arch
  os="$(uname -s | tr '[:upper:]' '[:lower:]')"
  arch="$(uname -m)"
  case "${os}_$arch" in
    linux_x86_64 | linux_amd64 | darwin_x86_64 | darwin_amd64) echo "${os}_amd64" ;;
    linux_arm64 | linux_aarch64 | darwin_arm64 | darwin_aarch64) echo "${os}_arm64" ;;
    *)
      echo "Unsupported OS for chezmoi bootstrap: $os on $arch (Linux and macOS, amd64 and arm64)" >&2
      return 1
      ;;
  esac
}

# _chezmoi_fetch_install <dir> <base_url> <asset> <checksums_asset> <pinned> <dest>:
# download <asset>, check the pinned SHA-256 (and served checksums), install it.
# Called in a condition, where errexit is ignored, so each step exits on failure
# itself (a checksum mismatch once fell through). A subshell: cd/exit stay local.
_chezmoi_fetch_install() (
  temp_dir="$1" base_url="$2" asset="$3" checksums_asset="$4" pinned="$5" destination="$6"
  curl --proto '=https' --tlsv1.2 -fsSL -o "$temp_dir/$asset" "$base_url/$asset" || exit 1
  if curl --proto '=https' --tlsv1.2 -fsSL -o "$temp_dir/checksums.txt" "$base_url/$checksums_asset"; then
    chezmoi_checksums_agree "$temp_dir/checksums.txt" "$asset" "$pinned" || exit 1
  fi
  # cd/mkdir: a failure there fails the checksum check or install below.
  cd "$temp_dir"
  sha_check=(shasum -a 256 -c -)
  command -v sha256sum >/dev/null 2>&1 && sha_check=(sha256sum -c -)
  printf '%s  %s\n' "$pinned" "$asset" | "${sha_check[@]}" || exit 1
  tar -xzf "$asset" chezmoi || exit 1
  mkdir -p "$destination"
  install -m 755 chezmoi "$destination/chezmoi" || exit 1
)

# Standalone checksum-verified chezmoi bootstrap, kept here so a release-pinned
# install.sh stays self-contained (repo and npm installs use the helper script).
install_chezmoi_verified_embedded() {
  local chezmoi_version="$1" destination="$2" platform asset base_url temp_dir pinned rc=0
  platform="$(chezmoi_platform)" || return 1
  asset="chezmoi_${chezmoi_version}_${platform}.tar.gz"
  base_url="https://github.com/twpayne/chezmoi/releases/download/v${chezmoi_version}"
  pinned="$(chezmoi_release_sha256 "$asset")" || return 1
  temp_dir="$(umask 077 && mktemp -d)"
  _chezmoi_fetch_install "$temp_dir" "$base_url" "$asset" "chezmoi_${chezmoi_version}_checksums.txt" "$pinned" "$destination" || rc=1
  rm -rf "$temp_dir"
  return "$rc"
}

# chezmoi_older_than <version> <--version output>: a development build names none and passes.
chezmoi_older_than() {
  [[ "$2" =~ version\ v?([0-9]+\.[0-9]+\.[0-9]+) ]] || return 1
  [[ "$(printf '%s\n' "$1" "${BASH_REMATCH[1]}" | sort -t. -k1,1n -k2,2n -k3,3n | head -n 1)" != "$1" ]]
}

# Install chezmoi, or replace one too old for the templates (brew would leave it).
# Without brew, only a SHA-256-verified install: the helper script beside this
# file, else the embedded verifier. Never an unverified script (the get.chezmoi.io
# fallback was a hole), so a failure refuses rather than falling back.
install_chezmoi() {
  local bin_dir="$HOME/.local/bin" version="${CHEZMOI_VERSION:-2.75.0}" verified_installer found
  if command -v chezmoi >/dev/null; then
    found="$(chezmoi --version || true)"
    if ! chezmoi_older_than "$version" "$found"; then
      echo "   chezmoi already installed: $found"
      return 0
    fi
    echo "   $(command -v chezmoi) is older than $version, which these dotfiles need: $found"
  elif command -v brew >/dev/null; then
    echo "   Installing chezmoi via Homebrew..."
    brew install chezmoi >"${TMPDIR:-/tmp}/dotfiles-brew-chezmoi.log" 2>&1 && return 0
    echo "   Homebrew could not install chezmoi (${TMPDIR:-/tmp}/dotfiles-brew-chezmoi.log); using the verified binary."
  fi
  mkdir -p "$bin_dir"
  echo "   Installing chezmoi via binary download..."
  verified_installer="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/tools/ci/install-chezmoi-verified.sh"
  if [[ -f "$verified_installer" ]]; then
    echo "   Using checksum-verified installer..."
    bash "$verified_installer" "$version" "$bin_dir" && return 0
  else
    echo "   Using embedded checksum verifier..."
    install_chezmoi_verified_embedded "$version" "$bin_dir" && return 0
  fi
  printf '\n%s\n' "   The checksum-verified chezmoi install failed.
   Refusing to fall back to an unverified remote script.
   Install chezmoi manually from a trusted source, then re-run install.sh:
     macOS:  brew install chezmoi
     Linux:  see https://www.chezmoi.io/install/" >&2
  return 1
}

# _toml_line <key> <value>: `key = "value"`; nothing for an empty value.
_toml_line() {
  [[ -z "$2" ]] || printf '%s = "%s"\n' "$1" "$(toml_escape "$2")"
}

# Seed git name/email/signingkey from `git config --global` into chezmoi data:
# sourceDir setup skips chezmoi init's prompts, and an empty identity would
# yield a ~/.gitconfig with no [user] ("Author identity unknown"). Idempotent.
seed_git_identity() {
  local cfg="$CHEZMOI_CONFIG_FILE"
  [[ -f "$cfg" ]] || return 0
  grep -q '^\[data\]' "$cfg" 2>/dev/null && return 0
  local gname gemail gkey
  gname="$(git config --global user.name 2>/dev/null || true)"
  gemail="$(git config --global user.email 2>/dev/null || true)"
  gkey="$(git config --global user.signingkey 2>/dev/null || true)"
  [[ -z "$gname" && -z "$gemail" ]] && return 0
  {
    printf '\n[data]\n'
    _toml_line name "$gname"
    _toml_line email "$gemail"
    _toml_line signingkey "$gkey"
  } >>"$cfg"
  echo "   Seeded git identity ($gname <$gemail>) into chezmoi data."
}

# parse_install_args "$@": sets the caller's version, version_set, minimal,
# provision and provision_all (main's locals, by bash's dynamic scope).
parse_install_args() {
  for arg in "$@"; do
    case "$arg" in
      -h | --help)
        show_help
        exit 0
        ;;
      --silent) export DOTFILES_SILENT=1 ;;
      --force) export DOTFILES_NONINTERACTIVE=1 ;;
      --minimal) minimal=1 ;;
      --provision) provision=1 ;;
      --all) provision=1 provision_all=1 ;;
      -*) error "Unknown option: $arg" ;; # single- and double-dash alike
      *) set_version_arg "$arg" ;;
    esac
  done
}

# set_version_arg <arg>: the positional version, once, and a semver (v optional):
# `foobar` must not start a 30s+ download (install.sh fuzz harness, #881).
set_version_arg() {
  [[ $version_set -eq 0 ]] || error "Multiple versions specified: $version and $1"
  if [[ ! "$1" =~ ^v?[0-9]+\.[0-9]+\.[0-9]+([-+][a-zA-Z0-9.-]+)?$ ]]; then
    error "Unrecognized positional argument '$1' — expected a semver version (e.g. v0.2.575)."
  fi
  version="$1"
  version_set=1
}

# Release tag signers: KEYS.asc's key lines (allowed_signers format), embedded so
# the trust root ships with the installer, not with the clone it verifies (a
# tampered clone carries a matching KEYS.asc). test_install_verify_tag.sh: equal.
DOTFILES_ALLOWED_SIGNERS='sebastienrousseau@users.noreply.github.com namespaces="git" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDjGRQyeM79nAb4GHcpGzXMKq7HE3xyEOev4gVsnBN1e sebastienrousseau@users.noreply.github.com
sebastienrousseau@users.noreply.github.com namespaces="git" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAII32YuD6LxBOeFb5kG4Fqbm62kn9OkcHNPJtktO8iYVF sebastienrousseau@users.noreply.github.com
sebastienrousseau@users.noreply.github.com namespaces="git" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDpyzi+T8b2k/LF5b5F4LpczG41nhKAa+DksbII8NDEq sebastienrousseau@users.noreply.github.com
sebastienrousseau@users.noreply.github.com namespaces="git" ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBPreWyAFLkagDnH3b494TeKWSaFWAhpZEvF5QZKxBZygMT1vbfbfLf4HPRwnmAp0lODna8RLaO7uG5D0c885V6M= sebastienrousseau@users.noreply.github.com
sebastienrousseau@users.noreply.github.com namespaces="git" ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBNgIce/UP/A2RFoKtywReEHblXrq5/KAwQJcwQKXwzRROkp7BxQcAw1BvsMef+vtKzKR6843aHpwQBkuevgGQjk= sebastienrousseau@users.noreply.github.com'

# verify_release_tag <repo_dir> <tag> [allowed_signers]: <tag> has a good signature
# from an allowed signer (default: embedded) and HEAD is exactly its commit.
verify_release_tag() {
  local dir="$1" tag="$2" signers_text="${3:-$DOTFILES_ALLOWED_SIGNERS}"
  local signers rc=0 head want
  signers="$(umask 077 && mktemp)"
  printf '%s\n' "$signers_text" >"$signers"
  (cd "$dir" && git -c gpg.ssh.allowedSignersFile="$signers" verify-tag "$tag") >/dev/null 2>&1 || rc=1
  rm -f "$signers"
  [[ $rc -eq 0 ]] || return 1
  head="$(cd "$dir" && git rev-parse HEAD)" || return 1
  want="$(cd "$dir" && git rev-parse "$tag^{commit}")" || return 1
  [[ -n "$head" && "$head" == "$want" ]]
}

# clone_verified_source <tag> <dest>: clone beside <dest>, verify, move into place.
# Fails closed: an unverified clone is deleted, so a re-run never applies it.
clone_verified_source() {
  local tag="$1" dest="$2" url="https://github.com/sebastienrousseau/dotfiles.git" tmp
  mkdir -p "$(dirname "$dest")"
  tmp="$(mktemp -d "${dest%/}.clone.XXXXXX")"
  if ! git clone --depth 1 --branch "$tag" "$url" "$tmp/src" 2>/dev/null; then
    rm -rf "$tmp/src"
    if ! { git clone "$url" "$tmp/src" && (cd "$tmp/src" && git checkout "$tag"); }; then
      rm -rf "$tmp"
      error "Could not clone release $tag."
    fi
  fi
  if ! verify_release_tag "$tmp/src" "$tag"; then
    rm -rf "$tmp"
    error "Release $tag failed signature verification against the KEYS.asc signers embedded in install.sh, or HEAD is not the tagged commit (verification needs git >= 2.34 and ssh-keygen). Nothing was installed."
  fi
  rmdir "$dest" 2>/dev/null || true
  if [[ -e "$dest" ]]; then
    rm -rf "$tmp"
    error "$dest exists and is not empty; move it aside and re-run."
  fi
  mv "$tmp/src" "$dest"
  rm -rf "$tmp"
  echo "   Verified the signed release tag $tag."
}

# deploy_source <want_minimal>: apply from the local source (a checkout or mise's
# install), the legacy location, or a signature-verified clone of release $VERSION.
deploy_source() {
  local tag
  if [[ -d "$SOURCE_DIR/.git" || -f "$SOURCE_DIR/.chezmoiroot" ]]; then
    echo "   Applying from local source: $SOURCE_DIR"
  elif [[ -d "$LEGACY_SOURCE_DIR/.git" ]]; then
    echo "   Migrating from legacy source: $LEGACY_SOURCE_DIR"
    mv "$LEGACY_SOURCE_DIR" "$SOURCE_DIR"
  else
    tag="v${VERSION#v}"
    echo "   Initializing from GitHub (tag: $tag)..."
    printf '%b\n' "${CYAN}   SECURITY NOTE: Cloning the signed release $tag for supply-chain safety${NC}"
    clone_verified_source "$tag" "$SOURCE_DIR"
    ensure_chezmoi_source "$SOURCE_DIR"
    # The first install's backup: until now chezmoi had no source, so the
    # backup above found nothing, and apply would overwrite these files.
    backup_managed_files
  fi
  ensure_chezmoi_source "$SOURCE_DIR"
  apply_source "$1"
}

# provision_toolchain <provision> <want_minimal> [all]: opt-in (--provision or
# DOTFILES_PROVISION=1; it installs packages and may change OS defaults), skipped by
# the minimal profile; runs only scripts changed since their last success unless [all].
provision_toolchain() {
  [[ "$2" -eq 0 ]] || return 0
  if [[ "$1" = "1" ]]; then
    step "Provisioning toolchain (packages, fonts, tools)..."
    # shellcheck source=install/lib/provision.sh
    source "$SOURCE_DIR/install/lib/provision.sh"
    run_provision "$SOURCE_DIR" ${3:+--all} ||
      error "Provisioning failed (above). Fix it, then re-run: bash \"$SOURCE_DIR/install.sh\" --provision"
    # New tools change what templates render. --force: since the first
    # apply, only vendor installers (a PATH line in .bashrc) changed files.
    step "Applying the dotfiles with the new toolchain..."
    chezmoi_apply --force
  else
    step "Configs deployed. To also install the toolchain (packages, fonts, tools):"
    echo "   bash \"$SOURCE_DIR/install.sh\" --provision    # or DOTFILES_PROVISION=1"
    echo "   (or: brew bundle --file ~/.config/shell/Brewfile.cli)"
  fi
}

# print_identity_hint: no git identity means "Author identity unknown"; say how to set it.
print_identity_hint() {
  if [[ -z "$(git config --global user.email 2>/dev/null || true)" ]] &&
    ! grep -q '^email' "$CHEZMOI_CONFIG_FILE" 2>/dev/null; then
    step "No git identity detected. Set yours so commits are attributed:"
    echo "   git config --global user.name  \"Your Name\""
    printf '   %s\n' 'git config --global user.email "you@example.com"' "then re-run: chezmoi apply"
  fi
}

# bootstrap_tools: gum (optional) and chezmoi (required), in parallel.
bootstrap_tools() {
  local pid_gum pid_cm
  # First, so the version check sees the chezmoi the rest of the script runs.
  local bin_dir="$HOME/.local/bin"
  export PATH="$bin_dir:$PATH"
  (bootstrap_gum) &
  pid_gum=$!
  (install_chezmoi) &
  pid_cm=$!
  wait "$pid_gum" || true # gum is optional
  wait "$pid_cm" || error "chezmoi installation failed"
}

# backup_existing: point chezmoi at an existing source and back up what it would
# overwrite; a first install has none yet, so deploy_source backs up after the clone.
backup_existing() {
  step "Backing up existing dotfiles..."
  BACKUP_DIR="$HOME/.dotfiles.bak.$(date +"%Y%m%d_%H%M%S")"
  if [[ -d "$SOURCE_DIR/.git" || -f "$SOURCE_DIR/.chezmoiroot" ]]; then
    ensure_chezmoi_source "$SOURCE_DIR"
  elif [[ -d "$LEGACY_SOURCE_DIR/.git" ]]; then
    ensure_chezmoi_source "$LEGACY_SOURCE_DIR"
  fi
  backup_managed_files
}

main() {
  local version="v0.2.575" version_set=0 minimal=0 want_minimal=0
  local provision="${DOTFILES_PROVISION:-0}" provision_all=""
  parse_install_args "$@"

  step "Checking Prerequisites..."
  OS="$(uname -s)"
  target_os="$(detect_target_os "")" # "": the real filesystem root
  bootstrap_tools

  step "Preparing source directory..."
  VERSION="$version"
  backup_existing

  if detect_container_env ""; then
    DOTFILES_MINIMAL=1
    step "Detected container environment — using minimal profile"
  fi
  # --minimal or a container: written to the per-host chezmoi config once the
  # source is configured and the identity seeded; the tracked source stays clean.
  [[ $minimal -eq 0 && "${DOTFILES_MINIMAL:-0}" != "1" ]] || want_minimal=1

  step "Applying Configuration..."
  # Auto-migration for the 0.2.503 reorg, then the state move (N12), before
  # apply, so the reorg's source-path moves don't delete deployed files.
  run_migration migrate-v0_2-to-v0_2_503.sh "migration exited non-zero — continuing apply" \
    "Running the 0.2.503 layout migration (idempotent; safe on fresh installs)..."
  run_migration migrate-state-to-domains.sh "some state stays in the old directory; the next apply tries again"
  deploy_source "$want_minimal"
  provision_toolchain "$provision" "$want_minimal" "$provision_all"
  success "Configuration loaded. Please restart your shell."
  print_identity_hint
  step "Run 'dot help tour' for an interactive tour of your new dotfiles."
}

# Run main if executed directly (or via bash -c where BASH_SOURCE is unset)
if [[ "${BASH_SOURCE[0]:-}" == "${0:-}" ]] || [[ -z "${BASH_SOURCE[0]:-}" ]]; then
  main "$@"
fi

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by ai-provision.sh (the ai plugin's own modules).
# Shared AI provider install helpers (mise-package map + Claude installer).
#
# Claude Code is installed via Anthropic's native installer rather than
# mise/npm: npm 11 silently drops the platform-native optionalDependency
# on global installs, leaving a broken binary. The native installer
# fetches the platform binary directly to ~/.local/bin/claude and
# self-updates. Requires ui_ok/ui_warn/ui_info to be defined by the caller.

# Re-source guard: cheap short-circuit when sourced from multiple modules.
[[ "${_DOT_LIB_AI_INSTALL_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_AI_INSTALL_LOADED=1

_AI_INSTALL_DIR="${BASH_SOURCE[0]%/*}"
[[ "$_AI_INSTALL_DIR" == /* ]] || _AI_INSTALL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../../lib/dot/verified-download.sh disable=SC1091
source "${DOT_SDK:-$_AI_INSTALL_DIR/../../../../lib/dot}/verified-download.sh"
# shellcheck source=../../../../lib/dot/ai-roster.sh disable=SC1091
source "${DOT_SDK:-$_AI_INSTALL_DIR/../../../../lib/dot}/ai-roster.sh"

# AI CLIs are pinned (decision D3): [ai_tools] maps each mise package to an
# exact version. The provisioning template reads it through chezmoi; these
# helpers read the same data at run time, through chezmoi too, so a per-host
# [data.ai_tools] override in ~/.config/chezmoi/chezmoi.toml counts here as
# it does in the templates. Without chezmoi (or with a fixture file set in
# _AI_PINS_FILE) they read defaults/.chezmoidata.toml directly.
# shellcheck source=../../../../lib/dot/sdk.sh
source "${DOT_SDK:-$_AI_INSTALL_DIR/../../../../lib/dot}/sdk.sh"
_AI_PINS_DEFAULT="$(resolve_chezmoi_source_dir)/.chezmoidata.toml"
_AI_PINS_FILE="$_AI_PINS_DEFAULT"

# _ai_pins_from_chezmoi: "<package><TAB><version>" per [ai_tools] entry as
# chezmoi resolves its data; 1 when chezmoi is absent, fails or has none.
_ai_pins_from_chezmoi() {
  local out
  [[ "$_AI_PINS_FILE" == "$_AI_PINS_DEFAULT" ]] || return 1
  command -v chezmoi >/dev/null 2>&1 || return 1
  out="$(chezmoi execute-template \
    '{{ range $k, $v := .ai_tools }}{{ $k }}{{ "\t" }}{{ $v }}{{ "\n" }}{{ end }}' 2>/dev/null)" || return 1
  [[ -n "$out" ]] || return 1
  printf '%s\n' "$out"
}

# _ai_pins_from_file: the same lines, from [ai_tools] in $_AI_PINS_FILE.
_ai_pins_from_file() {
  [[ -r "$_AI_PINS_FILE" ]] || return 0
  awk '/^\[/ { in_table = ($0 == "[ai_tools]"); next }
    in_table && $2 == "=" { k = $1; v = $3; gsub(/"/, "", k); gsub(/"/, "", v); print k "\t" v }' "$_AI_PINS_FILE"
}

# _ai_pins_load: read the pins into _AI_PINS once per shell (and again when
# _AI_PINS_FILE changes). Call it outside $(...) so the cache is kept.
_ai_pins_load() {
  [[ "${_AI_PINS_FROM:-}" == "$_AI_PINS_FILE" ]] && return 0
  _AI_PINS="$(_ai_pins_from_chezmoi || _ai_pins_from_file)"
  _AI_PINS_FROM="$_AI_PINS_FILE"
}

# _ai_pinned_version <package>: the version pinned for a mise package (its
# [uvx_args=...] options ignored); prints nothing when there is none.
_ai_pinned_version() {
  local key="${1%%\[*}"
  _ai_pins_load
  awk -F '\t' -v k="$key" '$1 == k { print $2; exit }' <<<"$_AI_PINS"
}

# ai_pinned_spec <package>: "<package>@<version>" for mise; 1 (with a
# warning) when the package has no pin, so nothing installs at @latest.
ai_pinned_spec() {
  local version
  version="$(_ai_pinned_version "$1")"
  if [[ -z "$version" ]]; then
    ui_warn "$1" "no pinned version in [ai_tools] (defaults/.chezmoidata.toml)" >&2
    return 1
  fi
  printf '%s@%s\n' "$1" "$version"
}

# _ai_version_newer <a> <b>: 0 when version a is strictly newer than b,
# comparing dot-separated fields as numbers (a leading "v" and any
# -prerelease suffix ignored; a missing field counts as 0).
_ai_version_newer() {
  awk -v a="$1" -v b="$2" 'BEGIN {
    sub(/^v/, "", a); sub(/^v/, "", b); sub(/-.*/, "", a); sub(/-.*/, "", b)
    na = split(a, x, "."); nb = split(b, y, ".")
    for (i = 1; i <= (na > nb ? na : nb); i++) {
      if (x[i] + 0 != y[i] + 0) exit !(x[i] + 0 > y[i] + 0)
    }
    exit 1
  }'
}

# _ai_version_in <file> <package>: the version <file>, one of mise's, gives
# <package> in [tools], a plain string or an inline table's version; nothing
# when it has none.
_ai_version_in() {
  [[ -r "$1" ]] || return 0
  awk -v k="$2" '
    /^\[/ { on = ($0 == "[tools]"); next }
    !on || $2 != "=" { next }
    { key = $1; gsub(/"/, "", key) }
    key == k {
      if (match($0, /version = "[^"]*"/)) v = substr($0, RSTART + 11, RLENGTH - 12)
      else { v = $3; gsub(/"/, "", v) }
      print v; exit
    }' "$1"
}

_ai_mise_dir() { printf '%s' "${MISE_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/mise}"; }
_ai_mise_global() { printf '%s' "${MISE_GLOBAL_CONFIG_FILE:-$(_ai_mise_dir)/config.toml}"; }

# _ai_own_version <package>: the version in mise's global config, which
# outranks conf.d: the user's own pin.
_ai_own_version() { _ai_version_in "$(_ai_mise_global)" "$1"; }

# _ai_effective_pin <package>: the newer one of the dotfiles' pin and your own.
_ai_effective_pin() {
  local pinned own
  pinned="$(_ai_pinned_version "$1")"
  own="$(_ai_own_version "${1%%\[*}")"
  if [[ -n "$own" ]] && _ai_version_newer "$own" "$pinned"; then pinned="$own"; fi
  printf '%s' "$pinned"
}

# _ai_latest <package> <pinned>: the newest release on the pinned major as
# mise resolves it, honouring minimum_release_age. A new major is a migration
# to choose, not a pin bump: anomalyco/opencode tags its separate v2 product
# above the 1.x line pinned, and GitHub never marks v2 latest. A short name
# is resolved through the backend mise installs it with: `mise latest
# opencode` follows the registry's first backend (npm:@opencode/cli), not
# the aqua build pinned. Plugin backends (asdf:*, vfox:*) are looked up by
# the short name: mise reports "plugin not installed" for their backend name.
_ai_latest() {
  local backend="" major="${2#v}"
  [[ "$1" == *:* ]] || backend="$(mise tool --backend "$1" 2>/dev/null || true)"
  case "$backend" in asdf:* | vfox:* | "") backend="$1" ;; esac
  mise latest "$backend${major:+@${major%%.*}}" 2>/dev/null || true
}

# ai_pin_bumps: for `dot system update`, each pinned AI CLI with a newer
# release, one "<package> <pinned> -> <latest>" line each. A gated latest
# older than the pin (a pin set inside the age gate) is not a bump. Pins move
# only when [ai_tools] is edited, so this proposes bumps rather than applying
# them. Plain lines, not ui_info: it runs while the step renderer owns the
# terminal, so the caller lists them once the renderer is done.
ai_pin_bumps() {
  local pkg pinned latest
  command -v mise >/dev/null 2>&1 || return 0
  _ai_pins_load
  while IFS= read -r pkg; do
    [[ -n "$pkg" ]] || continue
    pinned="$(_ai_effective_pin "$pkg")"
    latest="$(_ai_latest "$pkg" "$pinned")"
    if [[ -n "$latest" ]] && _ai_version_newer "$latest" "$pinned"; then
      printf '%s %s -> %s\n' "$pkg" "$pinned" "$latest"
    fi
  done < <(cut -f 1 <<<"$_AI_PINS")
}

# _ai_in_scratch_dir <cmd...> — run a command from a private scratch
# directory, then remove it. npm install scripts (e.g. @charmland/crush)
# unpack downloads into archive-XXXXXX dirs in the current directory, which
# left hundreds of MB in the dotfiles checkout when run from there.
_ai_in_scratch_dir() {
  local dir rc=0
  dir="$(mktemp -d "${TMPDIR:-/tmp}/dot-ai-install.XXXXXX")" || return 1
  (cd "$dir" && "$@") || rc=$?
  rm -rf "$dir"
  return "$rc"
}

# _ai_mise_pkg <binary> — map an AI provider binary to its mise package, as
# the roster (plugins/ai/roster.toml) records it; empty when it has none.
# claude is intentionally absent (native installer, not mise/npm: npm 11
# drops the platform-native optionalDependency on global installs).
_ai_mise_pkg() {
  ai_roster_package "$1" || true
}

# _ai_native_failed LABEL MESSAGE: say so, and note it for _ai_native_install;
# the installers themselves always return 0.
_ai_native_failed() {
  _AI_NATIVE_FAILED=1
  ui_warn "$1" "$2 (continuing)"
}

# The shell files of these dotfiles, which already put ~/.local/bin on PATH.
_AI_SHELL_FILES=(.profile .bash_profile .bashrc .zshenv .zprofile .zshrc .config/fish/config.fish)

# _ai_shell_files_keep DIR: copy the shell files into DIR.
_ai_shell_files_keep() {
  local name
  for name in "${_AI_SHELL_FILES[@]}"; do
    [[ ! -f "$HOME/$name" ]] || cp "$HOME/$name" "$1/${name//\//_}" || return 1
  done
}

# _ai_shell_files_restore DIR: take off what was added below a shell file
# since the copy in DIR. An installer adds its own PATH line there, and the
# file then counts as changed by hand. Any other change is somebody's edit and
# stays.
_ai_shell_files_restore() {
  local name was size
  for name in "${_AI_SHELL_FILES[@]}"; do
    was="$1/${name//\//_}"
    [[ -f "$was" && -f "$HOME/$name" ]] || continue
    ! cmp -s "$was" "$HOME/$name" || continue
    size="$(($(wc -c <"$was")))"
    head -c "$size" "$HOME/$name" | cmp -s - "$was" || continue
    cat "$was" >"$HOME/$name" || ui_warn "$name" "still has the lines an installer added"
  done
}

# _ai_run_vendor_installer LABEL FILE COMMAND...: give the verified installer
# FILE to COMMAND, then delete it. No FILE: its download was refused.
_ai_run_vendor_installer() {
  local label="$1" installer="$2" kept
  shift 2
  if [[ ! -f "$installer" ]]; then
    _ai_native_failed "$label" "installer download/validation failed"
    return 0
  fi
  if ! kept="$(mktemp -d)" || ! _ai_shell_files_keep "$kept"; then
    _ai_native_failed "$label" "no copy of the shell files could be made, so nothing was installed"
    rm -rf "$installer" ${kept:+"$kept"}
    return 0
  fi
  if ui_motion_ok && command -v gum >/dev/null 2>&1; then
    if gum spin --spinner dot --title "Installing $label (native installer)" -- "$@" "$installer"; then
      ui_ok "$label" "installed"
    else
      _ai_native_failed "$label" "install failed"
    fi
  else
    ui_info "Installing" "$label via native installer"
    "$@" "$installer" || _ai_native_failed "$label" "install failed"
  fi
  _ai_shell_files_restore "$kept"
  rm -rf "$installer" "$kept"
}

install_claude_native() {
  local installer
  installer="$(umask 077 && mktemp)"
  download_verified_script https://claude.ai/install.sh "$installer" 262144 || rm -f "$installer"
  _ai_run_vendor_installer "${1:-Claude Code}" "$installer" bash
}

install_agy_native() {
  local installer
  installer="$(umask 077 && mktemp)"
  download_verified_script https://antigravity.google/cli/install.sh "$installer" 262144 || rm -f "$installer"
  _ai_run_vendor_installer "${1:-Antigravity CLI}" "$installer" bash
}

install_kimi_native() {
  local installer
  installer="$(umask 077 && mktemp)"
  download_verified_script https://code.kimi.com/kimi-code/install.sh "$installer" 524288 || rm -f "$installer"
  _ai_run_vendor_installer "${1:-Kimi CLI}" "$installer" bash
}

# CONFIGURE=false: the goose installer otherwise runs `goose configure`
# interactively after install, which hangs in non-interactive contexts (gum
# spin, CI, `dot ai install`). Users can `goose configure` later.
install_goose_native() {
  local installer
  installer="$(umask 077 && mktemp)"
  download_verified_script https://github.com/block/goose/releases/download/stable/download_cli.sh "$installer" 524288 || rm -f "$installer"
  _ai_run_vendor_installer "${1:-Goose}" "$installer" env CONFIGURE=false bash
}

# amp publishes only prerelease-tagged npm versions (0.0.<epoch>-g<sha>),
# which mise's npm backend filters out: `@latest` resolves to nothing. Its
# installer's own version fetch leaves stray whitespace in the string, which
# it then splices into the checksum URL, and curl rejects that. AMP_VERSION
# skips the fetch; empty on failure, when the installer tries its own.
install_amp_native() {
  local installer version
  installer="$(umask 077 && mktemp)"
  version="$(curl --proto '=https' --tlsv1.2 -fsSL https://static.ampcode.com/cli/cli-version.txt 2>/dev/null | tr -d '[:space:]')" || version=""
  download_verified_script https://ampcode.com/install.sh "$installer" 524288 || rm -f "$installer"
  _ai_run_vendor_installer "${1:-Amp}" "$installer" env "AMP_VERSION=$version" bash
}

# herdr-core's installer checks the build against the release manifest's
# sha256 (and, on macOS, Herdr's code signature), installs
# ~/.local/bin/herdr-core, and links hc to it only when no other hc exists. A
# POSIX sh script.
install_hc_native() {
  local installer
  installer="$(umask 077 && mktemp)"
  download_verified_script https://releases.herdr.dev/core/install.sh "$installer" 262144 || rm -f "$installer"
  _ai_run_vendor_installer "${1:-herdr-core}" "$installer" sh
}

# install_perplexity_native [label] — the Perplexity CLI. The pinned
# installer checks the release's signature and checksum and installs to
# ~/.local/bin. Its URL names one release: the unversioned install.sh changes
# with every release, so it cannot stay checksum-pinned, and it only fetches
# this file. The installer refuses to go back a version, so an installed CLI
# updates itself instead (`perplexity update` makes the same checks).
install_perplexity_native() {
  local label="${1:-Perplexity CLI}" installer
  if command -v perplexity >/dev/null 2>&1; then
    perplexity update || _ai_native_failed "$label" "update failed"
    return 0
  fi
  installer=$(umask 077 && mktemp)
  if ! download_verified_script "https://releases.perplexity.ai/artifacts/pplx-maven/com/perplexity/devx/perplexity/2026.12.23.1797984783+5211dfa/perplexity-2026.12.23.1797984783+5211dfa-install-build-dd5cbc85b2d46bad380a7f793f542ba5.sh" "$installer" 262144; then
    _ai_native_failed "$label" "installer download/validation failed"
  else
    ui_info "Installing" "$label via native installer"
    PERPLEXITY_NO_MODIFY_PATH=1 PERPLEXITY_SETUP_ALIAS=1 sh "$installer" ||
      _ai_native_failed "$label" "install failed"
  fi
  rm -f "$installer"
}

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The toolchain side of `dot system update`: prerequisites and consent up front,
# then mise and system-package phases, used by cmd_upgrade in
# plugins/system/libexec/system.sh.
# Sourced by plugins/system/libexec/system.sh after utils.sh; inherits
# set -euo pipefail
#
# cmd_upgrade renders its phases with _upgrade_step, which closes stdin and
# hands the terminal to the step renderer, so nothing here may prompt once
# the phases start. dot_upgrade_prepare runs first and asks every question;
# the phase functions only act on its answers.
#
# Bash 3.2 compatible (macOS /bin/bash): no associative arrays, no namerefs.

[[ -n "${_DOT_UPGRADE_LOADED:-}" ]] && return 0
_DOT_UPGRADE_LOADED=1

# The system package manager `dot system update` would drive, if any.
dot_upgrade_system_pm() {
  local pm
  for pm in brew apt-get dnf pacman zypper; do
    if command -v "$pm" >/dev/null 2>&1; then
      printf '%s' "$pm"
      return 0
    fi
  done
  return 1
}

# _dot_upgrade_sudo_ready: sudo credentials cached for the unattended phase
# (asked once, here, while there is still a terminal to ask on).
_dot_upgrade_sudo_ready() {
  sudo -n true 2>/dev/null && return 0
  dot_can_ask || return 1
  ui_info "sudo" "system package upgrades need your password once"
  sudo -v
}

# _dot_upgrade_consent_system: ask whether to include system packages and
# record the answer in DOT_UPGRADE_SYSTEM (the package manager, or empty).
_dot_upgrade_consent_system() {
  local pm what aur
  DOT_UPGRADE_SYSTEM=""
  pm="$(dot_upgrade_system_pm)" || return 0
  what="$pm"
  [[ "$pm" != pacman ]] || ! aur="$(_dot_upgrade_aur_helper)" || what="pacman, and the AUR with $aur"
  dot_consent "Also upgrade system packages ($what)?" || return 0
  if [[ "$pm" == "brew" ]]; then
    _dot_upgrade_brew_sudo
    _dot_upgrade_mas_sudo
  elif ! _dot_upgrade_sudo_ready; then
    ui_warn "System packages" "skipped — sudo is needed and could not be confirmed"
    return 0
  fi
  DOT_UPGRADE_SYSTEM="$pm"
}

# _dot_upgrade_brew_sudo: formulae never need sudo, but a cask whose upgrade
# removes a .pkg install runs sudo, and with nobody to type the password
# `brew upgrade` fails. With outdated casks, cache sudo now while there is
# a terminal, or name the casks that may fail when there is none.
_dot_upgrade_brew_sudo() {
  local casks
  casks="$(brew outdated --cask --quiet 2>/dev/null | tr '\n' ' ')"
  casks="${casks% }"
  [[ -n "$casks" ]] || return 0
  _dot_upgrade_sudo_ready && return 0
  ui_warn "Casks" "$casks may need sudo — run dot system update in a terminal to upgrade them"
}

# _dot_upgrade_mas_sudo: the same for the App Store: `mas upgrade` needs root
# (seen with mas 7.0.0), which matters only when an app is outdated.
_dot_upgrade_mas_sudo() {
  has_command mas && [[ "${DOTFILES_APP_STORES:-1}" != 0 ]] || return 0
  [[ -n "$(mas outdated 2>/dev/null)" ]] || return 0
  _dot_upgrade_sudo_ready && return 0
  ui_warn "App Store" "updates need sudo — run dot system update in a terminal to install them"
}

# _dot_upgrade_brew_left: after a failed `brew upgrade`, name the casks still
# outdated (a cask that needed sudo is the usual cause) and how to finish.
_dot_upgrade_brew_left() {
  local casks
  casks="$(brew outdated --cask --quiet 2>/dev/null | tr '\n' ' ')"
  casks="${casks% }"
  [[ -n "$casks" ]] || return 1
  printf 'Still outdated: %s. A cask upgrade can need sudo; run: brew upgrade --cask %s\n' "$casks" "$casks" >&2
  return 1
}

# dot_upgrade_prepare <args...>: every question `dot system update` will ask,
# before any phase runs. -y/--yes answers yes to all of them.
dot_upgrade_prepare() {
  local arg
  DOT_UPGRADE_SYSTEM="" DOT_UPGRADE_GLOBALS=0
  dot_apply_yes_flag "$@"
  for arg in "$@"; do
    [[ "$arg" != --globals ]] || DOT_UPGRADE_GLOBALS=1
  done
  dot_ensure_mise "dot system update keeps your CLI tools and runtimes current with it" || true
  _dot_upgrade_consent_system
  _dot_upgrade_consent_hooks
}

# _dot_upgrade_consent_hooks: once per machine, offer to wire dot's agent
# hook into the agents that lack it, recording DOT_UPGRADE_HOOKS=1 on yes.
# The marker is written only when someone answered (a terminal, or -y), so
# an unattended run asks again next time.
_dot_upgrade_consent_hooks() {
  local installer marker unwired
  DOT_UPGRADE_HOOKS=0
  installer="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../cli/libexec" 2>/dev/null && pwd)/hook-install.sh"
  marker="${XDG_STATE_HOME:-$HOME/.local/state}/dot/cli/hook-offer.asked"
  [[ -f "$installer" && ! -f "$marker" ]] || return 0
  [[ "${DOTFILES_YES:-0}" == "1" ]] || dot_can_ask || return 0
  unwired="$(bash "$installer" unwired 2>/dev/null)" || true
  [[ -n "$unwired" ]] || return 0
  if dot_consent "Report agent status to dot from ${unwired//$'\n'/, } (dot cli hook install)?"; then
    DOT_UPGRADE_HOOKS=1
  fi
  mkdir -p "${marker%/*}" && : >"$marker"
}

# _dot_upgrade_mise: missing tools installed, then everything upgraded, from
# $HOME so the global config applies rather than a project's pins. mise
# itself self-updates only when dot installed it from the release (brew and
# distro packages update mise with the system). A failure in one step fails the
# phase, but the others still run, and the last line names what is missing.
_dot_upgrade_mise() (
  cd "$HOME" || exit 1
  export MISE_YES=1
  rc=0
  if [[ "$(command -v mise)" == "$HOME/.local/bin/mise" ]]; then
    mise self-update --yes || rc=1
  fi
  mise install || rc=1
  mise upgrade || rc=1
  missing="$(dot_mise_missing)"
  [[ -z "$missing" ]] || {
    printf 'Not installed: %s. Try again with: cd ~ && mise install\n' "$missing" >&2
    rc=1
  }
  exit "$rc"
)

# _dot_upgrade_system <pm>: the consented system-package upgrade.
_dot_upgrade_system() {
  case "$1" in
    brew) brew update && { brew upgrade || _dot_upgrade_brew_left; } ;;
    apt-get) sudo -n apt-get update && sudo -n env DEBIAN_FRONTEND=noninteractive apt-get -y upgrade ;;
    dnf) sudo -n dnf -y upgrade ;;
    pacman) sudo -n pacman -Syu --noconfirm ;;
    zypper) sudo -n zypper --non-interactive refresh && sudo -n zypper --non-interactive update ;;
    *) return 1 ;;
  esac
}

# _dot_upgrade_aur_helper: the AUR helper on this machine, if any. pacman
# upgrades only what its own repositories have.
_dot_upgrade_aur_helper() {
  local helper
  for helper in paru yay; do
    if has_command "$helper"; then
      printf '%s' "$helper"
      return 0
    fi
  done
  return 1
}

# _dot_upgrade_aur <helper>: every AUR package rebuilt that has a newer
# version. Nobody can answer in a phase, so the build files are not shown for
# review; sudo keeps the password of the system phase through a long build.
_dot_upgrade_aur() {
  local -a args=(-Sua --noconfirm)
  [[ "$1" != paru ]] || args+=(--skipreview)
  "$1" "${args[@]}" --sudoloop --sudoflags=-n
}

# dot_upgrade_aur_step: the AUR phase, where pacman was consented to.
dot_upgrade_aur_step() {
  local helper
  [[ "${DOT_UPGRADE_SYSTEM:-}" == pacman ]] || return 0
  helper="$(_dot_upgrade_aur_helper)" || return 0
  _upgrade_step aur "AUR packages" "${helper}…" -- _dot_upgrade_aur "$helper"
}

# _dot_upgrade_keeps: say why no old version may go; false when they may. A
# missing tool's new version did not install, so the old one may be all there
# is. When the dotfiles phase failed, `dot` itself still runs from the old one.
# No answer from mise is a reason too, and never a "none".
_dot_upgrade_keeps() {
  local missing version rc=0
  if ! missing="$(mise ls --missing 2>/dev/null)"; then
    rc=2
  elif [[ -n "$missing" ]]; then
    echo "kept: a tool did not install (mise ls --missing)"
    return 0
  else
    version="$(dot_mise_launcher_unpinned)" || rc=$?
  fi
  case "$rc" in
    0) echo "kept: dot still runs from release $version" ;;
    2) echo "kept: mise could not say which versions are still needed" ;;
    *) return 1 ;;
  esac
}

# _dot_upgrade_prune: uninstall the tool versions that no configuration asks
# for, last of all, when nothing that has just been upgraded runs from one of
# them. 75 is cmd_upgrade's EX_TEMPFAIL, a skip.
_dot_upgrade_prune() (
  cd "$HOME" || exit 1
  export MISE_YES=1
  ! _dot_upgrade_keeps || exit 75
  n="$(mise ls --prunable 2>/dev/null | grep -c . || true)"
  if [[ "$n" -eq 0 ]]; then
    echo "no old versions"
    exit 0
  fi
  mise prune || exit 1
  echo "removed $n old version(s)"
)

# dot_upgrade_prune_step: the prune phase, where there is a mise.
dot_upgrade_prune_step() {
  has_command mise || return 0
  _upgrade_step prune "Old tool versions" "removing…" -- _dot_upgrade_prune
}

# _dot_upgrade_app_managers: the installed app stores the consented system
# phase also updates (App Store, Flatpak, Snap).
_dot_upgrade_app_managers() {
  local m out=""
  for m in mas flatpak snap; do
    ! has_command "$m" || out="$out $m"
  done
  printf '%s' "${out# }"
}

# _dot_upgrade_apps: each installed app store updated; a failure in one
# fails the phase but the others still run.
_dot_upgrade_apps() {
  local rc=0
  if has_command mas; then mas upgrade || rc=1; fi
  if has_command flatpak; then flatpak update -y --noninteractive || rc=1; fi
  if has_command snap; then sudo -n snap refresh || rc=1; fi
  return "$rc"
}

# _dot_upgrade_globals: pipx venvs, asked for with --globals (per-package
# pip3 upgrades are left out: PEP 668 refuses them). npm and cargo globals
# are not floated: `npm update -g` and `cargo install-update -a` installed
# whatever was published last, npm with its install scripts. Global npm
# tools are exact `npm:` pins in mise's conf.d, which the mise phase
# installs, and cargo tools are [rust_tools] pins (install.sh --provision).
_dot_upgrade_globals() {
  has_command pipx || return 0
  _dot_upgrade_pipx
}

# _dot_upgrade_pipx: pipx upgrade-all. A venv whose Python is gone (Homebrew
# dropped its python@3.x) is never upgraded; pipx's own remedy is to rebuild
# every venv on today's Python, then upgrade again.
_dot_upgrade_pipx() {
  local log rc=0
  log="$(pipx upgrade-all 2>&1)" || rc=$?
  printf '%s\n' "$log"
  ((rc == 0)) && return 0
  [[ "$log" == *"invalid python interpreter"* ]] || return "$rc"
  pipx reinstall-all && pipx upgrade-all
}

# dot_upgrade_hook_steps <src_dir>: dot cli hook install, when consented.
# It runs after the dotfiles phase, so the installer is the one just pulled.
dot_upgrade_hook_steps() {
  [[ "${DOT_UPGRADE_HOOKS:-0}" == 1 ]] || return 0
  _upgrade_step hooks "Agent hooks" "dot cli hook install…" -- \
    bash "$1/plugins/cli/libexec/hook-install.sh" install
}

# dot_upgrade_app_steps: the app-store phase, when any store is installed.
# DOTFILES_APP_STORES=0 shows it as a skip instead, for a machine whose store
# CLI is installed but does not work there.
dot_upgrade_app_steps() {
  local apps
  apps="$(_dot_upgrade_app_managers)"
  [[ -n "$apps" ]] || return 0
  if [[ "${DOTFILES_APP_STORES:-1}" == 0 ]]; then
    ui_step apps "App stores" skip "turned off by DOTFILES_APP_STORES=0"
    return 0
  fi
  _upgrade_step apps "App stores" "${apps}…" -- _dot_upgrade_apps
}

# _dot_upgrade_pins <list>: the AI CLI pin bumps into <list>, one per line;
# the printed line counts them for the step. The ai plugin reports them
# (`dot ai update --check`), so the system plugin loads none of its code.
_dot_upgrade_pins() {
  local n
  "${DOT_SYSTEM_DOT:-$(resolve_source_dir)/bin/dot}" ai update --check >"$1" || return 1
  n="$(grep -c . "$1" || true)"
  if [[ "$n" -eq 0 ]]; then
    echo "every pin is current"
  else
    echo "$n newer release(s), listed below"
  fi
}

# dot_upgrade_pin_report <list>: each bump _dot_upgrade_pins found. Called
# after ui_steps_end, once the renderer has given the terminal back.
dot_upgrade_pin_report() {
  local line
  [[ -s "$1" ]] || return 0
  while IFS= read -r line; do
    ui_info "Pin bump" "$line"
  done <"$1"
  if dot_source_is_mise "$(chezmoi source-path 2>/dev/null)"; then
    ui_info "Pins" "the next release of the dotfiles can bring them; dot ai update installs what is pinned now"
  else
    ui_info "Pins" "dot ai update moves them and installs the new releases"
  fi
}

# dot_upgrade_toolchain_steps [pin-list]: mise and system-package phases,
# per the answers dot_upgrade_prepare recorded. Called inside cmd_upgrade,
# whose _upgrade_step renders each one. With a pin list, the AI CLI pin check
# is a step too, writing the bumps there for dot_upgrade_pin_report.
dot_upgrade_toolchain_steps() {
  if has_command mise; then
    _upgrade_step mise "Mise tools" "installing + upgrading…" -- _dot_upgrade_mise
    # AI CLIs stay at their [ai_tools] pins; collect the bumps to review.
    if [[ -n "${1:-}" ]]; then
      _upgrade_step pins "AI tool pins" "checking for newer releases…" -- _dot_upgrade_pins "$1"
    fi
  else
    ui_step mise "Mise tools" skip "mise not installed — dot update --yes installs it"
  fi
  if [[ -n "${DOT_UPGRADE_SYSTEM:-}" ]]; then
    _upgrade_step system "System packages" "$DOT_UPGRADE_SYSTEM upgrade…" -- _dot_upgrade_system "$DOT_UPGRADE_SYSTEM"
    dot_upgrade_aur_step
    dot_upgrade_app_steps
  elif dot_upgrade_system_pm >/dev/null; then
    ui_step system "System packages" skip "not requested — answer yes, or dot update --yes"
  fi
  if [[ "${DOT_UPGRADE_GLOBALS:-0}" == 1 ]]; then
    _upgrade_step globals "Language globals" "pipx…" -- _dot_upgrade_globals
  fi
}

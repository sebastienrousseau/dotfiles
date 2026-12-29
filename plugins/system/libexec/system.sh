#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
## dot system: status, the scheduled maintenance job, the update path
## (upgrade, moved from meta.sh), OS settings (tune, from appearance.sh) and
## log rotation (log-rotate, from tools.sh). plugins/system/dot-system maps
## the ADR-020 spellings onto these.
## Usage: system.sh [status] | schedule [list|set weekly|daily|off|run]
##        | upgrade [args] | tune [args] | log-rotate [args]
##        | clean-caches [--yes]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"
# shellcheck source=system/schedule.sh
source "$SCRIPT_DIR/system/schedule.sh"
# shellcheck source=system/upgrade.sh
source "$SCRIPT_DIR/system/upgrade.sh"
# shellcheck source=system/clean.sh
source "$SCRIPT_DIR/system/clean.sh"
# shellcheck source=../../../lib/dot/log.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/log.sh"
# shellcheck source=../../../lib/dot/source-verify.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/source-verify.sh"
# shellcheck source=system/mise-source.sh
source "$SCRIPT_DIR/system/mise-source.sh"

# _system_unknown: not a command (127, the one message D7 gives). The
# words are left out, since one may be a secret.
_system_unknown() {
  dot_unknown_command system "system …"
}

_system_schedule() {
  case "${1:-list}" in
    list) dot_system_schedule_list ;;
    set)
      shift
      dot_system_schedule_set "$@"
      ;;
    run) dot_system_schedule_run ;;
    *) _system_unknown schedule "$@" ;;
  esac
}

# Last meaningful line of a captured log, used as a step's `ok` detail.
# Collapses carriage-return progress (git/nvim spam \r), strips ANSI,
# takes the last non-empty line, and clips it so the rendered step stays
# on one line.
_upgrade_last_line() {
  tr '\r' '\n' <"$1" 2>/dev/null |
    sed -E 's/\x1b\[[0-9;?]*[a-zA-Z]//g' |
    awk 'NF{last=$0} END{print last}' |
    cut -c1-56
}

# _upgrade_failure_tail <label> <log>: a failed phase's log tail, with a
# hint when chezmoi stopped on a locally edited file.
_upgrade_failure_tail() {
  ui_err "$1" "log tail:"
  tail -n 15 "$2" | sed 's/^/    /'
  if grep -q 'has changed since chezmoi last wrote it' "$2"; then
    ui_info "Hint" "a managed file was edited locally — run 'chezmoi apply' to choose per file, or 'dot config update' to overwrite"
  fi
}

# _upgrade_dotfiles_mise: the Dotfiles phase when mise installed the source:
# pin the newest release, point chezmoi at its install, apply. No git: the
# development checkout's branch never decides what this machine runs.
_upgrade_dotfiles_mise() {
  local dir
  if ! command -v mise >/dev/null 2>&1; then
    printf 'the dotfiles source is a mise install, but mise is not on PATH\n' >&2
    return 1
  fi
  dir="$(dot_mise_source_install latest)" || return 1
  printf 'Dotfiles source: %s\n' "$dir"
  chezmoi apply --no-tty
}

# _upgrade_dotfiles: the Dotfiles phase of cmd_upgrade. A mise-installed
# source moves its pin (_upgrade_dotfiles_mise). A checkout pulls and applies
# only what an accepted signer signed (lib/dot/source-verify.sh), unless it is
# in a state a pull would break or rewrite: those return EX_TEMPFAIL (75) with
# the reason as the last line. A source without git is chezmoi's to update.
_upgrade_dotfiles() {
  local update_source
  update_source="$(chezmoi source-path 2>/dev/null)" || update_source=""
  if dot_source_is_mise "$update_source"; then
    _upgrade_dotfiles_mise
    return
  fi
  if ! dot_source_is_checkout "$update_source"; then
    chezmoi update --no-tty
    return
  fi
  _upgrade_checkout_is_clean "$update_source" || return $?
  dot_source_update "$update_source" || return $?
  chezmoi apply --no-tty
}

# _upgrade_checkout_is_clean <source>: succeed when nothing local is in the
# way. A dirty checkout is a working state, not a fault: editing the dotfiles
# is what a dotfiles repo is for. Decline the pull (a rebase over local edits is
# not something to do unasked) and let the other phases run, with the reason on
# the step line. Commits not yet on the upstream are work too, and the rebase
# would rewrite them (a merge commit comes back flattened).
_upgrade_checkout_is_clean() {
  local ahead
  if [[ -n "$(git -C "$1" status --porcelain)" ]]; then
    printf 'uncommitted changes; commit or stash them, then rerun\n' >&2
    return "${EX_TEMPFAIL:-75}"
  fi
  ahead="$(git -C "$1" rev-list --count '@{upstream}..HEAD' 2>/dev/null)" || ahead=0
  [[ "$ahead" -gt 0 ]] || return 0
  printf '%s has %s commit(s) not on its upstream; push them or rebase by hand, then rerun\n' \
    "$(git -C "$1" symbolic-ref --quiet --short HEAD)" "$ahead" >&2
  return "${EX_TEMPFAIL:-75}"
}

cmd_upgrade() {
  local src_dir
  src_dir="$(require_source_dir)"

  # Per-step logs. Each phase's stdout+stderr is captured here rather
  # than streamed to the terminal: the git/nvim/chezmoi output is noisy
  # (carriage-return progress bars, remote counters) and, in rich mode,
  # writing it to the terminal corrupts the dot-ui renderer that owns
  # the screen. Failing steps get their tail dumped after the run.
  local log_dir fail_labels=() fail_logs=()
  log_dir="$(mktemp -d "${TMPDIR:-/tmp}/dot-upgrade.XXXXXX")"
  # sysexits EX_TEMPFAIL: a phase returns it to say "not now, and here is
  # why" (last line of its log). It is rendered as a skip, not a failure.
  local EX_TEMPFAIL=75

  # _upgrade_step <id> <label> <running-detail> -- cmd [args...]
  # Renders one tracked step: spinner while it runs, then ok (with the
  # log's last line) or fail. Never aborts the run — a failed phase is
  # recorded and surfaced at the end. The overall command fails if any
  # phase failed, even though independent phases can still finish.
  _upgrade_step() {
    local id="$1" label="$2" running="$3"
    shift 3
    [[ "${1:-}" == "--" ]] && shift
    local log="$log_dir/$id.log" rc=0
    ui_step "$id" "$label" run "$running"
    # stdin is closed on purpose. Output is captured to a log, so a phase
    # that prompts (chezmoi's "X has changed since chezmoi last wrote it?",
    # a git credential helper, nvim waiting on a keypress) would otherwise
    # block on the terminal with its question invisible — the 2026-09-12
    # "chezmoi update seems very slow" report. With no stdin the prompt
    # fails fast, the step is marked failed, and the tail below says why.
    "$@" >"$log" 2>&1 </dev/null || rc=$?
    if [[ "$rc" -eq 0 ]]; then
      ui_step "$id" "" ok "$(_upgrade_last_line "$log")"
    elif [[ "$rc" -eq "$EX_TEMPFAIL" ]]; then
      # The phase declined to run and said why on its last line. Not a
      # fault: it neither fails the run nor gets its log tail dumped.
      ui_step "$id" "" skip "$(_upgrade_last_line "$log")"
    else
      ui_step "$id" "" fail "exited $rc"
      fail_labels+=("$label")
      fail_logs+=("$log")
    fi
    return 0
  }

  # Every question is asked here, before the phases take the terminal.
  dot_upgrade_prepare "$@"
  ui_steps_begin "Upgrade" ""
  dot_upgrade_nix_steps "$src_dir"
  # --no-tty: chezmoi otherwise opens /dev/tty directly for its
  # overwrite prompt, bypassing the closed stdin above and hanging.
  _upgrade_step dotfiles "Dotfiles" "updating the dotfiles…" -- _upgrade_dotfiles
  dot_upgrade_toolchain_steps "$log_dir/pins.list"
  dot_upgrade_hook_steps "$src_dir"

  if has_command nvim; then
    # scripts/nvim/headless-upgrade.lua runs Lazy sync AND waits for
    # Mason's async install queue to drain, so ensure_installed installs
    # (codelldb, debugpy, delve, etc.) aren't aborted by an early quitall.
    #
    # `nvim -l` does NOT load the user's init.lua, so without an explicit
    # -u the script found no lazy.nvim and logged "skipping plugin update"
    # on every run — the upgrade step was a silent no-op. Point -u at the
    # config nvim would load itself (honouring XDG_CONFIG_HOME and
    # NVIM_APPNAME) and skip visibly when there is none to load.
    local nvim_init="${XDG_CONFIG_HOME:-$HOME/.config}/${NVIM_APPNAME:-nvim}/init.lua"
    if [ -f "$nvim_init" ]; then
      DOTFILES_NVIM_UPGRADE=1 _upgrade_step nvim "Neovim plugins" "Lazy, parsers + Mason…" -- \
        nvim --headless -u "$nvim_init" -l "$src_dir/scripts/nvim/headless-upgrade.lua"
    else
      ui_step nvim "Neovim plugins" skip "no init.lua at $nvim_init"
    fi
  fi

  if [ "${DOTFILES_FONTS:-}" = "1" ] &&
    [ -f "$src_dir/scripts/fonts/install-nerd-fonts.sh" ]; then
    _upgrade_step fonts "Nerd Fonts" "installing…" -- \
      sh "$src_dir/scripts/fonts/install-nerd-fonts.sh"
  fi
  dot_upgrade_prune_step

  local n=${#fail_labels[@]} i=0
  ui_steps_end "$([[ "$n" -eq 0 ]] && echo "requested upgrade phases completed" || echo "$n step(s) failed")"
  # Everything below is printed after ui_steps_end, once the rich renderer
  # has torn down: printing mid-render would garble the display.
  dot_upgrade_pin_report "$log_dir/pins.list"
  if [[ "$n" -eq 0 ]]; then
    rm -rf "$log_dir"
    return 0
  fi
  while ((i < n)); do
    _upgrade_failure_tail "${fail_labels[$i]}" "${fail_logs[$i]}"
    ((i++)) || true
  done
  ui_info "Logs" "$log_dir"
  return 1
}

cmd_tune() {
  dot_check_options "dot system settings apply" "" "$@"
  local src_dir
  local platform
  src_dir="$(require_source_dir)"
  platform="$(dot_platform_id)"

  case "$platform" in
    macos)
      exec bash "$src_dir/scripts/tuning/macos.sh" "$@"
      ;;
    linux | wsl)
      exec bash "$src_dir/scripts/tuning/linux.sh" "$@"
      ;;
    *)
      echo "OS tuning not supported on this platform."
      exit 1
      ;;
  esac
}

cmd_log_rotate() {
  dot_check_options "dot system clean --logs" "" "$@"
  run_script "scripts/tools/log-rotate.sh" "Log rotation script" "$@"
}

case "${1:-status}" in
  status) dot_system_status ;;
  settings-show) run_script "scripts/tuning/show.sh" "Settings script" "${@:2}" ;;
  schedule)
    shift
    _system_schedule "$@"
    ;;
  upgrade)
    dot_check_options "dot system update" "--globals --yes -y" "$@"
    dot_ui_command_banner "Meta" upgrade "$@"
    shift
    cmd_upgrade "$@"
    ;;
  tune)
    dot_ui_command_banner "Appearance" tune
    shift
    cmd_tune "$@"
    ;;
  log-rotate)
    dot_ui_command_banner "Tools" log-rotate
    shift
    cmd_log_rotate "$@"
    ;;
  clean-caches)
    shift
    dot_system_clean_caches "$@"
    ;;
  *) _system_unknown "$@" ;;
esac

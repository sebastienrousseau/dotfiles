#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by lib/dot/ui.sh, whose primitives it uses; inherits set -euo pipefail.
# Lines that move: the spinner, the progress bar and ui_run_cmd.

# ═══════════════════════════════════════════════════════════════════════
# The cursor is hidden while a line moves. Ctrl-C, or a request to end, must
# not leave it hidden, nor the work running behind the prompt.
# ═══════════════════════════════════════════════════════════════════════
_UI_RUN_PID=""
_UI_SAVED_TRAPS=""

# _ui_animation_begin: hide the cursor until _ui_animation_end or a signal.
_ui_animation_begin() {
  _UI_SAVED_TRAPS="$(trap -p INT TERM HUP)"
  trap '_ui_animation_stopped INT' INT
  trap '_ui_animation_stopped TERM' TERM
  trap '_ui_animation_stopped HUP' HUP
  ui_hide_cursor
}

# _ui_animation_end: clear the line, show the cursor, give the caller its
# signal handlers back.
_ui_animation_end() {
  trap - INT TERM HUP
  eval "$_UI_SAVED_TRAPS"
  _UI_SAVED_TRAPS=""
  ui_clear_line
  ui_show_cursor
}

# _ui_animation_stopped SIGNAL: end the work and the line, then let SIGNAL do
# what it does without us: the caller's handler, or the end of the script.
_ui_animation_stopped() {
  local pid
  for pid in $_UI_RUN_PID $_UI_SPINNER_PID; do
    pkill -TERM -P "$pid" 2>/dev/null || true
    kill "$pid" 2>/dev/null || true
  done
  _UI_RUN_PID="" _UI_SPINNER_PID=""
  _ui_animation_end
  # The caller's handler is run from here: sent to ourselves, the signal would
  # wait, and under set -e the script can end first.
  eval "set -- $1 $(trap -p "$1")"
  if (($# > 1)); then eval "$4"; else kill -s "$1" "$$"; fi
}

# ═══════════════════════════════════════════════════════════════════════
# Spinner — non-blocking, runs in background
#
#   ui_spinner_start "Loading"
#   some_work ...
#   ui_spinner_stop
# ═══════════════════════════════════════════════════════════════════════
_UI_SPINNER_PID=""

## ui_spinner_start [label] — start a spinner in the background; without a terminal, print the label once.
ui_spinner_start() {
  local label="${1:-Working}"
  ui_init
  # No animation when non-interactive
  [[ ! -t 1 ]] && {
    printf "  %s %s..." "$_GL_INFO" "$label"
    return
  }

  _ui_animation_begin
  (
    trap - INT TERM HUP
    local i=0
    while true; do
      if [[ "$UI_COLOR" = "1" ]]; then
        printf '\r  %s%s%s %s ' "$BLUE" "${_GL_SPINNER[$i]}" "$NORMAL" "$label"
      else
        printf '\r  %s %s ' "${_GL_SPINNER[$i]}" "$label"
      fi
      i=$(((i + 1) % ${#_GL_SPINNER[@]}))
      sleep 0.08
    done
  ) &
  _UI_SPINNER_PID=$!
}

## ui_spinner_stop — stop it, clear its line and show the cursor.
ui_spinner_stop() {
  if [[ -n "$_UI_SPINNER_PID" ]]; then
    kill "$_UI_SPINNER_PID" 2>/dev/null
    wait "$_UI_SPINNER_PID" 2>/dev/null || true
    _UI_SPINNER_PID=""
    _ui_animation_end
  fi
  # The newline is only needed when stdout is NOT a TTY. We must return
  # 0 either way — without the explicit `return 0`, the function's exit
  # status comes from the trailing `[[ ! -t 1 ]] && printf` chain, which
  # is rc=1 on a TTY and breaks every caller running under `set -e`.
  [[ ! -t 1 ]] && printf "\n"
  return 0
}

# ═══════════════════════════════════════════════════════════════════════
# Progress bar
#
#   ui_progress 3 10          # 3/10 complete
#   ui_progress 10 10         # done
# ═══════════════════════════════════════════════════════════════════════

## ui_progress <current> <total> [width] — print a progress bar, WIDTH characters wide (20).
ui_progress() {
  local current="${1:?}" total="${2:?}" width="${3:-20}"
  [[ "$total" -eq 0 ]] && return
  ui_init

  local filled=$((current * width / total))
  local empty=$((width - filled))

  local bar=""
  local i
  for ((i = 0; i < filled; i++)); do bar+="$_GL_BAR_FILL"; done
  for ((i = 0; i < empty; i++)); do bar+="$_GL_BAR_EMPTY"; done

  if [[ "$UI_COLOR" = "1" ]]; then
    printf '%s%s%s' "$BLUE" "${bar:0:$filled}" "$NORMAL"
    printf '%s%s%s' "$GRAY" "${bar:$filled}" "$NORMAL"
  else
    printf '%s' "$bar"
  fi
}

# ═══════════════════════════════════════════════════════════════════════
# Run a command with spinner + progress + result line
#
#   ui_run_cmd "Installing rg" 3 10 mise install ripgrep
#   # Shows:  ⠙ Installing rg  ██████░░░░ 4/10
#   # Then:   ✓ Installing rg          (or ✗ on failure)
# ═══════════════════════════════════════════════════════════════════════

# _ui_run_plain <label> <command...>: no terminal, so a pass or fail line.
_ui_run_plain() {
  local label="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    ui_ok "$label"
  else
    ui_fail "$label"
    return 1
  fi
}

# _ui_run_frame <label> <completed> <total> <frame>: one frame of the
# spinner line; for one of several steps, the progress bar and the counter too.
_ui_run_frame() {
  local glyph="${_GL_SPINNER[$4]}"
  if [[ "$UI_COLOR" = "1" ]]; then
    printf '\r  %s%s%s %s  ' "$BLUE" "$glyph" "$NORMAL" "$1"
  else
    printf '\r  %s %s  ' "$glyph" "$1"
  fi
  (($3 > 1)) || return 0
  ui_progress "$2" "$3"
  printf ' %*d/%d ' "${#3}" "$(($2 + 1))" "$3"
}

# _ui_run_animate <pid> <label> <completed> <total>: spin until <pid> ends.
_ui_run_animate() {
  local frame=0
  while kill -0 "$1" 2>/dev/null; do
    _ui_run_frame "$2" "$3" "$4" "$frame"
    frame=$(((frame + 1) % ${#_GL_SPINNER[@]}))
    sleep 0.08
  done
}

## ui_run_cmd <label> <completed> <total> <command...> — run the command with its output hidden behind a progress line.
ui_run_cmd() {
  local label="$1" completed="$2" total="$3"
  shift 3
  ui_init

  if [[ ! -t 1 ]]; then
    _ui_run_plain "$label" "$@"
    return
  fi

  local rc=0
  _ui_animation_begin
  (
    # Bash makes background work deaf to Ctrl-C; this work is not.
    trap - INT TERM HUP
    "$@" >/dev/null 2>&1
  ) &
  _UI_RUN_PID=$!
  _ui_run_animate "$_UI_RUN_PID" "$label" "$completed" "$total"
  wait "$_UI_RUN_PID" 2>/dev/null || rc=$?
  _UI_RUN_PID=""
  _ui_animation_end

  if [[ "$rc" == "0" ]]; then
    ui_ok "$label"
  else
    ui_fail "$label"
  fi
  return "$rc"
}

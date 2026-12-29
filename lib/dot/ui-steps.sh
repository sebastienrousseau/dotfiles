#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by lib/dot/ui.sh, whose primitives it uses; inherits set -euo pipefail.
#
# Bash 3.2 compatible (macOS /bin/bash).

# ═══════════════════════════════════════════════════════════════════════
# Step-runner API (delegates to the `dot-ui` renderer)
#
# Sequential multi-step operations (theme sync, heal, upgrade, …). In a rich
# TTY with dot-ui present it streams NDJSON to an animated view;
# otherwise it prints today's plain ui_ok/ui_info/ui_fail lines. Every
# step-runner using this one API is what makes the output consistent.
#
#   ui_steps_begin "dot theme" "pulse"
#   ui_step ghostty "Ghostty" run
#   ...work...
#   ui_step ghostty "Ghostty" ok "reloaded"
#   ui_step dms "DMS" na                  # dropped — not applicable here
#   ui_steps_end "reloaded ghostty, desktop"
# ═══════════════════════════════════════════════════════════════════════
_UI_STEPS_ACTIVE=0
_UI_STEPS_RICH=0
_UI_STEPS_FAILED=0
_UI_STEPS_FD=""
_UI_STEPS_PID=""
_UI_STEPS_START=""
# Step id → label store.
#
# This was `declare -gA _UI_STEP_LABELS`. Associative arrays are bash 4
# only, and macOS still ships 3.2 as /bin/bash. The `2>/dev/null ||
# true` made the declaration look harmless, but the *use* was not: on
# 3.2, `arr[some-id]=x` evaluates the subscript as arithmetic, so a
# non-numeric id like "install-deps" became `install - deps` and, under
# `set -u`, aborted with "install: unbound variable". Any `dot` command
# using the steps API died on stock macOS in plain (non-dot-ui) mode.
#
# Parallel indexed arrays work identically on 3.2 and 4+. Step counts
# are small (tens at most), so the linear lookup costs nothing.
_UI_STEP_IDS=()
_UI_STEP_LABEL_VALUES=()

_ui_step_label_set() {
  local id="$1" label="$2" i=0
  while ((i < ${#_UI_STEP_IDS[@]})); do
    if [[ "${_UI_STEP_IDS[$i]}" == "$id" ]]; then
      _UI_STEP_LABEL_VALUES[$i]="$label"
      return 0
    fi
    ((i++)) || true
  done
  _UI_STEP_IDS+=("$id")
  _UI_STEP_LABEL_VALUES+=("$label")
}

# Echoes the stored label, or the id itself when none was recorded.
_ui_step_label_get() {
  local id="$1" i=0
  while ((i < ${#_UI_STEP_IDS[@]})); do
    if [[ "${_UI_STEP_IDS[$i]}" == "$id" ]]; then
      printf '%s' "${_UI_STEP_LABEL_VALUES[$i]}"
      return 0
    fi
    ((i++)) || true
  done
  printf '%s' "$id"
}

# Milliseconds since epoch (macOS `date` lacks %N → fall back to seconds).
_ui_now_ms() {
  local ns
  ns="$(date +%s%N 2>/dev/null || true)"
  if [[ -z "$ns" || "$ns" == *N ]]; then
    echo $(($(date +%s) * 1000))
  else
    echo $((ns / 1000000))
  fi
}

# Minimal JSON string escaper (backslash + quote; flatten newlines/tabs).
_ui_json_esc() {
  local s="${1//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/ }"
  s="${s//$'\t'/ }"
  printf '%s' "$s"
}

# Write one event to the renderer, never failing the caller.
_ui_steps_emit() {
  [[ -n "$_UI_STEPS_FD" ]] || return 0
  # A renderer can exit before its producer (Ctrl-C, crash, closed terminal).
  # `|| true` alone cannot catch SIGPIPE delivered to the parent shell's
  # builtin printf. Ignore PIPE only in the writer subshell, then fall back
  # to plain output without changing the caller's signal handlers.
  if ! (
    trap '' PIPE
    printf '%s\n' "$1" >&"$_UI_STEPS_FD"
  ) 2>/dev/null; then
    # The number that `exec {_UI_STEPS_FD}>` chose.
    eval "exec ${_UI_STEPS_FD}>&-" 2>/dev/null || true
    _UI_STEPS_FD=""
    _UI_STEPS_RICH=0
    if [[ -n "$_UI_STEPS_PID" ]] && ! kill -0 "$_UI_STEPS_PID" 2>/dev/null; then
      wait "$_UI_STEPS_PID" 2>/dev/null || true
      _UI_STEPS_PID=""
    fi
  fi
  return 0
}

# Rich-mode gate: a terminal that may show motion + dot-ui, honouring every
# opt-out.
_ui_steps_rich_ok() {
  # Dynamic file descriptors require Bash 4.1. Stock macOS Bash must select
  # plain output before `exec {fd}>` can terminate it as an invalid command.
  ((BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1] >= 401)) &&
    ui_motion_ok && _ui_dot_ui_ok
}

# _ui_steps_private_dir: a new folder only this user can enter, in the
# runtime directory, else in TMPDIR; false when neither takes one.
_ui_steps_private_dir() {
  local base
  for base in "${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}" "${TMPDIR:-/tmp}"; do
    (umask 077 && mktemp -d "$base/dot-ui.XXXXXX" 2>/dev/null) && return
  done
}

# _ui_steps_connect <fifo>: start dot-ui on a new FIFO and hold its writing
# end. dot-ui reads events on stdin while its stdout stays the terminal, and
# we keep a real PID to wait on when finalising. A shell starts a background
# program with SIGINT ignored; dot-ui gets it back, so that Ctrl-C stops both.
_ui_steps_connect() {
  mkfifo -m 600 "$1" 2>/dev/null || return 1
  (
    trap - INT
    exec dot-ui run
  ) <"$1" &
  _UI_STEPS_PID=$!
  if { exec {_UI_STEPS_FD}>"$1"; } 2>/dev/null; then
    return 0
  fi
  # exec failed — reap the blocked reader and fall back.
  kill "$_UI_STEPS_PID" 2>/dev/null || true
  _UI_STEPS_PID=""
  return 1
}

# _ui_steps_open: rich mode with a connected renderer, or false.
_ui_steps_open() {
  local fifo_dir rc=0
  _ui_steps_rich_ok || return 1
  _ui_export_theme_colors
  fifo_dir="$(_ui_steps_private_dir)" || return 1
  _ui_steps_connect "$fifo_dir/events.fifo" || rc=1
  rm -f "$fifo_dir/events.fifo"
  rmdir "$fifo_dir" 2>/dev/null || true
  return "$rc"
}

# ui_steps_begin <title> [subtitle] — start a list of steps; ui_step fills it.
ui_steps_begin() {
  local title="${1:-}" subtitle="${2:-}"
  ui_init
  _UI_STEPS_ACTIVE=1
  _UI_STEPS_FAILED=0
  _UI_STEPS_START="$(_ui_now_ms)"
  _UI_STEP_IDS=()
  _UI_STEP_LABEL_VALUES=()

  if _ui_steps_open; then
    _UI_STEPS_RICH=1
    _ui_steps_emit "{\"t\":\"header\",\"title\":\"$(_ui_json_esc "$title")\",\"subtitle\":\"$(_ui_json_esc "$subtitle")\"}"
  else
    _UI_STEPS_RICH=0
    [[ -z "$title" ]] || ui_section "$title${subtitle:+ · $subtitle}"
  fi
  return 0
}

# _ui_step_note ID LABEL STATE: what later calls need: the label, which only the
# first event has, and that a step failed.
_ui_step_note() {
  [[ "$3" != fail ]] || _UI_STEPS_FAILED=1
  [[ -z "$2" ]] || _ui_step_label_set "$1" "$2"
}

# ui_step <id> <label> <state> [detail]   state: run|ok|skip|fail|warn|na
ui_step() {
  local id="$1" label="${2:-}" state="${3:-run}" detail="${4:-}"
  [[ "$_UI_STEPS_ACTIVE" == "1" ]] || return 0
  _ui_step_note "$id" "$label" "$state"

  if [[ "$_UI_STEPS_RICH" == "1" ]]; then
    _ui_steps_emit "{\"t\":\"step\",\"id\":\"$(_ui_json_esc "$id")\",\"label\":\"$(_ui_json_esc "$label")\",\"state\":\"$(_ui_json_esc "$state")\",\"detail\":\"$(_ui_json_esc "$detail")\"}"
    [[ "$_UI_STEPS_RICH" == "1" ]] && return 0
  fi

  # Plain mode: remember the label (set on the `run` event), print only on a
  # terminal state so each step is exactly one line.
  local lbl
  lbl="$(_ui_step_label_get "$id")"
  case "$state" in
    ok) ui_ok "$lbl" "$detail" ;;
    skip) ui_info "$lbl" "$detail" ;;
    fail) ui_fail "$lbl" "$detail" ;;
    warn) ui_warn "$lbl" "$detail" ;;
    na | run) : ;;
  esac
  return 0
}

# ui_step_progress <current> <total> — move the progress bar; only dot-ui has one.
ui_step_progress() {
  [[ "$_UI_STEPS_ACTIVE" == "1" && "$_UI_STEPS_RICH" == "1" ]] || return 0
  _ui_steps_emit "{\"t\":\"progress\",\"cur\":${1:-0},\"total\":${2:-0}}"
}

# Indeterminate wait line (spinner + label) — rich mode only.
ui_step_wait() {
  [[ "$_UI_STEPS_ACTIVE" == "1" && "$_UI_STEPS_RICH" == "1" ]] || return 0
  _ui_steps_emit "{\"t\":\"wait\",\"label\":\"$(_ui_json_esc "${1:-}")\"}"
}

# ui_steps_end [summary] — close the list with the summary, which is not a
# green one when a step failed (dot-ui does the same).
ui_steps_end() {
  local summary="${1:-}"
  [[ "$_UI_STEPS_ACTIVE" == "1" ]] || return 0

  if [[ "$_UI_STEPS_RICH" == "1" ]]; then
    local elapsed=$(($(_ui_now_ms) - _UI_STEPS_START))
    _ui_steps_emit "{\"t\":\"done\",\"elapsed_ms\":${elapsed},\"summary\":\"$(_ui_json_esc "$summary")\"}"
    [[ -n "$_UI_STEPS_FD" ]] && exec {_UI_STEPS_FD}>&-
    [[ -n "$_UI_STEPS_PID" ]] && wait "$_UI_STEPS_PID" 2>/dev/null || true
  elif [[ -n "$summary" && "$_UI_STEPS_FAILED" == 1 ]]; then
    ui_fail "Finished with errors" "$summary"
  elif [[ -n "$summary" ]]; then
    ui_ok "Done" "$summary"
  fi

  _UI_STEPS_ACTIVE=0
  _UI_STEPS_RICH=0
  _UI_STEPS_FD=""
  _UI_STEPS_PID=""
  return 0
}

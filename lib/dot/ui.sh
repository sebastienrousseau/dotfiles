#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by scripts/dot/commands/*.sh, scripts/diagnostics/*, scripts/ops/*; inherits set -euo pipefail.
## Dotfiles CLI UI Component Library — Single Source of Truth.
##
## All CLI output MUST go through these primitives.  No raw printf with
## hardcoded ANSI is allowed in scripts; source this file and call the
## functions below instead.
##
## # Primitives
##  Status:   ui_ok, ui_err (stderr), ui_fail (failed result row), ui_warn,
##            ui_info, ui_meta
##  Layout:   ui_header, ui_section, ui_cmd, ui_kv, ui_bullet, ui_logo_dot
##  Animated: ui_spinner_start, ui_spinner_stop, ui_progress, ui_run_cmd
##  Interact: ui_confirm, ui_toast
##  Cursor:   ui_clear_line, ui_hide_cursor, ui_show_cursor
##  Steps:    ui_steps_begin, ui_step, ui_steps_end (ui-steps.sh)
##  Tables:   ui_table_header/row/sep, ui_table_begin/add/end (ui-table.sh)
##
## # Platform Notes
## - macOS:  Full support via Homebrew gum
## - Linux:  Full support (tput, UTF-8)
## - WSL:    Works with Windows Terminal color passthrough
## - CI/TTY: Graceful fallback when stdout is not a terminal
##
## # Standards
## - Respects NO_COLOR (https://no-color.org)
## - Respects DOTFILES_ACCESSIBILITY=1 (ASCII-only, no gum)
## - Guarded against multiple source/init (idempotent)
##
## # Usage
##   source "$SCRIPT_DIR/lib/ui.sh"
##   ui_init
##   ui_header "Section Title"
##   ui_ok "Operation succeeded"

# Re-source guard: re-sourcing would zero out the BOLD/RED/etc colour
# variables that ui_init() populated, breaking already-rendered output.
[[ "${_DOT_LIB_UI_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_UI_LOADED=1

# ═══════════════════════════════════════════════════════════════════════
# State — all zeroed before ui_init
# ═══════════════════════════════════════════════════════════════════════
UI_ENABLED=0 # gum available + interactive
UI_INITED=0  # guard flag
UI_COLOR=0   # tput colors available
UI_UTF8=0    # terminal supports UTF-8

BOLD="" NORMAL="" GRAY=""
RED="" GREEN="" YELLOW="" BLUE="" MAGENTA=""

# Glyph set — overridden to ASCII by DOTFILES_ACCESSIBILITY
_GL_OK="✓"
_GL_FAIL="✗"
_GL_WARN="⚠"
_GL_INFO="•"
_GL_BULLET="•"
_GL_LOGO="◈"
_GL_SPINNER=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
_GL_BAR_FILL="￭"
_GL_BAR_EMPTY="･"
_GL_RULE="─"

# ═══════════════════════════════════════════════════════════════════════
# Initialisation (called once, guard-protected)
# ═══════════════════════════════════════════════════════════════════════
ui_init() {
  [[ "$UI_INITED" = "1" ]] && return 0

  # --- Accessibility: disable gum + UTF-8 glyphs ---
  if [[ "${DOTFILES_ACCESSIBILITY:-0}" == "1" ]]; then
    UI_ENABLED=0
    UI_UTF8=0
    _GL_OK="[OK]"
    _GL_FAIL="[FAIL]"
    _GL_WARN="[WARN]"
    _GL_INFO="[INFO]"
    _GL_BULLET="*"
    _GL_LOGO="@"
    _GL_SPINNER=('-' '\\' '|' '/')
    _GL_BAR_FILL="#"
    _GL_BAR_EMPTY="-"
    _GL_RULE="-"
  else
    # gum detection (interactive TTY only; it draws, so not on a dumb one)
    if [[ -t 1 && "${TERM:-}" != dumb && "${DOTFILES_NO_TUI:-0}" != 1 ]] && command -v gum >/dev/null 2>&1; then
      UI_ENABLED=1
    fi
    # UTF-8 detection from the locale variables: no `locale` fork (P13)
    case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
      *[Uu][Tt][Ff]-8* | *[Uu][Tt][Ff]8*) UI_UTF8=1 ;;
    esac
  fi

  _ui_colours
  UI_INITED=1
}

# _ui_colours: the palette, where colour is wanted (ANSI, no tput). ui_init forked
# about 10 `tput` on a terminal, twice for a dispatched command. These are what
# `tput bold/sgr0/setaf` print on a standard terminal.
_ui_colours() {
  [[ -t 1 && -z "${NO_COLOR:-}" && "${TERM:-}" != dumb ]] || return 0
  UI_COLOR=1
  BOLD=$'\033[1m'
  NORMAL=$'\033[0m'
  RED=$'\033[31m'
  GREEN=$'\033[32m'
  YELLOW=$'\033[33m'
  BLUE=$'\033[34m'
  MAGENTA=$'\033[35m'
  GRAY=$'\033[90m'
}

# ═══════════════════════════════════════════════════════════════════════
# Layout primitives
# ═══════════════════════════════════════════════════════════════════════

# _ui_words TEXT: TEXT in REPLY, in the accessible mode without the characters
# a screen reader spells out.
_ui_words() {
  REPLY="$1"
  [[ "${DOTFILES_ACCESSIBILITY:-0}" == "1" ]] || return 0
  REPLY="${REPLY//•/-}"
  REPLY="${REPLY//—/-}"
  REPLY="${REPLY//–/-}"
  REPLY="${REPLY//…/...}"
  REPLY="${REPLY//→/->}"
  REPLY="${REPLY//·/-}"
}

## ui_rule [width] — print a line as wide as width (47) columns.
ui_rule() {
  local i line=""
  ui_init
  for ((i = 0; i < ${1:-47}; i++)); do line+="$_GL_RULE"; done
  printf '%s\n' "$line"
}

## ui_header <text> — print a main heading.
# Bold in the terminal's own colour: a colour that reads well on a dark
# background is too pale on a light one.
ui_header() {
  local text REPLY
  ui_init
  _ui_words "$1" && text="$REPLY"
  if [[ "$UI_COLOR" = "1" ]]; then
    printf '%s%s%s\n' "$BOLD" "$text" "$NORMAL"
  else
    echo "--- $text ---"
  fi
}

## ui_section <text> — print a heading one level below ui_header.
ui_section() {
  local text REPLY
  ui_init
  _ui_words "$1" && text="$REPLY"
  if [[ "$UI_COLOR" = "1" ]]; then
    printf '%s%s%s\n' "$BOLD" "$text" "$NORMAL"
  else
    echo "== $text =="
  fi
}

# ═══════════════════════════════════════════════════════════════════════
# Status primitives (✓ ✗ ⚠ •)
# ═══════════════════════════════════════════════════════════════════════

## ui_status <symbol> <word> <label> [detail] [colour] [width] — print one status line; the word replaces the symbol with DOTFILES_ACCESSIBILITY=1.
ui_status() {
  local symbol="$1"
  local alt_symbol="$2"
  local label="$3"
  local detail="${4:-}"
  local color="${5:-}"
  local width="${6:-35}"
  local REPLY
  ui_init
  _ui_words "$label" && label="$REPLY"
  _ui_words "$detail" && detail="$REPLY"

  local disp_symbol="$symbol"
  if [[ "${DOTFILES_ACCESSIBILITY:-0}" == "1" ]]; then
    disp_symbol="$alt_symbol"
  elif [[ "$UI_COLOR" = "1" ]] && [[ -n "$color" ]]; then
    disp_symbol="${color}${symbol}${NORMAL}"
  fi

  # One space after a symbol, whatever its colour or its bytes; the words of
  # the accessible mode differ in length, so those are padded.
  [[ "${DOTFILES_ACCESSIBILITY:-0}" != "1" ]] || printf -v disp_symbol '%-6s' "$disp_symbol"
  if [[ -n "$detail" ]]; then
    printf "  %s %-*s %s\n" "$disp_symbol" "$width" "$label" "$detail"
  else
    printf "  %s %s\n" "$disp_symbol" "$label"
  fi
}

# ui_init first: the colours and symbols given to ui_status are its.
## ui_ok <label> [detail] — print a line that says it went well.
ui_ok() { ui_init && ui_status "$_GL_OK" "[OK]" "$1" "${2:-}" "$GREEN"; }
## ui_warn <label> [detail] — print a warning line.
ui_warn() { ui_init && ui_status "$_GL_WARN" "[WARN]" "$1" "${2:-}" "$YELLOW"; }
# Errors are diagnostics, so they go to stderr (ADR-020 N14: results on
# stdout, logs on stderr), coloured only when stderr is a terminal.
ui_err() { ui_init && ui_status "$_GL_FAIL" "[FAIL]" "$1" "${2:-}" "$([[ ! -t 2 ]] || printf %s "$RED")" >&2; }
# A failed row of a report or step list is a result, not a diagnostic: it
# stays on stdout with the rows around it, so `dot doctor >file` or
# `| grep ✗` still sees every failure and its summary line.
ui_fail() { ui_init && ui_status "$_GL_FAIL" "[FAIL]" "$1" "${2:-}" "$RED"; }
## ui_info <label> [detail] — print a line of plain information.
ui_info() { ui_init && ui_status "$_GL_INFO" "[INFO]" "$1" "${2:-}" "$GRAY"; }
## ui_meta <label> [detail] — ui_info with a narrow label column.
ui_meta() { ui_init && ui_status "$_GL_INFO" "[INFO]" "$1" "${2:-}" "$GRAY" 14; }

# ═══════════════════════════════════════════════════════════════════════
# Help / key-value primitives
# ═══════════════════════════════════════════════════════════════════════

## ui_cmd <command> <description> [width] — print one line of a command list.
ui_cmd() {
  local cmd="$1"
  local desc REPLY
  local width="${3:-16}"
  ui_init
  _ui_words "$2" && desc="$REPLY"

  local glyph="$_GL_INFO"
  if [[ "${DOTFILES_ACCESSIBILITY:-0}" == "1" ]]; then
    glyph="-"
  elif [[ "$UI_COLOR" = "1" ]]; then
    glyph="${GREEN}${_GL_INFO}${NORMAL}"
  fi

  if [[ "$UI_COLOR" = "1" ]]; then
    printf "  %s %s%-*s%s %s\n" "$glyph" "$GREEN" "$width" "$cmd" "$NORMAL" "$desc"
  else
    printf "  %s %-*s %s\n" "$glyph" "$width" "$cmd" "$desc"
  fi
}

## ui_bullet <text> — print one bullet point.
ui_bullet() {
  local text REPLY
  ui_init
  _ui_words "$1" && text="$REPLY"
  if [[ "$UI_COLOR" = "1" ]]; then
    printf "  %s%s%s %s\n" "$GRAY" "$_GL_BULLET" "$NORMAL" "$text"
  else
    printf "  %s %s\n" "$_GL_BULLET" "$text"
  fi
}

## ui_kv <key> <value> [width] — print a key and its value in columns.
ui_kv() {
  local key="$1"
  local val="$2"
  local width="${3:-14}" REPLY
  ui_init
  _ui_words "$val" && val="$REPLY"
  if [[ "$UI_COLOR" = "1" ]]; then
    printf "  %s%-*s%s %s\n" "$BOLD" "$width" "$key" "$NORMAL" "$val"
  else
    printf "  %-*s %s\n" "$width" "$key" "$val"
  fi
}

## ui_key_value <key> <value> [width] — another name for ui_kv.
ui_key_value() { ui_kv "$@"; }

# ═══════════════════════════════════════════════════════════════════════
# Cursor control
# ═══════════════════════════════════════════════════════════════════════

## ui_clear_line — clear the current line and return to its start.
ui_clear_line() { printf '\r\033[K'; }
## ui_hide_cursor — hide the cursor; on a terminal only.
ui_hide_cursor() { [[ -t 1 ]] && printf '\033[?25l'; }
## ui_show_cursor — show the cursor again; on a terminal only.
ui_show_cursor() { [[ -t 1 ]] && printf '\033[?25h'; }

# ═══════════════════════════════════════════════════════════════════════
# Spinner — non-blocking, runs in background
#
#   ui_spinner_start "Loading"
#   some_work ...
#   ui_spinner_stop
# ═══════════════════════════════════════════════════════════════════════
_UI_SPINNER_PID=""

## ui_motion_ok — true on a terminal, unless --no-motion or --quiet was given.
ui_motion_ok() { [[ -t 1 && "${DOTFILES_NO_MOTION:-0}" != "1" && "${DOT_QUIET:-0}" != "1" ]]; }
[[ "${DOTFILES_NO_MOTION:-0}" != "1" ]] || export CLX_NO_PROGRESS=1 # what mise reads

## ui_progress_note <text> — "text...", what is being done now; not with --quiet.
ui_progress_note() { [[ "${DOT_QUIET:-0}" = "1" ]] || printf '%s...\n' "$1"; }

## ui_spinner_start [label] — start a spinner in the background; where nothing may move, print the label once.
ui_spinner_start() {
  local label="${1:-Working}"
  ui_init
  if ! ui_motion_ok; then
    ui_progress_note "  $_GL_INFO $label"
    return 0
  fi
  ui_hide_cursor
  (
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
  [[ -n "$_UI_SPINNER_PID" ]] || return 0
  kill "$_UI_SPINNER_PID" 2>/dev/null || true
  wait "$_UI_SPINNER_PID" 2>/dev/null || true
  _UI_SPINNER_PID=""
  ui_clear_line
  # 0 whatever the last test says: callers run under `set -e`.
  ui_show_cursor || true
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

# _ui_run_plain <label> <command...>: nothing may move, so a pass or fail line.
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
# spinner line, with the progress bar and the step counter.
_ui_run_frame() {
  local glyph="${_GL_SPINNER[$4]}"
  if [[ "$UI_COLOR" = "1" ]]; then
    printf '\r  %s%s%s Installing %s%s%s  ' "$BLUE" "$glyph" "$NORMAL" "$MAGENTA" "$1" "$NORMAL"
  else
    printf '\r  %s Installing %s  ' "$glyph" "$1"
  fi
  ui_progress "$2" "$3"
  printf ' %*d/%d ' "${#3}" "$(($2 + 1))" "$3"
}

# _ui_run_animate <pid> <label> <completed> <total>: spin until <pid> ends.
_ui_run_animate() {
  local frame=0
  ui_hide_cursor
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

  if ! ui_motion_ok; then
    _ui_run_plain "$label" "$@"
    return
  fi

  # Run command in background; its status comes back through a file.
  local rc_file pid rc=""
  rc_file=$(mktemp)
  (
    "$@" >/dev/null 2>&1
    echo $? >"$rc_file"
  ) &
  pid=$!

  _ui_run_animate "$pid" "$label" "$completed" "$total"
  wait "$pid" 2>/dev/null

  # Guard against the rc_file being empty (race between subshell exit
  # and parent read): an unset rc would default to non-numeric "" and
  # fail the `[[ == "0" ]]` check confusingly. Treat empty as failure.
  [[ -s "$rc_file" ]] && rc="$(<"$rc_file")"
  rm -f "$rc_file"
  rc="${rc:-1}"

  ui_clear_line
  ui_show_cursor
  if [[ "$rc" == "0" ]]; then
    ui_ok "$label"
  else
    ui_fail "$label"
  fi
  return "$rc"
}

# ═══════════════════════════════════════════════════════════════════════
# Theme colour export — dogfood the active wallpaper theme in dot-ui
#
# Exports DOT_UI_* from the palette.v1 contract (palette.env), which chezmoi
# renders for the theme `dot theme` applies, so the renderer matches the
# terminal. Nothing here reads the theme manifest. Missing values are fine:
# dot-ui falls back per field to its fixed palette.
# ═══════════════════════════════════════════════════════════════════════

# _ui_dot_ui_ok: dot-ui is installed and no opt-out asks for plain output.
_ui_dot_ui_ok() {
  [[ "${DOTFILES_ACCESSIBILITY:-0}" != "1" ]] || return 1
  [[ -z "${NO_COLOR:-}" ]] || return 1
  [[ "${DOTFILES_NO_TUI:-0}" != "1" ]] || return 1
  command -v dot-ui >/dev/null 2>&1
}

# _ui_palette_file: where the palette.v1 contract is deployed.
_ui_palette_file() {
  printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/palette.env"
}

# _ui_export_theme_colors: export DOT_UI_<KEY> for each colour in the
# palette, once per process. The file is parsed, never sourced: only the
# known keys with a #rrggbb value are taken.
_ui_export_theme_colors() {
  [[ "${_UI_COLORS_EXPORTED:-0}" == "1" ]] && return 0
  _UI_COLORS_EXPORTED=1
  local file key value
  file="$(_ui_palette_file)"
  [[ -f "$file" ]] || return 0
  while IFS='=' read -r key value; do
    [[ "$value" =~ ^#[0-9A-Fa-f]{6}$ ]] || continue
    case "$key" in
      ACCENT | ERROR | WARNING | SUCCESS | INFO | PANEL | BORDER | FG | BG)
        export "DOT_UI_$key=$value"
        ;;
    esac
  done <"$file"
}

# ═══════════════════════════════════════════════════════════════════════
# Interactive picker — themed dot-ui list with fzf/gum/plain fallback
#
#   sel="$(printf '%s\n' "$rows" | ui_pick --header "…" --prompt "…")"
#
# Prints the chosen line (empty on cancel / no selector). Prefers dot-ui pick
# (rendered on /dev/tty, themed to the wallpaper); falls back to fzf, then gum
# choose. dot-ui pick's exit code distinguishes an intentional cancel (1, stop)
# from an inability to run (2, fall back).
# ═══════════════════════════════════════════════════════════════════════
ui_pick() {
  local header="" prompt="" preview="" input
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --header)
        header="${2:-}"
        shift 2
        ;;
      --prompt)
        prompt="${2:-}"
        shift 2
        ;;
      # Optional fzf preview command. Only the fzf backend can honour it;
      # dot-ui and gum have no equivalent, so they simply ignore it and the
      # caller still gets a working picker.
      --preview)
        preview="${2:-}"
        shift 2
        ;;
      *) shift ;;
    esac
  done
  ui_init
  input="$(cat)"

  if _ui_dot_ui_ok && _ui_pick_dot_ui "$input" "$header" "$prompt"; then
    return 0
  fi
  _ui_pick_plain "$input" "$header" "$prompt" "$preview"
}

# _ui_pick_plain <input> <header> <prompt> <preview command>: fzf, else gum;
# prints nothing when no interactive selector is available. With --plain no
# list opens: the choices are shown, and none is picked.
_ui_pick_plain() {
  [[ -t 2 ]] || return 0
  if [[ "${DOTFILES_NO_TUI:-0}" == "1" ]]; then
    printf '%s\n' ${2:+"$2"} "$1" >&2
  elif command -v fzf >/dev/null 2>&1; then
    _ui_pick_fzf "$@"
  elif command -v gum >/dev/null 2>&1; then
    printf '%s\n' "$1" | gum choose || true
  fi
}

# _ui_pick_dot_ui <input> <header> <prompt>: false when dot-ui could not run,
# so the caller falls back; a cancel is a success that prints nothing.
_ui_pick_dot_ui() {
  local sel rc=0
  _ui_export_theme_colors
  sel="$(printf '%s\n' "$1" | dot-ui pick --header "$2" --prompt "$3")" || rc=$?
  case "$rc" in
    0) printf '%s\n' "$sel" ;;
    1) return 0 ;; # cancelled — no selection
    *) return 1 ;; # 2 = could not run → fall through
  esac
}

# _ui_pick_fzf <input> <header> <prompt> <preview command>
_ui_pick_fzf() {
  local -a fzf_args=(--height 30 --reverse --no-sort --ansi)
  if [[ -n "$4" ]]; then
    fzf_args+=(--preview "$4" --preview-window 'right:50%:wrap')
  else
    fzf_args+=(--no-preview)
  fi
  [[ -z "$2" ]] || fzf_args+=(--header "$2")
  [[ -z "$3" ]] || fzf_args+=(--prompt "$3 ")
  printf '%s\n' "$1" | fzf "${fzf_args[@]}" || true
}

# ═══════════════════════════════════════════════════════════════════════
# Interactive confirm prompt
#
#   if ui_confirm "Apply changes?"; then ... fi
#   ui_confirm "Destroy?" "n"          # default No
# ═══════════════════════════════════════════════════════════════════════

## ui_confirm <question> [y|n] — ask yes or no; the default (y) answers where nobody can.
ui_confirm() {
  local prompt="${1:?}" default="${2:-y}"
  ui_init

  # Non-interactive: use default
  if [[ ! -t 0 ]] || [[ "${DOTFILES_NONINTERACTIVE:-0}" = "1" ]]; then
    [[ "$default" =~ ^[Yy] ]]
    return $?
  fi

  # gum selects Yes unless told otherwise, and Enter takes what is selected.
  if [[ "$UI_ENABLED" = "1" ]]; then
    local selected=true
    [[ "$default" =~ ^[Yy] ]] || selected=false
    gum confirm --default="$selected" "$prompt"
    return $?
  fi

  local hint="Y/n"
  [[ "$default" =~ ^[Yy] ]] || hint="y/N"

  local answer
  printf "  %s [%s] " "$prompt" "$hint"
  read -r answer </dev/tty
  answer="${answer:-$default}"
  [[ "$answer" =~ ^[Yy] ]]
}

# ═══════════════════════════════════════════════════════════════════════
# Toast — ephemeral status message (error / success / info)
#
#   ui_toast "success" "Config applied"
#   ui_toast "error"   "chezmoi drift detected"
#   ui_toast "warn"    "3 optional tools missing"
# ═══════════════════════════════════════════════════════════════════════

## ui_toast <level> <text> — print the text as success, error, warn or info.
ui_toast() {
  local level="${1:?}" msg="${2:?}"
  ui_init
  case "$level" in
    success | ok) ui_ok "$msg" ;;
    error | err) ui_err "$msg" ;;
    warn) ui_warn "$msg" ;;
    *) ui_info "$msg" ;;
  esac
}

# ═══════════════════════════════════════════════════════════════════════
# Logo
# ═══════════════════════════════════════════════════════════════════════

## ui_logo_dot [title] — print the logo, with the title below it.
ui_logo_dot() {
  local title REPLY
  ui_init
  _ui_words "${1:-}" && title="$REPLY"
  printf "\n"
  if [[ "${DOTFILES_ACCESSIBILITY:-0}" == "1" ]]; then
    printf "DOTFILES\n"
  elif [[ "$UI_UTF8" = "1" ]]; then
    printf "%s%s DOTFILES %s\n" "${BOLD}${BLUE}" "$_GL_LOGO" "${NORMAL}"
  else
    printf "%sDOTFILES%s\n" "${BOLD}${BLUE}" "${NORMAL}"
  fi
  if [[ -n "$title" ]]; then
    if [[ "$UI_COLOR" = "1" ]]; then
      printf "%s%s%s\n\n" "${GRAY}" "$title" "${NORMAL}"
    else
      printf "%s\n\n" "$title"
    fi
  else
    printf "\n"
  fi
}

## ui_product_banner [title] — print the logo once per command; not with DOTFILES_SHOW_LOGO=0.
ui_product_banner() {
  local title="${1:-Dot}"
  ui_init
  if [[ "${DOTFILES_SHOW_LOGO:-1}" != "1" ]]; then
    return 0
  fi
  if [[ "${DOTFILES_LOGO_PRINTED:-0}" = "1" ]]; then
    return 0
  fi
  ui_logo_dot "$title"
  DOTFILES_LOGO_PRINTED=1
  export DOTFILES_LOGO_PRINTED
}

## ui_dot_banner [section] — ui_product_banner with "Dot • section" as its title.
ui_dot_banner() {
  local section="${1:-Dot}"
  ui_product_banner "Dot • $section"
}

# The step-runner and the tables, beside this file, loaded on first use: most
# commands show neither, and reading them cost each start 4% of its work. Each
# stand-in sources the file, which replaces it, then calls the real one. An
# absolute path: the caller may have changed directory by then.
_UI_LIB_DIR="${BASH_SOURCE[0]%/*}"
[[ "$_UI_LIB_DIR" == /* ]] || _UI_LIB_DIR="$PWD/$_UI_LIB_DIR"
_ui_load_later() {
  local file="$1" fn
  shift
  for fn in "$@"; do
    eval "$fn() {
      source \"\$_UI_LIB_DIR/$file\"
      $fn \"\$@\"
    }"
  done
}
_ui_load_later ui-steps.sh ui_steps_begin ui_step ui_step_progress ui_step_wait ui_steps_end
_ui_load_later ui-table.sh ui_table_header ui_table_row ui_table_sep ui_table_begin ui_table_add ui_table_end
unset -f _ui_load_later

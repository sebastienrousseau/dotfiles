# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Description:
#   matrix is a wrapper around cmatrix with a bash fallback for terminals
#   without cmatrix installed. Supports color themes and speed options.
#
################################################################################

VERSION="2.0.0"

show_help() {
  cat <<'EOH'
Matrix Effect Generator (matrix)

Usage:
  matrix [options]

Options:
  --color <name>       green (default), purple, red, blue, white, yellow
  --rainbow            Rainbow color effect
  --slow               Reduce animation speed
  --fast               Increase animation speed
  --help               Display this help menu
  --version            Display version information

Press 'q' or Ctrl+C to exit.
EOH
}

show_version() {
  echo "Matrix Effect Generator v${VERSION}"
}

# _matrix_parse <args>: read the options into matrix's color, speed and
# rainbow (bash's and zsh's dynamic scope).
_matrix_parse() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --color)
        color="${2:-green}"
        # --color as the last word means the default color.
        if [[ $# -gt 1 ]]; then shift; fi
        ;;
      --rainbow) rainbow=1 ;;
      --slow | --fast) speed="${1#--}" ;;
      *)
        echo "Unknown option: '$1'" >&2
        return 1
        ;;
    esac
    shift
  done
}

# _matrix_background: the terminal's background as "1111/2222/3333"; nothing
# when it does not say within a tenth of a second. dd waits for the answer:
# bash 3.2 refuses `read -t 0.1`.
_matrix_background() {
  local modes answer
  modes="$({ stty -g </dev/tty; } 2>/dev/null)" || return 0
  stty -icanon -echo min 0 time 1 </dev/tty
  printf '\e]11;?\e\\' >/dev/tty
  answer="$({ dd bs=64 count=1 </dev/tty; } 2>/dev/null)"
  stty "$modes" </dev/tty
  [[ "$answer" == *rgb:* ]] || return 0
  answer="${answer##*rgb:}"
  printf '%s' "${answer%%[!0-9a-fA-F/]*}"
}

# _matrix_native: run cmatrix, the native C version: smooth, with proper
# signal handling.
_matrix_native() {
  local rc=0 _bg=""
  local -a cmatrix_args=(-b)
  case "$speed" in
    slow) cmatrix_args+=(-u 8) ;;
    fast) cmatrix_args+=(-u 2) ;;
  esac
  if [[ "$rainbow" -eq 1 ]]; then
    cmatrix_args+=(-r)
  else
    case "$color" in
      purple | magenta) cmatrix_args+=(-C magenta) ;;
      green | red | blue | white | yellow) cmatrix_args+=(-C "$color") ;;
    esac
  fi
  # Query terminal's actual background color via OSC 11 and remap
  # ANSI color 0 to match, so ncurses uses the real background
  # (preserving transparency if the terminal supports it).
  _bg="$(_matrix_background)"
  [[ -z "$_bg" ]] || printf '\e]4;0;rgb:%s\e\\' "$_bg"
  cmatrix "${cmatrix_args[@]}" || rc=$?
  printf '\e]104;0\e\\' # Restore color 0 to terminal default
  return "$rc"
}

# _matrix_escape <color>: its escape sequence. Plain `case` rather than
# `declare -A` (associative arrays are bash 4+; macOS ships bash 3.2).
# Default is green for any unknown colour. They are the colours of the
# terminal, which every theme keeps at 7:1 on its background.
_matrix_escape() {
  case "$1" in
    purple) echo '\033[35m' ;;
    red) echo '\033[31m' ;;
    blue) echo '\033[34m' ;;
    white) echo '\033[37m' ;;
    yellow) echo '\033[33m' ;;
    *) echo '\033[32m' ;; # green (default)
  esac
}

# _matrix_draw <escape> <rainbow>: place the drops read on stdin, one
# "rows cols column letter" line each. With rainbow every letter gets a color
# of its own.
_matrix_draw() {
  # shellcheck disable=SC2016
  awk -v color="$1" -v rainbow="$2" -v reset='\033[0m' '
    # A list: the awk of macOS cuts a string in bytes, not in letters.
    BEGIN { split("日 ﾊ ﾐ ﾋ ｰ ｳ ｼ ﾅ ﾐ ﾆ ｻ ﾜ ﾂ ｵ ﾘ ｱ ﾎ ﾃ ﾏ ｹ ﾒ ｴ ｶ ｷ ﾑ ﾕ ﾗ ｾ ﾈ ｽ ﾀ ﾇ ﾍ", letters, " ") }
    {
      letter=letters[$4]; if (letter == "") next;
      a[$3] = 0;
      for (x in a) {
        o = a[x]; a[x]++;
        rc = rainbow ? "\033[3" 1 + int(rand() * 6) "m" : color;
        if (o > 0 && x > 0) {
          printf "\033[%d;%dH%s%s%s", o, x, rc, letter, reset;
          printf "\033[%d;%dH%s%s%s", a[x], x, reset, letter, reset;
        }
        if (a[x] >= $1) a[x] = 0;
      }
    }'
}

# _matrix_fallback: the shell + awk implementation.
_matrix_fallback() {
  local esc_color sleep_val=0.04
  esc_color="$(_matrix_escape "$color")"
  case "$speed" in
    slow) sleep_val=0.08 ;;
    fast) sleep_val=0.02 ;;
  esac

  # A subshell, so that its traps and the terminal's modes end with it.
  (
    local _modes
    _modes="$({ stty -g </dev/tty; } 2>/dev/null)"
    _matrix_cleanup() {
      # After Ctrl-C bash 3.2 has the terminal back already, and would stop us
      # for setting its modes.
      trap '' TTOU
      [[ -z "$_modes" ]] || stty "$_modes" </dev/tty
      printf '\e[?25h'
      tput cnorm 2>/dev/null
      tput rmcup 2>/dev/null
    }
    trap '_matrix_cleanup' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    tput smcup
    printf '\e[?25l\e[0m'
    clear
    # A read returns at once, with the key that was typed or with nothing.
    [[ -z "$_modes" ]] || stty -icanon -echo min 0 time 0 </dev/tty

    # In brackets: zsh forgets the traps when Ctrl-C ends a function there.
    _matrix_frames "$sleep_val" | (_matrix_draw "$esc_color" "$rainbow")
  )
}

# _matrix_frames <seconds>: a drop a frame, until q is typed. dd reads the key
# because neither bash 3.2 nor zsh has bash's `read -n 1 -t 0.01`.
_matrix_frames() {
  local cols="${COLUMNS:-$(tput cols 2>/dev/null || echo 80)}"
  local rows="${LINES:-$(tput lines 2>/dev/null || echo 40)}" key=""
  while [[ "$key" != [qQ] ]]; do
    echo "$rows $cols $((RANDOM % cols)) $((RANDOM % 72))"
    sleep "$1"
    key="$({ dd bs=1 count=1 </dev/tty; } 2>/dev/null)"
  done
}

matrix() {
  case "${1:-}" in
    --help)
      show_help
      return 0
      ;;
    --version)
      show_version
      return 0
      ;;
  esac

  local color="green" speed="" rainbow=0
  _matrix_parse "$@" || return 1
  if command -v cmatrix >/dev/null 2>&1; then
    _matrix_native
  else
    _matrix_fallback
  fi
}

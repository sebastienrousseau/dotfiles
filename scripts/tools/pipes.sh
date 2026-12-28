#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
set -euo pipefail

# Simple terminal pipes screensaver
# Inspired by pipes.sh but kept minimal for portability

cols=$(tput cols 2>/dev/null || echo 80)
rows=$(tput lines 2>/dev/null || echo 24)

modes="$(stty -g 2>/dev/null || true)"

cleanup() {
  tput cnorm 2>/dev/null || true
  [[ -z "$modes" ]] || stty "$modes"
  clear
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

tput civis 2>/dev/null || true
# A read returns at once, with the key that was typed or with nothing: a
# timeout shorter than a second is an error in bash 3.2.
[[ -z "$modes" ]] || stty -icanon -echo min 0 time 0
clear

# key_pressed: only a terminal has keys; other input would block the read.
key_pressed() {
  local key=""
  [[ -n "$modes" ]] || return 1
  read -r key || [[ -n "$key" ]]
}

symbols=("|" "-" "+" "┘" "└" "┐" "┌")
colors=(31 32 33 34 35 36 37)

# draw: one symbol, and a clear at the edges or now and then.
draw() {
  local x=$((RANDOM % cols + 1)) y=$((RANDOM % rows + 1)) sym color
  sym=${symbols[$((RANDOM % ${#symbols[@]}))]}
  color=${colors[$((RANDOM % ${#colors[@]}))]}
  printf "\033[%s;%sH\033[%sm%s\033[0m" "$y" "$x" "$color" "$sym"
  sleep 0.01
  if [[ "$y" -ge "$rows" ]]; then
    clear
  fi
  if [[ "$x" -ge "$cols" ]]; then
    clear
  fi
  if [[ "$RANDOM" -gt 32000 ]]; then
    clear
  fi
}

until key_pressed; do
  draw
  # slow down slightly
  sleep 0.01
done

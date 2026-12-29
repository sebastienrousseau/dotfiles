#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# Sourced by plugins/ai/libexec/ai.sh (--style) and patterns.sh; inherits
# set -euo pipefail.

# ai_pattern_file DIR NAME: the file of pattern NAME, which need not be there;
# 1 when NAME is no name. One with a / in it, or a dot at its start, leads to
# a file that is no pattern (proofs/Dotfiles/AiTools.lean).
ai_pattern_file() {
  case "$2" in "" | */* | .*) return 1 ;; esac
  printf '%s/%s.md\n' "$1" "$2"
}

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by tools/release/stage-dot.sh; inherits set -euo pipefail.
# Defines stage_source only, so tests can run it on fixture trees.

# stage_source SRC DEST: the whole chezmoi source (defaults/, which
# .chezmoiroot names) and the installer with its provisioning scripts, so a
# release unpacked by mise (github:sebastienrousseau/dotfiles) is a source
# chezmoi applies from. A checkout copies its tracked files only (no
# .DS_Store or build output); any other tree is copied whole.
stage_source() {
  if git -C "$1" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    (cd "$1" && git ls-files -z -- defaults install install.sh | tar --null -T - -cf -) |
      tar -xf - -C "$2"
  else
    cp -R "$1/defaults" "$1/install" "$1/install.sh" "$2/"
  fi
}

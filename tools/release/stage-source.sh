#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by tools/release/stage-dot.sh; inherits set -euo pipefail.
# Defines stage_source only, so tests can run it on fixture trees.

# stage_source SRC DEST: the whole chezmoi source (defaults/, which
# .chezmoiroot names) and the installer with its provisioning scripts, so a
# release unpacked by mise (github:sebastienrousseau/dotfiles) is a source
# chezmoi applies from. A checkout that tracks the source copies its tracked
# files only (no .DS_Store or build output); any other tree, a bare
# `git init` included, is copied whole.
#
# STAGE_APPLY_INPUTS: files outside defaults/ that an apply's run scripts
# hash or run (36-dot-manpages, 37-dot-completions); without them the
# templates fail to render and the apply stops.
STAGE_APPLY_INPUTS=(schemas/cli/flags.json schemas/cli/domains.json tools/docs/gen_manpages.py
  tools/docs/gen_completions.py tools/docs/man/dot.1.in)
# _stage_unpack <folder>: the archive on stdin. A Mac's tar leaves at the end
# mark, and the tar that still fills its last block would fail: read the rest.
_stage_unpack() { tar -xf - -C "$1" && cat >/dev/null; }
stage_source() {
  if git -C "$1" ls-files --error-unmatch -- install.sh >/dev/null 2>&1; then
    (cd "$1" && git ls-files -z -- defaults install install.sh "${STAGE_APPLY_INPUTS[@]}" | tar --null -T - -cf -) |
      _stage_unpack "$2"
  else
    cp -R "$1/defaults" "$1/install" "$1/install.sh" "$2/"
    (cd "$1" && tar -cf - "${STAGE_APPLY_INPUTS[@]}") | _stage_unpack "$2"
  fi
}

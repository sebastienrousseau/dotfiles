# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Version: 0.2.501
# Website: https://dotfiles.io
# License: Apache-2.0 OR MIT

# 🅳🅸🆂🅺 🆄🆂🅰🅶🅴 🅰🅻🅸🅰🆂🅴🆂

if command -v 'du' >/dev/null; then

  # Display the disk usage of the current directory.
  # In a pipe (du -s * | sort -n) or with its own options, du is du.
  dot_du() {
    local arg
    [ -t 1 ] || {
      command du "$@"
      return
    }
    for arg in "$@"; do
      case "$arg" in
        --* | -*[!sacxLHPd0-9]*)
          command du "$@"
          return
          ;;
      esac
    done
    command du -h "$@"
  }
  alias du='dot_du'

  # File size of files and directories in current directory.
  alias du1='du -hxd 1 | sort -h'

  # Top 10 largest files and directories in current directory.
  alias ducks="du -cks * .* | sort -rn | head -n 10"

  # File size of files and directories.
  alias duh='du -h'

  # File size human readable output sorted by size.
  alias dus='du -hs *'

  # File size of files and directories in current directory including
  # symlinks.
  alias dusym="du * -hsLc"

  # Total file size of current directory.
  alias dut='dus'

fi

# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Description:
#   extract is a function to extract most known archive formats with a single
#   command. It supports various archive types like .tar, .zip, .gz, .7z, and more.
#
# Usage:
#   extract [file]
#   extract --help
#
# Arguments:
#   file        The archive file to extract.
#   --help      Displays this help menu and exits.
#
# Examples:
#   extract file.tar.gz
#       # Extracts the contents of file.tar.gz.
#
#   extract archive.zip
#       # Extracts the contents of archive.zip.
#
#   extract --help
#       # Displays the help menu.
#
################################################################################

# Function to extract most known archive formats
# Skip if extract() is already defined (e.g., by archives.aliases.sh)
if ! declare -f extract >/dev/null 2>&1; then
  _extract_help() {
    cat <<'EOF'
extract: Archive Extractor

Usage:
  extract [file]
  extract --help

Arguments:
  file        The archive file to extract.
  --help      Displays this help menu and exits.

Examples:
  extract file.tar.gz
      # Extracts the contents of file.tar.gz.

  extract archive.zip
      # Extracts the contents of archive.zip.

  extract --help
      # Displays the help menu.
EOF
  }

  _extract_dispatch() {
    case "$1" in
      *.tar.bz2 | *.tbz2) tar xjf "$1" ;;
      *.tar.gz | *.tgz) tar xzf "$1" ;;
      *.bz2) bunzip2 "$1" ;;
      *.rar) unrar e "$1" ;;
      *.gz) gunzip "$1" ;;
      *.tar) tar xf "$1" ;;
      *.zip) unzip "$1" ;;
      *.Z) uncompress "$1" ;;
      *.7z) 7z x "$1" ;;
      *)
        echo "[ERROR] '$1' cannot be extracted via extract()." >&2
        return 1
        ;;
    esac
  }

  extract() {
    if [[ "${1:-}" == "--help" ]]; then
      _extract_help
      return 0
    fi
    if [[ "$#" != 1 ]]; then
      echo "[ERROR] Please provide one argument (the archive file to extract)." >&2
      return 1
    fi
    if [[ ! -f "$1" ]]; then
      echo "[ERROR] '$1' is not a valid file." >&2
      return 1
    fi
    echo "[INFO] Extracting '$1'..."
    _extract_dispatch "$1"
  }
fi # end guard

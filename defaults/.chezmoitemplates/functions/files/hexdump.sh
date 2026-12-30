# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Description:
#   hexdump is a utility function to display the contents of a file in a
#   hex dump format. By default, it shows the entire file unless a line limit
#   is specified.
#
# Usage:
#   hexdump [file] [lines]
#   hexdump --all
#   hexdump --help
#
# Arguments:
#   file        The file to display in hex dump format.
#   lines       The number of lines to display (optional, default: all lines).
#   --all       Displays the entire file in hex dump format.
#   --help      Displays this help menu and exits.
#
# Examples:
#   hexdump example.txt
#       # Displays the entire file 'example.txt' in hex dump format.
#
#   hexdump example.txt 20
#       # Displays the first 20 lines of the file 'example.txt' in hex dump format.
#
#   hexdump --help
#       # Displays the help menu.
#
################################################################################

_hexdump_help() {
  echo "hexdump: Hex Dump Viewer"
  echo
  echo "Usage:"
  echo "  hexdump [file] [lines]"
  echo "  hexdump --all"
  echo "  hexdump --help"
  echo
  echo "Arguments:"
  echo "  file        The file to display in hex dump format."
  echo "  lines       The number of lines to display (optional, default: all lines)."
  echo "  --all       Displays the entire file in hex dump format."
  echo "  --help      Displays this help menu and exits."
  echo
  echo "Examples:"
  echo "  hexdump example.txt"
  echo "      # Displays the entire file 'example.txt' in hex dump format."
  echo
  echo "  hexdump example.txt 20"
  echo "      # Displays the first 20 lines of the file 'example.txt' in hex dump format."
  echo
  echo "  hexdump --help"
  echo "      # Displays the help menu."
  echo
}

# _hexdump_piped N: 0 when N, the number of arguments, is 0 and text comes in.
_hexdump_piped() { (($1 == 0)) && [[ ! -t 0 ]]; }

hexdump() {
  if _hexdump_piped "$#"; then
    command hexdump
    return
  fi

  # Options: the real hexdump.
  case "${1:-}" in
    --help)
      _hexdump_help
      return 0
      ;;
    --all)
      echo "[ERROR] '--all' requires a file argument. Use 'hexdump file.txt' instead." >&2
      return 1
      ;;
    -?*)
      command hexdump "$@"
      return
      ;;
  esac

  # Check if no arguments are provided
  if [[ -z "$1" ]]; then
    echo "[ERROR] No file provided. Use 'hexdump --help' for usage information." >&2
    return 1
  fi

  # Check if the file exists
  if [[ ! -f "$1" ]]; then
    echo "[ERROR] '$1' is not a valid file." >&2
    return 1
  fi

  # Detect file type
  echo "[INFO] File type: $(file "$1")"

  # Display hex dump
  if [[ -z "$2" || "$2" == "--all" ]]; then
    # Show the entire file if no line limit or --all is specified
    echo "[INFO] Showing full file in hex dump format:"
    xxd -u -g 1 "$1"
  else
    # Limit output to the specified number of lines
    echo "[INFO] Showing first $2 lines in hex dump format:"
    xxd -u -g 1 "$1" | head -n "$2"
  fi
}

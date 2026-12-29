# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Description:
#   logout is a utility function to log out from macOS, Linux, or Windows via
#   the terminal. It provides options for confirmation and forceful logout if
#   necessary.
#
# Usage:
#   logout [--force] [--help]
#
# Arguments:
#   --force     Skips confirmation and forces logout.
#   --help      Displays this help menu and exits.
#
################################################################################

#
################################################################################

# Source shared logging utilities if not already defined
if ! declare -f log_error >/dev/null 2>&1; then
  _logout_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
  if [[ -f "${_logout_dir}/../utils/logging.sh" ]]; then
    # shellcheck source=../utils/logging.sh
    source "${_logout_dir}/../utils/logging.sh"
  else
    # Minimal fallback logging functions
    log_error() { echo "[ERROR] $*" >&2; }
    log_info() { echo "[INFO] $*"; }
    log_warning() { echo "[WARNING] $*" >&2; }
  fi
  unset _logout_dir
fi

_logout_help() {
  cat <<'EOH'
Cross-Platform Logout Utility (logout)

Description:
  logout is a utility function to log out from macOS, Linux, or Windows via the
  terminal. It provides options for confirmation and forceful logout if
  necessary.

Usage:
  logout [--force] [--help]

Arguments:
  --force     Skips confirmation and forces logout.
  --help      Displays this help menu and exits.

Examples:
  logout
      # Prompts for confirmation before logging out.

  logout --force
      # Logs out immediately without confirmation.

Notes:
  - Requires administrative privileges for some systems (Linux/Windows).
  - May prompt for a password depending on system settings.
EOH
}

_logout_os() {
  local os="$1"
  case "$os" in
    "darwin")
      log_info "Logging out from macOS..."
      osascript -e 'tell application "System Events" to log out' || {
        log_error "Failed to log out using AppleScript. Try logging out manually."
        return 1
      }
      ;;
    "linux")
      log_info "Logging out from Linux..."
      if command -v gnome-session-quit &>/dev/null; then
        gnome-session-quit --logout --no-prompt
      elif command -v loginctl &>/dev/null; then
        loginctl terminate-user "$USER"
      else
        log_error "Unable to determine logout method for your Linux system. Try logging out manually."
        return 1
      fi
      ;;
    "msys" | "cygwin" | "mingw"*)
      log_info "Logging out from Windows..."
      shutdown /l || {
        log_error "Failed to log out from Windows. Try logging out manually."
        return 1
      }
      ;;
    *)
      log_error "Unsupported operating system: $os"
      return 1
      ;;
  esac
}

# _logout_shell: 0 in a login shell (a console, ssh), where a plain logout
# leaves that shell and not the desktop.
_logout_shell() {
  if [[ -n "${ZSH_VERSION:-}" ]]; then [[ -o login ]]; else shopt -q login_shell; fi
}

logout() {
  if (($# == 0)) && _logout_shell; then
    builtin logout || return # to a shell with stopped jobs
  fi

  if [[ "${1:-}" == "--help" ]]; then
    _logout_help
    return 0
  fi

  if [[ "${1:-}" != "--force" ]]; then
    echo "Are you sure you want to log out? (y/n):"
    read -r response
    case "$response" in
      [Yy]*) ;;
      *)
        log_info "Logout canceled."
        return 0
        ;;
    esac
  fi

  local os
  os=$(uname | tr '[:upper:]' '[:lower:]')
  _logout_os "$os"
}

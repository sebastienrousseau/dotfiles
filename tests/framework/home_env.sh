#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# No test sees the home folder, or the desktop session, of whoever runs it.
# Setting HOME alone was not enough: the shells export XDG_STATE_HOME and
# its siblings, so code under test still found the real folders, and a Go
# test replaced a developer's saved chat with its own text.
#
# Sourced by test_runner.sh, which gives every test file a home of its own,
# and by assertions.sh for a test file that is run by hand.

# dot_test_home_keep_caches: name the read-mostly tool stores that live in
# the real home, so that a test which declares `# test-needs: go` does not
# download a toolchain into its throwaway one. Not mise's store: code under
# test would find the developer's own agents and tools in it.
dot_test_home_keep_caches() {
  export GOMODCACHE="${GOMODCACHE:-${GOPATH:-$HOME/go}/pkg/mod}"
  if [[ -z "${GOCACHE:-}" ]]; then
    case "$(uname -s)" in
      Darwin) GOCACHE="$HOME/Library/Caches/go-build" ;;
      *) GOCACHE="${XDG_CACHE_HOME:-$HOME/.cache}/go-build" ;;
    esac
  fi
  export GOCACHE
  export ELAN_HOME="${ELAN_HOME:-$HOME/.elan}"
  export RUSTUP_HOME="${RUSTUP_HOME:-$HOME/.rustup}" CARGO_HOME="${CARGO_HOME:-$HOME/.cargo}"
}

# dot_test_home_leave_session: forget the ways to reach the running desktop,
# its message bus, its terminal multiplexer and its key agents.
dot_test_home_leave_session() {
  unset XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS WAYLAND_DISPLAY DISPLAY \
    NIRI_SOCKET SWAYSOCK HYPRLAND_INSTANCE_SIGNATURE TMUX TMUX_PANE ZELLIJ \
    SSH_AUTH_SOCK GPG_AGENT_INFO KITTY_LISTEN_ON
}

# dot_test_home_use <folder>: make it the home folder, and every XDG folder a
# default one inside it.
dot_test_home_use() {
  mkdir -p "$1"
  unset XDG_STATE_HOME XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME ZDOTDIR
  export HOME="$1" DOT_TEST_HOME="$1"
}

# dot_test_home_rerun [args]: in a test file that nobody gave a home (it was
# started by hand), start the file again in one, and end with its status.
dot_test_home_rerun() {
  [[ -z "${DOT_TEST_HOME:-}" && -f "$0" && "${0##*/}" == test_*.sh ]] || return 0
  local home rc=0
  home="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-home.XXXXXX")" || exit 1
  dot_test_home_keep_caches
  dot_test_home_leave_session
  (dot_test_home_use "$home" && exec "$BASH" "$0" "$@") || rc=$?
  chmod -R u+w "${home:?}" 2>/dev/null || true
  rm -rf "${home:?}"
  exit "$rc"
}

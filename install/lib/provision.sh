#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# install/lib/provision.sh — run the install/provision scripts on change.
#
# Sourced by install.sh --provision. run_provision runs a script only when
# its content (a template's rendered output) differs from the content of
# its last successful run, as chezmoi's run_onchange_ does; --all runs them
# all. Each script's last exit status is written to the status file, and a
# failure fails the whole run once every script has had its turn.
#
# Scripts that do not need each other run at the same time
# (_provision_beside): one in the foreground, with the terminal, the others in
# the background. Each of those is reported, output and status, in its own
# place in the order, so nothing is hidden or interleaved.
#
# State, under ${XDG_STATE_HOME:-$HOME/.local/state}/dot/provision:
#   hashes  "<script> <sha256>" of each script's last successful run
#   status  "<script> <exit status|skipped>" from the latest run

_provision_state_dir() {
  printf '%s/dot/provision' "${XDG_STATE_HOME:-$HOME/.local/state}"
}

_provision_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum <"$1" | awk '{print $1}'
  else
    shasum -a 256 <"$1" | awk '{print $1}'
  fi
}

# _provision_runnable <script> <work>: the path to run: a template is
# rendered by chezmoi into <work>; any other script runs in place, so it
# can still find the repo from its own path.
_provision_runnable() {
  if [[ "$1" == *.tmpl ]]; then
    chezmoi execute-template <"$1" >"$2/run.sh" || return 1
    printf '%s' "$2/run.sh"
  else
    printf '%s' "$1"
  fi
}

# _provision_recorded <hashes> <name>: the hash of <name>'s last success.
_provision_recorded() {
  [[ -f "$1" ]] || return 0
  awk -v n="$2" '$1 == n { print $2 }' "$1"
}

# _provision_record <hashes> <name> <hash>: replace <name>'s entry.
_provision_record() {
  local tmp="$1.tmp.$$" tries=0
  # Scripts can finish at the same moment: one at a time, or an entry is lost.
  until mkdir "$1.lock" 2>/dev/null; do
    ((++tries < 100)) || break
    sleep 0.1
  done
  { [[ ! -f "$1" ]] || awk -v n="$2" '$1 != n' "$1"; } >"$tmp"
  printf '%s %s\n' "$2" "$3" >>"$tmp"
  mv "$tmp" "$1"
  rmdir "$1.lock" 2>/dev/null || true
}

# _provision_scripts <dir>: the numbered run_onchange_* in order, then the
# run_once_install_* shell scripts, one path per line. The shell scripts make
# zsh or fish the login shell, so they run once the package scripts have
# installed it: run first, they found no zsh on Linux and, being run-once,
# never set it.
_provision_scripts() {
  local f pattern
  for pattern in "run_onchange_*" "run_once_install_*"; do
    for f in "$1"/$pattern; do
      [[ -f "$f" ]] && printf '%s\n' "$f"
    done | LC_ALL=C sort
  done
}

# _provision_beside <name>: the numbers of the scripts to start in the
# background when <name> starts. None of them reads the terminal or uses sudo,
# and none needs what <name>, or another one beside it, installs. One that
# would disturb <name> waits until $DOTFILES_PROVISION_BESIDE is gone.
#   The packages (10) can take as long as all the rest, on a slow mirror
#   longer. mise and its go and uv (05) come before them, so the AI (15),
#   Python, Rust and Go tools (25, 26, 27) and the fonts (50) need nothing
#   from them, but on a minimal Linux: without libatomic, which mise's node
#   links, or unzip, the packages come first, alone.
_provision_beside() {
  local os
  os="$(uname -s)"
  case "$os:$1" in
    Darwin:run_onchange_10-darwin-*) echo "15 25 26 27 50" ;;
    Linux:run_onchange_10-linux-*) ! _provision_linux_ready || echo "15 25 26 27 50" ;;
    Linux:run_onchange_15-*) echo "25 26 27 50" ;;
  esac
}

# _provision_linux_ready: whether this Linux already has what the tools
# installed beside its packages need from them.
_provision_linux_ready() {
  local lib
  command -v curl >/dev/null 2>&1 && command -v unzip >/dev/null 2>&1 || return 1
  for lib in "${_PROVISION_ROOT:-}"/usr/lib*/{,*/}libatomic.so.1; do
    [[ ! -e "$lib" ]] || return 0
  done
  return 1
}

# _provision_start_beside <script> <state_dir> <all> <work>: start in the
# background each script to run beside <script>. A subshell runs the script as
# _provision_one would, with its own render directory, and leaves its result
# and output in <work>/<name>.result and .log. Its PID goes to
# _PROVISION_PIDS, for _provision_stop.
_provision_start_beside() {
  local number other name
  for number in $(_provision_beside "$(basename "$1")"); do
    for other in "$(dirname "$1")/run_onchange_$number-"*; do
      name="$(basename "$other")"
      [[ -f "$other" && ! -f "$4/$name.pid" ]] || continue
      mkdir "$4/$name.d"
      (
        export DOTFILES_PROVISION_BESIDE="$4/in-front"
        _provision_one "$other" "$2" "$3" "$4/$name.d" || true
        printf '%s\n' "$_PROVISION_RESULT" >"$4/$name.result"
      ) >"$4/$name.log" 2>&1 </dev/null 3<&- &
      printf '%s\n' "$!" >"$4/$name.pid"
      _PROVISION_PIDS="$_PROVISION_PIDS $!"
      echo "   ⇉ $name (in the background)"
    done
  done
}

# _provision_collect <name> <work>: wait for a script started in the
# background, print what it printed and set _PROVISION_RESULT; fails when the
# script did, or died without leaving a result.
_provision_collect() {
  wait "$(cat "$2/$1.pid")" || true
  cat "$2/$1.log"
  _PROVISION_RESULT="$(cat "$2/$1.result" 2>/dev/null || echo 1)"
  [[ "$_PROVISION_RESULT" == skipped || "$_PROVISION_RESULT" == 0 ]]
}

# _provision_tree <pid>: <pid> and every process below it.
_provision_tree() {
  local child
  echo "$1"
  for child in $(pgrep -P "$1" 2>/dev/null); do
    _provision_tree "$child"
  done
}

# _provision_stop: on Ctrl-C, stop the background scripts too: a shell's
# background jobs ignore the terminal's interrupt.
_provision_stop() {
  local pid
  for pid in $_PROVISION_PIDS; do
    # shellcheck disable=SC2046 # one PID per word
    kill $(_provision_tree "$pid") 2>/dev/null || true
  done
  exit 130
}

# _provision_one <script> <state_dir> <all> <work>: run one script unless
# it is unchanged (and <all> is 0). Sets _PROVISION_RESULT to "skipped"
# or its exit status (1 when a template cannot be rendered); fails when
# the script did.
_provision_one() {
  local script="$1" state="$2" all="$3" name run hash
  name="$(basename "$script")"
  _PROVISION_RESULT=1
  if ! run="$(_provision_runnable "$script" "$4")"; then
    echo "     ($name could not be rendered)" >&2
    return 1
  fi
  hash="$(_provision_sha256 "$run")"
  if [[ "$all" != 1 && "$hash" == "$(_provision_recorded "$state/hashes" "$name")" ]]; then
    _PROVISION_RESULT=skipped
    return 0
  fi
  local start_s="$SECONDS" elapsed
  echo "   → $name"
  _PROVISION_RESULT=0
  DOTFILES_SOURCE_DIR="$_PROVISION_SOURCE" bash "$run" || _PROVISION_RESULT=$?
  elapsed=$((SECONDS - start_s))
  echo "   ← $name (rc=$_PROVISION_RESULT, ${elapsed}s)"
  [[ $_PROVISION_RESULT -eq 0 ]] || return 1
  _provision_record "$state/hashes" "$name" "$hash"
}

# _provision_report <failed>: name each failed script (one per line).
_provision_report() {
  printf 'Provisioning failed for:\n%s' "$1" >&2
  return 1
}

# run_provision <source_dir> [--all]: run the source's provisioning
# scripts. Returns non-zero, after naming each one, if any script failed.
# Scripts keep the caller's stdin (the list is read from fd 3).
run_provision() {
  local prov_dir="$1/install/provision" all=0 state work script name
  local failed="" _PROVISION_SOURCE="$1" _PROVISION_PIDS="" run_it
  [[ "${2:-}" == "--all" ]] && all=1
  [[ -d "$prov_dir" ]] || return 0
  state="$(_provision_state_dir)"
  mkdir -p "$state"
  work="$(mktemp -d)"
  : >"$state/status"
  rmdir "$state/hashes.lock" 2>/dev/null || true # left by a killed run
  trap _provision_stop INT TERM
  while IFS= read -r script <&3; do
    name="$(basename "$script")"
    if [[ -f "$work/$name.pid" ]]; then
      run_it=(_provision_collect "$name" "$work")
    else
      : >"$work/in-front"
      _provision_start_beside "$script" "$state" "$all" "$work"
      run_it=(_provision_one "$script" "$state" "$all" "$work")
    fi
    "${run_it[@]}" || failed+="  $name (exit $_PROVISION_RESULT)"$'\n'
    rm -f "$work/in-front"
    printf '%s %s\n' "$name" "$_PROVISION_RESULT" >>"$state/status"
  done 3< <(_provision_scripts "$prov_dir")
  trap - INT TERM
  rm -rf "$work"
  [[ -z "$failed" ]] && return 0
  _provision_report "$failed"
}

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
# A setup is ready within a fixed time, however slow the network: the scripts
# run in a process of their own, whose output the installer shows. When
# DOTFILES_READY_SECONDS (default 150) have passed since the installer
# started, it stops waiting and goes on with what is there; the rest is
# installed in the background, and `dot doctor` says what is left and what
# failed. 0 waits for everything. The proof that the total is bounded for any
# download speed is proofs/Dotfiles/Setup.lean.
#
# Scripts that do not need each other run at the same time
# (_provision_beside): one in front, with the terminal, the others beside it.
# Each of those is reported, output and status, in its own place in the
# order, so nothing is hidden or interleaved.
#
# The state it keeps is described in lib/dot/provision-state.sh.

# shellcheck source=../../lib/dot/provision-state.sh disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/dot/provision-state.sh"
# shellcheck source=../../lib/dot/lock.sh disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/dot/lock.sh"

_provision_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum <"$1" | awk '{print $1}'
  else
    shasum -a 256 <"$1" | awk '{print $1}'
  fi
}

# _provision_prepare <dir> <state> <all> <work>: what this run has to do: the
# plan lists each script to run; one that is unchanged (and <all> is 0) is
# recorded as skipped. A template is rendered here, before anything runs, into
# <work>/<name>.run: chezmoi allows one run at a time, and the installer uses
# it again as soon as it stops waiting. Any other script runs in place, so it
# can still find the repo from its own path.
_provision_prepare() {
  local script name run hash
  while IFS= read -r script; do
    name="$(basename "$script")"
    run="$script"
    if [[ "$script" == *.tmpl ]]; then
      run="$4/$name.run"
      chezmoi execute-template <"$script" >"$run" || {
        rm -f "$run"
        echo "$name" >>"$2/plan"
        continue
      }
    fi
    hash="$(_provision_sha256 "$run")"
    if [[ "$3" != 1 && "$hash" == "$(_provision_recorded "$2/hashes" "$name")" ]]; then
      echo "$name skipped" >>"$2/status"
      continue
    fi
    printf '%s\n' "$hash" >"$4/$name.hash"
    echo "$name" >>"$2/plan"
  done < <(_provision_scripts "$1")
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

# _provision_start_beside <name> <dir> <state> <work>: start each planned
# script to run beside <name>. It leaves its result and output in
# <work>/<other>.result and .log, for _provision_collect.
_provision_start_beside() {
  local number other name
  for number in $(_provision_beside "$1"); do
    for other in "$2/run_onchange_$number-"*; do
      name="$(basename "$other")"
      grep -qx -- "$name" "$3/plan" && [[ ! -f "$4/$name.pid" ]] || continue
      (
        export DOTFILES_PROVISION_BESIDE="$4/in-front"
        _provision_one "$other" "$3" "$4" || true
        printf '%s\n' "$_PROVISION_RESULT" >"$4/$name.result"
      ) >"$4/$name.log" 2>&1 </dev/null 3<&- &
      printf '%s\n' "$!" >"$4/$name.pid"
      echo "   ⇉ $name (in the background)"
    done
  done
}

# _provision_collect <name> <state> <work>: wait for a script started beside
# another, print what it printed and set _PROVISION_RESULT; fails when the
# script did, or died without leaving a result.
_provision_collect() {
  wait "$(cat "$3/$1.pid")" || true
  cat "$3/$1.log"
  _PROVISION_RESULT="$(cat "$3/$1.result" 2>/dev/null)" || {
    _PROVISION_RESULT=1
    echo "$1 1" >>"$2/status"
  }
  [[ "$_PROVISION_RESULT" == 0 ]]
}

# _provision_one <script> <state> <work>: run one planned script and record
# its exit status, which it leaves in _PROVISION_RESULT (1 when a template
# could not be rendered); fails when the script did.
_provision_one() {
  local name run="$1" start_s="$SECONDS"
  name="$(basename "$1")"
  [[ "$1" != *.tmpl ]] || run="$3/$name.run"
  _PROVISION_RESULT=0
  if [[ -f "$run" ]]; then
    echo "   → $name"
    DOTFILES_SOURCE_DIR="$_PROVISION_SOURCE" bash "$run" || _PROVISION_RESULT=$?
    echo "   ← $name (rc=$_PROVISION_RESULT, $((SECONDS - start_s))s)"
  else
    echo "     ($name could not be rendered)" >&2
    _PROVISION_RESULT=1
  fi
  [[ $_PROVISION_RESULT -ne 0 ]] || _provision_record "$2/hashes" "$name" "$(cat "$3/$name.hash")"
  echo "$name $_PROVISION_RESULT" >>"$2/status"
  [[ $_PROVISION_RESULT -eq 0 ]]
}

# _provision_report <failed>: name each failed script (one per line).
_provision_report() {
  printf 'Provisioning failed for:\n%s' "$1" >&2
  return 1
}

# _provision_all <dir> <state> <work>: run every planned script; non-zero,
# after naming each one, if any failed. The scripts keep the caller's stdin
# (the plan is read from fd 3).
_provision_all() {
  local name failed="" run_it
  while IFS= read -r name <&3; do
    if [[ -f "$3/$name.pid" ]]; then
      run_it=(_provision_collect "$name" "$2" "$3")
    else
      : >"$3/in-front"
      _provision_start_beside "$name" "$1" "$2" "$3"
      run_it=(_provision_one "$1/$name" "$2" "$3")
    fi
    "${run_it[@]}" || failed+="  $name (exit $_PROVISION_RESULT)"$'\n'
    rm -f "$3/in-front"
  done 3<"$2/plan"
  rm -rf "${3:?}"
  [[ -z "$failed" ]] || _provision_report "$failed"
}

# _provision_start <source_dir> <all> <state>: start the run in a process of
# its own, _PROVISION_PID: it writes to the log, keeps the terminal as its
# stdin, and closing the terminal does not end it.
_provision_start() {
  local work dir="$1/install/provision" state="$3" rc
  work="$(mktemp -d)"
  rm -f "$state/result" "$state/plan"
  : >"$state/status"
  : >"$state/plan"
  : >"$state/log"
  rmdir "$state/hashes.lock" 2>/dev/null || true # left by a killed run
  _provision_prepare "$dir" "$state" "$2" "$work" 2>>"$state/log"
  _provision_ask_password "$state"
  exec 4<&0
  (
    trap '' HUP
    rc=0
    [[ "$_PROVISION_SUDO" == 0 ]] || _provision_keep_sudo "$work" >/dev/null 2>&1 &
    _provision_all "$dir" "$state" "$work" || rc=$?
    printf '%s\n' "$rc" >"$state/result.tmp"
    mv "$state/result.tmp" "$state/result"
    exit "$rc"
  ) >>"$state/log" 2>&1 <&4 4<&- &
  _PROVISION_PID=$!
  exec 4<&-
  printf '%s %s\n' "$_PROVISION_PID" "$(provision_born "$_PROVISION_PID")" >"$state/run"
}

# _provision_needs_password <state>: whether a planned script uses sudo and
# sudo would ask: the system's packages on Linux, Homebrew's own installer on
# a Mac without it.
_provision_needs_password() {
  [[ -t 0 && "$(id -u)" != 0 ]] || return 1
  case "$(uname -s)" in
    Linux) grep -q '^run_onchange_10-linux-' "$1/plan" || return 1 ;;
    Darwin) grep -q '^run_onchange_10-darwin-' "$1/plan" && ! command -v brew >/dev/null 2>&1 || return 1 ;;
    *) return 1 ;;
  esac
  command -v sudo >/dev/null 2>&1 && ! sudo -n true 2>/dev/null
}

# _provision_ask_password <state>: ask before the scripts start, not in the
# middle of what they print. The time it takes to answer is added to the
# deadline: a password is not typed faster on a fast network.
_provision_ask_password() {
  local asked="$SECONDS"
  _provision_needs_password "$1" || return 0
  echo "   The system's packages need your password (sudo)."
  ! sudo -v || _PROVISION_SUDO=1
  ((_PROVISION_DEADLINE == 0)) || _PROVISION_DEADLINE=$((_PROVISION_DEADLINE + SECONDS - asked))
}

# _provision_keep_sudo: sudo forgets the password after a few minutes, and a
# package that takes longer to arrive would then fail. Stops soon after
# <work>, the run's own directory, is gone.
_provision_keep_sudo() {
  while sleep 50 && [[ -d "$1" ]]; do sudo -n -v 2>/dev/null || return 0; done
}

# _provision_show <log>: print what was added to it since the last time.
_provision_show() {
  local size
  size=$(($(wc -c <"$1")))
  ((size > _PROVISION_SHOWN)) || return 0
  tail -c "+$((_PROVISION_SHOWN + 1))" "$1" | head -c "$((size - _PROVISION_SHOWN))" || true
  _PROVISION_SHOWN=$size
}

# _provision_follow <state>: show the run's output until it ends (0) or the
# deadline passes (1).
_provision_follow() {
  _PROVISION_SHOWN=0
  while provision_running "$1"; do
    _provision_show "$1/log"
    if _provision_late; then
      _provision_hand_over "$1"
      return 1
    fi
    sleep 0.3
  done
  _provision_show "$1/log"
}

# _provision_hand_over <state>: say what has failed so far and what is still
# being installed, and let that give way to whoever uses the machine from now
# on.
_provision_hand_over() {
  local pid left bad
  read -r pid _ <"$1/run"
  # shellcheck disable=SC2046 # one PID per word
  renice 10 -p $(_provision_tree "$pid") >/dev/null 2>&1 || true
  left="$(provision_left "$1")" # first: what fails in between is then in both, not in neither
  bad="$(provision_failed "$1")"
  [[ -z "$bad" ]] || printf '\n   Not installed: %s\n' "$bad"
  printf '\n   Not waiting for the rest. Still being installed, in the background:\n     %s\n' "$left"
  printf "   'dot doctor' says how far it is. What it prints: %s\n" "$1/log"
  printf "   Once it has ended, 'dot sync' sets up the files that need the new tools.\n"
}

# _provision_tree <pid>: <pid> and every process below it.
_provision_tree() {
  local child
  echo "$1"
  for child in $(pgrep -P "$1" 2>/dev/null); do
    _provision_tree "$child"
  done
}

# _provision_stop: on Ctrl-C, stop the run too: a shell's background jobs
# ignore the terminal's interrupt.
_provision_stop() {
  # shellcheck disable=SC2046 # one PID per word
  [[ -z "$_PROVISION_PID" ]] || kill $(_provision_tree "$_PROVISION_PID") 2>/dev/null || true
  exit 130
}

# _provision_late: whether the deadline has passed.
_provision_late() { ((_PROVISION_DEADLINE > 0 && SECONDS >= _PROVISION_DEADLINE)); }

# _provision_turn <state>: wait until no run is going, and take <state>/claim,
# which the caller removes once its own run is written down: between the look
# and that moment another setup would see none either, and run the same
# scripts. Fails when the deadline passes first. A state directory that cannot
# be written has no claims to wait for.
_provision_turn() {
  until [[ ! -w "$1" ]] || dot_lock_link "$1/claim"; do
    ! _provision_late || {
      echo "   Another setup is starting: not waiting for it. 'dot doctor' says how far it is."
      return 1
    }
    sleep 0.3
  done
  provision_running "$1" || return 0
  rm -f "${1:?}/claim"
  echo "   An earlier setup is still installing: following it."
  _provision_follow "$1" && _provision_turn "$1"
}

# run_provision <source_dir> [--all]: run the source's provisioning scripts,
# and wait for them until the deadline. When they have all ended by then, it
# returns non-zero if any failed, after naming each one. At the deadline it
# returns 0 whatever has failed so far, which it names: the installer still
# has to make a working shell of what is there, and `dot doctor` keeps saying
# what failed. An earlier run that is still going is followed first, since two
# would install the same things at once.
run_provision() {
  local state all=0 _PROVISION_SOURCE="$1" _PROVISION_PID="" _PROVISION_SHOWN=0 _PROVISION_SUDO=0
  local _PROVISION_DEADLINE="${DOTFILES_READY_SECONDS:-150}"
  [[ "${2:-}" == "--all" ]] && all=1
  [[ -d "$1/install/provision" ]] || return 0
  [[ "$_PROVISION_DEADLINE" =~ ^[0-9]+$ ]] || _PROVISION_DEADLINE=150
  state="$(provision_state_dir)"
  mkdir -p "$state"
  _provision_turn "$state" || return 0
  trap _provision_stop INT TERM
  _provision_start "$1" "$all" "$state"
  rm -f "${state:?}/claim"
  _provision_follow "$state" || {
    trap - INT TERM
    return 0
  }
  trap - INT TERM
  wait "$_PROVISION_PID" # not $state/result: a setup that waited for this one may have begun
}

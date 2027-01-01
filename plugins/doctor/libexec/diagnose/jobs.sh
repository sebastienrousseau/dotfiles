#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by plugins/doctor/libexec/diagnose.sh: what the dotfiles do while nobody
# looks. Uses doctor's _warn/_fail/_section and pretty_path.
#
# For each launchd agent or systemd user unit that the dotfiles installed: its
# program is there, it is loaded, and its last run went well; and the last
# `dot config update` did too. Each finding comes with the command that repairs
# it. Nothing is printed when all is well, and one launchctl or systemctl call
# answers for all jobs.

# Re-source guard: cheap short-circuit when sourced from multiple modules.
[[ "${_DOT_LIB_DOCTOR_JOBS_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_DOCTOR_JOBS_LOADED=1

# shellcheck source=../../../../lib/dot/provision-state.sh
source "${DOT_SDK:-${BASH_SOURCE[0]%/*}/../../../../lib/dot}/provision-state.sh"

# Every job the dotfiles can install (test_doctor_jobs_complete.sh
# holds this against the files and the labels in the code).
DOCTOR_LAUNCHD_JOBS="dot-theme-auto ollama corralctl dot-maintenance dot-ai-watch"
DOCTOR_SYSTEMD_JOBS="corralctl pueued ssh-agent dot-maintenance dot-ai-watch"

# _job_warn, _job_fail NAME MESSAGE: doctor's own, under a heading that is
# printed with the first of them.
_job_heading() {
  [[ -n "${_JOBS_HEADING:-}" ]] || _section "Background Jobs"
  _JOBS_HEADING=1
}
_job_warn() { _job_heading && _warn "$@"; }
_job_fail() { _job_heading && _fail "$@"; }

# _job_repair NAME DEFAULT: the command that installs the job NAME again.
_job_repair() {
  local when
  case "$1" in
    dot-maintenance)
      when="$(cat "${XDG_STATE_HOME:-$HOME/.local/state}/dot/system/schedule" 2>/dev/null)" || when=""
      [[ "$when" == daily ]] || when=weekly
      printf 'dot system schedule set %s' "$when"
      ;;
    dot-ai-watch) printf 'dot ai status --watch service on' ;;
    *) printf '%s' "$2" ;;
  esac
}

# _job_program NAME PROGRAM: fails, having said so, when the job's program is gone,
# or not there yet: Ollama is the last tool that a setup installs.
_job_program() {
  [[ -n "$2" && ! -x "$2" ]] || return 0
  if provision_running "$(provision_state_dir)"; then
    _job_warn "$1" "waits for its program, which is being installed in the background ($(pretty_path "$2"))"
    return 1
  fi
  if [[ "$2" == */mise/shims/ollama ]]; then # a minimal setup never installs it
    _job_warn "$1" "has no program to run: Ollama is not installed. Install it: dot ai install ollama"
    return 1
  fi
  _job_fail "$1" "does nothing: its program is gone ($(pretty_path "$2")). Repair: $(_job_repair "$1" "dot config apply")"
  return 1
}

# _doctor_job_launchd NAME PLIST LIST: one agent; LIST is `launchctl list`.
_doctor_job_launchd() {
  local label="com.sebastienrousseau.$1" program log pid="" code="" domain
  domain="gui/$(id -u)"
  program="$(awk -F'[<>]' '/<key>ProgramArguments</ { on = 1 } on && $2 == "string" { print $3; exit }' "$2")"
  _job_program "$1" "$program" || return 0
  read -r pid code <<<"$(awk -v label="$label" '$3 == label { print $1, $2 }' <<<"$3")" || true
  if [[ -z "$pid" ]]; then
    _job_warn "$1" "not running. Start it: $(_job_repair "$1" "launchctl bootstrap $domain $(pretty_path "$2")")"
  elif [[ "$pid" == - && "$code" != 0 && "$code" != -15 ]]; then # -15: it was asked to stop
    log="$(awk -F'[<>]' '/<key>StandardErrorPath</ { on = 1 } on && $2 == "string" { print $3; exit }' "$2")"
    [[ "$1" != dot-maintenance ]] || log="${XDG_STATE_HOME:-$HOME/.local/state}/dot/system/last-run.log"
    _job_warn "$1" "its last run failed (exit $code)${log:+; the log: $(pretty_path "$log")}. Run it again: launchctl kickstart $domain/$label"
  fi
}

_doctor_jobs_launchd() {
  local name plist list=""
  for name in $DOCTOR_LAUNCHD_JOBS; do
    plist="${DOT_LAUNCH_AGENTS:-$HOME/Library/LaunchAgents}/com.sebastienrousseau.$name.plist"
    [[ -f "$plist" ]] || continue
    # Without an answer (no launchctl) nothing can be said of any job.
    [[ -n "$list" ]] || list="$("${DOT_LAUNCHCTL:-launchctl}" list 2>/dev/null)" || return 0
    _doctor_job_launchd "$name" "$plist" "$list"
  done
}

# _doctor_job_systemd_rows UNIT...: "name kind enabled active result code" for
# each unit, from one systemctl call. "-" for a value that is not there.
_doctor_job_systemd_rows() {
  "${DOT_SYSTEMCTL:-systemctl}" --user show -p Id -p UnitFileState -p ActiveState \
    -p Result -p ExecMainStatus "$@" 2>/dev/null | awk -F= '
    function row(  name, kind) {
      if (!("Id" in v)) return
      name = kind = v["Id"]; sub(/\.[a-z]*$/, "", name); sub(/.*\./, "", kind)
      print name, kind, val("UnitFileState"), val("ActiveState"), val("Result"), val("ExecMainStatus")
    }
    function val(k) { return v[k] == "" ? "-" : v[k] }
    /^$/ { row(); split("", v); next }
    { v[$1] = $2 }
    END { row() }'
}

# _doctor_job_systemd DIR NAME KIND ENABLED ACTIVE RESULT CODE [TIMER-ENABLED]:
# one unit. A unit that nothing starts by itself is nobody's job.
_doctor_job_systemd() {
  local unit="$2.$3" program
  [[ "$4" == enabled* || "${8:-}" == enabled* ]] || return 0
  if [[ "$3" == timer ]]; then
    [[ "$5" != inactive ]] ||
      _job_warn "$2" "not scheduled any more. Start it: $(_job_repair "$2" "systemctl --user start $unit")"
    return 0
  fi
  program="$(sed -n 's/^ExecStart=[-@:+!]*\([^ ]*\).*/\1/p' "$1/$unit" | head -n 1)"
  _job_program "$2" "${program/#%h/$HOME}" || return 0
  [[ "$6" == success || "$6" == - ]] ||
    _job_warn "$2" "its last run failed ($6, exit $7); the log: journalctl --user -u $unit. Run it again: systemctl --user restart $unit"
}

_doctor_jobs_systemd() {
  local dir="${DOT_SYSTEMD_USER:-${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user}" name kind rows row
  local -a units=()
  for name in $DOCTOR_SYSTEMD_JOBS; do
    for kind in service timer; do
      [[ ! -f "$dir/$name.$kind" ]] || units+=("$name.$kind")
    done
  done
  ((${#units[@]} > 0)) || return 0
  # No systemd for this user (a container, another init): nothing to say.
  rows="$(_doctor_job_systemd_rows "${units[@]}")" && [[ -n "$rows" ]] || return 0
  while read -r name row; do
    kind="$(awk -v name="$name" '$1 == name && $2 == "timer" { print $3 }' <<<"$rows")"
    # shellcheck disable=SC2086 # the row's own words
    _doctor_job_systemd "$dir" "$name" $row "$kind"
  done <<<"$rows"
}

# _doctor_job_update: how the last `dot config update` ended. Its log is there
# when it ran in the background, where nobody saw it fail.
_doctor_job_update() {
  local state="${XDG_STATE_HOME:-$HOME/.local/state}/dot/config/update" code log=""
  code="$(cat "$state/last.status" 2>/dev/null)" || return 0
  [[ "$code" =~ ^[0-9]+$ && "$code" != 0 ]] || return 0
  [[ ! -s "$state/last.log" ]] || log="; the log: $(pretty_path "$state/last.log")"
  _job_warn "dotfiles update" "the last one failed (exit $code)$log. Try again: dot config update"
}

# --- Background Jobs ---
_doctor_jobs() {
  _doctor_job_update
  case "${DOT_SYSTEM_OS:-$(uname -s)}" in
    Darwin) _doctor_jobs_launchd ;;
    Linux) _doctor_jobs_systemd ;;
  esac
}

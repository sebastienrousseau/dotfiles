#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2030,SC2031,SC2034,SC2329
# proofs/Dotfiles/Machine.lean says what `dot system update`, `clean`,
# `schedule` and `icloud apply` change and what they leave. Here the real
# functions do it in throwaway folders, with a git, a mise, a scheduler and
# caching tools of this test's own.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/proof-machine.XXXXXX")" && pwd -P)"
trap 'chmod -R u+rwx "${WORK:?}"; rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_STATE_HOME="$WORK/state" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_CACHE_HOME="$WORK/cache" NO_COLOR=1 DOTFILES_NONINTERACTIVE=1 TMPDIR="$WORK" WORK
export DOT_BUILD_ROOT="$WORK/R" DOT_LAUNCHD_INTERVAL=0 DOT_LAUNCHD_TRIES=1
export DOT_SYSTEMCTL="$WORK/systemctl" DOT_LAUNCHCTL="$WORK/launchctl" DOT_SYSTEM_DOT="$WORK/dot"
export DOT_LAUNCH_AGENTS="$WORK/agents" DOT_SYSTEMD_USER="$WORK/units"
mkdir -p "$HOME/.local/bin" "$WORK/bin"

stub() {
  { printf '#!/bin/sh\n' && cat; } >"$1"
  chmod +x "${1:?}"
}

# system.sh answers what it is called with; all of it but that last part.
SYSTEM="$REPO_ROOT/plugins/system/libexec"
eval "$(sed -e '/^case "\${1:-status}" in$/,$d' -e "s|^SCRIPT_DIR=.*|SCRIPT_DIR='$SYSTEM'|" "$SYSTEM/system.sh")"
set +e

# --- update ------------------------------------------------------------------
declare -F cmd_upgrade >/dev/null
assert_equals 0 "$?" "system.sh was read"

# phase NAME ENDS: what a phase of the update does here.
phase() {
  printf '%s ' "$1" >>"$WORK/tried"
  case "$2" in done) return 0 ;; later) return 75 ;; esac
  return 1
}
update_row() {
  local rc=0 out label failed=""
  : >"$WORK/tried"
  out="$(
    require_source_dir() { echo "$WORK/nowhere"; }
    dot_upgrade_prepare() { DOT_UPGRADE_SYSTEM="" DOT_UPGRADE_GLOBALS=0 DOT_UPGRADE_HOOKS=0; }
    dot_upgrade_system_pm() { return 1; }
    has_command() { [[ "$1" == mise ]]; }
    _upgrade_dotfiles() { phase dotfiles "$1"; }
    eval "_upgrade_dotfiles() { phase dotfiles $1; }
      _dot_upgrade_mise() { phase mise $2; }
      _dot_upgrade_pins() { phase pins $3; }
      _dot_upgrade_prune() { phase prune $4; }"
    DOTFILES_FONTS="" cmd_upgrade 2>&1
  )" || rc=$?
  for label in Dotfiles=dotfiles "Mise tools=mise" "AI tool pins=pins" "Old tool versions=prune"; do
    ! grep -q "${label%=*}.*log tail" <<<"$out" || failed="$failed ${label#*=}"
  done
  label="$(cat "$WORK/tried")"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "${label% }" "${failed# }" "$rc"
}
test_start "every_phase_of_an_update_runs"
proof_replay machine-update update_row

pull_row() {
  local rc=0 came=failed
  git() {
    case "$*" in
      *status*) [[ "$CHANGED" != "?" ]] && { [[ "$CHANGED" == no ]] || echo " M file"; } ;;
      *rev-list*) echo "$AHEAD" ;;
      *) echo main ;;
    esac
  }
  CHANGED="$1" AHEAD="$2"
  _upgrade_checkout_is_clean "$WORK" 2>/dev/null || rc=$?
  unset -f git
  case "$rc" in 0) came=done ;; 75) came=later ;; esac
  printf '%s\t%s\t%s\n' "$1" "$2" "$came"
}
test_start "a_checkout_with_your_work_is_not_moved"
proof_replay machine-pull pull_row

stub "$WORK/bin/mise" <<'EOF'
case "$*" in
  "ls --missing") case "$(cat "$WORK/missing")" in "?") exit 1 ;; yes) echo "node 1" ;; esac ;;
  "ls --prunable") [ ! -e "$WORK/silent" ] && cat "$WORK/old" ;;
  prune) wc -l <"$WORK/old" | tr -d ' ' >"$WORK/gone" ;;
esac
EOF
prune_row() {
  local rc=0 came=failed i
  printf '%s' "$1" >"$WORK/missing"
  : >"$WORK/old"
  for ((i = 0; i < $3; i++)); do printf '%s 0.%s\n' "$DOT_MISE_SOURCE_TOOL" "$i" >>"$WORK/old"; done
  echo 0 >"$WORK/gone"
  rm -f "${WORK:?}/silent"
  [[ "$2" != "?" ]] || : >"$WORK/silent"
  if [[ "$2" != no ]]; then
    echo "exec $WORK/installs/github-sebastienrousseau-dotfiles/0.0/bin/dot" >"$HOME/.local/bin/dot"
  else
    rm -f "${HOME:?}/.local/bin/dot"
  fi
  PATH="$WORK/bin:$PATH" _dot_upgrade_prune >/dev/null || rc=$?
  case "$rc" in 0) came=done ;; 75) came=later ;; esac
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$came" "$(cat "$WORK/gone")"
}
test_start "an_old_version_that_may_be_the_only_one_stays"
proof_replay machine-prune prune_row

# --- clean -------------------------------------------------------------------
# Each tool notes the folder it is pointed at, and fails when it is to.
for tool in uv:UV_CACHE_DIR pip3:PIP_CACHE_DIR go:GOCACHE; do
  stub "$WORK/bin/${tool%:*}" <<EOF
printf '%s ' "\$${tool#*:}" >>"\$WORK/pruned"
[ ! -e "\$WORK/fails-${tool%:*}" ]
EOF
done
clean_row() {
  local rc=0 i=0 name state args=() pruned
  rm -rf "${WORK:?}/R" "$WORK"/fails-*
  : >"$WORK/pruned"
  MISSING=""
  for name in uv pip go; do
    state="${4:$i:1}" i=$((i + 1))
    [[ "$state" == a ]] || mkdir -p "$WORK/R/$name-cache"
    [[ "$state" != t ]] || MISSING="$MISSING $name"
    [[ "$state" != f ]] || : >"$WORK/fails-${name/pip/pip3}"
  done
  [[ "$1" == no ]] || args=(--yes)
  (
    has_command() { [[ " $MISSING " != *" ${1/pip3/pip} "* && "$1" != python3 ]]; }
    # A terminal is not to be had in a test: its answer is given here, behind
    # --yes, which decides first.
    TERMINAL="$2" ANSWER="$3"
    if [[ "$1" == no && "$TERMINAL" == yes ]]; then
      ui_confirm() { [[ "$ANSWER" == yes ]]; }
    fi
    PATH="$WORK/bin:$PATH" dot_system_clean_caches ${args[@]+"${args[@]}"} >/dev/null 2>&1 </dev/null
  ) || rc=$?
  pruned="$(sed "s|$WORK/||g; s| \$||" "$WORK/pruned")"
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$pruned" "$rc"
}
test_start "only_dots_own_caches_are_pruned_and_only_when_asked"
proof_replay machine-clean clean_row

# --- schedule ----------------------------------------------------------------
stub "$DOT_SYSTEMCTL" <<'EOF'
shift
case "$1" in
  enable) [ ! -e "$WORK/refuses" ] && : >"$WORK/loaded" ;;
  disable) [ -e "$WORK/refuses" ] || rm -f "$WORK/loaded" ;;
  is-enabled) [ -e "$WORK/loaded" ] ;;
  daemon-reload) [ ! -e "$WORK/refuses" ] ;;
esac
EOF
stub "$DOT_LAUNCHCTL" <<'EOF'
case "$1" in
  bootstrap) [ ! -e "$WORK/refuses" ] && : >"$WORK/loaded" ;;
  bootout) [ -e "$WORK/refuses" ] || rm -f "$WORK/loaded" ;;
  # One that does not let go of a job has it, or says so.
  print) [ -e "$WORK/loaded" ] || [ -e "$WORK/refuses" ] ;;
esac
EOF
# job: the schedule that the job's file says.
job() {
  local file="$DOT_SYSTEMD_USER/dot-maintenance.timer"
  if [[ "$DOT_SYSTEM_OS" == Darwin ]]; then
    file="$DOT_LAUNCH_AGENTS/com.sebastienrousseau.dot-maintenance.plist"
    [[ -e "$file" ]] || { echo off && return; }
    if grep -q Weekday "$file"; then echo weekly; else echo daily; fi
  else
    [[ -e "$file" ]] || { echo off && return; }
    sed -n 's/^OnCalendar=//p' "$file"
  fi
}
schedule_row() {
  local rc=0 loaded=-
  rm -rf "${WORK:?}/state" "$WORK/agents" "$WORK/units" "$WORK/loaded" "$WORK/refuses"
  dot_system_schedule_set "$1" >/dev/null 2>&1
  [[ "$3" == yes ]] || : >"$WORK/refuses"
  dot_system_schedule_set "$2" >/dev/null 2>&1 || rc=$?
  if ((rc == 0)); then
    loaded=no
    ! _dot_system_loaded "$(_dot_system_backend)" || loaded=yes
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$(job)" "$(dot_system_schedule)" "$loaded" "$rc"
}
for DOT_SYSTEM_OS in Linux Darwin; do
  export DOT_SYSTEM_OS
  test_start "what_is_recorded_is_what_is_there_on_$DOT_SYSTEM_OS"
  proof_replay machine-schedule schedule_row
  dot_system_schedule_set daily >/dev/null 2>&1
  dot_system_schedule_set hourly >/dev/null 2>&1
  assert_equals "64 daily daily" "$? $(job) $(dot_system_schedule)" "a word that is no schedule changes nothing"
done

job_row() {
  local rc=0 out failed="" tried=""
  stub "$DOT_SYSTEM_DOT" <<<"[ $1 = done ]"
  mkdir -p "$WORK/source/plugins/system/libexec"
  echo "[ $2 = done ]" >"$WORK/source/plugins/system/libexec/log-rotate.sh"
  out="$(resolve_source_dir() { echo "$WORK/source"; } && dot_system_schedule_run)" || rc=$?
  ! grep -q "shell caches" <<<"$out" || tried="caches"
  ! grep -q "log rotation" <<<"$out" || tried="$tried logs"
  ! grep -q "^fail  shell caches" <<<"$out" || failed="caches"
  ! grep -q "^fail  log rotation" <<<"$out" || failed="$failed logs"
  [[ "$(cat "$XDG_STATE_HOME/dot/system/last-run")" == *" $rc" ]] || rc="$rc, and another is recorded"
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "${tried# }" "${failed# }" "$rc"
}
test_start "every_step_of_the_scheduled_job_runs"
proof_replay machine-job job_row

# --- icloud ------------------------------------------------------------------
# The hook as macOS gets it, with an ln that fails when it is to.
mkdir -p "$WORK/src"
cp "$REPO_ROOT/defaults/run_before_macos-icloud-symlinks.sh.tmpl" "$WORK/src/"
stub "$WORK/bin/chezmoi" <<'EOF'
case "$1" in
  source-path) echo "$WORK/src" ;;
  execute-template) sed -e '/^{{- if eq \.chezmoi\.os "darwin" -}}$/d' -e '/^{{- end -}}$/d' ;;
  *) exit 64 ;;
esac
EOF
stub "$WORK/bin/ln" <<EOF
[ ! -e "\$WORK/no-links" ] && exec /bin/ln "\$@"
EOF
DRIVE="Library/Mobile Documents/com~apple~CloudDocs"
# in_home: what is at ~/Music.
in_home() {
  local at="$HOME/Music"
  if [[ -L "$at" ]]; then
    if [[ "$(readlink "$at")" == "$HOME/$DRIVE/Music" ]]; then echo linked; else echo elsewhere; fi
  elif [[ -f "$at" ]]; then
    echo file
  elif [[ ! -d "$at" ]]; then
    echo missing
  elif [[ "$(command ls -ld "$at")" == d---------* ]]; then
    chmod u+rwx "${at:?}"
    if [[ -e "$at/song" ]]; then echo closed; else echo "closed and empty"; fi
  elif [[ -e "$at/song" ]]; then
    echo full
  else
    echo empty
  fi
}
link_row() {
  local rc=0 out at drive said
  export HOME="$WORK/mac"
  [[ ! -d "$HOME/Music" || -L "$HOME/Music" ]] || chmod u+rwx "${HOME:?}/Music"
  rm -rf "${HOME:?}" "$WORK/no-links"
  at="$HOME/Music" drive="$HOME/$DRIVE/Music"
  mkdir -p "$HOME/$DRIVE" "$HOME/other"
  case "$1" in link) /bin/ln -s "$HOME/other" "$drive" ;; file) : >"$drive" ;; folder) mkdir "$drive" ;; esac
  case "$2" in
    empty) mkdir "$at" ;;
    full | closed) mkdir "$at" && : >"$at/song" ;;
    file) : >"$at" ;;
    linked) /bin/ln -s "$drive" "$at" ;;
    elsewhere) /bin/ln -s "$HOME/other" "$at" ;;
  esac
  [[ "$2" != closed ]] || chmod 0 "${at:?}"
  [[ "$3" == yes ]] || : >"$WORK/no-links"
  out="$(PATH="$WORK/bin:$PATH" bash "$SYSTEM/system/icloud.sh" apply 2>/dev/null)" || rc=$?
  said="$(sed -n "s/^\[icloud-symlinks\] \([A-Z]*\) *'Music'.*/\1/p" <<<"$out")"
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$(in_home)" "$said" "$rc"
}
test_start "nothing_of_yours_is_replaced_by_a_link"
proof_replay machine-link link_row

print_summary

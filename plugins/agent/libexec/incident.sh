#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by plugins/agent/dot-agent; inherits set -euo pipefail.
# Incident mode (plan P2.17): dot agent suspend pauses running agents and
# what they started (SIGSTOP), and dot agent resume lets go on exactly the
# processes it paused.
#
# A process is an agent when it is this user's and runs under a roster
# agent's name, or is an interpreter running a script of that name. No
# signal goes to a PID until its start time and name are again those of the
# process that was listed: a PID is reused.
#
# Each incident is a private folder, $XDG_STATE_HOME/dot/agent/incidents/<id>:
# incident.json (agent/incident.v1, schemas/cli/) and the AI policy in force.
# It holds metadata only: no arguments (a prompt is one), no environment.
# It is written before the signals, so an interrupted suspend can be resumed.

INC_TARGETS=() # the agents to pause: "pid<TAB>name<TAB>started"
INC_AGENTS=""  # rows of incident.json, one a line
INC_PROCS=""
INC_KNOWN=" " # the PIDs in INC_PROCS

_inc_root() { printf '%s/dot/agent/incidents\n' "${XDG_STATE_HOME:-$HOME/.local/state}"; }

# _inc_names: the process names of the roster's agents. Ollama is on the
# roster too, but it answers agents and takes no action itself.
_inc_names() {
  local row role bin
  for row in "${AI_ROSTER_STATUS[@]}"; do
    IFS='|' read -r _ role _ bin _ <<<"$row"
    [[ "$role" == local ]] || printf '%s\n' "$bin"
  done
}

# _inc_ps: "pid ppid state started name" of each of this user's processes,
# tab-separated, started in UTC. ps gives the name last because macOS's is a
# path, which can hold spaces.
_inc_ps() {
  LC_ALL=C TZ=UTC ps -A -o pid= -o ppid= -o uid= -o stat= -o lstart= -o comm= | awk -v uid="$(id -u)" '
    BEGIN { split("Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec", m, " "); for (i in m) month[m[i]] = i }
    $3 == uid {
      name = $0
      for (i = 0; i < 9; i++) sub(/^[ \t]*[^ \t]+/, "", name)
      sub(/^[ \t]+/, "", name); sub(/[ \t]+$/, "", name); sub(/^.*\//, "", name)
      gsub(/[[:cntrl:]]/, "?", name)
      printf "%s\t%s\t%s\t%04d-%02d-%02dT%sZ\t%s\n", $1, $2, $4, $9, month[$6], $7, $8, name
    }'
}

# _inc_scripts: "pid<TAB>name" of each interpreter in the _inc_ps lines on
# stdin that runs a script by its path, the name being the script's: npm's
# and Python's agents run so. The rest of the arguments is dropped here.
_inc_scripts() {
  local pids
  pids="$(awk -F'\t' '$5 ~ /^(node|node-MainThread|MainThread|bun|deno|[Pp]ython[0-9.]*)$/ { printf "%s%s", s, $1; s = "," }')"
  [[ -n "$pids" ]] || return 0
  { ps -p "$pids" -o pid= -o args= 2>/dev/null || true; } | awk '{
    for (i = 3; i <= NF && $i ~ /^-/; i++);
    if ($i ~ /\//) { sub(/^.*\//, "", $i); sub(/\.(js|mjs|cjs|py)$/, "", $i); print $1 "\t" $i }
  }'
}

# _inc_list: the _inc_ps lines, with a sixth field: the agent a process is,
# or -.
_inc_list() {
  local all
  all="$(_inc_ps)"
  { _inc_names && echo -- && _inc_scripts <<<"$all" && echo -- && printf '%s\n' "$all"; } | awk -F'\t' '
    $0 == "--" { part++; next }
    !part { agent[$1] = 1; next }
    part == 1 { script[$1] = $2; next }
    NF == 5 { name = ($1 in script) ? script[$1] : $5; print $0 "\t" ((name in agent) ? name : "-") }'
}

# _inc_roots LIST [SELF]: "pid<TAB>agent<TAB>started" of each agent that may
# be paused. One that runs this very command (SELF) cannot be, and one
# started by another agent is paused with it.
_inc_roots() {
  awk -F'\t' -v self="${2:-$$}" '
    { parent[$1] = $2; agent[$1] = $6; line[$1] = $1 "\t" $6 "\t" $4; order[NR] = $1 }
    END {
      for (p = self; (p in parent) && !(p in above); p = parent[p]) above[p] = 1
      for (i = 1; i <= NR; i++) {
        pid = order[i]
        if (agent[pid] == "-" || (pid in above)) continue
        nested = 0
        split("", seen)
        for (p = parent[pid]; (p in parent) && !(p in seen); p = parent[p]) {
          seen[p] = 1
          if (agent[p] != "-" && !(p in above)) nested = 1
        }
        if (!nested) print line[pid]
      }
    }' <<<"$1"
}

# _inc_tree LIST PID: "pid<TAB>name<TAB>state" of PID and all below it,
# parents first, without the ones that have ended. Each is looked at once:
# numbers used again while ps ran can make a parent look like its own child.
_inc_tree() {
  awk -F'\t' -v root="$2" '
    { line[$1] = $1 "\t" $5 "\t" $3; state[$1] = $3; if ($1 != $2) kids[$2] = kids[$2] " " $1 }
    END {
      queue[1] = root; n = 1
      for (i = 1; i <= n; i++) {
        if (queue[i] in seen) continue
        seen[queue[i]] = 1
        if ((queue[i] in line) && state[queue[i]] !~ /^Z/) print line[queue[i]]
        k = split(kids[queue[i]], next_, " ")
        for (j = 1; j <= k; j++) queue[++n] = next_[j]
      }
    }' <<<"$1"
}

# _inc_born PID: when PID started, in the system's own words; nothing when it
# is gone. On Linux the boot and the clock ticks since: what ps prints there
# is computed, and can change by a second.
_inc_born() {
  local boot ticks
  if [[ -r /proc/sys/kernel/random/boot_id ]]; then
    read -r boot </proc/sys/kernel/random/boot_id
    ticks="$(sed 's/.*) //' "/proc/$1/stat" 2>/dev/null | awk '{ print $20 }')" || true
    [[ -z "$ticks" ]] || printf '%s/%s\n' "$boot" "$ticks"
  else
    LC_ALL=C TZ=UTC ps -o lstart= -p "$1" 2>/dev/null | awk '{ $1 = $1; print }' || true
  fi
}

# _inc_signal SIGNAL PID BORN: send it, if PID is still that process.
_inc_signal() {
  [[ "$2" =~ ^[1-9][0-9]*$ && "$2" -gt 1 && -n "$3" && "$(_inc_born "$2")" == "$3" ]] || return 1
  kill -s "$1" "$2" 2>/dev/null
}

# _inc_cwd PID: the directory it works in, if the system says.
_inc_cwd() {
  if [[ -L "/proc/$1/cwd" ]]; then
    readlink "/proc/$1/cwd" 2>/dev/null
  elif command -v lsof >/dev/null 2>&1; then
    lsof -a -d cwd -p "$1" -Fn 2>/dev/null | sed -n 's/^n//p' | head -n 1
  fi | tr '[:cntrl:]' '?' | sed 's/?$//' || true
}

# _inc_boxed LIST PID: whether PID runs in dot's sandbox: true or false on
# Linux, where bubblewrap is its parent; null on macOS, where it leaves no
# trace.
_inc_boxed() {
  [[ "$(uname -s)" == Linux ]] || {
    echo null
    return
  }
  awk -F'\t' -v pid="$2" '{ name[$1] = $5; parent[$1] = $2 }
    END { print (name[parent[pid]] == "bwrap") ? "true" : "false" }' <<<"$1"
}

# _inc_match ROOTS ID: add the agents that ID, a PID or an agent's name, names
# to INC_TARGETS, each once; 1 when it names none.
_inc_match() {
  local row bin rc=1
  bin="$(ai_roster_bin "$2" || true)"
  while IFS= read -r row; do
    [[ "${row%%$'\t'*}" == "$2" || (-n "$bin" && "$row" == *$'\t'"$bin"$'\t'*) ]] || continue
    rc=0
    [[ $'\n'"$(printf '%s\n' ${INC_TARGETS[@]+"${INC_TARGETS[@]}"})"$'\n' == *$'\n'"$row"$'\n'* ]] || INC_TARGETS+=("$row")
  done <<<"$1"
  return "$rc"
}

# _inc_pick LIST [ID...]: set INC_TARGETS to the agents the IDs name, or to
# all; 1, having said so, when an ID names none.
_inc_pick() {
  local roots id row rc=0
  roots="$(_inc_roots "$1")"
  shift
  INC_TARGETS=()
  if [[ $# -eq 0 ]]; then
    while IFS= read -r row; do [[ -z "$row" ]] || INC_TARGETS+=("$row"); done <<<"$roots"
  fi
  for id in "$@"; do
    _inc_match "$roots" "$id" || {
      ui_err "$id" "no such agent to pause (dot agent suspend --all --dry-run lists them)" >&2
      rc=1
    }
  done
  return "$rc"
}

# incident.json from the rows; the policy is a copy beside it.
read -r -d '' INC_JSON <<'EOF' || true
def rows: split("\n") | map(select(. != "") | split("\t"));
($procs | rows) as $all
| {schema: "agent/incident.v1", time: $time, dot: $dot, mode: $mode, sandbox_default: $sandbox,
   policy_sha256: (if $policy == "" then null else $policy end),
   agents: [$agents | rows[] | .[0] as $pid
     | {agent: .[1], pid: ($pid | tonumber), started: .[2],
        cwd: (if .[4] == "" then null else .[4] end), sandboxed: (.[3] | fromjson), resumed: null,
        processes: [$all[] | select(.[0] == $pid)
          | {pid: (.[1] | tonumber), name: .[2], born: .[3], paused: (.[4] | fromjson)}]}]}
EOF

_inc_sha() { { shasum -a 256 "$1" 2>/dev/null || sha256sum "$1"; } | awk '{ print $1 }'; }

# _inc_save FILE: replace FILE by stdin, whole or not at all.
_inc_save() {
  cat >"$1.new" && [[ -s "$1.new" ]] && mv -f "$1.new" "$1"
}

# _inc_record DIR: write DIR/incident.json from INC_AGENTS and INC_PROCS.
_inc_record() {
  local policy=""
  [[ ! -f "$1/ai-policy.toml" ]] || policy="$(_inc_sha "$1/ai-policy.toml")"
  jq -n --arg time "$INC_TIME" --arg dot "$(dotfiles_version)" --arg mode "$(_agent_current_profile)" \
    --arg sandbox "$(dot_sandbox_setting 2>/dev/null || echo unknown)" --arg policy "$policy" \
    --arg agents "$INC_AGENTS" --arg procs "$INC_PROCS" "$INC_JSON" | _inc_save "$1/incident.json"
}

# _inc_folder: make the incident's folder and print it.
_inc_folder() {
  local dir policy="${DOT_AI_POLICY:-${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/ai-policy.toml}"
  dir="$(_inc_root)/$(date -u +%Y%m%dT%H%M%SZ)-$$"
  mkdir -p "${dir%/*}" && mkdir "$dir" && chmod 700 "$dir" || return 1
  [[ ! -f "$policy" ]] || cp "$policy" "$dir/ai-policy.toml"
  printf '%s\n' "$dir"
}

# _inc_new LIST ROOT: add the processes of ROOT's tree that are not known yet
# to INC_PROCS, and set INC_FRESH to those to stop, "pid<TAB>born" a line.
# One that was stopped before is recorded, and never resumed.
_inc_new() {
  local pid name state born paused
  INC_FRESH=""
  while IFS=$'\t' read -r pid name state; do
    [[ -n "$pid" && "$INC_KNOWN" != *" $pid "* ]] || continue
    born="$(_inc_born "$pid")"
    [[ -n "$born" ]] || continue
    paused=true
    [[ "$state" != T* ]] || paused=false
    INC_KNOWN+="$pid "
    INC_PROCS+="$2"$'\t'"$pid"$'\t'"$name"$'\t'"$born"$'\t'"$paused"$'\n'
    [[ "$paused" == false ]] || INC_FRESH+="$pid"$'\t'"$born"$'\n'
  done <<<"$(_inc_tree "$1" "$2")"
}

# _inc_pause DIR ROOT: stop ROOT, then all below it, until a look finds no
# process that is new: one could start another before its turn came.
_inc_pause() {
  local pid born
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    _inc_new "$(_inc_list)" "$2"
    _inc_record "$1" || return 1
    [[ -n "$INC_FRESH" ]] || return 0
    while IFS=$'\t' read -r pid born; do
      [[ -z "$pid" ]] || _inc_signal STOP "$pid" "$born" || true # it ended meanwhile
    done <<<"$INC_FRESH"
  done
  ui_err "PID $2" "still starts processes" >&2
  return 1
}

# _inc_running LIST: the recorded processes, one PID a line, that should be
# stopped and are not.
_inc_running() {
  local pid state born paused
  while IFS=$'\t' read -r _ pid _ born paused; do
    [[ "$paused" == true ]] || continue
    state="$(awk -F'\t' -v pid="$pid" '$1 == pid { print $3 }' <<<"$1")"
    case "$state" in "" | T* | Z*) continue ;; esac
    [[ "$(_inc_born "$pid")" != "$born" ]] || printf '%s\n' "$pid"
  done <<<"$INC_PROCS"
}

# _inc_preview LIST: what suspend would pause.
_inc_preview() {
  local row pid name started
  for row in "${INC_TARGETS[@]}"; do
    IFS=$'\t' read -r pid name started <<<"$row"
    ui_info "$name $pid" "since $started, processes: $(_inc_tree "$1" "$pid" | wc -l | tr -d ' '), in $(_inc_cwd "$pid")"
  done
}

# _inc_all_stopped LIST: whether every process of the targets already is.
_inc_all_stopped() {
  local row
  for row in "${INC_TARGETS[@]}"; do
    ! _inc_tree "$1" "${row%%$'\t'*}" | awk -F'\t' '$3 !~ /^T/ { on = 1 } END { exit !on }' || return 1
  done
}

# _inc_suspend LIST: pause INC_TARGETS and write the evidence.
_inc_suspend() {
  local dir row pid name started rc=0 left status=ok
  umask 077
  INC_TIME="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  dir="$(_inc_folder)" || die "Cannot write the evidence, so nothing was paused: $(_inc_root)"
  for row in "${INC_TARGETS[@]}"; do
    IFS=$'\t' read -r pid name started <<<"$row"
    INC_AGENTS+="$pid"$'\t'"$name"$'\t'"$started"$'\t'"$(_inc_boxed "$1" "$pid")"$'\t'"$(_inc_cwd "$pid")"$'\n'
  done
  for row in "${INC_TARGETS[@]}"; do
    IFS=$'\t' read -r pid name _ <<<"$row"
    if _inc_pause "$dir" "$pid"; then ui_ok "$name $pid" "paused"; else rc=1; fi
  done
  left="$(_inc_running "$(_inc_list)" | tr '\n' ' ')"
  [[ -z "$left" ]] || {
    ui_err "Still running" "$left" >&2
    rc=1
  }
  [[ "$rc" == 0 ]] || status=failed
  dot_agent_session_log "suspend" "$(_agent_current_profile)" "$status" "incident=${dir##*/}"
  ui_info "Evidence" "$dir"
  ui_info "Next" "dot agent resume"
  return "$rc"
}

# dot agent suspend --all | ID... [--dry-run]
agent_suspend() {
  local all=0 dry=0 list usage="dot agent suspend --all | <pid|agent>... [--dry-run]"
  local -a ids=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --all) all=1 ;;
      --dry-run | -n) dry=1 ;;
      *) ids+=("$1") ;;
    esac
    shift
  done
  [[ $((all + (${#ids[@]} > 0))) == 1 ]] || dot_usage_error "name the agents, or --all" "$usage"
  _agent_assert_dependencies
  list="$(_inc_list)"
  _inc_pick "$list" ${ids[@]+"${ids[@]}"} || return 1
  if [[ ${#INC_TARGETS[@]} -eq 0 ]]; then
    ui_info "Agents" "none running that this command can pause"
  elif [[ "$dry" == 1 ]]; then
    _inc_preview "$list"
  elif _inc_all_stopped "$list"; then
    ui_info "Agents" "all paused already"
  else
    _inc_suspend "$list"
  fi
}

# _inc_open [ID...]: "file<TAB>index<TAB>agent<TAB>pid" of each agent dot
# paused and has not resumed, those the IDs name if any.
_inc_open() {
  local file
  for file in "$(_inc_root)"/*/incident.json; do
    [[ -f "$file" ]] || continue
    jq -r --arg file "$file" '$ARGS.positional as $ids | .agents | to_entries[]
      | select(.value.resumed == null)
      | select(($ids | length) == 0 or (.value | any(.agent, (.pid | tostring); IN($ids[]))))
      | [$file, .key, .value.agent, .value.pid] | @tsv' --args -- "$@" <"$file" || ui_err "Unreadable" "$file" >&2
  done
}

# _inc_wake FILE INDEX: continue one agent's processes, the last started
# first, so that the agent finds its own running. Sets INC_WOKEN and INC_GONE.
_inc_wake() {
  local pid born
  INC_WOKEN=0 INC_GONE=0
  while IFS=$'\t' read -r pid born; do
    [[ -n "$pid" ]] || continue
    if _inc_signal CONT "$pid" "$born"; then INC_WOKEN=$((INC_WOKEN + 1)); else INC_GONE=$((INC_GONE + 1)); fi
  done <<<"$(jq -r --argjson i "$2" '.agents[$i].processes | reverse[] | select(.paused) | [.pid, .born] | @tsv' "$1")"
}

# _inc_resume OPEN: wake each agent of the _inc_open lines and note it.
_inc_resume() {
  local file index name pid
  while IFS=$'\t' read -r file index name pid; do
    _inc_wake "$file" "$index"
    jq --argjson i "$index" --arg time "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '.agents[$i].resumed = $time' "$file" | _inc_save "$file"
    dot_agent_session_log "resume" "$(_agent_current_profile)" ok "incident=$(basename "${file%/*}")" "agent=$name"
    ui_ok "$name $pid" "going on: $INC_WOKEN, ended since: $INC_GONE"
  done <<<"$1"
  ui_info "In a terminal" "an agent started from a shell waits for you there: type fg"
}

# dot agent resume [ID...] [--dry-run]
agent_resume() {
  local dry=0 open name pid
  local -a ids=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run | -n) dry=1 ;;
      *) ids+=("$(ai_roster_bin "$1" || printf '%s' "$1")") ;;
    esac
    shift
  done
  _agent_assert_dependencies
  umask 077
  open="$(_inc_open ${ids[@]+"${ids[@]}"})"
  if [[ -z "$open" ]]; then
    ui_info "Agents" "no such agent was paused by dot agent suspend"
    [[ ${#ids[@]} -eq 0 ]]
  elif [[ "$dry" == 1 ]]; then
    while IFS=$'\t' read -r _ _ name pid; do ui_info "$name $pid" "would go on"; done <<<"$open"
  else
    _inc_resume "$open"
  fi
}

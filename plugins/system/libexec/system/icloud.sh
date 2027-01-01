#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# icloud.sh status [--json] | apply: dot system icloud (WP-I1).
#
# The iCloud links are made by the chezmoi hook
# run_before_macos-icloud-symlinks.sh.tmpl, on every apply. Both verbs run
# that hook, rendered by `chezmoi execute-template`, so they cannot disagree
# with it: status as a dry run (it takes no action, and its log goes to a
# throwaway state directory), apply for real. Off macOS the hook renders to
# nothing and there is nothing to report.

set -euo pipefail

ICLOUD_HOOK="run_before_macos-icloud-symlinks.sh.tmpl"

_icloud_usage() {
  echo "usage: dot system icloud status [--json] | apply" >&2
  exit 2
}

# _icloud_render <out>: the hook rendered for this machine, into <out>.
# Returns 3 when there is no chezmoi source to render it from: not set up.
_icloud_render() {
  local src
  src="$(chezmoi source-path 2>/dev/null)" || src=""
  if [[ -z "$src" || ! -f "$src/$ICLOUD_HOOK" ]]; then
    echo "dot system icloud: no chezmoi source holding $ICLOUD_HOOK (an apply of the dotfiles sets the links up)" >&2
    return 3
  fi
  chezmoi execute-template <"$src/$ICLOUD_HOOK" >"$1"
}

# _icloud_dry_run <hook>: the hook's decisions, with nothing changed.
_icloud_dry_run() {
  local state rc=0
  state="$(mktemp -d "${TMPDIR:-/tmp}/dot-icloud.XXXXXX")"
  XDG_STATE_HOME="$state" DOTFILES_ICLOUD_DRY_RUN=1 bash "$1" 2>&1 || rc=$?
  rm -rf "${state:?}"
  return "$rc"
}

# _icloud_rows: the hook's output on stdin as "name<TAB>state<TAB>detail"
# rows, one per folder. state is linked, unlinked, waiting, native, kept or
# error, the same outcomes the hook's summary counts.
_icloud_rows() {
  awk '
    match($0, /^\[icloud-symlinks\] (OK|DRY|SKIP|ERR) +\x27[^\x27]+\x27: /) {
      head = substr($0, RSTART, RLENGTH); rest = substr($0, RSTART + RLENGTH)
      split(head, q, "\x27"); name = q[2]; state = "kept"; detail = rest
      if (head ~ /\] OK/) { state = "linked"; detail = "" }
      else if (head ~ /\] DRY/) { state = "unlinked"; detail = "safe to link: dot system icloud apply" }
      else if (head ~ /\] ERR/) { state = "error" }
      else if (rest ~ /does not exist yet/) { state = "waiting"; detail = "not in iCloud Drive yet" }
      else if (rest ~ /is itself a symlink/) { state = "native"; detail = "macOS Desktop & Documents sync owns it" }
      printf "%s\t%s\t%s\n", name, state, detail
    }'
}

# _icloud_count <rows> <state>: how many folders are in <state>.
_icloud_count() {
  printf '%s\n' "$1" | awk -F'\t' -v s="$2" '$2 == s { n++ } END { print n + 0 }'
}

# _icloud_counts <rows>: the counted line status ends with.
_icloud_counts() {
  local line
  line="$(_icloud_count "$1" linked) linked, $(_icloud_count "$1" unlinked) unlinked, $(_icloud_count "$1" kept) kept"
  line="$line, $(_icloud_count "$1" waiting) waiting for iCloud, $(_icloud_count "$1" native) synced by macOS"
  [[ "$(_icloud_count "$1" error)" == 0 ]] || line="$line, $(_icloud_count "$1" error) errors"
  printf '%s\n' "$line"
}

# _icloud_json_str <text>: <text> as a JSON string.
_icloud_json_str() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  printf '"%s"' "$s"
}

# _icloud_json <rows> <skip-reason>: the status document.
_icloud_json() {
  local rows="$1" reason="$2" opted=false sep="" name state detail s
  [[ "$reason" != *kill-switch* && "$reason" != *DOTFILES_ICLOUD_SYMLINKS* ]] || opted=true
  printf '{"schema":"system/icloud.v1","supported":true,"opted_out":%s,"skipped":%s,"folders":[' \
    "$opted" "$(_icloud_json_str "$reason")"
  while IFS=$'\t' read -r name state detail; do
    [[ -n "$name" ]] || continue
    printf '%s{"name":%s,"state":"%s","detail":%s}' "$sep" "$(_icloud_json_str "$name")" "$state" "$(_icloud_json_str "$detail")"
    sep=","
  done <<<"$rows"
  printf '],"counts":{'
  sep=""
  for s in linked unlinked kept waiting native error; do
    printf '%s"%s":%s' "$sep" "$s" "$(_icloud_count "$rows" "$s")"
    sep=","
  done
  printf '}}\n'
}

# _icloud_text <rows> <skip-reason>: the status table.
_icloud_text() {
  local rows="$1" reason="$2" name state detail label
  if [[ -n "$reason" ]]; then
    case "$reason" in
      *kill-switch* | *DOTFILES_ICLOUD_SYMLINKS*) echo "iCloud links: opted out ($reason)" ;;
      *) echo "iCloud links: skipped ($reason)" ;;
    esac
    return 0
  fi
  while IFS=$'\t' read -r name state detail; do
    [[ -n "$name" ]] || continue
    label="$state"
    [[ "$state" != native ]] || label="synced by macOS"
    printf '%-10s %-16s %s\n' "$name" "$label" "$detail"
  done <<<"$rows"
  _icloud_counts "$rows"
}

# _icloud_decisions <json>: the dry run's report, or the macOS-only answer.
_icloud_decisions() {
  local hook out rc=0
  hook="$(mktemp "${TMPDIR:-/tmp}/dot-icloud-hook.XXXXXX")"
  _icloud_render "$hook" || rc=$?
  if [[ "$rc" != 0 ]]; then
    rm -f "$hook"
    return "$rc"
  fi
  if [[ -s "$hook" ]]; then
    out="$(_icloud_dry_run "$hook")" || rc=$?
    printf '%s\n' "$out"
  elif [[ "$1" == 1 ]]; then
    echo '{"schema":"system/icloud.v1","supported":false}'
  else
    echo "iCloud links: macOS only"
  fi
  rm -f "$hook"
  return "$rc"
}

# icloud_status [--json]
icloud_status() {
  local json=0 out reason rows rc=0
  case "${1:-}" in
    --json) json=1 ;;
    "") ;;
    *) _icloud_usage ;;
  esac
  out="$(_icloud_decisions "$json")" || rc=$?
  if [[ "$rc" != 0 ]]; then
    [[ -z "$out" ]] || printf '%s\n' "$out" >&2
    return "$rc"
  fi
  if [[ "$out" != *"[icloud-symlinks]"* ]]; then
    printf '%s\n' "$out"
    return 0
  fi
  reason="$(printf '%s\n' "$out" | sed -n 's/^\[icloud-symlinks\] SKIP-ALL: //p' | head -n 1)"
  rows="$(printf '%s\n' "$out" | _icloud_rows)"
  if [[ "$json" == 1 ]]; then _icloud_json "$rows" "$reason"; else _icloud_text "$rows" "$reason"; fi
  [[ "$(_icloud_count "$rows" error)" == 0 ]]
}

# icloud_apply: run the hook now, as chezmoi apply would. The hook goes on
# after an error, so that an apply does; here it is a failure.
icloud_apply() {
  local hook out rc=0
  [[ $# -eq 0 ]] || _icloud_usage
  hook="$(mktemp "${TMPDIR:-/tmp}/dot-icloud-hook.XXXXXX")"
  _icloud_render "$hook" || rc=$?
  if [[ "$rc" == 0 && ! -s "$hook" ]]; then
    echo "iCloud links: macOS only"
  elif [[ "$rc" == 0 ]]; then
    out="$(bash "$hook")" || rc=$?
    printf '%s\n' "$out"
    [[ "$out" != *"[icloud-symlinks] ERR "* ]] || rc=1
  fi
  rm -f "$hook"
  return "$rc"
}

case "${1:-status}" in
  status) icloud_status "${@:2}" ;;
  apply) icloud_apply "${@:2}" ;;
  *) _icloud_usage ;;
esac

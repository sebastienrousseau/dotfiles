#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034,SC2154
# proofs/Dotfiles/Incident.lean says which processes dot agent suspend stops
# and dot agent resume lets go on. Here the shipped functions choose from the
# same made-up lists of processes. No signal is sent and no list is asked of
# the system: ps, kill and the look at a birth are functions of this test.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/proof-incident.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_STATE_HOME="$WORK/state" XDG_CONFIG_HOME="$WORK/config" NO_COLOR=1
source "$REPO_ROOT/lib/dot/sdk.sh"
source "$REPO_ROOT/plugins/agent/libexec/incident.sh"
set +e

ps() { echo "the test asked for real processes" >&2 && return 1; }
kill() { printf '%s %s\n' "$2" "$3" >>"$WORK/sent"; }
_inc_born() { sed -n "s/^$1://p" "$WORK/births"; }
dotfiles_version() { echo test; }
_agent_current_profile() { echo ask; }
dot_sandbox_setting() { echo on; }

# processes WORD...: the words of a row, "pid:parent:state:agent[:born]", as
# the lines of _inc_list.
processes() {
  [[ $# -eq 0 ]] || printf '%s\n' "$@" |
    awk -F: -v OFS='\t' '{ print $1, $2, $3, "since", ($4 == "-") ? "sh" : $4, $4 }'
}
# in_words: the lines on stdin as one line.
in_words() { tr '\n' ' ' | sed 's/ $//'; }

# shellcheck disable=SC2086 # the words of a row
roots_row() {
  printf '%s\t%s\t%s\n' "$1" "$2" "$(_inc_roots "$(processes $1)" "$2" | cut -f 1 | in_words)"
}
# shellcheck disable=SC2086
tree_row() {
  printf '%s\t%s\t%s\n' "$1" "$2" "$(_inc_tree "$(processes $1)" "$2" | cut -f 1,3 | tr '\t' ':' | in_words)"
}
sent_row() {
  local answer=no
  printf '%s:%s\n' "$1" "$3" >"$WORK/births"
  : >"$WORK/sent"
  _inc_signal STOP "$1" "$2" && answer=yes
  # What it says is what it did.
  [[ "$answer:$(cat "$WORK/sent")" == "yes:STOP $1" || "$answer:$(cat "$WORK/sent")" == "no:" ]] || answer=wrong
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$answer"
}

# _inc_list: the next look of the row that is replayed.
# shellcheck disable=SC2086
_inc_list() {
  local look
  read -r look <"$WORK/looks"
  sed 1d "$WORK/looks" >"$WORK/later" && mv "$WORK/later" "$WORK/looks"
  : >"$WORK/births"
  [[ -z "$look" ]] || printf '%s\n' $look | awk -F: '{ print $1 ":" $5 }' >"$WORK/births"
  processes $look
}
signals_row() {
  local content=no stopped
  INC_AGENTS=$'21\tclaude\tsince\ttrue\t\n' INC_PROCS="" INC_KNOWN=" " INC_TIME=now
  tr '/' '\n' <<<"$1" >"$WORK/looks"
  : >"$WORK/sent"
  _inc_pause "$WORK" 21 2>/dev/null && content=yes
  stopped="$(sed 's/^STOP //' "$WORK/sent" | in_words)"
  tr ' ' '\n' <<<"$2" >"$WORK/births"
  : >"$WORK/sent"
  _inc_wake "$WORK/incident.json" 0
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$stopped" "$content" "$(sed 's/^CONT //' "$WORK/sent" | in_words)"
}

test_start "the_agents_the_model_chooses_are_paused"
proof_replay incident-roots roots_row
test_start "with_them_goes_what_they_started"
proof_replay incident-tree tree_row
test_start "a_signal_goes_to_the_process_that_was_meant"
proof_replay incident-sent sent_row
test_start "what_was_stopped_goes_on_and_nothing_else"
proof_replay incident-signals signals_row

# Lean proves that the search below an agent looks at most once more than
# there are processes. Here the looks of the shipped search are counted.
test_start "the_search_ends"
search="$(declare -f _inc_tree | sed 's/if (queue\[i\] in seen)/print "look"; &/')"
looks() {
  local rows
  rows="$(awk -v n="$1" -v ring="$2" 'BEGIN { for (i = 0; i < n; i++)
    printf "%d\t%d\tS\tsince\tsh\t-\n", i + 10, i ? i + 9 : (ring ? n + 9 : 1) }')"
  (eval "$search" && _inc_tree "$rows" 10 | grep -c '^look$')
}
assert_equals "200" "$(looks 200 "")" "200 processes, each started by the one before"
assert_equals "201" "$(looks 200 1)" "and in a ring, which numbers used again can make"

print_summary

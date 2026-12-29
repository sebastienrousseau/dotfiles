# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# in_new_home.sh: run functions of one file in a new, empty home.
#
#   with_lib FILE SCRIPT   source FILE (of the repository), then run SCRIPT;
#                          sets H (the home), OUT (all it printed) and RC
#   with_functions FILE NAMES SCRIPT   the same with the functions NAMES of FILE
#                          alone, for a script that runs when it is sourced
#
# SCRIPT can put its own function in the place of a command, which reaches the
# rare branch without the rare machine. Needs REPO_ROOT; WORK holds the homes.

: "${REPO_ROOT:?source in_new_home.sh with REPO_ROOT set}"
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-new-home.XXXXXX")" && pwd -P)"
trap 'chmod -R u+rwx "${WORK:?}"; rm -rf "${WORK:?}"' EXIT

# shellcheck source=trace_env.sh disable=SC1091
source "${BASH_SOURCE[0]%/*}/trace_env.sh"

# shellcheck disable=SC2016,SC2034 # expanded by the inner bash; the test's
_in_new_home() {
  H="$(mktemp -d "$WORK/home.XXXXXX")"
  RC=0
  OUT="$(cd "$H" && HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_DATA_HOME="$H/data" XDG_STATE_HOME="$H/state" \
    XDG_CACHE_HOME="$H/.cache" XDG_RUNTIME_DIR="$H" DOT_LOCK_WAIT=0 NO_COLOR=1 ROOT="$REPO_ROOT" \
    "$BASH" -c 'set -euo pipefail; source "$1"; eval "$2"' _ "$1" "$2" 2>&1 </dev/null)" || RC=$?
}

with_lib() { _in_new_home "$REPO_ROOT/$1" "$2"; }

with_functions() {
  local part
  part="$(mktemp "$WORK/part.XXXXXX")"
  # shellcheck disable=SC2086 # names are words
  trace_functions "$REPO_ROOT/$1" "$part" $2
  _in_new_home "$part" "$3"
}

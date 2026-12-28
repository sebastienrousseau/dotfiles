#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Read a workflow or another configuration file as the data it is, so that a
# test asserts on its structure, or runs one of its steps, whatever its
# spacing, order and comments.

_CONFIG_QUERY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/config_query.py"

# config_query FILE EXPRESSION [ARGUMENT...]: print the value of a Python
# expression over the parsed file, `d`. See config_query.py.
config_query() { python3 "$_CONFIG_QUERY" "$@"; }

# workflow_run FILE JOB STEP: the script of the step of that name.
workflow_run() {
  config_query "$1" 'next(s["run"] for s in steps(args[0]) if s.get("name") == args[1])' "$2" "$3"
}

# workflow_step FILE JOB STEP [VAR=value...]: run that step here as a runner
# does, with those values for the variables the workflow gives it. $STEP_DIR,
# a folder of the test's, gets its output and summary files and what it
# writes to /tmp. Leaves RC and OUT.
workflow_step() {
  local file="$1" job="$2" name="$3" pair script
  local -a names
  shift 3
  names=()
  for pair in "$@"; do names+=("${pair%%=*}"); done
  RC=0
  script="$(config_query "$file" 'script(*args)' "$job" "$name" ${names[@]+"${names[@]}"} 2>&1)" || {
    RC=127 OUT="$script"
    return 0
  }
  OUT="$(env GITHUB_OUTPUT="${STEP_DIR:?}/output" GITHUB_STEP_SUMMARY="$STEP_DIR/summary" \
    RUNNER_TEMP="$STEP_DIR" GITHUB_WORKSPACE="$PWD" "$@" \
    bash --noprofile --norc -eo pipefail -c "$script" 2>&1)" || RC=$?
}

# runner_tools: whether this machine has what the steps of an Ubuntu runner
# count on, bash 4 and the GNU tools. macOS does not.
runner_tools() {
  bash -c '((BASH_VERSINFO[0] >= 4))' && find --version 2>/dev/null | grep -q GNU &&
    command -v sha256sum >/dev/null && command -v jq >/dev/null
}

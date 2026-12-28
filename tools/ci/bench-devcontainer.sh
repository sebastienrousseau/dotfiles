#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Time what a contributor waits for in the dev container (plan P1.45): the
# container's start, then make test-quick inside it. Prints the times, and
# adds them to the job summary in GitHub Actions. Fails when either step
# fails, or when both take longer than the budget (0: report only).
#
# The start is cold only on a machine with no images; the report says how
# many there were. Needs the devcontainer CLI and Docker.
set -euo pipefail

BUDGET_SEC=0
WORKSPACE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

die() {
  printf 'bench-devcontainer: %s\nusage: bench-devcontainer.sh [--budget-sec SEC] [--workspace DIR]\n' "$1" >&2
  exit 2
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    [[ $# -ge 2 ]] || die "unknown option, or no value for it: $1"
    case "$1" in
      --budget-sec) BUDGET_SEC="$2" ;;
      --workspace) WORKSPACE="$2" ;;
      *) die "unknown option: $1" ;;
    esac
    shift 2
  done
  [[ "$BUDGET_SEC" =~ ^[0-9]+$ ]] || die "--budget-sec takes whole seconds, not $BUDGET_SEC"
}

minutes() { printf '%dm %02ds' "$(($1 / 60))" "$(($1 % 60))"; }

images_before() {
  local ids
  ids="$(docker image ls --quiet 2>/dev/null)" || {
    echo unknown
    return
  }
  printf '%s' "$ids" | sort -u | grep -c . || true
}

# timed ARGS...: run devcontainer ARGS; sets SECS, STEP_RC and STEP, its two
# cells of the table.
timed() {
  local start
  start="$(date +%s)"
  STEP_RC=0
  devcontainer "$@" || STEP_RC=$?
  SECS=$(($(date +%s) - start))
  STEP="$(minutes "$SECS") | ok"
  [[ "$STEP_RC" -eq 0 ]] || STEP="$(minutes "$SECS") | failed (exit $STEP_RC)"
}

main() {
  parse_args "$@"
  command -v devcontainer >/dev/null 2>&1 || die "the devcontainer command is not installed (npm: @devcontainers/cli)"
  local images up tests="not run | the container did not start" total rc=0 verdict budget="not set, so the time is only reported"
  images="$(images_before)"
  timed up --workspace-folder "$WORKSPACE" --remove-existing-container
  up="$STEP" total="$SECS" verdict="ok"
  if [[ "$STEP_RC" -eq 0 ]]; then
    timed exec --workspace-folder "$WORKSPACE" make test-quick
    tests="$STEP" total=$((total + SECS))
  fi
  [[ "$STEP_RC" -eq 0 ]] || rc=1 verdict="failed"
  if ((BUDGET_SEC > 0)); then
    budget="$(minutes "$BUDGET_SEC")"
    ((total <= BUDGET_SEC)) || rc=1 verdict="over the budget"
  fi
  # shellcheck disable=SC2016 # the backquotes are Markdown
  printf '## Dev container, from nothing to tested\n\n| Step | Time | Result |\n|---|---|---|\n| `devcontainer up` | %s |\n| `make test-quick` | %s |\n| Total | %s | %s |\n\nBudget: %s. Images on the machine before: %s.\n' \
    "$up" "$tests" "$(minutes "$total")" "$verdict" "$budget" "$images" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
  return "$rc"
}

main "$@"

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unified doctor orchestrator — parses flags and dispatches to existing scripts.
set -euo pipefail

_cleanup_files=()
trap 'set +u; rm -f "${_cleanup_files[@]}" 2>/dev/null; set -u' EXIT

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"
ui_init

passthrough=()
target="diagnose.sh"

_parse_doctor_args() {
  local arg
  for arg in "$@"; do
    case "$arg" in
      --heal | -H) target="heal.sh" ;;
      # scripts/ops/health-check.sh has never existed in this tree, so
      # `dot doctor --audit` died with "Script not found" for every user who
      # tried it. The health dashboard is what that name meant: it is the
      # audit-shaped diagnostic, and `dot health-check` already aliases it.
      --audit | -a) target="health.sh" ;;
      --score | -s) target="scorecard.sh" ;;
      --smoke | -m) target="smoke-test.sh" ;;
      --drift | -d) target="drift-dashboard.sh" ;;
      --benchmark | -b) target="benchmark.sh" ;;
      *) passthrough+=("$arg") ;;
    esac
  done
}

_parse_doctor_args "$@"

script="$SCRIPT_DIR/$target"
if [[ ! -f "$script" ]]; then
  ui_err "Script not found" "$target"
  exit 1
fi

exec bash "$script" "${passthrough[@]+"${passthrough[@]}"}"

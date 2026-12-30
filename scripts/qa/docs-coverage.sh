#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

UTILS_DOC="$REPO_ROOT/docs/reference/UTILS.md"
AI_DOC="$REPO_ROOT/docs/AI.md"
ARCH_DOC="$REPO_ROOT/docs/ARCHITECTURE.md"
FUNCTION_GROUPS_JSON="$REPO_ROOT/defaults/.chezmoitemplates/functions/groups.json"
MIN_DOCS_COVERAGE="${MIN_DOCS_COVERAGE:-100}"

TOTAL_CHECKS=0
COVERED_CHECKS=0

record_doc_check() {
  local label="$1"
  local needle="$2"
  local file="$3"

  TOTAL_CHECKS=$((TOTAL_CHECKS + 1))
  if grep -Fq "$needle" "$file"; then
    COVERED_CHECKS=$((COVERED_CHECKS + 1))
  else
    printf 'Missing documentation: %s\n' "$label" >&2
  fi
}

# Public commands: every built ADR-020 spelling and every shortcut, from the
# command table generated from the plugin manifests (planned ones left out).
extract_public_commands() {
  awk -F'|' '
    $1 == "cmd" && $3 != "" { print $2 }
    $1 == "alias" && $3 == "shortcut" { print $2 }
  ' "$REPO_ROOT/lib/dot/data/commands.txt"
}

check_dot_command_docs() {
  local command=""

  while IFS= read -r command; do
    [ -n "$command" ] || continue
    record_doc_check "dot $command in UTILS.md" "\`dot $command" "$UTILS_DOC"
  done < <(extract_public_commands)
}

check_ai_provider_docs() {
  local provider=""

  for provider in claude copilot kimi agy ollama opencode aider; do
    record_doc_check "dot ai run $provider in AI.md" "\`dot ai run $provider" "$AI_DOC"
  done
}

# Options, variables, configuration keys, installed files and installed
# scripts: gen_settings.py finds them in the code, looks for each on its
# page, and names the missing ones itself.
check_settings_docs() {
  local counts kind documented all
  counts="$(python3 "$REPO_ROOT/tools/docs/gen_settings.py" --coverage --root "$REPO_ROOT")"
  while read -r kind documented all; do
    printf '  %-10s %s/%s\n' "$kind" "$documented" "$all"
    COVERED_CHECKS=$((COVERED_CHECKS + documented))
    TOTAL_CHECKS=$((TOTAL_CHECKS + all))
  done <<<"$counts"
}

check_function_group_docs() {
  local group=""

  for group in $(
    FUNCTION_GROUPS_JSON="$FUNCTION_GROUPS_JSON" python3 - <<'PY'
import json
import os
from pathlib import Path
path = Path(os.environ["FUNCTION_GROUPS_JSON"])
for key in json.loads(path.read_text()).keys():
    print(key)
PY
  ); do
    record_doc_check "function group $group in ARCHITECTURE.md" "\`$group\`" "$ARCH_DOC"
  done
}

report_coverage() {
  local pct
  pct="$(awk -v c="$COVERED_CHECKS" -v t="$TOTAL_CHECKS" 'BEGIN{if(t==0){print "0.00"}else{printf "%.2f", (100*c/t)}}')"

  printf 'Docs coverage: %s/%s (%s%%)\n' "$COVERED_CHECKS" "$TOTAL_CHECKS" "$pct"
  printf 'Threshold: %s%%\n' "$MIN_DOCS_COVERAGE"

  awk -v p="$pct" -v min="$MIN_DOCS_COVERAGE" 'BEGIN{exit !(p+0 >= min+0)}'
}

main() {
  check_dot_command_docs
  check_ai_provider_docs
  check_function_group_docs
  printf '  %-10s %s/%s\n' "commands" "$COVERED_CHECKS" "$TOTAL_CHECKS"
  check_settings_docs
  # Capture the coverage threshold verdict — without this the final
  # `printf PASS...` overwrites report_coverage's exit code and CI
  # never sees a coverage regression.
  if ! report_coverage; then
    printf 'FAIL: docs coverage below MIN_DOCS_COVERAGE=%s%%\n' "$MIN_DOCS_COVERAGE" >&2
    return 1
  fi

  printf 'PASS: public dot commands, AI providers, function groups, options, variables, keys, files and scripts are documented at or above the required threshold\n'
}

main "$@"

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# check-dangerous-chmod.sh — block `chmod 777` / `chmod 666` patterns
# from landing in shell scripts.
#
# Invoked as a pre-commit local hook (no filename args; scans the repo).
# Extracted from `config/pre-commit-config.yaml` under #866.
# =============================================================================

set -euo pipefail

# chmod anywhere in a command line (after sudo, &&, ;, a subshell ...), any
# flags, optional leading 0. Sticky/setuid forms (1777, 2777) are not matched.
PATTERN='(^|[;&|({[:space:]])chmod([[:space:]]+-[[:alpha:]]+)*[[:space:]]+0?(777|666)([^0-9]|$)'
EXCLUDES=(
  --exclude=check-dangerous-chmod.sh
  --exclude=test_check_dangerous_chmod.sh
  --exclude-dir=.git
  --exclude-dir=tests
)

# grep exits 1 when nothing matches. Any other failure leaves files unread,
# and that is never a pass.
rc=0
hits="$(grep -rn --include='*.sh' --include='*.bash' --include='*.zsh' \
  "${EXCLUDES[@]}" -E "$PATTERN" .)" || rc=$?
if [[ "$rc" -gt 1 ]]; then
  echo "ERROR: grep stopped with status $rc, so the chmod check is not complete." >&2
  exit 2
fi

found=0
comment='^[^:]+:[0-9]+:[[:space:]]*#'
while IFS= read -r hit; do
  [[ -z "$hit" || "$hit" == Binary* || "$hit" =~ $comment ]] && continue
  printf '%s\n' "$hit"
  found=1
done <<<"$hits"

if [[ "$found" -eq 1 ]]; then
  echo "ERROR: Dangerous chmod patterns found (777 or 666)." >&2
  echo "Use the minimum permissions actually required; document any exception." >&2
  exit 1
fi

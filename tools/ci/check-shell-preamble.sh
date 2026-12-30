#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# check-shell-preamble.sh — Enforce `set -euo pipefail` (bash) / `set -eu` (sh)
# on every executable shell script in the repo.
#
# Skip-rules:
#   * Sourced libraries that declare themselves as such via a "Sourced by ..."
#     header comment in the first 15 lines.
#   * Explicit opt-out via `# preamble:skip` marker in the first 15 lines
#     (used by completion files, init fragments, and other library code that
#     is loaded into the caller's shell context).
#   * Files under tests/ (the test runner sets shell options for its children).
#
# Invocation:
#   * pre-commit local hook (files passed as args)
#   * standalone: ./tools/ci/check-shell-preamble.sh           # full repo
#                 ./tools/ci/check-shell-preamble.sh file.sh   # explicit
# =============================================================================

set -euo pipefail

_preamble_path_exempt() {
  case "$1" in
    tests/* | \
      .chezmoitemplates/aliases/* | .chezmoitemplates/functions/* | .chezmoitemplates/paths/* | \
      defaults/.chezmoitemplates/aliases/* | defaults/.chezmoitemplates/functions/* | defaults/.chezmoitemplates/paths/*)
      return 0
      ;;
  esac
  return 1
}

check_one() {
  local f="$1"
  [[ -f "$f" ]] || return 0

  local shebang
  shebang="$(head -1 "$f")" || {
    echo "CANNOT READ: $f"
    return 1
  }
  case "$shebang" in
    *bash* | *sh) ;;
    *) return 0 ;;
  esac

  if grep -Eq '^# *(Sourced by |preamble:skip|shellcheck source-only)' < <(head -15 "$f"); then
    return 0
  fi
  _preamble_path_exempt "$f" && return 0

  local preamble_re='^[[:space:]]*set[[:space:]]+-eu[o]?'
  if [[ "$shebang" == *bash* ]]; then
    preamble_re='^[[:space:]]*set[[:space:]]+-([eu]+o[[:space:]]+pipefail|euo[[:space:]]+pipefail|eu[[:space:]]*$)'
  fi
  if ! grep -Eq "$preamble_re" < <(head -50 "$f"); then
    echo "MISSING preamble: $f"
    return 1
  fi
}

fail=0
if [[ $# -gt 0 ]]; then
  for f in "$@"; do
    check_one "$f" || fail=1
  done
else
  # Full-repo scan
  listed="$(git ls-files)" || {
    echo "check-shell-preamble: git could not list the files, so the check is not complete" >&2
    exit 2
  }
  scripts='\.sh$|^(defaults/)?dot_local/bin/executable_'
  while IFS= read -r f; do
    [[ ! "$f" =~ $scripts ]] || check_one "$f" || fail=1
  done <<<"$listed"
fi

if [[ $fail -ne 0 ]]; then
  cat >&2 <<'MSG'

Some shell scripts are missing the safety preamble.
  * bash → `set -euo pipefail`
  * sh   → `set -eu`

If the file is a sourced library, add this header to its first 15 lines:
  # Sourced by <parent>.sh; inherits set -euo pipefail

If the file is a shell init fragment / completion that must NOT enforce its own
options on the caller, add this marker instead:
  # preamble:skip

MSG
  exit 1
fi

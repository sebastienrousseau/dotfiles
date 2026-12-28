#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck source=../../plugins/secret/libexec/secret/secrets_provider.sh
# shellcheck disable=SC1091
source "$REPO_ROOT/plugins/secret/libexec/secret/secrets_provider.sh"

STRICT="${DOTFILES_ALIAS_STRICT_MODE:-${DOTFILES_SECRETS_STRICT_MODE:-0}}"

cd "$REPO_ROOT"

# Portable read — `mapfile` is bash 4 only, and this runs from the
# pre-commit hook on macOS where /bin/bash is 3.2. Without this the
# hook exits 127 and the secret scan is skipped entirely.
list_staged_files() {
  local line
  staged_files=()
  while IFS= read -r line; do
    [[ -z "$line" ]] || staged_files+=("$line")
  done < <(git diff --cached --name-only --diff-filter=ACM || true)
}

list_staged_files
if [[ "${#staged_files[@]}" -eq 0 ]]; then
  echo "Secret governance: no staged files."
  exit 0
fi

# The lines the commit adds: a match already in history is not this
# commit's, and a removed line is not a leak. Added lines follow a file's
# first hunk header; the +++ before it is the file name, not content, and
# an added line that itself starts with "++ " is still content.
staged_content() {
  git diff --cached -U0 --no-color --no-ext-diff --diff-filter=ACM 2>/dev/null |
    awk '/^diff --git / { h = 0; next } /^@@/ { h = 1; next } h && /^\+/ { print substr($0, 2) }' || true
}

violations=0
tmp_content="$(umask 077 && mktemp)"
trap 'rm -f "$tmp_content"' EXIT
staged_content >"$tmp_content"

# A quoted value of 8 or more characters, not one taken from a variable.
scan_patterns="(api[_-]?key|api[_-]?secret|token|password)[[:space:]]*[:=][[:space:]]*[\"'][^\"'\$][^\"']{7,}[\"']"
if grep -Eqi "$scan_patterns" "$tmp_content"; then
  echo "Secret governance: potential plaintext secret pattern detected in staged content."
  violations=$((violations + 1))
fi

# Counts every managed secret of 8 or more characters that the commit adds.
scan_managed_secrets() {
  local key value
  while IFS= read -r key; do
    [[ -n "$key" ]] || continue
    value="$(dot_secrets_get "$key" || true)"
    [[ "${#value}" -ge 8 ]] || continue
    if grep -Fq -- "$value" "$tmp_content"; then
      echo "Secret governance: exact managed secret value leaked for key: $key"
      violations=$((violations + 1))
    fi
  done < <(dot_secrets_index_list)
}

if [[ "$STRICT" == "1" ]]; then
  scan_managed_secrets
fi

if [[ "$violations" -gt 0 ]]; then
  echo "Secret governance failed: $violations violation(s)."
  exit 1
fi

echo "Secret governance passed."

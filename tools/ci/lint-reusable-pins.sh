#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# Validate reusable-workflow references.
#
# Same-repository reusable workflows MUST use the local form so GitHub loads
# the workflow from the exact commit/ref under test:
#
#   uses: ./.github/workflows/reusable-shell-lint.yml
#
# Referring to this repository through owner/repo@SHA is immutable, but it is
# the wrong isolation boundary for pull requests: a PR that changes a reusable
# workflow would continue executing the older pinned implementation. External
# reusable workflows retain the normal full-commit-SHA requirement.

set -euo pipefail

REPO_ROOT="${REPO_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
REPOSITORY="${GITHUB_REPOSITORY:-sebastienrousseau/dotfiles}"
WORKFLOWS_DIR="$REPO_ROOT/.github/workflows"
fail_count=0
checked_count=0

if [[ ! -d "$WORKFLOWS_DIR" ]]; then
  echo "::error::workflows directory not found at $WORKFLOWS_DIR"
  exit 1
fi

# reject <workflow> <line-no> <line> <reason>
reject() {
  echo "::error file=$1,line=$2::$4"
  echo "    $3"
  fail_count=$((fail_count + 1))
}

# pinned <target>: does it end in @<full commit SHA>?
pinned() {
  [[ "$1" == *@* && "${1##*@}" =~ ^[0-9a-f]{40}$ ]]
}

# reference <line>: what a `uses:` line refers to, without comment or spaces.
reference() {
  local target="${1#*uses:}"
  printf '%s' "${target%%#*}" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//'
}

# check_reference <workflow> <line-no> <line>
check_reference() {
  local target
  target="$(reference "$3")"
  case "$target" in
    ./.github/workflows/*.yml | ./.github/workflows/*.yaml) ;;
    # The upstream SLSA bootstrap requires a semver tag and rejects a
    # commit-SHA caller. Keep this exception exact and pair it with the
    # release-signing contract test that records the reviewed version.
    slsa-framework/slsa-github-generator/.github/workflows/generator_generic_slsa3.yml@v2.1.0) ;;
    "$REPOSITORY"/.github/workflows/*)
      reject "$@" "same-repository reusable workflow must use ./.github/workflows/<file> so the caller executes the workflow from the commit under test."
      return 0
      ;;
    */.github/workflows/*)
      if ! pinned "$target"; then
        reject "$@" "external reusable workflow must be pinned to a full 40-hex commit SHA."
        return 0
      fi
      ;;
  esac
  checked_count=$((checked_count + 1))
}

# incomplete <tool>: references were left unread, and that is never a pass.
incomplete() {
  echo "::error::lint-reusable-pins: $1 failed, so the check is not complete" >&2
  exit 2
}

workflows="$(find "$WORKFLOWS_DIR" -maxdepth 1 -type f \( -name '*.yml' -o -name '*.yaml' \) -print)" || incomplete find
while IFS= read -r workflow; do
  [[ -n "$workflow" ]] || continue
  # grep exits 1 for a workflow that calls no other.
  calls="$(grep -nE '^[[:space:]]*uses:[[:space:]]*[^#]+/\.github/workflows/' "$workflow")" ||
    [[ $? -eq 1 ]] || incomplete grep
  while IFS=: read -r line_no line; do
    [[ -z "$line_no" ]] || check_reference "$workflow" "$line_no" "$line"
  done <<<"$calls"
done <<<"$workflows"

echo "reusable-reference lint: checked $checked_count call site(s), $fail_count failure(s)"
# An exit status holds 0 to 255: 256 failures would read as none.
exit "$((fail_count > 255 ? 255 : fail_count))"

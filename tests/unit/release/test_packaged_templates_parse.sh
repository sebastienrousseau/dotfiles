#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: structural
# The packages carry chezmoi's templates as they are. lintian takes one that
# starts with a shell's name for a script, and an error of it stops the .deb: a
# template action with parentheses in it is a syntax error to a shell. Name the
# value first ({{ $name := ... }}), or put it before a pipe.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

test_start "a_template_that_starts_as_a_script_parses_as_one"
found=0 faults=""
while IFS= read -r file; do
  read -r first <"$file" || true
  [[ "$first" == '#!'*sh ]] || continue
  found=$((found + 1))
  "$BASH" -n "$file" 2>/dev/null || faults+=" ${file#"$REPO_ROOT/"}"
done < <(find "$REPO_ROOT/defaults" -name '*.sh.tmpl' -type f)
assert_equals "" "$faults" "as lintian reads it"
assert_true "((found > 0))" "and there are some ($found)"

print_summary

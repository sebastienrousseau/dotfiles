#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Every shell script in the repository parses with the bash that runs this:
# 5.x on Linux, 3.2 on macOS, whose parser rejects some newer syntax. Before
# v0.2.577 one generated file per script said this and nothing else.
# Templates are left out: they are not shell until chezmoi renders them.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

# scripts: the files that end in .sh or start with a bash or sh #! line.
scripts() {
  (
    cd "$REPO_ROOT" || exit 1
    find bin lib scripts plugins install tools benches tests defaults install.sh \
      -name node_modules -prune -o -type f ! -name '*.tmpl' -print |
      while IFS= read -r file; do
        case "$file" in
          *.sh) ;;
          *)
            IFS= read -r first <"$file" 2>/dev/null || true
            [[ "${first:-}" =~ ^\#!.*[/\ ](bash|sh)( |$) ]] || continue
            ;;
        esac
        printf '%s\n' "$file"
      done
  ) 2>/dev/null
}

# broken: reads file names; prints those that do not parse, with the reason.
broken() {
  local file
  while IFS= read -r file; do
    (cd "$REPO_ROOT" && bash -n "$file" 2>&1) || true
  done
}

test_start "the_check_sees_a_broken_script"
bad="$(mktemp -t parses.XXXXXX)"
trap 'rm -f "$bad"' EXIT
echo 'if true; then' >"$bad"
assert_not_empty "$(broken <<<"$bad")" "an unfinished if is reported"

test_start "every_script_parses"
list="$(scripts)"
assert_true "(($(wc -l <<<"$list") > 800))" "the list holds the repository's scripts"
for known in bin/dot install.sh lib/dot/ui.sh plugins/ai/dot-ai defaults/dot_local/bin/executable_dot-theme-sync; do
  [[ -f "$REPO_ROOT/$known" ]] || continue
  assert_contains "$known" "$list" "$known is on it"
done
assert_equals "" "$(broken <<<"$list")" "bash $BASH_VERSION parses each of them"

test_summary

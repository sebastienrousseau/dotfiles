#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# test-kind: structural
# Regression for: GH-1168
# Repo-wide hygiene for every shell script meant to be executed: a portable
# shebang (#!/usr/bin/env <interpreter>, or #!/bin/sh), and bash scripts
# must parse (bash -n). This replaces the per-file shebang and `bash -n`
# checks that the behavioural suites used to carry. The CI lint job
# runs shellcheck on every *.sh file; the extensionless bash executables it cannot
# see are shellchecked here at the same severity.
#
# Structural by design: a shebang and parseability are properties of the
# file, not of its behaviour. One assertion per test_start.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"

# bash 3.2 (macOS /bin/bash) has no mapfile, and expanding an empty array
# under `set -u` is an error there, hence the read loop and ${x[@]+...}.
SCRIPTS=()
while IFS= read -r f; do
  SCRIPTS+=("$f")
done < <(cd "$REPO_ROOT" && git ls-files 'scripts/*.sh' 'scripts/**/*.sh' 'tools/*.sh' 'tools/**/*.sh' \
  'install.sh' 'install/*.sh' 'install/**/*.sh' 'lib/*.sh' 'lib/**/*.sh' 'bin/*' \
  'defaults/dot_local/bin/executable_*' 2>/dev/null | sort -u)

test_start "hygiene_scripts_found"
assert_true '[[ ${#SCRIPTS[@]} -gt 100 ]]' "the script inventory is non-trivial (${#SCRIPTS[@]} files)"

test_start "hygiene_portable_shebang"
bad=()
for f in ${SCRIPTS[@]+"${SCRIPTS[@]}"}; do
  IFS= read -r first <"$REPO_ROOT/$f" || first=""
  case "$first" in
    '#!/usr/bin/env '* | '#!/bin/sh') ;;
    *) bad+=("$f: ${first:-<empty>}") ;;
  esac
done
((${#bad[@]})) && printf '    %s\n' ${bad[@]+"${bad[@]}"}
assert_equals "0" "${#bad[@]}" "every executable script starts with #!/usr/bin/env <interpreter> or #!/bin/sh"

test_start "hygiene_bash_scripts_parse"
bad=()
for f in ${SCRIPTS[@]+"${SCRIPTS[@]}"}; do
  IFS= read -r first <"$REPO_ROOT/$f" || first=""
  [[ "$first" == '#!/usr/bin/env bash' ]] || continue
  bash -n "$REPO_ROOT/$f" 2>/dev/null || bad+=("$f")
done
((${#bad[@]})) && printf '    %s\n' ${bad[@]+"${bad[@]}"}
assert_equals "0" "${#bad[@]}" "every bash script parses (bash -n)"

# The alias, function and path files have no shebang: a profile sources them.
FRAGMENTS=()
while IFS= read -r f; do
  FRAGMENTS+=("$f")
done < <(cd "$REPO_ROOT" && git ls-files 'defaults/.chezmoitemplates/*.sh' 'plugins/*.sh' 'benches/*.sh' | sort -u)

test_start "hygiene_fragments_parse"
bad=()
for f in ${FRAGMENTS[@]+"${FRAGMENTS[@]}"}; do
  bash -n "$REPO_ROOT/$f" 2>/dev/null || bad+=("$f")
done
((${#bad[@]})) && printf '    %s\n' ${bad[@]+"${bad[@]}"}
assert_equals "0" "${#bad[@]}" "every file a shell sources parses (${#FRAGMENTS[@]} files)"

test_start "hygiene_fragments_found"
assert_true '[[ ${#FRAGMENTS[@]} -gt 200 ]]' "and there are enough of them (${#FRAGMENTS[@]})"

test_start "hygiene_no_home_of_one_person"
named="$(cd "$REPO_ROOT" && git grep -nE '"/(home|Users)/[a-z]+' -- '*.sh' 'bin/*' 'defaults/dot_local/bin/*' ':!tests' ':!tools/ci')"
[[ -z "$named" ]] || printf '    %s\n' "$named"
assert_equals "" "$named" "no script names one person's home folder"

# nothing_matches <message> <git grep argument…>: no tracked line does, but for
# comments.
nothing_matches() {
  local message="$1" lines
  shift
  lines="$(cd "$REPO_ROOT" && git grep -nE "$@" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*(#|--)')"
  [[ -z "$lines" ]] || printf '    %s\n' "$lines"
  assert_equals "" "$lines" "$message"
}
SHARED='defaults/.chezmoitemplates/*.sh' NVIM='defaults/dot_config/nvim/*.lua'

test_start "hygiene_fragments_name_no_home_or_person"
nothing_matches "no alias or function file names a home folder" '/home/([a-km-z]|l[a-hj-z])|/Users/[a-z]' -- "$SHARED"
nothing_matches "or an email address" '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' -- "$SHARED" ':!*security*'

# chezmoi includes these as they are; only a .tmpl is rendered.
test_start "hygiene_fragments_hold_no_template"
nothing_matches "no alias or function file has a chezmoi directive" \
  '\{\{[^}]*\.(chezmoi|dotfiles|features)' -- "$SHARED"

test_start "hygiene_neovim_config_is_portable"
nothing_matches "no fixed home or Homebrew path" '/Users/|/home/|/opt/homebrew' -- "$NVIM"
nothing_matches "no package manager of one system" 'os\.execute.*(brew|apt|pacman)' -- "$NVIM"
nothing_matches "no vim.loop, which vim.uv replaced" 'vim\.loop' -- "$NVIM"

# grep -q leaves at its match. What still writes to it then dies of SIGPIPE,
# and under pipefail a match counts as none.
test_start "hygiene_no_pipe_into_a_quiet_grep"
nothing_matches "a question is asked with <<<, not through a pipe" \
  '^[^#]*[^|]\|[[:space:]]*(command[[:space:]]+)?grep[[:space:]]+(-[a-zA-Z]+[[:space:]]+)*(-[a-zA-Z]*q|--quiet)' \
  -- bin lib plugins scripts install install.sh defaults/dot_local/bin

test_start "hygiene_extensionless_shellcheck"
if command -v shellcheck >/dev/null 2>&1; then
  targets=()
  for f in ${SCRIPTS[@]+"${SCRIPTS[@]}"}; do
    [[ "$f" == *.sh ]] && continue
    IFS= read -r first <"$REPO_ROOT/$f" || first=""
    [[ "$first" == '#!/usr/bin/env bash' ]] && targets+=("$REPO_ROOT/$f")
  done
  out=$(shellcheck -x -S error -e SC1091,SC2030,SC2031 -f gcc ${targets[@]+"${targets[@]}"} 2>&1)
  [[ -n "$out" ]] && printf '    %s\n' "$out"
  assert_equals "" "$out" "extensionless bash executables are shellcheck-clean (${#targets[@]} files)"
else
  assert_true "true" "shellcheck not installed; CI installs it"
fi

echo "RESULTS:$((TESTS_PASSED + TESTS_FAILED)):$TESTS_PASSED:$TESTS_FAILED"

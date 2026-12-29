#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# `dot config check` end to end on a small copy of the tree (--fix rewrites it),
# with stub shellcheck/shfmt: shellcheck reports files containing BADSC,
# shfmt -l lists files containing BADFMT and -w deletes those lines.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

REAL_BASH="$(command -v bash)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
N=0

# The system tools minus shellcheck/shfmt, so a case that removes a stub
# really has no such tool (CI runners ship shellcheck in /usr/bin).
SYS="$WORK/sys"
mkdir -p "$SYS"
for _f in /usr/bin/* /bin/*; do
  case "${_f##*/}" in shellcheck | shfmt) continue ;; esac
  [[ -e "$SYS/${_f##*/}" ]] || ln -s "$_f" "$SYS/${_f##*/}"
done

# setup [SC] [FMT]: a fresh tree in $W/t and stubs in $W/stubs.
setup() {
  W="$WORK/c$((++N))"
  mkdir -p "$W/t/plugins/config/libexec" "$W/t/scripts/ops" "$W/t/defaults/dot_local/bin" "$W/t/lib" "$W/stubs"
  trace_copy "$REPO_ROOT/lib/dot" "$W/t/lib/dot"
  trace_copy "$REPO_ROOT/plugins/config/libexec/lint.sh" "$W/t/plugins/config/libexec/"
  echo defaults >"$W/t/.chezmoiroot"
  printf '#!/usr/bin/env bash\necho a\n' >"$W/t/scripts/ops/a.sh"
  printf '#!/usr/bin/env bash\necho b\n' >"$W/t/scripts/ops/b.sh"
  printf '#!/bin/sh\necho i\n' >"$W/t/install.sh"
  printf '#!/bin/bash\n' >"$W/t/defaults/dot_local/bin/executable_one"
  printf '#!/usr/bin/env python3\n' >"$W/t/defaults/dot_local/bin/executable_py"
  # A bundled plugin: its entry and libexec module are shell, its manifest is not.
  mkdir -p "$W/t/plugins/x/libexec"
  printf '#!/usr/bin/env bash\necho x\n' >"$W/t/plugins/x/dot-x"
  printf '#!/usr/bin/env bash\necho m\n' >"$W/t/plugins/x/libexec/m.sh"
  printf 'name = "x"\n' >"$W/t/plugins/x/dot-plugin.toml"
  local f
  for f in "$@"; do
    case "$f" in
      SC) echo BADSC >>"$W/t/scripts/ops/a.sh" ;;
      PLUGIN) echo BADSC >>"$W/t/plugins/x/libexec/m.sh" ;;
      FMT) echo BADFMT >>"$W/t/scripts/ops/b.sh" && echo BADFMT >>"$W/t/install.sh" ;;
    esac
  done
  cat >"$W/stubs/shellcheck" <<SH
#!$REAL_BASH
rc=0; for a in "\$@"; do [ -f "\$a" ] && grep -q BADSC "\$a" && echo "\$a:2:1: error: bad [SC1000]" && rc=1; done; exit \$rc
SH
  cat >"$W/stubs/shfmt" <<SH
#!$REAL_BASH
case " \$* " in *" -w "*) for a in "\$@"; do [ -f "\$a" ] && sed -i.bak '/BADFMT/d' "\$a" && rm -f "\$a.bak"; done; exit 0 ;; esac
for a in "\$@"; do [ -f "\$a" ] && grep -q BADFMT "\$a" && echo "\$a"; done; exit 0
SH
  chmod +x "$W/stubs/"*
}

# env -i would drop the coverage run's tracer as well: pass it on.
COV_ENV=()
for v in BASH_ENV PS4 COV_TRACE_FILE COV_ROOT; do
  [[ -z "${!v:-}" ]] || COV_ENV+=("$v=${!v}")
done

# lint ARGS...: the checkout's lint.sh; DOT_SDK, in the copy, makes that copy
# the tree it checks.
lint() {
  OUT="$(cd "$W" && env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$W" PATH="$W/stubs:$SYS" TERM=dumb NO_COLOR=1 \
    DOT_SDK="$W/t/lib/dot" "$REAL_BASH" "$REPO_ROOT/plugins/config/libexec/lint.sh" "$@" </dev/null 2>&1)"
  RC=$?
}
has() { if [[ "$OUT" == *"$1"* ]]; then echo yes; else echo no; fi; }

test_start "lint_clean_tree_passes"
setup
lint --check
assert_equals "0:yes:yes" "$RC:$(has 'All checks passed'):$(has 'Files scanned                       7')" \
  "two scripts, install.sh, one shell executable (python skipped) and three plugin files (the manifest skipped), all clean"
assert_equals "no:no" "$(has 'ShellCheck errors'):$(has 'Formatting issues')" "and no count of errors when there are none"

test_start "lint_check_fails_on_shellcheck_errors"
setup SC
lint --check
assert_equals "1:yes" "$RC:$(has '1 file(s) with errors')" "check mode exits 1"

test_start "lint_checks_the_bundled_plugins"
# The plugins' modules left scripts/ (P2.1); they are still checked.
setup PLUGIN
lint --check
assert_equals "1:yes" "$RC:$(has '1 file(s) with errors')" "a plugin module with an error fails the check"

test_start "lint_default_mode_reports_but_passes"
lint
assert_equals "0:yes" "$RC:$(has 'ShellCheck errors')" "the default mode reports without failing"

test_start "lint_check_fails_on_format_errors"
setup FMT
lint -c
assert_equals "1:yes" "$RC:$(has '2 file(s) need formatting')" "two files need formatting"
assert_equals "yes:yes" "$(has '      scripts/ops/b.sh'):$(has '      install.sh')" "each is named, from the top of the tree"
assert_equals "yes" "$(has 'dot config check --fix')" "and so is the command that formats them"

test_start "lint_fix_reformats_and_counts"
lint --fix
assert_equals "0:yes:no" "$RC:$(has '2 file(s) reformatted'):$(grep -rq BADFMT "$W/t" && echo yes || echo no)" \
  "both files fixed, nothing left"

test_start "lint_fix_with_nothing_to_do"
lint -f
assert_contains "All files already formatted" "$OUT" "a second fix finds nothing"

test_start "lint_without_shfmt_skips_it_and_still_summarises"
setup FMT
rm "$W/stubs/shfmt"
lint --check
assert_equals "1:yes:yes:yes" "$RC:$(has 'shfmt                               not installed, skipping'):$(has 'Files scanned'):$(has 'Not everything was checked')" \
  "without shfmt the rest is still checked, but a check of half is no pass"
lint
assert_equals "0" "$RC" "the default mode only reports"

test_start "lint_without_shellcheck_skips_it"
setup SC
rm "$W/stubs/shellcheck"
lint --check
assert_equals "1:yes:yes" "$RC:$(has 'shellcheck                          not installed'):$(has 'Not everything was checked')" "nor is one without shellcheck"

test_start "lint_fix_without_shfmt_fails"
setup FMT
rm "$W/stubs/shfmt"
lint --fix
assert_equals "1:yes" "$RC:$(has 'cannot auto-fix')" "--fix needs shfmt"

test_start "lint_through_the_dispatcher"
setup SC
lint lint --check
assert_equals "1:yes" "$RC:$(has '1 file(s) with errors')" "the command's own name is not a mode"

test_start "lint_with_nothing_to_check"
W="$WORK/empty"
mkdir -p "$W/t/lib" "$W/stubs"
trace_copy "$REPO_ROOT/lib/dot" "$W/t/lib/dot"
lint --check
assert_equals "0:yes" "$RC:$(has 'No shell scripts found to lint')" "an empty tree is not a failure"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

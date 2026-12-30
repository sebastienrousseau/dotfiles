#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: behavioural
#
# A workflow step that checks every file or every commit must fail when their
# list breaks off. Each step runs twice on a repository with one fault: with
# the real tool, which finds it, and with one that leaves it out and stops
# with an error. The checks in tools/ci: test_checks_need_the_full_list.sh.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/step-list.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
STEP_DIR="$WORK/step"
mkdir -p "$STEP_DIR" "$WORK/repo" "$WORK/half" "$WORK/tools"

# The repository: a script that does not parse and a Dockerfile, both named
# zz-bad, and a commit without a sign-off between two that have one.
cd "$WORK/repo" || exit 1
commit() { git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm "$@"; }
git init -q
echo 'echo ok' >good.sh
echo 'FROM scratch' >Dockerfile
git add -A
commit base -m 'Signed-off-by: t <t@example.invalid>'
BASE="$(git rev-parse HEAD)"
echo 'if then' >zz-bad.sh
echo 'FROM zz-bad' >Dockerfile.zz-bad
git add -A
commit 'no sign-off'
UNSIGNED="$(git rev-parse HEAD)"
echo 'echo more' >>good.sh
git add -A
commit last -m 'Signed-off-by: t <t@example.invalid>'

# git and find that leave the fault out of a list, then stop. Each ends at
# once if it should ever start itself.
for tool in git find; do
  cat >"${WORK:?}/half/$tool" <<SH
#!/bin/sh
[ -z "\${IN_STUB:-}" ] || exit 99
case "$tool \$1" in "git ls-files" | "git rev-list" | "find "*) ;; *) exec "$(type -P "$tool")" "\$@" ;; esac
export IN_STUB=1
"$(type -P "$tool")" "\$@" | grep -v -e zz-bad -e $UNSIGNED
exit 2
SH
  chmod +x "${WORK:?}/half/$tool"
done
# Stand-ins for shellcheck and docker (hadolint): they fault what is named zz-bad.
printf '#!/bin/sh\ncase "$*" in *zz-bad*) exit 1 ;; esac\n' >"$WORK/tools/shellcheck"
printf '#!/bin/sh\n! grep -q zz-bad\n' >"$WORK/tools/docker"
chmod +x "${WORK:?}/tools/shellcheck" "${WORK:?}/tools/docker"
REAL_PATH="$PATH"

# needs_all WORKFLOW JOB STEP [VAR=value...]: the case above.
needs_all() {
  local file="$REPO_ROOT/.github/workflows/$1"
  shift
  test_start "$(tr 'A-Z ' 'a-z_' <<<"$2")"
  PATH="$WORK/tools:$REAL_PATH"
  workflow_step "$file" "$@"
  assert_equals "1" "$RC" "the fault is found: $OUT"
  PATH="$WORK/half:$PATH"
  workflow_step "$file" "$@"
  assert_equals "2" "$RC" "a list that breaks off is not a pass: $OUT"
  PATH="$REAL_PATH"
}

needs_all dco.yml dco "Verify every commit is signed off" BASE_SHA="$BASE" HEAD_SHA="$(git rev-parse HEAD)"
needs_all reusable-shell-lint.yml shell-lint "ShellCheck" inputs.include_tests=true \
  inputs.shellcheck_severity=warning inputs.shellcheck_excludes=SC1091 inputs.fail_on_shellcheck=true
needs_all cross-platform-test.yml cross-platform-test "Validate shell script syntax"
needs_all compliance-guard.yml dockerfile-lint "Run Hadolint"

print_summary

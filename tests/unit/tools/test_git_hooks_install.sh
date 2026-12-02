#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# scripts/git-hooks/install.sh actually installing hooks.
#
# The script copies three hooks into <repo>/.git/hooks, where <repo> is
# derived from its own location. Running it from the checkout would rewrite
# the developer's live hooks, so no suite had ever run it past its first
# line. It is run here from a fixture repository instead: the script is
# symlinked in, so `dirname "${BASH_SOURCE[0]}"/../..` lands on the fixture
# and every write goes there.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

INSTALLER="$REPO_ROOT/scripts/git-hooks/install.sh"

# Not removed on exit: the coverage aggregator resolves the symlinked script
# after the whole sweep has finished, and a deleted fixture would resolve to
# nothing. The path is fixed and rebuilt on the next run.
FX="${TMPDIR:-/tmp}"
FX="${FX%/}/dot-cov-fixtures/git-hooks-install"
rm -rf "$FX"
mkdir -p "$FX/scripts/git-hooks" "$FX/.git/hooks"
ln -s "$INSTALLER" "$FX/scripts/git-hooks/install.sh"
for hook in pre-commit pre-push; do
  printf '#!/bin/sh\n# fixture %s hook\nexit 0\n' "$hook" >"$FX/scripts/git-hooks/$hook"
done

cov_setup_sandbox
trap cov_teardown_sandbox EXIT

test_start "git_hooks_install_installs_every_hook"
rc=0
out="$(cd "$FX" && "${BASH:-bash}" scripts/git-hooks/install.sh 2>&1)" || rc=$?
assert_equals "0" "$rc" "installing into a clean repository should exit 0"
assert_file_exists "$FX/.git/hooks/pre-commit" "pre-commit should be installed"
assert_file_exists "$FX/.git/hooks/pre-push" "pre-push should be installed"

test_start "git_hooks_install_reports_what_it_installed"
assert_contains "Installed pre-commit hook" "$out" "pre-commit should be reported"
assert_contains "Installed pre-push hook" "$out" "pre-push should be reported"

test_start "git_hooks_install_removes_the_retired_branding_hook"
printf '#!/usr/bin/env bash\n# Appends the EUXIS branding signature to every commit message.\n' \
  >"$FX/.git/hooks/prepare-commit-msg"
out="$(cd "$FX" && "${BASH:-bash}" scripts/git-hooks/install.sh 2>&1)"
assert_file_not_exists "$FX/.git/hooks/prepare-commit-msg" "the old branding hook is removed"
assert_contains "Removed the retired branding prepare-commit-msg hook" "$out" "and the removal is reported"

test_start "git_hooks_install_keeps_any_other_prepare_commit_msg"
printf '#!/bin/sh\n# a hook of my own\nexit 0\n' >"$FX/.git/hooks/prepare-commit-msg"
(cd "$FX" && "${BASH:-bash}" scripts/git-hooks/install.sh >/dev/null 2>&1)
assert_file_exists "$FX/.git/hooks/prepare-commit-msg" "a hook the installer did not write is left alone"
rm -f "$FX/.git/hooks/prepare-commit-msg"

test_start "git_hooks_install_makes_the_hooks_executable"
assert_true "[[ -x '$FX/.git/hooks/pre-commit' ]]" \
  "an installed hook git cannot execute is not installed"

test_start "git_hooks_install_is_idempotent"
rc=0
(cd "$FX" && "${BASH:-bash}" scripts/git-hooks/install.sh >/dev/null 2>&1) || rc=$?
assert_equals "0" "$rc" "re-running over existing hooks should still exit 0"

# The coverage sweep ran this installer with --help, no argument and an
# invalid flag, from the checkout: it ignored its arguments and rewrote the
# live .git/hooks on every suite run (every pre-push), replacing a
# `pre-commit install` and with it the pre-commit framework's hooks.
plant() { printf '#!/bin/sh\n# MARKER\n' >"$FX/.git/hooks/pre-commit"; }
planted() { grep -q MARKER "$FX/.git/hooks/pre-commit" && echo kept || echo overwritten; }

test_start "git_hooks_install_help_writes_nothing"
plant
rc=0
out="$(cd "$FX" && "${BASH:-bash}" scripts/git-hooks/install.sh --help 2>&1)" || rc=$?
assert_equals "0|kept" "$rc|$(planted)" "--help prints usage and installs nothing"
assert_contains "Usage" "$out" "and shows the usage"

test_start "git_hooks_install_rejects_an_unknown_argument"
plant
rc=0
(cd "$FX" && "${BASH:-bash}" scripts/git-hooks/install.sh --bogus >/dev/null 2>&1) || rc=$?
assert_equals "2|kept" "$rc|$(planted)" "an unknown argument fails and installs nothing"

test_start "git_hooks_install_is_never_exercised_by_the_coverage_sweep"
plant
cov_exercise_script "$FX/scripts/git-hooks/install.sh" >/dev/null 2>&1
assert_equals "kept" "$(planted)" "the sweep leaves the hooks alone"

print_summary

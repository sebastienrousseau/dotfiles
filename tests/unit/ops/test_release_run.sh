#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# scripts/ops/release.sh from start to end on a fixture repository, with a
# stub git: the preflight checks that stop a release, what a dry run says,
# and what a real one writes, commits, tags and pushes, in which order.
# test_release_steps.sh covers the lock and the push question.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/fake_root.sh"

RELEASE="$REPO_ROOT/scripts/ops/release.sh"
WORK="$(mktemp -d -t dot-release-run.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
FIX="$WORK/repo"
STUBS="$WORK/stubs"
CALLS="$WORK/calls"
fake_root_init "$REPO_ROOT" "$FIX" "$STUBS"
mkdir -p "$FIX/scripts/ops" "$FIX/tools/ci" "$FIX/defaults" "$WORK/run"

# git logs each call and answers from the environment.
cat >"$STUBS/git" <<EOF
#!/usr/bin/env bash
printf 'git %s\n' "\$*" >>"$CALLS"
case "\$1 \${2:-}" in
  "status --porcelain") printf '%s' "\${DIRTY:-}" ;;
  "branch --show-current") echo "\${BRANCH:-main}" ;;
  "rev-list --count") echo "\${BEHIND:-0}" ;;
  "rev-list -n") echo 0ldc0mm1t ;;
  "show-ref --verify") [[ "\${TAG_EXISTS:-0}" == 1 ]] ;;
esac
EOF
printf '#!/bin/sh\nexit 0\n' >"$STUBS/flock"
# The collaborators log their arguments; FAIL names the one that fails.
for step in scripts/version-sync.sh scripts/release-preflight tools/ci/verify-release-tag.sh; do
  cat >"$FIX/$step" <<EOF
#!/usr/bin/env bash
printf '%s %s\n' "${step##*/}" "\$*" >>"$CALLS"
[[ "\${FAIL:-}" != "${step##*/}" ]]
EOF
done
chmod +x "$STUBS/git" "$STUBS/flock" "$FIX/scripts/version-sync.sh" "$FIX/tools/ci/verify-release-tag.sh"

# reset: version 1.2.3 and a changelog that ends with it.
reset() {
  printf '[data]\ndotfiles_version = "1.2.3"\n' >"$FIX/defaults/.chezmoidata.toml"
  printf '# Changelog\n\n## [1.2.3] - 2026-01-01\n\n- Old.\n\n[1.2.3]: https://example.invalid/old\n' >"$FIX/CHANGELOG.md"
}

# release ANSWERS [ARGS...]: run it with ANSWERS on stdin and the stubs'
# variables from the environment; sets OUT, RC and LOG.
release() {
  local answers="$1"
  shift
  : >"$CALLS"
  RC=0
  OUT="$(printf '%b' "$answers" | PATH="$STUBS:$PATH" NO_COLOR=1 HOME="$WORK/home" \
    XDG_STATE_HOME="$WORK/state" XDG_RUNTIME_DIR="$WORK/run" bash "$RELEASE" "$@" 2>&1)" || RC=$?
  LOG="$(cat "$CALLS")"
}
wrote_nothing() {
  assert_not_contains "git commit" "$LOG" "nothing is committed"
  assert_not_contains "git push" "$LOG" "nothing is pushed"
}

reset
test_start "help_shows_the_next_versions"
release "" --help
assert_equals "0" "$RC" "exits 0"
assert_contains "Increment patch version (1.2.3 → 1.2.4)" "$OUT" "the next patch"
assert_contains "Increment minor version (1.2.3 → 1.3.0)" "$OUT" "the next minor"
if [[ "$OUT" != *"1.2.3 → 1.2.4"* ]]; then
  # The script does not look in the fixture: the runs below would edit the
  # checkout.
  print_summary
  exit 1
fi

test_start "dry_run_changes_nothing"
before="$(cat "$FIX/CHANGELOG.md")"
release "" --dry-run
assert_equals "0" "$RC" "exits 0"
assert_contains "Next:     v1.2.4 (patch)" "$OUT" "patch is the default"
assert_contains "DRY-RUN MODE" "$OUT" "says it is a dry run"
assert_contains "Dry run complete" "$OUT" "and that it ended"
assert_not_contains "version-sync" "$LOG" "no version is written"
assert_equals "$before" "$(cat "$FIX/CHANGELOG.md")" "the changelog is unchanged"
wrote_nothing
release "" minor -n
assert_contains "Next:     v1.3.0 (minor)" "$OUT" "minor resets the patch number"

test_start "a_dirty_tree_stops_it"
DIRTY=" M file" release ""
assert_equals "1" "$RC" "exits 1"
assert_contains "Working tree is not clean" "$OUT" "says why"
wrote_nothing

test_start "a_branch_behind_origin_stops_it"
BEHIND=2 release ""
assert_equals "1" "$RC" "exits 1"
assert_contains "Branch is 2 commit(s) behind origin" "$OUT" "says why"
assert_contains "git fetch origin main --quiet" "$LOG" "after a fetch"
wrote_nothing

test_start "an_existing_tag_stops_it"
TAG_EXISTS=1 release ""
assert_equals "1" "$RC" "exits 1"
assert_contains "Tag v1.2.4 already exists at 0ldc0mm1t; release tags are immutable" "$OUT" "says why"
wrote_nothing

test_start "another_branch_needs_a_yes"
BRANCH=topic release "n\n" --dry-run
assert_equals "0" "$RC" "no exits 0"
assert_contains "On branch 'topic'" "$OUT" "names the branch"
assert_not_contains "Dry run complete" "$OUT" "and goes no further"
BRANCH=topic release "y\n" --dry-run
assert_contains "Dry run complete" "$OUT" "yes carries on"

test_start "a_version_that_is_not_one_stops_it"
printf '[data]\ndotfiles_version = "next"\n' >"$FIX/defaults/.chezmoidata.toml"
release ""
assert_equals "1" "$RC" "exits 1"
assert_contains "Invalid or missing canonical dotfiles_version: next" "$OUT" "names it"
wrote_nothing

# run_bash SNIPPET: source release.sh and run SNIPPET with the stubs.
run_bash() {
  : >"$CALLS"
  RC=0
  OUT="$(PATH="$STUBS:$PATH" NO_COLOR=1 bash -c 'source "$1" >/dev/null; eval "$2"' _ "$RELEASE" "$1" 2>&1)" || RC=$?
}
test_start "an_unknown_bump_type_is_refused"
run_bash 'bump_version 1.2.3 major'
assert_equals "1" "$RC" "exits 1"
assert_contains "Unknown bump type: major" "$OUT" "names it"

test_start "a_release"
reset
release "y\n"
assert_equals "0" "$RC" "exits 0"
assert_equals "version-sync.sh --force 1.2.4
release-preflight --require-untagged
git add -A
git commit -S -m chore(release): v1.2.4
git tag -s v1.2.4 -m dotfiles v1.2.4
verify-release-tag.sh --delete-on-failure v1.2.4 $FIX
git push origin main --follow-tags" \
  "$(grep -E '^(version|release|verify|git (add|commit|tag|push))' "$CALLS")" \
  "versions, checks, signed commit and tag, tag check, push"
assert_equals "# Changelog

## [1.2.4] - $(date +%Y-%m-%d)

### Changed

- Version bump to v1.2.4.

## [1.2.3] - 2026-01-01

- Old.

[1.2.4]: https://github.com/sebastienrousseau/dotfiles/compare/v1.2.3...v1.2.4
[1.2.3]: https://example.invalid/old" "$(cat "$FIX/CHANGELOG.md")" "the changelog gains a section and a link"
assert_contains "Release v1.2.4 complete" "$OUT" "says so"

test_start "a_release_with_bsd_sed"
reset
real_sed="$(type -P sed)"
# BSD sed: no --version, and -i takes a suffix argument.
cat >"$STUBS/sed" <<EOF
#!/usr/bin/env bash
case "\$1" in
  --version) exit 1 ;;
  -i)
    [[ -z "\$2" ]] || exit 1
    "$real_sed" "\$3" "\$4" >"$WORK/sed.out" && cat "$WORK/sed.out" >"\$4"
    ;;
  *) exec "$real_sed" "\$@" ;;
esac
EOF
chmod +x "$STUBS/sed"
release "n\n"
rm "$STUBS/sed"
assert_equals "0" "$RC" "exits 0"
assert_contains "## [1.2.4]" "$(cat "$FIX/CHANGELOG.md")" "the changelog is edited on macOS too"
assert_contains "Skipped push" "$OUT" "no pushes nothing"
assert_not_contains "git push" "$LOG" "as asked"

test_start "a_release_without_a_changelog"
reset
rm "$FIX/CHANGELOG.md"
release "n\n"
assert_equals "0" "$RC" "exits 0"
assert_contains "CHANGELOG.md not found, skipping" "$OUT" "says so"

test_start "a_failed_step_ends_the_release"
reset
FAIL=release-preflight release "y\n"
assert_equals "1" "$RC" "a failed identity check exits 1"
wrote_nothing
reset
FAIL=verify-release-tag.sh release "y\n"
assert_equals "1" "$RC" "a tag signed with the wrong key exits 1"
assert_not_contains "git push" "$LOG" "and is not pushed"
reset
FAIL=version-sync.sh release "y\n"
assert_equals "1" "$RC" "a failed version sync exits 1"
wrote_nothing
rm "$FIX/scripts/version-sync.sh"
release "y\n"
assert_equals "1" "$RC" "a missing version-sync.sh exits 1"
assert_contains "version-sync.sh not found" "$OUT" "and is named"
wrote_nothing

print_summary

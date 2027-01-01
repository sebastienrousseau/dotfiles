#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# Drives tools/release/publish-release.sh against a stand-in `gh` that keeps a
# release, its files and its workflow runs in a directory. No request leaves
# this machine. The order matters: a file added after publishing is refused by
# GitHub's immutable releases, and one added after the manifest is unsigned.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(mktemp -d -t dot-publish-release.XXXXXX)"
trap 'rm -rf "${WORK:?}"' EXIT
export STATE="$WORK/state" DOTFILES_RELEASE_POLL=0 DOTFILES_RELEASE_TIMEOUT=5
mkdir -p "${WORK:?}/bin"

cat >"${WORK:?}/bin/gh" <<'GH'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$STATE/calls"
args=" $* "
case "$1 $2" in
  "release view")
    [[ -f "$STATE/draft" ]] || exit 1
    case "$args" in
      *isDraft*) cat "$STATE/draft" ;;
      *isImmutable*) echo true ;;
      *) cat "$STATE/assets" ;;
    esac
    ;;
  "release create") echo true >"$STATE/draft" ;;
  "release edit") [[ "$args" != *--draft=false* ]] || echo false >"$STATE/draft" ;;
  "release download")
    [[ -f "$STATE/manifest" ]] || exit 1
    while [[ "$1" != --dir ]]; do shift; done
    cp "$STATE/manifest" "$2/ALL_SHA256SUMS"
    ;;
  "workflow run")
    n=$(($(cat "$STATE/last" 2>/dev/null || echo 0) + 1))
    echo "$n" >"$STATE/last"
    [[ -f "$STATE/stuck" ]] || echo "$3" >"$STATE/run.$n"
    ;;
  "run list")
    while [[ "$1" != --workflow ]]; do shift; done
    f="$(grep -lxF "$2" "$STATE"/run.* 2>/dev/null | sort | tail -1)"
    echo "${f##*.}" | grep . || echo 0
    ;;
  "run view")
    if [[ -f "$STATE/unreachable" ]]; then exit 1; fi
    if [[ -s "$STATE/busy" ]]; then
      sed 1d "$STATE/busy" >"$STATE/busy.new"
      mv "$STATE/busy.new" "$STATE/busy"
      echo "in_progress "
      exit 0
    fi
    wf="$(cat "$STATE/run.$3")"
    if [[ "$wf" == "$(cat "$STATE/fails" 2>/dev/null)" ]]; then echo "completed failure"; else echo "completed success"; fi
    ;;
esac
GH
# The checkers of the notes and of the list of programs have tests of their own.
cat >"${WORK:?}/bin/python3" <<'PYTHON'
#!/bin/sh
case "$1" in
  */pin-programs.py) [ "$2" = --release ] && [ ! -e "$STATE/unpinned" ] ;;
  */pin-parts.py) [ "$2" = --release ] && [ ! -e "$STATE/unpinned-part" ] ;;
  *) echo "notes $2" >>"$STATE/calls" ;;
esac
PYTHON
chmod +x "${WORK:?}/bin/gh" "${WORK:?}/bin/python3"
echo "notes" >"$WORK/notes.md"

# The script in a tree of its own: whether this checkout can be released
# today is not what is tested.
mkdir -p "$WORK/tree/tools/release" "$WORK/tree/proofs"
trace_copy "$REPO_ROOT/tools/release/publish-release.sh" "$WORK/tree/tools/release/"

fresh() { rm -rf "${STATE:?}" && mkdir -p "$STATE" && touch "$STATE/calls"; }
run() {
  PATH="$WORK/bin:$PATH" bash "$WORK/tree/tools/release/publish-release.sh" "$@" >"$WORK/out" 2>&1 </dev/null
}
called() { grep -c -- "$1" "$STATE/calls"; }
line() { grep -n -- "$1" "$STATE/calls" | head -1 | cut -d: -f1; }

test_start "fill_leaves_a_complete_draft"
fresh
run v1.2.3 "$WORK/notes.md"
assert_equals 0 "$?" "every workflow passes"
assert_equals 1 "$(called 'release create v1.2.3 .*--draft --verify-tag')" "the release starts as a draft of an existing tag"
assert_equals 3 "$(called 'workflow run .*--ref v1.2.3 -f release_tag=v1.2.3 -f dry_run=false')" "three workflows run on the tag, for real"
assert_equals true "$(cat "$STATE/draft")" "it is still a draft"
signed="$(line 'workflow run security-release.yml')"
assert_true "[[ $(line 'run view 1') -lt $signed && $(line 'run view 2') -lt $signed ]]" "signing starts once the files are there"

test_start "no_release_while_a_command_has_no_proof"
fresh
printf '# Commands without a proof.\ncommand: theme set\ncommand: tool set\n' >"$WORK/tree/proofs/OPEN.txt"
run v1.2.3 "$WORK/notes.md"
assert_equals 1 "$?" "refused"
assert_file_contains "$WORK/out" "2 commands have no proof of their own yet: proofs/OPEN.txt" "and says why"
assert_equals 0 "$(called 'release create')" "there is no draft"
echo true >"$STATE/draft"
run --publish v1.2.3
assert_equals 1 "$?" "a draft from before is not published either"
printf '# Commands without a proof.\n' >"$WORK/tree/proofs/OPEN.txt"
fresh
run v1.2.3 "$WORK/notes.md"
assert_equals 0 "$?" "an empty list is no obstacle"

test_start "no_release_before_the_programs_have_theirs"
fresh
touch "$STATE/unpinned"
run v1.2.3 "$WORK/notes.md"
assert_equals 1 "$?" "refused"
assert_file_contains "$WORK/out" "release the programs first" "and says what to do"
assert_equals 0 "$(called 'release create')" "there is no draft"
fresh
touch "$STATE/unpinned-part"
run v1.2.3 "$WORK/notes.md"
assert_equals 1 "$?" "nor before the parts have theirs"
assert_file_contains "$WORK/out" "release the parts first" "and says what to do"
fresh
run v1.2.3 "$WORK/notes.md"

test_start "fill_reuses_a_draft"
run v1.2.3 "$WORK/notes.md"
assert_equals 0 "$?" "a second run passes"
assert_equals 1 "$(called 'release create')" "and makes no second release"

test_start "fill_stops_at_a_failed_workflow"
fresh
echo manual-publish.yml >"$STATE/fails"
run v1.2.3 "$WORK/notes.md"
assert_equals 1 "$?" "a failed manual fails the command"
assert_file_contains "$WORK/out" "manual-publish.yml ended with 'failure' (run 2)" "and names the run"
assert_equals 0 "$(called 'workflow run security-release.yml')" "nothing is signed"

test_start "fill_waits_for_a_workflow_that_is_running"
fresh
printf '1\n2\n' >"$STATE/busy"
run v1.2.3 "$WORK/notes.md"
assert_equals 0 "$?" "it looks again until the run is done"
assert_equals 5 "$(called 'run view')" "two looks more than the three runs need"

test_start "fill_gives_up_on_a_workflow_that_never_ends"
fresh
touch "$STATE/unreachable"
DOTFILES_RELEASE_TIMEOUT=1 run v1.2.3 "$WORK/notes.md"
assert_equals 1 "$?" "the wait ends, and the command fails"
assert_file_contains "$WORK/out" "release-package-dot.yml did not finish in 1 s (run 1); the draft is not published" "and names the run"
assert_equals 0 "$(called 'workflow run security-release.yml')" "nothing is signed"

test_start "fill_gives_up_on_a_workflow_that_never_starts"
fresh
touch "$STATE/stuck"
run v1.2.3 "$WORK/notes.md" &
runner=$!
for _ in {1..300}; do kill -0 "$runner" 2>/dev/null && sleep 0.1 || break; done
kill "$runner" 2>/dev/null
wait "$runner"
assert_equals 1 "$?" "the wait ends, and the command fails"
assert_file_contains "$WORK/out" "release-package-dot.yml did not start" "and names the workflow"

test_start "publish_needs_every_file_in_the_manifest"
fresh
echo true >"$STATE/draft"
printf '%s\n' a.tar.gz late.zip ALL_SHA256SUMS ALL_SHA256SUMS.sig SHA256SUMS >"$STATE/assets"
run --publish v1.2.3
assert_equals 1 "$?" "no manifest, no release"
echo "00  a.tar.gz" >"$STATE/manifest"
run --publish v1.2.3
assert_equals 1 "$?" "a file the manifest does not list stops it"
assert_file_contains "$WORK/out" "not in the signed manifest: late.zip" "and is named"
assert_equals true "$(cat "$STATE/draft")" "the release is still a draft"

test_start "publish_makes_the_draft_public"
echo "00  late.zip" >>"$STATE/manifest"
run --publish v1.2.3
assert_equals 0 "$?" "a complete draft is published"
assert_equals false "$(cat "$STATE/draft")" "it is public"
assert_file_contains "$WORK/out" "Immutable: true" "and says whether it is locked"

test_start "a_published_release_is_left_alone"
run v1.2.3 "$WORK/notes.md"
assert_equals 1 "$?" "it is not refilled"
run --publish v1.2.3
assert_equals 1 "$?" "nor published twice"
assert_equals 0 "$(called 'workflow run')" "no workflow runs"

test_start "arguments_are_checked"
run 1.2.3 "$WORK/notes.md"
assert_equals 2 "$?" "a tag starts with v"
run v1.2.3 "$WORK/none.md"
assert_equals 1 "$?" "the notes must exist"
run v1.2.3
assert_equals 2 "$?" "both arguments are needed"
assert_file_contains "$WORK/out" "usage: publish-release.sh <tag> <notes-file> | --publish <tag>" "and the usage says so"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

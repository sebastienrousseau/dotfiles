#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# tools/ci/check-doc-facts.py: the documents pass, and each statement that was
# once wrong is found when a page says it again.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHECK="$REPO_ROOT/tools/ci/check-doc-facts.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-facts.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT

# facts ROOT: the check's exit code and what it says.
facts() {
  local out rc=0
  out="$(python3 "$CHECK" --root "$1" 2>&1)" || rc=$?
  printf '%s:%s' "$rc" "$out"
}

test_start "the_documents_say_what_is_true"
assert_contains "0:doc facts:" "$(facts "$REPO_ROOT")" "every rule holds for this repository"

test_start "git_pull_is_no_way_to_update"
# install.sh's own clone: one release, no branch.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
git init -q -b main "$WORK/up"
git -C "$WORK/up" commit -q --allow-empty -m one
git -C "$WORK/up" tag v1
git -c advice.detachedHead=false clone -q --depth 1 --branch v1 "file://$WORK/up" "$WORK/installed"
git -C "$WORK/up" commit -q --allow-empty -m two
git -C "$WORK/up" tag v2
before="$(git -C "$WORK/installed" rev-parse HEAD)"
git -C "$WORK/installed" pull >/dev/null 2>&1
assert_equals "$before" "$(git -C "$WORK/installed" rev-parse HEAD)" "the reason for the rule: nothing moves"
mkdir -p "$WORK/pull/docs/archive"
echo 'cd ~/.dotfiles && git pull' >"$WORK/pull/docs/UP.md"
printf '# Old\n\n%s\n\ncd ~/.dotfiles && git pull\n' \
  '> **Archived.** This page is kept as a record. It describes an earlier version and is not updated.' >"$WORK/pull/docs/archive/OLD.md"
assert_equals '1:docs/UP.md:1: `git pull` updates nothing on an installed copy: say `dot update`' \
  "$(facts "$WORK/pull")" "a current page is named, an archived one is not"

# says PAGE TEXT: what the check says of a repository with this one page.
says() {
  rm -rf "${WORK:?}/one"
  mkdir -p "$WORK/one/$(dirname "$1")" "$WORK/one/plugins/fleet/libexec/fleet"
  printf '  effective_cmd="${cmd:-dot config update && dot doctor}"\n' >"$WORK/one/plugins/fleet/libexec/fleet/apply.sh"
  # What the installer rule compares with.
  printf 'curl -fsSLo "$installer_dir/dotfiles-install.sh" https://x/v2/i.sh\n' >"$WORK/one/README.md"
  printf '%b' "$2" >"$WORK/one/$1"
  facts "$WORK/one"
}

test_start "each_statement_that_was_wrong_is_found"
assert_contains "docs/A.md:1: the login shell is not changed" "$(says docs/A.md 'Fish is the default login\nshell.\n')" "login shell"
assert_contains 'runs `dot config update && dot doctor`, not `dot sync`' \
  "$(says docs/A.md 'dot fleet apply # every host runs: dot sync\n')" "a comment about the fleet"
assert_contains 'not `dot sync`' "$(says docs/A.md '`dot fleet apply` runs `dot sync` everywhere\n')" "a sentence about it"
assert_contains "0:" "$(says docs/A.md 'dot fleet apply # every host runs: dot config update && dot doctor\n')" "the truth passes"
assert_contains "docs/A.md:3: cites a section of a roadmap" "$(says docs/A.md '# A\n\nper ROADMAP_2026 §6.9\n')" "an emptied roadmap"

test_start "a_page_that_starts_the_installer_says_how_to_get_it"
run='bash "$installer_dir/dotfiles-install.sh"\n'
assert_contains "does not say where it is downloaded" "$(says docs/A.md "$run")" "a variable from another page"
assert_contains "0:" "$(says docs/A.md "# step 1 of docs/guides/INSTALL.md first\n$run")" "a page that names the guide passes"
assert_contains "differ from README.md's" \
  "$(says docs/A.md "curl -fsSLo \"\$installer_dir/dotfiles-install.sh\" https://x/v1/i.sh\n$run")" "another release than README's"

test_start "an_archived_page_says_so"
assert_contains "docs/archive/P.md: under the title goes: > **Archived.**" "$(says docs/archive/P.md '# Plan\n\nCurrent state\n')" "no note"

test_start "the_contents_and_the_pages_agree"
mkdir -p "$WORK/toc/docs/archive"
printf 'sections:\n  - group: "G"\n    files:\n      - A.md\n      - gone.md\n' >"$WORK/toc/docs/_toc.yml"
echo '# A' | tee "$WORK/toc/docs/B.md" >"$WORK/toc/docs/A.md"
assert_equals "1:docs/_toc.yml: no such page: docs/gone.md
docs/B.md: not in docs/_toc.yml, so the site does not show it" "$(facts "$WORK/toc")" "both ways"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

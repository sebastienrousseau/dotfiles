#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034
# Behaviour of dot_local/bin/executable_corralctl-gitea-mirror.sh: the mirror
# tree must hold exactly the source forge's branches and tags plus the
# visibility and default branch corralctl reads, and sync must hand the
# converging to `corralctl sync --exact --verify` and succeed only on parity.
# Local bare repositories stand in for GitHub and Gitea, and stubs replace gh
# and corralctl, so nothing leaves the machine.
#
# AUTO-GENERATED: false (hand-written, do not regenerate)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

SCRIPT_FILE="$REPO_ROOT/defaults/dot_local/bin/executable_corralctl-gitea-mirror.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
SRC="$WORK/src/acme"
GITEA="$WORK/gitea/acme"
MIRROR="$WORK/mirror"
mkdir -p "$SRC" "$GITEA" "$WORK/stub"

# Every git call ignores the host's config: a global fetch.prune=true once
# masked a missing --prune in the script.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
_git() { git -c user.name=t -c user.email=t@t -c commit.gpgsign=false -c tag.gpgsign=false "$@"; }

# A source repo with main, a PR branch and a tag.
_mk_source() { # name
  local seed="$WORK/seed-$1"
  _git init -q -b main "$seed"
  _git -C "$seed" commit -q --allow-empty -m "c1 $1"
  _git -C "$seed" tag v1
  _git -C "$seed" branch pr-1
  _git clone -q --bare "$seed" "$SRC/$1.git"
}
_mk_source alpha
_mk_source beta

_mk_gitea() { _git init -q --bare "$GITEA/$1.git"; }

# gh prints the TSV the script's --jq would produce. corralctl logs its
# argv and environment token, then stands in for `sync --exact`: it
# force-pushes every mirror clone to its gitea copy. $WORK/corral-fails
# makes it fail without pushing; $WORK/corral-lies makes it claim success
# without pushing.
# For settings, gh serves GitHub's repositories and curl plays the Gitea API
# over $WORK/gitea.json, logging every change it is asked for.
cat >"$WORK/stub/gh" <<EOF
#!/usr/bin/env bash
case "\$*" in
  "repo list"*) cat "$WORK/list.tsv" ;;
  "api users/"*) cat "$WORK/owner-type" ;;
  *) echo "\$*" >>"$WORK/gh.log" && cat "$WORK/github.json" ;;
esac
EOF
echo User >"$WORK/owner-type"
echo '[]' >"$WORK/github.json"
echo '[]' >"$WORK/gitea.json"
cat >"$WORK/stub/curl" <<EOF
#!/usr/bin/env bash
cat >/dev/null # the token's config
[[ ! -f "$WORK/gitea-down" ]] || exit 7
while [[ \$# -gt 1 ]]; do
  case "\$1" in
    -X) method="\$2" && shift ;;
    -d) data="\$2" && shift ;;
  esac
  shift
done
if [[ "\$method" == GET ]]; then
  if [[ "\$1" == *page=1 ]]; then cat "$WORK/gitea.json"; else echo '[]'; fi
  exit 0
fi
echo "\$method \${1##*/repos/} \$data" >>"$WORK/curl.log"
[[ ! -f "$WORK/gitea-refuses" ]] || exit 22
EOF
cat >"$WORK/stub/corralctl" <<EOF
#!/usr/bin/env bash
echo "\$* token=\${GITEA_TOKEN:-}" >>"$WORK/corralctl.log"
[[ ! -f "$WORK/corral-fails" ]] || exit 1
[[ ! -f "$WORK/corral-lies" ]] || exit 0
for d in "\$2"/*/*/*/; do
  [[ -d "\$d.git" && -d "$GITEA/\$(basename "\$d").git" ]] || continue
  git -C "\$d" push -q --force --prune --atomic "$GITEA/\$(basename "\$d").git" \
    '+refs/heads/*:refs/heads/*' '+refs/tags/*:refs/tags/*' || exit 1
done
EOF
chmod +x "$WORK/stub"/*
_list() { printf '%s\n' "$@" | tr '|' '\t' >"$WORK/list.tsv"; }

_run() {
  PATH="$WORK/stub:$PATH" CORRAL_OWNER=acme CORRAL_MIRROR_DIR="$MIRROR" \
    CORRAL_SOURCE_URL="file://$WORK/src" CORRAL_GITEA_GIT_BASE="file://$WORK/gitea/" \
    CORRAL_RETRY_SLEEP=0 CORRAL_JOBS=2 GITEA_URL=http://gitea.test GITEA_TOKEN=test-token \
    bash "$SCRIPT_FILE" "$@" 2>&1
}
_refs() { git -C "$1" for-each-ref --format='%(objectname) %(refname)' refs/heads refs/tags | sort; }
_src_refs() { _refs "$SRC/$1.git"; }

# ── refresh ───────────────────────────────────────────────────────────────

test_start "mirror_refresh_copies_every_branch_and_tag"
_list "alpha|public|python|main" "beta|private|rust|main"
_run refresh >/dev/null
assert_equals "$(_src_refs alpha)" "$(_refs "$MIRROR/public/python/alpha")" "alpha mirrors main, pr-1 and v1"
assert_equals "$(_src_refs beta)" "$(_refs "$MIRROR/private/rust/beta")" "visibility and language set the path"

test_start "mirror_refresh_records_what_corralctl_reads"
assert_equals '{"visibility":"public"}' "$(jq -c . "$MIRROR/public/python/alpha/.git/corral-state.json")" \
  "GitHub's visibility is recorded where corralctl sync reads it"
assert_equals '{"visibility":"private"}' "$(jq -c . "$MIRROR/private/rust/beta/.git/corral-state.json")" \
  "a private repository is recorded private"
assert_equals "refs/remotes/origin/main" "$(git -C "$MIRROR/public/python/alpha" symbolic-ref refs/remotes/origin/HEAD)" \
  "GitHub's default branch is recorded as origin/HEAD"

test_start "mirror_refresh_follows_a_changed_default_and_keeps_state"
_git -C "$SRC/alpha.git" branch trunk main
jq '.last_synced_at = "2026-01-01T00:00:00Z"' "$MIRROR/public/python/alpha/.git/corral-state.json" >"$WORK/st"
mv "$WORK/st" "$MIRROR/public/python/alpha/.git/corral-state.json"
_list "alpha|public|python|trunk" "beta|private|rust|main"
_run refresh >/dev/null
assert_equals "refs/remotes/origin/trunk" "$(git -C "$MIRROR/public/python/alpha" symbolic-ref refs/remotes/origin/HEAD)" \
  "origin/HEAD follows GitHub's new default, which fetch alone never moves"
assert_equals "refs/heads/trunk" "$(git -C "$MIRROR/public/python/alpha" symbolic-ref HEAD)" \
  "so does HEAD, which would otherwise dangle once the old default is pruned"
assert_equals '{"last_synced_at":"2026-01-01T00:00:00Z","visibility":"public"}' \
  "$(jq -cS . "$MIRROR/public/python/alpha/.git/corral-state.json")" "fields corralctl wrote are kept"
_git -C "$SRC/alpha.git" branch -D trunk >/dev/null
_list "alpha|public|python|main" "beta|private|rust|main"

test_start "mirror_refresh_reports_a_record_it_cannot_write"
out="$(_run refresh)"
assert_false 'grep -q "(record)" <<<"$out"' "a written record is not reported as a failure"
mv "$MIRROR/private/rust/beta/.git/corral-state.json" "$WORK/state-saved"
mkdir "$MIRROR/private/rust/beta/.git/corral-state.json"
out="$(_run refresh)"
rc=$?
rmdir "$MIRROR/private/rust/beta/.git/corral-state.json"
mv "$WORK/state-saved" "$MIRROR/private/rust/beta/.git/corral-state.json"
assert_equals "0" "$rc" "one unwritable record does not fail the refresh"
assert_contains "FAIL  beta (record)" "$out" "the clone whose record failed is named"
assert_false 'grep -q "alpha (record)" <<<"$out"' "and only that one"

test_start "mirror_refresh_prunes_and_forces"
_git -C "$SRC/alpha.git" branch -D pr-1 >/dev/null
moved="$(_git -C "$SRC/alpha.git" commit-tree -m c2 -p main 'main^{tree}')"
_git -C "$SRC/alpha.git" update-ref refs/heads/main "$moved"
_git -C "$SRC/alpha.git" tag -f v1 "$moved" >/dev/null
_run refresh >/dev/null
assert_equals "$(_src_refs alpha)" "$(_refs "$MIRROR/public/python/alpha")" "deleted branch pruned, moved tag forced"

test_start "mirror_refresh_moves_on_language_change"
_list "alpha|public|go|main" "beta|private|rust|main"
out="$(_run refresh)"
assert_dir_exists "$MIRROR/public/go/alpha/.git" "repo follows its new primary language"
assert_dir_not_exists "$MIRROR/public/python/alpha" "old location is gone"
assert_contains "MOVE  alpha" "$out" "the move is reported"

test_start "mirror_refresh_drops_repos_gone_from_source"
_list "alpha|public|go|main"
out="$(_run refresh)"
assert_dir_not_exists "$MIRROR/private/rust/beta" "a repo no longer listed leaves the mirror tree"
assert_contains "GONE  beta" "$out" "the removal is reported"

test_start "mirror_refresh_refuses_empty_listing"
: >"$WORK/list.tsv"
_run refresh >/dev/null
assert_equals "1" "$?" "an empty listing fails"
assert_dir_exists "$MIRROR/public/go/alpha/.git" "and deletes nothing"

test_start "mirror_refresh_reports_clone_failure"
_list "alpha|public|go|main" "ghost|public|go|main"
out="$(_run refresh)"
assert_equals "0" "$?" "one unclonable repo does not fail the refresh"
assert_contains "FAIL  ghost (clone)" "$out" "the failed clone is named"
assert_dir_not_exists "$MIRROR/public/go/ghost" "and leaves no mirror entry"

test_start "mirror_refresh_reports_fetch_failure"
_list "alpha|public|go|main"
alpha_before="$(_refs "$MIRROR/public/go/alpha")"
mv "$SRC/alpha.git" "$WORK/alpha-away.git"
out="$(_run refresh)"
rc=$?
mv "$WORK/alpha-away.git" "$SRC/alpha.git"
assert_equals "0" "$rc" "an unreachable source does not fail the refresh"
assert_contains "FAIL  alpha (fetch)" "$out" "the failed fetch is named"
assert_equals "$alpha_before" "$(_refs "$MIRROR/public/go/alpha")" "and the mirror keeps its refs"

# ── sync ──────────────────────────────────────────────────────────────────

# Gitea's alpha has drifted: main has diverged and there is a Gitea-only tag.
_mk_gitea alpha
c1="$(git -C "$SRC/alpha.git" rev-parse "$moved^")"
old_main="$(_git -C "$SRC/alpha.git" commit-tree -m gitea-only "$c1^{tree}")"
_git -C "$SRC/alpha.git" push -q "$GITEA/alpha.git" "$old_main:refs/heads/main" "$old_main:refs/tags/gitea-only"
_list "alpha|public|go|main"

test_start "mirror_sync_hands_converging_to_corralctl_exact_verify"
out="$(_run sync)"
rc=$?
assert_equals "0" "$rc" "sync succeeds once gitea matches"
assert_equals "$(_src_refs alpha)" "$(_refs "$GITEA/alpha.git")" "gitea holds exactly GitHub's branches and tags"
assert_equals "sync $MIRROR --to gitea@http://gitea.test --exact --verify --concurrency 4 token=test-token" \
  "$(cat "$WORK/corralctl.log")" "corralctl forces, verifies, and gets the token from the environment"
assert_contains "verify: 1 identical, 0 different" "$out" "the independent hash check confirms parity"

test_start "mirror_sync_is_idempotent"
: >"$WORK/corralctl.log"
_run sync >/dev/null
assert_equals "0" "$?" "a second sync succeeds"
assert_equals "1" "$(grep -c "" "$WORK/corralctl.log")" "with one corralctl run"

test_start "mirror_verify_reports_parity"
: >"$WORK/corralctl.log"
out="$(_run verify)"
assert_equals "0" "$?" "verify succeeds on parity"
assert_contains "verify: 1 identical, 0 different" "$out" "and counts the identical repository"
assert_equals "" "$(cat "$WORK/corralctl.log")" "without running corralctl"

test_start "mirror_sync_fails_and_retries_when_corralctl_fails"
: >"$WORK/corralctl.log"
touch "$WORK/corral-fails"
out="$(_run sync)"
rc=$?
rm -f "$WORK/corral-fails"
assert_equals "1" "$rc" "a corralctl failure fails the sync; it is no longer swallowed"
assert_equals "3" "$(grep -c "" "$WORK/corralctl.log")" "after three attempts"
assert_contains "NOTICE: attempt 2 left gitea short of GitHub" "$out" "each retry is announced"

test_start "mirror_sync_fails_when_corralctl_claims_parity_falsely"
git -C "$GITEA/alpha.git" update-ref refs/tags/gitea-extra "$old_main"
touch "$WORK/corral-lies"
out="$(_run sync)"
rc=$?
rm -f "$WORK/corral-lies"
assert_equals "1" "$rc" "the hash check catches a difference corralctl did not"
assert_contains "DIFF  alpha" "$out" "and names it"
_run sync >/dev/null

test_start "mirror_verify_requires_refresh_first"
mv "$MIRROR/.github-repos.tsv" "$WORK/list-away.tsv"
out="$(_run verify)"
rc=$?
mv "$WORK/list-away.tsv" "$MIRROR/.github-repos.tsv"
assert_equals "1" "$rc" "verify fails without a repository list"
assert_contains "no repository list; run refresh first" "$out" "and says what to run"

test_start "mirror_verify_never_counts_an_unreadable_copy_identical"
_list "alpha|public|go|main" "beta|private|rust|main"
_run refresh >/dev/null # beta is back on GitHub but has no Gitea repo
out="$(_run verify)"
assert_equals "1" "$?" "verify fails while a repository cannot be read"
assert_contains "DIFF  beta" "$out" "and names it"

# ── settings ──────────────────────────────────────────────────────────────

# alpha is archived and described on GitHub, beta matches already, and
# "extra" exists on Gitea alone.
cat >"$WORK/github.json" <<'EOF'
[{"name":"alpha","archived":true,"description":"A","homepage":"https://a.test","has_issues":true,"has_wiki":false,"topics":["go","cli"],"owner":{"login":"acme"}},
 {"name":"beta","archived":false,"description":null,"homepage":null,"has_issues":true,"has_wiki":true,"topics":[],"owner":{"login":"acme"}},
 {"name":"other","archived":true,"owner":{"login":"someone-else"}}]
EOF
cat >"$WORK/gitea.json" <<'EOF'
[{"name":"alpha","archived":false,"description":"","website":"","has_issues":true,"has_wiki":true,"topics":null},
 {"name":"beta","archived":false,"description":"","website":"","has_issues":true,"has_wiki":true,"topics":[]},
 {"name":"extra","archived":true,"description":"","website":"","has_issues":true,"has_wiki":true,"topics":[]}]
EOF
alpha_changes='PUT acme/alpha/topics {"topics":["cli","go"]}
PATCH acme/alpha {"archived":true,"description":"A","website":"https://a.test","has_issues":true,"has_wiki":false}'

test_start "mirror_settings_copies_only_what_differs"
out="$(_run settings)"
assert_equals "0" "$?" "settings succeeds"
assert_equals "$alpha_changes" "$(cat "$WORK/curl.log")" "alpha gets its topics, then the rest; beta and extra are left alone"
assert_contains "settings: 1 changed, 0 failed" "$out" "and the change is counted"

test_start "mirror_settings_lists_an_organisation_as_one"
echo Organization >"$WORK/owner-type"
_run settings >/dev/null
assert_contains "orgs/acme/repos" "$(tail -1 "$WORK/gh.log")" "an organisation is listed through its own endpoint"
echo User >"$WORK/owner-type"

test_start "mirror_settings_reports_a_refused_change"
touch "$WORK/gitea-refuses"
out="$(_run settings)"
rc=$?
rm "$WORK/gitea-refuses"
assert_equals "1" "$rc" "a refused change fails settings"
assert_contains "FAIL  alpha (settings)" "$out" "and is named"

test_start "mirror_settings_fails_when_a_listing_fails"
touch "$WORK/gitea-down"
out="$(_run settings)"
rc=$?
rm "$WORK/gitea-down"
assert_equals "1" "$rc" "an unreadable gitea is a failure, not zero differences"
assert_contains "could not compare settings" "$out" "and says so"
echo 'not json' >"$WORK/github.json.bad" && mv "$WORK/github.json" "$WORK/github.json.ok" && mv "$WORK/github.json.bad" "$WORK/github.json"
_run settings >/dev/null
assert_equals "1" "$?" "so is an unreadable GitHub"
mv "$WORK/github.json.ok" "$WORK/github.json"

test_start "mirror_sync_lifts_the_archived_flag_and_puts_it_back"
_list "alpha|public|go|main"
jq 'map(if .name == "alpha" then .archived = true else . end)' \
  "$WORK/gitea.json" >"$WORK/gitea.json.new"
mv "$WORK/gitea.json.new" "$WORK/gitea.json"
: >"$WORK/curl.log"
: >"$WORK/corralctl.log"
_run sync >/dev/null
assert_equals "0" "$?" "sync succeeds"
assert_equals 'PATCH acme/alpha {"archived":false}' "$(head -1 "$WORK/curl.log")" "alpha is unarchived before the push"
assert_equals "$alpha_changes" "$(tail -n +2 "$WORK/curl.log")" "and archived again after it; extra is never touched"

test_start "mirror_sync_puts_flags_back_when_the_push_fails"
: >"$WORK/curl.log"
touch "$WORK/corral-fails"
_run sync >/dev/null
rc=$?
rm "$WORK/corral-fails"
assert_equals "1" "$rc" "the failure is kept"
assert_equals "$alpha_changes" "$(tail -n +2 "$WORK/curl.log")" "and the flags are still restored"

test_start "mirror_sync_pushes_nothing_when_flags_cannot_be_lifted"
: >"$WORK/corralctl.log"
touch "$WORK/gitea-down"
_run sync >/dev/null
rc=$?
rm "$WORK/gitea-down"
assert_equals "1" "$rc" "sync fails"
assert_equals "" "$(cat "$WORK/corralctl.log")" "without running corralctl"

test_start "mirror_sync_names_an_explicit_gitea_owner"
: >"$WORK/corralctl.log"
CORRAL_GITEA_OWNER=acme _run sync >/dev/null
assert_contains "--to gitea:acme@http://gitea.test" "$(cat "$WORK/corralctl.log")" "an organisation is named to corralctl"

test_start "mirror_rejects_unknown_command"
_run bogus >/dev/null
assert_equals "2" "$?" "usage error exits 2"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Execution (deep-branch) tests for version-sync.sh.
#
# Unlike test_version_sync.sh (which only greps the source), this file
# actually RUNS version-sync.sh against a throwaway sandbox project tree,
# exercising arg parsing, canonical_version, validate_version,
# find_version_files, verify_version_consistency (both branches), and the
# chezmoidata sync write path — the paths issue #954 flags as the biggest
# measurable coverage gap.
#
# Writes are confined to the sandbox: version-sync's own coverage guard
# forces --dry-run when DOTFILES_COV_TMPDIR is set, and we opt the sandbox
# back into real writes with DOTFILES_ALLOW_COVERAGE_WRITES=1.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"
source "$SCRIPT_DIR/../../framework/mocks.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

VERSION_FILE="$REPO_ROOT/scripts/version-sync.sh"

SANDBOX="$(mktemp -d -t vsync-exec.XXXXXX)"
cov_setup_sandbox

# The portable-fallback cases below need a PATH carrying neither rg nor jq.
#
# `/usr/bin:/bin` is not that PATH: macOS 26 ships /usr/bin/jq, so the jq arms
# stayed selected and the sed/grep fallbacks were never reached. It also swaps
# `bash` for /bin/bash 3.2, which has no BASH_XTRACEFD — its xtrace goes to
# stderr, where run_vs's capture swallows it, and the run contributes no
# coverage at all.
#
# So the portable PATH is built explicitly: the bash this suite is already
# running under, plus symlinks to exactly the tools version-sync shells out
# to. Anything absent from this list is invisible to the script, which is the
# point.
PORTABLE_BIN="$SANDBOX/portable-bin"
mkdir -p "$PORTABLE_BIN"
ln -sf "${BASH:-$(command -v bash)}" "$PORTABLE_BIN/bash"
for _tool in sed grep egrep find sort head tail cut tr wc awk uniq \
  mktemp cp mv rm cat cmp diff basename dirname date chmod mkdir stat \
  tput uname id printf env sh; do
  _resolved="$(command -v "$_tool" 2>/dev/null || true)"
  [[ -n "$_resolved" ]] && ln -sf "$_resolved" "$PORTABLE_BIN/$_tool"
done
unset _tool _resolved
PORTABLE_PATH="$PORTABLE_BIN"
trap 'rm -rf "$SANDBOX"; cov_teardown_sandbox' EXIT

CHEZMOIDATA="$SANDBOX/defaults/.chezmoidata.toml"

# build_sandbox <pkg_version> <readme_version> <chezmoidata_version>
#
# version-sync.sh derives PROJECT_ROOT from its own directory, so the whole
# fake project hangs off $SANDBOX. Two deliberate asymmetries:
#
#   * The script itself is SYMLINKED, not copied. `dirname "${BASH_SOURCE[0]}"`
#     does not follow the link, so PROJECT_ROOT is still the sandbox and every
#     write stays inside it — but the xtrace records now name the real file,
#     so this suite's branch coverage is attributed to scripts/version-sync.sh
#     instead of being thrown away with the copy.
#   * lib/ is a real copy, because lib/dot/bento.sh is one of the script_files
#     version-sync rewrites in place. Symlinking that tree WOULD mutate the
#     checkout; the assertion in case 8 guards the distinction.
build_sandbox() {
  local pkg="$1" readme="$2" cmd="$3"
  rm -rf "${SANDBOX:?}/scripts" "${SANDBOX:?}/defaults" "${SANDBOX:?}/lib" \
    "${SANDBOX:?}/README.md" "${SANDBOX:?}/package.json" "${SANDBOX:?}/docs" \
    "${SANDBOX:?}/.well-known" "${SANDBOX:?}/share"
  mkdir -p "$SANDBOX/scripts" "$SANDBOX/defaults" \
    "$SANDBOX/docs/reference" "$SANDBOX/docs/archive" "$SANDBOX/docs/operations" \
    "$SANDBOX/docs/manual" "$SANDBOX/.well-known/mcp"
  ln -s "$VERSION_FILE" "$SANDBOX/scripts/version-sync.sh"
  trace_copy "$REPO_ROOT/lib" "$SANDBOX/lib"
  trace_copy "$REPO_ROOT/install.sh" "$SANDBOX/install.sh"
  printf '{\n  "version": "%s"\n}\n' "$pkg" >"$SANDBOX/package.json"
  printf 'dotfiles_version = "%s"\nprevious_dotfiles_version = "0.0.0"\n' "$cmd" >"$CHEZMOIDATA"
  cat >"$SANDBOX/README.md" <<EOF
# Demo

![Version](https://img.shields.io/badge/Version-v$readme-blue)
[release](https://github.com/example/dotfiles/releases/tag/v$readme)
[site](https://example.invalid/dotfiles/v$readme/)
echo "0000000000000000000000000000000000000000000000000000000000000000  \$installer_dir/dotfiles-install.sh" | sha256sum -c -
EOF
  # The two install pages carry README's download lines.
  mkdir -p "$SANDBOX/docs/guides" "$SANDBOX/docs/manual/02-tutorials"
  { echo "https://x/releases/download/v$readme/dotfiles-install-$readme.sh" && tail -n 1 "$SANDBOX/README.md"; } | tee "$SANDBOX/docs/guides/INSTALL.md" \
    >"$SANDBOX/docs/manual/02-tutorials/01-first-install.md"
  cat >"$SANDBOX/docs/reference/FEATURES.md" <<EOF
# Features

**Dotfiles Version**: $readme
Version: v$readme
Dotfiles Version: v$readme
Version \`v$readme\`
(v$readme)
/v$readme/
dotfiles:$readme
notes — v$readme
MILESTONE v0.0.1 stays historical
EOF
  # The one file version-sync gives its own `case` arm besides README and the
  # audit hook. Its only version stamp is the one that arm rewrites.
  printf '# Intro\n\nThe %s v%s tree.\n' "\`.dotfiles\`" "$readme" \
    >"$SANDBOX/docs/manual/00-introduction.md"
  printf 'Copyright test\n' >"$SANDBOX/docs/COPYRIGHT"
  printf '# Milestone\n\nVersion: v0.0.1\n' >"$SANDBOX/docs/archive/MILESTONE_v0.0.1.md"
  printf '# Excluded\n\nVersion: v0.0.1\n' >"$SANDBOX/docs/operations/VERSION_SYNC.md"
  # Machine-readable discovery cards: JSON, so they are reached by the
  # card_files loop rather than by the markdown scan.
  printf '{\n  "name": "dot",\n  "version": "%s"\n}\n' "$cmd" \
    >"$SANDBOX/.well-known/mcp/server-card.json"
  printf '{\n  "name": "dot",\n  "version": "%s"\n}\n' "$cmd" \
    >"$SANDBOX/.well-known/agent-card.json"
  # A script_files entry with no version stamp at all, so the "nothing to
  # change here" arm of that loop is exercised alongside the rewriting one.
  printf '# dot\n' >"$SANDBOX/llms.txt"
  mkdir -p "$SANDBOX/scripts/git-hooks" "$SANDBOX/bin" "$SANDBOX/dot_local/bin"
  printf 'echo "v%s standards maintained"\n' "$cmd" >"$SANDBOX/scripts/git-hooks/pre-commit-audit.sh"
  printf 'VERSION="v%s"\n' "$cmd" >"$SANDBOX/bin/dot"
  printf 'VERSION="v%s"\n' "$cmd" >"$SANDBOX/dot_local/bin/executable_tour"
  printf 'DOTFILES_VERSION="%s"\n' "$cmd" >"$SANDBOX/install.sh"
}

# Run the sandboxed script; captures VS_OUT / VS_RC. Set ALLOW_W=1 to permit
# real writes inside the sandbox (otherwise the coverage guard forces dry-run).
#
# Invoked from inside $SANDBOX by its RELATIVE path. That is what makes this
# suite measurable: the coverage aggregator resolves a relative trace source
# against the repo root, so `scripts/version-sync.sh` is attributed to the
# real file. An absolute $SANDBOX path would only resolve while the sandbox
# still exists — and the EXIT trap deletes it long before aggregation runs.
run_vs() {
  VS_OUT="$(
    cd "$SANDBOX" &&
      DOTFILES_ALLOW_COVERAGE_WRITES="${ALLOW_W:-0}" \
        bash scripts/version-sync.sh "$@" 2>&1
  )"
  VS_RC=$?
  return 0
}

# 1. --help exits 0 and prints the usage banner
build_sandbox "9.9.9" "9.9.9" "9.9.9"
test_start "version_sync_exec_help"
run_vs --help
assert_equals "0" "$VS_RC" "--help exits 0"
assert_contains "USAGE" "$VS_OUT" "--help prints the usage banner"

# 2. Unknown flag is rejected (exit 1)
test_start "version_sync_exec_unknown_flag"
run_vs --definitely-not-a-flag
assert_equals "1" "$VS_RC" "unknown option exits 1"

# 3. Invalid version argument is rejected by validate_version (exit 1)
test_start "version_sync_exec_invalid_version"
run_vs "1.2"
assert_equals "1" "$VS_RC" "malformed semver is rejected"

# 4. --verify detects a markdown mismatch (README v0.0.1 vs canonical 9.9.9)
build_sandbox "9.9.9" "0.0.1" "9.9.9"
test_start "version_sync_exec_verify_mismatch"
run_vs --verify
assert_equals "1" "$VS_RC" "--verify fails on version mismatch"

# 5. --verify passes when everything already agrees (all 0.0.1)
build_sandbox "0.0.1" "0.0.1" "0.0.1"
test_start "version_sync_exec_verify_consistent"
run_vs --verify
assert_equals "0" "$VS_RC" "--verify passes when versions are consistent"

# 6. --force with sandbox writes enabled regenerates package/docs from the
# canonical manifest.
build_sandbox "0.0.1" "0.0.1" "9.9.9"
test_start "version_sync_exec_force_rewrites"
ALLOW_W=1 run_vs --force --no-backup
assert_file_contains "$SANDBOX/package.json" '"version": "9.9.9"' \
  "--force generates package.json from the canonical dotfiles_version"
assert_file_contains "$SANDBOX/README.md" "Version-v9.9.9" \
  "--force generates documentation from the canonical dotfiles_version"

build_sandbox "0.0.1" "0.0.1" "9.9.9"
test_start "version_sync_exec_leaves_the_record_of_an_audit_alone"
mkdir -p "$SANDBOX/docs"
echo 'Version: v0.0.1' | tee "$SANDBOX/docs/GOLD-STANDARD-AUDIT.md" >"$SANDBOX/docs/OTHER.md"
mkdir -p "$SANDBOX/tmp"
TMPDIR="$SANDBOX/tmp" ALLOW_W=1 run_vs --force --no-backup
assert_file_contains "$SANDBOX/docs/GOLD-STANDARD-AUDIT.md" "v0.0.1" "it says what was seen then"
assert_file_contains "$SANDBOX/docs/OTHER.md" "v9.9.9" "while the same line elsewhere follows the release"
assert_equals "" "$(ls -A "$SANDBOX/tmp")" "and no temporary file stays behind"

# 7. --dry-run makes no changes
build_sandbox "9.9.9" "9.9.9" "0.0.1"
test_start "version_sync_exec_dry_run_no_write"
ALLOW_W=1 run_vs --dry-run
assert_file_contains "$CHEZMOIDATA" 'dotfiles_version = "0.0.1"' \
  "--dry-run leaves files untouched"

# 8. Coverage-visible branch run: full write path, generic replacements,
# script-file sync, no-backup path, and post-write verification. Keep stderr
# visible so the xtrace coverage runner can attribute sourced and child-script
# lines; stdout is enough to discard normal command output.
build_sandbox "0.0.1" "0.0.1" "8.8.8"
test_start "version_sync_exec_branch_visible_write"
live_bento_before="$(shasum -a 256 "$REPO_ROOT/lib/dot/bento.sh" | awk '{print $1}')"
(
  cd "$SANDBOX" || exit 1
  DOTFILES_ALLOW_COVERAGE_WRITES=1 bash scripts/version-sync.sh --force --no-backup 9.9.9 >/dev/null
)
assert_file_contains "$SANDBOX/README.md" "Version-v9.9.9" \
  "write path updates README badge"
expected_ihash="$(sha256sum "$SANDBOX/install.sh" 2>/dev/null | awk '{print $1}')"
[[ -n "$expected_ihash" ]] || expected_ihash="$(shasum -a 256 "$SANDBOX/install.sh" 2>/dev/null | awk '{print $1}')"
assert_file_contains "$SANDBOX/README.md" "$expected_ihash" \
  "write path updates installer sha256 in README"
for page in docs/guides/INSTALL.md docs/manual/02-tutorials/01-first-install.md; do
  assert_file_contains "$SANDBOX/$page" "$expected_ihash" "write path updates installer sha256 in $page"
done
assert_file_contains "$CHEZMOIDATA" 'previous_dotfiles_version = "8.8.8"' \
  "write path advances previous_dotfiles_version"
assert_file_contains "$SANDBOX/docs/reference/FEATURES.md" "dotfiles:9.9.9" \
  "write path updates generic docs"
live_bento_after="$(shasum -a 256 "$REPO_ROOT/lib/dot/bento.sh" | awk '{print $1}')"
assert_equals "$live_bento_before" "$live_bento_after" \
  "sandboxed version sync must not mutate the live checkout"
assert_file_contains "$SANDBOX/scripts/git-hooks/pre-commit-audit.sh" "v9.9.9 standards maintained" \
  "write path updates pre-commit audit banner"

# 8b. Between releases the README digest stays on the published installer.
# Once v9.9.9 is tagged, a later fix to install.sh must not move the digest
# users check the v9.9.9 download against: it is install.sh at the tag, as
# scripts/verify-release-versions expects, not install.sh in the tree.
# The coverage sandbox shadows git with a stub; this case needs real tags.
REAL_GIT_PATH="${PATH//"$DOTFILES_COV_TMPDIR/bin:"/}"
build_sandbox "9.9.9" "9.9.9" "9.9.9"
test_start "version_sync_exec_installer_hash_follows_the_tag"
(
  cd "$SANDBOX" || exit 1
  export PATH="$REAL_GIT_PATH"
  git init -q -b main . &&
    git add install.sh &&
    git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false \
      -c core.hooksPath=/dev/null commit -q -m release &&
    git -c tag.gpgsign=false tag v9.9.9
  printf '# a fix after the release\n' >>install.sh
)
tagged_ihash="$(PATH="$REAL_GIT_PATH" git -C "$SANDBOX" show v9.9.9:install.sh | shasum -a 256 | awk '{print $1}')"
tree_ihash="$(shasum -a 256 "$SANDBOX/install.sh" | awk '{print $1}')"
(
  cd "$SANDBOX" || exit 1
  PATH="$REAL_GIT_PATH" DOTFILES_ALLOW_COVERAGE_WRITES=1 bash scripts/version-sync.sh --force --no-backup 9.9.9 >/dev/null
)
assert_file_contains "$SANDBOX/README.md" "$tagged_ihash  \$installer_dir/dotfiles-install.sh" \
  "the digest is install.sh at the v9.9.9 tag"
assert_output_not_contains "$tree_ihash" "cat '$SANDBOX/README.md'"
rm -rf "${SANDBOX:?}/.git"
trace_copy "$REPO_ROOT/install.sh" "$SANDBOX/install.sh"

# 8c. A shallow clone without the tag cannot know the installer digest, and
# version-sync used to leave the old one in the README without a word: the
# v0.2.556 release commit, made in a shallow clone, documented v0.2.555's
# installer, and CI's Sync Versions had to correct it. It now refuses to
# write anything and says how to get a clone that can.
build_sandbox "9.9.9" "1.0.0" "9.9.9"
test_start "version_sync_exec_refuses_a_shallow_clone"
real_git() { PATH="$REAL_GIT_PATH" git -C "$SANDBOX" "$@"; }
real_git init -q -b main &&
  real_git add -A &&
  real_git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false \
    -c core.hooksPath=/dev/null commit -q -m base &&
  real_git rev-parse HEAD >"$SANDBOX/.git/shallow"
readme_before="$(cat "$SANDBOX/README.md")"
VS_OUT="$(cd "$SANDBOX" && PATH="$REAL_GIT_PATH" DOTFILES_ALLOW_COVERAGE_WRITES=1 \
  bash scripts/version-sync.sh --force --no-backup 9.9.9 2>&1)" && VS_RC=0 || VS_RC=$?
assert_equals "1" "$VS_RC" "a shallow clone without the tag fails"
assert_contains "git fetch --unshallow --tags" "$VS_OUT" "and names the fix"
assert_equals "$readme_before" "$(cat "$SANDBOX/README.md")" "the README is left as it was"
rm -rf "${SANDBOX:?}/.git"

# 9. Coverage-visible fallback discovery: remove rg/jq from PATH so
# find_version_files takes the portable find/grep path.
build_sandbox "7.7.7" "0.0.1" "0.0.1"
test_start "version_sync_exec_branch_visible_portable_fallbacks"
(
  cd "$SANDBOX" || exit 1
  PATH="$PORTABLE_PATH" DOTFILES_ALLOW_COVERAGE_WRITES=1 \
    bash scripts/version-sync.sh --dry-run 7.7.7 >/dev/null
)
assert_file_contains "$CHEZMOIDATA" 'dotfiles_version = "0.0.1"' \
  "portable fallback dry-run leaves files untouched"

# 10. Backup enabled. The default is --backup, and every case above opted out
# with --no-backup, so the branch that actually calls create_backup had never
# been taken. The backup lands in $SANDBOX/.version-sync-backup.
build_sandbox "6.6.6" "0.0.1" "0.0.1"
test_start "version_sync_exec_backup_is_created"
ALLOW_W=1 run_vs --force
assert_equals "0" "$VS_RC" "a backed-up sync should still succeed"
assert_dir_exists "$SANDBOX/.version-sync-backup" \
  "the default --backup path should create the backup directory"

# Two files share a basename (README.md at the root and under docs/); both
# must be backed up, each under its own path.
build_sandbox "6.6.6" "0.0.1" "0.0.1"
printf '# Docs\n\nVersion: v0.0.1\n' >"$SANDBOX/docs/README.md"
test_start "version_sync_exec_backup_keeps_same_named_files_apart"
ALLOW_W=1 run_vs --force
assert_equals "0:1:1" \
  "$VS_RC:$(find "$SANDBOX/.version-sync-backup" -maxdepth 1 -name 'README.md.*.backup' | wc -l | tr -d ' '):$(find "$SANDBOX/.version-sync-backup/docs" -maxdepth 1 -name 'README.md.*.backup' 2>/dev/null | wc -l | tr -d ' ')" \
  "root and docs/ README.md each get their own backup"
test_start "version_sync_exec_backup_reports_the_count_it_wrote"
backups_written="$(find "$SANDBOX/.version-sync-backup" -name '*.backup' -type f | wc -l | tr -d ' ')"
assert_contains "Backed up $backups_written files" "$VS_OUT" "the summary counts every backup"
assert_not_equals "0" "$backups_written" "and there is something to count"
test_start "version_sync_exec_backup_replaces_the_last_one"
: >"$SANDBOX/.version-sync-backup/of-the-last-release.backup"
ALLOW_W=1 run_vs 6.6.7
assert_equals "0" "$VS_RC" "the next release syncs too"
assert_file_not_exists "$SANDBOX/.version-sync-backup/of-the-last-release.backup" "no copy of an earlier release stays"
assert_file_contains "$(find "$SANDBOX/.version-sync-backup/docs" -name 'README.md.*.backup')" "v0.0.1" \
  "and the copy is the file as it was"

# 11. Write path with neither rg nor jq on PATH: package.json is rewritten by
# sed instead of jq, and the markdown scan uses find+grep.
build_sandbox "5.5.5" "0.0.1" "0.0.1"
test_start "version_sync_exec_portable_write_path"
(
  cd "$SANDBOX" || exit 1
  PATH="$PORTABLE_PATH" DOTFILES_ALLOW_COVERAGE_WRITES=1 \
    bash scripts/version-sync.sh --force --no-backup 5.5.4 >/dev/null
)
assert_file_contains "$SANDBOX/package.json" '"version": "5.5.4"' \
  "the sed fallback should rewrite package.json when jq is absent"
assert_file_contains "$CHEZMOIDATA" 'dotfiles_version = "5.5.4"' \
  "the portable write path should still sync chezmoidata"

# 12. Post-write verification catches a reference the rewrite could not reach.
#
# docs/manual/00-introduction.md gets a `case` arm of its own, which rewrites
# only its "`.dotfiles` vX.Y.Z" stamp. A second, differently shaped stamp in
# the same file is therefore left behind by the sync and then found by the
# verification pass — which is exactly the failure mode that pass exists for.
build_sandbox "0.0.1" "0.0.1" "4.4.4"
printf '\nSee (v0.0.2).\n' >>"$SANDBOX/docs/manual/00-introduction.md"
test_start "version_sync_exec_post_write_verification_failure"
ALLOW_W=1 run_vs --force --no-backup
assert_equals "1" "$VS_RC" "a sync that leaves a stale reference must fail"
assert_contains "failed verification" "$VS_OUT" \
  "the failure should name the verification step"

# 13. A project with no version references at all exits cleanly rather than
# falling through to the rewrite machinery.
test_start "version_sync_exec_no_version_files"
EMPTY="$SANDBOX/empty"
rm -rf "$EMPTY"
mkdir -p "$EMPTY/scripts" "$EMPTY/lib"
ln -s "$VERSION_FILE" "$EMPTY/scripts/version-sync.sh"
# lib/dot only: the sibling lib/ trees carry their own READMEs, which would
# make this "empty" project not empty.
trace_copy "$REPO_ROOT/lib/dot" "$EMPTY/lib/dot"
printf '{\n  "version": "3.3.3"\n}\n' >"$EMPTY/package.json"
mkdir -p "$EMPTY/defaults"
printf 'dotfiles_version = "3.3.3"\n' >"$EMPTY/defaults/.chezmoidata.toml"
VS_RC=0
VS_OUT="$(
  cd "$EMPTY" &&
    DOTFILES_ALLOW_COVERAGE_WRITES=0 bash scripts/version-sync.sh 2>&1
)" || VS_RC=$?
assert_equals "0" "$VS_RC" "an empty project should exit 0"
assert_contains "No files with version references" "$VS_OUT" \
  "the empty-project path should say why it did nothing"

# 14. The canonical manifest is read without jq or another TOML dependency.
build_sandbox "0.0.1" "0.0.1" "2.2.2"
test_start "version_sync_exec_reads_canonical_version_without_jq"
VS_RC=0
VS_OUT="$(
  cd "$SANDBOX" &&
    PATH="$PORTABLE_PATH" DOTFILES_ALLOW_COVERAGE_WRITES=0 \
      bash scripts/version-sync.sh --dry-run 2>&1
)" || VS_RC=$?
assert_equals "0" "$VS_RC" "the canonical version should be read cleanly"
assert_contains "canonical dotfiles_version: 2.2.2" "$VS_OUT" \
  "the canonical version should be recovered without a TOML dependency"

# 15. Canonical manifest missing entirely.
test_start "version_sync_exec_requires_canonical_manifest"
build_sandbox "1.1.1" "0.0.1" "0.0.1"
rm -f "$CHEZMOIDATA"
run_vs
assert_equals "1" "$VS_RC" "a missing canonical manifest should exit 1"
assert_contains "Canonical version manifest not found" "$VS_OUT" "the failure should say so"
assert_not_contains "Invalid version format" "$VS_OUT" "and the run stops there"

# 16. Canonical manifest present but carrying no usable version.
test_start "version_sync_exec_rejects_an_unreadable_canonical_version"
build_sandbox "1.1.1" "0.0.1" "0.0.1"
printf 'profile = "demo"\n' >"$CHEZMOIDATA"
run_vs
assert_equals "1" "$VS_RC" "a canonical manifest with no version should exit 1"
assert_contains "Could not extract dotfiles_version" "$VS_OUT" "the failure should say so"
# The run stops there: an empty version reaching validate_version would add a
# second, misleading "Invalid version format" error.
assert_output_not_contains "Invalid version format" "printf '%s' \"\$VS_OUT\""

# 17. --backup is also spelled -b, and asking for it explicitly is a
# different arm of the option parser from letting it default.
build_sandbox "7.1.1" "0.0.1" "0.0.1"
test_start "version_sync_exec_explicit_backup_flag"
ALLOW_W=1 run_vs -b --force
assert_equals "0" "$VS_RC" "-b should be accepted"
assert_dir_exists "$SANDBOX/.version-sync-backup" \
  "-b should create the backup directory"

# 18. Generated package metadata is required once synchronization reaches the
# write phase; silently omitting it would produce an incomplete release.
build_sandbox "1.1.1" "0.0.1" "1.1.1"
rm -f "$SANDBOX/package.json"
test_start "version_sync_exec_requires_generated_package_surface"
ALLOW_W=1 run_vs --force --no-backup
assert_equals "1" "$VS_RC" "a missing package.json should exit 1"
assert_contains "package.json not found" "$VS_OUT" "the failure should say so"

# 19. The summaries count what was scanned: --verify's "checked N files" and
# the sync's "out of N processed" both equal the files the scan found.
build_sandbox "5.5.5" "5.5.5" "5.5.5"
test_start "version_sync_exec_summaries_count_the_scanned_files"
run_vs --dry-run
found="$(sed -nE 's/.*Found ([0-9]+) files with version references.*/\1/p' <<<"$VS_OUT")"
assert_not_empty "$found" "the scan should report how many files it found"
assert_contains "out of $found processed" "$VS_OUT" \
  "the sync summary should count every scanned file"
assert_contains "Dry run complete" "$VS_OUT" "--dry-run says that it wrote nothing"
run_vs --verify
assert_contains "(checked $found files)" "$VS_OUT" \
  "--verify should count every scanned file"

printf 'RESULTS:%s:%s:%s\n' "$TESTS_RUN" "$TESTS_PASSED" "$TESTS_FAILED"

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# `dot cli verify` compares an installed module with the archive the index
# vouches for (plugins/cli/libexec/registry/registry-verify.sh). The modules are
# the published ones, installed into a sandbox home from a local index.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v jq >/dev/null 2>&1 || ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: jq or chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-registry-verify.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
COV_ENV=()
for v in BASH_ENV PS4 COV_TRACE_FILE COV_ROOT; do
  [[ -z "${!v:-}" ]] || COV_ENV+=("$v=${!v}")
done
H="$WORK/home"
mkdir -p "$H"
cp -R "$REPO_ROOT/docs/registry/modules" "$WORK/archives"

# index FILTER: publish the index, changed by a jq FILTER, with local archives.
index() {
  jq --arg d "file://$WORK/archives" '.modules[].archive_url |= ($d + "/" + (split("/") | last)) | '"$1" \
    "$REPO_ROOT/docs/registry.json" >"$WORK/index.json"
  rm -rf "${H:?}/.cache"
}
cli() {
  RC=0
  OUT="$(env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$H" PATH="$PATH" NO_COLOR=1 TERM=dumb TMPDIR="$WORK" \
    DOTFILES_REGISTRY_URL="file://$WORK/index.json" DOTFILES_REGISTRY_UNSIGNED=1 \
    bash "$REPO_ROOT/bin/dot" cli "$@" 2>&1 </dev/null)" || RC=$?
}
PROGRAM="$H/.local/bin/dot-claude-statusline"

test_start "nothing_installed"
index .
cli verify
assert_equals "0" "$RC" "is fine"
assert_contains "no modules installed" "$OUT" "and says so"
cli verify claude-statusline
assert_equals "1" "$RC" "a module that is not installed is an error"
assert_contains "not installed: claude-statusline" "$OUT" "that names it"

cli install claude-statusline --yes
cli install ai-policy-pack --yes
version="$(jq -r .version "$H/.local/share/dotfiles/modules/claude-statusline/installed.json")"

test_start "installed_modules_are_what_was_published"
cli verify
assert_equals "0" "$RC" "both pass: $OUT"
assert_contains "v$version is what was published" "$OUT" "and it says so"
assert_contains "ai-policy-pack" "$OUT" "for each"

test_start "a_changed_file_is_found"
cp "$PROGRAM" "$WORK/program"
echo "# more" >>"$PROGRAM"
cli verify claude-statusline
assert_equals "1" "$RC" "a changed program fails"
assert_contains "changed or missing: ~/.local/bin/dot-claude-statusline" "$OUT" "by name"
rm "$PROGRAM"
cli verify
assert_equals "1" "$RC" "and so does a missing one, among all modules"
cp "$WORK/program" "$PROGRAM"

test_start "a_changed_copy_is_found"
kept="$H/.local/share/dotfiles/modules/claude-statusline/$version"
echo x >"$kept/extra"
cli verify claude-statusline
assert_equals "1" "$RC" "a file added to the copy dot kept"
assert_contains "the copy dot kept is not what was published" "$OUT" "is reported"
rm "$kept/extra"

test_start "a_replaced_archive_is_found"
echo x >>"$WORK/archives/claude-statusline-$version.tar.gz"
cli verify claude-statusline
assert_equals "1" "$RC" "an archive that is not the one the index names"
assert_contains "SHA-256 mismatch" "$OUT" "is reported"
cp "$REPO_ROOT/docs/registry/modules/claude-statusline-$version.tar.gz" "$WORK/archives/"

test_start "a_version_the_index_no_longer_lists"
index '(.modules[] | select(.name == "claude-statusline")).version = "99.0.0"'
cli verify claude-statusline
assert_equals "0" "$RC" "is checked against the record of its install"
assert_contains "which is not signed" "$OUT" "and says what that is worth"
index 'del(.modules[] | select(.name == "claude-statusline"))'
cli verify claude-statusline
assert_equals "1" "$RC" "a module withdrawn from the index fails"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

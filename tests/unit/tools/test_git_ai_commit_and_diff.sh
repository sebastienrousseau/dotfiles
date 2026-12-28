#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# git-ai-commit and git-ai-diff in a real repository, with a provider that
# answers from a file: what gets committed, what each refusal exits with, and
# that the message being edited is private.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

BIN="$REPO_ROOT/defaults/dot_local/bin"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/git-ai.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$WORK/home/.gitconfig" TMPDIR="$WORK/tmp"
unset GIT_AI_PROVIDER
mkdir -p "$HOME" "$WORK/stubs" "$WORK/tmp" "$WORK/repo"
git config --global user.name t
git config --global user.email t@example.org
git config --global commit.gpgsign false
export PATH="$WORK/stubs:$PATH"
REPO="$WORK/repo"
git -C "$REPO" init -q

cat >"$WORK/stubs/claude" <<'EOF'
#!/bin/sh
cat >"$HOME/asked"
cat "$HOME/answer"
EOF
cat >"$WORK/stubs/editor" <<'EOF'
#!/bin/sh
ls -l "$1" | cut -c1-10 >"$HOME/mode"
echo "fix: edited by hand" >"$1"
EOF
chmod +x "${WORK:?}/stubs/claude" "${WORK:?}/stubs/editor"
printf '```\nfeat: from the provider\n\n- a detail\n```\n' >"$HOME/answer"

# ai COMMAND KEYS ARGS...: run it in the repository, KEYS typed at its prompt.
ai() {
  local command="$1" keys="$2"
  shift 2
  RC=0
  OUT="$(cd "$REPO" && printf '%s' "$keys" | bash "$BIN/executable_$command" "$@" 2>&1)" || RC=$?
}
commits() { git -C "$REPO" log --format=%s 2>/dev/null | tr '\n' ';'; }
change() { echo "$1" >>"$REPO/f" && git -C "$REPO" add f; }

test_start "commit_uses_the_answer"
change one
ai git-ai-commit y --provider claude
assert_equals "0" "$RC" "it commits: $OUT"
assert_equals "feat: from the provider;" "$(commits)" "without the code fence"
assert_contains "- a detail" "$(git -C "$REPO" log -1 --format=%B)" "with the details"
assert_contains "+one" "$(cat "$HOME/asked")" "the provider was sent the staged change"
assert_equals "" "$(ls "$WORK/tmp")" "and nothing is left behind"

test_start "commit_declined"
change two
ai git-ai-commit n --provider claude
assert_equals "0 feat: from the provider;" "$RC $(commits)" "a no commits nothing"
assert_contains "Commit cancelled" "$OUT" "and says so"

test_start "commit_edited"
EDITOR=editor ai git-ai-commit y --provider claude --edit
assert_equals "0 fix: edited by hand;feat: from the provider;" "$RC $(commits)" "commits what the editor saved"
assert_equals "-rw-------" "$(cat "$HOME/mode")" "from a file only its owner can read"
assert_equals "" "$(ls "$WORK/tmp")" "which is gone afterwards"
change three
rm -f "$HOME/mode"
EDITOR=editor ai git-ai-commit n --provider claude
assert_file_not_exists "$HOME/mode" "without --edit no editor opens"
git -C "$REPO" commit -qm three

test_start "commit_refuses"
ai git-ai-commit y --provider claude
assert_equals "1" "$RC" "nothing staged exits 1"
assert_contains "No staged changes" "$OUT" "and says so"
ai git-ai-commit y --bogus
assert_equals "1" "$RC" "an unknown option exits 1"
assert_contains "Unknown option: --bogus" "$OUT" "and is named"
change four
ai git-ai-commit y --provider nobody
assert_equals "1" "$RC" "an unknown provider exits 1"
assert_contains "Unknown provider: nobody" "$OUT" "and is named"
printf '\n' >"$HOME/answer"
ai git-ai-commit y --provider claude
assert_equals "1" "$RC" "an empty answer exits 1"
assert_contains "Failed to generate" "$OUT" "and says so"
assert_contains "three;" "$(commits)" "none of them commits"
assert_not_contains "four" "$(git -C "$REPO" show HEAD:f)" "the change stays staged"

test_start "diff_reviews"
echo "Looks fine." >"$HOME/answer"
ai git-ai-diff "" --provider claude
assert_equals "0" "$RC" "it reviews: $OUT"
assert_contains "Looks fine." "$OUT" "and prints the answer"
assert_contains "+four" "$(cat "$HOME/asked")" "the provider was sent the change"
echo unstaged >>"$REPO/f"
ai git-ai-diff "" --provider claude --staged
assert_contains "staged changes" "$OUT" "--staged says what it reviews"
assert_not_contains "+unstaged" "$(cat "$HOME/asked")" "and sends only that"
ai git-ai-diff "" --provider claude
assert_contains "+unstaged" "$(cat "$HOME/asked")" "without it everything is sent"
git -C "$REPO" checkout -q -- f
git -C "$REPO" commit -qm four
ai git-ai-diff "" --provider claude
assert_equals "0" "$RC" "no change is not an error"
assert_contains "No changes to review" "$OUT" "and says so"

test_start "diff_refuses"
ai git-ai-diff "" --bogus
assert_equals "1" "$RC" "an unknown option exits 1"
assert_contains "Unknown option: --bogus" "$OUT" "and is named"
echo five >>"$REPO/f"
ai git-ai-diff "" --provider nobody
assert_equals "1" "$RC" "an unknown provider exits 1"
assert_contains "Unknown provider: nobody" "$OUT" "and is named"
: >"$HOME/answer"
ai git-ai-diff "" --provider claude
assert_equals "1" "$RC" "an empty answer exits 1"
assert_contains "Failed to analyze" "$OUT" "and says so"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

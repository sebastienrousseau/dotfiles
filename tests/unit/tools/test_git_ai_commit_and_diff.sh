#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# git-ai-commit and git-ai-diff in a real repository, with a provider that
# answers from a file: what gets committed, what each refusal exits with, how
# each provider is found and asked, and that the message being edited is private.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

BIN="$REPO_ROOT/defaults/dot_local/bin"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/git-ai.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$WORK/home/.gitconfig" TMPDIR="$WORK/tmp"
unset GIT_AI_PROVIDER OLLAMA_MODEL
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
before="$(commits)"
EDITOR="cp /dev/null" ai git-ai-commit y --provider claude --edit
assert_equals "1 $before" "$RC $(commits)" "an emptied message is a failure and commits nothing"
assert_contains "the message is empty" "$OUT" "which it says"
rm -f "$HOME/mode"
EDITOR=editor ai git-ai-commit n --provider claude
assert_file_not_exists "$HOME/mode" "without --edit no editor opens"
git -C "$REPO" commit -qm three

test_start "commit_outside_a_repository"
mkdir -p "$HOME/no-repository"
outside="$(
  cd "$HOME/no-repository" && GIT_CEILING_DIRECTORIES="$HOME" bash "$REPO_ROOT/defaults/dot_local/bin/executable_git-ai-commit" --provider claude 2>&1 </dev/null
  echo "rc=$?"
)"
assert_contains "rc=1" "$outside" "it stops"
assert_contains "no-repository is not a git repository" "$outside" "no agent is asked about nothing"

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

test_start "diff_compares_with_what_it_is_given"
echo "Looks fine." >"$HOME/answer"
git -C "$REPO" commit -qam five
echo six >>"$REPO/f" && git -C "$REPO" add f
echo seven >>"$REPO/f"
for option in -s --staged; do
  ai git-ai-diff "" --provider claude "$option"
  assert_contains "Analyzing staged changes using claude" "$OUT" "$option says what it reviews"
  assert_contains "+six" "$(cat "$HOME/asked")" "the staged change"
  assert_not_contains "+seven" "$(cat "$HOME/asked")" "and no other"
done
ai git-ai-diff "" --provider claude HEAD~1
assert_contains "Analyzing changes compared to HEAD~1 using claude" "$OUT" "a commit is named"
assert_contains "+five" "$(cat "$HOME/asked")" "and what came after it reviewed"
assert_contains "+seven" "$(cat "$HOME/asked")" "with what is not staged"

# Only what the scripts call, so that no provider of this machine is found.
mkdir -p "$WORK/base" "$WORK/providers"
for tool in bash cat git head mktemp rm sed sh tail; do
  ln -s "$(command -v "$tool")" "$WORK/base/$tool"
done
# Each provider answers with its name and arguments, and keeps its stdin.
for tool in claude aider agy sgpt ollama; do
  cat >"$WORK/providers/$tool" <<'EOF'
#!/bin/sh
cat >"$HOME/stdin"
echo "${0##*/} $*"
EOF
  chmod +x "${WORK:?}/providers/$tool"
done

test_start "provider_is_found"
ai_alone() { PATH="$WORK/found:$WORK/base" ai git-ai-diff "" "$@"; }
mkdir -p "$WORK/found"
ai_alone
assert_equals "1" "$RC" "no provider exits 1"
assert_contains "No AI provider found" "$OUT" "and says so"
for tool in ollama sgpt agy aider claude; do
  ln -s "$WORK/providers/$tool" "$WORK/found/$tool"
  ai_alone
  assert_contains "using $tool..." "$OUT" "$tool is preferred to the ones before"
done
GIT_AI_PROVIDER=sgpt ai_alone
assert_contains "using sgpt..." "$OUT" "GIT_AI_PROVIDER is preferred to them all"
GIT_AI_PROVIDER=sgpt ai_alone -p agy
assert_contains "using agy..." "$OUT" "and -p to that"

test_start "provider_is_asked"
while IFS='|' read -r tool model answer; do
  OLLAMA_MODEL="$model" ai_alone -p "$tool"
  assert_contains "
$answer" "$OUT" "$tool gets its arguments"
  [[ "$tool" == sgpt || "$tool" == aider ]] && continue
  assert_contains "+seven" "$(cat "$HOME/stdin")" "and the change on stdin"
done <<'EOF'
claude||claude --print
agy||agy
sgpt||sgpt You are an expert code reviewer.
aider||aider --message You are an expert code reviewer.
ollama||ollama run llama3.2
ollama|mine|ollama run mine
EOF

test_start "help"
for command in commit diff; do
  for option in -h --help; do
    ai "git-ai-$command" "" "$option"
    assert_equals "0" "$RC" "$command $option is no failure"
    assert_contains "Usage: git ai-$command [" "${OUT%%$'\n'*}" "and prints the usage"
  done
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

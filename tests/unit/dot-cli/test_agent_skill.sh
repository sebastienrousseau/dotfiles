#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# dot agent skill install and check (plugins/agent/libexec/skill.sh): one
# folder reaches the places Claude Code, Codex, Copilot and OpenCode read, and
# a skill that breaks the format, or two copies that differ, are found.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-skill.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
H="$WORK/home"
mkdir -p "$H" "$WORK/src"

skill() {
  RC=0
  OUT="$(cd "$WORK/src" && env -u CLAUDE_CONFIG_DIR HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_STATE_HOME="$WORK/state" \
    XDG_CACHE_HOME="$WORK/cache" XDG_DATA_HOME="$H/.local/share" XDG_RUNTIME_DIR="$WORK" ZDOTDIR="$H" NO_COLOR=1 \
    bash "$REPO_ROOT/bin/dot" agent skill "$@" 2>&1 </dev/null)" || RC=$?
}
# make FOLDER NAME DESCRIPTION: a skill in src.
make() {
  mkdir -p "$WORK/src/$1/scripts"
  printf -- '---\nname: %s\ndescription: %s\nuser-invocable: true\n---\n\n# A skill\n' "$2" "$3" >"$WORK/src/$1/SKILL.md"
  printf '#!/bin/sh\necho hello\n' >"$WORK/src/$1/scripts/run.sh"
  chmod +x "$WORK/src/$1/scripts/run.sh"
}

test_start "none_installed"
skill list
assert_equals "0" "$RC" "exit 0"
assert_contains "none installed" "$OUT" "it says so"
skill list --json
assert_equals "0|[]" "$RC|$(jq -c .skills <<<"$OUT")" "--json has none, and nothing else"

test_start "one_folder_reaches_all_four_agents"
make tidy tidy "Tidy a folder."
skill install tidy --dry-run
assert_equals "0|no" "$RC|$([[ -e "$H/.claude" || -e "$H/.agents" ]] && echo yes || echo no)" "a dry run copies nothing"
assert_contains " ~/.agents/skills/tidy" "$OUT" "it says where to"
skill install tidy
assert_equals "0" "$RC" "installed: $OUT"
for place in .claude .agents; do
  assert_equals "" "$(diff -r "$WORK/src/tidy" "$H/$place/skills/tidy" 2>&1)" "$place has the same files"
  assert_true "[[ -x '$H/$place/skills/tidy/scripts/run.sh' ]]" "$place can run its script"
done
assert_equals ".agents/skills/tidy .claude/skills/tidy" "$(cd "$H" && find .agents .claude -mindepth 2 -maxdepth 2 | sort | paste -sd' ' -)" "and nothing else is left there"
skill check
assert_equals "0" "$RC" "exit 0"
assert_contains "read by claude, codex, copilot, opencode" "$OUT" "who reads it"

test_start "installing_again_updates_only_when_told_to"
skill install tidy
assert_equals "0" "$RC" "the same skill"
assert_contains "the same already" "$OUT" "is left as it is"
echo "More." >>"$WORK/src/tidy/SKILL.md"
skill install tidy
assert_equals "1|0" "$RC|$(grep -c More "$H/.claude/skills/tidy/SKILL.md")" "a different one is not replaced"
assert_contains "--force" "$OUT" "it says how to"
echo old >"$H/.claude/skills/tidy/gone.txt"
skill install tidy --force
assert_equals "0||" "$RC|$(diff -r "$WORK/src/tidy" "$H/.claude/skills/tidy")|$(diff -r "$WORK/src/tidy" "$H/.agents/skills/tidy")" "--force replaces the whole folder"

test_start "a_copy_that_fails_leaves_the_old_one"
mkdir -p "$WORK/full"
printf '#!/bin/sh\necho "No space left on device" >&2\nexit 1\n' >"$WORK/full/cp"
chmod +x "${WORK:?}/full/cp"
make tidy tidy "Tidy a folder, better."
PATH="$WORK/full:$PATH" skill install tidy --force
assert_equals "1" "$RC" "exit 1"
assert_not_contains "copied" "$OUT" "nothing is said to be copied"
assert_equals "1|tidy" "$(grep -c More "$H/.claude/skills/tidy/SKILL.md")|$(ls -A "$H/.claude/skills")" "the old one is whole, with nothing beside it"
echo "More." >>"$WORK/src/tidy/SKILL.md"
skill install tidy --force

test_start "a_copy_that_drifts_is_found"
echo "echo changed" >>"$H/.agents/skills/tidy/scripts/run.sh"
skill check
assert_equals "1" "$RC" "exit 1"
assert_contains "differs from the other copy (~/.agents/skills/tidy)" "$OUT" "it names the copy"
skill install "$H/.claude/skills/tidy" --force
skill check tidy
assert_equals "0" "$RC" "installing one copy over the other mends it"
mkdir -p "$H/.copilot/skills/solo"
printf -- '---\nname: solo\ndescription: "One."\n---\n' >"$H/.copilot/skills/solo/SKILL.md"
skill check solo
assert_equals "0" "$RC" "a skill for one agent is no fault"
assert_contains "read by copilot" "$OUT" "it says so"
skill list
assert_equals "0" "$RC" "list never fails for what it finds"
assert_true "[[ $(grep -c 'claude, codex, copilot, opencode' <<<"$OUT") == 1 && $(grep -c 'solo .*copilot$' <<<"$OUT") == 1 ]]" "one line a skill, with its agents"
skill check solo none-such --json
assert_equals '1|agent/skills.v1|solo copilot 0|none-such  1' \
  "$RC|$(jq -r '[.schema, (.skills[] | "\(.name) \(.agents | join(",")) \(.problems | length)")] | join("|")' <<<"$OUT")" "--json says the same"
if python3 -c 'import jsonschema' 2>/dev/null; then
  RC=0
  python3 -c 'import json, sys
from jsonschema import Draft202012Validator
Draft202012Validator(json.load(open(sys.argv[1]))).validate(json.loads(sys.argv[2]))' \
    "$REPO_ROOT/schemas/cli/agent-skills.v1.schema.json" "$OUT" || RC=$?
  assert_equals "0" "$RC" "it validates"
else
  echo "  jsonschema not installed: schema check skipped"
fi
skill list --json
assert_equals "0|solo tidy" "$RC|$(jq -r '[.skills[].name] | join(" ")' <<<"$OUT")" "list --json has every skill"
skill check none-such
assert_equals "1" "$RC" "a name that is not installed is"

test_start "a_link_in_the_way_is_replaced_and_its_target_kept"
mkdir -p "$WORK/kept"
echo mine >"$WORK/kept/SKILL.md"
rm -rf "${H:?}/.claude/skills/tidy"
ln -s "$WORK/kept" "$H/.claude/skills/tidy"
skill install tidy
assert_equals "1" "$RC" "not without --force"
skill install tidy --force
assert_equals "0|mine|no" "$RC|$(cat "$WORK/kept/SKILL.md")|$([[ -L "$H/.claude/skills/tidy" ]] && echo yes || echo no)" "the link goes, what it named stays"

test_start "a_skill_the_agents_would_not_take_is_refused"
long="$(printf '%1025s' '' | tr ' ' x)"
# folder|name|description|what is said
while IFS='|' read -r folder name about said; do
  make "$folder" "$name" "$about"
  skill install "$folder"
  assert_equals "1|no" "$RC|$([[ -e "$H/.agents/skills/$folder" ]] && echo yes || echo no)" "$folder is not installed"
  assert_contains "$said" "$OUT" "$folder: why"
  assert_equals "1" "$(grep -c . <<<"$OUT")" "$folder: and nothing else"
done <<EOF
other|tidy|Fine.|is not its folder's, 'other'
Upper|Upper|Fine.|lower-case
two--hyphens|two--hyphens|Fine.|single hyphens
silent|silent||has 0 characters
wordy|wordy|$long|has 1025 characters
EOF
make just just "${long%x}"
assert_equals "" "$(source "$REPO_ROOT/plugins/agent/libexec/skill.sh" && skill_problems "$WORK/src/just")" "1024 characters are allowed"
mkdir -p "$WORK/src/empty"
skill install empty
assert_equals "1" "$RC" "no SKILL.md"
make linked linked "Fine."
ln -s /etc/hosts "$WORK/src/linked/hosts"
skill install linked
assert_equals "1" "$RC" "a link inside"
assert_contains "symbolic links" "$OUT" "it says so"
skill install "$WORK/none-such"
assert_equals "1|1" "$RC|$(grep -c . <<<"$OUT")" "no such folder, and nothing else is said"
skill install
assert_equals "64" "$RC" "none named"
skill install tidy other
assert_equals "64" "$RC" "two named"

test_start "the_frontmatter_is_read_as_yaml_writes_it"
source "$REPO_ROOT/plugins/agent/libexec/skill.sh"
set +e
printf -- '---\nname: "a"\ndescription: |\n  One\n  two: three\nversion: 1.0\nmetadata:\n  name: inner\n---\nname: body\n' >"$WORK/block.md"
assert_equals "1" "$(skill_sha "$WORK/block.md" | wc -l | tr -d ' ')" "one digest for one file"
assert_equals "a|One two: three|1.0" "$(skill_field "$WORK/block.md" name)|$(skill_field "$WORK/block.md" description)|$(skill_field "$WORK/block.md" version)" "a block, quotes, and neither an inner key nor the body"
printf 'name: x\n' >"$WORK/none.md"
assert_equals "" "$(skill_field "$WORK/none.md" name)" "a file without frontmatter has none"

test_start "the_skills_in_this_repository_keep_to_the_format"
for dir in "$REPO_ROOT"/defaults/dot_claude/skills/*/; do
  dir="${dir%/}"
  assert_equals "" "$(skill_problems "$dir")" "${dir##*/}"
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

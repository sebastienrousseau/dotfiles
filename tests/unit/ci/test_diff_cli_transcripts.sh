#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/ci/diff-cli-transcripts.py (P1.28 / F4).
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

TOOL="$REPO_ROOT/tools/ci/diff-cli-transcripts.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/cli-diff-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

record() { python3 "$TOOL" record --os "$1" --repo "$2" --out "$WORK/$1.json" "${@:3}"; }
compare() { python3 "$TOOL" compare --allowed "${ALLOWED:-$WORK/none.json}" "$WORK/$1.json" "$WORK/$2.json" 2>&1; }
# change <python statement on cases>: other.json is one.json with that change.
change() {
  python3 -c '
import json, sys
data = json.load(open(sys.argv[1]))
data["os"], cases = "other", data["cases"]
exec(sys.argv[3])
json.dump(data, open(sys.argv[2], "w"))' "$WORK/one.json" "$WORK/other.json" "$1"
}

# A stand-in for this repository: its command table and what dot answers.
FAKE="$WORK/fake"
mkdir -p "$FAKE/bin" "$FAKE/lib/dot/data"
printf '%s\n' 'dom|demo|show|@demo|a domain' 'cmd|demo show|@demo show|read|Shows' \
  'cmd|demo later||read|Not built' 'cmd|demo set|@demo set|write|Changes' \
  'flag|demo show|json|j||Print JSON' >"$FAKE/lib/dot/data/commands.txt"
cat >"$FAKE/bin/dot" <<'SH'
#!/usr/bin/env bash
echo "$*" >>"$HOME/ran"
case "$*" in
  *--json) printf '{"made":"%s","items":[{"n":%s}],"none":null}\n' "$RANDOM" "$RANDOM" ;;
  *no-such*) echo "dot: unknown" >&2 && exit 127 ;;
  *) echo "$PWD/x $HOME/y took $((RANDOM % 9 + 1)) ms at $(date +%Y-%m-%dT%H:%M:%SZ), ran $(wc -l <"$HOME/ran" | tr -d ' ')" ;;
esac
SH

test_start "every_declared_read_command_is_a_case"
record one "$FAKE" >/dev/null
assert_equals 0 $? "records"
names="$(jq -r '.cases | keys[]' "$WORK/one.json")"
for name in "dot --version" "dot no-such-command" "dot help demo" "dot demo no-such-word" \
  "dot demo --no-such-option" "dot demo show --help" "dot demo show --json"; do
  assert_contains "$name" "$names" "runs $name"
done
assert_not_contains "demo set" "$names" "but no command that writes"
assert_not_contains "demo later" "$names" "nor one that is not built"

test_start "what_belongs_to_the_machine_is_left_out"
assert_equals "<REPO>/x <HOME>/y took <DURATION> at <TIME>, ran 1" \
  "$(jq -r '.cases["dot demo show --help"].stdout' "$WORK/one.json")" "paths, times, and each case has its own home"
assert_equals '{"items":[{"n":"number"}],"made":"string","none":"null"}' \
  "$(jq -cS '.cases["dot demo show --json"].json' "$WORK/one.json")" "of JSON, the fields and their types"
assert_equals "127 dot: unknown" \
  "$(jq -r '.cases["dot no-such-command"] | "\(.rc) \(.stderr)"' "$WORK/one.json")" "the exit code and the errors are kept"
record two "$FAKE" >/dev/null
out="$(compare one two)"
assert_equals 0 $? "two runs with other times and numbers are alike ($out)"

test_start "each_part_of_an_answer_counts"
differs() { # <change> <message>
  local rc=0
  change "$1"
  out="$(compare one other)" || rc=$?
  assert_equals 1 "$rc" "$2 fails"
  assert_contains "$2" "$out" "and is named"
}
differs 'cases["dot no-such-command"]["rc"] = 1' "'dot no-such-command' rc"
differs 'cases["dot no-such-command"]["stderr"] = "oops"' "'dot no-such-command' stderr"
differs 'cases["dot help demo"]["stdout"] = ""' "'dot help demo' stdout"
differs 'del cases["dot help demo"]' "'dot help demo' was run on one only"
differs 'cases["dot demo show --json"]["json"]["made"] = "number"' "'dot demo show --json' json"
differs 'del cases["dot demo show --json"]["json"]["made"]' "'dot demo show --json' json"
differs 'cases["dot demo show --json"]["json"]["items"] = [{"n": "string"}]' "'dot demo show --json' json"

test_start "json_that_has_nothing_to_show_is_no_difference"
change 'cases["dot demo show --json"]["json"].update(items=[], none="string")'
out="$(compare one other)"
assert_equals 0 $? "an empty list and a null say nothing about the shape ($out)"

test_start "a_map_of_what_the_system_has"
both='cases["dot demo show --json"]["json"]["items"] = [{"n": "number", "values": {"ufw": "string"}}]'
cp "$WORK/one.json" "$WORK/kept.json"
change "$both"
mv "$WORK/other.json" "$WORK/one.json"
change "${both/ufw/pf}"
out="$(compare one other)"
assert_equals 0 $? "its keys may be others ($out)"
change "${both/\{\"ufw\": \"string\"\}/{\}}"
out="$(compare one other)"
assert_equals 0 $? "or none ($out)"
differs "${both/\"string\"/\"number\"}" "'dot demo show --json' json"
mv "$WORK/kept.json" "$WORK/one.json"

test_start "a_difference_may_be_allowed_with_a_reason"
ALLOWED="$WORK/allowed.json"
allow() { # <case> <system> <reason>
  printf '{"allowed":[{"cases":["%s"],"systems":["%s"],"parts":["stdout"],"reason":"%s"}]}' "$@" >"$ALLOWED"
}
change 'cases["dot help"]["stdout"] = "native help"'
allow "dot help" other "it needs no bash"
out="$(compare one other)"
assert_equals 0 $? "the one written down passes ($out)"
allow "dot help" elsewhere "it needs no bash"
compare one other >/dev/null
assert_equals 1 $? "not for another system"
allow "dot help" other ""
assert_contains "gives no reason" "$(compare one other)" "nor without a reason"
change 'cases["dot help"]["stderr"] = "noise"'
allow "dot help" other "it needs no bash"
assert_contains "'dot help' stderr" "$(compare one other)" "nor for another part of the answer"
assert_contains "is not needed any more" "$(compare one other)" "and an entry nothing needs is to go"
ALLOWED=""

test_start "one_transcript_is_no_comparison"
python3 "$TOOL" compare "$WORK/one.json" >/dev/null 2>&1
assert_equals 2 $? "a missing system cannot pass"

# The real dot: what a mistake answers, run twice.
test_start "this_repository_answers_the_same_twice"
record linux "$REPO_ROOT" --only 'dot *no-such-word' >/dev/null
record darwin "$REPO_ROOT" --only 'dot *no-such-word' >/dev/null
out="$(compare linux darwin)"
assert_equals 0 $? "an unknown word in every domain ($out)"
assert_equals "$(bash "$REPO_ROOT/bin/dot" help --json | jq '.domains | length')" \
  "$(jq '.cases | length' "$WORK/linux.json")" "each domain was asked"
assert_equals 127 "$(jq '.cases["dot doctor no-such-word"].rc' "$WORK/linux.json")" "and refused it"

test_summary

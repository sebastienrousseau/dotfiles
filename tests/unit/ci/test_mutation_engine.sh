#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# The mutation gate (tools/ci/mutation-test.py) must fail a weak suite,
# not only pass a strong one. Each case builds a throwaway git repo with
# one script and a chosen set of tests, then checks the exact verdicts
# and the exit status.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"

ENGINE="$REPO_ROOT/tools/ci/mutation-test.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mut-engine.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# fixture <name> <test files...>: repo with scripts/check.sh plus the
# named tests copied from $WORK/lib.
mkdir -p "$WORK/lib"
cat >"$WORK/lib/check.sh" <<'EOF'
#!/usr/bin/env bash
# valid_name: letters only.
valid_name() {
  [[ "$1" =~ ^[a-z]+$ ]] || return 1
  return 0
}
cat <<DOC
text with -gt and exit 1 inside a heredoc is never mutated
DOC
EOF
cat >"$WORK/lib/test_strong.sh" <<'EOF'
#!/usr/bin/env bash
source "$REPO_ROOT/scripts/check.sh" >/dev/null
valid_name abc || exit 1
valid_name 'a;b' && exit 1
valid_name 'x1' && exit 1
exit 0
EOF
cat >"$WORK/lib/test_weak.sh" <<'EOF'
#!/usr/bin/env bash
# Only the happy path: the anchor and the failure return are unprotected.
source "$REPO_ROOT/scripts/check.sh" >/dev/null
valid_name abc || exit 1
exit 0
EOF
{
  printf '#!/usr/bin/env bash\n'
  printf '# test-kind: structural\n'
  printf '# Fails on any edit to the source text of scripts/check.sh.\n'
  printf '%s -qF '\''[[ "$1" =~ ^[a-z]+$ ]] || return 1'\'' "$REPO_ROOT/scripts/check.sh" || exit 1\n' "grep"
  printf '%s -qF '\''  return 0'\'' "$REPO_ROOT/scripts/check.sh" || exit 1\n' "grep"
} >"$WORK/lib/test_grep.sh"
cat >"$WORK/lib/test_broken.sh" <<'EOF'
#!/usr/bin/env bash
# Fails on the clean tree: must be dropped, never counted as a kill.
echo scripts/check.sh >/dev/null
exit 1
EOF

fixture() {
  local name="$1"
  shift
  local d="$WORK/$name"
  mkdir -p "$d/scripts" "$d/tests/unit" "$d/tools/ci"
  cp "$WORK/lib/check.sh" "$d/scripts/check.sh"
  local t
  for t in "$@"; do cp "$WORK/lib/$t" "$d/tests/unit/$t"; done
  git -C "$d" init -q
  git -C "$d" add -A
  git -C "$d" -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -qm init
  printf '%s' "$d"
}

# The fixtures signal nothing, so they may run where no PID namespace can
# start; the sandbox cases below drop this override.
run_engine() {
  DOT_MUTATION_UNSANDBOXED=1 python3 "$ENGINE" --root "$1" --full --jobs 2 --timeout 30 --json "$1/report.json" "${@:2}" >"$1/out" 2>&1
}

status_of() { # status_of <dir> <line>
  python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))
print(next(m["status"] for m in r["mutants"] if m["line"]==int(sys.argv[2])))' "$1/report.json" "$2"
}

test_start "mutation_generates_one_mutant_per_line_outside_heredocs"
d="$(fixture list test_strong.sh)"
out="$(python3 "$ENGINE" --root "$d" --full --list-mutants)"
assert_equals "2" "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" "lines 4 and 5, none of the heredoc"
assert_contains 'scripts/check.sh:4	anchor	[[ "$1" =~ [a-z]+$ ]] || return 1' "$out" "anchor has priority on line 4"
assert_contains 'scripts/check.sh:5	success	return 1' "$out" "success return mutated on line 5"

test_start "mutation_strong_suite_kills_everything"
d="$(fixture strong test_strong.sh)"
run_engine "$d" --min-score 100
assert_equals "0" "$?" "a strong suite passes a 100% gate"
assert_equals "killed" "$(status_of "$d" 4)" "anchor mutant killed"
assert_equals "killed" "$(status_of "$d" 5)" "success-return mutant killed"

test_start "mutation_weak_suite_fails_the_gate"
d="$(fixture weak test_weak.sh)"
run_engine "$d" --min-score 80
assert_equals "1" "$?" "a weak suite fails an 80% gate"
assert_equals "survived" "$(status_of "$d" 4)" "anchor mutant survives the happy-path test"
assert_contains "SURVIVED scripts/check.sh:4 [anchor]" "$(cat "$d/out")" "survivor reported with location"

test_start "mutation_structural_kills_do_not_count"
d="$(fixture structural test_weak.sh test_grep.sh)"
run_engine "$d" --min-score 80
assert_equals "1" "$?" "a source-grep test cannot rescue the score"
assert_equals "survived" "$(status_of "$d" 4)" "grep test excluded from kills"

test_start "mutation_baseline_failures_are_dropped"
d="$(fixture broken test_weak.sh test_broken.sh)"
run_engine "$d"
assert_contains "dropped tests/unit/test_broken.sh: fail on the unmutated tree" "$(cat "$d/out")" "failing test dropped"
assert_equals "survived" "$(status_of "$d" 4)" "a test failing on the clean tree kills nothing"

test_start "mutation_no_related_tests_counts_as_survived"
d="$(fixture none)"
run_engine "$d" --min-score 1
assert_equals "1" "$?" "untested code fails the gate"
assert_equals "no-tests" "$(status_of "$d" 4)" "reported as no-tests"

test_start "mutation_sourced_module_inherits_parent_tests"
# check.sh moves to scripts/mod/ and is sourced by scripts/main.sh; the only
# test names main.sh, never the module. It still counts as related.
d="$(fixture module)"
mkdir -p "$d/scripts/mod"
git -C "$d" mv scripts/check.sh scripts/mod/check.sh
printf '#!/usr/bin/env bash\nsource "$(dirname "${BASH_SOURCE[0]}")/mod/check.sh"\n' >"$d/scripts/main.sh"
cat >"$d/tests/unit/test_via_main.sh" <<'EOF'
#!/usr/bin/env bash
source "$REPO_ROOT/scripts/main.sh" >/dev/null
valid_name abc || exit 1
valid_name 'a;b' && exit 1
valid_name 'x1' && exit 1
exit 0
EOF
git -C "$d" add -A && git -C "$d" -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -qm split
run_engine "$d" --min-score 100
assert_equals "killed" "$(status_of "$d" 4)" "the module's mutant is judged by the parent's test"

test_start "mutation_sibling_module_inherits_parent_tests"
# heal.sh's way: scripts/main.sh sources its sibling as "$SCRIPT_DIR/check.sh",
# which names only the basename. The parent's test still counts.
d="$(fixture sibling)"
printf '#!/usr/bin/env bash\nSCRIPT_DIR="$(dirname "${BASH_SOURCE[0]}")"\nsource "$SCRIPT_DIR/check.sh"\n' >"$d/scripts/main.sh"
cat >"$d/tests/unit/test_via_main.sh" <<'EOF'
#!/usr/bin/env bash
source "$REPO_ROOT/scripts/main.sh" >/dev/null
valid_name abc || exit 1
valid_name 'a;b' && exit 1
valid_name 'x1' && exit 1
exit 0
EOF
git -C "$d" add -A && git -C "$d" -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -qm sibling
run_engine "$d" --min-score 100
assert_equals "killed" "$(status_of "$d" 4)" "a sibling sourced by basename is judged by the parent's test"

test_start "mutation_a_command_s_module_inherits_its_tests"
# dot-theme-sync's way: a command of bin/, with no .sh to its name.
mkdir -p "$d/bin"
git -C "$d" mv scripts/main.sh bin/main
printf '#!/usr/bin/env bash\nsource "$(dirname "${BASH_SOURCE[0]}")/../scripts/check.sh"\n' >"$d/bin/main"
cat >"$d/tests/unit/test_via_main.sh" <<'EOF'
#!/usr/bin/env bash
source "$REPO_ROOT/bin/main" >/dev/null
valid_name abc && ! valid_name 'a;b' && ! valid_name 'x1'
EOF
git -C "$d" add -A && git -C "$d" -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -qm command
rm -f "${d:?}/report.json"
run_engine "$d"
assert_equals "killed" "$(status_of "$d" 4)" "the module of a command is judged by the command's test"

test_start "mutation_a_tool_is_known_by_its_name"
# A test that puts the path of an executable_<tool> together itself.
d="$(fixture tool)"
git -C "$d" mv scripts/check.sh scripts/executable_check
for name in check checks; do
  printf '#!/usr/bin/env bash\nrun() { source "$REPO_ROOT/scripts/executable_$1" >/dev/null; }\nrun %s\nvalid_name abc && ! valid_name "a;b" && ! valid_name x1\n' \
    "$name" >"$d/tests/unit/test_tool.sh"
  git -C "$d" add -A && git -C "$d" -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -qm "$name"
  rm -f "${d:?}/report.json"
  run_engine "$d"
  case "$name" in check) want=killed why="is judged by it" ;; *) want=no-tests why="not by one of another tool" ;; esac
  assert_equals "$want" "$(status_of "$d" 4)" "$why"
done

test_start "mutation_a_script_is_known_by_a_name_of_its_own"
related="$(cd "$REPO_ROOT/tools/ci" && python3 -c 'from mutation_select import needles_for
for name in "check-tls.sh", "setup.sh", "README-ci.md":
    print(name in needles_for("tools/ci/" + name))' | paste -sd ' ' -)"
assert_equals "True False False" "$related" "check-tls.sh alone names one script; setup.sh could be any"

test_start "mutation_a_test_counts_through_its_fixture"
d="$(fixture shared)"
mkdir -p "$d/tests/framework"
printf 'source "$REPO_ROOT/scripts/check.sh" >/dev/null\n' >"$d/tests/framework/check_fixture.sh"
printf '#!/usr/bin/env bash\nsource "$REPO_ROOT/tests/framework/check_fixture.sh"\nvalid_name abc && ! valid_name "a;b" && ! valid_name x1\n' \
  >"$d/tests/unit/test_shared.sh"
git -C "$d" add -A && git -C "$d" -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -qm shared
run_engine "$d"
assert_equals "killed" "$(status_of "$d" 4)" "the fixture names the script, the test judges it"

test_start "mutation_changed_lines_only"
d="$(fixture changed test_strong.sh)"
sed -i.bak 's/^  return 0$/  return 0 # touched/' "$d/scripts/check.sh" && rm "$d/scripts/check.sh.bak"
git -C "$d" -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -qam touch
out="$(python3 "$ENGINE" --root "$d" --base HEAD~1 --list-mutants)"
assert_equals "scripts/check.sh:5	success	return 1 # touched" "$out" "only the changed line is mutated"

test_start "mutation_ignore_needs_a_reason"
d="$(fixture ignore test_strong.sh)"
sed -i.bak 's/^  return 0$/  return 0 # mutation: ignore/' "$d/scripts/check.sh" && rm "$d/scripts/check.sh.bak"
python3 "$ENGINE" --root "$d" --full --list-mutants >"$d/out" 2>&1
assert_equals "2" "$?" "a bare ignore is rejected"
sed -i.bak 's/# mutation: ignore$/# mutation: ignore equivalent: last statement/' "$d/scripts/check.sh" && rm "$d/scripts/check.sh.bak"
out="$(python3 "$ENGINE" --root "$d" --full --list-mutants)"
assert_equals "1" "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" "an ignore with a reason skips the line"

test_start "mutation_ignored_line_still_opens_its_heredoc"
d="$(fixture ignoredoc test_strong.sh)"
cat >"$d/scripts/check.sh" <<'EOF'
#!/usr/bin/env bash
cat <<DOC || exit 1 # mutation: ignore equivalent: cat cannot fail here
usage: return 0
DOC
return 0
EOF
out="$(python3 "$ENGINE" --root "$d" --full --list-mutants)"
assert_equals "scripts/check.sh:5	success	return 1" "$out" "the body of an ignored line's here-document is text, not code"

test_start "mutation_commented_heredoc_hides_nothing"
d="$(fixture commentdoc test_strong.sh)"
printf '#!/usr/bin/env bash\n# usage: cat <<EOF\nreturn 0\n' >"$d/scripts/check.sh"
out="$(python3 "$ENGINE" --root "$d" --full --list-mutants)"
assert_equals "scripts/check.sh:3	success	return 1" "$out" "a comment opens no here-document"

test_start "mutation_scope_takes_only_eligible_files"
# Lines named by the shebang, a comment, or a file that is no script give no
# mutant; a file list narrows the scope with --full and with --base.
d="$(fixture scope test_strong.sh)"
printf '#!/bin/sh\n# return 0\n\nexit 1\ncat <<<"x" && exit 2\n' >"$d/scripts/other.sh"
printf 'return 0\n' >"$d/scripts/notes.txt"
git -C "$d" add -A
git -C "$d" -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -qm more
assert_equals "scripts/check.sh:4 scripts/check.sh:5 scripts/other.sh:4 scripts/other.sh:5" \
  "$(python3 "$ENGINE" --root "$d" --full --list-mutants | cut -f1 | paste -sd' ' -)" "every eligible line, by file and line"
assert_equals "scripts/other.sh:4 scripts/other.sh:5" \
  "$(python3 "$ENGINE" --root "$d" --full --list-mutants scripts/other.sh scripts/notes.txt | cut -f1 | paste -sd' ' -)" "only the named files"
assert_equals "" "$(python3 "$ENGINE" --root "$d" --base HEAD~1 --list-mutants scripts/check.sh)" "a named file with no change has none"
assert_equals "1" "$(python3 "$ENGINE" --root "$d" --full --list-mutants --max-mutants 1 | wc -l | tr -d ' ')" "the sample cap holds"
turns() { for t in "$@"; do python3 "$ENGINE" --root "$d" --full --list-mutants --max-mutants 2 --turn "$t"; done; }
assert_equals "$(turns 0)" "$(turns 0)" "a turn is the same sample each time"
all="$(python3 "$ENGINE" --root "$d" --full --list-mutants | sort)"
count="$(wc -l <<<"$all")"
assert_equals "$all" "$(turns $(seq 7 $((7 + (count + 1) / 2 - 1))) | sort -u)" "and the turns that follow each other see every mutant"

test_start "mutation_without_mutants_passes"
printf '{"stale": true}' >"$d/report.json"
out="$(python3 "$ENGINE" --root "$d" --base HEAD --min-score 100 --json "$d/report.json")"
assert_equals "0:mutation: no eligible mutants in scope
mutation score: n/a  killed=0 timeout=0 survived=0 no-tests=0" "$?:$out" "nothing changed, nothing to judge"
assert_equals "{'score': None, 'counts': {}, 'dropped_tests': {}, 'mutants': []}" \
  "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])))' "$d/report.json")" "and the report says so"
rc=0
python3 "$ENGINE" --root "$d" >"$d/out" 2>&1 || rc=$?
assert_equals "2" "$rc" "neither --base nor --full is a usage error"
assert_contains "pass --base REF (changed lines) or --full (every line)" "$(cat "$d/out")" "and it names both"

test_start "mutation_progress_names_each_mutant"
d="$(fixture progress test_weak.sh)"
run_engine "$d" --github
assert_contains "mutation: 2 mutants in 1 files, 1 related tests" "$(cat "$d/out")" "the plan"
assert_equals "[1/2] [2/2]" "$(grep -oE '^  \[[0-9]+/[0-9]+\]' "$d/out" | tr -d ' ' | paste -sd' ' -)" "each result counted"
assert_contains "::error file=scripts/check.sh,line=4,title=Surviving mutant (anchor)::" "$(cat "$d/out")" "a survivor is annotated"

test_start "mutation_timeout_kills_the_whole_test"
# A test that leaves a child holding its output pipe, then hangs: the
# timeout must end both, at once, not wait for the child.
H="$WORK/hang"
mkdir -p "$H/tests"
cat >"$H/tests/test_hang.sh" <<'EOF'
#!/usr/bin/env bash
bash -c 'echo $$ >"$REPO_ROOT/child.pid"; exec sleep 20' &
sleep 20
EOF
OUT="$(python3 - "$ENGINE" "$H" <<'EOF'
import importlib.util, os, sys, time
spec = importlib.util.spec_from_file_location("mt", sys.argv[1])
mt = sys.modules["mt"] = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mt)
from pathlib import Path
repo = Path(sys.argv[2])
verdict, secs = mt.run_test(repo, "tests/test_hang.sh", 2)
pid = int((repo / "child.pid").read_text())
try:
    os.kill(pid, 0)
    alive = "alive"
except ProcessLookupError:
    alive = "gone"
print(verdict, "fast" if secs < 10 else f"slow({secs:.0f}s)", alive)
EOF
)"
assert_equals "timeout fast gone" "$OUT" "verdict timeout, within the limit, and the child is gone"

# Each test runs in its own PID namespace, where a mutant's `kill -1`
# reaches only that test's processes.
sed "s|@NSLOG@|$WORK/ns.log|" >"$WORK/lib/test_ns.sh" <<'EOF'
#!/usr/bin/env bash
readlink /proc/self/ns/pid >>"@NSLOG@"
source "$REPO_ROOT/scripts/check.sh" >/dev/null
valid_name abc || exit 1
valid_name 'a;b' && exit 1
valid_name 'x1' && exit 1
exit 0
EOF
if unshare --user --map-current-user --pid --fork --mount-proc true 2>/dev/null; then
  test_start "mutation_tests_run_in_their_own_pid_namespace"
  d="$(fixture ns test_ns.sh)"
  python3 "$ENGINE" --root "$d" --full --jobs 2 --timeout 30 >"$d/out" 2>&1
  assert_equals "0" "$?" "the sandboxed run passes"
  assert_not_empty "$(cat "$WORK/ns.log" 2>/dev/null)" "the test ran and recorded its namespace"
  assert_false "grep -qxF '$(readlink /proc/self/ns/pid)' '$WORK/ns.log'" \
    "no test ran in the caller's PID namespace"
else
  test_skip "no user namespaces here"
fi

test_start "mutation_refuses_to_run_without_a_sandbox"
# A PATH with no unshare: the engine must stop before running any test.
mkdir -p "$WORK/nounshare"
for tool in python3 git bash; do ln -sf "$(command -v "$tool")" "$WORK/nounshare/$tool"; done
d="$(fixture nosandbox test_strong.sh)"
rc=0
PATH="$WORK/nounshare" python3 "$ENGINE" --root "$d" --full --jobs 1 --timeout 30 >"$d/out" 2>&1 || rc=$?
assert_equals "1" "$rc" "no sandbox, no run"
assert_contains "cannot start a PID namespace" "$(cat "$d/out")" "and it says why"

test_start "mutation_noop_or_true_is_not_mutated"
out="$(
  printf '%s\n' 'x || true' 'y && :' 'z || echo fallback' >"$WORK/noop.sh"
  python3 - "$ENGINE" "$WORK/noop.sh" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("m", sys.argv[1]); m = importlib.util.module_from_spec(spec)
sys.modules["m"] = m; spec.loader.exec_module(m)
for ln in open(sys.argv[2]).read().splitlines():
    r = m.mutate_line(ln); print(r[2] if r else "-")
PY
)"
assert_equals $'-\n-\nz && echo fallback' "$out" "only the meaningful fallback is mutated"

echo ""
test_start "workers_are_two_here_and_four_in_ci"
# workers <MUTATION_WORKERS> <CI> [--jobs N]: how many mutants run at once.
workers() {
  MUTATION_WORKERS="$1" CI="$2" PYTHONDONTWRITEBYTECODE=1 python3 -c '
import importlib.util, sys
spec = importlib.util.spec_from_file_location("engine", sys.argv[1])
engine = sys.modules["engine"] = importlib.util.module_from_spec(spec)
spec.loader.exec_module(engine)
print(engine.parse_args(["--full", *sys.argv[2:]]).jobs)' "$ENGINE" "${@:3}" 2>&1 | tail -n 1
}
assert_equals "2 4" "$(workers "" "") $(workers "" true)" "a developer's machine has other work"
assert_equals "3 3 5" "$(workers 3 "") $(workers 3 true) $(workers 3 true --jobs 5)" "MUTATION_WORKERS overrides both, --jobs that"
assert_contains "needs at least 1 worker, not '0'" "$(workers 0 "")" "none is refused"
assert_contains "needs at least 1 worker, not 'many'" "$(workers many "")" "and so is a word"

print_summary

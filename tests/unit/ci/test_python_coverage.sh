#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# tools/ci/python_coverage.py on a project of its own: a line counts when a
# python3 the tests started ran it, whatever its environment and its folder,
# and a figure below the floor, or no record at all, fails.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! python3 -c 'import sys; sys.monitoring' 2>/dev/null; then
  test_start "python_coverage"
  test_skip "python3 3.12 or later is not installed"
  print_summary
  exit 0
fi

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/python-coverage.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
P="$WORK/p"
mkdir -p "$P/bin" "$P/tests" "$WORK/elsewhere"
cat >"$P/bin/tool" <<'PY'
#!/usr/bin/env python3
import os
import sys
os.chdir("/")
if len(sys.argv) > 1:
    print("with")
else:
    print("without")
PY
printf 'print("a test is not product code")\n' >"$P/tests/t.py"
printf '#!/bin/sh\necho python3\n' >"$P/bin/shell"
printf 'a note, not Python\n' >"$P/notes.md"
git -C "$P" init -q
git -C "$P" add -A

# The user's own package folder stands in for the one of the interpreter.
export PYTHONUSERBASE="$WORK/base"
SITE="$(python3 -c 'import site; print(site.getusersitepackages())')"
# Without that folder: a coverage run of our own watches this program too.
coverage() { PYTHONNOUSERSITE=1 python3 "$REPO_ROOT/tools/ci/python_coverage.py" "$@"; }
# report [ARG...]: RC and OUT of a report on the project.
report() {
  RC=0
  OUT="$(coverage report "$WORK/out" --root "$P" "$@" 2>&1)" || RC=$?
}

test_start "python_coverage_without_a_record_fails"
report
assert_equals "1" "$RC" "no figure is no pass"
assert_contains "nothing was recorded" "$OUT" "and it says why"

test_start "python_coverage_installs_no_tracer_it_does_not_know"
OUT="$(python3 - "$REPO_ROOT/tools/ci/python_coverage.py" "$WORK" 2>&1 <<'PY'
import importlib.util, pathlib, sys
spec = importlib.util.spec_from_file_location("coverage_tool", sys.argv[1])
tool = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tool)
tool.TRACER = pathlib.Path(sys.argv[2], "other.py")
tool.TRACER.write_text("nothing to fill in\n")
tool.install(pathlib.Path(sys.argv[2], "o"), pathlib.Path(sys.argv[2], "s"))
PY
)"
assert_equals "python_coverage: other.py has no single empty OUT" "$OUT" "it stops"
assert_file_not_exists "$WORK/s/dot_line_tracer.pth" "and nothing is installed"

coverage install "$WORK/out" --site "$SITE"

test_start "python_coverage_counts_a_process_with_an_empty_environment"
(cd "$P" && env -i PATH="$PATH" PYTHONUSERBASE="$PYTHONUSERBASE" python3 bin/tool >/dev/null)
report --min 83
assert_equals "0" "$RC" "above the floor: $OUT"
assert_contains "5/6 = 83.33% of 1 files" "$OUT" "tests and shell scripts are left out"
assert_contains "1 of    6 lines never ran  bin/tool" "$OUT" "and the open line is counted"
report --min 84
assert_equals "1" "$RC" "below the floor fails"

test_start "python_coverage_counts_a_copy_as_its_original"
cp "$P/bin/tool" "$WORK/elsewhere/other-name"
python3 "$WORK/elsewhere/other-name" word >/dev/null
report --min 100
assert_equals "0" "$RC" "the last line ran in a copy: $OUT"
printf '# changed\n' >>"$P/bin/tool"
report
assert_contains "0/6" "$OUT" "another content is another file"

test_start "python_coverage_never_breaks_a_program"
rm -rf "${WORK:?}/out"
assert_equals "without" "$(python3 "$P/bin/tool" 2>&1)" "with no place to write"

test_start "python_coverage_leaves_out_what_only_a_type_checker_reads"
cat >"$P/bin/tool" <<'PY'
#!/usr/bin/env python3
class Point:
    across: int
    down: int = 0
def move(
    point: Point,
    steps: int,
) -> Point:
    return point
move(Point(), 1)
PY
mkdir -p "$WORK/out"
python3 "$P/bin/tool"
report --min 100
assert_equals "0" "$RC" "no line is open that Python never runs: $OUT"

test_start "python_coverage_counts_a_program_that_is_killed"
rm -rf "${WORK:?}/out" && mkdir "$WORK/out"
printf '#!/usr/bin/env python3\nimport os\nos.kill(os.getpid(), 9)\n' >"$P/bin/tool"
python3 "$P/bin/tool" 2>/dev/null
report --min 100
assert_equals "0" "$RC" "no line waits for the end of it: $OUT"

print_summary

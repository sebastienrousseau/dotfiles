#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# tools/ci/mutation-schedule.py: each shell file has a nightly job that plants
# faults in it, or a reason why none does.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/mut-schedule.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT

# schedule ROOT ARG...: sets OUT and RC.
schedule() {
  RC=0
  OUT="$(python3 "$1/tools/ci/mutation-schedule.py" "${@:2}" 2>&1)" || RC=$?
}

test_start "every_shell_file_here_has_a_job"
schedule "$REPO_ROOT" --check
assert_equals "0|" "$RC|$OUT" "or its folder says why it has none"

mkdir -p "$WORK/tools/ci" "$WORK/lib" "$WORK/scripts" "$WORK/examples" "$WORK/bin"
cp "$REPO_ROOT/tools/ci/mutation-schedule.py" "$REPO_ROOT/tools/ci/mutation_select.py" "$WORK/tools/ci/"
printf '# the core\nlib/core.sh\n' >"$WORK/tools/ci/mutation-core.txt"
for file in lib/core.sh lib/other.sh scripts/a.sh examples/b.sh; do echo ':' >"$WORK/$file"; done
printf '#!/usr/bin/env bash\n:\n' >"$WORK/bin/tool"
echo "a page" >"$WORK/lib/page.md"
ln -s other.sh "$WORK/lib/link.sh"
git -C "$WORK" init -q
git -C "$WORK" add -A

test_start "an_area_has_its_files_without_the_core"
schedule "$WORK" dispatcher
assert_equals "0|bin/tool
lib/other.sh" "$RC|$OUT" "by name or by first line, a link not twice"
schedule "$WORK" scripts
assert_equals "0|scripts/a.sh" "$RC|$OUT" "each in one"

test_start "a_file_without_a_job_fails_the_check"
schedule "$WORK" --check
assert_equals "0" "$RC" "all have one, or an example needs none"
mkdir "$WORK/new"
echo ':' >"$WORK/new/c.sh"
git -C "$WORK" add new
schedule "$WORK" --check
assert_equals "1|mutation-schedule: no nightly job plants faults in new/c.sh; add its folder to AREAS" "$RC|$OUT" "and is named"

test_start "a_word_that_is_no_area_is_refused"
schedule "$WORK" nowhere
assert_equals "2" "$RC" "with the usage"
assert_contains "mutation-schedule.py AREA" "$OUT" "that says what there is"
schedule "$WORK" --areas
assert_equals "0|true" "$RC|$(jq 'index("dispatcher") != null' <<<"$OUT")" "the areas are a list for the workflow"

print_summary

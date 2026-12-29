#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The prompt counts pueue's running and queued tasks from its state file. It
# asked pueue instead, 200 ms at every prompt, for a shape pueue 4 no longer
# writes: the gear was always there and the number never.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
H="$WORK/home"
mkdir -p "$H/.local/share/pueue" "$H/Library/Application Support/pueue"

# field NAME: a key of [custom.pueue], run as starship runs it.
field() {
  local code
  code="$(python3 - "$REPO_ROOT/defaults/dot_config/starship.toml.tmpl" "$1" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
section = text.split("[custom.pueue]", 1)[1].split("\n[", 1)[0]
print(re.search(rf"^{sys.argv[2]} = '''(.*?)'''$", section, re.M | re.S).group(1))
PY
  )"
  RC=0
  OUT="$(env -i HOME="$H" PATH="$PATH" sh -c "$code" 2>&1)" || RC=$?
}

test_start "without_tasks_nothing_is_shown"
field when
assert_equals "false" "$([[ $RC -eq 0 ]] && echo true || echo false)" "no state file"
assert_equals "" "$OUT" "and no error"
# A group has a status too; it is a string.
idle='{"tasks":{"0":{"status":{"Done":{"result":"Success"}}}},"groups":{"default":{"status":"Running","parallel_tasks":1}}}'
printf '%s' "$idle" >"$H/.local/share/pueue/state.json"
field when
assert_equals "false" "$([[ $RC -eq 0 ]] && echo true || echo false)" "only a finished task"

test_start "running_and_queued_tasks_are_counted"
busy='{"tasks":{"0":{"status":{"Running":{"start":"x"}}},"1":{"status":{"Queued":{}}},"2":{"status":{"Done":{}}}},"groups":{}}'
printf '%s' "$busy" >"$H/.local/share/pueue/state.json"
field when
assert_equals "0" "$RC" "the item is shown"
field command
assert_equals "2" "$OUT" "with their number"

test_start "the_macos_folder_is_read"
printf '%s' "$busy" >"$H/Library/Application Support/pueue/state.json"
rm "$H/.local/share/pueue/state.json"
field when
assert_equals "0" "$RC" "the item is shown"
field command
assert_equals "2" "$OUT" "with their number"

print_summary

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# examples/example-cli-utilities.sh syntax-checks every shell script in
# defaults/dot_local/bin with bash -n and skips the rest: a Python utility is
# not bash and must not fail the example. Runs a copy of the example in a
# tree holding one shell and one Python utility.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

EXAMPLE="$REPO_ROOT/examples/example-cli-utilities.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/example-cli.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/examples" "$WORK/defaults/dot_local/bin"
cp "$EXAMPLE" "$WORK/examples/"
printf '#!/usr/bin/env bash\necho ok\n' >"$WORK/defaults/dot_local/bin/executable_hello"
printf '#!/usr/bin/env python3\ndef main():\n    print("ok")\n' >"$WORK/defaults/dot_local/bin/executable_pyutil"

test_start "checks_shell_utilities_and_skips_python"
RC=0
OUT="$(bash "$WORK/examples/example-cli-utilities.sh" 2>&1)" || RC=$?
assert_equals "0" "$RC" "exit 0"
assert_contains "All 1 CLI utilities pass syntax check." "$OUT" "one shell utility checked"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

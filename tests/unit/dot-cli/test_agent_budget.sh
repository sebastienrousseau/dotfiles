#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# dot agent budget show (plugins/agent/libexec/budget.sh) hands its words to
# dot-policy; with Go, the real one is built and reads a real policy, and its
# JSON keeps to schemas/cli/agent-budget.v1.schema.json.
# test-needs: go
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-budget.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
H="$WORK/home"
mkdir -p "$H/.local/bin" "$H/.config/dotfiles"

run() {
  RC=0
  env -u DOT_POLICY_BIN -u DOT_AI_TUI_BIN -u DOT_AI_POLICY HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_STATE_HOME="$WORK/state" \
    XDG_CACHE_HOME="$WORK/cache" XDG_DATA_HOME="$H/.local/share" XDG_RUNTIME_DIR="$WORK" ZDOTDIR="$H" NO_COLOR=1 \
    bash "$REPO_ROOT/bin/dot" agent "$@" >"$WORK/out" 2>"$WORK/err" </dev/null || RC=$?
}

test_start "budget_show_asks_dot_policy"
run budget show
assert_equals "1" "$RC" "not built: exit 1"
assert_contains "not built" "$(cat "$WORK/err")" "it says so"
printf '#!/bin/sh\necho "$*"\nexit 3\n' >"$H/.local/bin/dot-policy"
chmod +x "$H/.local/bin/dot-policy"
run budget show --json
assert_equals "3|budget --json" "$RC|$(cat "$WORK/out")" "its words and its exit code"

test_start "with_dot_policy_and_a_policy_it_says_what_is_spent"
if command -v go >/dev/null 2>&1; then
  printf 'schema = "ai-policy.v1"\ndefault_mode = "ask"\n[mode.ask]\ntools = ["read"]\n[budget]\ndaily_usd = 10\nsession_usd = 2\n' \
    >"$H/.config/dotfiles/ai-policy.toml"
  # Stands in for the cockpit: what it prints for the reports asked for.
  cat >"$H/.local/bin/dot-ai-tui" <<'EOF'
#!/bin/sh
case "$*" in
  "cost --spend -/-") printf 'today\t8.5\nsession\t0\n' ;;
  "cost --by session --days 1 --tsv") printf 'claude/s1\t8\ncodex/s2\t0.5\n' ;;
  "cost --by session --days 30 --tsv") printf 'claude/s1\t9\ncodex/s2\t0.5\n' ;;
  *) exit 9 ;;
esac
EOF
  chmod +x "$H/.local/bin/dot-ai-tui"
  rm -f "$H/.local/bin/dot-policy"
  (cd "$REPO_ROOT/defaults/dot_local/share/dot-policy" && go build -o "$H/.local/bin/dot-policy" .)
  run budget show
  assert_equals "0" "$RC" "exit 0: $(cat "$WORK/err")"
  assert_contains '$8.50 of $10.00 (85%, warning)' "$(cat "$WORK/out")" "today"
  assert_contains 'claude/s1  $9.00 of $2.00 (450%, spent)' "$(cat "$WORK/out")" "a session over its cap"
  run budget show --json
  if python3 -c 'import jsonschema' 2>/dev/null; then
    RC=0
    python3 -c 'import json, sys
from jsonschema import Draft202012Validator
Draft202012Validator(json.load(open(sys.argv[1]))).validate(json.load(open(sys.argv[2])))' \
      "$REPO_ROOT/schemas/cli/agent-budget.v1.schema.json" "$WORK/out" || RC=$?
    assert_equals "0" "$RC" "its JSON validates"
  else
    echo "  jsonschema not installed: schema check skipped"
  fi
else
  echo "  go not installed: the real dot-policy is not tried"
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

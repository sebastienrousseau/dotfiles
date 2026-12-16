#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# ai_tool_pin reads a tool's version from the [ai_tools] table only.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/ai_pins.sh"

WORK="$(mktemp -d -t ai-pins.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
DATA="$WORK/data.toml"
cat >"$DATA" <<'EOF'
[tools]
"codex" = "9.9.9"

[ai_tools]
"codex" = "1.2.3"
"npm:@qwen-code/qwen-code" = "0.4.5"

[later]
"opencode" = "7.7.7"
EOF

assert_equals "1.2.3" "$(ai_tool_pin codex "$DATA")" "reads the [ai_tools] value, not an earlier table's"
assert_equals "0.4.5" "$(ai_tool_pin npm:@qwen-code/qwen-code "$DATA")" "handles scoped npm keys"
assert_false "ai_tool_pin opencode '$DATA'" "a key outside [ai_tools] is not found"
assert_false "ai_tool_pin missing '$DATA'" "an absent key returns non-zero"
assert_true "[[ -n \"\$(ai_tool_pin codex)\" ]]" "the repo's own .chezmoidata.toml pins codex"

printf 'RESULTS:%s:%s:%s\n' "$TESTS_RUN" "$TESTS_PASSED" "$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

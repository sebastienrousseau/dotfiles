#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for defaults/dot_local/bin/executable_niri-dynamic-rules.
# Verifies popup matching, CLI argument handling, missing-tool guards, and
# niri event-stream dispatch using hermetic mocks (no compositor required).
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

SCRIPT="$REPO_ROOT/defaults/dot_local/bin/executable_niri-dynamic-rules"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/niri-dynamic-rules.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

test_start "niri_dynamic_rules_help_prints_usage"
out="$("$SCRIPT" --help)"
assert_equals 0 $? "--help exits 0"
assert_contains "niri-dynamic-rules" "$out" "--help mentions command name"
assert_contains "--match" "$out" "--help documents --match"

test_start "niri_dynamic_rules_rejects_bad_cli_args"
"$SCRIPT" --unknown >/dev/null 2>&1
assert_equals 2 $? "unknown flag exits 2"
"$SCRIPT" --match only-app >/dev/null 2>&1
assert_equals 2 $? "--match with missing title exits 2"

test_start "niri_dynamic_rules_default_match_rules"
assert_true "'$SCRIPT' --match zen 'Sign in - Google Accounts'" "matches zen Google sign-in"
assert_true "'$SCRIPT' --match firefox 'Sign in with GitHub'" "matches firefox GitHub sign-in"
assert_true "'$SCRIPT' --match google-chrome 'Extension: Bitwarden'" "matches chrome extension popup"
assert_true "'$SCRIPT' --match firefox 'Picture-in-Picture'" "matches firefox PiP"
assert_false "'$SCRIPT' --match kitty 'nvim README.md'" "ignores terminal window"
assert_false "'$SCRIPT' --match firefox 'Mozilla Firefox'" "ignores regular browser window"

test_start "niri_dynamic_rules_custom_filter_override_skips_blank_lines"
NIRI_DYNAMIC_RULE_FILTERS=$'\n^slack:Huddle$\n\n^foot:scratchpad$\n'
export NIRI_DYNAMIC_RULE_FILTERS
assert_true "'$SCRIPT' --match slack 'Huddle'" "custom filter matches slack Huddle"
assert_true "'$SCRIPT' --match foot 'scratchpad'" "custom filter matches foot scratchpad"
assert_false "'$SCRIPT' --match zen 'Sign in - Google Accounts'" "default rules replaced by override"
unset NIRI_DYNAMIC_RULE_FILTERS

test_start "niri_dynamic_rules_watch_errors_when_niri_or_jq_missing"
BASH_BIN="$(command -v bash)"
mkdir -p "$WORK/empty-bin"
PATH="$WORK/empty-bin" "$BASH_BIN" -c "source '$SCRIPT'; _niri_dynamic_watch" >/dev/null 2>&1
assert_equals 1 $? "missing niri returns 1"

cat >"$WORK/empty-bin/niri" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$WORK/empty-bin/niri"
PATH="$WORK/empty-bin" "$BASH_BIN" -c "source '$SCRIPT'; _niri_dynamic_watch" >/dev/null 2>&1
assert_equals 1 $? "missing jq returns 1"

test_start "niri_dynamic_rules_watch_dispatches_matching_windows_only"
mkdir -p "$WORK/mock-bin"
LOG="$WORK/niri-actions.log"
: >"$LOG"
cat >"$WORK/mock-bin/niri" <<EOF
#!/usr/bin/env bash
if [[ "\$1 \$2 \$3" == "msg --json event-stream" ]]; then
  printf '%s\n' '{"WindowOpenedOrChanged":{"window":{"id":42,"app_id":"zen","title":"Sign in - Google Accounts"}}}'
  printf '%s\n' '{"WindowOpenedOrChanged":{"window":{"id":99,"app_id":"kitty","title":"shell"}}}'
  printf '%s\n' '{"WorkspaceActivated":{"id":1}}'
else
  printf '%s\n' "\$*" >>"$LOG"
fi
EOF
chmod +x "$WORK/mock-bin/niri"
if command -v jq >/dev/null 2>&1; then
  PATH="$WORK/mock-bin:$PATH" NIRI_DYNAMIC_WIDTH="40%" NIRI_DYNAMIC_HEIGHT="55%" "$SCRIPT" --watch
  assert_equals 0 $? "--watch exits cleanly on EOF"
  log_body="$(cat "$LOG")"
  assert_contains "msg action move-window-to-floating --id 42" "$log_body" "floats matching window 42"
  assert_contains "msg action set-window-width 40% --id 42" "$log_body" "sizes width with override"
  assert_contains "msg action set-window-height 55% --id 42" "$log_body" "sizes height with override"
  assert_contains "msg action center-window --id 42" "$log_body" "centers matching window 42"
  assert_false "grep -q -- '--id 99' '$LOG'" "does not touch non-matching window 99"
else
  test_skip "niri_dynamic_rules_watch_dispatches_matching_windows_only" "jq not installed"
fi

test_summary

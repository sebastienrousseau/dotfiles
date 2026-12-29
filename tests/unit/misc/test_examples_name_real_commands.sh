#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# test-kind: behavioural
# An example shows the line `dot help` has for each command of its group, and
# stops at one that dot does not know: a command that was renamed cannot stay
# in it. A stand-in dot knows every command but $UNKNOWN.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/example-names.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/examples" "$WORK/bin"
cat >"$WORK/bin/dot" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == help ]] || exit "$([[ "$*" == "fleet drift" ]] && echo "${DRIFT:-0}" || echo 0)"
shift
[[ "$*" == "${UNKNOWN:-}" ]] || printf 'dot %s · what it does\n' "$*"
EOF

# Named one by one: the mutation run finds a script's tests by its name.
for example in \
  examples/example-dot-agent.sh \
  examples/example-dot-agents.sh \
  examples/example-dot-ai.sh \
  examples/example-dot-aliases.sh \
  examples/example-dot-appearance.sh \
  examples/example-dot-completion.sh \
  examples/example-dot-core.sh \
  examples/example-dot-diagnostics.sh \
  examples/example-dot-env-emit.sh \
  examples/example-dot-fleet.sh \
  examples/example-dot-init.sh \
  examples/example-dot-lint.sh \
  examples/example-dot-meta.sh \
  examples/example-dot-patterns.sh \
  examples/example-dot-registry.sh \
  examples/example-dot-restore.sh \
  examples/example-dot-secrets.sh \
  examples/example-dot-security.sh \
  examples/example-dot-tools.sh; do
  test_start "$(basename "$example" .sh)_stops_at_a_command_that_is_gone"
  trace_copy "$REPO_ROOT/$example" "$WORK/$example"
  # The last command of the list, so that every one before it is shown.
  last="$(awk '/_commands=\(/ { on = 1; next } on && /^\)/ { exit } on { gsub(/^ *"|"$/, ""); print }' "$REPO_ROOT/$example" | tail -n 1)"
  RC=0
  OUT="$(bash "$WORK/$example" 2>&1)" || RC=$?
  assert_equals "0" "$RC" "it passes while dot knows them all"
  assert_contains "dot $last" "$OUT" "and shows the last"
  RC=0
  OUT="$(UNKNOWN="$last" bash "$WORK/$example" 2>&1)" || RC=$?
  assert_equals "1 dot help has no command \"$last\"" "$RC $(tail -n 1 <<<"$OUT")" "it stops at one that is gone"
done

test_start "a_fleet_that_drifted_is_shown_and_no_error"
for status in 0 1; do
  assert_true "DRIFT=$status bash '$WORK/examples/example-dot-fleet.sh' >/dev/null 2>&1" "status $status"
done
assert_false "DRIFT=2 bash '$WORK/examples/example-dot-fleet.sh' >/dev/null 2>&1" "a command that failed is one"

print_summary

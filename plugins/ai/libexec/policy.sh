#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot ai policy show|check [--policy FILE] — the AI policy (ADR-025).
# show (the default) prints the rules in force for an agent in the active
# mode; check validates the file and names its modes and the active one.
# dot-policy, built from ~/.local/share/dot-policy, does the work; dot cli
# hook check is the hook that enforces it.

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"

# shellcheck source=../../../lib/dot/policy-program.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/policy-program.sh"
# shellcheck source=../../../lib/dot/source-tree.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/source-tree.sh"
policy_program=""
dot_policy_find
bin="$policy_program"
case "${1:-show}" in
  show) cmd=show ;;
  check) cmd=validate ;;
  *)
    dot_usage_error "unknown subcommand" "dot ai policy show|check [--policy FILE]"
    ;;
esac
shift || true
[[ -x "$bin" ]] || {
  ui_err "dot-policy" "$(dot_program_hint dot-policy)" >&2
  exit 1
}
exec "$bin" "$cmd" "$@"

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot agent budget show [--json]: the [budget] of the AI policy and what is
# spent of it, today and by each session of today. dot-policy judges it as it
# judges each prompt (docs/AI.md "Enforced policy").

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
[[ -x "$bin" ]] || {
  ui_err "dot-policy" "$(dot_program_hint dot-policy)" >&2
  exit 1
}
exec "$bin" budget "$@"

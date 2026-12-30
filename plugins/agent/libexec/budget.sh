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

bin="${DOT_POLICY_BIN:-$HOME/.local/bin/dot-policy}"
[[ -x "$bin" ]] || {
  ui_err "dot-policy" "not built: install Go with mise, then dot apply" >&2
  exit 1
}
exec "$bin" budget "$@"

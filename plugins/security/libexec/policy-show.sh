#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# `dot security policy show`: what the security policy asks of the dotfiles
# repository. It reads nothing but its own list; enforce-policies.sh checks it.
#
# Usage: policy-show.sh
# Exit codes: 0 shown, 64 usage.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"
# shellcheck source=policy-checks.sh
source "$SCRIPT_DIR/policy-checks.sh"

[[ $# -eq 0 ]] || dot_usage_error "unexpected argument '$1'" "dot security policy show"

ui_header "Security policy"
while IFS='|' read -r _ tool name rule; do
  ui_info "$name" "$rule"
  [[ -z "$tool" ]] || command -v "$tool" >/dev/null 2>&1 ||
    ui_warn "$tool is not installed" "this check is skipped here"
done < <(security_policy_checks)

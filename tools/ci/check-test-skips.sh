#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Usage: check-test-skips.sh <log of tests/framework/test_runner.sh>
#
# A test file that lacks a tool prints "SKIP: <why>", runs nothing and passes.
# Until v0.2.577 that hid 20 files of zsh tests: the job never installed zsh.
# Here every such line must be one of those below, or the job fails.
set -euo pipefail

# What the unit test job does without on purpose.
ALLOWED="nu is not installed
gitleaks not installed"

[[ -s "${1:-}" ]] || {
  echo "Usage: check-test-skips.sh <log of tests/framework/test_runner.sh>" >&2
  exit 2
}

skips="$(sed $'s/\033\\[[0-9;]*m//g' "$1" | grep -a '^SKIP: ' | sed 's/^SKIP: //' |
  grep -vxF -- "$ALLOWED" | LC_ALL=C sort | uniq -c)" || skips=""
[[ -n "$skips" ]] || {
  echo "every test file ran, but for: ${ALLOWED//$'\n'/, }"
  exit 0
}
echo "::error::test files that ran nothing; install what they need, or allow it in tools/ci/check-test-skips.sh" >&2
printf '%s\n' "$skips" >&2
exit 1

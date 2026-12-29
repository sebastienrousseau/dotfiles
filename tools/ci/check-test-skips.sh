#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Usage: check-test-skips.sh <log of tests/framework/test_runner.sh> <linux|macos>
#
# A test that lacks a tool prints "SKIP: <what is missing> [<test>]" and does
# not run. Until v0.2.577 that hid 20 files of zsh tests: the job never
# installed zsh. Until v0.2.581 single cases counted as passed, 63 on Linux and
# 108 on macOS. Every such line must be one that tests/allowed-skips.tsv has
# for the system, or the job fails.
set -euo pipefail

ALLOWED="${ALLOWED_SKIPS:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/tests/allowed-skips.tsv}"

[[ -s "${1:-}" && "${2:-}" =~ ^(linux|macos)$ && -f "$ALLOWED" ]] || {
  echo "Usage: check-test-skips.sh <log of tests/framework/test_runner.sh> <linux|macos>" >&2
  exit 2
}

# reasons: each skip of the log, without colours and the name of its test.
reasons() {
  sed $'s/\033\\[[0-9;]*m//g' "$1" | grep -a '^SKIP: ' | sed -e 's/^SKIP: //' -e 's/ \[[A-Za-z0-9_.-]*\]$//' || true
}

# A pattern file that is empty would match every line, so it has one that no
# reason can be.
allowed="$(awk -F'\t' -v on="$2" '$1 == on { print $2 }' "$ALLOWED")"
total="$(reasons "$1" | grep -c . || true)"
unknown="$(reasons "$1" | grep -vxF -- "${allowed:-(none)}" | LC_ALL=C sort | uniq -c)" || unknown=""
if [[ -n "$unknown" ]]; then
  echo "::error::tests that did not run; install what they need, or add it to tests/allowed-skips.tsv for $2" >&2
  printf '%s\n' "$unknown" >&2
  exit 1
fi
echo "$total skipped, each for something $2 is known to lack:"
reasons "$1" | LC_ALL=C sort | uniq -c

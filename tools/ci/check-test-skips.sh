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

# incomplete: a skip that was not read could be one that is not allowed.
incomplete() {
  echo "::error::check-test-skips: the log could not be read to its end, so the check is not complete" >&2
  exit 2
}

# The log is bytes: in UTF-8 the sed of macOS stops at one that is not text.
export LC_ALL=C
# read_reasons LOG: each skip of it, without colours and the name of its test.
# grep exits 1 when there is none.
read_reasons() {
  sed $'s/\033\\[[0-9;]*m//g' "$1" | { grep -a '^SKIP: ' || [[ $? -eq 1 ]]; } |
    sed -e 's/^SKIP: //' -e 's/ \[[A-Za-z0-9_.-]*\]$//'
}
reasons="$(read_reasons "$1")" || incomplete
if [[ -z "$reasons" ]]; then
  echo "0 skipped"
  exit 0
fi

# A pattern file that is empty would match every line, so it has one that no
# reason can be.
allowed="$(awk -F'\t' -v on="$2" '$1 == on { print $2 }' "$ALLOWED")"
total="$(wc -l <<<"$reasons" | tr -d ' ')"
unknown="$({ grep -vxF -- "${allowed:-(none)}" <<<"$reasons" || [[ $? -eq 1 ]]; } | sort | uniq -c)" || incomplete
if [[ -n "$unknown" ]]; then
  echo "::error::tests that did not run; install what they need, or add it to tests/allowed-skips.tsv for $2" >&2
  printf '%s\n' "$unknown" >&2
  exit 1
fi
echo "$total skipped, each for something $2 is known to lack:"
sort <<<"$reasons" | uniq -c

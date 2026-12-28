#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# stopwatch counts from the moment it starts. The clock is a stub `date`,
# and a `sleep` function ends the endless loop after three readings.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

FUNC_FILE="$REPO_ROOT/defaults/.chezmoitemplates/functions/interactive/stopwatch.sh"
WORK="$(mktemp -d -t dot-stopwatch.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/base" "$WORK/gnu"
ln -s "$(type -P bash)" "$WORK/base/bash"
printf '#!/bin/sh\necho "$SYSTEM"\n' >"$WORK/base/uname"
# date: the next of the times in the file, one a call.
cat >"$WORK/base/date" <<EOF
#!/usr/bin/env bash
{ read -r now; rest=""; while read -r t; do rest="\$rest\$t
"; done; } <"$WORK/times"
printf '%s' "\$rest" >"$WORK/times"
echo "\$now"
EOF
chmod +x "$WORK/base/uname" "$WORK/base/date"
cp "$WORK/base/date" "$WORK/gnu/gdate"

watch() { # SYSTEM PATH
  printf '%s\n' 1000 1000 1059 38999 >"$WORK/times"
  RC=0
  OUT="$(SYSTEM="$1" PATH="$2" bash -c '
    source "$1"
    laps=0
    sleep() { laps=$((laps + 1)); [[ "$laps" -lt 3 ]] || exit 0; }
    stopwatch' _ "$FUNC_FILE" 2>&1 | tr '\r' ' ')" || RC=$?
}

test_start "stopwatch_shows_hours_minutes_seconds"
watch Linux "$WORK/base:$PATH"
assert_equals "0: 00:00:00 00:00:59 10:33:19" "$RC:$OUT" "each reading over the last"

test_start "stopwatch_on_macos"
watch Darwin "$WORK/gnu:$WORK/base:$PATH"
assert_equals "0: 00:00:00 00:00:59 10:33:19" "$RC:$OUT" "with gdate"
OUT="$(SYSTEM=Darwin PATH="$WORK/base" bash -c 'source "$1"; stopwatch' _ "$FUNC_FILE" 2>&1)"
assert_equals "1" "$?" "without gdate it exits 1"
assert_contains "brew install coreutils" "$OUT" "and says how to get it"

print_summary

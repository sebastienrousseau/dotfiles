#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# `dot fleet push user@host` (plugins/fleet/libexec/teleport.sh), with an ssh that only
# records that it was called.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../../framework/assertions.sh"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "${WORK:?}/stubs" "$WORK/home/.dotfiles"
printf 'x\n' >"$WORK/home/.dotfiles/file"
printf '#!/bin/sh\ncat >/dev/null\necho "$@" >>"%s/ssh.log"\n' "$WORK" >"$WORK/stubs/ssh"
printf '#!/bin/sh\necho archive\n' >"$WORK/stubs/chezmoi"
chmod +x "${WORK:?}/stubs/ssh" "${WORK:?}/stubs/chezmoi"

push() {
  : >"$WORK/ssh.log"
  OUT="$(HOME="$WORK/home" PATH="$WORK/stubs:$PATH" bash "$REPO_ROOT/plugins/fleet/libexec/teleport.sh" "$@" 2>&1 </dev/null)"
  RC=$?
}

test_start "an_option_after_the_host_sends_nothing"
push me@box --dry-run
assert_equals "64" "$RC" "a usage error"
assert_contains "'--dry-run' is not taken with a host named; nothing was sent" "$OUT" "says so"
assert_equals "" "$(cat "$WORK/ssh.log")" "ssh was not run"

test_start "a_host_that_is_an_option_is_refused"
for target in "-oX@box" "me@-oX" "box" 'me@b;id'; do
  push "$target"
  assert_equals "1" "$RC" "$target is refused"
  assert_equals "" "$(cat "$WORK/ssh.log")" "$target: ssh was not run"
done

test_start "a_host_is_pushed_to"
push me@box
assert_contains "me@box" "$(cat "$WORK/ssh.log")" "ssh is run for the host"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

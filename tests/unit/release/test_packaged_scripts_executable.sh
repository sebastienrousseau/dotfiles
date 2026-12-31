#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# rpmlint refuses the .rpm when a packaged script that starts with #! cannot be
# run. pkg/rpm/dot.rpmlintrc excepts the two folders that are only sourced and
# the templates `dot cli new` makes a plugin from.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

# not_executable DIR: the scripts under DIR's plugins, scripts and bin that
# start with #! and have no executable bit. Not a template (*.tmpl): what is
# made from it is the script, and `dot cli new` makes it executable.
not_executable() {
  local file start
  find "$1/plugins" "$1/scripts" "$1/bin" -type f ! -perm -u+x ! -path '*/plugins/system/libexec/tuning/*' \
    ! -path '*/plugins/cli/templates/*.tmpl' 2>/dev/null |
    while IFS= read -r file; do
      IFS= read -r -n 2 start <"$file" || true
      [[ "$start" != '#!' ]] || printf '%s\n' "${file#"$1"/}"
    done
}

test_start "packaged_scripts_can_be_run"
assert_equals "" "$(not_executable "$REPO_ROOT")" "every script with a #! line is executable"

test_start "a_script_that_cannot_be_run_is_named"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/packaged-scripts.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/plugins/new" "$WORK/plugins/cli/templates" "$WORK/plugins/system/libexec/tuning"
printf '#!/bin/sh\n' | tee "$WORK/plugins/new/a.sh" "$WORK/plugins/system/libexec/tuning/b.sh" "$WORK/plugins/cli/templates/entry.tmpl" >/dev/null
printf 'text\n' >"$WORK/plugins/new/notes.txt"
assert_equals "plugins/new/a.sh" "$(not_executable "$WORK")" "not the sourced one, a template or a text file"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

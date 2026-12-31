#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# test-kind: structural
# dot(1): NO_COLOR=1 disables colour in every command, and so does the
# --no-color option, which sets it. A script that writes colour codes itself
# must ask NO_COLOR first; the panel of `dot doctor`, `dot doctor fix`, the
# uninstaller and seven installed tools once did not.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-no-color.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
ESC=$'\033'

# Files whose colour codes are not output of a command: shell and psql
# prompts, terminal settings and the two screen savers.
ALLOWED=" defaults/dot_bashrc defaults/dot_psqlrc scripts/tools/pipes.sh defaults/.chezmoitemplates/functions/interactive/matrix.sh "

# colour_files ROOT: the scripts under it that write colour codes.
colour_files() {
  (cd "$1" && find bin lib plugins scripts benches/bench.sh defaults install install.sh -type f \
    ! -name '*.md' ! -name '*_test.go' ! -path '*/src/*tests*' \
    -exec grep -lE '(\\0?33|\\e|\\x1b|'"$ESC"')\[[0-9;]*m' {} +) | sort
}

# asks FILE: it, or the Rust program it is a part of, reads NO_COLOR.
asks() {
  if [[ "$1" == *.rs ]]; then
    grep -rqE 'var\("NO_COLOR"\)' "$REPO_ROOT/${1%%/src/*}/src" 2>/dev/null ||
      grep -rqE 'var\("NO_COLOR"\)' "$REPO_ROOT/${1%%/tests/*}/src" 2>/dev/null
  else
    grep -q 'NO_COLOR' "$REPO_ROOT/$1"
  fi
}

test_start "a_script_with_colour_codes_asks_no_color"
wrong="" asked=0
while IFS= read -r file; do
  asked=$((asked + 1))
  [[ "$ALLOWED" != *" $file "* ]] || continue
  asks "$file" || wrong+="$file "
done < <(colour_files "$REPO_ROOT")
assert_equals "" "$wrong" "use lib/dot/ui.sh, or test NO_COLOR"
assert_true "[[ $asked -gt 10 ]]" "$asked files were asked"

# plain NAME COMMAND...: COMMAND's output holds no escape. The environment is
# empty but for a home of its own.
plain() {
  local name="$1" out
  shift
  test_start "${name}_is_plain_with_no_color"
  out="$(env -i NO_COLOR=1 HOME="$WORK" PATH="$PATH" "$@" 2>&1 </dev/null)"
  assert_true "[[ -n \"\$out\" ]]" "it printed something"
  assert_equals "0" "$(grep -c "$ESC" <<<"$out")" "and no escape"
}

BIN="$REPO_ROOT/defaults/dot_local/bin"
for tool in b64 epoch hashsum; do
  plain "$tool" bash "$BIN/executable_$tool" --help
done
# shellcheck disable=SC2016 # expanded by the shell that is started
plain platform_panel bash -c 'source "$1/lib/dot/ui.sh"; ui_init; source "$1/plugins/doctor/libexec/diagnose/platform.sh"
  _user=me _hostname_val=host _os=os _host=h _kernel=k _uptime=u _packages=p _shell=s _resolution=r _de=d
  _terminal=t _cpu=c _cpu_cores=1 _gpu=g _mem=m _arch=a; _doctor_print_platform' _ "$REPO_ROOT"
# shellcheck disable=SC2016
plain api_check bash -c 'source "$1/defaults/.chezmoitemplates/functions/api/apihealth.sh"; apihealth' _ "$REPO_ROOT"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

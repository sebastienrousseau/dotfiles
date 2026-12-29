#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016 # code for the stand-ins
# dot_install_go_helper (.chezmoitemplates/go-build-command) takes the signed
# binary of the release, else compiles, else says what is left out. It never
# fails, because chezmoi would then leave out every script after it.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/go-helper.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/source" "$WORK/tools" "$WORK/go"
for tool in basename cat chmod dirname mkdir mktemp mv rm; do ln -s "$(type -P "$tool")" "$WORK/tools/$tool"; done
# A release that has the binary when RELEASE=yes, and a Go that works when GO=yes.
cat >"$WORK/lib.sh" <<'EOF'
dot_go_path() { export GOPATH="$HOME/private-go"; }
dot_install_prebuilt_go_helper() {
  echo "$*" >"$HOME/asked"
  [ "$RELEASE" = yes ] || { echo "no signature" >&2; return 1; }
  echo released >"$3"
}
EOF
cat >"$WORK/go/go" <<'EOF'
#!/bin/sh
echo "$PWD $GOPATH" >"$HOME/compiled"
[ "$GO" = yes ] || { echo "syntax error" >&2; exit 2; }
while [ "$1" != -o ]; do shift; done
echo compiled >"$2"
EOF
chmod +x "${WORK:?}/go/go"
printf '. "%s/defaults/.chezmoitemplates/go-build-command"\ndot_install_go_helper\n' "$REPO_ROOT" >"$WORK/script"

# install VAR=value...: one install into a new home. Sets RC, OUT and BINARY.
install() {
  H="$(mktemp -d "$WORK/home.XXXXXX")"
  [[ -z "${OLD:-}" ]] || { mkdir "$H/bin" && echo old >"$H/bin/dot-x" && chmod +x "${H:?}/bin/dot-x"; }
  RC=0
  OUT="$(env -i "${TRACE_ENV[@]}" HOME="$H" PATH="$WORK/tools" SRC="$WORK/source" OUT="$H/bin/dot-x" VERSION=1.2.3 \
    WITHOUT="dot x is plain." DOT_HELPER_LIB="$WORK/lib.sh" RELEASE=no GO=no "$@" "$BASH" "$WORK/script" 2>&1)" || RC=$?
  BINARY="$(cat "$H/bin/dot-x" 2>/dev/null)"
}
with_go="PATH=$WORK/go:$WORK/tools"

test_start "the_release_binary_comes_first"
install RELEASE=yes GO=yes "$with_go"
assert_equals "0|released|dot-x 1.2.3: installed the signed release binary, $H/bin/dot-x" "$RC|$BINARY|$OUT" "it is installed"
assert_equals "dot-x 1.2.3 $H/bin/dot-x $WORK/source" "$(cat "$H/asked")" "by name, version, place and source"
assert_file_not_exists "$H/compiled" "nothing is compiled"

test_start "without_it_go_compiles"
install GO=yes "$with_go"
assert_equals "0|compiled|no signature
dot-x: compiling it instead…
dot-x 1.2.3: compiled $H/bin/dot-x" "$RC|$BINARY|$OUT" "after the reason"
assert_equals "$WORK/source $H/private-go" "$(cat "$H/compiled")" "in the source, with dot's own Go folder"
install GO=yes "$with_go" DOT_HELPER_LIB="$WORK/gone.sh"
assert_equals "0|compiled" "$RC|$BINARY" "also when the library is missing"
assert_contains "The release binary is not used: $WORK/gone.sh is missing." "$OUT" "which is said"

test_start "without_either_it_is_left_out"
install
assert_equals "0||no signature
dot-x: NOT installed, and there is no Go to compile it. dot x is plain. It is tried again once Go or mise is installed, and at the next version." \
  "$RC|$BINARY|$OUT" "no Go: said, and no failure"
install "$with_go"
assert_equals "0|" "$RC|$BINARY" "a compile error is no failure either"
assert_contains "for the reason above. dot x is plain. It is tried again at the next version." "$OUT" "it says what it is like without"
OLD=yes install "$with_go"
assert_equals "0|old" "$RC|$BINARY" "the binary of before stays"
assert_contains "The one you have is kept." "$OUT" "and is named"
assert_equals "dot-x" "$(ls "$H/bin")" "no build folder is left"

print_summary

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

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/go-helper.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/source" "$WORK/crate/src" "$WORK/tools" "$WORK/go" "$WORK/cargo"
for tool in basename cat chmod cp dirname grep mkdir mktemp mv rm; do ln -s "$(type -P "$tool")" "$WORK/tools/$tool"; done
# A release that has the binary when RELEASE=yes, and compilers that work when
# GO=yes and CARGO=yes. The rest is the shipped library.
printf 'fn main() { run() }\n' >"$WORK/crate/src/main.rs"
: >"$WORK/crate/Cargo.toml"
printf '. "%s/lib/dot/install-go-helper.sh"\n' "$REPO_ROOT" >"$WORK/lib.sh"
cat >>"$WORK/lib.sh" <<'EOF'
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
cat >"$WORK/cargo/cargo" <<'EOF'
#!/bin/sh
echo "$PWD $DOT_VERSION $*" >"$HOME/compiled"
[ "$CARGO" = yes ] || { echo "error: edition2024 is required" >&2; exit 101; }
mkdir -p "$CARGO_TARGET_DIR/release"
echo compiled >"$CARGO_TARGET_DIR/release/crate"
EOF
chmod +x "${WORK:?}/go/go" "${WORK:?}/cargo/cargo"
printf '. "%s/defaults/.chezmoitemplates/go-build-command"\ndot_install_go_helper\n' "$REPO_ROOT" >"$WORK/script"

# install VAR=value...: one install into a new home. Sets RC, OUT and BINARY.
install() {
  H="$(mktemp -d "$WORK/home.XXXXXX")"
  [[ -z "${OLD:-}" ]] || { mkdir "$H/bin" && echo old >"$H/bin/dot-x" && chmod +x "${H:?}/bin/dot-x"; }
  RC=0
  OUT="$(env -i "${TRACE_ENV[@]}" HOME="$H" PATH="$WORK/tools" SRC="$WORK/source" OUT="$H/bin/dot-x" VERSION=1.2.3 \
    WITHOUT="dot x is plain." DOT_HELPER_LIB="$WORK/lib.sh" RELEASE=no GO=no CARGO=no "$@" "$BASH" "$WORK/script" 2>&1)" || RC=$?
  BINARY="$(cat "$H/bin/dot-x" 2>/dev/null)"
}
with_go="PATH=$WORK/go:$WORK/tools"
with_cargo=("PATH=$WORK/cargo:$WORK/tools" "SRC=$WORK/crate")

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
OLD=yes install
assert_equals "0|old" "$RC|$BINARY" "an older one stays"
assert_contains "no Go to compile it. The one you have is kept." "$OUT" "and is not said to be missing"
install "$with_go"
assert_equals "0|" "$RC|$BINARY" "a compile error is no failure either"
assert_contains "for the reason above. dot x is plain. It is tried again at the next version." "$OUT" "it says what it is like without"
OLD=yes install "$with_go"
assert_equals "0|old" "$RC|$BINARY" "the binary of before stays"
assert_contains "The one you have is kept." "$OUT" "and is named"
assert_equals "dot-x" "$(ls "$H/bin")" "no build folder is left"

test_start "a_rust_helper_is_compiled_by_cargo"
install CARGO=yes "${with_cargo[@]}"
assert_equals "0|compiled|no signature
dot-x: compiling it instead…
dot-x 1.2.3: compiled $H/bin/dot-x" "$RC|$BINARY|$OUT" "after the reason, too"
assert_equals "$WORK/crate 1.2.3 build --quiet --release --locked" "$(cat "$H/compiled")" "in its source, at this version, as locked"
assert_equals "Cargo.toml src" "$(cd "$WORK/crate" && echo *)" "and nothing is left there"
assert_true "[[ -x '$H/bin/dot-x' ]]" "the binary is executable"
install CARGO=yes "SRC=$WORK/crate" "CARGO_HOME=$WORK/rustup"
assert_contains "there is no Rust (cargo) to compile it. dot x is plain. It is tried again once Rust or mise is installed" "$OUT" "no cargo: said"
assert_equals "0|" "$RC|$BINARY" "and no failure"
mkdir -p "$WORK/rustup" && ln -s "$WORK/cargo" "$WORK/rustup/bin"
install CARGO=yes "SRC=$WORK/crate" "CARGO_HOME=$WORK/rustup"
assert_equals "0|compiled" "$RC|$BINARY" "a rustup that was installed in this very apply is found"

test_start "a_rust_helper_that_does_not_compile_stops_nothing"
install "${with_cargo[@]}"
assert_equals "0|" "$RC|$BINARY" "no failure"
assert_contains "edition2024 is required" "$OUT" "cargo's reason is shown"
assert_contains "for the reason above. dot x is plain." "$OUT" "and what it means"
OLD=yes install "${with_cargo[@]}"
assert_equals "0|old|dot-x" "$RC|$BINARY|$(ls "$H/bin")" "the binary of before stays, alone"

test_start "go_files_left_from_an_older_release_are_not_compiled"
: >"$WORK/crate/main.go"
install GO=yes CARGO=yes "PATH=$WORK/go:$WORK/cargo:$WORK/tools" "SRC=$WORK/crate"
assert_equals "0|compiled" "$RC|$BINARY" "the program is compiled"
assert_contains "build --quiet --release --locked" "$(cat "$H/compiled")" "by cargo"

print_summary

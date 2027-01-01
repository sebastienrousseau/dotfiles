#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-needs: cargo network
# shellcheck disable=SC1090,SC1091
# What an apply puts of dot's compiled programs into a home: enough to compile
# them, no tests, and of the same digest as the checkout, or the release's
# binary would be refused as built from other source. The Go files of a program
# that is Rust now go. chezmoi is only asked: nothing is applied.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$REPO_ROOT/lib/dot/install-go-helper.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/helper-sources.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
H="$WORK/home" SRC="$WORK/src" SHARE="$REPO_ROOT/defaults/dot_local/share"
mkdir -p "$SRC/dot_local/share" "$H/.local/share"
cp -R "$REPO_ROOT"/defaults/.chezmoi{ignore.tmpl,remove,data.toml,templates} "$SRC/"
for name in dot-ui dot-ai dot-mcp dot-policy; do
  cp -R "$SHARE/$name" "$SRC/dot_local/share/"
done
cz() {
  env -i HOME="$H" PATH="$PATH" chezmoi --config /dev/null --config-format toml --source "$SRC" \
    --destination "$H" --persistent-state "$WORK/state.boltdb" --cache "$WORK/cache" "$@" 2>&1
}

test_start "a_home_gets_the_sources_the_release_was_built_from"
managed="$(cz managed --include files)"
for name in dot-ui dot-ai dot-mcp dot-policy; do
  while IFS= read -r file; do
    mkdir -p "$WORK/copy/$(dirname "$file")"
    cp "$SHARE/${file#.local/share/}" "$WORK/copy/$file"
  done < <(grep "^\.local/share/$name/" <<<"$managed" | grep -v '/\(python\|node\)/\|install-servers')
  assert_equals "$(dot_helper_source_digest "$SHARE/$name")" \
    "$(dot_helper_source_digest "$WORK/copy/.local/share/$name")" "$name has the same digest there"
done
TUI="$WORK/copy/.local/share/dot-ai"
assert_file_exists "$TUI/src/main.rs" "the source is there"

test_start "the_digest_is_the_same_in_every_language"
# A language that sorts a_b before a/b, as most do and C does not.
locale="$(locale -a 2>/dev/null | grep -m 1 -iE '^(en_US|en_GB|de_DE|fr_FR)\.utf-?8$')"
if [[ -n "$locale" ]]; then
  for name in dot-ui dot-ai dot-mcp dot-policy; do
    assert_equals "$(LC_ALL=C dot_helper_source_digest "$SHARE/$name")" \
      "$(unset LC_ALL && export LANG="$locale" LC_COLLATE="$locale" && dot_helper_source_digest "$SHARE/$name")" "$name, in $locale"
  done
else
  test_skip "no such language is installed"
fi

test_start "a_home_gets_no_tests_of_a_program"
assert_equals "" "$(cd "$WORK/copy" && grep -rl '^#\[test\]$' . || true)" "no file of tests alone"
assert_equals "" "$(cd "$TUI" && find . -name tests -o -name fuzz -o -name data)" "and no folder of them"

test_start "a_program_compiles_from_what_a_home_gets"
if command -v cargo >/dev/null 2>&1 && cargo --version >/dev/null 2>&1; then
  out="$(cd "$TUI" && CARGO_TARGET_DIR="$WORK/target" cargo check --quiet --locked 2>&1)"
  assert_equals "0|" "$?|$out" "dot-ai, without a warning"
else
  test_skip "cargo is not installed"
fi

test_start "the_go_files_of_a_program_in_rust_go"
for name in dot-ui dot-ai-tui; do
  mkdir -p "$H/.local/share/$name/testdata/fuzz"
  touch "$H/.local/share/$name"/{main.go,main_test.go,go.mod,go.sum,notes.txt,testdata/fuzz/seed}
done
touch "$H/.local/share/dot-ai-tui/Cargo.toml"
gone="$(cz status --exclude scripts | sed -n 's/^ D .local.share.//p' | paste -sd' ' -)"
assert_equals "dot-ai-tui/Cargo.toml dot-ai-tui/go.mod dot-ai-tui/go.sum dot-ai-tui/main.go dot-ai-tui/main_test.go dot-ai-tui/testdata \
dot-ui/go.mod dot-ui/go.sum dot-ui/main.go dot-ui/main_test.go dot-ui/testdata" "$gone" "with all of the folder dot-ai had before, and no note of yours"

print_summary

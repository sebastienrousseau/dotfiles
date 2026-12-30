#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# docs/packaging.md works as written (P1.23, drill A2): its commands for a
# release tarball and for a checkout run here, on an archive packed from this
# tree. The ones that install packages run in install-routes.yml. Then, on
# made-up documents, that tools/ci/drill-packager.sh fails when a command does.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

WORK="$(mktemp -d -t dot-drill.XXXXXX)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" TMPDIR="$WORK/tmp"
mkdir -p "$HOME" "$TMPDIR"

drill() {
  RC=0
  OUT="$(bash "$REPO_ROOT/tools/ci/drill-packager.sh" "$@" 2>&1)" || RC=$?
}
# document LINE...: a packaging guide of these lines.
document() {
  printf '%s\n' "$@" >"$WORK/doc.md"
  export DOT_PACKAGING_DOC="$WORK/doc.md"
}

test_start "every_command_block_of_the_guide_is_drilled"
drill --list
assert_equals "0|archive checkout release debian fedora arch homebrew nix" "$RC|$(paste -sd' ' - <<<"$OUT")" "on these systems"

version="$(config_query "$REPO_ROOT/defaults/.chezmoidata.toml" 'd["dotfiles_version"]')"
test_start "the_guide_works_from_a_checkout"
drill checkout "$version"
assert_equals "0" "$RC" "make, install and installcheck: $(tail -n 3 <<<"$OUT")"

if tar --version 2>/dev/null | grep -q GNU && command -v zip >/dev/null 2>&1; then
  test_start "the_guide_works_from_the_release_tarball"
  bash "$REPO_ROOT/tools/release/pack-dot.sh" --version "$version" --output "$WORK/dist" >/dev/null 2>&1
  drill archive "$version" "$WORK/dist/dot-$version.tar.gz"
  assert_equals "0" "$RC" "install, smoke, installcheck and uninstall: $(tail -n 3 <<<"$OUT")"
else
  echo "SKIP: GNU tar or zip is not installed"
fi

test_start "the_blocks_of_a_system_share_a_shell"
document '<!-- drill: all -->' '```sh' 'version=1.0.0' '```' \
  'Text.' '' '<!-- drill: mine -->' '```sh' 'cd docs' 'kept=yes' '```' \
  '<!-- drill: other -->' '```sh' 'false' '```' '```' 'false: a listing, not commands' '```' \
  '<!-- drill: mine -->' '```sh' 'echo "$version $kept ${PWD##*/}"' '```'
drill mine 2.0.0
assert_equals "0" "$RC" "and another system's commands do not run"
assert_contains "
2.0.0 yes docs
" "$OUT" "the version is the one asked for"

# A Mac's tar leaves the pipe at the archive's end mark, though the other tar
# may still write what fills its last block.
if command -v python3 >/dev/null 2>&1; then
  test_start "a_tar_that_leaves_early_spoils_no_copy"
  mkdir -p "$WORK/stubs"
  TAR="$(command -v tar)"
  cat >"$WORK/stubs/tar" <<EOF
#!/usr/bin/env bash
if [[ "\$1" == -xf ]]; then
  exec python3 -c 'import sys, tarfile
for member in (archive := tarfile.open(fileobj=sys.stdin.buffer, mode="r|")): archive.extract(member, sys.argv[1])' "\$4"
fi
"$TAR" "\$@" && sleep 1 && head -c 200000 /dev/zero
EOF
  chmod +x "$WORK/stubs/tar"
  PATH="$WORK/stubs:$PATH" drill mine 2.0.0
  assert_equals "0" "$RC" "the drill goes on: $(tail -n 2 <<<"$OUT")"
fi

test_start "a_command_that_fails_fails_the_drill"
document '<!-- drill: mine -->' '```sh' 'make no-such-target' 'echo reached' '```'
drill mine 1.0.0
assert_equals "1" "$RC" "with the last command not run"
assert_equals "0" "$(grep -c '^+ echo reached' <<<"$OUT")" "and not even tried"
document '<!-- drill: mine -->' '```sh' 'false | cat' '```'
drill mine 1.0.0
assert_equals "1" "$RC" "also inside a pipe"

test_start "a_block_nobody_drills_is_refused"
document '<!-- drill: mine -->' '```sh' 'true' '```' '```sh' 'true' '```'
drill --list
assert_equals "1" "$RC" "no comment"
assert_contains "line 5: no drill comment" "$OUT" "and the line is named"
document '<!-- drill: skip -->' '```sh' 'true' '```'
drill --list
assert_equals "1" "$RC" "a skip without a reason"
document '<!-- drill: mine -->' 'Text between.' '```sh' 'true' '```'
drill --list
assert_equals "1" "$RC" "a comment that is not directly above the block"
document '<!-- drill: skip, needs a printer -->' '```sh' 'true' '```'
drill --list
assert_equals "0|" "$RC|$OUT" "a skip with a reason is allowed"

test_start "usage"
document '<!-- drill: mine -->' '```sh' 'true' '```'
for args in "" "mine" "mine 1.0" "theirs 1.0.0" "mine 1.0.0 /no/such/file" "mine 1.0.0 $WORK/doc.md more"; do
  read -r -a words <<<"$args"
  drill ${words[@]+"${words[@]}"}
  assert_equals "2" "$RC" "'$args' is a usage error"
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

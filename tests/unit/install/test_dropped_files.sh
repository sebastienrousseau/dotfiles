#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# A file that a release stops installing goes from the homes that have it,
# unless its owner changed it (defaults/.chezmoiremove with
# .chezmoitemplates/dropped-files), and a release that drops one without saying
# so does not pass (tools/ci/check-dropped-targets.py). ~/.local/bin/ip of
# 0.2.482 hid the system's `ip` until 0.2.581, because nothing looked.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-dropped.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
sha() { python3 -c 'import hashlib,sys; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())'; }

# ── what chezmoi removes ────────────────────────────────────────────────
if command -v chezmoi >/dev/null 2>&1; then
  SRC="$WORK/src" H="$WORK/home"
  mkdir -p "$SRC/.chezmoitemplates" "$H/.local/bin" "$H/.config"
  cp "$REPO_ROOT/defaults/.chezmoiremove" "$SRC/"
  printf '# about\n.local/bin/%s %s %s\n' ours "$(echo first | sha)" "$(echo second | sha)" \
    changed "$(echo first | sha)" "$(echo second | sha)" link "$(echo first | sha)" "$(echo second | sha)" \
    unreadable "$(echo first | sha)" "$(echo second | sha)" gone "$(echo first | sha)" "$(echo second | sha)" |
    awk '!seen[$0]++' >"$SRC/.chezmoitemplates/dropped-files"
  echo second >"$H/.local/bin/ours"
  echo mine >"$H/.local/bin/changed"
  echo first >"$H/.config/elsewhere"
  ln -s ../../.config/elsewhere "$H/.local/bin/link"
  echo first >"$H/.local/bin/unreadable" && chmod 000 "$H/.local/bin/unreadable"
  # What the next apply would do. It is only asked: nothing is applied here.
  would() {
    env -i HOME="$H" PATH="$PATH" chezmoi --source "$SRC" --destination "$H" --cache "$WORK/cache" \
      --persistent-state "$WORK/state.boltdb" --config "$WORK/none.toml" status 2>&1
  }
  test_start "only_a_file_that_is_still_ours_goes"
  assert_equals " D .local/bin/ours" "$(would)" \
    "not a changed one, a link of the same name, one that cannot be read, or one that is not there"

  test_start "the_ip_of_an_old_release_goes"
  if git -C "$REPO_ROOT" show v0.2.482:dot_local/bin/executable_ip >"$H/.local/bin/ip" 2>/dev/null; then
    cp "$REPO_ROOT/defaults/.chezmoitemplates/dropped-files" "$SRC/.chezmoitemplates/"
    assert_equals " D .local/bin/ip" "$(would)" "with the list of this release"
  else
    assert_true true "skipped: this checkout has no tags"
  fi
fi

# ── what a release may drop ─────────────────────────────────────────────
FIX="$WORK/fixture"
LIST="$FIX/tools/ci/shipped-targets.txt"
mkdir -p "$FIX/tools/ci" "$FIX/defaults/.chezmoitemplates" "$FIX/defaults/private_dot_config/exact_tool" "$FIX/defaults/dot_local/bin"
: >"$FIX/defaults/dot_bashrc.tmpl"
: >"$FIX/defaults/run_after_x.sh"
: >"$FIX/defaults/private_dot_config/exact_tool/a.toml"
: >"$FIX/defaults/dot_local/bin/remove_update"
printf '# static\n.old\n{{ if x }}\n' >"$FIX/defaults/.chezmoiremove"
printf '# about\n.local/bin/ip %064d\n' 0 >"$FIX/defaults/.chezmoitemplates/dropped-files"
printf '# list\n' >"$LIST"
check() {
  RC=0
  OUT="$(python3 "$REPO_ROOT/tools/ci/check-dropped-targets.py" --root "$FIX" "$@" 2>&1)" || RC=$?
}

test_start "a_new_file_is_put_on_the_list"
check
assert_equals 1 "$RC" "until then the check fails"
assert_contains ".bashrc: new; add it with --update" "$OUT" "and says how"
check --update
assert_equals "0 # list .bashrc .config/tool/a.toml" "$RC $(paste -sd' ' - <"$LIST")" "--update adds the targets, and no scripts"

test_start "a_dropped_file_must_be_accounted_for"
printf '.old/below\n.local/bin/update\n.local/bin/ip\n.config/tool/gone.toml\n.kept\ta reason\n' >>"$LIST"
check
assert_equals 0 "$RC" "removed four ways, or kept with a reason: $OUT"
echo .config/forgotten >>"$LIST"
check
assert_equals 1 "$RC" "one that is not fails the release"
assert_contains ".config/forgotten: is not installed any more, and stays in every home" "$OUT" "by name"
sed -i.bak '/forgotten/d' "$LIST"

test_start "a_line_that_contradicts_the_release_is_refused"
printf '.bashrc\n.local/bin/zig 123\n' >>"$FIX/defaults/.chezmoitemplates/dropped-files"
check
assert_contains ".bashrc: is installed and removed at once" "$OUT" "a file that this release installs"
assert_contains ".local/bin/zig: needs the SHA-256" "$OUT" "a line without a whole hash"
sed -i.bak 's/^\.bashrc$/.bashrc\treason/' "$LIST"
check
assert_contains ".bashrc: is installed, so it needs no reason" "$OUT" "a reason that is out of date"

test_start "this_release_passes"
RC=0
OUT="$(python3 "$REPO_ROOT/tools/ci/check-dropped-targets.py" 2>&1)" || RC=$?
assert_equals 0 "$RC" "$OUT"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

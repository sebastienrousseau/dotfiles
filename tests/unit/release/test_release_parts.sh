#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# tools/release/parts.py: the tree of this commit, taken apart into folders and
# put together again from the list alone, is the same tree, and its dot runs.
# A part that was changed, is missing or would land elsewhere copies nothing.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-release-parts.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" NO_COLOR=1
mkdir -p "$HOME" "$WORK/whole" "$WORK/parts"
PARTS="$REPO_ROOT/tools/release/parts.py"
# dot session needs a terminal runtime, and a computer may have none.
mkdir -p "${WORK:?}/bin"
printf '#!/bin/sh\nexit 0\n' >"${WORK:?}/bin/tmux"
chmod +x "${WORK:?}/bin/tmux"
export PATH="$WORK/bin:$PATH"

# The files that git tracks: a folder can hold what a build left there.
(cd "$REPO_ROOT" && git ls-files -z -- bin lib plugins scripts schemas defaults .chezmoiroot | tar --null -T - -cf -) |
  tar -xf - -C "$WORK/whole"
python3 "$PARTS" list --root "$WORK/whole" --commit 0123abc >"$WORK/list.json"
cp -R "$WORK/whole" "$WORK/host"
while IFS=$'\t' read -r name path; do
  mv "$WORK/host/$path" "$WORK/parts/$name"
done < <(python3 -c 'import json,sys
for p in json.load(open(sys.argv[1]))["parts"]: print(p["name"], p["path"], sep="\t")' "$WORK/list.json")

# put_together: the parts into a new copy of the host, in $WORK/tree.
put_together() {
  rm -rf "${WORK:?}/tree"
  cp -R "$WORK/host" "$WORK/tree"
  OUT="$(python3 "$PARTS" assemble --list "${LIST:-$WORK/list.json}" --from "$WORK/parts" --to "$WORK/tree" 2>&1)"
  RC=$?
}
nothing_was_copied() { [[ -z "$(ls "$WORK/tree/plugins" 2>/dev/null)" ]]; }

test_start "the_list_names_every_part"
assert_equals "$(find "$REPO_ROOT/plugins" -mindepth 2 -maxdepth 2 -name dot-plugin.toml | wc -l | tr -d ' ')" \
  "$(grep -c '"path": "plugins/' "$WORK/list.json")" "each folder of plugins/"
assert_equals 4 "$(grep -c '"path": "defaults/dot_local/share/' "$WORK/list.json")" "and the four programs"
assert_equals "$(grep -c '"name"' "$WORK/list.json")" "$(sort -u <<<"$(grep '"name"' "$WORK/list.json")" | grep -c .)" "each once"

test_start "what_a_build_left_is_no_part"
git -C "$WORK/whole" init -q
git -C "$WORK/whole" add -A -f
git -C "$WORK/whole" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm x
at="$(git -C "$WORK/whole" rev-parse HEAD)"
assert_equals "" "$(python3 "$PARTS" list --root "$WORK/whole" | sed "s/$at/0123abc/" | diff - "$WORK/list.json")" "the commit is the one that git says"
mkdir -p "$WORK/whole/plugins/top/__pycache__"
touch "$WORK/whole/plugins/top/__pycache__/left.pyc"
assert_equals "" "$(python3 "$PARTS" list --root "$WORK/whole" --commit 0123abc | diff - "$WORK/list.json")" "the list of a used checkout is the same"
rm -rf "${WORK:?}/whole/.git" "${WORK:?}/whole/plugins/top/__pycache__"

test_start "a_tree_from_the_list_alone_is_the_same_tree"
put_together
assert_equals 0 "$RC" "it is put together: $OUT"
assert_equals "" "$(diff -r "$WORK/whole" "$WORK/tree" 2>&1 | head -3)" "file for file"
assert_equals "$(cd "$WORK/whole" && find . -type f -perm -100 | sort)" "$(cd "$WORK/tree" && find . -type f -perm -100 | sort)" \
  "and what could be run can be run"
assert_equals 0 "$(
  bash "$WORK/tree/bin/dot" session list >/dev/null 2>&1
  echo $?
)" "its dot runs"

test_start "a_list_with_a_wrong_digest_is_refused"
python3 -c 'import json, sys
listed = json.load(open(sys.argv[1]))
listed["parts"][0]["sha256"] = "0" * 64
json.dump(listed, open(sys.argv[2], "w"))' "$WORK/list.json" "$WORK/bad.json"
LIST="$WORK/bad.json" put_together
assert_contains "is not what the list says; nothing was copied" "$OUT" "also when each file is right"

test_start "a_changed_part_copies_nothing"
echo '# one more line' >>"$WORK/parts/dot-theme/dot-theme"
put_together
assert_equals 1 "$RC" "refused"
assert_contains "dot-theme is not what the list says: dot-theme is another file" "$OUT" "by name, and the file"
assert_true "nothing_was_copied" "and the parts before it are not there either"
sed -i.bak '$d' "$WORK/parts/dot-theme/dot-theme" && rm "$WORK/parts/dot-theme/dot-theme.bak"

test_start "a_part_that_can_no_longer_be_run_is_a_change"
chmod -x "$WORK/parts/dot-theme/dot-theme"
put_together
assert_equals 1 "$RC" "refused"
chmod +x "$WORK/parts/dot-theme/dot-theme"

test_start "a_file_too_many_and_a_link_are_refused"
touch "$WORK/parts/dot-top/extra"
put_together
assert_equals 1 "$RC" "one that the list does not know"
assert_contains "extra is not in the list" "$OUT" "by its name"
rm "$WORK/parts/dot-top/extra"
ln -s /etc "$WORK/parts/dot-top/extra"
put_together
assert_contains "is a link" "$OUT" "a link out of the part"
rm "$WORK/parts/dot-top/extra"

test_start "a_missing_file_is_named"
mv "$WORK/parts/dot-top/dot-top" "$WORK/away"
put_together
assert_contains "dot-top is missing" "$OUT" "the file"
mv "$WORK/away" "$WORK/parts/dot-top/dot-top"

test_start "each_part_has_its_licences"
assert_equals "1 1 []" "$(python3 - "$WORK/list.json" <<'PYTHON'
import json, sys
parts = {p["name"]: {l[68:]: l[:64] for l in p["files"]} for p in json.load(open(sys.argv[1]))["parts"]}
names = ("LICENSE-APACHE", "LICENSE-MIT")
print(*(len({files.get(name) for files in parts.values()}) for name in names),
      [part for part, files in parts.items() if not all(files.get(name) for name in names)])
PYTHON
)" "each has both, and all have the same text"

test_start "a_list_of_another_form_is_refused"
sed 's|release/parts.v1|release/parts.v9|' "$WORK/list.json" >"$WORK/bad.json"
LIST="$WORK/bad.json" put_together
assert_contains "the list is not release/parts.v1" "$OUT" "and says which one it reads"

test_start "a_missing_part_is_named"
mv "$WORK/parts/dot-fleet" "$WORK/away"
put_together
assert_equals "1 yes" "$RC $([[ "$OUT" == *dot-fleet* ]] && echo yes)" "and nothing is copied"
mv "$WORK/away" "$WORK/parts/dot-fleet"

test_start "no_part_leaves_the_tree"
sed 's|"path": "plugins/top"|"path": "../top"|' "$WORK/list.json" >"$WORK/bad.json"
LIST="$WORK/bad.json" put_together
assert_contains "outside of the tree" "$OUT" "a path that climbs out"
assert_file_not_exists "$WORK/top" "is not written"

test_start "what_is_there_is_not_written_over"
python3 "$PARTS" assemble --list "$WORK/list.json" --from "$WORK/parts" --to "$WORK/whole" >"$WORK/out" 2>&1
assert_contains "is there already" "$(cat "$WORK/out")" "a tree that has the parts stays as it is"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

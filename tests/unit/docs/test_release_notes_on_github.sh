#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# tools/ci/check-release-notes.py on a release that gh holds: it reads the
# release, stores the corrected notes and title, and says what gh refused. gh is
# a stand-in, on a PATH with nothing else: no release is read or changed.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! PYTHON="$(python3 -c 'import sys; print(sys.executable)' 2>/dev/null)"; then
  test_start "release_notes_on_github"
  test_skip "python3 is not installed"
  print_summary
  exit 0
fi
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/release_notes_on_github.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
SUM="$(printf 'a%.0s' {1..64})"
TAIL='**Full Changelog**: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.565...v0.2.566'
mkdir -p "$WORK/bin"
cat >"$WORK/bin/gh" <<END_GH
#!$PYTHON
import json, os, sys
work, words = "$WORK", sys.argv[1:]
print(*[os.path.basename(w) if os.sep + "tmp" in w else w for w in words], file=open(work + "/asked", "a"))
if os.path.exists(work + "/refuse"):
    print("HTTP 403", file=sys.stderr)
    sys.exit(4)
path = work + "/release.json"
release = json.load(open(path))
if words[1] == "view":
    print(json.dumps(release))
else:
    notes = words[words.index("--notes-file") + 1]
    open(work + "/notes", "w").write(notes)
    release["body"] = open(notes).read()
    if "--title" in words:
        release["name"] = words[words.index("--title") + 1]
    json.dump(release, open(path, "w"))
END_GH
chmod +x "${WORK:?}/bin/gh"
# release NAME BODY; check ARG...: sets OUT and RC.
release() {
  "$PYTHON" -c 'import json, sys
json.dump({"name": sys.argv[2], "body": sys.argv[3], "assets": [{"name": "dot.tar.gz", "digest": "sha256:" + sys.argv[4]}]}, open(sys.argv[1], "w"))' \
    "$WORK/release.json" "$1" "$2" "$SUM"
}
check() {
  : >"$WORK/asked"
  RC=0
  OUT="$(env -i HOME="$WORK" TMPDIR="$WORK" PATH="$WORK/bin" "$PYTHON" "$REPO_ROOT/tools/ci/check-release-notes.py" v0.2.566 "$@" 2>&1)" || RC=$?
}
stored() { "$PYTHON" -c 'import json, sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$WORK/release.json" "$1"; }
BODY="## Highlights ⭐️

* Something.

## What's Changed
* a change
"

test_start "the_notes_on_github_are_read_and_not_changed"
release "dotfiles 0.2.566" "$BODY
$TAIL"
check
assert_equals "1|v0.2.566: no '## Checksums' section" "$RC|$OUT" "what is missing is named"
assert_equals "release view v0.2.566 -R sebastienrousseau/dotfiles --json name,body,assets" "$(cat "$WORK/asked")" "and gh was asked once"

test_start "the_corrected_notes_and_title_are_stored"
release "v0.2.566" "$BODY
${TAIL/sebastienrousseau\/dotfiles/me/mine}"
check --fix --fix-title --repo me/mine
assert_equals "0" "$RC" "$OUT"
assert_contains "Checksums and Full Changelog rebuilt from 1 assets" "$OUT" "it says what it did"
assert_contains "$SUM  dot.tar.gz" "$(stored body)" "with the sum GitHub gives"
assert_equals "dotfiles 0.2.566" "$(stored name)" "and the title"
assert_equals "3" "$(grep -c -- '-R me/mine' "$WORK/asked")" "of the repository that was named, and read again"
assert_file_not_exists "$(cat "$WORK/notes")" "the notes are left nowhere"
release "v0.2.566" "$BODY
$TAIL"
check --fix
assert_equals "1|v0.2.566" "$RC|$(stored name)" "a title is changed only when asked"

test_start "sections_and_sums_that_do_not_fit_are_named"
release "dotfiles 0.2.566" "## Highlights ⭐️

## Checksums

\`\`\`text
$SUM  dot.tar.gz
$SUM  gone.zip
\`\`\`

## What's Changed

$TAIL"
check
assert_contains "'## Checksums' comes before '## What's Changed'" "$OUT" "the order"
assert_contains "Checksums lists gone.zip, which is not an asset" "$OUT" "and a file that is not there"

test_start "a_refusal_of_github_is_not_a_result"
: >"$WORK/refuse"
check --fix
assert_equals "2" "$RC" "neither good nor bad notes"
assert_contains "v0.2.566: Command " "$OUT" "but gh's status"
assert_not_contains "Traceback" "$OUT" "in one line"

print_summary

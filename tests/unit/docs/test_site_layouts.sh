#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# tools/docs/site-layouts.py: the theme of the sites as it was published, with
# our layouts beside it and our two stylesheets at the end of its own.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/site-layouts.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
SITE="$REPO_ROOT/docs/site"
layouts() { python3 -B "$REPO_ROOT/tools/docs/site-layouts.py" "$@" 2>&1; }

test_start "the_theme_stays_and_ours_win_over_it"
layouts "$WORK/out"
assert_equals "0" "$?" "it ends well"
assert_equals "" "$(cd "$SITE/themes/opensource/_layouts" && find . -type f ! -name styles.css | while IFS= read -r file; do
  [[ -f "$SITE/layouts/$file" ]] || cmp "$file" "$WORK/out/$file" 2>&1
done)" "each file of the theme is as published"
assert_equals "True True" "$(python3 - "$SITE" "$WORK/out/styles.css" <<'PY'
import pathlib, sys
site, built = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]).read_bytes()
theme = (site / "themes/opensource/_layouts/styles.css").read_bytes()
ours = b"".join(b"\n" + (site / "layouts" / name).read_bytes() for name in ("dot-colours.css", "dot-docs.css"))
print(built.startswith(theme), built[len(theme):] == ours)
PY
)" "its stylesheet comes first, then the colours and the menu, in that order"

test_start "without_a_folder_it_says_what_it_takes"
out="$(layouts)"
assert_equals "64" "$?" "that is a usage error"
assert_contains "Usage: site-layouts.py FOLDER" "$out" "with the words it takes"

print_summary

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# The two helpers of tools/ci/drill-upgrade.sh: upgrade-state.py, which decides
# whether an update kept its promises, and release-stand-in.py, which answers in
# GitHub's place for a release that is not public yet.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/upgrade-state.XXXXXX")"
SERVER=""
trap '[[ -z "$SERVER" ]] || kill "$SERVER" 2>/dev/null; rm -rf "${WORK:?}"' EXIT
H="$WORK/home"
mkdir -p "$H/made"

# check COMMAND ARG...: OUT and RC of upgrade-state.py.
check() {
  RC=0
  OUT="$(HOME="$H" python3 "$REPO_ROOT/tools/ci/upgrade-state.py" "$@" 2>&1)" || RC=$?
}
snapshot() { printf '%s\n' "$H/file" "$H/link" "$H/mode" "$H/gone" | HOME="$H" python3 "$REPO_ROOT/tools/ci/upgrade-state.py" snapshot; }
digest() { { sha256sum "$1" 2>/dev/null || shasum -a 256 "$1"; } | cut -d' ' -f1; }
reset() {
  echo old >"$H/file"
  echo run >"$H/mode"
  chmod 600 "$H/mode"
  ln -sfn file "$H/link"
}
reset
snapshot >"$WORK/before"

test_start "a_home_that_did_not_change_is_the_same"
snapshot >"$WORK/after"
check same "$WORK/before" "$WORK/after"
assert_equals "0 " "$RC $OUT" "nothing to say"

test_start "every_kind_of_change_is_seen"
echo new >"$H/file" && chmod 644 "$H/mode" && ln -sfn mode "$H/link" && echo x >"$H/gone"
snapshot >"$WORK/after"
check same "$WORK/before" "$WORK/after"
assert_equals 1 "$RC" "it fails"
assert_equals "  changed: $H/file|  changed: $H/gone|  changed: $H/link|  changed: $H/mode" "$(paste -sd'|' - <<<"$OUT")" "content, a new file, a link and permissions"

test_start "a_rollback_has_to_put_back_what_the_apply_saved"
echo mine >"$H/unmanaged"
{
  printf 'file\t644\tx\tfile\nlink\t-\tx\tlink\nfile\t600\tx\tmode\nabsent\t-\t-\tgone\nabsent\t-\t-\tmade\ndir\t755\t-\t.config\n'
  printf 'file\t%s\t%s\tunmanaged\n' "$(stat -c %a "$H/unmanaged" 2>/dev/null || stat -f %Lp "$H/unmanaged")" "$(digest "$H/unmanaged")"
} >"$WORK/manifest"
check restored "$WORK/before" "$WORK/manifest"
assert_equals 1 "$RC" "not one of them is as it was"
assert_equals 4 "$(grep -c "not put back" <<<"$OUT")" "and each is named, but not a folder that other files keep"
reset
rm -f "$H/gone"
check restored "$WORK/before" "$WORK/manifest"
assert_equals "0 " "$RC $OUT" "all of it is back"
echo changed >"$H/unmanaged"
check restored "$WORK/before" "$WORK/manifest"
assert_contains "$H/unmanaged" "$OUT" "a file that was the user's own counts too"
check restored "$WORK/before" "$WORK/manifest" "$H/unmanaged"
assert_equals 0 "$RC" "unless it is excepted"

test_start "the_doctor_may_not_find_more_than_before"
row() { printf '{"check":"%s","status":"%s","message":"%s"}' "$1" "$2" "$3"; }
printf '{"results":[%s,%s]}' "$(row fish warn optional)" "$(row git pass 2.52)" >"$WORK/d1"
printf '{"results":[%s,%s]}' "$(row fish warn "still optional")" "$(row new pass fine)" >"$WORK/d2"
printf '{"results":[%s,%s]}' "$(row fish fail broken)" "$(row git warn old)" >"$WORK/d3"
check doctor "$WORK/d1" "$WORK/d2"
assert_equals 0 "$RC" "a warning it had, in other words, and a new check that passes"
check doctor "$WORK/d1" "$WORK/d3"
assert_equals "1 2" "$RC $(grep -c "new since the update" <<<"$OUT")" "a warning that became a failure, and a new one"

test_start "it_says_how_to_use_it"
check nonsense
assert_equals 2 "$RC" "exit 2"
assert_contains "upgrade-state.py snapshot" "$OUT" "with the commands"

# ── release-stand-in.py ─────────────────────────────────────────────────
STAND_IN="$REPO_ROOT/tools/ci/release-stand-in.py"
printf 'an archive' >"$WORK/dot-9.9.9.tar.gz"
python3 "$STAND_IN" 9.9.9 "$WORK/dot-9.9.9.tar.gz" >"$WORK/address" 2>"$WORK/requests" &
SERVER=$!
for ((i = 0; i < 100; i++)); do
  [[ ! -s "$WORK/address" ]] || break
  sleep 0.1
done
# get PATH [EXPRESSION]: the page, or a value in its JSON; the status in RC.
get() {
  RC=0
  OUT="$(python3 - "$(cat "$WORK/address")$1" "${2:-}" 2>&1 <<'PY'
import json, sys, urllib.request
body = urllib.request.urlopen(sys.argv[1], timeout=10).read().decode()
print(eval(sys.argv[2], {"d": json.loads(body)}) if sys.argv[2] else body)
PY
  )" || RC=$?
}

test_start "the_stand_in_names_the_release_as_github_does"
get "/releases?per_page=100" 'd[0]["tag_name"], len(d)'
assert_equals "('v9.9.9', 1)" "$OUT" "the list"
for page in latest tags/v9.9.9; do
  get "/releases/$page" 'd["assets"][0]["digest"]'
  assert_equals "sha256:$(digest "$WORK/dot-9.9.9.tar.gz")" "$OUT" "$page, with the file's digest"
done

test_start "the_stand_in_serves_the_file_and_nothing_else"
get /download/v9.9.9/dot-9.9.9.tar.gz
assert_equals "an archive" "$OUT" "the archive"
for page in /releases/tags/v1.0.0 /download/v9.9.9/other /../etc/passwd; do
  get "$page"
  assert_contains "404" "$OUT" "$page is not there"
done
assert_file_contains "$WORK/requests" "GET /releases/latest" "each request is in the log"

test_start "the_stand_in_needs_a_file"
RC=0
OUT="$(python3 "$STAND_IN" 9.9.9 "$WORK/none" 2>&1)" || RC=$?
assert_equals 2 "$RC" "exit 2"
assert_contains "usage:" "$OUT" "and how to use it"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

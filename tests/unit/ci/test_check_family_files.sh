#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# tools/release/check-family-files.py: docs/family-files.toml against the
# files each repository really has. Runs against a local server that answers
# as api.github.com does, and a git checkout of its own as dotfiles.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! python3 -c 'import tomllib' >/dev/null 2>&1; then
  echo "SKIP: python3 3.11 or later is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/check-family-files.XXXXXX")"
PID=""
trap '[[ -z "$PID" ]] || kill "$PID" 2>/dev/null; rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/trees" "$WORK/lead/docs"

# Answers /repos/OWNER/REPO/git/trees/HEAD from $WORK/trees/REPO, and writes
# each request's path and token to $WORK/seen.
python3 - "$WORK" >/dev/null 2>&1 <<'PY' &
import http.server, pathlib, sys
work = pathlib.Path(sys.argv[1])
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        with (work / "seen").open("a") as seen:
            seen.write(f"{self.path} {self.headers.get('Authorization')}\n")
        tree = work / "trees" / self.path.split("/")[3]
        self.send_response(200 if tree.exists() else 404)
        self.end_headers()
        self.wfile.write(tree.read_bytes() if tree.exists() else b"{}")
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
(work / "port.new").write_text(str(srv.server_port))
(work / "port.new").rename(work / "port")
srv.serve_forever()
PY
PID=$!
for _ in $(seq 1 300); do
  [[ -s "$WORK/port" ]] && break
  sleep 0.1
done
URL="http://127.0.0.1:$(cat "$WORK/port")"

# tree REPO CUT PATH...: what the API says REPO holds.
tree() {
  python3 - "$@" >"$WORK/trees/$1" <<'PY'
import json, sys
print(json.dumps({"truncated": sys.argv[2] == "cut", "tree": [{"path": p, "type": "blob"} for p in sys.argv[3:]]}))
PY
}
# table [LINE]...: a table of two files and two members, dot-top's reasons last.
table() {
  {
    printf '[[file]]\nname = "Security"\nany = ["SECURITY.md"]\nshared = true\n'
    printf '[[file]]\nname = "Licence"\nany = ["LICENSE", "LICENSES/"]\n'
    printf '[[member]]\nrepo = "dotfiles"\n[[member]]\nrepo = "dot-top"\n[member.without]\n'
    [[ $# -eq 0 ]] || printf '%s\n' "$@"
  } >"$WORK/lead/docs/family-files.toml"
}
files() {
  RC=0
  OUT="$(env -u GH_TOKEN -u GITHUB_TOKEN ${TOKEN[@]+"${TOKEN[@]}"} python3 "$REPO_ROOT/tools/release/check-family-files.py" \
    --root "$WORK/lead" --api "$URL" "$@" 2>&1)" || RC=$?
}
git -C "$WORK/lead" init -q
: >"$WORK/lead/LICENSE"
mkdir -p "$WORK/lead/.github"
: >"$WORK/lead/.github/SECURITY.md"
git -C "$WORK/lead" add -A

test_start "a_table_that_is_right_passes"
table
tree dot-top whole docs/SECURITY.md LICENSES/MIT.txt
files
assert_equals "0" "$RC" "a file counts at the root, in .github, in docs and in a folder: $OUT"
assert_contains "dot-top: 2 of 2 files" "$OUT" "says how many"

test_start "a_missing_file_needs_a_reason"
tree dot-top whole LICENSE deep/SECURITY.md
files
assert_equals "1" "$RC" "one deeper down does not count"
assert_contains "dot-top: Security is missing" "$OUT" "names both"
table '"Security" = "see dotfiles"'
files
assert_equals "0" "$RC" "with a reason it passes: $OUT"

test_start "a_reason_goes_when_the_file_comes"
tree dot-top whole LICENSE SECURITY.md
files
assert_equals "1" "$RC" "the table would say it is missing"
assert_contains "Security is there" "$OUT" "says so"
table '"Safety" = "see dotfiles"'
files
assert_equals "1" "$RC" "nor may a reason name no file"

test_start "the_shared_repository_counts_for_shared_files_only"
table
tree dot-top whole LICENSE
tree .github whole SECURITY.md
files
assert_equals "0" "$RC" "GitHub shows its SECURITY.md in dot-top: $OUT"
tree dot-top whole SECURITY.md
tree .github whole LICENSE
files
assert_equals "1" "$RC" "it does not do that for a licence"
rm "${WORK:?}/trees/.github"

test_start "dotfiles_is_read_from_the_checkout"
tree dot-top whole LICENSE SECURITY.md
git -C "$WORK/lead" rm -q --cached LICENSE
: >"$WORK/seen"
files --offline
assert_equals "1" "$RC" "a pull request that drops a file fails"
assert_contains "dotfiles: Licence is missing" "$OUT" "names it"
assert_equals "" "$(cat "$WORK/seen")" "without the network"
git -C "$WORK/lead" add LICENSE

test_start "what_cannot_be_read_is_never_a_pass"
tree dot-top cut LICENSE SECURITY.md
files
assert_equals "2" "$RC" "a list cut short"
printf 'rate limited\n' >"$WORK/trees/dot-top"
files
assert_equals "2" "$RC" "not JSON"
rm "${WORK:?}/trees/dot-top"
files
assert_equals "2" "$RC" "HTTP 404"
assert_contains "unknown  dot-top" "$OUT" "says which"

test_start "the_token_goes_to_the_api"
tree dot-top whole LICENSE SECURITY.md
: >"$WORK/seen"
TOKEN=(GH_TOKEN=throwaway)
files
assert_equals "0" "$RC" "with a token"
assert_equals "2" "$(grep -c '^/repos/sebastienrousseau/.* Bearer throwaway$' "$WORK/seen")" "dot-top and .github, nothing else"

test_start "the_real_table_matches_this_checkout"
TOKEN=()
RC=0
OUT="$(python3 "$REPO_ROOT/tools/release/check-family-files.py" --offline 2>&1)" || RC=$?
assert_equals "0" "$RC" "$OUT"

print_summary

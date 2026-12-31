#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# tools/release/check-family.py (plan P2.3, ADR-021): the family's published
# releases against dotfiles', and the version dotfiles.io installs. Runs
# against a local server that answers as api.github.com and the site do.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v python3 >/dev/null 2>&1; then
  echo "SKIP: python3 is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/check-family.XXXXXX")"
PID=""
trap '[[ -z "$PID" ]] || kill "$PID" 2>/dev/null; rm -rf "${WORK:?}"' EXIT
WEB="$WORK/web"
REPOS="$WEB/repos/sebastienrousseau"
FOLLOWERS="$(python3 -c 'import sys, tomllib
print(*(m["repo"] for m in tomllib.load(open(sys.argv[1], "rb"))["member"] if m["repo"] != "dotfiles"), sep="\n")' "$REPO_ROOT/docs/family-files.toml")"
for repo in dotfiles $FOLLOWERS; do mkdir -p "$REPOS/$repo"; done

# Serves $WEB, and writes each request's method, path and token to $WORK/seen.
python3 - "$WEB" "$WORK" >/dev/null 2>&1 <<'PY' &
import functools, http.server, pathlib, sys
web, work = sys.argv[1], pathlib.Path(sys.argv[2])
class Handler(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        with (work / "seen").open("a") as seen:
            seen.write(f"{self.command} {self.path} {self.headers.get('Authorization')}\n")
        super().do_GET()
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=web))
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

# releases REPO VERSION:HOURS_AGO[:draft|:pre]...: what REPO has published.
releases() {
  python3 - "$@" >"$REPOS/$1/releases" <<'PY'
import datetime, json, sys
now = datetime.datetime.now(datetime.timezone.utc)
out = []
for item in sys.argv[2:]:
    version, hours, *mark = item.split(":")
    when = now - datetime.timedelta(hours=float(hours))
    out.append({"tag_name": f"v{version}", "published_at": when.strftime("%Y-%m-%dT%H:%M:%SZ"),
                "draft": mark == ["draft"], "prerelease": mark == ["pre"]})
print(json.dumps(out))
PY
}
site() { printf '<p>Install v%s</p><a href="https://github.com/x/y/releases">0.9.9</a>\n' "$1" >"$WEB/index.html"; }
family() {
  RC=0
  OUT="$(env -u GH_TOKEN -u GITHUB_TOKEN ${TOKEN[@]+"${TOKEN[@]}"} python3 "$REPO_ROOT/tools/release/check-family.py" \
    --api "$URL" --site "$URL/index.html" "$@" 2>&1)" || RC=$?
}

test_start "one_version_passes"
releases dotfiles 0.2.575:200 0.2.574:300
releases dot-top 0.2.575:199 0.2.574:300
releases dotfiles.github.io 0.2.575:198
for repo in dot-ai dot-ui dot-mcp dot-policy; do releases "$repo" 0.2.575:198; done
site 0.2.575
family
assert_equals "0" "$RC" "everything is at the release: $OUT"
assert_equals "$FOLLOWERS" "$(sed -n 's/^  ok  *\(dot[^:]*\): .*/\1/p' <<<"$OUT")" "names each member of docs/family-files.toml"

test_start "a_member_left_behind_fails"
releases dot-top 0.2.567:400 0.2.566:500
family
assert_equals "1" "$RC" "dot-top never released with the family"
assert_contains "dot-top" "$OUT" "names it"
assert_contains "0.2.567" "$OUT" "where it is"
assert_contains "0.2.575" "$OUT" "where it should be"
releases dot-top 0.2.575:199
releases dot-policy 0.2.574:300
family
assert_equals "1" "$RC" "nor may a program of dot stay behind"
releases dot-policy 0.2.575:198

test_start "a_site_that_installs_an_old_release_fails"
site 0.2.567
family
assert_equals "1" "$RC" "its release is out but its page is old"
assert_contains "0.2.567" "$OUT" "names the version it installs"
site 0.2.575

test_start "a_release_day_has_a_day_to_finish"
releases dotfiles 0.2.576:2 0.2.575:200
family
assert_equals "0" "$RC" "two hours after a release the others may still be at the one before"
family --grace-hours 1
assert_equals "1" "$RC" "past the grace they may not"
releases dotfiles 0.2.577:2 0.2.576:30 0.2.575:200
family
assert_equals "1" "$RC" "and a new release does not excuse the one before it"
assert_contains "0.2.576" "$OUT" "which is what they must reach"

test_start "version_is_exact_for_the_release_steps"
family --version 0.2.577
assert_equals "1" "$RC" "no grace: they are not there yet"
releases dotfiles 0.2.575:2
family --version v0.2.575
assert_equals "0" "$RC" "with or without the v"

test_start "drafts_and_prereleases_are_not_releases"
releases dotfiles 0.2.575:200
releases dot-top 0.2.576:3:draft 0.2.575:4:pre 0.2.574:300
family
assert_equals "1" "$RC" "neither counts as published"
releases dot-top 0.2.578:3
family
assert_equals "1" "$RC" "a member ahead of dotfiles is not in step either"
releases dot-top 0.2.575:199

test_start "what_cannot_be_read_is_never_a_pass"
printf '<p>We are moving</p>\n' >"$WEB/index.html"
family
assert_equals "2" "$RC" "the page names no version"
assert_contains "unknown" "$OUT" "says it does not know"
printf '<p>Install v0.2.575</p><p>Install v0.2.567</p>\n' >"$WEB/index.html"
family
assert_equals "1" "$RC" "a page naming two is half updated"
site 0.2.575
printf 'rate limited\n' >"$REPOS/dot-top/releases"
family
assert_equals "2" "$RC" "not JSON"
rm "$REPOS/dot-top/releases"
family
assert_equals "2" "$RC" "HTTP 404"
releases dot-top
family
assert_equals "2" "$RC" "no release at all"
releases dot-top 0.2.575:199
printf '[]' >"$REPOS/dotfiles/releases"
family
assert_equals "2" "$RC" "nothing to compare with"
releases dotfiles 0.2.575:200
family --version soon
assert_equals "2" "$RC" "not a version"

test_start "it_only_reads_and_keeps_the_token_to_the_api"
: >"$WORK/seen"
TOKEN=(GH_TOKEN=throwaway)
family
assert_equals "0" "$RC" "with a token"
assert_equals "$((1 + $(wc -w <<<"$FOLLOWERS")))" "$(grep -c '^GET /repos/.* Bearer throwaway$' "$WORK/seen")" "the API gets it"
assert_equals "1" "$(grep -c '^GET /index.html None$' "$WORK/seen")" "the site does not"
assert_equals "$((2 + $(wc -w <<<"$FOLLOWERS")))" "$(wc -l <"$WORK/seen" | tr -d ' ')" "one read of each, nothing else"

print_summary

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# tools/ci/check-osv-lockfiles.py against a stand-in for osv.dev on this
# machine: what it asks, what it calls a finding, and that no answer is a
# failure of its own and never a pass.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/osv-lockfiles.XXXXXX")"
SERVER=""
trap '[[ -z "$SERVER" ]] || kill "$SERVER" 2>/dev/null; rm -rf "${WORK:?}"' EXIT

# The stand-in: GO-TEST-1 affects golang.org/x/text v0.3.0, nothing else has
# an advisory. It logs every question; /short answers for one version too few.
cat >"$WORK/osv.py" <<'PY'
import http.server, json, sys

class Osv(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        results = []
        with open(sys.argv[2], "a") as log:
            for q in body["queries"]:
                pin = (q["package"]["ecosystem"], q["package"]["name"], q["version"])
                log.write(" ".join(pin) + "\n")
                bad = pin == ("Go", "golang.org/x/text", "v0.3.0")
                results.append({"vulns": [{"id": "GO-TEST-1"}]} if bad else {})
        if self.path == "/short":
            results.pop()
        out = json.dumps({"results": results}).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)

    def log_message(self, *args):
        pass

server = http.server.HTTPServer(("127.0.0.1", 0), Osv)
with open(sys.argv[1], "w") as f:
    f.write(f"{server.server_port}\n")
server.serve_forever()
PY
python3 "$WORK/osv.py" "$WORK/port" "$WORK/asked" &
SERVER=$!
# A busy Mac takes seconds: http.server looks up the name of the machine.
for _ in $(seq 1 300); do
  [[ -s "$WORK/port" ]] && break
  sleep 0.1
done
URL="http://127.0.0.1:$(cat "$WORK/port")"

# scan ROOT [option]...: run the check on ROOT; sets OUT and RC.
scan() {
  local root="$1"
  shift
  : >"$WORK/asked"
  RC=0
  OUT="$(python3 "$REPO_ROOT/tools/ci/check-osv-lockfiles.py" --root "$root" \
    --url "$URL/" --retry-pause 0 "$@" 2>&1)" || RC=$?
}

R="$WORK/repo"
mkdir -p "$R/node_modules/x" "$R/supply-chain"
cat >"$R/go.sum" <<'SUM'
golang.org/x/text v0.41.0 h1:abc=
golang.org/x/text v0.41.0/go.mod h1:def=
golang.org/x/text v0.3.0/go.mod h1:ghi=
SUM
cat >"$R/Cargo.lock" <<'TOML'
[[package]]
name = "ours"
version = "0.1.0"

[[package]]
name = "theirs"
version = "1.2.3"
source = "registry+https://github.com/rust-lang/crates.io-index"
TOML
printf '%s\n' '{"packages":{"":{"version":"1.0.0"},"node_modules/a/node_modules/@s/b":{"version":"2.0.0"}}}' >"$R/package-lock.json"
printf 'pkg[extra]==3.1 \\\n    --hash=sha256:00\n# other==9\n' >"$R/requirements-dev.txt"
printf '[[tools.go]]\nversion = "1.26.12"\n' >"$R/mise.lock"
printf 'evil v1.0.0 h1:x=\n' >"$R/node_modules/x/go.sum"

test_start "every_lockfile_is_asked_about"
scan "$R"
assert_equals "0" "$RC" "no advisory: $OUT"
assert_equals "Go golang.org/x/text v0.41.0
Go stdlib 1.26.12
PyPI pkg 3.1
crates.io theirs 1.2.3
npm @s/b 2.0.0" "$(LC_ALL=C sort "$WORK/asked")" "each locked version, and only code that is used"
assert_contains "not covered: flake.lock" "$OUT" "the pass names what it does not cover"

test_start "a_vulnerable_version_fails"
printf 'golang.org/x/text v0.3.0 h1:jkl=\n' >>"$R/go.sum"
scan "$R"
assert_equals "1" "$RC" "the check fails"
assert_contains "GO-TEST-1 affects golang.org/x/text v0.3.0 (Go; go.sum)" "$OUT" "and names advisory, version and file"

test_start "an_exception_holds_until_it_expires"
exception() {
  printf '[[exception]]\nid = "GO-TEST-1"\npackage = "golang.org/x/text"\nexpires = %s\nreason = "%s"\n' \
    "$1" "$2" >"$R/supply-chain/osv-exceptions.toml"
}
exception 2999-01-01 "not reachable"
scan "$R"
assert_equals "0" "$RC" "accepted: $OUT"
exception 2020-01-01 "not reachable"
scan "$R"
assert_equals "1" "$RC" "expired"
assert_contains "expired on 2020-01-01" "$OUT" "and it says so"
exception 2999-01-01 ""
scan "$R"
assert_equals "1" "$RC" "an exception without a reason is refused"
rm "$R/supply-chain/osv-exceptions.toml"

test_start "no_answer_is_not_a_pass"
scan "$R" --url "http://127.0.0.1:1/"
assert_equals "2" "$RC" "a status of its own"
assert_contains "Nothing was checked" "$OUT" "and it says so"
scan "$R" --url "$URL/short"
assert_equals "2" "$RC" "an answer that leaves a version out is no answer"

test_start "a_tool_without_an_advisory_source_fails"
printf '[[tools.newtool]]\nversion = "1.0"\n' >>"$R/mise.lock"
scan "$R"
assert_equals "1" "$RC" "it is not skipped in silence"
assert_contains "newtool (mise.lock) has no advisory source" "$OUT" "it is named"

test_start "this_repository_is_covered"
scan "$REPO_ROOT"
assert_equals "0" "$RC" "every tool in mise.lock has an advisory source: $OUT"
assert_contains "Go stdlib " "$(cat "$WORK/asked")" "mise.lock is read"

test_start "an_empty_tree_is_not_a_pass"
mkdir -p "$WORK/empty"
scan "$WORK/empty"
assert_equals "1" "$RC" "nothing found is a failure"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

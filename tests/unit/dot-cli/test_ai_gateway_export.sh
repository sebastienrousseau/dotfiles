#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# dot ai gateway export (plan P2.14): the gateway's usage log as OTLP JSON
# spans with the OpenTelemetry GenAI attribute names. The log is written by
# the gateway's own meter, so its fields are the real ones.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v python3 >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
  echo "SKIP: python3 or jq is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-gw-export.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
H="$WORK/home" STUBS="$WORK/stubs"
LOG="$H/.local/state/dot/ai/serve/usage.jsonl"
mkdir -p "$STUBS" "${LOG%/*}"
ln -s "$(command -v jq)" "$STUBS/jq"
# stub NAME LINE: an executable that runs LINE.
stub() {
  printf '#!/bin/sh\n%s\n' "$2" >"$STUBS/$1"
  chmod +x "$STUBS/$1"
}
stub python3 "exec '$(command -v python3)' \"\$@\""
# Any attempt to reach the network leaves a mark.
for t in curl wget nc ssh; do stub "$t" "echo $t >>'$WORK/net'"; done
COV_ENV=()
for v in BASH_ENV PS4 COV_TRACE_FILE COV_ROOT; do
  [[ -z "${!v:-}" ]] || COV_ENV+=("$v=${!v}")
done

# gw ARGS...: dot ai gateway export ARGS... in the home; RC, OUT, and stderr
# in $WORK/err.
gw() {
  RC=0
  OUT="$(env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$H" PATH="$STUBS:/usr/bin:/bin" NO_COLOR=1 TERM=dumb \
    bash "$REPO_ROOT/bin/dot" ai gateway export "$@" 2>"$WORK/err" </dev/null)" || RC=$?
}

# meter CODE: run CODE with m, a gateway Meter that logs to $LOG.
meter() {
  PYTHONDONTWRITEBYTECODE=1 python3 - "$REPO_ROOT/defaults/dot_local/share/dot-ai-serve" "$LOG" "$1" <<'PY'
import sys, time
sys.path.insert(0, sys.argv[1])
from gateway_meter import Meter
m = Meter({"haiku": (1.0, 5.0)}, 0, sys.argv[2])
exec(sys.argv[3])
PY
}

SPANS='[.[].resourceSpans[].scopeSpans[].spans[]]'
count() { jq -s "$SPANS | length" <<<"$OUT"; }
# span N FILTER: FILTER on span N. attr N KEY: its attribute KEY's value as
# compact JSON, null when it has none.
span() { jq -rs --argjson n "$1" "${SPANS}[\$n] | $2" <<<"$OUT"; }
attr() { jq -cs --argjson n "$1" --arg k "$2" "${SPANS}[\$n].attributes | map(select(.key == \$k).value)[0]" <<<"$OUT"; }

test_start "no_log_is_an_error_that_says_so"
gw
assert_equals "1" "$RC" "exit 1"
assert_equals "" "$OUT" "no spans"
assert_file_contains "$WORK/err" "no usage log" "says why"

meter '
m.record("haiku", 1057, 20, True, None, {"input_tokens": 1000, "cache_creation_input_tokens": 50,
  "cache_read_input_tokens": 7, "output_tokens": 20, "cache_creation": {"ephemeral_1h_input_tokens": 30},
  "model": "claude-haiku-5-5", "cost_usd": 0.0123}, time.monotonic() - 2)
m.record("sonnet", 5, 0, False, "SECRET-PROMPT was refused", {"input_tokens": 5}, time.monotonic() - 1)'

test_start "each_request_is_a_genai_span"
gw
assert_equals "0" "$RC" "exports: $(cat "$WORK/err")"
assert_equals "2" "$(count)" "two requests"
assert_equals "chat haiku" "$(span 0 .name)" "{operation} {request model}"
assert_equals "3" "$(span 0 .kind)" "CLIENT, as the integer OTLP JSON requires"
assert_equals '{"stringValue":"anthropic"}' "$(attr 0 gen_ai.provider.name)" "the provider"
assert_equals '{"stringValue":"chat"}' "$(attr 0 gen_ai.operation.name)" "the operation"
assert_equals '{"stringValue":"haiku"}' "$(attr 0 gen_ai.request.model)" "the model asked for"
assert_equals '{"stringValue":"claude-haiku-5-5"}' "$(attr 0 gen_ai.response.model)" "the model that answered"
assert_equals '{"boolValue":true}' "$(attr 0 gen_ai.request.stream)" "streamed"
assert_equals '{"intValue":"1057"}' "$(attr 0 gen_ai.usage.input_tokens)" "input tokens include the cached ones"
assert_equals '{"intValue":"7"}' "$(attr 0 gen_ai.usage.cache_read.input_tokens)" "read from the cache"
assert_equals '{"intValue":"50"}' "$(attr 0 gen_ai.usage.cache_write.input_tokens)" "written to it, both lifetimes"
assert_equals '{"intValue":"20"}' "$(attr 0 gen_ai.usage.output_tokens)" "output tokens"
assert_equals '{"doubleValue":0.0123}' "$(attr 0 dot.cost_usd)" "the cost"
took="$(span 0 '((.endTimeUnixNano | tonumber) - (.startTimeUnixNano | tonumber)) / 1000000 | round')"
assert_true "(($took >= 1990 && $took < 3000))" "two seconds long ($took ms)"
assert_equals "null" "$(attr 0 gen_ai.system)" "not the retired name"

test_start "a_failed_request_is_an_error_without_its_text"
assert_equals "2" "$(span 1 .status.code)" "status ERROR"
assert_equals '{"stringValue":"_OTHER"}' "$(attr 1 error.type)" "error.type"
assert_equals "null" "$(attr 1 gen_ai.request.stream)" "not streamed: left out"
assert_equals "null" "$(attr 1 dot.cost_usd)" "no cost was reported: left out"
assert_equals "null" "$(attr 1 gen_ai.usage.cache_read.input_tokens)" "nothing cached: left out"
assert_not_contains "SECRET" "$OUT" "never the text"

test_start "the_output_is_valid_otlp_json"
printf '%s\n' "$OUT" >"$WORK/otlp"
assert_equals "ok" "$(
  python3 - "$WORK/otlp" 2>&1 <<'PY'
import json, re, sys
KINDS = {"stringValue": str, "intValue": str, "doubleValue": float, "boolValue": bool}
def attrs(items):
    assert len({a["key"] for a in items}) == len(items)
    for a in items:
        assert set(a) == {"key", "value"}
        (kind, value), = a["value"].items()
        assert type(value) is KINDS[kind], a
        assert kind != "intValue" or re.fullmatch(r"\d+", value)
ids = set()
for line in open(sys.argv[1], encoding="utf-8"):
    doc = json.loads(line)
    assert set(doc) == {"resourceSpans"}
    for rs in doc["resourceSpans"]:
        assert set(rs) == {"resource", "scopeSpans"}
        attrs(rs["resource"]["attributes"])
        for ss in rs["scopeSpans"]:
            assert set(ss) == {"scope", "spans"} and ss["scope"]["name"]
            for s in ss["spans"]:
                assert set(s) - {"status"} == {"traceId", "spanId", "name", "kind", "startTimeUnixNano",
                                               "endTimeUnixNano", "attributes"}
                assert re.fullmatch("[0-9a-f]{32}", s["traceId"]) and re.fullmatch("[0-9a-f]{16}", s["spanId"])
                assert type(s["kind"]) is int
                assert type(s["startTimeUnixNano"]) is str and type(s["endTimeUnixNano"]) is str
                assert 0 < int(s["startTimeUnixNano"]) <= int(s["endTimeUnixNano"])
                attrs(s["attributes"])
                ids.add(s["spanId"])
assert len(ids) == 2
print("ok")
PY
)" "structure, types and ids"

test_start "exporting_twice_gives_the_same_spans"
first="$OUT" id="$(span 0 .spanId)"
gw
assert_equals "$first" "$OUT" "so a backend can drop the repeats"
mv "$LOG" "${LOG%/*}/usage-20260101T000000-1.jsonl"
meter 'm.record("haiku", 1, 1, False, None)'
gw
assert_equals "3" "$(count)" "logs set aside count too"
assert_equals "$id" "$(span 0 .spanId)" "with the ids they had"
assert_equals "$(span 2 .startTimeUnixNano)" "$(span 2 .endTimeUnixNano)" "a line with no duration has no length"

test_start "lines_it_cannot_read_are_counted_not_guessed"
{
  printf '%s\n' '{"time":"2020-01-01T00:00:00Z","model":"claude-opus-5-5","tokens":{"input":3,"output":4},"cost_usd":null,"prompt":"SECRET-FIELD"}'
  printf '%s\n' 'torn {' '[]' '{"time":"yesterday","model":"x","tokens":{}}' '{"time":"2020-01-01T00:00:00Z","tokens":{}}' \
    '{"time":"2020-01-01T00:00:00Z","model":"x","tokens":{"input":-1}}' '{"time":"2020-01-01T00:00:00Z","model":"x","tokens":{"input":true}}' \
    '{"time":"2020-01-01T00:00:00Z","model":"x","tokens":{},"duration_ms":"1"}'
} >"$LOG"
gw -o "$WORK/out.jsonl"
assert_equals "0" "$RC" "exports the rest"
assert_equals "" "$OUT" "nothing on stdout"
assert_file_contains "$WORK/err" "7 lines skipped" "and says how many it left"
OUT="$(cat "$WORK/out.jsonl")"
assert_equals "3" "$(count)" "three it could read"
assert_equals "chat" "$(span 2 .name)" "a line from before the log named the request's model"
assert_equals "null" "$(attr 2 gen_ai.request.model)" "which stays unnamed"
assert_not_contains "SECRET" "$OUT" "a field it does not know is never copied"

test_start "since_and_the_receipt"
gw --since 2021-01-01 --output "$WORK/out.jsonl" --json
assert_equals "0" "$RC" "exports: $(cat "$WORK/err")"
assert_equals "ai/gateway-export.v1 2 7" "$(jq -r '"\(.schema) \(.spans) \(.skipped)"' <<<"$OUT")" "two since then"
if python3 -c 'import jsonschema' 2>/dev/null; then
  printf '%s' "$OUT" >"$WORK/doc"
  assert_equals "" "$(python3 -c 'import json,sys,jsonschema
jsonschema.Draft202012Validator(json.load(open(sys.argv[1]))).validate(json.load(open(sys.argv[2])))' \
    "$REPO_ROOT/schemas/cli/ai-gateway-export.v1.schema.json" "$WORK/doc" 2>&1)" "matches its schema"
fi
gw --since 2999-01-01
assert_equals "0" "$RC" "none since then"
assert_equals "" "$OUT" "is no line at all"

test_start "a_long_log_is_split_into_lines_a_collector_takes"
rm -f "${LOG%/*}"/usage-*.jsonl
python3 -c 'for i in range(1200): print("{\"time\":\"2026-01-01T00:00:00Z\",\"model\":\"m\",\"tokens\":{\"input\":1,\"output\":1},\"cost_usd\":null}")' >"$LOG"
gw
assert_equals "3" "$(wc -l <<<"$OUT" | tr -d ' ')" "500 spans a line"
assert_equals "1200" "$(jq -s "$SPANS | map(.spanId) | unique | length" <<<"$OUT")" "identical lines are still separate requests"

test_start "usage_errors_and_the_network"
cd "$WORK" || exit 1
gw
plain="$OUT"
gw --output -
assert_equals "0|$plain" "$RC|$OUT" "--output - prints the spans"
assert_false "test -e '$WORK/-'" "and makes no file of that name"
for a in "--json" "--json --output -" "--since soon" "--output" "--bogus" "extra"; do
  gw $a
  assert_equals "64" "$RC" "export $a"
done
gw --output "$WORK/no/such/dir/x"
assert_equals "1" "$RC" "a file it cannot write"
assert_file_not_exists "$WORK/net" "nothing reached for the network"

print_summary

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot fleet posture show|export|verify (plan P2.21): what this machine's own
# checks say, as a report another machine can verify.
#
#   show    run the checks and print the report (fleet/posture.v1)
#   export  the same report, signed with git's SSH signing key
#           (fleet/signed-posture.v1): to stdout, or to --output FILE
#   verify  check such a file against an allowed signers file and its age
#
# Each control is pass, fail or unknown. A check that did not run, or whose
# answer cannot be read, is unknown, never pass. Nothing is sent anywhere:
# the user carries the file across.
#
# The signature is ssh-keygen's (-Y sign), in a namespace of its own, so no
# git signature passes for a report, nor a report for a git signature. The
# private key is ssh-keygen's or the agent's business; this never reads it.
# A signature says which key signed, not that the machine told the truth.
#
# Exit codes: 0 every control passes, 1 one failed or is unknown, 2 no
# signature could be made, or verify rejected the file; 64 usage.

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"
# shellcheck source=../../../lib/dot/policy-program.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/policy-program.sh"

POSTURE_DOT="$(cd "$SCRIPT_DIR/../../.." && pwd)/bin/dot"
POSTURE_NS="dot-fleet-posture"
POSTURE_MAX_AGE=604800 # seconds: 7 days, as dot attest verify
POSTURE_USAGE="dot fleet posture show [--json] | export [--output FILE] | verify FILE [--signers FILE] [--max-age SECS] [--json]"

posture_usage() { dot_usage_error "$1" "$POSTURE_USAGE"; }

# posture_refuse REASON: no signed report can be made; say why and exit 2.
posture_refuse() {
  ui_err "dot fleet posture" "$1"
  exit 2
}

# posture_wait: the seconds that one check gets, in REPLY.
posture_wait() {
  REPLY="${DOT_FLEET_CHECK_TIMEOUT:-300}"
  [[ "$REPLY" =~ ^[1-9][0-9]{0,4}$ ]] || REPLY=300
}

# posture_run FILE ARGS...: `dot ARGS...`, its output in FILE, for at most
# posture_wait seconds: then it ends, with all that it started, and the status
# is 124. FILE and not a pipe: what outlives the end would keep a pipe open.
# In a group of its own (set -m), so that the whole group can be ended.
posture_run() (
  local REPLY
  posture_wait
  set -m
  bash "$POSTURE_DOT" "${@:2}" >"$1" 2>/dev/null </dev/null &
  local pid=$! end=$((SECONDS + REPLY)) rc=0
  set +m
  while kill -0 "$pid" 2>/dev/null; do
    if ((SECONDS >= end)); then
      kill -TERM -- "-$pid" 2>/dev/null || true
      sleep 1
      kill -KILL -- "-$pid" 2>/dev/null || true
      exit 124
    fi
    sleep 0.1
  done
  wait "$pid" || rc=$?
  exit "$rc"
) 2>/dev/null

# posture_ask FILE ARGS...: `dot ARGS...`'s JSON on one line in FILE, or null
# when it printed none in time. Its exit code is ignored: dot doctor exits 1
# with a report.
posture_ask() {
  local rc=0
  posture_run "$1.raw" "${@:2}" || rc=$?
  { ((rc != 124)) && jq -ce 'select(type == "object")' "$1.raw" 2>/dev/null || echo null; } >"$1"
}

# posture_git ARGS...: the user's own git configuration, from the home, so
# that no repository's settings stand in for it.
posture_git() { git -C "$HOME" config "$@" 2>/dev/null; }

# posture_signing: pass, fail or unknown, a tab, and the reason. git config
# exits 1 for a key that is not set, and higher when it cannot say.
posture_signing() {
  local on="" rc=0
  on="$(posture_git --type=bool commit.gpgsign)" || rc=$?
  if ((rc > 1)); then
    printf 'unknown\tgit or its configuration cannot be read\n'
  elif [[ "$on" != true ]]; then
    printf 'fail\tcommit.gpgsign is off\n'
  elif [[ -z "$(posture_git user.signingkey || true)" ]]; then
    printf 'fail\tcommit.gpgsign is on, with no user.signingkey\n'
  else
    printf 'pass\tcommit.gpgsign is on, with a signing key\n'
  fi
}

# posture_policy: valid, invalid or unknown, from dot ai policy check, whose
# checker (dot-policy) is built on apply and may not be there.
posture_policy() {
  local policy_program=""
  dot_policy_find
  if [[ ! -x "$policy_program" ]]; then
    echo unknown
  else
    local rc=0
    posture_run /dev/null ai policy check || rc=$?
    case "$rc" in 0) echo valid ;; 124) echo unknown ;; *) echo invalid ;; esac
  fi
}

# The report, from the checks' own JSON. Left out on purpose: the text of
# each doctor check (it names paths, so the user), the agents' sign-in and
# the policy's path.
read -r -d '' POSTURE_REPORT <<'JQ' || true
def control($name; $status; $detail): {name: $name, status: $status, detail: $detail};
def names($s): [.results[]? | select(.status == $s).check];
def drifted($kind): [$inventory.drift[] | select(.kind == $kind).agent] | unique;
def agents(f): if $inventory == null then ["unknown", "dot ai inventory gave no answer"]
  elif $inventory.agents == [] then ["pass", "no agent installed"] else f end;
($signing | split("\t")) as $git
| (if $doctor == null then ["unknown", "dot doctor gave no answer"]
   else [(if $doctor.failures == 0 and $doctor.passed > 0 then "pass" elif $doctor.failures > 0 then "fail" else "unknown" end),
     "\($doctor.passed) passed, \($doctor.warnings) warnings, \($doctor.failures) failures"] end) as $health
| ({clean: ["pass", "files match the source"], drifted: ["fail", "files differ from the source"]}[$status.drift? // ""]
   // ["unknown", "chezmoi gave no answer"]) as $drift
| agents(if drifted("version") != [] then ["fail", "off the pin: \(drifted("version") | join(", "))"]
   elif any($inventory.agents[]; .pin and (.version | not)) then ["unknown", "an agent does not say its version"]
   else ["pass", "each agent that has a pin is at it"] end) as $pins
| agents(if drifted("hooks") != [] then ["fail", "not wired: \(drifted("hooks") | join(", "))"]
   elif any($inventory.agents[]; .hooks == "unknown") then ["unknown", "an agent's configuration cannot be read"]
   else ["pass", "wired into each agent that takes them"] end) as $hooks
| agents(if $inventory.policy.sha256 == null then ["fail", "no AI policy file"]
   else {valid: ["pass", "the policy file is valid"], invalid: ["fail", "dot ai policy check rejects the file"]}[$policy]
     // ["unknown", "dot-policy is not built, or gave no answer"] end) as $rules
| {schema: "fleet/posture.v1", generated_at: $time,
   node: (($status // {}) | {node_id: (.node_id // $host), namespace: (.namespace // null), version: (.version // null),
     os: (.os // null), kernel: (.kernel // null), last_apply: (if (.last_apply // "") == "" then null else .last_apply end)}),
   controls: [control("doctor"; $health[0]; $health[1]), control("drift"; $drift[0]; $drift[1]),
     control("commit_signing"; $git[0]; $git[1]), control("agent_pins"; $pins[0]; $pins[1]),
     control("agent_hooks"; $hooks[0]; $hooks[1]), control("ai_policy"; $rules[0]; $rules[1])],
   doctor: ($doctor | if . == null then null else {passed, warnings, failures, failed: names("fail"), warned: names("warn")} end),
   agents: [$inventory.agents[]? | {name, version, pin, hooks}],
   ai_policy_sha256: ($inventory.policy.sha256? // null)}
JQ

# posture_report: run every check, side by side; the report on one line. A
# check that wrote nothing is null, as one that printed nothing.
posture_report() {
  local name
  posture_ask "$WORK/ask-status" fleet status --json &
  posture_ask "$WORK/ask-doctor" doctor --json &
  posture_ask "$WORK/ask-inventory" ai inventory show --json &
  posture_policy >"$WORK/ask-policy" &
  wait
  for name in status doctor inventory; do
    [[ -s "$WORK/ask-$name" ]] || echo null >"$WORK/ask-$name"
  done
  jq -cn --argjson status "$(cat "$WORK/ask-status")" --argjson doctor "$(cat "$WORK/ask-doctor")" \
    --argjson inventory "$(cat "$WORK/ask-inventory")" --arg signing "$(posture_signing)" \
    --arg policy "$(cat "$WORK/ask-policy")" --arg host "$(hostname -s 2>/dev/null || echo unknown)" \
    --arg time "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$POSTURE_REPORT"
}

# posture_rows: a report's controls on stdin, as rows. Another machine wrote
# what verify shows, so control characters are dropped.
posture_rows() {
  local status name detail
  while IFS=$'\t' read -r status name detail; do
    case "$status" in
      pass) ui_ok "$name" "$detail" ;;
      fail) ui_fail "$name" "$detail" ;;
      *) ui_warn "$name" "unknown: $detail" ;;
    esac
  done < <(jq -r '.controls[] | [.status, .name, .detail] | map(tostring | gsub("[[:cntrl:]]"; "")) | join("\t")')
}

posture_all_pass() { jq -e 'all(.controls[]; .status == "pass")' >/dev/null; }

posture_show() {
  local json=0 report
  case "$#:${1:-}" in
    0:) ;;
    1:--json | 1:-j) json=1 ;;
    *) posture_usage "unexpected argument: ${1:-}" ;;
  esac
  report="$(posture_report)"
  if [[ $json == 1 ]]; then
    printf '%s\n' "$report"
  else
    ui_header "Posture of $(jq -r .node.node_id <<<"$report")"
    posture_rows <<<"$report"
  fi
  posture_all_pass <<<"$report"
}

# posture_key: the key to sign with, in KEY_ARGS: user.signingkey as git
# reads it, a path or the public key itself (the agent then holds the other
# half). Exits 2 when there is none: no report leaves unsigned.
posture_key() {
  local key
  [[ "$(posture_git gpg.format)" == ssh ]] || posture_refuse "no SSH signing key: set git's gpg.format to ssh and user.signingkey (docs/security/COMMIT_SIGNING.md)"
  key="$(posture_git --type=path user.signingkey || true)"
  case "$key" in
    "") posture_refuse "no signing key: set git's user.signingkey" ;;
    key::* | ssh-* | ecdsa-* | sk-*)
      printf '%s\n' "${key#key::}" >"$WORK/key.pub"
      KEY_ARGS=(-U -f "$WORK/key.pub")
      ;;
    *)
      [[ -f "$key" ]] || posture_refuse "git's signing key is not there: $key"
      KEY_ARGS=(-f "$key")
      ;;
  esac
}

posture_export() {
  local out="-" program
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json | -j) shift ;; # it is JSON either way
      --output | -o)
        [[ -n "${2:-}" ]] || posture_usage "$1 needs a file"
        out="$2"
        shift 2
        ;;
      *) posture_usage "unexpected argument: $1" ;;
    esac
  done
  posture_key
  program="$(posture_git --type=path gpg.ssh.program || true)"
  posture_report | tr -d '\n' >"$WORK/report"
  "${program:-ssh-keygen}" -Y sign -n "$POSTURE_NS" "${KEY_ARGS[@]}" "$WORK/report" >/dev/null 2>"$WORK/err" || true
  [[ -s "$WORK/report.sig" ]] || posture_refuse "not signed: $(tail -n 1 "$WORK/err")"
  jq -n --rawfile report "$WORK/report" --rawfile signature "$WORK/report.sig" \
    '{schema: "fleet/signed-posture.v1", report: $report, signature: $signature}' >"$WORK/signed"
  if [[ "$out" == - ]]; then
    cat "$WORK/signed"
    return
  fi
  cp "$WORK/signed" "$out" || posture_refuse "cannot write $out"
  ui_ok "Signed report" "$out"
  posture_rows <"$WORK/report"
}

# posture_signer SIGNERS: check $WORK/report.sig over $WORK/report. Sets
# SIGNER, or WHY and returns 1.
posture_signer() {
  local seen name
  if ! seen="$(ssh-keygen -Y check-novalidate -n "$POSTURE_NS" -s "$WORK/report.sig" <"$WORK/report" 2>&1)"; then
    WHY="the signature does not match: the report was changed after it was signed, or it is no posture signature"
    return 1
  fi
  SIGNER_KEY="$(grep -oE 'SHA256:[A-Za-z0-9+/]+' <<<"$seen" | head -n 1)" || true
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    if ssh-keygen -Y verify -f "$1" -I "$name" -n "$POSTURE_NS" -s "$WORK/report.sig" <"$WORK/report" >/dev/null 2>&1; then
      SIGNER="$name"
      return 0
    fi
  done < <(ssh-keygen -Y find-principals -f "$1" -s "$WORK/report.sig" 2>/dev/null)
  WHY="its key ${SIGNER_KEY:-} is not trusted for posture reports in $1"
  return 1
}

# posture_age MAX: check the signed report's schema and date. Sets AGE, or
# WHY and returns 1. Five minutes of clock difference is allowed.
posture_age() {
  if ! AGE="$(jq -er 'select(.schema == "fleet/posture.v1" and (.controls | type) == "array")
    | now - (.generated_at | fromdateiso8601) | floor' "$WORK/report" 2>/dev/null)"; then
    WHY="signed, but not a posture report with a date"
  elif ((AGE < -300)); then
    WHY="dated in the future: check both clocks"
  elif ((AGE > $1)); then
    WHY="$((AGE / 3600)) hours old, over the limit of $(($1 / 3600)) (--max-age)"
  else
    return 0
  fi
  return 1
}

# posture_judge FILE SIGNERS MAX_AGE: 0 when FILE is a fresh report signed by
# a trusted key; else 1, with WHY.
posture_judge() {
  if ! jq -e '.schema == "fleet/signed-posture.v1" and (.report | type) == "string" and (.signature | type) == "string"' \
    "$1" >/dev/null 2>&1; then
    WHY="not a signed posture report"
    return 1
  fi
  jq -j .report "$1" >"$WORK/report"
  jq -r .signature "$1" >"$WORK/report.sig"
  if [[ ! -f "$2" ]]; then
    WHY="no allowed signers file at ${2:-"git's gpg.ssh.allowedSignersFile (not set)"}"
    return 1
  fi
  posture_signer "$2" && posture_age "$3"
}

# The verified report with exactly the controls this version knows: one left
# out, or with a status that is none of the three, is unknown.
read -r -d '' POSTURE_CHECKED <<'JQ' || true
.controls as $c
| .controls = [("doctor", "drift", "commit_signing", "agent_pins", "agent_hooks", "ai_policy") as $n
    | ([$c[] | objects | select(.name == $n)] | first) // {name: $n, status: "unknown", detail: "not in the report"}
    | {name, detail: (.detail | tostring), status: (if .status == "pass" or .status == "fail" then .status else "unknown" end)}]
JQ

# posture_verify_args ARGS...: set FILE, SIGNERS, MAX_AGE and JSON.
posture_verify_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json | -j) JSON=1 ;;
      --signers | --max-age)
        [[ -n "${2:-}" ]] || posture_usage "$1 needs a value"
        if [[ "$1" == --signers ]]; then SIGNERS="$2"; else MAX_AGE="$2"; fi
        shift
        ;;
      -*) posture_usage "unknown option: $1" ;;
      *)
        [[ -z "$FILE" ]] || posture_usage "unexpected argument: $1"
        FILE="$1"
        ;;
    esac
    shift
  done
  [[ -n "$FILE" ]] || posture_usage "verify needs a file"
  [[ "$MAX_AGE" =~ ^[0-9]{1,12}$ ]] || posture_usage "--max-age takes seconds"
}

posture_verify() {
  local FILE="" SIGNERS="" MAX_AGE="$POSTURE_MAX_AGE" JSON=0 report=null verdict=rejected
  WHY="" SIGNER="" SIGNER_KEY="" AGE=""
  posture_verify_args "$@"
  [[ -n "$SIGNERS" ]] || SIGNERS="$(posture_git --type=path gpg.ssh.allowedSignersFile || true)"
  if posture_judge "$FILE" "$SIGNERS" "$MAX_AGE"; then
    verdict=verified
    report="$(jq -c "$POSTURE_CHECKED" "$WORK/report")"
  fi
  if [[ $JSON == 1 ]]; then
    jq -cn --arg verdict "$verdict" --arg why "$WHY" --arg signer "$SIGNER" --arg key "$SIGNER_KEY" --arg age "$AGE" \
      --argjson report "$report" 'def nul: if . == "" then null else . end;
      {schema: "fleet/posture-check.v1", verdict: $verdict, reason: ($why | nul), signer: ($signer | nul),
       key: ($key | nul), age_seconds: ($age | nul | if . then tonumber else . end), report: $report}'
  elif [[ $verdict == verified ]]; then
    ui_header "Posture of $(jq -r '.node.node_id | tostring | gsub("[[:cntrl:]]"; "")' <<<"$report")"
    ui_ok "Signed by" "$SIGNER ($SIGNER_KEY), $((AGE / 3600)) hours ago"
    posture_rows <<<"$report"
  else
    ui_err "Rejected" "$FILE: $WHY"
  fi
  [[ $verdict == verified ]] || return 2
  posture_all_pass <<<"$report"
}

has_command jq || posture_refuse "needs jq"
case "${1:-show}" in
  show | export | verify) ;;
  -*) set -- show "$@" ;;
  *) posture_usage "unknown subcommand: $1" ;;
esac
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-fleet-posture.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
verb="${1:-show}"
[[ $# -eq 0 ]] || shift
"posture_$verb" "$@"

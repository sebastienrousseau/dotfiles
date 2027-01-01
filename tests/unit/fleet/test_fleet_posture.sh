#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# dot fleet posture show|export|verify (plan P2.21) in a sandboxed home, with
# throwaway keys. The checks it reads (dot doctor, dot fleet status, dot ai
# inventory, dot ai policy) come from a stub bin/dot that prints a fixture for
# each, so a control's state is this test's to choose; the last case goes
# through the real bin/dot.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

for t in jq git ssh-keygen; do
  command -v "$t" >/dev/null 2>&1 && continue
  echo "SKIP: $t is not installed"
  echo "RESULTS:0:0:0"
  exit 0
done

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-fleet-posture.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
COV_ENV=()
for v in BASH_ENV PS4 COV_TRACE_FILE COV_ROOT; do
  [[ -z "${!v:-}" ]] || COV_ENV+=("$v=${!v}")
done

# The tree: the real plugins and lib, and a bin/dot that answers from $FIX.
TREE="$WORK/tree"
[[ -z "${COV_TRACE_DIR:-}" || ! -d "${COV_TRACE_DIR:-}" ]] || TREE="$(mktemp -d "$COV_TRACE_DIR/posture.XXXXXX")"
H="$WORK/home" FIX="$WORK/fix"
mkdir -p "$TREE/bin" "$H/.local/bin" "$FIX" "$WORK/tools"
ln -s "$REPO_ROOT/lib" "$TREE/lib"
ln -s "$REPO_ROOT/plugins" "$TREE/plugins"
cat >"$TREE/bin/dot" <<SH
#!/usr/bin/env bash
# With \$FIX/meet: say who is here, and wait up to 10 s for all four.
if [[ -d "$FIX/meet" ]]; then
  : >"$FIX/meet/\$1-\$2"
  for ((i = 0; i < 100; i++)); do
    here=("$FIX/meet"/*)
    [[ \${#here[@]} -lt 4 ]] || break
    sleep 0.1
  done
  [[ \${#here[@]} -ge 4 ]] || : >"$FIX/alone"
fi
# With \$FIX/hang: this check never answers, and a program of it lives on.
if [[ "\$(cat "$FIX/hang" 2>/dev/null)" == "\$1 \$2" ]]; then
  sleep 97 &
  echo \$! >"$FIX/hung"
  wait
fi
case "\$1 \$2" in
  "ai policy") exit "\$(cat "$FIX/policy.rc")" ;;
  "ai inventory") cat "$FIX/inventory.json" ;;
  "fleet status") cat "$FIX/status.json" ;;
  "doctor --json") cat "$FIX/doctor.json"; exit 1 ;;
esac
SH
printf '#!/bin/sh\nexit 0\n' >"$H/.local/bin/dot-policy"
chmod +x "$H/.local/bin/dot-policy"
ln -s "$(command -v jq)" "$WORK/tools/jq"

# good: every control passes.
good() {
  printf '{"node_id":"laptop","namespace":"home","version":"0.2.577","os":"Linux","kernel":"7.4","shell":"zsh","drift":"clean","last_apply":"2026-12-28T00:00:00Z"}' >"$FIX/status.json"
  printf '{"status":"healthy","verdict":"ok","total":2,"passed":1,"warnings":1,"failures":0,"results":[{"check":"zsh","status":"pass","message":"/home/alice/bin/zsh"},{"check":"PATH","status":"warn","message":"/home/alice/x"}]}' >"$FIX/doctor.json"
  printf '{"schema":"ai/inventory.v1","host":"laptop","time":"2026-12-28T00:00:00Z","policy":{"path":"/home/alice/p","sha256":"%064d"},"agents":[{"name":"codex","version":"1.2.3","pin":"1.2.3","auth":"key","hooks":"wired"}],"drift":[]}' 7 >"$FIX/inventory.json"
  echo 0 >"$FIX/policy.rc"
}

# key NAME: a throwaway key pair at $WORK/NAME.
key() { ssh-keygen -q -t ed25519 -N '' -C "$1" -f "$WORK/$1"; }

# gitcfg KEY: the home signs with KEY and trusts $WORK/signers.
gitcfg() {
  printf '[gpg]\n\tformat = ssh\n[gpg "ssh"]\n\tallowedSignersFile = %s/signers\n[user]\n\tsigningkey = %s\n[commit]\n\tgpgsign = true\n' "$WORK" "$1" >"$H/.gitconfig"
}

# posture ARGS...: dot fleet posture ARGS... from the tree; RC and OUT.
posture() {
  RC=0
  OUT="$(cd "$WORK" && env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$H" PATH="$WORK/tools:/usr/bin:/bin" \
    DOT_FLEET_CHECK_TIMEOUT="${LIMIT:-60}" NO_COLOR=1 TERM=dumb LC_ALL=C bash "$TREE/plugins/fleet/dot-fleet" posture "$@" 2>&1 </dev/null)" || RC=$?
}

# control NAME: that control's status in OUT, a report.
control() { jq -r --arg n "$1" '.controls[] | select(.name == $n).status' <<<"$OUT"; }

# resign REPORT_FILTER: $WORK/p.json's report through a jq filter, signed again
# with the laptop's key, as a machine that lies about itself would.
resign() {
  jq -r .report "$WORK/p.json" | jq -cj "$1" >"$WORK/r"
  rm -f "$WORK/r.sig"
  ssh-keygen -q -Y sign -n dot-fleet-posture -f "$WORK/laptop" "$WORK/r"
  jq -n --rawfile r "$WORK/r" --rawfile s "$WORK/r.sig" '{schema: "fleet/signed-posture.v1", report: $r, signature: $s}' >"$WORK/q.json"
}

key laptop
key stranger
printf 'me@example.org %s\n' "$(cut -d' ' -f1,2 "$WORK/laptop.pub")" >"$WORK/signers"
gitcfg "$WORK/laptop.pub"
good

test_start "show_reports_each_control_from_its_check"
posture show --json
assert_equals "0" "$RC" "every control passes: $OUT"
assert_equals "fleet/posture.v1" "$(jq -r .schema <<<"$OUT")" "the report's schema"
assert_equals "laptop" "$(jq -r .node.node_id <<<"$OUT")" "names the node"
assert_equals "agent_hooks agent_pins ai_policy commit_signing doctor drift" \
  "$(jq -r '[.controls[] | select(.status == "pass").name] | sort | join(" ")' <<<"$OUT")" "six controls"
assert_equals "PATH" "$(jq -r '.doctor.warned[0]' <<<"$OUT")" "names a warned check"
assert_not_contains "alice" "$OUT" "no path, so no user name"
assert_not_contains '"auth"' "$OUT" "not how an agent signs in"
posture
assert_equals "0" "$RC" "show is the default"
assert_contains "commit_signing" "$OUT" "as a table"

test_start "the_checks_run_side_by_side"
mkdir "$FIX/meet"
posture show --json
assert_equals "0" "$RC" "every control passes: $OUT"
assert_equals "ai-inventory ai-policy doctor---json fleet-status" "$(find "$FIX/meet" -type f -exec basename {} \; | LC_ALL=C sort | xargs)" "the checks that ran"
assert_false '[[ -e "$FIX/alone" ]]' "none had to wait for another to end"
rm -r "${FIX:?}/meet"

test_start "a_failed_check_fails_its_control"
sed -i.bak 's/"failures":0/"failures":2/; s/"check":"zsh","status":"pass"/"check":"zsh","status":"fail"/' "$FIX/doctor.json"
sed -i.bak 's/"clean"/"drifted"/' "$FIX/status.json"
sed -i.bak 's/"drift":\[\]/"drift":[{"agent":"codex","kind":"version","message":"m"},{"agent":"codex","kind":"hooks","message":"m"}]/' "$FIX/inventory.json"
echo 1 >"$FIX/policy.rc"
gitcfg "" # signing on, and no key
posture show --json
assert_equals "1" "$RC" "exit 1"
for c in doctor drift commit_signing agent_pins agent_hooks ai_policy; do
  assert_equals "fail" "$(control "$c")" "$c"
done
assert_equals "zsh" "$(jq -r '.doctor.failed[0]' <<<"$OUT")" "names the failed check"

test_start "what_cannot_be_checked_is_unknown"
for f in doctor status inventory; do printf 'not json' >"$FIX/$f.json"; done
printf '[commit\n' >"$H/.gitconfig" # git cannot read it
posture show --json
assert_equals "1" "$RC" "exit 1"
for c in doctor drift commit_signing agent_pins agent_hooks ai_policy; do
  assert_equals "unknown" "$(control "$c")" "$c"
done
assert_equals "null" "$(jq -r .doctor <<<"$OUT")" "no doctor counts"
good
gitcfg "$WORK/laptop.pub"
sed -i.bak 's/"clean"/"unknown"/' "$FIX/status.json"
sed -i.bak 's/"wired"/"unknown"/; s/"version":"1.2.3"/"version":null/' "$FIX/inventory.json"
mv "$H/.local/bin/dot-policy" "$H/dot-policy"
posture show --json
for c in drift agent_pins agent_hooks ai_policy; do
  assert_equals "unknown" "$(control "$c")" "$c, from a check that says so"
done
mv "$H/dot-policy" "$H/.local/bin/dot-policy"

test_start "no_policy_fails_and_no_agent_has_nothing_to_check"
good
jq -c '.policy.sha256 = null' "$FIX/inventory.json" >"$FIX/i" && mv "$FIX/i" "$FIX/inventory.json"
posture show --json
assert_equals "fail" "$(control ai_policy)" "agents and no policy"
jq -c '.agents = []' "$FIX/inventory.json" >"$FIX/i" && mv "$FIX/i" "$FIX/inventory.json"
posture show --json
assert_equals "0" "$RC" "no agent installed: $OUT"
assert_contains "no agent installed" "$OUT" "and says so"
printf '[user]\n\tname = x\n' >"$H/.gitconfig"
posture show --json
assert_equals "fail" "$(control commit_signing)" "signing off is a failure, not an unknown"
good
gitcfg "$WORK/laptop.pub"

test_start "a_check_that_never_answers_is_unknown"
for hung in "doctor --json/doctor" "fleet status/drift" "ai inventory/agent_pins" "ai policy/ai_policy"; do
  printf '%s' "${hung%/*}" >"$FIX/hang"
  began=$SECONDS
  LIMIT=1 posture show --json
  assert_equals "1 unknown" "$RC $(control "${hung#*/}")" "dot ${hung%/*}"
  assert_true "((SECONDS - began < 20))" "and the report does not wait for it"
  assert_false "kill -0 $(cat "$FIX/hung")" "nor does its program live on"
done
rm "$FIX/hang"

test_start "export_signs_and_another_machine_verifies"
posture export --output "$WORK/p.json"
assert_equals "0" "$RC" "exports: $OUT"
assert_equals "fleet/signed-posture.v1" "$(jq -r .schema "$WORK/p.json")" "the envelope's schema"
assert_not_contains "PRIVATE" "$(cat "$WORK/p.json")" "no private key in it"
posture verify "$WORK/p.json"
assert_equals "0" "$RC" "verifies: $OUT"
assert_contains "me@example.org" "$OUT" "names the signer"
assert_contains "laptop" "$OUT" "and the node"
posture verify "$WORK/p.json" --json
assert_equals "fleet/posture-check.v1 verified me@example.org" \
  "$(jq -r '[.schema, .verdict, .signer] | join(" ")' <<<"$OUT")" "the verdict as JSON"
posture export
assert_equals "fleet/signed-posture.v1" "$(jq -r .schema <<<"$OUT")" "without --output, the envelope is on stdout"
posture export --output -
assert_equals "fleet/signed-posture.v1" "$(jq -r .schema <<<"$OUT")" "and with --output -"
assert_false "test -e '$WORK/-'" "which makes no file of that name"

test_start "a_changed_report_is_rejected"
jq '.report |= sub("laptop"; "server")' "$WORK/p.json" >"$WORK/q.json"
posture verify "$WORK/q.json"
assert_equals "2" "$RC" "exit 2"
assert_contains "changed after it was signed" "$OUT" "says why"
assert_not_contains "commit_signing" "$OUT" "prints none of it"
posture verify "$WORK/q.json" --json
assert_equals "rejected null" "$(jq -r '"\(.verdict) \(.report)"' <<<"$OUT")" "nor as JSON"
jq '.signature = "none"' "$WORK/p.json" >"$WORK/q.json"
posture verify "$WORK/q.json"
assert_equals "2" "$RC" "no signature"
printf '{"schema":"fleet/posture.v1"}' >"$WORK/q.json"
posture verify "$WORK/q.json"
assert_equals "2" "$RC" "an unsigned report"
assert_contains "not a signed posture report" "$OUT" "says so"

test_start "an_unknown_signer_is_rejected"
gitcfg "$WORK/stranger"
posture export --output "$WORK/s.json"
gitcfg "$WORK/laptop.pub"
posture verify "$WORK/s.json"
assert_equals "2" "$RC" "exit 2"
assert_contains "not trusted" "$OUT" "says why"
printf 'other@example.org %s\n' "$(cut -d' ' -f1,2 "$WORK/stranger.pub")" >"$WORK/other"
posture verify "$WORK/s.json" --signers "$WORK/other"
assert_equals "0" "$RC" "trusted by another signers file: $OUT"

test_start "a_key_trusted_for_git_alone_does_not_count"
printf 'me@example.org namespaces="git" %s\n' "$(cut -d' ' -f1,2 "$WORK/laptop.pub")" >"$WORK/gitonly"
posture verify "$WORK/p.json" --signers "$WORK/gitonly"
assert_equals "2" "$RC" "exit 2"
posture verify "$WORK/p.json" --signers "$WORK/none"
assert_equals "2" "$RC" "no signers file"
assert_contains "allowed signers" "$OUT" "says so"
cp "$H/.gitconfig" "$WORK/gitconfig.kept"
: >"$H/.gitconfig"
posture verify "$WORK/p.json"
cp "$WORK/gitconfig.kept" "$H/.gitconfig"
assert_contains "at git's gpg.ssh.allowedSignersFile (not set)" "$OUT" "and which git setting names one"

test_start "a_stale_or_future_report_is_rejected"
resign '.generated_at = "2020-01-01T00:00:00Z"'
posture verify "$WORK/q.json"
assert_equals "2" "$RC" "exit 2"
assert_contains "old" "$OUT" "says why"
posture verify "$WORK/q.json" --max-age 999999999
assert_equals "0" "$RC" "within a longer limit: $OUT"
resign '.generated_at = "2999-01-01T00:00:00Z"'
posture verify "$WORK/q.json" --max-age 999999999
assert_equals "2" "$RC" "dated in the future"
resign '.generated_at = "soon"'
posture verify "$WORK/q.json"
assert_equals "2" "$RC" "no date"

test_start "a_missing_control_is_unknown_and_a_failed_one_shows"
resign '.controls |= map(select(.name != "drift"))'
posture verify "$WORK/q.json"
assert_equals "1" "$RC" "authentic, but not all pass: $OUT"
assert_contains "not in the report" "$OUT" "the control left out"
resign '.controls[0].status = "excellent"'
posture verify "$WORK/q.json" --json
assert_equals "1" "$RC" "a status that is none of the three"
assert_contains '"unknown"' "$(jq -c '[.report.controls[].status]' <<<"$OUT")" "is unknown"
resign '.node.node_id = "a\u001b[2Jb"'
posture verify "$WORK/q.json"
assert_not_contains $'\033[2J' "$OUT" "no control character reaches the terminal"

test_start "the_key_can_be_the_public_key_itself"
eval "$(ssh-agent -a "$WORK/agent" -s)" >/dev/null
ssh-add -q "$WORK/laptop"
gitcfg "key::$(cut -d' ' -f1,2 "$WORK/laptop.pub")"
COV_ENV+=(SSH_AUTH_SOCK="$SSH_AUTH_SOCK")
posture export --json --output "$WORK/agent.json"
assert_equals "0" "$RC" "ssh-agent signs: $OUT"
posture verify "$WORK/agent.json"
assert_equals "0" "$RC" "and it verifies"
ssh-agent -k >/dev/null

test_start "export_refuses_without_an_ssh_key"
printf '[user]\n\tname = x\n' >"$H/.gitconfig"
posture export --output "$WORK/n.json"
assert_equals "2" "$RC" "no key configured"
assert_contains "signing key" "$OUT" "says so"
assert_file_not_exists "$WORK/n.json" "writes nothing"
gitcfg ""
posture export
assert_equals "2" "$RC" "SSH signing without a key"
gitcfg "$WORK/gone"
posture export --output "$WORK/n.json"
assert_equals "2" "$RC" "a key that is not there"
assert_file_not_exists "$WORK/n.json" "writes nothing"

test_start "usage_errors"
for a in "verify" "verify $WORK/p.json --max-age x" "verify $WORK/p.json --max-age x5" "verify $WORK/p.json extra" "show --bogus" "bogus" "export --output" "export extra"; do
  posture $a
  assert_equals "64" "$RC" "posture $a"
done
posture verify "$WORK/absent.json"
assert_equals "2" "$RC" "no such file"

test_start "through_the_real_dot"
gitcfg "$WORK/laptop.pub"
RC=0
env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$H" PATH="$WORK/tools:/usr/bin:/bin" NO_COLOR=1 TERM=dumb \
  bash "$REPO_ROOT/bin/dot" fleet posture export --output "$WORK/real.json" >"$WORK/log" 2>&1 </dev/null || RC=$?
assert_equals "0" "$RC" "exports: $(cat "$WORK/log")"
posture verify "$WORK/real.json" --json
assert_equals "verified" "$(jq -r .verdict <<<"$OUT")" "and verifies"
assert_equals "true" "$(jq '.report.doctor.passed > 5' <<<"$OUT")" "with dot doctor's own counts"

if python3 -c 'import jsonschema' 2>/dev/null; then
  test_start "the_documents_match_their_schemas"
  check() {
    python3 -c 'import json,sys,jsonschema
jsonschema.Draft202012Validator(json.load(open(sys.argv[1]))).validate(json.load(open(sys.argv[2])))' \
      "$REPO_ROOT/schemas/cli/$1.schema.json" "$2" 2>&1
  }
  jq -r .report "$WORK/real.json" >"$WORK/doc"
  assert_equals "" "$(check fleet-posture.v1 "$WORK/doc")" "the report"
  assert_equals "" "$(check fleet-signed-posture.v1 "$WORK/real.json")" "the envelope"
  printf '%s' "$OUT" >"$WORK/doc"
  assert_equals "" "$(check fleet-posture-check.v1 "$WORK/doc")" "the verdict"
fi

print_summary

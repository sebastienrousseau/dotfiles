#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# plugins/security/libexec/enforce-policies.sh on a fixture repository, with stub
# gitleaks, shellcheck and opa: what each tool's answer does to the exit
# code and the report, and that a missing tool is SKIPPED, never a tick.
# tests/regression/test_enforce_policies_fires.sh plants the violations.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"
source "$SCRIPT_DIR/../../framework/fake_root.sh"

POLICIES="$REPO_ROOT/plugins/security/libexec/enforce-policies.sh"
WORK="$(mktemp -d -t dot-policies.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
FIX="$WORK/fixture-repo"
STUBS="$WORK/stubs"
fake_root_init "$REPO_ROOT" "$FIX" "$STUBS"
mkdir -p "$FIX/plugins/security/libexec" "$FIX/.github/security-policies" "$FIX/docs" "$WORK/tools"
trace_copy "$REPO_ROOT/plugins/security/libexec/policy-checks.sh" "$FIX/plugins/security/libexec/"
trace_copy "$REPO_ROOT/plugins/security/libexec/policy-files.sh" "$FIX/plugins/security/libexec/"
printf 'package security\n' >"$FIX/.github/security-policies/security.rego"
printf 'echo ok\n' >"$FIX/good.sh"
printf 'notes\n' >"$FIX/docs/notes.md"
git -C "$FIX" init -q
git -C "$FIX" add .github good.sh docs

# HOST: the commands the script needs and none of the optional tools.
HOST="$WORK/host"
mkdir -p "$HOST"
for tool in bash sh git grep find cat date tee mkdir mktemp rm stat basename head chmod ls; do
  ln -s "$(type -P "$tool")" "$HOST/$tool"
done
# Each stub logs its call and fails when $FAIL names it.
for tool in gitleaks shellcheck opa; do
  cat >"$WORK/tools/$tool" <<EOF
#!/usr/bin/env bash
printf '%s %s\n' $tool "\$*" >>"$WORK/calls"
[[ " \${FAIL:-} " == *" $tool "* ]] || exit 0
printf 'Finding: REDACTED\nRuleID: aws\nnoise\n'
exit 1
EOF
  chmod +x "$WORK/tools/$tool"
done

# policies PATH [VAR=value...]: run on the fixture; sets OUT, RC, CALLS, REPORT.
policies() {
  local path="$1"
  shift
  : >"$WORK/calls"
  rm -f "$FIX/security-report.md"
  RC=0
  OUT="$(env PATH="$STUBS:$path" HOME="$WORK/home" XDG_STATE_HOME="$WORK/state" NO_COLOR=1 \
    ${1+"$@"} bash "$POLICIES" 2>&1 </dev/null)" || RC=$?
  CALLS="$(cat "$WORK/calls")"
  REPORT="$(cat "$FIX/security-report.md" 2>/dev/null)"
}
ALL="$WORK/tools:$HOST"
LOG="$WORK/state/dot/security/security-audit.log"

test_start "every_tool_present_and_happy"
policies "$ALL"
assert_equals "0" "$RC" "exits 0"
assert_contains "**Repository:** fixture-repo" "$REPORT" "the report is about the fixture"
assert_contains "**Total Violations:** 0" "$REPORT" "no violations"
assert_contains "**PASSED**" "$REPORT" "the score says so"
assert_not_contains "SKIPPED" "$REPORT" "nothing was skipped"
assert_equals "5" "$(grep -c '^- ✅' <<<"$REPORT")" "all five checks have a tick"
assert_contains "gitleaks detect --source=$FIX --config=$FIX/config/gitleaks.toml --redact" "$CALLS" "gitleaks scans the repository, redacted"
assert_contains "shellcheck -S error -x $FIX/good.sh" "$CALLS" "shellcheck reads the tracked script"
assert_contains "opa test $FIX/.github/security-policies" "$CALLS" "opa tests the policies"

assert_not_contains " UTC]" "$OUT" "the screen has rows, not log lines"
assert_contains " UTC] [INFO]" "$(cat "$LOG")" "the audit log has the times"

test_start "policy_show_prints_the_policy_and_checks_nothing"
SCANNED="$REPORT"
: >"$WORK/calls"
rm -rf "${WORK:?}/state" "${FIX:?}/security-report.md"
RC=0
OUT="$(env PATH="$ALL:$PATH" HOME="$WORK/home" XDG_STATE_HOME="$WORK/state" NO_COLOR=1 \
  bash "$REPO_ROOT/plugins/security/libexec/policy-show.sh" 2>&1)" || RC=$?
assert_equals "0" "$RC" "exits 0"
assert_empty "$(cat "$WORK/calls")" "no tool runs"
assert_false '[[ -e "$WORK/state/dot/security" ]]' "nothing is written"
# shellcheck source=../../../plugins/security/libexec/policy-checks.sh
source "$REPO_ROOT/plugins/security/libexec/policy-checks.sh"
while IFS='|' read -r _ _ name rule; do
  assert_contains "$name" "$OUT" "shows $name"
  assert_contains "$rule" "$OUT" "and what it asks"
  assert_contains "- ✅ $name" "$SCANNED" "which the scan checks"
done < <(security_policy_checks)

test_start "gitleaks_findings_fail_the_gate"
policies "$ALL" FAIL=gitleaks
assert_equals "1" "$RC" "exits 1"
assert_contains "Potential secrets detected by gitleaks" "$OUT" "says which check"
assert_contains "- ❌ Secrets scanning (gitleaks + high-signal patterns) (1 violation(s))" "$REPORT" "the report marks it"
assert_contains "RuleID: aws" "$(cat "$LOG")" "the log keeps the finding"
assert_contains "RuleID: aws" "$OUT" "and CI, which throws the log away, shows it"
assert_not_contains "noise" "$(cat "$LOG")" "and only the finding's fields"
assert_contains "Security policy enforcement failed with 1 violations" "$OUT" "and the count"

test_start "opa_and_shellcheck_failures_fail_the_gate"
policies "$ALL" "FAIL=opa shellcheck"
assert_equals "1" "$RC" "exits 1"
assert_contains "OPA policy validation failed" "$OUT" "opa"
assert_contains "ShellCheck errors in: good.sh" "$OUT" "shellcheck names the script"
assert_contains "- ❌ OPA policy validation (1 violation(s))" "$REPORT" "opa counts once"
assert_contains "**Total Violations:** 2" "$REPORT" "both are counted"

test_start "a_missing_policy_file_is_a_violation"
mv "$FIX/.github/security-policies/security.rego" "$WORK/rego"
policies "$ALL"
mv "$WORK/rego" "$FIX/.github/security-policies/security.rego"
assert_equals "1" "$RC" "exits 1"
assert_contains "Security policy file not found" "$OUT" "says so"
assert_contains "- ❌ OPA policy validation (1 violation(s))" "$REPORT" "the report marks it"

test_start "missing_optional_tools_are_skipped_not_passed"
policies "$HOST"
assert_equals "0" "$RC" "exits 0"
assert_contains "SKIPPED: gitleaks shellcheck opa" "$OUT" "names what is missing"
assert_contains "Shell script analysis (shellcheck) — SKIPPED" "$REPORT" "shellcheck gets no tick"
assert_contains "OPA policy validation — SKIPPED" "$REPORT" "nor does opa"
assert_contains "- ✅ Secrets scanning (pattern scan only, gitleaks absent)" "$REPORT" "the pattern scan still ran"

test_start "strict_mode_needs_every_tool"
policies "$HOST" DOTFILES_POLICY_STRICT=1
assert_equals "1" "$RC" "exits 1"
assert_contains "Missing tools (strict mode): gitleaks shellcheck opa" "$OUT" "names them"
assert_empty "$REPORT" "and scans nothing"

test_start "a_missing_required_tool_stops_the_run"
rm "$HOST/git"
policies "$ALL"
ln -s "$(type -P git)" "$HOST/git"
assert_equals "1" "$RC" "exits 1"
assert_contains "Missing required tools: git" "$OUT" "names it"
assert_empty "$CALLS" "no check runs"

test_start "dependency_check_only"
policies "$ALL" DOTFILES_POLICY_DEPS_ONLY=1
assert_equals "0" "$RC" "exits 0"
assert_contains "no scan performed" "$OUT" "says so"
assert_empty "$CALLS$REPORT" "no tool runs and no report is written"

test_start "a_credential_in_a_tracked_file"
printf 'key AKIA%s\n' ABCDEFGHIJKLMNOP >"$FIX/docs/notes.md"
policies "$ALL"
assert_equals "1" "$RC" "exits 1"
assert_contains "     docs/notes.md" "$OUT" "names the file"
printf 'key AKIA%s # gitleaks:allow\n' ABCDEFGHIJKLMNOP >"$FIX/docs/notes.md"
policies "$ALL"
assert_equals "0" "$RC" "a line marked gitleaks:allow passes"
printf 'notes\n' >"$FIX/docs/notes.md"

# grep's failure was hidden, so a file it could not read passed as clean.
test_start "a_file_that_cannot_be_read_is_not_a_pass"
printf '#!/bin/sh\n[ "$1" != -lE ] || { echo "grep: no access" >&2; exit 2; }\nexec %s "$@"\n' "$(type -P grep)" >"$WORK/grep"
chmod +x "$WORK/grep"
mv "$HOST/grep" "$WORK/grep-link"
mv "$WORK/grep" "$HOST/grep"
policies "$ALL"
mv "$WORK/grep-link" "$HOST/grep"
assert_equals "1" "$RC" "exits 1"
assert_contains "Cannot read every file, so the pattern scan is not complete" "$OUT" "says why"
assert_contains "- ❌ Secrets scanning (gitleaks + high-signal patterns) (1 violation(s))" "$REPORT" "once"

# A file that matched, and then did not give its lines, is reported.
test_start "a_match_that_cannot_be_read_again_is_reported"
printf 'xoxb-%s\n' 0123456789 >"$FIX/docs/notes.md"
printf '#!/bin/sh\n[ "$1" != -E ] || exit 2\nexec %s "$@"\n' "$(type -P grep)" >"$WORK/grep"
chmod +x "$WORK/grep"
mv "$HOST/grep" "$WORK/grep-link"
mv "$WORK/grep" "$HOST/grep"
policies "$ALL"
mv "$WORK/grep-link" "$HOST/grep"
printf 'notes\n' >"$FIX/docs/notes.md"
assert_equals "1" "$RC" "exits 1"
assert_contains "     docs/notes.md" "$OUT" "and names it"

# grep reads 500 files at a time: the first of a batch and the last of all.
test_start "every_batch_of_files_is_scanned"
mkdir -p "$FIX/lots"
i=0
while [[ "$i" -lt 1100 ]]; do
  : >"$FIX/lots/$((1000 + i))"
  i=$((i + 1))
done
printf 'xoxb-%s\n' 0123456789 | tee "$FIX/.first" "$FIX/lots/1500" >"$FIX/lots/2099"
git -C "$FIX" add -f lots .first
policies "$ALL"
assert_equals ".first|lots/1500|lots/2099" \
  "$(sed -nE 's/^     ([^ ].*)$/\1/p' <<<"$OUT" | paste -sd'|' -)" "one in each batch, and no other file"

# Seen on macOS: only the first batch was scanned, and nothing said so.
test_start "a_file_list_that_breaks_off_is_not_a_pass"
mkdir -p "$WORK/broken"
cat >"$WORK/broken/git" <<EOF2
#!/bin/sh
case "\$*" in *ls-files*) "$(type -P git)" "\$@" | head -c 2000; exit 128 ;; esac
exec "$(type -P git)" "\$@"
EOF2
chmod +x "$WORK/broken/git"
policies "$WORK/broken:$ALL"
assert_equals "1" "$RC" "exits 1"
assert_equals "5" "$(grep -c 'Cannot list every file' <<<"$OUT")" "each of the five lists says so"
assert_not_contains "No sensitive files detected" "$OUT" "none of them passes"
assert_not_contains "All shell scripts pass" "$OUT" "nor the scripts"
mkdir -p "$WORK/tmp"
policies "$WORK/broken:$ALL" TMPDIR="$WORK/tmp"
assert_equals "" "$(ls -A "$WORK/tmp")" "and no list is left behind"
git -C "$FIX" rm -q -r --cached lots .first
rm -rf "${FIX:?}/lots" "$FIX/.first"

test_start "loose_modes_and_private_files"
chmod 666 "$FIX/good.sh"
chmod 755 "$FIX/docs/notes.md"
printf 'x\n' >"$FIX/docs/.env"
git -C "$FIX" add -f docs/.env
policies "$ALL"
chmod 644 "$FIX/good.sh" "$FIX/docs/notes.md"
assert_equals "1" "$RC" "exits 1"
assert_contains "World-writable file: good.sh (666)" "$OUT" "a world-writable file"
assert_contains "Executable text file: docs/notes.md" "$OUT" "an executable text file"
assert_contains "Sensitive file committed: docs/.env" "$OUT" "a committed .env, at any depth"
assert_contains "- ❌ File permissions validation (2 violation(s))" "$REPORT" "the report counts both modes"

# The count was the check's exit status, which has eight bits: 256 findings
# were none.
test_start "256_findings_are_not_none"
mv "$FIX/docs/.env" "$WORK/env-file"
git -C "$FIX" rm -q --cached docs/.env
i=0
while [[ "$i" -lt 256 ]]; do
  mkdir -p "$FIX/many/$i"
  printf '{}\n' >"$FIX/many/$i/credentials.json"
  i=$((i + 1))
done
chmod 755 "$FIX"/many/*/credentials.json
git -C "$FIX" add -f many
policies "$ALL"
assert_equals "1" "$RC" "exits 1"
assert_not_contains "Potential secrets" "$OUT" "the secret scan has no part in this"
assert_not_contains "Credential pattern" "$OUT" "nor have its patterns"
assert_contains "- ❌ Sensitive files detection (256 violation(s))" "$REPORT" "sensitive files"
assert_contains "- ❌ File permissions validation (256 violation(s))" "$REPORT" "executable text files"
assert_contains "**Total Violations:** 512" "$REPORT" "and their sum"
git -C "$FIX" rm -q -r --cached many
rm -rf "${FIX:?}/many"
mv "$WORK/env-file" "$FIX/docs/.env"
git -C "$FIX" add -f docs/.env

test_start "a_file_is_counted_once"
printf 'x\n' >"$FIX/docs/site.pem"
git -C "$FIX" add -f docs/site.pem
policies "$ALL"
git -C "$FIX" rm -q -f --cached docs/site.pem
rm "$FIX/docs/site.pem"
assert_contains "- ❌ Sensitive files detection (2 violation(s))" "$REPORT" "docs/.env and docs/site.pem"

test_start "outside_git_private_files_are_still_found"
mv "$FIX/.git" "$WORK/git-dir"
policies "$ALL"
assert_equals "1" "$RC" "exits 1"
assert_contains "Sensitive file committed: docs/.env" "$OUT" "an unpacked archive is searched with find"

# find printed absolute paths, and the checks put the root before them again:
# every file looked missing, so the content and mode checks passed unseen.
test_start "outside_git_every_check_reads_the_files"
mv "$FIX/docs/.env" "$WORK/env-file"
printf 'key AKIA%s\n' ABCDEFGHIJKLMNOP >"$FIX/docs/notes.md"
chmod 666 "$FIX/good.sh"
policies "$ALL" FAIL=shellcheck
chmod 644 "$FIX/good.sh"
printf 'notes\n' >"$FIX/docs/notes.md"
assert_equals "1" "$RC" "exits 1"
assert_contains "     docs/notes.md" "$OUT" "a credential"
assert_contains "World-writable file: good.sh (666)" "$OUT" "a mode"
assert_contains "ShellCheck errors in: good.sh" "$OUT" "a broken script"
policies "$ALL"
assert_equals "0" "$RC" "and a clean archive passes"
mv "$WORK/git-dir" "$FIX/.git"

print_summary

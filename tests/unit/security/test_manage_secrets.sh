#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# scripts/security/manage-secrets.sh, each command run against a fixture
# repository: .env.local is created private and ignored by git, never
# overwritten without --force; validate names each problem; check finds a
# hardcoded credential; clean removes the reports and nothing else.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(mktemp -d -t dot-manage-secrets.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
FIX="$WORK/repo"
TEMPLATE="$FIX/.github/security-policies/environment-template.env"
MANAGE="$FIX/scripts/security/manage-secrets.sh"
mkdir -p "$WORK/bin" "$FIX/scripts/security" "${TEMPLATE%/*}" "$FIX/.git"
ln -s "$REPO_ROOT/lib" "$FIX/lib"
trace_copy "$REPO_ROOT/scripts/security/manage-secrets.sh" "$MANAGE"
printf 'GITHUB_TOKEN="fixture-value"\n' >"$TEMPLATE"

# manage ARGS...: run the script on the fixture; sets OUT and RC.
manage() {
  RC=0
  OUT="$(env -u GITHUB_TOKEN PATH="$WORK/bin:$PATH" NO_COLOR=1 bash "$MANAGE" "$@" 2>&1 </dev/null)" || RC=$?
}

mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %OLp "$1"; }

test_start "template_prints_the_template"
manage template
assert_equals "0" "$RC" "exits 0"
assert_contains 'GITHUB_TOKEN="fixture-value"' "$OUT" "the fixture's template is shown"
if [[ "$OUT" != *fixture-value* ]]; then
  # The script does not look in the fixture: the commands below would write
  # in the checkout.
  print_summary
  exit 1
fi

test_start "help_lists_the_commands"
for flag in "" -h --help help; do
  manage ${flag:+"$flag"}
  assert_equals "0" "$RC" "'$flag' exits 0"
  assert_contains "rotate      Help rotate secrets and tokens" "$OUT" "'$flag' prints the usage"
done

test_start "an_unknown_command_is_an_error"
manage explode
assert_equals "1" "$RC" "exits 1"
assert_contains "Unknown command: explode" "$OUT" "names it"
assert_contains "USAGE:" "$OUT" "and prints the usage"

test_start "validate_without_env_local"
manage validate
assert_equals "1" "$RC" "exits 1"
assert_contains ".env.local not found" "$OUT" "says what is missing"

test_start "init_creates_a_private_ignored_file"
printf 'coverage/\n' >"$FIX/.gitignore"
manage init
assert_equals "0" "$RC" "exits 0"
assert_equals "$(cat "$TEMPLATE")" "$(cat "$FIX/.env.local")" "holds the template"
assert_equals "600" "$(mode_of "$FIX/.env.local")" "only the owner can read it"
assert_equals "coverage/
.env.local" "$(cat "$FIX/.gitignore")" "git ignores it"

test_start "init_keeps_an_existing_file"
printf 'GITHUB_TOKEN="mine"\n' >"$FIX/.env.local"
manage init
assert_equals "1" "$RC" "exits 1"
assert_contains "Use --force to overwrite" "$OUT" "says how to replace it"
assert_equals 'GITHUB_TOKEN="mine"' "$(cat "$FIX/.env.local")" "the file is unchanged"

test_start "init_force_replaces_it"
manage init --force
assert_equals "0" "$RC" "exits 0"
assert_equals "$(cat "$TEMPLATE")" "$(cat "$FIX/.env.local")" "holds the template again"
assert_equals "1" "$(grep -c 'env.local' "$FIX/.gitignore")" ".gitignore gets no second line"

test_start "validate_passes_on_a_complete_private_file"
manage validate
assert_equals "0" "$RC" "exits 0"
assert_contains "GITHUB_TOKEN is configured" "$OUT" "the required variable is set"
assert_contains "Environment configuration is valid" "$OUT" "says so"
assert_not_contains "fixture-value" "$OUT" "and never prints the value"

test_start "validate_notes_configured_credentials"
printf 'GITHUB_TOKEN="x"\ndb_password="y"\n' >"$FIX/.env.local"
manage validate
assert_equals "0" "$RC" "still valid"
assert_contains "Found configured credentials" "$OUT" "reports them"

test_start "validate_counts_each_problem"
printf 'OTHER=1\n' >"$FIX/.env.local"
chmod 644 "$FIX/.env.local"
manage validate
assert_equals "1" "$RC" "exits 1"
assert_contains "incorrect permissions (644)" "$OUT" "the mode"
assert_contains "GITHUB_TOKEN is not set" "$OUT" "the missing variable"
assert_contains "Found 2 configuration issues" "$OUT" "both are counted"

test_start "validate_reports_a_file_that_does_not_load"
printf 'GITHUB_TOKEN="x"\nif then\n' >"$FIX/.env.local"
chmod 600 "$FIX/.env.local"
manage validate
assert_equals "1" "$RC" "exits 1"
assert_contains ".env.local has syntax errors" "$OUT" "says why"

test_start "commands_without_a_template"
mv "$TEMPLATE" "$WORK/template"
manage template
assert_equals "1" "$RC" "template exits 1"
assert_contains "Template file not found" "$OUT" "template says why"
manage init --force
assert_equals "1" "$RC" "init exits 1"
assert_contains "Environment template not found" "$OUT" "init says why"
mv "$WORK/template" "$TEMPLATE"

test_start "check_passes_on_a_clean_tree"
manage check
assert_equals "0" "$RC" "exits 0"
assert_contains "No hardcoded secrets detected" "$OUT" "says so"

test_start "check_finds_a_hardcoded_credential"
for file in config.toml .git/ignored.toml notes.txt environment-template.env.sh; do
  printf 'token = "%s"\n' abc >"$FIX/$file"
done
manage check
assert_equals "1" "$RC" "exits non-zero"
assert_contains "Potential secret in $FIX/config.toml" "$OUT" "names the file"
assert_contains "$FIX/config.toml:1:" "$OUT" "and the line"
assert_contains "Found 1 potential hardcoded secrets" "$OUT" \
  "git's own files, other file types and the template are not scanned"

test_start "check_finds_either_quote"
printf '%s\n' "password='abc'" 'secret="abc"' >"$FIX/config.toml"
manage check
assert_contains "config.toml:1:password='abc'" "$OUT" "single quotes"
assert_contains 'config.toml:2:secret="abc"' "$OUT" "double quotes"
printf 'token = "%s"\n' abc >"$FIX/config.toml"

# The number of findings was the exit status, which has eight bits: 256 passed.
test_start "check_fails_on_256_findings"
mkdir "$FIX/many"
i=1
while [[ "$i" -lt 256 ]]; do
  printf 'token = "%s"\n' abc >"$FIX/many/$i.toml"
  i=$((i + 1))
done
manage check
rm -r "$FIX/many"
assert_contains "Found 256 potential hardcoded secrets" "$OUT" "counts them all"
assert_equals "1" "$RC" "and exits 1"

test_start "check_does_not_pass_on_part_of_the_files"
printf '#!/bin/sh\nexit 1\n' >"$WORK/bin/find"
chmod +x "$WORK/bin/find"
manage check
printf '#!/bin/sh\nexec "%s" "$@"\n' "$(type -P find)" >"$WORK/bin/find"
assert_equals "1" "$RC" "exits 1"
assert_not_contains "No hardcoded secrets detected" "$OUT" "it does not say that there are none"
assert_contains "Cannot list every file" "$OUT" "it says that it could not look"

test_start "rotate_guides"
manage rotate
assert_equals "0" "$RC" "without a service exits 0"
assert_contains "Usage: $MANAGE rotate <service>" "$OUT" "and lists the services"
services="$(sed -n 's/^  \([a-z]*\)  *- .*/\1/p' <<<"$OUT")"
assert_equals "github aws ssh" "$(paste -sd' ' - <<<"$services")" "those there is a guide for"
for service in $services; do
  manage rotate "$service"
  assert_equals "0" "$RC" "rotate $service exits 0"
done
manage rotate github
assert_contains "https://github.com/settings/tokens" "$OUT" "github"
manage rotate aws
assert_contains "aws sts get-caller-identity" "$OUT" "aws"
manage rotate ssh
assert_contains "ssh-keygen -t ed25519" "$OUT" "ssh"
manage rotate floppy
assert_equals "1" "$RC" "an unknown service exits 1"
assert_contains "Unknown service: floppy" "$OUT" "and is named"
assert_contains "Available services: github, aws, ssh" "$OUT" "with the ones there are"

test_start "clean_removes_only_the_reports"
touch "$FIX/security-report.md" "$FIX/trivy-results.sarif" "$FIX/README.md"
manage clean
assert_equals "0" "$RC" "exits 0"
assert_contains "Cleaned 2 temporary files" "$OUT" "counts them"
assert_file_not_exists "$FIX/security-report.md" "the report is gone"
assert_file_not_exists "$FIX/trivy-results.sarif" "the scan is gone"
assert_file_exists "$FIX/README.md" "other files stay"
manage clean
assert_contains "No temporary files to clean" "$OUT" "a second run has nothing to do"

print_summary

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Regression for: v0.2.548 L4 — the gitleaks config's generic stopwords
# (`test`, `example`), substring allowlist (`deadbeef`, `cafebabe`) and the
# wholesale `docs/**/*.md` exclusion suppressed real-shaped credentials.
# Runs gitleaks with the repository config against generated fixtures and
# asserts each one is reported. Our own rules are tried without gitleaks too.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

GITLEAKS_CONF="$REPO_ROOT/config/gitleaks.toml"

test_start "gitleaks_hosted_scanners_find_the_same_config"
assert_equals "config/gitleaks.toml" "$(readlink "$REPO_ROOT/.gitleaks.toml")" "at the root, where they look"

# sample RULE: a line of the kind our own rule is for.
sample() {
  case "$1" in
    aws-session-token) printf 'aws_session%s = "%s%s%s"' '_token' 'FQoGZXIvYXdz' 'EBYaDKq9w3' 'v8Zt2LrP5n' ;;
    gcp-api-key) printf 'key=%s%s' 'AI' 'zaSyB3kQ9wLz7Xv2Nc5Rt8Yp1Ud4Fg6Hj0KmQ' ;;
    azure-connection-string) printf 'DefaultEndpointsProtocol=https;AccountName=shop;%s=%s' 'AccountKey' 'q8Zt2LrP5nVx7Kd3' ;;
  esac
}
test_start "gitleaks_own_rules_match_what_they_name"
rules="$(config_query "$GITLEAKS_CONF" '[r["id"] for r in d["rules"]]')"
assert_equals "aws-session-token azure-connection-string gcp-api-key" "$(sort <<<"$rules" | xargs)" "each rule has a sample here"
for rule in $rules; do
  assert_equals "true false" "$(config_query "$GITLEAKS_CONF" \
    '" ".join(str(bool(re.search(next(r["regex"] for r in d["rules"] if r["id"] == args[0]), text))).lower() for text in args[1:])' \
    "$rule" "$(sample "$rule")" "key = value")" "$rule"
done

if ! command -v gitleaks >/dev/null 2>&1; then
  echo "SKIP: gitleaks is not installed"
  print_summary
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Assembled at runtime so this file never holds a secret-shaped literal.
stripe_test_key() { printf '%s%s' 'sk_te' 'st_51Hq8ZrKj2Lm9Np4Qr7St0Uv3Wx6Yz'; }
github_pat_with() { printf '%s%s%s' 'gh' 'p_' "$1"; }

# Scans one fixture directory with the repo config; prints the rule ids.
scan_rules() {
  local dir="$1" report="$WORK/report.json"
  (cd "$dir" && gitleaks dir --config "$GITLEAKS_CONF" --no-banner \
    --gitleaks-ignore-path "$WORK/none" -f json -r "$report" . >/dev/null 2>&1) || true
  jq -r '.[].RuleID' "$report" 2>/dev/null | sort -u | tr '\n' ' '
}

new_fixture() {
  local d="$WORK/$1"
  mkdir -p "$d/docs/guides"
  printf '%s\n' "$d"
}

echo "Testing gitleaks config detection..."

test_start "gitleaks_loads_our_rules_beside_its_own"
for rule in $rules; do
  d="$(new_fixture "$rule")"
  sample "$rule" >"$d/env.sh"
  assert_contains "$rule" "$(scan_rules "$d")" "$rule is reported"
done

test_start "gitleaks_reports_stripe_test_key"
d="$(new_fixture stripe)"
printf 'export STRIPE_SECRET_KEY="%s"\n' "$(stripe_test_key)" >"$d/env.sh"
assert_contains "stripe-access-token" "$(scan_rules "$d")" \
  "a Stripe sk_test_ key must not be hidden by a 'test' stopword"

test_start "gitleaks_reports_token_containing_deadbeef"
d="$(new_fixture deadbeef)"
printf 'GITHUB_TOKEN=%s\n' "$(github_pat_with 'aB3deadbeefXk9Lm2Np5Qr8St1Uv4Wx7Yz0Cd6')" >"$d/env.sh"
assert_contains "github-pat" "$(scan_rules "$d")" \
  "a token containing 'deadbeef' must not be allowlisted by substring"

test_start "only_the_published_charm_fingerprint_is_allowed"
d="$(new_fixture charm)"
grep -h 'CHARM_GPG_EXPECTED_FPR=' "$REPO_ROOT/CHANGELOG.md" >"$d/CHANGELOG.md"
assert_not_empty "$(cat "$d/CHANGELOG.md")" "the changelog quotes it"
assert_equals "" "$(scan_rules "$d")" "and a copy without the history passes"
printf 'sourcegraph %s%s\n' '3f9a1c7be2d84056' 'a7b1c9e3f5d20846b8ce17fa' >"$d/CHANGELOG.md"
assert_contains "sourcegraph-access-token" "$(scan_rules "$d")" "another 40 digits are still reported"

test_start "gitleaks_reports_secret_in_docs_markdown"
d="$(new_fixture docs)"
printf '# Setup\n\nGITHUB_TOKEN=%s\n' "$(github_pat_with 'Zq8Xw2Vu5Ts9Rq3Po7Nm1Lk4Jh6Gf0Ed2Cb8Ay')" >"$d/docs/guides/setup.md"
assert_contains "github-pat" "$(scan_rules "$d")" \
  "a credential in docs/**/*.md must be scanned"

test_start "gitleaks_keeps_published_ssh_fingerprint_allowlisted"
d="$(new_fixture fingerprint)"
printf 'signing key = SHA256:%s\n' 'f6FG+guRNtT3R36oQFS4oWCx1d10nm+BoaIL3Tkh1r4' >"$d/docs/VERIFY.md"
assert_equals "" "$(scan_rules "$d")" "the published SSH fingerprint stays allowlisted"

echo ""
print_summary

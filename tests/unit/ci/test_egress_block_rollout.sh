#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# The workflows whose network needs are known let their jobs reach those
# hosts and no others.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

# hardened FILE EXPRESSION: over `s`, each harden-runner step of a workflow,
# with `hosts`, the endpoints it allows.
hardened() {
  config_query "$REPO_ROOT/.github/workflows/$1" \
    "[(lambda hosts: ${2})(s['with'].get('allowed-endpoints', '').split()) for s in steps() if s.get('uses', '').startswith('step-security/harden-runner@')]"
}
# allows FILE HOST...: every such step of it allows every host.
allows() {
  local file="$1" host
  shift
  for host in "$@"; do
    assert_equals "true" "$(hardened "$file" "'$host' in hosts" | sort -u)" "$file allows $host in every job"
  done
}

BLOCKED=(dco doc-drift release-distribute-aur release-distribute-homebrew
  release-distribute-scoop reusable-security-baseline sync-versions verify-tag-signature)

test_start "egress_every_job_starts_hardened"
for name in "${BLOCKED[@]}"; do
  assert_equals "true" "$(config_query "$REPO_ROOT/.github/workflows/$name.yml" \
    'sorted({j["steps"][0].get("uses", "").startswith("step-security/harden-runner@") for j in d["jobs"].values() if "steps" in j})')" "$name"
done

test_start "egress_is_blocked_but_for_named_hosts"
for name in "${BLOCKED[@]}"; do
  assert_equals "block" "$(hardened "$name.yml" "s['with']['egress-policy']" | sort -u)" "$name blocks in every job"
  assert_equals "" "$(hardened "$name.yml" "[h for h in hosts if not re.fullmatch(r'[a-z0-9.-]*[a-z][a-z0-9.-]*:[0-9]+', h)]" | tr -d '\n')" \
    "$name names each host: no wildcard, no address range"
done

# A bump that reaches only some of them leaves two pins behind.
test_start "egress_workflows_agree_on_one_harden_runner_pin"
pins="$(for name in "${BLOCKED[@]}"; do hardened "$name.yml" "s['uses'].split('@')[1].split()[0]"; done | sort -u)"
assert_equals "$pins" "$(grep -E '^[0-9a-f]{40}$' <<<"$pins")" "a full commit"
assert_equals "1" "$(grep -c . <<<"$pins")" "and the same one"

test_start "egress_checkout_workflows_reach_github"
for name in dco doc-drift reusable-security-baseline verify-tag-signature; do
  allows "$name.yml" github.com:443 api.github.com:443 codeload.github.com:443 \
    objects.githubusercontent.com:443 release-assets.githubusercontent.com:443
done

# install-tools.sh fetches ripgrep with apt, which the runner's mirror list
# sends to security.ubuntu.com, and falls back to a pinned GitHub release,
# which redirects to release-assets. Blocking either let the install hang
# until the job timeout cancelled Verify Version Sync on #1439.
test_start "egress_install_tools_reaches_apt_and_the_release_fallback"
allows sync-versions.yml security.ubuntu.com:80 security.ubuntu.com:443 \
  objects.githubusercontent.com:443 release-assets.githubusercontent.com:443

# A check added to another's job would share its network and its verdict.
test_start "doc_drift_has_a_job_for_each_check"
assert_equals "5" "$(hardened doc-drift.yml "1" | grep -c 1)" \
  "command index, versions, man page, completions and README"

print_summary

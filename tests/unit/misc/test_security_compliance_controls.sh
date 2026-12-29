#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2015,SC2016
# Security and compliance controls, exercised rather than grepped:
#
#   * defaults/modify_dot_gitconfig is rendered by the real chezmoi and handed
#     to git, which must refuse to merge an unsigned commit and accept one
#     signed by a key in the managed allowed_signers file.
#   * defaults/dot_config/git/allowed_signers.tmpl is rendered and every
#     entry is parsed by ssh-keygen.
#   * tools/release/package-policy-bundles.sh builds a bundle in a sandbox.
#   * scripts/diagnostics/mcp-doctor.sh enforces the shipped MCP policy,
#     package lock and pins against the shipped config and tampered copies.
#
#   * the summary and scan steps of the security workflows run with stand-ins;
#     who commits, which only Actions can do, is read from the parsed steps.
#
# HOME, XDG_* and every output live in a mktemp sandbox.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

REAL_BASH="${BASH:-$(command -v bash)}"
CHEZMOI_BIN="$(command -v chezmoi 2>/dev/null || true)"
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/security-controls.XXXXXX")" && pwd)"
trap 'rm -rf "$WORK"' EXIT
SANDBOX_HOME="$WORK/home"
mkdir -p "$SANDBOX_HOME/.config/git" "$SANDBOX_HOME/.ssh" "$WORK/stubs"
LOG="$WORK/out"
ERR="$WORK/err"

update_deps_workflow="$REPO_ROOT/.github/workflows/update-deps.yml"
sync_versions_workflow="$REPO_ROOT/.github/workflows/sync-versions.yml"
homebrew_workflow="$REPO_ROOT/.github/workflows/release-distribute-homebrew.yml"
scoop_workflow="$REPO_ROOT/.github/workflows/release-distribute-scoop.yml"
security_workflow="$REPO_ROOT/.github/workflows/security-enhanced.yml"
reliability_workflow="$REPO_ROOT/.github/workflows/reliability-gate.yml"
policy_release_workflow="$REPO_ROOT/.github/workflows/policy-bundle-release.yml"
flake_lock_file="$REPO_ROOT/flake.lock"
soup_register_file="$REPO_ROOT/docs/security/SOUP_REGISTER.md"
automation_secrets_file="$REPO_ROOT/docs/security/AUTOMATION_SECRETS.md"

pass() {
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: $1"
}
fail() {
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $1"
}
refute_contains() { # <needle> <actual> <msg>
  if [[ "$2" != *"$1"* ]]; then pass "$3"; else fail "$3 (found '$1')"; fi
}

# sandboxed <cmd…> — run with only the sandbox HOME and the system PATH.
sandboxed() {
  command env -i HOME="$SANDBOX_HOME" PATH="$WORK/stubs:/usr/bin:/bin:/usr/sbin:/sbin:$(dirname "$(command -v jq)")" \
    XDG_CONFIG_HOME="$SANDBOX_HOME/.config" XDG_CACHE_HOME="$SANDBOX_HOME/.cache" \
    XDG_DATA_HOME="$SANDBOX_HOME/.local/share" XDG_STATE_HOME="$SANDBOX_HOME/.local/state" \
    GIT_CONFIG_NOSYSTEM=1 NO_COLOR=1 TERM=dumb DOTFILES_SHOW_LOGO=0 LANG=C "$@"
}

# render <template> <output> <chezmoi data JSON> — the real chezmoi renderer
# against the repository source, with every state path in the sandbox.
render() {
  printf '{"data":%s}\n' "$3" >"$WORK/chezmoi.json"
  sandboxed "$CHEZMOI_BIN" --config "$WORK/chezmoi.json" --source "$REPO_ROOT" \
    --destination "$WORK/chezmoi-dest" --cache "$WORK/chezmoi-cache" \
    --persistent-state "$WORK/chezmoi-state.boltdb" \
    execute-template <"$1" >"$2" 2>"$WORK/render.err"
}

# ===========================================================================
# Git signing policy (rendered gitconfig + allowed_signers)
# ===========================================================================
if [[ -z "$CHEZMOI_BIN" ]]; then
  echo "  - chezmoi not installed: skipping the rendered git signing checks"
else
  ssh-keygen -q -t ed25519 -N '' -C signer -f "$SANDBOX_HOME/.ssh/signing" >/dev/null
  git_data="$(printf '{"git_name":"Fixture","git_email":"fixture@example.com","git_signingkey":"%s"}' \
    "$SANDBOX_HOME/.ssh/signing")"

  test_start "git_template_renders_for_a_signing_identity"
  render "$REPO_ROOT/defaults/modify_dot_gitconfig" "$SANDBOX_HOME/.gitconfig" "$git_data"
  assert_equals "0" "$?" "modify_dot_gitconfig renders: $(cat "$WORK/render.err")"

  test_start "git_template_points_to_allowed_signers"
  assert_equals "$SANDBOX_HOME/.config/git/allowed_signers" \
    "$(sandboxed git config --global --get gpg.ssh.allowedSignersFile)" \
    "git reads the managed allowed_signers path under the home directory"
  assert_equals "ssh" "$(sandboxed git config --global --get gpg.format)" "commits are signed with SSH"

  test_start "git_template_enforces_merge_signature_verification"
  assert_equals "true" "$(sandboxed git config --global --type=bool --get merge.verifySignatures)" \
    "git reports merge.verifySignatures=true"
  repo="$WORK/repo"
  sandboxed git init -q -b main "$repo"
  sandboxed git -C "$repo" commit -q --allow-empty --no-gpg-sign -m base
  sandboxed git -C "$repo" switch -q -c unsigned
  sandboxed git -C "$repo" commit -q --allow-empty --no-gpg-sign -m "unsigned change"
  sandboxed git -C "$repo" switch -q main
  if sandboxed git -C "$repo" merge -q --ff-only unsigned >"$LOG" 2>&1; then
    fail "an unsigned commit was merged"
  else
    pass "an unsigned commit is refused"
  fi
  assert_contains "signature" "$(cat "$LOG")" "the refusal is about the missing signature"

  printf 'fixture@example.com %s\n' "$(cut -d' ' -f1,2 "$SANDBOX_HOME/.ssh/signing.pub")" \
    >"$SANDBOX_HOME/.config/git/allowed_signers"
  sandboxed git -C "$repo" switch -q -c signed
  sandboxed git -C "$repo" commit -q --allow-empty -m "signed change"
  sandboxed git -C "$repo" switch -q main
  if sandboxed git -C "$repo" merge -q --ff-only signed >"$LOG" 2>&1; then
    pass "a commit signed by a trusted signer merges"
  else
    fail "a trusted signed commit was refused: $(cat "$LOG")"
  fi
  : >"$SANDBOX_HOME/.config/git/allowed_signers"
  sandboxed git -C "$repo" switch -q -c untrusted main
  sandboxed git -C "$repo" commit -q --allow-empty -m "signed but untrusted"
  sandboxed git -C "$repo" switch -q main
  if sandboxed git -C "$repo" merge -q --ff-only untrusted >"$LOG" 2>&1; then
    fail "a commit from a signer missing from allowed_signers was merged"
  else
    pass "a signer missing from allowed_signers is refused"
  fi

  test_start "allowed_signers_file_documented"
  roster="$WORK/allowed_signers"
  render "$REPO_ROOT/defaults/dot_config/git/allowed_signers.tmpl" "$roster" '{"git_email":"fixture@example.com"}'
  assert_equals "0" "$?" "allowed_signers.tmpl renders: $(cat "$WORK/render.err")"
  assert_file_contains "$roster" "Git verifies SSH-signed commits" "the rendered roster documents what it is for"

  # parse_roster <file> — every entry is "principal keytype key"; ssh-keygen
  # must accept each key. Sets entries, bad and principals.
  parse_roster() {
    entries=0 bad=0 principals=""
    while read -r principal keytype key _; do
      [[ -z "$principal" || "$principal" == \#* ]] && continue
      entries=$((entries + 1))
      principals+="$principal $keytype"$'\n'
      printf '%s %s\n' "$keytype" "$key" >"$WORK/key.pub"
      ssh-keygen -l -f "$WORK/key.pub" >/dev/null 2>&1 || bad=$((bad + 1))
    done <"$1"
  }
  parse_roster "$roster"
  assert_equals "0" "$bad" "every roster key parses with ssh-keygen ($entries entries)"
  assert_contains "action@github.com ssh-ed25519" "$principals" "the Actions bot signer is trusted"
  assert_contains "sebastienrousseau@users.noreply.github.com ssh-ed25519" "$principals" "the maintainer signer is trusted"

  test_start "allowed_signers_adds_maintainer_keys_for_the_maintainer"
  owner_roster="$WORK/allowed_signers.owner"
  render "$REPO_ROOT/defaults/dot_config/git/allowed_signers.tmpl" "$owner_roster" \
    '{"git_email":"sebastienrousseau@users.noreply.github.com"}'
  assert_equals "0" "$?" "allowed_signers.tmpl renders for the maintainer"
  parse_roster "$owner_roster"
  assert_equals "0" "$bad" "every maintainer roster key parses with ssh-keygen ($entries entries)"
  owner_keys="$(awk '$1 == "sebastienrousseau@users.noreply.github.com"' "$owner_roster" | wc -l | tr -d ' ')"
  other_keys="$(awk '$1 == "sebastienrousseau@users.noreply.github.com"' "$roster" | wc -l | tr -d ' ')"
  if ((owner_keys > other_keys)); then
    pass "the maintainer's hardware and device keys are added only on the maintainer's machine ($other_keys -> $owner_keys)"
  else
    fail "the maintainer roster ($owner_keys) is not larger than the default ($other_keys)"
  fi
fi

# ===========================================================================
# Policy bundle release packaging
# ===========================================================================
test_start "policy_bundle_release_is_signed_and_attested"
STEP_DIR="$WORK/step"
mkdir -p "$STEP_DIR"
# source_ref STATUS HEADER: the step's verdict on a commit git reports so.
source_ref() {
  printf '#!/bin/sh\n[ "$1" = log ] && echo "%s" || echo "%s"\n' "$1" "$2" >"$WORK/stubs/git"
  chmod +x "${WORK:?}/stubs/git"
  workflow_step "$policy_release_workflow" package-policy-bundle "Verify signed source ref" PATH="$WORK/stubs:$PATH"
  rm -f "${WORK:?}/stubs/git"
}
source_ref G "tree 1"
assert_equals "0" "$RC" "a commit signed by a known signer is packaged"
source_ref E "gpgsig -----BEGIN SSH SIGNATURE-----"
assert_equals "0" "$RC" "and one whose signer the runner does not know"
source_ref N "tree 1"
assert_equals "1" "$RC" "an unsigned one is not"
assert_equals "true" "$(config_query "$policy_release_workflow" 'any(s.get("uses", "").startswith("actions/attest-build-provenance@") for s in steps("attest-policy-bundle"))')" \
  "policy release attests the bundle artifact"

test_start "policy_bundle_script_packages_a_versioned_archive"
bundle_out="$WORK/bundles"
sandboxed REPO_ROOT="$REPO_ROOT" "$REAL_BASH" "$REPO_ROOT/tools/release/package-policy-bundles.sh" \
  --output-dir "$bundle_out" --version 9.9.9 --json >"$LOG" 2>"$ERR"
assert_equals "0" "$?" "the bundle script succeeds: $(cat "$ERR")"
archive="$bundle_out/policy-bundles-9.9.9.tar.gz"
assert_file_exists "$archive" "a versioned policy-bundles archive is written"
assert_equals "$archive" "$(jq -r '.archive' "$LOG" 2>/dev/null)" "--json reports the archive"
listing="$(tar -tzf "$archive" 2>/dev/null)"
for member in dot_config/dotfiles/mcp-policy.json dot_config/dotfiles/mcp-lock.json \
  .well-known/mcp/server-card.json docs/security/MCP_POLICY.md sbom.cyclonedx.json; do
  assert_contains "policy-bundles-9.9.9/$member" "$listing" "the archive carries $member"
done
(cd "$bundle_out" && awk '{print $1}' policy-bundles-9.9.9.sha256 >"$WORK/want")
assert_equals "$(cat "$WORK/want")" "$(sandboxed "$REAL_BASH" -c 'source "$1"; _dot_sha256_file "$2"' _ \
  "$REPO_ROOT/lib/dot/verified-download.sh" "$archive")" "the .sha256 file matches the archive"

test_start "policy_bundle_script_refuses_a_missing_artifact"
fixture="$WORK/fixture-repo"
mkdir -p "$fixture/defaults/dot_config/dotfiles"
printf 'defaults\n' >"$fixture/.chezmoiroot"
printf '{"schemaVersion":"1"}\n' >"$fixture/defaults/dot_config/dotfiles/policy-bundles.json"
sandboxed REPO_ROOT="$fixture" "$REAL_BASH" "$REPO_ROOT/tools/release/package-policy-bundles.sh" \
  --output-dir "$WORK/bundles-missing" >"$LOG" 2>"$ERR"
assert_not_equals "0" "$?" "a tree without the governance artifacts is refused"
assert_contains "Missing required policy bundle artifact: dot_config/dotfiles/model-registry.json" \
  "$(cat "$ERR")" "the first missing artifact is named"
[[ -e "$WORK/bundles-missing/policy-bundles-1.tar.gz" ]] && fail "a partial archive was written" ||
  pass "no partial archive is written"

# ===========================================================================
# MCP supply chain: shipped policy, lock and pins
# ===========================================================================
MCP_CONFIG_SHIPPED="$REPO_ROOT/defaults/dot_config/claude/mcp_servers.json"
MCP_POLICY_SHIPPED="$REPO_ROOT/defaults/dot_config/dotfiles/mcp-policy.json"
mcp_doctor() { # <config> [policy]
  sandboxed MCP_CONFIG="$1" MCP_POLICY_CONFIG="${2:-$MCP_POLICY_SHIPPED}" \
    "$REAL_BASH" "$REPO_ROOT/scripts/diagnostics/mcp-doctor.sh" --strict >"$LOG" 2>&1
}

test_start "mcp_shipped_config_passes_the_strict_policy"
mcp_doctor "$MCP_CONFIG_SHIPPED"
assert_equals "0" "$?" "the shipped MCP config passes mcp-doctor --strict: $(tail -n 1 "$LOG")"
assert_contains "all active servers match approved package refs" "$(cat "$LOG")" \
  "every shipped server matches the approved package lock"
assert_contains "no unpinned npx packages found" "$(cat "$LOG")" "every shipped server uses a pinned release"

test_start "mcp_policy_requires_the_approved_package_lock"
jq '.mcpServers.memory = {"command": "npx", "args": ["-y", "@modelcontextprotocol/server-memory@2026.2.0"]}' \
  "$MCP_CONFIG_SHIPPED" >"$WORK/mcp-drifted.json"
mcp_doctor "$WORK/mcp-drifted.json"
assert_not_equals "0" "$?" "a server pinned off the lock fails --strict"
assert_contains "memory uses @modelcontextprotocol/server-memory@2026.2.0 (approved: @modelcontextprotocol/server-memory@2026.8.31)" \
  "$(cat "$LOG")" "the lock mismatch is reported against the approved ref"
jq '.profiles[.defaultProfile].requireApprovedPackageLock = false' "$MCP_POLICY_SHIPPED" >"$WORK/mcp-policy-lax.json"
mcp_doctor "$WORK/mcp-drifted.json" "$WORK/mcp-policy-lax.json"
refute_contains "(approved:" "$(cat "$LOG")" "the lock check is driven by the shipped policy's requireApprovedPackageLock"

test_start "mcp_policy_flags_unpinned_packages"
jq '.mcpServers.memory = {"command": "npx", "args": ["-y", "@modelcontextprotocol/server-memory"]}' \
  "$MCP_CONFIG_SHIPPED" >"$WORK/mcp-unpinned.json"
mcp_doctor "$WORK/mcp-unpinned.json"
assert_not_equals "0" "$?" "an unpinned server fails --strict"
assert_contains "memory uses unpinned npx package" "$(cat "$LOG")" "the unpinned server is named"

# ===========================================================================
# CI workflow controls
# ===========================================================================
# commands FILE REGEX: the command lines of its steps that match.
commands() { config_query "$1" '[l.strip() for s in steps() for l in s.get("run", "").splitlines() if re.match(r"\s*(?!#)", l) and re.search(args[0], l)]' "$2"; }

# A runner-side `git commit -S` showed as unknown_key or unverified_email,
# which the required-signatures rule refuses, here and in the Homebrew tap and
# Scoop bucket. These workflows commit through the API, which GitHub signs.
test_start "bot_commits_are_signed_by_github"
while read -r workflow script count; do
  name="${workflow##*/}"
  assert_equals "$count" "$(commands "$workflow" "^\s*bash \S*tools/ci/$script(\"|\s|\$)" | grep -c .)" "$name commits through $script"
  assert_equals "" "$(commands "$workflow" '(^|[;&|]\s*)git\s+(-\S+\s+\S+\s+)*(commit|push)\b')" "$name never commits or pushes from the runner"
  assert_equals "false" "$(config_query "$workflow" '"ACTIONS_BOT_SIGNING_KEY" in json.dumps(d)')" "$name has no signing key"
done <<EOF
$update_deps_workflow commit-via-api.sh 2
$sync_versions_workflow commit-via-api.sh 1
$homebrew_workflow bump-branch-via-api.sh 1
$scoop_workflow bump-branch-via-api.sh 1
EOF

test_start "update_deps_takes_yq_from_the_package_manager"
assert_contains " yq" "$(commands "$update_deps_workflow" 'tools/ci/install-tools\.sh')" "install-tools.sh, an apt wrapper, installs it"
assert_equals "" "$(commands "$update_deps_workflow" '(curl|wget)\s+[-h].*yq')" "nothing downloads it"

test_start "security_scans_run_on_every_event"
assert_equals "" "$(config_query "$security_workflow" '[j for j in ("dependency-scan", "infrastructure-scan") if "if" in d["jobs"][j]]')" \
  "dependencies and infrastructure, not only on a schedule"

printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"%s/docker.args"\nexit "${DOCKER_RC:-0}"\n' "$WORK" >"$WORK/stubs/docker"
chmod +x "${WORK:?}/stubs/docker"
# scan JOB STEP: run it with that docker; ARGS are the words docker got.
scan() {
  workflow_step "$security_workflow" "$1" "$2" PATH="$WORK/stubs:$PATH"
  ARGS="$(cat "$WORK/docker.args")"
}
# at_least VERSION FLOOR: a full version, and none older than the one that
# fixed the scanner's own vulnerability.
at_least() { [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$(printf '%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | head -n 1)" == "$2" ]] && echo yes; }

test_start "security_scanners_are_pinned_past_their_own_flaws"
scan dependency-scan "Scan for vulnerabilities with Grype"
assert_equals "0" "$RC" "grype runs: $OUT"
assert_equals "yes" "$(at_least "$(sed -n 's|^anchore/grype:v||p' <<<"$ARGS")" 0.104.3)" "as one version, 0.104.3 or later"
assert_equals "critical" "$(sed -n '/^--fail-on$/{n;p;}' <<<"$ARGS")" "and fails on a critical finding"
DOCKER_RC=2 scan dependency-scan "Scan for vulnerabilities with Grype"
assert_equals "2" "$RC" "which stops the job"
trivy="$(config_query "$security_workflow" 'next(s["name"] for s in steps("container-scan") if "aquasec/trivy" in s.get("run", ""))')"
scan container-scan "$trivy"
assert_equals "yes" "$(at_least "$(sed -n 's|^aquasec/trivy:||p' <<<"$ARGS")" 0.68.2)" "trivy as one version, 0.68.2 or later"

# summary FILE JOB STEP: it passes when every job it waits for did, and fails
# with any of them.
summary() {
  local need other
  local -a needs results
  read -r -a needs <<<"$(config_query "$1" '" ".join(d["jobs"][args[0]]["needs"])' "$2")"
  assert_equals "always()" "$(config_query "$1" 'd["jobs"][args[0]]["if"]' "$2")" "$3 runs whatever happened"
  for need in none "${needs[@]}"; do
    results=()
    for other in "${needs[@]}"; do
      results+=("needs.$other.result=$([[ "$other" == "$need" ]] && echo failure || echo success)")
    done
    workflow_step "$1" "$2" "$3" "${results[@]}"
    assert_equals "$([[ "$need" == none ]] && echo 0 || echo 1)" "$RC" "$3 with $need failing"
  done
}
test_start "summaries_fail_with_any_job_they_wait_for"
summary "$security_workflow" security-summary "Security summary"
summary "$reliability_workflow" reliability-summary "Reliability summary"
assert_equals "reliability-summary" "$(config_query "$reliability_workflow" 'sorted(set(d["jobs"]) - set(d["jobs"]["reliability-summary"]["needs"]))')" \
  "and the reliability one waits for all the others"

test_start "root_flake_lock_present"
assert_file_exists "$flake_lock_file" "root flake.lock exists for deterministic Nix inputs"

test_start "compliance_docs_present"
assert_file_exists "$soup_register_file" "SOUP register exists"
assert_file_exists "$automation_secrets_file" "automation secrets doc exists"

print_summary

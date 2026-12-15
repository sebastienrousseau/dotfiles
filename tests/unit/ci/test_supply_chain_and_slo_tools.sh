#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for zero-dep P1.26, P1.27, P1.45, and P1.46 CI tools.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/sc-slo-tools.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# 1. P1.26: Rust Cargo.lock supply-chain auditor
test_start "rust_supply_chain_auditor_passes_repo_and_rejects_yanked_or_git_crate"
out="$(python3 "$REPO_ROOT/tools/ci/check-rust-supply-chain.py" --root "$REPO_ROOT" 2>&1)"
assert_equals 0 $? "repo Cargo.lock passes rust-policy.toml"
assert_contains "OK" "$out" "reports OK"

cat >"$WORK/bad.Cargo.lock" <<'TOML'
[[package]]
name = "serde"
version = "1.0.229"
source = "registry+https://github.com/rust-lang/crates.io-index"
checksum = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
TOML
rc=0
err="$(python3 "$REPO_ROOT/tools/ci/check-rust-supply-chain.py" --root "$REPO_ROOT" "$WORK/bad.Cargo.lock" 2>&1)" || rc=$?
assert_equals 1 "$rc" "yanked serde@1.0.229 is rejected"
assert_contains "denied crate serde@1.0.229" "$err" "names denied crate"

# 2. P1.27: OSV lockfile scanner (offline + mock vulnerability)
test_start "osv_lockfile_scanner_parses_repo_and_flags_mock_vuln"
out="$(python3 "$REPO_ROOT/tools/ci/check-osv-lockfiles.py" --root "$REPO_ROOT" --offline 2>&1)"
assert_equals 0 $? "offline lockfile scan passes on repo"
assert_contains "offline OK" "$out" "reports parsed package count"

mkdir -p "$WORK/osvrepo"
printf 'example.com/foo v1.0.0 h1:abc=\n' >"$WORK/osvrepo/go.sum"
printf '{"results":[{"vulns":[{"id":"GO-2026-9999"}]}]}\n' >"$WORK/osv-vuln.json"
rc=0
err="$(python3 "$REPO_ROOT/tools/ci/check-osv-lockfiles.py" --root "$WORK/osvrepo" --mock-response "$WORK/osv-vuln.json" 2>&1)" || rc=$?
assert_equals 1 "$rc" "mock vulnerability fails scan"
assert_contains "GO-2026-9999" "$err" "reports vulnerability ID"

# 3. P1.46: Native zsh startup SLO bench
test_start "bench_zsh_slo_measures_and_enforces_budget"
out="$(bash "$REPO_ROOT/tools/ci/bench-zsh-slo.sh" --runs 3 --budget-ms 5000 --cmd "true" --json 2>&1)"
assert_equals 0 $? "bench-zsh-slo passes within generous budget"
assert_contains '"pass": true' "$out" "JSON output marks pass true"
rc=0
bash "$REPO_ROOT/tools/ci/bench-zsh-slo.sh" --bogus >/dev/null 2>&1 || rc=$?
assert_equals 2 "$rc" "bench-zsh-slo rejects unknown flag"

# 4. P1.45: Devcontainer boot/quick-test timer
test_start "bench_devcontainer_times_command_within_budget"
out="$(bash "$REPO_ROOT/tools/ci/bench-devcontainer.sh" --budget-sec 10 --cmd "true" 2>&1)"
assert_equals 0 $? "bench-devcontainer passes within budget"
assert_contains "elapsed=" "$out" "reports elapsed seconds"
rc=0
bash "$REPO_ROOT/tools/ci/bench-devcontainer.sh" --bogus >/dev/null 2>&1 || rc=$?
assert_equals 2 "$rc" "bench-devcontainer rejects unknown flag"
rc=0
bash "$REPO_ROOT/tools/ci/bench-devcontainer.sh" --budget-sec 1 --cmd "sleep 2" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "bench-devcontainer fails when over budget"

print_summary

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/ci/check-dependency-baseline.py (P1.26 / AGENTS.md §11).
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHECK="$REPO_ROOT/tools/ci/check-dependency-baseline.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dep-baseline.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

test_start "repo_lockfiles_pass_committed_baseline"
python3 "$CHECK" --repo "$REPO_ROOT" >/dev/null 2>&1
assert_equals 0 $? "repository lockfiles match supply-chain/dependency-baseline.tsv"

test_start "added_dependency_fails_ratchet"
REPO="$WORK/repo"
mkdir -p "$REPO/supply-chain"
git -C "$REPO" init -q
git -C "$REPO" config user.email "t@e"
git -C "$REPO" config user.name "T"
git -C "$REPO" config commit.gpgsign false
printf 'example.com/a v1.0.0 h1:abc\n' >"$REPO/go.sum"
git -C "$REPO" add go.sum
git -C "$REPO" commit -qm "seed"
python3 "$CHECK" --repo "$REPO" --write-baseline >/dev/null 2>&1
assert_equals 0 $? "writes baseline"
printf 'example.com/b v1.0.0 h1:def\n' >>"$REPO/go.sum"
err="$(python3 "$CHECK" --repo "$REPO" 2>&1)"
rc=$?
assert_equals 1 "$rc" "unrecorded extra dependency fails ratchet"
assert_contains "exceeds baseline 1" "$err" "reports exceeded baseline"

test_start "every_direct_dependency_has_a_reason"
R2="$WORK/manifests"
mkdir -p "$R2/supply-chain" "$R2/go" "$R2/rust" "$R2/node" "$R2/py"
git -C "$R2" init -q
cat >"$R2/go/go.mod" <<'EOF'
module example.com/own

go 1.26

require example.com/alone v1.0.0

require (
	example.com/direct v1.2.3
	example.com/pulled/in v1.0.0 // indirect
)
EOF
cat >"$R2/rust/Cargo.toml" <<'EOF'
[package]
name = "own"
[dependencies]
sibling = { path = ".." }
[dev-dependencies]
bench = { version = "1" }
EOF
printf '{"name": "own", "dependencies": {"@a/b": "1.0.0"}, "devDependencies": {"c": "1.0.0"}}\n' >"$R2/node/package.json"
printf '# why\ntool==1.0\nfloor>=2\n' >"$R2/py/requirements-x.in"
printf 'tool==1.0 \\\n    --hash=sha256:00\nfloor==2.1 \\\n    --hash=sha256:11\n' >"$R2/py/requirements-x.txt"
git -C "$R2" add .
python3 "$CHECK" --repo "$R2" --write-baseline >/dev/null
assert_file_contains "$R2/supply-chain/dependency-baseline.tsv" $'py/requirements-x.txt\t2' "pinned Python packages are counted too"
missing() { python3 "$CHECK" --repo "$R2" 2>&1 | sed -n 's/^dependency-baseline: \(.*\) (.*): say why.*/\1/p' | paste -sd ' ' -; }
assert_equals "@a/b bench c example.com/alone example.com/direct floor tool" "$(missing)" \
  "what each kind of manifest asks for, not what comes with it or is ours"
for package in @a/b bench c example.com/alone example.com/direct floor; do printf '%s\tbecause\n' "$package"; done >"$R2/supply-chain/dependencies.tsv"
printf 'tool\t \n' >>"$R2/supply-chain/dependencies.tsv"
assert_equals "tool" "$(missing)" "an empty reason is none"
sed -i.bak 's/^tool.*/tool\tbecause/' "$R2/supply-chain/dependencies.tsv"
assert_exit_code 0 "python3 '$CHECK' --repo '$R2'"

test_start "a_dependency_that_is_gone_leaves_the_inventory"
printf 'old\tit was needed\n' >>"$R2/supply-chain/dependencies.tsv"
out="$(python3 "$CHECK" --repo "$R2" 2>&1)"
rc=$?
assert_equals 1 "$rc" "it fails"
assert_contains "old: nothing asks for it" "$out" "and says which"

test_summary

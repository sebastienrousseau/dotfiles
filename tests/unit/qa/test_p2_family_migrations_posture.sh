#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for P2.3 (family release driver), P2.6 (numbered migrations),
# and P2.21 (signed Fleet posture report).
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/p2-wave7.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# 1. P2.3: Family release preflight driver
test_start "p2_3_family_release_preflight_validates_members_and_dirty_trees"
for m in dotfiles dot-top dotfiles.github.io; do
  mkdir -p "$WORK/fam/$m"
  git -C "$WORK/fam/$m" init -q
  git -C "$WORK/fam/$m" config user.email "test@example.invalid"
  git -C "$WORK/fam/$m" config user.name "Test"
  printf 'v\n' >"$WORK/fam/$m/README.md"
  git -C "$WORK/fam/$m" add README.md
  git -C "$WORK/fam/$m" commit -q --no-gpg-sign --no-verify -m "init"
done

out="$(bash "$REPO_ROOT/tools/release/family-release.sh" --version 0.2.571 --workspace "$WORK/fam" --dry-run 2>&1)"
assert_equals 0 $? "clean family workspace passes preflight"
assert_contains "READY for v0.2.571" "$out" "reports READY for target version"

# Dirty member fails preflight
printf 'dirty\n' >>"$WORK/fam/dot-top/README.md"
rc=0
bash "$REPO_ROOT/tools/release/family-release.sh" --version 0.2.571 --workspace "$WORK/fam" --dry-run >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "dirty member fails preflight"

# Missing member fails preflight
rc=0
bash "$REPO_ROOT/tools/release/family-release.sh" --version 0.2.571 --workspace "$WORK/fam" --members "dotfiles missing-repo" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "missing member fails preflight"

# Invalid version (including leading 'v') or unknown flag exits 2
rc=0
bash "$REPO_ROOT/tools/release/family-release.sh" --version "v0.2.571" >/dev/null 2>&1 || rc=$?
assert_equals 2 "$rc" "leading v version exits 2"
rc=0
bash "$REPO_ROOT/tools/release/family-release.sh" --bogus >/dev/null 2>&1 || rc=$?
assert_equals 2 "$rc" "unknown flag exits 2"

# 2. P2.6: Numbered run-once migrations with idempotency and rollback
test_start "p2_6_migrations_apply_idempotent_and_rollback"
export XDG_STATE_HOME="$WORK/mig-state"
source "$REPO_ROOT/lib/dot/migrations.sh"
mkdir -p "$WORK/migs"
cat >"$WORK/migs/001-init.sh" <<SH
#!/usr/bin/env bash
case "\$1" in
  up) printf 'up\n' >>"$WORK/mig.log" ;;
  down) printf 'down\n' >>"$WORK/mig.log" ;;
esac
SH
chmod +x "$WORK/migs/001-init.sh"

assert_contains "pending" "$(dot_migrate_status "$WORK/migs")" "001-init starts pending"
dot_migrate_apply "$WORK/migs"
assert_equals 0 $? "first apply succeeds"
dot_migrate_apply "$WORK/migs"
assert_equals 0 $? "second apply is a no-op"
assert_equals "1" "$(wc -l <"$WORK/mig.log" | tr -d ' ')" "migration ran exactly once"
assert_contains "applied" "$(dot_migrate_status "$WORK/migs")" "status shows applied"

dot_migrate_rollback "$WORK/migs" "001-init"
assert_equals 0 $? "rollback succeeds"
assert_contains "pending" "$(dot_migrate_status "$WORK/migs")" "status returns to pending after rollback"

rc=0
dot_migrate_rollback "$WORK/migs" "001-init" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "rolling back unapplied migration returns 1"
rc=0
dot_migrate_rollback "$WORK/no-such-dir" "001-init" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "rollback on missing dir returns 1"
rc=0
dot_migrate_apply "$WORK/no-such-dir" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "missing migrations dir returns 1"
rc=0
dot_migrate_status "$WORK/no-such-dir" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "status on missing dir returns 1"
dot_migrate_status "$WORK/migs" >/dev/null
assert_equals 0 $? "status on valid dir returns 0"

# Failing up and failing down propagate exit 1
mkdir -p "$WORK/migs-fail"
printf '#!/usr/bin/env bash\nexit 1\n' >"$WORK/migs-fail/001-bad.sh"
chmod +x "$WORK/migs-fail/001-bad.sh"
rc=0
dot_migrate_apply "$WORK/migs-fail" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "failing up migration returns 1"

printf '#!/usr/bin/env bash\n[[ "$1" == "up" ]] && exit 0 || exit 1\n' >"$WORK/migs-fail/001-bad.sh"
dot_migrate_apply "$WORK/migs-fail"
rc=0
dot_migrate_rollback "$WORK/migs-fail" "001-bad" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "failing down rollback returns 1"

# 3. P2.21: Signed Fleet posture report + tamper detection
test_start "p2_21_fleet_posture_signed_and_tamper_rejected"
printf 'super-secret-hmac-key\n' >"$WORK/hmac.key"
python3 "$REPO_ROOT/tools/ci/fleet-posture.py" generate --output "$WORK/posture.json" --hmac-key "$WORK/hmac.key" >/dev/null
assert_equals 0 $? "generates HMAC-signed posture report"

python3 "$REPO_ROOT/tools/ci/fleet-posture.py" verify "$WORK/posture.json" --hmac-key "$WORK/hmac.key" >/dev/null
assert_equals 0 $? "valid HMAC signature verifies"

# Tamper with report body -> fails closed
sed 's/"git_signing": true/"git_signing": false/' "$WORK/posture.json" >"$WORK/tampered.json"
rc=0
python3 "$REPO_ROOT/tools/ci/fleet-posture.py" verify "$WORK/tampered.json" --hmac-key "$WORK/hmac.key" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "tampered posture report is rejected"

# Wrong key -> fails closed
printf 'wrong-key\n' >"$WORK/wrong.key"
rc=0
python3 "$REPO_ROOT/tools/ci/fleet-posture.py" verify "$WORK/posture.json" --hmac-key "$WORK/wrong.key" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "wrong HMAC key is rejected"

print_summary

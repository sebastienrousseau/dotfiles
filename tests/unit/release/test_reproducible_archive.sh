#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/ci/check-reproducible-archive.py (P1.22 / WP-P5.5).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

CHECK="$REPO_ROOT/tools/ci/check-reproducible-archive.py"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

test_start "deterministic_fixture_produces_identical_archives"
mkdir -p "$WORK/repo/tools/release"
cat >"$WORK/repo/tools/release/stage-dot.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
dest="$1"
mkdir -p "$dest/bin" "$dest/share"
printf '#!/usr/bin/env bash\necho ok\n' >"$dest/bin/dot"
chmod 0755 "$dest/bin/dot"
printf 'hello deterministic world\n' >"$dest/share/readme.txt"
SH
chmod +x "$WORK/repo/tools/release/stage-dot.sh"

out="$(python3 "$CHECK" --repo "$WORK/repo" --version 1.2.3 --epoch 1700000000 2>&1)"
rc=$?
assert_equals 0 "$rc" "deterministic staging passes reproducibility check"
assert_contains "reproducible-archive: OK" "$out" "reports OK with digests"

test_start "nondeterministic_fixture_fails_with_differing_file"
mkdir -p "$WORK/bad/tools/release"
cat >"$WORK/bad/tools/release/stage-dot.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
dest="$1"
mkdir -p "$dest/bin"
printf 'pid=%s\n' "$$" >"$dest/bin/stamp.txt"
SH
chmod +x "$WORK/bad/tools/release/stage-dot.sh"

rc=0
err="$(python3 "$CHECK" --repo "$WORK/bad" --version 1.2.3 --epoch 1700000000 2>&1)" || rc=$?
assert_equals 1 "$rc" "non-deterministic staging fails with exit 1"
assert_contains "content differs: bin/stamp.txt" "$err" "names the differing file"

print_summary

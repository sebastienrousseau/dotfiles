#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Property-based tests for validators and metamorphic tests for the theme
# engine (P1.36 / WP-Q6.10). Deterministic seed, zero third-party deps.
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/prop-meta.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

test_start "property_changelog_validator_accepts_all_valid_and_rejects_all_mutants"
python3 - "$REPO_ROOT/tools/ci/check-changelog.py" "$WORK" <<'PY'
import pathlib, random, subprocess, sys

checker = sys.argv[1]
work = pathlib.Path(sys.argv[2])
rng = random.Random(20261215)
sections = ["Added", "Changed", "Deprecated", "Removed", "Fixed", "Security"]

for trial in range(20):
    n = rng.randint(1, 5)
    # By number: as text, 4.9.0 would come above 4.14.0, which is not newest first.
    numbers = sorted({(rng.randint(0,9), rng.randint(0,20), rng.randint(0,99)) for _ in range(n)}, reverse=True)
    vers = [".".join(map(str, number)) for number in numbers]
    lines = ["# Changelog", ""]
    for v in vers:
        sec = rng.choice(sections)
        lines += [f"## [{v}] - 2026-{rng.randint(1,12):02d}-{rng.randint(1,28):02d}", "", f"### {sec}", "", "- Item.", ""]
    for v in vers:
        lines.append(f"[{v}]: https://github.com/sebastienrousseau/dotfiles/releases/tag/v{v}")
    p = work / f"valid_{trial}.md"
    p.write_text("\n".join(lines) + "\n", encoding="utf-8")
    r = subprocess.run([sys.executable, checker, str(p)], capture_output=True, text=True)
    assert r.returncode == 0, f"trial {trial} failed: {r.stderr}"

    # Mutant: drop the last reference link -> must always fail
    bad = work / f"bad_{trial}.md"
    bad.write_text("\n".join(lines[:-1]) + "\n", encoding="utf-8")
    r2 = subprocess.run([sys.executable, checker, str(bad)], capture_output=True, text=True)
    assert r2.returncode != 0, f"trial {trial} mutant unexpectedly passed"
PY
assert_equals 0 $? "20 valid changelog trials pass and 20 link-drop mutants fail"

test_start "property_deb_version_validator_rejects_malformed_inputs"
mkdir -p "$WORK/deb-src"
for bad_ver in "v1.0.0" "1.0" "1.0.0;id" "1.0.0 space" "../1.0.0" "abc" "1.2.3/4"; do
  rc=0
  bash "$REPO_ROOT/pkg/deb/build-deb.sh" --source "$WORK/deb-src" --version "$bad_ver" --stage-only >/dev/null 2>&1 || rc=$?
  assert_equals 2 "$rc" "build-deb.sh rejects invalid version '$bad_ver'"
done

test_start "property_security_score_grade_is_monotone_across_0_to_100"
python3 - "$REPO_ROOT/plugins/security/libexec/security-score.sh" "$WORK" <<'PY'
import pathlib, subprocess, sys

src = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
start = src.index("grade_of()")
end = src.index("\n}\n", start) + 3
fn_file = pathlib.Path(sys.argv[2]) / "grade_of.sh"
fn_file.write_text(src[start:end], encoding="utf-8")

order = ["F", "D", "C-", "C", "C+", "B-", "B", "B+", "A-", "A", "A+"]
script = f"source '{fn_file}'\nfor s in $(seq 0 100); do grade_of \"$s\"; done\n"
out = subprocess.check_output(["bash", "-c", script], text=True).strip().splitlines()
assert len(out) == 101, len(out)
ranks = [order.index(g) for g in out]
for i in range(100):
    assert ranks[i] <= ranks[i + 1], f"non-monotone at {i}: {out[i]} -> {out[i+1]}"
expected_boundaries = {
    0: "F", 49: "F", 50: "D", 54: "D", 55: "C-", 59: "C-",
    60: "C", 64: "C", 65: "C+", 69: "C+", 70: "B-", 74: "B-",
    75: "B", 79: "B", 80: "B+", 84: "B+", 85: "A-", 89: "A-",
    90: "A", 94: "A", 95: "A+", 100: "A+",
}
for score, grade in expected_boundaries.items():
    assert out[score] == grade, f"score {score}: expected {grade}, got {out[score]}"
PY
assert_equals 0 $? "security-score grade_of is strictly non-decreasing on 0..100"

test_start "metamorphic_theme_dms_idempotency_and_dark_light_symmetry"
_sed_i() { sed -i.bak "$@" && rm -f "${!#}.bak"; }
source "$REPO_ROOT/plugins/theme/libexec/sync/dms.sh"

WP="$WORK/wp"
mkdir -p "$WP"
: >"$WP/Maui-0.png"
: >"$WP/Maui-1.png"
SESS="$WORK/session.json"
printf '{"weatherLocation":"Paris","isLightMode":false}\n' >"$SESS"

_dms_sync_session "maui-dark" "$SESS" "$WP"
snap1="$(cat "$SESS")"
_dms_sync_session "maui-dark" "$SESS" "$WP"
snap2="$(cat "$SESS")"
assert_equals "$snap1" "$snap2" "f(f(x)) == f(x): _dms_sync_session is idempotent"

printf '{"weatherLocation":"Paris","isLightMode":true}\n' >"$SESS"
_dms_sync_session "maui-light" "$SESS" "$WP"
light_json="$(cat "$SESS")"

printf '{"weatherLocation":"Paris","isLightMode":false}\n' >"$SESS"
_dms_sync_session "maui-dark" "$SESS" "$WP"
dark_again="$(cat "$SESS")"
assert_equals "$snap1" "$dark_again" "dark -> light -> dark round-trip restores exact dark session JSON"

python3 - "$snap1" "$light_json" <<'PY'
import json, sys
d_dark = json.loads(sys.argv[1])
d_light = json.loads(sys.argv[2])
assert d_dark["wallpaperPathLight"] == d_light["wallpaperPathLight"]
assert d_dark["wallpaperPathDark"] == d_light["wallpaperPathDark"]
assert d_dark["wallpaperPath"] == d_dark["wallpaperPathDark"]
assert d_light["wallpaperPath"] == d_light["wallpaperPathLight"]
assert d_dark["wallpaperPath"] != d_light["wallpaperPath"]
assert d_dark["themeModeAutoEnabled"] is True and d_light["themeModeAutoEnabled"] is True
PY
assert_equals 0 $? "dark/light symmetry preserves frames and swaps active wallpaperPath"

print_summary

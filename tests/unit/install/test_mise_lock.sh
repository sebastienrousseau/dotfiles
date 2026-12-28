#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

config="$REPO_ROOT/mise.toml"
lock="$REPO_ROOT/mise.lock"
global_config="$REPO_ROOT/defaults/dot_config/mise/conf.d/00-dotfiles.toml"

test_start "mise_lock_exists"
assert_file_exists "$lock" "cross-platform mise lockfile exists"

test_start "mise_lock_enabled"
assert_equals "true" "$(config_query "$config" 'd["settings"]["lockfile"]')" "mise consumes the committed lockfile"

test_start "mise_project_config_has_no_mutable_versions"
assert_equals "" "$(config_query "$config" '[t for t, v in d["tools"].items() if not re.match(r"\d", str(v["version"] if isinstance(v, dict) else v))]')" \
  "each tool names a version, not latest, nightly or lts"

# The release-age gate: a floating version resolves to a release at least
# seven days old, and nothing installs behind a shim call. A tool the gate
# cannot guard (an npm, pipx, go or github package, whose registry is the
# only check between publisher and shell) or a trust tool is pinned exactly,
# and first-party tools opt out per tool. mise reads the file itself.
REAL_MISE="$(command -v mise || true)"
mise_get() {
  env -i HOME="$sandbox" PATH="$(dirname "$REAL_MISE"):/usr/bin:/bin" \
    MISE_DATA_DIR="$sandbox/d" MISE_CACHE_DIR="$sandbox/c" MISE_STATE_DIR="$sandbox/s" \
    MISE_CONFIG_DIR="$sandbox/cfg" MISE_OFFLINE=1 \
    mise config get -f "$global_config" "$1" 2>/dev/null
}
if [[ -n "$REAL_MISE" ]]; then
  sandbox="$(mktemp -d)"
  test_start "mise_global_config_gates_floating_releases_for_seven_days"
  assert_equals "7d|false" "$(mise_get settings.minimum_release_age)|$(mise_get settings.auto_install)" \
    "floating versions wait seven days; missing tools install only on request" || true
  test_start "mise_global_config_exempts_first_party_tools_from_the_gate"
  assert_equals "0s" "$(mise_get 'tools."github:sebastienrousseau/corralctl".minimum_release_age')" \
    "a first-party release is seen at once" || true
  rm -rf "$sandbox"
else
  echo "  - skipped: mise not installed"
fi

test_start "mise_global_config_pins_ungated_and_trust_tools_exactly"
floating="$(
  python3 - "$global_config" <<'PY'
import re, sys, tomllib
tools = tomllib.load(open(sys.argv[1], "rb"))["tools"]
must_pin = re.compile(r"^(npm|pipx|go|github|cargo):|^(aqua:FiloSottile/age|minisign|uv)$")
for name, spec in tools.items():
    version = spec.get("version") if isinstance(spec, dict) else spec
    if must_pin.search(name) and not re.fullmatch(r"\d+(\.\d+)+", str(version)):
        print(name, version)
PY
)"
assert_equals "" "$floating" "npm/pipx/go/github packages and age, minisign, uv name an exact version" || true

# [env] values are exported to every process mise launches, so a gh token
# must never be resolved there. [settings] is read by mise alone.
test_start "mise_global_config_does_not_materialize_gh_token"
assert_equals "" "$(config_query "$global_config" '[k for k, v in d["env"].items() if "gh auth token" in str(v) or re.search("TOKEN", k)]')" \
  "no variable of [env] holds one"

test_start "mise_global_config_authenticates_mise_in_process"
assert_equals "gh auth token" "$(config_query "$global_config" 'd["settings"]["github"]["credential_command"]')" "it asks gh itself"

# Neither config may give mise a rust: mise's rust exports RUSTUP_TOOLCHAIN,
# which outranks every project's rust-toolchain.toml, and a toolchain pinned
# this way breaks rustc in the whole tree when its install is damaged
# ("missing manifest in toolchain"). rustup and each project's pin decide.
# mise itself reads each file, in a sandbox with no other config.
REAL_MISE="$(command -v mise || true)"
if [[ -n "$REAL_MISE" ]]; then
  sandbox="$(mktemp -d)"
  for cfg in "$config" "$global_config"; do
    test_start "mise_config_leaves_rust_to_rustup_$(basename "$cfg" .toml)"
    got="$(env -i HOME="$sandbox" PATH="$(dirname "$REAL_MISE"):/usr/bin:/bin" \
      MISE_DATA_DIR="$sandbox/d" MISE_CACHE_DIR="$sandbox/c" MISE_STATE_DIR="$sandbox/s" \
      MISE_CONFIG_DIR="$sandbox/cfg" MISE_OFFLINE=1 \
      mise config get -f "$cfg" tools.rust 2>/dev/null)" && rc=0 || rc=$?
    assert_equals "1:" "$rc:$got" "$(basename "$cfg") declares no rust for mise" || true
  done
  rm -rf "$sandbox"
else
  echo "  - skipped: mise not installed"
fi

test_start "mise_lock_covers_every_tool_of_the_config"
assert_equals "" "$(python3 - "$config" "$lock" <<'PY'
import sys, tomllib
config, lock = (tomllib.load(open(f, "rb"))["tools"] for f in sys.argv[1:])
print("\n".join(sorted(set(config) - set(lock))))
PY
)" "each has its versions locked"

# What a machine or a runner downloads through mise, for each system we have.
test_start "mise_lock_has_a_sha256_for_each_system"
assert_equals "" "$(config_query "$lock" '[t + " " + p for t, builds in d["tools"].items() for b in builds for p in args if not re.fullmatch("sha256:[0-9a-f]{64}", b.get("platforms." + p, {}).get("checksum", ""))]' \
  linux-arm64 linux-x64 macos-arm64 macos-x64 windows-x64)" "of every tool"

print_summary

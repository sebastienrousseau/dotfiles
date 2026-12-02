#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# test-kind: structural
# euxis's release archive carries only the binary; at run time it reads
# ~/.euxis/data, and without it every `euxis check` stops at "Invalid
# Manifest". defaults/.chezmoiexternal.toml.tmpl fetches data/ from the
# source archive of the tag mise pins in conf.d/00-dotfiles.toml. The two
# must name the same version, and the external must not be `exact`: euxis
# writes its own state under data/runtime, which an exact external deletes.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/euxis-external.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "  chezmoi unavailable: skipped"
  echo "RESULTS:0:0:0"
  exit 0
fi
printf '[data]\n' >"$WORK/chezmoi.toml"

CONF="$REPO_ROOT/defaults/dot_config/mise/conf.d/00-dotfiles.toml"
pinned="$(
  python3 - "$CONF" <<'PY'
import sys, tomllib
tools = tomllib.load(open(sys.argv[1], "rb"))["tools"]
spec = tools.get("github:sebastienrousseau/euxis", {})
print(spec.get("version", "") if isinstance(spec, dict) else spec)
PY
)"
rendered="$(chezmoi --source "$REPO_ROOT/defaults" --config "$WORK/chezmoi.toml" \
  --destination "$WORK/home" execute-template \
  <"$REPO_ROOT/defaults/.chezmoiexternal.toml.tmpl" 2>"$WORK/render.err")"

test_start "euxis_binary_is_pinned_exactly"
assert_true '[[ "$pinned" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]' "conf.d pins euxis to an exact version (got '$pinned')"

test_start "euxis_data_comes_from_the_pinned_tag"
assert_contains \
  "url = \"https://github.com/sebastienrousseau/euxis/archive/refs/tags/v$pinned.tar.gz\"" \
  "$rendered" "the external fetches the tag mise installs"
assert_contains '[".euxis/data"]' "$rendered" "into euxis's default home"

test_start "euxis_data_extracts_only_data"
assert_contains 'stripComponents = 2' "$rendered" "<repo>-<ver>/data/ maps onto ~/.euxis/data"
assert_contains 'include = ["*/data", "*/data/**"]' "$rendered" "and nothing outside data/"

test_start "euxis_runtime_state_survives_apply"
assert_false 'grep -Eq "^[[:space:]]*exact[[:space:]]*=[[:space:]]*true" <<<"$rendered"' \
  "the external is not exact, so data/runtime is kept"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

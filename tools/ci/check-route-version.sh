#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# check-route-version.sh <route> <version> <command...>
#
# One leg of install-routes.yml (WP-B3.6): run the command an install route
# installed and fail unless the first X.Y.Z it prints is <version>, the
# release being tested.
# =============================================================================

set -euo pipefail

route="${1:-}"
want="${2:-}"
if [[ -z "$route" || ! "$want" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || $# -lt 3 ]]; then
  echo "usage: check-route-version.sh <route> <X.Y.Z> <command...>" >&2
  exit 2
fi
shift 2

if ! out="$("$@" 2>&1)"; then
  echo "::error::$route: '$*' failed: $out"
  exit 1
fi
got="$(printf '%s\n' "$out" | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)" || got=""
if [[ "$got" != "$want" ]]; then
  echo "::error::$route: installed version is ${got:-none}, want $want"
  exit 1
fi
echo "$route: $want"

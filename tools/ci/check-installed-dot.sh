#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# check-installed-dot.sh <route> <X.Y.Z> <path of the installed dot> [no-chezmoi]
#
# Use a freshly installed dot in a new home. Fails unless it reports the
# version, `dot doctor --json` prints JSON and finds this dot on PATH, and
# doctor faults nothing but what `dot apply` would write; with `no-chezmoi`,
# also not that chezmoi is missing, for systems that do not package it.
# Needs jq.
# =============================================================================
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ $# -lt 3 || ! -x "$3" || "${4:-no-chezmoi}" != no-chezmoi ]]; then
  echo "usage: check-installed-dot.sh <route> <X.Y.Z> <path of dot> [no-chezmoi]" >&2
  exit 2
fi
route="$1" version="$2" installed="$3"
excused='chezmoi state|.zshrc|fish_plugins'
[[ $# -lt 4 ]] || excused="$excused|chezmoi"

fail() {
  echo "check-installed-dot: $route: $*" >&2
  exit 1
}

home="$(mktemp -d)"
trap 'rm -rf "${home:?}"' EXIT
export HOME="$home" DOTFILES_NONINTERACTIVE=1 NO_COLOR=1
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME ZDOTDIR
cd "$HOME"

bash "$here/check-route-version.sh" "$route" "$version" "$installed" --version
# It exits 1 here: a new home has no dotfiles.
report="$("$installed" doctor --json </dev/null)" || true
jq -e .results >/dev/null 2>&1 <<<"$report" || fail "dot doctor --json is not its report: $report"
# -ef: with /usr/sbin merged into /usr/bin, Fedora finds it by the other name.
found="$(jq -r '.results[] | select(.check == "dot PATH" and .status == "pass") | .message' <<<"$report")"
[[ "$found" -ef "$installed" ]] || fail "dot doctor finds another dot: ${found:-none}"
faults="$(jq -r --arg ok "$excused" \
  '.results[] | select(.status == "fail" and (.check | IN($ok | split("|")[]) | not)) | "\(.check): \(.message)"' <<<"$report")"
[[ -z "$faults" ]] || fail "dot doctor faults the installed dot: $faults"
echo "check-installed-dot: $route: OK"

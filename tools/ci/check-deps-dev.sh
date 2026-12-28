#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# check-deps-dev.sh — Validate direct dependencies against the deps.dev
# Insights API. Catches supply-chain risk a Grype-only scan misses:
# stale-but-CVE-free packages, unattested artifacts, and packages with
# advisories that haven't yet been mapped to a CVE.
#
# Scans:
#   * `package.json` — direct `dependencies` + `devDependencies` (npm).
#   * `pyproject.toml` — direct `[project.dependencies]` (Python).
#   * `.github/workflows/*.yml` — `uses:` action references. deps.dev has no
#     GitHub Actions ecosystem as of 2026-12, so each is counted as not
#     covered; dependency-review.yml screens actions on a pull request.
#
# Skips ecosystems with no matching manifest. A dependency that deps.dev does
# not know, or one with no version to ask for, is not an error: it is counted
# and listed as not covered. An advisory whose severity cannot be told counts
# as a finding.
#
# Exit codes:
#   0  no advisories found (or all under threshold).
#   1  one or more direct deps have advisories at or above the threshold.
#   2  prerequisites missing (jq / curl / python3).
#   3  the scan is not complete: a manifest could not be read, or deps.dev
#      did not answer. Says nothing about the dependencies it could not ask for.
#
# Closes part of #877.
# =============================================================================

set -uo pipefail

REPO_ROOT="${REPO_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
THRESHOLD="${DEPS_DEV_SEVERITY_THRESHOLD:-HIGH}" # LOW | MEDIUM | HIGH | CRITICAL
DEPS_DEV_BASE="${DEPS_DEV_BASE:-https://api.deps.dev/v3}"
EXCEPTIONS_FILE="$REPO_ROOT/docs/security/DEPS_DEV_EXCEPTIONS.md"
SARIF_OUT="${DEPS_DEV_SARIF_OUT:-}"

_require_tools() {
  local cmd
  for cmd in jq curl python3; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      echo "::error::check-deps-dev: $cmd not available; nothing was scanned." >&2
      exit 2
    fi
  done
}
_require_tools

WORK="$(mktemp -d "${TMPDIR:-/tmp}/deps-dev.XXXXXX")" || exit 3
trap 'rm -rf "$WORK"' EXIT

# -----------------------------------------------------------------------------
# Helpers
# -----------------------------------------------------------------------------

# severity_rank — map severity names to integers, to compare with THRESHOLD.
# UNKNOWN ranks above them all: what cannot be judged is a finding.
severity_rank() {
  case "${1:-}" in
    UNKNOWN) echo 5 ;;
    CRITICAL) echo 4 ;;
    HIGH) echo 3 ;;
    MEDIUM | MODERATE) echo 2 ;;
    LOW) echo 1 ;;
    *) echo 0 ;;
  esac
}

THRESHOLD_RANK=$(severity_rank "$THRESHOLD")

# is_excepted — check if a (system, name) pair has an active exception
# entry in DEPS_DEV_EXCEPTIONS.md. Exceptions look like:
#   `npm:lodash` (expires 2026-12-31): <reason>
is_excepted() {
  local system="$1" name="$2"
  [[ -f "$EXCEPTIONS_FILE" ]] || return 1
  grep -Eq "^\s*\`${system}:${name}\`" "$EXCEPTIONS_FILE"
}

url_encode() {
  python3 -c 'import urllib.parse, sys; print(urllib.parse.quote(sys.argv[1], safe=""))' "$1"
}

# api_get PATH — GET a deps.dev resource into $WORK/body. Status 0: a JSON
# answer; 1: deps.dev does not know it (404); 2: no usable answer.
api_get() {
  local status
  status="$(curl -sSL --retry 2 --max-time 15 -o "$WORK/body" -w '%{http_code}' "$DEPS_DEV_BASE/$1")" || return 2
  [[ "$status" != 404 ]] || return 1
  [[ "$status" == 200 ]] && jq -e 'type == "object"' "$WORK/body" >/dev/null 2>&1 || return 2
}

# advisory_severity ID — print the severity of an advisory, from its CVSS v3
# score with the ratings of that standard. UNKNOWN when there is no score
# (deps.dev leaves it out, or gives 0, when only CVSS v4 or none was set).
advisory_severity() {
  local rc=0
  api_get "advisories/$(url_encode "$1")" || rc=$?
  case "$rc" in
    0) jq -r '(.cvss3Score // 0) | if type != "number" or . <= 0 then "UNKNOWN"
         elif . >= 9 then "CRITICAL" elif . >= 7 then "HIGH" elif . >= 4 then "MEDIUM" else "LOW" end' "$WORK/body" ;;
    1) echo UNKNOWN ;;
    *) return 1 ;;
  esac
}

# -----------------------------------------------------------------------------
# Manifest readers
# -----------------------------------------------------------------------------

# Each reader prints one "system|name|version" line per direct dep.

read_npm() {
  local pkg="$REPO_ROOT/package.json"
  [[ -f "$pkg" ]] || return 0
  jq -r '
    [.dependencies // {}, .devDependencies // {}]
    | add // {}
    | to_entries[]
    | "NPM|\(.key)|\(.value | sub("^[~^>=<]+"; ""))"
  ' "$pkg"
}

read_pypi() {
  local pyproj="$REPO_ROOT/pyproject.toml"
  [[ -f "$pyproj" ]] || return 0
  python3 - "$pyproj" <<'PY'
import sys
try:
    import tomllib
except ImportError:
    try:
        import tomli as tomllib  # type: ignore
    except ImportError:
        sys.exit("check-deps-dev: this python3 reads no TOML (needs 3.11, or tomli)")
data = tomllib.load(open(sys.argv[1], "rb"))
deps = data.get("project", {}).get("dependencies", [])
for spec in deps:
    # spec is like "requests>=2.28.0"; pull name + version.
    name = spec.split("[")[0].split(">")[0].split("<")[0].split("=")[0].strip()
    version = ""
    for op in (">=", "<=", "==", ">", "<"):
        if op in spec:
            version = spec.split(op, 1)[1].strip().split(",")[0]
            break
    print(f"PYPI|{name}|{version}")
PY
}

read_actions() {
  local f
  for f in "$REPO_ROOT"/.github/workflows/*.yml; do
    [[ -f "$f" ]] || continue
    # Match `uses: owner/repo@<40-hex-sha> # vX.Y.Z`
    grep -Eo 'uses:[[:space:]]+[a-zA-Z0-9._-]+/[a-zA-Z0-9._/-]+@[a-f0-9]{40}[[:space:]]*#[[:space:]]*v[0-9.]+' "$f" |
      sed -E 's/uses:[[:space:]]+([^@]+)@[a-f0-9]{40}[[:space:]]+#[[:space:]]+v([0-9.]+).*/GITHUB_ACTIONS|\1|\2/' ||
      true
  done | sort -u
}

# -----------------------------------------------------------------------------
# Main scan
# -----------------------------------------------------------------------------

findings=()
uncovered=()
unanswered=()
total_scanned=0
covered=0

# judge_advisory DEP ID — record the advisory when it reaches the threshold.
judge_advisory() {
  local sev
  sev="$(advisory_severity "$2")" || {
    unanswered+=("$1 :: $2")
    return 0
  }
  (($(severity_rank "$sev") >= THRESHOLD_RANK)) || return 0
  findings+=("$1 :: $2 ($sev)")
  echo "::warning::deps.dev advisory $sev: $1 → $2" >&2
}

scan_one() {
  local system="$1" name="$2" version="$3" dep="$1:$2@${3:-?}" rc=0 ids adv
  total_scanned=$((total_scanned + 1))
  if is_excepted "$system" "$name"; then
    echo "  - skip $dep (excepted)" >&2
    return 0
  fi
  if [[ -n "$version" ]]; then
    api_get "systems/$system/packages/$(url_encode "$name")/versions/$(url_encode "$version")" || rc=$?
  else
    rc=1 # no version to ask for
  fi
  case "$rc" in
    0)
      covered=$((covered + 1))
      ids="$(jq -r '.advisoryKeys[]?.id // empty' "$WORK/body")"
      for adv in $ids; do judge_advisory "$dep" "$adv"; done
      ;;
    1) uncovered+=("$dep") ;;
    *) unanswered+=("$dep") ;;
  esac
}

echo "Scanning manifests under $REPO_ROOT ..." >&2

for reader in read_npm read_pypi read_actions; do
  "$reader" >"$WORK/deps" || unanswered+=("${reader#read_}: its manifest could not be read")
  while IFS='|' read -r system name version <&3; do
    [[ -z "$name" ]] || scan_one "$system" "$name" "$version"
  done 3<"$WORK/deps"
done

# list_deps PREFIX HEADING DEP... — a line for each DEP under a heading.
list_deps() {
  printf '%s%s\n' "$1" "$2" >&2
  shift 2
  printf '  %s\n' "$@" >&2
}

# Optional SARIF for Code Scanning. Not from an incomplete scan: a report
# without an advisory closes its alert.
if [[ -n "$SARIF_OUT" && "${#unanswered[@]}" -eq 0 ]]; then
  python3 - "$SARIF_OUT" "${findings[@]+"${findings[@]}"}" <<'PY'
import json, sys
out = sys.argv[1]
findings = sys.argv[2:]
runs = [{
    "tool": {"driver": {
        "name": "check-deps-dev",
        "version": "1.0.0",
        "informationUri": "https://deps.dev",
    }},
    "results": [
        {
            "ruleId": "deps-dev-advisory",
            "level": "error",
            "message": {"text": f},
        }
        for f in findings
    ],
}]
with open(out, "w") as fp:
    json.dump({"version": "2.1.0", "$schema": "https://json.schemastore.org/sarif-2.1.0.json", "runs": runs}, fp)
print(f"SARIF written: {out}")
PY
fi

# verdict — print the counts and exit with the status described at the top.
verdict() {
  echo "Scanned $total_scanned direct dependencies: $covered checked with deps.dev, ${#uncovered[@]} not covered by it." >&2
  [[ "${#uncovered[@]}" -eq 0 ]] || list_deps "" "Not covered (deps.dev does not know them):" "${uncovered[@]}"
  [[ "${#unanswered[@]}" -eq 0 ]] ||
    list_deps "::error::" "the scan is not complete; no usable answer for:" "${unanswered[@]}"
  if [[ "${#findings[@]}" -gt 0 ]]; then
    list_deps "::error::" "${#findings[@]} advisories at or above ${THRESHOLD}:" "${findings[@]}"
    echo "Document exceptions at docs/security/DEPS_DEV_EXCEPTIONS.md with expiry dates." >&2
    exit 1
  fi
  [[ "${#unanswered[@]}" -eq 0 ]] || exit 3
  if ((covered == 0)); then
    echo "deps.dev validation: nothing was checked." >&2
  else
    echo "deps.dev validation: clean." >&2
  fi
}
verdict

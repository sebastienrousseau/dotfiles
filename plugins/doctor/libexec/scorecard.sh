#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Dotfiles Scorecard
# Usage: dot doctor score show [--json|-j]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"
# shellcheck source=../../../lib/dot/log.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/log.sh"
# shellcheck source=../../../lib/dot/source-tree.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/source-tree.sh"
export DOT_COMMAND="scorecard"

ui_init

# needs_python3: python3 reads the documents.
needs_python3() {
  command -v python3 >/dev/null 2>&1 || {
    ui_err "python3" "required for scorecard"
    exit 1
  }
}
needs_python3

JSON_OUTPUT=false
case "${1:-}" in --json | -j) JSON_OUTPUT=true ;; esac

extract_json() {
  # strip any leading noise before the JSON payload
  awk 'BEGIN{p=0} /^[[:space:]]*[{]/{p=1} p{print}'
}

# collect_json <script> — the script's --json document. A probe's exit code
# reports its verdict (health.sh exits 1 when a check fails), not whether the
# JSON is usable, so it is ignored here; an empty document is caught below.
collect_json() {
  env -u SHELLOPTS bash "$SCRIPT_DIR/$1" --json 2>/dev/null | extract_json || true
}

# security_json: the same of the security part, which may be installed elsewhere.
security_json() {
  dot_ask security score show --json 2>/dev/null </dev/null | extract_json || true
}

# fields <health> <security> <perf>: the seven values the card shows, on one
# line; 0 for one that is absent. One python3 for all of them.
fields() {
  python3 -c 'import json, sys
health, security, perf = map(json.loads, sys.argv[1:])
print(*(d.get(k, 0) for d, k in ((health, "score"), (health, "warnings"), (health, "failures"),
    (security, "score"), (perf, "score"), (perf, "mean_ms"), (perf, "target_ms"))))' "$@"
}

# verdict <label> <bad> <message>: an ok row, or the warning when BAD is 1.
verdict() {
  if [[ "$2" == 1 ]]; then ui_warn "$1" "$3"; else ui_ok "$1" "100/100"; fi
}

# health_verdict: failures are a failed result row (stdout, ui_fail).
health_verdict() {
  if [[ "$health_failures" -gt 0 ]]; then
    ui_fail "Health" "Failures detected (run 'dot doctor fix')"
  elif [[ "$health_warnings" -gt 0 ]]; then
    ui_warn "Health" "Warnings detected (run 'dot doctor fix')"
  else
    ui_ok "Health" "All checks passing"
  fi
}

print_json() {
  cat <<JSON
{
  "health": {"score": $health_score, "warnings": $health_warnings, "failures": $health_failures},
  "security": {"score": $security_score},
  "performance": {"score": $perf_score, "mean_ms": $perf_mean, "target_ms": $perf_target},
  "drift": {"count": $drift_count$([[ -z "$drift_error" ]] || printf ', "error": %s' "$(json_string "$drift_error")")}
}
JSON
}

print_report() {
  ui_dot_banner "Diagnostics"
  ui_header "Dotfiles Scorecard"

  ui_section "Scores"
  ui_kv "Health" "${health_score}/100"
  ui_kv "Security" "${security_score}/100"
  ui_kv "Performance" "${perf_score}/100 (avg ${perf_mean}ms, target ${perf_target}ms)"
  if [[ -n "$drift_error" ]]; then ui_kv "Drift" "unknown"; else ui_kv "Drift" "${drift_count} file(s)"; fi

  verdict "Security" "$security_low" "Run 'dot security score show' to reach 100/100"
  verdict "Performance" "$perf_low" "Tune startup to reach 100/100"
  health_verdict
  drift_verdict

  ui_section "Tips"
  ui_info "Fix" "dot doctor fix"
  ui_info "Profile" "dot doctor perf show --profile"
  ui_info "Security" "dot security score show"
  ui_info "Drift" "dot doctor drift show"
}

# count_drift: sets drift_count to the files chezmoi would change; 0 without
# chezmoi, and null, with why in drift_error, when chezmoi cannot tell.
count_drift() {
  local changed errors
  drift_count=0 drift_error=""
  command -v chezmoi >/dev/null 2>&1 && ! dot_home_without_source || return 0
  errors="$(mktemp)"
  # --exclude=always: always-run scripts are pending by design, not drift.
  if changed="$(chezmoi status --exclude=always 2>"$errors")"; then
    drift_count="$(grep -c . <<<"$changed" || true)"
  else
    drift_count=null
    drift_error="$(grep -m 1 . "$errors" || echo "chezmoi status failed")"
  fi
  rm -f "${errors:?}"
}

# json_string <text>: <text> as a JSON string.
json_string() { python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$1"; }

drift_verdict() {
  [[ -n "$drift_error" ]] || return 0
  ui_warn "Drift" "chezmoi could not compare your files: $drift_error. Run 'dot doctor drift show' for the whole message"
}

record_scores() {
  dot_log info "scorecard_complete" "health=$health_score" "security=$security_score" "perf=$perf_score"
  dot_metric "scorecard_health" "$health_score" "percent"
  dot_metric "scorecard_security" "$security_score" "percent"
  dot_metric "scorecard_perf" "$perf_score" "percent"
}

# collect_both: health_json and security_json, gathered at the same time.
collect_both() {
  work="$(mktemp -d "${TMPDIR:-/tmp}/dot-scorecard.XXXXXX")"
  trap 'rm -rf "${work:?}"' EXIT
  collect_json health.sh >"$work/health" &
  security_json >"$work/security" &
  wait
  health_json=$(cat "$work/health")
  security_json=$(cat "$work/security")
}
collect_both
# Alone: it times the shells, and company would slow them.
perf_json=$(collect_json perf.sh)

if [[ -z "$health_json" || -z "$security_json" || -z "$perf_json" ]]; then
  ui_err "scorecard" "failed to collect JSON metrics"
  exit 1
fi

values="$(fields "$health_json" "$security_json" "$perf_json")"
read -r health_score health_warnings health_failures security_score perf_score perf_mean perf_target <<<"$values"
security_low=$((security_score < 100 ? 1 : 0))
perf_low=$((perf_score < 100 ? 1 : 0))

count_drift
record_scores

if $JSON_OUTPUT; then
  print_json
  exit 0
fi

print_report
# Not perfect on security or performance: exit 1.
exit "$((security_low | perf_low))"

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2030,SC2031,SC2034,SC2154,SC2317,SC2329
# proofs/Dotfiles/Posture.lean says when a control passes and which report of
# another machine is believed, and Export.lean what the manifest of the tools
# holds. Here `dot fleet posture` and `dot tool export` do, with the programs
# they ask replaced by ones that answer what the row says.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-posture.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_STATE_HOME="$WORK/state" XDG_CACHE_HOME="$WORK/cache" NO_COLOR=1 DOTFILES_SHOW_LOGO=0
mkdir -p "$HOME"
if ! command -v jq >/dev/null 2>&1; then
  test_skip "jq is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi
# Its functions, without the lines that run them.
mkdir -p "$WORK/tree/plugins/fleet/libexec" "$WORK/tree/bin"
ln -s "$REPO_ROOT/lib" "$WORK/tree/lib"
sed '/^has_command jq/,$d' "$REPO_ROOT/plugins/fleet/libexec/posture.sh" >"$WORK/tree/plugins/fleet/libexec/posture.sh"
source "$WORK/tree/plugins/fleet/libexec/posture.sh"
source "$REPO_ROOT/plugins/tool/libexec/env-emit.sh"
set +e

# What `dot` answers the posture's questions.
cat >"$WORK/dot" <<'EOF'
case "$1 $2" in
  "doctor --json") [[ "$DOCTOR" == - ]] || printf '{"passed":%d,"warnings":0,"failures":%d,"results":[]}' $DOCTOR ;;
  "ai inventory") printf '{"drift":[],"agents":[{"name":"claude","version":"1","pin":null,"hooks":"wired"}],"policy":{"sha256":%s}}' "$([[ "$FILE" == yes ]] && echo '"a"' || echo null)" ;;
  "ai policy") [[ "$VALID" == yes ]] ;;
  *) echo '{}' ;;
esac
EOF
POSTURE_DOT="$WORK/dot"
export DOCTOR FILE VALID DOT_POLICY_BIN GIT_CONFIG_GLOBAL=/dev/null
controls_row() {
  DOCTOR="$1" FILE="$2" VALID="$3" DOT_POLICY_BIN="$WORK/none"
  [[ "$3" == - ]] || DOT_POLICY_BIN="$BASH"
  posture_report >"$WORK/report"
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" \
    "$(jq -r '[.controls[] | select(.name == "doctor" or .name == "ai_policy").status] | join("\t")' "$WORK/report")"
}
test_start "a_control_passes_when_the_model_says"
proof_replay posture-controls controls_row

read_row() {
  local control rows="" read
  for control in $1; do rows+="${rows:+,}{\"name\":\"${control%%=*}\",\"status\":\"${control#*=}\",\"detail\":\"\"}"; done
  read="$(jq -c "$POSTURE_CHECKED" <<<"{\"controls\":[$rows]}")"
  printf '%s\t%s\t%s\n' "$1" "$(jq -r '.controls | map(.name + "=" + .status) | join(" ")' <<<"$read")" \
    "$(posture_all_pass <<<"$read" && echo yes || echo no)"
}
test_start "a_report_is_read_as_in_the_model"
proof_replay posture-read read_row

judged_row() {
  local date=null schema=fleet/signed-posture.v1 believed=no
  # ssh-keygen, as far as this asks it. Name asked for by OpenSSH.
  ssh-keygen() {
    case "$2" in
      check-novalidate) echo "Good signature with ED25519 key SHA256:abc" && [[ "$matches" == yes ]] ;;
      find-principals) [[ "$trusted" != yes ]] || echo me ;;
      verify) [[ "$trusted" == yes ]] ;;
    esac
  }
  local matches="$3" trusted="$4"
  [[ "$1" == yes ]] || schema=other
  [[ "$5" == - ]] || date="$(jq -n --argjson age "$5" 'now - $age | todate')"
  jq -n --arg schema "$schema" --argjson date "$date" '{schema: $schema, signature: "s",
    report: ({schema: "fleet/posture.v1", generated_at: $date, controls: []} | tojson)}' >"$WORK/file"
  rm -f "${WORK:?}/signers"
  [[ "$2" != yes ]] || echo "me ssh-ed25519 a" >"$WORK/signers"
  ! posture_judge "$WORK/file" "$WORK/signers" 1000 >/dev/null || believed=yes
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" "$believed"
}
test_start "a_report_is_believed_when_the_model_believes_it"
proof_replay posture-judged judged_row

export_row() {
  local tool version all="" versions
  for tool in $1; do
    versions=""
    for version in ${tool#*=}; do
      versions+="${versions:+,}$(sed 's/[^,][^,]*/{"version":"&"}/g' <<<"$version")"
    done
    all+="${all:+,}\"${tool%%=*}\":[$versions]"
  done
  mise() { printf '{%s}' "$all"; }
  printf '%s\t%s\t%s\n' "$1" "$(dot_env_emit | jq -r '.tools | map(.name + "@" + .version) | join(" ")')" \
    "$(dot_env_emit --format ndjson | grep -c '')"
}
test_start "the_manifest_holds_what_the_model_says"
proof_replay tool-export export_row

print_summary

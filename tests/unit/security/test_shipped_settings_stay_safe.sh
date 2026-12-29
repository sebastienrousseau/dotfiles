#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Nothing that is installed on a user's computer may turn a safety check
# off: who answers (SSH host keys, TLS certificates), what was downloaded
# (signatures, the macOS question before a downloaded app opens), who may
# write a file, what runs as root, or who may reach a port. Nor may a short
# name answer yes for the user. Ansible's settings once accepted any machine that answered,
# and the macOS "hardening" script turned that question off.
# shellcheck disable=SC1091,SC2034
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/safe-settings.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT

# One pattern per line (grep -E, any case), a tab, and a line it must find.
cat >"$WORK/patterns" <<'TSV'
host_key_checking[[:space:]]*[=:][[:space:]]*"?(false|no|0)	host_key_checking = False
StrictHostKeyChecking[[:space:]=]+"?(no|off)([^a-z]|$)	ssh -o StrictHostKeyChecking=no host
UserKnownHostsFile[[:space:]=]+/dev/null	UserKnownHostsFile /dev/null
(ssl_?verify|verify_?ssl|verify_?tls|strict-ssl|enableStrictSsl|check_certificate)"?[[:space:]]*[=:][[:space:]]*"?(false|no|off|0)	sslVerify = false
(^|[^a-z_])verify[[:space:]]*=[[:space:]]*"?false	verify = false
insecure[a-z_]*"?[[:space:]]*[=:][[:space:]]*"?(true|yes)	insecureSkipVerify: true
(^|[[:space:]])--(insecure|no-check-certificate|trusted-host|allow-unauthenticated|nogpgcheck)([[:space:]=]|$)	pip install --trusted-host pypi.example x
^[[:space:]]*(insecure|trusted-host[[:space:]]*=.*)$	insecure
(NODE_TLS_REJECT_UNAUTHORIZED|PYTHONHTTPSVERIFY)[[:space:]=:"]+0	export NODE_TLS_REJECT_UNAUTHORIZED=0
GIT_SSL_NO_VERIFY[[:space:]=:"]+(1|true)	GIT_SSL_NO_VERIFY=1
(GOSUMDB[[:space:]=:"]+off|GOINSECURE[[:space:]=:"]+[^[:space:]])	export GOSUMDB=off
ssl_verify_mode:[[:space:]]*0	:ssl_verify_mode: 0
(gpgcheck[[:space:]]*=[[:space:]]*0|SigLevel[[:space:]]*=.*(Never|TrustAll)|trust-model[[:space:]=]+always)	SigLevel = Optional TrustAll
LSQuarantine[[:space:]]+(-bool(ean)?[[:space:]]+)?(false|no|0)	defaults write com.apple.LaunchServices LSQuarantine -bool false
(spctl[[:space:]].*--(master|global)-disable|--no-quarantine|setenforce[[:space:]]+0)	spctl --master-disable
chmod([[:space:]]+-[a-z]+)*[[:space:]]+(0?(777|666)|a\+[rx]*w|o\+[rx]*w)([^0-9]|$)	chmod -R 0777 /srv
(NOPASSWD:|PermitRootLogin[[:space:]]+yes|ForwardAgent[[:space:]=]+yes)	me ALL=(ALL) NOPASSWD: ALL
^[[:space:]]*become[[:space:]]*=[[:space:]]*(true|yes|1)	become = True
-auto-approve([^a-z]|$)	alias tfaa='terraform apply -auto-approve'
hdiutil[[:space:]].*-noverify	hdiutil attach x.dmg -noverify
http\.server([[:space:]]+"?[$0-9]|[[:space:]]*$)	python3 -m http.server 8000
docker[[:space:]]+run[[:space:]].*(-p|--publish)[[:space:]=]+"?[$0-9][^.:]*:[0-9]	docker run -d -p "${port}:80" x
(^|[[:space:]])ssh[[:space:]]+(-[a-z]*g|.*[[:space:]]-g([[:space:]]|$))	ssh -g -L 8080:localhost:80 host
GatewayPorts[[:space:]=]+(yes|clientspecified)	GatewayPorts yes
TSV

# Files that end up on a user's computer, or run there.
SHIPPED=(defaults install install.sh lib plugins scripts templates)

# weak_lines <pattern> <path...>: file:line:text of every match that is
# neither a comment nor a page, a test or a rule that names what it forbids.
weak_lines() {
  local pattern="$1"
  shift
  grep -rHnIiE --exclude='*.md' --exclude='*_test.go' --exclude-dir=tests \
    --exclude-dir=node_modules --exclude-dir=target --exclude-dir=.lake \
    -e "$pattern" "$@" 2>/dev/null |
    grep -vE '^[^:]+:[0-9]+:[[:space:]]*(#|//|--|;|\*|<!--)' || true
}

test_start "every_pattern_finds_its_example"
missed=""
while IFS=$'\t' read -r pattern example; do
  printf '%s\n' "$example" >"$WORK/example.conf"
  [[ -n "$(weak_lines "$pattern" "$WORK/example.conf")" ]] || missed+="$example"$'\n'
done <"$WORK/patterns"
assert_equals "" "$missed" "no pattern is blind"

test_start "safe_spellings_pass"
cat >"$WORK/safe.conf" <<'CONF'
host_key_checking = True
StrictHostKeyChecking=accept-new
StrictHostKeyChecking yes
# host_key_checking = False would accept any machine
sslVerify = true
sslverify() { openssl verify "$1"; }
insecure_http_servers="$(jq -r .x)"
defaults write com.apple.LaunchServices LSQuarantine -bool true
chmod 755 bin/x
become = False
python3 -m http.server --bind "$address" "$port"
docker run -d -p "127.0.0.1:${port}:80" x
from http.server import ThreadingHTTPServer
ssh -N -L "${1}:localhost:$2" "$3"
CONF
found=""
while IFS=$'\t' read -r pattern _; do
  found+="$(weak_lines "$pattern" "$WORK/safe.conf")"
done <"$WORK/patterns"
assert_equals "" "$found" "a safe setting is not reported"

test_start "nothing_shipped_turns_a_safety_check_off"
cd "$REPO_ROOT"
found=""
while IFS=$'\t' read -r pattern _; do
  hits="$(weak_lines "$pattern" "${SHIPPED[@]}")"
  [[ -z "$hits" ]] || found+="$hits"$'\n'
done <"$WORK/patterns"
assert_equals "" "$found" "no shipped file weakens the computer it is installed on"

test_start "ansible_checks_host_keys"
assert_file_contains defaults/dot_config/ansible/ansible.cfg "host_key_checking = True" \
  "said in the file, so a later default cannot change it"

# A Mac that an earlier version set up keeps the question switched off until
# something switches it on again: leaving the line out would not be enough.
test_start "macos_asks_again_before_a_downloaded_app_opens"
assert_file_contains install/provision/run_onchange_20-darwin-defaults.sh.tmpl \
  "LSQuarantine -bool true" "the setting is put back"

print_summary

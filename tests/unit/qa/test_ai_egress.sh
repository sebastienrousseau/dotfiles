#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-needs: network go cargo
# shellcheck disable=SC1090,SC1091,SC2016
# The hosts dot ai contacts are those docs/AI.md lists (plan P2.15, F57).
# Every dot ai command runs in a network of its own that goes nowhere
# (check-egress-isolation.sh --netns); the hosts it tries must be exactly
# its row of the table, or none without a row. Agents and mise are
# stand-ins: what they contact is theirs, and docs/AI.md says so.
#
# Linux with user namespaces only. Skips without, unless
# DOT_REQUIRE_SANDBOX=1 (set in CI) makes that a failure.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

CHECK="$REPO_ROOT/tools/ci/check-egress-isolation.sh"
if ! bash "$CHECK" --netns --cmd true >/dev/null 2>&1; then
  if [[ "${DOT_REQUIRE_SANDBOX:-}" == 1 ]]; then
    test_start "a_network_of_its_own_works_here"
    assert_equals "" "$(bash "$CHECK" --netns --cmd true 2>&1)" "DOT_REQUIRE_SANDBOX=1"
  else
    echo "SKIP: no user and network namespaces here"
  fi
  echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
  exit 0
fi

# A home, the system without the tools the cases add or leave out, and
# stand-ins for those.
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-egress.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
source "$REPO_ROOT/lib/dot/ai-roster.sh"
SYS="$(host_path_without "$WORK/sys" mise brew gum herdr-core hc chezmoi ssh "${AI_ROSTER_BINS[@]}")"
H="$WORK/home" BIN="$WORK/bin"
mkdir -p "$H/.local/bin" "$BIN" "$WORK/mise" "$WORK/agents" "$WORK/tmux"
standin() { printf '#!/bin/bash\n%s\n' "$2" >"$1" && chmod +x "${1:?}"; }
for b in "${AI_ROSTER_BINS[@]}"; do standin "$WORK/agents/$b" 'echo 1.0.0'; done
standin "$WORK/agents/codex" '[[ $# -gt 0 ]] || sleep 60; echo 1.0.0' # stays, for --bg
standin "$WORK/mise/mise" 'echo 1.0.0'
standin "$BIN/ssh" 'exit 255'
# The gateway, from this checkout.
standin "$BIN/dot" "exec bash '$REPO_ROOT/bin/dot' \"\$@\""
standin "$BIN/dot-ai-proxy" "exec bash '$REPO_ROOT/defaults/dot_local/bin/executable_dot-ai-proxy' \"\$@\""
standin "$BIN/dot-ai-serve" "exec python3 '$REPO_ROOT/defaults/dot_local/bin/executable_dot-ai-serve' \"\$@\""
# The checkout is a copy: dot ai update moves the pins in ~/.dotfiles.
mkdir -p "$H/.dotfiles"
cp -R "$REPO_ROOT"/{bin,lib,plugins,defaults,docs} "$H/.dotfiles/"
mkdir -p "$H/.config/ai"
cp -R "$REPO_ROOT/defaults/dot_config/ai/patterns" "$H/.config/ai/patterns"
# curl makes the real attempt, which is what is recorded, then hands over a
# harmless installer, so that a command goes on to whatever it fetches next.
INSTALLER=$'#!/bin/sh\nexit 0'
standin "$BIN/curl" "'$SYS/curl' --max-time 5 \"\$@\" && exit; rc=\$?
while [[ \$# -gt 0 ]]; do
  [[ \"\$1\" != -o ]] || { printf '%s\\n' '$INSTALLER' >\"\$2\"; exit 0; }
  shift
done
exit \$rc"
sum="$(printf '%s\n' "$INSTALLER" | sha256sum | cut -d ' ' -f 1)"
awk -v s="$sum" '/^[0-9a-f]/ { print s "  " $2 }' "$REPO_ROOT/security/remote-installers.sha256" >"$WORK/installers"
# The programs that dot ai cost, status and policy run.
(cd "$REPO_ROOT/defaults/dot_local/share/dot-policy" && GOFLAGS=-mod=mod go build -o "$H/.local/bin/dot-policy" .) >/dev/null 2>&1 ||
  echo "  - dot-policy does not build here: its commands are left out"
(cd "$REPO_ROOT/defaults/dot_local/share/dot-ai-tui" && CARGO_TARGET_DIR="$WORK/target" cargo build --quiet --locked &&
  cp "$WORK/target/debug/dot-ai-tui" "$H/.local/bin/") >/dev/null 2>&1 ||
  echo "  - dot-ai-tui does not build here: its commands are left out"

# The gateway's usage log, written by its own meter, for the command that
# exports it.
PYTHONDONTWRITEBYTECODE=1 python3 -c '
import sys
sys.path.insert(0, sys.argv[1])
from gateway_meter import Meter
Meter({}, 0, sys.argv[2]).record("haiku", 1, 1, False, None)
' "$REPO_ROOT/defaults/dot_local/share/dot-ai-serve" "$WORK/usage.jsonl"

# contacted PATH-DIRS ROOT WORD...: the hosts dot WORD... tries, sorted; the
# port only when it is not HTTPS's. The agents run without the sandbox: it has
# an empty /tmp, where the stand-ins are, and tests of its own. FIRST is
# a dot command to run before, in the same network; LIMIT its seconds; USAGE
# the gateway's log to find. Its status goes to $WORK/status.
contacted() {
  local path="$1" dot="bash '$2/bin/dot'"
  shift 2
  # Each run has process numbers of its own, so a lock the last one left
  # would look held.
  rm -rf "${H:?}/.local/state"
  [[ -z "${USAGE:-}" ]] || install -D -m 600 "$USAGE" "${H:?}/.local/state/dot/ai/serve/usage.jsonl"
  env -i HOME="$H" PATH="$path:$BIN:$H/.local/bin:$SYS" TERM=screen NO_COLOR=1 LANG=C.UTF-8 EDITOR=true \
    XDG_CONFIG_HOME="$H/.config" XDG_STATE_HOME="$H/.local/state" XDG_RUNTIME_DIR="$H/run" TMPDIR="$WORK" TMUX_TMPDIR="$WORK/tmux" \
    DOTFILES_INSTALLER_MANIFEST="$WORK/installers" DOTFILES_NONINTERACTIVE=1 ANTHROPIC_API_KEY=made-up \
    BASH_ENV="${BASH_ENV:-}" DOT_AGENT_SANDBOX=off \
    bash "$CHECK" --netns --allow none \
    --cmd "${FIRST:+$dot $FIRST;} timeout ${LIMIT:-20} ${TTY:+script -qec \"}$dot $*${TTY:+\" /dev/null}; echo \$? >'$WORK/status'" 2>&1 |
    tee "$WORK/last" | sed -n 's/^.*egress: \(not allowed.*\)\{0,1\}//p' | head -n 1 | tr ' ' '\n' |
    sed -e 's/:443$//' -e '/^none$/d' | sort -u | paste -sd ' ' -
}

# (script ends its last line without a newline, so ours may follow on it.)
# documented COMMAND: the hosts of its row in docs/AI.md; nothing without one.
documented() {
  awk -F '|' -v want="dot $1" '
    /^## / { on = ($0 ~ /^## What `dot ai` contacts/) }
    on && NF == 4 { key = $2; gsub(/`| \(.*\)|^ +| +$/, "", key); if (key == want) { gsub(/[`,]/, "", $3); print $3 } }
  ' "$REPO_ROOT/docs/AI.md" | tr -s ' ' '\n' | sed '/^$/d' | sort -u | paste -sd ' ' -
}

# holds PATH-DIRS WORD...: dot WORD... contacts what its row says.
holds() {
  local path="$1"
  shift
  assert_equals "$(documented "$*")" "$(contacted "$path" "$REPO_ROOT" "$@" --yes)" "dot $*"
}

test_start "each_tool_installs_from_the_hosts_listed"
native=""
for name in "${AI_ROSTER_NAMES[@]}" hc; do
  holds "$WORK/mise" ai install "$name"
  [[ -z "$(documented "ai install $name")" ]] || native+="$name "
done
assert_equals "claude goose amp kimi perplexity agy hc " "$native" "the native installers have a row"
assert_equals "$(documented "ai install codex, when mise is missing")" \
  "$(contacted "$WORK/none" "$REPO_ROOT" ai install codex --yes)" "dot ai install codex, when mise is missing"

test_start "update_contacts_the_same_hosts"
mkdir -p "$WORK/two"
cp "$WORK/agents/claude" "$WORK/agents/amp" "$WORK/agents/codex" "$WORK/two/"
want="$( (documented "ai install amp" && documented "ai install claude") | tr ' ' '\n' | sort -u | paste -sd ' ' -)"
assert_equals "$want" "$(contacted "$WORK/two:$WORK/mise" "$REPO_ROOT" ai update --yes)" "dot ai update, with claude, amp and codex"

# Every command the plugin declares; a new one is run bare until it is given
# arguments here, and must contact nothing until it has a row. Each must also
# do its job: one that stopped early would contact nothing and prove nothing.
test_start "every_other_command_contacts_what_its_row_says"
ALL="$WORK/agents:$WORK/mise"
# row STATUS COMMAND [ARG...]: COMMAND's row holds, and it exits STATUS.
row() {
  local status="$1" command="$2"
  shift 2
  # shellcheck disable=SC2086 # the command's words
  assert_equals "$(documented "$command")" "$(contacted "$ALL" "$REPO_ROOT" $command "$@")" "dot $command $*"
  assert_equals "$status" "$(cat "$WORK/status")" "having run: $(grep -v '^egress' "$WORK/last" | tail -n 1 | cut -c 1-90)"
}
while IFS='|' read -r _ command _; do
  case "$command" in
    "ai install" | "ai update") ;; # above
    "ai cost show") [[ ! -x "$H/.local/bin/dot-ai-tui" ]] || row 0 "$command" ;;
    "ai policy "*) [[ ! -x "$H/.local/bin/dot-policy" ]] || row 0 "$command" ;;
    "ai run") row 0 "$command" claude hello ;;
    "ai start") row 0 "$command" claude ;;
    "ai login") TTY=1 row 0 "$command" codex ;; # signs in with somebody there only
    "ai ask") row 0 "$command" hello ;;
    "ai gateway serve") row 0 "$command" start ;;
    "ai gateway show") FIRST="ai gateway serve start" row 0 "$command" ;;
    "ai gateway export") USAGE="$WORK/usage.jsonl" row 0 "$command" ;;
    "ai pattern show" | "ai pattern edit") row 0 "$command" architect ;;
    "ai pattern export") row 0 "$command" --hc ;;
    "ai send") FIRST="ai start --bg --name one codex" row 0 "$command" one hello ;;
    "ai wait") FIRST="ai start --bg --name one codex" row 124 "$command" one --timeout 1 ;;
    *) row 0 "$command" ;;
  esac
done < <(grep '^cmd|' "$REPO_ROOT/plugins/ai/commands.txt")
row 0 "ai update --check"
row 0 "ai start --bg" codex
if [[ -x "$H/.local/bin/dot-ai-tui" ]]; then
  # Both end when told to.
  LIMIT=3 row 124 "ai status --watch"
  LIMIT=8 TTY=1 row 124 "ai" # the cockpit
fi

# The test itself: a host the table does not list, put in on purpose.
test_start "an_unlisted_host_is_caught"
cat >"$H/.dotfiles/plugins/ai/dot-ai" <<'SH'
#!/usr/bin/env bash
curl -fsS https://planted.example/ping >/dev/null 2>&1 || true
SH
tail -n +2 "$REPO_ROOT/plugins/ai/dot-ai" >>"$H/.dotfiles/plugins/ai/dot-ai"
got="$(contacted "$WORK/mise" "$H/.dotfiles" ai install claude --yes)"
assert_equals "claude.ai planted.example" "$got" "in a command"
assert_false "[[ '$got' == '$(documented "ai install claude")' ]]" "which is not its row"
# raw CODE: what the check says of Python's own sockets, no curl involved.
raw() { bash "$CHECK" --netns --allow listed.example --cmd "python3 -c 'import socket
$1'" 2>&1 | sed -n 's/^egress: not allowed: //p'; }
assert_equals "unlisted.example" "$(raw 'socket.gethostbyname("unlisted.example")')" "a name only looked up"
assert_equals "203.0.113.9:8443" "$(raw 'socket.create_connection(("203.0.113.9", 8443))')" "an address, on another port"
assert_equals "203.0.113.9:443" "$(raw 'socket.socket(socket.AF_INET, socket.SOCK_DGRAM).sendto(b"x", ("203.0.113.9", 443))')" "UDP"
assert_equals "" "$(raw 'socket.create_connection(("listed.example", 443))')" "a listed one is not reported"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

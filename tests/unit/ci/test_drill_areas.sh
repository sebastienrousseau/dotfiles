#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# Every step of tools/ci/drill-areas.sh can fail. The drill changes $HOME and
# the system, so for real it runs only in CI. Here it is a copy in a checkout
# of stand-ins, with a home of its own and a PATH that holds nothing else than
# them and plain tools for text and files: no sudo, tmux, mise, sshd or
# installer of this computer can be reached. With all of them right each step
# passes, and with a single one wrong it stops there and says what it found.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

if ! command -v jq >/dev/null 2>&1; then
  test_start "drill_areas"
  test_skip "jq is not installed"
  print_summary
  exit 0
fi

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/drill-areas.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
FAKE="$WORK/checkout" BIN="$WORK/bin" H="$WORK/home"
mkdir -p "$FAKE/tools/ci" "$FAKE/bin" "$FAKE/defaults" "$BIN"
trace_moved "$REPO_ROOT/tools/ci/drill-areas.sh" "$FAKE/tools/ci/drill-areas.sh" /usr/libexec/ApplicationFirewall "$BIN"
# From now on the copy is the only one: it calls itself for each step.
printf 'latest = 1\n"opencode" = "1.2.3"\n' >"$FAKE/defaults/.chezmoidata.toml"
for tool in awk bash cat chmod cmp cp cut dirname env git grep head jq ln mkdir mktemp mv rm sed sort tail tee touch tr; do
  ln -s "$(type -P "$tool")" "$BIN/$tool"
done

# stand_in FILE: a program from stdin; $wrong names what this run gets wrong,
# and each call is written down.
stand_in() {
  {
    printf '#!%s\nset -eu\nwrong="$(cat "$HOME/.wrong")"\necho "%s $*" >>"$HOME/.calls"\n' "$BASH" "${1##*/}"
    cat
  } >"$1"
  chmod +x "$1"
}
stand_in "$FAKE/install.sh" <<'EOS'
mkdir -p "$HOME/.local/bin"
cp "$HOME/.dotfiles/bin/dot" "$HOME/.local/bin/dot"
[[ "$wrong" != install ]] || echo 1.0.0 >"$HOME/.version"
EOS
stand_in "$FAKE/bin/dot" <<'EOS'
cache="$HOME/.cache" policy="$HOME/.config/dotfiles/ai-policy.d/strict.toml"
version=2.0.0
[[ ! -e "$HOME/.version" || "$0" != "$HOME"/* ]] || version="$(cat "$HOME/.version")"
case "$*" in
  --version) echo "dot $version" ;;
  "shell update")
    mkdir -p "$cache/bash" "$cache/zsh" "$cache/fish"
    [[ "$wrong" == shell_hook ]] || echo '_direnv_hook() { :; }' | tee "$cache/bash/direnv-init.bash" >"$cache/zsh/direnv-init.zsh"
    [[ "$wrong" != shell_hook ]] || echo ':' | tee "$cache/bash/direnv-init.bash" >"$cache/zsh/direnv-init.zsh"
    echo __direnv_export_eval >"$cache/fish/direnv-init.fish"
    [[ "$wrong" != shell_fish ]] || : >"$cache/fish/direnv-init.fish"
    ;;
  "shell status --json")
    if [[ ! -d "$cache/bash" ]]; then echo '{"caches":[]}'; elif [[ "$wrong" == shell_status ]]; then echo '{"caches":[{"shell":"zsh"}]}'; else
      echo '{"caches":[{"shell":"zsh"},{"shell":"nushell"},{"shell":"bash"},{"shell":"fish"}]}'
    fi
    ;;
  "shell clean") [[ "$wrong" == shell_clean ]] || rm -r "$cache" ;;
  "session new drill sleep 600") : >"$TMUX_TMPDIR/session" ;;
  "session list") [[ "$wrong" == session_list ]] || echo drill ;;
  "session restore --yes") [[ "$wrong" == session_restore ]] || : >"$TMUX_TMPDIR/session" ;;
  "session stop drill") [[ "$wrong" == session_stop ]] || rm "$TMUX_TMPDIR/session" ;;
  "agent run sh -c "*)
    [[ "$wrong" == agent_lost ]] || echo in >inside
    [[ "$wrong" == agent_lost ]] && : >inside
    [[ "$wrong" != agent_leak ]] || echo out >"$HOME/drill-outside"
    [[ "$wrong" == agent_allowed ]]
    ;;
  top)
    [[ "$wrong" != hangs ]] || { "$(cat "$HOME/.sleep")" 20 && echo "dot top is still there" >&2; }
    [[ "$wrong" == top ]] || echo "Linux on machine-64" ;;
  "mcp serve")
    grep -c . >/dev/null
    name=dotfiles-mcp tools='{}' failed=false
    case "$wrong" in mcp_name) name=other ;; mcp_tools) tools='' ;; mcp_call) failed=true ;; esac
    printf '{"id":1,"result":{"serverInfo":{"name":"%s"}}}\n{"id":2,"result":{"tools":[%s]}}\n{"id":3,"result":{"isError":%s}}\n' "$name" "$tools" "$failed"
    ;;
  "mcp check") [[ "$wrong" != mcp_check ]] ;;
  "attest export "*)
    [[ "$wrong" != attest ]] || version=0.0.1
    echo "{\"dotfiles_version\":\"$version\"}" >"$3"
    ;;
  "cli install ai-policy-pack --yes") mkdir -p "${policy%/*}" && : >"$policy" && [[ "$wrong" == cli_install ]] || echo rule >"$policy" ;;
  "cli verify") [[ "$wrong" != cli_verify ]] ;;
  "cli remove ai-policy-pack --yes") [[ "$wrong" == cli_remove ]] || rm "$policy" ;;
  "tool set jq@1.7.1") echo "$PWD" >"$HOME/.tools" ;;
  "tool list --json")
    [[ "$wrong" != tool_list ]] || version=1.6
    [[ "$wrong" == tool_list ]] || version=1.7.1
    echo "{\"tools\":[{\"name\":\"jq\",\"active\":false,\"version\":\"1.0\"},{\"name\":\"jq\",\"active\":true,\"version\":\"$version\"}]}"
    ;;
  "ai install opencode --yes") ;;
  "ai list") [[ "$wrong" == ai_list ]] && echo "OpenCode (not installed)" || echo "OpenCode 1.2.3" ;;
  "fleet posture export --output "*)
    [[ "$GIT_CONFIG_COUNT $GIT_CONFIG_KEY_0 $GIT_CONFIG_VALUE_0 $GIT_CONFIG_KEY_1" == "2 gpg.format ssh user.signingkey" && -s "$GIT_CONFIG_VALUE_1" ]]
    echo '{"report":"{\"node_id\":\"n1\"}"}' >"$5"
    [[ "$wrong" != posture_same ]] || echo '{"report":"{}"}' | jq . >"$5"
    ;;
  "fleet posture verify "*--json) [[ "$wrong" == posture_signer ]] || grep -q '^drill public ' "$6" && [[ "$wrong" == posture_signer ]] && echo '{"signer":"other"}' || echo '{"signer":"drill"}' ;;
  "fleet posture verify "*)
    ! grep -q another- "$4" || exit "$([[ "$wrong" == posture_changed ]] && echo 0 || echo 2)"
    ;;
  "fleet apply --cmd exit 3") [[ "$wrong" == fleet_failure ]] ;;
  "fleet apply --cmd "*)
    grep -q 'ssh = "drill-host"' "$DOTFILES_FLEET_HOSTS" && grep -q "^Host drill-host" "$HOME/.ssh/config"
    [[ "$wrong" != fleet_there ]] || echo 1.0.0 >"$HOME/.version"
    bash -c "$4"
    [[ "$wrong" != fleet_there ]] || rm "$HOME/.version"
    ;;
  "secret cert new --ttl 1h --principal drill")
    [[ -s "$HOME/.ssh/ca_key" && -s "$HOME/.ssh/id_ed25519.pub" ]]
    printf 'Principals:\n  %s\nCritical Options: (none)\n' "$([[ "$wrong" == cert ]] && echo other || echo drill)" >"$HOME/.ssh/id_ed25519-cert.pub"
    ;;
  "security lock apply") [[ "$DOTFILES_LOCK" == 1 ]] && : >"$HOME/.locked" && exit 1 ;; # macOS waits by itself
  "security firewall apply") [[ "${DOTFILES_FIREWALL:-}" == 1 || "$wrong" == firewall_unasked ]] ;;
  "security firewall show") ;;
  *) echo "stand-in for dot: $*" >&2 && exit 9 ;;
esac
EOS
git -C "$FAKE" init -q
git -C "$FAKE" add -A
git -C "$FAKE" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm test

stand_in "$BIN/uname" <<'EOS'
case "$*" in -s) cat "$HOME/.system" ;; -m) echo machine-64 ;; esac
EOS
echo "exec $(type -P sleep) 0.01" | stand_in "$BIN/sleep"
echo 'exec bash "$@"' | stand_in "$BIN/zsh"
echo 'grep -q __direnv_export_eval "$3"' | stand_in "$BIN/fish"
stand_in "$BIN/tmux" <<'EOS'
case "$1" in
  list-panes) # at first it names itself
    [[ -e "$HOME/.asked" ]] || { : >"$HOME/.asked" && echo tmux && exit; }
    [[ "$wrong" == session_runs ]] && echo zsh || echo sleep
    ;;
  kill-session) rm "$TMUX_TMPDIR/session" ;;
  has-session) [[ -e "$TMUX_TMPDIR/session" ]] ;;
  new-session) [[ "$wrong" == ui_up ]] || printf 'first\nsecond\n' >"$TMUX_TMPDIR/screen" ;;
  capture-pane) cat "$TMUX_TMPDIR/screen" ;;
  send-keys)
    if [[ "$4" == second ]]; then
      [[ "$wrong" == ui_typed ]] || echo "> second" >"$TMUX_TMPDIR/screen"
    elif [[ "$wrong" == ui_other ]]; then
      echo first >"$TMUX_TMPDIR/picked"
    else
      [[ "$wrong" == ui_picked ]] || echo second >"$TMUX_TMPDIR/picked"
    fi
    ;;
esac
EOS
stand_in "$BIN/mise" <<'EOS'
case "$*" in
  "current jq") [[ "$wrong" == tool_current ]] && echo 1.6 || echo 1.7.1 ;;
  "exec -- jq --version") [[ "$wrong" == tool_program ]] && echo jq-1.6 || echo jq-1.7.1 ;;
  "exec -- opencode --version") [[ "$wrong" == ai_version ]] && echo 9.9.9 || echo 1.2.3 ;;
esac
EOS
# It writes a key where there is none, and fails where there is one.
stand_in "$BIN/ssh-keygen" <<'EOS'
file="${*: -1}"
[[ "$1" != -L ]] || { cat "$file" && exit; }
[[ ! -e "$file" ]] || exit 7
echo "private" >"$file"
echo "public $file" >"$file.pub"
EOS
stand_in "$BIN/sshd" <<EOS
[[ "\$wrong" != sshd ]] || { echo "bad configuration" >&2 && exit 1; }
grep -q "^ListenAddress 127.0.0.1\$" "\$4" && grep -q "^PasswordAuthentication no\$" "\$4"
echo "\$\$" >"\$HOME/.sshd"
echo "Server listening on 127.0.0.1" >&2
exec $(type -P sleep) 60
EOS
echo '[[ "$wrong" == lock ]] && echo 600 || echo 300' | stand_in "$BIN/defaults"
echo 'echo "4242 1 S the one that hangs"' | stand_in "$BIN/ps"
stand_in "$BIN/sudo" <<'EOS'
[[ "$*" == "ufw status verbose" ]]
[[ "$wrong" == firewall_off ]] && echo "Status: inactive" && exit
echo "Status: active"
[[ "$wrong" == firewall_open ]] && echo "Default: allow (incoming)" || echo "Default: deny (incoming)"
EOS
stand_in "$BIN/socketfilterfw" <<'EOS'
case "$1" in
  --getglobalstate) [[ "$wrong" == firewall_off ]] && echo "Firewall is off" || echo "Firewall is enabled" ;;
  --getstealthmode) [[ "$wrong" == firewall_open ]] && echo "stealth is off" || echo "stealth mode is on" ;;
esac
EOS

# drill WRONG [ARG...]: the drill in a new home that has dot, on $SYSTEM; sets
# OUT, RC and CALLS. VARS are more variables for it.
SYSTEM=Linux VARS=(DRILL_DISPOSABLE=1)
drill() {
  rm -rf "${H:?}" "${WORK:?}/tmp"
  mkdir -p "$H/.local/bin" "$WORK/tmp"
  cp "$FAKE/bin/dot" "$H/.local/bin/dot"
  echo "$1" >"$H/.wrong"
  echo "$SYSTEM" >"$H/.system"
  type -P sleep >"$H/.sleep"
  : >"$H/.calls"
  shift
  RC=0
  OUT="$(env -i "${TRACE_ENV[@]}" HOME="$H" PATH="$BIN" TMPDIR="$WORK/tmp" GIT_CONFIG_NOSYSTEM=1 ${VARS[@]+"${VARS[@]}"} \
    "$BASH" "$FAKE/tools/ci/drill-areas.sh" "$@" 2>&1 </dev/null)" || RC=$?
  CALLS="$(cat "$H/.calls")"
}

test_start "the_drill_does_nothing_on_a_computer_somebody_uses"
VARS=()
drill none
assert_equals "2|" "$RC|$CALLS" "it refuses, and calls nothing"
assert_contains "Run it on a disposable machine, with DRILL_DISPOSABLE=1." "$OUT" "and says what it is for"
VARS=(GITHUB_ACTIONS=true)
drill none top
assert_equals "0" "$RC" "a runner is one"
VARS=(DRILL_DISPOSABLE=1)

test_start "the_steps_are_listed_in_their_order"
drill none --list
steps="$(tr '\n' ' ' <<<"$OUT")"
assert_equals "0|install shell session agent ui top mcp attest cli ai tool fleet_posture fleet_apply cert lock firewall |" "$RC|$steps|$CALLS" "without running any"

test_start "every_step_passes_when_everything_is_right"
for SYSTEM in Linux Darwin; do
  drill none
  assert_equals "0" "$RC" "on $SYSTEM: $(tail -n 3 <<<"$OUT")"
  assert_equals "$steps" "$(sed -n 's/^== //p' <<<"$OUT" | tr '\n' ' ')" "all of them, in order"
  assert_contains "drill: passed in " "$OUT" "and says so"
  assert_equals "" "$(ls -A "$WORK/tmp")" "its folder is gone"
  assert_contains "tmux kill-server" "$CALLS" "and its tmux server"
  assert_false 'kill -0 "$(cat "$H/.sshd")" 2>/dev/null' "and its SSH server"
done
assert_equals "yes" "$([[ -e "$H/.locked" ]] && echo yes)" "macOS had its lock tested"
assert_not_contains "sudo" "$CALLS" "and not the firewall of Linux"
SYSTEM=Linux
drill none lock firewall
assert_equals "0|" "$RC|$([[ ! -e "$H/.locked" ]] || echo locked)" "Linux has no lock step"
assert_not_contains "socketfilterfw" "$CALLS" "nor the firewall of macOS"

# WRONG | STEP | what the drill says, on $SYSTEM.
wrong_ones() {
  local wrong step said
  while IFS='|' read -r wrong step said; do
    test_start "the_drill_notices_${wrong}_on_$SYSTEM"
    drill "$wrong" "$step"
    assert_equals "1" "$RC" "it fails"
    assert_contains "$said" "$OUT" "at what is wrong"
    assert_equals "drill: these steps failed: $step" "$(tail -n 1 <<<"$OUT")" "and names the step"
  done
}
wrong_ones <<'ROWS'
install|install|drill: dot --version: expected "dot 2.0.0", got "dot 1.0.0"
shell_status|shell|the shells with a cache: expected "bash fish zsh", got "zsh"
shell_hook|shell|direnv's hook in bash
shell_fish|shell|fish does not take direnv's hook
shell_clean|shell|the caches after dot shell clean: expected "0", got "4"
session_runs|session|what tmux runs: expected "sleep", got "zsh"
session_list|session|dot session list: expected "drill" in:
session_restore|session|the session is not back after dot session restore
session_stop|session|the session is still there after dot session stop
agent_allowed|agent|writing outside the project was not refused
agent_leak|agent|the sandbox let a file into the home
agent_lost|agent|the file written in the project: expected "in", got ""
ui_up|ui|the picker did not come up
ui_typed|ui|the picker did not take the typed word
ui_picked|ui|nothing was picked
ui_other|ui|the picked line: expected "second", got "first"
top|top|the platform dot top shows: expected "machine-64"
mcp_name|mcp|the server's name: expected "dotfiles-mcp", got "other"
mcp_tools|mcp|the server has tools: expected "true", got "false"
mcp_call|mcp|a tool that failed: expected "false", got "true"
mcp_check|mcp|== mcp
attest|attest|the version in the evidence: expected "dot 2.0.0", got "dot 0.0.1"
cli_install|cli|the module did not install
cli_verify|cli|== cli
cli_remove|cli|dot cli remove left
tool_current|tool|the version mise uses: expected "1.7.1", got "1.6"
tool_program|tool|the program mise installed: expected "jq-1.7.1", got "jq-1.6"
tool_list|tool|dot tool list: expected "1.7.1", got "1.6"
ai_version|ai|the version of opencode: expected "1.2.3", got "9.9.9"
ai_list|ai|OpenCode in dot ai list: expected "1.2.3" in: OpenCode (not installed)
posture_signer|fleet_posture|who signed the report: expected "drill", got "other"
posture_same|fleet_posture|the changed report is the same
posture_changed|fleet_posture|the status for a changed report: expected "2", got "0"
sshd|fleet_apply|sshd did not start: bad configuration
fleet_there|fleet_apply|the dot of the other host: expected "dot 2.0.0", got "dot 1.0.0"
fleet_failure|fleet_apply|a host that failed was not reported
cert|cert|the certificate's principal: expected "drill" in:
firewall_unasked|firewall|the firewall was changed without DOTFILES_FIREWALL=1
firewall_off|firewall|ufw: expected "Status: active"
firewall_open|firewall|what ufw does with what comes in: expected "deny (incoming)"
ROWS
SYSTEM=Darwin
wrong_ones <<'ROWS'
lock|lock|the seconds before the screen saver: expected "300", got "600"
firewall_off|firewall|the macOS firewall: expected "enabled"
firewall_open|firewall|its stealth mode: expected "on"
ROWS
SYSTEM=Linux

test_start "a_step_that_fails_does_not_stop_the_others"
drill top top attest
assert_equals "1|top attest " "$RC|$(sed -n 's/^== //p' <<<"$OUT" | tr '\n' ' ')" "the next one runs"
drill install install top
assert_equals "1|install " "$RC|$(sed -n 's/^== //p' <<<"$OUT" | tr '\n' ' ')" "but not without an installation"
assert_equals "drill: these steps failed: install" "$(tail -n 1 <<<"$OUT")" "which is named"

test_start "a_step_that_hangs_is_shown_and_stopped"
VARS=(DRILL_DISPOSABLE=1 DRILL_STEP_SECONDS=10)
drill hangs top attest
VARS=(DRILL_DISPOSABLE=1)
assert_contains "drill: top did not end in 10 seconds; what runs:" "$OUT" "it says which"
assert_contains "the one that hangs" "$OUT" "and shows the programs"
assert_equals 0 "$(grep -c "dot top is still there" <<<"$OUT")" "which end with it"
assert_equals "1|top attest |drill: these steps failed: top" \
  "$RC|$(sed -n 's/^== //p' <<<"$OUT" | tr '\n' ' ')|$(tail -n 1 <<<"$OUT")" "the next one still runs"

test_start "a_machine_with_dotfiles_is_not_fresh"
drill none install install
assert_contains "$H/.dotfiles exists already: this is not a fresh machine" "$OUT" "and is left as it is"

test_start "a_step_that_does_not_exist_is_a_mistake"
drill none top nothing
assert_equals "2|" "$RC|$CALLS" "and none is run"
assert_contains "drill: there is no step nothing; --list names them" "$OUT" "with the way to see them"

print_summary

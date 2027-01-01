#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# Behavioural coverage for dot-agent-session, 46-agent-session.zsh, and 46-agent-session.fish
# (AGENTS.md 10.1 & 10.2: one named tmux session per repository).

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

SESSION_BIN="$REPO_ROOT/defaults/dot_local/bin/executable_dot-agent-session"
ZSH_FRAGMENT="$REPO_ROOT/defaults/dot_config/zsh/rc.d/46-agent-session.zsh"
FISH_FRAGMENT="$REPO_ROOT/defaults/dot_config/fish/conf.d/46-agent-session.fish"

SANDBOX="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-agent-session-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$SANDBOX"' EXIT

mkdir -p "$SANDBOX/bin" "$SANDBOX/code/staticdatagen" "$SANDBOX/code/.dotfiles" "$SANDBOX/plain/my.dir"
git -C "$SANDBOX/code/staticdatagen" init -q
mkdir -p "$SANDBOX/code/staticdatagen/src"
git -C "$SANDBOX/code/.dotfiles" init -q

# Stub agents: record their argv into $AGENT_LOG.
for agent in agy claude codex gemini ollama; do
  cat >"$SANDBOX/bin/$agent" <<EOF
#!/usr/bin/env bash
printf '%s:%s\n' "$agent" "\$*" >>"\$AGENT_LOG"
EOF
  chmod +x "$SANDBOX/bin/$agent"
done

# Stub tmux: records calls into $TMUX_LOG; honours MOCK_SESSIONS,
# MOCK_CURRENT_SESSION, MOCK_SERVER_UP, and MOCK_CONTINUUM.
cat >"$SANDBOX/bin/tmux" <<'EOF'
#!/usr/bin/env bash
printf 'tmux %s\n' "$*" >>"$TMUX_LOG"
case "${1:-}" in
  list-sessions)
    [[ "${MOCK_SERVER_UP:-1}" == "1" ]] || exit 1
    printf '%s\n' "${MOCK_SESSIONS:-}"
    ;;
  has-session)
    target="${3:-}"
    target="${target#=}"
    target="${target%:}"
    [[ $'\n'"${MOCK_SESSIONS:-}"$'\n' == *$'\n'"$target"$'\n'* ]]
    ;;
  list-panes)
    [[ -z "${MOCK_PANES_FAIL:-}" ]] || exit 1
    printf '%s\n' "${MOCK_PANES:-}"
    ;;
  show-options)
    [[ "$*" != *default-shell* ]] || printf '%s\n' "${MOCK_SHELL:-/bin/sh}"
    ;;
  display-message)
    printf '%s\n' "${MOCK_CURRENT_SESSION:-}"
    ;;
  show-option)
    if [[ "$*" == *@dot_repo* ]]; then
      [[ "$*" != *"=${MOCK_TAKEN:-none}:"* ]] || echo /elsewhere
    elif [[ "$*" == *@dot_sandbox* ]]; then
      printf '%s\n' "${MOCK_SANDBOXED:-}"
    else
      printf '%s\n' "${MOCK_CONTINUUM:-off}"
    fi
    ;;
  *)
    exit 0
    ;;
esac
EOF
chmod +x "$SANDBOX/bin/tmux"

# Stub ps: MOCK_PS holds "pid ppid tpgid stat" lines.
printf '#!/bin/sh\nprintf "%%s\\n" "$MOCK_PS"\n' >"$SANDBOX/bin/ps"
chmod +x "${SANDBOX:?}/bin/ps"

run_helper() {
  local cwd="$1"
  shift
  AGENT_LOG="$SANDBOX/agent.log"
  TMUX_LOG="$SANDBOX/tmux.log"
  : >"$AGENT_LOG"
  : >"$TMUX_LOG"
  RC=0
  OUT="$(
    cd "$cwd" &&
      PATH="$SANDBOX/bin:/usr/bin:/bin" \
        AGENT_LOG="$AGENT_LOG" \
        TMUX_LOG="$TMUX_LOG" \
        DOT_AGENT_CONTINUUM_WAIT=0 \
        bash "$SESSION_BIN" "$@" 2>&1
  )" || RC=$?
}

test_start "cli_help_and_usage_errors"
DOT_AGENT_FORCE_TTY=1 TMUX="" run_helper "$SANDBOX/code/staticdatagen" --help
assert_equals "0" "$RC" "--help exits 0"
assert_contains "Usage: dot-agent-session" "$OUT" "--help prints usage"
DOT_AGENT_FORCE_TTY=1 TMUX="" run_helper "$SANDBOX/code/staticdatagen"
assert_equals "2" "$RC" "missing agent exits 2"
DOT_AGENT_FORCE_TTY=1 TMUX="" run_helper "$SANDBOX/code/staticdatagen" missing-agent
assert_equals "127" "$RC" "unknown binary exits 127"

test_start "an_agent_outside_the_path_of_the_shell_is_found_where_dot_looks"
# A Mac whose shell had no mise tools on PATH: dot ai could start Claude, and
# the word claude could not.
for folder in .local/share/mise/shims .local/bin .kimi-code/bin .claude/local .npm-global/bin; do
  far="$SANDBOX/far-home"
  mkdir -p "$far/$folder"
  printf '#!/bin/sh\necho "far agent: $*"\n' >"$far/$folder/far-agent"
  chmod +x "${far:?}/$folder/far-agent"
  HOME="$far" XDG_DATA_HOME="" MISE_DATA_DIR="" \
    run_helper "$SANDBOX/code/staticdatagen" far-agent --version
  assert_equals "0:far agent: --version" "$RC:$OUT" "found in $folder"
  rm -rf "${far:?}"
done
mkdir -p "$far/.local/bin"
ln -s "$far/gone/2.1.358" "$far/.local/bin/far-agent"
HOME="$far" run_helper "$SANDBOX/code/staticdatagen" far-agent
assert_equals "127" "$RC" "a link to nothing does not start"
assert_contains "far-agent leads to a program that is gone. To repair it: dot ai install far-agent" "$OUT" "and says what is wrong"
rm -rf "${far:?}"

# The whole way round, in a terminal: the program goes, the word is typed, the
# person says yes, and what they asked for starts, with every word of it.
test_start "a_program_that_was_removed_is_repaired_and_goes_on"
typed() { # ANSWER: what the person sees who types the word, and answers
  python3 -I - "$1" "$far" "$SESSION_BIN" <<'PY' 2>&1
import os, pty, select, sys, time
answer, home, program = sys.argv[1:]
pid, fd = pty.fork()
if pid == 0:
    env = {"HOME": home, "PATH": "/usr/bin:/bin", "TERM": "dumb"}
    env.update({k: os.environ[k] for k in ("BASH_ENV", "PS4", "COV_TRACE_FILE", "COV_ROOT") if k in os.environ})
    os.execve("/bin/bash", ["bash", program, "far-agent", "--version", "--resume", "a b"], env)
said, sent, end = b"", False, time.time() + 20
while time.time() < end:
    if not select.select([fd], [], [], 0.5)[0]:
        continue
    try:
        part = os.read(fd, 4096)
    except OSError:
        break
    if not part:
        break
    said += part
    if b"[Y/n]" in said and not sent:
        os.write(fd, answer.encode() + b"\n")
        sent = True
print(said.decode(errors="replace"), "rc=%d" % os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]))
PY
}
for layout in versions/2.1.358 versions/bundles/2.1.358/claude; do
  mkdir -p "$far/.local/bin"
  ln -sfn "$far/.local/share/claude/$layout" "$far/.local/bin/far-agent"
  # A dot that installs as the vendor does, unless there is no network.
  cat >"$far/.local/bin/dot" <<EOF
#!/bin/sh
[ "\$1" != --version ] || { echo "dot 0.2.584"; exit 0; }
[ ! -e "$far/offline" ] || { echo "no network: nothing was installed"; exit 1; }
[ "\$*" = "ai install far-agent" ] || exit 9
mkdir -p "$far/.local/share/claude/$layout"; rmdir "$far/.local/share/claude/$layout"
printf '#!/bin/sh\nfor w in "\$@"; do echo "word: \$w"; done\n' >"$far/.local/share/claude/$layout"
chmod +x "$far/.local/share/claude/$layout"
EOF
  chmod +x "${far:?}/.local/bin/dot"
  for round in 1 2; do
    out="$(typed "")"
    assert_contains "word: a b" "$out" "$layout, time $round: it is repaired, and every word arrives"
    assert_contains "rc=0" "$out" "and it ends well"
    rm -rf "${far:?}/.local/share/claude/versions"
  done
  out="$(typed n)"
  assert_contains "rc=127" "$out" "a no is a no"
  assert_false "[[ -e '$far/.local/share/claude/versions' ]]" "and nothing was installed"
  touch "$far/offline"
  out="$(typed y)"
  assert_contains "no network: nothing was installed" "$out" "without a network it says so"
  assert_contains "rc=127" "$out" "and stops"
  printf '#!/bin/sh\n[ "$1" = --version ] || touch "%s/drawn"\necho "dot - graphviz version 14"\n' "$far" >"$far/.local/bin/dot"
  assert_contains "rc=127" "$(typed y)" "a dot that is the one of Graphviz installs nothing"
  assert_false "[[ -e '$far/drawn' ]]" "and is not asked to"
  rm -rf "${far:?}"
done

run_helper "$SANDBOX/code/staticdatagen" missing-agent
assert_contains "dot ai install missing-agent" "$OUT" "one that is nowhere: how to get it"
assert_contains "missing-agent: command not found" "$OUT" "and that it is not there, not that it broke"

test_start "the_word_works_where_local_bin_is_not_on_the_path"
far="$SANDBOX/far-home"
mkdir -p "$far/.local/bin"
printf '#!/bin/sh\necho "session: $*"\n' >"$far/.local/bin/dot-agent-session"
chmod +x "${far:?}/.local/bin/dot-agent-session"
word() { # SHELL OPTION...: what `claude --version` says there
  env -i HOME="$far" PATH=/usr/bin:/bin TERM=dumb "$@" 2>&1 | tail -n 1
}
assert_equals "session: claude --version" \
  "$(word bash --norc -ic "source '$REPO_ROOT/defaults/dot_config/bash/46-agent-session.bash'; claude --version")" "bash"
if command -v zsh >/dev/null 2>&1; then
  assert_equals "session: claude --version" \
    "$(word "$(command -v zsh)" -f -ic "source '$ZSH_FRAGMENT'; claude --version")" "zsh"
fi
if command -v fish >/dev/null 2>&1; then
  assert_equals "session: claude --version" \
    "$(word "$(command -v fish)" --no-config -i -c "source '$FISH_FRAGMENT'; claude --version")" "fish"
fi
rm -rf "${far:?}"

test_start "cold_launch_outside_tmux_creates_repo_session_for_agy"
MOCK_SERVER_UP=0 MOCK_SESSIONS="" MOCK_CONTINUUM="on" \
  DOT_AGENT_FORCE_TTY=1 TMUX="" \
  run_helper "$SANDBOX/code/staticdatagen/src" agy
assert_equals "0" "$RC" "agy launch exits 0"
assert_contains "tmux new-session -d -s AGY-staticdata -c" "$(cat "$TMUX_LOG")" "creates detached session named after git root"
assert_contains "tmux send-keys -t =AGY-staticdata: cd $SANDBOX/code/staticdatagen && $SANDBOX/bin/agy --remote-control C-m" "$(cat "$TMUX_LOG")" "cds into the repository before starting the agent"
assert_contains "--remote-control" "$(cat "$TMUX_LOG")" "injects --remote-control for agy"
assert_contains "tmux show-option -gqv @continuum-restore" "$(cat "$TMUX_LOG")" "checks continuum restore on cold start"
assert_contains "tmux attach-session -t =AGY-staticdata:" "$(cat "$TMUX_LOG")" "attaches with exact session target"

test_start "existing_session_attaches_without_spawning_duplicate_agent"
MOCK_SERVER_UP=1 MOCK_SESSIONS="AGY-staticdata" \
  DOT_AGENT_FORCE_TTY=1 TMUX="" \
  run_helper "$SANDBOX/code/staticdatagen" agy
assert_equals "0" "$RC" "exits 0"
assert_false "grep -q 'new-session' '$TMUX_LOG'" "does not recreate existing session"
assert_false "grep -q 'send-keys' '$TMUX_LOG'" "does not clobber existing pane with send-keys"
assert_contains "tmux attach-session -t =AGY-staticdata:" "$(cat "$TMUX_LOG")" "attaches directly to existing session"

test_start "a_session_left_with_only_an_idle_shell_gets_the_agent"
left_over() { # PANES PS [helper args...]
  local panes="$1" ps="$2"
  shift 2
  MOCK_SESSIONS="${LEFT:-CLA}-staticdata" MOCK_PANES="$panes" MOCK_PS="$ps" DOT_AGENT_FORCE_TTY=1 TMUX="" \
    run_helper "$SANDBOX/code/staticdatagen" "$@"
}
left_over "10 zsh" "10 1 10 Ss+" claude --resume
assert_contains " && $SANDBOX/bin/claude --name CLA-staticdata --remote-control CLA-staticdata --resume C-m" "$(cat "$TMUX_LOG")" "starts the agent with its arguments"
assert_contains "send-keys -t =CLA-staticdata: C-u cd " "$(cat "$TMUX_LOG")" "on an empty line, from the repository"
assert_contains "set-option -u -t =CLA-staticdata: @dot_sandbox" "$(cat "$TMUX_LOG")" "an agent outside the sandbox takes the mark off"
assert_false "grep -q 'new-session' '$TMUX_LOG'" "keeps the session"
assert_contains "tmux attach-session -t =CLA-staticdata:" "$(cat "$TMUX_LOG")" "and attaches"
LEFT=OAI MOCK_SANDBOXED=on left_over "10 zsh" "10 1 10 Ss+" --via box "a b" -- codex
assert_contains 'box a\ b -- '"$SANDBOX/bin/codex C-m" "$(cat "$TMUX_LOG")" "one for the sandbox goes in it"
assert_false "grep -q 'set-option -u' '$TMUX_LOG'" "and the mark stays"

for shell in nu pwsh; do
  MOCK_SHELL="/opt/$shell" left_over "10 $shell" "10 1 10 Ss+" claude --resume
  assert_contains "respawn-pane -k -t =CLA-staticdata: -c $SANDBOX/code/staticdatagen sh -c cd " "$(cat "$TMUX_LOG")" "$shell does not read what is typed: the agent takes its place"
  assert_contains '--resume; exec "${SHELL:-sh}"' "$(cat "$TMUX_LOG")" "and the shell comes back after it"
  assert_false "grep -q 'send-keys' '$TMUX_LOG'" "nothing is typed"
done
for shell in /opt/gnu /opt/nux; do
  MOCK_SHELL="$shell" left_over "10 zsh" "10 1 10 Ss+" claude
  assert_true "grep -q 'send-keys' '$TMUX_LOG'" "${shell##*/} is another shell"
done
MOCK_SHELL=/opt/nu MOCK_SESSIONS="" DOT_AGENT_FORCE_TTY=1 TMUX="" run_helper "$SANDBOX/code/staticdatagen" claude
assert_contains "new-session -d -s CLA-staticdata -c $SANDBOX/code/staticdatagen sh -c cd " "$(cat "$TMUX_LOG")" "a new session starts with it"
assert_false "grep -q 'send-keys' '$TMUX_LOG'" "nothing is typed there either"

test_start "a_session_that_is_in_use_is_only_joined"
for name in rzsh zsh-like; do
  left_over "10 $name" "10 1 10 Ss+" claude
  assert_false "grep -q 'send-keys' '$TMUX_LOG'" "$name is no shell"
done
left_over $'10 zsh\n20 claude' $'10 1 10 Ss+\n20 1 20 Ss+' claude
assert_false "grep -q 'send-keys' '$TMUX_LOG'" "an agent in another pane"
left_over "10 bash" $'10 1 11 Ss\n11 10 11 S+' claude
assert_false "grep -q 'send-keys' '$TMUX_LOG'" "a script in the foreground"
left_over "10 zsh" $'10 1 10 Ss+\n11 10 10 T' claude
assert_false "grep -q 'send-keys' '$TMUX_LOG'" "an agent stopped with Ctrl-Z"
left_over "10 zsh" $'10 1 10 Ss+\n11 10 10 S' claude
assert_true "grep -q 'send-keys' '$TMUX_LOG'" "a helper of the prompt is not use"
left_over "10 sh" $'10 1 10 Ss+\n11 10 10 S+' claude
assert_false "grep -q 'send-keys\|respawn-pane' '$TMUX_LOG'" "an agent that sh started for another shell"
MOCK_PANES_FAIL=1 left_over "10 zsh" "10 1 10 Ss+" claude
assert_false "grep -q 'send-keys' '$TMUX_LOG'" "nor when tmux cannot say what is in it"

test_start "inside_matching_tmux_session_execs_in_place_with_claude_flags"
MOCK_SERVER_UP=1 MOCK_SESSIONS="CLA-staticdata" MOCK_CURRENT_SESSION="CLA-staticdata" \
  DOT_AGENT_FORCE_TTY=1 TMUX="/tmp/tmux-501/default,123,0" \
  run_helper "$SANDBOX/code/staticdatagen" claude
assert_equals "0" "$RC" "exits 0"
assert_equals "claude:--name CLA-staticdata --remote-control CLA-staticdata" "$(cat "$AGENT_LOG")" "runs claude in place with --name and --remote-control"
assert_false "grep -q 'attach-session\|switch-client' '$TMUX_LOG'" "does not re-attach or switch client"

test_start "words_before_the_command_go_into_the_session_and_mark_it"
# A stand-in for the sandbox: it says it ran, then becomes the agent.
printf '#!/bin/sh\necho "box $1" >>"$AGENT_LOG"\nshift 2\nexec "$@"\n' >"$SANDBOX/bin/box"
chmod +x "${SANDBOX:?}/bin/box"
via() { DOT_AGENT_FORCE_TTY=1 TMUX="" run_helper "$SANDBOX/code/staticdatagen" --via box "a b" -- "$@"; }
MOCK_SESSIONS="" via codex "a task"
assert_equals "0" "$RC" "exits 0"
assert_contains "tmux set-option -t =OAI-staticdata: @dot_sandbox on" "$(cat "$TMUX_LOG")" "a new session is marked"
assert_contains "send-keys -t =OAI-staticdata: cd $SANDBOX/code/staticdatagen && "'box a\ b -- '"$SANDBOX/bin/codex"' a\ task C-m' "$(cat "$TMUX_LOG")" "and given all the words, quoted"
MOCK_SESSIONS="OAI-staticdata" MOCK_SANDBOXED=on via codex
assert_contains "tmux attach-session -t =OAI-staticdata:" "$(cat "$TMUX_LOG")" "a marked session is joined"
assert_equals "" "$(cat "$AGENT_LOG")" "and no second agent started"
MOCK_SESSIONS="OAI-staticdata" via codex
assert_equals $'box a b\ncodex:' "$(cat "$AGENT_LOG")" "one without the mark may hold an agent outside the sandbox: this one runs here, in it"
assert_false "grep -q 'attach-session' '$TMUX_LOG'" "and does not join"
assert_contains "was not started in the sandbox" "$OUT" "which it says"
TMUX="" run_helper "$SANDBOX/code/staticdatagen" --via box "a b" -- codex exec
assert_equals $'box a b\ncodex:exec' "$(cat "$AGENT_LOG")" "nor are they lost without a session"
TMUX="" run_helper "$SANDBOX/code/staticdatagen" --via box codex
assert_equals "2 " "$RC $(cat "$AGENT_LOG")" "words that never end start nothing"
TMUX="" run_helper "$SANDBOX/code/staticdatagen" --via -- codex
assert_equals "2 " "$RC $(cat "$AGENT_LOG")" "nor does --via without any"

test_start "a_role_names_a_second_session_and_the_facts_are_options"
MOCK_SESSIONS="CLA-staticdata" DOT_AGENT_FORCE_TTY=1 TMUX="" \
  run_helper "$SANDBOX/code/staticdatagen" --role review claude
assert_equals "0" "$RC" "exits 0"
assert_contains "tmux new-session -d -s CLA-staticdata-review -c" "$(cat "$TMUX_LOG")" "beside the first one"
assert_contains "--name CLA-staticdata-review" "$(cat "$TMUX_LOG")" "Claude Code carries the same name"
assert_contains "set-option -t =CLA-staticdata-review: @dot_agent_bin claude" "$(cat "$TMUX_LOG")" "the tool"
assert_contains "@dot_repo $SANDBOX/code/staticdatagen" "$(cat "$TMUX_LOG")" "the repository"
assert_contains "@dot_role review" "$(cat "$TMUX_LOG")" "and the role are options of the session"
for role in rev "" "review; id"; do
  DOT_AGENT_FORCE_TTY=1 TMUX="" run_helper "$SANDBOX/code/staticdatagen" --role "$role" claude
  assert_equals "2::" "$RC:$(cat "$AGENT_LOG"):$(cat "$TMUX_LOG")" "no role is called '$role'"
done
assert_contains "a role is one of: boss human orch plan arch ui" "$OUT" "it says which there are"
assert_equals "${OUT##*one of: }" \
  "$(sed -n '/^## The Roles/,/^## The Codes/s/^| `\([a-z]*\)` .*/\1/p' "$REPO_ROOT/docs/SESSIONS.md" | paste -sd ' ' -)" \
  "docs/SESSIONS.md has the same roles"

test_start "a_name_that_another_repository_has_gets_a_number"
MOCK_SESSIONS="CLA-staticdata" MOCK_TAKEN="CLA-staticdata" DOT_AGENT_FORCE_TTY=1 TMUX="" \
  run_helper "$SANDBOX/code/staticdatagen" claude
assert_contains "tmux new-session -d -s CLA-staticdata-2 -c" "$(cat "$TMUX_LOG")" "the other agent is not joined"

test_start "names_fit_in_24_characters"
source "$REPO_ROOT/lib/dot/agent-runtime.sh"
while read -r repo slug; do
  mkdir -p "$SANDBOX/names/$repo"
  assert_equals "$slug" "$(dot_rt_repo_slug "$repo")" "$repo in the background"
  MOCK_SESSIONS="" DOT_AGENT_FORCE_TTY=1 TMUX="" run_helper "$SANDBOX/names/$repo" --role release claude
  assert_contains "new-session -d -s CLA-$slug-release -c" "$(cat "$TMUX_LOG")" "$repo from the prompt"
  bash "$REPO_ROOT/defaults/dot_local/bin/executable_tmux-sessionizer" --name "$SANDBOX/names/$repo" >"$SANDBOX/own"
  assert_equals "MASTER-$slug" "$(cat "$SANDBOX/own")" "$repo as your own session"
done <<'NAMES'
dotfiles dotfiles
.dotfiles dotfiles
dot-top dot-top
beonux-core beonu-core
beonux-terminal beon-termi
petitcarnets petitcarne
iso20022-readiness-suite-mcp iso200-mcp
My.Repo_X my-repo-x
a-bcdefghijkl a-bcdef
abcdefghijkl-m abcdefgh-m
NAMES

test_start "a_session_from_before_the_codes_is_joined_while_its_agent_runs"
MOCK_SESSIONS="staticdatagen" MOCK_PANES="claude" DOT_AGENT_FORCE_TTY=1 TMUX="" \
  run_helper "$SANDBOX/code/staticdatagen" claude
assert_contains "tmux attach-session -t =staticdatagen:" "$(cat "$TMUX_LOG")" "the same agent"
assert_false "grep -q 'new-session' '$TMUX_LOG'" "and no second one started"
MOCK_SESSIONS="staticdatagen" MOCK_PANES="nvim" DOT_AGENT_FORCE_TTY=1 TMUX="" \
  run_helper "$SANDBOX/code/staticdatagen" claude
assert_contains "tmux new-session -d -s CLA-staticdata -c" "$(cat "$TMUX_LOG")" "your own session is left alone"
assert_false "grep -q 'send-keys -t =staticdatagen:' '$TMUX_LOG'" "and nothing is typed in it"

test_start "inside_different_tmux_session_switches_client_to_repo_session"
MOCK_SERVER_UP=1 MOCK_SESSIONS="xml" MOCK_CURRENT_SESSION="xml" \
  DOT_AGENT_FORCE_TTY=1 TMUX="/tmp/tmux-501/default,123,0" \
  run_helper "$SANDBOX/code/.dotfiles" codex
assert_equals "0" "$RC" "exits 0"
assert_contains "tmux new-session -d -s OAI-dotfiles -c" "$(cat "$TMUX_LOG")" "strips leading dot from .dotfiles repo name"
assert_contains "tmux switch-client -t =OAI-dotfiles:" "$(cat "$TMUX_LOG")" "switches client from xml to dotfiles"

test_start "outside_git_repo_uses_sanitized_cwd_name"
MOCK_SERVER_UP=1 MOCK_SESSIONS="" \
  DOT_AGENT_FORCE_TTY=1 TMUX="" \
  run_helper "$SANDBOX/plain/my.dir" gemini
assert_equals "0" "$RC" "exits 0"
assert_contains "tmux new-session -d -s GEM-my-dir -c" "$(cat "$TMUX_LOG")" "the folder names it outside git"

test_start "passthrough_on_non_tty_subcommands_and_info_flags"
MOCK_SERVER_UP=1 MOCK_SESSIONS="" \
  DOT_AGENT_FORCE_TTY=0 TMUX="" \
  run_helper "$SANDBOX/code/staticdatagen" agy
assert_equals "agy:" "$(cat "$AGENT_LOG")" "non-TTY stdin/stdout bypasses tmux"
assert_equals "" "$(cat "$TMUX_LOG")" "no tmux call on non-TTY"

DOT_AGENT_FORCE_TTY=1 TMUX="" run_helper "$SANDBOX/code/staticdatagen" agy --help
assert_equals "agy:--help" "$(cat "$AGENT_LOG")" "--help bypasses tmux"

DOT_AGENT_FORCE_TTY=1 TMUX="" run_helper "$SANDBOX/code/staticdatagen" agy mcp list
assert_equals "agy:mcp list" "$(cat "$AGENT_LOG")" "agy subcommand bypasses tmux"

DOT_AGENT_FORCE_TTY=1 TMUX="" run_helper "$SANDBOX/code/staticdatagen" claude --print "hi"
assert_equals "claude:--print hi" "$(cat "$AGENT_LOG")" "claude --print bypasses tmux"

DOT_AGENT_FORCE_TTY=1 TMUX="" run_helper "$SANDBOX/code/staticdatagen" codex exec "task"
assert_equals "codex:exec task" "$(cat "$AGENT_LOG")" "codex exec bypasses tmux"

DOT_AGENT_FORCE_TTY=1 TMUX="" run_helper "$SANDBOX/code/staticdatagen" claude doctor
assert_equals "claude:doctor" "$(cat "$AGENT_LOG")" "claude doctor subcommand bypasses tmux"

DOT_AGENT_FORCE_TTY=1 TMUX="" run_helper "$SANDBOX/code/staticdatagen" gemini mcp
assert_equals "gemini:mcp" "$(cat "$AGENT_LOG")" "gemini mcp subcommand bypasses tmux"

DOT_AGENT_FORCE_TTY=1 TMUX="" run_helper "$SANDBOX/code/staticdatagen" ollama list
assert_equals "ollama:list|" "$(cat "$AGENT_LOG")|$(cat "$TMUX_LOG")" "a command of ollama needs no session"
DOT_AGENT_FORCE_TTY=1 TMUX="" run_helper "$SANDBOX/code/staticdatagen" ollama
assert_equals "ollama:|" "$(cat "$AGENT_LOG")|$(cat "$TMUX_LOG")" "nor does its menu"
MOCK_SESSIONS="" DOT_AGENT_FORCE_TTY=1 TMUX="" run_helper "$SANDBOX/code/staticdatagen" ollama run m
assert_contains "new-session" "$(cat "$TMUX_LOG")" "its chat has one"

DOT_AGENT_FORCE_TTY=1 DOT_AGENT_NO_TMUX=1 TMUX="" run_helper "$SANDBOX/code/staticdatagen" agy
assert_equals "agy:" "$(cat "$AGENT_LOG")" "DOT_AGENT_NO_TMUX=1 bypasses tmux"

test_start "positional_prompt_enters_interactive_session_and_keeps_default_flags"
MOCK_SERVER_UP=1 MOCK_SESSIONS="CLA-staticdata" MOCK_CURRENT_SESSION="CLA-staticdata" \
  DOT_AGENT_FORCE_TTY=1 TMUX="/tmp/tmux-501/default,123,0" \
  run_helper "$SANDBOX/code/staticdatagen" claude "explain parser"
assert_equals "claude:--name CLA-staticdata --remote-control CLA-staticdata explain parser" "$(cat "$AGENT_LOG")" "positional prompt still receives default claude flags"

test_start "continuum_restore_waits_for_restore_process_only_when_enabled"
cat >"$SANDBOX/bin/pgrep" <<'EOF'
#!/usr/bin/env bash
count=0
[[ -f "$PGREP_LOG" ]] && count="$(wc -l <"$PGREP_LOG" | tr -d ' ')"
printf 'call\n' >>"$PGREP_LOG"
[[ "$count" -lt 1 ]]
EOF
chmod +x "$SANDBOX/bin/pgrep"
PGREP_LOG="$SANDBOX/pgrep.log"
: >"$PGREP_LOG"
PGREP_LOG="$PGREP_LOG" MOCK_SERVER_UP=0 MOCK_SESSIONS="" MOCK_CONTINUUM="on" \
  DOT_AGENT_FORCE_TTY=1 TMUX="" \
  AGENT_LOG="$SANDBOX/agent.log" TMUX_LOG="$SANDBOX/tmux.log" \
  bash -c "cd '$SANDBOX/code/staticdatagen' && PATH='$SANDBOX/bin:/usr/bin:/bin' DOT_AGENT_CONTINUUM_WAIT=0.01 bash '$SESSION_BIN' agy" >/dev/null 2>&1
assert_equals "2" "$(wc -l <"$PGREP_LOG" | tr -d ' ')" "polls pgrep until continuum restore finishes when @continuum-restore is on"

: >"$PGREP_LOG"
PGREP_LOG="$PGREP_LOG" MOCK_SERVER_UP=0 MOCK_SESSIONS="" MOCK_CONTINUUM="off" \
  DOT_AGENT_FORCE_TTY=1 TMUX="" \
  AGENT_LOG="$SANDBOX/agent.log" TMUX_LOG="$SANDBOX/tmux.log" \
  bash -c "cd '$SANDBOX/code/staticdatagen' && PATH='$SANDBOX/bin:/usr/bin:/bin' DOT_AGENT_CONTINUUM_WAIT=0.01 bash '$SESSION_BIN' agy" >/dev/null 2>&1
assert_equals "0" "$(wc -l <"$PGREP_LOG" | tr -d ' ')" "skips pgrep polling when @continuum-restore is off"
rm -f "$SANDBOX/bin/pgrep"

test_start "does_not_duplicate_explicit_user_flags"
MOCK_SERVER_UP=1 MOCK_SESSIONS="CLA-staticdata" MOCK_CURRENT_SESSION="CLA-staticdata" \
  DOT_AGENT_FORCE_TTY=1 TMUX="/tmp/tmux-501/default,123,0" \
  run_helper "$SANDBOX/code/staticdatagen" claude --name custom --remote-control custom
assert_equals "claude:--name custom --remote-control custom" "$(cat "$AGENT_LOG")" "preserves user --name and --remote-control"

test_start "zsh_rc_fragment_syntax_and_interactive_wrappers"
if command -v zsh >/dev/null 2>&1; then
  zsh -n "$ZSH_FRAGMENT"
  assert_equals "0" "$?" "46-agent-session.zsh has valid zsh syntax"
  ln -sf "$SESSION_BIN" "$SANDBOX/bin/dot-agent-session"
  : >"$SANDBOX/tmux.log"
  MOCK_SERVER_UP=1 MOCK_SESSIONS="" DOT_AGENT_FORCE_TTY=1 TMUX="" \
    TMUX_LOG="$SANDBOX/tmux.log" DOT_AGENT_CONTINUUM_WAIT=0 \
    PATH="$SANDBOX/bin:/usr/bin:/bin" \
    zsh -f -i -c "cd '$SANDBOX/code/staticdatagen' && source '$ZSH_FRAGMENT' && agy" >/dev/null 2>&1
  assert_contains "tmux new-session -d -s AGY-staticdata" "$(cat "$SANDBOX/tmux.log")" "interactive zsh wrapper routes agy through dot-agent-session"
fi

test_start "fish_conf_fragment_syntax_and_interactive_wrappers"
if FISH_BIN="$(command -v fish)"; then
  fish -n "$FISH_FRAGMENT"
  assert_equals "0" "$?" "46-agent-session.fish has valid fish syntax"
  # fish by its path: the PATH below has no /opt/homebrew/bin, where macOS keeps it.
  ln -sf "$SESSION_BIN" "$SANDBOX/bin/dot-agent-session"
  : >"$SANDBOX/tmux.log"
  MOCK_SERVER_UP=1 MOCK_SESSIONS="" DOT_AGENT_FORCE_TTY=1 TMUX="" \
    TMUX_LOG="$SANDBOX/tmux.log" DOT_AGENT_CONTINUUM_WAIT=0 \
    PATH="$SANDBOX/bin:/usr/bin:/bin" \
    "$FISH_BIN" --no-config -i -c "cd '$SANDBOX/code/staticdatagen'; and source '$FISH_FRAGMENT'; and agy" >/dev/null 2>&1
  assert_contains "tmux new-session -d -s AGY-staticdata" "$(cat "$SANDBOX/tmux.log")" "interactive fish wrapper routes agy through dot-agent-session"
fi

test_start "new_session_cds_when_tmux_server_cwd_was_deleted"
if command -v tmux >/dev/null 2>&1; then
  gone="$SANDBOX/gone"
  repo="$SANDBOX/code/my repo"
  real_bin="$SANDBOX/real-bin"
  # A Mac's own temporary folder is too long for the name of a socket.
  tmux_tmp="$(mktemp -d /tmp/das.XXXXXX)"
  mkdir -p "$gone" "$repo" "$real_bin"
  git -C "$repo" init -q
  printf '#!/bin/sh\npwd >"%s/agent.pwd"\n' "$SANDBOX" >"$real_bin/codex"
  chmod +x "$real_bin/codex"
  printf 'set -g default-shell /bin/sh\nset -g default-command "exec sh"\n' >"$SANDBOX/deleted-cwd.tmux.conf"
  (
    unset TMUX TMUX_PANE
    export TMUX_TMPDIR="$tmux_tmp"
    cd "$gone" && tmux -f "$SANDBOX/deleted-cwd.tmux.conf" new-session -d -s anchor "sleep 30"
    cd "$SANDBOX" && rmdir "$gone"
    cd "$repo" && PATH="$real_bin:$PATH" DOT_AGENT_FORCE_TTY=1 DOT_AGENT_CONTINUUM_WAIT=0 \
      bash "$SESSION_BIN" codex </dev/null >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
      [[ -s "$SANDBOX/agent.pwd" ]] && break
      sleep 0.1
    done
    tmux kill-server 2>/dev/null || true
  )
  rm -rf "${tmux_tmp:?}"
  assert_equals "$(cd "$repo" && pwd -P)" "$(cat "$SANDBOX/agent.pwd" 2>/dev/null || true)" \
    "starts the agent in the repository even when the tmux server cwd is gone"
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

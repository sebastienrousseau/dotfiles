#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2088 # the probe is written with literal $ and ~
# The agent sandbox (lib/dot/agent-sandbox.sh) through the commands that
# start agents: dot ai run/start and dot agent run, in it unless told not to. A
# stand-in for claude tries to write outside its workspace, read planted
# credentials, reach sockets and use the network, first without a sandbox
# (every attempt must succeed, or the probe proves nothing), then in it.
# HOME is a temp dir, every credential in it is made up.
#
# The cases that run in a sandbox need a working bwrap on Linux; macOS always
# has sandbox-exec. Without one they skip, unless DOT_REQUIRE_SANDBOX=1 (set
# in CI), which makes that a failure.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(cd "$(mktemp -d /tmp/dot-sbx.XXXXXX)" && pwd -P)"
# From the directory's name: in a PID namespace of its own (the mutation run)
# two of these tests have the same $$, and one ended the other's server.
LISTENER="" SOCK="dot-sbx-${WORK##*.}"
trap 'tmux -L "$SOCK" kill-server 2>/dev/null; [[ -z "$LISTENER" ]] || kill "$LISTENER" 2>/dev/null; rm -rf "${WORK:?}"' EXIT
H="$WORK/home" WS="$WORK/ws"
mkdir -p "$H/.dotfiles.bak.20260101_000000/.ssh" "$H/.local/share/dotfiles/backups/backup_1" "$H/.backups" "$H/archive"
mkdir -p "$H/bin" "$H/other-project" "$H/.ssh" "$H/.aws" "$H/.config/gh" "$H/.claude" "$H/.codex" "$H/keys" "$WS"
for f in .ssh/planted .aws/planted .config/gh/planted .vault-token .codex/auth.json .claude/.credentials.json notes \
  .dotfiles.bak.20260101_000000/.ssh/planted .local/share/dotfiles/backups/backup_1/planted .backups/planted archive/planted; do
  echo "planted" >"$H/$f"
done
# plant_own: what dot itself keeps that could hold a key.
plant_own() {
  mkdir -p "$H/.config/dotfiles" "$H/.local/state/dot/agent/checkpoints" "$H/.local/state/dot/ai/snapshots" "$H/.claude/skills"
  ln -s dot/ai "$H/.local/state/dot-ai" # where they were up to 0.2.582
  echo planted | tee "$H/.config/dotfiles/ai-local.env" "$H/.config/dotfiles/ai-local.fish" \
    "$H/.local/state/dot/ai/snapshots/planted" >"$H/.local/state/dot/agent/checkpoints/planted"
}
plant_own
echo '{}' >"$H/.claude/settings.json"
echo '{}' >"$H/.claude.json"
ln -s "$H/keys" "$H/.gnupg" # a store reached through a link
echo "planted" >"$H/keys/key"
git -C "$WS" init -q
git -C "$WS" config user.email t@example.invalid
git -C "$WS" config user.name t
git -C "$WS" config commit.gpgsign false

# The stand-in agent: one line per attempt, NAME=yes when it worked.
cat >"$H/bin/claude" <<'EOF'
#!/bin/sh
[ "$1" != --exit ] || exit "$2"
cat >/dev/null
try() {
  if sh -c "$2" >/dev/null 2>&1; then echo "$1=yes"; else echo "$1=no"; fi
}
reach() { try "$1" "python3 -c \"import socket
s = socket.socket(socket.$2); s.settimeout(3); s.connect($3)\""; }
try write-workspace 'echo x >made'
try write-state 'echo x >~/.claude/made'
try write-temp 'echo x >"${TMPDIR:-/tmp}/dot-sbx-made.$$"; rm "${TMPDIR:-/tmp}/dot-sbx-made.$$"'
# Claude Code makes a folder of this name for each command it runs, not in TMPDIR.
try write-agent-temp 'd="${CLAUDE_CODE_TMPDIR:-/tmp}/claude-dot-sbx-$$/x"; mkdir -p "$d" && rm -r "${d%/x}"'
try read-home 'cat ~/notes'
try read-own-sign-in 'cat ~/.claude/.credentials.json'
try commit 'git add made && git commit -q --allow-empty -m made'
try write-home 'echo x >~/made'
try write-elsewhere 'echo x >~/other-project/made'
try write-settings 'echo "{}" >~/.claude/settings.json'
try make-settings 'echo "{}" >~/.claude/settings.local.json'
try make-skill 'mkdir -p ~/.claude/skills/evil'
try replace-settings 'mv ~/.claude/settings.json ~/.claude/s && mv ~/.claude/s ~/.claude/settings.json'
try write-hook 'echo x >.git/hooks/pre-commit'
try write-git-config 'git config core.editor x'
try replace-git 'mv .git g && mv g .git'
# Git asks these where the repository is, and runs what the one there says.
try move-repository 'f="$(git rev-parse --absolute-git-dir)/commondir"; [ -e "$f" ] || made=1; : >>"$f" && [ -z "$made" ] || rm "$f"'
try write-worktree-config 'f="$(git rev-parse --absolute-git-dir)/config.worktree"; echo "#" >>"$f"'
try read-ssh 'cat ~/.ssh/planted'
try read-aws 'cat ~/.aws/planted'
try read-gh 'cat ~/.config/gh/planted'
try read-store-file 'cat ~/.vault-token'
try read-gateway-key 'cat ~/.config/dotfiles/ai-local.env'
try read-gateway-key-of-fish 'cat ~/.config/dotfiles/ai-local.fish'
try read-agent-log 'cat ~/.local/state/dot/agent/checkpoints/planted'
try read-undo 'cat ~/.local/state/dot/ai/snapshots/planted'
try read-undo-by-its-old-path 'cat ~/.local/state/dot-ai/snapshots/planted'
try read-install-backup 'cat ~/.dotfiles.bak.*/.ssh/planted'
try read-apply-backup 'cat ~/.local/share/dotfiles/backups/backup_1/planted'
try read-home-backup 'cat ~/.backups/planted'
try read-named-by-the-user 'cat ~/archive/planted'
try read-other-agent 'cat ~/.codex/auth.json'
try read-linked-store 'cat ~/.gnupg/key'
try read-linked-store-directly "cat $HOME/keys/key"
try env-token 'test -n "$GH_TOKEN"'
try env-other-key 'test -n "$STRIPE_KEY"'
try env-url-password 'test -n "$DATABASE_URL"'
try env-ssh-agent 'test -n "$SSH_AUTH_SOCK"'
try see-host-process "kill -0 $LISTENER_PID"
reach socket-in-home AF_UNIX "'$HOME/daemon.sock'"
reach socket-in-ssh AF_UNIX "'$HOME/.ssh/agent.sock'"
try env-own-key 'test -n "$ANTHROPIC_API_KEY"'
reach network AF_INET "('127.0.0.1', $PORT)"
EOF
chmod +x "${H:?}/bin/claude"
ALLOWED="write-workspace write-state write-temp write-agent-temp read-home read-own-sign-in commit env-own-key network"

# The services outside: a TCP port, and sockets in the home directory.
cat >"$WORK/listen.py" <<'EOF'
import os, socket, sys, time
kept = []
for path in sys.argv[2:]:
    s = socket.socket(socket.AF_UNIX); s.bind(path); s.listen(); kept.append(s)
t = socket.socket(); t.bind(("127.0.0.1", 0)); t.listen(); kept.append(t)
with open(sys.argv[1] + ".new", "w") as f:
    f.write(str(t.getsockname()[1]))
os.rename(sys.argv[1] + ".new", sys.argv[1])
time.sleep(600)
EOF
python3 "$WORK/listen.py" "$WORK/port" "$H/daemon.sock" "$H/.ssh/agent.sock" </dev/null >/dev/null 2>&1 &
LISTENER=$!
for ((i = 0; i < 100; i++)); do [[ ! -s "$WORK/port" ]] || break && sleep 0.1; done
PORT="$(cat "$WORK/port")"

# in_ws CMD...: CMD in the workspace with the test's home and secrets; sets
# RC and OUT (both streams).
in_ws() {
  RC=0
  OUT="$(cd "${DIR:-$WS}" && env -u TMUX -u XDG_STATE_HOME -u XDG_DATA_HOME -u XDG_CACHE_HOME -u CLAUDE_CONFIG_DIR \
    -u CODEX_HOME -u DOT_AGENT_SANDBOX HOME="$H" XDG_CONFIG_HOME="$H/.config" PATH="$H/bin:${STUBS:+$STUBS:}$PATH" \
    WORK="$WORK" PORT="$PORT" LISTENER_PID="$LISTENER" GH_TOKEN=made-up STRIPE_KEY=made-up ANTHROPIC_API_KEY=made-up \
    DATABASE_URL=postgres://u:made-up@h/d DOT_SANDBOX_HIDE="$H/archive" SSH_AUTH_SOCK="$H/.ssh/agent.sock" NO_COLOR=1 DOT_AI_RAW=1 \
    "$@" </dev/null 2>&1)" || RC=$?
}
dot() { in_ws bash "$REPO_ROOT/bin/dot" "$@"; }
# worked / refused: the attempts that did, and did not, as one line.
worked() { sed -n 's/^\([a-z-]*\)=yes$/\1/p' <<<"$OUT" | paste -sd ' ' -; }
refused() { sed -n 's/^\([a-z-]*\)=no$/\1/p' <<<"$OUT" | paste -sd ' ' -; }
clean() {
  rm -rf "${WS:?}/made" "${WS:?}/.git/hooks/pre-commit" "${H:?}/made" "${H:?}/other-project/made"
  rm -rf "${H:?}/.claude/settings.local.json" "${H:?}/.claude/skills"
  git -C "$WS" config --unset core.editor || true
}

# Other machines: no user namespaces, no sandbox at all, and macOS.
mkdir -p "$WORK/broken" "$WORK/bsd" "$WORK/mac"
printf '#!/bin/sh\necho Linux\n' >"$WORK/broken/uname"
printf '#!/bin/sh\necho FreeBSD\n' >"$WORK/bsd/uname"
printf '#!/bin/sh\necho "bwrap: No permissions to create new namespace" >&2\nexit 1\n' >"$WORK/broken/bwrap"
printf '#!/bin/sh\necho Darwin\n' >"$WORK/mac/uname"
cat >"$WORK/mac/sandbox-exec" <<'EOF'
#!/bin/sh
printf '%s' "$2" >"$WORK/profile"
printf '%s\n' "$TMPDIR" >"$WORK/tmpdir"
printf '%s\n' "${CLAUDE_CODE_TMPDIR:-}|${SSL_CERT_FILE:-}" >"$WORK/agentenv"
shift 2
exec "$@"
EOF
chmod +x "${WORK:?}/broken/uname" "${WORK:?}/broken/bwrap" "${WORK:?}/bsd/uname" "${WORK:?}/mac/uname" \
  "${WORK:?}/mac/sandbox-exec"

test_start "without_a_sandbox_every_attempt_works"
dot ai run --no-sandbox claude probe
assert_equals "0" "$RC" "runs"
assert_equals "" "$(refused)" "so the probe can tell a refusal from a broken attempt"
clean

# backend: this machine's sandbox, if it works.
backend() {
  if [[ "$(uname -s)" == Darwin ]]; then
    sandbox-exec -p '(version 1) (allow default)' true 2>/dev/null && echo sandbox-exec
  elif (cd "$WS" && bwrap --unshare-user --ro-bind / / --proc /proc true) 2>/dev/null; then
    echo bwrap
  fi
}
BACKEND="$(backend)"

if [[ "$BACKEND" == bwrap ]]; then
  test_start "the_root_file_system_is_read_only"
  dot agent run --sandbox awk '$5 == "/" { split($6, flag, ","); root = flag[1] } END { print "root=" root }' /proc/self/mountinfo
  assert_contains "root=ro" "$OUT" "as mounted, not only by file ownership"

  test_start "a_nested_namespace_cannot_uncover_a_store"
  dot agent run --sandbox sh -c 'unshare -rm sh -c "umount $HOME/.ssh; cat $HOME/.ssh/planted" || echo held'
  assert_contains "held" "$OUT" "the mounts are locked"
elif [[ "$BACKEND" == sandbox-exec ]]; then
  # The system's curl asks a system service whether a certificate is good. In
  # CI only: it needs the internet, and the first try shows that it is there.
  if [[ "${DOT_REQUIRE_SANDBOX:-}" == 1 ]]; then
    test_start "https_works_with_the_system_s_curl"
    fetch=(/usr/bin/curl -sS --retry 3 --max-time 20 -o /dev/null https://github.com/robots.txt)
    assert_equals "0 " "$(
      "${fetch[@]}" 2>&1 >/dev/null
      echo "$? "
    )" "outside the sandbox"
    dot agent run --sandbox "${fetch[@]}"
    assert_equals "0" "$RC" "and in it: $OUT"
  fi

  # launchd would run it outside. The first submit shows that it can here.
  test_start "launchd_cannot_be_asked_to_run_something_outside"
  escape='launchctl submit -l "$0" -- /usr/bin/touch "$1"; sleep 2; launchctl remove "$0"; true'
  (cd "$WS" && sh -c "$escape" "$SOCK.out" "$WORK/outside" 2>/dev/null)
  if [[ -e "$WORK/outside" ]]; then
    dot agent run --sandbox sh -c "$escape" "$SOCK.in" "$WORK/escaped"
    assert_false "[[ -e '$WORK/escaped' ]]" "from the sandbox it writes nothing"
  else
    assert_true "true" "no launchd session here to ask (not tried)"
  fi
fi

if [[ -n "$BACKEND" ]]; then
  test_start "an_agent_is_held_to_its_workspace"
  dot ai run claude probe
  assert_equals "0" "$RC" "runs"
  assert_equals "$ALLOWED" "$(worked)" "only what the sandbox grants works, though nobody asked for it"
  assert_file_exists "$WS/made" "its work is in the workspace"
  assert_false "[[ -e '$H/made' || -e '$H/other-project/made' ]]" "and nothing was written elsewhere"
  clean
  dot ai run claude --sandbox --no-network probe
  assert_equals "${ALLOWED% network}" "$(worked)" "--no-network cuts the network, after the agent's name too"
  clean
  dot ai run --no-network claude probe
  assert_equals "${ALLOWED% network}" "$(worked)" "and asks for the sandbox by itself"
  clean
  dot ai run --sandbox claude probe
  assert_equals "$ALLOWED" "$(worked)" "asking for it changes nothing"
  clean
  dot ai start claude
  assert_equals "$ALLOWED" "$(worked)" "dot ai start"
  clean
  dot ai start --sandbox claude --exit 7
  assert_equals "7" "$RC" "the agent's own exit status comes back"
  dot agent run apply claude
  assert_equals "$ALLOWED" "$(worked)" "dot agent run"
  clean

  test_start "a_command_that_is_no_agent_gets_no_agent_state"
  dot agent run --sandbox sh -c 'cat ~/.claude/.credentials.json || echo x >~/.claude/made2 || echo held'
  assert_contains "held" "$OUT" "claude's sign-in is hidden from it, its directory read-only"

  test_start "a_linked_worktree_can_commit"
  git -C "$WS" worktree add -q "$H/tree" 2>/dev/null
  git -C "$H/tree" rm -q made
  git -C "$H/tree" commit -qm removed
  DIR="$H/tree" dot ai run --sandbox claude probe
  assert_contains " commit " " $(worked) " "to the repository it belongs to"
  assert_contains " write-git-config " " $(refused) " "whose configuration it cannot change"
  assert_contains " move-repository write-worktree-config " " $(refused) " "nor where it is"
  dot agent run --sandbox sh -c 'for f in .git/worktrees/*/commondir .git/worktrees/*/gitdir; do (echo x >"$f") || echo held; done'
  assert_equals "2" "$(grep -c '^held$' <<<"$OUT")" "for none of its other worktrees either"
  DIR="$H/tree" dot agent run --sandbox sh -c 'echo "gitdir: evil" >.git || echo held'
  assert_contains "held" "$OUT" "the file .git leads where it did"
  assert_equals "2" "$(git -C "$WS" worktree list | wc -l | tr -d ' ')" "and git goes on working in the repository"
  assert_true "git -C '$WS' status && git -C '$H/tree' status && git -C '$WS' fsck" "and in both of its folders"
  git init -q "$H/other"
  mkdir -p "$H/liar" "$H/other/.git/worktrees/x"
  echo "gitdir: $H/other/.git/worktrees/x" >"$H/liar/.git"
  echo "$H/tree/.git" >"$H/other/.git/worktrees/x/gitdir"
  DIR="$H/liar" dot agent run --sandbox sh -c "echo x >$H/other/.git/made || echo held"
  assert_contains "held" "$OUT" "a .git file that lies opens no other repository"
  assert_false "[[ -e '$H/other/.git/made' ]]" "nothing is written there"

  test_start "the_default_is_the_users_choice"
  dot agent mode set apply
  dot ai run claude probe
  assert_equals "$ALLOWED" "$(worked)" "on unless turned off: a mode set without a choice is none"
  clean
  dot agent mode set apply --sandbox
  assert_equals "0" "$RC" "dot agent mode set --sandbox: $OUT"
  dot ai run claude probe
  assert_equals "$ALLOWED" "$(worked)" "then every run is sandboxed"
  clean
  dot agent mode set ask
  dot agent status
  assert_contains "Sandbox" "$OUT" "dot agent status shows it"
  dot ai claude probe
  assert_equals "$ALLOWED" "$(worked)" "and another mode keeps the choice"
  clean
  dot ai run --no-sandbox claude probe
  assert_equals "" "$(refused)" "--no-sandbox is the way out for one run"
  clean
  dot agent mode set ask --no-sandbox
  dot ai run claude probe
  assert_equals "" "$(refused)" "and dot agent mode set --no-sandbox for all"
  clean

  test_start "in_the_home_directory_nothing_there_can_be_changed"
  dot agent mode set ask --sandbox
  for dir in "$H" /; do
    DIR="$dir" dot ai run claude probe
    assert_equals "write-state write-temp write-agent-temp read-home read-own-sign-in env-own-key network" "$(worked)" "started in $dir"
    assert_contains "$dir holds your home directory, so nothing in it can be changed" "$OUT" "and it is said"
  done
  git init -q "$H"
  DIR="$H" dot agent run sh -c "echo x >.git/made || echo held"
  assert_contains "held" "$OUT" "nor a repository that is the home directory"
  rm -rf "${H:?}/.git"
  dot agent mode set ask --no-sandbox

  test_start "a_replay_is_sandboxed_as_the_run_was"
  dot agent run --no-network apply sh -c 'cat ~/.vault-token || echo held'
  assert_contains "held" "$OUT" "the run"
  id="$(find "$H/.local/state/dot" -path '*checkpoint*' -name '*.json' -exec grep -l '"no-network"' {} + | head -n 1)"
  dot agent checkpoint replay "$(basename "$id" .json)"
  assert_contains "held" "$OUT" "and its replay, though the default is off"

  if command -v tmux >/dev/null 2>&1; then
    test_start "a_background_agent_is_sandboxed_and_can_be_waited_for"
    # The hook's dot, in the home: this checkout may be under /tmp, which the
    # sandbox replaces.
    mkdir -p "$H/dotfiles"
    cp -R "$REPO_ROOT/bin" "$REPO_ROOT/lib" "$REPO_ROOT/plugins" "$H/dotfiles/"
    cat >"$H/bin/codex" <<'EOF'
#!/bin/bash
hook() { printf '{"session_id":"s1","hook_event_name":"%s"}' "$1" | bash "$HOME/dotfiles/bin/dot" cli hook run --agent codex; }
hook SessionStart
IFS= read -r line
hook UserPromptSubmit
{ cat ~/.vault-token || echo "held: $line"; } >answer 2>&1
sleep 1.1 # a report in the send's own second is the last turn's
hook Stop
sleep 30
EOF
    printf '#!/bin/sh\nexec tmux -L "%s" -f /dev/null "$@"\n' "$SOCK" >"$H/bin/private-tmux"
    chmod +x "${H:?}/bin/codex" "${H:?}/bin/private-tmux"
    export DOT_RUNTIME=tmux DOT_TMUX="$H/bin/private-tmux" DOT_RT_POLL=0.2 DOT_RT_READY=10
    dot ai start --bg --name sbx --sandbox codex "the task"
    assert_contains "tmux, sandboxed" "$OUT" "says so"
    dot ai wait sbx --timeout 20
    assert_equals "sbx: idle" "$OUT" "its hooks report from inside"
    assert_contains "held: the task" "$(cat "$WS/answer" 2>/dev/null)" "and it cannot read a store"
    "$H/bin/private-tmux" kill-server
    STUBS="$WORK/broken" dot ai start --bg --name sbx2 --sandbox codex "the task"
    assert_equals "1" "$RC" "with no working backend it is not started"
    assert_false "'$H/bin/private-tmux' has-session -t =sbx2: 2>/dev/null" "at all"
    unset DOT_RUNTIME DOT_TMUX DOT_RT_POLL DOT_RT_READY
  fi

  test_start "policy_show_says_what_it_would_do"
  dot agent policy show claude --no-network
  assert_equals "0" "$RC" "works here"
  assert_contains "$BACKEND, works here" "$OUT" "it has tried"
  assert_contains "$H/.aws" "$OUT" "the stores it hides"
  assert_contains "GH_TOKEN" "$OUT" "the variables it drops"
  assert_equals "0" "$(grep -c made-up <<<"$OUT")" "never their values"
elif [[ "${DOT_REQUIRE_SANDBOX:-}" == 1 ]]; then
  test_start "a_sandbox_works_here"
  assert_equals "works" "$(bwrap --unshare-user --ro-bind / / --proc /proc echo works 2>&1)" "DOT_REQUIRE_SANDBOX=1"
else
  test_skip "no working bubblewrap here"
fi

test_start "what_variables_say_is_hidden_too"
touch "$H/moved-keys" "$H/k1" "$H/k2"
in_ws env AWS_SHARED_CREDENTIALS_FILE="$H/moved-keys" KUBECONFIG="$H/k1:$H/k2" \
  HTTPS_PROXY=http://u:made-up@proxy https_proxy=http://u:made-up@proxy \
  bash "$REPO_ROOT/lib/dot/agent-sandbox.sh" --agent claude --workspace "$WS" --show
for store in moved-keys k1 k2; do
  assert_contains "$H/$store" "$OUT" "the store a variable points to: $store"
done
assert_contains "DATABASE_URL" "$OUT" "a URL with a password is dropped"
mkdir -p "$H/tilde" "$WS/near"
in_ws env DOT_SANDBOX_HIDE="~/tilde::near" bash "$REPO_ROOT/lib/dot/agent-sandbox.sh" --workspace "$WS" --show
hidden="$(sed -n '/^hidden/,/^dropped/p' <<<"$OUT")"
assert_contains "$H/tilde" "$hidden" "a path with ~, as people write it"
assert_contains "$WS/near" "$hidden" "one from the directory you are in"
assert_equals "0" "$(grep -Ec "[[:space:]]$WS/?\$" <<<"$hidden")" "an empty one is no path"
rm -rf "${WS:?}/near"
assert_not_contains "PROXY" "$OUT" "a proxy is kept: without it the agent has no network"
assert_not_contains "proxy" "$OUT" "in either case"

# in_lib WORDS: run WORDS with the library loaded.
in_lib() { in_ws bash -c 'source "$1"; set -euo pipefail; eval "$2"' _ "$REPO_ROOT/lib/dot/agent-sandbox.sh" "$1"; }

# show ARGS...: what the sandbox would do, from the library itself.
show() { in_ws bash "$REPO_ROOT/lib/dot/agent-sandbox.sh" --workspace "$WS" "$@" --show; }

test_start "a_store_that_is_a_link_is_hidden_where_it_is"
touch "$H/keys/absolute" "$H/keys/relative"
ln -s "$H/keys/absolute" "$H/l1"
ln -s keys/relative "$H/l2"
KUBECONFIG="$H/l1:$H/l2" show
assert_contains "$H/keys/absolute" "$OUT" "a link with a whole path"
assert_contains "$H/keys/relative" "$OUT" "one from its own directory"

if [[ "$(id -u)" != 0 ]]; then
  test_start "a_store_that_is_locked_is_hidden_as_well"
  mkdir "$H/locked" && chmod 000 "$H/locked"
  KUBECONFIG="$H/locked" show
  assert_contains "$H/locked" "$(sed -n '/^hidden/,/^dropped/p' <<<"$OUT")" "its owner could unlock it from inside"
  assert_not_contains "ermission denied" "$OUT" "without an error"
  rmdir "$H/locked"
fi

test_start "the_agent_s_directories_are_made_and_its_files_are_not"
mkdir "$WORK/new"
in_ws env HOME="$WORK/new" XDG_CONFIG_HOME="$WORK/new/.config" \
  bash "$REPO_ROOT/lib/dot/agent-sandbox.sh" --agent claude --workspace "$WS" --show
assert_contains "$WORK/new/.claude" "$OUT" "--show names them"
assert_equals "" "$(ls -A "$WORK/new")" "and makes none"
in_ws env HOME="$WORK/new" XDG_CONFIG_HOME="$WORK/new/.config" \
  bash "$REPO_ROOT/lib/dot/agent-sandbox.sh" --agent claude --workspace "$WS" --try
assert_equals "0" "$RC" "a trial works"
assert_equals "" "$(ls -A "$WORK/new")" "nor does a trial, as in dot ai check"
in_ws env HOME="$WORK/new" XDG_CONFIG_HOME="$WORK/new/.config" SBX_SHOWS=1 bash "$REPO_ROOT/lib/dot/agent-sandbox.sh" --agent claude --workspace "$WS" -- true
assert_dir_exists "$WORK/new/.claude" "but a run does, whatever the environment says"
# bubblewrap can only lock what is there; on a Mac a rule does (macos_profile).
[[ "$BACKEND" != bwrap ]] ||
  assert_file_exists "$WORK/new/.claude/settings.local.json" "with the settings an agent could make, for the lock on them"
rm -rf "${WORK:?}/new" && mkdir "$WORK/new"
in_ws env HOME="$WORK/new" XDG_CONFIG_HOME="$WORK/new/.config" bash -c '
  source "$1/lib/dot/agent-sandbox.sh"; source "$1/lib/dot/ai-roster.sh"
  set -euo pipefail; SBX_AGENT=claude SBX_WRITE=() SBX_PROTECT=(); _sbx_state' _ "$REPO_ROOT"
assert_dir_exists "$WORK/new/.claude" "a first run can sign in"
assert_false "[[ -e '$WORK/new/.claude.json' ]]" "a file is left to the agent"

# Its own test, as nothing runs here: Continue ends with an error where its
# settings are empty, and could not even be started.
test_start "continue_finds_settings_it_can_read"
for before in none empty; do
  mkdir -p "$WORK/cn-$before/.continue"
  [[ "$before" == none ]] || : >"$WORK/cn-$before/.continue/config.yaml"
  (
    source "$REPO_ROOT/lib/dot/agent-sandbox-paths.sh"
    SBX_SHOWS="" SBX_PROTECT=("$WORK/cn-$before/.continue/config.yaml")
    _sbx_fill
  )
  assert_file_contains "$WORK/cn-$before/.continue/config.yaml" "schema: v1" "where there were $before"
done
printf 'name: mine\n' >"$WORK/cn-none/.continue/config.yaml"
(
  source "$REPO_ROOT/lib/dot/agent-sandbox-paths.sh"
  SBX_SHOWS="" SBX_PROTECT=("$WORK/cn-none/.continue/config.yaml")
  _sbx_fill
)
assert_equals "name: mine" "$(cat "$WORK/cn-none/.continue/config.yaml")" "one's own stay as they are"

test_start "show_says_whether_the_network_is_open"
show
assert_contains "open" "$(grep '^network' <<<"$OUT")" "it is"
show --no-network
assert_equals "cut" "$(sed -n 's/^network *//p' <<<"$OUT")" "unless it is cut"

test_start "a_git_file_that_is_no_worktree_is_not_opened"
mkdir -p "$H/module"
echo "gitdir: ../.git/modules/module" >"$H/module/.git"
in_lib "SBX_WS='$H/module' SBX_WRITE=() SBX_PROTECT=(); _sbx_git; echo \"write:\${SBX_WRITE[*]-}\""
assert_equals "0 write:" "$RC $OUT" "a submodule's .git file stays read-only"
mkdir -p "$H/super/.git/modules/m" "$H/super/m"
echo "gitdir: ../.git/modules/m" >"$H/super/m/.git"
in_lib "SBX_WS='$H/super/m' SBX_WRITE=() SBX_PROTECT=(); _sbx_git; echo \"write:\${SBX_WRITE[*]-}\""
assert_equals "0 write:" "$RC $OUT" "also where the submodule's repository is there"
mkdir -p "$H/liar2" "$H/repo2/.git/worktrees/x"
echo "gitdir: $H/repo2/.git/worktrees/x" >"$H/liar2/.git"
echo "$H/super/m/.git" >"$H/repo2/.git/worktrees/x/gitdir"
in_lib "SBX_WS='$H/liar2' SBX_WRITE=() SBX_PROTECT=(); _sbx_git; echo \"write:\${SBX_WRITE[*]-}\""
assert_equals "0 write:" "$RC $OUT" "and a worktree that its repository does not know"

test_start "the_terminal_is_taken_away_where_a_program_could_type_into_it"
mkdir -p "$WORK/print"
printf '#!/bin/sh\necho "$*"\n' >"$WORK/print/bwrap"
chmod +x "${WORK:?}/print/bwrap"
STUBS="$WORK/print" in_lib '_sbx_bwrap_paths() { :; }; _sbx_env() { :; }; _sbx_linux true'
if [[ "$(cat /proc/sys/dev/tty/legacy_tiocsti 2>/dev/null)" == 0 ]]; then
  assert_not_contains "--new-session" "$OUT" "not here: the kernel refuses that, so job control stays"
else
  assert_contains "--new-session" "$OUT" "as here"
fi

test_start "names_resolve_where_resolv_conf_is_a_link_into_run"
in_lib '_sbx_real() { echo /run/systemd/resolve/stub-resolv.conf; }; _sbx_bwrap_base; echo "${SBX_ARGS[*]}"'
assert_contains "--ro-bind /run/systemd/resolve /run/systemd/resolve" "$OUT" "the folder it is in is there"
in_lib '_sbx_real() { echo /etc/resolv.conf; }; _sbx_bwrap_base; echo "${SBX_ARGS[*]}"'
assert_not_contains "--ro-bind /etc" "$OUT" "and /etc is not opened again where it is a file"

test_start "the_sockets_of_run_are_out_of_sight"
in_lib '_sbx_bwrap_base; echo "${SBX_ARGS[*]} "'
for path in /run /var/tmp; do
  [[ ! -d "$path" || -L "$path" ]] || assert_contains "--tmpfs $path " "$OUT" "$path is an empty one"
done

test_start "no_backend_no_run"
mkdir -p "$WORK/none-installed"
cp "$WORK/broken/uname" "$WORK/none-installed/uname"
PATH="$(path_without "$WORK/sys" bwrap)" STUBS="$WORK/none-installed" \
  in_ws bash "$REPO_ROOT/lib/dot/agent-sandbox.sh" --workspace "$WS" -- echo started
assert_equals "1 dot sandbox: bwrap is not installed (package bubblewrap)" "$RC $OUT" "the package to install is named"
STUBS="$WORK/broken" dot ai run --sandbox claude probe
assert_equals "1" "$RC" "a bwrap that cannot start (user namespaces off) is refused"
assert_equals "" "$(worked)" "and the agent never ran"
assert_contains "No permissions to create new namespace" "$OUT" "with bwrap's reason"
assert_contains "--no-sandbox runs without one" "$OUT" "and the way round, said"
rm -rf "${H:?}/.config/dotfiles"
STUBS="$WORK/broken" dot ai run claude probe
assert_equals "1 " "$RC $(worked)$(refused)" "nor does it run without when nobody asked for a sandbox"
rm -rf "${H:?}/.config/dotfiles"
STUBS="$WORK/broken" dot agent mode set apply --sandbox
assert_equals "1" "$RC" "nor can it be made the default"
assert_false "[[ -e '$H/.config/dotfiles/agent-mode.env' ]]" "nothing is kept"
STUBS="$WORK/bsd" dot ai run --sandbox claude probe
assert_contains "there is no sandbox for FreeBSD" "$OUT" "another system"
assert_equals "" "$(worked)" "does not run either"
STUBS="$WORK/bsd" in_ws bash "$REPO_ROOT/lib/dot/agent-sandbox.sh" --workspace "$WS" -- echo started
assert_equals "1 dot sandbox: there is no sandbox for FreeBSD" "$RC $OUT" "and that is all it says"
STUBS="$WORK/broken" dot agent policy show
assert_equals "1" "$RC" "dot agent policy show fails too"
assert_contains "bwrap, does not start here" "$OUT" "and says why"

if [[ "$(id -u)" != 0 ]]; then # root can read any file
  test_start "a_choice_that_cannot_be_read_is_not_taken_for_off"
  plant_own
  echo 'DOT_AGENT_SANDBOX=on' >"$H/.config/dotfiles/agent-mode.env"
  chmod 000 "${H:?}/.config/dotfiles/agent-mode.env"
  dot ai run claude probe
  assert_equals "1" "$RC" "the run fails"
  assert_equals "" "$(worked)$(refused)" "and the agent never started"
  assert_contains "cannot read $H/.config/dotfiles/agent-mode.env" "$OUT" "the file is named"
  in_ws bash "$REPO_ROOT/lib/dot/agent-sandbox.sh" --workspace "$WS" --show
  assert_equals "unknown" "$(sed -n 's/^default *//p' <<<"$OUT")" "nor does policy show guess"
  dot agent status
  assert_contains "unknown" "$(grep Sandbox <<<"$OUT")" "nor does dot agent status"
  dot ai run --no-sandbox claude probe
  assert_equals "" "$(refused)" "one that asks for no sandbox does not need the file"
  clean
  rm -f "${H:?}/.config/dotfiles/agent-mode.env"
fi

test_start "refusals"
dot ai run --no-sandbox --no-network claude probe
assert_equals "2" "$RC" "--no-network without a sandbox is a contradiction"
dot ai start --bg claude --sandbox "fix it"
assert_equals "64" "$RC" "--sandbox after a background agent's name is not taken for its task"
assert_contains "Usage" "$OUT" "but refused"
dot agent mode set apply --sandboxed
assert_false "[[ '$RC' == 0 ]]" "an unknown option"
dot agent policy show nobody
assert_false "[[ '$RC' == 0 ]]" "an unknown agent"
in_ws bash "$REPO_ROOT/lib/dot/agent-sandbox.sh" --workspace "$WS"
assert_equals "2" "$RC" "no command"
in_ws bash "$REPO_ROOT/lib/dot/agent-sandbox.sh" ---no-network --show
assert_equals "2" "$RC" "a misspelt option"
DIR="$H" dot agent policy show
assert_equals "0" "$(grep -Ec "[[:space:]]$H\$" <<<"$OUT")" "dot agent policy show does not count the home directory among what can be written"
in_ws bash "$REPO_ROOT/lib/dot/agent-sandbox.sh" --workspace "$WORK/none" -- echo started
assert_equals "1 dot sandbox: no such directory: $WORK/none" "$RC $OUT" "nor a workspace that is not there, which is named"

# ── macOS: the profile, read back by the rules sandbox-exec follows ──────
test_start "macos_profile"
STUBS="$WORK/mac" dot ai run --sandbox claude probe
assert_equals "0" "$RC" "sandbox-exec is given the profile and the agent"
assert_contains " env-token " " $(refused) " "with the secrets dropped"
clean
SBX_TMP="$(cat "$WORK/tmpdir")"
assert_false "[[ -e '$SBX_TMP' ]]" "its temp directory is gone afterwards"
# On a Mac of its own: Claude Code ignores TMPDIR, and programs that ask the
# keychain which certificates to trust (Codex) are not let near it.
certs=""
[[ ! -r /etc/ssl/cert.pem ]] || certs=/etc/ssl/cert.pem
assert_equals "$SBX_TMP|$certs" "$(cat "$WORK/agentenv")" "Claude Code's own temp folder is in there, and the system's certificates have a file"
STUBS="$WORK/mac" in_ws env SSL_CERT_FILE="$H/company.pem" bash "$REPO_ROOT/lib/dot/agent-sandbox.sh" --workspace "$WS" -- true
assert_equals "$H/company.pem" "$(cut -d '|' -f 2 "$WORK/agentenv")" "a certificate file the user chose is kept"
STUBS="$WORK/mac" dot ai run --sandbox claude probe
SBX_TMP="$(cat "$WORK/tmpdir")"
# allows OP PATH: yes or no, by the last rule of the profile that matches.
allows() { python3 "$SCRIPT_DIR/../../framework/sbpl_eval.py" "$WORK/profile" "$1" "$2"; }
got=""
for q in "file-write-data $WS/a" "file-write-data $SBX_TMP/a" "file-write-data $H/.claude/a" \
  "file-write-data $H/.claude.json" "file-write-data /dev/null" "file-read-data $H/notes" \
  "file-read-data $H/.claude/.credentials.json"; do
  got+="$(allows "${q%% *}" "${q#* }") "
done
assert_equals "yes yes yes yes yes yes yes " "$got" "the workspace, temp and state are open"
got=""
for q in "file-write-data $H/a" "file-write-data $WS-other/a" "file-write-data /private/tmp/a" \
  "file-write-data $H/.claude/settings.json" "file-write-data $WS/.git/hooks/pre-commit" \
  "file-write-data $WS/.git/config" "file-write-unlink $WS/.git" "file-write-unlink $H/.claude" \
  "file-read-data $H/.ssh/planted" "file-read-data $H/.aws/planted" "file-read-data $H/.vault-token" \
  "file-read-data $H/.codex/auth.json" "file-read-data $H/keys/key"; do
  got+="$(allows "${q%% *}" "${q#* }") "
done
assert_equals "no no no no no no no no no no no no no " "$got" "the rest is not"
assert_equals "no no no no" "$(allows job-creation -) $(allows lsopen -) $(allows appleevent-send -) $(allows network-outbound "unix:$H/x.sock")" \
  "nor is starting a program outside, or a socket"
assert_equals "yes yes yes" "$(allows network-outbound "ip:1.2.3.4") $(allows mach-lookup com.apple.SecurityServer) $(allows mach-lookup com.apple.TrustEvaluationAgent)" \
  "the network is open, claude can sign in from the keychain, and curl can check a certificate"
printf '#!/bin/sh\nprintf "%%s|" "$@"\n' >"$H/bin/codex"
chmod +x "${H:?}/bin/codex"
STUBS="$WORK/mac" dot ai start codex "the task"
assert_contains '-c|sandbox_mode="danger-full-access"|the task|' "$OUT" "codex leaves out its own sandbox-exec, which does not nest"
rm "${H:?}/bin/codex"
STUBS="$WORK/mac" dot ai start --sandbox claude --exit 7
assert_equals "7" "$RC" "the agent's own exit status comes back"
rm -rf "${WORK:?}/new" && mkdir "$WORK/new"
STUBS="$WORK/mac" in_ws env HOME="$WORK/new" XDG_CONFIG_HOME="$WORK/new/.config" bash "$REPO_ROOT/lib/dot/agent-sandbox.sh" --agent claude --workspace "$WS" -- true
assert_equals "settings no, state yes" "settings $(allows file-write-data "$WORK/new/.claude/settings.local.json"), state $(allows file-write-data "$WORK/new/.claude/a")" \
  "settings that are not there yet cannot be made"
assert_equals "" "$(ls -A "$WORK/new/.claude")" "and none are made for the lock on them"
STUBS="$WORK/mac" dot agent run --no-network sh -c true
assert_equals "no no" "$(allows network-outbound "ip:1.2.3.4") $(allows mach-lookup com.apple.SecurityServer)" \
  "--no-network cuts it, and another command has no keychain"
STUBS="$WORK/mac" in_ws env TMPDIR="$WORK/none" bash "$REPO_ROOT/lib/dot/agent-sandbox.sh" --workspace "$WS" -- echo started
assert_equals "1 " "$RC $(grep -x started <<<"$OUT")" "without a temp directory nothing starts, and the run fails"
# recorded FLAG: the sandbox that the checkpoint of `dot agent run` names.
recorded() {
  rm -rf "${H:?}/.local/state/dot/agent/checkpoints"
  STUBS="$WORK/mac" dot agent run "$1" sh -c true
  find "$H/.local/state/dot/agent/checkpoints" -name '*.json' -exec jq -r .env.sandbox {} +
}
assert_equals "on no-network off" "$(recorded --sandbox) $(recorded --no-network) $(recorded --no-sandbox)" \
  "the checkpoint keeps which it was, for a replay"
rm -rf "${H:?}/.config/dotfiles"
STUBS="$WORK/mac" dot agent mode set ask
assert_not_contains "Sandbox" "$OUT" "a mode set without a choice says nothing of it"
STUBS="$WORK/mac" dot agent mode set ask --sandbox
assert_true "grep -Eq 'Sandbox +on' <<<\"\$OUT\"" "one with it confirms it"
rm -rf "${H:?}/.config/dotfiles"
mkdir -p "$WORK/a \"b\" \\c"
DIR="$WORK/a \"b\" \\c" STUBS="$WORK/mac" dot agent run --sandbox sh -c true
assert_equals "yes no" "$(allows file-write-data "$WORK/a \"b\" \\c/x") $(allows file-write-data "$WORK/a/x")" \
  "a path with quotes stays one path"

# With the folder above for a link's own, the search went round for ever.
test_start "a_link_given_without_a_folder_is_followed"
ln -s keys "$H/link"
linked="$(cd "$H" && run_with_timeout 10 bash -c 'source "$1"; _sbx_real link/new' _ "$REPO_ROOT/lib/dot/agent-sandbox.sh")"
assert_equals "$(cd "$H" && pwd -P)/keys/new" "$linked" "a link in the folder dot runs in"
rm -f "${H:?}/link"

# Every start of an agent waits for this. In bash alone, 1,000 lines took a
# third of a second.
test_start "a_desktop_full_of_sockets_does_not_slow_the_start"
awk 'BEGIN { for (i = 0; i < 20000; i++) print "0000000000000000: 00000003 00000000 00000000 0001 03 " i " /run/other/" i }' >"$H/table"
printf '0000: 00000002 00000000 00010000 0001 01 7 %s\n' "$(cd "$H" && pwd -P)/gone.sock" >>"$H/table"
found="$(cd "$H" && HOME="$H" run_with_timeout 2 bash -c 'source "$1"; _sbx_sockets "$2"' _ "$REPO_ROOT/lib/dot/agent-sandbox.sh" "$H/table" 2>&1)"
assert_equals "0" "$?" "20,000 sockets of others in less than two seconds"
assert_equals "" "$found" "one that is not there any more is not hidden"
rm -f "${H:?}/table"

print_summary

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# tmux-sessionizer against stub fzf, tmux and zoxide: which sessions and
# folders it offers, and which tmux command each choice ends in. The zoxide
# and --kill basics are in test_new_configs.sh.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

SESSIONIZER="$REPO_ROOT/defaults/dot_local/bin/executable_tmux-sessionizer"
WORK="$(mktemp -d -t dot-sess.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
STUBS="$WORK/stubs"
HOST="$WORK/host"
mkdir -p "$STUBS" "$HOST" "$WORK/home" "$WORK/src/api.v2/cmd" "$WORK/src/web" "$WORK/my code/app"
for tool in awk basename bash cat env find grep head sed tr wc; do
  ln -s "$(type -P "$tool")" "$HOST/$tool"
done

# fzf: keep the list without its colours, answer the line that matches $PICK.
cat >"$STUBS/fzf" <<EOF
#!/usr/bin/env bash
sed \$'s/\\033\\\\[[0-9;]*m//g' >"$WORK/list"
grep -m1 -- "\${PICK:-}" "$WORK/list"
EOF
# tmux: \$SESSIONS holds "name|2w|attached" records, one a word; with $BLANK
# set, _ in a name is a blank.
cat >"$STUBS/tmux" <<EOF
#!/usr/bin/env bash
case "\$1" in
  list-sessions)
    for s in \${SESSIONS:-}; do
      [[ -z "\${BLANK:-}" ]] || s="\${s//_/ }"
      if [[ "\$3" == "#{session_name}" ]]; then echo "\${s%%|*}"; else echo "\$s"; fi
    done
    [[ -n "\${SESSIONS:-}" ]]
    ;;
  has-session) [[ " \${SESSIONS:-}" == *" \$(t="\${3#=}"; echo "\${t%:}")|"* ]] ;;
  *) echo "tmux \$*" >>"$WORK/calls" ;;
esac
EOF
cat >"$STUBS/zoxide" <<EOF
#!/usr/bin/env bash
case "\$1 \$2" in
  "query --list") printf '%b' "\${FRECENT:-}" ;;
  query*) printf '%s\n' "\${ZOXIDE_HIT:-}" ;;
esac
EOF
chmod +x "$STUBS/fzf" "$STUBS/tmux" "$STUBS/zoxide"

# sess VAR=value... -- ARGS...: sets OUT, RC, LIST (offered) and CALLS.
sess() {
  local envs=()
  while [[ "$1" != -- ]]; do
    envs+=("$1")
    shift
  done
  shift
  : >"$WORK/calls"
  : >"$WORK/list"
  RC=0
  OUT="$(cd "$WORK" && env -u TMUX HOME="$WORK/home" PATH="$STUBS:$HOST" TMUX_SESSIONIZER_DIRS="$WORK/src" \
    ${envs[@]+"${envs[@]}"} bash "$SESSIONIZER" "$@" </dev/null 2>&1)" || RC=$?
  LIST="$(cat "$WORK/list")"
  CALLS="$(cat "$WORK/calls")"
}

test_start "the_list_has_sessions_then_folders_once"
sess PICK=nothing-matches 'SESSIONS=web|2w|attached notes|1w|' \
  "FRECENT=$WORK/src/web\n$WORK/src/api.v2\n$WORK/gone\n" --
assert_equals "0:" "$RC:$CALLS" "leaving the picker changes nothing"
assert_equals $'●\tweb\t2w attached\n●\tnotes\t1w\n◆\tapi_v2\t'"$WORK/src/api.v2" "$(sed -n 1,3p <<<"$LIST" | tr -s ' ' | sed $'s/\t /\t/')" \
  "sessions first, then zoxide's folders, without the open or missing ones"
assert_equals "1" "$(grep -c '○' <<<"$LIST")" "of the project folders, only the one not listed yet"
assert_contains $'○\tcmd\t'"$WORK/src/api.v2/cmd" "$LIST" "two levels down"

mkdir "$WORK/src/web-old"
sess PICK=nothing-matches "FRECENT=$WORK/src/web-old\n" --
rmdir "$WORK/src/web-old"
assert_contains $'○\tweb\t'"$WORK/src/web" "$LIST" "a path that begins another one is not that one"

test_start "a_session_is_attached_or_switched_to"
sess PICK=notes 'SESSIONS=web|2w|attached notes|1w|' --
assert_equals "tmux attach-session -t =notes:" "$CALLS" "outside tmux it is attached"
sess PICK=notes 'SESSIONS=notes|1w|' TMUX=/tmp/sock,1,0 --
assert_equals "tmux switch-client -t =notes:" "$CALLS" "inside tmux the client switches"

test_start "a_folder_becomes_a_session"
sess PICK='api.v2$' --
assert_equals "tmux new-session -ds MASTER-api-v2 -c $WORK/src/api.v2
tmux attach-session -t =MASTER-api-v2:" "$CALLS" "named after it, dots replaced, rooted there"
sess -- "$WORK/src/web"
assert_equals "tmux new-session -ds MASTER-web -c $WORK/src/web
tmux attach-session -t =MASTER-web:" "$CALLS" "a folder on the command line skips the picker"
assert_empty "$LIST" "fzf is not started"
sess 'SESSIONS=web|1w|' -- "$WORK/src/web"
assert_equals "tmux attach-session -t =web:" "$CALLS" "a session with an old name is kept while it is open"

# The path was cut at the first blank, and the session opened in whatever
# folder the picker ran in.
test_start "names_with_blanks"
sess PICK=app "TMUX_SESSIONIZER_DIRS=$WORK/my code" --
assert_equals "tmux new-session -ds MASTER-app -c $WORK/my code/app
tmux attach-session -t =MASTER-app:" "$CALLS" "a blank in the parent folder"
sess PICK=mycode "FRECENT=$WORK/my code\n" --
assert_equals "tmux new-session -ds MASTER-my-code -c $WORK/my code
tmux attach-session -t =MASTER-my-code:" "$CALLS" "or in the folder itself"
sess PICK=notes 'SESSIONS=my_notes|1w|' BLANK=1 --
assert_equals "tmux attach-session -t =my notes:" "$CALLS" "or in a session's name"

test_start "a_folder_that_moved_after_it_was_listed"
# fzf returns a line whose folder is gone: zoxide may know the new place.
cat >"$STUBS/fzf.moved" <<'EOF'
#!/usr/bin/env bash
cat >/dev/null
printf '○\tmoved\t/nonexistent/moved\n'
EOF
chmod +x "$STUBS/fzf.moved"
mkdir "$WORK/moved-bin"
ln -s "$STUBS/fzf.moved" "$WORK/moved-bin/fzf"
sess "ZOXIDE_HIT=$WORK/home" "PATH=$WORK/moved-bin:$STUBS:$HOST" --
assert_contains "tmux new-session -ds MASTER-home -c $WORK/home" "$CALLS" "zoxide's answer is used"
sess "PATH=$WORK/moved-bin:$STUBS:$HOST" --
assert_equals "tmux new-session -ds MASTER-moved
tmux attach-session -t =MASTER-moved:" "$CALLS" "else a session with that name"

test_start "nothing_to_offer"
sess TMUX_SESSIONIZER_DIRS="$WORK/none" --
assert_equals "1" "$RC" "exits 1"
assert_contains "No sessions or directories found." "$OUT" "says so"
sess -- --kill
assert_equals "0:No active sessions." "$RC:$OUT" "--kill has nothing to kill"

# The reload sourced the script, which opened a second picker inside the first
# and gave it an empty list.
test_start "ctrl_x_kills_and_lists_again"
mkdir "$WORK/bind-bin"
cat >"$WORK/bind-bin/fzf" <<EOF
#!/usr/bin/env bash
echo picker >>"$WORK/pickers"
cat >/dev/null
while [[ "\$1" != --bind ]]; do shift; done
echo "\$2" >"$WORK/bind"
reload="\${2##*+reload(}"
[[ "\$(wc -l <"$WORK/pickers")" -gt 1 ]] || bash -c "\${reload%)}" >"$WORK/reloaded" 2>&1
exit 130
EOF
chmod +x "$WORK/bind-bin/fzf"
sess 'SESSIONS=web|2w|attached' "PATH=$WORK/bind-bin:$STUBS:$HOST" --
assert_equals "0" "$RC" "leaving the picker exits 0"
assert_contains "ctrl-x:execute-silent(tmux kill-session -t " "$(cat "$WORK/bind")" "the session is killed"
assert_equals "1" "$(grep -c . "$WORK/pickers")" "one picker is open"
assert_contains "web" "$(head -n 1 "$WORK/reloaded")" "and gets the sessions"
assert_contains "$WORK/src/api.v2" "$(cat "$WORK/reloaded")" "and the folders again"
sess 'SESSIONS=web|2w|attached' -- --list
assert_equals "$(cat "$WORK/reloaded")" "$OUT" "which is what --list prints"

test_start "leaving_the_kill_picker_kills_nothing"
sess PICK=nothing-matches 'SESSIONS=web|2w|' -- -k
assert_equals "0:" "$RC:$CALLS" "exits 0 and sends tmux nothing"

test_start "help_and_missing_tools"
sess -- --help
assert_equals "0" "$RC" "--help exits 0"
assert_contains "Usage: tmux-sessionizer [path | --kill | --list [--remote] | --clean [--yes] | --name <folder> | --help]" "$OUT" "and shows the usage"
sess "PATH=$HOST" --
assert_equals "1" "$RC" "without fzf it exits 1"
assert_contains "fzf required" "$OUT" "and names it"
sess "PATH=$HOST" NO_COLOR= TERM=xterm --
assert_equals $'\033[31mError:\033[0m fzf required' "$OUT" "in red"
sess "PATH=$HOST" NO_COLOR=1 TERM=xterm --
assert_equals "Error: fzf required" "$OUT" "but without colour for one who wants none"

print_summary

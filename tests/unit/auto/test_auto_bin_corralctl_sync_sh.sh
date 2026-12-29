#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The nightly sync (defaults/dot_local/bin/executable_corralctl-sync.sh) with
# a stand-in corralctl that fetches one SSH remote with the real git. An SSH
# key that refuses to sign, as one that asks its owner does at night, must not
# matter while gh is signed in. Nothing leaves the machine: ssh and git's
# HTTPS helper are stand-ins that write down what they were asked.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-sync.XXXXXX")" && pwd)"
trap 'rm -rf "${WORK:?}"' EXIT
H="$WORK/home"
BIN="$H/.local/share/mise/shims" # leads the script's own PATH
LOG="$H/Library/Logs/corralctl.log"
mkdir -p "$BIN" "$H/Library/Logs" "$H/.config" "$WORK/exec"
export WORK

# stub FILE: an executable with standard input as its body.
stub() {
  { printf '#!/bin/bash\n' && cat; } >"$1"
  chmod +x "$1"
}
# corralctl fetches the repository it is given, and reports as the real one.
stub "$BIN/corralctl" <<'EOF'
echo "$*" >>"$WORK/corralctl.calls"
[[ ! -e "$WORK/crash" ]] || exit 3
if git -C "$WORK/repo" fetch origin 2>"$WORK/fetch.err"; then
  echo "✓ [SYNC] repo"
else
  echo "✗ [ERROR] repo: $(tail -n 1 "$WORK/fetch.err")"
fi
EOF
stub "$BIN/gh" <<'EOF'
echo "$*" >>"$WORK/gh.calls"
case "$1 $2" in
  "auth status") [[ -e "$WORK/signed-in" ]] ;;
  "auth git-credential") [[ "$3" != get ]] || printf 'username=x\npassword=from-gh\n' ;;
esac
EOF
stub "$WORK/ssh" <<'EOF'
echo "$*" >>"$WORK/ssh.calls"
[[ -e "$WORK/key-signs" ]] && exec git-upload-pack "$WORK/origin.git"
echo "sign_and_send_pubkey: signing failed: agent refused operation" >&2
exit 255
EOF
# git runs git-remote-https for an https:// address. This one asks git for the
# credentials of it, writes them down and lists the origin's branch.
for tool in "$(git --exec-path)"/*; do ln -s "$tool" "$WORK/exec/"; done
rm "$WORK/exec/git-remote-https"
stub "$WORK/exec/git-remote-https" <<'EOF'
echo "$2" >>"$WORK/https.calls"
printf 'protocol=https\nhost=github.com\n\n' | git credential fill >>"$WORK/credential" 2>&1
while read -r line; do
  case "$line" in
    capabilities) printf 'fetch\n\n' ;;
    list*) printf '%s refs/heads/main\n\n' "$(git --git-dir="$WORK/origin.git" rev-parse main)" ;;
    fetch*) git fetch-pack --upload-pack=git-upload-pack "$WORK/origin.git" refs/heads/main >/dev/null 2>&1 ;;
    "") echo ;;
  esac
done
EOF
for tool in osascript launchctl; do stub "$BIN/$tool" </dev/null; done

# git, away from the user's own settings.
export GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --global user.name x
git config --global user.email x@example.com
git config --global init.defaultBranch main
git config --global credential.helper '!echo password=from-elsewhere;:'
git init -q --bare "$WORK/origin.git"
git clone -q "$WORK/origin.git" "$WORK/seed" 2>/dev/null
git -C "$WORK/seed" commit -q --allow-empty -m one
git -C "$WORK/seed" push -q origin HEAD:main

# sync ADDRESS: a run on a new repository with that origin.
sync() {
  rm -rf "${WORK:?}/repo" "$LOG" "$WORK"/*.calls "$WORK/credential"
  touch "$WORK"/{ssh,https,gh,corralctl}.calls "$WORK/credential"
  git init -q "$WORK/repo"
  git -C "$WORK/repo" remote add origin "$1"
  cp "$WORK/repo/.git/config" "$WORK/config.before"
  RC=0
  HOME="$H" GIT_EXEC_PATH="$WORK/exec" GIT_SSH="$WORK/ssh" GIT_SSH_VARIANT=ssh \
    bash "$REPO_ROOT/defaults/dot_local/bin/executable_corralctl-sync.sh" </dev/null >/dev/null 2>&1 || RC=$?
  LAST="$(grep -- '----- finished' "$LOG" | sed 's/.*exit=/exit=/; s/ -*$//')"
}

test_start "an_ssh_remote_is_fetched_over_https"
touch "$WORK/signed-in"
for address in git@github.com:someone/repo.git ssh://git@github.com/someone/repo.git; do
  sync "$address"
  assert_equals "0|exit=0 synced=1 errors=0" "$RC|$LAST" "$address: synced, though the key does not sign"
  assert_equals "https://github.com/someone/repo.git" "$(sort -u "$WORK/https.calls")" "$address: from its HTTPS address"
  assert_equals "" "$(cat "$WORK/ssh.calls")" "$address: ssh is not asked"
  assert_equals "$(git -C "$WORK/seed" rev-parse HEAD)" "$(git -C "$WORK/repo" rev-parse origin/main 2>/dev/null)" "$address: the commit is here"
done
assert_contains "password=from-gh" "$(cat "$WORK/credential")" "gh signs in"
assert_not_contains "from-elsewhere" "$(cat "$WORK/credential")" "and no other helper is asked"

test_start "no_setting_is_changed"
assert_equals "" "$(grep -i 'insteadof\|gh auth' "$GIT_CONFIG_GLOBAL")" "none of yours"
assert_true "diff <(grep -A1 remote '$WORK/config.before') <(grep -A1 remote '$WORK/repo/.git/config') >/dev/null" "nor the repository's address"

test_start "without_gh_it_is_ssh_as_before"
rm "$WORK/signed-in"
touch "$WORK/key-signs"
sync git@github.com:someone/repo.git
assert_equals "exit=0 synced=1 errors=0" "$LAST" "synced"
assert_equals "" "$(cat "$WORK/https.calls")" "not over HTTPS"
assert_contains "git@github.com" "$(cat "$WORK/ssh.calls")" "but over SSH"
assert_contains "gh is not signed in" "$(cat "$LOG")" "and the log says so"

test_start "a_failure_is_counted_and_the_next_owner_still_runs"
rm "$WORK/key-signs"
echo 'CORRAL_SYNC_ORGS="org1 org2"' >"$H/.config/corral-sync.env"
sync git@github.com:someone/repo.git
assert_equals "exit=0 synced=0 errors=3" "$LAST" "one error for each owner"
assert_equals "sebastienrousseau -c 8 --include-forks=false|org1 --layout by-owner -c 8 --include-forks=false|org2 --layout by-owner -c 8 --include-forks=false" \
  "$(paste -sd'|' - <"$WORK/corralctl.calls")" "all three, without forks, eight at a time"
touch "$WORK/crash"
sync git@github.com:someone/repo.git
assert_equals "exit=3 synced=0 errors=0" "$LAST" "corralctl's own failure is the run's"
assert_equals "0" "$RC" "launchd is not told: the log and a notification are"
rm "$WORK/crash"

test_start "the_standards_in_code_are_updated_after_the_sync"
sync git@github.com:someone/repo.git
assert_not_contains "standards" "$(cat "$LOG")" "nothing without standards-sync"
stub "$BIN/standards-sync" <<'EOF'
echo "$* to $STANDARDS_TARGETS after $(grep -c . "$WORK/corralctl.calls") owners" >"$WORK/standards"
[[ ! -e "$WORK/edited" ]]
EOF
sync git@github.com:someone/repo.git
assert_equals "--push --quiet to $H/Code after 3 owners" "$(cat "$WORK/standards")" "~/Code alone, once the repositories are up to date"
touch "$WORK/edited"
sync git@github.com:someone/repo.git
assert_contains "standards: not all of ~/Code is up to date" "$(cat "$LOG")" "a file that was kept is in the log"
assert_equals "0|exit=0 synced=0 errors=3" "$RC|$LAST" "and no failure of the sync"
rm "$BIN/standards-sync"

test_start "the_log_is_cut_when_it_grows"
sync git@github.com:someone/repo.git
yes "an old line of the log, long enough to fill it" | head -n 30000 >"$LOG"
HOME="$H" bash "$REPO_ROOT/defaults/dot_local/bin/executable_corralctl-sync.sh" </dev/null >/dev/null 2>&1
assert_equals "2000" "$(wc -l <"$LOG" | tr -d ' ')" "to its last 2000 lines"
assert_contains "finished" "$(tail -n 1 "$LOG")" "the newest kept"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

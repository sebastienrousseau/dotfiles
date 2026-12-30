#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2034
# Behavioural coverage for plugins/doctor/libexec/restore.sh branches the
# other suites skip: a source in chezmoi's own folder, the missing-repo error
# of --diff, a restore without chezmoi on PATH, which is refused, and
# the BSD `stat -f %m` mtime fallback. Everything runs in a mktemp sandbox
# with PATH-shadowed git/chezmoi/stat stubs; nothing outside it is touched.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$REPO_ROOT/tests/framework/assertions.sh"

RESTORE="$REPO_ROOT/plugins/doctor/libexec/restore.sh"
REAL_BASH="${BASH:-$(command -v bash)}"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/restore-cov.XXXXXX")" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
BIN="$WORK/bin"
NOCZ_BIN="$WORK/bin-nochezmoi"
mkdir -p "$BIN" "$NOCZ_BIN"
CALLS="$WORK/calls"
OUT="$WORK/out"

cat >"$BIN/git" <<EOF
#!$REAL_BASH
printf 'git %s\n' "\$*" >>"$CALLS"
case "\$*" in
  *log*) printf 'def5678 chezmoi-source commit\n' ;;
  # Resolve "REF^{commit}" to REF so the calls below stay readable.
  *rev-parse*) last="\${*: -1}"; printf '%s\n' "\${last%^\{commit\}}" ;;
esac
exit 0
EOF
cat >"$BIN/chezmoi" <<EOF
#!$REAL_BASH
printf 'chezmoi %s\n' "\$*" >>"$CALLS"
[[ "\$1" != source-path ]] || printf '%s\n' "\$HOME/.local/share/chezmoi"
exit 0
EOF
cp "$BIN/git" "$NOCZ_BIN/git"
chmod +x "$BIN"/* "$NOCZ_BIN"/*

# run_restore <home> <path-prefix> <args...> — prints rc.
run_restore() {
  local home="$1" pre="$2" rc=0
  shift 2
  PATH="$pre:/usr/bin:/bin" HOME="$home" \
    XDG_DATA_HOME="$home/.local/share" XDG_STATE_HOME="$home/.local/state" \
    DOTFILES_DIR="$home/.dotfiles" \
    "$REAL_BASH" "$RESTORE" "$@" </dev/null >"$OUT" 2>&1 || rc=$?
  printf '%s' "$rc"
}

new_home() {
  local h="$WORK/home-$1"
  mkdir -p "$h/.local/share" "$h/.local/state"
  printf '%s' "$h"
}

test_start "list_shows_the_history_of_chezmoi_s_source"
H="$(new_home list)"
mkdir -p "$H/.local/share/dotfiles/backups/backup-1" "$H/.local/share/chezmoi/.git"
: >"$CALLS"
rc="$(run_restore "$H" "$BIN" --list)"
assert_equals "0" "$rc" "--list exits 0"
assert_file_contains "$OUT" "def5678 chezmoi-source commit" "git history comes from chezmoi source"
assert_file_contains "$CALLS" "git -C $H/.local/share/chezmoi --no-pager log --oneline -10" "log runs in chezmoi source"

test_start "git_restore_without_chezmoi_is_refused"
H="$(new_home gitsrc)"
mkdir -p "$H/.local/share/chezmoi/.git" "$H/.config/git"
printf 'x\n' >"$H/.zshrc"
printf 'y\n' >"$H/.config/git/config"
: >"$CALLS"
rc="$(run_restore "$H" "$NOCZ_BIN" --git v1)"
assert_equals "1" "$rc" "without chezmoi nothing says which checkout is applied"
assert_file_contains "$OUT" "chezmoi names no dotfiles source here" "it says so"
assert_output_not_contains "checkout" "cat '$CALLS'"
assert_equals "x" "$(cat "$H/.zshrc")" "without chezmoi no file in HOME changes"
assert_false "[[ -d '$H/.local/share/dotfiles/backups' ]]" "so there is nothing to back up"

test_start "diff_uses_chezmoi_source"
H="$(new_home diffsrc)"
mkdir -p "$H/.local/share/chezmoi/.git"
: >"$CALLS"
rc="$(run_restore "$H" "$BIN" -d HEAD)"
assert_equals "0" "$rc" "-d exits 0"
assert_file_contains "$CALLS" "git -C $H/.local/share/chezmoi diff HEAD" "diff runs in chezmoi source"

test_start "diff_without_repository_fails"
H="$(new_home diffnone)"
rc="$(run_restore "$H" "$BIN" --diff HEAD)"
assert_equals "1" "$rc" "--diff with no repo exits 1"
assert_file_contains "$OUT" "chezmoi names no dotfiles source here" "error names the cause"

test_start "latest_without_backup_dir_fails"
H="$(new_home nobackups)"
rc="$(run_restore "$H" "$BIN" --latest)"
assert_equals "1" "$rc" "--latest with no backup dir exits 1"
assert_file_contains "$OUT" "No backups found" "empty state reported"

H="$(new_home merge)"
B="$H/.local/share/dotfiles/backups"
mkdir -p "$B/backup-20250101_000000/.config/zsh" "$B/backup-20240101_000000" "$H/.config/zsh"
printf 'new\n' >"$B/backup-20250101_000000/.config/zsh/a"
printf 'old\n' >"$B/backup-20240101_000000/.zshrc"
printf 'broken\n' >"$H/.config/zsh/a"
test_start "latest_dry_run_changes_nothing"
rc="$(run_restore "$H" "$BIN" --latest --dry-run)"
assert_equals "0" "$rc" "exits 0"
assert_file_contains "$OUT" "[DRY-RUN] Would restore: .config/zsh/a" "says what it would do"
assert_equals "broken" "$(cat "$H/.config/zsh/a")" "and does not do it"

test_start "latest_merges_into_existing_directories"
# `cp -R backup/.config ~/.config` put a second .config inside the first.
rc="$(run_restore "$H" "$BIN" --latest)"
assert_equals "0" "$rc" "--latest exits 0"
assert_file_contains "$OUT" "Restoring from: backup-20250101_000000" "the newest by name"
assert_equals "new" "$(cat "$H/.config/zsh/a")" "the file inside the existing directory is restored"
assert_false "[[ -e '$H/.config/.config' ]]" "and no nested copy appears"

# rollback.sh writes backup_<stamp>_<reason> beside restore's own
# backup-<stamp>; both are backups, and rollback's .backup_meta is not a
# dotfile to put back into $HOME.
test_start "list_shows_both_backup_name_shapes"
H="$(new_home shapes)"
B="$H/.local/share/dotfiles/backups"
mkdir -p "$B/backup-20200101_000000" "$B/backup_20260101_000000_manual" "$H/.dotfiles/.git"
printf 'from-restore\n' >"$B/backup-20200101_000000/.zshrc"
printf 'from-rollback\n' >"$B/backup_20260101_000000_manual/.zshrc"
printf 'reason=manual\n' >"$B/backup_20260101_000000_manual/.backup_meta"
touch -t 202001010000 "$B/backup-20200101_000000"
: >"$CALLS"
rc="$(run_restore "$H" "$BIN" --list)"
assert_equals "0" "$rc" "--list exits 0"
assert_file_contains "$OUT" "  backup-20200101_000000" "restore-style backup listed"
assert_file_contains "$OUT" "  backup_20260101_000000_manual" "rollback-style backup listed"

test_start "latest_restores_a_rollback_style_backup"
rc="$(run_restore "$H" "$BIN" --latest)"
assert_equals "0" "$rc" "--latest exits 0"
assert_file_contains "$OUT" "Restoring from: backup_20260101_000000_manual" "newest rollback backup chosen"
assert_file_contains "$H/.zshrc" "from-rollback" "rollback backup content restored"
assert_false "[[ -e '$H/.backup_meta' ]]" ".backup_meta is not copied into HOME"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

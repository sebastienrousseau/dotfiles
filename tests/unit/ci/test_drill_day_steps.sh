#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# Every step of the scripted day (tools/ci/drill-day.sh) can fail: against a
# stand-in for dot that does the whole day right it passes, and against one
# that gets a single command wrong it stops at that command's step.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/drill-steps.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
FAKE="$WORK/checkout"
mkdir -p "${FAKE:?}/tools/ci" "${FAKE:?}/bin" "${FAKE:?}/lib/dot" "${FAKE:?}/defaults"
trace_copy "$REPO_ROOT/tools/ci/drill-day.sh" "${FAKE:?}/tools/ci/"
trace_copy "$REPO_ROOT/tools/ci/drill-newcomer.sh" "${FAKE:?}/tools/ci/"
trace_copy "$REPO_ROOT/lib/dot/provision-state.sh" "${FAKE:?}/lib/dot/"
printf '#!/bin/sh\necho "dot 1.2.3"\n' >"${FAKE:?}/bin/dot"
touch "${FAKE:?}/defaults/.keep"

# The installed dot. $WRONG names the step it gets wrong.
cat >"${FAKE:?}/installed-dot" <<'EOF'
#!/bin/sh
src="$HOME/.dotfiles/defaults/dot_drill-day.conf" file="$HOME/.drill-day.conf" state="$HOME/.fake"
mkdir -p "$state"
synced() { cat "$state/synced" 2>/dev/null || echo 0; }
case "$*" in
  --version) echo "dot 1.2.3" ;;
  "doctor --json") [ "$WRONG" = doctor ] && echo '{"failures":2,"results":[]}' || echo '{"failures":0,"results":[]}' ;;
  "config add "*) [ "$WRONG" = add_file ] && echo other >"$src" || cp "$file" "$src" ;;
  "sync --check")
    [ "$WRONG" != sync_preview ] || cp "$src" "$file"
    diff -u "$file" "$src"
    ;;
  sync)
    n=$(($(synced) + 1)) && echo "$n" >"$state/synced"
    case "$WRONG:$n" in sync:1 | sync_again:2) exit 0 ;; esac
    cp "$file" "$state/before" && cp "$src" "$file"
    ;;
  "doctor rollback --force") [ "$WRONG" = rollback ] || cp "$state/before" "$file" ;;
  "theme show") echo "Theme: $(cat "$state/theme" 2>/dev/null || echo maui-light) (dark)" ;;
  "theme set "*)
    mkdir -p "$HOME/.config/zsh"
    [ "$WRONG" = theme ] || echo "$3" >"$state/theme"
    echo "export DOTFILES_THEME=\"$3\"" >"$HOME/.config/zsh/.zshrc"
    ;;
  "tool new python "*) [ "$WRONG" = tool ] || { mkdir "$4" && touch "$4/pyproject.toml"; } ;;
  "secret init") ;;
  "secret set "*)
    read -r value
    echo "$value" | tr a-z A-Z >"$state/secret"
    [ "$WRONG" != secret ] || { mkdir -p "$HOME/.config" && echo "$value" >"$HOME/.config/leak"; }
    ;;
  "secret show "*) tr A-Z a-z <"$state/secret" ;;
  "config update --dry-run") [ "$WRONG" != update_dry_run ] || git -C "$HOME/.dotfiles" pull -q --no-rebase ;;
  *) echo "fake dot: $*" >&2 && exit 9 ;;
esac
EOF
cat >"${FAKE:?}/install.sh" <<'EOF'
mkdir -p "${HOME:?}/.local/bin"
cp "$(dirname "$0")/installed-dot" "${HOME:?}/.local/bin/dot"
[ "$WRONG" = new_shell ] || echo 'export PATH="$HOME/.local/bin:$PATH"' >"${HOME:?}/.zprofile"
EOF
chmod +x "${FAKE:?}/bin/dot" "${FAKE:?}/installed-dot"
git -C "$FAKE" init -q
git -C "$FAKE" add -A
git -C "$FAKE" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm test

# day WRONG: the whole day, with that step wrong; OUT and RC. COV_ROOT: the
# copy counts as the script itself when coverage is measured.
day() {
  local home="$WORK/home-$1"
  mkdir -p "$home"
  RC=0
  OUT="$(env -u GITHUB_ACTIONS -u DOTFILES_SECRETS_PROVIDER HOME="$home" COV_ROOT="$FAKE" WRONG="$1" \
    GIT_CONFIG_GLOBAL="$WORK/gitconfig" DRILL_DISPOSABLE=1 bash "$FAKE/tools/ci/drill-day.sh" </dev/null 2>&1)" || RC=$?
}

if ! env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin sh -c 'command -v zsh' >/dev/null; then
  echo "SKIP: zsh is not in the folders of the system"
  echo "RESULTS:0:0:0"
  exit 0
fi
printf '[user]\n\tname = t\n\temail = t@example.invalid\n[commit]\n\tgpgsign = false\n' >"$WORK/gitconfig"

test_start "a_day_with_nothing_wrong_passes"
day nothing
assert_equals "0" "$RC" "it passes: $(tail -3 <<<"$OUT")"
assert_equals "$(bash "$FAKE/tools/ci/drill-day.sh" --list | sed 's/^/== /')" "$(grep '^== ' <<<"$OUT")" "having done every step in order"

test_start "each_wrong_command_stops_it_at_its_step"
for step in new_shell doctor add_file sync_preview sync theme tool secret update_dry_run rollback sync_again; do
  day "$step"
  assert_equals "1 drill: stopped at the step ${step%_preview}" "$RC $(tail -1 <<<"$OUT")" "$step"
done

print_summary

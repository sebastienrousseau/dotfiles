#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Drill A2, the scripted day: on a fresh machine, what somebody who uses these
# dotfiles does in a day, with the real commands and the real $HOME. Each
# step checks what the command did, not only its exit status, and the drill
# stops at the first result that is not the expected one.
#
#   tools/ci/drill-day.sh           # run the drill (changes $HOME)
#   tools/ci/drill-day.sh --list    # the steps, in order
#
# It installs this checkout with `install.sh --minimal`: the whole toolchain
# is drill A1's (drill-newcomer.sh). It needs git, zsh, python3 and age.
#
# It runs only on a disposable machine, a CI runner or one where you set
# DRILL_DISPOSABLE=1.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
STEPS="install new_shell doctor add_file sync theme tool secret doctor update_dry_run rollback sync_again"
CHECKOUT="$HOME/.dotfiles"
FILE="$HOME/.drill-day.conf"
STEP=start

# same EXPECTED ACTUAL WHAT: stop the drill unless they are equal.
same() {
  [[ "$1" == "$2" ]] && return 0
  printf 'drill: %s: expected "%s", got "%s"\n' "$3" "$1" "$2" >&2
  return 1
}

# commit DIR MESSAGE: everything in DIR, by nobody in particular.
commit() {
  git -C "$1" add -A
  git -C "$1" -c user.name=Drill -c user.email=drill@example.invalid \
    -c commit.gpgsign=false commit -q -m "$2"
}

# throw_away_origin: a repository of our own to install from, so that the day
# can pull from it, and nothing reaches the real one. A CI checkout is
# shallow, which a repository refuses to receive unless told.
throw_away_origin() {
  ORIGIN="$(mktemp -d)/origin.git"
  git init -q --bare "$ORIGIN"
  git -C "$ORIGIN" config receive.shallowUpdate true
  git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
  git -C "$ROOT" push -q "$ORIGIN" HEAD:refs/heads/main
}

step_install() {
  if [[ -e "$CHECKOUT" ]]; then
    echo "drill: $CHECKOUT exists already: this is not a fresh machine" >&2
    return 1
  fi
  throw_away_origin
  git clone -q "$ORIGIN" "$CHECKOUT"
  bash "$CHECKOUT/install.sh" --force --minimal
  export PATH="$HOME/.local/bin:$PATH"
  same "$("$ROOT/bin/dot" --version)" "$(dot --version)" "dot --version"
}

# A login shell started without this one's PATH finds dot by itself.
step_new_shell() {
  local found
  found="$(env -i HOME="$HOME" USER="${USER:-$(id -un)}" TERM=dumb PATH=/usr/bin:/bin:/usr/sbin:/sbin \
    zsh -lic 'print -r -- "found=$(whence -p dot)"' 2>/dev/null | grep '^found=')"
  same "found=$HOME/.local/bin/dot" "$found" "dot in a new zsh"
}

step_doctor() {
  dot doctor --json >"$WORK/doctor.json" || true # the report says what failed
  # A generous budget: the time is drill A1's business.
  DRILL_BUDGET=86400 bash "$ROOT/tools/ci/drill-newcomer.sh" --judge 0 <"$WORK/doctor.json"
}

step_add_file() {
  echo first >"$FILE"
  dot config add "$FILE"
  same first "$(cat "$CHECKOUT/defaults/dot_drill-day.conf")" "the file in the source"
  commit "$CHECKOUT" "feat: add a file"
}

step_sync() {
  echo second >"$CHECKOUT/defaults/dot_drill-day.conf"
  same +second "$(dot sync --check | grep -x '+second' || true)" "dot sync --check"
  same first "$(cat "$FILE")" "the file after a preview"
  dot sync
  same second "$(cat "$FILE")" "the file after dot sync"
  commit "$CHECKOUT" "feat: change a file"
}

step_theme() {
  local theme=maui-light
  [[ "$(dot theme show)" != *"$theme"* ]] || theme=maui-dark
  dot theme set "$theme"
  same "$theme" "$(dot theme show | grep -o "$theme " | sed 's/ //;q')" "dot theme show"
  same "export DOTFILES_THEME=\"$theme\"" \
    "$(grep '^export DOTFILES_THEME=' "$HOME/.config/zsh/.zshrc")" "the theme of a new zsh"
}

step_tool() {
  (cd "$WORK" && dot tool new python drill-tool)
  [[ -f "$WORK/drill-tool/pyproject.toml" ]] || same "pyproject.toml" "" "dot tool new"
}

# With a key made here, on this disposable machine, and a value nobody uses.
# The file store on macOS too, whose keychain asks for a password.
step_secret() {
  export DOTFILES_SECRETS_PROVIDER=plain-enc
  local value="drill-$$"
  dot secret init
  printf '%s\n' "$value" | dot secret set DRILL_DAY
  same "$value" "$(dot secret show DRILL_DAY --raw)" "dot secret show"
  if grep -rqF "$value" "$HOME/.config" "$HOME/.local" 2>/dev/null; then
    same "no copy in the clear" "a copy in the clear" "the stored secret"
  fi
}

step_update_dry_run() {
  local before
  git clone -q "$ORIGIN" "$WORK/elsewhere"
  echo elsewhere >"$WORK/elsewhere/defaults/dot_drill-elsewhere.conf"
  commit "$WORK/elsewhere" "feat: a change from another machine"
  git -C "$WORK/elsewhere" push -q origin main
  before="$(git -C "$CHECKOUT" rev-parse HEAD)"
  dot config update --dry-run
  same "$before" "$(git -C "$CHECKOUT" rev-parse HEAD)" "the checkout after a dry run"
  [[ ! -e "$HOME/.drill-elsewhere.conf" ]] || same "no new file" "one" "the home after a dry run"
}

step_rollback() {
  dot doctor rollback --force
  same first "$(cat "$FILE")" "the file after a rollback"
}

step_sync_again() {
  dot sync
  same second "$(cat "$FILE")" "the file after the next dot sync"
}

# finished: the last line of the log, and of a run that stopped.
finished() {
  local rc=$?
  rm -rf "${WORK:?}"
  if [[ "$rc" -eq 0 && "$STEP" == finished ]]; then
    echo "drill: passed in ${SECONDS}s"
    return 0
  fi
  echo "drill: stopped at the step $STEP" >&2
  exit "$((rc == 0 ? 1 : rc))"
}

main() {
  if [[ "${1:-}" == --list ]]; then
    printf '%s\n' "$STEPS" | tr ' ' '\n'
    return
  fi
  if [[ "${GITHUB_ACTIONS:-}" != true && "${DRILL_DISPOSABLE:-}" != 1 ]]; then
    echo "drill: this changes \$HOME. Run it on a disposable machine, with DRILL_DISPOSABLE=1." >&2
    return 2
  fi
  WORK="$(mktemp -d)"
  trap finished EXIT
  # As somebody's own machine, not as a container.
  export DOTFILES_CONTAINER=0 NO_COLOR=1
  for STEP in $STEPS; do
    echo "== $STEP"
    "step_$STEP" </dev/null
  done
  STEP=finished
}

main "$@"

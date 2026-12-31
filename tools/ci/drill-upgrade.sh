#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The upgraded home, with nothing faked: on a fresh machine, install the last
# public release the way people do, use it, update it with its own command to
# the archive built from this commit, and look at what its owner then has.
# tests/integration/test_upgraded_home.sh asks the same of stand-ins, in seconds.
#
#   tools/ci/drill-upgrade.sh mise ARCHIVE     # mise and the release's install.sh,
#                                              # updated by `dot system update`
#   tools/ci/drill-upgrade.sh clone ARCHIVE    # the installer and ~/.dotfiles,
#                                              # updated by `dot config update`
#   tools/ci/drill-upgrade.sh --list           # the steps, in order
#   tools/ci/drill-upgrade.sh --pin VERSION    # note a public release's digests
#
# ARCHIVE is dot-<version>.tar.gz, from tools/release/build-release.sh. Two
# things cannot be real before the release is public: GitHub's answer to "which
# release is the newest?", which release-stand-in.py (for mise) and a local
# repository with the new tag (for git) give in its place; and the release's
# signature, so the update, and only it, runs with DOTFILES_INSECURE=1. Both are
# environment variables of that one command. The release it starts from comes
# from GitHub, signed, and has to match upgrade-from.sha256 as well.
#
# It runs only on a disposable machine, a CI runner or one where you set
# DRILL_DISPOSABLE=1. It needs git, curl, python3, zsh, bash 5 and fish, and on
# Linux a systemd user manager. Bash 3.2 compatible: a Mac starts it with that.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
STEPS="install schedule remember old_shells update prune new_shells old_shells_again jobs doctor second_apply rollback"
SHELLS="${DRILL_SHELLS:-zsh bash fish}"
REPO="sebastienrousseau/dotfiles"
TOOL="github:$REPO"
PINS="$ROOT/tools/ci/upgrade-from.sha256"
BUDGET="${DRILL_BUDGET:-600}"
STEP=start
PIDS=""
EXTRA=()

# shellcheck source=../../lib/dot/provision-state.sh
source "$ROOT/lib/dot/provision-state.sh"
# shellcheck source=../../plugins/doctor/libexec/diagnose/jobs.sh
source "$ROOT/plugins/doctor/libexec/diagnose/jobs.sh"

fail() {
  printf 'drill: %s\n' "$*" >&2
  return 1
}

# same EXPECTED ACTUAL WHAT: stop the drill unless they are equal.
same() { [[ "$1" == "$2" ]] || fail "$3: expected \"$1\", got \"$2\""; }

upgrade_state() { python3 "$ROOT/tools/ci/upgrade-state.py" "$@"; }

# --- What is downloaded, and what it has to be --------------------------------

sha256_of() { { sha256sum "$1" 2>/dev/null || shasum -a 256 "$1"; } | awk '{ print $1 }'; }

# pinned NAME: the digest upgrade-from.sha256 has for that file.
pinned() {
  local sha
  sha="$(awk -v name="$1" '$2 == name { print $1 }' "$PINS")"
  [[ "$sha" =~ ^[0-9a-f]{64}$ ]] ||
    fail "$PINS has no digest for $1. Add it: bash tools/ci/drill-upgrade.sh --pin <version>" || return 1
  printf '%s\n' "$sha"
}

# fetch URL SHA256: download a file into $WORK and print its path, or fail when
# it is not the one that was pinned.
fetch() {
  local file="$WORK/${1##*/}"
  curl --proto '=https' --tlsv1.2 -fsSL --retry 3 -o "$file" "$1"
  same "$2" "$(sha256_of "$file")" "the SHA-256 of ${1##*/}" || return 1
  printf '%s\n' "$file"
}

# pin VERSION: add the digests of a public release, whose build attestations
# GitHub confirms, to upgrade-from.sha256.
pin() {
  local file
  [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "--pin takes a version, X.Y.Z" || return 2
  WORK="$(mktemp -d)"
  for file in "dot-$1.tar.gz" "dotfiles-install-$1.sh"; do
    gh release download "v$1" --repo "$REPO" --pattern "$file" --dir "$WORK"
    gh attestation verify "$WORK/$file" --repo "$REPO" >/dev/null
    grep -q "  $file\$" "$PINS" || printf '%s  %s\n' "$(sha256_of "$WORK/$file")" "$file" >>"$PINS"
  done
  rm -rf "${WORK:?}"
}

# --- Being the owner of this computer -----------------------------------------

# login SHELL COMMAND: COMMAND in a new login of SHELL, which starts in the home
# directory, with nothing of this run's environment but what a session has.
# EXTRA: more of it. Interactive
# shells talk; what a step wants to know, COMMAND writes to a file.
login() (
  cd "$HOME" || exit 1
  env -i HOME="$HOME" USER="$(id -un)" LOGNAME="$(id -un)" SHELL="$(command -v "$1")" \
    TERM=dumb LANG=en_US.UTF-8 NO_COLOR=1 DOTFILES_CONTAINER=0 \
    PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin \
    ${XDG_RUNTIME_DIR:+XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR"} ${GH_TOKEN:+GH_TOKEN="$GH_TOKEN"} \
    ${EXTRA[@]+"${EXTRA[@]}"} "$(command -v "$1")" -lic "$2" </dev/null
)

# version_in SHELL: what `dot --version` says in a new login; what it warns of
# is in $WORK/warned.
version_in() {
  rm -f "$WORK/said" "$WORK/warned" # our zsh writes over no file (noclobber)
  login "$1" "dot --version >'$WORK/said' 2>'$WORK/warned'" >"$WORK/login.log" 2>&1 || true
  [[ ! -s "$WORK/said" ]] || { cat "$WORK/said" && return; }
  cat "$WORK/warned" "$WORK/login.log" 2>/dev/null | tail -n 5
}

# ask_doctor NAME: its report in $WORK/NAME.json, its exit status in NAME.rc.
ask_doctor() {
  login zsh "dot doctor --json >'$WORK/$1.json' 2>'$WORK/$1.err'; echo \$? >'$WORK/$1.rc'" >/dev/null 2>&1 || true
  python3 -m json.tool "$WORK/$1.json" >/dev/null || {
    cat "$WORK/$1.err" >&2
    fail "dot doctor --json gave no report"
  }
}

# managed: the paths of every file chezmoi manages.
managed() { PATH="$HOME/.local/bin:$PATH" chezmoi managed --include=files,symlinks --path-style=absolute; }

# --- The steps ----------------------------------------------------------------

# mise_binary: the mise a new user gets today, with the digest CI pins.
mise_binary() {
  local action="$ROOT/.github/actions/mise-toolchain/action.yml" key=LINUX_X64 target=linux-x64 version file
  [[ "$(uname -s)" != Darwin ]] || key=MACOS_ARM64 target=macos-arm64
  version="$(sed -n 's/^ *MISE_VERSION: "\(.*\)"$/\1/p' "$action")"
  file="$(fetch "https://github.com/jdx/mise/releases/download/v$version/mise-v$version-$target.tar.gz" \
    "$(sed -n "s/^ *MISE_SHA256_$key: //p" "$action")")" || return 1
  mkdir -p "$HOME/.local/bin"
  tar -xzf "$file" -C "$WORK" mise/bin/mise
  install -m 0755 "$WORK/mise/bin/mise" "$HOME/.local/bin/mise"
}

# install_with_mise: "With mise" in docs/manual/02-tutorials/07-install-methods.md.
# What mise put there has to be what the pinned archive holds.
install_with_mise() {
  local archive
  archive="$(fetch "https://github.com/$REPO/releases/download/v$OLD/dot-$OLD.tar.gz" "$(pinned "dot-$OLD.tar.gz")")" || return 1
  mise_binary
  export PATH="$HOME/.local/bin:$PATH"
  cd "$HOME"
  mise use -g --pin "${TOOL}[asset_pattern=dot-*.tar.gz,minimum_release_age=0s]@$OLD"
  OLD_TREE="$(mise where "$TOOL")"
  tar -xzf "$archive" -C "$WORK"
  diff -r --exclude='.mise*' "$WORK/dot-$OLD" "$OLD_TREE" >&2 || fail "mise did not install the pinned archive" || return 1
  bash "$OLD_TREE/install.sh" --provision
}

# install_with_clone: the README's Install block, for the last public release.
install_with_clone() {
  local installer
  installer="$(fetch "https://github.com/$REPO/releases/download/v$OLD/dotfiles-install-$OLD.sh" \
    "$(pinned "dotfiles-install-$OLD.sh")")" || return 1
  bash "$installer" --provision
  export PATH="$HOME/.local/bin:$PATH"
}

# settle: wait for what the setup goes on installing in the background.
settle() {
  local state from=$SECONDS
  state="$(provision_state_dir)"
  while provision_running "$state"; do
    ((SECONDS - from < ${DRILL_FINISH:-240})) ||
      fail "still installing after $((SECONDS - from))s: $(provision_left "$state")" || return 1
    sleep 2
  done
}

step_install() {
  [[ ! -e "$HOME/.dotfiles" && ! -e "$HOME/.local/bin/dot" ]] ||
    fail "there is a dot here already: this is not a fresh machine" || return 1
  "install_with_$WAY"
  settle
  same "dot $OLD" "$(version_in zsh)" "dot --version, once $OLD is installed"
}

# The one job that people switch on themselves.
step_schedule() { login zsh 'dot system schedule set weekly'; }

step_remember() {
  ask_doctor before
  managed | upgrade_state snapshot >"$WORK/before"
  echo "drill: dot doctor exits $(cat "$WORK/before.rc"); $(wc -l <"$WORK/before" | tr -d ' ') managed files"
}

# A shell of each kind that is open during the update. It has already run dot,
# so it remembers where dot was.
step_old_shells() {
  local shell wait_for first i
  for shell in $SHELLS; do
    # Up to 0.2.580, bash did not find dot where there is a ~/.bash_profile, as
    # on GitHub's Ubuntu. The person of this drill typed it; new_shells does not.
    first=""
    [[ "$shell" != bash ]] || first='PATH="$HOME/.local/bin:$PATH"; '
    wait_for="while [ ! -e '$WORK/go' ]; do sleep 1; done"
    [[ "$shell" != fish ]] || wait_for="while not test -e '$WORK/go'; sleep 1; end"
    login "$shell" "${first}dot --version >'$WORK/old-$shell.first'; $wait_for; dot --version >'$WORK/old-$shell.now'; echo done >'$WORK/old-$shell.done'" \
      >"$WORK/old-$shell.log" 2>&1 &
    for ((i = 0; i < 60; i++)); do
      [[ ! -s "$WORK/old-$shell.first" ]] || break
      sleep 1
    done
    same "dot $OLD" "$(cat "$WORK/old-$shell.first" 2>/dev/null)" "dot --version in $shell, before the update"
  done
}

# newest_for_mise, newest_for_clone: have the old release find this commit's
# release where it looks for the newest one. Sets EXTRA and COMMAND.
newest_for_mise() {
  local url api="https://api.github.com/repos/$REPO/releases" files="https://github.com/$REPO/releases/download"
  python3 "$ROOT/tools/ci/release-stand-in.py" "$NEW" "$ARCHIVE" >"$WORK/address" 2>"$WORK/requests" &
  PIDS="$PIDS $!"
  until [[ -s "$WORK/address" ]]; do
    kill -0 "$!" 2>/dev/null || fail "the stand-in for GitHub did not start" || return 1
    sleep 1
  done
  url="$(cat "$WORK/address")"
  # The Neovim plugins are other projects' code, and minutes of downloads.
  EXTRA=(DOTFILES_INSECURE=1 NVIM_APPNAME=drill-without-nvim
    "MISE_URL_REPLACEMENTS={\"$api\":\"$url/releases\",\"$files\":\"$url/download\"}")
  COMMAND="dot system update"
}

newest_for_clone() {
  local origin="$WORK/next.git"
  git init -q --bare "$origin"
  git -C "$origin" fetch -q --depth=1 "file://$ROOT" HEAD
  git -C "$origin" -c user.name=Drill -c user.email=drill@example.invalid -c tag.gpgsign=false \
    tag -a "v$NEW" -m "v$NEW" FETCH_HEAD
  EXTRA=(DOTFILES_INSECURE=1 GIT_CONFIG_COUNT=1 "GIT_CONFIG_KEY_0=url.file://$origin.insteadOf"
    "GIT_CONFIG_VALUE_0=https://github.com/$REPO.git")
  COMMAND="dot config update"
}

# A phase of `dot system update` that is not ours (a tool that did not download)
# is a warning: the released command runs, and it cannot be changed any more.
step_update() {
  local rc=0
  "newest_for_$WAY"
  login zsh "$COMMAND" >"$WORK/update.log" 2>&1 || rc=$?
  EXTRA=()
  cat "$WORK/update.log"
  if ((rc != 0)); then
    [[ "$WAY" == mise ]] && ! grep -q 'Dotfiles .*log tail' "$WORK/update.log" ||
      fail "$COMMAND exited $rc" || return 1
    echo "::warning::$COMMAND of $OLD exited $rc, though its Dotfiles phase passed"
  fi
  same "dot $NEW" "$("$HOME/.local/bin/dot" --version)" "dot --version, after $COMMAND"
}

# The release before is what a clean-up removes.
step_prune() {
  login zsh 'cd && MISE_YES=1 mise prune'
  [[ "$WAY" != mise || ! -e "$OLD_TREE" ]] || fail "$OLD_TREE is still there after a prune"
}

# The old release cannot be mended any more, but this one starts without a word.
# A ~/.bash_profile that hides our ~/.profile, as GitHub's Ubuntu has one, is
# the owner's: dot changes nothing there, dot doctor says which line to add, and
# the person of this drill adds it.
step_new_shells() {
  local shell
  ask_doctor shells
  if grep -q '/\.bash_profile hides .* add this line to it: \. ~/\.profile' "$WORK/shells.json"; then
    echo "drill: adding the line that dot doctor asks for to ~/.bash_profile"
    echo '. ~/.profile' >>"$HOME/.bash_profile"
  fi
  for shell in $SHELLS; do
    same "dot $NEW" "$(version_in "$shell")" "dot --version in a new $shell"
    same "" "$(cat "$WORK/warned")" "what a new $shell has dot warn of"
  done
}

step_old_shells_again() {
  local shell i
  : >"$WORK/go"
  for shell in $SHELLS; do
    for ((i = 0; i < 60; i++)); do
      [[ ! -e "$WORK/old-$shell.done" ]] || break
      sleep 1
    done
    same "dot $NEW" "$(cat "$WORK/old-$shell.now" 2>/dev/null)" "dot --version in a $shell from before the update"
  done
}

# launchd_field TARGET FIELD: "runs", "state" or "last exit code" of an agent.
launchd_field() { launchctl print "$1" 2>/dev/null | awk -F' = ' -v key="$2" '{ sub(/^[ \t]*/, "", $1) } $1 == key { print $2; exit }'; }

# run_job_launchd NAME: have launchd run it once more, and print how it ended:
# 0 too for a service that has to stay up, and does.
run_job_launchd() {
  local target runs i
  target="gui/$(id -u)/com.sebastienrousseau.$1"
  if grep -q '<key>KeepAlive</key>' "$HOME/Library/LaunchAgents/com.sebastienrousseau.$1.plist"; then
    launchctl kickstart -k "$target" >/dev/null || return 1
    sleep 10
    [[ "$(launchd_field "$target" state)" != running ]] || { echo 0 && return; }
    echo "$(launchd_field "$target" "last exit code"), not running"
    return
  fi
  runs="$(launchd_field "$target" runs)"
  launchctl kickstart "$target" >/dev/null || return 1
  for ((i = 0; i < 60; i++)); do
    sleep 1
    [[ "$(launchd_field "$target" runs)" != "$runs" && "$(launchd_field "$target" state)" != running ]] || continue
    launchd_field "$target" "last exit code"
    return
  done
  echo "still running after 60s"
}

run_job_systemd() {
  systemctl --user start "$1.service" >&2 || true
  systemctl --user show -p ExecMainStatus "$1.service" | sed 's/^ExecMainStatus=//'
}

# installed_jobs: "scheduler name" of each job that the dotfiles installed here.
installed_jobs() {
  local name
  if [[ "$(uname -s)" == Darwin ]]; then
    for name in $DOCTOR_LAUNCHD_JOBS; do
      [[ ! -f "$HOME/Library/LaunchAgents/com.sebastienrousseau.$name.plist" ]] || echo "launchd $name"
    done
    return
  fi
  for name in $DOCTOR_SYSTEMD_JOBS; do
    ! systemctl --user is-enabled --quiet "$name.service" "$name.timer" 2>/dev/null || echo "systemd $name"
  done
}

step_jobs() {
  local kind name jobs
  jobs="$(installed_jobs)"
  [[ "$jobs" == *dot-maintenance* ]] || fail "the maintenance job is gone; there is: ${jobs:-none}" || return 1
  while read -r kind name; do
    echo "drill: $kind runs $name"
    same 0 "$("run_job_$kind" "$name")" "the exit status of $name"
  done <<<"$jobs"
}

step_doctor() {
  ask_doctor after
  echo "drill: dot doctor exits $(cat "$WORK/after.rc"), and did $(cat "$WORK/before.rc") before the update"
  upgrade_state doctor "$WORK/before.json" "$WORK/after.json" || fail "dot doctor has something new to say" || return 1
  (($(cat "$WORK/after.rc") <= $(cat "$WORK/before.rc"))) || fail "dot doctor passed before the update, and fails now"
}

step_second_apply() {
  managed | upgrade_state snapshot >"$WORK/updated"
  login zsh 'dot config apply'
  managed | upgrade_state snapshot >"$WORK/applied"
  upgrade_state same "$WORK/updated" "$WORK/applied" || fail "a second apply changed files"
}

# With mise, the release that the old ~/.local/bin/dot starts is gone, so dot
# keeps the new one, and says so.
step_rollback() {
  local kept="" backups="$HOME/.local/share/dotfiles/backups" saved
  [[ "$WAY" != mise ]] || kept="$HOME/.local/bin/dot"
  login zsh 'dot doctor rollback --force'
  saved="$(find "$backups" -name .undone | head -n 1)"
  [[ -n "$saved" ]] || fail "no backup in $backups was rolled back" || return 1
  upgrade_state restored "$WORK/before" "${saved%/*}/.backup_manifest" ${kept:+"$kept"} || fail "the rollback left files changed" || return 1
  same "dot $NEW" "$(version_in zsh)" "dot --version, after the rollback"
}

# --- The drill ----------------------------------------------------------------

# finished: stop what this drill started; the last line of the log.
finished() {
  local rc=$?
  : >"$WORK/go" # what the old shells wait for
  # shellcheck disable=SC2086 # a list of process ids
  [[ -z "$PIDS" ]] || kill $PIDS 2>/dev/null || true
  if [[ "$rc" -eq 0 && "$STEP" == finished ]]; then
    rm -rf "${WORK:?}"
    echo "drill: passed in ${SECONDS}s"
    return 0
  fi
  echo "drill: stopped at the step $STEP after ${SECONDS}s; its files are in $WORK" >&2
  exit "$((rc == 0 ? 1 : rc))"
}

# disposable: a machine that is nobody's, so its home may be written to.
disposable() {
  [[ "${GITHUB_ACTIONS:-}" == true || "${DRILL_DISPOSABLE:-}" == 1 ]] ||
    fail "this installs the dotfiles into $HOME; on a machine you can throw away, set DRILL_DISPOSABLE=1" || return 2
}

# prepare WAY ARCHIVE: the two releases, and whether this is the place.
prepare() {
  WAY="$1" ARCHIVE="$2"
  [[ "$WAY" == mise || "$WAY" == clone ]] && [[ -f "$ARCHIVE" ]] ||
    fail "usage: drill-upgrade.sh mise|clone dot-<version>.tar.gz" || return 2
  ARCHIVE="$(cd "$(dirname "$ARCHIVE")" && pwd)/${ARCHIVE##*/}"
  NEW="${ARCHIVE##*/dot-}"
  NEW="${NEW%.tar.gz}"
  OLD="$(sed -n 's/^previous_dotfiles_version = "\(.*\)"$/\1/p' "$ROOT/defaults/.chezmoidata.toml")"
  pinned "dot-$OLD.tar.gz" >/dev/null && pinned "dotfiles-install-$OLD.sh" >/dev/null || return 1
  disposable
}

main() {
  local from
  case "${1:-}" in
    --list)
      printf '%s\n' "$STEPS" | tr ' ' '\n'
      return
      ;;
    --pin)
      pin "${2:-}"
      return
      ;;
  esac
  prepare "${1:-}" "${2:-}" || return $?
  WORK="$(mktemp -d)"
  trap finished EXIT
  # As somebody's own machine, not as a container.
  export DOTFILES_CONTAINER=0 NO_COLOR=1
  echo "drill: from $OLD to $NEW, installed with $WAY"
  for STEP in $STEPS; do
    from=$SECONDS
    echo "== $STEP"
    "step_$STEP" </dev/null
    echo "-- $STEP took $((SECONDS - from))s"
  done
  ((SECONDS <= BUDGET)) || fail "it took ${SECONDS}s, over its ${BUDGET}s budget"
  STEP=finished
}

main "$@"

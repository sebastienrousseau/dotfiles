#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# changing-cases.sh: what the `do-` cases of run-cases.txt run in.
# Sourced by dot_command_bench.sh; inherits set -euo pipefail.
#
# A `do-` case changes something, so every run of it gets:
#   * a new home, copied from a small one (put_things_back);
#   * the state the command needs, from a function named after the case, if
#     there is one: before_do_session_stop for do-session-stop;
#   * a copy of this repository to write to, not the repository;
#   * only the programs of TOOLS on PATH, and stand-ins for those that would
#     reach the network, the system or an agent.
# None of that is in its time.

# Programs the commands may really run: they read, or write where they are told.
TOOLS="awk base64 basename bash cat chmod cksum cmp column comm cp cut date df diff dirname du egrep env expr
 false file find flock git grep gunzip gzip head hostname id install jq kill ln locale ls md5sum mkdir mkfifo
 mktemp mv nohup nproc od paste perl printf ps python3 readlink realpath rm rmdir sed seq setsid sh
 sha256sum shasum sleep sort stat stty tac tail tar tee test timeout touch tput tr true tty uname uniq wc which whoami
 xargs yes zstd"
# Programs that say yes and do nothing (stand_in).
STAND_INS="age age-keygen brew bun claude codex crontab curl defaults dscacheutil fc-cache gh gsettings
 gum herdr-core killall launchctl mise nix npm osascript pgrep pipx resolvectl rsync sops ssh ssh-add ssh-keygen sudo swaybg
 systemctl tmux ufw unzip uv"

# real_path_of PROGRAM: where it is, passing over the shims of mise, which
# look for their settings in the home directory.
real_path_of() {
  local path
  while IFS= read -r path; do
    [[ "$path" == */shims/* ]] || {
      printf '%s\n' "$path"
      return
    }
  done < <(type -aP "$1")
}

# stand_in: the one script that every stand-in is a link to. It writes the
# file it is told to, so that the command goes on as with the program.
stand_in() {
  cat <<'SH'
#!/bin/sh
case "${0##*/} ${1:-}" in
  *" --version") echo "1.0.0" ;;
  "gum "* | "launchctl print") exit 1 ;; # the job is not loaded
  "chezmoi source-path") echo "$CHEZMOI_SOURCE_DIR/defaults" ;;
  "claude --print") echo "test: a probe" ;;
  "age-keygen -y") echo "age1probe" ;;
  "ssh-keygen -s") for key; do :; done; echo "a certificate" >"${key%.pub}-cert.pub" ;;
  "unzip "*)
    while [ "$1" != -d ]; do shift; done
    echo "a font" >"$2/Probe.ttf"
    ;;
  "age "* | "age-keygen "* | "curl "*)
    from=/dev/null to=/dev/stdout
    [ "${0##*/}" != age ] || from=sealed
    while [ $# -gt 0 ]; do
      case "$1" in
        -o | --output) to="$2" && shift ;;
        file://*) from="${1#file://}" ;;
        *.zip) from=- ;;
        */SHA-256.txt) from=sums ;;
      esac
      shift
    done
    case "$from" in
      -) echo "a font" >"$to" ;;
      sealed) echo "age-encryption.org/v1" >"$to" ;;
      sums)
        sum="$(echo "a font" | { sha256sum 2>/dev/null || shasum -a 256; })"
        for font in JetBrainsMono FiraCode Iosevka; do echo "${sum%% *}  $font.zip"; done >"$to"
        ;;
      *) cat "$from" >"$to" ;;
    esac
    ;;
esac
SH
}

# make_workshop: the programs, the repository and the home that every `do-`
# case starts from. Call it before PATH and HOME change.
make_workshop() {
  local name path
  WORKSHOP="$BENCH_SANDBOX/workshop"
  mkdir -p "$WORKSHOP/tools" "$WORKSHOP/source" "$WORKSHOP/first"
  for name in $TOOLS; do
    path="$(real_path_of "$name")"
    [[ -z "$path" ]] || ln -s "$path" "$WORKSHOP/tools/$name"
  done
  stand_in >"$WORKSHOP/tools/chezmoi"
  chmod +x "$WORKSHOP/tools/chezmoi"
  for name in $STAND_INS; do ln -s chezmoi "$WORKSHOP/tools/$name"; done
  for name in .chezmoiroot CLAUDE.md bin defaults install lib plugins registry schemas scripts security templates tools; do
    [[ ! -e "$REPO_ROOT/$name" ]] || cp -R "$REPO_ROOT/$name" "$WORKSHOP/source/"
  done
  find "$WORKSHOP/source" -type d -name __pycache__ -prune -exec rm -rf {} +
  cp -R "$BENCH_SANDBOX/.config" "$BENCH_SANDBOX/.local" "$BENCH_SANDBOX/.cache" "$WORKSHOP/first/"
  ln -s "$WORKSHOP/source" "$WORKSHOP/first/.dotfiles"
}

# put_things_back ID: a new home for the next run of the case, with the state
# it needs. Fails when that state could not be made.
put_things_back() {
  local before="before_${1//-/_}"
  rm -rf "${WORKSHOP:?}/home"
  cp -R "$WORKSHOP/first" "$WORKSHOP/home"
  mkdir -p "$WORKSHOP/home/work" "$WORKSHOP/home/tmp"
  ! declare -F "$before" >/dev/null || (cd "$WORKSHOP/home/work" && in_workshop "$before") >/dev/null 2>&1
}

# in_workshop COMMAND...: run it with the workshop's home, programs and copy
# of the repository.
in_workshop() {
  local -x HOME="$WORKSHOP/home" PATH="$WORKSHOP/tools" CHEZMOI_SOURCE_DIR="$WORKSHOP/source"
  local -x XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share"
  local -x XDG_STATE_HOME="$HOME/.local/state" XDG_CACHE_HOME="$HOME/.cache" TMPDIR="$HOME/tmp"
  # Without them `dot system settings apply` changes nothing.
  local -x DOTFILES_TUNING=1 DOTFILES_PROFILE=laptop XDG_RUNTIME_DIR="$HOME/tmp"
  "$@"
}

# ── What a case needs to be there ────────────────────────────────────────

run_dot() { "$BASH" "$WORKSHOP/source/bin/dot" "$@"; }

before_do_agent_delegate_run() {
  run_dot agent mode set ask --no-sandbox
  local profiles="$WORKSHOP/source/defaults/dot_config/dotfiles/agent-profiles.json"
  jq '.delegation.enabled = true | .profiles[].canDelegate = true' "$profiles" >profiles.json
  cp profiles.json "$profiles"
}
before_do_agent_skill_install() {
  mkdir -p probe
  printf -- '---\nname: probe\ndescription: A skill to install.\n---\n' >probe/SKILL.md
}
before_do_cli_hook_install() { mkdir -p "$HOME/.claude" && echo '{}' >"$HOME/.claude/settings.json"; }
before_do_cli_hook_remove() { before_do_cli_hook_install && run_dot cli hook install; }
before_do_cli_remove() { run_dot cli install fm-bench-mod --yes; }
before_do_cli_update() { before_do_cli_remove; }
before_do_cli_new() { cp -R "$WORKSHOP/source" checkout; }
before_do_config_import() {
  mkdir -p "$HOME/.local/share/mise" && echo "a tool" >"$HOME/.local/share/mise/probe"
  tar --zstd -cf bundle.tar.zst -P "$HOME/.local/share/mise"
}
before_do_doctor_restore() {
  cd "$WORKSHOP/source" && [[ ! -e .git ]] || return 0
  git init -q . && git add CLAUDE.md && git -c user.name=probe -c user.email=probe@example.com commit -qm probe
}
# An apply that changed one file and made another.
before_do_doctor_rollback() {
  echo "as it was" >"$HOME/.probe"
  printf 'one\t.probe\none\t.probe-new\n' |
    "$BASH" -c 'set -euo pipefail; source "$1/lib/dot/generations.sh"; dot_gen_record apply' _ "$WORKSHOP/source"
  echo "changed" | tee "$HOME/.probe" >"$HOME/.probe-new"
}
before_do_fleet_apply() {
  mkdir -p "$HOME/.config/dotfiles"
  printf '[hosts.probe]\nssh = "user@probe"\n' >"$HOME/.config/dotfiles/fleet.toml"
}
before_do_config_save() { git init -q . && echo "a change" >file && git add file; }
before_do_secret_edit() {
  run_dot secret init
  run_dot secret new
}
before_do_secret_new() { run_dot secret init; }
before_do_secret_set() { run_dot secret init; }
before_do_secret_key_new() {
  run_dot secret init
  mkdir -p "$HOME/.ssh" && echo "a key" >"$HOME/.ssh/id_ed25519"
}
before_do_secret_cert_new() {
  mkdir -p "$HOME/.ssh"
  echo "a key" | tee "$HOME/.ssh/id_ed25519" "$HOME/.ssh/ca_key" >"$HOME/.ssh/id_ed25519.pub"
}
before_do_secret_cert_remove() {
  mkdir -p "$HOME/.ssh" && echo "a certificate" >"$HOME/.ssh/id_ed25519-cert.pub"
}
before_do_session_restore() { run_dot session new probe; }
before_do_session_stop() { run_dot session new probe; }
before_do_theme_set() {
  mkdir -p "$HOME/.local/bin"
  printf '#!/bin/sh\nexec "%s" "%s/source/plugins/theme/libexec/dot-theme-sync" "$@"\n' "$BASH" "$WORKSHOP" >"$HOME/.local/bin/dot-theme-sync"
  chmod +x "$HOME/.local/bin/dot-theme-sync"
}
before_do_theme_wallpaper_set() {
  mkdir -p "$HOME/Pictures/Wallpapers" && echo "a picture" >"$HOME/Pictures/Wallpapers/maui-dark.png"
}

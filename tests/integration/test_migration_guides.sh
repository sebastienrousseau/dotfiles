#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Runs the commands of every guide in docs/migration/, read from the guide
# itself, in a throwaway home that holds a small setup of the tool it is about
# (P1.40): the migration, the clean-up and the rollback. git, chezmoi, stow,
# yadm, gpg, rsync and zsh are the real ones; Home Manager, Nix and Mackup are
# stand-ins. DOT_REQUIRE_MIGRATION_TOOLS=1 (CI) fails where a tool is missing.

# No -e: one failed assertion must not hide the others.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck source=../framework/assertions.sh
source "$SCRIPT_DIR/../framework/assertions.sh"

GUIDES="$REPO_ROOT/docs/migration"
# Short, for gpg-agent's socket path; resolved, for macOS's /tmp.
WORK="$(cd "$(mktemp -d /tmp/dot-mig.XXXXXX)" && pwd -P)"
trap 'chmod -R u+w "${WORK:?}" 2>/dev/null || true; rm -rf "${WORK:?}"' EXIT
STUBS="$WORK/stubs"
HOME_DIR="$WORK/home"
OWN=(.bashrc .zshrc .gitconfig .config/nvim/init.lua)

# in_home <command> [args]: run it as the reader would, seeing nothing of the
# real home, session or environment.
in_home() {
  (cd "$HOME_DIR" && env -i HOME="$HOME_DIR" SSH_AUTH_SOCK="$WORK/run/no-agent" XDG_RUNTIME_DIR="$WORK/run" TMPDIR="$WORK/tmp" \
    PATH="$STUBS:$HOME_DIR/.local/bin:$WORK/tools:/usr/local/bin:/usr/bin:/bin" \
    LANG=C TERM=dumb NO_COLOR=1 DOTFILES_CONTAINER=0 DOTFILES_NONINTERACTIVE=1 \
    GIT_CONFIG_NOSYSTEM=1 GNUPGHOME="$HOME_DIR/.gnupg" MIG_WORK="$WORK" \
    installer_dir="$WORK/installer" "$@" </dev/null)
}

stub() {
  { printf '#!/usr/bin/env bash\n' && cat; } >"$STUBS/$1"
  chmod +x "${STUBS:?}/$1"
}

# The release as the installer would clone it: this working tree, without the
# archives it downloads and the scripts that change the machine.
build_release() {
  local release="$WORK/release"
  mkdir -p "$release" "$WORK/installer" "$WORK/run" "$WORK/tmp" "$WORK/tools"
  chmod 700 "${WORK:?}/run"
  (cd "$REPO_ROOT" && git ls-files -z | tar --null -T - -cf -) | tar -xf - -C "$release"
  rm -rf "${release:?}/defaults/.chezmoiscripts" "${release:?}"/defaults/.chezmoiexternal*
  find "$release/defaults" -name 'run_*' -type f -exec rm -f {} +
  git -C "$release" init -q
  git -C "$release" add -A -f
  git -C "$release" -c user.name=T -c user.email=t@example.com -c commit.gpgsign=false commit -qm release
  cat >"$WORK/installer/dotfiles-install.sh" <<EOF
source "$REPO_ROOT/install.sh"
clone_verified_source() {
  [[ ! -e "\$2" ]] || error "\$2 exists and is not empty"
  git clone -q "$release" "\$2"
}
main "\$@"
EOF
}

build_stubs() {
  local tool
  mkdir -p "$STUBS"
  ln -s "$(command -v chezmoi)" "$WORK/tools/chezmoi"
  # What would reach the machine or its session, or start a daemon.
  for tool in pueue pueued pkill killall systemctl launchctl osascript defaults \
    gsettings dconf dms qs niri mise curl wget; do
    echo 'exit 0' | stub "$tool"
  done
  stub home-manager <<'EOF'
case "$1" in
  generations) echo "2026-12-01 10:00 : id 7 -> /nix/store/x-home-manager-generation" ;;
  uninstall) find "$HOME" -type l -lname "$MIG_WORK/store/*" -exec rm {} + ;;
  *) exit 2 ;;
esac
EOF
  # Home Manager refuses to replace a real file unless told how to rename it.
  stub nix <<'EOF'
[[ "$1 $2 $3 $4" == "run home-manager/master -- switch" ]] || exit 2
cd "$MIG_WORK/store" || exit 1
find . -type f | while read -r f; do
  target="$HOME/${f#./}"
  if [[ -e "$target" ]]; then
    [[ "${5:-}" == -b ]] || { echo "Existing file '$target' is in the way" >&2; exit 1; }
    mv "$target" "$target.$6"
  fi
  ln -s "$MIG_WORK/store/${f#./}" "$target"
done
EOF
  stub mackup <<'EOF'
cd "$HOME/Dropbox/Mackup" || exit 1
case "$1 ${2:-}" in
  "link uninstall") find . -type f | while read -r f; do cp --remove-destination "$f" "$HOME/$f"; done ;;
  "link install") find . -type f | while read -r f; do ln -sf "$PWD/${f#./}" "$HOME/$f"; done ;;
  *) echo "Usage: mackup link (install|uninstall)" >&2; exit 2 ;;
esac
EOF
  cat >"$WORK/run-part.sh" <<'EOF'
set -E
shopt -s expand_aliases
trap 'echo "FAILED ($?): $BASH_COMMAND"' ERR
source "$1"
EOF
}

# own_text <path>: what the user's own copy of a file says.
own_text() {
  case "$1" in
    *.zshrc | *.bashrc) echo "alias mine='echo ${1##*/}'" ;;
    *.gitconfig) printf '[user]\n\tname = Mig\n\temail = mig@example.com\n' ;;
    *) echo "-- mine: ${1##*/}" ;;
  esac
}

# write_own <folder> <file>...: the user's own files, in that folder.
write_own() {
  local base="$1" f
  shift
  for f in "$@"; do
    mkdir -p "$(dirname "$base/$f")"
    own_text "$f" >"$base/$f"
  done
}

new_home() {
  chmod -R u+w "${HOME_DIR:?}" 2>/dev/null || true
  rm -rf "${HOME_DIR:?}" "${WORK:?}/store" "${WORK:?}/remote" "${WORK:?}/migrated"
  mkdir -p "$HOME_DIR/.config/nvim"
  write_own "$HOME_DIR" .gitconfig
}

setup_from_bare_git_repo() {
  write_own "$HOME_DIR" "${OWN[@]}"
  in_home bash -ec '
    git init -q --bare -b main .dotfiles
    git init -q --bare -b main "$MIG_WORK/remote"
    bare_git() { git --git-dir="$HOME/.dotfiles" --work-tree="$HOME" "$@"; }
    bare_git config status.showUntrackedFiles no
    bare_git add "$@"
    bare_git commit -qm "my files"
    bare_git remote add origin "$MIG_WORK/remote"
    bare_git push -q -u origin main
    bare_git branch work-laptop' setup "${OWN[@]}" >/dev/null
}

setup_from_gnu_stow() {
  write_own "$HOME_DIR" .zshrc
  write_own "$HOME_DIR/dotfiles" bash/.bashrc git/.gitconfig nvim/.config/nvim/init.lua
  in_home bash -ec 'rm .gitconfig; cd ~/dotfiles; stow */'
}

setup_from_yadm() {
  write_own "$HOME_DIR" .bashrc .zshrc .config/nvim/init.lua
  in_home bash -ec '
    mkdir -m 700 ~/.gnupg
    gpg --batch --quiet --passphrase "" --quick-generate-key mig@example.com default default never
    yadm init
    cp .gitconfig ".gitconfig##os.Linux"
    yadm add .bashrc .zshrc .config/nvim/init.lua ".gitconfig##os.Linux"
    yadm commit -qm "my files"
    yadm config yadm.gpg-recipient mig@example.com
    echo token >.my-token
    echo .my-token >.config/yadm/encrypt
    yadm encrypt
    rm .my-token' >/dev/null 2>&1
}

setup_from_plain_chezmoi() {
  write_own "$HOME_DIR" "${OWN[@]}"
  in_home bash -ec '
    chezmoi init
    chezmoi add "$@"
    chezmoi chattr +template .bashrc
    cd "$(chezmoi source-path)"
    echo README.md >.chezmoiignore
    git add -A
    git commit -qm "my files"' setup "${OWN[@]}" >/dev/null
}

setup_from_home_manager() {
  local f
  write_own "$WORK/store" "${OWN[@]}"
  for f in "${OWN[@]}"; do ln -sf "$WORK/store/$f" "$HOME_DIR/$f"; done
}

setup_from_mackup() {
  local f box="$HOME_DIR/Dropbox/Mackup"
  write_own "$box" "${OWN[@]}"
  for f in "${OWN[@]}"; do ln -sf "$box/$f" "$HOME_DIR/$f"; done
  printf '[storage]\nengine = dropbox\n' >"$HOME_DIR/.mackup.cfg"
}

setup_from_oh_my_zsh_and_prezto() {
  local omz="$HOME_DIR/.oh-my-zsh"
  mkdir -p "$omz/custom"
  # shellcheck disable=SC2016 # expanded by the fixture's own zsh
  echo 'for f in ~/.oh-my-zsh/custom/*.zsh; do source "$f"; done' >"$omz/oh-my-zsh.sh"
  echo "alias one='echo 1'" >"$omz/custom/one.zsh"
  echo "alias two='echo 2'" >"$omz/custom/two.zsh"
  echo 'source ~/.oh-my-zsh/oh-my-zsh.sh' >"$HOME_DIR/.zshrc"
}

setup_from_omarchy() {
  write_own "$HOME_DIR" "${OWN[@]}" .config/hypr/hyprland.conf .local/share/omarchy/version
}

setup_readme() {
  write_own "$HOME_DIR" "${OWN[@]}"
}

# run_part <guide> <part>: run that script of the guide; no command in it may
# fail, and no file may be reported missing.
run_part() {
  local out rc=0 problems
  test_start "$1: every command of the $2 part works"
  out="$(in_home bash "$WORK/run-part.sh" "$WORK/parts/$2.sh" 2>&1)" || rc=$?
  problems="$(grep -E '^(FAILED|MISSING)' <<<"$out" || true)"
  assert_equals "" "$problems" "no command of $1 ($2) may fail"
  if [[ -n "$problems" || "$rc" -ne 0 ]]; then
    printf '%s\n' "$out" | tail -n 25
  fi
  test_start "$1: the $2 part ends well"
  assert_equals "0" "$rc" "$1 ($2) must end with exit code 0"
}

assert_own() {
  local when="$1" f
  shift
  for f in "$@"; do
    test_start "$when: ~/$f is the user's own"
    assert_equals "$(own_text "$f")" "$(cat "$HOME_DIR/$f" 2>&1)" "$f must hold the text of the user"
  done
}

assert_managed() {
  local managed f
  managed="$(in_home chezmoi managed 2>&1)" || true
  for f in "$@"; do
    test_start "after the migration: ~/$f is managed"
    assert_equals "$f" "$(grep -Fx "$f" <<<"$managed" || true)" "chezmoi must manage ~/$f"
  done
}

assert_link() {
  test_start "after the rollback: ~/$1 is a link again"
  assert_equals "$2" "$(readlink "$HOME_DIR/$1" || true)" "$1 must be a link"
}

# assert_zsh <when> <alias> <output>: what an interactive zsh knows.
assert_zsh() {
  test_start "$1: zsh loads the alias $2"
  assert_equals "$3" "$(in_home zsh -ic "$2" 2>/dev/null | tail -n 1)" "zsh must load the user's alias"
}

check_migrated() {
  case "$1" in
    from-oh-my-zsh-and-prezto)
      assert_zsh "after the migration" one 1
      assert_zsh "after the migration" two 2
      ;;
    from-home-manager | from-omarchy) assert_managed .bashrc .config/nvim/init.lua ;;
    README | from-mackup)
      assert_own "after the migration" .config/nvim/init.lua
      assert_managed .config/nvim/init.lua
      ;;
    *)
      assert_own "after the migration" .bashrc .config/nvim/init.lua
      assert_managed .bashrc .gitconfig .config/nvim/init.lua
      ;;
  esac
  if [[ "$1" == from-yadm ]]; then
    test_start "from-yadm: the decrypted file is where the guide says"
    assert_equals "token" "$(cat "$HOME_DIR/.my-token" 2>&1)" "yadm decrypt writes under the home"
  fi
}

check_rolled_back() {
  case "$1" in
    from-oh-my-zsh-and-prezto)
      assert_zsh "after the rollback" one 1
      return 0
      ;;
    from-gnu-stow)
      assert_link .bashrc dotfiles/bash/.bashrc
      assert_link .gitconfig dotfiles/git/.gitconfig
      ;;
    from-home-manager) assert_link .bashrc "$WORK/store/.bashrc" ;;
    from-mackup) assert_link .bashrc "$HOME_DIR/Dropbox/Mackup/.bashrc" ;;
    from-omarchy) assert_own "after the rollback" .config/hypr/hyprland.conf ;;
  esac
  assert_own "after the rollback" .bashrc .config/nvim/init.lua
  if [[ "$1" != from-gnu-stow ]]; then
    assert_zsh "after the rollback" mine .zshrc
  fi
}

has_part() { grep -q '^[^#]' "$WORK/parts/$1.sh"; }

check_guide() {
  local guide="$1" extracted rc=0 setup
  setup="setup_$(printf %s "$guide" | tr A-Z- a-z_)"
  mkdir -p "$WORK/parts"
  test_start "$guide: no placeholder is left in a command"
  extracted="$(python3 "$SCRIPT_DIR/../framework/guide_blocks.py" "$GUIDES/$guide.md" "$WORK/parts" 2>&1)" || rc=$?
  assert_equals "0" "$rc" "the commands must run as written"
  [[ -z "$extracted" ]] || printf '%s\n' "$extracted"
  new_home
  "$setup"
  run_part "$guide" migrate
  check_migrated "$guide"
  if has_part cleanup; then
    cp -a "$HOME_DIR" "$WORK/migrated"
    run_part "$guide" cleanup
    # Stow's rollback also starts from the renamed tree; the others say to
    # roll back before the clean-up.
    if [[ "$guide" != from-gnu-stow ]]; then
      rm -rf "${HOME_DIR:?}"
      mv "$WORK/migrated" "$HOME_DIR"
    fi
  fi
  if has_part rollback; then
    run_part "$guide" rollback
    check_rolled_back "$guide"
  fi
  in_home gpgconf --kill all >/dev/null 2>&1 || true
}

# tools_for <guide>: the tools it needs beyond git and python3.
tools_for() {
  case "$1" in
    from-gnu-stow) echo "chezmoi stow" ;;
    from-yadm) echo "chezmoi yadm gpg age zsh" ;;
    from-plain-chezmoi) echo "chezmoi rsync age zsh" ;;
    from-mackup) echo "chezmoi age zsh" ;;
    *) echo "chezmoi zsh" ;;
  esac
}

missing_tools() {
  local tool
  for tool in $(tools_for "$1"); do
    command -v "$tool" >/dev/null 2>&1 || printf '%s ' "$tool"
  done
}

main() {
  local path guide missing
  for path in "$GUIDES"/${ONLY_GUIDE:-*}.md; do
    guide="$(basename "$path" .md)"
    missing="$(missing_tools "$guide")"
    if [[ -z "$missing" ]]; then
      [[ -d "$WORK/release" ]] || { build_release && build_stubs; }
      check_guide "$guide"
    elif [[ "${DOT_REQUIRE_MIGRATION_TOOLS:-0}" == 1 ]]; then
      test_start "$guide: its tools are installed"
      assert_equals "" "$missing" "CI must install these"
    else
      test_skip "$guide needs $missing"
    fi
  done
}

main
print_summary

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016
# The provisioning scripts for Flatpak apps and for the login shell: they stop
# when a step fails, so that `install.sh --provision` can say so. Their own
# `set -euo pipefail` once stood at the end of a comment, where it does nothing.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  test_start "provisioning_scripts"
  test_skip "chezmoi is not installed"
  print_summary
  exit 0
fi

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/provision-stops.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "${WORK:?}/bin" "${WORK:?}/home/.config/flatpak"

# rendered FILE SYSTEM: the script as it is on that system.
rendered() {
  sed "s/\.chezmoi\.os/\"$2\"/g" "$1" | HOME="$WORK/home" chezmoi --source "$REPO_ROOT/defaults" execute-template
}

# stub NAME: a command that records its words, then runs its stdin.
stub() {
  { printf '#!/bin/sh\necho "%s $*" >>"%s/calls"\n' "$1" "$WORK" && cat; } >"${WORK:?}/bin/$1"
  chmod +x "${WORK:?}/bin/$1"
}

# run SCRIPT [VAR=value...]: sets OUT, RC and CALLS.
run() {
  rendered "$REPO_ROOT/install/provision/$1.sh.tmpl" linux |
    sed "s|/etc/shells|$WORK/shells|g" >"$WORK/run.sh"
  : >"$WORK/calls"
  RC=0
  OUT="$(env -i HOME="$WORK/home" USER=ada PATH="$WORK/bin:/usr/bin:/bin" "${@:2}" bash "$WORK/run.sh" 2>&1)" || RC=$?
  CALLS="$(cat "$WORK/calls")"
}

test_start "every_provisioning_script_begins_as_it_should"
for script in "$REPO_ROOT"/install/provision/*.tmpl; do
  for system in linux darwin; do
    text="$(rendered "$script" "$system")"
    assert_equals "#!/usr/bin/env bash|" "${text%%$'\n'*}|$(grep '^#.*set -e' <<<"$text")" \
      "${script##*/} on $system, and no comment swallows a command"
  done
done

FLATPAK=run_onchange_20-linux-flatpak
stub flatpak <<<'[ "$1" != install ] || exit "${INSTALL_RC:-0}"'
test_start "flatpak_apps_are_installed_from_the_list"
run "$FLATPAK"
assert_equals "0|" "$RC|$CALLS" "without a list, nothing"
printf '# mine\n\norg.one.App\norg.two.App\n' >"$WORK/home/.config/flatpak/flatpak.list"
run "$FLATPAK"
assert_equals "0|flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install -y flathub org.one.App org.two.App" "$RC|$CALLS" "with one, what it names"
assert_contains "Flatpak apps installed." "$OUT" "and it says so"

test_start "a_flatpak_app_that_fails_is_not_called_installed"
run "$FLATPAK" INSTALL_RC=7
assert_equals "7|" "$RC|$(grep 'apps installed' <<<"$OUT")" "the failure reaches the installer"

stub fish <<<'exit 0'
stub zsh <<<'exit 0'
stub chsh <<<'exit "${CHSH_RC:-0}"'
for shell in fish zsh; do
  SHELL_SCRIPT="run_once_install_$shell"
  ON="DOTFILES_SET_$(tr '[:lower:]' '[:upper:]' <<<"$shell")=1"
  stub sudo <<<'exec "$@"'

  test_start "${shell}_becomes_the_login_shell_only_when_asked"
  echo /bin/sh >"$WORK/shells"
  run "$SHELL_SCRIPT" SHELL=/bin/sh
  assert_equals "0||/bin/sh" "$RC|$CALLS|$(cat "$WORK/shells")" "nothing changes without $ON"
  run "$SHELL_SCRIPT" SHELL=/bin/sh "$ON"
  run "$SHELL_SCRIPT" SHELL=/bin/sh "$ON"
  assert_equals "0|chsh -s $WORK/bin/$shell ada|/bin/sh
$WORK/bin/$shell" "$RC|$CALLS|$(cat "$WORK/shells")" "it is made known once, then chosen"
  run "$SHELL_SCRIPT" SHELL="$WORK/bin/$shell" "$ON"
  assert_equals "0|" "$RC|$CALLS" "and left alone once it is"

  test_start "${shell}_that_cannot_be_made_known_is_not_chosen"
  echo /bin/sh >"$WORK/shells"
  chmod a-w "${WORK:?}/shells"
  stub sudo <<<'exit 1'
  if [[ -w "$WORK/shells" ]]; then
    test_skip "root may write any file"
  else
    run "$SHELL_SCRIPT" SHELL=/bin/sh "$ON"
    assert_equals "1|sudo tee -a $WORK/shells" "$RC|$CALLS" "a login shell the system does not know locks a person out"
  fi
  chmod u+w "${WORK:?}/shells"
done

print_summary

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# A computer that was upgraded, not freshly installed, for tests to run `dot`
# on: the dotfiles are release 9.9.1, installed by mise, release 9.9.2 is out,
# and ~/.dotfiles still holds the checkout of an old release. Both releases are
# this checkout's code. No network and no chezmoi: mise, chezmoi, launchctl and
# systemctl are stand-ins that do to the files what the real ones would, as far
# as these tests need, and write down each call.
#
# Usage: upgraded_home DIR, then: on_home [NAME=value...] COMMAND...
# upgraded_home sets, all below DIR: H (the home), TREES (mise's installs of
# the dotfiles) and CALLS (the calls the stand-ins got).
# Sourced by tests; inherits their options.

UPGRADED_HOME_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# _uh_release VERSION DIR: what the release archive of this checkout holds, as
# far as `dot` reads it.
_uh_release() {
  local file
  mkdir -p "$2"
  (cd "$UPGRADED_HOME_REPO" && cp -R .chezmoiroot bin defaults install install.sh lib package.json plugins schemas scripts share "$2/")
  for file in bin/dot defaults/.chezmoidata.toml package.json; do
    sed -e "s/^VERSION=\"[0-9.]*\"/VERSION=\"$1\"/" -e "s/^dotfiles_version = \"[0-9.]*\"/dotfiles_version = \"$1\"/" \
      -e "s/\"version\": \"[0-9.]*\"/\"version\": \"$1\"/" "$UPGRADED_HOME_REPO/$file" >"$2/$file"
  done
}

# _uh_old_checkout DIR: the checkout an old release was installed from, with
# pins of its time. A script of it that runs says so.
_uh_old_checkout() {
  local git=(git -C "$1" -c user.name=Test -c user.email=test@example.invalid -c commit.gpgsign=false -c tag.gpgsign=false)
  mkdir -p "$1/bin" "$1/defaults/dot_config/mise/conf.d" "$1/lib/dot" "$1/plugins/doctor/libexec"
  printf 'defaults\n' >"$1/.chezmoiroot"
  printf 'old notes\n' >"$1/README.md"
  printf '[tools]\n"node" = "20.0.0"\n"aqua:charmbracelet/crush" = "0.1.0"\n' >"$1/defaults/dot_config/mise/conf.d/00-dotfiles.toml"
  printf 'dotfiles_version = "0.2.500"\n\n[ai_tools]\n"aqua:charmbracelet/crush" = "0.1.0"\n' >"$1/defaults/.chezmoidata.toml"
  printf '#!/bin/sh\necho "OLD CHECKOUT RAN: $0"\n' | tee "$1/bin/dot" "$1/lib/dot/ui.sh" "$1/install.sh" >"$1/plugins/doctor/libexec/diagnose.sh"
  chmod +x "$1/bin/dot" "$1/install.sh"
  git init -q "$1"
  "${git[@]}" add -A
  "${git[@]}" commit -qm "an old release"
  "${git[@]}" tag v0.2.500
  printf 'newer notes\n' >"$1/README.md"
  "${git[@]}" commit -qam "a later change"
}

# _uh_standins DIR: the commands dot calls. FAIL_APPLY=1, FAIL_INSTALL=1 and
# FAIL_BOOTSTRAP=N (that many times) make one fail; MISSING names the tools
# that are not installed.
_uh_standins() {
  mkdir -p "$1"
  cat >"$1/chezmoi" <<'EOF'
#!/usr/bin/env bash
# Stand-in: never the real one. `apply` writes the launcher of the source it
# applies and mise's pins, which is what a release changes for these tests.
echo "chezmoi $*" >>"$CALLS"
source="$(sed -n 's/^sourceDir = "\(.*\)"$/\1/p' "$DOT_CHEZMOI_CONFIG_FILE")"
command="" target=""
while (($#)); do
  case "$1" in
    --source) source="$2" && shift ;;
    -*) ;;
    *) if [[ -z "$command" ]]; then command="$1"; else target="$1"; fi ;;
  esac
  shift
done
case "$command" in
  source-path) printf '%s/defaults\n' "$source" ;;
  apply)
    [[ -z "${FAIL_APPLY:-}" ]] || { echo "chezmoi: .bashrc: has changed since chezmoi last wrote it" >&2; exit 1; }
    cp "$source/defaults/dot_config/mise/conf.d/00-dotfiles.toml" "$HOME/.config/mise/conf.d/"
    [[ -z "$target" ]] || exit 0
    printf '#!/usr/bin/env bash\nexec "%s/defaults/../bin/dot" "$@"\n' "$source" >"$HOME/.local/bin/dot"
    chmod +x "$HOME/.local/bin/dot"
    ;;
  update) [[ -d "$source/.git" ]] || { echo "fatal: not a git repository (or any of the parent directories): .git" >&2; exit 1; } ;;
esac
EOF
  cat >"$1/mise" <<'EOF'
#!/usr/bin/env bash
all="$*"
echo "mise $all" >>"$CALLS"
pin="$HOME/.config/mise/dotfiles-pin"
case "$all" in
  latest*dotfiles*) echo 9.9.2 ;;
  latest*crush*) echo 1.99.0 ;;
  use*dotfiles*@*)
    version="${all##*@}"
    [[ -d "$TREES/$version" ]] || cp -R "$RELEASES/$version" "$TREES/$version"
    printf '%s\n' "$version" >"$pin"
    ;;
  where*dotfiles*) printf '%s/%s\n' "$TREES" "$(cat "$pin")" ;;
  "ls --missing"*) [[ -z "${MISSING:-}" ]] || printf '%s  1.0.0  (missing)\n' $MISSING ;;
  "ls --prunable"*)
    for dir in "$TREES"/*/; do
      [[ "$(basename "$dir")" == "$(cat "$pin")" ]] || echo "github:sebastienrousseau/dotfiles  $(basename "$dir")"
    done
    ;;
  "prune --dry-run"*) ;;
  prune*)
    for dir in "$TREES"/*/; do
      [[ "$(basename "$dir")" == "$(cat "$pin")" ]] || rm -rf "${dir:?}"
    done
    ;;
  install*) [[ -z "${FAIL_INSTALL:-}" ]] || { echo "mise ERROR Failed to install $FAIL_INSTALL: HTTP 403" >&2; exit 1; } ;;
esac
exit 0
EOF
  cat >"$1/launchctl" <<'EOF'
#!/usr/bin/env bash
# A job is loaded while $LAUNCHD has a file of its name, which holds the status
# it last ended with.
echo "launchctl $*" >>"$CALLS"
label="${2##*/}"
label="${label%.plist}"
case "$1" in
  bootstrap)
    label="$(basename "$3" .plist)"
    left="$(cat "$LAUNCHD/.fail" 2>/dev/null || echo "${FAIL_BOOTSTRAP:-0}")"
    if ((left > 0)); then
      echo $((left - 1)) >"$LAUNCHD/.fail"
      echo "Bootstrap failed: 5: Input/output error" >&2
      exit 5
    fi
    echo 0 >"$LAUNCHD/$label"
    ;;
  bootout) rm "$LAUNCHD/$label" 2>/dev/null || exit 3 ;;
  print) [[ -f "$LAUNCHD/$label" ]] || exit 113 ;;
  list) for f in "$LAUNCHD"/*; do [[ ! -f "$f" ]] || printf -- '-\t%s\t%s\n' "$(cat "$f")" "${f##*/}"; done ;;
esac
EOF
  cat >"$1/systemctl" <<'EOF'
#!/usr/bin/env bash
echo "systemctl $*" >>"$CALLS"
EOF
  chmod +x "$1"/*
}

# uh_script NAME [SCRIPT]: the chezmoi script defaults/NAME.tmpl of the release
# that is applied, as this computer gets it, on standard output. It knows the
# few template lines such a script uses, SCRIPT being the file that its $script
# names; the real rendering is for chezmoi, and for the tests that have it.
uh_script() {
  local tree
  tree="$(sed -n 's/^sourceDir = "\(.*\)"$/\1/p' "$UPGRADED_HOME_ROOT/chezmoi-settings")"
  sed -e '/^{{- *if /d' -e '/^{{- *end /d' -e '/^{{- *\$/d' -e '/^#.*{{/d' \
    -e "s#{{ template \"dotfiles-dir\" . }}#'$tree'#" \
    -e "s#{{ \$script | quote }}#'$tree/${2:-}'#" "$tree/defaults/$1.tmpl"
}

# upgraded_home DIR: see the top of this file.
upgraded_home() {
  local root
  root="$(cd "$1" && pwd -P)"
  H="$root/home"
  TREES="$H/.local/share/mise/installs/github-sebastienrousseau-dotfiles"
  CALLS="$root/calls"
  UPGRADED_HOME_ROOT="$root"
  mkdir -p "$TREES" "$H/.local/bin" "$H/.config/mise/conf.d" "$root/releases" "$root/launchd" "$root/tmp"
  : >"$CALLS"
  _uh_standins "$root/bin"
  _uh_release 9.9.1 "$TREES/9.9.1"
  cp -R "$TREES/9.9.1" "$root/releases/9.9.2"
  _uh_release 9.9.2 "$root/releases/9.9.2.new"
  rm -rf "${root:?}/releases/9.9.2"
  mv "$root/releases/9.9.2.new" "$root/releases/9.9.2"
  _uh_old_checkout "$H/.dotfiles"
  printf 'sourceDir = "%s"\n' "$TREES/9.9.1" >"$root/chezmoi-settings"
  printf '9.9.1\n' >"$H/.config/mise/dotfiles-pin"
  on_home "$root/bin/chezmoi" apply
  : >"$CALLS"
}

# on_home [NAME=value...] COMMAND...: run COMMAND there, as a login on that
# computer would and with nothing of this one's environment: a throwaway HOME
# is not enough while XDG_STATE_HOME names the real one.
on_home() {
  env -i HOME="$H" USER=tester LANG=C TERM=dumb NO_COLOR=1 TMPDIR="$UPGRADED_HOME_ROOT/tmp" \
    PATH="$H/.local/bin:$UPGRADED_HOME_ROOT/bin:${UPGRADED_HOME_PATH:-/usr/bin:/bin:/usr/sbin:/sbin}" \
    DOT_CHEZMOI_CONFIG_FILE="$UPGRADED_HOME_ROOT/chezmoi-settings" DOTFILES_INSECURE=1 \
    CALLS="$CALLS" TREES="$TREES" RELEASES="$UPGRADED_HOME_ROOT/releases" LAUNCHD="$UPGRADED_HOME_ROOT/launchd" \
    "$@" </dev/null
}

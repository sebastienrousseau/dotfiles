#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2034
# Sourced by tests/unit/ops/test_generations*.sh after assertions.sh and
# host_path.sh: a sandboxed home with one of everything an apply can change,
# a chezmoi stub that says what the apply changes and changes it, and `run`,
# which runs chezmoi-apply.sh ($APPLY) or rollback.sh ($ROLLBACK) in it.

APPLY="$REPO_ROOT/scripts/ops/chezmoi-apply.sh"
ROLLBACK="$REPO_ROOT/plugins/doctor/libexec/rollback.sh"
REAL_BASH="$(command -v bash)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-gen.XXXXXX")"
trap 'chmod -R u+rwx "${WORK:?}"; rm -rf "${WORK:?}"' EXIT
# Without flock, as on macOS: there a killed run leaves its lock behind.
SYS="$(host_path_without "$WORK/sys" gum chezmoi mise dot flock)"
# The coverage runner's tracing, when it is on: env -i would drop it.
COV_ENV=()
for v in BASH_ENV PS4 COV_TRACE_FILE COV_ROOT; do
  [[ -z "${!v:-}" ]] || COV_ENV+=("$v=${!v}")
done

STATUS=' M .bashrc
 M .config/app
 A .config/app/new.conf
 M .config/linkdir
 A .config/linkdir/x
 D .config/old
 A .config/tool
 A .config/tool/a
 M .private
 M .run.sh
 M .vimrc'

mkdir -p "$WORK/stubs"
printf '%s\n' "$STATUS" >"$WORK/status"
cat >"$WORK/stubs/chezmoi" <<EOF
#!$REAL_BASH
case "\$1" in
  status) cat "$WORK/status"; exit "\${STUB_STATUS_RC:-0}" ;;
  managed) printf '%s\n' .config .config/app .config/linkdir .config/tool ;;
  apply)
    [[ "\${2:-}" != --help ]] || exit 0
    : >"$WORK/applied"
    . "$WORK/change.sh"
    ;;
esac
EOF
chmod +x "$WORK/stubs/chezmoi"
# What the apply does to the home: a file and its mode, a symlink replaced by
# a file and one by a directory, a directory deleted, files and a directory
# created.
cat >"$WORK/change.sh" <<'EOF'
echo new >"$HOME/.bashrc"
chmod 755 "$HOME/.config/app"
echo n >"$HOME/.config/app/new.conf"
rm -f "$HOME/.config/linkdir"; mkdir "$HOME/.config/linkdir"; echo x >"$HOME/.config/linkdir/x"
rm -rf "$HOME/.config/old"
mkdir "$HOME/.config/tool"; echo a >"$HOME/.config/tool/a"
echo new >"$HOME/.private"; chmod 644 "$HOME/.private"
chmod 644 "$HOME/.run.sh"
rm -f "$HOME/.vimrc"; echo new >"$HOME/.vimrc"
EOF

# new_home: H, a home with one of everything an apply can change.
new_home() {
  H="$WORK/home"
  [[ ! -d "$H" ]] || chmod -R u+rwx "$H"
  rm -rf "$H" "$WORK/applied"
  mkdir -p "$H/.config/app" "$H/.config/old/deep" "$H/elsewhere"
  chmod 700 "$H/.config/app"
  echo mine >"$H/.bashrc"
  echo secret >"$H/.private"
  chmod 600 "$H/.private"
  echo run >"$H/.run.sh"
  chmod 755 "$H/.run.sh"
  echo v >"$H/elsewhere/vimrc"
  ln -s elsewhere/vimrc "$H/.vimrc"
  ln -s ../elsewhere "$H/.config/linkdir"
  echo one >"$H/.config/old/one"
  echo two >"$H/.config/old/deep/two words"
  ln -s "no such target" "$H/.config/old/broken"
  B="$H/.local/share/dotfiles/backups"
}

mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }

# home_is: every path of the home but dot's own, with type, mode and content.
home_is() {
  local p
  (cd "$H" && find . -path ./.local -prune -o -print | LC_ALL=C sort) | while IFS= read -r p; do
    if [[ -L "$H/$p" ]]; then
      printf '%s -> %s\n' "$p" "$(readlink "$H/$p")"
    elif [[ -d "$H/$p" ]]; then
      printf '%s/ %s\n' "$p" "$(mode_of "$H/$p")"
    else
      printf '%s %s %s\n' "$p" "$(mode_of "$H/$p")" "$(cat "$H/$p")"
    fi
  done
}

# run PROGRAM ARG...: run it in the sandbox; sets RC and OUT. EXTRA holds more
# environment. The pid it runs under is in $WORK/pid.
EXTRA=()
run() {
  local program="$1"
  shift
  RC=0
  OUT="$(cd "$H" && env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$H" \
    XDG_STATE_HOME="$H/.local/state" XDG_DATA_HOME="$H/.local/share" XDG_RUNTIME_DIR="$WORK" \
    PATH="$WORK/stubs:$SYS" TERM=dumb NO_COLOR=1 DOTFILES_NONINTERACTIVE=1 TMPDIR="$WORK" \
    DOTFILES_SNAPSHOT_ON_APPLY=0 DOTFILES_POST_APPLY_REPAIR=0 DOTFILES_PREWARM_ON_APPLY=0 \
    DOTFILES_CHEZMOI_STATUS=0 ${EXTRA[@]+"${EXTRA[@]}"} \
    "$REAL_BASH" -c 'echo "$$" >"$1/pid"; shift; exec "$BASH" "$@"' _ "$WORK" "$program" "$@" </dev/null 2>&1)" || RC=$?
}
generations() { find "$B" -mindepth 1 -maxdepth 1 -name "backup_*${1:-}" 2>/dev/null | LC_ALL=C sort; }
count() { generations "${1:-}" | grep -c .; }

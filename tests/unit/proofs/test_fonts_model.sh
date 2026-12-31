#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016,SC2030,SC2031,SC2329
# proofs/Dotfiles/Fonts.lean says which fonts are there after `dot theme font
# install`, and its status. Here the real script installs them in a home of
# this test: curl, unzip and brew are stand-ins, and the checksum is checked
# by the real code.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/tests/framework/cli_sandbox.sh"

FONTS="$SANDBOX_HOME/.local/share/fonts"
# $WORK/how/NAME says how that font goes; the archive is its name.
mkdir -p "$WORK/how"
sandbox_stub uname <<<'[ "$1" = -s ] && cat "$WORK/system" || echo x86_64'
sandbox_stub curl <<'EOF'
while [ "$#" -gt 0 ]; do
  case "$1" in -o) to="$2" && shift ;; https://*) url="$1" ;; esac
  shift
done
case "$url" in
  *SHA-256.txt)
    for f in "$WORK/how"/*; do
      n="${f##*/}"
      printf '%s  %s.zip\n' "$(printf '%s' "$n" | { sha256sum 2>/dev/null || shasum -a 256; } | cut -d' ' -f1)" "$n"
    done >"$to" ;;
  *)
    n="${url##*/}" && n="${n%.zip}"
    printf '%s' "$n" >"$to"
    [ "$(cat "$WORK/how/$n")" != lost ] || echo tampered >>"$to" ;;
esac
EOF
sandbox_stub unzip <<'EOF'
[ "$1 $3" = "-o -d" ] || exit 9
n="$(cat "$2")"
printf ' %s' "$n" >>"$WORK/unpacked"
mkdir -p "$4" && echo new >"$4/a.ttf"
[ "$(cat "$WORK/how/$n")" = good ] || exit 1
echo new >"$4/b.ttf"
EOF
brew_stub() {
  sandbox_stub brew <<'EOF'
[ "$1 $2" = "install --cask" ] || exit 1
case "$3" in
  font-jetbrains-mono-nerd-font) n=JetBrainsMono ;;
  font-fira-code-nerd-font) n=FiraCode ;;
  font-iosevka-nerd-font) n=Iosevka ;;
  font-ia-writer-nerd-font) n=iA-Writer ;;
  *) exit 1 ;;
esac
[ "$(cat "$WORK/how/$n")" = good ] || exit 1
mkdir -p "$HOME/.local/share/fonts/${n}NerdFont" && cd "$HOME/.local/share/fonts/${n}NerdFont" || exit 1
echo new >a.ttf && echo new >b.ttf
EOF
}

# holds FOLDER: none, old, new, or the mixture that is there.
holds() {
  local a=none b=none
  [[ ! -e "$1/a.ttf" ]] || a="$(cat "$1/a.ttf")"
  [[ ! -e "$1/b.ttf" ]] || b="$(cat "$1/b.ttf")"
  if [[ "$a" == "$b" ]]; then echo "$a"; else echo "$a+$b"; fi
}

# install_fonts WORDS...: run the script with the stand-ins.
install_fonts() {
  env -i HOME="$SANDBOX_HOME" PATH="$STUBS:$WORK/base" WORK="$WORK" TMPDIR="$WORK" NO_COLOR=1 \
    ${COV_ENV[@]+"${COV_ENV[@]}"} "$BASH" "$REPO_ROOT/plugins/theme/libexec/fonts/install-nerd-fonts.sh" "$@" >"$WORK/out" 2>&1 </dev/null
}

# lay_out BEFORE: names and ways as files, and the older fonts.
lay_out() {
  local i folder
  rm -rf "${WORK:?}/how" "${SANDBOX_HOME:?}/.local" "$WORK/unpacked" && mkdir -p "$WORK/how" "$FONTS"
  for ((i = 0; i < ${#names[@]}; i++)); do
    [[ "${names[i]}" == */* ]] || printf '%s' "${ways[i]}" >"$WORK/how/${names[i]}"
    [[ "$1" == old ]] || continue
    folder="$FONTS/${names[i]}NerdFont"
    mkdir -p "$folder" && echo old >"$folder/a.ttf" && echo old >"$folder/b.ttf"
  done
}

install_row() {
  local names=() ways=() name rc=0 left=""
  read -r -a names <<<"$3"
  read -r -a ways <<<"$4"
  lay_out "$2"
  sandbox_unstub brew
  echo Linux >"$WORK/system"
  [[ "$1" == linux ]] || { echo Darwin >"$WORK/system" && brew_stub; }
  install_fonts "${names[@]}" || rc=$?
  for name in "${names[@]}"; do left="$left $(holds "$FONTS/${name}NerdFont")"; done
  [[ -z "$(find "$FONTS" -name '.fonts.part.*')" ]] || left="$left, and a part"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "${left# }" \
    "$(sed 's/^ //' "$WORK/unpacked" 2>/dev/null)" "$rc"
}
test_start "the_fonts_you_named_are_installed_or_it_says_which_not"
proof_replay fonts-install install_row

test_start "the_fonts_that_failed_are_named"
install_row linux none "JetBrainsMono FiraCode Iosevka" "lost good torn" >/dev/null
assert_contains "JetBrainsMono Iosevka" "$(grep 'Not installed' "$WORK/out")" "both, and not the good one"

print_summary

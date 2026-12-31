#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# The profile "beonux" installs the listed files and nothing else.
#
# Beonux puts them into a public image, for every account: a new private file,
# script or download must not get in by itself. The list is written out here a
# second time, so that a change of it is a decision. The names that Beonux gives
# to its own tools have to keep their meaning.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi renders the templates"
  echo "RESULTS:0:0:0"
  exit 0
fi

W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-beonux.XXXXXX")" && pwd)"
trap 'rm -rf "${W:?}"' EXIT
H="$W/home"
mkdir -p "$H"

# cz <profile> <flags> <args...>: chezmoi on Linux with that profile and with
# those features on. It only reads.
cz() {
  local f
  printf '[data]\nprofile = "%s"\n[data.features]\n' "$1" >"$W/settings.toml"
  for f in $2; do printf '%s = true\n' "$f" >>"$W/settings.toml"; done
  env -i HOME="$H" PATH="$PATH" DOTFILES_EXTERNALS="${EXTERNALS-}" chezmoi --source "$REPO_ROOT/defaults" --config "$W/settings.toml" --destination "$H" \
    --persistent-state "$W/state.boltdb" --override-data '{"chezmoi":{"os":"linux"}}' "${@:3}"
}

allowed=".bashrc
.config/alacritty/alacritty.toml
.config/bat/config
.config/fish/conf.d/000-perf-cache.fish
.config/fish/conf.d/aliases.fish
.config/fish/conf.d/env.fish
.config/fish/conf.d/init.fish
.config/fish/conf.d/zzz-path-cleanup.fish
.config/fish/config.fish
.config/fish/functions/_cached_eval.fish
.config/fzf/fzf.zsh
.config/inputrc
.config/shell/00-core-paths.sh
.config/shell/05-core-safety.sh
.config/shell/40-fzf-defaults.sh
.config/shell/40-ls-colors.sh
.config/shell/50-logic-functions-core.sh
.config/shell/90-ux-aliases.sh
.config/tmux/tmux.conf
.config/zsh/.zprofile
.config/zsh/.zshenv
.config/zsh/.zshrc
.config/zsh/rc.d/00-alias-shims.zsh
.config/zsh/rc.d/10-env.zsh
.config/zsh/rc.d/30-options.zsh
.config/zsh/rc.d/40-bell.zsh
.inputrc
.profile
.zprofile
.zshenv
.zshrc"
every_flag="maintainer linux_desktop dms niri fuzzel foot kanshi zellij extra_runtimes go_dev_tools static_sites infra_tools corral_gitea_mirror"

for flags in "" "$every_flag"; do
  with="$([[ -n "$flags" ]] && echo every_feature || echo no_feature)"
  test_start "only_the_listed_files_with_$with"
  cz beonux "$flags" managed --include files,symlinks >"$W/files" 2>"$W/err"
  assert_equals "$allowed" "$(LC_ALL=C sort "$W/files")" "the list, whatever features are on"

  test_start "no_script_and_no_download_with_$with"
  assert_equals "" "$(cz beonux "$flags" managed --include scripts,externals 2>&1)" "nothing runs, nothing is loaded"
done

if [[ "$(uname -s)" == Linux ]]; then
  mkdir -p "$W/files.d"
  cz beonux "" archive --format tar --exclude scripts,externals 2>/dev/null | tar -xf - -C "$W/files.d"

  test_start "nothing_of_the_computer_that_builds_the_image"
  for own in "$(uname -n)" "$(uname -r)" "$H" "$REPO_ROOT" "${USER:-$(id -un)}@"; do
    assert_equals "" "$(grep -rlF -- "$own" "$W/files.d")" "no file holds $own"
  done

  # New shells run files of this folder: it must be one only the person makes.
  test_start "the_dotfiles_are_looked_for_in_the_home"
  cp -R "$W/files.d" "$W/skel"
  for sh in bash zsh fish; do
    command -v "$sh" >/dev/null 2>&1 || continue
    said="$(env -i HOME="$W/skel" PATH="$PATH" TERM=dumb "$sh" -ic 'echo "at:$DOTFILES_DIR"' </dev/null 2>/dev/null)"
    assert_contains "at:$W/skel/.dotfiles" "$said" "$sh"
  done
  # Light or dark is the terminal's to say: only its own 16 colours are right in
  # both. alacritty.toml is a theme of that program itself.
  test_start "only_the_colours_of_the_terminal"
  own="$(grep -rnE '#[0-9a-fA-F]{6}|[34]8;[25];|colou?r(1[6-9]|[2-9][0-9]|1[0-9][0-9]|2[0-9][0-9])' "$W/files.d" | grep -v '/alacritty\.toml:' | cut -c1-160)"
  assert_equals "" "$own" "no other colour is named"
  if command -v fzf >/dev/null 2>&1; then
    mkdir -p "$W/tools"
    ln -sf "$(command -v fzf)" "$W/tools/fzf"
    for sh in bash zsh fish; do
      command -v "$sh" >/dev/null 2>&1 || continue
      said="$(env -i HOME="$W/skel" PATH="$W/tools:$PATH" TERM=dumb "$sh" -ic 'printf "%s\n" "$FZF_DEFAULT_OPTS"; printf "one\ntwo\n" | fzf --filter two' </dev/null 2>/dev/null)"
      assert_contains "--color=16,fg:-1,bg:-1," "$said" "fzf in $sh"
      assert_contains "two" "$(tail -n 1 <<<"$said")" "and fzf takes them"
    done
  fi

  # wget stops when WGETRC names no file; readline then reads no keys.
  test_start "no_program_is_sent_to_a_file_that_is_not_there"
  for sh in bash zsh fish; do
    command -v "$sh" >/dev/null 2>&1 || continue
    env -i HOME="$W/skel" PATH="$PATH" TERM=dumb "$sh" -ic 'printf "%s\n" "wget:$WGETRC" "readline:$INPUTRC"' </dev/null >"$W/named" 2>/dev/null
    said="$(while IFS=: read -r who file; do [[ -z "$file" || -r "$file" ]] && echo "$who fine" || echo "$who: no $file"; done <"$W/named")"
    assert_equals $'wget fine\nreadline fine' "$said" "$sh"
  done
  if command -v zsh >/dev/null 2>&1; then
    test_start "dot_is_another_program_without_the_dotfiles"
    mkdir -p "$W/bin"
    printf '#!/bin/sh\necho "graphviz $1"\n' >"$W/bin/dot"
    chmod 755 "${W:?}/bin/dot"
    said="$(env -i HOME="$W/skel" PATH="$W/bin:$PATH" TERM=dumb zsh -ic 'path=("$1" $path); dot -V' zsh "$W/bin" </dev/null 2>/dev/null)"
    assert_contains "graphviz -V" "$said" "zsh passes it on"
  fi

  # Loaded and compiled a moment after the first prompt, whatever is typed then.
  if command -v zsh >/dev/null 2>&1; then
    test_start "nothing_is_said_after_the_prompt"
    rm -f "$W/skel/.config/shell"/*.zwc
    said="$(env -i HOME="$W/skel" PATH="$PATH" TERM=dumb zsh -ic '_dotfiles_load_heavy_layers; _DOTFILES_ZCOMPDUMP=$HOME/none; (( ! ${+functions[_deferred_compinit]} )) || { compinit() { :; }; _deferred_compinit; }; sleep 0.5; print loaded' </dev/null 2>&1 | grep -aE 'zcompile|open file|^loaded')"
    assert_equals "loaded" "$said" "zsh compiles no file that the profile leaves out"
  fi

  test_start "the_person_and_the_desktop_choose"
  assert_equals "" "$(grep -rnE '^ *(export|set -gx) (LANG|LC_ALL|LANGUAGE|TERM|COLORFGBG)[= ]' "$W/files.d/.config")" "the language, the terminal, dark or light"
fi

test_start "other_profiles_are_not_cut"
assert_true "[[ $(EXTERNALS=0 cz laptop "" managed --include files --exclude externals 2>/dev/null | wc -l) -gt 300 ]]" "a laptop gets all its files"

# Its `cat` is `bat --paging=never`, with the settings from here.
if command -v bat >/dev/null 2>&1; then
  test_start "cat_shows_the_text_and_nothing_around_it"
  printf 'one\ntwo\n' >"$W/text"
  for profile in beonux laptop; do
    cz "$profile" "" cat "$H/.config/bat/config" >"$W/bat.$profile"
    BAT_CONFIG_PATH="$W/bat.$profile" bat --paging=never --decorations=always --color=never "$W/text" >"$W/shown.$profile"
  done
  assert_equals "$(cat "$W/text")" "$(cat "$W/shown.beonux")" "no frame, no name and no numbers"
  assert_equals '--theme="ansi"' "$(grep -e '^--theme' "$W/bat.beonux")" "its colours are those of the terminal, dark or light"
  assert_file_contains "$W/shown.laptop" "File: " "elsewhere it is as it was"
fi

# Beonux names its own tools and starts them before these files are read, in
# /etc/profile.d and /etc/fish/conf.d. After them every name and variable has to
# mean what it did, and no tool may have been started twice.
names="ls cat cd grep find du df ps top htop ping dig diff ld ll la lt http rm vim vi fm lg help man"
vars="EDITOR VISUAL TERMINAL BAT_PAGING WENT started_mise started_atuin started_starship started_zoxide"

# stand_ins <folder>: the tools; each prints a start that counts, with the
# function that the real one leaves.
stand_ins() {
  local tool
  mkdir -p "$1"
  cat >"$1/mise" <<'EOF'
#!/bin/sh
n=${0##*/}
case "$1 $*" in
"init "*fish* | "activate "*fish*) sh=fish ;;
"init "*zsh* | "activate "*zsh*) sh=zsh ;;
"init "* | "activate "*) sh=bash ;;
*) exit 0 ;;
esac
case "$n $sh" in
"starship bash") f=starship_precmd ;;
"starship zsh") f=prompt_starship_precmd ;;
"starship fish") f=__starship_set_job_count ;;
"zoxide "*) f=__zoxide_z ;;
"mise fish") f=__mise_env_eval ;;
"mise "*) f=_mise_hook ;;
"atuin bash") f=__atuin_history ;;
"atuin zsh") f=_atuin_preexec ;;
"atuin fish") f=_atuin_search ;;
esac
if [ "$sh" = fish ]; then
  printf 'set -g started_%s "$started_%s"x\nfunction %s; end\n' "$n" "$n" "$f"
else
  printf 'started_%s="${started_%s:-}x"\nfunction %s { :; }\n' "$n" "$n" "$f"
fi
EOF
  chmod 755 "${1:?}/mise"
  for tool in atuin starship zoxide; do cp "$1/mise" "$1/$tool"; done
  # fish's own start uses cat.
  printf '#!/bin/sh\nshift\nexec /bin/cat "$@"\n' >"$1/beonux-cat"
  chmod 755 "${1:?}/beonux-cat"
}

# system_files <folder>: what Beonux has in /etc, for bash and zsh, and for fish.
system_files() {
  local n
  {
    echo 'export EDITOR=nvim VISUAL=nvim TERMINAL=kitty BAT_PAGING=never'
    for n in $names; do [[ "$n" == cd ]] || echo "alias $n='beonux-$n --own'"; done
    echo 'if [ -n "${ZSH_VERSION:-}" ]; then _s=zsh; else _s=bash; fi'
    echo 'eval "$(mise activate $_s)"'
    for n in atuin starship zoxide; do echo "eval \"\$($n init \$_s)\""; done
    echo 'function cd { builtin cd "$@"; WENT=beonux; }'
    # Its choice of the keys: zsh takes those of vi where EDITOR names one.
    echo '[ "$_s" = bash ] || bindkey -e'
  } >"$1/names.sh"
  {
    echo 'set -gx EDITOR nvim; set -gx VISUAL nvim; set -gx TERMINAL kitty; set -gx BAT_PAGING never'
    for n in $names; do [[ "$n" == cd ]] || echo "function $n; beonux-$n --own \$argv; end"; done
    echo 'mise activate fish | source'
    for n in atuin starship zoxide; do echo "$n init fish | source"; done
    echo 'function cd; builtin cd $argv; set -g WENT beonux; end'
  } >"$1/names.fish"
}

# asked <shell>: the lines that print what every name and variable means.
asked() {
  local n
  for n in $names; do
    case "$1" in
      fish) echo "echo $n: (functions $n | string match -v '#*'; abbr --query $n; and echo 'and an abbreviation')" ;;
      *) echo "echo \"$n: \$(alias $n 2>/dev/null || type $n)\"" ;;
    esac
  done
  echo 'cd /'
  for n in $vars; do echo "echo \"$n=\$$n\""; done
  echo 'echo "DOTFILES_DIR=$DOTFILES_DIR"'
  [[ "$1" != zsh ]] || echo 'echo "keys: $(bindkey -lL main)"'
}

# session <shell> <before|after>: an interactive shell of an account, with
# Beonux's files only or with these after them. Leaves out.* and err.*.
session() {
  local h="$W/$1.$2" run=(-i)
  # With that folder there, fish does not start to read the manuals.
  mkdir -p "$h/.config/fish/conf.d" "$h/.cache/fish/generated_completions"
  [[ "$2" == before ]] || cp -R "$W/files.d/." "$h/"
  stand_ins "$h/.local/bin"
  case "$1" in
    bash)
      echo "source '$W/names.sh'" >"$h/rc"
      [[ "$2" == before ]] || echo 'source ~/.bashrc' >>"$h/rc"
      run=(--noprofile --rcfile "$h/rc" -i)
      ;;
    zsh)
      local rc="$h/.zshrc"
      [[ "$2" == before ]] || rc="$h/.config/zsh/.zshrc"
      touch "$rc"
      { echo "source '$W/names.sh'" && cat "$rc"; } >"$h/rc" && mv "$h/rc" "$rc"
      run=(-d -i)
      ;;
    fish)
      cp "$W/names.fish" "$h/.config/fish/conf.d/90-names.fish"
      run=(-i -c "emit fish_prompt; $(asked fish)")
      ;;
  esac
  { printf 'true\ntrue\n' && asked "$1" && echo exit; } >"$h/in"
  (cd "$h" && env -i HOME="$h" PATH="$h/.local/bin:$(dirname "$(command -v "$1")"):/usr/bin:/bin" TERM=xterm-256color \
    "$1" "${run[@]}" <"$h/in" >"$h/all" 2>"$W/err.$1.$2")
  # fish names the folder to the terminal on the line of the next answer.
  tr '\r\007' '\n\n' <"$h/all" | sed $'s/^\033\\[K//' | grep -aE '^[a-zA-Z_]+[:=]' >"$W/out.$1.$2"
}

if [[ "$(uname -s)" == Linux ]]; then
  system_files "$W"
  for shell in bash zsh fish; do
    command -v "$shell" >/dev/null 2>&1 || continue
    session "$shell" before
    session "$shell" after

    test_start "${shell}_leaves_the_systems_names_alone"
    assert_file_contains "$W/out.$shell.before" "beonux-ls --own" "the system's names are there to begin with"
    assert_equals "" "$(diff "$W/out.$shell.before" "$W/out.$shell.after" | grep -v 'DOTFILES_DIR=\|^[0-9,]*c[0-9,]*$\|^---$')" "every name and variable means what it did"

    test_start "${shell}_reads_these_files"
    assert_equals 1 "$(grep -c '^DOTFILES_DIR=/.*/\.dotfiles$' "$W/out.$shell.after")" "they say where a person has them"

    test_start "${shell}_starts_each_tool_once"
    assert_equals 4 "$(grep -c '^started_[a-z]*=x$' "$W/out.$shell.after")" "mise, atuin, starship and zoxide"

    test_start "${shell}_starts_without_an_error"
    assert_equals "" "$(grep -aiE 'error|not found|unknown|no such' "$W/err.$shell.after")" "nothing is missing"
  done
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

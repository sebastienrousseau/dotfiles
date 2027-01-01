#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# The prompt must survive `mise upgrade` followed by `mise prune`.
#
# starship writes the path of the first starship on PATH into the init script
# it prints: installs/starship/<version>/starship under mise. Pruning that
# version left an open zsh with "no such file or directory" for a prompt, and
# broke every new bash and fish, whose cached init was one line that runs
# starship again by that path. Nushell's cache named the version too.
#
# Runs the real startup files in sandboxed shells against a stub mise (shim
# dispatch that puts the version's directory first on PATH, and `which`) and
# a stub starship that writes its own path as the real one does.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

SANDBOX="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${SANDBOX:?}"' EXIT
H="$SANDBOX/home"
M="$SANDBOX/mise"
STARSHIPS="$M/installs/starship"
D="$REPO_ROOT/defaults"
FISH="$H/.config/fish"
mkdir -p "$FISH/conf.d" "$FISH/functions" "$H/.config/nushell" "$SANDBOX/render-home" "${M:?}/bin" "$M/shims"
: >"$SANDBOX/chezmoi.toml"

render() {
  env -i HOME="$SANDBOX/render-home" PATH="$PATH" \
    chezmoi --config "$SANDBOX/chezmoi.toml" --source "$D" \
    --persistent-state "$SANDBOX/state.boltdb" execute-template <"$1"
}
# Only zsh and fish start from templates: bash, nushell and prewarm are tested
# without chezmoi too, as in the coverage job.
shells=(bash)
if command -v chezmoi >/dev/null 2>&1; then
  shells=(zsh bash fish)
  render "$D/dot_config/zsh/dot_zshrc.tmpl" >"$H/.zshrc"
  render "$D/dot_config/fish/conf.d/init.fish.tmpl" >"$FISH/conf.d/init.fish"
else
  echo "SKIP: chezmoi is not installed"
fi
trace_copy "$D/dot_bashrc" "$H/.bashrc"
cp "$D"/dot_config/fish/functions/_cached_eval*.fish "$FISH/functions/"
cp "$D/dot_config/nushell/cached_eval.nu" "$H/.config/nushell/"
# As after an apply some time ago, so that a cache written now is newer.
touch -t 202601010000 "$H/.zshrc" "$H/.bashrc" "$FISH/conf.d/init.fish" \
  "$FISH/functions/"* "$H/.config/nushell/cached_eval.nu"

cat >"${M:?}/bin/mise" <<EOF
#!/bin/sh
ver=\$(/bin/cat "$M/current")
name=\${0##*/}
if [ "\$name" != mise ]; then
  PATH="$M/installs/\$name/\$ver:\$PATH"
  export PATH
  exec "$M/installs/\$name/\$ver/\$name" "\$@"
fi
[ "\$1" = which ] && echo "$M/installs/\$2/\$ver/\$2"
EOF
chmod +x "${M:?}/bin/mise"
ln -s ../bin/mise "$M/shims/starship"

# install VERSION: a stub starship that writes its own path as the real one
# does, in use from now on.
install() {
  mkdir -p "$STARSHIPS/$1"
  cat >"$STARSHIPS/$1/starship" <<'EOF'
#!/bin/sh
me=$(command -v starship)
[ "$1" = init ] && echo "$2" >>"$HOME/inits"
[ "$1" = prompt ] && { echo prompt-drawn; exit 0; }
case "$2 $3" in
  zsh*) echo "setopt promptsubst; PROMPT='\$($me prompt)'" ;;
  "bash --print-full-init") echo "draw() { $me prompt; }" ;;
  "bash "*) echo "eval -- \"\$($me init bash --print-full-init)\"" ;;
  "fish --print-full-init") echo "function fish_prompt; $me prompt; end" ;;
  "fish "*) echo "source ($me init fish --print-full-init | psub)" ;;
  nu*) echo "\$env.PROMPT_COMMAND = {|| ^$me prompt }" ;;
esac
EOF
  chmod +x "$STARSHIPS/$1/starship"
  echo "$1" >"$M/current"
}
latest() { ln -sfn "./$1" "$STARSHIPS/latest"; }

# What `mise upgrade` and `mise prune` leave behind.
cat >"$SANDBOX/upgrade.sh" <<EOF
#!/bin/sh
cd "$STARSHIPS" || exit 1
cp -R 1.0 1.1
ln -sfn ./1.1 latest
echo 1.1 >"$M/current"
rm -rf ./1.0
EOF

# start_over: starship 1.0, the newest version installed, and no caches.
start_over() {
  rm -rf "${M:?}/installs" "${H:?}/.cache" "${H:?}/inits"
  install 1.0
  latest 1.0
}

# pin_old: 1.0 stays in use although 2.0 is installed, so latest is not it.
pin_old() {
  install 2.0
  latest 2.0
  echo 1.0 >"$M/current"
}

# draw SHELL [upgrade]: the prompt SHELL draws; with `upgrade`, after 1.0 was
# upgraded and pruned while the shell was open. An error that names a starship
# version replaces it: fish prints one and falls back to a second init.
draw() {
  local shell="$1" up=":" code
  local -a flags=(-i)
  [[ "${2:-}" != upgrade ]] || up="/bin/sh $SANDBOX/upgrade.sh"
  case "$shell" in
    zsh)
      flags=(-f -i)
      code="source ~/.zshrc; $up; print -rP -- \"\$PROMPT\""
      ;;
    bash)
      flags=(--norc -i)
      code="[ -z \"\${BASH_ENV:-}\" ] || . \"\$BASH_ENV\"; source ~/.bashrc; _deferred_hydration; $up; draw"
      ;;
    fish) code="$up; fish_prompt" ;;
  esac
  printf '%s\n' "$code" >"$SANDBOX/code"
  [[ "$shell" == fish ]] || trace_code "$SANDBOX/code" "$code"
  env -i "${TRACE_ENV[@]}" HOME="$H" PATH="$M/shims:$M/bin:/usr/bin:/bin" TERM=dumb \
    "$(command -v "$shell")" "${flags[@]}" -c ". '$SANDBOX/code'" 2>"$SANDBOX/err" </dev/null | tail -n 1 >"$SANDBOX/out"
  grep -F "$STARSHIPS/" "$SANDBOX/err" | head -n 1 >"$SANDBOX/version-error"
  if [[ -s "$SANDBOX/version-error" ]]; then cat "$SANDBOX/version-error"; else cat "$SANDBOX/out"; fi
}

for shell in "${shells[@]}"; do
  if ! command -v "$shell" >/dev/null 2>&1; then
    echo "SKIP: $shell is not installed"
    continue
  fi
  cache="$H/.cache/$shell/starship-init.$shell"

  # The cache serves every later shell, whichever directory it opens in.
  test_start "${shell}_runs_starship_init_once"
  start_over
  for dir in "$H" "$SANDBOX" "${M:?}"; do (cd "$dir" && draw "$shell" >/dev/null); done
  assert_equals "1" "$(grep -c "^$shell" "$H/inits")" "three new $shell shells run one init between them"

  test_start "${shell}_prompt_survives_upgrade_and_prune"
  start_over
  assert_equals "prompt-drawn" "$(draw "$shell")" "$shell draws the prompt"
  assert_equals "prompt-drawn" "$(draw "$shell" upgrade)" "an open $shell still draws it once its version is pruned"
  assert_equals "prompt-drawn" "$(draw "$shell")" "so does a new $shell"

  # latest is another version, so the prompt goes through the shim, which
  # follows the pin.
  test_start "${shell}_prompt_follows_a_pinned_version"
  start_over
  pin_old
  draw "$shell" >/dev/null
  assert_contains "$M/shims/starship" "$(cat "$cache" 2>&1)" "$shell runs the shim, not the newer version"

  # A cache an earlier release wrote names the version; the first shell
  # after the dotfiles are updated replaces it, although starship is older.
  test_start "${shell}_replaces_a_cache_from_an_earlier_release"
  start_over
  mkdir -p "${cache%/*}"
  echo "$STARSHIPS/0.9/starship init" >"$cache"
  touch -t 202501010000 "$cache"
  touch -t 202401010000 "$STARSHIPS/1.0/starship" "${M:?}/bin/mise"
  assert_equals "prompt-drawn" "$(draw "$shell")" "$shell draws the prompt, not the old cache"
done

nu_bin="$(command -v nu || true)"
if [[ -n "$nu_bin" ]] && "$nu_bin" --version >/dev/null 2>&1; then
  test_start "nushell_prompt_names_a_path_that_stays"
  nu_cache() {
    env -i HOME="$H" PATH="$M/shims:$M/bin:/usr/bin:/bin" "$nu_bin" -n -c \
      'use ~/.config/nushell/cached_eval.nu *; open --raw (_cached_eval starship init nu)' 2>&1
  }
  start_over
  assert_contains "$STARSHIPS/latest/starship prompt" "$(nu_cache)" "the cached init runs the latest link"
  start_over
  pin_old
  assert_contains "$M/shims/starship prompt" "$(nu_cache)" "a version pinned below the newest runs the shim"
else
  echo "SKIP: nu is not installed"
fi

# prewarm writes the same caches, so it must not name the version either. The
# coverage variables go through, or the lines it runs are not counted.
prewarm() {
  env -i ${BASH_ENV:+BASH_ENV="$BASH_ENV"} ${PS4:+PS4="$PS4"} ${COV_TRACE_FILE:+COV_TRACE_FILE="$COV_TRACE_FILE"} ${COV_ROOT:+COV_ROOT="$COV_ROOT"} \
    HOME="$H" PATH="$M/shims:$M/bin:/usr/bin:/bin" XDG_RUNTIME_DIR="$SANDBOX" TERM=dumb \
    bash "$REPO_ROOT/plugins/shell/libexec/prewarm.sh" >/dev/null 2>&1 </dev/null
}
test_start "prewarm_names_a_path_that_stays"
start_over
prewarm
assert_equals "0" "$?" "prewarm exits 0"
for f in zsh/starship-init.zsh bash/starship-init.bash fish/starship-init.fish nushell/starship.nu; do
  assert_contains "$STARSHIPS/latest/starship prompt" "$(cat "$H/.cache/$f" 2>&1)" "$f runs the latest link"
done
start_over
pin_old
prewarm
assert_contains "$M/shims/starship prompt" "$(cat "$H/.cache/zsh/starship-init.zsh" 2>&1)" "a version pinned below the newest runs the shim"

print_summary

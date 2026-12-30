#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# The dev container: .devcontainer/install-full.sh, run from a copy of the
# workspace with a sandbox HOME and stand-ins for git, chezmoi and mise, and
# the Dockerfile's two download steps, run with stand-ins for all they call.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/devcontainer.XXXXXX")" && pwd)"
trap 'rm -rf "${WORK:?}"' EXIT
export CALLS="$WORK/calls"

# stub DIR NAME: a command that records its words, then runs its stdin.
stub() {
  local dir="$1" name="$2"
  mkdir -p "${dir:?}"
  {
    printf '#!/bin/sh\necho "%s $*" >>"$CALLS"\n' "$name"
    cat
  } >"${dir:?}/${name:?}"
  chmod +x "${dir:?}/${name:?}"
}

# The workspace, under a name of a fork's choosing.
SPACE="$WORK/workspaces/my-dotfiles"
mkdir -p "$SPACE/.devcontainer"
cp "$REPO_ROOT/.devcontainer/install-full.sh" "$SPACE/.devcontainer/"
trace_as "$SPACE/.devcontainer/install-full.sh" "$REPO_ROOT/.devcontainer/install-full.sh"
echo defaults >"$SPACE/.chezmoiroot"

STUBS="$WORK/stubs"
stub "$STUBS" git <<<'[ "$1" != clone ] || exec mkdir -p "$5"'
stub "$STUBS" chezmoi <<<'[ "$1" != apply ] || exit "${APPLY_RC:-0}"'
stub "$STUBS" mise <<<'exit "${MISE_RC:-0}"'

# start NAME [VAR=value...]: run $SCRIPT in the home of that name.
SCRIPT="$SPACE/.devcontainer/install-full.sh"
start() {
  H="$WORK/$1"
  shift
  mkdir -p "$H"
  : >"$CALLS"
  RC=0
  OUT="$(env HOME="$H" PATH="$STUBS:/usr/bin:/bin" "$@" "$SCRIPT" 2>&1)" || RC=$?
}
calls() { grep -v '^git config' "$CALLS"; }

test_start "devcontainer_applies_the_workspace"
start home
assert_equals "0" "$RC" "it succeeds"
assert_equals "chezmoi init --source=$SPACE --promptDefaults --no-tty
chezmoi apply --exclude=scripts --no-tty
mise install --yes" "$(calls)" "the checkout it runs in is initialised and applied without questions, then the tools"
assert_contains "(profile: server)" "$OUT" "as a machine with no desktop"

test_start "devcontainer_profile_comes_from_the_environment"
start profile DOTFILES_PROFILE=laptop
assert_contains "(profile: laptop)" "$OUT" "when it names one"

test_start "devcontainer_second_start_changes_nothing"
start home
assert_equals "0|1" "$RC|$(grep -c '^export DOTFILES_CONTAINER=1$' "$H/.zshrc.local")" "its shell settings are there once"
mkdir -p "$WORK/own"
printf 'mine\n' >"$WORK/own/.zshrc.local"
start own
assert_equals "mine" "$(head -n 1 "$H/.zshrc.local")" "and what was in the file stays"

test_start "devcontainer_shell_settings_work"
if command -v zsh >/dev/null 2>&1; then
  mkdir -p "$WORK/debian"
  ln -s /bin/echo "$WORK/debian/fdfind"
  ln -s /bin/echo "$WORK/debian/batcat"
  assert_equals "1 fdfind batcat" "$(env -i HOME="$WORK/home" PATH="$WORK/debian" "$(command -v zsh)" -fc \
    'source "$HOME/.zshrc.local"; echo $DOTFILES_CONTAINER $aliases[fd] $aliases[bat]' 2>&1)" \
    "zsh finds fd and bat under the names Debian gives them"
else
  test_skip "zsh is not installed"
fi

test_start "devcontainer_survives_a_file_or_tool_that_fails"
start failing APPLY_RC=1 MISE_RC=1
assert_equals "0" "$RC" "the container still starts"
assert_contains "Some files failed to apply" "$OUT" "and says that files failed"
assert_contains "Some mise tools failed to install" "$OUT" "and that tools did"

test_start "devcontainer_clones_when_the_script_came_alone"
mkdir -p "$WORK/alone/bin"
cp "$SCRIPT" "$WORK/alone/bin/"
trace_as "$WORK/alone/bin/install-full.sh" "$REPO_ROOT/.devcontainer/install-full.sh"
SCRIPT="$WORK/alone/bin/install-full.sh"
start cloned
assert_contains "git clone --depth 1 https://github.com/sebastienrousseau/dotfiles.git $H/.dotfiles" "$(calls)" "it fetches the repository"
assert_contains "chezmoi init --source=$H/.dotfiles " "$(calls)" "and applies the clone"
start cloned
assert_equals "0" "$(calls | grep -c '^git clone')" "which a second start keeps"

test_start "devcontainer_json_runs_it"
DEV="$REPO_ROOT/.devcontainer"
command="$(config_query "$DEV/devcontainer.json" 'd["postCreateCommand"]')"
assert_equals "yes" "$([[ -x "$REPO_ROOT/$command" ]] && echo yes)" "$command can be started from the workspace"
assert_equals "yes" "$([[ -f "$DEV/$(config_query "$DEV/devcontainer.json" 'd["build"]["dockerfile"]')" ]] && echo yes)" "and its image has a Dockerfile"

# docker_step WORDS: the Dockerfile's RUN step with WORDS in it, as the shell
# gets it, after the ARG defaults.
docker_step() {
  python3 - "$DEV/Dockerfile" "$1" <<'PY'
import re, sys
text = re.sub(r"(?m)^\s*#.*\n", "", open(sys.argv[1], encoding="utf-8").read()).replace("\\\n", " ")
for line in text.splitlines():
    word, _, rest = line.partition(" ")
    if word == "ARG" or (word == "RUN" and sys.argv[2] in rest):
        print(rest)
PY
}
# Only stand-ins are on PATH: a step can neither download nor delete.
IMAGE="$WORK/image"
for name in curl tar install rm bash; do stub "$IMAGE" "$name" </dev/null; done
stub "$IMAGE" uname <<<'echo "$ARCH"'
stub "$IMAGE" sha256sum <<<'while read -r line; do echo "$line" >>"$CALLS"; done'
mkdir -p "$WORK/tools"
cp "$REPO_ROOT/defaults/dot_config/dotfiles/versions.env" "$WORK/tools/"

# pins ARCH: what the image must check, from the installer's own pins.
pins() {
  # shellcheck source=/dev/null
  source "$WORK/tools/versions.env"
  local tool sum
  for tool in STARSHIP ZOXIDE MISE; do
    sum="${tool}_SHA256_$1"
    printf '%s  %s.tar.gz\n' "${!sum}" "$(tr '[:upper:]' '[:lower:]' <<<"$tool")"
  done
}

test_start "devcontainer_image_installs_the_pinned_tools"
for row in "x86_64 X86_64 x86_64|linux-x64" "aarch64 AARCH64 aarch64|linux-arm64"; do
  read -r arch suffix archive <<<"$row"
  : >"$CALLS"
  (cd "$WORK/tools" && PATH="$IMAGE" ARCH="$arch" /bin/sh -c "$(docker_step versions.env)") >"$WORK/out" 2>&1
  assert_equals "0" "$?" "$arch: the step runs: $(cat "$WORK/out")"
  assert_equals "$(pins "$suffix")" "$(grep -E '^[0-9a-f]{64}  ' "$CALLS")" "$arch: each archive is checked against its pin"
  assert_equals "3" "$(grep -cE "^curl .*https://github.com/.*($archive)" "$CALLS")" "$arch: and is the one for the machine"
  assert_contains "install -m 0755 starship zoxide mise/bin/mise /usr/local/bin/" "$(cat "$CALLS")" "$arch: and all three are installed"
done

test_start "devcontainer_image_installs_chezmoi_verified"
: >"$CALLS"
PATH="$IMAGE" /bin/sh -c "$(docker_step 'install-chezmoi-verified.sh "')" >"$WORK/out" 2>&1
assert_equals "0" "$?" "the step runs: $(cat "$WORK/out")"
assert_contains "bash /tmp/install-chezmoi-verified.sh $(config_query "$REPO_ROOT/.github/workflows/perf-baseline.yml" 'd["env"]["CHEZMOI_VERSION"]') /usr/local/bin" \
  "$(cat "$CALLS")" "with the version CI uses, through the script that checks its hash"

print_summary

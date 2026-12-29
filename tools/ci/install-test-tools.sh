#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Install the programs that dot configures or drives, so that their tests run
# in CI. Until v0.2.581 the runners had no Neovim, Nushell, bat, delta or fd:
# every test of those parts was skipped there, on Linux and on macOS.
#
# Homebrew, which GitHub's Linux image has as well, so both systems get the
# same programs from one list. Only these go on PATH, as links in a folder of
# their own: Homebrew's folder also has a python3 and other commands that
# would take the place of the runner's.
#
# GNU coreutils is left out on purpose: a Mac has no `timeout`, and code that
# relies on it has to fail here.
#
# Usage: tools/ci/install-test-tools.sh [FORMULA[:COMMAND]...]
#   The default is the list below; more are added to it. A formula with
#   several commands is named once for each.
set -euo pipefail

TOOLS=(
  age age:age-keygen bat fd git-delta:delta gitleaks luacheck mandoc minisign mise neovim:nvim nushell:nu
  ripgrep:rg ruff shfmt tmux "$@"
)

# On Linux it is installed and not on PATH.
brew="$(command -v brew || true)"
[[ -n "$brew" ]] || brew="${LINUXBREW:-/home/linuxbrew/.linuxbrew/bin/brew}"
[[ -x "$brew" ]] || {
  echo "::error::Homebrew is not on this runner, so the tests of Neovim, Nushell and others cannot run" >&2
  exit 1
}

export HOMEBREW_NO_INSTALL_UPGRADE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ENV_HINTS=1
formulas=()
while IFS= read -r formula; do formulas+=("$formula"); done < <(printf '%s\n' "${TOOLS[@]%%:*}" | sort -u)
for attempt in 1 2 3; do
  if "$brew" install --quiet "${formulas[@]}"; then break; fi
  echo "::warning::brew install, attempt $attempt of 3, failed" >&2
  sleep "${RETRY_SECONDS:-10}"
done

# What counts is that each command is there and runs, not what brew said.
bin="${RUNNER_TEMP:?}/test-tools"
prefix="$("$brew" --prefix)"
mkdir -p "$bin"
failed=0
for tool in "${TOOLS[@]}"; do
  command="${tool##*:}"
  if [[ -x "$prefix/bin/$command" ]]; then
    ln -sf "$prefix/bin/$command" "$bin/$command"
    printf 'installed: %s\n' "$command"
  elif command -v "$command" >/dev/null 2>&1; then
    printf 'the runner has: %s (%s)\n' "$command" "$(command -v "$command")"
  else
    echo "::error::$command is not installed" >&2
    failed=1
  fi
done
echo "$bin" >>"${GITHUB_PATH:?}"
exit "$failed"

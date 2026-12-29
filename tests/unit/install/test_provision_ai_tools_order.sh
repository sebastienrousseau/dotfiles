#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# install/provision/run_onchange_15-ai-cli-tools.sh: the AI tools that run
# on node or python (codex, copilot, aider) need mise's runtimes installed
# first. Run before `mise install`, `dot ai install` failed each of them
# ("requires configured install dependency 'node@26', but its selected
# version is not installed", drill A1). `dot ai install --yes` also installs
# mise when it is missing, so then it runs again once the runtimes exist.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/ai-tools-order.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/src/bin" "$WORK/path" "$WORK/home"
chezmoi --source "$REPO_ROOT/defaults" execute-template \
  <"$REPO_ROOT/install/provision/run_onchange_15-ai-cli-tools.sh.tmpl" >"$WORK/run.sh"

# A stub `dot` that logs `dot ai install`, and a stub mise installer that
# puts a mise logging `mise install` on PATH, or fails with MISE_FAILS.
mkdir -p "$WORK/src/lib/dot"
cat >"$WORK/src/bin/dot" <<EOF
#!/usr/bin/env bash
[ "\$3" != native ] || { echo "native, in the background" | tee "$WORK/native"; exit 0; }
echo "dot \$*" >>"$WORK/calls"
EOF
cat >"$WORK/src/lib/dot/preflight.sh" <<EOF
dot_install_mise() {
  echo "get mise (\$1)" >>"$WORK/calls"
  [ -z "\${MISE_FAILS:-}" ] || return 1
  printf '#!/bin/sh\necho "mise \$*" >>"%s/calls"\n' "$WORK" >"$WORK/path/mise"
  chmod +x "$WORK/path/mise"
}
EOF

# The system's commands without mise: a distribution may package mise in
# /usr/bin, and then the without-mise case found it there.
sys_path="$(PATH=/usr/bin:/bin path_without "$WORK/sys" mise)"

# run <with_mise>: the rendered script with only the stubs and the system.
run() {
  rm -f "$WORK/calls" "$WORK/path/mise" "$WORK/native"
  if [[ "$1" == yes ]]; then
    printf '#!/bin/sh\necho "mise $*" >>"%s/calls"\n' "$WORK" >"$WORK/path/mise"
    chmod +x "$WORK/path/mise"
  fi
  env -i "${TRACE_ENV[@]}" HOME="$WORK/home" PATH="$WORK/path:$sys_path" DOTFILES_SOURCE_DIR="$WORK/src" \
    MISE_FAILS="${MISE_FAILS:-}" bash "$WORK/run.sh" >"$WORK/out" 2>&1
  echo "$?" >"$WORK/rc"
  paste -sd '|' "$WORK/calls"
}

test_start "with_mise_the_runtimes_come_first"
assert_equals "mise install|dot ai install all --yes" "$(run yes)" \
  "mise install (node, python, the conf.d tools) runs before dot ai install"
assert_equals "0" "$(cat "$WORK/rc")" "and the script succeeds"

# Ollama is 1.7 GB: not with the other mise tools, but last.
test_start "ollama_comes_last"
cat >"$WORK/path/mise" <<EOF
#!/bin/sh
echo "mise \$*, without \$MISE_DISABLE_TOOLS" >>"$WORK/calls"
EOF
sed -i.bak "s/^echo \"dot .*/echo \"dot \\\$*, without \\\${MISE_DISABLE_TOOLS:-nothing}\" >>\"${WORK//\//\\/}\/calls\"/" "$WORK/src/bin/dot"
rm -f "$WORK/calls"
env -i "${TRACE_ENV[@]}" HOME="$WORK/home" PATH="$WORK/path:$sys_path" DOTFILES_SOURCE_DIR="$WORK/src" bash "$WORK/run.sh" >/dev/null 2>&1
assert_equals "mise install, without aqua:ollama/ollama|dot ai install all --yes, without nothing" \
  "$(paste -sd '|' "$WORK/calls")" "mise leaves it out, dot ai install does not"
mv "$WORK/src/bin/dot.bak" "$WORK/src/bin/dot"

test_start "tools_with_their_own_installer_do_not_wait_for_mise"
assert_file_exists "$WORK/native" "dot ai install native ran"
assert_contains "native, in the background" "$(cat "$WORK/out")" "and what it said is shown"

# The verified release, not Homebrew's: on a Mac this script runs beside
# `brew bundle`, and two brews wait for each other. `dot ai install` used to
# run twice here, the first time failing every tool that needs a runtime.
test_start "without_mise_it_is_installed_first_and_dot_ai_runs_once"
assert_equals "get mise (release)|mise install|dot ai install all --yes" "$(run no)" \
  "mise, then the runtimes, then dot ai install, each once"

# One npm download that trickled held a setup for four minutes. The stub's
# first install never ends; the one after it succeeds.
test_start "a_mise_install_that_hangs_is_stopped_and_run_again"
run no >/dev/null
rm -f "$WORK/calls"
cat >"$WORK/path/mise" <<EOF
#!/usr/bin/env bash
echo "mise \$*" >>"$WORK/calls"
[ "\$(grep -c '^mise install' "$WORK/calls")" -gt 1 ] || exec sleep 60
EOF
started=$SECONDS
env -i "${TRACE_ENV[@]}" HOME="$WORK/home" PATH="$WORK/path:$sys_path" DOTFILES_SOURCE_DIR="$WORK/src" \
  DOT_MISE_FIRST_TRY_SECONDS=2 bash "$WORK/run.sh" >"$WORK/out" 2>&1
assert_equals "0" "$?" "the script succeeds"
assert_equals "mise install|mise install|dot ai install all --yes" "$(paste -sd '|' "$WORK/calls")" \
  "the second install, then the AI tools"
assert_true "((SECONDS - started < 30))" "without waiting for the first"
assert_contains "starting it again" "$(cat "$WORK/out")" "and it says so"

test_start "a_failed_mise_install_is_reported_and_the_rest_still_runs"
assert_equals "get mise (release)|dot ai install all --yes" "$(MISE_FAILS=1 run no)" \
  "dot ai install still installs what needs no mise"
assert_contains "[ERROR]" "$(cat "$WORK/out")" "and the failure is said"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# A command that changes or deletes something refuses an option it does not
# know: `--dry-rnu` used to run it, and so did `--dry-run` where there was no
# dry run. Every tool those commands call is a stand-in that notes its call.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-options.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
CALLS="$WORK/calls"
mkdir -p "$WORK/bin"
for tool in sudo chezmoi mise tmux step ufw systemctl resolvectl gsettings defaults killall sysctl; do
  printf '#!/bin/sh\necho "%s $*" >>"%s"\n' "$tool" "$CALLS" >"$WORK/bin/$tool"
  chmod +x "${WORK:?}/bin/$tool"
done

# A checkout of its own: `dot fleet policy set` writes to it.
mkdir -p "$WORK/src"
trace_copy "$REPO_ROOT/bin" "$WORK/src/"
trace_copy "$REPO_ROOT/lib" "$WORK/src/"
trace_copy "$REPO_ROOT/plugins" "$WORK/src/"
trace_copy "$REPO_ROOT/scripts" "$WORK/src/"
trace_copy "$REPO_ROOT/defaults" "$WORK/src/"
trace_copy "$REPO_ROOT/.chezmoiroot" "$WORK/src/"
export COV_ROOT="$WORK/src"
POLICY="$WORK/src/defaults/dot_config/dotfiles/agent-profiles.json"

# fresh: a home with something for each command to remove.
fresh() {
  rm -rf "${WORK:?}/home"
  mkdir -p "$WORK/home/.ssh" "$WORK/home/.cache/zsh"
  echo cert >"$WORK/home/.ssh/id_ed25519-cert.pub"
  echo cache >"$WORK/home/.cache/zsh/x-init.zsh"
  : >"$CALLS"
}

# dot WORD...: run it, with every switch that lets it act turned on.
dot() {
  RC=0
  OUT="$(env -u XDG_CONFIG_HOME -u XDG_CACHE_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME HOME="$WORK/home" \
    PATH="$WORK/bin:$PATH" NO_COLOR=1 TERM=dumb DOTFILES_SHOW_LOGO=0 DOTFILES_TUNING=1 DOTFILES_FIREWALL=1 \
    DOTFILES_TELEMETRY=1 DOTFILES_DOH=1 DOTFILES_LOCK=1 DOTFILES_USB_SAFETY=1 DOTFILES_PROFILE=laptop \
    bash "$WORK/src/bin/dot" "$@" 2>&1 <<<n)" || RC=$?
}

# state: what a command could have changed.
state() {
  cat "$CALLS"
  (cd "$WORK/home" && find .ssh .cache/zsh -type f | LC_ALL=C sort)
  cksum "$POLICY"
}

# refused WORD...: exit 64, naming the option, before anything is touched.
refused() {
  local before
  fresh
  before="$(state)"
  test_start "refuses: dot $*"
  dot "$@"
  assert_equals "64" "$RC" "a usage error: $OUT"
  assert_contains "unknown option '${*: -1}'" "$OUT" "the option is named"
  assert_equals "$before" "$(state)" "and nothing was run or removed"
}

refused system update --dry-rnu
refused system update --dry-run
refused system settings apply --dry-run
refused system clean --logs --dry-run
refused config update --dry-rnu
refused config uninstall --dry-run
refused secret cert remove --dry-run
refused session stop work --dry-run
refused session --no-such-option
refused shell clean --dry-run
refused tool remove --yes --dry-rnu
refused fleet policy set strict --dry-run
for name in firewall telemetry dns lock usb; do
  refused security "$name" apply --dry-rnu
done

test_start "a_dry_run_that_exists_changes_nothing"
fresh
dot tool remove --yes --dry-run
assert_equals "0|mise prune --dry-run" "$RC|$(cat "$CALLS")" "dot tool remove, even with --yes"
fresh
dot config update --dry-run
assert_equals "0" "$RC" "dot config update: $OUT"
assert_contains "--dry-run" "$(grep -E '^chezmoi (update|apply)' "$CALLS")" "chezmoi is told so"
fresh
dot security firewall apply --dry-run
assert_equals "0|" "$RC|$(grep '^sudo' "$CALLS")" "dot security firewall apply"

test_start "a_check_never_applies"
applied() { grep -cE '^chezmoi (apply|update|init)' "$CALLS"; }
for words in "--check" "-c" "-c --force" "--force -c"; do
  for name in "config sync" sync; do
    fresh
    # shellcheck disable=SC2086 # words
    dot $name $words
    assert_equals "0" "$(applied)" "dot $name $words applies nothing: $(paste -sd ';' - <"$CALLS")"
    assert_contains "chezmoi diff" "$(cat "$CALLS")" "dot $name $words shows what would change"
  done
done
for words in "--pull --check" "-c --pull"; do
  fresh
  # shellcheck disable=SC2086 # words
  dot config sync $words
  assert_equals "64|0" "$RC|$(applied)" "dot config sync $words: a check fetches nothing, so it is refused"
done

# An option that promises to change nothing has to keep that in its short form.
test_start "a_short_promise_is_the_long_one"
while IFS='|' read -r _ command long short _; do
  fresh
  # shellcheck disable=SC2086 # words
  dot $command "--$long"
  want="$RC $(state)"
  fresh
  # shellcheck disable=SC2086
  dot $command "-$short"
  assert_equals "$want" "$RC $(state)" "dot $command -$short does what --$long does"
done < <(grep -E '^flag\|[^|]+\|(check|dry-run)\|[a-zA-Z]\|' "$REPO_ROOT/lib/dot/data/commands.txt")

test_start "uninstall_takes_the_short_form_of_force"
OUT="$(bash -c 'source "$1"; run_script() { printf "%s|" "$@"; }; cmd_uninstall -f' _ "$REPO_ROOT/plugins/config/libexec/config.sh" 2>&1)"
assert_equals "scripts/uninstall.sh|Uninstall script|-f|" "$OUT" "the table has -f, so the script gets it"

test_start "without_a_stray_option_they_still_act"
fresh
dot shell clean
assert_equals "0|no" "$RC|$([[ -e "$WORK/home/.cache/zsh/x-init.zsh" ]] && echo yes || echo no)" "the caches are cleared"
fresh
dot tool remove --yes
assert_equals "0|mise prune" "$RC|$(cat "$CALLS")" "orphans are pruned"
fresh
dot tool remove node --yes
assert_equals "64|" "$RC|$(cat "$CALLS")" "a tool named is a mistake: every orphan would go, not that one"
fresh
dot session stop work
assert_contains "kill-session -t =work:" "$(cat "$CALLS")" "the session is stopped"
fresh
dot fleet policy set strict
assert_equals "0|strict" "$RC|$(jq -r .rbac.enforcement "$POLICY")" "the policy is set"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]

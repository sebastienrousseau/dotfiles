#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Each case fails on one fault that the full mutation run of 2026-12-29 put in
# a plugin and no test noticed.
# shellcheck disable=SC1090,SC1091,SC2016,SC2034,SC2329
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/plugin-faults.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK"/{home/.config,bin,gnu,brew,perl,slow,tui,hook}
export HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/home/.config" XDG_STATE_HOME="$WORK/state"
export XDG_DATA_HOME="$WORK/home/.local/share" XDG_CACHE_HOME="$WORK/cache" XDG_RUNTIME_DIR="$WORK"
export NO_COLOR=1 DOTFILES_NONINTERACTIVE=1

# standin FILE BODY: a program.
standin() { printf '#!%s\n%s\n' "$BASH" "$2" >"$1" && chmod +x "${1:?}"; }

# ── dot agent context: which repository it writes to ────────────────────────
agents() { (source "$REPO_ROOT/plugins/agent/libexec/agents.sh" && set +e && "$@"); }
git init -q "$WORK/other"
git init -q "$WORK/dotfiles"
touch "$WORK/dotfiles/.chezmoidata.toml"

test_start "agent_context_leaves_other_repositories_alone"
standin "$WORK/bin/chezmoi" 'exit 1'
out="$(cd "$WORK/other" && PATH="$WORK/bin:$PATH" agents _agents_repo_root)"
assert_equals "1:" "$?:$out" "a repository without the dotfiles' data is refused"

test_start "agent_context_passes_over_a_chezmoi_source_without_the_data"
standin "$WORK/bin/chezmoi" "echo '$WORK/other'"
out="$(cd "$WORK/dotfiles" && PATH="$WORK/bin:$PATH" agents _agents_repo_root)"
assert_equals "$(cd "$WORK/dotfiles" && git rev-parse --show-toplevel)" "$out" "and takes the checkout it is in"

test_start "agent_context_compares_all_of_the_text"
printf '# CLAUDE.md\n\none\n---\n\ntwo\n---\n\n**Need richer context?** See AGENTS.md\n' >"$WORK/plain.md"
assert_equals $'\none\ntwo' "$(agents _agents_body "$WORK/plain.md")" "what follows a rule counts, the footer does not"
printf '<!-- made\n     by hand -->\nnot yet\n\none\n' >"$WORK/header.md"
assert_equals $'not yet\n\none' "$(agents _agents_body "$WORK/header.md")" "the header ends with its comment: a rule right below it counts"

# ── dot agent delegate: the time limit ──────────────────────────────────────
# bounded PATH SECONDS COMMAND...
bounded() {
  local path="$1"
  shift
  (source "$REPO_ROOT/plugins/agent/libexec/agent.sh" && set +e && PATH="$path" && hash -r && _agent_run_bounded "$@")
}
standin "$WORK/gnu/timeout" 'echo "timeout $*"'
standin "$WORK/gnu/gtimeout" 'echo "gtimeout $*"'
standin "$WORK/brew/gtimeout" 'echo "gtimeout $*"'

test_start "a_delegate_is_bounded_by_the_timeout_there_is"
assert_equals "timeout 5 work" "$(bounded "$WORK/gnu" 5 work)" "timeout, when there is one"
assert_equals "gtimeout 5 work" "$(bounded "$WORK/brew" 5 work)" "or Homebrew's gtimeout"

if command -v perl >/dev/null 2>&1; then
  ln -s "$(command -v perl)" "$WORK/perl/perl"
  test_start "a_delegate_that_does_not_exist_fails_without_timeout"
  bounded "$WORK/perl" 5 "$WORK/no-such-program" 2>/dev/null
  assert_equals "127" "$?" "with the shell's status for it"
fi

# ── dot ai ──────────────────────────────────────────────────────────────────
AI="$REPO_ROOT/plugins/ai/libexec/ai.sh"
# ai_fn COMMAND...: one function of the script, which --help loads and leaves.
ai_fn() {
  (
    cmd=("$@")
    set -- --help
    source "$AI" >/dev/null 2>&1
    set +e
    "${cmd[@]}"
  ) </dev/null
}

test_start "raw_mode_prints_no_banner"
cp -R "$REPO_ROOT/lib/dot" "$WORK/sdk"
echo 'dot_ui_command_banner() { echo "banner $1"; }' >>"$WORK/sdk/sdk.sh"
assert_contains "banner AI and Agents" "$(DOT_SDK="$WORK/sdk" bash "$AI" --help 2>&1)" "there is one otherwise"
assert_not_contains "banner" "$(DOT_AI_RAW=1 DOT_SDK="$WORK/sdk" bash "$AI" --help 2>&1)" "and none in raw mode"

test_start "help_lists_the_styles_there_are"
mkdir -p "$XDG_CONFIG_HOME/ai/patterns"
touch "$XDG_CONFIG_HOME/ai/patterns/terse.md"
out="$(ai_fn _show_ai_bridge_usage 2>&1)"
assert_contains "  - terse" "$out" "each by name"
assert_not_contains "(none)" "$out" "and does not add that there are none"

test_start "asking_a_tool_for_its_version_is_bounded"
standin "$WORK/slow/timeout" "echo \"timeout \$1\" >>'$WORK/timeouts'; shift; exec \"\$@\""
standin "$WORK/slow/claude" 'echo 2.1.3'
PATH="$WORK/slow:$PATH" ai_fn _ai_refresh_status_cache "A|agent|Claude|claude|x" >/dev/null 2>&1
assert_equals "timeout 8" "$(cat "$WORK/timeouts" 2>/dev/null)" "so that one that hangs is given up"

test_start "a_tool_that_nothing_installs_is_an_error"
out="$(ai_fn _ai_ensure_installed made-up made-up 2>&1)"
assert_equals "1" "$?" "it fails"
assert_contains "no installer available for made-up" "$out" "and says so"

test_start "only_a_word_in_lower_case_is_taken_for_a_command"
ai_fn _ai_refuse_near_verb Update 2>/dev/null
assert_equals "1" "$?" "Update is a prompt"
ai_fn _ai_refuse_near_verb instal 2>/dev/null
assert_equals "0" "$?" "instal is a mistyped command"

# lib COMMAND...: one function of the library, with its helpers replaced.
lib() {
  (
    source "$REPO_ROOT/lib/dot/utils.sh"
    source "$REPO_ROOT/plugins/ai/libexec/ai/ai-commands.sh"
    set +e
    ai_update_todo() { todo=(claude); }
    _ai_install_todo() { todo=(claude); }
    ai_prepare() { return "${PREPARED:-0}"; }
    dot_consent() { return "${CONSENT:-0}"; }
    "$@"
  ) </dev/null
}

test_start "an_update_or_install_without_its_tools_fails"
PREPARED=1 lib _ai_update >/dev/null 2>&1
assert_equals "1" "$?" "update"
PREPARED=1 lib cmd_ai_install >/dev/null 2>&1
assert_equals "1" "$?" "install"

test_start "saying_no_to_an_update_or_install_is_no_failure"
out="$(CONSENT=1 lib _ai_update 2>&1)"
assert_equals "0" "$?" "update"
assert_contains "nothing updated" "$out" "which says so"
out="$(CONSENT=1 lib cmd_ai_install 2>&1)"
assert_equals "0" "$?" "install"
assert_contains "nothing installed" "$out" "which says so"

test_start "a_tool_that_is_there_is_not_installed_again"
# again WHAT: dot ai install WHAT, with every tool installed.
again() {
  has_command() { :; }
  _ai_tool_present() { :; }
  _ai_install_batch() { echo "installs $*"; }
  cmd_ai_install "$@"
}
for tool in claude all; do
  out="$(ai_fn again "$tool" 2>&1)"
  assert_equals "0" "$?" "$tool: it is no failure"
  assert_contains "already installed" "$out" "$tool: it says so"
  assert_not_contains "nothing installed" "$out" "$tool: and asks for no consent"
  assert_not_contains "installs" "$out" "$tool: and does nothing"
done

test_start "the_cockpit_stays_out_of_a_pipe"
standin "$WORK/tui/dot-ai-tui" 'echo cockpit'
assert_equals "plain" "$(PATH="$WORK/tui:$PATH" lib _ai_cockpit echo plain)" "the plain list is printed"

test_start "status_fails_when_it_could_not_ask"
PATH="$WORK/tui:$PATH" TMPDIR="$WORK/no-such-directory" lib cmd_ai_agent_status >/dev/null 2>&1
assert_equals "1" "$?" "without a place for the costs"
standin "$WORK/hook/bash" 'exit 6' # runs the hook
PATH="$WORK/hook:$WORK/tui:$PATH" lib cmd_ai_agent_status >/dev/null 2>&1
assert_equals "6" "$?" "or when the hook fails, with its status"
if command -v jq >/dev/null 2>&1; then
  TMPDIR="$WORK/no-such-directory" ai_fn ai_status_fleet >/dev/null 2>&1
  assert_equals "1" "$?" "or for the answers of the fleet"
fi

test_start "start_refuses_an_option_it_does_not_know"
ai_fn _ai_rt_start_opts --no-such-option claude
assert_equals "1" "$?" "and does not take it for the agent"

test_start "a_full_roster_offers_nothing_to_install"
offers() {
  dot_can_ask() { :; }
  _ai_can_offer
}
missing=(claude)
ai_fn offers
assert_equals "0" "$?" "a missing tool is offered"
missing=()
ai_fn offers
assert_equals "1" "$?" "but not none"

test_start "wait_refuses_an_option_it_does_not_know"
(ulimit -t 5 && ai_fn cmd_ai_wait --no-such-option) >/dev/null 2>&1
assert_equals "64" "$?" "and does not read it for ever"

# native GUM TOOL: install TOOL, with an installer that prints what it was
# given and ends with STATUS, and gum installed or not.
native() {
  (
    source "$REPO_ROOT/lib/dot/utils.sh"
    source "$REPO_ROOT/plugins/ai/libexec/ai/ai-install.sh"
    set +e
    command() { [[ "$*" != "-v gum" || "$GUM" == yes ]] && builtin command "$@"; }
    gum() { while [[ "$1" != -- ]]; do shift; done && shift && echo "with gum" && "$@"; }
    curl() { echo ' 0.0.7 '; }
    download_verified_script() {
      [[ "${STATUS:?}" != none ]] || return 1
      echo "echo ran \$CONFIGURE\$AMP_VERSION; exit $STATUS" >"$2"
    }
    GUM="$1"
    "install_$2_native"
  ) 2>&1 </dev/null
}

test_start "an_installer_that_fails_is_reported_and_no_other"
for tool in claude agy kimi goose amp hc; do
  for gum in yes no; do
    out="$(STATUS=0 native "$gum" "$tool")"
    assert_contains "ran" "$out" "$tool, gum $gum: the installer runs"
    assert_not_contains "failed" "$out" "$tool, gum $gum: nothing failed"
    assert_contains "install failed" "$(STATUS=1 native "$gum" "$tool")" "$tool, gum $gum: it says that it failed"
  done
  out="$(STATUS=none native no "$tool")"
  assert_equals "0" "$?" "$tool: a refused download does not end the command"
  assert_contains "download/validation failed" "$out" "$tool: a download that is refused is reported"
  assert_not_contains "ran" "$out" "$tool: and nothing runs"
done

test_start "a_tool_with_no_way_to_install_it_has_a_status_of_its_own"
(
  source "$REPO_ROOT/lib/dot/utils.sh"
  source "$REPO_ROOT/plugins/ai/libexec/ai/ai-provision.sh"
  ai_install_method() { echo "by-hand:made-up"; }
  ai_install_tool made-up
)
assert_equals "2" "$?" "not that of one that was installed"
(
  source "$REPO_ROOT/lib/dot/utils.sh"
  source "$REPO_ROOT/plugins/ai/libexec/ai/ai-update.sh"
  ai_install_method() { return 1; }
  ai_update_tool made-up
)
assert_equals "2" "$?" "nor of one that was updated"

test_start "an_installer_gets_what_it_needs"
assert_contains "ran false" "$(STATUS=0 native no goose)" "goose is told not to configure itself"
assert_contains "ran 0.0.7" "$(STATUS=0 native no amp)" "amp gets its version without white space"

if command -v jq >/dev/null 2>&1; then
  test_start "the_inventory_bounds_each_tool"
  rm -f "$WORK/timeouts"
  PATH="$WORK/slow:$PATH" bash "$REPO_ROOT/plugins/ai/libexec/inventory.sh" show --json >/dev/null 2>&1
  assert_contains "timeout 8" "$(cat "$WORK/timeouts" 2>/dev/null)" "so that one that hangs is given up"

  test_start "the_inventory_asks_a_tool_that_mise_does_not_know"
  mkdir -p "$WORK/mise/shims"
  standin "$WORK/mise/shims/claude" 'echo 2.1.3'
  standin "$WORK/mise/shims/mise" 'exit 1'
  assert_contains '"version":"2.1.3"' \
    "$(PATH="$WORK/mise/shims:$PATH" bash "$REPO_ROOT/plugins/ai/libexec/inventory.sh" show --json 2>/dev/null)" "for its version"
fi

test_start "the_gateway_s_export_needs_python"
out="$(PATH="$(host_path_without "$WORK/sys" python3)" "$BASH" "$REPO_ROOT/plugins/ai/libexec/gateway.sh" export 2>&1)"
assert_equals "1" "$?" "it fails without it"
assert_contains "needs python3" "$out" "and says so"

# after_apply PICKED...: what dot apply offers when these are picked, with an
# installer that fails.
after_apply() {
  (
    source "$REPO_ROOT/plugins/ai/libexec/hooks/on-apply.sh" >/dev/null
    set +e
    picked=("$@")
    mise() { :; }
    _on_apply_choose() { _to_install=(${picked[@]+"${picked[@]}"}); }
    ai_install_tool() { return 1; }
    ai_install_report() { echo "$1: $3"; }
    _missing=(claude)
    DOT_HOOK_INTERACTIVE=1 _on_apply_offer
  ) </dev/null
}
test_start "apply_installs_what_was_picked_and_no_more"
assert_equals "1" "$(after_apply | wc -l | tr -d ' ')" "nothing picked, nothing said"
assert_contains "claude: 1" "$(after_apply claude)" "one that failed is not reported as installed"

test_start "an_agent_budget_without_dot_policy_fails"
out="$(bash "$REPO_ROOT/plugins/agent/libexec/budget.sh" show 2>&1)"
assert_equals "1" "$?" "it has nothing to judge with"
assert_contains "not built" "$out" "and says so"

# ── dot doctor, config, secret, system ──────────────────────────────────────
test_start "a_doctor_that_prints_json_warns_of_nothing_else"
# doctor ARG...: dot doctor, with a stand-in for its script.
mkdir -p "$WORK/src/scripts/diagnostics"
echo 'echo ran' >"$WORK/src/scripts/diagnostics/doctor-unified.sh"
doctor() {
  (
    source "$REPO_ROOT/plugins/doctor/libexec/doctor.sh"
    resolve_source_dir() { echo "$WORK/src"; }
    dot_build_cache_warn() { echo warned; }
    cmd_doctor "$@"
  ) 2>&1
}
assert_equals "ran" "$(doctor --json)" "--json"
assert_equals "ran" "$(doctor -j)" "-j"
assert_equals $'warned\nran' "$(doctor)" "but does otherwise"

test_start "init_takes_one_repository"
out="$(source "$REPO_ROOT/plugins/config/libexec/init.sh" && set +e && user_arg="" && _init_parse one two 2>&1)"
assert_equals "1" "$?" "a second one is an error"

# age_key FILE: what dot secret status calls that age key.
age_key() {
  (SCRIPT_DIR="$REPO_ROOT/plugins/secret/libexec" && source "$SCRIPT_DIR/secret/inventory.sh" &&
    DOT_SECRETS_AGE_KEY="$1" && _inv_age_key)
}
test_start "no_age_key_is_an_answer"
out="$(age_key "$WORK/no-such-key")"
assert_equals "0:absent" "$?:$out" "and not a failure"

test_start "an_age_key_that_others_can_read_is_exposed"
: >"$WORK/age-key"
chmod 600 "$WORK/age-key"
assert_equals "private" "$(age_key "$WORK/age-key")" "one only you can read is not"
chmod 640 "$WORK/age-key"
assert_equals "exposed" "$(age_key "$WORK/age-key")" "one your group can read is"

HOOK="run_before_macos-icloud-symlinks.sh.tmpl"
mkdir -p "$WORK/mac/empty" "$WORK/mac/src"
standin "$WORK/mac/chezmoi" "[[ \$1 == source-path ]] && { echo \"\$SRC\"; exit; }; cat"
icloud() { SRC="$SRC" PATH="$WORK/mac:$PATH" bash "$REPO_ROOT/plugins/system/libexec/system/icloud.sh" "$@" 2>&1; }

test_start "icloud_without_its_hook_is_not_set_up"
for verb in status apply; do
  out="$(SRC="$WORK/mac/empty" icloud "$verb")"
  assert_equals "3" "$?" "$verb, with a chezmoi source that has no hook"
  assert_contains "no chezmoi source holding" "$out" "$verb says why"
done

test_start "icloud_status_fails_with_its_hook"
echo 'echo "no iCloud Drive" >&2; exit 4' >"$WORK/mac/src/$HOOK"
out="$(SRC="$WORK/mac/src" icloud status)"
assert_equals "4" "$?" "with the hook's own status"
assert_contains "no iCloud Drive" "$out" "and its reason"

test_start "icloud_apply_runs_its_hook"
out="$(SRC="$WORK/mac/src" icloud apply)"
assert_equals "4" "$?" "and fails with its status"
echo 'echo linked' >"$WORK/mac/src/$HOOK"
out="$(SRC="$WORK/mac/src" icloud apply)"
assert_equals "0:linked" "$?:$out" "or succeeds with it"
: >"$WORK/mac/src/$HOOK"
out="$(SRC="$WORK/mac/src" icloud apply)"
assert_equals "0:iCloud links: macOS only" "$?:$out" "a hook that renders to nothing is not for this machine"

test_start "icloud_status_counts_errors_only_when_there_are_some"
echo "echo \"[icloud-symlinks] OK 'Music': linked\"" >"$WORK/mac/src/$HOOK"
out="$(SRC="$WORK/mac/src" icloud status)"
assert_contains "1 linked" "$out" "a folder is counted"
assert_not_contains " errors" "$out" "no errors, no word of them"
echo "echo \"[icloud-symlinks] ERR 'Music': no\"" >"$WORK/mac/src/$HOOK"
assert_contains "1 errors" "$(SRC="$WORK/mac/src" icloud status)" "and their number otherwise"

# ── dot cli: modules and hooks ──────────────────────────────────────────────
if command -v jq >/dev/null 2>&1; then
  test_start "removing_hooks_that_are_not_there_is_no_failure"
  out="$(bash "$REPO_ROOT/plugins/cli/libexec/hook-install.sh" remove --agent claude 2>&1)"
  assert_equals "0" "$?" "it exits 0"
  assert_contains "claude: not installed" "$out" "and says so"

  # registry FILE COMMAND...: one function of a part of the registry, whose
  # modules are in $WORK/modules.
  registry() {
    (
      source "$REPO_ROOT/lib/dot/utils.sh"
      source "$REPO_ROOT/plugins/cli/libexec/registry/registry-$1.sh"
      set +e
      _registry_data_dir() { echo "$WORK/modules"; }
      _registry_verify_expected() { echo reached >&2 && return 9; }
      _registry_installed_record() { return 5; }
      _registry_require_jq() { :; }
      shift
      "$@"
    ) 2>&1
  }
  mkdir -p "$WORK/modules/one/1.0" "$WORK/outside/1.0" "$WORK/new"

  test_start "a_module_s_version_cannot_lead_out_of_its_folder"
  echo '{"version":"../../outside/1.0"}' >"$WORK/modules/one/installed.json"
  out="$(registry change _registry_change_open one)"
  assert_equals "1" "$?" "the record is refused"
  assert_contains "damaged" "$out" "as damaged"

  test_start "a_module_s_name_cannot_lead_out_of_the_modules"
  echo '{"version":"1.0"}' >"$WORK/outside/installed.json"
  out="$(registry verify _registry_verify_module ../outside)"
  assert_equals "1" "$?" "it is refused"
  assert_contains "not installed: ../outside" "$out" "before anything is read"

  test_start "a_module_without_its_proof_does_not_run"
  out="$(registry run _registry_proof_archive "$WORK/modules/one")"
  assert_equals "1" "$?" "the check fails"
  assert_contains "before dot kept its signature" "$out" "and says how to get one"

  test_start "an_update_that_cannot_be_recorded_changes_nothing"
  # swap: an update of one, whose record cannot be written.
  swap() {
    _CHANGE_FOLDER="$WORK/modules/one" _CHANGE_OLD="$WORK/modules/.one.old" _CHANGE_NEW="$WORK/modules/.one.new"
    _registry_update_swap '{"version":"2.0"}' "$WORK/new" "$WORK"
  }
  registry change swap >/dev/null
  assert_equals "1" "$?" "it fails"
  assert_dir_exists "$WORK/modules/one/1.0" "and the old version stays"

  test_start "an_update_that_is_stopped_between_two_steps_is_no_success"
  # stopped: what the EXIT trap does when the step before the signal worked.
  stopped() {
    _CHANGE_NAME=one _CHANGE_VERSION=1.0 _CHANGE_STATE=changing
    _CHANGE_NEW="$WORK/new" _CHANGE_OLD="$WORK/old"
    _registry_update_undo() { :; }
    true
    _registry_update_end "$WORK/scratch"
  }
  out="$(registry change stopped)"
  assert_equals "1" "$?" "it fails"
  assert_contains "back as it was" "$out" "and says that it is undone"

  test_start "a_word_no_module_brings_is_left_to_dot"
  out="$(registry run _registry_command no-such-word)"
  assert_equals "127:" "$?:$out" "it is no module's, and nothing is said"
  jq -n --arg f "$HOME/.local/bin/dot-hello" '{version: "1.0", files: [$f]}' >"$WORK/modules/one/installed.json"
  out="$(registry run _registry_command hello)"
  assert_equals "1" "$?" "one whose module cannot be checked does not run"
  assert_contains "dot hello not run" "$(tr -s ' ' <<<"$out")" "and dot says why"
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

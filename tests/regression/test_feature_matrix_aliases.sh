#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Regression for: GH-881
# Regression: FEATURE-MATRIX coverage for the aliases.sh command group —
# `dot shell alias {list,search,why,stats,cheatsheet,tiers}` and `dot shell alias check`.
#
# Split out of test_feature_matrix_tools.sh: every one of these rows shells
# out to the alias manifest, which walks the whole chezmoi alias template
# tree, and together they pushed that file past the 180s per-suite budget
# tests/regression/test_test_framework_invariants.sh allows when it re-runs
# each suite to check the RUN == PASSED + FAILED invariant.

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/feature_matrix_lib.sh"

trap fm_sandbox_teardown EXIT
fm_sandbox_setup

test_fm_aliases_list() {
  test_start "fm_aliases_list"
  fm_run shell alias list
  fm_expect_rc 0
  test_start "fm_aliases_list_is_populated"
  fm_expect_nonempty
  test_start "fm_aliases_list_has_a_table_header"
  fm_expect_out_matches "^ +Name +Value +Source"
  test_start "fm_aliases_list_resolves_an_alias_to_its_source_line"
  fm_expect_out_matches "^ +ll +'[^']+'.*[a-z-]+\.aliases\.sh:[0-9]+"
}

test_fm_aliases_search() {
  test_start "fm_aliases_search"
  fm_run shell alias list git
  fm_expect_rc 0
  test_start "fm_aliases_search_reports_the_query"
  fm_expect_out_matches "Query +git$"
  test_start "fm_aliases_search_lists_matching_aliases"
  fm_expect_out_matches "^ +[A-Za-z0-9_.:-]+ +'git[^']*'"
}

# The same contract on a host without ripgrep. `aliases search` once piped
# the manifest through rg with no fallback (the manifest itself has one),
# so without rg every query answered "No matches" with rc=1. rg is hidden
# from PATH rather than skipped around, so this runs on every host.
test_fm_aliases_search_without_rg() {
  local no_rg
  no_rg="$(fm_path_without rg)"
  test_start "fm_aliases_search_without_rg_hides_rg"
  if PATH="$no_rg" command -v rg >/dev/null 2>&1; then
    fm_fail "rg still resolves on the shadow PATH"
  else
    fm_pass "rg hidden"
  fi
  test_start "fm_aliases_search_without_rg"
  PATH="$no_rg" fm_run shell alias list git
  fm_expect_rc 0
  test_start "fm_aliases_search_without_rg_lists_matching_aliases"
  fm_expect_out_matches "^ +[A-Za-z0-9_.:-]+ +'git[^']*'"
  test_start "fm_aliases_search_without_rg_nomatch"
  PATH="$no_rg" fm_run shell alias list zzz-no-such-alias-zzz
  fm_expect_rc 1
  test_start "fm_aliases_search_without_rg_nomatch_says_so"
  fm_expect_any "No matches" "zzz-no-such-alias-zzz"
}

test_fm_aliases_search_nomatch() {
  test_start "fm_aliases_search_nomatch"
  fm_run shell alias list zzz-no-such-alias-zzz
  fm_expect_rc 1
  test_start "fm_aliases_search_nomatch_says_so"
  fm_expect_any "No matches" "zzz-no-such-alias-zzz"
}

test_fm_aliases_why() {
  test_start "fm_aliases_why"
  fm_run shell alias show ll
  fm_expect_rc 0
  test_start "fm_aliases_why_names_the_alias"
  fm_expect_out_matches "Alias +ll$"
  test_start "fm_aliases_why_shows_the_definition"
  fm_expect_out_matches "^ +[^ ]+ +ll +'[^']+'"
  test_start "fm_aliases_why_shows_the_source_line"
  fm_expect_out_matches "^ +source: .*[a-z-]+\.aliases\.sh:[0-9]+$"
}

test_fm_aliases_why_unknown() {
  test_start "fm_aliases_why_unknown"
  fm_run shell alias show zzz-no-such-alias-zzz
  fm_expect_rc 1
  test_start "fm_aliases_why_unknown_says_so"
  fm_expect_any "not found" "zzz-no-such-alias-zzz"
}

test_fm_aliases_stats() {
  printf ': 1700000000:0;ll\n: 1700000001:0;ll\n: 1700000002:0;gs\n' \
    >"$FM_SANDBOX/.zsh_history"
  test_start "fm_aliases_stats"
  HISTFILE="$FM_SANDBOX/.zsh_history" fm_run shell alias status
  fm_expect_rc 0
  test_start "fm_aliases_stats_names_the_history_file"
  fm_expect_out "History file"
  test_start "fm_aliases_stats_counts_from_history"
  # Two `ll` lines were seeded above; the count must come from them.
  fm_expect_out_matches "^ +2 +ll$"
  rm -f "$FM_SANDBOX/.zsh_history"
}

test_fm_aliases_stats_missing() {
  rm -f "$FM_SANDBOX/.zsh_history"
  test_start "fm_aliases_stats_missing"
  HISTFILE="$FM_SANDBOX/definitely-no-history" fm_run shell alias status
  fm_expect_rc 0
  test_start "fm_aliases_stats_missing_says_so"
  fm_expect_out "none yet"
}

test_fm_aliases_cheatsheet_stdout() {
  test_start "fm_aliases_cheatsheet_stdout"
  fm_run shell alias export --output -
  fm_expect_rc 0
  test_start "fm_aliases_cheatsheet_stdout_is_markdown"
  fm_expect_out "# Alias Cheatsheet"
  test_start "fm_aliases_cheatsheet_stdout_lists_an_alias"
  fm_expect_out_matches '^- `ll` '
}

test_fm_aliases_cheatsheet() {
  local out="$FM_SANDBOX/work/cheatsheet.md"
  test_start "fm_aliases_cheatsheet"
  fm_run shell alias export --output "$out"
  fm_expect_rc 0
  test_start "fm_aliases_cheatsheet_reports_the_target"
  fm_expect_out_matches "Generated +$out$"
  test_start "fm_aliases_cheatsheet_wrote_the_file"
  fm_expect_file "$out"
  test_start "fm_aliases_cheatsheet_file_is_markdown"
  if grep -q '^# Alias Cheatsheet' "$out" 2>/dev/null; then
    fm_pass "heading present"
  else
    fm_fail "written file lacks the cheatsheet heading"
  fi
  test_start "fm_aliases_cheatsheet_rejects_unknown_option"
  fm_run shell alias export --zzz-not-an-option
  fm_expect_rc 64 # a usage error (ADR-020 N10)
  assert_contains "dot: unknown option '--zzz-not-an-option'" "$FM_ERR" "names the option, on stderr"
}

test_fm_aliases_cheatsheet_default() {
  # With no --output the cheatsheet is printed, and no file is written.
  # Drive the sandbox copy so the checkout is left alone.
  local repo before after
  before="$(git -C "$REPO_ROOT" status --porcelain -- docs 2>/dev/null)"
  repo="$(fm_repo_copy_aliases)"
  test_start "fm_aliases_cheatsheet_default"
  fm_run_bin "$repo/bin/dot" shell alias export
  fm_expect_rc 0
  fm_expect_out_matches '^- `ll` '
  test_start "fm_aliases_cheatsheet_default_writes_no_file_into_the_source_tree"
  if [[ -e "$repo/docs/ALIASES_CHEATSHEET.md" ]]; then
    fm_fail "it wrote docs/ALIASES_CHEATSHEET.md"
  else
    fm_pass "nothing written"
  fi
  test_start "fm_aliases_cheatsheet_default_did_not_touch_the_checkout"
  after="$(git -C "$REPO_ROOT" status --porcelain -- docs 2>/dev/null)"
  if [[ "$after" != "$before" ]]; then
    fm_fail "the checkout's docs/ was modified"
  else
    fm_pass "checkout untouched"
  fi
}

test_fm_aliases_tiers() {
  test_start "fm_aliases_tiers"
  fm_run shell alias status --tiers
  fm_expect_rc 0
  test_start "fm_aliases_tiers_reports_the_defaults"
  fm_expect_out_matches "Ecosystems +all$"
  test_start "fm_aliases_tiers_reports_each_ecosystem"
  fm_expect_out_matches "python +enabled$"
}

test_fm_env_dotfiles_alias_tiers() {
  # Each of the five knobs must be reflected in the report rather than
  # ignored: pass a distinctive value and require it back.
  test_start "fm_env_dotfiles_alias_tiers_profile"
  DOTFILES_ALIAS_PROFILE=fm-profile fm_run shell alias status --tiers
  fm_expect_out "fm-profile"

  test_start "fm_env_dotfiles_alias_tiers_ecosystems"
  DOTFILES_ALIAS_ECOSYSTEMS=python fm_run shell alias status --tiers
  fm_expect_out "python"

  test_start "fm_env_dotfiles_alias_tiers_buckets"
  DOTFILES_ALIAS_BUCKETS=fm-bucket fm_run shell alias status --tiers
  fm_expect_out "fm-bucket"

  test_start "fm_env_dotfiles_alias_tiers_security_mode"
  DOTFILES_SECURITY_MODE=fm-strict fm_run shell alias status --tiers
  fm_expect_out "fm-strict"

  test_start "fm_env_dotfiles_alias_tiers_dangerous"
  DOTFILES_ENABLE_DANGEROUS_ALIASES=1 fm_run shell alias status --tiers
  fm_expect_out "Dangerous Aliases"

  # Disabling an ecosystem must actually mark it disabled.
  test_start "fm_env_dotfiles_alias_tiers_disables_an_ecosystem"
  DOTFILES_ALIAS_ECOSYSTEMS=python fm_run shell alias status --tiers
  if printf '%s' "$FM_OUT" | grep -Eq 'node.*disabled|disabled.*node'; then
    fm_pass "node reported disabled"
  else
    fm_fail "node not marked disabled when ecosystems=python"
  fi
}

test_fm_aliases_unknown() {
  test_start "fm_aliases_unknown"
  fm_run shell alias zzz-not-a-subcommand
  fm_expect_rc 127
  test_start "fm_aliases_unknown_message"
  fm_expect_any "is not a command"
}

test_fm_alias_check() {
  test_start "fm_alias_check"
  fm_run shell alias check
  # In a sandboxed HOME the deployed alias file is absent, so the "some
  # aliases missing" verdict, and its exit 1, is the correct answer.
  fm_expect_rc 1
  test_start "fm_alias_check_names_the_missing_file"
  fm_expect_out "Aliases file missing"
  test_start "fm_alias_check_reports_each_alias"
  fm_expect_out_matches "alias ll +missing$"
  test_start "fm_alias_check_gives_a_verdict"
  fm_expect_out "Some aliases are missing"
}

# ── run ────────────────────────────────────────────────────────────────────

echo ""
echo "── FEATURE-MATRIX: aliases ──"
echo ""

test_fm_aliases_list
test_fm_aliases_search
test_fm_aliases_search_without_rg
test_fm_aliases_search_nomatch
test_fm_aliases_why
test_fm_aliases_why_unknown
test_fm_aliases_stats
test_fm_aliases_stats_missing
test_fm_aliases_cheatsheet_stdout
test_fm_aliases_cheatsheet
test_fm_aliases_cheatsheet_default
test_fm_aliases_tiers
test_fm_env_dotfiles_alias_tiers
test_fm_aliases_unknown
test_fm_alias_check

fm_finish

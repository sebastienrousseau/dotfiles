#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# What the entries of cli, config, doctor and tool start for the words after
# `dot <domain>`: which script, with which words. A stand-in for bash writes
# the hand-off down and runs nothing. test_dot_plugin_entry_mapping.sh has the
# other domains.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/entry-words.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/bin" "$WORK/home"
printf '#!/bin/sh\necho "$*" >"%s/started"\n' "$WORK" >"$WORK/bin/bash"
chmod +x "${WORK:?}/bin/bash"

# entry DOMAIN WORD...: sets RC, ERR and STARTED, a path from the repository.
entry() {
  local domain="$1"
  shift
  : >"$WORK/started"
  RC=0
  ERR="$(env -i "${TRACE_ENV[@]}" HOME="$WORK/home" PATH="$WORK/bin:/usr/bin:/bin" DOTFILES_DIR="$REPO_ROOT" DOT_UI_BANNER=0 \
    "$BASH" "$REPO_ROOT/plugins/$domain/dot-$domain" "$@" 2>&1 >/dev/null)" || RC=$?
  STARTED="$(cat "$WORK/started")"
  STARTED="${STARTED#"$REPO_ROOT"/}"
}

test_start "the_words_of_a_domain"
while IFS='|' read -r domain words script args; do
  [[ -n "$domain" && "$domain" != \#* ]] || continue
  [[ "$script" == */* ]] || script="plugins/$domain/libexec/$script"
  # shellcheck disable=SC2086 # a list of words
  entry "$domain" $words
  assert_equals "0|$script${args:+ $args}" "$RC|$STARTED" "dot $domain $words"
  assert_file_exists "$REPO_ROOT/$script" "which is there"
done <<'EOF'
cli|list --available --json|registry.sh|registry list --json
cli|list --json|registry.sh|registry installed --json
cli|show x|registry.sh|registry info x
cli|install x --yes|registry.sh|registry install x --yes
cli|update x|registry.sh|registry update x
cli|remove x|registry.sh|registry remove x
cli|verify x|registry.sh|registry verify x
cli|registry show --json|registry.sh|registry url --json
cli|registry set https://x|registry.sh|registry set-url https://x
cli|completion show zsh|completion.sh|completion zsh
cli|new x|new.sh|x
cli|hook run x|hook.sh|x
cli|hook check --json|hook-check.sh|--json
cli|hook status --json|hook.sh|--status --json
cli|hook install x|hook-install.sh|install x
cli|hook remove x|hook-install.sh|remove x
config|status -v|config.sh|status -v
config|diff x|config.sh|diff x
config|apply --yes|config.sh|apply --yes
config|apply --sandbox x|config.sh|sandbox x
config|sync --pull|config.sh|sync --pull
config|update|config.sh|update
config|edit x|config.sh|edit x
config|add x|config.sh|add x
config|init x|config.sh|init x
config|uninstall|config.sh|uninstall
config|save -m x|config.sh|commit -m x
config|check --fix|config.sh|lint --fix
config|export x|config.sh|bundle x
config|import x|config.sh|restore x
config|path show|config.sh|cd
config|profile show --json|config.sh|profile show --json
config|profile set x|config.sh|profile set x
tool||tool.sh|env
tool|--help|tool.sh|env --help
tool|list|tool.sh|env list
tool|list --json|tool.sh|list-json
tool|list -j|tool.sh|list-json
tool|list --nix x|tool.sh|tools x
tool|list --packages x|tool.sh|packages x
tool|list --locked x|plugins/tool/libexec/version-locks.sh|x
tool|install x|tool.sh|env install x
tool|update x|tool.sh|env upgrade x
tool|remove x|tool.sh|env prune x
tool|set x@1|tool.sh|env use x@1
tool|export x|tool.sh|env emit x
tool|new rust x|tool.sh|new rust x
doctor||doctor.sh|doctor
doctor|--fix|doctor.sh|doctor --fix
doctor|check --json|doctor.sh|doctor --json
doctor|status x|doctor.sh|health x
doctor|fix x|doctor.sh|heal x
doctor|backup x|doctor.sh|backup x
doctor|restore x|doctor.sh|restore x
doctor|rollback x|doctor.sh|rollback x
doctor|perf --ready --pty x|doctor.sh|load-bench-pty x
doctor|perf --ready x|doctor.sh|load-bench x
doctor|perf --profile x|doctor.sh|benchmark x
doctor|perf measure x|doctor.sh|benchmark x
doctor|perf show x|doctor.sh|perf x
doctor|score show x|doctor.sh|scorecard x
doctor|snapshot new x|doctor.sh|snapshot x
doctor|snapshot list x|records.sh|snapshot-list x
doctor|report show x|records.sh|report-show x
doctor|drift show x|doctor.sh|drift x
doctor|conflict list x|doctor.sh|conflicts x
doctor|metric list x|doctor.sh|metrics x
EOF

test_start "a_word_that_is_no_command_starts_nothing"
for domain in cli config doctor tool ui; do
  entry "$domain" nope
  assert_equals "127|" "$RC|$STARTED" "dot $domain nope"
  assert_contains "nope" "$ERR" "is named"
done

print_summary

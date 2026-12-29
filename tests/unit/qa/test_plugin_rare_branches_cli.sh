#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016,SC2034 # code for other shells; SANDBOX_ENV is cli_sandbox.sh's
# What the cli, config, doctor, secret and tool plugins do on the paths a good
# day never takes, and what their modules answer when they are started by
# themselves. test_plugin_rare_branches.sh has the ai, agent and session ones.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/cli_sandbox.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

# module FILE ARG...: a file of plugins/ by itself, in $ROOT. Sets RC and OUT.
ROOT="$REPO_ROOT"
module() {
  local file="$ROOT/plugins/$1"
  shift
  RC=0
  OUT="$(cd "$WORK" && env -i HOME="$SANDBOX_HOME" PATH="$STUBS:$WORK/base" TMPDIR="$WORK" NO_COLOR=1 TERM=dumb WORK="$WORK" \
    DOTFILES_DIR="$ROOT" ${COV_ENV[@]+"${COV_ENV[@]}"} "$BASH" "$file" "$@" 2>&1 </dev/null)" || RC=$?
}
# code FILE CODE: CODE after the SDK and that file.
code() {
  RC=0
  OUT="$(env -i HOME="$SANDBOX_HOME" PATH="$STUBS:$WORK/base" TMPDIR="$WORK" NO_COLOR=1 TERM=dumb WORK="$WORK" DOTFILES_DIR="$REPO_ROOT" \
    ${COV_ENV[@]+"${COV_ENV[@]}"} "$BASH" -c 'set -euo pipefail; source "$1/lib/dot/sdk.sh"; source "$1/plugins/$2"; eval "$3"' _ \
    "$REPO_ROOT" "$1" "$2" 2>&1 </dev/null)" || RC=$?
}
words() { tr -s ' ' <<<"$OUT"; }

test_start "completion_from_a_release_without_the_generator"
ROOT="$WORK/release"
mkdir -p "$ROOT/share/completions/zsh" "$ROOT/defaults" "$ROOT/plugins/cli/libexec"
trace_copy "$REPO_ROOT/lib" "$ROOT/lib"
trace_copy "$REPO_ROOT/plugins/cli/libexec/completion.sh" "$ROOT/plugins/cli/libexec"
echo defaults >"$ROOT/.chezmoiroot"
echo "#compdef dot" >"$ROOT/share/completions/zsh/_dot"
module cli/libexec/completion.sh completion zsh
assert_equals "0|#compdef dot" "$RC|$OUT" "the script that the release has"
module cli/libexec/completion.sh completion fish
assert_equals 1 "$RC" "and one it does not have"
assert_contains "no staged $ROOT/share/completions/fish/dot.fish" "$OUT" "is named"
ROOT="$REPO_ROOT"

test_start "modules_started_by_themselves_know_their_words"
module cli/libexec/new.sh --help
assert_equals 0 "$RC" "cli new --help"
assert_contains "Usage: dot cli new" "$OUT" "shows the usage"
module cli/libexec/new.sh --bogus
assert_equals 64 "$RC" "cli new --bogus"
assert_contains "unknown option: --bogus" "$OUT" "is named"
module tool/libexec/tool.sh --help
assert_equals "0|Usage: tool.sh tools|new|packages|env [args...]" "$RC|$OUT" "tool --help"
module doctor/libexec/records.sh bogus
assert_equals 127 "$RC" "doctor records bogus"
assert_contains "doctor bogus" "$OUT" "is named"
module ui/dot-ui bogus
assert_equals 127 "$RC" "ui bogus"

test_start "config_hands_its_words_on"
hand='run_script() { echo "$1|${*:3}"; }; '
code config/libexec/config.sh "$hand"'cmd_bundle --out x'
assert_equals "0|scripts/ops/bundle.sh|--out x" "$RC|$OUT" "export"
code config/libexec/config.sh 'cmd_update() { echo "update $*"; }; cmd_apply() { echo "apply $*"; }; cmd_diff() { echo "diff $*"; }
  cmd_sync --pull -v; cmd_sync -v --check; cmd_sync -v'
assert_equals "update -v
diff -v
apply -v" "$OUT" "sync with --pull, with --check and without"

test_start "secret_status_of_each_kind"
key="$WORK/identity"
rows='DOT_SECRETS_AGE_KEY="$WORK/identity"; '
code secret/libexec/secret/inventory.sh "$rows"'_inv_provider_ready nonesuch || echo "$WHY"'
assert_equals "dot has no such provider" "$OUT" "a provider that is none"
code secret/libexec/secret/inventory.sh "$rows"'_inv_age_row'
assert_contains "Age key none: dot secret init" "$(words)" "no age key"
: >"$key"
chmod 600 "${WORK:?}/identity"
code secret/libexec/secret/inventory.sh "$rows"'_inv_age_row'
assert_contains "✓ Age key $key" "$(words)" "one that only its owner reads"
chmod 644 "${WORK:?}/identity"
code secret/libexec/secret/inventory.sh "$rows"'_inv_age_row'
assert_contains "others can read $key: chmod 600 it" "$(words)" "one that others can read"
sandbox_stub git <<<'case "$*" in *gpg.format) echo ssh ;; *signingkey) cat "$WORK/signs-with" ;; esac'
while IFS='|' read -r signs want; do
  echo "$signs" >"$WORK/signs-with"
  code secret/libexec/secret/inventory.sh '_inv_signing_key'
  assert_equals "$want" "$OUT" "git signs with $signs"
done <<'EOF'
ssh-ed25519 AAAAkey me@host|AAAAkey
key::sk-ssh-ed25519@openssh.com AAAAsk|AAAAsk
/home/me/keys/id.pub|/home/me/keys/id
EOF

test_start "a_module_file_that_is_gone_is_said_so"
code cli/libexec/registry/registry-change.sh '
  _registry_change_edited() { echo changed; }; _registry_has_line() { grep -qxF -- "$2" <<<"$1"; }
  _registry_shared() { [ "$2" = shared ]; }; _registry_clean_stream() { cat; }
  _CHANGE_ROOT=x; cd "$HOME"; touch changed shared mine
  plan="$(_registry_remove_plan m "$(printf "%s\n" changed shared mine missing)")"; echo "$plan"; _registry_remove_show "$plan"'
assert_contains "$(printf 'changed\tchanged\nshared\tshared\nremove\tmine\ngone\tmissing')" "$OUT" "what a removal does with each file"
assert_contains "Gone $SANDBOX_HOME/missing" "$(words)" "and the preview names it"

test_start "an_update_that_cannot_be_undone_keeps_the_old_files"
undo='_CHANGE_NAME=mod _CHANGE_VERSION=1.0.0 _CHANGE_STATE=changing _CHANGE_NEW="$WORK/new" _CHANGE_OLD="$WORK/old"
  mkdir -p "$WORK/scratch/saved"; '
code cli/libexec/registry/registry-change.sh "$undo"'_registry_update_undo() { return 1; }; trap "_registry_update_end \"$WORK/scratch\"" EXIT; exit 3'
assert_equals 3 "$RC" "the status of what failed"
assert_contains "the old ones are in $WORK/scratch/saved" "$OUT" "says where they are"
assert_dir_exists "$WORK/scratch/saved" "and leaves them there"
code cli/libexec/registry/registry-change.sh "$undo"'_registry_update_undo() { :; }; trap "_registry_update_end \"$WORK/scratch\"" EXIT; exit 0'
assert_equals 1 "$RC" "an end in the middle is a failure"
assert_contains "v1.0.0 is back as it was" "$OUT" "that was undone"
assert_file_not_exists "$WORK/scratch" "and leaves nothing"

print_summary

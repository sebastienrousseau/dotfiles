#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034
# The provisioning run_* templates install exact versions from
# .chezmoidata.toml: go install at @vX.Y.Z, cargo install --locked
# --version, TPM at a pinned and verified commit, AI CLIs at their [ai_tools]
# versions. Each template is rendered with chezmoi and run against stubs
# (go, cargo, rustup, git, mise) that record what they were asked to do.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/ai_pins.sh"
CODEX_PIN="$(ai_tool_pin codex)"
source "$SCRIPT_DIR/../../framework/module_fixture.sh"

PROV="$REPO_ROOT/install/provision"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi is needed to render the templates"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d -t provision-pins.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
STUBS="$WORK/stubs"
CALLS="$WORK/calls.log"
mkdir -p "$STUBS" "$WORK/cz" "$WORK/home"
dot_fixture_basebin "$WORK/base"
ln -s "$(command -v xargs)" "$WORK/base/xargs"
: >"$WORK/cz/chezmoi.toml"

# stub <name> [body]: records "<name> <args>" in $CALLS, then runs <body>.
stub() {
  printf '#!/bin/sh\necho "%s $*" >>"%s"\n%s\n' "$1" "$CALLS" "${2:-exit 0}" >"$STUBS/$1"
  chmod +x "$STUBS/$1"
}

# render <template> <out>: chezmoi execute-template with the repo's data and
# the stubs on PATH (templates gate on lookPath).
render() {
  env -i HOME="$WORK/cz" PATH="$STUBS:$PATH" chezmoi --config "$WORK/cz/chezmoi.toml" \
    --source "$REPO_ROOT/defaults" --persistent-state "$WORK/cz/state" \
    execute-template <"$1" >"$2"
}

# run_rendered <script>: prints the exit status; output in $WORK/out.txt.
run_rendered() {
  local rc=0
  : >"$CALLS"
  env -i HOME="$WORK/home" PATH="$STUBS:$WORK/base" DOTFILES_SOURCE_DIR="$REPO_ROOT" FAKE_HEAD="${FAKE_HEAD:-}" \
    bash "$1" >"$WORK/out.txt" 2>&1 </dev/null || rc=$?
  printf '%s' "$rc"
}

# ── go tools ────────────────────────────────────────────────────────────────
# Compiled from source, so only with features.go_dev_tools, or on a host that
# already has them.
stub go
test_start "go_tools_are_opt_in"
render "$PROV/run_onchange_27-go-tools.sh.tmpl" "$WORK/go.sh"
rc="$(run_rendered "$WORK/go.sh")"
assert_equals "0|0" "$rc|$(grep -c '^go install ' "$CALLS")" "a fresh host compiles none"
assert_contains "features.go_dev_tools = true" "$(cat "$WORK/out.txt")" "and says how to have them"
mkdir -p "$WORK/cz/go/bin" && touch "$WORK/cz/go/bin/gopls"
render "$PROV/run_onchange_27-go-tools.sh.tmpl" "$WORK/go.sh"
run_rendered "$WORK/go.sh" >/dev/null
assert_equals "8" "$(grep -c '^go install ' "$CALLS")" "a host that has gopls keeps them up to date"
rm "$WORK/cz/go/bin/gopls"
printf '[data.features]\ngo_dev_tools = true\n' >"$WORK/cz/chezmoi.toml"
render "$PROV/run_onchange_27-go-tools.sh.tmpl" "$WORK/go.sh"
: >"$WORK/cz/chezmoi.toml"
rc="$(run_rendered "$WORK/go.sh")"

test_start "go_tools_install_exact_versions"
assert_equals "0|8|0" \
  "$rc|$(grep -c '^go install ' "$CALLS")|$(grep '^go install ' "$CALLS" | grep -cvE '@v[0-9]+\.[0-9]+\.[0-9]+$')" \
  "eight go tools, each at an exact @vX.Y.Z"

# mise's conf.d pins golangci-lint v2; the copy built here was v1, took 44 s
# and shadowed it wherever ~/go/bin came first.
test_start "go_tools_leave_golangci_lint_to_mise"
assert_equals "0" "$(grep -c 'golangci-lint' "$CALLS")" "no second golangci-lint is compiled"

# A few at a time, but a tool that fails is still named.
stub go 'case "$*" in *gopls*) echo "gopls: no such module" >&2; exit 1 ;; esac'
rc="$(run_rendered "$WORK/go.sh")"
test_start "a_failed_go_tool_is_named_and_the_rest_install"
assert_equals "0|8" "$rc|$(grep -c '^go install ' "$CALLS")" "every tool is tried"
assert_contains "Failed to install gopls" "$(cat "$WORK/out.txt")" "the failed one is named"
assert_contains "no such module" "$(cat "$WORK/out.txt")" "with go's own error"
stub go
rc="$(run_rendered "$WORK/go.sh")"

test_start "go_tools_use_the_data_versions"
assert_contains "go install golang.org/x/tools/gopls@v0.23.0" "$(cat "$CALLS")" "gopls comes from [go_tools]"

# ~/.golangci.yml links to the shipped config, and golangci-lint 2 refuses to
# run on a version 1 file: in every repository without a config of its own.
test_start "golangci_config_is_in_the_installed_version_s_format"
majors="$(python3 - "$REPO_ROOT/defaults/dot_config" <<'PY'
import pathlib, re, sys, tomllib
root = pathlib.Path(sys.argv[1])
tools = tomllib.loads((root / "mise/conf.d/00-dotfiles.toml").read_text())["tools"]
found = re.search(r'^version: "(\d+)"$', (root / "go/golangci.yml").read_text(), re.M)
print(tools["aqua:golangci/golangci-lint"].split(".")[0], found.group(1) if found else 1)
PY
)"
assert_equals "2 2" "$majors" "golangci-lint's major version, then the config's"

# ── rust tools ──────────────────────────────────────────────────────────────
stub rustup 'case "$1 $2" in "component list") echo "clippy rustfmt rust-src rust-analyzer" | tr " " "\n" ;; esac'
stub cargo
# rust_dev_tools on: every [rust_tools] pin is installed, so every one is checked.
printf '[data.features]\nrust_dev_tools = true\n' >"$WORK/cz/chezmoi.toml"
render "$PROV/run_onchange_26-rust-tools.sh.tmpl" "$WORK/rust.sh"
: >"$WORK/cz/chezmoi.toml"
rc="$(run_rendered "$WORK/rust.sh")"

test_start "rust_tools_locked_exact_versions"
assert_equals "0|7|0" \
  "$rc|$(grep -c '^cargo install ' "$CALLS")|$(grep '^cargo install ' "$CALLS" | grep -cvE '^cargo install --locked --version [0-9]+\.[0-9]+\.[0-9]+ [a-z-]+$')" \
  "seven crates, each --locked at an exact --version"

test_start "rust_tools_use_the_data_versions"
assert_contains "cargo install --locked --version 0.13.13 cargo-edit" "$(cat "$CALLS")" "cargo-edit comes from [rust_tools]"

# ── tmux plugin manager ─────────────────────────────────────────────────────
PIN="7bdb7ca33c9cc6440a600202b50142f401b6fe21" # pragma: allowlist secret
stub git 'case "$1" in
  clone) mkdir -p "$(eval echo "\${$#}")" ;;
  -C) if [ "$3" = rev-parse ]; then echo "$FAKE_HEAD"; fi ;;
esac'
render "$PROV/run_onchange_12-tmux-plugins.sh.tmpl" "$WORK/tpm.sh"

rc="$(FAKE_HEAD="$PIN" run_rendered "$WORK/tpm.sh")"
test_start "tpm_checked_out_at_pinned_commit"
assert_equals "0|yes|yes" \
  "$rc|$(grep -q -- "clone --quiet --no-checkout https://github.com/tmux-plugins/tpm" "$CALLS" && echo yes || echo no)|$([[ -d "$WORK/home/.tmux/plugins/tpm" ]] && echo yes || echo no)" \
  "TPM is cloned without a checkout, then kept at the pinned commit"

test_start "tpm_checkout_names_the_pin"
assert_contains "checkout --quiet --detach $PIN" "$(cat "$CALLS")" "the pinned commit is what is checked out"

rm -rf "$WORK/home/.tmux"
rc="$(FAKE_HEAD="0000000000000000000000000000000000000000" run_rendered "$WORK/tpm.sh")"
test_start "tpm_wrong_head_removed"
assert_equals "1|no" "$rc|$([[ -d "$WORK/home/.tmux/plugins/tpm" ]] && echo yes || echo no)" \
  "a checkout that is not the pinned commit is removed and the run fails"

# ── AI CLIs ─────────────────────────────────────────────────────────────────
# The script hands the AI tools to `dot ai install`, which installs every
# roster agent with a mise package through mise at its [ai_tools] pin. Native
# installers are skipped (their tools are "present", or there is no curl);
# mise and npm record what they are asked for.
for t in claude kimi goose agy node npm corepack; do stub "$t"; done
stub mise
render "$PROV/run_onchange_15-ai-cli-tools.sh.tmpl" "$WORK/ai.sh"
rc="$(run_rendered "$WORK/ai.sh")"

roster_mise="$(bash -c 'source "$1/lib/dot/ai-roster.sh"; n=0
  for b in "${AI_ROSTER_BINS[@]}"; do ai_roster_package "$b" >/dev/null && n=$((n + 1)); done
  echo "$n"' _ "$REPO_ROOT")"

test_start "ai_clis_installed_at_pinned_versions"
assert_equals "0|$roster_mise|0" \
  "$rc|$(grep -c '^mise use -g ' "$CALLS")|$(grep '^mise use -g ' "$CALLS" | grep -cvE '@[0-9]+\.[0-9]+\.[0-9]+$')" \
  "every roster agent with a mise package, each at an exact version"
assert_contains "mise use -g aqua:charmbracelet/crush@" "$(cat "$CALLS")" "crush, which the old hand-kept list missed, is one"

test_start "ai_clis_use_the_data_versions"
assert_contains "mise use -g codex@$CODEX_PIN" "$(cat "$CALLS")" "codex comes from [ai_tools]"

# Editor tooling is an `npm:` pin in mise's conf.d now: a global npm
# package lived inside one Node version's directory and vanished on a switch.
test_start "dev_tools_come_from_mise_conf_d_not_npm"
assert_equals "0|1" "$(grep -c '^npm install' "$CALLS")|$(grep -cx 'mise install' "$CALLS")" \
  "no npm install -g; one plain mise install of the conf.d pins"

test_start "ai_clis_skip_quarantined_vibe"
assert_equals "0" "$(grep -c 'mistral-vibe' "$CALLS")" "mistral-vibe is not installed"

print_summary

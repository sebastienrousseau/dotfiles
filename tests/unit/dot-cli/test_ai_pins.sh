#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034
# AI CLIs install at the versions pinned in [ai_tools] in .chezmoidata.toml,
# never @latest: `dot ai install` (ai_install_tool) reads the pin at run
# time, a package with no pin is refused, and `dot system update` lists newer
# releases as bumps to review instead of moving the pins itself.
#
# mise is a stub that records its calls and answers `mise latest`.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(mktemp -d -t ai-pins.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin"
CALLS="$WORK/calls.log"
cat >"$WORK/bin/mise" <<EOF
#!/bin/sh
echo "mise \$*" >>"$CALLS"
if [ "\$1" = tool ] && [ "\$2" = --backend ]; then
  case "\$3" in
    opencode) echo aqua:anomalyco/opencode ;;
    plugin-cli) echo asdf:plugin-cli ;;
  esac
fi
if [ "\$1" = latest ]; then
  case "\$2" in
    codex@0) echo 9.9.9 ;;
    # The registry's first backend for "opencode" is npm:@opencode/cli, a
    # separate 2.x line; the pin is for the aqua build that is installed.
    opencode | opencode@*) echo 99.0.0 ;;
    # The aqua build's repository also tags opencode v2, a separate product
    # GitHub never marks latest; the 1.x line is the one pinned.
    aqua:anomalyco/opencode) echo 2.1.4 ;;
    aqua:anomalyco/opencode@1) echo 1.99.0 ;;
    # A gated latest older than the pin (pin set inside the age gate).
    github:sebastienrousseau/passmcp@0) echo 0.0.0 ;;
    # mise cannot look up an asdf plugin by its backend name.
    asdf:plugin-cli*) exit 1 ;;
    plugin-cli@2) echo 2.99.0 ;;
    *) echo "\${MISE_SAME:-}" ;;
  esac
fi
exit 0
EOF
chmod +x "$WORK/bin/mise"

# lib <snippet>: run <snippet> with the AI libraries loaded; prints output
# and then rc=<status>.
lib() {
  local rc=0 out
  : >"$CALLS"
  out="$(env -i "${TRACE_ENV[@]}" HOME="$WORK" PATH="$WORK/bin:/usr/bin:/bin" NO_COLOR=1 MISE_SAME="${MISE_SAME:-}" \
    bash -c 'source "$1/lib/dot/ui.sh"; source "$1/lib/dot/utils.sh"
      source "$1/plugins/ai/libexec/ai/ai-install.sh"; source "$1/plugins/ai/libexec/ai/ai-provision.sh"
      '"$1" _ "$REPO_ROOT" 2>&1)" || rc=$?
  printf '%s\nrc=%s\n' "$out" "$rc"
}
rc_of() { sed -n 's/^rc=//p' <<<"$1" | tail -n 1; }
# data_pin <package>: the [ai_tools] pin, read with a TOML parser so the
# expectations follow the data instead of repeating its versions.
data_pin() {
  python3 -c 'import sys, tomllib; print(tomllib.load(open(sys.argv[1], "rb"))["ai_tools"][sys.argv[2]])' \
    "$REPO_ROOT/defaults/.chezmoidata.toml" "$1"
}
CODEX_PIN="$(data_pin codex)"
AIDER_PIN="$(data_pin pipx:aider-chat)"

test_start "pinned_version_read_from_data"
assert_equals "$CODEX_PIN" "$(lib '_ai_pinned_version codex' | head -n 1)" \
  "the [ai_tools] pin for codex is read at run time"

test_start "pinned_version_ignores_package_options"
assert_equals "$AIDER_PIN" "$(lib '_ai_pinned_version "pipx:aider-chat[uvx_args=--python 3.12]"' | head -n 1)" \
  "mise package options are not part of the pin key"

test_start "pinned_version_only_from_ai_tools_table"
assert_equals "" "$(lib '_ai_pinned_version gopls' | head -n 1)" \
  "keys of other tables are not AI pins"

test_start "every_mapped_provider_is_pinned"
r="$(lib 'for b in codex copilot crush aider opencode ollama autohand qwen corralctl passmcp passmcp-graph passmcp-lsp passmcp-server draft; do
  p="$(_ai_mise_pkg "$b")"; [[ -n "$(_ai_pinned_version "$p")" ]] || printf "%s " "$b"; done')"
assert_equals "" "$(head -n 1 <<<"$r")" "every provider dot ai can install has a pin"

test_start "vibe_is_not_installable"
assert_equals "" "$(lib '_ai_mise_pkg vibe' | head -n 1)" "mistral-vibe is no longer offered (quarantined dependency)"

test_start "sgpt_is_not_installable"
assert_equals "" "$(lib '_ai_mise_pkg sgpt' | head -n 1)" "shell-gpt is no longer installed by the dotfiles"

test_start "install_uses_the_pin"
r="$(lib 'ai_install_tool codex Codex')"
assert_equals "0|mise use -g codex@$CODEX_PIN" "$(rc_of "$r")|$(cat "$CALLS")" \
  "a tool conf.d does not declare is activated with mise use, at the pin"

# A tool the deployed conf.d declares at its pin installs with `mise
# install`: `mise use -g` wrote ~/.config/mise/config.toml, which outranks
# conf.d and froze the tool on that version for good.
test_start "install_of_a_conf_d_tool_leaves_the_global_config_alone"
mkdir -p "$WORK/.config/mise/conf.d"
printf '[tools]\n"pipx:aider-chat" = { version = "%s", uvx_args = "--python 3.12" }\n"codex" = "0.0.1"\n' \
  "$AIDER_PIN" >"$WORK/.config/mise/conf.d/00-dotfiles.toml"
r="$(lib 'ai_install_tool aider Aider')"
assert_equals "0|mise install pipx:aider-chat[uvx_args=--python 3.12]@$AIDER_PIN" "$(rc_of "$r")|$(cat "$CALLS")" \
  "declared at the pin: mise install, nothing written to config.toml"
r="$(lib 'ai_install_tool codex Codex')"
assert_equals "0|mise use -g codex@$CODEX_PIN" "$(rc_of "$r")|$(cat "$CALLS")" \
  "declared at another version (a per-host pin): mise use -g still activates the pin"
rm -rf "$WORK/.config"

# A per-host [data.ai_tools] override in chezmoi.toml is what the templates
# install; the run-time helpers read the same chezmoi data.
test_start "pins_follow_chezmoi_data_overrides"
cat >"$WORK/bin/chezmoi" <<'EOF'
#!/bin/sh
[ "$1" = execute-template ] || exit 1
printf 'codex\t7.7.7\npipx:aider-chat\t0.86.2\n'
EOF
chmod +x "$WORK/bin/chezmoi"
assert_equals "7.7.7" "$(lib '_ai_pinned_version codex' | head -n 1)" \
  "chezmoi's merged data wins over the repo's .chezmoidata.toml"
r="$(lib 'ai_install_tool codex Codex')"
assert_equals "0|mise use -g codex@7.7.7" "$(rc_of "$r")|$(cat "$CALLS")" \
  "dot ai install installs the per-host pin"
printf '#!/bin/sh\nexit 1\n' >"$WORK/bin/chezmoi"
assert_equals "$CODEX_PIN" "$(lib '_ai_pinned_version codex' | head -n 1)" \
  "a chezmoi that cannot render falls back to .chezmoidata.toml"
rm -f "$WORK/bin/chezmoi"

test_start "unpinned_package_refused"
r="$(lib 'ai_pinned_spec npm:not-pinned')"
assert_equals "1|" "$(rc_of "$r")|$(head -n 1 <<<"$r" | grep -o '@.*' || true)" \
  "a package without a pin yields no install spec"

test_start "install_of_unpinned_package_refused"
r="$(lib '_ai_mise_pkg() { echo npm:not-pinned; }; ai_install_tool something Something')"
assert_equals "1|" "$(rc_of "$r")|$(cat "$CALLS")" \
  "dot ai install fails for a package with no pin and never runs mise"
assert_contains "no pinned version in [ai_tools]" "$r" "and says why"

test_start "upgrade_proposes_bumps"
r="$(lib 'ai_pin_bumps')"
assert_contains "codex $CODEX_PIN -> 9.9.9" "$r" "a newer release is listed as a bump"

test_start "upgrade_bumps_leave_pins_alone"
assert_equals "0" "$(grep -c '^mise use' "$CALLS")" "listing bumps installs nothing"

test_start "upgrade_resolves_latest_through_the_backend_in_use"
r="$(lib 'ai_pin_bumps')"
assert_equals "0|1" "$(grep -c ' -> 99.0.0' <<<"$r")|$(grep -cx 'mise latest aqua:anomalyco/opencode@1' "$CALLS")" \
  "a short name is looked up through its installed backend, not the registry default"

# A new major is a migration to choose, not a pin bump: opencode's repo tags
# a separate v2 product above the pinned 1.x line.
test_start "upgrade_stays_on_the_pinned_major"
r="$(lib 'ai_pin_bumps')"
assert_contains "opencode $(lib '_ai_pinned_version opencode' | head -n 1) -> 1.99.0" "$r" \
  "the newest release on the pinned major is the bump"
assert_equals "0" "$(grep -c -- '-> 2\.1\.4' <<<"$r")" "a newer major is not proposed"

test_start "upgrade_falls_back_to_the_short_name"
# No pinned tool uses a plugin backend today, so a fixture pin stands in.
printf '[ai_tools]\n"plugin-cli" = "2.0.0"\n' >"$WORK/plugin-pins.toml"
r="$(lib '_AI_PINS_FILE="$HOME/plugin-pins.toml"; ai_pin_bumps')"
assert_contains "plugin-cli 2.0.0 -> 2.99.0" "$r" \
  "a backend mise cannot look up falls back to the short name"

test_start "upgrade_never_proposes_an_older_release"
r="$(lib 'ai_pin_bumps')"
assert_equals "0" "$(grep -c 'github:sebastienrousseau/passmcp ' <<<"$r")" \
  "a latest older than the pin is not a bump"

test_start "version_newer_compares_numerically"
r="$(lib 'for p in 1.10.0:1.9.9 2.29.1:2.29.0 v1.0.1:1.0 0.0.6:0.0.7 1.0.0:1.0.0 1.0:1.0.0 0.9.10:0.10.0; do
  _ai_version_newer "${p%%:*}" "${p#*:}" && printf "%s " "$p"; done')"
assert_equals "1.10.0:1.9.9 2.29.1:2.29.0 v1.0.1:1.0 " "$(head -n 1 <<<"$r")" \
  "only strictly newer versions count, field by field as numbers"

test_start "upgrade_no_bump_when_current"
r="$(MISE_SAME="$AIDER_PIN" lib 'ai_pin_bumps')"
assert_equals "0" "$(grep -c 'pipx:aider-chat' <<<"$r")" "a tool already at its newest release is not listed"

print_summary

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034
#
# The AI roster (plugins/ai/roster.toml) is the only list of AI tools; every
# other list is generated from it by tools/docs/gen_roster.py. This checks
# that the generated files are current, that the generator refuses a bad
# roster, that the lookups resolve names and aliases, and that every agent
# the roster names can actually be run once and has a way to be installed.
#
# AUTO-GENERATED: false (hand-written)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

GEN="$REPO_ROOT/tools/docs/gen_roster.py"
_rt_tmp="$(mktemp -d -t dotfiles-roster.XXXXXX)"
trap 'rm -rf "$_rt_tmp"' EXIT

# fixture_root: a copy of every file the generator reads or writes.
fixture_root() {
  local root path
  root="$(mktemp -d "$_rt_tmp/root.XXXXXX")"
  for path in plugins/ai/roster.toml plugins/ai/roster.json plugins/ai/dot-plugin.toml \
    plugins/agent/dot-plugin.toml defaults/.chezmoidata.toml lib/dot/data/ai-roster.sh defaults/dot_local/bin/executable_tmux-ai \
    defaults/dot_local/bin/executable_dot-agent-session \
    defaults/dot_config/zsh/rc.d/46-agent-session.zsh defaults/dot_config/fish/conf.d/46-agent-session.fish \
    defaults/dot_config/bash/46-agent-session.bash defaults/dot_config/nushell/functions.nu.tmpl \
    defaults/dot_config/powershell/Microsoft.PowerShell_profile.ps1.tmpl \
    defaults/dot_local/share/dot-ai-tui/src/roster.rs; do
    mkdir -p "$root/$(dirname "$path")"
    cp "$REPO_ROOT/$path" "$root/$path"
  done
  printf '%s\n' "$root"
}

test_start "roster_generated_files_are_current"
assert_equals "0" "$(python3 "$GEN" --check >/dev/null 2>&1 && echo 0 || echo $?)" "gen_roster.py --check passes on the tree"

test_start "roster_check_fails_when_a_tool_is_added"
root="$(fixture_root)"
printf '\n[[tool]]\nname = "newbot"\nbin = "newbot"\ntitle = "New Bot"\nsummary = "A new agent"\ngroup = "agents"\nrole = "agent"\ncode = "NEW"\n' \
  >>"$root/plugins/ai/roster.toml"
rc=0
err="$(python3 "$GEN" --check --root "$root" 2>&1)" || rc=$?
assert_equals "1" "$rc" "--check exits 1 when a generated file is stale"
assert_contains "stale: plugins/ai/dot-plugin.toml" "$err" "the manifest values are named as stale"
python3 "$GEN" --root "$root" >/dev/null
assert_file_contains "$root/defaults/dot_local/bin/executable_tmux-ai" "| qwen | newbot)" "tmux-ai launches the new agent"
assert_file_contains "$root/lib/dot/data/ai-roster.sh" "newbot=newbot" "the shell lookups know it"
assert_file_contains "$root/defaults/dot_local/share/dot-ai-tui/src/roster.rs" 'name: "newbot",' "and so does the screen of dot ai"
assert_equals "0" "$(python3 "$GEN" --check --root "$root" >/dev/null 2>&1 && echo 0 || echo $?)" "regenerating clears the drift"

test_start "roster_rejects_an_unpinned_package"
root="$(fixture_root)"
printf '\n[[tool]]\nname = "loose"\nbin = "loose"\ntitle = "Loose"\nsummary = "x"\ngroup = "coding"\nrole = "coding"\npackage = "npm:loose"\n' \
  >>"$root/plugins/ai/roster.toml"
rc=0
err="$(python3 "$GEN" --check --root "$root" 2>&1)" || rc=$?
assert_equals "2" "$rc" "a package with no [ai_tools] pin is refused"
assert_contains "has no pin" "$err" "the error names the missing pin"

test_start "roster_wants_a_code_of_its_own_for_every_agent"
for code in '' 'code = "New"\n' 'code = "CLA"\n' 'code = "GEM"\n'; do
  root="$(fixture_root)"
  # shellcheck disable=SC2059 # the code's line holds its own newline
  printf '\n[[tool]]\nname = "newbot"\nbin = "newbot"\ntitle = "New Bot"\nsummary = "x"\ngroup = "agents"\nrole = "agent"\n'"$code" \
    >>"$root/plugins/ai/roster.toml"
  rc=0
  err="$(python3 "$GEN" --check --root "$root" 2>&1)" || rc=$?
  assert_equals "2" "$rc" "refused with '$code'"
  assert_contains "code" "$err" "and why"
done

test_start "roster_rejects_a_name_used_twice"
root="$(fixture_root)"
printf '\n[[tool]]\nname = "cl"\nbin = "cl"\ntitle = "Clash"\nsummary = "x"\ngroup = "coding"\nrole = "coding"\n' \
  >>"$root/plugins/ai/roster.toml"
rc=0
err="$(python3 "$GEN" --check --root "$root" 2>&1)" || rc=$?
assert_equals "2" "$rc" "a name that is already an alias is refused"
assert_contains "cl names two tools" "$err" "the error names the clash"

test_start "roster_lookups_resolve_names_and_aliases"
source "$REPO_ROOT/lib/dot/ai-roster.sh"
assert_equals "claude" "$(ai_roster_bin cl)" "cl is claude"
assert_equals "1" "$(ai_roster_bin nosuchtool >/dev/null && echo 0 || echo 1)" "an unknown name is not in the roster"
assert_equals "pipx:aider-chat[uvx_args=--python 3.12]" "$(ai_roster_package aider)" "a package with = in it survives the lookup"
assert_equals "install_kimi_native" "$(ai_roster_native kimi)" "native installers are looked up by binary"
# Continue installs from an npm package with provenance, through mise.
assert_equals "cn" "$(ai_roster_bin continue)" "continue runs cn"
assert_equals "cn" "$(ai_roster_bin cn)" "cn is continue's alias"
assert_equals "npm:@continuedev/cli" "$(ai_roster_package cn)" "continue installs @continuedev/cli"
# cursor-agent and grok are not offered: their installers run an unverified
# binary (docs/AI.md). Neither name, nor cursor's alias, is in the roster.
# cline left it in v0.2.571: its npm tree pulls @vercel/oidc releases with no
# provenance, which mise's trust policy refuses (docs/AI.md).
for name in cursor-agent cursor grok cline; do
  assert_equals "1" "$(ai_roster_bin "$name" >/dev/null && echo 0 || echo 1)" "$name is not in the roster"
done
assert_equals "perplexity login" "$(ai_roster_login perplexity)" "perplexity signs in with its own command"
assert_equals "kimi login" "$(ai_roster_login kimi)" "dot ai tells people to sign in with it"
assert_equals "example-cli login" "$(AI_ROSTER_LOGIN_OF=$'example-cli=example-cli login\n' ai_roster_login example-cli)" \
  "a tool's login command comes from the roster"
assert_equals "1" "$(ai_roster_login aider >/dev/null && echo 0 || echo 1)" "a tool that signs in on first use has none"

test_start "roster_rejects_a_login_that_is_not_a_string"
root="$(fixture_root)"
printf '\n[[tool]]\nname = "listy"\nbin = "listy"\ntitle = "Listy"\nsummary = "x"\ngroup = "coding"\nrole = "coding"\nlogin = ["listy", "login"]\n' \
  >>"$root/plugins/ai/roster.toml"
rc=0
err="$(python3 "$GEN" --check --root "$root" 2>&1)" || rc=$?
assert_equals "2" "$rc" "a login given as a list is refused"
assert_contains "listy login must be a string" "$err" "the error names the tool"

test_start "roster_paths_for_the_sandbox_start_at_the_home_directory"
for bad in /etc ../x a:b '~'/x; do
  root="$(fixture_root)"
  printf '\n[[tool]]\nname = "roamer"\nbin = "roamer"\ntitle = "R"\nsummary = "x"\ngroup = "coding"\nrole = "coding"\nstate = ["%s"]\n' "$bad" \
    >>"$root/plugins/ai/roster.toml"
  rc=0
  err="$(python3 "$GEN" --check --root "$root" 2>&1)" || rc=$?
  assert_equals "2" "$rc" "$bad is refused"
  assert_contains "roamer needs paths from the home directory: $bad" "$err" "and named"
done
assert_equals $'.claude/\n.claude.json' "$(ai_roster_list STATE claude)" "what an agent writes, one path per line"
assert_equals ".codex/auth.json" "$(ai_roster_list SIGN_IN codex)" "its sign-in file"
assert_equals ".qwen/" "$(ai_roster_list SIGN_IN qwen)" "or, not told, all its state"
assert_equals "" "$(ai_roster_list STATE nosuchtool)" "nothing for a name not in the roster"

test_start "roster_rejects_the_old_fleet_key"
root="$(fixture_root)"
printf '\n[[tool]]\nname = "hidden"\nbin = "hidden"\ntitle = "Hidden"\nsummary = "x"\ngroup = "coding"\nrole = "coding"\nfleet = false\n' \
  >>"$root/plugins/ai/roster.toml"
rc=0
err="$(python3 "$GEN" --check --root "$root" 2>&1)" || rc=$?
assert_equals "2" "$rc" "fleet is refused, not ignored: the tool would join the cockpit"
assert_contains "hidden uses fleet, renamed cockpit" "$err" "the error names the new key"

# Every agent runs once through its own one-shot form: a stub on PATH for
# each binary records that it was called, and an arm missing from
# _ai_invoke_provider fails as "Unsupported tool".
test_start "every_roster_agent_has_a_one_shot_form"
stubs="$_rt_tmp/bin"
mkdir -p "$stubs"
for bin in "${AI_ROSTER_BINS[@]}"; do
  printf '#!/usr/bin/env bash\ncat >/dev/null 2>&1 || true\ntouch "%s/%s.ran"\n' "$_rt_tmp" "$bin" >"$stubs/$bin"
  chmod +x "$stubs/$bin"
done
for i in "${!AI_ROSTER_NAMES[@]}"; do
  name="${AI_ROSTER_NAMES[i]}" bin="${AI_ROSTER_BINS[i]}"
  rc=0
  PATH="$stubs:$PATH" bash -c '
    ui_err() { printf "%s: %s\n" "$1" "$2" >&2; }
    source "$1/plugins/ai/libexec/ai/ai-commands.sh"
    _ai_invoke_provider "$2" "hello" </dev/null' _ "$REPO_ROOT" "$name" >/dev/null 2>&1 || rc=$?
  assert_equals "0" "$rc" "$name runs once"
  assert_file_exists "$_rt_tmp/$bin.ran" "$name calls $bin"
done

# Every roster tool has an install method, except those its users install
# themselves (no package and no native installer in the roster).
test_start "roster_tools_resolve_an_install_method"
methods="$(bash -c '
  source "$1/plugins/ai/libexec/ai/ai-install.sh"
  source "$1/plugins/ai/libexec/ai/ai-provision.sh"
  for b in claude codex opencode kimi perplexity passmcp-graph vibe; do
    printf "%s=%s\n" "$b" "$(ai_install_method "$b" || echo none)"
  done' _ "$REPO_ROOT")"
assert_contains "claude=native:install_claude_native" "$methods" "claude uses its native installer"
assert_contains "codex=mise:codex" "$methods" "codex installs through mise"
assert_contains "opencode=mise:opencode" "$methods" "opencode installs through mise's own registry"
assert_contains "kimi=native:install_kimi_native" "$methods" "kimi uses its native installer"
assert_contains "perplexity=native:install_perplexity_native" "$methods" "perplexity uses its native installer"
assert_contains "passmcp-graph=mise:github:sebastienrousseau/passmcp-graph" "$methods" "passmcp companions install through mise"
assert_contains "vibe=none" "$methods" "vibe has no installer in the roster"

test_summary

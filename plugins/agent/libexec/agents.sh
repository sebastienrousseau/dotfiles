#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
#
# plugins/agent/libexec/agents.sh
#
# `dot agent context` — multi-harness AI agent configuration manager.
#
# Closes the #1 competitive gap identified in HARD_AUDIT_2026:
# every other dotfiles framework either targets one AI tool or
# requires hand-maintenance of N parallel config files. This command
# keeps CLAUDE.md (canonical) and AGENTS.md (cross-harness standard)
# in sync, plus stubs the Cursor/Codex tool-specific formats.
#
# Subcommands:
#   apply    Regenerate AGENTS.md and tool-specific stubs from CLAUDE.md.
#   check    Verify AGENTS.md tracks CLAUDE.md (exit 0 in sync, 1 drifted).
#   show     Show which harnesses are recognised + their target paths.
#
# Reads:  CLAUDE.md (repo root) — the canonical agent context.
# Writes: AGENTS.md, .cursor/rules/dotfiles.mdc, .codex/config.toml
#         (only when invoked with `render`).

set -euo pipefail

# shellcheck disable=SC1091
SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"

_agents_chezmoi_root() {
  command -v chezmoi >/dev/null 2>&1 || return 0
  local candidate
  candidate="$(chezmoi source-path 2>/dev/null || true)"
  if [[ -n "$candidate" && -f "$candidate/.chezmoidata.toml" && "$(basename "$candidate")" == "defaults" ]]; then
    candidate="$(dirname "$candidate")"
  fi
  if [[ -n "$candidate" ]] && _has_chezmoidata "$candidate"; then
    printf '%s\n' "$candidate"
  fi
}

_agents_repo_root() {
  # Resolve the chezmoi source dir (where CLAUDE.md/AGENTS.md live).
  # We REQUIRE the resolved dir to contain `.chezmoidata.toml` so a
  # user running `dot agent context apply` from inside some other git
  # checkout doesn't accidentally write CLAUDE.md/AGENTS.md/.cursor/
  # /.codex/ into that repo. Round-2 audit C-finding.
  local candidate=""
  # Sanity probe: post-Phase-4b the data file lives at
  # defaults/.chezmoidata.toml; older deployments kept it at the root.
  _has_chezmoidata() {
    [[ -f "$1/.chezmoidata.toml" || -f "$1/defaults/.chezmoidata.toml" ]]
  }
  candidate="$(_agents_chezmoi_root)"
  if [[ -z "$candidate" ]]; then
    candidate="$(git -C "$PWD" rev-parse --show-toplevel 2>/dev/null || true)"
  fi
  if [[ -z "$candidate" ]] || ! _has_chezmoidata "$candidate"; then
    return 1
  fi
  printf '%s\n' "$candidate"
}

# _agents_need_root: the source is there, or say so and what to do; 2.
_agents_need_root() {
  _agents_repo_root >/dev/null && return 0
  ui_err "Dotfiles source" "not found: 'dot config init <github-user>' sets it up, or run this in your checkout" >&2
  return 2
}

_agents_canonical() {
  printf "%s/CLAUDE.md" "$(_agents_repo_root)"
}

_agents_targets() {
  # printed one-per-line: <harness>\t<path-relative-to-repo-root>
  # Closes the round-2 audit gap #3 — harness parity with
  # TonyCasey/ai-dotfiles-manager (who covers 9 surfaces; we now
  # cover 12 to maintain a margin).
  local root
  root="$(_agents_repo_root)"
  cat <<EOF
agents-md	$root/AGENTS.md
cursor	$root/.cursor/rules/dotfiles.mdc
codex	$root/.codex/config.toml
windsurf	$root/.windsurf/rules.md
zed	$root/.zed/agent-config.toml
roo	$root/.roo/rules.md
cline	$root/.clinerules
aider	$root/.aider.conf.yml
continue	$root/.continuerc.json
jules	$root/.jules/system.md
agy	$root/.agy/AGY.md
EOF
}

# Strip the leading HTML comment header (of one line or more, with the blank
# line below it), the H1 title line (which differs by design
# between CLAUDE.md / AGENTS.md), and the trailing cross-reference
# block. Leaves the comparable content body.
_agents_body() {
  local file="$1"
  awk '
    BEGIN { in_header = 0; saw_close = 0; emit = 0 }
    /^<!--/ && NR <= 5 { in_header = ($0 !~ /-->/); if (!in_header) saw_close = 1; next }
    in_header && /-->/ { in_header = 0; saw_close = 1; next }
    in_header { next }
    saw_close && /^$/ && !emit { emit = 1; next }
    { emit = 1; print }
  ' "$file" |
    # Drop the H1 (`# CLAUDE.md ...` or `# AGENTS.md ...`) and the
    # trailing "Need richer context?" footer if present.
    awk '
      /^# (CLAUDE|AGENTS)\.md/ { next }
      /^---$/ { trailer = 1; next }
      trailer && /^\*\*Need richer context\?\*\*/ { next }
      trailer && NF == 0 { next }
      { trailer = 0; print }
    '
}

_agents_list() {
  local harness path tilde='~'
  ui_header "Agent harness targets"
  echo ""
  ui_table_begin "Harness" "Target Path" "Status"
  while IFS=$'\t' read -r harness path; do
    if [[ -f "$path" ]]; then
      ui_table_add "$harness" "${path/#$HOME/$tilde}" "rendered"
    else
      ui_table_add "$harness" "${path/#$HOME/$tilde}" "not yet rendered"
    fi
  done < <(_agents_targets)
  ui_table_end
}

# _agents_check: 0 when AGENTS.md tracks CLAUDE.md, 1 when it is missing or
# drifted, 2 without a CLAUDE.md.
_agents_check() {
  local claude_md agents_md claude_body agents_body
  claude_md="$(_agents_canonical)"
  agents_md="$(_agents_repo_root)/AGENTS.md"
  if [[ ! -f "$claude_md" ]]; then
    ui_err "CLAUDE.md" "not found at $claude_md"
    return 2
  fi
  if [[ ! -f "$agents_md" ]]; then
    ui_warn "AGENTS.md" "missing — run 'dot agent context apply'"
    return 1
  fi
  # Compare the bodies (header comments differ by design), ignoring
  # blank lines: the rendered file carries an extra one after its
  # header block. This deliberately does NOT lean on
  # `diff -q --ignore-blank-lines` — some BSD diff builds (macOS 14's,
  # for one) short-circuit `-q` to a byte comparison and drop the
  # ignore flags, which made `check` report drift on a tree it had
  # just rendered. Stripping the blank lines here is implementation-
  # independent.
  claude_body="$(_agents_body "$claude_md" | sed '/^[[:space:]]*$/d')"
  agents_body="$(_agents_body "$agents_md" | sed '/^[[:space:]]*$/d')"
  if [[ "$claude_body" == "$agents_body" ]]; then
    ui_ok "AGENTS.md" "in sync with CLAUDE.md"
    return 0
  fi
  ui_warn "AGENTS.md" "drifted from CLAUDE.md — run 'dot agent context apply'"
  return 1
}

# _agents_rendered <harness> <path>: finish a file that was just written.
_agents_rendered() {
  chmod 0644 "$2" 2>/dev/null || true
  ui_ok "$1" "rendered → $2"
}

# _agents_render_agents_md <CLAUDE.md> <root>: the body of CLAUDE.md under
# the AGENTS.md cross-reference header.
_agents_render_agents_md() {
  local claude_md="$1" agents_md="$2/AGENTS.md"
  {
    cat <<'HEADER'
<!--
  AGENTS.md — Cross-harness AI agent guidelines for this repository.

  This file follows the AGENTS.md standard (originated by OpenAI in
  August 2025, stewarded since December 2025 by the Linux Foundation
  Agentic AI Foundation). Native readers: Codex CLI, GitHub Copilot,
  Cursor, Windsurf, Amp, Devin, and a growing list of other agents.

  Canonical source: CLAUDE.md (Claude Code uses CLAUDE.md natively).
  This file is kept in sync via `dot agent context apply`. Edit CLAUDE.md
  first; do not hand-edit AGENTS.md.
-->

HEADER
    # The title is emitted, not substituted. This used to be
    #
    #     _agents_body … | sed '1s/^# CLAUDE\.md.*/# AGENTS.md — …/'
    #
    # but _agents_body drops the H1 by design (the two files differ
    # there), so line 1 of its output was never the CLAUDE.md title and
    # the substitution could not fire: the rendered file carried no title
    # at all. `check` is unaffected either way — it compares bodies with
    # the H1 stripped from both sides.
    printf '# AGENTS.md — AI Assistant Guidelines\n'
    _agents_body "$claude_md"
    cat <<'FOOTER'

---

**Need richer context?** This file is the cross-harness summary. Claude Code reads the full canonical version from [`CLAUDE.md`](./CLAUDE.md). Both files are kept in sync via `dot agent context apply`.
FOOTER
  } >"$agents_md"
  _agents_rendered "AGENTS.md" "$agents_md"
}

# _agents_render_rules <CLAUDE.md> <path> <harness> <header>: a rules file
# with the body of CLAUDE.md, so a single edit reaches every harness. The
# header differs, so each tool sees the syntax it expects.
_agents_render_rules() {
  local claude_md="$1" path="$2" harness="$3" header="$4"
  mkdir -p "$(dirname "$path")"
  {
    printf '%s\n\n' "$header"
    _agents_body "$claude_md"
    # Heredoc instead of printf — Codacy/shellcheck flags
    # printf-with-backticks-in-single-quotes (SC2016) as
    # ambiguous even when the backticks are literal Markdown.
    cat <<'FOOTER'

---

**Canonical source:** [`CLAUDE.md`](./CLAUDE.md) — keep in sync via `dot agent context apply`.
FOOTER
  } >"$path"
  _agents_rendered "$harness" "$path"
}

# _agents_render_cursor <root>: MDC format, points at CLAUDE.md/AGENTS.md.
_agents_render_cursor() {
  local cursor_dir="$1/.cursor/rules"
  mkdir -p "$cursor_dir"
  cat >"$cursor_dir/dotfiles.mdc" <<'MDC'
---
description: Repo conventions for the dotfiles project (sourced from CLAUDE.md/AGENTS.md)
globs:
  - "**/*"
alwaysApply: true
---

See `AGENTS.md` and `CLAUDE.md` in the repository root for the full
project conventions, repository layout, testing, and CI policy. This
Cursor rule file exists so Cursor's rule engine picks up the same
context; do not duplicate content here — keep CLAUDE.md canonical.
MDC
  _agents_rendered "Cursor" "$cursor_dir/dotfiles.mdc"
}

# _agents_render_codex <root>: the Codex CLI stub that declares AGENTS.md.
_agents_render_codex() {
  local codex_dir="$1/.codex"
  mkdir -p "$codex_dir"
  cat >"$codex_dir/config.toml" <<'TOML'
# Codex CLI config — points at the AGENTS.md cross-harness context.
# Codex reads AGENTS.md natively; this file is a project-scoped pin so
# the CLI prefers the in-repo guidance over any global default.
project_context = "AGENTS.md"
TOML
  _agents_rendered "Codex" "$codex_dir/config.toml"
}

# _agents_render_pointers <root>: Zed, Aider and Continue read a config that
# names AGENTS.md instead of a copy of the rules.
_agents_render_pointers() {
  local root="$1" zed_dir="$1/.zed"
  mkdir -p "$zed_dir"
  cat >"$zed_dir/agent-config.toml" <<'TOML'
# Zed agent config — points at AGENTS.md for the cross-harness body.
# Zed reads this file when its agent mode is enabled; the actual rule
# body lives in AGENTS.md (which `dot agent context apply` keeps current).
agent_context = "AGENTS.md"
TOML
  _agents_rendered "Zed" "$zed_dir/agent-config.toml"

  cat >"$root/.aider.conf.yml" <<'YML'
# Aider config — surfaces the cross-harness context bundle.
# Aider's `--read` flag pulls in AGENTS.md / CLAUDE.md per session.
read:
  - AGENTS.md
  - CLAUDE.md
YML
  _agents_rendered "Aider" "$root/.aider.conf.yml"

  cat >"$root/.continuerc.json" <<'JSON'
{
  "_comment": "Continue config pointer — see AGENTS.md for the full body.",
  "systemMessage": "Apply the rules in AGENTS.md (canonical source: CLAUDE.md). Run `dot agent context apply` if the two drift."
}
JSON
  _agents_rendered "Continue" "$root/.continuerc.json"
}

_agents_render() {
  local claude_md root
  claude_md="$(_agents_canonical)"
  root="$(_agents_repo_root)"
  [[ -f "$claude_md" ]] || {
    ui_err "CLAUDE.md" "not found at $claude_md"
    return 2
  }

  _agents_render_agents_md "$claude_md" "$root"
  _agents_render_cursor "$root"
  _agents_render_codex "$root"
  _agents_render_rules "$claude_md" "$root/.windsurf/rules.md" \
    "Windsurf" "# Windsurf project rules

These rules govern Cascade and the Windsurf agent inside this repository."
  _agents_render_rules "$claude_md" "$root/.roo/rules.md" "Roo" "# Roo project rules"
  _agents_render_rules "$claude_md" "$root/.clinerules" "Cline" "# Cline workspace rules"
  _agents_render_rules "$claude_md" "$root/.jules/system.md" "Jules" "# Jules system prompt"
  _agents_render_rules "$claude_md" "$root/.agy/AGY.md" "Antigravity" "# Antigravity agent rules"
  _agents_render_pointers "$root"

  ui_info "Hint" "commit AGENTS.md alongside CLAUDE.md changes (or add to your pre-commit hook)"
}

_agents_usage() {
  cat <<EOF
Usage: dot agent context <subcommand>

Subcommands:
  show     Show which agent harnesses are recognised and their target paths
  check    Verify AGENTS.md tracks CLAUDE.md (exit 0 in sync, 1 drifted)
  apply    Regenerate AGENTS.md + 10 harness-specific files from CLAUDE.md

CLAUDE.md is the canonical source. AGENTS.md follows the cross-harness
standard read by Codex, Copilot, Cursor, Windsurf, Amp, and Devin.

Harnesses covered by 'apply':
  agents-md, cursor, codex, windsurf, zed, roo, cline,
  aider, continue, jules, agy.
EOF
}

cmd_agents() {
  local subcommand="${1:-list}"
  shift || true

  case "$subcommand" in
    list | check | render) _agents_need_root || return ;;
  esac
  case "$subcommand" in
    list) _agents_list ;;
    check) _agents_check ;;
    render) _agents_render ;;
    --help | -h | help) _agents_usage ;;
    *) dot_unknown_command "agent context" "agent context $subcommand" ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  cmd_agents "$@"
fi

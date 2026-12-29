#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Dotfiles CLI - Tool Commands (moved from tools.sh, P2.1)
# tools, new, packages, env; plugins/tool/dot-tool maps the ADR-020
# spellings onto these.

set -euo pipefail

_TOOLS_DIR="${BASH_SOURCE[0]%/*}"
[[ "$_TOOLS_DIR" == /* ]] || _TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$_TOOLS_DIR/../../../lib/dot}/sdk.sh"
# shellcheck source=../../../lib/dot/mise-source.sh
source "${DOT_SDK:-$_TOOLS_DIR/../../../lib/dot}/mise-source.sh"

dot_ui_command_banner "Tools" "${1:-}"

ensure_line_in_file() {
  local file="$1"
  local line="$2"
  if ! grep -Fqx "$line" "$file" 2>/dev/null; then
    printf "%s\n" "$line" >>"$file"
  fi
}

# _template_default <path>: write stdin there, unless the template has one.
_template_default() {
  [[ -f "$1" ]] || cat >"$1"
}

# _template_repo_files <dest>: baseline repo hygiene defaults.
_template_repo_files() {
  local dest="$1" pattern
  _template_default "$dest/.editorconfig" <<'EOF'
root = true

[*]
charset = utf-8
end_of_line = lf
insert_final_newline = true
indent_style = space
indent_size = 2
trim_trailing_whitespace = true
EOF
  _template_default "$dest/.gitattributes" <<'EOF'
* text=auto eol=lf
*.sh text eol=lf
*.yml text eol=lf
*.yaml text eol=lf
EOF
  _template_default "$dest/.gitignore" </dev/null
  for pattern in ".env" ".env.*" "*.pem" "*.key" "*.p12" "*.agekey"; do
    ensure_line_in_file "$dest/.gitignore" "$pattern"
  done
}

# _template_security_files <dest>: the policy and the secret-scanning CI.
_template_security_files() {
  local dest="$1"
  _template_default "$dest/SECURITY.md" <<'EOF'
# Security Policy

## Reporting

Do not disclose vulnerabilities publicly before a fix is available.
Open a private security advisory or contact maintainers directly.

## Baseline Controls

- No secrets in source control.
- Use environment variables for API keys/tokens.
- Keep dependencies and lockfiles up to date.
- Enable secret scanning in CI.
EOF
  mkdir -p "$dest/.github/workflows"
  _template_default "$dest/.github/workflows/security.yml" <<'EOF'
name: Security Baseline

on:
  pull_request:
  push:
    branches: [main, master]

permissions:
  contents: read

jobs:
  secrets:
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - uses: actions/checkout@de0fac2e4500dabe0009e67214ff5f5447ce83dd # v6
      - uses: gitleaks/gitleaks-action@ff98106e4c7b2bc287b24eaf42907196329070c7 # v2
        env:
          GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
      - uses: trufflesecurity/trufflehog@6961f2bace57ab32b23b3ba40f8f420f6bc7e004 # v3.93.3
        with:
          extra_args: --only-verified
EOF
}

# _template_lockfile <dest> <lang>: best-effort lockfile generation to improve
# reproducibility.
_template_lockfile() {
  local dest="$1" manifest lock=""
  local -a cmd
  case "$2" in
    node)
      manifest="package.json" lock="package-lock.json"
      cmd=(npm install --package-lock-only --ignore-scripts --silent)
      ;;
    python)
      manifest="pyproject.toml" lock="uv.lock"
      cmd=(uv lock)
      ;;
    go)
      manifest="go.mod"
      cmd=(go mod tidy)
      ;;
    *) return 0 ;;
  esac
  has_command "${cmd[0]}" && [[ -f "$dest/$manifest" ]] || return 0
  [[ -z "$lock" || ! -f "$dest/$lock" ]] || return 0
  (cd "$dest" && "${cmd[@]}" >/dev/null 2>&1) || true
}

apply_template_security_baseline() {
  _template_repo_files "$1"
  _template_security_files "$1"
  _template_lockfile "$1" "$2"
}

_cmd_tools_install() {
  local src_dir="$1" arg
  shift
  if ! has_command nix; then
    ui_err "Nix" "not installed"
    echo ""
    ui_header "Install Nix"
    echo "  Follow the verified installer instructions:"
    echo "  https://nixos.org/download/"
    echo ""
    ui_info "Or" "use Homebrew/apt for individual tools"
    exit 1
  fi
  for arg in "$@"; do
    [[ "$arg" == -* ]] && continue
    validate_name "$arg" "tool name"
  done
  if [ -n "$src_dir" ] && [ -f "$src_dir/nix/flake.nix" ]; then
    ui_info "Entering" "Nix development shell"
    exec nix develop "$src_dir/nix" "$@"
  fi
  ui_err "Nix flake" "not found in source directory"
  exit 1
}

_cmd_tools_docs() {
  local src_dir="$1" doc
  for doc in docs/reference/TOOLS.md docs/reference/UTILS.md docs/TOOLS.md docs/UTILS.md; do
    if [ -n "$src_dir" ] && [ -f "$src_dir/$doc" ]; then
      exec cat "$src_dir/$doc"
    fi
  done
  ui_err "Docs" "TOOLS.md not found"
  exit 1
}

cmd_tools() {
  local src_dir subcommand
  src_dir="$(resolve_source_dir)"
  subcommand="${1:-}"

  case "$subcommand" in
    install)
      shift
      _cmd_tools_install "$src_dir" "$@"
      ;;
    docs)
      _cmd_tools_docs "$src_dir"
      ;;
    *)
      ui_header "Dot Tools"
      echo ""
      ui_info "Usage" "dot tool list --nix [command]"
      echo ""
      ui_header "Commands"
      ui_ok "(none)" "Show tools documentation"
      ui_ok "install" "Enter Nix development shell with all tools"
      ui_ok "docs" "Show full tools markdown documentation"
      echo ""
      ui_header "Quick Reference"
      ui_ok "dot sync" "Apply dotfiles"
      ui_ok "dot update" "Pull latest changes and apply"
      ui_ok "dot doctor" "Run health checks"
      ui_ok "dot verify" "Run post-merge verification checks"
      ui_ok "dot help tour" "Interactive tour"
      ;;
  esac
}

# _tool_new_args LANG NAME: both given and safe in a path (no traversal),
# else a usage error (exit 64) or die.
_tool_new_args() {
  if [ -z "$1" ] || [ -z "$2" ]; then
    dot_usage_error "missing template or name (templates: python, go, node, packer, molecule)" "dot tool new <lang> <name>"
  fi
  [[ "$1" =~ ^[a-zA-Z0-9_-]+$ ]] || die "Invalid template name: $1"
  [[ "$2" =~ ^[a-zA-Z0-9_.-]+$ ]] || die "Invalid project name: $2"
}

cmd_new() {
  local template_lang="${1:-}"
  local project_name="${2:-}"
  _tool_new_args "$template_lang" "$project_name"

  local src_dir
  src_dir="$(require_source_dir)"
  local template_dir="$src_dir/templates/projects/$template_lang"

  if [ ! -d "$template_dir" ]; then
    echo "Unknown template: $template_lang"
    echo "Available templates: python, go, node, packer, molecule"
    exit 1
  fi

  # Pre-flight: verify Python is available before creating any files
  local python_cmd=""
  if has_command python3; then
    python_cmd="python3"
  elif has_command python; then
    python_cmd="python"
  else
    die "python3 is required to render templates."
  fi

  local dest="$PWD/$project_name"
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    die "Destination exists: $dest"
  fi

  mkdir -p "$dest"
  cp -R "$template_dir/." "$dest"
  # Not a part of it: what Python left where the template was tried.
  find "$dest" -name __pycache__ -type d -prune -exec rm -rf {} +

  # Rename directories
  find "$dest" -depth -name "__PROJECT_NAME__" -print0 | while IFS= read -r -d '' path; do
    local parent
    parent="$(dirname "$path")"
    mv "$path" "$parent/$project_name"
  done

  # Render template placeholders
  find "$dest" -type f -print0 | while IFS= read -r -d '' file; do
    $python_cmd - "$file" "$project_name" <<'PY'
import sys
path = sys.argv[1]
name = sys.argv[2]
with open(path, "r", encoding="utf-8") as f:
    data = f.read()
data = data.replace("__PROJECT_NAME__", name)
with open(path, "w", encoding="utf-8") as f:
    f.write(data)
PY
  done

  apply_template_security_baseline "$dest" "$template_lang"

  echo "Created $template_lang project at $dest"
}

cmd_packages() {
  # shellcheck source-path=SCRIPTDIR source=tools/packages.sh
  source "$_TOOLS_DIR/tools/packages.sh"
  ui_header "Package Managers"
  echo ""
  show_system_package_managers
  echo ""
  ui_header "Language Package Managers"
  show_language_package_managers
}

## _validate_tool_spec <spec> — die unless <spec> is a mise tool spec.
## validate_name's [a-zA-Z0-9._-] rejected every versioned spec, so the
## documented `dot tool set node@22` could never run. A spec may carry a
## backend prefix and a version (node@22, aqua:nushell/nushell@0.114.1,
## npm:@openai/codex@latest); shell metacharacters and spaces stay out.
_validate_tool_spec() {
  if [[ ! "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._@:/+-]*$ ]]; then
    die "Invalid tool spec: $1 (allowed: letters, digits and . _ @ : / + -)"
  fi
}

# _tool_table: every version mise lists, as a table.
_tool_table() {
  local tool ver source req tilde='~' # bash 3.2 keeps the backslash of \~
  ui_table_begin "Tool" "Version" "Source" "Requested"
  while IFS=$'\t' read -r tool ver source req; do
    ui_table_add "$tool" "$ver" "${source/#$HOME/$tilde}" "$req"
  done < <(MISE_OFFLINE=1 mise ls --json 2>/dev/null | jq -r '
    to_entries[] as $t
    | $t.value[]
    | [
        $t.key,
        (.version // "-"),
        (.source.path // ""),
        (.requested_version // "")
      ]
    | @tsv
  ')
  ui_table_end
}

_tool_list() {
  if has_command jq; then
    _tool_table
  else
    mise ls
  fi
  # Surface orphan installs (tool versions on disk that no active config
  # claims). `--dry-run-code` exits 1 iff there is something to prune;
  # the call is fast (no I/O beyond reading the tracked-configs index).
  if ! MISE_OFFLINE=1 mise prune --dry-run-code --quiet >/dev/null 2>&1; then
    echo ""
    ui_warn "orphan installs" "tool versions on disk are not requested by any config"
    ui_info "to clean" "run 'dot tool remove' (dry-run) or 'dot tool remove --yes' to commit"
  fi
}

# _tool_prune_yes: uninstall, unless `dot` itself would go, or mise does not
# say whether it would.
_tool_prune_yes() {
  local version rc=0
  version="$(dot_mise_launcher_unpinned)" || rc=$?
  case "$rc" in
    0) ui_err "Kept" "dot still runs from release $version, which this would remove; run 'dot system update' first" ;;
    1)
      mise prune
      return
      ;;
    *) ui_err "Kept" "mise could not say which versions are no longer used; update mise the way you installed it, then try again" ;;
  esac
  return 1
}

# _tool_prune [--yes] [--dry-run]: uninstall what no config asks for; a dry
# run without --yes, or with --dry-run (proofs/Dotfiles/Tools.lean).
_tool_prune() {
  local arg yes=0 dry=0
  dot_check_options "dot tool remove" "--yes -y --dry-run -n" "$@"
  for arg in "$@"; do
    case "$arg" in
      --yes | -y) yes=1 ;;
      --dry-run | -n) dry=1 ;;
      *) dot_usage_error "it removes every version that no configuration asks for, and takes no tool: '$arg'" "dot tool remove [--yes|--dry-run]" ;;
    esac
  done
  if ((yes == 1 && dry == 0)); then
    _tool_prune_yes
    return
  fi
  ui_info "dry-run" "showing what 'mise prune' would remove (pass --yes to commit)"
  echo ""
  mise prune --dry-run
  echo ""
  ui_info "next" "re-run with 'dot tool remove --yes' to actually uninstall"
}

# _tool_with_specs install|upgrade|use <args>: mise, after every tool spec in
# the arguments is checked. With no tool, mise opens a list: not with --plain.
_tool_with_specs() {
  local arg
  [[ "$*" != use || "${DOTFILES_NO_TUI:-0}" != "1" ]] ||
    dot_usage_error "name the tool to set" "dot tool set TOOL@VERSION"
  for arg in "${@:2}"; do
    [[ "$arg" == -* ]] || _validate_tool_spec "$arg"
  done
  mise "$@"
}

cmd_env_mise() {
  # `dot tool export` is a separate sub-handler — it doesn't need mise
  # at command-time, only when actually invoked (the script checks).
  if [[ "${1:-}" == "emit" ]]; then
    shift
    # shellcheck source=./env-emit.sh
    source "$_TOOLS_DIR/env-emit.sh"
    dot_env_emit "$@"
    return $?
  fi

  dot_need_tool mise "dot tool"
  case "${1:-list}" in
    list | ls) _tool_list ;;
    prune) _tool_prune "${@:2}" ;;
    install | upgrade | use) _tool_with_specs "$@" ;;
    *) mise "$@" ;;
  esac
}

# cmd_tool_list_json: `dot tool list --json`, one tool/list.v1 object
# (schemas/cli/tool-list.v1.schema.json): each version mise lists.
cmd_tool_list_json() {
  dot_need_tool mise "dot tool"
  has_command jq || die "jq is required for --json"
  MISE_OFFLINE=1 mise ls --json 2>/dev/null | jq -c '{schema: "tool/list.v1", tools: [to_entries[] as $t | $t.value[]
    | {name: $t.key, version: (.version // ""), requested: (.requested_version // null),
       source: (.source.path // null), installed: (.installed // false), active: (.active // false)}]}'
}

# Sourced (by tests), only the functions are defined.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  case "${1:-}" in
    --help | -h | help)
      echo "Usage: tool.sh tools|new|packages|env [args...]"
      ;;
    tools)
      shift
      cmd_tools "$@"
      ;;
    new)
      shift
      cmd_new "$@"
      ;;
    packages)
      shift
      cmd_packages "$@"
      ;;
    env)
      shift
      cmd_env_mise "$@"
      ;;
    list-json) cmd_tool_list_json ;;
    *)
      echo "Unknown tool command: ${1:-}" >&2
      exit 1
      ;;
  esac
fi

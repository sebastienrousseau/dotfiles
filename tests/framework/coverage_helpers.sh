#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2034
# coverage_helpers.sh: a sandbox (its own HOME and stub commands) in which a
# test runs a script without touching the host.

[[ "${_DOT_LIB_COVERAGE_HELPERS_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_COVERAGE_HELPERS_LOADED=1

# -----------------------------------------------------------------------------
# Sandbox: fresh HOME + PATH-front mock-bin dir. Scripts that try to
# call sudo / brew / apt-get / etc. get no-op shims so they can't
# touch the real host. Scripts that try to write to ~/.config / state
# / etc. land in $HOME under the tmpdir.
# -----------------------------------------------------------------------------
cov_setup_sandbox() {
  local tmp
  tmp=$(mktemp -d -t dotfiles-cov.XXXXXX)
  export DOTFILES_COV_TMPDIR="$tmp"
  export HOME="$tmp/home"
  export XDG_CONFIG_HOME="$HOME/.config"
  export XDG_DATA_HOME="$HOME/.local/share"
  export XDG_CACHE_HOME="$HOME/.cache"
  export XDG_STATE_HOME="$HOME/.local/state"
  # zsh reads its startup files from $ZDOTDIR before $HOME: a developer's
  # exported ZDOTDIR would load their real zshrc into every zsh a test
  # starts. Unset, zsh looks in the sandbox $HOME, as it does in CI.
  unset ZDOTDIR
  export MISE_YES=1
  mkdir -p "$HOME/.config" "$HOME/.local/share" "$HOME/.cache" \
    "$HOME/.local/state" "$tmp/bin"

  # Synthetic chezmoi source directory.
  #
  # Many of our scripts guard early by probing for $HOME/.dotfiles
  # or $CHEZMOI_SOURCE_DIR; without this, they bail rc=1 within the
  # first dozen lines and we never measure the dispatch / parse /
  # function bodies. Others source helper libs via hardcoded
  # `$HOME/.dotfiles/lib/dot/...` paths and fail under
  # `set -e` if those don't exist.
  #
  # We solve both by symlinking $HOME/.dotfiles → the real repo root.
  # The sandbox already redirects writes to $HOME's tmpdir (XDG_*
  # paths point under $HOME). The lone risk is a probe that calls
  # into a write_* helper which targets a path inside the source
  # dir (e.g. write_theme writes .chezmoidata.toml). The driver
  # tests are written to avoid those paths — they probe --help /
  # list / show / status variants only.
  local repo_root
  repo_root="${REPO_ROOT:-$(cd "${BASH_SOURCE[0]%/*}/../.." && pwd)}"
  ln -sfn "$repo_root" "$HOME/.dotfiles"
  # Don't export CHEZMOI_SOURCE_DIR — scripts that consult
  # BASH_SOURCE-relative paths first should win, and overriding
  # this could mislead them into a stub copy.

  # ── Default no-op shims ───────────────────────────────────────────
  # Commands we just want to keep from touching the host. Each shim
  # echoes its invocation to stderr (for debugging) and exits 0.
  local cmd
  for cmd in sudo apt-get apt yum dnf pacman zypper brew \
    rsync systemctl \
    age gpg ssh-keygen \
    docker podman kubectl gh \
    defaults open osascript \
    gnome-extensions gsettings dconf \
    killall pkill open xdg-open niri \
    fzf tmux less more man htop top nvim vim nano emacs; do
    cat >"$tmp/bin/$cmd" <<EOF
#!/usr/bin/env bash
printf '[cov-shim:%s]\\n' "$cmd \$*" >&2
exit 0
EOF
    chmod +x "$tmp/bin/$cmd"
  done

  # ── Smart-output shims ────────────────────────────────────────────
  # These shims emit canned stdout so scripts that branch on the
  # command's output (e.g. `version=$(chezmoi --version)`) execute
  # more than just the option-parser before hitting an empty-string
  # condition. Slice 4 of #883.

  cat >"$tmp/bin/chezmoi" <<'SHIM'
#!/usr/bin/env bash
case "${1:-}" in
  --version|version) echo "chezmoi version 2.47.1 (commit f0000000), built at 2024-01-01" ;;
  status)            : ;;  # no drift
  data)              echo "{}" ;;
  source-path)       echo "${HOME:-/tmp}/.dotfiles" ;;
  managed)           : ;;
  apply)             : ;;
  diff)              : ;;
  init)              : ;;
  doctor)            echo "ok" ;;
  cd|edit)           : ;;
  *)                 : ;;
esac
exit 0
SHIM

  cat >"$tmp/bin/git" <<'SHIM'
#!/usr/bin/env bash
case "${1:-}" in
  --version|version)        echo "git version 2.42.0" ;;
  status)
    case "${2:-}" in
      --porcelain|--porcelain=v1|--porcelain=v2) : ;;
      *) echo "On branch main"; echo "nothing to commit, working tree clean" ;;
    esac
    ;;
  rev-parse)
    case "${2:-}" in
      HEAD)              echo "abc123def4567890abc123def4567890abc12345" ;;
      --show-toplevel)   echo "${HOME:-/tmp}/.dotfiles" ;;
      --abbrev-ref)      echo "main" ;;
      *)                 echo "abc123" ;;
    esac
    ;;
  config)
    case "${*:2}" in
      *user.name*)       echo "Test User" ;;
      *user.email*)      echo "test@example.com" ;;
      *)                 : ;;
    esac
    ;;
  describe)              echo "v0.2.501" ;;
  log)                   echo "abc123 test commit" ;;
  branch)                echo "* main" ;;
  remote)                echo "origin" ;;
  diff)                  : ;;
  *)                     : ;;
esac
exit 0
SHIM

  cat >"$tmp/bin/curl" <<'SHIM'
#!/usr/bin/env bash
# Default: silent empty body, exit 0 — most callers only check rc.
# A `--head`-style probe still wants a "200 OK"-shaped header set
# so anything that pipes into `grep "HTTP/"` doesn't break.
for arg in "$@"; do
  case "$arg" in
    -I|--head)  echo "HTTP/1.1 200 OK"; echo "Content-Type: text/plain"; echo "" ;;
  esac
done
exit 0
SHIM

  cat >"$tmp/bin/wget" <<'SHIM'
#!/usr/bin/env bash
exit 0
SHIM

  # mise — version checks + tool listing
  cat >"$tmp/bin/mise" <<'SHIM'
#!/usr/bin/env bash
case "${1:-}" in
  --version|version) echo "2026.5.7 macos-arm64 (a1b2c3d 2026-05-06)" ;;
  ls|list)           echo "node 24.15.0 ~/.tool-versions latest"; echo "rust 1.95.0 ~/.tool-versions latest" ;;
  current)           echo "24.15.0" ;;
  where)             echo "${HOME:-/tmp}/.local/share/mise/installs" ;;
  exec|run)          shift; "$@" ;;
  install|use|set)   : ;;
  trust|untrust)     : ;;
  doctor)            echo "ok" ;;
  *)                 : ;;
esac
exit 0
SHIM

  # uv — Python tool manager
  cat >"$tmp/bin/uv" <<'SHIM'
#!/usr/bin/env bash
case "${1:-}" in
  --version) echo "uv 0.5.0 (a1b2c3d 2026-05-01)" ;;
  tool)
    case "${2:-}" in
      list) echo "aider-chat 0.86.2" ;;
      *)    : ;;
    esac
    ;;
  *) : ;;
esac
exit 0
SHIM

  # Theme-dependent commands. wallpaper-sync / apply-gnome-theme /
  # iterm2 profile gen run a battery of these and bail when any
  # return non-zero — the shims keep them on the happy path.
  cat >"$tmp/bin/gsettings" <<'SHIM'
#!/usr/bin/env bash
case "${1:-}" in
  get)
    case "${2:-}" in
      org.gnome.desktop.background)
        echo "'file://${HOME:-/tmp}/Pictures/Wallpapers/sample.heic'"
        ;;
      org.gnome.desktop.interface)
        echo "'prefer-dark'"
        ;;
      *) echo "''" ;;
    esac
    ;;
  set|reset) : ;;
  list-keys) echo "color-scheme"; echo "picture-uri" ;;
  *) : ;;
esac
exit 0
SHIM

  cat >"$tmp/bin/gnome-extensions" <<'SHIM'
#!/usr/bin/env bash
case "${1:-}" in
  list)   echo "user-theme@gnome-shell-extensions.gcampax.github.com" ;;
  info)   echo "name: User Themes"; echo "state: ENABLED" ;;
  *)      : ;;
esac
exit 0
SHIM

  cat >"$tmp/bin/dconf" <<'SHIM'
#!/usr/bin/env bash
case "${1:-}" in
  read)  echo "" ;;
  write) : ;;
  list)  : ;;
  dump)  : ;;
  *)     : ;;
esac
exit 0
SHIM

  cat >"$tmp/bin/defaults" <<'SHIM'
#!/usr/bin/env bash
case "${1:-}" in
  read)      echo "1" ;;
  write|delete|domains) : ;;
  *) : ;;
esac
exit 0
SHIM

  # mktemp wrapper: stays out of the way (real one already works fine
  # in the sandbox), but the smart shim list above documents shims as
  # the way we keep the host clean.

  for cmd in chezmoi git curl wget mise uv gsettings gnome-extensions dconf defaults; do
    chmod +x "$tmp/bin/$cmd"
  done

  # ── Wallpaper fixture for theme-dependent scripts ─────────────────
  # `wallpaper-sync.sh`, `extract-theme.py`, and friends read pixel
  # data from a wallpaper file. We drop a tiny PNG header (8 bytes —
  # just the magic + a single IHDR) so any tool that does
  # `[[ -f "$wallpaper" ]] && file --mime-type "$wallpaper"` finds
  # a real file. Anything that actually parses pixels will fail
  # cleanly; the scripts under test handle the failure as "no
  # wallpaper available" and proceed to their fallback paths,
  # which is where the bulk of their code lives.
  mkdir -p "$HOME/Pictures/Wallpapers"
  printf '\x89PNG\r\n\x1a\n' >"$HOME/Pictures/Wallpapers/sample.png"
  printf '\x89PNG\r\n\x1a\n' >"$HOME/Pictures/Wallpapers/sample.heic"

  # ── Pre-populate common config dirs + minimal contents so the
  # "if config exists" branch in every dot command reaches the body
  # rather than the missing-file error path.
  mkdir -p "$HOME/.config/dotfiles" \
    "$HOME/.config/chezmoi" \
    "$HOME/.config/claude" \
    "$HOME/.config/atuin" \
    "$HOME/.config/fish" \
    "$HOME/.config/git" \
    "$HOME/.config/nvim" \
    "$HOME/.config/shell" \
    "$HOME/.config/zsh"

  # dotfiles agent state — pre-populated so `dot agent current` finds
  # a valid profile rather than dying on a missing file.
  cat >"$HOME/.config/dotfiles/agent-mode.env" <<'AGENTENV'
DOT_AGENT_PROFILE=ask
DOT_AGENT_APPROVAL=manual
DOT_AGENT_FILESYSTEM=read-only
DOT_AGENT_NETWORK=disabled
DOT_AGENT_MCP_PROFILE=read-only
DOT_AGENT_MAX_STEPS=10
AGENTENV

  # MCP server config — used by `dot mcp` / `scripts/diagnostics/mcp-doctor.sh`.
  # Three minimal entries cover the dispatch matrix (npx, node, uvx).
  cat >"$HOME/.config/claude/mcp_servers.json" <<'MCPCFG'
{
  "mcpServers": {
    "filesystem": {
      "command": "npx",
      "args": ["-y", "@modelcontextprotocol/server-filesystem", "/tmp"]
    },
    "github": {
      "command": "npx",
      "args": ["-y", "@modelcontextprotocol/server-github"],
      "env": {"GITHUB_TOKEN": "${GITHUB_TOKEN}"}
    },
    "memory": {
      "command": "uvx",
      "args": ["mcp-server-memory"]
    }
  }
}
MCPCFG

  # AI status cache — pre-warmed so `cmd_ai_status` skips the
  # cold-cache probe path. The TSV format matches what
  # `_ai_refresh_status_cache` writes.
  mkdir -p "$HOME/.cache/dotfiles/ai"
  cat >"$HOME/.cache/dotfiles/ai/status.tsv" <<'AICACHE'
0	Agents (autonomous)
1	Claude Code	installed	2.1.117 — Anthropic CLI agent
1	Codex CLI	installed	0.130.0 — OpenAI Codex agent
1	Copilot CLI	installed	1.0.34 — GitHub Copilot CLI
0	Coding (interactive)
1	Aider	installed	0.86.2 — AI pair programmer
AICACHE
  # mtime in the past makes the cache fresh by the default TTL.

  # Git identity placeholder — many scripts read user.name/email
  # from gitconfig. The smart `git config` shim already returns
  # "Test User" + "test@example.com" for these lookups, but
  # gitconfig file presence is checked separately.
  cat >"$HOME/.config/git/config" <<'GITCFG'
[user]
	name = Test User
	email = test@example.com
[init]
	defaultBranch = main
GITCFG

  export PATH="$tmp/bin:$PATH"
}

cov_teardown_sandbox() {
  [[ -n "${DOTFILES_COV_TMPDIR:-}" && -d "$DOTFILES_COV_TMPDIR" ]] &&
    rm -rf "$DOTFILES_COV_TMPDIR"
  unset DOTFILES_COV_TMPDIR
}

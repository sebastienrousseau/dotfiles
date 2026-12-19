<!--
  Role:     Repo-scoped instructions for Claude Code when operating inside
            this repository. Auto-loaded by Claude Code whenever the cwd is
            somewhere under ~/.dotfiles/.
  Audience: Claude Code, this repo only.

  Distinct from:
    - defaults/dot_claude/CLAUDE.md — your PERSONAL cross-project preferences,
                                      deployed to ~/.claude/CLAUDE.md by chezmoi.
    - docs/OPENCODE.md     — same intent as this file, but consumed by the
                             OpenCode CLI instead of Claude Code.

  When updating: keep this focused on *this repository's* conventions
  (version, layout, naming, test framework, CI). Personal style lives
  in defaults/dot_claude/CLAUDE.md, not here.
-->

# CLAUDE.md — AI Assistant Guidelines

## Project Overview

Chezmoi-managed dotfiles for macOS, Linux, WSL, and PowerShell 7.5+. Version `0.2.572`.

## Key Commands

```bash
chezmoi apply --dry-run     # Preview changes
chezmoi diff                # Show pending diffs
dot doctor status           # Run health dashboard
dot doctor                  # Run system diagnostics
./tests/framework/test_runner.sh  # Run unit tests
python3 tools/ci/mutation-test.py --base origin/main  # Mutation score on changed lines (CI gate: 80%)
```

## Repository Layout

```
.chezmoiroot                         # Contains `defaults`: chezmoi source paths live under defaults/
defaults/.chezmoidata.toml           # Feature flags, active profile, version (source of truth)
defaults/.chezmoitemplates/          # Reusable template partials (aliases, functions, paths)
defaults/dot_config/                 # XDG configs (~/.config/*) — largest directory
defaults/dot_local/bin/              # User scripts deployed to ~/.local/bin
bin/dot, lib/dot/, plugins/          # The `dot` CLI: entry point, shared library, per-domain plugins
scripts/                             # Runtime scripts the `dot` CLI and chezmoi hooks invoke (not deployed)
tools/                               # Repo-only ops (CI, release, maintenance, docs generation)
tests/                               # Test suite (framework, unit, integration, regression, snapshots, consumer, visual)
docs/                                # Markdown docs (architecture/, guides/, reference/, security/, operations/, adr/)
install.sh                           # Bootstrap installer (--help for usage)
scripts/version-sync.sh              # Syncs dotfiles_version across non-template files
```

## Chezmoi Naming Conventions

| Prefix/Suffix    | Effect                                         |
|------------------|-------------------------------------------------|
| `dot_`           | Deployed with leading `.` (dot_gitconfig -> .gitconfig) |
| `executable_`    | Sets +x permission                              |
| `private_`       | Sets 0600 permissions                           |
| `.tmpl`          | Processed as Go template with chezmoi data      |
| `run_onchange_`  | Script runs when target changes                 |

**Warning:** `executable_dot_foo` deploys as `.foo` (not `dot_foo`). The `dot_` prefix is consumed by chezmoi.

## Conventions

- **Shell style:** 2-space indent, `set -euo pipefail`, shellcheck-clean. Format with `shfmt -i 2 -ci`.
- **Lua style:** Format with `stylua`. Lint with `luacheck`. Globals: `vim` is allowed.
- **Templates:** Use `{{ .variable }}` syntax. Data comes from `defaults/.chezmoidata.toml`.
- **Version:** Single source of truth is `dotfiles_version` in `defaults/.chezmoidata.toml`. Template files use `{{ .dotfiles_version }}`. Non-template files are updated by `scripts/version-sync.sh` at release time.
- **Feature flags:** Gated with `{{ if .features.thing }}` in templates. The default `profile` is set in `defaults/.chezmoidata.toml`; `chezmoi init` stores the per-host choice in `~/.config/chezmoi/chezmoi.toml`.
- **Zsh startup:** `.zshenv` -> `.zprofile` -> `.zshrc` -> `ZDOTDIR/.zshrc` -> `rc.d/*.zsh` (ordered by numeric prefix).
- **Caching:** `_cached_eval` pattern caches tool init output with binary mtime invalidation. A literal copy of `$PATH` in the output is stored as a `$PATH` reference, so a cache never pins the PATH of the shell that wrote it. mise's activation (zsh and fish) is generated without mise's session state and against a sentinel PATH (`_cached_eval_generate`), so a shell where mise is already active caches what a new shell would run; prewarm writes no mise activation itself; it has zsh and fish rebuild theirs through their own `_cached_eval`. `_cached_eval_expire` (zsh) and init.fish drop the mise cache when its global `config.toml` or `conf.d/*.toml` changes.
- **Neovim:** lazy.nvim plugin manager. Plugins in `lua/plugins/`. Use `vim.uv` (not deprecated `vim.loop`).
- **Git commits:** Signed with SSH ED25519. Conventional commit messages enforced by pre-commit hook.
- **Release funnel (P0.6):** Work lands on one `feat/v<next>` release branch through one PR to `main` (enforced by `tools/ci/check-release-funnel.py` in `Compliance Guard`). Rebase onto `origin/main` rather than using GitHub's "Update branch" button, and pass explicit `--subject` and `--body` when squash-merging so `Signed-off-by` is not repeated (F88).

## CI

- **Primary CI:** `ci.yml` — shellcheck (`--severity=error -e SC1091 -e SC2030 -e SC2031`), shfmt, chezmoi apply dry-run on Linux + macOS.
- **Enforced CI:** `ci-enforced.yml` — stricter aspirational checks (lint, security, copyright headers, unit/integration tests).
- Pre-commit hooks: shellcheck, shfmt, luacheck, stylua, gitleaks, conventional-commits.

## Testing

- Framework: `tests/framework/` (test_runner.sh, assertions.sh, mocks.sh)
- Unit tests: `tests/unit/` (organized by domain: aliases/, functions/, shell/, etc.)
- Integration tests: `tests/integration/`
- Run: `./tests/framework/test_runner.sh`
- Tests execute bash source files directly — do **not** use Go template syntax in non-`.tmpl` files.
- Tests run the code and assert the outcome. A source grep (`assert_file_contains "$SCRIPT" ...`) fails the `lint-tests` ratchet unless the file declares `# test-kind: structural`.

## Do Not

- Point `core.hooksPath` at a repo-specific directory (it would apply one repo's hooks to every repo). The global `core.hooksPath = ~/.config/git/hooks` stays: it carries the AI-attribution `commit-msg` to every repo. Because it hides each repo's own `.git/hooks`, every global hook (`pre-commit`, `prepare-commit-msg`, `commit-msg`, `pre-push`, `post-checkout`, `post-merge`, `pre-rebase`) chains through `defaults/dot_config/git/hooks/executable__chain` to the repo's hook of the same name and exits with its status; `commit-msg` adds attribution only after the repo's hook passed. A repo hook type with no global wrapper does not run. `pre-commit install` refuses to install while any `core.hooksPath` is set (a local `git config --local core.hooksPath .git/hooks` still counts, and `git -c core.hooksPath=` never reaches it), so install once per clone with the global config hidden: `GIT_CONFIG_GLOBAL=/dev/null pre-commit install --hook-type pre-commit --hook-type commit-msg --hook-type pre-push -f`.
- Rename `executable_*` scripts to `.tmpl` unless the test framework is also updated (tests run `bash` on source files).
- Remove shellcheck disable directives without verifying CI still passes.
- Commit secrets, API keys, or tokens. Atuin `history_filter` and gitleaks are in place.

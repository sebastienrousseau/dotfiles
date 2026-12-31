---
render_with_liquid: false
---
{% raw %}

# Naming Conventions & Standardization Guide

This document defines the naming conventions for all files in the dotfiles repository.

---

## File Naming

| Context | Convention | Example |
|---|---|---|
| Run scripts | `run_{type}_{NN}-{verb}-{noun}.sh.tmpl` | `run_onchange_10-install-packages.sh.tmpl` |
| Shell fragments | `{NN}-{domain}-{detail}.sh.tmpl` | `90-ux-aliases.sh.tmpl` |
| Alias files | `{tool}.aliases.sh` | `git.aliases.sh` |
| Function files | `{name}.sh` (lowercase) | `apihealth.sh` |
| Test files | `test_{domain}_{feature}.sh` | `test_aliases_git.sh` |
| Scripts | `{verb}-{noun}.sh` (hyphenated) | `install-nerd-fonts.sh` |

## Run Script Numbering Tiers

| Range | Category | Examples |
|---|---|---|
| 00-09 | Audit & pre-flight | (none today) |
| 10-19 | Package installation | `run_onchange_10-linux-packages.sh.tmpl` |
| 20-24 | Config & app setup | `run_onchange_20-ghostty-config.sh.tmpl` |
| 25-29 | Language toolchains, builds of the helpers | `run_onchange_25-python-tools.sh.tmpl`, `run_onchange_25-build-dot-ai-tui.sh.tmpl` |
| 30-39 | Applications | `run_onchange_30-vscode-extensions.sh` |
| 40-49 | System defaults | `run_onchange_40-darwin-default-apps.sh` |
| 50-59 | Assets (fonts, themes) | `run_onchange_50-install-fonts.sh` |

Scripts in `defaults/` run on every `chezmoi apply`. Scripts in `install/provision/` sit outside the chezmoi source root and run only through `install.sh --provision`.

---

## Command Names

`dot` commands follow [ADR-020](adr/ADR-020-command-naming-system.md):
`dot <domain> [<object>] <verb>`, with one-word singular domains and a
closed verb list. The registries are the source of truth:

| Registry | Holds |
|---|---|
| `schemas/cli/domains.json` | The 17 domains, their help groups and the seven shortcuts |
| `schemas/cli/verbs.json` | The 39 approved verbs, their side-effect class and PowerShell verb |
| `schemas/cli/flags.json` | Family-wide flags and exit codes |
| `schemas/cli/manifest.v1.schema.json` | The naming fields of a plugin's `dot-plugin.toml` |
| `schemas/cli/old-names.toml` | Names that do not follow the next table yet, and the release that ends each |

## Names of a Part

The word of a part gives all its names ([ADR-027](adr/ADR-027-one-word-for-each-part.md)).
`tools/ci/check-part-names.py` checks them.

| What | Name | For `ai` |
|---|---|---|
| Command, and in a text | `dot <part>` | `dot ai` |
| Repository, package, crate, program, manual page | `dot-<part>` | `dot-ai` |
| Another program of it | `dot-<part>-<noun>` | `dot-ai-gateway` |
| Library | `dot_<part>` | `dot_ai` |
| Variable | `DOT_<PART>_<NAME>` | `DOT_AI_GATEWAY_PORT` |
| Settings, state | `~/.config/dot/<part>.toml`, `~/.local/state/dot/<part>/` | `~/.config/dot/ai.toml` |

`DOTFILES_<NAME>` belongs to the distro: the installer, the shells and the
settings of chezmoi.

---

## Adding New Modules

### New app config

1. Create `dot_config/<app>/` with chezmoi-compatible filenames
2. Add entry to `dot_config/.module-manifest.json`
3. Optionally gate with feature flag in `.chezmoidata.toml` + `.chezmoiignore.tmpl`

### New alias category

1. Create `.chezmoitemplates/aliases/<category>/<name>.aliases.sh`
2. The `**/*.aliases.sh` glob auto-discovers it
3. Add to `$coreCategories` list in `90-ux-aliases.sh.tmpl` for eager loading; otherwise it loads lazily

### New function

1. Create file in `.chezmoitemplates/functions/<group>/`
2. Add to `groups.json` with the `<group>/<filename>` path
3. It auto-registers for lazy loading via `51-logic-functions-extra.sh.tmpl`

### New provisioning script

1. Create `install/provision/run_onchange_{NN}-{name}.sh.tmpl`
2. Use the numbering tiers above
3. Guard OS-specific code with `{{ if eq .chezmoi.os "darwin" }}`

---

## Directory Structure Overview

```text
defaults/.chezmoitemplates/
  aliases/        # One directory per category, auto-discovered
  functions/      # Grouped by domain (api/, curl/, text/, system/, etc.)
  desktop/        # Desktop environment templates (dconf)
  theme-name      # Partial that resolves the active theme name
  go-build-command  # Partial shared by the Go TUI build scripts

defaults/dot_config/  # Flat: chezmoi constraint, no intermediate grouping

install/
  lib/            # Shared helpers (logging, installers, provision)
  provision/      # run_onchange_* provisioning scripts

plugins/          # One dot CLI plugin per domain (manifest, entry, libexec/)

scripts/          # Repo-only scripts (not deployed)
  dot/            # Remaining dot CLI routes and the PowerShell module
  ops/            # Operations scripts
  diagnostics/    # Health checks
  security/       # Security tools
  ...

tests/            # Test suite (not deployed)
  framework/      # Test runner, assertions, mocks
  unit/           # Domain-organized unit tests
  integration/    # End-to-end tests
  regression/     # Regression tests, including the Feature Matrix rows

docs/             # Documentation and GitHub Pages source
  architecture/   # System design docs
  guides/         # How-to guides
  reference/      # Reference material
  security/       # Security documentation
  operations/     # Ops and maintenance docs
```

{% endraw %}

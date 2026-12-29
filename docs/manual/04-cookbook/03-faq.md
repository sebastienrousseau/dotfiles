---
render_with_liquid: false
---

# Cookbook: Frequently Asked Questions

## General

### Why use this over stow, yadm, or a plain Git repo?

Because it's not just a dotfiles manager. It's a workstation baseline with:

- Workstation attestation (JSON evidence of version, signing and policy posture)
- AI/MCP policy enforcement
- Wallpaper-driven theme engine (WCAG AAA)
- Self-healing + chaos testing
- Fleet management
- Per-platform rendering via chezmoi templates

If you only need to symlink `.bashrc`, use stow. If you're operating a fleet of signed, attested, AI-aware workstations, use this.

### Does it work on Windows?

Yes, in two ways. In WSL2 you get everything Linux has. In PowerShell 7.5 or later you get the profile, the prompt, the aliases and the commands that need no Unix tool, such as `dot apply`, `dot diff` and `dot doctor`; the theme engine and most other commands need WSL2 or Git Bash. [PowerShell parity](../../reference/POWERSHELL_PARITY.md) lists each command.

### Is it production-ready?

Yes — it's the author's daily driver across multiple hosts and receives regular releases (see `CHANGELOG.md`). CI enforces 100% executable-module mapping and a ratcheted measured Bash line-coverage floor, plus zero-warning linting, WCAG AAA for themes, SBOM + CVE scanning, and signed-commit verification. The current measured coverage and exclusions are documented in `docs/operations/COVERAGE.md`.

### Can I fork it and use it without attribution?

Yes, under the terms of the licence you pick: the project is dual-licensed
`Apache-2.0 OR MIT`. Both keep the copyright and licence notice with the
code; neither requires credit beyond that.

## Themes

### Why K-Means in CIELAB instead of RGB?

CIELAB distances approximate human perception. A Δ in RGB might look identical to your eye in one part of the color space and very different in another. Clustering in Lab produces palettes where "close" colors actually look close. See [Theme Engine](../01-concepts/03-theme-engine.md).

### Why not pre-built themes like Catppuccin or Rosé Pine?

Two reasons:

1. **Maintenance** — 300 themes × 20+ applications = thousands of template variables to keep in sync. Generation from wallpapers eliminates that.
2. **User agency** — users bring their own wallpapers. The theme adapts to them, not the other way around.

The engine can still produce Catppuccin-like output: give it a Catppuccin wallpaper and you get Catppuccin-aligned terminal colors.

### Does it ship wallpapers?

No. Apple/Microsoft/distro-vendor wallpapers are copyrighted. The repo discovers wallpapers that are already on the user's system (at `~/Pictures/Wallpapers/` or the OS's system wallpaper directory). Users bring their own images.

### How do I control the accent color?

You don't directly: the accent hue is extracted from the wallpaper. `_compute_accent()` ranks clusters by population times chroma, so the accent follows the wallpaper's main colour, then moves it toward the far end of the terminal surface (bright on dark themes, deep on light ones) until its foreground text meets 7:1 contrast. If you want a specific accent, choose a wallpaper with that hue dominant.

### Can I use my own theme without a wallpaper?

Not directly — the engine expects a source image. You could:

1. Pick a wallpaper whose palette you want
2. Let the engine generate the theme
3. Lock the generated `.toml` entry by copying to a non-regenerated path

But this defeats the point. If you have a specific palette in mind, generate a solid-color or gradient image with those colors and use that.

## Secrets

### Why Age instead of GPG?

GPG is notoriously complex. Age is simpler, uses modern crypto (X25519 + ChaCha20-Poly1305), and has no legacy baggage. It's the tool [SOPS recommends](https://github.com/getsops/sops#encrypting-using-age).

### Why commit encrypted secrets at all?

- **Traceable** — Git history shows when secrets changed
- **Auditable** — ciphertext is testable without decryption
- **Portable** — clone the repo anywhere, decrypt with your key
- **No external dependency** — no Vault/AWS Secrets Manager/etc.

The alternative (storing secrets outside the repo) creates sync headaches across fleet hosts. Encrypted-at-rest-in-repo is simpler and just as secure if keys are managed correctly.

### What if I lose my Age private key?

You lose access to all secrets encrypted only for that key. Recovery requires another recipient (another host with a valid key) to decrypt and re-encrypt. Fleet setups use multiple recipients for this reason — see [Deploy to Fleet](../02-tutorials/05-deploy-fleet.md).

## AI & Agents

### Does this require an API key?

No. No AI tool is installed for you: `dot ai install all` installs them when you ask, and each then has its own sign-in. `dot ai list` shows what's present without invoking any remote service.

### What is MCP?

The [Model Context Protocol](https://modelcontextprotocol.io/) is a standard for connecting AI models to tools and data sources. `.dotfiles` includes policy enforcement for MCP-aware agents: allowlists, attestation, and a registry of hash-pinned server packages. See [Trust Model](../01-concepts/02-trust-model.md).

### Can I add my own agent profile?

Two things share that name. Agent modes (`ask`, `plan`, `apply`, `audit`) are
defined in `defaults/dot_config/dotfiles/agent-profiles.json`;
`dot agent mode list` shows them and `dot agent mode set <name>` switches.
Prompt patterns (architect, hardener and others) are Markdown files in
`defaults/dot_config/ai/patterns/`: add one there and it appears in
`dot ai pattern list`. Add a one-line
`defaults/dot_config/herdr-core/templates/<name>.md.tmpl` beside it too, so
`hc run <name>` gets the same role; the tests fail until it exists.

## Fleet

### How many hosts can I manage?

No hard limit. `dot fleet apply` runs four SSH sessions in parallel by default; raise it with `--jobs <n>` for large fleets. For industrial scale, pair with Ansible/Nix/Puppet; `.dotfiles` handles the user-level config, not system administration.

### Do I need a central server?

No. Everything is Git-based. No central orchestration service, no daemon. Each host pulls independently; `dot fleet apply` only opens SSH sessions from the machine you run it on.

### Can two hosts have different themes?

Yes. Each host's `~/.config/chezmoi/chezmoi.toml` can set its own `theme`. This is per-host override — not shared in the repo.

## Performance

### Why is my shell startup 800ms when the budget is 500ms?

Check what's loaded:

```sh
DOTFILES_DEBUG=1 zsh -i -c exit 2>&1 | grep -E '\[debug +[0-9]+ms\]'
```

Common culprits:

- nvm loading Node on every shell (use lazy loading)
- `mise activate` with aggressive hook-env (set `activate_aggressive = false`)
- Plugin manager scanning for updates

Run `dot doctor perf measure --detailed` to attribute cost.

### Can I disable prewarming?

Yes — but your cold shell startup will be slow. Remove the prewarm invocation from your shell profile or skip `dot shell update --prewarm` after apply.

## Troubleshooting Community

### Where do I report bugs?

GitHub issues: <https://github.com/sebastienrousseau/dotfiles/issues>. Include output of `dot doctor --json` and your platform.

### Where do I ask usage questions?

GitHub discussions, or mention in the issue you open. The maintainer responds best to issues with clear repro steps.

### Is there a Discord / Slack?

Not currently.

## Philosophy

### Why so much emphasis on attestation?

Because an AI agent on your computer can do anything you can. `dot attest show` writes down the state of the machine at one moment: version, signing, policies and agent settings. Compare two of them to see what changed. It is not a history of who ran what: that is in the local logs (`dot agent log show`, and `log.jsonl` of each domain).

### Why Apache-2.0 OR MIT?

To maximize adoption and contribution. Both are permissive and allow
commercial use; Apache-2.0 adds an explicit patent grant, and MIT stays
available for projects that need it. Copyleft alternatives would restrict
who can use the code.

### Why no GUI configurator?

Text + Git is the optimal interface for a workstation baseline:

- Versioned (Git history)
- Reproducible (same input → same output)
- Auditable (diff-able)
- Scriptable (any `dot` command can be invoked programmatically)

A GUI adds complexity without benefit over editing `.chezmoidata.toml` directly.

## See Also

- [Troubleshooting](02-troubleshooting.md)
- [Recipes](01-recipes.md)
- [GitHub Discussions](https://github.com/sebastienrousseau/dotfiles/discussions)

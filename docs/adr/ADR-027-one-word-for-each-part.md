# ADR-027: One word gives a part all its names

Status: Accepted 2026-12-31; implemented in 0.2.583 for the check and for
the version line of each part. The names that do not follow it yet are listed in
[`schemas/cli/old-names.toml`](https://github.com/sebastienrousseau/dotfiles/blob/main/schemas/cli/old-names.toml),
each with the release that ends it. Adds to
[ADR-020](ADR-020-command-naming-system.md), which names the commands.

## Context

The commands of `dot ai`, `dot ui`, `dot top` and `dot mcp` follow one
grammar. What lies around them did not: the program of `dot ai` was
`dot-ai-tui`, another program was called `dot-ai`, its state was in two
folders and its run log in a third place. Each part gets a repository of its
own from 0.2.583, and a repository copies the names it finds.

## Decision

A part is one word, its domain in `schemas/cli/domains.json`. Every other
name is made from that word, and none is chosen.

| What | Name | For `ai` |
|------|------|----------|
| Command | `dot <part>` | `dot ai` |
| In a text, a title or a menu | `dot <part>`, always small letters | `dot ai` |
| Repository, package, crate, formula | `dot-<part>` | `dot-ai` |
| Its program | `dot-<part>` | `dot-ai` |
| Another program of it | `dot-<part>-<noun>` | `dot-ai-gateway` |
| Library | `dot_<part>` | `dot_ai` |
| Variable | `DOT_<PART>_<NAME>` | `DOT_AI_GATEWAY_PORT` |
| Settings | `~/.config/dot/<part>.toml` | `~/.config/dot/ai.toml` |
| State and cache | `~/.local/state/dot/<part>/`, `~/.cache/dot/<part>/` | `~/.local/state/dot/ai/` |
| Error, schema | `dot.<part>.E0001`, `<part>/<name>.v1` | `dot.ai.E0001` |
| Manual page | `dot-<part>(1)` | `dot-ai(1)` |
| Version line | `dot-<part> <version>` | `dot-ai 0.2.583` |

- The word is singular, so `secret`, never `secrets`.
- A name says what a thing is for, not how it is made: no `-tui`, `-rs`,
  `-cli` or `-helper`. `cli` is the domain of the host.
- `DOT_<NAME>` without a part belongs to the host. `DOTFILES_<NAME>` belongs
  to the distro: the installer, the shells and the settings of chezmoi. A
  part has none there.
- Two repositories have no command, because other parts call them:
  `dot-policy` for `dot agent`, and `dot-sys` for `dot attest` and
  `dot doctor`. They are named as a part is, and no domain may take their
  word.
- `dotfiles` is the distro, and `.dotfiles` its name on the websites.
- The name of an AI session is a different thing: `CLA-dotfiles-review`
  (the standards, section 10).

An old name works for one family release and says the new one. State moves by
itself, and nothing is deleted.

## Enforcement

`tools/ci/check-part-names.py` reads the programs, the folders of source, the
variables of `docs/settings.toml`, the folders for state in the code, and the
texts. A name outside this table fails unless `schemas/cli/old-names.toml` has
it. An entry there fails when the version reaches its release, and when nothing
uses it any more, so the list only shrinks.

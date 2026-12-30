---
render_with_liquid: false
---

# Alias Deprecations

Old names that still work, or did until lately: what to type instead, and
the release that ends each one.

## Commands

These old words still run. The first use in a terminal prints the new command. From the release in the last column on, they run nothing and exit with status 127.

| Old command | Use instead | Remove In |
|-------------|-------------|-----------|
| `dot ai chat` | `dot ai start` | `v0.2.582` <!-- version-sync:keep --> |
| `dot ai serve` | `dot ai gateway serve` | `v0.2.582` <!-- version-sync:keep --> |
| `dot ai watch` | `dot ai status --watch` | `v0.2.582` <!-- version-sync:keep --> |
| `dot ai dashboard` | `dot ai` | `v0.2.582` <!-- version-sync:keep --> |
| `dot ai dash` | `dot ai` | `v0.2.582` <!-- version-sync:keep --> |
| `dot ai proxy` | `dot ai gateway serve` | `v0.2.582` <!-- version-sync:keep --> |
| `dot ai local` | `dot ai gateway serve` | `v0.2.582` <!-- version-sync:keep --> |
| `dot agent a2a-card` | `dot agent card show --a2a` | `v0.2.582` <!-- version-sync:keep --> |

## Shell aliases

This table mirrors `scripts/dot/data/alias-deprecations.tsv`, the record `dot shell alias show <alias>` reads to report an alias as deprecated.

| Alias | Replacement | Remove In | Note |
|-------|-------------|-----------|------|
| `dlogsf` | `dklf` | `v0.2.487` | Removed duplicate logs-follow alias. The alias itself is already gone from the alias sources; only the record remains. <!-- version-sync:keep --> |

No other shell alias is currently kept for backwards compatibility.

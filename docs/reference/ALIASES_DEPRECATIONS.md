---
render_with_liquid: false
---

# Alias Deprecations

Old names that worked until lately: what to type instead, and the release
that ended each one.

## Commands

These old words ended with the release in the last column. They run nothing, print the new command and exit with status 127. No other old word still runs.

| Old command | Use instead | Removed In |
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

This table mirrors `plugins/shell/data/alias-deprecations.tsv`, the record `dot shell alias show <alias>` reads to report an alias as deprecated.

| Alias | Replacement | Remove In | Note |
|-------|-------------|-----------|------|
| `dlogsf` | `dklf` | `v0.2.487` | Removed duplicate logs-follow alias. The alias itself is already gone from the alias sources; only the record remains. <!-- version-sync:keep --> |

No other shell alias is currently kept for backwards compatibility.

---
name: vibe-report
description: Show how delegate runs went (runs, failures, files changed, logged cost). Usage: /vibe-report [--days N]
license: MIT
user-invocable: true
allowed-tools:
  - bash
---

# /vibe-report

Run `dot ai cost show --runs`, with `--days N` when the arguments name a
period, and display the output verbatim.

| User says | Command |
|-----------|---------|
| "last 7 days", "7d" | `dot ai cost show --runs --days 7` |
| (nothing) | `dot ai cost show --runs` (the last 30 days) |

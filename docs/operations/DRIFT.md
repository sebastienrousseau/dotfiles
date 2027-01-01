---
render_with_liquid: false
---

# Drift Detection & Remediation

This page documents how this repo detects drift between the chezmoi
source-of-truth and what's actually deployed on a host, how to read
the report, and how to remediate. Managed under
[#875](https://github.com/sebastienrousseau/dotfiles/issues/875).

## What "drift" means here

Four distinct classes are tracked. The same `dot doctor drift show` command (and
the nightly CI workflow) surfaces all four.

| Class | Meaning | How to detect | Typical fix |
|---|---|---|---|
| **Managed drift** | A chezmoi-managed file's deployed copy differs from what a fresh `chezmoi apply` would produce. The standard case. | `chezmoi status`: a row whose first column is empty and whose second is `M`, `A`, `D` or `R`, or one with `M` in the first column alone, for a file that you changed to what an apply would write | Either update the source so apply is idempotent, or accept the deployed change and re-add. |
| **Untracked source** | The chezmoi source tree contains files git doesn't know about — usually in-progress local edits that haven't been committed. | `git -C <source-dir> ls-files --others --exclude-standard` | Commit, stash, or `.gitignore` the file. |
| **Orphan deployed** | A file that an older release installed, that this one does not, and that would still act: a command, or a file that a shell or an editor loads. | The lines of `defaults/.chezmoitemplates/dropped-files` whose file is in `$HOME` | An apply removes the ones that are still exactly as shipped, and saves them first. What is left was changed by you: delete it if you do not use it. |
| **Stale source** | You changed a deployed file since the last apply, and the next `chezmoi apply` would overwrite it. Reverse-drift trap. | `chezmoi status`: a row with both columns set (`MM`, `DA`). chezmoi compares contents; file times say nothing, since every deployed file is newer than its source. | Promote the deployed change into the source (`chezmoi re-add`) or let the apply overwrite it. |

## Reading the report

```bash
dot doctor drift show          # human-readable (uses the ui.sh formatting)
dot doctor drift show --json   # single JSON object — used by the nightly workflow
dot doctor drift show --diff   # also print `chezmoi diff` for managed drift
```

JSON shape:

```json
{
  "managed_drift": 0,
  "untracked_source": 0,
  "orphan_deployed": 0,
  "stale_source": 0,
  "total": 0
}
```

When chezmoi cannot compare the files (offline, or before `dot config
init`), `managed_drift`, `stale_source` and `total` are `null`, and the
report says "unknown".

Exit code: `0` if every class is clean; `1` if any drift is found or a
class is unknown; `2` if a prerequisite (chezmoi, git) is missing.

## How the nightly check works

`.github/workflows/drift-detection.yml` runs
`bash plugins/doctor/libexec/drift-dashboard.sh --json` (the script behind
`dot doctor drift show`) every day at 04:00 UTC, after it installed `main`
in a new home: right after an install nothing may differ. If `total != 0` it opens (or updates) a tracking issue
labelled `type:chore`, `drift` and `priority:medium` with the JSON
summary; the full `chezmoi diff` and `chezmoi status` are attached to
the run as the `drift-report-*` workflow artifact.

The workflow itself ignores the failing exit code (`|| true`) for the
dashboard step — the actionable signal is the issue, not a red CI
indicator.

The same workflow then runs `tools/ci/drill-day.sh` on Ubuntu and macOS:
install, new shell, doctor, add a file, sync, theme, tool, secret, update
dry run and rollback, with the real commands in the runner's own home. That
job does go red, at the first result that is not the expected one.

## Force a local drift check

```bash
dot doctor drift show            # default — what you'd run before opening a PR
dot doctor drift show --json | jq '.'   # for scripting / dashboards
```

To force a full re-comparison after a tool upgrade or a force-apply:

```bash
chezmoi apply --refresh-externals   # refetch external sources
dot doctor drift show                            # re-scan
```

## Historical incidents

### 2026-05-12 — `core.hooksPath` drift

The deployed `~/.gitconfig` contained a `hooksPath = ~/.git-templates/hooks`
line that wasn't in `defaults/modify_dot_gitconfig`. The line had been added
directly to the deployed file (manually, not via chezmoi), then sat
silently for weeks while the global `commit-msg` hook (at
`~/.config/git/hooks/commit-msg`) never fired — because `hooksPath`
was pointing at an empty directory. The result: every commit
authored on this machine silently shipped without the
`Assisted-by:` trailer mandated by `defaults/dot_claude/CLAUDE.md`.

Detection failure: no nightly drift check existed at the time.

Resolution: commit `f060683b` brought `hooksPath` into the chezmoi
template; this drift class is exactly what the new `stale_source`
signal catches going forward.

This incident is the canonical worked example for why the four-class
report exists rather than just `chezmoi status`.

## Configuration surface

| Variable | Default | Purpose |
|---|---|---|
| `DOTFILES_DRIFT_SHOW_DIFF` | `0` | When `1`, append `chezmoi diff` (without scripts, install and tests) to the report. Equivalent to `--diff`. |

## References

- `plugins/doctor/libexec/drift-dashboard.sh` — the dashboard itself.
- `.github/workflows/drift-detection.yml` — the nightly scanner.
- `tests/unit/diagnostics/test_drift_dashboard.sh` — JSON contract test.
- `dot doctor fix` / `dot doctor rollback` — drift remediation commands.
- Issue [#875](https://github.com/sebastienrousseau/dotfiles/issues/875).

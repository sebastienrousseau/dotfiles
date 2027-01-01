<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# dotfiles - Plan

Implementation Plan · Workstation Distro and Agent Governance

Scored on the public release v0.2.581: 8.0 for engineering, 8.4 for the repository, up from 6.2 and 7.3. The release fixed 137 faults; its users found new ones, and v0.2.582 fixes those.

This plan, version 9.7, tracks `sebastienrousseau/dotfiles` at v0.2.581 (#1581). The owner sees too many issues and quick fixes, and set the bar for v0.2.581 on 2026-12-29: no known issue left, and every line at 9 or above. On the same day the owner added three things to it: the terminal programs move from Go's Bubble Tea to the owner's Rust library petitcarnets, `dot ai` works like T3 Code with every provider, and the release is fast, easy to use and at the latest standards. Section 5 states the rule, what the audit found, and what "100%" means from now on.

**Status** Accepted · **As of** 2026-12-31 (v0.2.581, #1581) · **Baseline** v0.2.581 · **Owner** Sebastien Rousseau · **Next review** 2027-01-14 · **Plan version** 9.7

**6.2** engineering average and **7.3** Repository Standard average, scored 2026-12-29 after the audit (7.4 and 7.9 before it, on the same day)

**12** of 182 commands have a Lean theorem about what they do; the others only about being reached. **98.31%** of the shell lines that are counted run in behaviour tests, and about 7,195 shell lines are not counted

**205 s** from a fresh Mac to a working shell, **187 s** on Ubuntu; the drill fails above 300 s

## Engineering Scorecard, Today Against 10

Architecture and Features

6

Performance and Resources

6

Security and Supply Chain

6

Verification and Reliability

7

Product, DX and Observability

6

Average

6.2

Solid: score on `main`. Scored by Claude on 2026-12-29 at the owner's request to be stricter; the owner has not checked the new scores yet. *Hatched*: the gap to 10, listed per category in section 5.

[1. Status](#1-status) · [2. Decisions](#2-decisions) · [3. Snapshot](#3-snapshot) · [4. Commercial Lens](#4-commercial-lens) · [5. Scored Audit](#5-scored-audit) · [6. Findings](#6-findings) · [7. The Plan](#7-the-plan) · [8. Risks and Trade-offs](#8-risks-and-trade-offs) · [9. Not to Build](#9-not-to-build) · [10. Definition of Done](#10-definition-of-done) · [11. Method and Evidence](#11-method-and-evidence) · [12. Family Members](#12-family-members) · [13. Sources](#13-sources) · [14. Plan History](#14-plan-history) · [15. Night Plan](#15-night-plan-2026-12-29-to-2026-12-30)

## 1. Status

### Status on 2026-12-30

v0.2.581 (#1581) is public since 12:07 GMT: 44 files, and every one of them verifies (`tools/release/verify-release.sh v0.2.581`). `main` passed 250 checks at the merge, none failed. The first setup passed on both systems from the release itself (`drill-newcomer.yml`). The nights of planted faults and of the search for flaky tests count from this release; the first is the next one. The scores in section 5 are of this release. v0.2.582 is the draft #1586; its gate is the scorecard of `dot ai` (P1.53), of which six of ten rows have their 9.

### Status on 2026-12-29

v0.2.580 (#1579) shipped on 2026-12-29: agents run in a sandbox unless told otherwise, `SHA256SUMS` lists every file, the first setup is part of Merge Gate, and each fault the nights had found has a test. The same day four audits went through what the release does on upgraded machines, in terminals, in its documents and in its tests. A Mac with the new release showed one more fault at once: Claude Code could run no command in the sandbox, and Codex could not connect. The fix for that is written and was tried on that Mac with both agents.


### The Release Branch on 2026-12-30

These numbers are from `feat/v0.2.581`, not from a release, so no score has moved. The table after this one is v0.2.580.

| Measure | v0.2.580 | v0.2.581, Branch | How It Was Measured |
| --- | --- | --- | --- |
| Faults known from the audit | 137 open | 137 fixed; all but one tried again as they were found (`install.sh` run twice on one machine) | The table of task N7 (section 15) |
| Shell lines run by a test | 98.31% of 26,337 | 28,780 of 28,782 in one run of all 1,121 test files; the last two have had tests since. No line is left out of the count | The coverage lane, run locally, 2026-12-30 |
| Python and Rust lines | About 84%, none | 12,389 of 12,389; all lines of both Rust programs | The same day, locally |
| Go lines | 82.0% | All but nine entries of `core/`, listed with their reason: they run on another system only | The same day, locally |
| Features with a proof | 999, by 101 theorems | 1,010, by 307 theorems. Every command that changes something has one of its own | `proofs/FEATURES.tsv`, `proofs/OPEN.txt` |
| Contracts proved by Anneal | None | 42 of 42; 52 of 52 planted faults noticed. A report, not a condition for a merge | `tools/ci/anneal.sh` |
| Commands with a speed limit | None | Every command, on both systems | `dot-cli-bench` |
| Shell files on a nightly schedule of planted faults | 30% of the places for a fault | All of them | `tools/ci/mutation-schedule.py --check` |
| Terminal programs | Go | Rust, on petitcarnets | `defaults/dot_local/share/dot-ai`, `dot-ui` |

### The Facts of v0.2.580

| Measure | Value | How It Was Measured |
| --- | --- | --- |
| Release | v0.2.580, `dotfiles 0.2.580`, 44 assets, immutable; every file verifies | `tools/release/verify-release.sh v0.2.580`, 2026-12-29 |
| Default branch CI | Green at the merge of v0.2.580: 231 passed, 53 skipped | Check runs of `b0d1ed84`, 2026-12-29 |
| Open alerts, issues | 0 Dependabot, 0 code scanning, 0 secret scanning, 0 issues | `gh api .../<kind>/alerts?state=open`, `gh issue list`, 2026-12-29 |
| Required checks | 47; the five Doc Drift jobs are among them, and Merge Gate waits for the first setup too | Branch protection API; `ci-enforced.yml`, 2026-12-29 |
| OpenSSF Scorecard | 8.3: Code-Review 0, Contributors 0, Branch-Protection 3, CII-Best-Practices 5, SAST 9, Pinned-Dependencies 9, others 10 | `api.securityscorecards.dev`, 2026-12-29T13:55Z |
| OpenSSF Best Practices | Passing 100%, silver 98%, gold 35% | bestpractices.dev, project 12840, 2026-12-28 |
| Fresh machine to working shell | macOS 205 s, Ubuntu 187 s (macOS up to 258 s in earlier runs that day); 300 s is the limit | `drill-newcomer.yml` at `a8081c2c`, 2026-12-28 |
| First prompt, command lag, `dot --version` | macOS 39.1 ms, 0.3 ms, 6.8 ms; Ubuntu 17.9 ms, 1.8 ms, 1.2 ms (limits 50, 10, 10) | `perf-baseline.yml` at `e90595d2`, 30 runs each, 2026-12-28 |
| Line coverage | Shell 98.31% of 26,337 lines (limit 98%); about 7,195 more shell lines are outside the count. Go core 82.0%, Python about 84%, both without a limit | `coverage.yml`; audit D, 2026-12-29 |
| Nightly core mutation score | 91.7%: 110 of 120 noticed, ten open. Each night looks at another part of 737 | `mutation-nightly.yml` run 52441413969, 2026-12-29 |
| Mutation score per plugin | Twelve plugins, from 90.0% (`system`) to 100% (`mcp`, `session`, `tool`); 21 faults open | The same run |
| Mutants in this release's changes | 661 of 668 killed (99.0%) over 49 files; the commands added after that, measured in two runs: 95.4% and 91.2% | `tools/ci/mutation-test.py --base origin/main`, 2026-12-28 |
| Flake detector | The run of 2026-12-29 at `33af252b` was red, so the count of nights starts again | `flake-detector.yml` run 52479595723, 2026-12-29 |
| Baselines | Source-grep 0, complexity 0 in shell, Go and Python | `tools/ci/*baseline*.txt`, 2026-12-28 |
| Development container | 3 min 08 s on ARM. On Intel 5 min 54 s, then under the limit of 5 min on a second try: one package list of 20 MB arrives slowly from some of Ubuntu's servers, and from GitHub's own mirror as often | `devcontainer-prebuild.yml` run 52490382981, 2026-12-29 |
| Lean | 999 of 999 features are covered by 101 theorems, 58 of them about a decision of their own and 941 about being routed, parsed, refused or set correctly. Of the 182 commands, 12 have a theorem about what they do | `proofs/`, job Proofs; `proofs/FEATURES.tsv`, 2026-12-29 |
| Night sync over HTTPS on a Mac | 54 repositories, 0 errors; 28 errors over SSH before. Not yet seen while the Mac is locked | `corralctl-sync` started by launchd on the owner's Mac, 2026-12-29 |
| Faults known from the audit | 137: 20 high, 75 medium, 42 low | Audits A to D of v0.2.580, 2026-12-29 |
| Stars, forks | 88, 16 | `gh api repos/sebastienrousseau/dotfiles`, 2026-12-29 |

| Open Item | State | Who Can Move It |
| --- | --- | --- |
| P1.24, P1.25 Distribution submissions and the Repology badge | Next | Decided on 2026-12-29: the package is prepared for two distributions; the owner submits it |
| P2.1 Shared `.github` repository | Partial | Public since 2026-12-29, with the community files, the issue forms and the pull request template. Shared workflows and the Renovate preset are open |
| P1.32 No fault unnoticed in core | Partial | Each fault found up to v0.2.580 has a test. 70% of the places where one can be planted were in files that no schedule tried; v0.2.581 has them all on one. Then seven nights of `mutation-nightly.yml` |
| P2.7 Docs site per domain | Partial | The owner: it needs the organisation's repository (P2.1). |
| P2.17 Sandbox for agents | Partial | On by default since v0.2.580. On a Mac, Claude Code runs no command in it and Codex does not connect: `--no-sandbox` until v0.2.581 |
| `dot secret provider set` | Open | The owner: the AI policy on this machine refused to let an agent write it |
| P1.42 Scorecard above 8.6 | Partial | A second maintainer, for Code-Review, Contributors and Branch-Protection |
| P2.8, P2.9, P2.10, P2.22 `dot top` | Partial, Open | The whole plan is to be in 0.2.585, in Go (the owner, 2026-12-31). On Linux and macOS the live view, process control, the use by agent, the health of prompt caches, recordings that can be shown again, reports, budgets and alerts are built, and on Linux the sensors with AMD, Intel and NVIDIA cards; on macOS the load of the graphics card. Intel and NVIDIA are tested on recorded values only: there is no such card to test on. Temperatures and power on macOS are left out, because they need root or an interface that Apple does not document. Left are the end of the 24 h soak (CI runs two minutes of it on both systems) and a signed release. The budget is checked on macOS too: 0.39% of a core and 10.8 MiB in CI, 2026-12-31. Cache health covers Claude Code, Codex and Gemini CLI, the tools whose sessions report to `dot` |
| P2.11, P2.12 Extraction into repositories | Open | Decision D42: `dot-ai`, `dot-ui`, `dot-mcp` and `dot-policy` in v0.2.583. Decision D43: the other parts in v0.2.584 and v0.2.585 |
| P2.13 The final split | Open | Decision D43: v0.2.585 |

v0.2.580 is out for the whole family: `dotfiles`, `dot-top`, `dotfiles.github.io` and dotfiles.io are at one version (`check-family.py`, 2026-12-29).

**Next:** v0.2.581, which fixes 136 of the 137 faults, gives each decision but three its proof, and counts every line. It also holds P1.49 to P1.52: the new `dot ai`, `dot-ui` in Rust, a speed budget for each command, and the names the standards ask for. Nothing else goes in.

**What v0.2.581 cannot reach by itself.** A score of 9 needs its check to have passed on a public release (section 5). Four lines need time or other people after the tag: Verification needs seven mutation nights and 50 runs without a flake; Product and C5 need two distributions to accept the package, which the owner submits, and two releases without a fault; C7 needs signing in our own reusable workflow; C8 needs the `.github` repository (P2.1).

### Status on 2026-12-18

v0.2.571 shipped on 2026-12-18 (35 assets, including signed Go helpers for darwin and linux on amd64 and arm64). The AUR (`dot-cli-git` 0.2.571-1), Homebrew and Scoop channels were published by their release workflows. v0.2.572 (2026-12-19) ships the AI-link, font-prompt and gitconfig fixes, the Goose hash re-pin and the standards 0.0.24 copies (#1538), the strict rpmlint gate (F91, #1539), the fastest-of-N cold-start bench (#1540) and the `standards-sync` pin at 0.0.25. v0.2.573 (2026-12-20) ships corralctl 0.0.67 (#1542) and agent hooks wired to the stable `~/.local/bin/dot` launcher, which survive a mise upgrade (#1543). v0.2.574 (2026-12-27) ships the Perplexity CLI and the standards 0.0.26 copies (#1554), the system-directory guard in `dot-policy` (#1551), the `Adwaita-Tray` icons and readable bar (#1552, #1553), a shell startup gate that compares two versions on one runner (#1556), corralctl 0.0.68 (#1556) and draft 0.0.62 (#1559). v0.2.575 (2026-12-28) ships an `install.sh` that applies the release mise installed and replaces a chezmoi older than 2.75.0 (#1560). v0.2.576 (2026-12-28) ships the prompt that survives a mise prune (#1566), organisations in the nightly sync (#1570), agent hooks that repair themselves and releases whose files are all attached before they are published. The nightly Release Notes Audit was red on `main` on 2026-12-16, 2026-12-17 and 2026-12-18 (F90): v0.2.568 and v0.2.569 lacked Highlights, What's Changed and the Full Changelog line, which `--fix` cannot add, and v0.2.571's Checksums block missed four assets uploaded after the notes were written. All three were rewritten on 2026-12-18; `check-release-notes.py` passes on the latest five, and run 50329026231 on `main` is green. The Repository Standard was re-scored against REPO-STANDARD's checklists. Its average rises from 7.1 to 8.5, with no category below 8.

| Measure | Value | How It Was Measured |
| --- | --- | --- |
| Release | v0.2.571, `dotfiles 0.2.571`, 35 assets; notes pass | `gh release view v0.2.571 --json assets`; `python3 tools/ci/check-release-notes.py v0.2.571`, 2026-12-18 |
| Default branch CI | 29 of the last 30 runs green; the one red run was the release notes audit (F90). Fixed, and run 50329026231 is green | `gh run list --branch main -L 30`, 2026-12-18 |
| Open alerts, issues, PRs | 0 Dependabot, 0 code scanning, 0 secret scanning, 0 issues; 1 PR (#1538, the release PR) | `gh api .../<kind>/alerts?state=open`, `gh issue list`, `gh pr list`, 2026-12-18 |
| OpenSSF Scorecard | 8.3 (2026-12-18T08:58Z): Code-Review 0, Contributors 0, Branch-Protection 3, CII-Best-Practices 5, SAST 9, Pinned-Dependencies 9, others 10 | `api.securityscorecards.dev`, 2026-12-18 |
| OpenSSF Best Practices | Project 12840, passing | `bestpractices.dev/projects.json`, 2026-12-18 |
| Nightly core mutation score | 97.5% (117 killed, 3 survived: `bin/dot:108`, `plugins/secret/libexec/secrets.sh:55`, `scripts/ops/rollback.sh:117`) | `mutation-nightly.yml` run 50216629236, 2026-12-18 |
| Baselines | Source-grep 0; complexity 121 shell, 98 Go, 13 Python; 333 `cov_exercise_` files | `tools/ci/*baseline*.txt`; `git grep -l cov_exercise_ -- tests`, 2026-12-18 |
| README | 367 lines; template passes | `wc -l README.md`; `tests/unit/ci/test_check_readme_template.sh`, 2026-12-18 |
| Portfolio audit | 21 of 24 static signals (88%). C5.L2 and C7.L2 fail because the tool reads only root-level lockfiles and Repology text; C6.L3 fails on feature powerset | `code-portfolio-compliance/tools/audit_compliance.py --roots dotfiles`, 2026-12-18 |
| Immutable Releases | On since v0.2.576 | `gh api repos/sebastienrousseau/dotfiles/immutable-releases`, 2026-12-28 |
| Stars, forks | 85, 16 | `gh api repos/sebastienrousseau/dotfiles`, 2026-12-18 |

### Status on 2026-12-10

The v0.2.567 family release shipped on 2026-12-09 in lockstep (ADR-021): dotfiles 0.2.567 (22:07Z, 26 assets), dot-top 0.2.567 (22:24Z, 14 assets) and dotfiles.github.io 0.2.567 (22:40Z, 3 assets), each from a signed tag on its merge commit, and dotfiles.io serves the v0.2.567 installer and its SHA-256. P0.5 is Done: #1502 merged as `a8aa1290` with the Nushell start fix, the `ci.yml` path filter fix (F84), the identity-preserving re-init, the README template and demo, and fixes for the runner images of 2026-12-07 (F86). All 23 workflow runs on `main` at `a8aa1290` passed; every release workflow passed, Drill A1 on macOS after a rerun (F87). F47 recurred twice more (#1508 merged to `main` during #1502; #1509 targets `main`), so P0.6 is the first task of 0.2.568. The squash merge of #1502 repeated the owner's sign-off 12 times (F88). Scores are not re-measured; the nightly mutation score is unchanged at 91.7% with the same 10 survivors. Next: P0.6 and P0.7, then M4 with P1.10.

| Measure | Value | How It Was Measured |
| --- | --- | --- |
| Release | v0.2.567, 2026-12-09T22:07:26Z, titled `dotfiles 0.2.567`, 26 assets; notes pass `check-release-notes.py` | `gh release view v0.2.567 --json publishedAt,name,assets`; `python3 tools/ci/check-release-notes.py v0.2.567`, 2026-12-10 |
| Default branch CI | Green at `a8aa1290` (#1502): all 23 workflow runs; nightly Mutation and Release Notes Audit green on 2026-12-10 | `gh run list --branch main --limit 40`, 2026-12-10 |
| Open alerts | 0 Dependabot, 0 code scanning, 0 secret scanning | `gh api "repos/sebastienrousseau/dotfiles/<kind>/alerts?state=open" --jq length`, 2026-12-10 |
| Open issues and PRs | 0 and 1: #1509 (draft house style), a topic PR to `main` (F47) | `gh issue list`, `gh pr list`, 2026-12-10 |
| OpenSSF Scorecard | 8.3 (v5.7.0, 2026-12-09T13:23:04Z): Code-Review 0, Contributors 0, Branch-Protection 3, CII-Best-Practices 5, SAST 9, Pinned-Dependencies 9, the other twelve 10 (Signed-Releases now 10) | `curl -s https://api.securityscorecards.dev/projects/github.com/sebastienrousseau/dotfiles`, 2026-12-09 |
| Coverage | Floors 98% (full lane) and 96% (behavioural lane); not re-measured | `coverage.yml` floors, carried over from 2026-11-29 |
| Nightly core mutation score | 91.7% (110 killed, 10 survived, the same lines as F1) at a 90% floor | `mutation-nightly.yml` run 48464757270, 2026-12-10 |
| Required checks | 42 contexts on `main` | `gh api repos/sebastienrousseau/dotfiles/branches/main/protection --jq '.required_status_checks.contexts'`, 2026-12-09 |
| Release notes audit | Green 2026-12-08 to 2026-12-10; every release checked ends with Checksums, then Full Changelog | `gh run list -w release-notes-audit.yml`; `gh release view <tag> --json body`, 2026-12-10 |
| `Perf / Baseline`, Drill A1 | 12 of the last 12 green (2026-12-09); Drill A1 on v0.2.567: Ubuntu green, macOS green on rerun after the installer upload outlasted its 5-minute wait (F87) | `gh run list -w perf-baseline.yml -L 12`; `gh run view 48416732722`, 2026-12-10 |
| Stars, forks | 85, 16 | `gh api repos/sebastienrousseau/dotfiles`, 2026-12-09 |

| Item | State | Evidence | What Is Left |
| --- | --- | --- | --- |
| P0.1 Hygiene gate for the family (WP-H1) | Done | dot-top #9 merged; dot-top 0 open PRs on 2026-12-09 | Nothing |
| P0.2 Post-publish audit, automated (WP-L4.6) | Done | v0.2.566 (#1500); `release-notes-audit.yml` green 2026-12-08, 2026-12-09 | Nothing |
| P0.3 Signed tags checked at release (WP-L4.8) | Done | v0.2.562: `tools/ci/verify-release-tag.sh`, `verify-tag-signature.yml` | Nothing |
| P0.4 Stop discarding suite failures (WP-Q6.11) | Done | v0.2.562 (F7); v0.2.566 one `full-suite` leg (F80) | Nothing |
| P0.5 Release v0.2.567 | Done | #1502 merged as `a8aa1290`; signed tags and releases for dotfiles, dot-top (#14) and dotfiles.github.io (#71) on 2026-12-09; F82, F84, F86 fixed | Nothing |
| P0.6 Branch and release rules enforced (WP-G8.6) | Done | v0.2.570 (#1518): `tools/ci/check-release-funnel.py` wired into Compliance Guard; #1509 and #1521–#1527 folded into release branches | Nothing |
| P0.7 Plan at the `dotfiles - Plan` standard (WP-D1) | Done | v0.2.570 (#1518): `docs/IMPLEMENTATION-PLAN.md` at 14-section standard, enforced by `tools/ci/check-implementation-plan.py` | Nothing |
| P0.8 `dot ai` refuses an unknown verb | Done | v0.2.570 (#1518): `_ai_refuse_near_verb` + `tests/regression/test_ai_unknown_verb.sh` | Nothing |
| P1.1 to P1.7 (M3: WP-B3.1, B3.2, B3.4, B3.5, B3.6, I1, V1) | Done | v0.2.562 (#1489) | Nothing |
| P1.9, P1.10, P1.14, P1.17–P1.20, P1.23, P1.28, P1.32–P1.34, P1.37–P1.38, P1.43–P1.44, P1.47, P2.5 | Done | v0.2.570 (`adc93aff`, 10/10 release workflows, 26 signed assets, 90% PR mutation gate) | Nothing |
| P1.22, P1.29 (ratchet 48→40), P1.35 (ratchet 170→149), P1.36, P1.39, P1.40, P2.5 (D22 retention) | Done | `main` (#1529–#1531): reproducible-archive CI gate, -21 complex units, -8 source-grep test files, property/metamorphic tests, generated `docs/reference/API.md`, 4 competitor migration guides, 14d/90d log retention in `log-rotate.sh` | Nothing |
| D1/D2/D4, P1.8, P1.11, P1.16, P1.26, P1.27, P1.45, P1.46, P2.2, P2.18, P2.19, P2.20 | Done | `main` (#1532, `e8ec1077`): decisions D1/D2/D4 closed; Fedora/Arch toolchain updated; pre-built Cosign/SLSA Go helpers (`build-go-helpers.sh`, `install-go-helper.sh`); zero-dep Rust policy + OSV lockfile scanner + zsh/devcontainer SLO benches; `dot cli new`, MCP drift auditor, WCAG 2.2 contrast checker, transactional apply generations | Nothing |
| P1.29 (ratchet 40→31), P1.35 (ratchet 149→139), P2.14, P2.15, P2.17 | Done | `main` (#1533, `d97212d5`): -9 source-grep test files converted to behavioural checks, -10 complex shell units refactored, OTel GenAI JSONL span exporter (`export-otel-genai.py`), egress isolation checker (`check-egress-isolation.sh`), sandboxed agent policy & runner (`lib/dot/agent-sandbox.sh`) | Nothing |
| P1.29 (ratchet 31→21), P1.35 (ratchet 139→130) | Done | `main` (#1534, `e539add1`): -10 more source-grep test files (down 56% from 48→21), -9 more complex shell units refactored (down 40 units from 170→130) | Nothing |
| P1.29 (0/0 Done), P1.35 (ratchet 130→121), P2.3, P2.6, P2.21, Scorecard 8.6 | Done | `feat/v0.2.571` (#1535): source-grep baseline emptied (`48→0`), -9 more complex units (`170→121`), family release driver (`family-release.sh`), numbered migrations (`lib/dot/migrations.sh`), signed Fleet posture (`fleet-posture.py`), Section 7 & Scorecard refreshed to 8.6 (all categories >= 8) | Merge `feat/v0.2.571` |
| Remaining P1 & P2 items | Open or Blocked | section 7; external owner actions (P1.13, P1.24–P1.25, P1.41) and multi-repo extraction deferred post-M6 (D4: P2.11–P2.13) | See each item |

**Next, as of 2026-12-10:** v0.2.568. The next dotfiles session opens `feat/v0.2.568` from `origin/main` (`a8aa1290` or later) and does, in order: the `dot ai` unknown-verb refusal (P0.8, a test seen to fail first); the release-funnel check (P0.6), with #1509 folded into the branch; commit this plan (P0.7); then open M4 with P1.10 (Keep a Changelog). One release PR for all of it; commits are signed and signed off, so hand them to the owner as a script.

### Release Record: v0.2.567 (2026-12-09)

| Member | Merge | Tag and Release | Checked |
| --- | --- | --- | --- |
| dotfiles | #1502 as `a8aa1290` | Signed `v0.2.567`; 26 assets | `verify-release-tag.sh` passed; Verify Tag Signature, the 9 release workflows and 23 `main` runs green; notes audit passes |
| dot-top | #14 as `e200d94e` | Signed `v0.2.567`; 14 assets | Release workflow green; the 12 files in the signed `SHA256SUMS` match the notes |
| dotfiles.github.io | #71 as `f6066f50` | Signed `v0.2.567`; 3 assets, built from the tag | Snippet installer passes its SHA-256 check; SBOM names `dotfiles.io@0.2.567`; dotfiles.io deployed |

PR #1502's branch, for reference (squashed into `a8aa1290`; every commit signed and signed off):

| Commit | What It Did |
| --- | --- |
| Merge of `origin/main` | Brought in #1503, #1505, #1506 |
| `1c7d1b55` `docs(readme)` | README to README-TEMPLATE; sections moved to `docs/ECOSYSTEM.md`, `DEVELOPMENT.md` and new `docs/ASSURANCE.md`; new `docs/COMPARISON.md`, `BENCHMARKS.md`, `POLICIES.md`; `.github/demo.tape` and `make demo`; Version badge dropped, with `verify-release-versions` and three tests updated |
| `60c85be4` `test(docs)` | Allows the POLICIES file name in the all-caps check |
| `2e052e9a` `chore(release): v0.2.567` | Every version surface and the CHANGELOG section. `verify-release-versions --fix` also renames the previous CHANGELOG heading; that rename was reverted |
| `a3b96cb3` `test(regression)` | Adds the `Regression for: d081ad73` header, fixing F82 |
| `7c4c08f6` `fix(ci)` | Survives the 2026-12-07 runner images: on windows-2025 Git Bash has no `unzip`, so `install-chezmoi-verified.sh` falls back to Windows' `tar.exe`; on ubuntu-26.04 apt cannot locate `minisign`, so `install-tools.sh` falls back to minisign 0.12's release, pinned by SHA-256 and taken by member path |
| `1f1a669d` `test(ci)` | Kills the four mutants Test / Mutation found in that fix (one was a dead `read ... \|\| return 1`) |
| `eeabdbde` merge of `origin/main` | Brought in #1508, merged to `main` while #1502 was open (F47 again) |

The README demo is served from `https://cloudcdn.pro/dotfiles/v2/images/demo-0.2.567.gif` (cloudcdn.pro #272). The runner-image fallbacks (F86) are proven by tests that reproduced both errors; the CI runs that passed landed on the older images. Local clean-up on 2026-12-10: scratch worktrees removed, both checkouts on `main`, merged local branches deleted after a check that each was merged, squash-merged or superseded on `main`.

### Earlier Status

- 2026-12-09 (plan 5, at `d4a77537`): v0.2.566 current; plan rewritten to the standard; #1502 red on Pre-Commit (F82), #1504 on DCO; F47 recurred with #1505.
- 2026-12-07 (plan 4.5, at `cc005844`): M3 shipped in v0.2.562; v0.2.563 to v0.2.565 maintenance; D3 settled by dot-top v0.2.565; F29 recurred and F81 found; WP-L4.6 and the F80 fix on #1500.
- 2026-12-02 (plan 4.1 to 4.4, at `58688eb2`): v0.2.557 to v0.2.561 (SSH, Secretive keys, hermetic tests, branding retired); WP-H1 done; M3 built on #1489 while GitHub Actions was down; F69 to F79.
- 2026-11-29 (plan 4, at `d081ad73`, v0.2.556): waves 1 and 2 released; wave 3 next on `feat/v0.2.557`.
- 2026-11-25 (plan 3, at `8b8bccb5`, v0.2.553): REPO-STANDARD re-scored at 7.1; wave 1 released as v0.2.554 (26 assets).
- 2026-11-07 (herdr plan, at `6eb23772`): `dot ai` plan against herdr; hook measured at 203 to 302 ms per event.
- 2026-10-18 (ecosystem plan v3, dot-top plan v1, ecosystem research): 21 decisions taken.
- 2026-10-02 (plan 2, at `e49385a5`): status update.
- 2026-09-23 (plan 2): audit, mutation evidence, ecosystem target; REPO-STANDARD average 6.5.
- 2026-08-30: branch audit of `feat/v0.2.520` (17 findings, 3 critical).

## 2. Decisions

### Open

None — D1, D2, and D4 were decided on 2026-12-15 and moved to `Made` below.

### Made

| ID | Decision | Date | Effect on the Plan |
| --- | --- | --- | --- |
| D1 | Strictly FOSS — no paid tier or hosted control plane (option A) | 2026-12-15 | Reaffirms D11 and CRA non-commercial position; keeps P2.14 local-first |
| D2 | PowerShell floor locked at 7.5+ (option A) | 2026-12-15 | Matches D21, `AGENTS.md`, and `docs/MINIMUM-TOOLCHAIN.md`; unblocks P1.8 |
| D4 | Stay single repository until M6 completes; defer multi-repo extraction (option C/defer) | 2026-12-15 | Keeps M7–M8 focused on single-repo quality; P2.11–P2.13 deferred until post-M6 |
| D3 | `dot-top` releases at the family version (option A, ADR-021) | 2026-12-07 | dot-top v0.2.565 was its first release, v0.2.566 its latest; F50's `feat/v0.0.1` concern closed |
| D10 | Separate repos, one job each: repo `dot-X` provides `dot X` | 2026-09-23, reaffirmed 2026-10-18 | Adds M7 to M9 (P2.1 to P2.13) |
| D11 | Strictly FOSS, no telemetry, no paid tier; CRA non-commercial position | 2026-09-23 | Pillars 4 and 5 measured by adoption and trust; reopened as D1 |
| D12 | Plugin plus typed components; distro keeps the name `dotfiles`; one `dot-doctor`; AI "fleet" renamed "roster" | 2026-09-23 | Shapes the family table |
| D13 | One shared family version, released in sync (ADR-021); weekly family release on Fridays, security fixes any day | 2026-10-18 | Requires P2.3 before extraction |
| D14 | Go for the host, dot-top, dot-mcp and dot-ui; Rust only in dot-attest; no cgo, purego on macOS (ADR-022) | 2026-10-18 | dot-top gate fixed in Go |
| D15 | Naming v3: host `dot-cli`, 17 one-word singular domains, 37 approved verbs, GNU flags `-V` and `-v` (ADR-020); `send` and `wait` added (ADR-024, 2026-11-08) | 2026-10-18 | Older names `dot`, `dot-secrets`, `dot plugin` read `dot-cli`, `dot-secret`, `dot cli` |
| D16 | GitHub owner is the personal account `sebastienrousseau` (ADR-023) | 2026-10-18 | Signer identities pin to it in P1.17 |
| D17 | Agent hook events are received by the host: `dot cli hook` | 2026-10-18 | Built in v0.2.542 |
| D18 | dot-top starts in parallel; keys 1 to 6 toggle boxes; 20 MiB memory budget; `RUSAGE_INFO_V6` energy; periodic full frames in recordings | 2026-10-18 | P2.8 to P2.10 |
| D19 | One update path, `dot system update`; topgrade and the `update` script removed | 2026-10-18 | Done in N0 |
| D20 | Standards: SPDX, POSIX, ISO 8601 conform; OpenChain 5230 and 18974 self-certified; ISO 27001 and SOC 2 "designed to align with, not certified" | 2026-10-18 | P2.4 |
| D21 | Platforms: tier 1 macOS and Linux (Ubuntu LTS, Debian, Fedora, Arch); tier 2 WSL2 and Windows with PowerShell 7.5+; tier 3 nushell | 2026-10-18 | P1.28, P1.8 |
| D22 | Retention: recordings 14 days, cost and audit logs 90 days, dot logs 30 days; metadata only, local only | 2026-10-18 | P2.5 |
| D23 | Deprecated command names work for one family release, then exit 127 with a hint | 2026-10-18 | Applies to every rename |
| D24 | One maintainer: Scorecard Code-Review, Contributors and Branch-Protection stay at their ceiling (about 8.6 overall) | 2026-11-25 | Section 5 ceilings |
| D25 | Licence headers are Apache-2.0 OR MIT, holder Sebastien Rousseau | 2026-11-25 | WP-S7.1 done in v0.2.554 |
| D26 | AI policy is enforced at each agent's pre-tool hook (ADR-025) | 2026-11-09 | herdr plan P1.1 done |
| D27 | The local gateway runs its engine on an Anthropic API key by default (ADR-012 update, v0.2.548) | 2026-11-20 | Retires the "keyless gateway" claim (F66) |
| D28 | Macs log in and sign with a Secretive (Secure Enclave) key, Touch ID per use; the CachyOS PC uses two FIDO2 keys; each Mac's file key stays as a fallback | 2026-11-29 | v0.2.558; old GitHub login key and 7 GPG keys removed |
| D29 | Release tags may be signed with either Mac's Secretive key; every such key in `allowed_signers` must also be a release signer | 2026-12-01 | v0.2.559; F69 extends the check to every key (P0.3) |
| D30 | SSH key exchange removes the weak families from each OpenSSH's defaults instead of naming algorithms | 2026-11-29 | v0.2.557 |
| D31 | Commits and PRs carry no branding; `Assisted-by: <agent>:<model>` only in the owner's own repositories; `Signed-off-by` names only the owner | 2026-12-02 | v0.2.561; "Verify PR description signature" dropped from required checks |
| D32 | `~/Drop` and `~/Safe` are iCloud link candidates again (was D5, option A) | 2026-12-02 | Completes P1.6 (WP-I1); fixes F9 |
| D33 | The terminal programs `dot-ui` and `dot-ai-tui` are Rust, on the owner's library petitcarnets; `dot-mcp`, `dot-policy` and `core` stay Go (ADR-026, replaces that part of D14) | 2026-12-29 | P1.49, P1.50. Rust is more likely to be on a machine than Go, and the release carries built programs for both |
| D34 | `dot ai` is a list of threads, a conversation and one box, for every provider alike; it follows T3 Code's layout and behaviour, never its name or logo | 2026-12-29 | P1.49; `dot ai` stays its own program, so P2.9 no longer removes it |
| D35 | A new thread starts supervised: the agent asks before it runs a command or changes a file. Full access is chosen each time | 2026-12-29 | P1.49 |
| D36 | Every release follows the latest release of the owner's standards | 2026-12-29 | P1.52; v0.0.31 for v0.2.581 |
| D37 | `dot ai` moves to a repository of its own, `dot-ai`, one version after its redesign; until then it is a part of the dotfiles that can be switched off (changes D4 for this plugin only) | 2026-12-30 | P1.53 in v0.2.582, then P2.12 for dot-ai |
| D38 | `dot ai` takes Claude Code's commands and keys, the same for every AI CLI, and translates them where a CLI has its own | 2026-12-30 | P1.53 |
| D39 | Agents run in tmux and go on when the window closes. A phone reaches them over SSH in the same screen, and through an AI's own remote session where it has one | 2026-12-30 | P1.53 |
| D40 | SSH uses post-quantum key exchange only; a server without it is refused unless it is named as an exception | 2026-12-30 | `defaults/private_dot_ssh/private_config.tmpl` |
| D41 | The phone waits for a later release: `/phone`, SSH for it and an AI's own remote session leave v0.2.582 untried, and are kept on the branch `feat/dot-ai-phone` (changes D39) | 2026-12-30 | P1.53 |
| D42 | Four programs move to public repositories of their own in v0.2.583: `dot-ai`, `dot-ui`, `dot-mcp` and `dot-policy`, with their history, tests and signed releases. The dotfiles install a fixed version of each, and the family of three releases as seven (changes D4 for these four, and carries out D37) | 2026-12-31 | P2.11, P2.12 |
| D43 | v0.2.585 is the release that Beonux 0.0.1 ships. In it every part has a public repository of its own, one for each part, and the rest is `dot` and `dotfiles` (ends D4) | 2026-12-31 | P2.11 to P2.13; the family grows to 19 repositories |
| D44 | The package is prepared for Nixpkgs, Fedora, Debian, CachyOS and Alpine; Raspberry Pi OS builds on Debian, and no way to submit there directly was found. The owner reads and submits each one | 2026-12-31 | P1.24 |
| D45 | A session is named `CODE-repository`, or `CODE-repository-role` for a second one: three capitals for the AI tool or `MASTER` for the owner, the repository in at most 10 characters, and one of 22 roles; at most 24 characters in all. What changes is kept in tmux options | 2026-12-31 | P1.55; section 10.1 of the standards |
| D46 | `dot top` gets the whole plan (P2.8 to P2.10, and P2.22 by user story) in v0.2.585, in Go, in the `dot-top` repository | 2026-12-31 | P2.8 to P2.10, P2.22 |
| D47 | All programs of `dot` have one set of colours: the theme of the person, else on a Beonux its design system, else Apple's system colours by its Human Interface Guidelines. Text at 7:1 and borders at 3:1 in light and in dark, one meaning for each colour, and never colour alone (`docs/guides/THEMING.md`, checked by `make check-colours`) | 2026-12-31 | The owner |
| D48 | Colour is a library of its own, `lib/dot/colour`, apart from the themes: every value in one file, one copy of the maths, and one command that writes what the programs take. It is a part of the SDK, so a part may use it and needs no theme part. tmux, the shells, the editors, `dot ai` and the scripts have no colour of their own (`tools/ci/check-colour-literals.py`) | 2026-12-31 | The owner |
| D49 | Both sites wear the Opensource theme of ssg in the colours of a Beonux, Dusk and Porcelain. The theme stays byte for byte as published; our colours come from `lib/dot/colour`, at 7:1 for text and 4.5:1 for borders, and lie over it at build time | 2026-12-31 | The owner |
| D50 | One word gives a part all its names: `dot ai` is the command and the text, `dot-ai` the repository, package and program, `DOT_AI_...` its variables and `dot/ai` its folders (ADR-027). `schemas/cli/old-names.toml` has the 24 names that change, each in the release in which its part gets a repository; an old name works for one release more | 2026-12-31 | The owner |
| D51 | Every page of dotfiles.io and doc.dotfiles.io meets the checklist of `docs/site/PUBLISHING.md`. `tools/docs/check-pages.py` stops the build for what a program can judge; the long paragraphs and the addresses in capitals of older pages are in a list that only shrinks. Those addresses change with the move to Cloudflare Workers, which can send the old ones on | 2026-12-31 | The owner |
| D52 | Who does not need a part switches it off: `dot cli remove <part>`, and `dot cli install <part>` brings it back. This works before a part has a repository of its own, and goes on after. `cli`, `config` and `ui` stay, because `dot` needs them | 2026-12-31 | The owner |

## 3. Snapshot

**What it does.** dotfiles is a chezmoi-based configuration distro with a `dot` CLI of 17 domains (`plugins/*/dot-plugin.toml`, ADR-020) that installs, themes, governs and repairs a developer workstation and its coding agents on macOS, Linux, WSL and Windows. It enforces one AI policy at three agents' pre-tool hooks (ADR-025), keeps a signed module registry, verifies its own release tags (`tools/ci/verify-release-tag.sh`), and ships a signed tarball, installer and SBOMs per release. The ADRs that define it: ADR-004 (CLI), ADR-005 (chezmoi), ADR-013 (single mutation authority), ADR-016 (plugin trust sandbox), ADR-020 to ADR-025 (naming, family version, Go, owner, agent verbs, enforced policy).

**Stack.** Shell first (56,067 lines of `.sh`), Go 1.26.11 pinned in `mise.toml` (10,574 non-test lines in five modules: `core`, `dot-ai-tui`, `dot-mcp`, `dot-policy`, `dot-ui`, plus `fuzz` and a project template), Python (11,135), Rust (5,331, `lib/wasm-tools`), Lua (2,087), chezmoi templates (8,869), PowerShell (541), Nushell (104): 95,733 non-test lines and 136,528 test lines in 1,209 test files, plus 14,268 lines of Go tests (`git ls-files` at `d4a77537`). Ten direct Go requirements across the five modules; 25 ADRs; 62 workflows; 42 required checks.

**Family.** dot-top (the `dot top` monitor, v0.2.567, 2026-12-09), dotfiles (lead, v0.2.576, 2026-12-28), dotfiles.github.io (the dotfiles.io site, v0.2.567, 2026-12-09). Full table in section 12.

**The plan.** This is plan 6. It keeps plan 5's 14 sections, items and finding numbers (P0.1 to P2.22, F1 to F91), checks every row against the code and scores both cards again. Plan 5 rewrote plan 4.5, whose WP IDs stay in brackets.

### Drift Between the Plan and the Code

| Plan Says | Code or Repository Says | Action |
| --- | --- | --- |
| Plan 4.5: v0.2.566 "in progress (#1500)" | v0.2.566 published 2026-12-07T21:16:24Z | Resolved: P0.2 Done |
| Plan 4.5: F29 recurred and F81 open; eight releases' notes fail the audit | The audit ran green 2026-12-08 and 2026-12-09; v0.2.555, v0.2.562, v0.2.563, v0.2.566 end Checksums, then Full Changelog | Resolved: F29, F81 Fixed |
| Plan 4.5: M4 at v0.2.567 to v0.2.568 | v0.2.567 (#1502) carries a Nushell fix, no M4 package | Release map moves M4 to 0.2.568 to 0.2.569 |
| Plan 4.5: F1 survivors include `scripts/ops/rollback.sh:117` | Killed on 2026-12-09; `scripts/version-sync.sh:609` (anchor) survives instead, after WP-V1 | F1 evidence updated; P1.32 |
| Plan 4.5: Scorecard Signed-Releases below 10 implied | Signed-Releases 10 on 2026-12-09; overall still 8.3 | Resolved |
| Plan 4.5: `ci.yml`'s `config` path filter not mentioned | #1502 reports it matched no file since the source moved under `defaults/`, so five lint and test jobs ran only on the schedule (F84) | P0.5 |
| Plan 4.5: title "dotfiles Implementation Plan", 15 sections, C1 to C17 scores | Standard requires "dotfiles - Plan", 14 sections, the Engineering Scorecard and the REPO-STANDARD table | This version; P0.7 commits it (F85) |
| Plan 4.5: README 826 lines; 334 `cov_exercise_*` files | 827 lines; 333 files | F13, F3 evidence updated |
| Plan 4.5: F50 dot-top Dependabot PR open, no release | dot-top v0.2.566, 0 open PRs, 0 alerts | Resolved: F50 Fixed |

## 4. Commercial Lens

| Pillar | Answer |
| --- | --- |
| What | A neutral, cross-platform workstation distro whose `dot` CLI installs, sandboxes, governs and monitors every coding agent under one policy, with a signed record of what each did and cost. The open core is everything local. If D1 changes, a paid tier could begin only at a hosted team service (central policy, audit retention, fleet cost dashboards, SSO), never in the local tool |
| Why us | Eleven years of the repository (copyright 2015 to 2026); 1,001 test files with a nightly mutation gate at 90% (99.2% on 2026-12-28); an enforced AI policy at three agents' pre-tool hooks (ADR-025); herdr-core integration; a signed module registry; SLSA provenance, Sigstore and SBOMs that most dotfiles projects lack |
| Why now | herdr (48.9k stars, read 2026-11-07, Claimed) owns the terminal runtime but states it is "not a sandbox or a permission broker"; Claude Code, Codex and Copilot each govern only themselves; Agent Plugins 1.0 (2026-08-06) and MCP spec 2026-07-28 are fresh; EU CRA reporting applies from 2026-09-11 and full obligations from 2027-12-11 to commercial distributors |
| Why this investment | M4 and M5 (P1.10 to P1.27) lift the lowest categories (packaging, releases, install) that block adoption by packagers and auditors; extraction (M9) is gated on D4 because it multiplies upkeep. Work that adds features without lifting a category, such as a multiplexer or a Rust rewrite, is excluded (section 9) |
| Expected returns | Under D11, adoption and trust, measured without telemetry: stars (88 on 2026-12-28), forks (16), release downloads, mise and Homebrew installs, third-party plugins and themes, issues closed against opened, time to fix a security report. Under D1 option B, a team service would add revenue and make the project a CRA manufacturer |

**Not in scope commercially:** telemetry of any kind, gating any local safety feature, a proprietary agent or plugin format, and any lock-in that breaks the local-first promise.

### The 2027 Horizon

- **Agent vendors absorb sandboxing and marketplaces release by release.** Claude Code, Codex and Copilot ship native sandboxes and plugin marketplaces (plan 2, 2026-09, Claimed); Agent Plugins 1.0 dates from 2026-08-06. For dotfiles: govern above them with standard formats (P2.17), never a proprietary one.
- **Terminal runtimes for agents are a category.** herdr reached 48.9k stars by 2026-11-07 (Claimed, not re-checked). For dotfiles: herdr-core is an optional runtime; policy, cost and fleet stay ours (P2.14, P2.16).
- **MCP is a supply chain.** MCPTox reports 36.5% average tool-poisoning success (Claimed); MCP spec 2026-07-28 adds CIMD and RFC 9207. For dotfiles: P2.18.
- **Prompt injection against coding agents is measured.** AIShellJack (up to 84%) and IssueTrojanBench (66.5%) (Claimed). For dotfiles: sandboxed agents by default (P2.17).
- **CRA duties reach downstream distributors.** Reporting from 2026-09-11, full obligations from 2027-12-11. For dotfiles: SBOMs, provenance and fail-closed verification (P1.12, P1.17) are what a commercial downstream will ask for.

### Competitors

Figures are carried over from plan 4.5 with their original dates; none was re-checked for this version.

| Tool | Adoption | Best At | Where dotfiles Stands |
| --- | --- | --- | --- |
| herdr and herdr-core | 48.9k stars, Apache-2.0, Rust (2026-11-07) | The terminal runtime for agents; status via OSC 7501 | No sandbox, permission broker or agent brands; desktop telemetry on by default. `dot ai` adopted hc as an optional runtime and owns policy, cost and fleet |
| Omarchy 4 | About 45.1k stars (2026-10-18), USD 18.5M (plan 2) | Polished product distro, agents pre-wired, theme engine | Arch and Hyprland only; dotfiles is cross-platform and neutral |
| chezmoi 2.73.2 | About 22.0k stars (2026-10-18) | Cross-OS templating, about 15 secret backends | dotfiles is built on it and inherits this layer |
| mise v2026.10.13 | About 35.1k stars, 731 contributors (2026-10-18) | Pinned cosign identities, SLSA verification, release-age delay | The bar for dotfiles' own supply chain |
| Nix home-manager, nix-darwin | 10.4k and 5.9k stars (2026-09) | Atomic generations, whole-closure rollback | `dot doctor rollback` puts back the files an apply changed, in one command (P2.20); packages are not covered |
| Claude Code, Codex, Copilot CLI | 148k, 126k, 11k stars (2026-09) | Native sandboxes, plugin marketplaces | Each governs only itself; dotfiles governs all of them |
| claude-squad, Agent of Empires, agent-deck, workmux | Not measured | Worktree plus tmux per agent, dashboards | claude-squad is AGPL; none governs policy or cost |
| Coder, Bifrost Edge, Nightfall, Noma | Funded | Agent firewalls, MCP inventory through MDM | Enterprise and MDM-bound; dotfiles governs locally and exports to Fleet |
| Stylix, matugen, catppuccin | 2.4k, 2.0k, 19.8k stars (2026-09) | Nix theming, Material You, port breadth | None combines wallpaper extraction, a contrast guarantee and all-app output |
| btop 1.4.7, atop 2.13.0 | Not measured | System monitoring; atop records and replays | Neither attributes processes, energy or tokens to agent sessions (dot-top's gap); btop measured at 2.05% CPU, 11.3 MiB (2026-10-18) |
| Fleet (osquery) | 6.9k stars, USD 27M (2026-09) | GitOps MDM for up to 400k hosts | Integrate (posture report, osquery extension), do not compete |

**Table stakes dotfiles lacks:**

- A place in a distribution's own archive (P1.24). The AUR, Homebrew, Scoop, npm, and the deb and rpm on each release are there.

**Advantages dotfiles can own:**

- **One local control plane for every agent.** Install, sandbox, policy, cost and monitoring across vendors, telemetry-free.
- **Supply-chain posture of a release engineering project.** Signed tags checked by the installer's own code (P0.3), SBOMs, provenance, a 90% mutation floor, immutable releases.
- **Accessible theming as the adoption funnel.** Wallpaper-driven palettes with a contrast guarantee (P2.19).

### Research Baseline

| Work | Idea | Use in dotfiles | Mark |
| --- | --- | --- | --- |
| AIShellJack and IssueTrojanBench (cited by the 2026-10-18 research) | Prompt-injection success against coding agents, up to 84% and 66.5% | Motivates sandboxed agents by default | Kept: P2.17 |
| MCPTox (cited by the 2026-10-18 research) | 36.5% average tool-poisoning success | Pinned, hashed MCP servers with drift alerts | Kept: P2.18 |
| OWASP Top 10 for Agentic Applications (ASI01 to ASI10) | Agent threat taxonomy | Map sandbox and policy controls | Kept: P2.17 |
| WCAG 2.2, APCA | Contrast criteria; APCA advisory only | Palette checks per role pair | Kept: P2.19 |
| OpenTelemetry GenAI semantic conventions | Span names for model calls | Audit log export | Kept: P2.14 |
| zsh-bench (romkatv) | First-prompt and command-lag latency, not `zsh -i -c exit` | Speed SLOs | Kept: P1.46 |

## 5. Scored Audit

Scored by Claude on 2026-12-29, more strictly than before because the owner found the scores too generous. The rule: **10** when every bar is met and shipped. **9** when what is missing is outside the project's and the owner's reach, and no open fault is known. **8** with one gap that work or a decision can close. **7** with more than one, or when a fault reached users in the last two releases. **6** or less while a fault of high severity is open: one that loses work, breaks a command for good, or gives someone else's rules to a user.

**Read this first.** The scores are of v0.2.581, public since 2026-12-30, and Claude gave them that day by the rule above; the owner has not checked them yet. The findings and blockers of audits A to D below are of v0.2.580, and v0.2.581 fixes them.

### What Users Found in v0.2.581

Each is fixed on the branch of v0.2.582 with a test that fails on the old code. Until that release is out, each costs its line a place.

| Fault | Line It Costs |
| --- | --- |
| `dot ai update` does not update the tools where mise installed the dotfiles | C3 |
| In Nushell, `ls`, `ll`, `cat` and `du` end in an error | Product |
| In bash, behind another tool's prompt hook, the prompt hides that a command failed, and all tools load again each time | Product |
| zsh reports a parse error where the system has an alias `ll`, as on Fedora | Product |
| A login shell of bash puts American English over the language that is set | Product |
| The colours do not follow light and dark when an update runs at that moment | Product |

### What the Audit Found

Four audits of v0.2.580 on 2026-12-29, each finding reproduced unless it says otherwise. All of them are in the scope of v0.2.581.

| Audit | High | Medium | Low | The Worst of It |
| --- | --- | --- | --- | --- |
| A: upgraded machines and scheduled jobs | 11 | 14 | 6 | On an install by mise, `dot config update` always fails, and a prune can remove the version that `dot` runs from. `dot doctor restore --git` overwrites work that was never committed |
| B: terminals, shells and output | 5 | 21 | 20 | Enter at a question whose default is No answered Yes. `ls -t` and `ps aux` fail in our shells. `dot doctor` stands still for minutes without a network |
| C: documents against behaviour | 3 | 26 | 11 | Every install wrote the owner's own rules for AI agents into the user's home, with authority to merge. The upgrade that the guide describes does nothing |
| D: tests, benchmarks and proofs | 1 | 14 | 5 | `dot config uninstall` deletes commits that were never pushed. The benchmark of the commands had failed for 109 of 181 cases and passed |

### What 100% Means

The owner asked for 100% tested, benchmarked, documented and proved. A number is only worth what it counts, so each has a definition, and v0.2.581 is not released before a check holds it.

| Claim | Definition | Today |
| --- | --- | --- |
| Unit tested | Every line we ship, in every language, is counted. Each is run by a test on Linux or macOS, or is in one list with its reason. A skipped test is not a passed one | Shell 98.31% of what is counted, Go core 82.0%, Python about 84%; 63 skips on Linux and 108 on macOS count as passes |
| Tests that notice | Every file that decides something has faults planted in it at least once per release, and each unnoticed one is fixed or explained on its line | 30% of the possible faults are tried |
| Benchmarked | Every command that reads has a timed case with its expected exit status and a limit of two to three times its median | 3 commands have a limit |
| Documented | Every command, option, setting and message is described, and a check compares each statement that can be compared | 40 statements found wrong |
| Proved in Lean | Every command that changes, starts, trusts, deletes or reveals something has a theorem about that decision, and the real code is replayed against it on each system. Every command that reads has one, or a checked contract: it changes nothing, and its exit status says whether it worked | 12 of 182 commands |

Lean proves that a rule is right, not that macOS, git or another program behaves as we think. The fault in the sandbox was of the second kind. So each decision has both: a proof, and a test on a real system.

### Fix Forward

The owner wants every line at 9 or above, by fixing what is missing. A score moves only when the check in the third column has passed on a public release.

| Line | Today | What Closes the Gap, and the Check That Proves It | Release | Reaches 9 |
| --- | --- | --- | --- | --- |
| Architecture and Features | 9 | One way to find the installed version, for every shell, job and command, on each kind of install; the drill on an upgraded machine in CI. For 10, one library for every terminal program (P1.49, P1.50; D34 replaced the cockpit's move) | v0.2.581; the cockpit in `dot-top`, 36 to 50 days of work by this plan's estimate | Yes, in v0.2.581 for the faults; the move is the way to 10 |
| Performance and Resources | 8 | No command waits for a network it does not need; a time limit for every command that reads (`dot-cli-bench`); `dot top`'s own budget in its CI (P2.8) | v0.2.581; P2.8 in the family release | Yes |
| Security and Supply Chain | 8 | The sandbox works with the real agents on a Mac; an uninstall keeps local work; the owner's rules go to the owner's computers only; signing in the reusable build workflow for SLSA Build Level 3 (`verify-release.sh`) | v0.2.581; Level 3 once installed copies accept the new signer | Yes |
| Verification and Reliability | 8 | The five definitions above, each held by a check; then seven nights without an unnoticed fault (`mutation-nightly.yml`) and 50 runs per system without a flake (`flake-detector.yml`) | v0.2.581, then ten nights | Yes, about two weeks after v0.2.581 |
| Product, DX and Observability | 7 | The 46 findings of audit B; a standard command keeps its standard behaviour in every shell (`test_standard_commands.sh`); two releases in a row without a fault that users see; two distributions carry the package (P1.24) | v0.2.581 and v0.2.582 | Only once two distributions accept the package; the owner submits it |
| C1 Identity and README, C2 Documentation | 9, 9 | The 40 findings of audit C, and a check for each kind of wrong statement (`check-doc-facts.py`) | v0.2.581 | Yes |
| C3 Build and Install UX | 7 | A failed tool is reported as failed; an update works on each kind of install | v0.2.581 | Yes |
| C4 Releases and Pre-built Binaries | 9 | `SHA256SUMS` lists every file of the release (`verify-release.sh`) | Met in v0.2.580 | Yes |
| C5 Packaging and Distribution | 8 | The package in a distribution's own archive (P1.24, Repology) | Prepared after v0.2.580; the owner submits it | Only once a distribution accepts it |
| C6 Quality Gates in CI | 9 | As Verification: a gate that measures nothing, or skips, fails | v0.2.581 | Yes |
| C7 Supply Chain and Security | 8 | SLSA Level 3 by signing in our own reusable workflow, which also replaces the generator that can only be pinned by tag (Pinned-Dependencies 10); at most 30 check suites on a pull request, because Scorecard reads no more and CodeQL's comes last (SAST 10) | The check suites in v0.2.580, the rest after v0.2.581 | Yes; the total stays near 8.6 with one maintainer |
| C8 Community and Governance | 8 | Shared workflows and the Renovate preset in the `.github` repository (P2.1) | After v0.2.581 | Yes |

### Engineering Scorecard

| Category | Current | Primary Bottleneck | Key Unlock to 10 |
| --- | --- | --- | --- |
| Architecture and Features | 9/10 | None known: the upgrade drill passes for a clone and for mise, and no program of ours needs Go where no release archive fits | The host can move no further without the extraction (P2.11 to P2.13) |
| Performance and Resources | 8/10 | Every command has a time limit now; the budget that `dot top` states is still not measured | P2.8, in `dot-top` |
| Security and Supply Chain | 8/10 | The files carry SLSA Build Level 2 | Level 3 by signing in our own reusable workflow, once installed copies accept the new signer |
| Verification and Reliability | 8/10 | Time: seven nights of planted faults and 50 runs per system without a flake, counted from this release; none has passed yet | The nights, and no test that fails now and then: three were found and repaired on 2026-12-30 |
| Product, DX and Observability | 7/10 | Five faults that users met in v0.2.581 (above); no distribution carries the package (F38) | v0.2.582; two clean releases; submissions (P1.24) |

### Architecture and Features 9 → 10

**Strong.** 17 domains under `plugins/`, each with a manifest that generates its help, completions for five shells, man pages and reference. `dot cli new` writes a module, and a module from anyone adds `dot <word>` without a change to core: the index is signed, and the archive and the installed files are checked before each run. Every command refuses an option it does not have.

**Blockers.**

- An install by mise keeps each version in its own folder, and jobs, open sessions and two commands still point to the old one (audit A: A3, A4, A6, A8, A10).
- The cockpit stays in the distro by D34 (F51); it is rewritten in Rust, not moved (P1.49).

**Out of scope by choice.** `dot doctor rollback` puts files back, not packages: the package managers own those, and the manual says so. Who needs whole-system rollback uses the Nix route.

**Plan blind spots.** A third-party module is checked, not contained: it runs with the user's rights.

**The 10/10 bar.** (1) `dot cli new` renders a plugin that passes every family gate, and a third-party plugin ships without touching core (P2.2): met. (2) The contract suite gives identical exit codes on macOS, glibc, musl, WSL and PowerShell 7 (P1.28): met, 231 cases. (3) One registry generates help, completions, man pages and reference tables: met. (4) Transactional generations with crash-injection tests (P2.20): met. (5) One library for every terminal program of this repository (P1.49, P1.50): not met. This bar replaced "the cockpit has left the distro" on 2026-12-29, when D34 kept it. **Gate:** Core and delivery contracts, Cross-Platform Portability (required).

### Performance and Resources 8 → 10

**Strong.** The first prompt takes 39.1 ms on macOS and 17.9 ms on Ubuntu against 50 ms, and command lag 0.3 and 1.8 ms against 10 ms. Helpers are installed, not compiled. A benchmark that hides a failure cannot be merged.

**Blockers.**

- `dot doctor` asks mise about each missing tool over the network, up to three seconds a question (audit B: B5).
- 109 of 181 cases of the command benchmark failed, and the job passed (audit D: D-02).
- Instructions and peak memory are compared on Linux only.
- `dot top` states a budget of 1% of a core and 20 MiB. The CI of `dot-top` measures it from 0.2.583 on (P2.8).

**Plan blind spots.** Every macOS number comes from a shared runner; no slow machine is measured.

**The 10/10 bar.** (1) First prompt at most 50 ms and command lag at most 10 ms on macOS and Linux (P1.46): met. (2) At least 30 runs, median and 95% interval, history per system (P1.47): met. (3) A gate on instruction count and peak memory at 5% on shared runners: met on Linux only. **Gate:** `perf-baseline` and `dot-cli-bench`, through Merge Gate (required).

### Security and Supply Chain 8 → 10

**Strong.** Install, update and module install all fail closed on a wrong signer or a changed file. Releases are immutable. Every file has a checksum, a signature and provenance, checked at publication and every week. A claim to follow a standard needs evidence that exists, or CI fails (`docs/security/claims.toml`). Agents can run in a sandbox on Linux and macOS, and `dot agent suspend` stops what runs outside it. `docs/AI.md` says which of the OWASP agentic risks are covered and which two are not.

**Blockers.**

- The sandbox is on by default since v0.2.580, and on a Mac it stops the agents' own work: Claude Code runs no command, Codex does not connect, `curl` refuses every address. The probe agent of the tests did none of these.
- `dot config uninstall` deletes a checkout with commits that were never pushed (audit D: D-01).
- Every install writes the owner's own rules for AI agents, with authority to merge and to sign off, into the user's home (audit C: C-02).
- Scorecard 8.3, about 8.6 at most with one maintainer (P1.42, D24).
- The files carry SLSA Build Level 2 provenance; only the list of components has Level 3.

**Plan blind spots.** Until this version the README claimed Level 3 for everything. Nothing had checked it.

**The 10/10 bar.** (1) Every download path fails closed (P1.17): met. (2) Every asset has a checksum, a signature, provenance and an SBOM (P1.12): met. (3) Immutable releases (P1.13): met. (4) A dependency policy and OSV over every lockfile (P1.26, P1.27): met except `flake.lock`, for which OSV has no data. (5) Scorecard at its one-maintainer ceiling, stated in `SECURITY.md` (P1.42): stated, not reached. **Gate:** Security checks, SBOM / CVE Scan (required).

### Verification and Reliability 8 → 10

**Strong.** 98.31% of the counted shell lines run in one lane of behaviour tests; no undeclared test reads source text instead of running it; complexity baselines are empty. Lean proves the command line's own rules: 999 of 999 features are covered by 101 theorems, 58 of them about a decision of their own and 941 about being routed, parsed, refused or set correctly.

**Blockers.**

- 170 of 182 commands have no theorem about what they do, and the check that reports 999 of 999 accepts any theorem for a feature (audit D: D-07).
- 63 skipped tests on Linux and 108 on macOS count as passed; about 7,195 shell lines, the Go core and all Python are outside the limit of 98% (audit D: D-06, D-08 to D-10).
- The core files can carry 737 planted faults, and the nightly run looked at the same 120 every night. On the release branch three different samples scored 95.0%, 95.8% and 94.2%. The first two named eleven faults, and each has a test now; the seven of the third are open. The sample moves on each night, so a week sees them all; on 2026-12-29 it found ten more in core and 21 in the plugins (P1.32).
- Seven mutants in `scripts/ops/setup.sh` and `lib/dot/theme-state.sh` have no test: the AI policy on this machine refused the test that would write such a file.
- The mutation gate needs Linux (F71).

**Plan blind spots.** 294 lines in 67 test files checked source text while the gate for it reported 0; it only looked in a list of folders. It now reads every tracked file. Another 69 test files declare that they read source text; they count neither for coverage nor for planted faults, and some of them should run the code instead.

**The 10/10 bar.** (1) No nightly survivor in core, every plugin at least 80%, pull requests at 90% (P1.32): the last two met (twelve plugins with code of their own scored on 2026-12-29, from 90.0% (`system`) to 100% (`mcp`, `session`, `tool`)); the first not yet. (2) One behaviour lane at 98% (P1.30): met. (3) Flake rate under 0.1% over 50 runs (P1.31): met until 2026-12-28; the count starts again with v0.2.578, after one test failed now and then on macOS. (4) Breakage checks against the last release (P1.33): met. (5) Empty complexity baselines (P1.35): met. **Gate:** Merge Gate, Test / Mutation, Reliability (required).

### Product, DX and Observability 7 → 10

**Strong.** A fresh machine is ready within five minutes on both systems. The README is 367 lines, the API reference covers every public function, and the commands of all eight migration guides run in CI. The manual builds with warnings denied, WCAG 2.2 AA checks included.

**Blockers.**

- 46 findings in terminals and shells (audit B), five of them high: a question answered Yes by Enter, and `ls -t`, `ps aux` and `alias` broken by our own aliases.
- No distribution carries the package (F38, P1.24).
- A slow package mirror can still push a fresh setup over five minutes.

**Plan blind spots.** Nobody outside the project has been watched while setting it up.

**The 10/10 bar.** (1) The newcomer drill within 5 min on Ubuntu and macOS (P1.48): met. (2) README at most 450 lines (P1.38): met. (3) API reference complete (P1.39): met. (4) A runnable migration guide per competitor (P1.40): met. (5) The manual builds with warnings denied (P1.41): met. (6) Two distributions carry the package (P1.24): not met. **Gate:** Docs / Link Check, Examples Contract, Doc Drift and the first setup (required).

### Repository Standard

Scored by Claude on 2026-12-30, on v0.2.581, against each category's REPO-STANDARD checklist, by the stricter rule at the top of this section; the owner has not checked the new scores yet.

| # | Category | Score | Evidence | Gate That Holds It |
| --- | --- | --- | --- | --- |
| C1 | Identity and README | 9 | Every checklist item present; 367 of 450 lines; Doc Drift, which enforces the template, is required. The findings of audit C are fixed, and `check-doc-facts.py` compares each statement that can be compared | Doc Drift: `check-readme-template.py --enforce`, `check-readme-toolchain.py`, `verify-release-versions` |
| C2 | Documentation | 9 | One `docs/` root, a manual built with warnings denied, `DEVELOPMENT.md`, architecture, 25 ADRs, a complete API reference, eight migration guides run in CI. The 40 findings of audit C are fixed, the upgrade guide among them | Docs / Link Check, Docs / REUSE lint, Doc Drift (required) |
| C3 | Build and Install UX | 7 | `make`, `make install` with `PREFIX` and `DESTDIR`, `make uninstall`; man pages and completions generated; the staged tree is compared with a list; helpers prebuilt for six targets, each started on its own system before a release. An update works on each kind of install, tried from v0.2.580 on. Cost: `dot ai update` does not update the tools where mise installed the dotfiles; v0.2.582 fixes it | Release rehearsal, through Merge Gate (required) |
| C4 | Releases and Pre-built Binaries | 9 | Signed tags; Keep a Changelog; static builds for Linux, macOS and Windows on two architectures with licence texts; signatures, provenance, SBOM; npm by OIDC; immutable; every release pull request rehearses the release; `SHA256SUMS` lists every file. Cost: SLSA Level 3 for the files | Release rehearsal, through Merge Gate (required); `release-attestation-check.yml` weekly |
| C5 | Packaging and Distribution | 8 | deb and rpm installed, used and removed on four distributions, linted, and attached to the release; AUR, Homebrew and Scoop published per release; Nix flake built; two builds on two machines are identical; the packager's guide is run as written. Cost: not in a distribution's own archive (F38), to be prepared for two of them | Install routes in the rehearsal, through Merge Gate (required) |
| C6 | Quality Gates in CI | 9 | 47 required checks; four systems, WSL 2 and the lowest toolchain; 98% coverage, 90% mutation on changes, every feature flag alone and in pairs, fuzzing on each pull request, breakage checks, README and guide commands run. A gate that measures nothing fails, and a skip needs a reason in a list | Merge Gate, Reliability, Test / Mutation, Lint / Complexity ratchet (required) |
| C7 | Supply Chain and Security | 8 | Disclosure policy with response times; govulncheck, osv.dev on every lockfile it knows, dependency allow-list by name and source; actions by SHA, images by digest; `KEYS.asc`; REUSE; Best Practices passing. Cost: Scorecard 8.3, of which SAST (22 of 30 changes seen, though CodeQL ran on all) and Pinned-Dependencies can still rise; SLSA Level 2 | Security / *, SBOM / CVE Scan, Docs / REUSE lint (required) |
| C8 | Community and Governance | 8 | Every community file; DCO and signatures required; the development container is ready within 5 min unless Ubuntu's servers are slow; `docs/ECOSYSTEM.md` shows which repository has which file, compared with the repositories every week. The shared `.github` repository is public, and every member is at v0.2.580. Cost: shared workflows are open (P2.1) | Pre-Commit, Check sign-off, Verify Commit Signatures, Lint / Tests run the code (required) |
|  | **Average** | **8.4** |  |  |

### Score History

| Date | Engineering | Repository | Change and Reason |
| --- | --- | --- | --- |
| 2026-12-30 | 8.0 | 8.4 | Plan 9.5: on the public v0.2.581, whose checks passed: 9, 8, 8, 8, 7 and 9, 9, 7, 9, 8, 9, 8, 8. Held back by six faults that users met, by work outside this repository (`dot top`, SLSA Level 3, distributions) and by the nights still to run |
| 2026-12-29 | 6.2 | 7.3 | Plan 8: after four audits of v0.2.580. The faults were there before; nobody had looked for them. An open fault of high severity now holds a line at 6. C4 8 to 9 (`SHA256SUMS`), C8 7 to 8 (the shared repository) |
| 2026-12-29 | 7.4 | 7.9 | Plan 7: a stricter rule at the owner's request, not worse work. An open gap that work or a decision can close now costs a point, and a fault that reached users costs another |
| 2026-12-28 | 9.0 | 9.0 | Plan 6, on the release branch of v0.2.577: Architecture 8 to 9 (third-party modules, one behaviour on six systems, crash-tested rollback); Performance 8 to 9 (targets measured on both systems and gated); C4, C5, C6 and C8 8 to 9 (rehearsed releases, deb and rpm attached, coverage and speed in Merge Gate, the family's files checked) |
| 2026-12-18 | 8.6 | 8.5 | Plan 5.6: engineering re-checked against fresh evidence (mutation 97.5%, source-grep 0, README 367 lines), unchanged; Repository Standard re-scored item by item against REPO-STANDARD: C1 7 to 9, C2 8 to 9, C3 7 to 9, C4 7 to 8, C5 5 to 8, C7 7 to 9 |
| 2026-12-16 | 8.6 | 7.1 | Plan 5.5: engineering re-scored after v0.2.570 and v0.2.571 waves 1 to 7: 8, 8, 9, 9, 9; Repository Standard carried over |
| 2026-12-09 | 6.6 | 7.1 | Plan 5: rewritten to the standard. Engineering mapped from plan 4.5's C1 to C17 (2026-11-25): Architecture C13, C16, C17 (6, 5, 6) 6; Performance C11, C12 (6, 5) 6; Security C7, C14 (7, 7) 7; Verification C6, C9, C10 (8, 7, 7) 7; Product C1, C2, C15 (7, 8, 5) 7; halves rounded up. Carried over, not re-scored |
| 2026-12-07 | n/a | 7.1 | Plan 4.5: not re-scored; M3 shipped, which would lift C3 |
| 2026-11-29 | n/a | 7.1 | Plan 4: evidence re-checked, tool not re-run; product rows C9 to C17 average 6.0 |
| 2026-11-25 | n/a | 7.1 | Plan 3: re-scored with `audit_compliance.py`: C3 6 to 7, C4 6 to 7, C6 5 to 8 |
| 2026-09-23 | n/a | 6.5 | Plan 2: first REPO-STANDARD scoring: 7, 8, 6, 6, 5, 5, 7, 8 |

### Ceilings Code Cannot Lift

| Item | Today | Ceiling Now | What Lifts It |
| --- | --- | --- | --- |
| Scorecard Code-Review | 0 (2026-12-28) | 0 with one maintainer (D24) | A second maintainer who reviews |
| Scorecard Contributors | 0 (2026-12-28) | 0 | Contributors from other organisations |
| Scorecard Branch-Protection | 3 (2026-12-28) | 3 without approvals by another person | A second maintainer |
| Scorecard overall | 8.3 (2026-12-28) | About 8.6 with every other check at 10 | The three rows above |
| Best Practices | Passing; silver 98% | Silver asks for things one person cannot give, such as two people who can release | A second maintainer |
| SLSA level of the files | Build Level 2 | Level 2 while the release workflow signs them itself | Signing in the reusable build workflow, which changes the signer that installed copies check |
| Distribution submissions | None sent | The owner sends each one | The package, prepared for two distributions (P1.24), then the owner |
| Lean proofs | The command line's own rules | Not `apt`, git, curl, the kernel or a full disk: they are assumptions of the theorems | Nothing; tests cover those edges |
| Secret scanning validity checks and generic patterns | Off | Not offered for this personal public repository | GitHub offering them |
| dot-top Apple power counters | IOReport | macOS 27 needs a private entitlement | Apple; dot-top degrades to n/a |

## 6. Findings

Line numbers are at `d4a77537` unless marked. F1 to F81 come from plan 4.5 (2026-12-07) with the evidence that changed refreshed; branch-audit IDs (BA-) and herdr-plan IDs (AI-) are kept in the Evidence column. F82 to F85 are new in this version.

| ID | Severity | Category | Finding | Evidence | Provenance | Fixed By |
| --- | --- | --- | --- | --- | --- | --- |
| F1 | High | Verification and Reliability | 10 nightly mutation survivors in rollback, secrets, `bin/dot`, the installer, the registry and version-sync | Run 48221221385 (2026-12-09): `scripts/ops/rollback.sh:418,587`; `plugins/secret/libexec/secret/secrets_provider.sh:51,164,206`; `plugins/secret/libexec/secrets.sh:55`; `bin/dot:80`; `install.sh:106`; `plugins/cli/libexec/registry.sh:290`; `scripts/version-sync.sh:609` (new; `rollback.sh:117` now killed) | Verified | P1.32 (Partial: the ten named here are gone; the nightly run named six others, which have tests now) |
| F2 | Medium | Verification and Reliability | 51 source-grep assertions remain in behavioural suites | `tools/ci/source-grep-baseline.txt` (51 lines) | Verified | P1.29 (Done, v0.2.577) |
| F3 | Medium | Verification and Reliability | 333 test files run scripts with junk arguments; two coverage lanes (98% full, 96% behavioural) | `git grep -l cov_exercise_ -- tests` = 333 | Verified | P1.30 (Done, v0.2.577) |
| F4 | High | Architecture and Features | No cross-OS differential job; toolchain floors never exercised | No differential workflow among 62 in `.github/workflows` | Read | P1.28 (Done, v0.2.577) |
| F5 | Medium | Quality Gates in CI | No breakage check of manifests, `--json` schemas or Go APIs against the last release | No apidiff, gorelease or manifest diff job | Read | P1.33 (Done, v0.2.577) |
| F6 | Medium | Quality Gates in CI | 297 functions over the complexity ceilings | `tools/ci/complexity-baseline.txt` 175, `-go.txt` 105, `-python.txt` 17 lines | Verified | P1.35 (Done, v0.2.577) |
| F7 | Medium | Quality Gates in CI | Two CI legs discarded the suite's exit code (BA-F10) | Was `ci-enforced.yml:614,620` `test_runner.sh \|\| true` | Verified | P0.4 (Done, v0.2.562) |
| F8 | Low | Performance and Resources | The framework-invariant test re-runs every regression suite, about 147 s per pass (BA-F17) | `tests/regression/test_test_framework_invariants.sh:26`; 147 s on 2026-08-30 | Read | P1.37 (Done, v0.2.570) |
| F9 | High | Identity and README | `~/Drop` and `~/Safe` were not managed by the iCloud links (BA-F5) | Template lines 141 to 149 listed 7 of 9 | Read | P1.6 (Done, D32) |
| F10 | Medium | Quality Gates in CI | iCloud drift tests hard-coded the candidate list (BA-F7) | `test_macos_icloud_symlinks_safety.sh:244` | Read | P1.6 (Done) |
| F11 | Medium | Product, DX and Observability | No `dot` surface or doctor check reported iCloud links (BA-F8) | No `icloud` match in `plugins/` before v0.2.562 | Read | P1.6 (Done) |
| F12 | Low | Product, DX and Observability | The iCloud script promised a summary, never capped its log, and created state before the opt-outs (BA-F13, F14, F15) | Template lines 59, 96, 255 | Read | P1.6 (Done) |
| F13 | Medium | Identity and README | README is 827 lines against a 450-line target | `wc -l README.md` = 827 | Verified | P1.38 (Done, v0.2.570) |
| F14 | Medium | Identity and README | PowerShell floor undecided; floors not run in CI | #1150 closed unmerged; `docs/MINIMUM-TOOLCHAIN.md` | Claimed | P1.8 (Done, v0.2.577) |
| F15 | Medium | Documentation | No API reference for the shell SDK, Go modules or schemas | `docs/manual/command-index.md` is the link target | Claimed | P1.39 (Done, v0.2.577) |
| F16 | Low | Documentation | Migration guides missing for home-manager, Omarchy, oh-my-zsh and Prezto, mackup | Plan 3, 2026-11-25 | Claimed | P1.40 (Done, v0.2.577) |
| F17 | Medium | Documentation | Docs build does not deny warnings; ssg 0.0.76 raises three false warnings | Plan status 2026-11-29; ssg issue prepared, not filed | Claimed | P1.41 (Done) |
| F18 | High | Build and Install UX | 18 man pages were tracked, not generated | `git ls-files '*.1' \| wc -l` = 0 on 2026-12-09 | Verified | P1.1 (Done) |
| F19 | Medium | Build and Install UX | Completion files were tracked | 0 tracked since v0.2.562 | Claimed | P1.2 (Done) |
| F20 | Medium | Build and Install UX | Go helpers are compiled from source at apply time on every machine | `run_onchange_24` to `27`; `defaults/dot_local/share/{dot-ui,dot-ai-tui,dot-mcp,dot-policy}` | Read | P1.16 (Done, v0.2.577) |
| F21 | Medium | Build and Install UX | The install smoke had no expected-tree check | Fixed in v0.2.562 | Claimed | P1.3 (Done) |
| F22 | Low | Build and Install UX | `make uninstall` was not proved to leave nothing | Fixed in v0.2.562 | Claimed | P1.4 (Done) |
| F23 | Low | Build and Install UX | npm, nix, Homebrew and Scoop routes were not installed in CI | `install-routes.yml` since v0.2.562 | Verified | P1.5 (Done) |
| F24 | Medium | Releases and Pre-built Binaries | CHANGELOG headings are not Keep a Changelog form | `CHANGELOG.md:5` `## v0.2.566 (2026-12-07)` | Verified | P1.10 (Done, v0.2.570) |
| F25 | High | Releases and Pre-built Binaries | No pre-built binaries for the five Go helpers or the WASM verifier; no musl matrix | v0.2.566: 26 assets, none for the helpers | Verified | P1.11 (Done, v0.2.577) |
| F26 | Medium | Releases and Pre-built Binaries | New archives would lack per-archive provenance and embedded dependency lists | Plan 3 L4.3 | Inferred | P1.12 (Done, v0.2.577) |
| F27 | Medium | Releases and Pre-built Binaries | Immutable Releases is off, and post-publish uploads would break if it were on | `gh api repos/sebastienrousseau/dotfiles/immutable-releases`: `enabled: false` (2026-12-09); `security-release.yml`, `manual-publish.yml` | Verified | P1.13 (Done, v0.2.576) |
| F28 | Low | Releases and Pre-built Binaries | Release-workflow PRs need no linked dry run | Plan 3 L4.5 | Claimed | P1.14 (Done, v0.2.577) |
| F29 | High | Releases and Pre-built Binaries | Release notes shipped without `## Checksums` (v0.2.555, v0.2.556, then v0.2.562, v0.2.563) | Corrected by the audit; all four carry the section on 2026-12-09 | Verified | P0.2 (Done) |
| F30 | Low | Releases and Pre-built Binaries | npm publishing is not proved to use OIDC only | Plan 3 L4.7 | Claimed | P1.15 (Done) |
| F31 | Low | Releases and Pre-built Binaries | The release job did not refuse an unsigned or misnamed tag | Fixed in v0.2.562 | Verified | P0.3 (Done) |
| F32 | High | Packaging and Distribution | No deb or rpm packages | v0.2.566 asset list | Verified | P1.18 (Done, v0.2.577) |
| F33 | Medium | Packaging and Distribution | The AUR PKGBUILD carries a SKIP checksum | `grep -c SKIP pkg/aur/PKGBUILD` = 1 | Verified | P1.19 (Done, v0.2.577) |
| F34 | Medium | Packaging and Distribution | Homebrew, Nix and Scoop are not audited from the release | Plan 3 P5.3 | Claimed | P1.20 (Done, v0.2.577) |
| F35 | Low | Packaging and Distribution | 1 of 9 container bases is not digest-pinned; the image is unsigned | Scorecard Pinned-Dependencies 9 (2026-12-09) | Claimed | P1.21 (Done, v0.2.577: bases pinned; no image is published) |
| F36 | Low | Packaging and Distribution | Reproducible builds are not verified | Plan 3 P5.5 | Claimed | P1.22 (Done, v0.2.577) |
| F37 | Low | Packaging and Distribution | `docs/packaging.md` lacks per-format sections and an offline build | Plan 3 P5.6 | Claimed | P1.23 (Done, v0.2.577) |
| F38 | Medium | Packaging and Distribution | No distribution carries the package | Plan 3 P5.7 | Claimed | P1.24 (Blocked) |
| F39 | Medium | Supply Chain and Security | `supply-chain/` holds only a README; no cargo-vet or Go module policy | Plan 3 S7.2 | Claimed | P1.26 (Done, v0.2.577) |
| F40 | Low | Supply Chain and Security | OSV-Scanner does not cover `mise.lock`, `flake.lock`, five `go.sum` and `Cargo.lock` | Plan 3 S7.3 | Claimed | P1.27 (Done, v0.2.577) |
| F41 | Medium | Supply Chain and Security | Scorecard 8.3; the PR, checks, signing and linear-history ruleset is not applied; CII Best Practices 5 | Scorecard API and rulesets API (one ruleset: no force-push, no deletion), 2026-12-09 | Verified | P1.42 (Partial) |
| F42 | High | Security and Supply Chain | Installer, `dot system update` and plugin install do not verify Sigstore and SLSA identity fail-closed | No `dot cli install` | Read | P1.17 (Done, v0.2.577) |
| F43 | Low | Supply Chain and Security | `KEYS.asc` expiry and WKD drift are not gated | Plan 3 S7.7 | Claimed | P1.43 (Done, v0.2.570) |
| F44 | Low | Supply Chain and Security | `SECURITY.md` has no triage budget for AI-found reports and no CRA line | Plan 3 S7.8 | Claimed | P1.44 (Done, v0.2.570) |
| F45 | Medium | Community and Governance | No `sebastienrousseau/.github` repository, so no shared workflows or nightly family check | `gh repo list`, 2026-11-29 | Fixed 2026-12-29: the repository is public | P2.1 (Partial) |
| F46 | Low | Community and Governance | Devcontainer boot time is not measured | Plan 3 G8.4 | Claimed | P1.45 (Done, v0.2.577) |
| F47 | Medium | Community and Governance | Topic PRs merge straight into `main` instead of through the release branch | #1505 and #1508 merged to `main` 2026-12-09 while #1502 was open; #1509 targets `main` on 2026-12-10; earlier #1490, #1492, #1467 to #1474 | Verified | P0.6 (Done, v0.2.570) |
| F48 | Medium | Documentation | The plan's source of truth was not in the repository | `docs/IMPLEMENTATION-PLAN.md` since v0.2.562 | Verified | P0.7 (WP-D1 Done) |
| F49 | Medium | Documentation | `docs/ECOSYSTEM.md:10` states "This is a single repository, deliberately" against D10; ADR-019 was never written | `grep -c` = 1; no ADR-019 in `docs/adr` (2026-12-09) | Verified | P1.9 (Done, v0.2.570) |
| F50 | Medium | Community and Governance | dot-top had an open Dependabot PR and a `feat/v0.0.1` branch against ADR-021 | dot-top v0.2.566, 0 open PRs on 2026-12-09 | Verified | P2.8 (fixed) |
| F51 | Medium | Architecture and Features | `dot-ai-tui` (about 4.4k lines and one workflow) is still in the distro | `defaults/dot_local/share/dot-ai-tui/` | Verified | P2.9 (Open) |
| F52 | High | Community and Governance | No family release driver, so lockstep releases across members are manual | No `.github` repository; ADR-021 requires one | Inferred | P2.3 (Done, v0.2.577) |
| F53 | Medium | Performance and Resources | Interactive zsh starts in 53 to 76 ms (`dot doctor`) and 90.6 ms (`zsh -i -c exit`) against 50 ms; no zsh-bench in CI | Research 2026-10-18 (A18 Pro, hyperfine -r 20) | Claimed | P1.46 (Done, v0.2.577) |
| F54 | Medium | Performance and Resources | No benchmark history or confidence intervals; wall time varies 70 to 90% on shared runners | Research 2026-10-18 | Claimed | P1.47 (Done, v0.2.577) |
| F55 | Medium | Product, DX and Observability | Fresh machine to working shell takes about 13 min (Ubuntu) and 17 min (macOS) against 5 | Drill A1 on v0.2.556; 15 to 21 min on v0.2.561 | Claimed | P1.48 (Done, v0.2.577) |
| F56 | Medium | Security and Supply Chain | No signed, hash-chained agent audit log (herdr plan P2.1) | `git grep agent-audit.v1` = 0 files | Verified | Open: the export is built (P2.14), a signed log is not |
| F57 | Low | Security and Supply Chain | No egress test proves `dot ai` connects only to hosts named in policy (herdr plan P2.4) | No such test found | Inferred | P2.15 (Done, v0.2.577) |
| F58 | Medium | Documentation | `version-sync.sh` had no line-level keep marker (BA-F6) | Fixed in v0.2.562 | Read | P1.7 (Done) |
| F59 | Medium | Security and Supply Chain | No `PRIVACY.md`, although `dot-ai-tui` reads transcripts and `dot ai` keeps cost and audit logs | `ls PRIVACY.md` fails, 2026-12-09 | Verified | P2.5 (Done, v0.2.577) |
| F60 | Low | Quality Gates in CI | Feature flags are not built singly per push or pairwise nightly | Plan 3 Q6.8 | Claimed | P1.34 (Done, v0.2.577) |
| F61 | Low | Verification and Reliability | No property or metamorphic tests for validators or the theme engine | Plan 3 Q6.10 | Claimed | P1.36 (Done, v0.2.577) |
| F62 | Low | Verification and Reliability | The flake detector has not reached the 50 reruns its bar needs | 5 runs per night per OS since 2026-11-27; 1 failure in the last 10 nights (2026-11-30) | Read | P1.31 (Done, v0.2.577) |
| F63 | Medium | Architecture and Features | No third-party plugin can be installed: `dot cli install` and the plugin template do not exist | 17 bundled manifests only | Read | P2.2 (Done, v0.2.577) |
| F64 | Medium | Architecture and Features | No migration framework for the split: roots, `plugins.lock` and old command names | `install/migrate/` holds per-release scripts only | Read | P2.6 (Dropped) |
| F65 | Low | Community and Governance | `dot ai cost show` detail still relies on the `/vibe` skill's Python `delegate-report` (AI-F13) | `docs/AI.md:199` | Read | P2.16 (Done, v0.2.577) |
| F66 | Low | Identity and README | Wrong premise: earlier plans sell a "keyless local gateway"; since v0.2.548 the gateway runs on an API key by default (D27) | ADR-012 update 0.2.548 | Read | P1.38 (Done, v0.2.570) |
| F67 | Low | Quality Gates in CI | Wrong premise: AI-F8 "warm session pool" measured at 0.1 to 0.35 s off a 1.4 s request, within noise | ADR-012 update 0.2.543 | Read | None: Dropped (section 9) |
| F68 | Low | Documentation | Wrong premise: R2.1 "two ARCHITECTURE documents" were pointer stubs already | Plan 3 correction 2026-11-25 | Read | None: Dropped (section 9) |
| F69 | High | Releases and Pre-built Binaries | A release could be tagged with a key `install.sh` does not trust: v0.2.558 was, every install of it fails, and it is still listed as a normal release | v0.2.558 Drill A1 and CI failed; check added in v0.2.562 | Verified | P0.3 (Done) |
| F70 | Medium | Performance and Resources | `Perf / Baseline` failed on runner variance (5 of 12 runs, 2026-12-02); 12 of 12 green since with no code change | `gh run list -w perf-baseline.yml -L 12`, 2026-12-09 | Verified | P1.47 (Done, v0.2.577) |
| F71 | Low | Verification and Reliability | The mutation gate cannot run on macOS: it needs a Linux PID namespace | `tools/ci/mutation-test.py` refuses without `unshare --user --pid` | Verified | P1.32 (stays: Linux only) |
| F72 | Medium | Releases and Pre-built Binaries | Release assets dropped from 28 to 26 | Not reproduced: v0.2.554 to v0.2.566 all have 26 | Unverified | None: closed |
| F73 | Low | Quality Gates in CI | pre-commit's markdownlint hook could not install on a pre-release Node | `language_version: lts` since v0.2.562 | Verified | Fixed in v0.2.562 |
| F74 | Low | Verification and Reliability | Tests inherited `ZDOTDIR`, and `prewarm.sh` ran host tools with no time limit | Fixed in v0.2.560 (#1486) | Verified | Fixed in v0.2.560 |
| F75 | Medium | Product, DX and Observability | The release-time Drill A1 macOS job has little margin: 1,261 s against 1,200 s on v0.2.561, 920 s on rerun | v0.2.561 release runs; 7 of the last 8 green (2026-12-09) | Verified | P1.48 (Done, v0.2.577) |
| F76 | Low | Community and Governance | The branding footer's `---` line dropped every trailer after it in `git format-patch` and `git am` | Fixed in v0.2.561 (#1488); old commits not rewritten | Verified | Fixed in v0.2.561 |
| F77 | High | Documentation | `man dot` was broken on every chezmoi install | Fixed in v0.2.562 | Verified | P1.1 (Done) |
| F78 | Medium | Documentation | zsh `dot <Tab>` completed nothing on chezmoi installs | Fixed in v0.2.562 | Verified | P1.2 (Done) |
| F79 | Low | Documentation | Docs hidden by a whole-file version-sync exclusion pointed at old versions | Fixed in v0.2.562 | Verified | P1.7 (Done) |
| F80 | Low | Quality Gates in CI | Two nightly legs exported variables nothing read, so both reran the plain suite | Fixed in v0.2.566 (#1500, one `full-suite` leg) | Verified | P0.4 (Done) |
| F81 | Low | Releases and Pre-built Binaries | The 2026-12-02 correction put `## Checksums` after the Full Changelog line on v0.2.555 to v0.2.561 | Corrected by the audit; v0.2.555 ends with Full Changelog on 2026-12-09 | Verified | P0.2 (Done) |
| F82 | Medium | Quality Gates in CI | The v0.2.567 release PR has been red since 2026-12-08: the `regression-traceability` hook fails ("Enforce 'Regression for:' header on tests/regression/\*.sh") | #1502, Pre-Commit run 48143316479; fixed by `a3b96cb3` | Verified | P0.5 (Done, v0.2.567) |
| F83 | Low | Community and Governance | A commit on #1504 lacks `Signed-off-by`, so the required DCO check fails | #1504, Check sign-off run 48311690175 | Verified | P0.6 (Done, v0.2.570) |
| F84 | Medium | Quality Gates in CI | `ci.yml`'s `config` path filter matched no file after the source moved under `defaults/`, so Lint / Nushell, Lint / Fish, Lint / Chezmoidata Schema, Test / Linux and Quality / Nix ran only on the schedule, never on a PR | #1502 description and its second commit; shipped in v0.2.567 | Claimed | P0.5 (Done, v0.2.567) |
| F85 | Low | Documentation | `docs/IMPLEMENTATION-PLAN.md` on `main` is plan 4.5 in the retired format (title, 15 sections, C1 to C17), not this plan | File at `d4a77537` | Verified | P0.7 (Done, v0.2.570) |
| F86 | Medium | Quality Gates in CI | The runner images of 2026-12-07 broke two required jobs with no change in the PR: windows-2025's Git Bash has no `unzip` (PowerShell Contract), ubuntu-26.04's apt cannot locate `minisign` (Security / Dependency Audit) | #1502 runs on images 20261207; both green on older images the same day; fixed by `7c4c08f6` and `1f1a669d` (fallbacks, tests that reproduced both errors) | Verified | P0.5 (Done, v0.2.567) |
| F87 | Low | Product, DX and Observability | Drill A1 waits only 5 minutes for the release's installer; under a runner backlog the packaging upload came later and the macOS drill failed on v0.2.567 | Run 48416732722: "still not published after 30 tries 10s apart"; green on rerun once published | Verified | P1.48 (Done, v0.2.577) |
| F88 | Low | Community and Governance | A squash merge without an explicit message repeats every branch commit's `Signed-off-by`: `a8aa1290` carries the owner's sign-off 12 times against the one-line rule (D31) | `gh api repos/sebastienrousseau/dotfiles/commits/a8aa1290`; dot-top #14 and dotfiles.github.io #71 merged with one | Verified | P0.6 (Done, v0.2.570) |
| F89 | Medium | Product, DX and Observability | `dot ai` turns any unrecognised first word into a one-shot prompt, so a mistyped verb (`dot ai upgrade` for `update`) starts an agent and spends a model call instead of refusing | Owner's run on v0.2.567, 2026-12-10: "Executing claude with pattern: none"; `plugins/ai/libexec/ai.sh`, `_ai_other_verb` fallback | Verified | P0.8 (Done, v0.2.570) |
| F90 | Medium | Releases and Pre-built Binaries | The nightly Release Notes Audit was red on `main` for three nights: v0.2.568 and v0.2.569 shipped without Highlights, What's Changed or the Full Changelog line, which `--fix` cannot add, and v0.2.571's Checksums missed four documentation assets uploaded after the notes | Runs on 2026-12-16, 2026-12-17 and 2026-12-18 (50231363377); notes rewritten 2026-12-18, run 50329026231 green | Verified | Fixed 2026-12-18 |
| F91 | Low | Packaging and Distribution | The rpm route ran `rpmlint /src/pkg/rpm/dot.spec \|\| true`, so lint findings never failed CI, and only the spec was linted: the built package carried 148 errors (139 shebang scripts shipped 0644, README and CHANGELOG installed twice) | Fedora 41 rpmlint 2.6.1 on 2026-12-18; now `rpmlint --strict -r pkg/rpm/dot.rpmlintrc` on the spec and the built rpm: 0 errors, 0 warnings, each filter justified in the rpmlintrc | Verified | Fixed 2026-12-18 |

## 7. The Plan

Every item is marked Kept, Modified, Added or Cut against plan 4.5 (2026-12-07). Plan 4.5's WP IDs stay in brackets; milestone M3 and the done parts of M4 are P0 and P1.1 to P1.7; M4 to M6 are P1; M7 to M10 are P2. Each phase is shippable on its own. Work lands on one `feat/v<next>` branch per release through one PR (the single-release-PR funnel, P0.6); commits are conventional, signed off and signed; a bug fix starts with a test seen to fail. Effort: S up to 3 days, M 1 to 2 weeks, L 3 to 4 weeks (Inferred). Owner: Sebastien Rousseau for every item.

### P0: Critical Fixes and Live Obligations (0.2.567)

| Item | Mark | State | Change | Done When |
| --- | --- | --- | --- | --- |
| P0.1 Hygiene gate for the family (WP-H1) | Kept | Done | Fold topic PRs into the release branch; correct release notes; merge dot-top's Dependabot PR | Notes carry Checksums; dot-top has no Dependabot PR. **Done 2026-12-02:** dot-top #9 merged; dot-top 0 open PRs on 2026-12-09 |
| P0.2 Post-publish audit, automated (WP-L4.6) | Kept | Done | A nightly job checks title, section order, Checksums, the Full Changelog line and no em dash on the latest five releases and corrects them | A malformed release is detected and corrected. **Done 2026-12-07 (v0.2.566, #1500):** `tools/ci/check-release-notes.py`, `release-notes-audit.yml` green 2026-12-08 and 2026-12-09; F29, F81 fixed |
| P0.3 Signed tags checked at release (WP-L4.8) | Kept | Done | The release job refuses a tag that is not signed by a key `install.sh` trusts, before push and on every tag | A tag signed by an untrusted key fails. **Done 2026-12-05 (v0.2.562):** `verify-release-tag.sh`, `verify-tag-signature.yml`; rejects v0.2.558; F31, F69 fixed |
| P0.4 Stop discarding suite failures in CI (WP-Q6.11) | Kept | Done | Remove `\|\| true` after the suite; one `full-suite` nightly leg | `grep -n 'test_runner.sh \|\| true' .github/workflows/*.yml` is empty. **Done:** v0.2.562 (F7), v0.2.566 (F80) |
| P0.5 Release v0.2.567 | Added | Done | Fix the `regression-traceability` failure on #1502, merge it with the Nushell fix and the `ci.yml` path filter fix (F84), tag | `gh release view v0.2.567` shows `dotfiles 0.2.567` and #1502's checks are all green. **Done 2026-12-09:** `a8aa1290`, 26 assets |
| P0.6 Branch and release rules enforced (WP-G8.6) | Modified: now P0 after a fifth recurrence | Done | A Compliance Guard check fails a topic PR to `main` while a `feat/v*` PR is open; `AGENTS.md` states the funnel; #1503 and #1504 fold into the release branch with sign-off | A topic PR to `main` with #1502 open fails CI **Done (v0.2.570, #1518):** `tools/ci/check-release-funnel.py` in Compliance Guard |
| P0.7 Plan at the `dotfiles - Plan` standard (WP-D1) | Modified: WP-D1 Done for plan 4.5; this rewrite adds the new format | Done | Commit this plan as `docs/IMPLEMENTATION-PLAN.md` on a `docs/plan-standard` branch; extend `check-implementation-plan.py` to the 14 headings | The file on `main` has the title `dotfiles - Plan` and the 14 sections; Doc Drift checks them **Done (v0.2.570, #1518)** |
| P0.8 `dot ai` refuses an unknown verb | Added | Done | A single word that is not a verb and is close to one (`upgrade` for `update`) exits non-zero with "did you mean `dot ai update`?" instead of becoming a prompt; real prompts still run | `dot ai upgrade` exits non-zero without starting an agent; `dot ai "fix this"` and `dot ai claude "…"` still run **Done (v0.2.570, #1518):** `tests/regression/test_ai_unknown_verb.sh` |

### P1: Core Architecture and Performance (0.2.568 to 0.2.574)

| Item | Mark | State | Change | Done When |
| --- | --- | --- | --- | --- |
| P1.1 Man pages generated, not committed (WP-B3.1) | Kept | Done | Generate from `plugins/*/dot-plugin.toml` at `make`, install and release; chezmoi generates on apply | `git ls-files '*.1' \| wc -l` is 0. **Done 2026-12-05 (v0.2.562):** 0 on 2026-12-09; F18, F77 fixed |
| P1.2 Completions generated for 5 shells (WP-B3.2) | Kept | Done | Generate bash, zsh, fish, nushell, PowerShell from the manifests | No tracked completion files. **Done (v0.2.562):** F19, F78 fixed |
| P1.3 Install smoke checks the exact tree (WP-B3.4) | Kept | Done | `release-install-smoke.yml` diffs against a 36-path fixture on Ubuntu, macOS, Alpine | An extra installed file fails. **Done (v0.2.562)** |
| P1.4 `make uninstall` leaves nothing (WP-B3.5) | Kept | Done | Assert an empty staging tree after uninstall | Empty on three OSes. **Done (v0.2.562)** |
| P1.5 Every native install route tested (WP-B3.6) | Kept | Done | `install-routes.yml` installs through Homebrew, Scoop, Nix and `npm pack` | Each reports the release version. **Done (v0.2.562):** F23 fixed |
| P1.6 iCloud links converge, report and cover nine folders (WP-I1) | Kept | Done | Derived candidate list, Drop and Safe (D32), counted summary, log cap, `dot system icloud status\|apply`, doctor row | Fresh-machine simulation links on a later pass. **Done (v0.2.562):** F9 to F12 fixed |
| P1.7 Line-level keep marker for version-sync (WP-V1) | Kept | Done | A `version-sync:keep` marker leaves a line alone | A dry-run bump leaves marked lines. **Done (v0.2.562):** F58, F79 fixed; survivor at `version-sync.sh:609` moves to P1.32 |
| P1.8 Minimum-toolchain policy exercised (WP-R1.5) | Kept | Done | Record D2; floors table; run the differential job at each floor | **Done (v0.2.577):** the differential job also runs in a container with the lowest supported toolchain and on PowerShell 7.5.0 |
| P1.9 ADR-019: the split supersedes "single repository" (WP-E1) | Kept | Done | Write ADR-019 (D10, D4's conditions); amend ADR-013, ADR-016; rewrite the ECOSYSTEM.md introduction | **Done (v0.2.570):** `docs/adr/ADR-019-family-repository-split.md`; ADR-013 and ADR-016 point to it since v0.2.577 |
| P1.10 CHANGELOG in Keep a Changelog form (WP-L4.1) | Kept | Done | Convert headings to `## [0.2.566] - 2026-12-07` with groups and compare links; the release script writes the same | **Done (v0.2.570):** `tools/ci/check-changelog.py` passes in CI |
| P1.11 Pre-built binaries across the target matrix (WP-L4.2) | Kept | Done | Cross-compile Go helpers with deterministic tarballs + Cosign/SLSA in `release-package-dot.yml` | **Done (v0.2.577):** six archives with licence texts; CI starts all four programs from each on its own system |
| P1.12 Provenance on every archive (WP-L4.3) | Kept | Done | SHA256SUMS, Sigstore bundle, build provenance, CycloneDX per release | **Done (v0.2.577):** `verify-release.sh` checks immutability, checksums, exact signer and provenance of every installable file, at publication and weekly. One CycloneDX SBOM per release lists the helpers' Go modules; there is none per binary |
| P1.13 Immutable releases (WP-L4.4) | Kept | Done | Draft-first releases; the owner turns the setting on | The API reports `enabled: true`, and v0.2.576 is the first immutable release. `release-attestation-check.yml` fails if a release is not immutable |
| P1.14 Dry run before any new release machinery (WP-L4.5) | Kept | Done | `dry_run` input on every release workflow; a release-workflow PR needs a linked green dry run | **Done (v0.2.577):** Merge Gate waits for a rehearsal on every `feat/v*` pull request: the release's own build, installed by every route. Every publishing workflow has `dry_run`. Signing is rehearsed by hand |
| P1.15 Registry publishing by OIDC only (WP-L4.7) | Kept | Done | npm trusted publishing with `--provenance`; delete long-lived tokens | npm shows provenance; no registry token in secrets **Done:** `npm-publish.yml` uses OIDC with `--provenance`; no npm token in the repository secrets, 2026-12-28 |
| P1.16 Stop compiling Go helpers at apply time (WP-B3.3) | Kept | Done | Install the verified release binaries; build only with `DOT_BUILD_FROM_SOURCE=1` | **Done (v0.2.577):** an apply installs the release's attested binaries, with or without Go. It compiles only for an unreleased or edited source, a failed check, or `DOT_BUILD_FROM_SOURCE=1`, and says why |
| P1.17 Fail-closed verification for install, update and plugins (WP-S7.6) | Kept | Done | Verify signer and provenance on install, update and module install; the one override is named and loud | **Done (v0.2.577):** `dot system update` and `dot config update` apply only a commit signed by a `KEYS.asc` key or by GitHub's merge key, or the newest signed release; the mise route needs a valid build attestation; forks update with a note, or against `dotfiles.allowedSigners`; `dot cli verify` checks installed modules. Override: `DOTFILES_INSECURE=1` |
| P1.18 deb and rpm packages, installed in CI (WP-P5.1) | Kept | Done | `pkg/deb`, `pkg/rpm`; install, use, remove in clean containers | **Done (v0.2.577):** Debian, Ubuntu, Fedora and Alma, with dependencies; lintian errors and `rpmlint --strict` fail the build; both packages are attached to the release |
| P1.19 AUR with real checksums (WP-P5.2) | Kept | Done | Release fills `sha256sums`; `makepkg` and `namcap` in Arch | **Done (v0.2.577):** the template builds nothing until its checksum is filled in; CI builds, lints, installs, runs and removes the package on Arch |
| P1.20 Homebrew, Nix and Scoop tested from the release (WP-P5.3) | Kept | Done | `brew audit --strict`, `nix flake check`, Scoop checkver and install | **Done (v0.2.577):** `brew audit --strict`; Scoop install and `checkver` update; `nix flake check` builds and uses the package |
| P1.21 Container image fully pinned and signed (WP-P5.4) | Kept | Done | Digest-pin every base. No image is published: `pkg/docker/README.md` says why | **Done (v0.2.577):** every `FROM` names a digest; Scorecard's remaining pin finding is elsewhere. Signing and an SBOM for an image wait for a reason to publish one |
| P1.22 Reproducible builds, verified before claimed (WP-P5.5) | Kept | Done | Build twice with `SOURCE_DATE_EPOCH`; fail on SHA-256 diff | **Done (v0.2.577):** the release scripts run twice on two machines; one byte of difference in an archive, the installer, the deb, the rpm or a helper fails |
| P1.23 `docs/packaging.md` complete for maintainers (WP-P5.6) | Kept | Done | Licence, toolchain, pins, offline build, verification, one section per format | **Done (v0.2.577):** CI runs the guide's commands as written on every release pull request (`tools/ci/drill-packager.sh`); a command nobody runs fails |
| P1.24 Distribution submissions (WP-P5.7) | Kept | Next | Agent prepares AUR, nixpkgs, Scoop extras, Debian ITP, Fedora review; the owner sends | At least two distributions carry the package. The owner decided on 2026-12-29 to have it prepared for two, and submits it; P1.18 to P1.23 are done |
| P1.25 Repology badge (WP-P5.8) | Kept | Blocked | Add the badge once two distributions are tracked | Badge replaces the text mention. Blocked on P1.24 |
| P1.26 `supply-chain/` holds real state (WP-S7.2) | Kept | Done | Zero-dep `supply-chain/rust-policy.toml` + `tools/ci/check-rust-supply-chain.py` | **Done (v0.2.577):** an allow-list by name and source; a swap of source fails too |
| P1.27 OSV-Scanner across every lockfile (WP-S7.3) | Kept | Done | Zero-dep `tools/ci/check-osv-lockfiles.py` over `go.sum` and `Cargo.lock` | **Done (v0.2.577):** asks osv.dev on pull requests and weekly; an advisory, or no answer, fails. Covers `go.sum`, `Cargo.lock`, npm, PyPI and `mise.lock`; OSV has no data for `flake.lock` |
| P1.28 Cross-OS differential job (WP-Q6.1) | Kept | Done | Contract suite on macOS, Ubuntu, Alpine, Windows; diff exit codes and output | **Done (v0.2.577):** 231 cases (help, `--json` shape, unknown commands and options, exit codes, stderr) are compared across Ubuntu, macOS, Alpine, Windows, PowerShell 7 and WSL 2; every allowed difference has a reason |
| P1.29 Source-grep baseline from 51 to 0 (WP-Q6.2) | Kept | Done | Replace greps with sandboxed runs, rendered templates, and `# test-kind: structural` | **Done (v0.2.577):** the gate had reported 0 while 294 such lines stood in 67 files, because it read only a list of folders. It now treats every tracked file as source, and all 294 are converted or removed. Limit: it reads lines, so a path passed as an argument escapes it |
| P1.30 One honest coverage lane (WP-Q6.3) | Kept | Done | Drop `cov_exercise_*` from coverage; one behavioural lane at 98% | **Done (v0.2.577):** 98.13% (16,594 of 16,910 lines) by behavioural tests alone; the 333 junk-argument files lost those runs, the 176 that did nothing else are gone, and `Coverage / kcov` is the only lane |
| P1.31 Flake detector reaches its 50-rerun bar (WP-Q6.4) | Kept | Done | Keep 5 runs per OS nightly until 50; expire quarantine entries | **Done (v0.2.577):** 25 green nights to 2026-12-28, 125 runs per system; `check-quarantine.py` in Merge Gate fails an expired quarantine entry. v0.2.578 gives each run a job of its own, and a release pull request one run of the whole suite on macOS |
| P1.32 Mutation: 0 core survivors, 90% on PRs, plugins included (WP-Q6.5) | Kept | Partial | A test per survivor; PR gate raised from 80% to 90% | **Partial (v0.2.577):** pull requests held at 90%, 99.0% in this release (661 of 668); every plugin has a nightly job of its own with a floor of 80% (eleven plugins with code of their own scored, from 87.5% (`ai`) to 100% (`config`, `fleet`, `mcp`, `session`)); the core sample moves on each night. Three samples scored 95.0%, 95.8% and 94.2% on the release branch; the eleven survivors of the first two have tests now, the seven of the third are open. Left: a week without a survivor, and tests for 7 mutants in `scripts/ops/setup.sh` and `lib/dot/theme-state.sh` that the AI policy refused to let an agent write |
| P1.33 Breakage checks against the last release (WP-Q6.7) | Kept | Done | Manifest diff, `--json` schema compatibility, apidiff per Go module | **Done (v0.2.577):** commands, aliases, flags, `--json` schemas and the exported Go API are compared with the last release; an intended break needs an entry with a reason in `tools/ci/breakage-allowed.toml` |
| P1.34 Each feature flag per push, pairwise nightly (WP-Q6.8) | Kept | Done | Read flags from `.chezmoidata.toml`; each alone per push, pairs nightly | **Done (v0.2.577):** each flag alone and every pair is rendered and parsed on each pull request |
| P1.35 Complexity backlog to 0 (WP-Q6.9) | Kept | Done | Worst first, at least 10 offenders per release, one commit each | **Done (v0.2.577):** all three baselines are empty, and CI keeps them so |
| P1.36 Property and metamorphic tests (WP-Q6.10) | Kept | Done | Properties for validators; metamorphic tests for the theme engine | **Done (v0.2.577):** seeded properties cover names, versions, theme colours and contrast, changelog order, and archive and registry paths; removing any one anchor of the validators fails |
| P1.37 Framework invariant without re-running every suite (WP-Q6.12) | Kept | Done | Consume the suites' `RESULTS:` lines | **Done (v0.2.570)** |
| P1.38 README to 450 lines (WP-R1.1) | Kept | Done | Move long sections into the manual; correct gateway claims (F66) | **Done (v0.2.570)** |
| P1.39 API reference (WP-R2.4) | Kept | Done | Generated `docs/reference/API.md` checked by `tools/docs/gen_api_reference.py --check` | **Done (v0.2.577):** `--check` fails when `docs/reference/API.md` is stale or a public shell function has no description |
| P1.40 Migration guides for every competitor (WP-R2.5) | Kept | Done | home-manager, Omarchy, oh-my-zsh and Prezto, mackup, each with a runnable block | **Done (v0.2.577):** CI reads the commands from the guides and runs them against fixture repositories in a sandbox home; Home Manager, Nix and Mackup are stand-ins |
| P1.41 Docs build with warnings denied (WP-R2.6) | Kept | Done | `pages.yml` and `manual-publish.yml` fail on any warning | **Done (v0.2.577):** `tools/docs/ssg-build.py` fails the site on any ssg warning that is not a named false one, `pandoc --fail-if-warnings` fails the manual, and a broken link or anchor already did. It found an empty link and a PDF whose diagrams and ticks were blank |
| P1.42 Scorecard to the one-maintainer maximum (WP-S7.4) | Kept | Partial | Ruleset requiring PRs, checks, signed commits, linear history; CII passing; ceiling in `SECURITY.md` | SAST, Pinned-Dependencies and CII at maximum. **Partial:** SAST 9, Pinned-Dependencies 9, CII 5 (passing); `SECURITY.md` states the ceiling of about 8.6 |
| P1.43 KEYS.asc and WKD kept current (WP-S7.7) | Kept | Done | `verify-gpg-wkd.yml` fails on expiry within 60 days or WKD drift | **Done (v0.2.570)** |
| P1.44 Disclosure runbook kept honest (WP-S7.8) | Kept | Done | Triage budget for AI-found reports; the CRA line | **Done (v0.2.570)** |
| P1.45 Devcontainer boot time measured (WP-G8.4) | Kept | Done | `boot` job in `devcontainer-prebuild.yml`: times `devcontainer up` and `make test-quick` on a runner with nothing cached, into the job summary | **Done (v0.2.577):** 3 min 52 s from nothing cached to a passing `make test-quick`; the job fails above 5 min. **v0.2.578:** package lists fetched once instead of three times; on Intel a slow Ubuntu server can still push it over (5 min 54 s on 2026-12-29, then a pass) |
| P1.46 Speed SLOs measured with zsh-bench (WP-SP1) | Kept | Done | zsh-bench's own measures, on both systems | **Done (v0.2.577):** first prompt 39.1 ms on macOS and 17.9 ms on Ubuntu; `tools/ci/perf-ab-shells.sh` compares every shell (zsh, bash, fish, PowerShell) with `main` on each pull request |
| P1.47 Benchmark history with confidence intervals (WP-SP2) | Kept | Done | Gate on instruction count and peak RSS; 30 runs, median and 95% CI history | **Done (v0.2.577):** 30 runs, median and 95% interval, history per system; instructions and peak memory within 5% of `main` on Linux. A benchmark that hides a failure cannot be merged |
| P1.48 Fresh machine to working shell in 5 minutes (WP-UX1) | Kept | Done | Profile Drill A1; slow steps behind flags; use P1.16's binaries; budget from 20 to 5 min | Drill A1 passes at 5 min on Ubuntu and macOS. Work done twice is gone, stages that do not need each other overlap, and the drill fails above 300 s. Eight runs in a row on `feat/v0.2.577` (2026-12-28): Ubuntu 153 to 212 s, macOS 179 to 258 s, and 179 to 214 s in the four after the last change; 658 and 796 s before. A package mirror as slow as the one of the v0.2.576 drill (794 s for apt alone) can still fail it |
| P1.49 `dot ai`: threads for every agent (WP-UI1) | Added | Partial | Rust on petitcarnets; Claude Code and Codex in their own protocols, others over the Agent Client Protocol, the rest as text; each through `dot ai start`, so sandbox and policy hold | A person starts, answers, stops and resumes a turn with each protocol through the real `dot ai start`; every approval answer is in sight in a quarter of a screen; first frame within 50 ms |
| P1.50 `dot-ui` in Rust (WP-UI2) | Added | Partial | The same pickers, tables and prompts on petitcarnets; release archives for each platform; no Go needed for a terminal program | The tests of the Go program pass against the Rust one, and an apply without Go or Rust installs both from the release |
| P1.51 A speed budget for each command (WP-S1) | Added | Partial | Fewer processes at the start of `dot`, a budget of two to three times the median for each command that reads | `dot-cli-bench` fails a planted slow command, by name |
| P1.52 Names as the standards ask (WP-ST1) | Added | Partial | `check_names.py` of standards v0.0.31 in CI; 364 names to change | The check passes with no list of exceptions |
| P1.53 `dot ai`: many agents, one set of keys (WP-UI3) | Added | Partial | Claude Code's commands and keys for every AI CLI; agents that need the person on top, with the reason; an answer without opening the agent; agents that go on in tmux; undo to an earlier point; a spending or time limit | Each command and key does the same with each protocol; an agent works on after the window closes and is answered from any other window; undo gives the files back; a limit stops a stand-in agent; each category of the scorecard under P1.53 has its 9 |
| P1.54 `dot ai` in its own repository (WP-UI4) | Added | Next | The screen moves to `dot-ai` with its history, and the dotfiles pin a release of it. Then the commands, the roster and the sandbox follow, so that it runs without the dotfiles | A machine without the dotfiles runs a turn, and one with them notices nothing |

### P2: Differentiators Backed by Research (M7 to M10, from 0.2.575 and when unblocked)

| Item | Mark | State | Change | Done When |
| --- | --- | --- | --- | --- |
| P2.1 Org `.github` repository and the nightly family check (WP-G8.3) | Kept | Blocked | Reusable workflows pinned by SHA; forms; Renovate preset; nightly member check filling `docs/ecosystem.toml` | The nightly check fails on a mismatched member. Blocked: the owner creates the repository; its community files are written. Built without it (v0.2.577): `check-family.py` compares versions and `check-family-files.py` compares files, every week |
| P2.2 Plugin template and `dot cli new` (WP-P2T) | Kept | Done | `plugins/cli/libexec/new.sh` (`dot cli new <name> --lang bash\|go\|rust`) | **Done (v0.2.577):** `dot cli new`, and a module from anyone adds `dot <word>` without touching core: signed index, archive digest, and installed files checked before each run. It is not containment |
| P2.3 Family release check (WP-R0) | Modified: a check, not a driver | Done | `tools/release/check-family.py`: the published releases of every member in `docs/family-files.toml`, and the version dotfiles.io installs, against dotfiles' own | Runs every Monday in `release-attestation-check.yml` and as step 4 of `RELEASE_PIPELINE.md`; a member behind, or one that cannot be read, fails (`tests/unit/ci/test_check_family.sh`). **Done 2026-12-28** (v0.2.577): on its first run it found both repositories and the site at v0.2.567, eight releases behind. `family-release.sh`, which only looked for clean checkouts, is deleted. It never tags, pushes or publishes |
| P2.4 Standards track S0 to S3 (WP-S0) | Kept | Done | Every standard a page names has evidence in `docs/security/claims.toml`; the SBOM is validated; the manual is checked for WCAG 2.2 AA | **Done (v0.2.577):** a malformed SBOM fails the release, and a claim without evidence fails every pull request. The claim of SLSA Level 3 for the files was false and is gone. Left to the owner: self-certifying to OpenChain (D20) |
| P2.5 PRIVACY.md and retention (WP-X1) | Kept | Done | `PRIVACY.md` + D22 14d/90d log retention in `log-rotate.sh` | **Done (v0.2.577):** `PRIVACY.md` lists every file kept and for how long; `dot config apply`, `dot sync`, `dot system clean --logs` and the maintenance job remove what is past its time (`test_log_retention_policy.sh`). `dot` makes no recordings |
| P2.6 Migration framework for the split (WP-X2) | Kept | Dropped | None: chezmoi's `run_before`, `run_after` and `run_onchange` hooks already order, record and retry the scripts in `install/migrate/` | **Dropped (2026-12-28):** `lib/dot/migrations.sh` had no caller and added nothing to them, so it was removed. The gaps that were real are closed: `dot doctor rollback state-layout` undoes the state move, and a mise tool that could not be unregistered is retried at the next apply |
| P2.7 Remaining cross-cutting gaps (WP-X3) | Kept | Partial | Windows parity table, family Nix flake, aggregated docs, scripted day, error ids, `llms.txt`, PATH shadow check | Each item's check in CI. **Done (v0.2.577):** parity table from what CI runs (`gen_windows_parity.py`), error ids on standard error (`test_error_ids.sh`, `check-breakage.py`), `llms.txt` (`check-llms-txt.py`), nightly scripted day (`drill-day.sh`), PATH shadow check, home-manager module (`checks.home-module`), `cli/catalog.v1`, `lib/dot/lock.sh`, `log.v1`. **Open:** `dot-top` in the flake; `doc.dotfiles.io/<domain>/`, which needs an organisation-level repository from the owner. Of the 28 commands that were announced and not built, 25 are built, 2 are withdrawn (`dot top`), and `dot secret provider set` is open |
| P2.8 dot-top foundation (WP-T1) | Kept | Partial | Collectors with differential tests; process collector; layout, themes; distro pins it | A signed release installs with mise and stays within 1% of a core and 20 MiB. **Partial:** on Linux and macOS the collectors, the processes and the live view are built, and `make budget` measured 0.57% of a core and 13.6 MiB with 723 processes on Linux. Left: the budget on macOS, themes, a signed release |
| P2.9 Processes, agents and control (WP-T2) | Modified: `dot ai` stays (D34) | Partial | Process table, signals, agents box, prompt-cache health in `dot top` | A process is never signalled by a reused id. **Partial:** built on Linux and macOS with sort, find, tree, detail, the use by agent, and tokens and cache health for Claude Code. The mutation gate is in its CI. Left: the same for other tools |
| P2.10 Hardware depth and history (WP-T3) | Kept | Partial | GPU, power, sensors, PSI; recorder with keyframes; reports | 24 h soak within 30 MB per day. **Partial:** on Linux AMD, Intel and NVIDIA cards (the last two tested on recorded values only), temperatures, power and PSI; on macOS the load of the card; the recorder (75 seconds took 1.7 kB, which is about 2 MB per day) and reports by agent and project. Recordings can be shown again, and reports are by agent, project or model. Left: the 24 h soak |
| P2.11 Extraction wave 1 (WP-P3.1) | Kept | Open | Extract dot-fleet, dot-attest, dot-security, dot-ui, dot-mcp | Each works identically bundled and released on 3 OSes. `dot-ui`, `dot-mcp` and `dot-policy` in v0.2.583 (D42); the shell plugins later (D4) |
| P2.12 Extraction wave 2 (WP-P3.2) | Kept | Open | Extract dot-secret, dot-agent, dot-ai, dot-tool | Contracts consumed from released artefacts. `dot-ai` in v0.2.583 (D42); the others later (D4) |
| P2.13 Extraction wave 3 and the final split (WP-P3.3) | Kept | Blocked | Extract the rest; split into `dot-cli` and `dotfiles` | The distro consumes only `plugins.lock`. Deferred post-M6 (D4) |
| P2.14 OTel GenAI usage export (WP-A1) | Modified: the signed agent audit log is not built, and F56 stays open | Done | `dot ai gateway export`: the gateway's usage log as OTLP JSON spans with the GenAI attribute names, to a file or standard output; nothing is sent | Valid OTLP JSON from a log the gateway's own meter wrote, with no prompt or reply text (`tests/unit/dot-cli/test_ai_gateway_export.sh`). **Done 2026-12-28** (v0.2.577): `export-otel-genai.py`, which read a log nothing writes, is deleted. Not claimed: tamper evidence. A chain kept beside the log can be rewritten by any program running as the user, so it needs an anchor off the machine |
| P2.15 Egress test for the trust promise (WP-A2) | Kept | Done | `tests/unit/qa/test_ai_egress.sh` runs every `dot ai` command in a network of its own (`check-egress-isolation.sh --netns`) and holds the hosts it tries to the table in `docs/AI.md` | **Done (v0.2.577):** a planted unlisted host fails it (F57). Not covered: what the agents, mise and the vendors' installers contact themselves, redirects, and macOS; `docs/AI.md` says so |
| P2.16 Cost detail without the /vibe Python (WP-A3) | Kept | Done | Fold delegate-run detail into `dot ai cost show` in Go | **Done (v0.2.577):** `dot ai cost show --runs`; the skill's own report script is deleted |
| P2.17 Sandboxed agents by default and format translation (WP-N1) | Kept | Partial | Sandbox, incident mode, AI-BOM, budgets, one skill for four agents, controls mapped to ASI01 to ASI10 | A sandboxed agent cannot write outside its worktree, on macOS and Linux. **Built:** `--sandbox` on `dot ai run`, `dot ai start` and `dot agent run` (bubblewrap, `sandbox-exec`); `dot agent mode set MODE --sandbox` makes it the default for you. **v0.2.577:** `dot agent suspend` and `resume`, `export` (CycloneDX), `budget show`, `skill list`, `check` and `install`, and the controls mapped to ASI01 to ASI10. No translation needed: the four agents read one SKILL.md. **Dropped:** egress allow-list, which an agent can ignore; per-directory data classification, which `paths_deny` covers. The sandbox probes pass on Linux and macOS in CI. **Left:** on by default, the owner's choice |
| P2.18 MCP as supply chain (WP-N2) | Kept | Done | `tools/ci/check-mcp-drift.py` version-pin and canonical SHA-256 tool-definition drift auditor | **Done (v0.2.577):** the tool definitions of dot, git and memory are on record; `dot mcp check --tools` reports drift and hidden text, and CI asks our own server. CIMD, RFC 9207 and gateway routing are not built |
| P2.19 Accessible theming everywhere (WP-N3) | Kept | Done | `tools/ci/check-theme-contrast.py` W3C WCAG 2.2 AA/AAA contrast validator | **Done (v0.2.576):** `scripts/theme/audit-palettes.py` holds all 296 themes to AAA in the suite |
| P2.20 Transactional generations (WP-N4) | Kept | Done | Every apply route saves what it changes; `dot doctor rollback` puts it back in one command, checks it, and finishes after a kill (`lib/dot/generations.sh`) | **Done (v0.2.577):** crash-injection tests kill the recording and the rollback at every write; files only, not packages or `run_` scripts. In bash, not `core/transaction`, which is limited to its 16-file demo |
| P2.21 Fleet posture, not push (WP-N5) | Modified: signed with git's SSH key; no device attestation or osquery | Done | `dot fleet posture show`, `export` and `verify`: a report from `dot doctor`, `dot fleet status`, `dot ai inventory` and `dot ai policy check`, signed with `ssh-keygen -Y` and carried across by the user | Verification rejects a changed report, a signer who is not trusted and a stale report; a check that did not run is unknown, never a pass (`tests/unit/fleet/test_fleet_posture.sh`). **Done 2026-12-28** (v0.2.577): `fleet-posture.py`, which claimed controls it never looked at, is deleted |
| P2.22 dot-top reach (WP-T4) | Kept | Open | Optional eBPF, remote hosts over ssh stdio, OTLP export | Each item has a passing fixture within budget. Work in the `dot-top` repository |

### Item Detail

The detail below is each item as it was planned. Where the work turned out different, the tables above say what was built.

#### P0.5. Release v0.2.567

- **Problem:** F82, F84. #1502 has been open since 2026-12-07 and red since 2026-12-08: the `regression-traceability` pre-commit hook fails on a `tests/regression/*.sh` file without its `Regression for:` header. It carries the Nushell start fix for nu 0.117 and the `ci.yml` path filter fix.
- **Change:** add the missing header (or move the test out of `tests/regression/` if it is not a regression test); fold #1503 and #1504 into `feat/v0.2.567` with sign-off (P0.6); merge; tag a signed `v0.2.567`.
- **Files:** the new test under `tests/regression/`, `CHANGELOG.md`, release notes.
- **Interface:** none.
- **Test first:** `pre-commit run regression-traceability --all-files` fails on #1502's head today.
- **Done when:** every check on #1502 is green; `gh release view v0.2.567` shows `dotfiles 0.2.567`, 26 assets, Checksums before Full Changelog.
- **Gate:** Pre-Commit (required); `release-notes-audit.yml`.
- **Breaking:** none.
- **Rollback:** revert the merge; the release can be marked pre-release.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau
- **Done 2026-12-09:** #1502 merged as `a8aa1290`; `dotfiles 0.2.567` published with 26 assets, notes passing the audit; #1503 and #1506 reached `main` directly; #1504 was closed unmerged, superseded by #1506 (the same draft 0.0.58 pin, signed off).

#### P0.6. Branch and Release Rules Enforced (WP-G8.6)

- **Problem:** F47, F83. Topic PRs keep reaching `main` beside an open release PR: #1490, #1492 (2026-12-05), #1505 (2026-12-09); #1503 and #1504 target `main` now, and #1504 fails DCO.
- **Change:** `AGENTS.md` gains the single-release-PR funnel, "rebase, never Update branch" and the local test environment; a Compliance Guard step fails a PR whose base is `main` and whose head is not `feat/v*` while a `feat/v*` PR is open; the layout section is generated from the tree.
- **Files:** `AGENTS.md`, `.github/workflows/compliance-guard.yml`, `tools/ci/check-release-funnel.py` (new).
- **Interface:** none.
- **Test first:** a fixture of open PRs (one `feat/v0.2.567`, one topic) makes the checker exit 0 today; it must exit 1.
- **Done when:** a topic PR to `main` with a `feat/v*` PR open fails Compliance Guard.
- **Gate:** Compliance Guard (required as Compliance Summary).
- **Breaking:** none.
- **Rollback:** revert the step.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P0.7. Plan at the dotfiles - Plan Standard (WP-D1)

- **Problem:** F85. `docs/IMPLEMENTATION-PLAN.md` is plan 4.5 in the retired format; this rewrite exists only as the artifact.
- **Change:** commit this plan as `docs/IMPLEMENTATION-PLAN.md` on `docs/plan-standard`; extend `tools/ci/check-implementation-plan.py` to require the title `dotfiles - Plan` and the 14 numbered headings; link the plan from dot-top's and dotfiles.github.io's READMEs.
- **Files:** `docs/IMPLEMENTATION-PLAN.md`, `tools/ci/check-implementation-plan.py`.
- **Interface:** none.
- **Test first:** the extended checker fails on the plan 4.5 file.
- **Done when:** the checker passes on `main` and the artifact matches the file.
- **Gate:** Doc Drift.
- **Breaking:** none.
- **Rollback:** revert the file.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P0.8. dot ai Refuses an Unknown Verb

- **Problem:** F89. On v0.2.567 `dot ai upgrade` printed "Executing claude with pattern: none" and ran `claude` with the prompt "upgrade": `_ai_other_verb` sends every unmatched first word to `_ai_oneshot` (`plugins/ai/libexec/ai.sh`, the `*) _ai_oneshot "$@" ;;` branch). The verb is `update`. A mistyped verb silently spends a model call: a filter that cannot be honoured must refuse, not return something else.
- **Change:** before the one-shot fallback, when the arguments are a single word that is not in `_AI_VERBS`, not a deprecated form and not an agent name, and it is close to a known verb (same prefix or a small edit distance; `upgrade` maps to `update` as a known synonym), print `dot ai: unknown verb 'upgrade'; did you mean 'dot ai update'?` to stderr and exit 2. A quoted multi-word prompt, `dot ai run …` and `dot ai <agent> "…"` keep their one-shot behaviour. Check the verb list in `plugins/ai/dot-plugin.toml` agrees.
- **Files:** `plugins/ai/libexec/ai.sh`; a new `tests/regression/test_ai_unknown_verb.sh` with a `Regression for:` header (F82's hook); `CHANGELOG.md` (Fixed).
- **Interface:** `dot ai <near-miss verb>` exits 2 with a suggestion on stderr; nothing on stdout.
- **Test first:** with the agent binary stubbed, `dot ai upgrade` invokes the stub today; the test asserts it is not invoked, exit status 2 and the suggestion, and is seen to fail before the change. A second case asserts `dot ai "fix this"` still reaches the stub.
- **Done when:** both cases pass and Test / Mutation kills the mutants on the new branch.
- **Gate:** Reliability Gate; Test / Mutation (required).
- **Breaking:** a one-word prompt that happens to be close to a verb now needs `dot ai run "…"`; release-noted.
- **Rollback:** revert the commit.
- **Start:** `git -C ~/.dotfiles fetch origin && git -C ~/.dotfiles switch -c feat/v0.2.568 origin/main`; this is the first commit on the 0.2.568 release branch.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.8. Minimum-Toolchain Policy Exercised (WP-R1.5)

- **Problem:** F14: the PowerShell floor is undecided and floors are not run.
- **Change:** record D2 in `docs/MINIMUM-TOOLCHAIN.md` with when a floor may rise (release note plus ADR) and a table of Debian stable, Ubuntu LTS, Fedora, macOS current and previous, Windows 11 against bash, zsh, fish, PowerShell and chezmoi; run the differential job at each floor.
- **Files:** `docs/MINIMUM-TOOLCHAIN.md`, `tools/ci/check-readme-toolchain.py`, the differential workflow.
- **Interface:** README Requirements table.
- **Test first:** a floor below what the differential job installs fails the check.
- **Done when:** the check reads floors from `mise.toml`, `install.sh` and the badge, and the differential job runs at each floor.
- **Gate:** Doc Drift and the differential job.
- **Breaking:** raising a floor breaks users below it; release-noted.
- **Rollback:** revert the floor value.
- **Effort:** M · **Depends on:** D2, P1.28 · **Owner:** Sebastien Rousseau

#### P1.9. ADR-019: the Split Supersedes "Single Repository" (WP-E1)

- **Problem:** F49: `docs/ECOSYSTEM.md:10` contradicts D10; ADR-013 and ADR-016 need the amendments the research listed (doctor proposes, core applies; manifest discovery only).
- **Change:** write ADR-019 recording D10 and D4's conditions; amend ADR-013 and ADR-016; rewrite the ECOSYSTEM.md introduction to point at the ADR.
- **Files:** `docs/adr/ADR-019-*.md`, `docs/adr/ADR-013-single-mutation-authority.md`, `docs/adr/ADR-016-plugin-trust-sandbox.md`, `docs/ECOSYSTEM.md`.
- **Interface:** none.
- **Test first:** none beyond the link check (documentation only).
- **Done when:** ADR-019 is merged and `grep -c 'single repository, deliberately' docs/ECOSYSTEM.md` is 0.
- **Gate:** Docs / Link Check (required).
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** D4 · **Owner:** Sebastien Rousseau

#### P1.10. CHANGELOG in Keep a Changelog Form (WP-L4.1)

- **Problem:** F24: headings read `## v0.2.566 (2026-12-07)` (`CHANGELOG.md:5`).
- **Change:** convert every heading to `## [0.2.566] - 2026-12-07` with Added, Changed, Fixed and Security groups and compare links, by script; the release script writes the same form.
- **Files:** `CHANGELOG.md`, the conversion script, the release script.
- **Interface:** none.
- **Test first:** a changelog linter fails on today's file.
- **Done when:** the linter passes in CI and the release notes' Highlights match the section.
- **Gate:** Doc Drift.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.11. Pre-Built Binaries Across the Target Matrix (WP-L4.2)

- **Problem:** F25: no binaries for dot-ui, dot-ai-tui, dot-mcp, dot-policy, dot-ai-serve or the WASM verifier.
- **Change:** GoReleaser for the five Go helpers, release named `<project> <version>`; targets linux gnu and musl static x86_64 and aarch64, darwin arm64 and amd64, windows amd64; the verifier ships as `dot-attest.wasm`; each archive holds binary, man page, completions and both licences.
- **Files:** `.goreleaser.yaml`, release workflows.
- **Interface:** release asset names.

```
<tool>_<ver>_<os>_<arch>.tar.gz
```

- **Test first:** a dry-run check that lists the expected archives fails today.
- **Done when:** a dry run produces every archive; each binary runs `--version` in scratch, alpine, ubuntu and on macOS and Windows runners.
- **Gate:** release dry-run job.
- **Breaking:** none.
- **Rollback:** stop attaching binaries; apply-time builds remain until P1.16.
- **Effort:** L · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.12. Provenance on Every Archive (WP-L4.3)

- **Problem:** F26: the new archives need provenance from the start.
- **Change:** SHA256SUMS, a Sigstore bundle and `actions/attest-build-provenance` per archive; Go build info checked with `go version -m`; `cargo auditable` for the verifier; a CycloneDX SBOM per binary.
- **Files:** release workflows.
- **Interface:** none.
- **Test first:** drill A3 fails on an archive without a bundle.
- **Done when:** drill A3 verifies every new asset.
- **Gate:** `release-attestation-check.yml`.
- **Breaking:** none.
- **Rollback:** revert the workflow steps.
- **Effort:** M · **Depends on:** P1.11 · **Owner:** Sebastien Rousseau

#### P1.13. Immutable Releases (WP-L4.4)

- **Problem:** F27: Immutable Releases is off (`enabled: false`, 2026-12-09) and `security-release.yml` and `manual-publish.yml` upload after publish.
- **Change:** draft-first releases (create a draft, every workflow attaches, then publish); the owner turns on Immutable Releases; `release-attestation-check.yml` asserts assets cannot be replaced.
- **Files:** `.github/workflows/release*.yml`, `security-release.yml`, `manual-publish.yml`, `release-attestation-check.yml`.
- **Interface:** none.
- **Test first:** with the setting on in a dry run, a post-publish upload fails.
- **Done when:** the API reports `enabled: true` and the check passes on the next release.
- **Gate:** `release-attestation-check.yml`.
- **Breaking:** none.
- **Rollback:** the owner turns the setting off; releases published meanwhile stay immutable (irreversible for those).
- **Effort:** S · **Depends on:** the owner · **Owner:** Sebastien Rousseau

#### P1.14. Dry Run Before Any New Release Machinery (WP-L4.5)

- **Problem:** F28.
- **Change:** every release workflow takes `workflow_dispatch` with `dry_run: true` (builds, signs with an ephemeral identity, uploads nothing); a PR touching release workflows needs a linked green dry run on its head.
- **Files:** release workflows; a Compliance Guard check.
- **Interface:** `dry_run` input.
- **Test first:** a release-workflow PR with no dry run passes today.
- **Done when:** that PR fails the check.
- **Gate:** Compliance Guard.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.15. Registry Publishing by OIDC Only (WP-L4.7)

- **Problem:** F30.
- **Change:** npm trusted publishing with `--provenance`; delete any long-lived registry token.
- **Files:** npm publish workflow; repository secrets.
- **Interface:** none.
- **Test first:** the npm package page shows no provenance today (to confirm).
- **Done when:** the page shows provenance and no registry token is in the secrets list.
- **Gate:** the publish workflow fails without OIDC.
- **Breaking:** none.
- **Rollback:** restore a token (not recommended).
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.16. Stop Compiling Go Helpers at Apply Time (WP-B3.3)

- **Problem:** F20: `run_onchange_24` to `27` build four Go helpers on every machine.
- **Change:** install the signed release binaries from P1.11, verified as in P1.17; build from source only with `DOT_BUILD_FROM_SOURCE=1` or when no binary exists for the platform.
- **Files:** `defaults/run_onchange_2[4-7]-*.sh.tmpl`.
- **Interface:** `DOT_BUILD_FROM_SOURCE=1`.
- **Test first:** a fresh apply in a container without Go fails today.
- **Done when:** that apply succeeds and the log shows verification, not a build.
- **Gate:** drill A1.
- **Breaking:** none.
- **Rollback:** set `DOT_BUILD_FROM_SOURCE=1` or revert.
- **Effort:** M · **Depends on:** P1.11, P1.17 · **Owner:** Sebastien Rousseau

#### P1.17. Fail-Closed Verification for Install, Update and Plugins (WP-S7.6)

- **Problem:** F42; plan 2's P2.3 never started.
- **Change:** `install.sh`, `dot system update` and `dot cli install` verify the Sigstore bundle and SLSA provenance with the identity pinned to `sebastienrousseau/<repo>` and its release workflow on `refs/tags/v*`, using a TUF-refreshed trust root; `--insecure` is explicit and logged; plugin install shows the capability diff and asks for consent; the signed module registry (2 modules) uses the same path.
- **Files:** `install.sh`, `lib/dot/verified-download.sh`, `plugins/cli/libexec/registry.sh`, `plugins/system/libexec/system.sh`.
- **Interface:**

```
dot cli install <plugin> [--from <archive> --bundle <json>] [--insecure]
dot cli verify <plugin>
```

- **Test first:** tampered-archive and wrong-signer fixtures install successfully today.
- **Done when:** both fail closed on macOS, Linux and Windows.
- **Gate:** a tamper-rejection test per download path in Enhanced Security Pipeline.
- **Breaking:** an install without a valid signature fails unless `--insecure`; release-noted.
- **Rollback:** `--insecure` per call; revert for all.
- **Effort:** L · **Depends on:** D16 (made) · **Owner:** Sebastien Rousseau

#### P1.18. deb and rpm Packages, Installed in CI (WP-P5.1)

- **Problem:** F32.
- **Change:** one `pkg/nfpm.yaml` fed by the release build produces deb and rpm with FHS paths, man pages, completions and licences; CI installs, runs `dot --version` and `dot doctor --json`, removes them in debian:stable, ubuntu:24.04 and fedora:latest.
- **Files:** `pkg/nfpm.yaml`, a packaging workflow.
- **Interface:** `.deb` and `.rpm` release assets.
- **Test first:** the packaging job fails with no package to install.
- **Done when:** lintian and rpmlint report no errors; both packages attach to the release.
- **Gate:** the packaging workflow.
- **Breaking:** none.
- **Rollback:** stop attaching the packages.
- **Effort:** M · **Depends on:** P1.1, P1.2 (done) · **Owner:** Sebastien Rousseau

#### P1.19. AUR With Real Checksums (WP-P5.2)

- **Problem:** F33: `pkg/aur/PKGBUILD` has one SKIP.
- **Change:** the release fills `sha256sums` from SHA256SUMS; CI runs `makepkg` and `namcap` in an Arch container.
- **Files:** `pkg/aur/PKGBUILD`, release script.
- **Interface:** none.
- **Test first:** `grep -c SKIP pkg/aur/PKGBUILD` is 1 today.
- **Done when:** it is 0 and the Arch job is green.
- **Gate:** the packaging workflow.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.20. Homebrew, Nix and Scoop Tested From the Release (WP-P5.3)

- **Problem:** F34. P1.5 installs each route; nothing audits the formula, flake or manifest.
- **Change:** `brew audit --strict` and a source build; `nix flake check` plus a nixpkgs-style expression; Scoop checkver and an install on Windows.
- **Files:** `pkg/brew`, `pkg/nix`, `pkg/scoop`, the packaging workflow.
- **Interface:** none.
- **Test first:** a broken formula passes today.
- **Done when:** all three are green on each release candidate.
- **Gate:** the packaging workflow.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.21. Container Image Fully Pinned and Signed (WP-P5.4)

- **Problem:** F35.
- **Change:** pin the last base by digest; sign with cosign, attach an SBOM attestation, build multi-arch.
- **Files:** the unpinned `Dockerfile`, the image workflow.
- **Interface:** none.
- **Test first:** Scorecard Pinned-Dependencies lists the unpinned base today (9 on 2026-12-09).
- **Done when:** it lists none and `cosign verify` passes in drill A3.
- **Gate:** OpenSSF Scorecard.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.22. Reproducible Builds, Verified Before Claimed (WP-P5.5)

- **Problem:** F36.
- **Change:** build tarball, deb, rpm and Go binaries twice on separate runners with `SOURCE_DATE_EPOCH`, sorted tar entries and `gzip -n`; compare; on difference upload a diffoscope report and fail.
- **Files:** a reproducibility workflow.
- **Interface:** none.
- **Test first:** the comparison fails on today's tarball if timestamps differ (to confirm).
- **Done when:** two consecutive releases reproduce bit for bit; only then does `docs/packaging.md` say so.
- **Gate:** the reproducibility workflow.
- **Breaking:** none.
- **Rollback:** remove the claim.
- **Effort:** M · **Depends on:** P1.18 · **Owner:** Sebastien Rousseau

#### P1.23. docs/packaging.md Complete for Maintainers (WP-P5.6)

- **Problem:** F37.
- **Change:** licence grant, toolchain policy, pin model (`mise.lock`, `go.sum`, `Cargo.lock`, `flake.lock`), offline build and test with vendored dependencies, signature verification, one section per format.
- **Files:** `docs/packaging.md`.
- **Interface:** none.
- **Test first:** drill A2 fails following today's file.
- **Done when:** drill A2 succeeds using only this file.
- **Gate:** drill A2.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** P1.18, P1.19 · **Owner:** Sebastien Rousseau

#### P1.24. Distribution Submissions (WP-P5.7)

- **Problem:** F38.
- **Change:** the agent prepares AUR publish, a nixpkgs PR, homebrew-core once notable, Scoop extras, a Debian ITP and a Fedora review; the owner sends them; state tracked in `docs/packaging.md`. The recipes for Debian, Fedora, CachyOS, Alpine and Nixpkgs are in v0.2.583, with the command as `dot-cli`, since Graphviz has `dot`. None is sent yet: a recipe names the archive of a release.
- **Files:** `docs/packaging.md`.
- **Interface:** none.
- **Test first:** not applicable (external process).
- **Done when:** at least two distributions carry the package.
- **Gate:** the Repology check in P1.25.
- **Breaking:** none.
- **Rollback:** request removal from each distribution.
- **Effort:** L · **Depends on:** P1.18 to P1.23, the owner · **Owner:** Sebastien Rousseau

#### P1.25. Repology Badge (WP-P5.8)

- **Problem:** F38 consequence: no Repology tracking.
- **Change:** add the badge once Repology tracks at least two distributions.
- **Files:** `README.md`.
- **Interface:** none.
- **Test first:** not applicable.
- **Done when:** Repology tracks at least 2 distributions and the badge replaces the text mention.
- **Gate:** link check.
- **Breaking:** none.
- **Rollback:** remove the badge.
- **Effort:** S · **Depends on:** P1.24 · **Owner:** Sebastien Rousseau

#### P1.26. supply-chain/ Holds Real State (WP-S7.2)

- **Problem:** F39.
- **Change:** cargo-vet (audits, Mozilla and Google imports, exemptions) and `deny.toml` for `lib/wasm-tools`; `go mod verify` plus a written policy on new modules; `mise.lock` and `flake.lock` named as trust inputs; exemptions regenerated on lockfile change.
- **Files:** `supply-chain/`, `lib/wasm-tools/deny.toml`.
- **Interface:** none.
- **Test first:** a new crate without audit passes CI today.
- **Done when:** `cargo vet` passes in CI and that crate fails it.
- **Gate:** Enhanced Security Pipeline.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.27. OSV-Scanner Across Every Lockfile (WP-S7.3)

- **Problem:** F40.
- **Change:** scan `mise.lock`, `flake.lock`, five `go.sum` and `Cargo.lock` per push, beside govulncheck and cargo audit.
- **Files:** a security workflow.
- **Interface:** none.
- **Test first:** a lockfile pinned to a known-vulnerable version passes today.
- **Done when:** it fails the job.
- **Gate:** Enhanced Security Pipeline.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.28. Cross-OS Differential Job (WP-Q6.1)

- **Problem:** F4.
- **Change:** run the contract suite on macOS arm64, Ubuntu (GNU), Alpine (BusyBox, musl) and Windows (PowerShell 7); normalise paths, timestamps and colour; diff exit codes and output; list each allowed difference with its reason in one file.
- **Files:** a differential workflow; `tests/differential/allowed.toml`.
- **Interface:** none.
- **Test first:** an injected BSD and GNU `sed` difference passes today.
- **Done when:** the job is green on 4 runners and that injection fails it.
- **Gate:** the differential workflow, required.
- **Breaking:** none.
- **Rollback:** make the job non-required.
- **Effort:** L · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.29. Source-Grep Baseline From 51 to 0 (WP-Q6.2)

- **Problem:** F2.
- **Change:** replace `install.sh` greps with sandboxed runs (apt, sudo, network stubbed), `.tmpl` greps with `chezmoi execute-template` renders asserted on output, PowerShell greps with `pwsh` runs; structural-by-design files declare `# test-kind: structural`.
- **Files:** `tools/ci/source-grep-baseline.txt`, the listed tests.
- **Interface:** none.
- **Test first:** each replacement test is seen to fail against a seeded mutant before the grep is removed.
- **Done when:** the baseline is empty and the ratchet blocks a new line.
- **Gate:** `tools/ci/check-source-grep-tests.py` in Pre-Commit (required).
- **Breaking:** none.
- **Rollback:** revert per file.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.30. One Honest Coverage Lane (WP-Q6.3)

- **Problem:** F3.
- **Change:** close the lines only junk-argument runs reach; remove `cov_exercise_*`; one behavioural lane at 98%.
- **Files:** `.github/workflows/coverage.yml`, `tests/framework/`.
- **Interface:** none.
- **Test first:** the behavioural lane at 98% fails today (96% floor).
- **Done when:** one floor, 98%, measured without junk-argument runs.
- **Gate:** Coverage.
- **Breaking:** none.
- **Rollback:** restore the second lane.
- **Effort:** M · **Depends on:** P1.29 · **Owner:** Sebastien Rousseau

#### P1.31. Flake Detector Reaches Its 50-Rerun Bar (WP-Q6.4)

- **Problem:** F62.
- **Change:** keep the nightly 5 runs per OS until 50; expire quarantine entries by date.
- **Files:** `.github/workflows/flake-detector.yml`, `tests/quarantine.tsv`.
- **Interface:** none.
- **Test first:** an expired quarantine entry fails CI (exists).
- **Done when:** flake rate under 0.1% over 50 reruns, quarantine empty or within expiry.
- **Gate:** flake-detector.
- **Breaking:** none.
- **Rollback:** none needed.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.32. Mutation: 0 Core Survivors, 90% on PRs, Plugins Included (WP-Q6.5)

- **Problem:** F1, F71: 10 survivors on 2026-12-09, listed with file:line in section 6; the gate cannot run on macOS.
- **Change:** a test per survivor that pins the behaviour; raise the PR gate on changed lines from 80% to 90%; extend the tool to extensionless scripts and each bundled plugin at 80% or more.
- **Files:** tests for `scripts/ops/rollback.sh`, `plugins/secret/libexec/*`, `bin/dot`, `install.sh`, `plugins/cli/libexec/registry.sh`, `scripts/version-sync.sh`; `tools/ci/mutation-test.py`.
- **Interface:** none.
- **Test first:** each new test fails on its mutant (the definition of a kill).
- **Done when:** nightly reports 0 survivors on core, every plugin at least 80%, the PR gate blocks at 90%.
- **Gate:** mutation-nightly and Test / Mutation (required).
- **Breaking:** none.
- **Rollback:** lower the PR floor (recorded, never silent).
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.33. Breakage Checks Against the Last Release (WP-Q6.7)

- **Problem:** F5.
- **Change:** diff every `dot-plugin.toml` against the last tag (a removed command fails without an ADR-020 deprecation entry); backward-compatibility check of each `--json` schema; apidiff or gorelease per Go module.
- **Files:** `tools/ci/check-breakage.py`, a workflow.
- **Interface:** none.
- **Test first:** a seeded removed command, removed field and removed Go symbol each pass today.
- **Done when:** each of the three fails.
- **Gate:** Core and delivery contracts.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.34. Each Feature Flag per Push, Pairwise Nightly (WP-Q6.8)

- **Problem:** F60.
- **Change:** read features from `.chezmoidata.toml`; per push, `chezmoi apply --dry-run` plus smoke with each flag alone; nightly every pair.
- **Files:** a workflow; `tools/ci/feature-matrix.py`.
- **Interface:** none.
- **Test first:** a new flag goes untested today.
- **Done when:** a new flag is covered without editing a workflow.
- **Gate:** Feature Matrix (required).
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.35. Complexity Backlog to 0 (WP-Q6.9)

- **Problem:** F6: 175 shell, 105 Go and 17 Python baseline lines on 2026-12-09, unchanged since 2026-11-29.
- **Change:** worst first, at least 10 offenders per release, each refactor its own commit with no behaviour change.
- **Files:** `tools/ci/complexity-baseline*.txt` and the offending functions.
- **Interface:** none.
- **Test first:** each refactor keeps the suite and mutation score unchanged.
- **Done when:** the three baselines are empty; every function within cyclomatic 10, cognitive 15, Halstead 30, 60 lines.
- **Gate:** Lint / Complexity ratchet (required).
- **Breaking:** none.
- **Rollback:** revert per commit.
- **Effort:** L (runs through every release) · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.36. Property and Metamorphic Tests (WP-Q6.10)

- **Problem:** F61.
- **Change:** property tests for every validator (names, versions, paths, URLs); metamorphic tests for the theme engine (contrast monotonic under a lightness shift, OKLCH round-trips).
- **Files:** `tests/property/`.
- **Interface:** none.
- **Test first:** each property fails on a seeded anchor removal.
- **Done when:** every validator has one.
- **Gate:** Reliability Gate.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.37. Framework Invariant Without Re-Running Every Suite (WP-Q6.12)

- **Problem:** F8: `test_test_framework_invariants.sh` runs every regression suite again.
- **Change:** consume the `RESULTS:` lines the suites print during the normal run.
- **Files:** `tests/regression/test_test_framework_invariants.sh`, `tests/framework/test_runner.sh`.
- **Interface:** none.
- **Test first:** a deliberately miscounted fixture suite must still be caught.
- **Done when:** the fixture is caught and the regression tier's wall time drops by the re-run cost.
- **Gate:** Reliability Gate.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.38. README to 450 Lines (WP-R1.1)

- **Problem:** F13 (827 lines); F66: the "keyless gateway" wording no longer holds.
- **Change:** move remaining long sections into manual chapters with `git mv`; correct gateway claims to match ADR-012.
- **Files:** `README.md`, `docs/guides/*.md`.
- **Interface:** none.
- **Test first:** a line-count assertion in `check-readme-template.py` fails at 827.
- **Done when:** `README.md` is at most 450 lines and `readme_template: pass`.
- **Gate:** Doc Drift.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.39. API Reference (WP-R2.4)

- **Problem:** F15.
- **Change:** shdoc-style comments on exported SDK functions rendered to `docs/api/sdk-sh.md`; gomarkdoc for core, dot-ui, dot-ai-tui, dot-mcp, dot-policy; every schema rendered; published at `doc.dotfiles.io/api/`.
- **Files:** `lib/dot/*.sh`, Go modules, `docs/api/`.
- **Interface:** none.
- **Test first:** an undocumented exported symbol passes today.
- **Done when:** revive's exported rule and the SDK check fail on one; 100% documented.
- **Gate:** Doc Drift.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** L · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.40. Migration Guides for Every Competitor (WP-R2.5)

- **Problem:** F16.
- **Change:** add home-manager, Omarchy, oh-my-zsh and Prezto, mackup; each ends with a runnable block in a fixture directory.
- **Files:** `docs/guides/migrate-*.md`.
- **Interface:** none.
- **Test first:** `make examples` has no block for these today.
- **Done when:** `make examples` executes every guide's block.
- **Gate:** Examples Contract (required).
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.41. Docs Build With Warnings Denied (WP-R2.6)

- **Problem:** F17: ssg 0.0.76 raises three false warnings; an issue is prepared for the owner to file.
- **Change:** `pages.yml` and `manual-publish.yml` fail on any warning; ssg's false ones are named in `tools/docs/ssg-build.py` with the reason.
- **Files:** `.github/workflows/pages.yml`, `manual-publish.yml`.
- **Interface:** none.
- **Test first:** a doc with a broken anchor builds today.
- **Done when:** it fails the build, not only the link check.
- **Gate:** the manual build.
- **Breaking:** none.
- **Rollback:** allow warnings again.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.42. Scorecard to the One-Maintainer Maximum (WP-S7.4)

- **Problem:** F41.
- **Change:** a ruleset on `main` requiring PRs, the required checks, signed commits and linear history, applied to admins; the owner completes CII Best Practices passing, then silver; `SECURITY.md` states the 8.6 ceiling and why.
- **Files:** repository rulesets; `SECURITY.md`.
- **Interface:** none.
- **Test first:** an unsigned commit pushed via PR merges today.
- **Done when:** SAST, Pinned-Dependencies and CII-Best-Practices are at their maximum and `SECURITY.md` states the ceiling.
- **Gate:** OpenSSF Scorecard.
- **Breaking:** contributors must open PRs and sign commits.
- **Rollback:** disable the ruleset.
- **Effort:** M · **Depends on:** the owner for CII · **Owner:** Sebastien Rousseau

#### P1.43. KEYS.asc and WKD Kept Current (WP-S7.7)

- **Problem:** F43; v0.2.559 added both Macs' Secretive keys by hand; the gate is still missing.
- **Change:** `verify-gpg-wkd.yml` fails when a key expires within 60 days or differs from WKD; `pkg/VERIFY.md` covers GPG and Sigstore.
- **Files:** `.github/workflows/verify-gpg-wkd.yml`, `pkg/VERIFY.md`.
- **Interface:** none.
- **Test first:** a fixture key expiring in 30 days passes today.
- **Done when:** it fails; drill A3 passes from VERIFY.md alone.
- **Gate:** verify-gpg-wkd.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.44. Disclosure Runbook Kept Honest (WP-S7.8)

- **Problem:** F44.
- **Change:** add the triage budget for AI-found reports and the non-commercial CRA line (or its replacement if D1 changes).
- **Files:** `SECURITY.md`, the security-policy test.
- **Interface:** none.
- **Test first:** the policy test does not check the CRA line today.
- **Done when:** it checks the SLA table, contact and CRA line.
- **Gate:** Security / Policy Script (required).
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** D1 · **Owner:** Sebastien Rousseau

#### P1.45. Devcontainer Boot Time Measured (WP-G8.4)

- **Problem:** F46.
- **Change:** `devcontainer-prebuild.yml` times `devcontainer up` plus `make test-quick` on a cold runner.
- **Files:** `.github/workflows/devcontainer-prebuild.yml`.
- **Interface:** none.
- **Test first:** a budget assertion of 5 min (fails if exceeded).
- **Done when:** boot to green in at most 5 min, time recorded per run.
- **Gate:** devcontainer-prebuild.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.46. Speed SLOs Measured With zsh-bench (WP-SP1)

- **Problem:** F53: zsh-bench is not in CI and `zsh -i -c exit` is not first-prompt latency.
- **Change:** baseline with zsh-bench in Linux and macOS CI first, then optimise: generated case dispatch, no double interpreter, lazy SDK sourcing, idle-tick hydration, one `_cached_eval` spec generated for four shells; find the unexplained \~21 ms `dot --help` wrapper overhead.
- **Files:** a bench workflow; `defaults/dot_config/zsh/*`; `bin/dot`.
- **Interface:** none.
- **Test first:** a 50 ms first-prompt assertion fails at today's baseline.
- **Done when:** first prompt at most 50 ms and command lag at most 10 ms on both OSes.
- **Gate:** dot-cli-bench with the zsh-bench step.
- **Breaking:** none.
- **Rollback:** revert per change.
- **Effort:** L · **Depends on:** P1.47 · **Owner:** Sebastien Rousseau

#### P1.47. Benchmark History With Confidence Intervals (WP-SP2)

- **Problem:** F54, F70: the wall-time gate failed 5 of 12 runs up to 2026-12-02 and passed 12 of 12 since with no code change; the variance is unseen, not gone.
- **Change:** gate shared runners on instruction count (plus or minus 5%) and peak RSS; record wall time with at least 30 runs, median and 95% CI in a git-backed history per OS; a lint that fails a benchmark which hides a crash.
- **Files:** `benches/`, `perf-baseline.yml`.
- **Interface:** none.
- **Test first:** a benchmark of a crashing command passes the validity lint today.
- **Done when:** history exists per OS and the lint fails that benchmark.
- **Gate:** perf-baseline.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.48. Fresh Machine to Working Shell in 5 Minutes (WP-UX1)

- **Problem:** F55, F75: drill A1 runs 13 to 17 min against 5; the macOS limit of 1,200 s has about 10% margin.
- **Change:** profile drill A1; move slow optional steps behind feature flags (as `rust_dev_tools` did); use P1.16's binaries; tighten the drill budget from 20 to 5 min.
- **Files:** `install.sh`, `install/provision/*`, `.github/workflows/drill-newcomer.yml`.
- **Interface:** feature flags in `.chezmoidata.toml`.
- **Test first:** the drill fails at a 5 min budget today.
- **Done when:** drill A1 passes at 5 min on Ubuntu and macOS.
- **Gate:** drill-newcomer.
- **Breaking:** tools moved behind flags are no longer installed by default; release-noted.
- **Rollback:** raise the budget; turn flags on.
- **Effort:** M · **Depends on:** P1.16 · **Owner:** Sebastien Rousseau

#### P1.49. dot ai: Threads for Every Agent (WP-UI1)

- **Problem:** the owner calls the cockpit cluttered and unusable. It has seven views, and only a streamed text answer: no approvals, no changes, no thread to come back to.
- **Change:** a new program with the list of threads at the left, the conversation in the middle, the project at the right and one box below. A window of any size gets a layout of its own.
- **Files:** `defaults/dot_local/share/dot-ai/src/`, `plugins/ai/libexec/ai/ai-commands.sh`, `docs/AI.md`.
- **Interface:** `dot ai`; `dot ai cost`, `dot ai watch` and `dot ai status` keep their output, byte for byte.
- **Test first:** in a window of 53 columns the Decline answer was cut off.
- **Done when:** as in the table; the tests go through 49 window sizes, and stand-in agents speak each protocol through the real `dot ai start`.
- **Gate:** the crate's tests, clippy (pedantic) and mutation in CI.
- **Breaking:** the views of the old cockpit are gone; what they showed has a command each.
- **Rollback:** the Go program of the previous tag.
- **Effort:** L · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.50. dot-ui in Rust (WP-UI2)

- **Problem:** the pickers need a Go toolchain where no release archive fits, and fewer machines have one than have Rust.
- **Change:** `dot-ui` on petitcarnets; both Rust programs built for Linux (static), macOS and tested there; Go stays for `dot-mcp` and `dot-policy`.
- **Files:** `defaults/dot_local/share/dot-ui/`, `scripts/build/`, `.github/workflows/`, `supply-chain/`.
- **Interface:** the same words, exit codes and output.
- **Test first:** the cases of the Go tests, run against the Rust program.
- **Done when:** as in the table.
- **Gate:** Rust CI, Install Routes.
- **Breaking:** none.
- **Rollback:** the Go program of the previous tag.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.51. A Speed Budget for Each Command (WP-S1)

- **Problem:** one budget covered all commands, so a slow one hid behind it. The sandbox plan alone started about 1,400 processes.
- **Change:** fewer processes; one budget for each command that reads.
- **Files:** `bin/dot`, `lib/dot/`, `tools/ci/`, `.github/workflows/dot-cli-bench.yml`.
- **Interface:** none.
- **Test first:** a planted `sleep` in one command passes today.
- **Done when:** the bench fails it, by name.
- **Gate:** CLI speed.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.52. Names as the Standards Ask (WP-ST1)

- **Problem:** `check_names.py` of standards v0.0.31 finds 364 names that do not say what they mean, most of them tests.
- **Change:** rename them; run the check on every pull request.
- **Files:** `tools/ci/`, `tests/`, `core/`, `defaults/dot_local/`.
- **Interface:** none.
- **Test first:** the check fails today.
- **Done when:** it passes with no list of exceptions.
- **Gate:** Compliance Guard.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.53. dot ai: Many Agents, One Set of Keys (WP-UI3)

- **Problem:** the owner works with several AI CLIs all day, and each has its own commands and keys. `dot ai` adds a third set: Ctrl+D shows changes where Claude Code leaves. An agent ends when its window closes, and a phone cannot reach it.
- **Change:** one table of commands and keys, Claude Code's, translated for each protocol; the list puts what needs the person first and says why; the screen runs in tmux; undo and limits. Nothing else is added: the owner asked not to overload it.
- **Files:** `defaults/dot_local/share/dot-ai/src/`, `plugins/ai/`, `docs/AI.md`.
- **Interface:** `dot ai` and the commands typed after `/`. The old keys of v0.2.581 are gone where Claude Code uses them for something else.
- **Test first:** `/clear` finds nothing in the menu today, and Ctrl+D opens the changes.
- **Done when:** as in the table.
- **Gate:** the crate's tests, clippy (pedantic) and mutation in CI; the proofs of what decides.
- **Breaking:** Ctrl+N, Ctrl+P, Ctrl+K, Ctrl+G, Ctrl+B and Ctrl+D change their meaning.
- **Rollback:** the program of the previous tag.
- **Effort:** L · **Depends on:** P1.49 · **Owner:** Sebastien Rousseau

**Scorecard: `dot ai` 0.2.582 against the others.** The owner's gate of 2026-12-30: 9 or more in each category before 0.2.582 is released. A 9 is given only when its condition was seen to hold; until then the row says what is missing and has no score. The rivals (Claude Code 2.1.358, Codex 0.180.0, Antigravity 1.6.6) are described from their documentation and help texts, not measured. T3 Code, Paperclip, herdr, Agent of Empires and Chasm were studied for features, not scored.

| Category | Condition for a 9 | Closest rival, and what it has | `dot ai` on the branch | State |
|---|---|---|---|---|
| Many agents | Ten agents at once; the one that waits is on top with its reason within 1 s; answered from the list in two keys; 0 wrong agents in 100 answers | Antigravity: a list at the left, answers for commands only | 100 of 100 answers, in mixed order, reached the agent shown and no other; ten that asked were all on top within 0.7 s; `Space`, `y`. With stand-in agents | **9** |
| Undo | Files back to the byte after an edit, a new, deleted or renamed file, a command, a helper; the person's later edit kept; undone again | Claude Code: files its own edit tool changed | All of it, tested on real repositories, with the small files git ignores. A review on 2026-12-30 broke it with 32 trials; the reviewer repeated them after the repair, and none ran a program of the project or lost a file. A turn that a crash cut off is not covered, and the guide says so | **9** |
| Commands and keys | Every command of Claude Code's cheatsheet works with every AI, or says what to do instead; no key approves by accident | Codex: the most of its own | All 36 names of the cheatsheet (read 2026-12-30) are there; 43 commands in all, and 24 more names say what to do instead; none is sent to an AI as a message | **9** |
| Speed and size | First frame within 100 ms and a key within 16 ms (95%), at most 50 MB of its own, at most 10% growth over 8 hours, no load at rest | none publishes numbers | 3.1 ms to the last byte of the first frame, 2.1 ms a key, 0.00% over 20 s, on the owner's Linux computer. Eight hours by the clock on 2026-12-30, 4,080 turns with a stand-in agent: 5.3 MB at the start, 4.7 MB at the end, 33 s of processor time in all. The AI CLIs come on top; four idle ones stay loaded at most | **9** |
| Limits | Money, time and steps stop an agent at work, at most one call of the model over, also after a restart; the cost within 5% | none in interactive use | A limit of $0.01 stopped the real Claude Code after its first call, and the real Codex at $0.0109 after nine. The cost of a Claude session was what Claude Code said (0.0% off, three turns), that of a Codex session what its tokens cost at list prices; Codex names no sum of its own. Time, steps and the restart with stand-in agents. Refused where the cost is not known | **9** |
| Goes on | 20 of 20 turns finish after the window or SSH is killed; the thread is taken up after a reboot | Antigravity and Claude Code: their own apps, through their servers | 40 of 40 turns finished, with stand-in agents, when the window was killed 0.3 s after the message was saved. Closed at the very moment of `Enter`, 81 of 100 messages were saved and 11 stood in the box when the window was opened again. The other 8 were typed, sent and cut off in the same instant: nothing of them had reached the program. Back in 16 ms at most. The phone is not part of v0.2.582 (D41) | A reboot to be tried |
| Approvals and sandbox | Each question shows the whole command; nothing gets out of the sandbox | Codex: a sandbox of its own on three systems | One sandbox for every agent, tested and in part proved; a yes counts once the last line of the question was in sight. On GitHub's Macs (2026-12-30) the real sandbox of macOS held in all 124 checks, none left out, and the tests of the questions passed; with stand-in agents | **9** |
| Any size, any person | Usable at 40x15 and up; no meaning in colour alone; nothing moves when not wanted; a screen reader can follow | Claude Code: a mode for screen readers | Every quarter, third and half of three displays is drawn and answered in tests; `NO_COLOR` and reduced motion work | No screen reader was tried. The owner decided on 2026-12-30 to do it after the release, so this row stays open in 0.2.582 |
| Offline | A whole turn, with an approval, on a computer without a network | Codex: local models | Seen on 2026-12-30 with only the loopback of the computer: Goose with `qwen3.5:4b` on Ollama asked, was allowed with `y`, wrote the file, and the change was listed; 65 s. The guide says how to set it up | **9** |
| First run | From nothing to the first answer in four actions and three minutes | Antigravity | One command, a message, `Enter`, `y`; a missing agent is named with the command to install it | A newcomer to be watched, with the time taken |

Seven of ten categories have their 9. The others need a restart of the computer or a person.

**For a 10**, since v0.2.582 is a part of the image of Beonux: the 9, and what follows, on the public release. A row without it keeps its 9.

| Category | Condition for a 10 |
|---|---|
| Many agents | Every AI of the roster, with every access it has, in every tile of three displays: a turn, a question answered yes and no, a stop, and a turn after it. Runs in CI with stand-ins (`every_ai.rs`); the real Claude Code, Codex, Antigravity and Copilot did it once each |
| Undo | The same with files that git ignores: on the branch, up to 1 MB each. It found two faults of 0.2.581: undo deleted `.env` when the turn had changed `.gitignore`, and gave a private file to everybody |
| Commands and keys | A person who knows one AI CLI finds every key in another without the help |
| Speed and size | A key within 5 ms (95%) in the terminal of Beonux at every size; an agent started within 200 ms by `dot` |
| Limits | The cost within 1% of what each provider says |
| Goes on | A week of daily use without a lost message |
| Approvals and sandbox | Nothing gets out in a review by somebody else |
| Any size, any person | A blind person did a whole turn alone |
| Offline | The own AI of a Beonux, from a fresh image, without a network |
| First run | Three newcomers of three, on Beonux, a Mac and another Linux |

**Tried with the real AIs on 2026-12-30**, through the screen and the sandbox of the branch: Claude Code (80x45) and Codex (53x45) asked, were allowed, wrote the file, stopped within 0.1 s and remembered it. Ollama and Aider answered. Perplexity did too. Copilot (80x45) did the same after its sign-in. So does Antigravity (80x45), which at first wrote the file without asking, and once took 6.4 s to stop. Kimi, Qwen, Amp, Goose and Continue wait for a sign-in or a model on that computer, and say so. Crush was refused by its provider. OpenCode did not answer in 60 s with its local model of 30B. The model of Beonux answered in 0.25 to 0.8 s and stopped in 0.1 s.

What a review by the session of the Beonux terminal found on 2026-12-30, repaired on the branch: an agent could make a repository inside the project whose settings name a program, and the snapshot for undo ran it outside of the sandbox; undo removed what the person had put in the place of a deleted file, and the files of a repository inside the project; the page with all of a question cut long lines at the right edge, and a yes counted although their end was never in sight; a wrong key closed that page, and the next `Esc` stopped the agent.

What these trials found, all repaired on the branch: "auto-accept edits" let Claude and Codex run commands unasked, and now means the same for each AI; Codex asked eight times in one trial to read a file spelled with `~`, which it reads unasked as `/home/…`, and is let to: nine questions became two, and 37 s became 22; Codex was told that all is read-only and gave up in three of four trials instead of asking, and nobody told it to ask the person and not a model of its own; the question before a change was raw data with Copilot and Antigravity, and only the name of the file with Codex; a stop waited for the agent to confirm it, however long that took, and is over within two seconds now; Antigravity, Goose, OpenCode and Qwen changed files without asking in a supervised thread, the last three seen with a stand-in model; a run of Antigravity outside the sandbox took away the sign-in of the one in it; an agent took a second longer to start than it had to (1,070 ms; with the start of the tool itself Claude Code takes 112 ms now, Codex 109 ms and Antigravity 228 ms); `dot ai login` signed nobody in; the sign-ins of Copilot and Antigravity could not be read in the sandbox; a tool that waited for a sign-in showed only the clock; an early `y` went to the agent as a message; inside a tmux the colours were the nearest of 256.

#### P1.55. Session Names That Say Which AI Tool (WP-UI5)

- **Problem:** a session is named after its repository alone, so the name does not say which AI tool runs in it, and two tools cannot work in one repository. The picker matched names by their beginning and could end another session. `tmks` ended agents too.
- **Change:** the names and options of `docs/SESSIONS.md`, in two steps. v0.2.583: the codes, the launcher, the background agents, exact names, `tmks`, the state in the bar and in the picker with a view of the screen, the host's name in front of a remote session's bar, roles for `dot ai start`, and a clean-up that ends only agents that are over. It also has the sessions of other computers in the picker. The rule is in the standards since 2026-12-31 (section 10).
- **Files:** `plugins/ai/roster.toml`, `lib/dot/agent-runtime.sh`, `defaults/dot_local/bin/`, `defaults/dot_config/tmux/`, `docs/SESSIONS.md`.
- **Interface:** `dot-agent-session --role`.
- **Test first:** ending a session that is not there ends another one today.
- **Done when:** no script gives tmux a name without `=`, and every agent's session has a code.
- **Gate:** the unit tests, and the proof of session names.
- **Breaking:** new sessions have new names; one that runs is joined under its old name.
- **Rollback:** revert.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P1.54. dot ai in Its Own Repository (WP-UI4)

- **Problem:** `dot ai` is a part of the dotfiles (D37). Whoever wants it alone has to take all of them. `features.dot_ai = false` already leaves it out.
- **Change:** in two steps, each a release of its own.
  1. The screen. `defaults/dot_local/share/dot-ai` becomes the repository `dot-ai`, with its history. The dotfiles name a tag of it with its commit, and their release builds the program from there into the same signed archive. Nothing changes for a user.
  2. The commands. `plugins/ai`, the roster and the sandbox follow. `dot agent` uses the same sandbox, so it has to be a part that both load. From then on `dot-ai` runs without the dotfiles.
- **Tried on 2026-12-30:** a draft of step 1, on one computer and not published: 74 commits and 160 files. It builds on its own and its 675 tests pass. The tests through the real `dot` are left out there; they stay in the dotfiles.
- **Files:** `defaults/dot_local/share/dot-ai/`, `defaults/run_onchange_25-build-dot-ai.sh.tmpl`, `lib/dot/install-go-helper.sh`, `tools/release/build-go-helpers.sh`; then `plugins/ai/`, `lib/dot/agent-sandbox*.sh`.
- **Interface:** unchanged.
- **Test first:** a build from the pinned tag gives the same bytes as the one from the tree.
- **Done when:** a machine without the dotfiles runs a turn, and one with them notices nothing.
- **Gate:** the crate's own workflow in the new repository; the release rehearsal here.
- **Breaking:** none.
- **Rollback:** the folder of the previous tag.
- **Effort:** S for step 1, L for step 2 · **Depends on:** v0.2.582; the owner creates the repository · **Owner:** Sebastien Rousseau

#### P2.1. Org .github Repository and the Nightly Family Check (WP-G8.3)

- **Problem:** F45.
- **Change:** reusable workflows generalised from today's `reusable-*.yml`, pinned by SHA; issue forms and PR template; a Renovate preset aimed at `feat/v<next>`; a nightly job that reads each member (required files, name equals command, signed latest release, scores, no duplicate charter) and fills `latest_release` in `docs/ecosystem.toml`.
- **Files:** the new repository; `docs/ecosystem.toml`.
- **Interface:**

```
uses: sebastienrousseau/.github/.github/workflows/<name>.yml@<sha>
```

- **Test first:** a member with a mismatched name passes today (no check exists).
- **Done when:** the nightly check fails on it, and a plugin from P2.2 passes every family gate on its first CI run.
- **Gate:** the nightly family workflow.
- **Breaking:** none.
- **Rollback:** callers pin the previous SHA.
- **Effort:** L · **Depends on:** the owner creates the repository · **Owner:** Sebastien Rousseau

#### P2.2. Plugin Template and dot cli new (WP-P2T)

- **Problem:** F63.
- **Change:** a copier `plugin-template` rendering README-TEMPLATE, `.compliance.yml`, `demo.tape`, GNUmakefile, a goreleaser include and a Scorecard step; `dot cli new` wraps `copier copy`; a scheduled `copier update` opens commits on the active release branch; `.rej` files blocked in pre-commit.
- **Files:** `sebastienrousseau/plugin-template`; `plugins/cli/`.
- **Interface:**

```
dot cli new <name> --lang bash|go|rust
```

- **Test first:** a template self-test that renders a plugin and runs every family gate fails while the template does not exist.
- **Done when:** the rendered plugin passes every gate and the Scorecard floor on its first CI run.
- **Gate:** the template self-test.
- **Breaking:** none.
- **Rollback:** delete the template repository.
- **Effort:** L · **Depends on:** P2.1 · **Owner:** Sebastien Rousseau

#### P2.3. Family Release Driver (WP-R0)

- **Problem:** F52.
- **Change:** a release-family workflow and local script that open `feat/v<next>` in every member, bump the one version source, run each gate, draft each CHANGELOG section and release PR, and report status; a version-sync check per repository; a cross-family preflight (same version, signed tags, titles `<project> <VER>`, checksums); one family release page and a deprecation page per version.
- **Files:** `.github` repository; `scripts/release-family.sh`.
- **Interface:** `workflow_dispatch` with `version` and `dry_run`.
- **Test first:** a planted version mismatch across two repositories goes unnoticed today.
- **Done when:** a dry run across dotfiles and dot-top produces correct branches and PRs, and the planted mismatch blocks it.
- **Gate:** the family preflight.
- **Breaking:** none.
- **Rollback:** release members by hand.
- **Effort:** M · **Depends on:** P2.1 · **Owner:** Sebastien Rousseau

#### P2.4. Standards Track S0 to S3 (WP-S0)

- **Problem:** D20's claims need evidence: OpenChain programme, SECURITY.md per ISO/IEC 29147 and 30111, SPDX 2.2.1 validation, CycloneDX 1.6, OpenSSF Best Practices, SLSA L3 verified in preflight, WCAG audit of manuals, ISO 27001 and SOC 2 control map worded "designed to align with, not certified".
- **Change:** one step per family release: S0 (programme document, disclosure runbook, CLI-contract lint), S1 (SPDX validation, CycloneDX 1.6), S2 (OpenChain 5230 and 18974 self-certification, Best Practices passing per repository), S3 (SLSA L3 verified, Scorecard at ceiling, Best Practices silver, WCAG audit).
- **Files:** `.github/docs/compliance/*`; release workflow validation step; docs workflow (axe or pa11y).
- **Interface:** README Security section claim wording.
- **Test first:** a malformed SBOM passes today.
- **Done when:** the validation step blocks it; each claim in a README links its evidence; a red gate removes its claim in the same release.
- **Gate:** release validation; docs accessibility job.
- **Breaking:** none.
- **Rollback:** remove the claim.
- **Effort:** L · **Depends on:** P2.1 · **Owner:** Sebastien Rousseau

#### P2.5. PRIVACY.md and Retention (WP-X1)

- **Problem:** F59.
- **Change:** `PRIVACY.md` in every repository that stores user data, stating what is read and kept, where, for how long (D22), and how to delete it; `dot system clean --logs` enforces retention.
- **Files:** `PRIVACY.md`; `plugins/system/libexec/system.sh`.
- **Interface:** `dot system clean --logs`.
- **Test first:** a 100-day-old cost log survives `dot system clean` today.
- **Done when:** it is removed and `PRIVACY.md` matches the defaults.
- **Gate:** Reliability Gate.
- **Breaking:** old logs beyond retention are deleted; release-noted.
- **Rollback:** raise retention in config.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P2.6. Migration Framework for the Split (WP-X2)

- **Problem:** F64.
- **Change:** each plugin ships numbered run-once migrations with marker files and a rollback, run by `dot system update` and reported by `dot config check`; the first family migration installs `plugins.lock` and keeps old command names as aliases for one release (D23).
- **Files:** `install/migrate/`, `plugins/cli/`, `plugins/config/`.
- **Interface:** `dot config check` migration section.
- **Test first:** a migration run twice changes state twice today (no marker framework).
- **Done when:** a second run is a no-op and each rollback restores the prior state in a test.
- **Gate:** Reliability Gate.
- **Breaking:** none until extraction.
- **Rollback:** each migration's rollback script.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P2.7. Remaining Cross-Cutting Gaps (WP-X3)

- **Problem:** gaps recorded 2026-10-18 without a package: Windows per-domain parity table, family Nix flake with a home-manager module, one docs site at `doc.dotfiles.io/<domain>/`, a nightly family end-to-end "scripted day", stable error ids (`dot.<domain>.E0001`), `llms.txt` per repository, a `dot doctor` check that warns when another `dot` (Graphviz) or a shadowed command comes first on PATH.
- **Change:** one item per family release, each with its own test.
- **Files:** `docs/`, `nix/flake.nix`, `plugins/doctor/`, the docs workflow.
- **Interface:** error ids on standard error; `dot doctor` PATH check.
- **Test first:** a PATH with a fake `dot` ahead goes unreported today.
- **Done when:** each item's check is in CI.
- **Gate:** per item.
- **Breaking:** none.
- **Rollback:** per item.
- **Effort:** L · **Depends on:** P2.1 for the docs site · **Owner:** Sebastien Rousseau

#### P2.8. dot-top Foundation (WP-T1)

- **Problem:** F50 (closed: dot-top v0.2.566, 0 open PRs); the collectors and the distro pin are not confirmed.
- **Change:** cpu, mem, disk and net collectors on Linux and macOS with differential tests against `ps`, `vm_stat` and `netstat`; process collector (Linux dirfd, macOS libproc via purego, `(pid, starttime)` identity); layout engine, presets, box toggles; themes with btop import and `palette.env`; the Go stack gate; the distro pins it with mise and a temporary `top` route.
- **Files:** dot-top `internal/collect/*`, `internal/ui/*`, `.goreleaser.yaml`; dotfiles `plugins/top/dot-plugin.toml`, `mise.toml`.
- **Interface:** `dot top`, `dot top --once --json` (`top-snapshot.v1`).
- **Test first:** the end-to-end benchmark (600 processes, 200x60, 1 s) and the "Series.Push allocates nothing" test fail until the renderer and store meet them.
- **Done when:** a signed release at the family version installs with `mise use github:sebastienrousseau/dot-top`; at most 1% of a core and 20 MiB with motion on.
- **Gate:** dot-top CI (lint, race, fuzz replay, bench).
- **Breaking:** none.
- **Rollback:** unpin.
- **Effort:** L (12 to 15 days) · **Depends on:** D3 (made) · **Owner:** Sebastien Rousseau

#### P2.9. Processes, Agents and Control (WP-T2)

- **Problem:** `dot top` shows the machine, but not which agent uses it. F51, the cockpit in the distro, is settled by D34: it stays, in Rust.
- **Change:** process table with sort, filter, tree and detail; identity-checked signals, renice, suspend; agents box with attribution by cwd and start time; hook events through `dot cli hook`; token split and cache hit rate; prompt-cache health per session with annotated misses; outcome proxies labelled as proxies.
- **Files:** dot-top `internal/agents/*`, `internal/control/*`.
- **Interface:** `dot top --view agents`.
- **Test first:** a PID-reuse fixture is refused; fixture transcripts with a planted model switch, compaction and TTL gap each produce the right annotated miss.
- **Done when:** mutation at least 80% on `internal/control`.
- **Gate:** dot-top CI; dotfiles Reliability Gate.
- **Breaking:** none.
- **Rollback:** revert the dot-top release.
- **Effort:** L (12 to 15 days) · **Depends on:** P2.8 · **Owner:** Sebastien Rousseau

#### P2.10. Hardware Depth and History (WP-T3)

- **Problem:** atop parity and the dashboard features adopted 2026-10-18 (usage history, rate limits, budgets) are absent.
- **Change:** GPU (NVML, amdgpu, i915 and xe, IOReport), power (RAPL, hwmon, IOReport), sensors, PSI and cgroup v2; recorder with zstd frames, periodic keyframes, CRC32C and an hourly index; replay and reports by model, agent or project with CSV and JSON; rate limits and latency from `dot ai gateway stats --json`; budgets and alerts with dot-agent policy; `doctor-check` and `mcp-tool` components.
- **Files:** dot-top `internal/collect/{gpu,power,sensors,psi}`, `internal/record/*`.
- **Interface:** `dot top report --by model|agent|project --period day --json`.
- **Test first:** a round-trip property test and corruption fuzzing of `.dtr` fail before the recorder exists.
- **Done when:** a 24 h soak stays within 30 MB per day; power within 10% of powermetrics and checked against SMC system power on M-series.
- **Gate:** dot-top CI and nightly soak.
- **Breaking:** none.
- **Rollback:** the recorder is off by default (`features.dot_top_record`).
- **Effort:** L (12 to 15 days) · **Depends on:** P2.9 · **Owner:** Sebastien Rousseau

#### P2.11. Extraction Wave 1: dot-fleet, dot-attest, dot-security, dot-ui, dot-mcp (WP-P3.1)

- **Problem:** the least-coupled domains still live in `plugins/`.
- **Change:** extract the five with `git filter-repo`, each starting at the family version on `feat/v<next>`; rename the crate `dot-sys` to `dot-attest`; ship `dot-attest.wasm`; `DOT_PLUGIN_SOURCE=bundled|released` covers the soak; a missing plugin prints `dot cli install <name>` and exits 127.
- **Files:** `plugins/{fleet,attest,security,ui,mcp}`, `lib/wasm-tools`, `defaults/dot_local/share/{dot-ui,dot-mcp}`.
- **Interface:** unchanged command names.
- **Test first:** the compatibility matrix (plugin by core `main` and last release) fails while plugins are bundled only.
- **Done when:** each repository passes its tier gate and works identically bundled and released on 3 OSes.
- **Gate:** nightly family check; compatibility matrix.
- **Breaking:** none for users.
- **Rollback:** `DOT_PLUGIN_SOURCE=bundled`.
- **Effort:** L · **Depends on:** D4, P2.3, P2.2, P1.17 · **Owner:** Sebastien Rousseau

##### The first four, in v0.2.583 (D42)

- **What moves:** the program with its tests, fuzz targets and benchmarks: `dot-ai`, `dot-ui`, `dot-mcp`, `dot-policy`. None of them refers to a file outside its own folder. The history comes along with `git subtree split`.
- **What stays for now:** the shell part of `dot ai`, `dot ui` and `dot mcp`. It sources `lib/dot` and `scripts/`, which need a shared library first.
- **How a user gets it:** the dotfiles name one version and one checksum of each program and install the signed build. `dot ai` can be left out, and then says how to install it.
- **Order:** v0.2.582 is released; the four repositories are made from it; each passes its own checks; the dotfiles install the released programs beside their own copies until both behave the same; the copies are removed.
- **Where it is (2026-12-31):** the four repositories are public, with their history, CI, protected `main` and a release workflow that builds twice, compares, signs and leaves a draft. The program of `dot ai` is called `dot-ai` everywhere, and an old copy is renamed by the next apply. `check-family.py` and `check-family-files.py` read all seven. `tools/release/pin-programs.py` writes `lib/dot/programs.sha256` from the four releases, and takes only files that GitHub attests; `publish-release.sh` refuses a release of the dotfiles until that is done. Next: release the four, name their files, and take the copies out.
- **Done when:** seven repositories carry the same version and release together, and a new computer without any of them installs all four with checked signatures.
- **Rollback:** the copies are still in the history, and the release of v0.2.582 builds them.

##### The other parts, in v0.2.584 and v0.2.585 (D43)

- **What a part loads:** its own folder and the files of the SDK (`$DOT_SDK`), nothing else. `check-plugin-imports.py` refuses a script of the host, a file of another part and a path out of its own folder. None is left (2026-12-31); `dot config` and `dot cli` stay with `dot`, and may start its scripts.
- **How parts reach each other:** by command, through `dot_ask`. A part that is not installed is answered by `dot` itself.
- **v0.2.584:** `dot-fleet`, `dot-attest`, `dot-security`, `dot-secret`, `dot-agent`, `dot-tool` and `dot-session`.
- **v0.2.585:** `dot-theme`, `dot-doctor`, `dot-shell`, `dot-system`, and `dot` (the command, its library and `dot config`).
- **What the dotfiles keep:** one list with the repository, commit, version, licence, paths and SHA-256 of each part. An image is put together from folders on the disk, without a network. `tools/release/parts.py` writes that list and does that; the tree it makes is the same, file for file.
- **What a repository of a shell part holds:** `plugins/<part>/` and the tests that name no other part, each at the path it has here, so the history comes along and a check only lays the repository over a tree of `dot`. Tried on the seven of v0.2.584 (2026-12-31): each comes out and goes back to exactly the same tree, and its own tests pass there (fleet 7, attest 4, security 13, secrets 25, agent 19, tool 7, session 2). Tests that name several parts stay with `dot`, which tests the parts together. Without a part, `dot` says that it is not installed.
- **How a part is released (built 2027-01-01, before the repositories):** `tools/release/pack-part.sh` packs it, the same bytes at any time and in any folder; `try-part.sh` puts the packed file into a `dot` without that part and runs the part's own tests there; one workflow, `reusable-part-release.yml`, does both for every repository, signs, and leaves a draft; `pin-parts.py` writes its file to `lib/dot/parts.sha256`; `dot cli install <part>` installs that file and no other. `pin-parts.py` also refuses a tree in which a part is neither there nor in the list.
- **Done when:** a build from the list alone passes the whole suite, on a computer without a network, and equals the installed tree of the release before it.
- **Open: a check of the posture report that hangs (seen in CI on Linux, 2026-12-31 and 2027-01-01, with v0.2.582).** `dot fleet posture export` waited for 28 minutes. Since v0.2.583 each check ends after five minutes and is then unknown, and the nightly run of the real areas lists what ran. Which check it is, is not known: 20 runs on a busy computer did not hang.
- **Found in a new account of Beonux (2027-01-01), for v0.2.585:** the first zsh of an account shows its prompt after 240 to 310 ms, and its first command takes up to 750 ms, because it writes the caches of starship, mise, zoxide, fzf and of the completions then. Every later start takes about 50 ms. Target: 200 ms, for example with the caches made by the image or by `dot apply`.

#### P2.12. Extraction Wave 2: dot-secret, dot-agent, dot-ai, dot-tool (WP-P3.2)

- **Problem:** roster and event contracts are consumed from the tree, not released artefacts.
- **Change:** extract the four; consumers read `roster.v1` and `agent-event.v1` from released artefacts.
- **Files:** `plugins/{secret,agent,ai,tool}`.
- **Interface:** unchanged.
- **Test first:** contract tests against released schemas fail before release.
- **Done when:** roster and event contracts are consumed from released artefacts.
- **Gate:** contract tests.
- **Breaking:** none.
- **Rollback:** bundled source.
- **Effort:** L · **Depends on:** P2.11 · **Owner:** Sebastien Rousseau

#### P2.13. Extraction Wave 3 and the Final Split (WP-P3.3)

- **Problem:** the remaining domains and the host are still one tree.
- **Change:** extract dot-theme, dot-doctor, dot-system, dot-session, dot-shell, dot-config; split the remainder into `dot-cli` and `dotfiles`; aggregate manuals at `doc.dotfiles.io/<domain>/`.
- **Files:** `plugins/{theme,doctor,system,session,shell,config,cli}`, `bin/dot`, `lib/dot/`.
- **Interface:** `dot` is the `dot-cli` binary.
- **Test first:** the distro installs from `plugins.lock` only, which fails while code is bundled.
- **Done when:** the distro consumes only `plugins.lock` and the compatibility matrix is green.
- **Gate:** nightly family end-to-end job.
- **Breaking:** paths change; P2.6's migrations handle them.
- **Rollback:** pin the last monorepo release.
- **Effort:** L · **Depends on:** P2.12, P2.6 · **Owner:** Sebastien Rousseau

#### P2.14. Signed Agent Audit Log (WP-A1)

- **Problem:** F56 (herdr plan P2.1).
- **Change:** append-only `agent-audit.v1` JSONL per host with every event, policy decision and cost record, hash-chained and signed with the host attestation key; exported as OpenTelemetry GenAI spans through a pinned adapter.
- **Files:** `plugins/ai/`, `plugins/cli/libexec/hook.sh`, `plugins/attest/`.
- **Interface:**

```
dot ai audit verify
dot ai audit export --since <date>
```

- **Test first:** a tampered line passes verification (no verifier exists).
- **Done when:** verify fails on a tampered line and on a removed line.
- **Gate:** Reliability Gate; hook bench stays at p95 30 ms (Linux).
- **Breaking:** none.
- **Rollback:** disable the sink.
- **Effort:** M · **Depends on:** D1 · **Owner:** Sebastien Rousseau

#### P2.15. Egress Test for the Trust Promise (WP-A2)

- **Problem:** F57 (herdr plan P2.4).
- **Change:** a test runs each `dot ai` command under a network namespace or proxy and fails on a connection to a host not named in policy; the README states "no telemetry" with a link to the test.
- **Files:** `tests/integration/test_ai_egress.sh`; `README.md`.
- **Interface:** none.
- **Test first:** a planted call to an unlisted host passes today.
- **Done when:** it fails.
- **Gate:** Reliability Gate (Linux).
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P2.16. Cost Detail Without the /vibe Python (WP-A3)

- **Problem:** F65: detailed delegate reporting still uses `executable_delegate-report`.
- **Change:** fold delegate-run failures and changed files into `dot ai cost show` in Go.
- **Files:** `defaults/dot_local/share/dot-ai-tui/costreport.go`, `plugins/ai/`.
- **Interface:** `dot ai cost show --runs`.
- **Test first:** with the skill removed, the detail view fails today.
- **Done when:** it works with the skill removed.
- **Gate:** Reliability Gate.
- **Breaking:** none.
- **Rollback:** keep the skill.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P2.17. Sandboxed Agents by Default and Format Translation (WP-N1)

- **Problem:** agents run unsandboxed by default; prompt injection succeeds up to 84% (AIShellJack) and 66.5% (IssueTrojanBench), Claimed.
- **Change:** working-directory writes only, egress through an allow-list proxy, no credential stores, with srt, Docker Sandboxes or Apple containers behind one interface; a translator installs one skill or MCP bundle into Claude Code, Codex, Copilot (Agent Plugins 1.0) and OpenCode; per-directory data classification; incident mode `dot agent suspend --all` with an evidence folder; an AI-BOM export as CycloneDX ML-BOM; controls mapped to OWASP ASI01 to ASI10; an optional injection canary suite.
- **Files:** `plugins/agent/`, `plugins/ai/`.
- **Interface:** `dot agent context`, `dot agent export`, `dot agent suspend`, `dot agent budget show`, `dot agent skill install`.
- **Test first:** a sandboxed agent writing outside its worktree succeeds today.
- **Done when:** it is refused on macOS and Linux in a sandbox probe suite.
- **Gate:** sandbox probe suite per OS.
- **Breaking:** agents lose implicit access to credential stores; release-noted.
- **Rollback:** a policy mode that disables the sandbox, logged.
- **Effort:** L · **Depends on:** P1.17 · **Owner:** Sebastien Rousseau

#### P2.18. MCP as Supply Chain (WP-N2)

- **Problem:** MCPTox reports 36.5% average tool-poisoning success (Claimed); MCP servers are not pinned or hashed.
- **Change:** pinned digest plus provenance per server, tool-definition hash drift alerts, a Unicode and hidden-instruction scan; implement spec 2026-07-28 (CIMD, RFC 9207) with header-based routing for gateway policy.
- **Files:** `plugins/mcp/`, `defaults/dot_local/share/dot-mcp/`.
- **Interface:** `dot mcp check`.
- **Test first:** a server whose tool description changes goes unreported today.
- **Done when:** the drift alert fires.
- **Gate:** contract tests.
- **Breaking:** none.
- **Rollback:** disable drift checks.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P2.19. Accessible Theming Everywhere (WP-N3)

- **Problem:** palettes are not guaranteed against WCAG 2.2 on every role pair.
- **Change:** OKLCH generation and gamut mapping, WCAG 2.2 AA and AAA checks per role pair, colour-vision-deficiency simulation, APCA advisory only; outputs to terminals, desktops, Neovim and agent TUIs from `palette.env`.
- **Files:** `plugins/theme/`, `scripts/theme/`.
- **Interface:** `dot theme check`.
- **Test first:** a palette pair below 4.5:1 passes today (to confirm).
- **Done when:** contrast tests fail on it.
- **Gate:** Theme Contracts.
- **Breaking:** some theme colours shift; release-noted.
- **Rollback:** pin the previous palette.
- **Effort:** M · **Depends on:** P1.36 · **Owner:** Sebastien Rousseau

#### P2.20. Transactional Generations (WP-N4)

- **Problem:** rollback is file-level `git reset`, behind Nix generations.
- **Change:** every apply is a generation through `core/transaction`; `dot doctor` rollback over generations with list, diff and switch; crash-injection tests at each write-ahead-log boundary; guarantees stated next to Nix.
- **Files:** `core/`, `scripts/ops/rollback.sh`.
- **Interface:** `dot doctor generation list|diff|set` (verbs per ADR-020).
- **Test first:** a crash mid-apply leaves a half-applied state today.
- **Done when:** crash injection at every boundary recovers.
- **Gate:** Reliability Gate.
- **Breaking:** rollback semantics change; release-noted.
- **Rollback:** keep the git-reset path behind a flag for one release.
- **Effort:** L · **Depends on:** none · **Owner:** Sebastien Rousseau

#### P2.21. Fleet Posture, Not Push (WP-N5)

- **Problem:** fleet is SSH push; no signed posture or osquery integration.
- **Change:** a signed posture report, hardware-bound through ACME `device-attest-01` where possible; an osquery extension and Fleet GitOps snippets; pull-based signed policy bundles; SSH push keeps host verification on by default.
- **Files:** `plugins/fleet/`.
- **Interface:** `dot fleet export --posture`.
- **Test first:** a tampered posture report verifies today (no signature).
- **Done when:** verification rejects it.
- **Gate:** contract tests.
- **Breaking:** none.
- **Rollback:** disable posture export.
- **Effort:** M · **Depends on:** P1.17 · **Owner:** Sebastien Rousseau

#### P2.22. dot-top Reach (WP-T4)

- **Problem:** per-process network, exited-process accounting, remote hosts and OTLP export are absent.
- **Change:** optional eBPF (CAP_BPF); remote hosts over ssh stdio from `dot fleet hosts --json`, nothing listening; OTLP export; local energy rules.
- **Files:** dot-top `internal/collect/ebpf`, `internal/remote`.
- **Interface:** `dot top --host <name>`.
- **Test first:** per item, a user story and its fixture.
- **Done when:** each item has a passing fixture and stays within budget.
- **Gate:** dot-top CI.
- **Breaking:** none.
- **Rollback:** each item is off by default.
- **Effort:** L · **Depends on:** P2.10 · **Owner:** Sebastien Rousseau

### Release Map

| Release | Phase | Items | Breaking | Categories Lifted | Target |
| --- | --- | --- | --- | --- | --- |
| 0.2.557 to 0.2.561 | None (unplanned) | SSH hardening, Secretive keys, release signers, hermetic tests, branding retired | No (v0.2.558 uninstallable, F69) | None measured | Shipped 2026-11-30 to 2026-12-02 |
| 0.2.562 | P0, P1 | P0.3, P0.4, P1.1 to P1.7 (M3) | No | Product, DX and Observability; Verification and Reliability | Shipped 2026-12-05 |
| 0.2.563 to 0.2.565 | None (maintenance) | shellcheck 0.12.0 fixes, agent tmux sessions, standards sync, serde_json advisories | No | None measured | Shipped 2026-12-06 to 2026-12-07 |
| 0.2.566 | P0 | P0.2, F80 | No | Verification and Reliability | Shipped 2026-12-07 |
| 0.2.567 | P0 | P0.5 (P0.6, P0.7 moved to 0.2.568) | No | Verification and Reliability | Shipped 2026-12-09, with dot-top and dotfiles.github.io |
| 0.2.568 to 0.2.569 | P0, P1 (M4) | P0.8, P0.6, P0.7, P1.10 to P1.17 | Yes: unsigned installs fail without `--insecure` (P1.17) | Security and Supply Chain; Architecture and Features | 2027-01 (Inferred) |
| 0.2.570 to 0.2.571 | P1 (M5) | P1.18 to P1.27 | No | Security and Supply Chain; Product, DX and Observability | 2027-01 to 2027-02 (Inferred) |
| 0.2.572 to 0.2.574 | P1 (M6) | P1.8, P1.9, P1.28 to P1.48 | Possibly (floors, flags) | Verification and Reliability; Performance and Resources; Product, DX and Observability | 2027-02 (Inferred) |
| Parallel | P2 (M7) | P2.1 to P2.7 | No | Architecture and Features | 2027-01 to 2027-02 (Inferred) |
| Parallel | P2 (M8) | P2.8 to P2.10 | No | Performance and Resources; Product, DX and Observability | P2.8 2026-12, P2.9 2027-01 (Inferred) |
| Per family release | P2 (M9) | P2.11 to P2.13 | Yes (paths, with migrations) | Architecture and Features | After M6, subject to D4 |
| 0.2.583 | P2 (M9) | P2.11, P2.12: four programs (D42) | No | Architecture and Features | After v0.2.582 |
| 0.2.584 | P2 (M9) | P2.11, P2.12: seven parts (D43); P2.8; SLSA Level 3 | No | Performance and Resources; Security and Supply Chain | After v0.2.583 |
| 0.2.585 | P2 (M9) | P2.13: five parts (D43); P1.24, P2.1 | Yes (paths, with migrations) | Architecture and Features; Product, DX and Observability | With Beonux 0.0.1 |
| Demand-driven | P2 (M10) | P2.14 to P2.22 | Per item | Security and Supply Chain | Each with a user story |

Plan 4.5's map (M4 at 0.2.567 to 0.2.568, M5 at 0.2.569 to 0.2.570, M6 at 0.2.571 to 0.2.573) is Modified: v0.2.567 became a Nushell fix release, so each milestone moves one release later. Every release also clears the hygiene gate first, ships a Keep a Changelog section and standard notes, and passes the 42 required checks.

**This week:** (1) open `feat/v0.2.568` and fix the `dot ai upgrade` fall-through (P0.8); (2) fold #1509 into the branch and add the funnel check (P0.6); (3) commit this plan to the repository (P0.7); (4) start P1.10 (Keep a Changelog). v0.2.567 shipped on 2026-12-09 (P0.5).

## 8. Risks and Trade-offs

| Risk or Trade-off | Likelihood | Impact | Mitigation | Trigger to Act |
| --- | --- | --- | --- | --- |
| Compliance overhead of about 16 repositories at L2 and L3 for one maintainer, multiplied by lockstep releases | High | High | Template, shared workflows, release driver, Renovate; stop after wave 1 if the driver is unreliable (D4) | A family release takes more than one day of owner time |
| Topic PRs keep bypassing the release branch, so releases ship unreviewed changes (F47) | High | Medium | The funnel check (P0.6) | Any topic PR merged to `main` while a `feat/v*` PR is open |
| Agent vendors absorb sandboxing, sessions and policy | Medium | High | Orchestrate above them; emit and consume standards (AGENTS.md, Agent Plugins 1.0, MCP); never a proprietary format | A vendor ships cross-agent policy |
| herdr adds policy or cost itself | Medium | Medium | Keep install, fleet and enforced policy ours; pin hc and contract-test its OpenRPC schema | A herdr release note mentions permissions |
| Agent hook payloads or transcript formats change | High | Medium | Fixtures per agent version; a format probe with an "unrecognised format" state; hooks as a second source | A fixture test fails on a new CLI version |
| Hook latency regresses on every tool call | Medium | Medium | p95 gate (30 ms Linux, 60 ms macOS) | The bench gate turns red |
| Signer identity locks in once mise pins it | Medium | High | D16 recorded before P1.17; no workflow renames after | A release workflow path change is proposed |
| Renaming routes breaks muscle memory and scripts | Medium | Medium | Generated aliases warn for one release; daily shortcuts never change (D23) | Issues about missing commands |
| One compromised plugin destroys the trust story | Low | High | Signatures, capability diff with consent, community trust tier (P1.17) | A registry scan flags a module |
| macOS private power APIs break (IOReport entitlement on macOS 27) | High | Low | Capability interface, n/a with reason, macOS beta CI | A collector fails on a new macOS image |
| Standards claims drift from reality | Medium | Medium | Every claim has a gate; a red gate removes the claim in the same release (P2.4) | Any claim gate turns red |
| Scheduled jobs fail silently (as the maintenance timer did on 2026-10-18, and the corral mirror on 2026-12-09, #1503) | Medium | Medium | `dot system schedule` records each run's exit code; `dot doctor` reports the last failure | A missed or failed scheduled run |
| Wall-time gates go red on runner variance (F70, F75) | Medium | Low | Instruction-count gates (P1.47); a shorter drill (P1.48) | A rerun turns a red gate green with no change |
| Graphviz `dot` shadows the CLI on PATH, or keeps its package out | High | Medium | Doctor check (P2.7), Homebrew conflict note, `dot-cli` in each distribution's package | A user report, or a refused package |

## 9. Not to Build

- Cut a terminal multiplexer: herdr-core or tmux draws terminals; `dot ai` never does (herdr plan rule).
- Cut a Rust or C++ rewrite of the host or dot-top: D14 keeps Go there; the dot-top gate is met in Go. D33 moves only the terminal programs.
- Cut the AI-F8 warm engine pool: measured at 0.1 to 0.35 s off a 1.4 s request, within noise (F67).
- Cut plan 3's R2.1 merge of two ARCHITECTURE documents: they were pointer stubs already (F68).
- Cut organisational AI governance (committees, bias testing, full impact assessments, multi-user engagement metrics): rejected 2026-10-18 for a single-user tool.
- Cut ISO 27001, SOC 2, ISO 42001 or ISO 9001 certification: only "designed to align with" wording (D20).
- Cut Zellij as the primary session backend: it stays second behind tmux.

**Unchanged and still out of scope:** telemetry, paid tiers and open-core seams while D11 stands; languages other than English; gating any local safety feature.

## 10. Definition of Done

The plan is complete when:

- every Engineering Scorecard category and every Repository Standard category meets its 10/10 bar on the default branch;
- every bar's gate is a required status check;
- the last two releases kept every category (no waivers);
- every claim in the README and docs points to the test or benchmark that proves it;
- the ceilings in section 5 are lifted or still recorded with their reason;
- the three acceptance drills pass: A1 newcomer (working shell in 5 min from README Install and Quick Start, `dot doctor --json` 0 errors), A2 packager (offline deb, rpm and AUR from `docs/packaging.md`, lint clean), A3 auditor (every asset verifies from `pkg/VERIFY.md`; a tampered copy and a wrong-signer bundle are rejected).

## 11. Method and Evidence

- **Plan 6 (2026-12-28):** every Done row was checked against the code and its workflow: is there a caller, and can it fail? Scores come from CI runs on the release branch and the commands in section 1. Not done: competitors' figures and outside sources were not checked again; signing in the release rehearsal is still run by hand.
- **Read for plan 5:** plan 4.5 in full (artifact `eee359ad`, version `1796674428-628e`, and `docs/IMPLEMENTATION-PLAN.md` at `d4a77537`, the same text); the open PR descriptions of #1502 to #1505; `docs/adr/`, `mise.toml`, `CHANGELOG.md:5`, `tools/ci/*baseline*.txt`, `pkg/aur/PKGBUILD`, `docs/ECOSYSTEM.md`; the standard's template and the approved model plan; at `d4a77537` on 2026-12-09.
- **Not done:** the owner narrowed this pass to format and consistency while it ran, so the following were skipped: scoring either scorecard from fresh evidence (all scores carried over or mapped, section 5); the repository's own gate (`make verify`, the test suite); a native audit (govulncheck, cargo audit) run locally (CI's govulncheck run was read instead); re-checking competitors' stars and outside sources; markdownlint on the plan; the commit, push and PR of `docs/IMPLEMENTATION-PLAN.md` (the worktree was removed with no commit). The coverage figures, F53 timings and drill times are from earlier plans.

| Command | Result | Date |
| --- | --- | --- |
| `git fetch`; `git worktree add -b docs/plan-standard <wt> origin/main` | Worktree at `d4a77537` (the clone is on `feat/v0.2.555` with uncommitted standards-sync files); later removed, branch deleted, nothing committed | 2026-12-09 |
| `gh release view --json tagName,publishedAt,name,assets` | v0.2.566, 2026-12-07T21:16:24Z, `dotfiles 0.2.566`, 26 assets | 2026-12-09 |
| `gh run list --branch main --limit 30` | 17 workflows success at `d4a77537`; nightly Mutation, Flake Detector, Drift Detection, Release Notes Audit success 2026-12-08 and 2026-12-09 | 2026-12-09 |
| `gh api ".../{dependabot,code-scanning,secret-scanning}/alerts?state=open" --jq length` | 0, 0, 0 | 2026-12-09 |
| `gh issue list`; `gh pr list` | 0 open; 3 open (#1502, #1503, #1504) | 2026-12-09 |
| `gh pr view 1502 1504 --json statusCheckRollup`; `gh run view 48143316479 --log-failed` | #1502 Pre-Commit fails at `regression-traceability`; #1504 Check sign-off fails | 2026-12-09 |
| `gh pr list --state merged --search "merged:>=2026-12-07"` | #1498, #1499, #1500 (releases), #1505 (topic, to `main`) | 2026-12-09 |
| `gh api .../branches/main/protection --jq '.required_status_checks.contexts'` | 42 contexts | 2026-12-09 |
| `gh api .../immutable-releases`; `gh api .../rulesets` | `enabled: false`; one ruleset (no force-push, no deletion), active | 2026-12-09 |
| `curl -s https://api.securityscorecards.dev/projects/github.com/sebastienrousseau/dotfiles` | 8.3, v5.7.0, 2026-12-09T13:23:04Z | 2026-12-09 |
| `gh run view 48221221385 --log` (mutation nightly) | 91.7%, killed 110, survived 10 (listed in F1) | 2026-12-09 |
| `gh run list -w perf-baseline.yml -L 12`; `-w drill-newcomer.yml -L 8`; `-w flake-detector.yml -L 10` | 12 success; 7 success, 1 cancelled; 9 success, 1 failure (2026-11-30) | 2026-12-09 |
| `gh release view <tag> --json body` for v0.2.555, v0.2.562, v0.2.563, v0.2.566 | Each has one `## Checksums` and ends with the Full Changelog line | 2026-12-09 |
| `git ls-files` with `wc -l` by extension | 95,733 non-test lines; 136,528 test lines in 1,209 files; 14,268 Go test lines | 2026-12-09 |
| `wc -l tools/ci/source-grep-baseline.txt tools/ci/complexity-baseline*.txt`; `git grep -l cov_exercise_ -- tests \| wc -l`; `wc -l README.md` | 51; 175, 105, 17; 333; 827 | 2026-12-09 |
| `git ls-files '*.1' \| wc -l`; `grep -c SKIP pkg/aur/PKGBUILD`; `ls docs/adr`; `ls .github/workflows` | 0; 1; 24 ADRs, no ADR-019; 62 workflows | 2026-12-09 |
| `gh api repos/sebastienrousseau/dotfiles --jq .stargazers_count,.forks_count` | 85, 16 | 2026-12-09 |
| `gh release view`, `gh run list`, alerts, PRs for dot-top and dotfiles.github.io | Both v0.2.566 (2026-12-07), default-branch CI green, 0 alerts; dotfiles.github.io has PR #71 open | 2026-12-09 |
| `gh release view v0.2.567 --json publishedAt,assets` in all three repositories; `check-release-notes.py v0.2.567` | 22:07Z 26, 22:24Z 14, 22:40Z 3 assets; dotfiles notes pass | 2026-12-10 |
| `gh run list --branch main` at `a8aa1290`; `gh run view 48464757270 --log` | 23 runs, none failed; mutation 91.7%, the same 10 survivors | 2026-12-10 |
| `gh pr list`; alerts API | 1 open (#1509, to `main`); 0, 0, 0 | 2026-12-10 |
| `gh run view 52316334479 --log` (mutation nightly, `main`) | 99.2%: killed 119, survived 1 | 2026-12-28 |
| `gh run view 52376238345 --log` (the same, release branch) | 95.0%: killed 113, timeout 1, survived 6 | 2026-12-28 |
| `gh run view 52387531312 --log` (the next sample) | 95.8%: killed 115, survived 5 | 2026-12-28 |
| `gh run view 52405242964 --log` (the third sample, and each plugin) | 94.2%: killed 113, survived 7 | 2026-12-28 |
| `python3 tools/release/check-family.py`; `check-family-files.py` | dot-top, dotfiles.github.io and dotfiles.io at 0.2.580; files as the table says | 2026-12-29 |
| `bash tests/framework/test_runner.sh` | 22,541 checks, all passed | 2026-12-28 |

## 12. Family Members

| Repository | Role | Latest Release | Plan Coverage |
| --- | --- | --- | --- |
| `sebastienrousseau/dot-top` | `dot top`, the system and coding-agent monitor (Go) | v0.2.580 (2026-12-29) | This plan, through P2.8 to P2.10 and P2.22; its README does not link the plan |
| `sebastienrousseau/dotfiles` | Lead: the distro and the `dot` CLI | v0.2.580 (2026-12-29) | This plan |
| `sebastienrousseau/dotfiles.github.io` | The dotfiles.io site (ssg, Cloudflare Workers) | v0.2.580 (2026-12-29); the site installs it | This plan, through P2.1 and P2.3 |

## 13. Sources

Repository facts read on 2026-12-09 at `d4a77537` with git and gh. Outside sources were not re-checked for this version; each keeps the date of the plan that read it.

- Read plan 4.5, "dotfiles Implementation Plan" (2026-12-07), [https://claude.ai/artifact/WVwNAkwxEmacD7eXV9cqvY](https://claude.ai/artifact/WVwNAkwxEmacD7eXV9cqvY), and `docs/IMPLEMENTATION-PLAN.md` at `d4a77537`
- Read "Dotfiles Audit and Roadmap" (plans 2 and 3), the same artifact's earlier versions (read 2026-11-29 by plan 4)
- Claimed "dot ai: Implementation Plan to Surpass herdr", [https://claude.ai/artifact/EuyCQgkSUkWWZedQUw9tfm](https://claude.ai/artifact/EuyCQgkSUkWWZedQUw9tfm) (read 2026-11-29 by plan 4; not re-read)
- Claimed "dot Ecosystem Plan" v3 (2026-10-18), [https://claude.ai/artifact/7xJ1RzeGb7hyWJDFc2VZ8N](https://claude.ai/artifact/7xJ1RzeGb7hyWJDFc2VZ8N) (not re-read)
- Claimed "dot-top Plan" v1 (2026-10-18), [https://claude.ai/artifact/LusVdtnA5QkjYC59jXYq7w](https://claude.ai/artifact/LusVdtnA5QkjYC59jXYq7w) (not re-read)
- Claimed "v0.2.520 Branch Audit" (2026-08-30), [https://claude.ai/artifact/6SpYDAvVyyMPuGBdKwwqzH](https://claude.ai/artifact/6SpYDAvVyyMPuGBdKwwqzH) (not re-read)
- Claimed "dot Ecosystem Research" (2026-10-18), [https://claude.ai/artifact/BXDQWmyAaKjwCZYBj7Nn5g](https://claude.ai/artifact/BXDQWmyAaKjwCZYBj7Nn5g) (not re-read)
- Verified OpenSSF Scorecard API for sebastienrousseau/dotfiles and sebastienrousseau/dot-top, 2026-12-09
- Claimed competitor stars and funding in section 4 (dates as given; not re-checked)
- Claimed AIShellJack, IssueTrojanBench and MCPTox success rates (from the 2026-10-18 research; papers not re-opened)
- Claimed Agent Plugins 1.0 (2026-08-06), MCP specification 2026-07-28, EU CRA dates 2026-09-11 and 2027-12-11 (from earlier plans; not re-opened)
- Read `IMPLEMENTATION-PLAN-TEMPLATE.md`, `REPO-STANDARD.md` and the HTML template in sebastienrousseau/standards, 2026-12-09

## 14. Plan History

| Plan Version | Date | Change |
| --- | --- | --- |
| 1 | Before 2026-09-23 | The 0.2.522 audit and milestones M0 to M3 (superseded; M0 done in PR #1134) |
| 2 | 2026-09-23 | Test forensics, mutation experiment, market research, dot-\* target, roadmap P0 to P4; status updated 2026-10-02 |
| 2a | 2026-10-18 | Companion plans: ecosystem v3, dot-top v1, ecosystem research |
| 2b | 2026-11-07 | `dot ai` plan against herdr (Phases 0 to 2, AI-F1 to AI-F14) |
| 3 | 2026-11-25 | Plan to 10/10 with 60 tasks in six waves, re-scored at 7.1; status 2026-11-29 |
| 4 | 2026-11-29 | Rewritten to the first implementation-plan template; six sources merged; findings F1 to F68 |
| 4.1 to 4.4 | 2026-12-02 | v0.2.557 to v0.2.561; M3 built on #1489; F69 to F79; D28 to D32; committed as `docs/IMPLEMENTATION-PLAN.md` |
| 4.5 | 2026-12-07 | M3 shipped in v0.2.562; D3 settled; F29 recurred, F80, F81; WP-L4.6 on #1500 |
| 5 | 2026-12-09 | Rewritten to the dotfiles - Plan standard; facts refreshed at d4a77537. WP-\* mapped to P0.1 to P0.7, P1.1 to P1.48, P2.1 to P2.22 with IDs kept; F82 to F85 added; scores carried over and mapped to the Engineering Scorecard, not re-scored; repository copy not yet committed (P0.7) |
| 5.1 | 2026-12-10 | v0.2.567 family release recorded: P0.5 Done; F82, F84 fixed; F86 to F88 added; F47 evidence extended (#1508, #1509); release map, family table and evidence refreshed; scores not re-measured |
| 5.2 | 2026-12-10 | F89 and P0.8 added: `dot ai` refuses an unknown verb; first task on `feat/v0.2.568` |
| 5.3 | 2026-12-28 | Item states checked against the code: 8 Done items without a caller are Partial, 4 finished items are Done; v0.2.576 scope recorded; scores not re-measured |
| 5.4 to 5.6 | 2026-12-15 to 2026-12-18 | D1, D2 and D4 decided; engineering scored 8.6, the Repository Standard 8.5 |
| 9.2 | 2026-12-30 | The numbers of the release branch in section 1; tasks N12 to N14 and what the night did in section 15. Scores not changed |
| 9.1 | 2026-12-29 | Section 15: the work of the night to 2026-12-30, who does it, what proves it and what each line can reach; proposed to the owner |
| 9 | 2026-12-29 | D33 to D36 and P1.49 to P1.52: the terminal programs in Rust, `dot ai` as threads for every provider, a speed budget for each command, the names of standards v0.0.31; P2.9 keeps `dot ai`; what v0.2.581 cannot reach by itself. Scores not changed: they move when a release has passed |
| 9.7 | 2026-12-31 | D42: four programs move to repositories of their own in v0.2.583, and what moves and what stays. Scores not changed |
| 9.6 | 2026-12-30 | P1.53: conditions for a 10 in each category of `dot ai`; the trials with the real AIs and what they found; tmux and `dot ai` wear the colours of Beonux. Scores not changed |
| 9.5 | 2026-12-30 | Scored again on the public release v0.2.581: 6.2 to 8.0 and 7.3 to 8.4. Six faults that users met are listed with the line each costs |
| 9.4 | 2026-12-30 | D41: the phone moves to a later release and leaves the scorecard of v0.2.582 |
| 9.3 | 2026-12-30 | P1.53: a scorecard of `dot ai` against the other AI CLIs with a condition for each 9, the owner's gate for v0.2.582; four of ten met. Plan scores not changed |
| 9.2 | 2026-12-30 | D37 to D40 and P1.53, for v0.2.582: `dot ai` for many agents with Claude Code's commands and keys, its own repository one version later, agents that a phone reaches, post-quantum SSH only. Scores not changed |
| 8 | 2026-12-29 | v0.2.580 recorded; four audits (137 findings) and what they cost: 6.2 and 7.3; "What 100% Means" defines tested, benchmarked, documented and proved; v0.2.581 is for the findings alone |
| 7 | 2026-12-29 | Both cards scored again by a stricter rule, 7.4 and 7.9; the "Fix Forward" table; the owner's decisions of 2026-12-29 (sandbox by default, `.github` repository, Doc Drift required, family release, the cockpit's move after v0.2.580, packages prepared for two distributions); status of v0.2.578 and v0.2.579 |
| 6 | 2026-12-28 | Every Done row checked against what runs; 21 rows restated, 6 more Done; both cards scored again, 9.0 and 9.0 on the release branch of v0.2.577; stale blockers removed |

## 15. Night Plan, 2026-12-29 to 2026-12-30

**Status:** Approved by the owner on 2026-12-29, with a push of the branch as a draft pull request once the local checks pass, and without work in other repositories. **Window:** 19:30 to 08:00 on 2026-12-30. **Branch:** `feat/v0.2.581`. Every commit is signed and signed off. Nothing is merged or released.

**What you find at 08:00:** all the work of v0.2.581 in this branch, each part with the command that proves it, and a report that names whatever is not finished. **What you will not find:** a 9 in every line. A score here moves only when its check has passed on a public release, and seven lines need something this branch cannot give in one night. The next table says which.

### What Each Line Can Reach

| Line | Today | Tonight | Check at 08:00 | With v0.2.581 | What Is Missing for 9 |
| --- | --- | --- | --- | --- | --- |
| Architecture and Features | 6 | N1 to N5, N7 | The drill on an upgraded machine; no Go terminal program left | 9 | Nothing |
| Performance and Resources | 6 | N4, N8 | `dot_command_bench.sh`: each reading command inside its limit | 8 | `dot top` checks its own budget in its CI (P2.8), in the `dot-top` repository |
| Security and Supply Chain | 6 | N3, N6, N9 | Sandbox tests; uninstall tests; review N6 without an open high finding | 8 | SLSA Level 3: v0.2.581 learns to accept the new signer, the release after it can use it |
| Verification and Reliability | 7 | N3, N7, N8, N12 to N14 | `proofs/OPEN.txt` empty; coverage and mutation limits hold | 8 | Seven nights and 50 runs per system without a fault |
| Product, DX and Observability | 6 | N1, N2, N7 | The 46 findings of audit B, each tried again | 7 | Two distributions accept the package, and two releases without a fault |
| C1 Identity and README | 7 | N7, N10 | `check-readme-template.py --enforce`, `check-doc-facts.py` | 9 | Nothing |
| C2 Documentation | 6 | N1, N7, N10 | The 40 findings of audit C, each tried again | 9 | Nothing |
| C3 Build and Install UX | 6 | N2, N7 | Install and update on each kind of install | 9 | Nothing |
| C4 Releases and Pre-built Binaries | 9 | N2 | Release rehearsal with the Rust programs | 9 | Nothing; it must not fall |
| C5 Packaging and Distribution | 8 | N9 | Packages built and linted | 8 | A distribution accepts the package; the owner submits it |
| C6 Quality Gates in CI | 7 | N3, N4, N8 | No gate passes without measuring | 9 | Nothing |
| C7 Supply Chain and Security | 7 | N9 | The verifier accepts both signers, and refuses a third | 8 | As Security |
| C8 Community and Governance | 8 | None in this branch | None | 8 | Shared workflows in the `.github` repository (P2.1) |

The column "With v0.2.581" is a forecast. It holds only if the check passes on Linux and on macOS, and on the release itself.

### Where the Work Stands at 19:25

| Stream | Agent | Committed | Open |
| --- | --- | --- | --- |
| New `dot ai` screen | Lead | The screen, all sizes, 125 tests; tonight three more that drive it through the real `dot ai start` with stand-ins for Claude Code, Codex and an ACP agent | Data commands behind it, then the switch from Go |
| `dot-ui` and builds | `ui` | The port is finished: 4 commits, not reviewed. By its report a table takes 0.5 ms instead of 21 | Review; never run on macOS or ARM; six test files fail in its copy, each to be explained or fixed |
| Cost, watch, roster | `core` | None yet; about 33 files changed | Everything |
| Lean proofs | `proofs` | 4 commits, not reviewed | 7 of 29 commands without their theorem |
| Speed and names | `audit` | 6 commits, not reviewed | Limits per command, 364 names, the Rust survey |
| Branch | Lead | 205 commits, all with a good signature, none pushed | Full suite, 43 gates, mutation and coverage have not run on the newest commit |

The four helpers were started this evening with the owner's earlier approval. They work in copies of their own; nothing of theirs is in the branch before the lead has reviewed it.

### The Agents

| Agent | Until About 23:00 | After That |
| --- | --- | --- |
| Lead (this session) | N1; reviews each helper's commits | N5 merge, N10 release files, N11 report. The only one who writes to the branch |
| `ui` | N2: the rest of it, then N7 | N7: look at every screen in each size and theme |
| `core` | N1, data commands | N8: tests for faults nobody notices |
| `proofs` | N3 | N8: coverage and skipped tests |
| `audit` | N4 | N7: try the 137 findings again |
| Two reviewers, new | Not started | N6: read the whole change without knowing what the authors think of it |

At most four helpers run at once. The machine has 24 threads but 15 GB of memory, so heavy runs (full suite, mutation, Lean) wait for one another in a queue.

### The Tasks

| ID | Task | Agent | Target | Done When |
| --- | --- | --- | --- | --- |
| N0 | Start: backup branch, note the first commit, tell the helpers the rules of the night | Lead | 19:30 or approval | `git log` shows the backup at the same commit |
| N1 | `dot ai` in Rust, complete: `cost`, `watch`, event log, prices, roster; text output without a terminal; user guide | Lead, `core` | 23:00 | The Rust and Go programs give the same answer on the same input for every data command; tests and clippy pass |
| N2 | `dot-ui` in Rust (written, to be reviewed); both programs built for the six targets, in the release, the packages and CI; ADR-026 | `ui` | 23:00 | Same output as the Go program in the golden tests; staged install tree matches its list; a build without Rust says what to do |
| N3 | The last theorems, and the faults the proofs uncover | `proofs` | 23:00 | `proofs/OPEN.txt` has no command; `lake build` passes without `sorry` and with the standard axioms only; the real code is replayed against each theorem |
| N4 | A limit for every reading command; the 364 names; which shell code Rust should replace, and which not | `audit` | 23:00 | Each case ends with its expected status within two to three times its median; name check reports 0; survey gives a verdict and a measurement for each candidate |
| N5 | Bring the four streams in, one at a time: proofs, audit, core, ui. Then the switch, in one commit, and the Go programs go | Lead | 01:00 | After each stream: its own tests, then the gates it touches. No `bubbletea` left in the tree |
| N6 | Two independent reviews of the whole change: correctness, and security | Reviewers | 03:00 | Every finding is fixed with a test that failed first, or stands in the report with its severity |
| N7 | The 137 findings, each tried again as it was found; every screen looked at in all sizes, dark, light and without colour | `audit`, `ui` | 04:00 | A table with 137 rows: fixed and seen, or open and why |
| N8 | Faults planted in what changed; lines without a test; tests that skip | `core`, `proofs` | 04:30 | At least 90% noticed on the change; coverage at 98% of all shell lines, or the list of what is not covered with reasons |
| N12 | 100% of the lines tested, as the owner asked during the evening: every line that ships, in shell, Go, Python and Rust | `rustq`, `proofs` | 04:30 | The Rust programs' limit in CI goes from 98% to 100%. In every language each line is run by a test, or is in one list with the reason why none can |
| N13 | Every feature has its proof: Lean for the decision of every command, with the real code replayed; Anneal for the decisions in the Rust programs | `proofs`, Lead | 04:30 | `check-proof-coverage.py` counts no feature without a theorem or a contract. `cargo anneal verify` passes for the chosen functions; as Anneal is alpha software and models functions on numbers and flags, the report lists what it cannot reach |
| N14 | Every feature has its benchmark: each command, and in the Rust programs the first frame, a key, a streamed line, a table, the cost report | `audit`, `rustq` | 04:30 | A check fails for a command or a program's feature without a timed case and a limit |
| N9 | The verifier accepts the coming Level 3 signer; the package files for two distributions, ready to submit | `proofs` | 04:30 | Tests with a right, an old and a wrong signer; `lintian` and `rpmlint` clean where installed |
| N10 | Version 0.2.581, changelog, every generated file | Lead | 05:30 | `version-sync.sh --verify`; a second generation changes nothing |
| N11 | The whole proof on the last commit: full suite, 43 gates, Lean, benchmarks, signatures. Then the report and this plan | Lead | 07:30 | The numbers in the report come from that commit |

### The Night by the Clock

| Time | What Happens | Decision at the End |
| --- | --- | --- |
| 19:30 to 23:00 | N1 to N4 side by side; reviews as commits arrive | A stream that is not finished hands over what passes and names the rest |
| 23:00 to 01:00 | N5 | Is the Rust `dot ai` at least equal to the Go one? If not by 03:00, the switch commit is left out, the Go program stays, and the report says so |
| 01:00 to 04:30 | N6 to N9 side by side | No open finding of high severity, or it is the first line of the report |
| 04:30 to 05:30 | N10 | No new feature after this point |
| 05:30 to 07:30 | N11; only faults found by the proof are fixed, and the proof runs again | Last commit at 07:30 |
| 07:30 to 08:00 | The report; nothing changes any more | Your review |

Times are targets. If time runs out, work is left out in this order: the low-severity names of N4, the screens of N7 beyond the six main sizes, N9. Never left out: the high findings, N6, N11.

### Rules of the Night

- Nothing is merged, tagged, released or sent to anyone. The branch is pushed once the local checks pass, as a draft pull request, which the owner allowed.
- No history is rewritten, no branch deleted, no force push.
- No `chezmoi apply`, no `install.sh`, nothing against your real home, `~/.dotfiles` or `~/.ssh`. Tests use a home that is thrown away.
- No prompt goes to a real AI agent from a test, and no tool is installed on this machine, except Anneal in a folder of its own, which the owner allowed. Something else that needs a download waits for you. (This evening a helper's command made `rustup` fetch Rust 1.89 against this rule; it reported that and removed it.)
- A failing check is never silenced: no new exception, no lower limit, no skipped test. If it cannot be fixed, it stands in the report.
- A fault is reproduced first; its test fails before the fix and passes after it.
- When a hook or the permission check refuses a step, the step is left out and reported, not tried another way.
- Your own edit in `fuzz/oss-fuzz/project.yaml` stays as it is, uncommitted.

### What Can Go Wrong

| Risk | What Happens Then |
| --- | --- |
| The usage limit or the machine stops the night | Each task commits in small finished parts, so the branch is always whole; the next session goes on from this table |
| Two streams changed the same lines | They come in one at a time, with tests after each; `proofs` and `core` are the likely pair |
| Something passes on Linux and fails on macOS | It can be seen only in CI. The draft pull request shows it, and the fix is a new commit |
| The Rust programs lack something the Go ones had | The comparison of N1 and N2 shows it; the switch is one commit, so one revert takes it back |
| The change is too large to review in one morning | The report has a reading order: ten places where a decision was made, then the rest by area |

### What the Night Did

| Task | Result on 2026-12-30 |
| --- | --- |
| N1, N2, N5 | Done. `dot ai` and `dot-ui` are Rust programs on petitcarnets; no Go terminal program is left. Not kept from the Go cockpit: stopping a process from the list, and colours in code |
| N3, N13 | 1,010 features have a proof, and `proofs/OPEN.txt` is empty. The last three, `config profile set`, `secret edit` and `secret init`, came on 2026-12-30 in the morning: their model found two faults in the first, and the second, which had never worked, does now |
| N4, N14 | Every command has a timed case with a limit on both systems |
| N6 | Two reviews. One finding of the security review is left out, as a hook refused the step: `age-init.sh` writes the settings file in place |
| N7 | All 137 findings fixed; one fix, `install.sh` run twice on one machine, was not tried again. For B24 the owner chose on 2026-12-30: a word close to an agent's name is refused with "did you mean", and other text stays a prompt. The screens were looked at in six window sizes, dark, light and without colour |
| N8, N12 | Every shell, Python and Rust line is run by a test; nine entries of the Go core run on other systems only. Of the 60 faults that the gate plants, 59 are noticed |
| Macs | The first whole run on a Mac named 25 test files, and its bash 3.2 a few more. Most were faults of the tests. Ten were in `dot`, among them a gateway that waited for DNS, a report that ended when Homebrew failed, and a list of agents that stopped half-way |
| N9 | The verifier accepts the coming signer. The Debian and Fedora files are written; the owner submits them |
| N10, N11 | See the report of the morning: it names the commit, the checks and their results |

### Your Review at 08:00

- **The report:** first what is open, then each line of the first table with its evidence, then the reading order.
- **Try it:** one script that builds this branch in a home that is thrown away and opens the new `dot ai` there.
- **Decide by form:** the pull request, the merge once CI is green, the release, and the package submissions.

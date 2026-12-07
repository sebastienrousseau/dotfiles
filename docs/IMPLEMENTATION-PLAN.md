<!--
Implementation plan template. Global rules: see ~/Code/AGENTS.md (section 13,
"Implementation plans") and ~/Code/REPO-STANDARD.md (the scorecard and rubric
this plan scores against).

One plan per repository, or one per product family when the members release
together (rlg and its satellites, the pain001 family, the *-config packages).
The plan's source of truth is docs/IMPLEMENTATION-PLAN.md in the repository it
governs; the claude.ai web artifact of the same name is a rendered view of it,
updated in the same session as the file.

Rules baked into this shape:
  - Keep every section and its order. A section that does not apply stays, with
    one line: "This section does not apply: <reason>." Never delete it.
  - Title: exactly "{{PROJECT}} Implementation Plan". The H1, the artifact title
    and the <title> element are the same string. No slogans, metaphors, "10/10",
    "&", arrows or em dashes in the title.
  - Dates are ISO 8601 (2026-11-29). Every number carries its source (a command,
    a file:line, a URL) and the date it was measured.
  - One scoring scale: 0 to 10 per category, scored with the REPO-STANDARD.md
    rubric. Unmeasured means excluded from the average, never a 10, and a
    score that rests on trust instead of a gate caps at 8.
  - One state vocabulary for every work item and phase:
    DONE, PARTIAL, NEXT, OPEN, BLOCKED, DROPPED. Each state cell cites evidence
    (PR, tag, commit, command output) or says what blocks it.
  - One severity scale for findings: CRITICAL, HIGH, MEDIUM, LOW.
  - One provenance label per claim: VERIFIED (reproduced by running it),
    READ (confirmed in source or docs at the pinned commit), CLAIMED (stated by
    someone else, not yet checked), INFERRED (a reasoned estimate, labelled so).
  - Status is a dated log, newest first, never paragraphs appended at the end.
    The plan is rewritten in place, never stacked as v1, v2, v3 on one page;
    earlier versions live in git history and in section 15.
  - A plan replaced by another carries the superseded banner at the top and a
    link to its successor until it is deleted.
  - Write like the README tone invariants (AGENTS.md 7.2): active voice,
    concrete claims, no marketing, no filler adjectives, no fabricated metrics.
    Never use the em dash character; use commas, colons or parentheses.
  - Re-verify before acting on anything older than 30 days.
Fill every {{PLACEHOLDER}} from real evidence, then delete this comment's
instructions only in the rendered artifact, never in the repository copy.
-->

# dotfiles Implementation Plan

| Field | Value |
| --- | --- |
| Status | Accepted |
| As of | 2026-12-07 |
| Baseline | `sebastienrousseau/dotfiles` at `cc005844`, release v0.2.565; v0.2.566 in progress (#1500) |
| Scope | The dotfiles monorepo (the `dot` CLI and the configuration distro) and the planned `dot-*` family it splits into, including the already-created `dot-top` repository |
| Owner | Sebastien Rousseau |
| Next review | 2027-01-04, or at v0.2.567, whichever comes first |
| Plan version | 4.5 (history in section 15) |
| View | <https://claude.ai/artifact/WVwNAkwxEmacD7eXV9cqvY> |

## 1. Status

### Status on 2026-12-07

**Plan v4.5.** Milestone M3 shipped in v0.2.562 (2026-12-05, \#1489): man pages and completions generated (F18, F19, F77, F78), the exact install tree and a clean uninstall checked on Ubuntu, macOS and Alpine (F21, F22), every install route tested (F23), the version-sync keep marker (F58, F79), the iCloud links (F9 to F12), no suite exit code discarded (F7), the tag signer check (F69, F31) and this file (F48). Three maintenance releases followed: v0.2.563 (2026-12-06, \#1491: shellcheck 0.12.0 SIGPIPE fixes in 33 tests, a firewalld false positive), v0.2.564 (2026-12-07, \#1498: tmux sessions for interactive agents, the eight `standards` files synced, `serde_json` 1.0.157 for RUSTSEC-2026-0649 and -0650) and v0.2.565 (2026-12-07, \#1499: `standards-sync` 0.0.18, the herdr installer hash). dot-top published its first release, v0.2.565, at the family version, which settles D3.

**F29 recurred:** v0.2.562 and v0.2.563 shipped without `## Checksums`, and the 2026-12-02 correction of v0.2.555 to v0.2.561 put the section after the Full Changelog line (F81). Nothing automated caught either, so v0.2.566 (\#1500) carries WP-L4.6: `tools/ci/check-release-notes.py` and a nightly `release-notes-audit.yml` that checks the latest five releases and rebuilds a missing or stale Checksums section from GitHub's own asset digests. It also carries the F80 fix and the four mise pins the maintainer's machines already run.

| Measure | Value | Change since 2026-12-02 | How it was measured |
|----|----|----|----|
| Release | v0.2.565 (2026-12-07); v0.2.566 open as \#1500 | +4 releases | `gh release list -L 6`, 2026-12-07 |
| REPO-STANDARD / product average | 7.1 / 6.0 | not re-scored; M3 lifts C3 (section 7) | section 7 (2026-11-25 scores) |
| Nightly core mutation score | 91.7% | same | `mutation-nightly.yml` run 47742433597, 2026-12-07 |
| OpenSSF Scorecard | 8.3 (Code-Review 0, Contributors 0, Branch-Protection 3, CII 5, Pinned 9, SAST 9) | same | api.securityscorecards.dev, scan of 2026-12-07T13:34Z |
| Open alerts (Dependabot, code scanning, secret scanning) | 0, 0, 0 | same | `gh api .../alerts?state=open`, 2026-12-07 |
| Open issues / open PRs | 0 / 2 (\#1500 release v0.2.566, \#1501 docs) | \#1489, \#1491, \#1498, \#1499 merged | `gh issue list`, `gh pr list`, 2026-12-07 |
| Default-branch CI on `cc005844` | 23 of 23 workflows green | same | `gh run list -b main`, 2026-12-07 |
| Source-grep / complexity baselines | 51 / 175, 105, 17 lines | same | `wc -l` on `origin/main`, 2026-12-07 |
| Tracked man pages / completion scripts | 0 / 0 (one fish completion template for a helper, one `.keep`) | was 18 / 5 | `git ls-tree -r origin/main`, 2026-12-07 |
| Files calling `cov_exercise_*` / README | 333 / 827 lines | -1 / +1 | `git grep`, `wc -l` on `origin/main`, 2026-12-07 |
| Release assets | 26 on v0.2.562 to v0.2.565 | same | `gh release view --json assets`, 2026-12-07 |
| Releases whose notes fail the audit | 8 of the last 11: v0.2.562 and v0.2.563 lack Checksums; v0.2.555 to v0.2.561 end with Checksums after the Full Changelog line | F29 recurred; F81 | `tools/ci/check-release-notes.py <tag>`, 2026-12-07 |
| `Perf / Baseline` | 12 of the last 12 runs green | was 5 failures in 12 (F70) | `gh run list -w perf-baseline.yml -L 12`, 2026-12-07 |
| Drill A1 | 8 of the last 8 runs green, release tags included | F75 not seen again | `gh run list -w drill-newcomer.yml -L 8`, 2026-12-07 |
| Immutable Releases / rulesets / AUR `SKIP` | off / 1 / 1 | same | `gh api`, `grep -c SKIP pkg/aur/PKGBUILD`, 2026-12-07 |
| Topic PRs merged straight to `main` | 2 (\#1490, \#1492) | F47 recurred | `git log --first-parent 58688eb2..origin/main`, 2026-12-07 |
| Stars | 85 | +1 | `gh api repos/sebastienrousseau/dotfiles`, 2026-12-07 |

#### Plan items whose state changed

| Item | State | Evidence | What is left |
|----|----|----|----|
| Milestone M3 (WP-B3.1, B3.2, B3.4, B3.5, B3.6, I1, Q6.11, V1, D1) | DONE | v0.2.562 (\#1489), all release workflows green | WP-R1.5 (D2) and WP-E1 (D4) move to M6 |
| WP-L4.8 signed tags checked at release | DONE | v0.2.562: `verify-release-tag.sh` in `release.sh` and `verify-tag-signature.yml`; v0.2.563 to v0.2.565 tags passed | Nothing |
| WP-L4.6 post-publish audit | IN REVIEW | \#1500: the checker, 9 cases in `tests/unit/docs/test_release_notes_audit.sh`, the nightly workflow; run read-only on v0.2.555 to v0.2.565 | merge \#1500; the first nightly run corrects the eight releases' notes |
| F80 nightly legs | IN REVIEW | \#1500: one `full-suite` leg replaces the two that ran the same suite | ships in v0.2.566 |
| D3 dot-top's first version | DONE (option A) | dot-top v0.2.565, 2026-12-07, 14 assets for linux, darwin and windows | WP-T1 continues at the family version |
| WP-SP2 / F70 | OPEN | 12 of 12 green since 2026-12-02 with no code change: the variance is still there, only unseen | gate on instruction counts, as planned |
| WP-UX1 / F75 | OPEN | 8 of 8 drills green; the 1,200 s macOS limit still has about 10% margin | shorten the drill |
| WP-G8.6 branch and release rules | NEXT | F47 recurred: \#1490, \#1492 merged straight to `main` | the Compliance Guard check |

### What is left

**Owner actions outside the plan** (each needs you, not an agent), kept from 2026-12-02 and not re-checked:

- Delete the `seb@rousseau-mb-neo` authentication key on GitHub; keep its signing key `rousseau-mb-neo`.
- CachyOS PC: run `cachyos-fido2-login.sh` and add its two FIDO2 keys on GitHub as signing keys; if it will ever sign release tags, add them to `KEYS.asc` and `install.sh` in the same change.
- Confirm the first Secretive-signed commit on rousseau-mbp-m1 shows `G`.
- CleanMyMac: turn off Moonlock real-time protection (its menu item is already off).

**Plan work, in order:**

1. v0.2.566 (\#1500): WP-L4.6 and F80 with the release; after it publishes, the audit's first run corrects v0.2.555 to v0.2.563.
2. Milestone M4 at v0.2.567 to v0.2.568: WP-L4.1, L4.2, L4.3, L4.4, L4.5, L4.7, B3.3 and S7.6.
3. Then M5 and M6 at their new versions; M7 and M8 in parallel; D1, D2 and D4 still open.

**Next:** merge \#1500 and release v0.2.566; then WP-L4.1 (Keep a Changelog) opens M4 on `feat/v0.2.567`.

### Status on 2026-12-02

**Update, later on 2026-12-02 (plan v4.4):** \#1489 (`feat/v0.2.562`, draft) now carries the part of milestone M3 that can be built and proved without CI: WP-B3.2 (completions generated, which fixed F78), WP-B3.4 and WP-B3.5 (the install smoke checks the exact tree and that uninstall leaves nothing, Alpine added), WP-V1 (the version-sync keep marker; its sweep found F79), WP-I1 (with `~/Drop` and `~/Safe` managed again, decision D32), and WP-D1 (this plan is now `docs/IMPLEMENTATION-PLAN.md`, checked by Doc Drift). GitHub Actions had an outage when the work was finished, so their CI has not run yet. WP-B3.6 and WP-Q6.11 are on it too, waiting on that CI; WP-R1.5 and WP-E1 wait on D2 and D4.

Five releases shipped since plan v4, none of them plan work: v0.2.557 (2026-11-30, \#1481), v0.2.558 (published 2026-12-01, \#1482) and v0.2.559 (2026-12-01, \#1484) hardened SSH and moved both Macs to Secure Enclave keys; v0.2.560 (2026-12-02, \#1486) made the tests hermetic and bumped euxis; v0.2.561 (2026-12-02, \#1488) retired the commit and PR branding and fixed Karabiner drift. Wave 3 has not started, so every milestone slides five releases: M3 is now v0.2.562. The plan's own measures did not move: Scorecard, mutation, coverage, complexity, README and man-page counts are what they were on 2026-11-29. Hygiene is clean: no open alerts, issues or PRs, all 23 workflows green on `main` at `58688eb2`, all 12 v0.2.561 release workflows green (Drill A1 after one rerun, F75).

| Measure | Value | Change since 2026-11-29 | How it was measured |
|----|----|----|----|
| Release | v0.2.561 (2026-12-02) | +5 releases | `gh release list -L 6`, 2026-12-02 |
| REPO-STANDARD / product average | 7.1 / 6.0 | not re-scored | section 7 (2026-11-25 scores) |
| Nightly core mutation score | 91.7% (110 killed, 10 survived) | same | `mutation-nightly.yml` run 46803152031, 2026-12-02 |
| OpenSSF Scorecard | 8.3 | same | api.securityscorecards.dev, scan of 2026-12-01T22:06Z |
| Open alerts (Dependabot, code scanning, secret scanning) | 0, 0, 0 | same | `gh api .../{dependabot,code-scanning,secret-scanning}/alerts?state=open`, 2026-12-02 |
| Open issues / open PRs | 0 / 1 (#1489, the v0.2.562 release branch, draft) | \#1470 merged; \#1471, \#1475, \#1477 to \#1480, \#1483 folded and closed; \#1486, \#1488 merged | `gh issue list`, `gh pr list`, 2026-12-02 |
| Default-branch CI on `58688eb2` | 23 of 23 workflows green | green | `gh run list -b main`, 2026-12-02 |
| Source-grep / complexity baselines | 51 / 175, 105, 17 lines | same | `wc -l` on `origin/main`, 2026-12-02 |
| Files calling `cov_exercise_*` / man pages / README | 334 / 18 / 826 lines | same | `git grep`, `git ls-tree`, `wc -l` on `origin/main`, 2026-12-02 |
| Release assets | 26 on v0.2.554 to v0.2.561, same names | F72 not reproduced: v0.2.556 has 26 | `gh release view --json assets`, 2026-12-02 |
| Releases without `## Checksums` | 0 | was 7; notes for v0.2.555 to v0.2.561 corrected 2026-12-02 (F29 closed) | `gh release view --json body`, 2026-12-02 |
| Immutable Releases / rulesets / AUR `SKIP` | off / 1 (no force-push, no deletion) / 1 | same | `gh api`, `grep -c SKIP pkg/aur/PKGBUILD`, 2026-12-02 |
| Stars | 84 | same | `gh api repos/sebastienrousseau/dotfiles`, 2026-12-02 |

#### Releases since plan v4

| Release | What shipped | Plan items touched |
|----|----|----|
| v0.2.557 (2026-11-30, \#1481) | chezmoi deploys `~/.ssh/config` on every machine (`0600`, was ignored); hybrid post-quantum key exchange by excluding the weak families, safe on OpenSSH 8.0 to 10.5; a FIDO2 `id_ed25519_sk` key tried first where it exists; `IgnoreUnknown UseKeychain` for non-Apple OpenSSH; Ice dropped (32 casks); MB Neo's Secretive key in `allowed_signers`; `dot ai proxy` finds an old gateway (#1470); a re-init keeps per-host overrides (#1469); the mutation gate runs mutants in a PID namespace; nightly mutation unblocked; tests stop rewriting `.git/hooks`; the perf-calibration flake fixed | WP-H1 (#1470 shipped, through `main`), P1.1, P1.4 |
| v0.2.558 (published 2026-12-01, \#1482) | macOS uses a Secretive (Secure Enclave) key once `~/.ssh/secretive.pub` exists: ssh offers it first, zsh, bash and fish point `SSH_AUTH_SOCK` at its agent, git signs with it; Secretive cask added, Ghostty dropped; cargo links with `lld` on Linux; 17-case Secretive regression test. **Its tag was signed with a key `install.sh` did not trust, so every install of v0.2.558 fails** (F69). | none; caused F69 |
| v0.2.559 (2026-12-01, \#1484) | both Macs' Secretive keys added to `KEYS.asc` and to the signers embedded in `install.sh`; a test requires every `-secretive` key in `allowed_signers` to be a release signer; all 12 release workflows green, Drill A1 included | WP-S7.7 (keys added by hand), WP-L4.8 (partly) |
| v0.2.560 (2026-12-02, \#1486) | euxis 0.0.19 with its data tree; `standards-sync` exempt from the 7-day release-age delay; CI toolchain installs without mise's lockfile; nightly corral sync stops cloning forks (#1485); `cross-spawn` 7.1.2 pinned in dot-mcp (GHSA-ghv9-86vm-4v8m, critical on Windows); tests drop an inherited `ZDOTDIR`, `prewarm.sh` bounds every host tool with `dot_probe` (30 s) and writes completions atomically | P1.4 (hermetic runner), F74 |
| v0.2.561 (2026-12-02, \#1488) | branding retired (D31): the global `commit-msg` hook drops the "THE ARCHITECT / THE ENGINE" footer, whose `---` line made `git format-patch` and `git am` drop every trailer after it (F76), and adds `Assisted-by` only in the owner's own repositories; the `prepare-commit-msg` branding hook, `pr-signature.yml` and the PR template's signature block removed, and the required check "Verify PR description signature" dropped from branch protection; chezmoi deploys `~/.config/karabiner` as `0700`, matching Karabiner-Elements 17, so `dot doctor` stops reporting drift | WP-G8.6 (branch protection changed by hand), F76 |

#### Plan items whose state changed

| Item | State | Evidence | What is left |
|----|----|----|----|
| WP-H1 hygiene gate | DONE | dot-top \#9 merged (`96877cee`); Checksums added to v0.2.555 to v0.2.561; F73 fixed on \#1489 | dot-top's one open alert is Scorecard's CII Best Practices badge, an owner action (section 8) |
| P1.1 mutation gate | DONE | nightly unblocked on Ubuntu 24.04 (v0.2.557); green 2026-12-02 at 91.7% | survivors in WP-Q6.5; the gate cannot run on macOS (F71) |
| P1.4 sandbox, differential, property | PARTIAL | mutants run in a PID namespace (v0.2.557); tests drop `ZDOTDIR` and cannot hang on a host tool (v0.2.560) | WP-Q6.1, WP-Q6.10, WP-Q6.4 |
| WP-S7.7 KEYS.asc kept current | PARTIAL | two Secretive keys added by hand in v0.2.559 after the v0.2.558 break | the expiry and WKD gate; F69's pre-publish check |
| WP-L4.8 signed tags checked at release | IN REVIEW | \#1489: `tools/ci/verify-release-tag.sh` runs the installer's check; `release.sh` deletes a failing tag before pushing; `verify-tag-signature.yml` runs it on every tag; rejects v0.2.558 with its own signers | ships in v0.2.562 |
| WP-G8.6 branch and release rules | NEXT | F47 recurred: \#1470, \#1472, \#1473, \#1474, \#1485, \#1487 merged straight to `main` | the Compliance Guard check |
| WP-SP2 benchmark history | NEXT | F70: `Perf / Baseline` failed on 5 of the last 12 runs, unchanged code spanning 60 to 97 ms | gate on instruction counts, not wall time |
| Wave 3 (install UX) | STARTED | `feat/v0.2.562` open as \#1489 (draft); WP-B3.1 done there | milestone M3: R1.5 (D2), E1 (D4) |
| WP-B3.1 man pages generated | IN REVIEW | \#1489: the 18 pages deleted from git and ignored; chezmoi generates them on apply (F77 fixed); `Makefile.dist` installs every page; doc-drift lints them with groff | ships in v0.2.562 |
| WP-B3.2 completions generated | IN REVIEW | \#1489: 0 tracked completion files; chezmoi generates bash, zsh, fish and nushell on apply, the PowerShell profile regenerates its copy when the command table changes; zsh `dot <Tab>` fixed on chezmoi installs (F78) | ships in v0.2.562 |
| WP-B3.4 install smoke checks the exact tree | IN REVIEW | \#1489: `tools/ci/check-install-tree.sh` against a 36-path fixture; new Alpine job; a checkout install no longer leaves the archive's Makefile and licences in the program tree | ships in v0.2.562 |
| WP-B3.5 uninstall leaves nothing | IN REVIEW | \#1489: the smoke names and fails on any file left after `make uninstall` (Ubuntu, macOS, Alpine; Alpine run locally) | ships in v0.2.562 |
| WP-V1 version-sync keep marker | IN REVIEW | \#1489: 33 marked lines in 14 files replace 22 single-file exclusions; `--verify` covers 66 files (was 48); F79 fixed | ships in v0.2.562 |
| WP-I1 iCloud links | IN REVIEW | \#1489: `~/Drop` and `~/Safe` managed again (F9, D32), counted summary, 256 KiB log cap, opt-outs write nothing, candidate list derived both ways, `dot system icloud status\|apply`, a doctor row (F10, F11, F12) | CI on \#1489 |
| WP-D1 plan in the repository | IN REVIEW | \#1489: `docs/IMPLEMENTATION-PLAN.md`; `tools/ci/check-implementation-plan.py` in Doc Drift fails a missing plan or a past review date | the artifact renders the file from now on |
| WP-B3.6 every install route tested | IN REVIEW | \#1489: `install-routes.yml` installs through Homebrew (a local tap), Scoop, the root flake's new `packages.dot` and `npm pack`, and fails unless each reports the release version (F23); Nix and npm proved locally | CI on \#1489 for Homebrew and Scoop |
| WP-Q6.11 suite failures kept | IN REVIEW | \#1489: the two nightly legs fail when the suite fails; the flake detector records each run's exit code; `tools/ci/check-suite-exit-codes.py` in Compliance Guard bans `test_runner.sh \|\| true` (F7) | CI on \#1489; F80 |
| WP-UX1 fresh machine in 5 minutes | OPEN | F75: the release-time Drill A1 macOS limit (1,200 s) failed at 1,261 s on v0.2.561 and passed at 920 s on rerun | shorten the drill, then tighten the limit; until then a rerun is the documented response |

#### What was left on 2026-12-02

*Kept as recorded; superseded by the status on 2026-12-07.*

**Owner actions outside the plan** (each needs you, not an agent):

- Delete the `seb@rousseau-mb-neo` authentication key on GitHub; keep its signing key `rousseau-mb-neo`.
- CachyOS PC: run `cachyos-fido2-login.sh` and add its two FIDO2 keys on GitHub as signing keys; if it will ever sign release tags, add them to `KEYS.asc` and `install.sh` in the same change.
- Confirm the first Secretive-signed commit on rousseau-mbp-m1 shows `G`.
- CleanMyMac: turn off Moonlock real-time protection (its menu item is already off).

**Plan work, in order:**

1. WP-H1: done (dot-top \#9 merged, Checksums applied, F73 on \#1489).
2. F69 into WP-L4.8: on \#1489, the installer's own check runs before the tag is pushed and on every pushed tag, whatever the key is named.
3. Milestone M3: WP-B3.1, B3.2, B3.4, B3.5, V1, D1, I1, B3.6 and Q6.11 are on \#1489; then M4 to M6 at their new versions; M7 and M8 in parallel; D1 to D4 still open.

**Next:** push the M3 commits to \#1489 and get its CI green once GitHub Actions is back; v0.2.562 releases M3.

### Status on 2026-11-29

*Kept as recorded; rows changed since are in the table above.*

Waves 1 and 2 of the plan to 10 are released: v0.2.554 (2026-11-25, \#1459), v0.2.555 (2026-11-28, \#1464) and v0.2.556 (2026-11-29, \#1468). `main` is at `d081ad73` (#1469, merged after v0.2.556, so it ships in the next release); \#1470 is open against `main`. Every check on `d081ad73` is green, there are no open Dependabot, code-scanning or secret-scanning alerts and no open issues. The `dot ai` governance work planned against herdr on 2026-11-07 (Phase 0 and Phase 1) shipped in v0.2.542 to v0.2.544. Next is wave 3 (install UX, milestone M3).

| Measure | Value | How it was measured |
|----|----|----|
| Release | v0.2.556 (2026-11-29) | `gh release list -R sebastienrousseau/dotfiles -L 5`, 2026-11-29 |
| REPO-STANDARD average | 7.1 / 10 | section 7; scored 2026-11-25 with `audit_compliance.py`, evidence re-checked 2026-11-29 (tool not re-run) |
| Product average | 6.0 / 10 | section 7, product rows C9 to C17 |
| Nightly core mutation score | 91.7% (110 killed, 10 survived), floor 90% | `mutation-nightly.yml` run 46220220175, 2026-11-29 |
| OpenSSF Scorecard | 8.3 | api.securityscorecards.dev, scan of 2026-11-29T11:39Z |
| Open alerts (Dependabot, code scanning, secret scanning) | 0, 0, 0 | `gh api repos/sebastienrousseau/dotfiles/{dependabot,code-scanning,secret-scanning}/alerts?state=open`, 2026-11-29 |
| Open issues / open PRs | 0 / 1 (#1470) | `gh issue list`, `gh pr list`, 2026-11-29 |
| Default-branch CI on `d081ad73` | 18 of 18 workflows green | `gh run list -b main`, 2026-11-29 |
| Source-grep baseline | 51 lines | `wc -l tools/ci/source-grep-baseline.txt`, 2026-11-29 |
| Complexity baselines | 175 (shell), 105 (Go), 17 (Python) lines | `wc -l tools/ci/complexity-baseline*.txt`, 2026-11-29 |
| Test files calling `cov_exercise_*` | 334 | `git grep -l cov_exercise_ -- tests \| wc -l`, 2026-11-29 |
| Tracked man pages | 18 | `git ls-files '*.1' \| wc -l`, 2026-11-29 |
| README length | 826 lines (target 450) | `wc -l README.md`, 2026-11-29 |
| Stars | 84 | `gh api repos/sebastienrousseau/dotfiles`, 2026-11-29 |

| Milestone or work item | State | Evidence | What is left |
|----|----|----|----|
| P0 hardening (20 escaped bugs fixed) | DONE | PR \#1134, merged 2026-09-24, v0.2.523 | Nothing |
| P1.1 mutation gate | DONE | nightly green 2026-11-24 to 2026-11-29 with `--min-score 90` | survivors in WP-Q6.5 |
| P1.2 assertion lint, honest coverage | PARTIAL | 51 grep lines, floors 98% and 96%, 334 junk-argument files | WP-Q6.2, WP-Q6.3 |
| P1.3 contract tests | DONE | 0 permissive rows; `health` exits 1 on failure | Nothing |
| P1.4 sandbox, differential, property | PARTIAL | flake detector green 2026-11-27 to 2026-11-29 (#1460); hermetic runner (#1459, \#1465, \#1467) | WP-Q6.1, WP-Q6.10, WP-Q6.4 |
| N0 naming v3 inside the monorepo | DONE | ADR-020; 17 domains under `plugins/`; `dot help` and `dot help --json` (`cli/catalog.v1`) list them | Nothing |
| P2.1 manifests and generated routes | PARTIAL | 17 `dot-plugin.toml` files; 18 man pages still tracked | WP-B3.1, WP-B3.2 |
| P2.2 SDK v1, coupling edges cut | DONE | v0.2.540, empty import baseline | Nothing |
| P2.3 fail-closed trust path | OPEN | no `dot cli install`; Immutable Releases `enabled: false` | WP-S7.6, WP-L4.4 |
| P2.4 org `.github`, family table | PARTIAL | `docs/ecosystem.toml` generates `docs/ECOSYSTEM.md`, checked by `make check-drift` (#1463); no `sebastienrousseau/.github` | WP-G8.3 |
| Wave 1 (layout, hygiene) | DONE | v0.2.554 | ruleset in WP-S7.4 |
| Wave 2 (README, manual) | PARTIAL | v0.2.555; `check-readme-template.py --enforce` passes | WP-R1.1 length, WP-R2.6 (BLOCKED on ssg) |
| herdr plan Phase 0 (P0.1 to P0.5) | DONE | CHANGELOG v0.2.542, v0.2.543; ADR-024 | Nothing |
| herdr plan Phase 1 (P1.1 to P1.6) | DONE | CHANGELOG v0.2.543, v0.2.544; ADR-025; 2 registry modules | Nothing |
| herdr plan Phase 2 (P2.1 to P2.4) | BLOCKED | no `agent-audit.v1`; depends on D1 | WP-A1, WP-A2 |
| dot-top T0 (stabilise `dot-ai-tui`) | DONE | `roster.toml` generates `roster.json`; SCI and energy read n/a (`control.go:234`) | Nothing |
| dot-top T1 (foundation) | PARTIAL | repo created 2026-10-23; store, scheduler, braille graph; no release | WP-T1 |
| Wave 3 (install UX) | NEXT | no `feat/v0.2.557` branch yet | milestone M3 |

**Next (2026-11-29):** milestone M3 on `feat/v0.2.557`: first WP-H1 (merge \#1470 into the release branch, fix the two release notes), then WP-B3.1. Superseded: see the status on 2026-12-02.

### Earlier status

- 2026-11-29: `main` at `d081ad73` (v0.2.556); plan v4 written; waves 1 and 2 released; wave 3 next on `feat/v0.2.557`.
- 2026-11-25: `main` at `8b8bccb5` (v0.2.553); REPO-STANDARD re-scored at 7.1; wave 1 released as v0.2.554 (26 assets).
- 2026-11-07: `dot ai` plan against herdr written at `main` `6eb23772`; hook measured at 203 to 302 ms per event.
- 2026-10-18: ecosystem plan v3, dot-top plan v1 and the ecosystem research published; 21 decisions taken.
- 2026-10-02: plan v2 status updated from `main` at `e49385a5`.
- 2026-09-23: plan v2 (audit, mutation evidence, ecosystem target); REPO-STANDARD average 6.5.
- 2026-08-30: branch audit of `feat/v0.2.520` (17 findings, 3 critical).

## 2. Decisions

### Open

| ID | Question | Options | Recommendation | Blocks |
|----|----|----|----|----|
| D1 | Does the family stay strictly FOSS with no paid tier, or does a hosted team control plane (herdr plan Phase 2) become the product? | A: strictly FOSS, as decided 2026-09-23; B: free local tool plus a hosted team service; C: defer, build only seams that are useful without a paid tier | A for now: it is the recorded decision, keeps the project outside EU CRA manufacturer duties, and Phase 2's signed audit log (WP-A1) is useful without a paid tier; revisit only with a named buyer | WP-A1, WP-A2, milestone M10 |
| D2 | What is the PowerShell floor after \#1150 closed unmerged? | A: 7.5; B: 7.4 LTS; C: no Windows floor until tier 2 runs per PR | A, matching the tier 2 platform decision of 2026-10-18 | WP-R1.5 |
| D4 | Does extraction (P3) start after W6 even though it multiplies release toil by about 16 repos for one maintainer? | A: yes, after the release driver (WP-R0) passes its dry run; B: extract wave 1 only, then reassess; C: stay a monorepo with plugin boundaries | B: the research made wave 1 conditional on the driver and template working | WP-P3.1 to WP-P3.3 |

### Made

| ID | Decision | Date | Effect on the plan |
|----|----|----|----|
| D10 | Separate repos, one job each, under the naming rule "repo `dot-X` provides `dot X`" | 2026-09-23, reaffirmed 2026-10-18 | Adds milestones M7 to M9 |
| D11 | Strictly FOSS, no telemetry, no paid tier; CRA non-commercial position | 2026-09-23 | Pillars 4 and 5 measured by adoption and trust; reopened as D1 by the herdr plan |
| D12 | Plugin plus typed components; distro keeps the name `dotfiles`; one `dot-doctor`; AI "fleet" renamed "roster" | 2026-09-23 | Shapes the family table |
| D13 | One shared family version, released in sync (ADR-021); weekly family release on Fridays, security fixes any day | 2026-10-18 | Requires WP-R0 before extraction |
| D14 | Go for the host, dot-top, dot-mcp and dot-ui; Rust only in dot-attest; no cgo, purego on macOS (ADR-022) | 2026-10-18 | dot-top T1 gate is fixed in Go, not by changing language |
| D15 | Naming v3: host `dot-cli`, 17 one-word singular domains, 37 approved verbs, GNU flags `-V` and `-v` (ADR-020); `send` and `wait` added (ADR-024, 2026-11-08) | 2026-10-18 | N0 done; every older name `dot`, `dot-secrets`, `dot plugin` in earlier plans reads `dot-cli`, `dot-secret`, `dot cli` |
| D16 | GitHub owner is the personal account `sebastienrousseau` (ADR-023) | 2026-10-18 | Signer identities pin to it in WP-S7.6 |
| D17 | Agent hook events are received by the host: `dot cli hook` | 2026-10-18 | Built in v0.2.542 |
| D18 | dot-top starts in parallel with P2; keys 1 to 6 toggle boxes; 20 MiB memory budget; `RUSAGE_INFO_V6` energy; periodic full frames in recordings | 2026-10-18 | WP-T1 to WP-T3 |
| D19 | One update path, `dot system update`; topgrade and the `update` script removed | 2026-10-18 | Done in N0 |
| D20 | Standards: SPDX, POSIX, ISO 8601 conform; OpenChain 5230 and 18974 self-certified; ISO 27001 and SOC 2 "designed to align with, not certified" | 2026-10-18 | WP-S0 to WP-S3 |
| D21 | Platforms: tier 1 macOS and Linux (Ubuntu LTS, Debian, Fedora, Arch); tier 2 WSL2 and Windows with PowerShell 7.5+; tier 3 nushell | 2026-10-18 | WP-Q6.1, WP-R1.5 |
| D22 | Retention: recordings 14 days, cost and audit logs 90 days, dot logs 30 days; metadata only, local only | 2026-10-18 | WP-X1 |
| D23 | Deprecated command names work for one family release, then exit 127 with a hint | 2026-10-18 | Applies to every rename |
| D24 | One maintainer: Scorecard Code-Review, Contributors and Branch-Protection stay at their ceiling (about 8.6 overall) | 2026-11-25 | Section 8 |
| D25 | Licence headers are Apache-2.0 OR MIT, holder Sebastien Rousseau | 2026-11-25 | WP-S7.1 done in v0.2.554 |
| D26 | AI policy is enforced at each agent's pre-tool hook (ADR-025) | 2026-11-09 | herdr plan P1.1 done |
| D27 | The local gateway runs its engine on an Anthropic API key by default (ADR-012 update, v0.2.548) | 2026-11-20 | Retires the "keyless gateway" claim (F54) |
| D28 | Macs log in and sign with a Secretive (Secure Enclave) key, Touch ID for each use, no hardware keys; the CachyOS PC uses its two FIDO2 keys; each Mac's file key stays as a fallback | 2026-11-29 | v0.2.558; GitHub keys cleaned up (old file login key and 7 GPG keys removed) |
| D29 | Release tags may be signed with either Mac's Secretive key; every such key in `allowed_signers` must also be a release signer | 2026-12-01 | v0.2.559; F69 extends the check to every key that may sign a tag |
| D30 | SSH key exchange removes the weak families from each OpenSSH's defaults instead of naming algorithms, so post-quantum exchanges are used where supported and older OpenSSH still parses the config | 2026-11-29 | v0.2.557 |
| D31 | Commits and PRs carry no branding: no footer, no PR signature block or check; `Assisted-by: <agent>:<model>` is added only in the owner's own repositories, never under `~/Code/Forks` or with another owner's remote; `Signed-off-by` names only the owner | 2026-12-02 | v0.2.561; required check "Verify PR description signature" removed from `main`'s protection; existing commits not rewritten |
| D32 | `~/Drop` and `~/Safe` are iCloud link candidates again (was D5, option A) | 2026-12-02 | Completes WP-I1; fixes F9 |
| D3 | `dot-top` releases at the family version (option A, ADR-021) | 2026-12-07 | dot-top v0.2.565 is its first release; F50's `feat/v0.0.1` concern is closed |

## 3. Summary

- **What:** dotfiles is a chezmoi-based configuration distro with a `dot` CLI of 17 domains that installs, themes, governs and repairs a developer workstation and its coding agents. The plan takes every REPO-STANDARD category to 10 with a CI gate, then splits the monorepo into a lockstep `dot-*` family.
- **Where it stands:** 7.1 against a target of 10 on REPO-STANDARD, held back most by C5 Packaging (5) and C3 Build and install (7) with C4 Releases (7); the product average is 6.0, lowest on Interfaces (5), UX (5) and Performance measurability (5).
- **What changes:** generated man pages and completions with an exact install tree (M3), signed pre-built binaries and a fail-closed trust path (M4), then deb, rpm and AUR packages tested in CI (M5).
- **Why now:** agent vendors are absorbing sandboxing and plugin marketplaces release by release, herdr reached 48.9k stars by 2026-11-07, and CRA reporting duties started on 2026-09-11 for anyone who ships dot commercially, so downstream users will ask for SBOMs and provenance.
- **Cost:** four more release waves (M3 to M6, about one release cycle each, the large tasks spanning two), then the family infrastructure (M7) before any extraction; dot-top T1 to T3 is about 36 to 45 focused days (dot-top plan estimate, 2026-10-18).

## 4. Commercial lens

| Pillar | Answer |
|----|----|
| What | A neutral, cross-platform workstation distro whose `dot` CLI installs, sandboxes, governs and monitors every coding agent under one policy, with a signed record of what each did and cost. The open core is everything local. If D1 changes, a paid tier could begin only at a hosted team service (central policy, audit retention, fleet cost dashboards, SSO), never in the local tool. |
| Why us | Eleven years of the repo (copyright 2015 to 2026), 1,149 test files with a mutation gate at 90%, an enforced AI policy at three agents' pre-tool hooks (ADR-025), herdr-core integration (P0.4), a signed module registry, and a supply-chain posture (SLSA provenance, Sigstore, SBOMs) that most dotfiles projects do not have. |
| Why now | herdr (48.9k stars, read 2026-11-07) owns the terminal runtime but states it is "not a sandbox or a permission broker"; Claude Code, Codex and Copilot each govern only themselves; Agent Plugins 1.0 (2026-08-06) and MCP spec 2026-07-28 are fresh; EU CRA reporting applies from 2026-09-11 and full obligations from 2027-12-11 to commercial distributors. |
| Why this investment | M3 to M6 lift the lowest categories (packaging, install, releases) that block adoption by packagers and auditors; extraction (M9) is gated on D4 because it multiplies upkeep. Work that adds features without lifting a category, such as a multiplexer or a Rust rewrite, is excluded (section 13). |
| Expected returns | Under D11, returns are adoption and trust, measured without telemetry: stars (84 on 2026-11-29), release downloads, mise and Homebrew installs, third-party plugins and themes, issues closed against opened, time to fix a security report. Under D1 option B, a team service would add revenue and make the project a CRA manufacturer. |

**Not in scope commercially:** telemetry of any kind, gating any local safety feature, a proprietary agent or plugin format, and any lock-in that breaks the local-first promise.

## 5. Method and evidence

- **Read:** the six source plans (section 15); `README.md`, `CHANGELOG.md` (v0.2.538 to Unreleased), `ROADMAP.md`, `CLAUDE.md`, ADR-012 and ADR-020 to ADR-025, `docs/ecosystem.toml`, `docs/ECOSYSTEM.md`, `plugins/*/dot-plugin.toml`, `defaults/run_before_macos-icloud-symlinks.sh.tmpl`, `benches/test_perf_budgets.sh`, `.github/workflows/ci-enforced.yml`, `tests/regression/test_test_framework_invariants.sh`, `scripts/version-sync.sh`, `defaults/dot_local/share/dot-ai-tui/*.go`; the `dot-top` repository tree and `ROADMAP.md` at `26dd8ff7`; all at `d081ad73` on 2026-11-29.
- **Run:**

| Command | Result | Date |
|----|----|----|
| `gh run list -R sebastienrousseau/dotfiles -b main` | 18 workflows on `d081ad73`, all success | 2026-11-29 |
| `gh run view 46220220175 --log` (mutation nightly) | 91.7%, killed 110, survived 10 | 2026-11-29 |
| `gh run list -w flake-detector.yml -L 3` | success 2026-11-27, 2026-11-28, 2026-11-29 | 2026-11-29 |
| `gh api .../dependabot/alerts?state=open` (and code-scanning, secret-scanning) | 0, 0, 0 | 2026-11-29 |
| `curl api.securityscorecards.dev/.../dotfiles` | 8.3; Code-Review 0, Contributors 0, Branch-Protection 3, CII 5, Pinned 9, SAST 9 | 2026-11-29 |
| `gh api repos/.../immutable-releases` | `enabled: false` | 2026-11-29 |
| `gh api repos/.../rulesets` | one ruleset, "Protect default branch (no force-push, no deletion)", from 2026-06-20 | 2026-11-29 |
| `gh release view v0.2.55{4,5,6} --json body` | `## Checksums` present in v0.2.554, absent in v0.2.555 and v0.2.556 | 2026-11-29 |
| `gh release view v0.2.556 --json assets` | 28 assets; no binaries for dot-ui, dot-ai-tui, dot-mcp, dot-policy, dot-ai-serve or the WASM verifier | 2026-11-29 |
| `./bin/dot help`, `./bin/dot help --json`, `./bin/dot -V` | 17 domains in 6 groups; `cli/catalog.v1`; `dot 0.2.556` | 2026-11-29 |
| `grep -c SKIP pkg/aur/PKGBUILD` | 1 | 2026-11-29 |
| `gh repo list sebastienrousseau` | `dot-top`, `homebrew-tap`, `scoop-bucket` exist; no `.github`, no other `dot-*` | 2026-11-29 |
| `gh pr list -R sebastienrousseau/dot-top` | Dependabot PR \#9 open since 2026-11-23; no release | 2026-11-29 |

- **Not done:** `make verify` and the test suite were not run; `audit_compliance.py` was not re-run, so category scores are the 2026-11-25 figures with today's evidence re-checked; no performance measurement was repeated (all timings are from the dated sources); no Linux or Windows machine was used; the live manual at doc.dotfiles.io was not fetched.
- **Provenance:** each finding carries VERIFIED (re-run on 2026-11-29), READ (confirmed in source at `d081ad73`), CLAIMED (stated by an earlier plan, not re-checked today) or INFERRED.

## 6. Findings

Branch-audit findings of 2026-08-30 keep their original number with the prefix `BA-`; the `dot ai` plan of 2026-11-07 used `AI-F1` to `AI-F14`. Both appear in the Evidence column where they apply.

| ID | Severity | Category | Finding | Evidence | Provenance | Fixed by |
|----|----|----|----|----|----|----|
| F1 | HIGH | C9 | 10 nightly mutation survivors, 2 more than on 2026-11-25, in rollback, secrets and the installer | run 46220220175: `scripts/ops/rollback.sh:117,418,587`; `plugins/secret/libexec/secret/secrets_provider.sh:51,164,206`; `plugins/secret/libexec/secrets.sh:55`; `bin/dot:80`; `install.sh:106`; `plugins/cli/libexec/registry.sh:290` | VERIFIED | WP-Q6.5 |
| F2 | MEDIUM | C9 | 51 source-grep assertions remain in behavioural suites | `tools/ci/source-grep-baseline.txt` (51 lines) | VERIFIED | WP-Q6.2 |
| F3 | MEDIUM | C10 | 334 test files run scripts with junk arguments; two coverage lanes (98% full, 96% behavioural) | `git grep -l cov_exercise_`; `coverage.yml` floors | VERIFIED | WP-Q6.3 |
| F4 | HIGH | C13 | No cross-OS differential job; toolchain floors never exercised | no differential workflow among 61 files in `.github/workflows` | READ | WP-Q6.1 |
| F5 | MEDIUM | C6 | No breakage check of manifests, `--json` schemas or Go APIs against the last release | no apidiff, gorelease or manifest diff job | READ | WP-Q6.7 |
| F6 | MEDIUM | C6 | 297 functions over the complexity ceilings, shrinking by 1 in two releases against a target of 10 per release | `tools/ci/complexity-baseline.txt` 175, `-go.txt` 105, `-python.txt` 17 lines | VERIFIED | WP-Q6.9 |
| F7 | MEDIUM | C6 | Two CI legs discard the suite's exit code (BA-F10, open since 2026-08-30) | `.github/workflows/ci-enforced.yml:614,620` `./tests/framework/test_runner.sh \|\| true` | VERIFIED | FIXED on \#1489 (WP-Q6.11) |
| F8 | LOW | C11 | The framework-invariant test re-runs every regression suite, about 147 s per pass (BA-F17) | `tests/regression/test_test_framework_invariants.sh:26`; 147 s measured 2026-08-30 | READ | WP-Q6.12 |
| F9 | HIGH | C1 | `~/Drop` and `~/Safe` are no longer managed by the iCloud links (BA-F5) | `defaults/run_before_macos-icloud-symlinks.sh.tmpl:141-149` lists 7 of the old 9 | READ | FIXED on \#1489 (WP-I1, D32) |
| F10 | MEDIUM | C6 | The iCloud drift tests hard-code the candidate list instead of deriving it (BA-F7) | `tests/regression/test_macos_icloud_symlinks_safety.sh:244`; `..._manifest.sh:37` | READ | FIXED on \#1489 (WP-I1) |
| F11 | MEDIUM | C15 | No `dot` surface or doctor check reports which iCloud folders are linked (BA-F8) | no `icloud` match in `plugins/` or `scripts/diagnostics/` | READ | FIXED on \#1489 (WP-I1) |
| F12 | LOW | C15 | The iCloud script promises a summary it never prints, never caps its log, and creates its state directory before the opt-outs (BA-F13, F14, F15) | template lines 59, 96, 255 | READ | FIXED on \#1489 (WP-I1) |
| F13 | MEDIUM | C1 | README is 826 lines against a 450-line target | `wc -l README.md` | VERIFIED | WP-R1.1 |
| F14 | MEDIUM | C1 | PowerShell floor undecided; floors not run in CI | \#1150 closed unmerged; `docs/MINIMUM-TOOLCHAIN.md` | CLAIMED | WP-R1.5 |
| F15 | MEDIUM | C2 | No API reference for the shell SDK, Go modules or schemas; the README link points at the command index | `docs/manual/command-index.md` | CLAIMED | WP-R2.4 |
| F16 | LOW | C2 | Migration guides missing for home-manager, Omarchy, oh-my-zsh and Prezto, mackup | plan v3, 2026-11-25 | CLAIMED | WP-R2.5 |
| F17 | MEDIUM | C2 | Docs build does not deny warnings; ssg 0.0.76 raises three false warnings | plan status 2026-11-29; ssg issue prepared, not filed | CLAIMED | WP-R2.6 |
| F18 | HIGH | C3 | 18 man pages are tracked, not generated at build time | `git ls-files '*.1' \| wc -l` = 18 | VERIFIED | WP-B3.1 |
| F19 | MEDIUM | C3 | Completion files are tracked (24 on 2026-11-25) | plan v3 | CLAIMED | FIXED on \#1489 (WP-B3.2) |
| F20 | MEDIUM | C3 | Go helpers are compiled from source at apply time on every machine | `run_onchange_24` to `27`; `defaults/dot_local/share/{dot-ui,dot-ai-tui,dot-mcp,dot-policy}` | READ | WP-B3.3 |
| F21 | MEDIUM | C3 | The install smoke has no expected-tree check | `release-install-smoke.yml` | CLAIMED | FIXED on \#1489 (WP-B3.4) |
| F22 | LOW | C3 | `make uninstall` is not proved to leave nothing | plan v3 | CLAIMED | FIXED on \#1489 (WP-B3.5) |
| F23 | LOW | C3 | npm, nix, Homebrew and Scoop install routes are not installed in CI | plan v3 | VERIFIED | FIXED on \#1489 (WP-B3.6) |
| F24 | MEDIUM | C4 | CHANGELOG headings are not Keep a Changelog form | `CHANGELOG.md:13` `## v0.2.556 (2026-11-29)` | VERIFIED | WP-L4.1 |
| F25 | HIGH | C4 | No pre-built binaries for the five Go helpers or the WASM verifier; no musl matrix | v0.2.556 asset list (28 assets) | VERIFIED | WP-L4.2 |
| F26 | MEDIUM | C4 | New archives would lack per-archive provenance and embedded dependency lists | plan v3 L4.3 | INFERRED | WP-L4.3 |
| F27 | MEDIUM | C4 | Immutable Releases is off, and post-publish uploads would break if it were on | `gh api .../immutable-releases`; `security-release.yml`, `manual-publish.yml` | VERIFIED | WP-L4.4 |
| F28 | LOW | C4 | Release-workflow PRs need no linked dry run | plan v3 L4.5 | CLAIMED | WP-L4.5 |
| F29 | HIGH | C4 | v0.2.555 and v0.2.556 release notes lack `## Checksums`, breaking the release-format invariant | `gh release view --json body` | VERIFIED | FIXED 2026-12-02 for v0.2.555 to v0.2.561; recurred in v0.2.562 and v0.2.563 (2026-12-07); WP-L4.6 on \#1500 checks and corrects it nightly |
| F30 | LOW | C4 | npm publishing is not proved to use OIDC only | plan v3 L4.7 | CLAIMED | WP-L4.7 |
| F31 | LOW | C4 | The release job does not refuse an unsigned or misnamed tag | plan v3 L4.8 | CLAIMED | WP-L4.8 |
| F32 | HIGH | C5 | No deb or rpm packages | v0.2.556 asset list | VERIFIED | WP-P5.1 |
| F33 | MEDIUM | C5 | The AUR PKGBUILD carries a SKIP checksum | `grep -c SKIP pkg/aur/PKGBUILD` = 1 | VERIFIED | WP-P5.2 |
| F34 | MEDIUM | C5 | Homebrew, Nix and Scoop are not tested from the release | plan v3 P5.3 | CLAIMED | WP-P5.3 |
| F35 | LOW | C5 | 1 of 9 container bases is not digest-pinned; the image is unsigned | plan v3 P5.4; Scorecard Pinned-Dependencies 9 | CLAIMED | WP-P5.4 |
| F36 | LOW | C5 | Reproducible builds are not verified | plan v3 P5.5 | CLAIMED | WP-P5.5 |
| F37 | LOW | C5 | `docs/packaging.md` lacks per-format sections and an offline build | plan v3 P5.6 | CLAIMED | WP-P5.6 |
| F38 | MEDIUM | C5 | No distribution carries the package | plan v3 P5.7 | CLAIMED | WP-P5.7 |
| F39 | MEDIUM | C7 | `supply-chain/` holds only a README; no cargo-vet or Go module policy | plan v3 S7.2 | CLAIMED | WP-S7.2 |
| F40 | LOW | C7 | OSV-Scanner does not cover `mise.lock`, `flake.lock`, five `go.sum` and `Cargo.lock` | plan v3 S7.3 | CLAIMED | WP-S7.3 |
| F41 | MEDIUM | C7 | Scorecard 8.3; the PR, checks, signing and linear-history ruleset is not applied; CII Best Practices 5 | Scorecard API; rulesets API | VERIFIED | WP-S7.4 |
| F42 | HIGH | C14 | Installer, `dot update` and plugin install do not verify Sigstore and SLSA identity fail-closed | P2.3 not started; no `dot cli install` | READ | WP-S7.6 |
| F43 | LOW | C7 | `KEYS.asc` expiry and WKD drift are not gated | plan v3 S7.7 | CLAIMED | WP-S7.7 |
| F44 | LOW | C7 | `SECURITY.md` has no triage budget for AI-found reports and no CRA line | plan v3 S7.8 | CLAIMED | WP-S7.8 |
| F45 | MEDIUM | C8 | No `sebastienrousseau/.github` repository, so no shared workflows or nightly family check | `gh repo list` | VERIFIED | WP-G8.3 |
| F46 | LOW | C8 | Devcontainer boot time is not measured | plan v3 G8.4 | CLAIMED | WP-G8.4 |
| F47 | MEDIUM | C8 | Topic PRs merge straight into `main` instead of through the release branch | \#1467, \#1469 merged to `main`; \#1470 targets `main` | VERIFIED | WP-G8.6 |
| F48 | MEDIUM | C2 | The plan's source of truth is not in the repository | no `docs/IMPLEMENTATION-PLAN.md` | VERIFIED | FIXED on \#1489 (WP-D1) |
| F49 | MEDIUM | C2 | `docs/ECOSYSTEM.md:10` still states "This is a single repository, deliberately" against D10; ADR-019 was never written | `docs/ECOSYSTEM.md:10`; no ADR-019 in `docs/adr` | VERIFIED | WP-E1 |
| F50 | MEDIUM | C8 | `dot-top` has an open Dependabot PR and its merged release branch is `feat/v0.0.1`, against ADR-021 | dot-top \#9 (open since 2026-11-23), \#7 | VERIFIED | WP-T1 |
| F51 | MEDIUM | C17 | `dot-ai-tui` (about 4.4k lines and one workflow) is still in the distro | `defaults/dot_local/share/dot-ai-tui/` | VERIFIED | WP-T2 |
| F52 | HIGH | C8 | No family release driver, so lockstep releases across members are manual | no `.github` repo; ADR-021 requires one | INFERRED | WP-R0 |
| F53 | MEDIUM | C11 | Interactive zsh starts in 53 to 76 ms (`dot doctor`) and 90.6 ms (`zsh -i -c exit`) against a 50 ms first-prompt goal; no zsh-bench in CI | plan v3 product scorecard; research 2026-10-18 (A18 Pro, hyperfine -r 20) | CLAIMED | WP-SP1 |
| F54 | MEDIUM | C12 | No benchmark history or confidence intervals in CI; wall time varies 70 to 90% on shared runners | research 2026-10-18 | CLAIMED | WP-SP2 |
| F55 | MEDIUM | C15 | Fresh machine to working shell takes about 13 min (Ubuntu) and 17 min (macOS) against a 5 min goal | drill A1 on the v0.2.556 release run; 15 to 21 min on v0.2.561 (F75) | CLAIMED | WP-UX1 |
| F56 | MEDIUM | C14 | No signed, hash-chained agent audit log (herdr plan P2.1) | `git grep agent-audit.v1` = 0 files | VERIFIED | WP-A1 |
| F57 | LOW | C14 | No egress test proves `dot ai` opens connections only to hosts named in policy (herdr plan P2.4) | no such test found | INFERRED | WP-A2 |
| F58 | MEDIUM | C2 | `version-sync.sh` skips historical files whole but has no line-level keep marker (BA-F6); the two corrupted call sites were fixed | `scripts/version-sync.sh:337`; `install.sh:582` now reads `0.2.503` | READ | FIXED on \#1489 (WP-V1) |
| F59 | MEDIUM | C14 | No `PRIVACY.md`, although `dot-ai-tui` reads transcripts and `dot ai` keeps cost and audit logs | `ls PRIVACY.md` fails | VERIFIED | WP-X1 |
| F60 | LOW | C6 | Feature flags are not built singly per push or pairwise nightly | plan v3 Q6.8 | CLAIMED | WP-Q6.8 |
| F61 | LOW | C9 | No property or metamorphic tests for validators or the theme engine | plan v3 Q6.10 | CLAIMED | WP-Q6.10 |
| F62 | LOW | C9 | The flake detector has 15 of the 50 reruns its bar needs | 5 runs per night per OS since 2026-11-27 | READ | WP-Q6.4 |
| F63 | MEDIUM | C16 | No third-party plugin can be installed: `dot cli install` and the plugin template do not exist | 17 bundled manifests only | READ | WP-P2T |
| F64 | MEDIUM | C17 | No migration framework for the split: roots, `plugins.lock` and old command names | `install/migrate/` holds per-release scripts only | READ | WP-X2 |
| F65 | LOW | C8 | dot-ai `cost show` detail still relies on the `/vibe` skill's Python `delegate-report` (AI-F13) | `docs/AI.md:199` | READ | WP-A3 |
| F66 | LOW | C1 | WRONG-PREMISE: earlier plans sell a "keyless local gateway"; since v0.2.548 the gateway runs on an API key by default (D27) | ADR-012 update 0.2.548 | READ | WP-R1.1 |
| F67 | LOW | C6 | WRONG-PREMISE: AI-F8 "warm session pool" was measured at 0.1 to 0.35 s off a 1.4 s request, within noise, and not built | ADR-012 update 0.2.543 | READ | DROPPED (no package) |
| F68 | LOW | C2 | WRONG-PREMISE: R2.1 "two ARCHITECTURE documents" were pointer stubs already | plan v3 correction 2026-11-25 | READ | DROPPED (no package) |
| F69 | HIGH | C4 | A release can be tagged with a key `install.sh` does not trust: v0.2.558 was, every install of it fails, and it is still listed as a normal release. The v0.2.559 test only covers keys named `-secretive`. | v0.2.558 Drill A1 and CI (Standards Enforced) failed; `tests`: `secretive_signing_keys_are_release_signers` | VERIFIED | WP-L4.8 |
| F70 | MEDIUM | C12 | `Perf / Baseline` fails on runner variance: same image, unchanged code measured zsh 30 to 46 ms and first-command lag 60.3 to 97.0 ms against a 94.1 ms limit; 5 failures in the last 12 release-branch runs | runs 46745107995, 46666977643, 46823717978 (jobs 143263494068, 143264849849) | VERIFIED | WP-SP2 |
| F71 | LOW | C9 | The mutation gate cannot run on macOS: it needs a Linux PID namespace, so changed lines are checked by hand before CI | `tools/ci/mutation-test.py` refuses without `unshare --user --pid` | VERIFIED | WP-Q6.5 |
| F72 | MEDIUM | C4 | Release assets dropped from 28 (v0.2.556) to 26 (v0.2.557 to v0.2.559); which two are missing was not checked | `gh release view --json assets` | NOT REPRODUCED | closed: v0.2.554 to v0.2.561 all have the same 26 assets |
| F73 | LOW | C6 | pre-commit's markdownlint hook cannot install where Node reports a pre-release version (`nodeenv`: invalid literal "0-alpha"), so local commits on such a host run without it | rousseau-mbp-m1, 2026-12-02 | VERIFIED | FIXED on \#1489: pre-commit ignores a node under \$HOME, so nodeenv fetched "latest"; the hook now uses `language_version: lts` |
| F74 | LOW | C10 | Tests inherited the developer's `ZDOTDIR`, and `prewarm.sh` ran host tools with no time limit, so one stuck tool hung a test until the runner's 360 s limit | `tests/framework/assertions.sh`, `scripts/ops/prewarm.sh` | VERIFIED | FIXED in v0.2.560 (#1486) |
| F75 | MEDIUM | C15 | The release-time Drill A1 macOS job fails on runner variance: 1,261 s against its 1,200 s limit on v0.2.561 with doctor reporting 0 failures, 920 s on rerun; same-day runs of the same code took 920 to 1,084 s, so the limit has little margin | v0.2.561 release runs; rerun 46879741906 | VERIFIED | WP-UX1 |
| F76 | LOW | C8 | The branding footer's leading `---` line ended the commit message for `git format-patch` and `git am`, so every trailer after it, `Signed-off-by` included, was dropped | `git log --format='%(trailers:key=Signed-off-by)'` on footer commits | VERIFIED | FIXED in v0.2.561 (#1488); old commits not rewritten |
| F77 | HIGH | C2 | `man dot` is broken on every chezmoi install: the deployed page is a `.so` stub naming `defaults/share/man/man1/dot.1`, which never existed under `.chezmoiroot`, so man prints only "See the file ..."; no `dot-<domain>` page is installed | rousseau-mbp-m1, `man dot`, 2026-12-02 | VERIFIED | FIXED on \#1489 (WP-B3.1) |
| F78 | MEDIUM | C2 | zsh `dot <Tab>` completes nothing on chezmoi installs: the deployed `_dot` stub reads the completion from `.chezmoi.sourceDir`, which `.chezmoiroot` puts under `defaults/`, where the file never existed | rousseau-mbp-m1, 2026-12-02 | VERIFIED | FIXED on \#1489 (WP-B3.2) |
| F79 | LOW | C2 | Docs a whole-file version-sync exclusion hid: the install tutorial downloads v0.2.561 but verifies and unpacks `dot-0.2.554.tar.gz`, so its commands fail; the agent-card section says the card names 0.2.501 and pre-ADR-020 entrypoints; two "adjust me" tags sat at v0.2.521 and v0.2.539 | `docs/manual/02-tutorials/07-install-methods.md:20`, `docs/manual/03-reference/02-config-files.md:309`, 2026-12-02 | VERIFIED | FIXED on \#1489 (WP-V1) |
| F80 | LOW | C6 | The nightly `beta-testing` and `extended-tests` legs export `USE_BETA_VERSIONS` and `RUN_EXTENDED`, which nothing reads, so both rerun the plain suite | `git grep` finds the two names only where `ci-enforced.yml` sets them | VERIFIED | FIXED on \#1500 (one `full-suite` leg) |
| F81 | LOW | C4 | The 2026-12-02 correction appended `## Checksums` after the Full Changelog line on v0.2.555 to v0.2.561, so seven releases end out of the published order | `tools/ci/check-release-notes.py v0.2.561`, 2026-12-07 | VERIFIED | WP-L4.6 (`--fix` moves the line last) |

### Evidence kept from plan v2: why 20 bugs escaped (2026-09-23)

Each of the 20 bugs fixed in PR \#1134 was traced to the tests on `main` at `e73bb9a5` (READ, from plan v2). Counts overlap where more than one reason applied.

| Escape mechanism | Count | Example |
|----|----|----|
| Source-text grep instead of behaviour | 6 | the rollback test asserted the source contains `git\|reset` |
| Missing input or state partition | 6 | `--jobs 0`; an existing `chezmoi.toml`; no `origin/HEAD` |
| Code outside the coverage denominator or in `LCOV_EXCL` | 6 | `install.sh`, `.tmpl` and Python never measured |
| Help-only smoke or no test | 4 | `test_fm_smoke_rollback_restore` ran `--help` |
| Permissive exit-code assertions | 3 | `fm_expect_rc_in 0 1` hid `dot theme status` exiting 1 on macOS |
| A test or fixture that locked in the bug | 3 | the gateway test expected 200 without a key |
| Execution with no check on the output | 3 | `( set +e ... ) \|\| true` counted as covered |
| OS-specific behaviour never checked | 2 | BSD `mktemp` suffix, `paste -d` |

Assertion census at that HEAD: about 2,010 structural checks (21% of assertions); 119 of 326 regression rows accepted exit 0 or 1; 344 files ran scripts with junk arguments; 2,247 lines ending `) || true`; 152 of 168 auto-generated tests with at most 3 assertion sites; about 22 skips counted as passes.

### Evidence kept from plan v2: the mutation experiment (2026-09-23)

63 hand-written mutants across 15 core scripts (negate a condition, exit 1 to 0, delete a guard or anchor, swap `&&` and `||`, off by one), each run against every test referencing the script (179 tests, green on the unmutated tree); kills from source-grep or lint tests excluded.

| Script | Killed | Script | Killed |
|----|----|----|----|
| `ops/rollback.sh` | 3/7 | `install.sh` | 2/5 |
| `lib/dot/utils.sh` | 1/3 | `bin/dot` | 2/4 |
| `diagnostics/health.sh` | 2/4 | `lib/dot/log.sh` | 1/2 |
| `dot/commands/registry.sh` | 2/3 | `version-sync.sh` | 3/4 |
| `lib/secrets_provider.sh` | 4/5 | `lib/dot/verified-download.sh` | 4/5 |
| `diagnostics/doctor.sh` | 4/5 | `theme/switch.sh` | 4/5 |
| `dot/commands/fleet.sh` | 5/6 | `tools.sh`, `secrets.sh` | 3/3, 2/2 |
| Total (behavioural) | 42/63 = 66.7% | excluding 2 likely-equivalent mutants | 68.9% |

Security-relevant survivors then: R4 (unanchored `rollback-to` index reaching `sed -n "${index}p"`), R5 (restore HOME-escape guard via a symlink), S5 (plain-enc store without an age key returns 0), U1 (`validate_name` anchor), G2 (registry URL anchor), V5 (asset-name path check), Y1 and I2 (version anchors). P1.1's done-when required them killed; the nightly gate now scores 91.7% on a different, tool-generated mutant set (F1). Structural causes recorded then: the coverage runner rewarded execution; the feature-matrix sandbox symlinked the real repo; `health.sh` exited 0 whatever it found; some expected values were read from the system under test; 32 `sleep` calls made tests timing-sensitive.

## 7. Scorecard and the 10/10 bar

Scores use the REPO-STANDARD rubric (4 to 6 partial or manual, 7 to 8 enforced with minor gaps, 9 enforced and documented, 10 a newcomer, a packager and an auditor each succeed unaided). C1 to C8 were scored on 2026-11-25 with `audit_compliance.py`; C9 to C17 are the product rows, marked est. where no gate measures them yet.

| \# | Category | Score | Evidence for the score | Gate that holds it |
|----|----|----|----|----|
| C1 | Identity and README | **7** | template enforced, Quick Start at line 85; 826 of 450 lines (F13); floors not run (F14) | Doc Drift: `check-readme-template.py --enforce`, `check-readme-toolchain.py`, `verify-release-versions` |
| C2 | Documentation | **8** | generated ECOSYSTEM.md and CI-gate table; no API reference (F15); docs build allows warnings (F17) | Doc Drift `make check-drift`; Docs / Links + REUSE |
| C3 | Build and install UX | **7** | 18 man pages and completions tracked (F18, F19); Go built at apply (F20) | Release install smoke (no tree check) |
| C4 | Releases and binaries | **7** | signed tarball, installer, SBOMs; no helper binaries (F25); notes off-format twice (F29) | release workflows; no post-publish audit |
| C5 | Packaging and distribution | **5** | no deb or rpm (F32); AUR SKIP (F33); no submissions (F38) | none |
| C6 | Quality gates in CI | **8** | flake, hermetic, mutation nightly green; no differential (F4) or breakage check (F5); `\|\| true` legs (F7) | Reliability Gate, Coverage, mutation-nightly, flake-detector |
| C7 | Supply chain and security | **7** | Scorecard 8.3, CodeQL, pins, REUSE; `supply-chain/` empty (F39) | OpenSSF Scorecard, CodeQL, govulncheck, deps.dev Validation |
| C8 | Community and governance | **8** | issue forms, PR template; no org `.github` (F45); branch funnel bypassed (F47) | Pre-Commit Hooks, Compliance Guard |
| C9 | Correctness: test trustworthiness | **7** | mutation 91.7% at a 90% floor; 51 grep lines; 10 survivors | mutation-nightly (`--min-score 90`) |
| C10 | Correctness: honest coverage | **7** | floors 98% (full) and 96% (behavioural); 334 junk-argument files | Coverage |
| C11 | Performance: speed | **6** | est.: zsh 53 to 76 ms against 50 ms (F53); hook p95 about 30 ms after P0.1 | dot-cli-bench, perf-baseline, hook bench |
| C12 | Performance: measurability | **5** | est.: benchmark workflows exist, no history or intervals (F54) | perf-baseline (no history) |
| C13 | Portability | **6** | Cross-Platform Test green; no differential (F4) | Cross-Platform Test |
| C14 | Security (product) | **7** | Scorecard 8.3; AI policy enforced (ADR-025); trust path not started (F42) | Enhanced Security Pipeline |
| C15 | UX and ease of use | **5** | drill A1 13 to 17 min against 5 (F55) | drill-newcomer (20 min budget) |
| C16 | Interfaces and extensibility | **5** | SDK v1, 17 manifests, `cli/catalog.v1`; no third-party plugin path (F63) | CLI contract check (`check-cli-contract.py`) |
| C17 | Design consistency | **6** | est.: manifests drive names (ADR-020); help, man and completions not generated from them | Core and delivery contracts |

REPO-STANDARD average (C1 to C8): 57 / 8 = 7.1. Product average (C9 to C17): 54 / 9 = 6.0.

### C1. Identity and README: the 10/10 bar

1. `check-readme-template.py --enforce` passes and `README.md` is at most 450 lines.
2. Every toolchain floor in `docs/MINIMUM-TOOLCHAIN.md` runs in the differential job (WP-Q6.1).
3. Every version in the README matches `.chezmoidata.toml` and `mise.toml` (`verify-release-versions`, 34 surfaces today).

**Gate:** Doc Drift, required on `main`.

### C2. Documentation: the 10/10 bar

1. One rendered manual at doc.dotfiles.io built with warnings denied.
2. An API reference with 100% of exported SDK functions and Go symbols documented.
3. A migration guide with a runnable block for each of 8 competitors.
4. `docs/IMPLEMENTATION-PLAN.md` is the plan's source of truth.

**Gate:** Docs / Links + REUSE and the manual build, both required.

### C3. Build and install UX: the 10/10 bar

1. `git ls-files '*.1'` and the tracked completion list are empty.
2. `make DESTDIR=/tmp/stage install` matches `tests/fixtures/install-tree.txt` on Ubuntu, macOS and Alpine; `make uninstall` leaves an empty tree.
3. A fresh apply needs no Go toolchain.

**Gate:** `release-install-smoke.yml`, required.

### C4. Releases and binaries: the 10/10 bar

1. Every release carries binaries for linux gnu and musl (x86_64, aarch64), darwin (arm64, amd64) and windows amd64, each with SHA256SUMS, Sigstore bundle, SLSA provenance and SBOM.
2. Immutable Releases is on.
3. A post-publish job checks title, sections, checksums and no em dash, and corrects deviations.
4. CHANGELOG passes a Keep a Changelog linter.

**Gate:** release workflows plus `release-attestation-check.yml`; drill A3.

### C5. Packaging and distribution: the 10/10 bar

1. deb, rpm and AUR install, test and uninstall in CI containers; lintian, rpmlint and namcap clean.
2. At least two distributions carry the package; Repology badge in the README.
3. `docs/packaging.md` alone lets drill A2 succeed offline.

**Gate:** a packaging workflow per format, required; drill A2.

### C6. Quality gates in CI: the 10/10 bar

1. A cross-OS differential job on 4 runners.
2. Manifest, JSON-schema and Go API breakage checks against the last tag.
3. Each feature flag per push, pairs nightly.
4. Complexity baselines empty; no `|| true` on a suite.

**Gate:** CI (Standards Enforced) and the new jobs, required.

### C7. Supply chain and security: the 10/10 bar

1. Scorecard at its one-maintainer ceiling with the ceiling stated in `SECURITY.md`.
2. cargo-vet and OSV-Scanner over every lockfile.
3. KEYS.asc and WKD checked for expiry.

**Gate:** OpenSSF Scorecard, Enhanced Security Pipeline.

### C8. Community and governance: the 10/10 bar

1. `sebastienrousseau/.github` holds reusable workflows, forms and the PR template; a nightly family check reads every member.
2. A topic PR to `main` while a `feat/v*` PR is open fails CI.
3. Devcontainer boots to a green `make test-quick` in at most 5 min.

**Gate:** Compliance Guard and the nightly family check.

### C9 to C17. Product rows: the 10/10 bar

1. C9: nightly 0 survivors on core, every plugin at least 80%, PR gate at 90%; flake rate under 0.1% over 50 reruns.
2. C10: one behavioural lane at 98% with no junk-argument runs.
3. C11: first prompt at most 50 ms and command lag at most 10 ms (zsh-bench) on macOS and Linux; `dot <cmd>` at most 60 ms p50 and 100 ms p95; plugin dispatch at most 5 ms.
4. C12: every SLO has at least 30 runs, median and 95% CI, history per OS.
5. C13: the contract suite passes on macOS, glibc, musl, WSL and PowerShell 7 with identical exit codes.
6. C14: installer, updater and plugins verified fail-closed; agents sandboxed by default; signed agent audit log.
7. C15: fresh machine to working shell in at most 5 min; `--json` and `--plain` on every command.
8. C16: `dot cli new` produces a repo that passes every family gate on its first CI run; a third-party plugin ships without touching core.
9. C17: one registry generates help, completions for 5 shells, man pages and README tables; palettes meet WCAG 2.2 AA.

**Gate:** each row's job in section 10; drills A1, A2, A3.

### Score history

| Date | Average | Change and reason |
|----|----|----|
| 2026-09-23 | 6.5 | first REPO-STANDARD scoring (plan v2): 7, 8, 6, 6, 5, 5, 7, 8 |
| 2026-11-25 | 7.1 | re-scored with `audit_compliance.py`: C3 6 to 7, C4 6 to 7, C6 5 to 8 |
| 2026-11-29 | 7.1 | evidence re-checked, tool not re-run; no category moved |

## 8. Ceilings code cannot lift

| Item | Today | Ceiling now | What lifts it |
|----|----|----|----|
| Scorecard Code-Review | 0 | 0 with one maintainer (D24) | a second maintainer who reviews |
| Scorecard Contributors | 0 | 0 | contributors from other organisations |
| Scorecard Branch-Protection | 3 | 3 without required approvals by another person | a second maintainer |
| Scorecard overall | 8.3 | about 8.6 with every other check at 10 | the three rows above |
| CII Best Practices | 5 | passing needs the owner to fill the form | owner action (WP-S7.4) |
| Immutable Releases | off | on once releases are draft-first | owner toggles it (WP-L4.4) |
| Distribution submissions | 0 | the owner sends each one | owner action (WP-P5.7) |
| Secret scanning validity checks and generic patterns | off | not offered for this personal public repository | GitHub offering them |
| dot-top Apple power counters | IOReport | macOS 27 needs a private entitlement | Apple; dot-top degrades to n/a |

## 9. Market and alternatives

| Alternative | Adoption | Best at | Where dotfiles differs or loses |
|----|----|----|----|
| herdr and herdr-core | 48.9k stars, Apache-2.0, Rust (read 2026-11-07) | the terminal runtime for agents; status via OSC 7501 | no sandbox, permission broker or agent brands; desktop telemetry on by default. dot ai adopted hc as an optional runtime (P0.4) and owns policy, cost and fleet |
| Omarchy 4 | about 45.1k stars (2026-10-18), \$18.5M (plan v2) | polished product distro, agents pre-wired, theme engine | Arch and Hyprland only; dot is cross-platform and neutral |
| chezmoi 2.73.2 | about 22.0k stars (2026-10-18) | cross-OS templating, about 15 secret backends | dot is built on it and inherits this layer |
| mise v2026.10.13 | about 35.1k stars, 731 contributors (2026-10-18) | pinned cosign identities, SLSA verification, release-age delay | the bar for dot's own supply chain |
| Nix home-manager, nix-darwin | 10.4k and 5.9k stars (2026-09) | atomic generations, whole-closure rollback | dot's rollback is file-level until generations land (WP-N4) |
| Claude Code, Codex, Copilot CLI | 148k, 126k, 11k stars (2026-09) | native sandboxes, plugin marketplaces | each governs only itself; dot governs all of them |
| claude-squad, Agent of Empires, agent-deck, workmux | not measured | worktree plus tmux per agent, dashboards | claude-squad is AGPL; none governs policy or cost |
| Coder, Bifrost Edge, Nightfall, Noma | funded | agent firewalls, MCP inventory through MDM | enterprise and MDM-bound; dot governs locally and exports to Fleet |
| Stylix, matugen, catppuccin | 2.4k, 2.0k, 19.8k stars (2026-09) | Nix theming, Material You, port breadth | none combines wallpaper extraction, a contrast guarantee and all-app output |
| btop 1.4.7, atop 2.13.0 | not measured | system monitoring; atop records and replays | neither attributes processes, energy or tokens to agent sessions (dot-top's gap); btop measured at 2.05% CPU, 11.3 MiB (2026-10-18) |
| Fleet (osquery) | 6.9k stars, \$27M (2026-09) | GitOps MDM for up to 400k hosts | integrate (posture report, osquery extension), do not compete |

**Gap we can own:** one local, telemetry-free control plane that installs, sandboxes, enforces policy on, prices and monitors every coding agent across macOS and Linux, with signed releases and accessible theming as the adoption funnel.

## 10. Work packages

### Reference: the dot-\* target architecture

This is the architecture M7 to M9 build (READ from the ecosystem plan v3, the research report and `docs/ecosystem.toml`; names per ADR-020).

- **Naming rules N1 to N17:** one lowercase singular domain word of 2 to 8 letters; repo `dot-<domain>` provides exactly `dot <domain>`; grammar `dot <domain> [<object>] <verb>`; 37 approved verbs plus `send` and `wait` (ADR-024), each with a PowerShell mapping; one spelling, no synonyms; aliases only for six daily shortcuts and deprecated names; exit codes 0 ok, 1 warn, 2 critical, 64 usage, 75 locked, 127 unknown, 130 interrupted; XDG paths `$XDG_{CONFIG,STATE,CACHE}_HOME/dot/<domain>`; side-effect class `read`, `write` or `destructive` per command; per-domain locks.
- **Family (D10, D15):** host `dot-cli` (`dot`, `dot cli`); domains `config`, `shell`, `tool`, `session`, `top`, `ai`, `agent`, `mcp`, `theme`, `doctor`, `system`, `secret`, `security`, `attest`, `fleet`, `ui`; distro `dotfiles`; infrastructure `.github`, `plugin-template`, `homebrew-tap`, `scoop-bucket`. Today all 17 live under `plugins/`; only `dot-top`, `homebrew-tap` and `scoop-bucket` exist as repositories.
- **Waves (P3):** wave 1 `dot-fleet`, `dot-attest`, `dot-security`, `dot-ui`, `dot-mcp`; wave 2 `dot-secret`, `dot-agent`, `dot-ai`, `dot-tool`; wave 3 `dot-theme`, `dot-doctor`, `dot-system`, `dot-session`, `dot-shell`, `dot-config`, then the split into `dot-cli` and `dotfiles`.
- **Plugin model:** a plugin is one repo, one signed per-OS archive plus `dot-plugin.toml`, installed under `$XDG_DATA_HOME/dot/plugins/<name>/<ver>/`; it contributes typed components (`command`, `provider` through core transactions, `verifier` in WASM, `config`, `shell` with `mode = lazy|deferred|eager` and a `budget_ms`, `completion`, `doctor-check`, read-only `mcp-tool`, `hook`, `contracts` with `provides` and `consumes`).
- **Contracts:** each a file or `--json` command with a JSON Schema in `schemas/` and a `schema` field: manifest v1; palette (`$XDG_STATE_HOME/dot/theme/palette.env`); roster (`roster.v1`, from `plugins/ai/roster.toml`); agent events (`agent-event.v1`, state files plus a 0600 datagram socket); session list (`session.v1`); top snapshot (`top-snapshot.v1`, `top-plugin.v1`); doctor check (`doctor-check.v1`); fleet hosts; distro lockfile `plugins.lock` (version, sha256, signer per platform).
- **Consistency machinery:** a copier `plugin-template` wrapped by `dot cli new`; reusable workflows pinned by SHA in `.github`; one Renovate preset aimed at `feat/v<next>`; provider and consumer contract tests; `ecosystem.toml` drives nightly checks (name equals command, signed latest release, no duplicate charter); multi-gitter and turbolift for family-wide changes; agents prepare, the owner merges.
- **Budgets per package (targets, 2026-10-18):** distro shell first prompt at most 50 ms, command lag at most 10 ms; per-plugin shell component lazy, eager at most 2 ms, 0 `dot-*` execs per prompt; `dot` host `--version` at most 10 ms p50, dispatch at most 5 ms, RSS at most 15 MB; SDK sourcing at most 3 ms; event emit at most 10 ms p95 with a 50 ms timeout; dot-top at most 1.0% of a core at 1 s with 600 processes, at most 20 MiB, first frame at most 80 ms, at most 50 allocations per frame, at most 4 KiB per idle frame, recordings at most 30 MB per day; dot-session pick first line at most 100 ms; dot-attest verify at most 100 ms; dot-ui start at most 10 ms. On shared runners, gate on instruction count (plus or minus 5%) and peak RSS; wall-clock SLOs need pinned runners.
- **Measured baselines behind the budgets (2026-10-18, one loaded A18 Pro laptop, macOS):** `zsh -i -c exit` 90.6 ms; `zsh -f` 8.1 ms; fish 45.0 ms; `dot --help` 45.7 ms via wrapper, 24.6 ms direct; sourcing `utils.sh` about 7 ms more than `ui.sh`; Go hello-world 3.59 ms and 4.03 MB, Rust 2.65 ms and 1.43 MB; libproc collector 0.454% CPU and 9.3 MiB against gopsutil 1.465% and 13.7 MiB; Lip Gloss frame 1.8 to 2.6 ms and about 17.9k allocations. No Linux number was measured.

### Milestone M3 (shipped in v0.2.562, 2026-12-05): hygiene and install UX (wave 3)

Ships the REPO-STANDARD install phase plus the open branch-audit fixes. No caller breaks: man pages and completions are generated, not removed from installs.

#### WP-H1. Hygiene gate for the family

- **State:** DONE (2026-12-02; F29 recurred in v0.2.562 and v0.2.563, now WP-L4.6)
- **Problem:** the hygiene gate requires open PRs folded in and the release format met; \#1470 bypasses the release branch (F47), dot-top has an open Dependabot PR (F50), v0.2.555 and v0.2.556 notes lack Checksums (F29).
- **Change:** open `feat/v0.2.557`; fold \#1470 into it; prepare corrected notes for v0.2.555 and v0.2.556 with the checksums block for the owner to apply with `gh release edit`; merge dot-top \#9 into a dot-top release branch.
- **Files:** release notes for v0.2.555 and v0.2.556; dot-top `.github/workflows/*`.
- **Interface:** none.
- **Test first:** `gh release view v0.2.556 --json body | grep -c '^## Checksums'` returns 0 today.
- **Done when:** that command returns 1 for both releases; `gh pr list -R sebastienrousseau/dot-top` shows no Dependabot PR; \#1470's change is in `feat/v0.2.557`.
- **Gate:** WP-L4.6 keeps the notes right; Dependabot auto-merge policy for dot-top.
- **Breaking:** none.
- **Rollback:** `gh release edit` with the previous body (kept in the PR description).
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau (applies the notes); agent prepares

#### WP-B3.1. Man pages generated, not committed

- **State:** DONE (v0.2.562: 0 tracked `.1` files; chezmoi generates the pages on apply, fixing F77)
- **Problem:** F18: man pages are committed; `make man` and the drift gate only keep them honest.
- **Change:** generate man pages from `plugins/*/dot-plugin.toml` at `make`, `make install` and release time; ship them in release archives; delete the tracked copies; chezmoi installs them from the archive or generates them in a `run_onchange_` script.
- **Files:** `Makefile`, `GNUmakefile`, `tools/docs/gen_man.*`, `share/man/man1/*.1` (deleted), release workflow.
- **Interface:** `man dot`, `man dot-<domain>` keep working.
- **Test first:** a test asserting `git ls-files '*.1'` is empty fails today with 18 entries.
- **Done when:** `git ls-files '*.1' | wc -l` is 0; `man dot` works after install on macOS and Linux.
- **Gate:** Doc Drift (generator check) and the install smoke.
- **Breaking:** none for users; contributors no longer edit `.1` files.
- **Rollback:** revert the commit; the generator output can be committed again.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-B3.2. Completions generated for 5 shells, not committed

- **State:** DONE (v0.2.562: 0 tracked completion files; F19 and F78 fixed)
- **Problem:** F19: completion files are tracked and hand-shaped.
- **Change:** generate bash, zsh, fish, nushell and PowerShell completions from the manifests at the same three points as WP-B3.1; generate once per version and cache, never per shell start.
- **Files:** completion generator under `tools/`, tracked completion files (deleted), `defaults/dot_local/share/bash-completion`, `defaults/dot_local/share/zsh`.
- **Interface:** `dot cli completion <shell>` prints the generated script.
- **Test first:** a completion test per shell that runs against generated output fails while the tracked files are the source.
- **Done when:** no tracked completion files; one completion test per shell green; zsh startup within its bench threshold.
- **Gate:** Core and delivery contracts; dot-cli-bench.
- **Breaking:** none.
- **Rollback:** revert; restore tracked files from the previous tag.
- **Effort:** M · **Depends on:** WP-B3.1 (shared generator) · **Owner:** Sebastien Rousseau

#### WP-B3.4. Install smoke checks the exact tree

- **State:** DONE (v0.2.562: exact-tree check, Alpine job)
- **Problem:** F21: an extra or missing installed file passes the smoke today.
- **Change:** `release-install-smoke.yml` runs `make DESTDIR=/tmp/stage PREFIX=/usr install` on Ubuntu, macOS and Alpine and diffs the tree against `tests/fixtures/install-tree.txt` (bin, `share/man/man1`, completion directories, licences).
- **Files:** `.github/workflows/release-install-smoke.yml`, `tests/fixtures/install-tree.txt`, `GNUmakefile`.
- **Interface:** `make install` honours `PREFIX` and `DESTDIR`.
- **Test first:** delete one line from the fixture and see the job fail.
- **Done when:** the job is green on 3 runners and an extra installed file fails it.
- **Gate:** `release-install-smoke.yml`, required.
- **Breaking:** none.
- **Rollback:** revert the workflow change.
- **Effort:** S · **Depends on:** WP-B3.1, WP-B3.2 · **Owner:** Sebastien Rousseau

#### WP-B3.5. `make uninstall` leaves nothing

- **State:** DONE (v0.2.562: 0 files left on Ubuntu, macOS and Alpine)
- **Problem:** F22: uninstall is not checked.
- **Change:** after WP-B3.4's install, run `make DESTDIR=... uninstall` and assert an empty staging tree.
- **Files:** `GNUmakefile`, `release-install-smoke.yml`.
- **Interface:** `make uninstall`.
- **Test first:** the empty-tree assertion fails if any installed path is left out of the uninstall list.
- **Done when:** empty staging tree on Ubuntu, macOS and Alpine.
- **Gate:** `release-install-smoke.yml`.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** WP-B3.4 · **Owner:** Sebastien Rousseau

#### WP-B3.6. Every native install route tested

- **State:** DONE (v0.2.562: F23 fixed; all four routes green)
- **Problem:** F23: npm, nix, Homebrew and Scoop routes are not installed in CI.
- **Change:** CI installs through `npm pack` plus `npm install -g`, `nix build`, the Homebrew formula and Scoop, then runs `dot --version`.
- **Files:** a new install-routes workflow; `pkg/brew`, `pkg/nix`, `pkg/scoop`, `package.json`.
- **Interface:** none.
- **Test first:** a deliberately wrong version in the formula fails the Homebrew leg.
- **Done when:** each route reports the release version on its platform.
- **Gate:** the install-routes workflow, required on release branches.
- **Breaking:** none.
- **Rollback:** disable the workflow.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-R1.5. Minimum-toolchain policy exercised

- **State:** BLOCKED (D2; the run at each floor waits for WP-Q6.1)
- **Problem:** F14: the PowerShell floor is undecided and floors are not run.
- **Change:** record D2 in `docs/MINIMUM-TOOLCHAIN.md` with when a floor may rise (release note plus ADR) and a table of Debian stable, Ubuntu LTS, Fedora, macOS current and previous, Windows 11 against bash, zsh, fish, PowerShell and chezmoi; run the differential job at each floor.
- **Files:** `docs/MINIMUM-TOOLCHAIN.md`, `tools/ci/check-readme-toolchain.py`, the differential workflow.
- **Interface:** README Requirements table.
- **Test first:** a floor below what the differential job installs fails the check.
- **Done when:** the check reads floors from `mise.toml`, `install.sh` and the badge, and the differential job runs at each floor.
- **Gate:** Doc Drift and the differential job.
- **Breaking:** raising a floor is breaking for users below it; recorded in the release notes.
- **Rollback:** revert the floor value.
- **Effort:** M · **Depends on:** D2, WP-Q6.1 · **Owner:** Sebastien Rousseau

#### WP-I1. iCloud links converge, report and cover all nine folders

- **State:** DONE (v0.2.562: F9, F10, F11 and F12 fixed; Drop and Safe per D32)
- **Problem:** F9: `Drop` and `Safe` missing (`defaults/run_before_macos-icloud-symlinks.sh.tmpl:141-149`); F10: drift tests hard-code the list (`test_macos_icloud_symlinks_safety.sh:244`, `test_macos_icloud_symlinks_manifest.sh:37`); F11: no `dot` surface; F12: no tally, unbounded log, `mkdir -p "$LOG_DIR"` at line 96 before the opt-outs.
- **Change:** first derive both tests' lists by parsing `CANDIDATES` from the template and asserting set inclusion both ways against the rendered `.chezmoiignore` Darwin block; then add `Drop` and `Safe` (D5); add `dot system icloud status` and `link` (or the closest ADR-020 verb) plus a `doctor-check` row reporting linked, skipped and unlinked counts, explaining native Desktop and Documents sync; print a counted summary; cap the log at a size; move `mkdir` below the opt-outs.
- **Files:** the template, the two regression tests, `tests/unit/misc/test_macos_icloud_symlinks.sh`, `plugins/system/dot-plugin.toml`, `plugins/doctor/`.
- **Interface:**

``` sh
dot system icloud status [--json]   # read
dot system icloud link               # write, converges now
```

- **Test first:** add a bogus candidate locally and see the derived drift test fail; a fresh-machine simulation with `~/.dotfiles.icloud-skip` that finds `~/.local/state/dot/system` created fails today.
- **Done when:** a sandboxed fresh-machine run that skips on the first pass links on a later pass; `Drop` and `Safe` are managed; adding an unignored candidate fails the suite; a full opt-out writes nothing.
- **Gate:** Reliability Gate (regression suites).
- **Breaking:** none; two more folders become symlinks only when empty or absent, as the safety matrix already enforces.
- **Rollback:** remove the two names; existing symlinks stay and point at iCloud.
- **Effort:** M · **Depends on:** D32 (made) · **Owner:** Sebastien Rousseau

#### WP-Q6.11. Stop discarding suite failures in CI

- **State:** DONE (v0.2.562: F7 fixed; F80 fixed on \#1500)
- **Problem:** F7: `ci-enforced.yml:614,620` run the suite with `|| true`.
- **Change:** remove `|| true`; if a leg is known red, mark the job `continue-on-error: true` so the state shows in the UI.
- **Files:** `.github/workflows/ci-enforced.yml`.
- **Interface:** none.
- **Test first:** a seeded failing test in the extended suite turns the leg red once `|| true` is gone.
- **Done when:** `grep -n 'test_runner.sh || true' .github/workflows/*.yml` returns nothing.
- **Gate:** a lint in Compliance Guard banning `|| true` after `test_runner.sh`.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-V1. Line-level keep marker for version-sync

- **State:** DONE (v0.2.562: F58 and F79 fixed)
- **Problem:** F58: historical references inside synced files are protected only by whole-file exclusion (`scripts/version-sync.sh:337`).
- **Change:** a trailing `version-sync:keep` marker leaves a line alone; sweep `grep -rnE 'v0\.2\.5[0-9]{2}'` and classify each hit as surface or history; a fixture test with one surface and one marked line.
- **Files:** `scripts/version-sync.sh`, `tests/unit/*/test_version_sync*.sh`.
- **Interface:** the marker comment.
- **Test first:** the fixture's marked line changes under today's script.
- **Done when:** a dry-run bump leaves every marked line untouched and the test fails if the marker is removed.
- **Gate:** Sync Versions workflow.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-D1. Plan source of truth in the repository

- **State:** DONE (v0.2.562: F48 fixed)
- **Problem:** F48: no `docs/IMPLEMENTATION-PLAN.md`; the plan lives only in this artifact.
- **Change:** commit this plan as `docs/IMPLEMENTATION-PLAN.md` with the template's instruction comment; the artifact renders it.
- **Files:** `docs/IMPLEMENTATION-PLAN.md`.
- **Interface:** none.
- **Test first:** a docs check that requires the file fails today.
- **Done when:** the file exists on `main` and its "As of" matches the artifact.
- **Gate:** Doc Drift (file present, next-review date not in the past).
- **Breaking:** none.
- **Rollback:** delete the file.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-E1. ADR-019: the split supersedes "single repository, deliberately"

- **State:** OPEN (F49)
- **Problem:** F49: `docs/ECOSYSTEM.md:10` contradicts D10; ADR-013 and ADR-016 need the amendments the research listed (doctor proposes, core applies; manifest discovery only).
- **Change:** write ADR-019 recording D10 and the conditions of D4; amend ADR-013 and ADR-016; rewrite the ECOSYSTEM.md introduction to point at the ADR.
- **Files:** `docs/adr/ADR-019-*.md`, `docs/adr/ADR-013-*.md`, `docs/adr/ADR-016-*.md`, `docs/ECOSYSTEM.md`.
- **Interface:** none.
- **Test first:** none needed beyond the link check (documentation only).
- **Done when:** ADR-019 is merged and `grep -c 'single repository, deliberately' docs/ECOSYSTEM.md` is 0.
- **Gate:** Docs / Links + REUSE.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** D4 · **Owner:** Sebastien Rousseau

### Milestone M4 (v0.2.567 to v0.2.568; L4.6 and L4.8 earlier): release binaries and the trust path (wave 4)

Pre-built, signed binaries replace building Go at apply, and every download path verifies fail-closed. Users without Go gain an install path; `--insecure` becomes explicit.

#### WP-L4.1. CHANGELOG in Keep a Changelog form

- **State:** OPEN (F24)
- **Problem:** F24: headings read `## v0.2.556 (2026-11-29)` (`CHANGELOG.md:13`).
- **Change:** convert every heading to `## [0.2.556] - 2026-11-29` with Added, Changed, Fixed and Security groups and compare links, by script; the release script writes the same form.
- **Files:** `CHANGELOG.md`, the conversion script, the release script.
- **Interface:** none.
- **Test first:** a changelog linter fails on today's file.
- **Done when:** the linter passes in CI and the release notes' Highlights match the section.
- **Gate:** Doc Drift.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-L4.2. Pre-built binaries across the target matrix

- **State:** OPEN (F25)
- **Problem:** F25: no binaries for dot-ui, dot-ai-tui, dot-mcp, dot-policy, dot-ai-serve or the WASM verifier.
- **Change:** GoReleaser for the five Go helpers with `release.name_template: "{{ .ProjectName }} {{ .Version }}"`; targets linux gnu and musl static x86_64 and aarch64, darwin arm64 and amd64, windows amd64; the verifier ships as `dot-attest.wasm`; each archive holds binary, man page, completions and both licences.
- **Files:** `.goreleaser.yaml`, release workflows.
- **Interface:** release asset names `<tool>_<ver>_<os>_<arch>.tar.gz`.
- **Test first:** a dry-run check that lists the expected archives fails today.
- **Done when:** a dry run produces every archive; each binary runs `--version` in scratch, alpine, ubuntu and on macOS and Windows runners.
- **Gate:** release dry-run job.
- **Breaking:** none.
- **Rollback:** stop attaching binaries; apply-time builds remain until WP-B3.3.
- **Effort:** L · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-L4.3. Provenance on every archive

- **State:** OPEN (F26)
- **Problem:** F26: the new archives need provenance from the start.
- **Change:** SHA256SUMS, a Sigstore bundle and `actions/attest-build-provenance` per archive; Go build info checked with `go version -m`; `cargo auditable` for the verifier; a CycloneDX SBOM per binary.
- **Files:** release workflows.
- **Interface:** none.
- **Test first:** drill A3 fails on an archive without a bundle.
- **Done when:** drill A3 verifies every new asset.
- **Gate:** `release-attestation-check.yml`.
- **Breaking:** none.
- **Rollback:** revert the workflow steps.
- **Effort:** M · **Depends on:** WP-L4.2 · **Owner:** Sebastien Rousseau

#### WP-L4.4. Immutable releases

- **State:** BLOCKED (owner toggles the setting; post-publish uploads first, F27)
- **Problem:** F27: Immutable Releases is off and `security-release.yml` and `manual-publish.yml` upload after publish.
- **Change:** make releases draft-first (create draft, every workflow attaches, then publish); the owner turns on Immutable Releases; `release-attestation-check.yml` asserts assets cannot be replaced.
- **Files:** `.github/workflows/release*.yml`, `security-release.yml`, `manual-publish.yml`, `release-attestation-check.yml`.
- **Interface:** none.
- **Test first:** with the setting on in a dry run, a post-publish upload fails.
- **Done when:** the API reports `enabled: true` and the check passes on the next release.
- **Gate:** `release-attestation-check.yml`.
- **Breaking:** none.
- **Rollback:** the owner turns the setting off; published releases stay immutable (irreversible for those).
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-L4.5. Dry run before any new release machinery

- **State:** OPEN (F28)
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

#### WP-L4.6. Post-publish audit, automated

- **State:** IN REVIEW (\#1500: F29 recurred in v0.2.562 and v0.2.563; F81)
- **Problem:** F29: two releases shipped without Checksums and nothing caught it.
- **Change:** after publish, a job reads `gh release view --json name,body`, checks title `dotfiles <VER>`, section order, the checksums block, the Full Changelog line and no em dash, and corrects with `gh release edit`.
- **Files:** a post-publish workflow and its checker script.
- **Interface:** none.
- **Test first:** run the checker against v0.2.556 today and see it report the missing section.
- **Done when:** a deliberately malformed dry-run release is detected and corrected.
- **Gate:** the post-publish workflow on every release.
- **Breaking:** none.
- **Rollback:** disable the job.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-L4.7. Registry publishing by OIDC only

- **State:** OPEN (F30)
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

#### WP-L4.8. Signed tags checked at release

- **State:** DONE (v0.2.562: F31 and F69 fixed)
- **Problem:** F31.
- **Change:** the release job refuses a tag that is not a signed annotated tag whose message is `dotfiles v<VERSION>`.
- **Files:** release preflight script.
- **Interface:** none.
- **Test first:** a lightweight test tag passes the dry run today.
- **Done when:** it fails the dry run.
- **Gate:** release preflight.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** WP-L4.5 · **Owner:** Sebastien Rousseau

#### WP-B3.3. Stop compiling Go helpers at apply time

- **State:** OPEN (F20)
- **Problem:** F20: `run_onchange_24` to `27` build four Go helpers on every machine.
- **Change:** install the signed release binaries from WP-L4.2, verified as in WP-S7.6; build from source only with `DOT_BUILD_FROM_SOURCE=1` or when no binary exists for the platform.
- **Files:** `defaults/run_onchange_2[4-7]-*.sh.tmpl`.
- **Interface:** `DOT_BUILD_FROM_SOURCE=1`.
- **Test first:** a fresh apply in a container without Go fails today.
- **Done when:** that apply succeeds and the log shows verification, not a build.
- **Gate:** drill A1.
- **Breaking:** none.
- **Rollback:** set `DOT_BUILD_FROM_SOURCE=1` or revert.
- **Effort:** M · **Depends on:** WP-L4.2, WP-S7.6 · **Owner:** Sebastien Rousseau

#### WP-S7.6. Fail-closed verification for install, update and plugins

- **State:** OPEN (F42; P2.3 not started)
- **Problem:** F42.
- **Change:** `install.sh`, `dot system update` and `dot cli install` verify the Sigstore bundle and SLSA provenance with the identity pinned to `sebastienrousseau/<repo>` and its release workflow on `refs/tags/v*`, using a TUF-refreshed trust root; `--insecure` is explicit and logged; plugin install shows the capability diff and asks for consent; the signed module registry (2 modules today) uses the same path.
- **Files:** `install.sh`, `lib/dot/verified-download.sh`, `plugins/cli/libexec/registry.sh`, `plugins/system/libexec/system.sh`.
- **Interface:**

``` sh
dot cli install <plugin> [--from <archive> --bundle <json>] [--insecure]
dot cli verify <plugin>
```

- **Test first:** tampered-archive and wrong-signer fixtures install successfully today.
- **Done when:** both fail closed on macOS, Linux and Windows.
- **Gate:** a tamper-rejection test per download path in Enhanced Security Pipeline.
- **Breaking:** an install without a valid signature fails unless `--insecure`; release-noted.
- **Rollback:** `--insecure` per call; revert for all.
- **Effort:** L · **Depends on:** D16 (done) · **Owner:** Sebastien Rousseau

### Milestone M5 (about v0.2.569 to v0.2.570): distro packaging and supply chain (wave 5)

Packages for distro maintainers, tested in containers; supply-chain state becomes real.

#### WP-P5.1. deb and rpm packages, installed in CI

- **State:** OPEN (F32)
- **Problem:** F32.
- **Change:** one `pkg/nfpm.yaml` fed by the release build produces deb and rpm with FHS paths, man pages, completions and licences; CI installs, runs `dot --version` and `dot doctor --json`, removes them in debian:stable, ubuntu:24.04 and fedora:latest.
- **Files:** `pkg/nfpm.yaml`, a packaging workflow.
- **Interface:** `.deb` and `.rpm` release assets.
- **Test first:** the packaging job fails with no package to install.
- **Done when:** lintian and rpmlint report no errors; both packages attach to the release.
- **Gate:** the packaging workflow.
- **Breaking:** none.
- **Rollback:** stop attaching the packages.
- **Effort:** M · **Depends on:** WP-B3.1, WP-B3.2 · **Owner:** Sebastien Rousseau

#### WP-P5.2. AUR with real checksums

- **State:** OPEN (F33)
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

#### WP-P5.3. Homebrew, Nix and Scoop tested from the release

- **State:** OPEN (F34)
- **Problem:** F34.
- **Change:** `brew audit --strict` and a source build; `nix flake check` plus a nixpkgs-style expression; Scoop checkver and an install on Windows.
- **Files:** `pkg/brew`, `pkg/nix`, `pkg/scoop`, the packaging workflow.
- **Interface:** none.
- **Test first:** a broken formula passes today.
- **Done when:** all three are green on each release candidate.
- **Gate:** the packaging workflow.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-P5.4. Container image fully pinned and signed

- **State:** OPEN (F35)
- **Problem:** F35.
- **Change:** pin the last base by digest; sign with cosign, attach an SBOM attestation, build multi-arch.
- **Files:** the unpinned `Dockerfile`, the image workflow.
- **Interface:** none.
- **Test first:** Scorecard Pinned-Dependencies lists the unpinned base today.
- **Done when:** it lists none and `cosign verify` passes in drill A3.
- **Gate:** OpenSSF Scorecard.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-P5.5. Reproducible builds, verified before claimed

- **State:** OPEN (F36)
- **Problem:** F36.
- **Change:** build tarball, deb, rpm and Go binaries twice on separate runners with `SOURCE_DATE_EPOCH`, sorted tar entries and `gzip -n`; compare; on difference upload a diffoscope report and fail.
- **Files:** a reproducibility workflow.
- **Interface:** none.
- **Test first:** the comparison fails on today's tarball if timestamps differ (to confirm).
- **Done when:** two consecutive releases reproduce bit for bit; only then does `docs/packaging.md` say so.
- **Gate:** the reproducibility workflow.
- **Breaking:** none.
- **Rollback:** remove the claim.
- **Effort:** M · **Depends on:** WP-P5.1 · **Owner:** Sebastien Rousseau

#### WP-P5.6. `docs/packaging.md` complete for maintainers

- **State:** OPEN (F37)
- **Problem:** F37.
- **Change:** licence grant, toolchain policy, pin model (`mise.lock`, `go.sum`, `Cargo.lock`, `flake.lock`), offline build and test with vendored dependencies, signature verification, one section per format.
- **Files:** `docs/packaging.md`.
- **Interface:** none.
- **Test first:** drill A2 fails following today's file.
- **Done when:** drill A2 succeeds using only this file.
- **Gate:** drill A2.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** WP-P5.1, WP-P5.2 · **Owner:** Sebastien Rousseau

#### WP-P5.7. Distribution submissions

- **State:** BLOCKED (owner sends each one, section 8)
- **Problem:** F38.
- **Change:** the agent prepares AUR publish, a nixpkgs PR, homebrew-core once notable, Scoop extras, a Debian ITP and a Fedora review; the owner sends them; state tracked in `docs/packaging.md`.
- **Files:** `docs/packaging.md`.
- **Interface:** none.
- **Test first:** not applicable (external process).
- **Done when:** at least two distributions carry the package.
- **Gate:** Repology check in WP-P5.8.
- **Breaking:** none.
- **Rollback:** request removal from each distribution.
- **Effort:** L · **Depends on:** WP-P5.1 to WP-P5.6 · **Owner:** Sebastien Rousseau

#### WP-P5.8. Repology badge

- **State:** BLOCKED (needs WP-P5.7)
- **Problem:** F38 consequence: no Repology tracking.
- **Change:** add the badge once Repology tracks at least two distributions.
- **Files:** `README.md`.
- **Interface:** none.
- **Test first:** not applicable.
- **Done when:** Repology tracks at least 2 distributions and the badge replaces the text mention.
- **Gate:** link check.
- **Breaking:** none.
- **Rollback:** remove the badge.
- **Effort:** S · **Depends on:** WP-P5.7 · **Owner:** Sebastien Rousseau

#### WP-S7.2. `supply-chain/` holds real state

- **State:** OPEN (F39)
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

#### WP-S7.3. OSV-Scanner across every lockfile

- **State:** OPEN (F40)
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

### Milestone M6 (about v0.2.571 to v0.2.573, with WP-R1.5 and WP-E1 from M3): polish and P1 closed (wave 6)

Closes the test-trust programme and the remaining REPO-STANDARD gaps. Q6.9 runs through every wave.

#### WP-Q6.1. Cross-OS differential job

- **State:** OPEN (F4)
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

#### WP-Q6.2. Source-grep baseline from 51 to 0

- **State:** OPEN (F2)
- **Problem:** F2.
- **Change:** replace `install.sh` greps with sandboxed runs (apt, sudo, network stubbed), `.tmpl` greps with `chezmoi execute-template` renders asserted on output, PowerShell greps with `pwsh` runs; structural-by-design files declare `# test-kind: structural`.
- **Files:** `tools/ci/source-grep-baseline.txt`, the listed tests.
- **Interface:** none.
- **Test first:** each replacement test is seen to fail against a seeded mutant before the grep is removed.
- **Done when:** the baseline is empty and the ratchet blocks a new line.
- **Gate:** `tools/ci/check-source-grep-tests.py` in Pre-Commit.
- **Breaking:** none.
- **Rollback:** revert per file.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-Q6.3. One honest coverage lane

- **State:** OPEN (F3)
- **Problem:** F3.
- **Change:** close the lines only junk-argument runs reach; drop `cov_exercise_*` from coverage and keep it as a crash smoke; one behavioural lane at 98% with the rationale in `coverage.yml`.
- **Files:** `.github/workflows/coverage.yml`, `tests/framework/`.
- **Interface:** none.
- **Test first:** the behavioural lane at 98% fails today (96% floor).
- **Done when:** one floor, 98%, measured without junk-argument runs.
- **Gate:** Coverage.
- **Breaking:** none.
- **Rollback:** restore the second lane.
- **Effort:** M · **Depends on:** WP-Q6.2 · **Owner:** Sebastien Rousseau

#### WP-Q6.4. Flake detector reaches its 50-rerun bar

- **State:** PARTIAL (live since \#1460; green 2026-11-27 to 2026-11-29; quarantine empty; F62)
- **Problem:** F62: 15 of 50 reruns.
- **Change:** keep the nightly 5 runs per OS until 50; expire quarantine entries by date.
- **Files:** `.github/workflows/flake-detector.yml`, `tests/quarantine.tsv`.
- **Interface:** none.
- **Test first:** an expired quarantine entry fails CI (exists).
- **Done when:** flake rate under 0.1% over 50 reruns, quarantine empty or within expiry.
- **Gate:** flake-detector.
- **Breaking:** none.
- **Rollback:** none needed.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-Q6.5. Mutation: 0 core survivors, 90% on PRs, plugins included

- **State:** OPEN (F1)
- **Problem:** F1: 10 survivors listed with file:line.
- **Change:** a test per survivor that pins the behaviour; raise the PR gate on changed lines from 80% to 90%; extend the tool to extensionless scripts and each bundled plugin at 80% or more.
- **Files:** tests for `scripts/ops/rollback.sh`, `plugins/secret/libexec/*`, `bin/dot`, `install.sh`, `plugins/cli/libexec/registry.sh`; the mutation tool.
- **Interface:** none.
- **Test first:** each new test fails on its mutant (the definition of a kill).
- **Done when:** nightly reports 0 survivors on core, every plugin at least 80%, PR gate blocks at 90%.
- **Gate:** mutation-nightly and the PR mutation job.
- **Breaking:** none.
- **Rollback:** lower the PR floor (recorded, never silent).
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-Q6.7. Breakage checks against the last release

- **State:** OPEN (F5)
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

#### WP-Q6.8. Each feature flag per push, pairwise nightly

- **State:** OPEN (F60)
- **Problem:** F60.
- **Change:** read features from `.chezmoidata.toml`; per push, `chezmoi apply --dry-run` plus smoke with each flag alone; nightly every pair.
- **Files:** a workflow; `tools/ci/feature-matrix.py`.
- **Interface:** none.
- **Test first:** a new flag goes untested today.
- **Done when:** a new flag is covered without editing a workflow.
- **Gate:** the feature-matrix workflow.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-Q6.9. Complexity backlog to 0

- **State:** PARTIAL (175 shell lines from 176; F6)
- **Problem:** F6.
- **Change:** worst first, at least 10 offenders per release, each refactor its own commit with no behaviour change.
- **Files:** `tools/ci/complexity-baseline*.txt` and the offending functions.
- **Interface:** none.
- **Test first:** each refactor keeps the suite and mutation score unchanged.
- **Done when:** the three baselines are empty; every function within cyclomatic 10, cognitive 15, Halstead 30, 60 lines.
- **Gate:** `tools/ci/check-baseline-shrink.py`.
- **Breaking:** none.
- **Rollback:** revert per commit.
- **Effort:** L (runs through M3 to M6) · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-Q6.10. Property and metamorphic tests

- **State:** OPEN (F61)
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

#### WP-Q6.12. Framework invariant without re-running every suite

- **State:** OPEN (F8)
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

#### WP-R1.1. README to 450 lines

- **State:** PARTIAL (template order enforced; 826 lines, F13; F66)
- **Problem:** F13; F66: the "keyless gateway" wording no longer holds.
- **Change:** move remaining long sections into manual chapters with `git mv`; correct gateway claims to match ADR-012.
- **Files:** `README.md`, `docs/guides/*.md`.
- **Interface:** none.
- **Test first:** a line-count assertion in `check-readme-template.py` fails at 826.
- **Done when:** `README.md` is at most 450 lines and `readme_template: pass`.
- **Gate:** Doc Drift.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-R2.4. API reference

- **State:** OPEN (F15)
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

#### WP-R2.5. Migration guides for every competitor

- **State:** OPEN (F16)
- **Problem:** F16.
- **Change:** add home-manager, Omarchy, oh-my-zsh and Prezto, mackup; each ends with a runnable block in a fixture directory.
- **Files:** `docs/guides/migrate-*.md`.
- **Interface:** none.
- **Test first:** `make examples` has no block for these today.
- **Done when:** `make examples` executes every guide's block.
- **Gate:** the examples job.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-R2.6. Docs build with warnings denied

- **State:** BLOCKED (ssg 0.0.76 false warnings; issue prepared for the owner to file)
- **Problem:** F17.
- **Change:** `pages.yml` and `manual-publish.yml` fail on any warning once ssg is fixed.
- **Files:** `.github/workflows/pages.yml`, `manual-publish.yml`.
- **Interface:** none.
- **Test first:** a doc with a broken anchor builds today.
- **Done when:** it fails the build, not only the link check.
- **Gate:** the manual build.
- **Breaking:** none.
- **Rollback:** allow warnings again.
- **Effort:** S · **Depends on:** an ssg release · **Owner:** Sebastien Rousseau

#### WP-S7.4. Scorecard to the one-maintainer maximum

- **State:** PARTIAL (CodeQL and pins done; ruleset and CII open; F41)
- **Problem:** F41.
- **Change:** a ruleset on `main` requiring PRs, the required checks, signed commits and linear history, applied to admins; the owner completes CII Best Practices passing then silver; `SECURITY.md` states the 8.6 ceiling and why.
- **Files:** repository rulesets; `SECURITY.md`.
- **Interface:** none.
- **Test first:** an unsigned commit pushed via PR merges today.
- **Done when:** SAST, Pinned-Dependencies and CII-Best-Practices are at their maximum and `SECURITY.md` states the ceiling.
- **Gate:** OpenSSF Scorecard.
- **Breaking:** contributors must open PRs and sign commits.
- **Rollback:** disable the ruleset.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-S7.7. KEYS.asc and WKD kept current

- **State:** PARTIAL (F43; v0.2.559 added both Macs' Secretive keys by hand, the gate is still missing)
- **Problem:** F43.
- **Change:** `verify-gpg-wkd.yml` fails when a key expires within 60 days or differs from WKD; `pkg/VERIFY.md` covers GPG and Sigstore.
- **Files:** `.github/workflows/verify-gpg-wkd.yml`, `pkg/VERIFY.md`.
- **Interface:** none.
- **Test first:** a fixture key expiring in 30 days passes today.
- **Done when:** it fails; drill A3 passes from VERIFY.md alone.
- **Gate:** verify-gpg-wkd.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-S7.8. Disclosure runbook kept honest

- **State:** OPEN (F44)
- **Problem:** F44.
- **Change:** add the triage budget for AI-found reports and the non-commercial CRA line (or its replacement if D1 changes).
- **Files:** `SECURITY.md`, the security-policy test.
- **Interface:** none.
- **Test first:** the policy test does not check the CRA line today.
- **Done when:** it checks the SLA table, contact and CRA line.
- **Gate:** the security-policy test.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** D1 · **Owner:** Sebastien Rousseau

#### WP-G8.4. Devcontainer boot time measured

- **State:** OPEN (F46)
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

#### WP-G8.6. Branch and release rules enforced

- **State:** NEXT (F47, recurred 2026-11-29 to 2026-12-01 with six topic PRs to `main`)
- **Problem:** F47.
- **Change:** the repo `AGENTS.md` gains the single-release-PR funnel, "rebase, never Update branch", the signature footer and the local test environment; a check fails a topic PR to `main` while a `feat/v*` PR is open; the layout section is generated from the tree.
- **Files:** `AGENTS.md`, Compliance Guard.
- **Interface:** none.
- **Test first:** a topic PR to `main` with a `feat/v*` PR open passes today.
- **Done when:** it fails.
- **Gate:** Compliance Guard.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-SP1. Speed SLOs measured with zsh-bench

- **State:** OPEN (F53)
- **Problem:** F53: zsh-bench is not in CI and `zsh -i -c exit` is not first-prompt latency.
- **Change:** baseline with zsh-bench in Linux and macOS CI first, then optimise: generated case dispatch, no double interpreter, lazy SDK sourcing, idle-tick hydration, one `_cached_eval` spec generated for four shells; find the unexplained ~21 ms `dot --help` wrapper overhead.
- **Files:** a bench workflow; `defaults/dot_config/zsh/*`; `bin/dot`.
- **Interface:** none.
- **Test first:** a 50 ms first-prompt assertion fails at today's baseline.
- **Done when:** first prompt at most 50 ms and command lag at most 10 ms on both OSes.
- **Gate:** dot-cli-bench with the zsh-bench step.
- **Breaking:** none.
- **Rollback:** revert per change.
- **Effort:** L · **Depends on:** WP-SP2 · **Owner:** Sebastien Rousseau

#### WP-SP2. Benchmark history with confidence intervals

- **State:** NEXT (F54, F70: the wall-time gate failed 5 of the last 12 release-branch runs)
- **Problem:** F54.
- **Change:** gate shared runners on instruction count (plus or minus 5%) and peak RSS; record wall time with at least 30 runs, median and 95% CI in a git-backed history per OS; a lint that fails a benchmark which hides a crash.
- **Files:** `benches/`, `perf-baseline.yml`.
- **Interface:** none.
- **Test first:** a benchmark of a crashing command passes the validity lint today.
- **Done when:** history exists per OS and the lint fails that benchmark.
- **Gate:** perf-baseline.
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-UX1. Fresh machine to working shell in 5 minutes

- **State:** OPEN (F55)
- **Problem:** F55: drill A1 runs 13 to 17 min against 5.
- **Change:** profile drill A1; move slow optional steps behind feature flags (as `rust_dev_tools` did); use WP-B3.3 binaries; tighten the drill budget from 20 to 5 min.
- **Files:** `install.sh`, `install/provision/*`, `.github/workflows/drill-newcomer.yml`.
- **Interface:** feature flags in `.chezmoidata.toml`.
- **Test first:** the drill fails at a 5 min budget today.
- **Done when:** drill A1 passes at 5 min on Ubuntu and macOS.
- **Gate:** drill-newcomer.
- **Breaking:** tools moved behind flags are no longer installed by default; release-noted.
- **Rollback:** raise the budget; turn flags on.
- **Effort:** M · **Depends on:** WP-B3.3 · **Owner:** Sebastien Rousseau

### Milestone M7 (parallel with M4 to M6): family infrastructure

The machinery D13 and D4 require before any extraction: shared workflows, a template, the release driver, the standards track and the migration framework. Nothing breaks callers.

#### WP-G8.3. Org `.github` repository and the nightly family check

- **State:** BLOCKED (the owner creates `sebastienrousseau/.github`; F45)
- **Problem:** F45.
- **Change:** reusable workflows generalised from today's `reusable-*.yml`, pinned by SHA; issue forms and PR template; Renovate preset aimed at `feat/v<next>`; a nightly job that reads each member (required files, name equals command, signed latest release, scores, no duplicate charter) and fills `latest_release` in `docs/ecosystem.toml`.
- **Files:** the new repository; `docs/ecosystem.toml`.
- **Interface:** `uses: sebastienrousseau/.github/.github/workflows/<name>.yml@<sha>`.
- **Test first:** a member with a mismatched name passes today (no check exists).
- **Done when:** the nightly check fails on it, and a plugin from WP-P2T passes every family gate on its first CI run.
- **Gate:** the nightly family workflow.
- **Breaking:** none.
- **Rollback:** callers pin the previous SHA.
- **Effort:** L · **Depends on:** owner creates the repository · **Owner:** Sebastien Rousseau

#### WP-P2T. Plugin template and `dot cli new`

- **State:** OPEN (F63)
- **Problem:** F63: no path for a new or third-party plugin.
- **Change:** a copier `plugin-template` rendering README-TEMPLATE, `.compliance.yml` (L3, D-tiered), `demo.tape`, GNUmakefile, goreleaser include, scorecard step; `dot cli new <name> --lang bash|go|rust` wraps `copier copy`; a scheduled `copier update` opens commits on the active release branch; `.rej` files blocked in pre-commit.
- **Files:** `sebastienrousseau/plugin-template`; `plugins/cli/`.
- **Interface:**

``` sh
dot cli new <name> --lang bash|go|rust
```

- **Test first:** a template self-test job that renders a plugin and runs every family gate fails while the template does not exist.
- **Done when:** the rendered plugin passes every gate and the scorecard floor on its first CI run.
- **Gate:** the template self-test.
- **Breaking:** none.
- **Rollback:** delete the template repository.
- **Effort:** L · **Depends on:** WP-G8.3 · **Owner:** Sebastien Rousseau

#### WP-R0. Family release driver

- **State:** OPEN (F52)
- **Problem:** F52.
- **Change:** a release-family workflow and local script that open `feat/v<next>` in every member, bump the one version source, run each gate, draft each CHANGELOG section and release PR, and report status; a version-sync check per repo; a cross-family preflight (same version, signed tags, titles `<project> <VER>`, checksums); one family release page and a deprecation page per version.
- **Files:** `.github` repository; `scripts/release-family.sh`.
- **Interface:** `workflow_dispatch` with `version` and `dry_run`.
- **Test first:** a planted version mismatch across two repos goes unnoticed today.
- **Done when:** a dry run across `dotfiles` and `dot-top` produces correct branches and PRs, and the planted mismatch blocks it.
- **Gate:** the family preflight.
- **Breaking:** none.
- **Rollback:** release members by hand.
- **Effort:** M · **Depends on:** WP-G8.3 · **Owner:** Sebastien Rousseau

#### WP-S0. Standards track (S0 to S3)

- **State:** OPEN (no OpenChain programme document; D20)
- **Problem:** D20 claims need evidence: OpenChain programme, SECURITY.md per ISO/IEC 29147 and 30111, SPDX 2.2.1 validation, CycloneDX 1.6, OpenSSF Best Practices, SLSA L3 verified in preflight, WCAG audit of manuals, and the ISO 27001 and SOC 2 control map worded "designed to align with, not certified".
- **Change:** one step per family release in order S0 (programme document, disclosure runbook, CLI-contract lint), S1 (SPDX validation, CycloneDX 1.6), S2 (OpenChain 5230 and 18974 self-certification, Best Practices passing per repo), S3 (SLSA L3 verified, Scorecard at ceiling, Best Practices silver, WCAG audit).
- **Files:** `.github/docs/compliance/*`; release workflow validation step; docs workflow (axe or pa11y).
- **Interface:** README Security section claim wording.
- **Test first:** a malformed SBOM passes today.
- **Done when:** the validation step blocks it; each claim in a README links its evidence; a red gate removes its claim in the same release.
- **Gate:** release validation; docs accessibility job.
- **Breaking:** none.
- **Rollback:** remove the claim.
- **Effort:** L · **Depends on:** WP-G8.3 · **Owner:** Sebastien Rousseau

#### WP-X1. PRIVACY.md and retention

- **State:** OPEN (F59)
- **Problem:** F59.
- **Change:** `PRIVACY.md` in every repo that stores user data, stating what is read and kept, where, for how long (D22), and how to delete it; `dot system clean --logs` enforces retention.
- **Files:** `PRIVACY.md`; `plugins/system/libexec/system.sh`.
- **Interface:** `dot system clean --logs`.
- **Test first:** a 100-day-old cost log survives `dot system clean` today.
- **Done when:** it is removed and `PRIVACY.md` matches the defaults.
- **Gate:** Reliability Gate.
- **Breaking:** old logs beyond retention are deleted; release-noted.
- **Rollback:** raise retention in config.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-X2. Migration framework for the split

- **State:** OPEN (F64)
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

#### WP-X3. Remaining cross-cutting gaps from the ecosystem plan

- **State:** PARTIAL (`dot help --json` with `cli/catalog.v1` done; `lib/dot/lock.sh` exists; log.v1 in 45 files)
- **Problem:** gaps recorded 2026-10-18 without a package: Windows per-domain parity table, family Nix flake with a home-manager module, one docs site aggregated at `doc.dotfiles.io/<domain>/`, a nightly family end-to-end "scripted day", stable error ids (`dot.<domain>.E0001`), `llms.txt` per repo, a `dot doctor` check that warns when another `dot` (Graphviz) or a shadowed system command comes first on PATH.
- **Change:** one item per family release, each with its own test.
- **Files:** `docs/`, `nix/flake.nix`, `plugins/doctor/`, the docs workflow.
- **Interface:** error ids in `--json`; `dot doctor` PATH check.
- **Test first:** a PATH with a fake `dot` ahead goes unreported today.
- **Done when:** each item's check is in CI.
- **Gate:** per item.
- **Breaking:** none.
- **Rollback:** per item.
- **Effort:** L · **Depends on:** WP-G8.3 for the docs site · **Owner:** Sebastien Rousseau

### Milestone M8 (parallel with M4 to M7): dot-top

dot-top is a new repository, not an extraction, so it proceeds in parallel (D18). The budgets in the reference above gate its releases.

#### WP-T1. dot-top foundation (T1)

- **State:** PARTIAL (repo created 2026-10-23; store, scheduler, braille graph, fuzz tests; no collectors beyond the framework; no release; F50)
- **Problem:** F50.
- **Change:** resolve D3 and rename the release line to the family version; cpu, mem, disk and net collectors on Linux and macOS with differential tests against `ps`, `vm_stat` and `netstat`; process collector (Linux dirfd, macOS libproc via purego, `(pid, starttime)` identity); layout engine, presets, box toggles; themes with btop import and `palette.env`; the Go stack gate; the distro pins it with mise and a temporary `top` route.
- **Files:** dot-top `internal/collect/*`, `internal/ui/*`, `.goreleaser.yaml`; dotfiles `plugins/top/dot-plugin.toml`, `mise.toml`.
- **Interface:** `dot top`, `dot top --once --json` (`top-snapshot.v1`).
- **Test first:** the end-to-end benchmark (600 processes, 200x60, 1 s) and the "Series.Push allocates nothing" test fail until the renderer and store meet them.
- **Done when:** a signed release at the family version installs with `mise use github:sebastienrousseau/dot-top`; at most 1% of a core and 20 MiB with motion on.
- **Gate:** dot-top CI (lint, race, fuzz replay, bench).
- **Breaking:** none.
- **Rollback:** unpin; `dot-ai-tui` stays until WP-T2.
- **Effort:** L (12 to 15 days) · **Depends on:** D3 · **Owner:** Sebastien Rousseau

#### WP-T2. Processes, agents, control, and the cutover (T2)

- **State:** OPEN (F51)
- **Problem:** F51: `dot-ai-tui` still ships in the distro.
- **Change:** process table with sort, filter, tree and detail; identity-checked signals, renice, suspend; agents box with attribution by cwd and start time; hook events through `dot cli hook`; token split and cache hit rate; prompt-cache health per session with annotated misses; outcome proxies labelled as proxies; then bare `dot ai` opens `dot top --view agents` and `dot-ai-tui`, its workflow, build hook and tests leave the distro.
- **Files:** dot-top `internal/agents/*`, `internal/control/*`; dotfiles `defaults/dot_local/share/dot-ai-tui/` (removed), `.github/workflows/cockpit-test.yml` (removed).
- **Interface:** `dot ai` with no verb opens `dot top --view agents`.
- **Test first:** a PID-reuse fixture is refused; fixture transcripts with a planted model switch, compaction and TTL gap each produce the right annotated miss.
- **Done when:** about 4.4k lines and one workflow are removed from the monorepo; mutation at least 80% on `internal/control`.
- **Gate:** dot-top CI; dotfiles Reliability Gate.
- **Breaking:** the cockpit binary name changes; one-release alias (D23).
- **Rollback:** restore `dot-ai-tui` from the previous tag.
- **Effort:** L (12 to 15 days) · **Depends on:** WP-T1 · **Owner:** Sebastien Rousseau

#### WP-T3. Hardware depth and history (T3)

- **State:** OPEN (after WP-T2)
- **Problem:** atop parity and the dashboard features adopted 2026-10-18 (usage history, rate limits, budgets) are absent.
- **Change:** GPU (NVML, amdgpu, i915 and xe, IOReport), power (RAPL, hwmon, IOReport), sensors, PSI and cgroup v2; recorder with zstd frames, periodic keyframes, CRC32C and an hourly index; replay and reports by model, agent or project with CSV and JSON; rate limits and latency from `dot ai gateway stats --json`; budgets and alerts with dot-agent policy; `doctor-check` and `mcp-tool` components.
- **Files:** dot-top `internal/collect/{gpu,power,sensors,psi}`, `internal/record/*`.
- **Interface:** `dot top report --by model|agent|project --period day --json`.
- **Test first:** round-trip property test and corruption fuzzing of `.dtr` fail before the recorder exists.
- **Done when:** a 24 h soak stays within 30 MB per day; power within 10% of powermetrics and checked against SMC system power on M-series.
- **Gate:** dot-top CI and nightly soak.
- **Breaking:** none.
- **Rollback:** recorder is off by default (`features.dot_top_record`).
- **Effort:** L (12 to 15 days) · **Depends on:** WP-T2 · **Owner:** Sebastien Rousseau

### Milestone M9 (after M6 and WP-R0, subject to D4): extraction waves

Each wave is one family release. Repos are extracted with `git filter-repo`, start at the family version on `feat/v<next>`, clear hygiene before their first release PR, and run REPO-STANDARD phases 1 to 6 over their first releases. The distro consumes released, signed plugins pinned in `plugins.lock`; `DOT_PLUGIN_SOURCE=bundled|released` covers the soak; a missing plugin prints `dot cli install <name>` and exits 127.

#### WP-P3.1. Wave 1: dot-fleet, dot-attest, dot-security, dot-ui, dot-mcp

- **State:** BLOCKED (D4; WP-R0, WP-P2T, WP-S7.6)
- **Problem:** the least-coupled domains still live in `plugins/`.
- **Change:** extract the five; rename the crate `dot-sys` to `dot-attest`; ship `dot-attest.wasm` as a release asset.
- **Files:** `plugins/{fleet,attest,security,ui,mcp}`, `lib/wasm-tools`, `defaults/dot_local/share/{dot-ui,dot-mcp}`.
- **Interface:** unchanged command names.
- **Test first:** the compatibility matrix (plugin by core main and last release) fails while plugins are bundled only.
- **Done when:** each repo passes its tier gate and works identically bundled and released on 3 OSes.
- **Gate:** nightly family check; compatibility matrix.
- **Breaking:** none for users.
- **Rollback:** `DOT_PLUGIN_SOURCE=bundled`.
- **Effort:** L · **Depends on:** D4, WP-R0, WP-P2T, WP-S7.6 · **Owner:** Sebastien Rousseau

#### WP-P3.2. Wave 2: dot-secret, dot-agent, dot-ai, dot-tool

- **State:** BLOCKED (WP-P3.1)
- **Problem:** roster and event contracts are consumed from the tree, not released artefacts.
- **Change:** extract the four; consumers read `roster.v1` and `agent-event.v1` from released artefacts.
- **Files:** `plugins/{secret,agent,ai,tool}`.
- **Interface:** unchanged.
- **Test first:** contract tests against released schemas fail before release.
- **Done when:** roster and event contracts are consumed from released artefacts.
- **Gate:** contract tests.
- **Breaking:** none.
- **Rollback:** bundled source.
- **Effort:** L · **Depends on:** WP-P3.1 · **Owner:** Sebastien Rousseau

#### WP-P3.3. Wave 3 and the final split

- **State:** BLOCKED (WP-P3.2)
- **Problem:** the remaining domains and the host are still one tree.
- **Change:** extract dot-theme (palette contract live), dot-doctor, dot-system, dot-session, dot-shell, dot-config; split the remainder into `dot-cli` and `dotfiles`; aggregate manuals at `doc.dotfiles.io/<domain>/`.
- **Files:** `plugins/{theme,doctor,system,session,shell,config,cli}`, `bin/dot`, `lib/dot/`.
- **Interface:** `dot` is the `dot-cli` binary.
- **Test first:** the distro installs from `plugins.lock` only, which fails while code is bundled.
- **Done when:** the distro consumes only `plugins.lock` and the compatibility matrix is green.
- **Gate:** nightly family end-to-end job.
- **Breaking:** paths change; WP-X2 migrations handle them.
- **Rollback:** pin the last monorepo release.
- **Effort:** L · **Depends on:** WP-P3.2, WP-X2 · **Owner:** Sebastien Rousseau

### Milestone M10 (demand-driven): next-generation capabilities

Each item needs a user story first. Items that the herdr plan placed in a paid tier stay free under D11 unless D1 changes.

#### WP-A1. Signed agent audit log (herdr plan P2.1)

- **State:** BLOCKED (D1 decides its framing; useful either way)
- **Problem:** F56.
- **Change:** append-only `agent-audit.v1` JSONL per host with every event, policy decision and cost record, hash-chained and signed with the host attestation key; `dot ai audit verify` and `dot ai audit export --since`; exported as OpenTelemetry GenAI spans through a pinned adapter.
- **Files:** `plugins/ai/`, `plugins/cli/libexec/hook.sh`, `plugins/attest/`.
- **Interface:**

``` sh
dot ai audit verify
dot ai audit export --since <date>
```

- **Test first:** a tampered line passes verification (no verifier exists).
- **Done when:** verify fails on a tampered line and on a removed line.
- **Gate:** Reliability Gate; hook bench stays at p95 30 ms (Linux).
- **Breaking:** none.
- **Rollback:** disable the sink.
- **Effort:** M · **Depends on:** D1 · **Owner:** Sebastien Rousseau

#### WP-A2. Egress test for the trust promise (herdr plan P2.4)

- **State:** OPEN (F57)
- **Problem:** F57.
- **Change:** a test runs each `dot ai` command under a network namespace or proxy and fails on a connection to a host not named in policy; the README states "no telemetry" with a link to the test.
- **Files:** `tests/integration/test_ai_egress.sh`; `README.md`.
- **Interface:** none.
- **Test first:** a planted call to an unlisted host passes today.
- **Done when:** it fails.
- **Gate:** Reliability Gate (Linux).
- **Breaking:** none.
- **Rollback:** revert.
- **Effort:** S · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-A3. Cost detail without the /vibe Python

- **State:** OPEN (F65)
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

#### WP-N1. Sandboxed agents by default and format translation (dot-ai, dot-agent)

- **State:** OPEN (plan v2 P4, research 2026-10-18)
- **Problem:** agents run unsandboxed by default; prompt injection succeeds up to 84% (AIShellJack) and 66.5% (IssueTrojanBench).
- **Change:** working-directory writes only, egress through an allow-list proxy, no credential stores, with srt, Docker Sandboxes or Apple containers behind one interface; a translator installs one skill or MCP bundle into Claude Code, Codex, Copilot (Agent Plugins 1.0) and OpenCode; per-directory data classification; incident mode `dot agent suspend --all` with an evidence folder; an AI-BOM export as CycloneDX ML-BOM; controls mapped to OWASP ASI01 to ASI10; an optional injection canary suite.
- **Files:** `plugins/agent/`, `plugins/ai/`.
- **Interface:** `dot agent context`, `dot agent export --aibom`.
- **Test first:** a sandboxed agent writing outside its worktree succeeds today.
- **Done when:** it is refused on macOS and Linux in a sandbox probe suite.
- **Gate:** sandbox probe suite per OS.
- **Breaking:** agents lose implicit access to credential stores; release-noted.
- **Rollback:** a policy mode that disables the sandbox, logged.
- **Effort:** L · **Depends on:** WP-S7.6 · **Owner:** Sebastien Rousseau

#### WP-N2. MCP as supply chain (dot-mcp)

- **State:** OPEN
- **Problem:** MCPTox reports 36.5% average tool-poisoning success; MCP servers are not pinned or hashed.
- **Change:** pinned digest plus provenance per server, tool-definition hash drift alerts, a Unicode and hidden-instruction scan; implement spec 2026-07-28 (CIMD, RFC 9207) with header-based routing for gateway policy.
- **Files:** `plugins/mcp/`, `defaults/dot_local/share/dot-mcp/`.
- **Interface:** `dot mcp check`.
- **Test first:** a server whose tool description changes goes unreported today.
- **Done when:** the drift alert fires.
- **Gate:** contract tests.
- **Breaking:** none.
- **Rollback:** disable drift checks.
- **Effort:** M · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-N3. Accessible theming everywhere (dot-theme)

- **State:** OPEN
- **Problem:** palettes are not guaranteed against WCAG 2.2 on every role pair.
- **Change:** OKLCH generation and gamut mapping, WCAG 2.2 AA and AAA checks per role pair, colour-vision-deficiency simulation, APCA advisory only; outputs to terminals, desktops, Neovim and agent TUIs from `palette.env`.
- **Files:** `plugins/theme/`, `scripts/theme/`.
- **Interface:** `dot theme check`.
- **Test first:** a palette pair below 4.5:1 passes today (to confirm).
- **Done when:** contrast tests fail on it.
- **Gate:** Theme Contracts.
- **Breaking:** some theme colours shift; release-noted.
- **Rollback:** pin the previous palette.
- **Effort:** M · **Depends on:** WP-Q6.10 · **Owner:** Sebastien Rousseau

#### WP-N4. Transactional generations (dot core)

- **State:** OPEN
- **Problem:** rollback is file-level `git reset`, behind Nix generations.
- **Change:** every apply is a generation through `core/transaction`; `dot doctor rollback` over generations with list, diff and switch; crash-injection tests at each write-ahead-log boundary; guarantees stated next to Nix.
- **Files:** `core/`, `scripts/ops/rollback.sh`.
- **Interface:** `dot doctor generation list|diff|set` (verbs per ADR-020).
- **Test first:** a crash mid-apply leaves a half-applied state today.
- **Done when:** crash injection at every boundary recovers.
- **Gate:** Reliability Gate.
- **Breaking:** rollback semantics change; release-noted.
- **Rollback:** keep the git-reset path behind a flag for one release.
- **Effort:** L · **Depends on:** none · **Owner:** Sebastien Rousseau

#### WP-N5. Fleet posture, not push (dot-fleet)

- **State:** OPEN
- **Problem:** fleet is SSH push; no signed posture or osquery integration.
- **Change:** a signed posture report, hardware-bound through ACME `device-attest-01` where possible; an osquery extension and Fleet GitOps snippets; pull-based signed policy bundles; SSH push keeps host verification on by default.
- **Files:** `plugins/fleet/`.
- **Interface:** `dot fleet export --posture`.
- **Test first:** a tampered posture report verifies today (no signature).
- **Done when:** verification rejects it.
- **Gate:** contract tests.
- **Breaking:** none.
- **Rollback:** disable posture export.
- **Effort:** M · **Depends on:** WP-S7.6 · **Owner:** Sebastien Rousseau

#### WP-T4. dot-top reach (T4)

- **State:** OPEN (demand-driven)
- **Problem:** per-process network, exited-process accounting, remote hosts and OTLP export are absent.
- **Change:** optional eBPF (CAP_BPF); remote hosts over ssh stdio from `dot fleet hosts --json`, nothing listening; OTLP export; local energy rules.
- **Files:** dot-top `internal/collect/ebpf`, `internal/remote`.
- **Interface:** `dot top --host <name>`.
- **Test first:** per item, a user story and its fixture.
- **Done when:** each item has a passing fixture and stays within budget.
- **Gate:** dot-top CI.
- **Breaking:** none.
- **Rollback:** each item is off by default.
- **Effort:** L · **Depends on:** WP-T3 · **Owner:** Sebastien Rousseau

## 11. Release map

| Release | Milestone | Work packages | Breaking | Categories lifted | Target |
|----|----|----|----|----|----|
| 0.2.557 to 0.2.561 | none (unplanned) | SSH hardening, Secretive keys, release signers, hermetic tests, branding retired, fixes | No (v0.2.558 uninstallable, F69) | none measured | shipped 2026-11-30 to 2026-12-02 |
| 0.2.562 | M3 | H1, B3.1, B3.2, B3.4, B3.5, B3.6, I1, Q6.11, V1, D1, L4.8 (R1.5 and E1 moved to M6) | No | C3, C2, C6 | shipped 2026-12-05 |
| 0.2.563 to 0.2.565 | none (maintenance) | shellcheck 0.12.0 fixes, agent tmux sessions, standards sync, serde_json advisories | No | none measured | shipped 2026-12-06 to 2026-12-07 |
| 0.2.566 | part of M4 | L4.6, F80 | No | C4, C6 | \#1500, this week |
| 0.2.567 to 0.2.568 | M4 | L4.1 to L4.5, L4.7, B3.3, S7.6 | Yes (unsigned installs fail without `--insecure`) | C4, C14, C3 | 2027-01 |
| 0.2.569 to 0.2.570 | M5 | P5.1 to P5.8, S7.2, S7.3 | No | C5, C7 | 2027-01 to 2027-02 |
| 0.2.571 to 0.2.573 | M6 | R1.5, E1, Q6.1 to Q6.5, Q6.7 to Q6.10, Q6.12, R1.1, R2.4 to R2.6, S7.4, S7.7, S7.8, G8.4, G8.6, SP1, SP2, UX1 | Possibly (floors, flags) | C6, C9 to C15, C1, C2, C8 | 2027-01 to 2027-02 |
| parallel | M7 | G8.3, P2T, R0, S0, X1, X2, X3 | No | C8, C16 | 2027-01 to 2027-02 |
| parallel | M8 | T1, T2, T3 | Yes at T2 (cockpit name, one-release alias) | C17, C11 | T1 2026-12, T2 2027-01 |
| per family release | M9 | P3.1, P3.2, P3.3 | Yes (paths, with migrations) | C16 | after M6, subject to D4 |
| demand-driven | M10 | A1, A2, A3, N1 to N5, T4 | Per item | C14 | each with a user story |

**This week:** release v0.2.566 (\#1500) with WP-L4.6 and F80; open `feat/v0.2.567` for M4, starting with WP-L4.1.

## 12. Risks

| Risk | Likelihood | Impact | Mitigation | Trigger to act |
|----|----|----|----|----|
| Compliance overhead of about 16 repos at L2 and L3 for one maintainer, multiplied by lockstep releases | High | High | template, shared workflows, release driver, Renovate; stop after wave 1 if the driver is unreliable (D4) | a family release takes more than one day of owner time |
| Agent vendors absorb sandboxing, sessions and policy | Medium | High | orchestrate above them; emit and consume standards (AGENTS.md, Agent Plugins 1.0, MCP); never a proprietary format | a vendor ships cross-agent policy |
| herdr adds policy or cost itself | Medium | Medium | keep install, fleet and enforced policy ours; pin hc and contract-test its OpenRPC schema | a herdr release note mentions permissions |
| Agent hook payloads or transcript formats change | High | Medium | fixtures per agent version; format probe with an "unrecognised format" state; hooks as a second source | a fixture test fails on a new CLI version |
| Hook latency regresses on every tool call | Medium | Medium | p95 gate (30 ms Linux, 60 ms macOS) | the bench gate turns red |
| Signer identity locks in once mise pins it | Medium | High | D16 recorded before WP-S7.6; no workflow renames after | a release workflow path change is proposed |
| Renaming routes breaks muscle memory and scripts | Medium | Medium | generated aliases warn for one release; daily shortcuts never change | issues about missing commands |
| One compromised plugin destroys the trust story | Low | High | signatures, capability diff with consent, community trust tier | a registry scan flags a module |
| macOS private power APIs break (IOReport entitlement on macOS 27) | High | Low | capability interface, n/a with reason, macOS beta CI | a collector fails on a new macOS image |
| Standards claims drift from reality | Medium | Medium | every claim has a gate; a red gate removes the claim in the same release | any claim gate turns red |
| Scheduled jobs fail silently (as the maintenance timer did on 2026-10-18) | Medium | Medium | `dot system schedule` records each run's exit code; `dot doctor` reports the last failure | a missed or failed scheduled run |
| Graphviz `dot` shadows the CLI on PATH | Low | Low | doctor check (WP-X3), Homebrew conflict note, `dot-cli` alternative entry | user report |

## 13. Not in this plan

- Rebuilding a terminal multiplexer: herdr-core or tmux draws terminals; `dot ai` never does (herdr plan rule).
- A Rust or C++ rewrite of the host or dot-top (D14).
- Telemetry, paid tiers and open-core seams while D11 stands.
- ISO 27001, SOC 2, ISO 42001 or ISO 9001 certification; only "designed to align with" wording (D20).
- Organisational AI governance (committees, bias testing, full impact assessments, multi-user engagement metrics), rejected 2026-10-18 for a single-user tool.
- The AI-F8 warm engine pool, measured and dropped (F67).
- Languages other than English (stated non-goal).
- Zellij as the primary session backend; it stays second behind tmux.

## 14. Definition of done

The plan is complete when:

- every category in section 7 meets its 10/10 bar on the default branch;
- every bar's gate is a required status check;
- the last two releases kept every category (no waivers);
- every claim in the README and docs points to the test or benchmark that proves it;
- the section 8 ceilings are lifted or still recorded with their reason;
- the three acceptance drills pass: A1 newcomer (working shell in 5 min from README Install and Quick Start, `dot doctor --json` 0 errors), A2 packager (offline deb, rpm and AUR from `docs/packaging.md`, lint clean), A3 auditor (every asset verifies from `pkg/VERIFY.md`; a tampered copy and a wrong-signer bundle are rejected).

## 15. Sources and plan history

- Dotfiles Audit and Roadmap (plan v2 and v3 with the 2026-11-29 status): <https://claude.ai/artifact/WVwNAkwxEmacD7eXV9cqvY> (read 2026-11-29; this page now renders plan v4).
- dot ai: Implementation Plan to Surpass herdr: <https://claude.ai/artifact/EuyCQgkSUkWWZedQUw9tfm> (read 2026-11-29).
- dot Ecosystem Plan (v3, 2026-10-18): <https://claude.ai/artifact/7xJ1RzeGb7hyWJDFc2VZ8N> (read 2026-11-29).
- dot-top Plan (v1, 2026-10-18): <https://claude.ai/artifact/LusVdtnA5QkjYC59jXYq7w> (read 2026-11-29).
- v0.2.520 Branch Audit (2026-08-30): <https://claude.ai/artifact/6SpYDAvVyyMPuGBdKwwqzH> (read 2026-11-29).
- dot Ecosystem Research (2026-10-18): <https://claude.ai/artifact/BXDQWmyAaKjwCZYBj7Nn5g> (read 2026-11-29).
- Repository `sebastienrousseau/dotfiles` at `e1963281` and PR \#1486 at `12fdf547` (read 2026-12-02); earlier at `d081ad73`; `sebastienrousseau/dot-top` at `26dd8ff7` (read 2026-11-29).
- Standards: `IMPLEMENTATION-PLAN-TEMPLATE.md`, `REPO-STANDARD.md`, `AGENTS.md` section 13 (read 2026-11-29).

| Plan version | Date | Change |
|----|----|----|
| 1 | before 2026-09-23 | the 0.2.522 audit and milestones M0 to M3 (superseded; M0 done in PR \#1134) |
| 2 | 2026-09-23 | test forensics, mutation experiment, market and 2026 to 2027 research, dot-\* target, roadmap P0 to P4; status updated 2026-10-02 |
| 2a | 2026-10-18 | companion plans: ecosystem v3 (naming, family, standards), dot-top v1, ecosystem research |
| 2b | 2026-11-07 | `dot ai` plan against herdr (Phases 0 to 2, F1 to F14) |
| 3 | 2026-11-25 | plan to 10/10 with 60 tasks in six waves, re-scored at 7.1; status added 2026-11-29 |
| 4 | 2026-11-29 | rewritten to the implementation-plan template; the six sources above merged into one plan; findings renumbered F1 to F68 with source IDs kept (BA-, AI-); done items moved to status evidence |
| 4.1 | 2026-12-02 | status after v0.2.557 to v0.2.560 (unplanned SSH and Secretive releases); milestones M3 to M6 moved four releases later; findings F69 to F74; decisions D28 to D30 |
| 4.2 | 2026-12-02 | v0.2.560 and v0.2.561 shipped (hermetic tests; branding retired, Karabiner drift fixed); milestones M3 to M6 moved one more release; findings F75, F76; decision D31 |
| 4.3 | 2026-12-02 | WP-H1 done (dot-top \#9 merged, Checksums on seven releases); \#1489 opened for v0.2.562 with F69, F73 and WP-B3.1; F29 fixed, F72 not reproduced; finding F77 |
| 4.4 | 2026-12-02 | WP-B3.2, B3.4, B3.5, V1, D1 and most of I1 on \#1489 while GitHub Actions was down; findings F78, F79; this plan committed as `docs/IMPLEMENTATION-PLAN.md` |
| 4.5 | 2026-12-07 | M3 shipped in v0.2.562; v0.2.563 to v0.2.565 maintenance; D3 settled by dot-top v0.2.565; F29 recurred and F81 found, so WP-L4.6 and the F80 fix ride v0.2.566 (\#1500); M4 to M6 moved four releases later |

<!--
Implementation plan template. Global rules: see ~/Code/AGENTS.md (section 13,
"Implementation Plans") and ~/Code/REPO-STANDARD.md (the rubric for the
Repository Standard table in section 8).

One plan per product family: a library and its satellites (sdk-*, -cli,
-lsp, -mcp, -wasm, loaders, writers), a site and the product it sells, the
*-config packages. The plan lives in the family's lead repository as
docs/IMPLEMENTATION-PLAN.md; every other member links to it from its README.
The claude.ai web artifact of the same title renders it with
docs/templates/implementation-plan.html and is updated in the same session as
the file. docs/PLANS.md lists every plan and every public repository, sorted
alphabetically.

Rules baked into this shape:
  - Keep every section, in this order, with these headings. A section that
    does not apply stays, with one line: "This section does not apply:
    <reason>." Never delete or reorder one.
  - Title: exactly "{{REPO}} - Plan", where {{REPO}} is the lead repository's
    name as GitHub spells it (draft, kyberlib, cloudcdn.pro), then a space, a
    hyphen-minus, a space and "Plan". The H1, the artifact title and the
    <title> element are the same string. No slogans, version numbers, "10/10",
    "&", arrows or em dashes in the title. The headline under it carries the
    finding.
  - Headings are Title Case and numbered ("## 5. Scored Audit"). Labels are
    one Title Case word or two, from the fixed vocabularies below, never
    invented per plan.
  - Dates are ISO 8601 (2026-12-09). Every number carries its source (a
    command, a file:line, a URL) and the date it was measured.
  - Rating: two scorecards, both 0 to 10 per category, whole numbers.
      1. The Engineering Scorecard (header and section 5): the same five
         categories in every plan, in this order:
           Architecture and Features
           Performance and Resources
           Security and Supply Chain
           Verification and Reliability
           Product, DX and Observability
         Shown as bars: the solid part is today's score, the hatched part is
         the gap to 10. The average is the mean of the scored categories,
         one decimal.
      2. The Repository Standard (section 5): the eight REPO-STANDARD.md
         categories, scored with its rubric.
    Unmeasured means excluded from the average and shown as "n/a", never a
    10. A score that rests on trust instead of a gate caps at 8. A 10 needs
    every bar condition met and its gate a required check on the default
    branch. Every score says who scored it and when ("Scored by Claude on
    2026-12-09; not re-scored by the maintainer"). A score carried over from
    an earlier plan without fresh evidence says "Carried over from
    YYYY-MM-DD, not re-scored".
  - Fixed vocabularies, Title Case, rendered as pills:
      Mark (against the previous plan): Kept, Modified, Added, Cut.
      State (every work item and phase): Done, Partial, Next, Open, Blocked,
        Dropped. Each state cites evidence (PR, tag, commit, command output)
        or says what blocks it.
      Severity (findings): Critical, High, Medium, Low.
      Provenance (claims and sources): Verified (reproduced by running it or
        reading the primary page), Read (confirmed in source or docs at the
        pinned commit), Claimed (stated by someone else, not checked),
        Inferred (a reasoned estimate, labelled so), Unverified (looked for,
        not found).
  - IDs are stable: D<n> decisions, F<n> findings, P0.<n>/P1.<n>/P2.<n> plan
    items (earlier WP-* IDs are kept in brackets). Never renumber; mark Cut or
    Dropped instead.
  - Status is a dated log, newest first. The plan is rewritten in place,
    never stacked as v1, v2, v3 on one page; earlier versions live in git
    history and in section 14.
  - Duplicates: one plan per family. A second plan for the same family is
    merged into this one; the other carries the superseded banner and a link
    here until the owner deletes it.
  - Tone (AGENTS.md 7.2): a sober engineering review. Conclusion first,
    active voice, every claim with its evidence, British spelling, no
    marketing, no filler adjectives, no fabricated metrics. Never use the em
    dash character; use commas, colons or parentheses.
  - Re-verify before acting on anything older than 30 days.
  - Depth follows the `criticality` in the lead repository's .compliance.yml
    (AGENTS.md section 5.1; missing or unclassified counts as standard):
      incubator: sections 1, 2, 6, 10 and 11 in full; any other section may
        be one line ("This section does not apply: <reason>.").
      standard: every section in full; a section that does not apply says so
        in one line.
      core: as standard, and every decision in section 2's Made table links
        the ADR that records it (docs/adr/).
  - Check a plan with `python3 scripts/check_plan.py docs/IMPLEMENTATION-PLAN.md`
    from the standards repository: title, sections, dates, labels, the chain
    from finding to item to release, the two scorecards and their averages,
    and the depth above.
Fill every {{PLACEHOLDER}} from real evidence. Delete these instructions only
in the rendered artifact, never in the repository copy.
-->

# {{REPO}} - Plan

<!-- Superseded banner: keep only when this plan has a successor.
> **Superseded on {{DATE}}** by [{{SUCCESSOR_TITLE}}]({{SUCCESSOR_URL}}).
> Kept until the owner deletes it; do not act on it.
-->

**{{HEADLINE: the audit's conclusion in one sentence, e.g. "The verbatim gate
has no rival; evidence and hardening, not new formats, stand between draft and
10"}}.**

{{LEDE: three or four sentences. What was audited (repository, commit, date),
against what, the average today and its change, and the gap to 10.}}

| Field | Value |
| --- | --- |
| Status | {{Draft / Accepted / Superseded}} |
| As of | {{YYYY-MM-DD}} |
| Baseline | `{{OWNER/REPO}}` at `{{SHORT_SHA}}`, release {{VERSION}} |
| Family | {{lead repository, then members, alphabetically}} |
| Owner | {{name}} |
| Next review | {{YYYY-MM-DD, at most 30 days out or at the next release}} |
| Plan version | {{N}} (history in section 14) |
| View | {{ARTIFACT_URL}} |

**Key Figures:**

| Figure | Value | Source |
| --- | --- | --- |
| Engineering average | {{7.4 / 10, up from 6.8}} | {{section 5, scored YYYY-MM-DD}} |
| {{headline metric}} | {{value}} | {{command or URL, date}} |
| {{delivery metric, e.g. PRs merged since last plan}} | {{value}} | {{`gh pr list --state merged`}} |

**Engineering Scorecard:**

| Category | Score | Gap to 10 |
| --- | --- | --- |
| Architecture and Features | {{7}} | {{3}} |
| Performance and Resources | {{7}} | {{3}} |
| Security and Supply Chain | {{8}} | {{2}} |
| Verification and Reliability | {{8}} | {{2}} |
| Product, DX and Observability | {{7}} | {{3}} |
| **Average** | **{{7.4}}** | |

{{Scored by Claude on YYYY-MM-DD from the evidence below (was a, b, c, d, e on
YYYY-MM-DD); not re-scored by the maintainer.}}

## 1. Status

<!-- Rewritten at every update; the previous status moves to one dated line
under "Earlier Status". -->

### Status on {{YYYY-MM-DD}}

{{Two or three sentences: where the project stands, what shipped since the last
status, what is next.}}

| Measure | Value | How It Was Measured |
| --- | --- | --- |
| Release | {{v0.0.23, YYYY-MM-DD}} | {{`gh release view --json tagName,publishedAt`}} |
| Default branch CI | {{green at `SHORT_SHA`}} | {{`gh run list --branch main`}} |
| Open alerts | {{0 Dependabot, 0 code scanning, 0 secret scanning}} | {{`gh api .../alerts?state=open`}} |
| Open issues and PRs | {{0 and 1 (#31, release)}} | {{`gh issue list`, `gh pr list`}} |
| OpenSSF Scorecard | {{8.1}} | {{api.securityscorecards.dev, YYYY-MM-DD}} |
| Coverage | {{100.0%}} | {{CI job, run URL}} |

| Item | State | Evidence | What Is Left |
| --- | --- | --- | --- |
| {{P0.1 Title}} | {{Done}} | {{PR #253, tag v0.0.21}} | {{Nothing}} |
| {{P1.2 Title}} | {{Next}} | {{branch feat/v0.0.24}} | {{the whole item}} |

**Next:** {{the one release being worked on now, and its first task}}.

### Earlier Status

- {{YYYY-MM-DD}}: {{one line}}.

## 2. Decisions

<!-- Open decisions first: only the owner can make them. This table records
     them; an agent asks each one with a form (AGENTS.md section 10.3). -->

### Open

| ID | Question | Options | Recommendation | Blocks |
| --- | --- | --- | --- | --- |
| D{{n}} | {{one line}} | {{A; B; C}} | {{option and why, one line}} | {{item IDs}} |

### Made

| ID | Decision | Date | Effect on the Plan |
| --- | --- | --- | --- |
| D{{n}} | {{what was decided}} | {{YYYY-MM-DD}} | {{items it adds, cuts or reorders}} |

## 3. Snapshot

**What it does.** {{one paragraph, concrete: inputs, outputs, the invariant
that sets it apart, the ADRs that define it}}.

**Stack.** {{language and minimum version, binaries, package and line counts
(non-test and test), direct dependencies, ADRs, workflows, required checks}}.

**Family.** {{members, alphabetically, one line each: what it adds and its
latest release}}.

**The plan.** {{previous plan version and date, what it covered, which
milestones are shipped, partial or open}}.

### Drift Between the Plan and the Code

| Plan Says | Code or Repository Says | Action |
| --- | --- | --- |
| {{claim in the previous plan}} | {{what is true at SHORT_SHA, with file or command}} | {{fix, or Resolved and by what}} |

## 4. Commercial Lens

<!-- The five pillars. For a library with no commercial angle, say so in one
line per pillar; do not invent one. -->

| Pillar | Answer |
| --- | --- |
| What | {{problem and solution; where the open core ends and a paid tier could begin}} |
| Why us | {{expertise, assets or moat}} |
| Why now | {{regulation, platform shift, competitor gap, with dates}} |
| Why this investment | {{why this plan is the best use of the time; what it displaces}} |
| Expected returns | {{adoption, revenue model or de-risking, and how it is measured}} |

**Not in scope commercially:** {{monetisation that would break trust}}.

### The 2027 Horizon

- **{{Shift, in a few words}}.** {{what changes in this domain, with dated
  sources, and what it means for the project}}.

### Competitors

{{Stars and downloads from where, on what date. Vendor claims are their own.}}

| Tool | Adoption | Best At | Where {{REPO}} Stands |
| --- | --- | --- | --- |
| {{name and version}} | {{stars, downloads, funding, date}} | {{one line}} | {{one line, honest}} |

**Table stakes {{REPO}} lacks:** {{bullets}}.

**Advantages {{REPO}} can own:** {{bullets}}.

### Research Baseline

| Work | Idea | Use in {{REPO}} | Mark |
| --- | --- | --- | --- |
| {{authors, venue, arXiv or DOI}} | {{one line}} | {{where it applies}} | {{Added P2.1 / Kept / Modified / Cut / No new code}} |

## 5. Scored Audit

### Engineering Scorecard

| Category | Score | Primary Bottleneck | Key Unlock to 10 |
| --- | --- | --- | --- |
| Architecture and Features | {{7}}/10 | {{one line}} | {{one line, item ID}} |
| Performance and Resources | {{7}}/10 | {{one line}} | {{one line, item ID}} |
| Security and Supply Chain | {{8}}/10 | {{one line}} | {{one line, item ID}} |
| Verification and Reliability | {{8}}/10 | {{one line}} | {{one line, item ID}} |
| Product, DX and Observability | {{7}}/10 | {{one line}} | {{one line, item ID}} |

<!-- One block per category, all five, in this order. -->

#### Architecture and Features: {{7}} to 10

**Strong.** {{what earns the score, with file paths, PRs and ADRs}}.

**Blockers.**

- {{what costs points, each with a finding ID and evidence}}.

**Plan blind spots.** {{what the previous plan missed or got wrong}}.

**The 10/10 bar.** {{numbered conditions anyone can check}}. **Gate:**
{{required CI job}}.

### Repository Standard

| # | Category | Score | Evidence | Gate That Holds It |
| --- | --- | --- | --- | --- |
| C1 | Identity and README | {{7}} | {{what earns and costs points}} | {{CI job}} |
| C2 | Documentation | | | |
| C3 | Build and Install UX | | | |
| C4 | Releases and Pre-built Binaries | | | |
| C5 | Packaging and Distribution | | | |
| C6 | Quality Gates in CI | | | |
| C7 | Supply Chain and Security | | | |
| C8 | Community and Governance | | | |
| | **Average** | **{{x.x}}** | | |

### Score History

| Date | Engineering | Repository | Change and Reason |
| --- | --- | --- | --- |
| {{YYYY-MM-DD}} | {{7.4}} | {{7.9}} | {{re-scored after #172 to #178}} |

### Ceilings Code Cannot Lift

| Item | Today | Ceiling Now | What Lifts It |
| --- | --- | --- | --- |
| {{Scorecard Code-Review}} | {{0}} | {{0 with one maintainer}} | {{a second maintainer}} |

## 6. Findings

<!-- Every defect the audit found, one row each, fixed by exactly one item.
Corrections to earlier findings stay, marked as wrong premise. -->

| ID | Severity | Category | Finding | Evidence | Provenance | Fixed By |
| --- | --- | --- | --- | --- | --- | --- |
| F{{n}} | {{High}} | {{Security and Supply Chain}} | {{one sentence}} | {{`path/file.go:42` or command and output}} | {{Verified}} | {{P1.6}} |

## 7. The Plan

Every item is marked Kept, Modified, Added or Cut against plan
{{previous version}}. Each phase is shippable on its own.

### P0: Critical Fixes and Live Obligations ({{releases}})

| Item | Mark | State | Change | Done When |
| --- | --- | --- | --- | --- |
| P0.{{n}} {{title}} ({{WP-ID}}) | {{Added}} | {{Done}} | {{what changes}} | {{a check anyone can run}}. {{Evidence: PR, commit, date}} |

### P1: Core Architecture and Performance ({{releases}})

| Item | Mark | State | Change | Done When |
| --- | --- | --- | --- | --- |

### P2: Differentiators Backed by Research ({{releases}})

| Item | Mark | State | Change | Done When |
| --- | --- | --- | --- | --- |

### Item Detail

<!-- Every item that is not Done or Cut gets this block. -->

#### P{{n}}.{{n}}. {{Title}}

- **For the person:** {{what they do and see once this is done, and no longer
  have to think about; at most three sentences (AGENTS.md section 17)}}.
- **Problem:** {{finding IDs and file:line}}.
- **Change:** {{what will be built or changed}}.
- **Files:** `{{path}}`, `{{path}}`.
- **Interface:** {{public API, CLI flags, config keys or URLs that change}}

```{{language}}
{{the new signature, type or command}}
```

- **Test first:** {{the test that fails on today's code, and what it asserts}}.
- **States tested:** {{fresh, upgraded, again, interrupted, offline,
  unattended, refused; the reason for each one left out}}.
- **Done when:** {{a command, a CI job, a metric threshold}}.
- **Gate:** {{the CI job that keeps it done}}.
- **Breaking:** {{none / what breaks, and its DEPRECATIONS.md entry}}.
- **Rollback:** {{how to undo it; "irreversible" if it cannot be}}.
- **Effort:** {{S / M / L}} · **Depends on:** {{IDs or none}} · **Owner:** {{name}}

### Release Map

| Release | Phase | Items | Breaking | Categories Lifted | Target |
| --- | --- | --- | --- | --- | --- |
| {{0.0.59}} | {{P0}} | {{P0.1 to P0.4}} | {{No}} | {{Security and Supply Chain}} | {{YYYY-MM or "next"}} |

**This week:** {{the two or three tasks on the critical path}}.

## 8. Risks and Trade-offs

| Risk or Trade-off | Likelihood | Impact | Mitigation | Trigger to Act |
| --- | --- | --- | --- | --- |
| {{one line}} | {{Low / Medium / High}} | {{Low / Medium / High}} | {{one line}} | {{the signal}} |

## 9. Not to Build

- **Cut** {{work deliberately left out}}: {{why, with evidence}}.

**Unchanged and still out of scope:** {{list}}.

## 10. Definition of Done

The plan is complete when:

- every Engineering Scorecard category and every Repository Standard category
  meets its 10/10 bar on the default branch;
- every bar's gate is a required status check;
- the last two releases kept every category (no waivers);
- every claim in the README and docs points to the test or benchmark that
  proves it;
- the ceilings in section 5 are lifted or still recorded with their reason.

## 11. Method and Evidence

- **Read:** {{files, docs and sites read}}, at `{{SHORT_SHA}}` on {{DATE}}.
- **Not done:** {{what was not measured or tested}}.

| Command | Result | Date |
| --- | --- | --- |
| `{{make check}}` | {{pass, 74 suites}} | {{YYYY-MM-DD}} |

## 12. Family Members

| Repository | Role | Latest Release | Plan Coverage |
| --- | --- | --- | --- |
| `{{OWNER/REPO}}` | {{lead}} | {{v0.0.23}} | {{this plan}} |

## 13. Sources

{{Repository facts read on DATE at SHA with git, gh and the native tools.
Outside sources checked on the same day.}}

- {{Verified}} {{authors, title, venue}}, {{URL}}
- {{Unverified}} {{what was looked for and not found}}

## 14. Plan History

| Plan Version | Date | Change |
| --- | --- | --- |
| {{1}} | {{YYYY-MM-DD}} | {{first plan, from the audit at SHA}} |

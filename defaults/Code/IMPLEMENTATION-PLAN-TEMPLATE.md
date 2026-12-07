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

# {{PROJECT}} Implementation Plan

<!-- Superseded banner: keep only when this plan has a successor.
> **Superseded on {{DATE}}** by [{{SUCCESSOR_TITLE}}]({{SUCCESSOR_URL}}).
> Kept until {{DELETE_AFTER_DATE}} for links; do not act on it.
-->

| Field | Value |
| --- | --- |
| Status | {{Draft / Accepted / Superseded}} |
| As of | {{YYYY-MM-DD}} |
| Baseline | `{{REPO_SLUG}}` at `{{SHORT_SHA}}`, release {{VERSION}} |
| Scope | {{one line: the repository, or the family members covered}} |
| Owner | {{name}} |
| Next review | {{YYYY-MM-DD, at most 30 days out or at the next release}} |
| Plan version | {{N}} (history in section 15) |
| View | {{ARTIFACT_URL}} |

## 1. Status

<!-- The first thing a reader sees. Rewrite it at every update; move the
previous status to one dated line under "Earlier status". -->

### Status on {{YYYY-MM-DD}}

{{Two or three sentences: where the project stands, what shipped since the last
status, what is next.}}

| Measure | Value | How it was measured |
| --- | --- | --- |
| {{e.g. Release}} | {{v0.0.23}} | {{`gh release view --json tagName`}} |
| {{e.g. Category average}} | {{6.2 / 10}} | {{section 7, scored on DATE}} |
| {{e.g. OpenSSF Scorecard}} | {{8.4}} | {{api.securityscorecards.dev, DATE}} |
| {{e.g. Open alerts}} | {{0}} | {{`gh api repos/.../dependabot/alerts`}} |

| Milestone or work item | State | Evidence | What is left |
| --- | --- | --- | --- |
| {{M1 / WP-S1}} | {{DONE}} | {{PR #253, tag v0.0.21}} | {{Nothing}} |
| {{M2 / WP-C1}} | {{NEXT}} | {{branch feat/v0.0.24}} | {{the whole package}} |

**Next:** {{the one release or wave being worked on now, and its first task}}.

### Earlier status

- {{YYYY-MM-DD}}: {{one line}}.

## 2. Decisions

<!-- Open decisions first: these are the ones only the owner can make. -->

### Open

| ID | Question | Options | Recommendation | Blocks |
| --- | --- | --- | --- | --- |
| D{{n}} | {{the question, in one line}} | {{A; B; C}} | {{the recommended option and why, in one line}} | {{WP IDs}} |

### Made

| ID | Decision | Date | Effect on the plan |
| --- | --- | --- | --- |
| D{{n}} | {{what was decided}} | {{YYYY-MM-DD}} | {{which work items it adds, drops or reorders}} |

## 3. Summary

<!-- Bottom line up front, for someone with two minutes. -->

- **What:** {{the problem and the solution, in two sentences}}.
- **Where it stands:** {{category average today}} against a target of 10, held
  back most by {{the two lowest categories}}.
- **What changes:** {{the two or three work items that move the score most}}.
- **Why now:** {{the deadline, market shift or risk that sets the timing}}.
- **Cost:** {{releases and effort to the end of the plan}}.

## 4. Commercial lens

<!-- The five pillars. For a pure-library plan with no commercial angle, say so
and why, in one line per pillar; do not invent one. -->

| Pillar | Answer |
| --- | --- |
| What | {{problem and solution; where the open core ends and a paid tier could begin}} |
| Why us | {{the expertise, assets or moat that make this ours to win}} |
| Why now | {{timing: regulation, platform shift, competitor gap, with dates}} |
| Why this investment | {{why this plan is the best use of the time; what it displaces}} |
| Expected returns | {{adoption, revenue model or de-risking it buys, and how it is measured}} |

**Not in scope commercially:** {{monetisation that would break trust, e.g.
telemetry in a local-first tool}}.

## 5. Method and evidence

- **Read:** {{files, docs and sites read}}, at `{{SHORT_SHA}}` on {{DATE}}.
- **Run:** {{commands run, with their result}}.

| Command | Result | Date |
| --- | --- | --- |
| `{{make verify}}` | {{pass, 74 suites}} | {{YYYY-MM-DD}} |

- **Not done:** {{what was not measured or tested, so readers do not assume it}}.
- **Provenance:** each finding carries VERIFIED, READ, CLAIMED or INFERRED.

## 6. Findings

<!-- Every defect the audit found, one row each. A finding is fixed by exactly
one work item. Corrections to earlier findings stay, marked WRONG-PREMISE. -->

| ID | Severity | Category | Finding | Evidence | Provenance | Fixed by |
| --- | --- | --- | --- | --- | --- | --- |
| F{{n}} | {{HIGH}} | {{C5}} | {{what is wrong, in one sentence}} | {{`path/file.rs:42` or command and output}} | {{VERIFIED}} | {{WP-S1}} |

## 7. Scorecard and the 10/10 bar

<!-- The eight REPO-STANDARD.md categories, then product categories the
project needs (correctness, performance, observability, accessibility, SEO...).
A category is 10 only when every condition holds and its gate is a required
check on the default branch. -->

| # | Category | Score | Evidence for the score | Gate that holds it |
| --- | --- | --- | --- | --- |
| C1 | {{Identity and README}} | {{7}} | {{what earns and what costs points}} | {{CI job name}} |

### C{{n}}. {{Category}}: the 10/10 bar

1. {{a condition anyone can check: a number, a file, a passing job}}.
2. {{...}}

**Gate:** {{the required CI job, or the scheduled job and its threshold}}.

### Score history

| Date | Average | Change and reason |
| --- | --- | --- |
| {{YYYY-MM-DD}} | {{6.2}} | {{first scoring}} |

## 8. Ceilings code cannot lift

| Item | Today | Ceiling now | What lifts it |
| --- | --- | --- | --- |
| {{Scorecard Code-Review}} | {{0}} | {{0 with one maintainer}} | {{a second maintainer}} |

## 9. Market and alternatives

| Alternative | Adoption | Best at | Where {{PROJECT}} differs or loses |
| --- | --- | --- | --- |
| {{name and version}} | {{stars, downloads, funding, with date}} | {{one line}} | {{one line, honest}} |

**Gap we can own:** {{one or two sentences}}.

## 10. Work packages

<!-- Grouped by milestone; one milestone per release. Every work package has
every field. IDs are stable: never renumber, mark DROPPED instead. -->

### Milestone M{{n}} ({{VERSION}}): {{goal in a few words}}

{{One paragraph: why these packages ship together, and whether it breaks
callers.}}

#### WP-{{ID}}. {{Title}}

- **State:** {{NEXT}} ({{evidence or blocker}})
- **Problem:** {{what is wrong, citing finding IDs and file:line}}.
- **Change:** {{what will be built or changed}}.
- **Files:** `{{path}}`, `{{path}}`.
- **Interface:** {{public API, CLI flags, config keys or URLs that change}}

```{{language}}
{{the new signature, type or command}}
```

- **Test first:** {{the test that must fail on today's code, and what it asserts}}.
- **Done when:** {{a check anyone can run: a command, a CI job, a metric threshold}}.
- **Gate:** {{the CI job that keeps it done}}.
- **Breaking:** {{none / what breaks, and its DEPRECATIONS.md entry}}.
- **Rollback:** {{how to undo it, and what data or users it affects; "irreversible" if it cannot be undone}}.
- **Effort:** {{S / M / L, or days}} · **Depends on:** {{WP IDs or none}} · **Owner:** {{name}}

## 11. Release map

| Release | Milestone | Work packages | Breaking | Categories lifted | Target |
| --- | --- | --- | --- | --- | --- |
| {{0.0.24}} | {{M2}} | {{C1 to C7}} | {{Yes (planned)}} | {{C1, C3}} | {{YYYY-MM or "next"}} |

**This week:** {{the two or three tasks on the critical path right now}}.

## 12. Risks

| Risk | Likelihood | Impact | Mitigation | Trigger to act |
| --- | --- | --- | --- | --- |
| {{one line}} | {{Low / Medium / High}} | {{Low / Medium / High}} | {{one line}} | {{the signal that means it is happening}} |

## 13. Not in this plan

- {{work deliberately left out, and why}}.

## 14. Definition of done

The plan is complete when:

- every category in section 7 meets its 10/10 bar on the default branch;
- every bar's gate is a required status check;
- the last two releases kept every category (no waivers);
- every claim in the README and docs points to the test or benchmark that
  proves it;
- the section 8 ceilings are lifted or still recorded with their reason.

## 15. Sources and plan history

- {{Source title}}: {{URL}} (read {{YYYY-MM-DD}}).

| Plan version | Date | Change |
| --- | --- | --- |
| {{1}} | {{YYYY-MM-DD}} | {{first plan, from the audit at SHA}} |

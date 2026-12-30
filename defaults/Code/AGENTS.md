# AGENTS.md: Code Repositories Standard

Invariants and guidelines for AI-assisted development across all repositories in `~/Code` (`Public`, `Private`, `Work`, `Forks`). Read this before modifying any code.

Everything here applies equally to automated agents and human contributors. It is addressed to agents because agents can make breaking changes across multiple files before anyone notices.

## Start here: the order to work in

Read this whole file and the repository's own documents before changing
anything; do not rely on fragments found by searching for a keyword. Then,
for every task:

1. **Orient.** Read the nearest `AGENTS.md` (it states what the repository
   is, what its core value is, and its own rules; where it is stricter or
   more specific, it wins), then its `README.md` and contribution guide.
2. **Hygiene** (§0): clear what the health check finds.
3. **Do the task** within the invariants (§1), adding no dependency (§11)
   and holding the code to the four principles (§12), its names to §18,
   what a person meets to §19 and the result to the quality bar (§17), on the right branch (§3).
4. **Verify** (§2): the repository's single gate, then report what ran, what
   it showed, and what could not be checked.
5. **Hand over** (§4): commit with attribution, open the pull request, and
   leave merging, tagging, publishing and anything sent outside the machine
   to the human.

A repository's `AGENTS.md` should open with what the repository is and why
it exists, then its rules in the order an agent needs them, then the one
command that validates a change, then what to leave alone.

---

## 0. Hygiene First (Before Any Other Task)

The first step of every task in a repository, before any feature, fix or
release work, is to check its health and clear what the check finds. An
agent MUST NOT start the requested work on a repository that fails this
check without first fixing it, or reporting why it cannot.

1. **Dependencies and vulnerabilities.** List open Dependabot pull requests
   and alerts, code-scanning alerts and secret-scanning alerts
   (`gh pr list --author app/dependabot`, `gh api
   repos/<owner>/<repo>/{dependabot,code-scanning,secret-scanning}/alerts?state=open`),
   and the native audit (`cargo audit`/`cargo deny`, `pip-audit`,
   `npm audit`, `govulncheck`), and open issues (`gh issue list`). Every
   one MUST be fully fixed, merged and closed: fold Dependabot updates and
   alert fixes into the active `feat/v<next-version>` branch, merge it once
   CI is green, and close each Dependabot PR and issue it supersedes with a
   comment naming the merged PR. A dependency with a published advisory is
   constrained in the manifest so no affected version can resolve, forcing
   users onto a patched release. A finding that cannot be fixed in code (an
   external registration, a second reviewer) is reported with the exact
   action that clears it. A scanner that is switched off counts as a finding.

   **Zero open, always.** This is a standing state of every repository, not
   only a step at the start of a task: no open Dependabot alert and no open
   issue, at any time. A release MUST NOT be tagged while one is open
   (§3), and the post-release audit confirms both counts are zero
   (`gh api repos/<owner>/<repo>/dependabot/alerts?state=open --jq length`,
   `gh issue list --state open`). One that appears after a release is fixed
   at once on the next `feat/v<next-version>` branch, never left for the
   next scheduled release. An alert or issue is closed by fixing it: never
   by dismissing it as "tolerable risk" or "no bandwidth", or by closing an
   issue unresolved. A dismissal or a "won't fix" close is allowed only for
   a false positive or a finding that cannot be fixed in code, with the
   reason written on it, and only by the human.
2. **CI on the default branch.** It must be green. A red default branch is
   fixed before anything is built on top of it.
3. **Code quality.** The linter and formatter pass with no new
   suppressions.
4. **Complexity.** Measured per function with the ecosystem's tool (§6),
   against these ceilings:

   | Metric | Ceiling per function |
   | :--- | :--- |
   | Cyclomatic (McCabe) | 10 |
   | Cognitive (SonarSource) | 15 |
   | Halstead difficulty | 30 |
   | Lines of code | 60 (and 500 per file) |

   Code an agent writes or changes MUST be within every ceiling. A function
   already over one is a finding: it must not get worse, and a function the
   task touches is brought under the ceiling in the same change. Repositories
   keep a committed baseline of existing offenders, enforced in CI, that may
   only shrink; the backlog is reduced worst-first, one reviewed change at a
   time.

Fixing a finding still follows every other rule: its own branch and pull
request and the Definition of Done (§2). This section is the user's
standing instruction to merge the pull request that carries these fixes once
its CI is green, and to close the Dependabot PRs and issues it supersedes; it
is the one exception to **Merge Authority (§4)**, and it covers nothing else
on that PR's branch beyond hygiene fixes and the release it rides with.
Report what the check found, what was fixed, and what remains, before
starting the requested work.

---

## 1. Core Invariants (Rules With Teeth)

1. **Never edit generated output.**
   - Directories such as `.gen/`, `bin/`, `dist/`, `target/`, and generated manuals/manpages/completions are not source code.
   - If generated output is wrong, the generator or source schema is wrong. Fix the generator.

2. **Single source of truth.**
   - Never hand-write redundant copies of CLI flag lists, schemas, help tables, or API documentation. Derive them from the primary definition.

3. **Preserve documentation & license integrity.**
   - Retain existing comments, docstrings, architecture notes, and license headers. Never strip existing explanatory comments to make a diff smaller.

4. **Keep the workspace root clean.**
   - `~/Code` MUST contain only the `Forks/`, `Private/`, `Public/`, and
     `Work/` portfolio directories plus root Markdown files that define agent or
     repository conventions.
   - Tooling, generated reports, caches, editor settings, and repository content
     MUST live below one of the four portfolio directories, never at workspace
     root.

5. **Never invent facts.**
   - Licences, versions, owners, benchmark numbers, compatibility claims,
     security properties and the provenance of a file come from evidence in
     the repository or from the user. If the evidence is missing, say so and
     ask; never fill the gap with a plausible guess.

6. **Never silence a check by feeding it.**
   - Do not add an entry to an allowlist, manifest, baseline, suppression file
     or ignore list to make a failing check pass. Fix the cause. A baseline
     (for example a complexity baseline) is only ever regenerated to record an
     improvement, never to absorb a regression.
   - Do not weaken a check any other way either: a test skipped or deleted,
     an assertion changed to match wrong output, a threshold or floor
     lowered, a strict mode loosened, a check or component disabled or
     commented out to get past an error. Each silences a failing check; fix
     the cause instead, or report why it cannot be fixed.
   - Validators' own allowlists, legal texts (`LICENSE*`, `NOTICE`), and
     signing keys are left alone unless the task is explicitly about them.

7. **Fix forward, now; never "revisit later".**
   - A defect, drift or false statement found during a task is fixed in the
     same session, forward: a new commit on the active branch, or on the
     next `feat/v<next-version>` branch when the current version is already
     released. Never rewrite a published release or tag to hide it (§3,
     Published Tag Repair), and never leave it as a note to come back to.
   - "Follow-up", "later", "next time" and "out of scope for now" are not
     outcomes. If a fix genuinely cannot be made in the session (it needs a
     decision, a credential or an action only the human may take), say
     exactly what blocks it and prepare everything up to that point.
   - This does not override Merge Authority (§4), outward-facing actions
     (§1.8) or the scope rule against coupling unrelated changes: fix
     forward on the right branch, as its own commit.

8. **Humans are accountable; every commit is signed off.**
   - Every commit MUST carry the human's `Signed-off-by:` trailer: commit
     with `git commit -s` (`format.signoff=true`), and amend an unpushed
     commit that lacks it. The sign-off names only the human, from their
     git identity; never an agent, a bot or a co-author, and never a second
     `Signed-off-by:` line. The human's standing instruction to sign off is
     their Developer Certificate of Origin certification; they review the
     work and take responsibility for it. The agent records its own part
     with an `Assisted-by:` trailer (§4).
   - An agent MUST NOT make any other legal certification on a person's
     behalf: no CLA, licence statement or terms accepted for them.
   - An agent MUST NOT send anything to other people or projects on its own:
     no emails, issues or security reports filed with another project,
     registry publishes, release announcements or social posts. It prepares
     them for the human to review and send. Pushing a branch and opening a
     pull request in the user's own repository is ordinary work; merging it
     is not (§4).

9. **Always build sites with the latest `ssg`.**
   - Every site or manual built with `ssg` (Shokunin) is built, locally and
     in CI, with the latest released version (`cargo install ssg --locked`,
     or `mise use -g cargo:ssg@latest`). A CI pin, a cache key or a
     `cargo install --version` names that latest version, and moves up
     whenever a newer one ships.
   - Never pin, install or downgrade to an older `ssg` to reproduce CI or
     to get a build through. If the latest version breaks the build, fix
     the repository forward in the same change: the templates, the
     post-processing scripts, and the CI pin together (§1.7).
   - The one exception stays the one in §7.1.3: a site whose committed
     output the current generator can no longer rebuild is deployed
     unchanged until its port, which is its own reviewed change.

10. **Dependencies: the strict minimum.**
    - No new third-party dependency of any kind without the human's
      explicit approval of that named dependency. Build the capability
      in the repository instead, so the code is written, validated and
      vetted by us. The full rule is §11.

---

## 2. Definition of Done (Verification Gates)

"It compiles" or "it runs locally" is not the definition of done. Before claiming completion:

- **Run Native Test Suites**:
  - Rust: `cargo test` (and `cargo clippy --all-targets` if applicable)
  - Go: `go test ./...` / `make check` / `golangci-lint run`
  - Python: `pytest` / `uv run pytest` / `ruff check`
  - JavaScript/TypeScript: `npm test` / `biome check` / `npx vitest`
  - Shell: `bats` on test scripts
- **Use the repository's single gate.** Where a repository has one command
  that runs every check CI runs (`make check`, `run-all-checks.py`,
  `cargo xtask ci`), run that and treat it as the source of truth, rather than
  choosing individual checkers by hand; the gate can grow without the agent's
  list going stale. Stage new files first when a check reads `git ls-files`,
  or it will not see them.
- **Run the gates CI does not.** Where a repository has checks too slow
  or too costly for CI, run them too, such as `make corpus-live` (live
  recall against a real backend, which every recorded-output test misses).
  If one cannot run (no backend, no credentials), say so in the report.
- **Leave full mutation campaigns to CI wherever CI runs them.** They are
  heavy on memory and disk: repeated local campaigns wrote about 550 GB in
  one morning on an 8 GB laptop. Push the branch and read the CI job.
  Locally, test only the package you changed or the one CI reported, one
  run at a time, with at most two workers (CI uses four). Where CI has no
  mutation job, do the same for the packages you changed, and say in the
  report what was not covered. Efficacy is held at the repository's
  threshold; a timed-out mutant is rerun with a longer timeout, not
  counted as killed.
- **A change must not add warnings.** A new compiler, linter or type-checker
  warning is a failure, not a note.
- **A change must not add a dependency** (§11) or raise the dependency
  baseline, unless the human approved that dependency by name.
- **Hold it to the four principles** (§12) before calling it done: the
  data model stated, nothing speculative, every changed line with a
  reason, every claim with its proof.
- **Hold it to the quality bar** (§17): every state the user can be in is
  tested or named as not tested, everything a person sees was looked at,
  and each fault fixed also has the check that would have caught it.
- **Observe and Report**:
  - State explicitly what command was run and what the result was. Never assume a test passed without running it.
  - State what could not be done: a test that could not run, a platform not
    tried, a reproducer that could not be built. An unverified claim reported
    as verified costs the reviewer more than the work saved.
  - Blame existing code only with proof. A failure is put down to code
    that was already there only by naming the commit that introduced it
    (`git log -S`, `git bisect`) and showing it fail on that commit;
    without that, it is the change's own failure.

---

## 3. Semantic Versioning Lifecycle Rule

- **Initial Version**: All projects and repositories must start at `v0.0.1` (or `0.0.1`).
- **Increment Policy**: Every new release/iteration increments strictly by `0.0.1` (e.g., `v0.0.1` → `v0.0.2` → `v0.0.3` ... → `v0.0.999` → `v0.1.0`).
- **Milestone Maturity**: To achieve `v0.1.0`, the project must have progressed through `v0.0.999`.
- **Scope**: Mandatory standard across all repositories to allow products and communities to mature incrementally.
- **Release Branch**: Work for the next iteration MUST begin on a branch named
  `feat/v<next-version>`, where `<next-version>` is exactly `0.0.1` greater than
  the repository's current version. For example, work after `v0.0.45` belongs on
  `feat/v0.0.46`. Create or switch to this branch before modifying release-bound
  files; do not leave the work on `main` or an unrelated topic branch.
- **Single Active Release PR Invariant**: Across all repositories, there MUST be
  at most ONE active pull request targeting `main` (or the default branch), which
  MUST be the release iteration branch `feat/v<next-version>`. Never keep multiple
  open PRs targeting the default branch concurrently.
- **Branch Funneling Policy**: Any Dependabot PRs, security fixes, documentation
  updates, or auxiliary topic branches MUST NEVER be merged directly into `main`.
  They MUST ALWAYS be merged into the active `feat/v<next-version>` branch, and
  their standalone PRs targeting `main` closed. All iteration work funnels into
  the single release PR.
  - *Mechanism: commits on the branch, not pull requests into it.* Topic
    work reaches `feat/v<next-version>` as commits on it, a local merge of the
    topic branch, or a cherry-pick of a Dependabot PR's head; never as a pull
    request based on `feat/v<next-version>`. Repositories run CI only on pull
    requests into the default branch, and many carry a PR-base check that
    fails any other base on purpose (a PR into a side branch is invisible to
    CI, and is later marked merged with an empty range). The one release PR
    into the default branch is where every change gets its CI and review.
    Close the superseded topic or Dependabot PR with a comment that links
    the release PR.
- **Family Release Integration**: Where repositories form a family that shares
  one version (a lockstep ecosystem, such as a core repository and its
  satellites), a new version is a release of the whole family, and
  `feat/v<next-version>` MUST be opened in every member, not only the one
  that started it. Each member's branch is a real iteration, never a bare
  version bump. Before its release PR is ready, each member's branch MUST:
  1. **Clear its hygiene** (§0): Dependabot PRs and alerts, code-scanning and
     secret-scanning alerts, the native audit, a red CI. Each fix is merged
     into the member's `feat/v<next-version>`, never `main` (Branch Funneling).
  2. **Integrate the family's latest**: require the newest released version of
     every sibling it depends on, and adopt any shared-standard, schema or
     manifest change the iteration makes (for example a new manifest field or
     status name a sibling reads).
  3. **Triage its open issues**: fix what belongs in this version, and state in
     the release PR what is deferred and why.
  4. **Add what the version needs**: functionality or fixes a member must
     carry for the family's release to be coherent (a consumer of a changed
     format, a check that reads a renamed field).
  5. **Record it**: a `## [<next-version>]` CHANGELOG section that says what
     changed in that member, or states that nothing did beyond the version.
  A member that has never been tagged first ships at the family's current
  version rather than `0.0.1`: its untagged CHANGELOG heading is rewritten to
  that version, because an untagged section is not a release. This is the one
  exception to Initial Version above. Merge Authority (§4) is unchanged: this
  authorises preparing the branches and PRs, not merging them.
- **Family Publication Completion**: Publishing one member does not publish
  the ecosystem. Before declaring a coordinated release complete, inventory
  every ecosystem repository and verify each required publication live:
  registry artifacts or deployed images, signed tags, release titles and
  release notes. For pain001, check the core, MCP, LSP, both loaders,
  mockbank, plugin template, native extension and website explicitly; the
  PyPI-only suite checker is not a complete ecosystem inventory. State any
  separately versioned members and their policy rather than silently
  excluding them. A maintainer decides whether they join lockstep; never
  infer permission to jump a published version. Repair missing publications
  within the authorized release and report any unresolved member by name.
  A prepared branch, merged PR or bumped manifest is not a publication.
  The pain001 lockstep inventory is nine repositories: pain001,
  pain001-mcp, pain001-lsp, pain001-loader-mt101, pain001-loader-xlsx,
  pain001-mockbank, pain001-plugin-template, pain001-fast and
  pain001.github.io (pain001.com). The maintainer authorized the scaffold,
  native extension and website to join the suite at 0.0.82; preserve their
  older published tags and advance subsequent releases together by one.
- **Release Consistency**: Before publishing, verify every version-bearing
  source, nested package manifest, lockfile root package, generated packaging
  manifest, README install example, CI/action reference, and pre-commit revision.
  Inspect the package produced by the registry dry run, not only the worktree.
- **Key Release Invariants (MANDATORY & NON-NEGOTIABLE across ALL Repositories)**:
  Every tag and release MUST strictly comply with these five invariants, modelled on <https://github.com/sebastienrousseau/passmcp/releases/tag/v0.0.5>:
  1. **Mandatory Naming Disambiguation**:
     - **Git Tag**: `v<VERSION>` (with leading `v`, e.g. `v0.0.50`, `v0.1.0`).
     - **Signed Annotated Tag Message**: `<PROJECT_NAME> v<VERSION>` (e.g. `corralctl v0.0.50`, `passmcp v0.0.5`).
     - **GitHub Release Title (NON-NEGOTIABLE GLOBAL INVARIANT)**: MUST ALWAYS be `<PROJECT_NAME> <VERSION>` without leading `v` (e.g. `corralctl 0.0.50`, `passmcp 0.0.5`, `oxml 0.0.9`, `pain001.com 0.0.8`). Titles starting with `v` (e.g. `v0.0.50`) or omitting the project name are strictly prohibited and constitute an immediate release gate failure.
  2. **Tooling & GoReleaser Configuration**:
     - In `.goreleaser.yaml`, `release.name_template` must be explicitly defined as `"{{ .ProjectName }} {{ .Version }}"` so default tag templates (`v<VERSION>`) are never produced by automation.
  3. **Tone of Voice & Character Prohibitions**:
     - Direct, human, concrete, friendly, explaining WHAT and WHY without marketing fluff, adjectives, or AI filler.
     - Zero em dashes (U+2014) anywhere in release titles or bodies; use commas, colons, parentheses, or spaced hyphens.
  4. **Exact Section Hierarchy**:
     1. `## Highlights ⭐️`: 2 to 4 bullets (`* **<Headline>**: <one or two plain sentences>`). May include a family alignment note (e.g. `* **In lockstep with <project> <version>**, the family's Nth release.`).
     2. `## What's Changed`: `* <PR title> by @<author> in <PR URL>` (generated via GitHub API). A tag with no pull requests before it lists its commits in the same shape: `* <subject> by @<author> in <commit URL>`.
     3. `## New Contributors`: (only when present, formatted identically).
     4. `## Checksums`: Introduced by `SHA-256 of every asset attached to this release:`, followed by a fenced ````text```` block listing every asset's 64-char hash and filename.
     5. `**Full Changelog**: https://github.com/<owner>/<repo>/compare/<prev_tag>...<curr_tag>`.
     Only the Highlights are written by hand; compose the rest from release artifacts and PR metadata.
  5. **Mandatory Post-Publish Audit & Immediate Remediation**:
     - After any release is published (or completion of the release workflow), the agent MUST inspect the live GitHub release (`gh release view <tag> --json name,body`; the release title is the `name` field, as `gh` has no `title` field).
     - If the title or notes deviate in ANY way, the agent MUST immediately correct it using `gh release edit <tag> --title "<PROJECT_NAME> <VERSION>" --notes-file <path>` before considering the task complete.
- **Release Preflight Is Blocking**: A release or tag MUST NOT be pushed until
  an automated preflight proves that the repository has zero open Dependabot
  alerts and zero open issues (§0), that the tag target is the intended release
  commit, the annotated tag is cryptographically signed, its first message line
  is exactly `<PROJECT_NAME> v<VERSION>`, every packaged version reference is
  current, the registry dry-run archive contains current documentation and
  manifests, and the prepared release notes contain both a user-visible summary
  and artifact checksums. Treat any mismatch as a release-blocking failure.
- **Published Tag Repair**: Published tags are immutable during normal work.
  Rewriting a published tag requires the user's explicit authorization for the
  exact tag or release series, must preserve the target commit, must replace the
  tag with a signed annotated tag, and must be followed by remote signature,
  annotation, target, release-page, and registry-content verification.

---

## 4. Git & Commit Template Standards

- **Header**: `<type>: <subject>` (maximum 50 characters, imperative mood).
  - Allowed types: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`.
- **Body**: Explain WHAT and WHY (not HOW); wrap strictly at 72 characters.
- **Footer**: Reference issues or breaking changes (`Fixes #123`, `BREAKING CHANGE: description`).
- **Signing & Hooks**: Repositories use SSH commit signing (`commit.gpgsign=true`) and signoffs (`format.signoff=true`). Keep commits atomic and working trees clean.
  - A commit signature proves which key made the commit. A `Signed-off-by:`
    certifies the right to contribute it; every commit carries the human's
    (§1.8).
- **Attribution**: A commit an agent helped produce says so in a trailer:
  `Assisted-by: <agent>:<model> [<analysis tools>]`, for example
  `Assisted-by: Claude Code:claude-opus-5-5 ruff clippy`. List specialised
  analysis tools (linters, fuzzers, static analysers), not basic ones (git,
  compilers, editors). An equivalent `Co-Authored-By:` for the agent is
  acceptable; recording that an agent was involved is what matters. This
  is a house convention, kept for auditability (which model produced
  which change), not an external standard: the Linux kernel, whose
  January 2026 format it follows, removed the trailer on 2026-10-14. It
  goes only in the user's own repositories. In a fork or an upstream
  contribution, follow the upstream's policy instead: some projects (Go,
  Kubernetes) forbid AI trailers, and the kernel wants disclosure in the
  cover letter.
- **Bug fixes** carry a `Fixes:` reference (the issue, or the commit that
  introduced the bug) and a body that states the problem, its cause, and how
  the fix was verified (§9).
- **Opaque changes** (binaries, generated or vendored files, lockfiles,
  recorded baselines) need the human-readable account in the commit message:
  what changed and why, since the diff cannot say.
- Never put a confidentiality notice, a branding or signature footer, or
  other boilerplate in a commit message or pull request. A message holds
  what changed and why, then trailers in the last paragraph; a line that
  is the same on every commit tells no reader anything, and a `---` line
  ends the message for `git am`, which then drops every trailer after it.
  The brand belongs in the README, the website and release notes.
- **Merge Authority**: Never merge a pull request into `main` or another
  protected branch unless the user explicitly instructs you to merge that
  specific pull request. Approval to commit, push, open a PR, fix checks, or
  continue a roadmap is not merge authorization.
- **Handover Commands**: When an action is left to the user (a merge, a
  tag, a push, anything the session may not run directly), all commands MUST
  be written to a self-contained executable script located at `/tmp/<repo-name>/<script-name>.sh`
  (for example, for a repo named `pain001`, the script will be created at
  `/tmp/pain001/<script-name>.sh`). Never output raw or multiline terminal command
  blocks directly for the user to copy/paste into their shell. The handover
  command provided to the user MUST ALWAYS be a single execution command working
  from any directory: `zsh /tmp/<repo-name>/<script-name>.sh`. Never assume
  the user's shell is in the repository, and never split the handover across
  several snippets.
- **PR Descriptions**: Follow `~/Code/PR-TEMPLATE.md` exactly, including the
  section order, the `## Highlights ⭐️`, the fenced Checksums block, and the
  `**Full Changelog**` line. Open with a two-line BLUF (bottom line up
  front) that announces the PR: line one begins with the words `This PR` and says what it does,
  line two says why it matters or the outcome. Separate line 1 and line 2
  with a blank line (a single newline soft-wraps into one paragraph in
  Markdown, so the blank line is what puts each on its own line). Not a
  descriptive paragraph above the Highlights. Write like a person: direct, concrete, no filler, no AI tells.
  Never use the em dash character (U+2014) anywhere in a PR body; use a comma, a
  colon, parentheses, or a spaced hyphen instead. When opening a PR to an external
  upstream repository maintained by someone else, open with a bare-name greeting
  to the upstream maintainer on its own line, exactly `Hi <name>,` with no thanks
  or trailing clause; when the repository belongs to the user (Sebastien), omit
  the greeting entirely and start directly with the BLUF. Never add a "Generated with
  Claude Code" or any other tool-attribution footer to a PR description; commit
  attribution stays in the commit trailer (`Assisted-by:`), not the PR body.
- **Fork-and-upstream flow**: For a repository the user maintains as a fork,
  the user's own fork is the source of truth, and changes reach upstream only
  through it, in this exact order:
  1. Open the change as a PR against the fork (`origin`, the user's repo).
  2. Merge it into the fork's default branch, only on the user's explicit
     instruction for that specific PR (Merge Authority above still holds).
  3. Only then open the equivalent PR to the upstream repository, from the
     same head branch (so do not delete that branch on merge).

  Never open the upstream PR before the fork PR is merged, and never merge the
  upstream PR: merging into another project's repository is the upstream
  maintainer's decision, not the user's and not the agent's, even if asked.
  Issues are filed on the fork only, never upstream.

---

## 5. Tiered Compliance Matrix

Repositories progress through three cumulative tiers. A repository MUST NOT claim
or target the next tier until every requirement in its current tier is automated
and enforced in CI. Presence of a file without an enforcement path is evidence,
not compliance.

The normative requirement identifiers are `C<category>.L<tier>`. For example,
`C6.L2` means category 6, CI Quality Gates, at L2. Each higher-tier requirement
includes every lower-tier requirement in the same category.

Audit tooling uses `L0` only to label a repository that has not yet satisfied
all L1 signals. `L0` is not a compliance tier, and percentage scores are triage
indicators rather than substitutes for the all-requirements tier gates.

| Category | L1: Foundation (Internal / Incubator) | L2: Public Standard (Production / OSS) | L3: Gold (Core Infrastructure) |
| --- | --- | --- | --- |
| **1. Identity & README** | Basic README, Quick Start, Dev setup, License. | + CI-enforced requirements, Stability guarantee, Security section. | + CI-verified install snippets, Minimum-toolchain policy matrix. |
| **2. Documentation** | Single `README.md` and basic inline code comments. | `docs/` root, Rendered user manual deployed via CI, `ARCHITECTURE.md`. | + ADRs, CI link-checking, Migration guides, 100% public API documented. |
| **3. Build & Install UX** | Native build tool works cleanly (`npm test`, `cargo build`). | + `Makefile` task runner, Generated shell completions. | + `GNUmakefile` Unix contract, Build-time generated manpages. |
| **4. Releases & Binaries** | Tagged releases, Basic Changelog. | + Automated release pipeline, Pre-built binaries for primary OS/Arch. | + Distro-agnostic static binaries (e.g., musl), Signed tags, SLSA provenance, SBOMs. |
| **5. Packaging** | None (source only) or standard registry publish. | + Container image (if applicable), Repology tracking. | + `pkg/` generators (deb, rpm, brew, nix), reproducible builds verified in CI. |
| **6. CI Quality Gates** | Lint, Format, Single OS test run. | + Test matrix (OS × Toolchain), Coverage baseline, API docs build cleanly. | + API-breakage checks, Fuzzing corpus replay, Feature powerset matrix. |
| **7. Supply Chain** | `SECURITY.md`, Basic dependency scanning (e.g., Dependabot). | + Lockfiles pinned in CI, Routine dependency advisory audits. | + OpenSSF Scorecard ≥ 9, Cryptographic signing (`KEYS.asc`), Dependency provenance. |
| **8. Community** | `CODE_OF_CONDUCT.md`, `CONTRIBUTING.md`. | + Issue/PR templates, CI docs-linting (markdownlint). | + `AGENTS.md`, `CITATION.cff`, Sub-minute Devcontainer boot. |

### 5.1 Tier declaration and classification

- A repository MAY declare its target in `.compliance.yml` using this schema:

  ```yaml
  tier: L1 # L1, L2, or L3
  criticality: incubator # incubator, standard, or core
  owner: team-or-person
  ```

- `criticality: core` requires a target of `L3`.
- Without a declaration, audit tooling uses `L1` for `Private/` and `Forks/`,
  `L2` for `Public/` and `Work/`, and reports criticality as `unclassified`.
- L3 and `core` MUST be explicit; tooling MUST NOT infer business criticality.
- Forks and vendored fixtures are audited but MUST NOT be automatically rewritten
  unless the repository is intentionally maintained as a downstream product.

---

## 6. Ecosystem Rosetta Stone

Use the native ecosystem tool. Do not impose a Rust or Unix convention when the
language has an established equivalent.

| Capability | Rust (coreutils baseline) | Python | Node.js / TypeScript | Go |
| --- | --- | --- | --- | --- |
| **Native Build & Env** | `cargo` | `uv` / `poetry` | `pnpm` / `npm` | `go mod` |
| **Task Runner** | `just` / `Makefile` | `tox` / `Makefile` | `package.json` scripts | `Makefile` / `mage` |
| **Rendered Manual** | `mdBook` | `MkDocs` (Material) / `Sphinx` | `Docusaurus` / `VitePress` | `pkgsite` / `Hugo` |
| **API Breakage CI** | `cargo-semver-checks` | `griffe` | `api-extractor` | `apidiff` / `gorelease` |
| **Manpage / CLI Gen** | `clap_mangen` | `argparse-manpage` | `yargs` / `oclif` | `cobra` (man page gen) |
| **Security / Audit CI** | `cargo-audit` / `cargo-deny` | `pip-audit` / `safety` | `npm audit` / `socket.dev` | `govulncheck` |
| **Dependency Provenance** | `cargo-vet` | `hash-checking` mode in pip | `npm provenance` | `sum.golang.org` |
| **Lint & Format** | `clippy` / `rustfmt` | `ruff` | `eslint` / `prettier` | `golangci-lint` |
| **Fuzzing Engine** | `cargo-fuzz` (libFuzzer) | `Atheris` | `Jazzer.js` | `go test -fuzz` |
| **Complexity (§0)** | `clippy` (`cognitive_complexity`, `too_many_lines`) / `rust-code-analysis` | `ruff` (`C901`) / `radon` / `complexipy` | `eslint` (`complexity`, `sonarjs/cognitive-complexity`) | `gocyclo` / `gocognit` |

### 6.1 Fuzzing runs on ClusterFuzzLite

- Every repository whose code parses input it does not control (network
  messages, files, command lines, configuration) has fuzz targets for
  those parsers, written for the language's engine: the table above,
  libFuzzer for C and C++, Jazzer for Java and other JVM languages.
- The targets run under ClusterFuzzLite
  (<https://google.github.io/clusterfuzzlite/>), the continuous fuzzing
  Google recommends for projects that run their own CI. It builds C,
  C++, Go, Rust, Python, JVM and Swift. A repository carries
  `.clusterfuzzlite/` (`Dockerfile`, `build.sh`, `project.yaml`) with the
  OSS-Fuzz base image pinned by digest, and a pull-request workflow in
  `code-change` mode using `google/clusterfuzzlite/actions/build_fuzzers`
  and `run_fuzzers`, pinned to a full commit SHA, with least-privilege
  permissions.
- Where ClusterFuzzLite cannot build the language, or building it would
  need a dependency the human has not approved, the targets run with the
  language's native engine or property-based tests (`fast-check` for
  JavaScript and TypeScript) inside the repository's single gate. The
  repository's fuzzing documentation says which and why.
- Either way, the seed corpus and every input that once found a bug are
  committed and replayed by the single gate (`make check`), so a
  regression fails without the fuzzer installed.
- ClusterFuzzLite's actions and OSS-Fuzz base images are approved for
  every repository (§11.2). So are these engines, as fuzz-only
  dependencies and never runtime ones: libFuzzer, `cargo-fuzz` with
  `libfuzzer-sys`, Atheris, Jazzer, Go's native fuzzing and `fast-check`.
  Each repository records the ones it uses in its dependency inventory.
  Any other engine still needs the human's approval by name.

### 6.2 The minimum Rust version is Debian Stable's

Every Rust repository supports the `rustc` of the current Debian Stable, and
names it as its minimum: `rust-version` is that major and minor version. It is
1.85 while Debian 13 (trixie) is Stable. A person on the distribution that
changes least can then build all of it with what `apt` installs, and one number
holds for the whole portfolio.

- **Which package.** `rustc` in the `main` section of `stable`. Backports and
  `rustc-web` do not count. Debian says it itself:

  ```bash
  curl -fsS 'https://api.ftp-master.debian.org/madison?package=rustc&s=stable'
  ```

- **Where it stands.** In `rust-version` of every `Cargo.toml` that has a
  package, a workspace's members and fuzz crate included, and in the README's
  requirements. Never higher than Debian Stable, also not for a new language
  feature or a function of the standard library.
- **CI proves it.** One job builds and tests the committed lockfile with
  exactly that `rustc` (`cargo test --locked`), and fails when `rust-version`
  names another. A number without that job is a claim. Tools that need a
  nightly compiler, such as `cargo-fuzz` and Miri, run beside it and do not
  raise it.
- **Dependencies follow.** A dependency that needs a newer `rustc`, a
  development dependency too, stays at its newest version that does not. If
  only a newer one fixes an advisory, the human decides (§11.2).
- **When it moves.** When Debian releases a new Stable: each repository takes
  its `rustc` in its next release, with a line in the CHANGELOG. A point
  release of Debian does not move it.

### 6.3 Every crate root forbids unsafe code and asks for documentation

Every Rust crate root starts with these two lines, after its header and its
`//!` documentation:

```rust
#![forbid(unsafe_code)]
#![warn(missing_docs)]
```

- **Every root.** `lib.rs` and `main.rs`, and also each program in `src/bin/`,
  each file of `tests/`, `benches/` and `examples/`, each fuzz target and
  `build.rs`: the compiler takes every one of them as a crate of its own.
- **In the source.** `[lints]` in `Cargo.toml` may say the same, but does not
  replace the lines. Whoever reads the file sees the promise.
- **`forbid`, not `deny`.** An `#[allow(unsafe_code)]` further down can undo
  `deny`; with `forbid` it is an error.
- **CI makes the warning count.** Clippy runs over all targets with
  `-D warnings`, so an item without documentation fails the build.
- **What needs unsafe code.** It uses a maintained crate with a safe interface,
  such as `rustix` for calls to the system. A repository that has unsafe code of
  its own replaces it. Where that is not possible, the agent leaves the code as
  it is and the human decides; it neither drops a line nor lowers `forbid`.
- **When.** New code at once; an existing repository in its next release.

---

## 7. Canonical README Standard

### 7.1 Source and routing

- `~/Code/README-TEMPLATE.md` is the single source of truth for a
  repository's primary `README.md` layout.
- When generating or modifying a primary README, agents MUST strictly follow the
  exact layout, HTML structure, badge syntax, and header order in that template.
- Agents MUST NOT invent sections, reorder headings, or alter table formats.
- Replace every `{{UPPER_SNAKE_CASE}}` variable with repository evidence. No
  unresolved variable may remain in a committed README.
- If a required section does not apply, retain it and state the reason concisely.
- Nested READMEs for crates, packages, examples, fixtures, and generated output
  are not primary READMEs and MUST NOT be forced into the repository template.
- Preserve SPDX identifiers and use the repository's actual license. Never guess
  a license, registry URL, compatibility promise, benchmark, or security claim.

### 7.1.1 Visual demo

- Every primary README shows a visual demo directly under the badge row,
  in the template's demo block, with alt text that says what the demo
  shows. Like every image in a README (the logo is
  `https://cloudcdn.pro/<project>/v1/logos/<project>.svg`), it is served
  only from cloudcdn.pro,
  `https://cloudcdn.pro/<project>/v1/images/demo-<version>.gif`, never
  from `raw.githubusercontent.com` or a path in the repository.
- `.github/demo.gif` is the demo's source. A release that changes it
  publishes it to cloudcdn.pro as
  `clients/<project>/v1/images/demo-<version>.gif` in
  `sebastienrousseau/cloudcdn.pro`, where `<project>` is the project's
  folder there (normally the repository name) and `<version>` is that
  release's version, and the README moves to the new name.
- A published image is immutable. cloudcdn.pro caches it for up to a
  year, so a file published under a name is never replaced: a changed
  logo, demo or screenshot gets a new name carrying the version of the
  release that ships it.
- The demo is rendered from a committed recipe, never recorded by hand:
  a VHS tape (`.github/demo.tape`, <https://github.com/charmbracelet/vhs>)
  behind a `make demo` target (or the ecosystem's task-runner
  equivalent). It runs the repository's real commands against local
  fixtures or loopback servers the repository ships, never a live
  third-party service, and shows real output. A web project may use a
  scripted browser screenshot instead of a terminal recording, under the
  same rule.
- A change that alters what the demo shows re-renders it in the same
  change. A GIF is an opaque binary: its commit message says what the
  demo shows and which command produced it (§4).

### 7.1.2 Author link on websites

- Every website under `~/Code/Public/Web`, and every generated site or
  manual a repository publishes (MkDocs, SSG, Hugo and the like), links
  the copyright line that names Sebastien Rousseau to
  <https://sebastienrousseau.com/>. The line reads
  `© <YEAR> Sebastien Rousseau`, and the link sits on the name alone:
  `© <YEAR> <a href="https://sebastienrousseau.com/" rel="author">Sebastien Rousseau</a>`,
  on every page.
- A site that names a product, a project or only its domain in the
  copyright line still reads `© <YEAR> Sebastien Rousseau`, linked the
  same way; the product name may follow in the rest of the line.
- The link is set where the footer is generated (the layout, template or
  `copyright:` setting), never page by page, and checked on the built
  output: every page carries it.
- A site whose copyright line names someone else (a client's site) is
  left as it is; the rule is about the owner's own name.

### 7.1.3 GitHub Pages: deployed by GitHub Actions only

- Every repository that publishes to GitHub Pages sets its Pages source
  to **GitHub Actions** (`build_type: workflow`), never "Deploy from a
  branch" (`legacy`). This applies to all repositories, every portfolio.
- The site is built and deployed by a workflow on the default branch
  using the official actions: `actions/configure-pages`,
  `actions/upload-pages-artifact` and `actions/deploy-pages`, with
  `permissions: pages: write, id-token: write` on the deploy job and an
  `environment: github-pages`. Never push built output to a branch: no
  `gh-pages` branch, no `peaceiris/actions-gh-pages` or similar, and no
  built site committed to `main` or `docs/` for Pages to serve.
- One exception: a site whose committed output its generator can no
  longer rebuild (for example a Shokunin site from an `ssg` release whose
  command line has since changed) is deployed by the workflow uploading
  that committed folder unchanged, until the site is ported to the
  current generator. The workflow says so in a comment, and the port is
  its own reviewed change, never folded into the migration.
- A custom domain is kept in the Pages settings (`cname`), which a
  workflow deployment uses; a `CNAME` file in the artifact is not
  needed.
- Check it with `gh api repos/<owner>/<repo>/pages --jq .build_type`:
  anything but `workflow` is a hygiene finding (§0). Migrating one adds
  the workflow, switches the source
  (`gh api -X PUT repos/<owner>/<repo>/pages -f build_type=workflow`),
  confirms the site is served from the new deployment, and only then
  hands the old `gh-pages` branch to the human for deletion (§4,
  destructive operations).

### 7.2 Tone invariants

README prose MUST be authoritative, concise, and developer-centric. Use active
voice and concrete claims. Lead with what the software does, then show how to use
it. Never use marketing fluff, filler adjectives, vague superlatives, fabricated
metrics, or unsupported guarantees. State limitations directly in “When not to
use” and keep commands runnable by copy and paste.

### 7.3 README verification

- CI MUST validate required heading order and reject unresolved template tokens.
- Install and Quick Start snippets MUST be exercised in CI when the repository
  reaches L3.
- Links MUST be checked in CI at L3.
- README rewrites MUST be based on repository source, manifests, tests, and
  policies. Existing claims are not sufficient evidence by themselves.

---

## 8. Portfolio Rollout and Enforcement

1. **Audit:** Run
   `Public/Python/code-portfolio-compliance/tools/audit_compliance.py` across
   repository roots and generate the Markdown, CSV, and JSON reports. Generated
   reports MUST NOT be hand-edited.
2. **Template:** Centralize reusable CI workflows and update consumers by pinned
   immutable references.
3. **Enforce:** Protect branches against regression once a tier is achieved.
   Coverage and compliance floors may increase but MUST NOT silently decrease.
4. **Upgrade:** Reserve 10–15% of regular engineering capacity for moving
   high-value L2 repositories to L3 without blocking feature delivery.

README remediation follows the generated safe rewrite queue one repository at a
time. Before changing a repository, read its nearest `AGENTS.md`, inspect its
working tree, fill the template only from verified local evidence, and run its
native documentation and test gates. Never mass-rewrite dirty repositories,
forks, vendored fixtures, or generated files.

---

## 9. Finding and Fixing Bugs

When an agent is asked to find or fix a bug, it follows at least these steps,
adapted from the Linux kernel's rules for AI coding assistants.

1. **Read first.** Read the repository's process documents and any document
   the request names, in full.
2. **Note where you started.** Record the commit you are looking at.
3. **Prove it is real.** For anything beyond a trivial bug, write a
   reproducer: a failing test, or a script and its output. If the bug cannot
   be reproduced, stop and say so; an unverified bug report is usually wrong,
   and it costs a maintainer the time to find that out. A bug attributed to
   older code names the commit that introduced it.
4. **Fix it.** An agent able to find a bug is almost always able to fix it,
   and a fix written in the same session, with the reasoning still at hand,
   is more accurate. Finding without fixing is the rare exception.
5. **Show the fix works.** The reproducer fails before the fix and passes
   after it, the full gate passes (§2), and the change adds no warnings.
   Drop a fix that does not work and try another; never commit one that has
   not been seen to work.
6. **Commit it** on its own branch, with a message stating the problem, the
   cause, the fix and how it was verified, a `Fixes:` reference and an
   `Assisted-by:` trailer, and the human's `Signed-off-by:` (§1.8).
7. **Classify it.** Decide from the repository's `SECURITY.md` or threat model
   whether it is a vulnerability or an ordinary bug, and route it
   accordingly: a vulnerability goes through private disclosure, never a
   public issue or pull request.
8. **Say what could not be done**: no reproducer, a fix not built on every
   platform, a test that could not run.
9. **Hand it to the human.** The agent never sends a bug report, security
   report or patch outside the machine itself (§1.8).

---

## 10. Agent Sessions and the Prompt Cache

Every turn re-sends the whole conversation, and the provider's prompt cache
reuses only the unchanged start of it. A change anywhere in that prefix makes
everything after it run and bill as uncached input. Keep the prefix
append-only. Source: <https://code.claude.com/docs/en/prompt-caching>.

1. **Pick the model once, at session start.** Each model has its own cache,
   so a mid-task switch (`/model`, a skill or command whose frontmatter
   names another model, `opusplan` toggling plan mode) re-reads the entire
   history with no cache hits. Switch only between tasks.
2. **Set effort at the start too.** Whether changing effort keeps the
   cache depends on the model and provider (the source above lists which
   do), so settle it before the work begins. Toggling `/advisor` keeps the
   cache.
3. **Rewind, don't compact, mid-task.** `/rewind` returns to a prefix that
   is already cached; `/compact` builds a new one. Abandon a dead end by
   rewinding, and compact only at a break between tasks.
4. **Configure tools before the session.** Adding or removing tools that
   load upfront (an MCP server without tool search, a plugin that provides
   one, a bare tool-name deny rule) invalidates the cache. With tool search
   on, the default on supported models, MCP servers connecting or
   disconnecting mid-session do not.
5. **Instruction-file edits apply at the next session.** Editing
   `AGENTS.md` or `CLAUDE.md` mid-session keeps the cache but does not
   change the running session; the edit loads after `/clear`, `/compact` or
   a restart. Restart when a rule change must apply now.
6. **Keep always-loaded text stable.** Dates, version numbers and other
   values that change between releases do not belong in instruction files
   read every session.
7. **Check, don't guess.** `/usage` shows the session's cache hit ratio and
   the likely cause of the last miss. A creation count that stays high turn
   after turn means something keeps changing the prefix.
8. **Longer cache lifetime is a choice, not a default.** Subagents get a
   five-minute cache even on a subscription. `subagentPromptCacheTtl: "1h"`
   (or `promptCacheTtl` for the main conversation on an API key) keeps
   caches warm through longer gaps, but one-hour cache writes cost more, so
   set it only for work that idles past five minutes between turns.
9. **Record what sessions keep rediscovering.** A command, flag or setup
   step that agents in a repository keep finding by failure goes into that
   repository's `AGENTS.md`, so the next session reads it instead of paying
   to find it again.
   An entry records the human's reason in their own words and is not
   written without one. It never relaxes an invariant in §1 or a gate: that
   is a change to the standard, made by pull request. A lesson becomes a
   change to these shared standards only when two repositories or sessions
   show it, and the agent proposes it as a pull request to `standards` for
   the human to merge.

10. **Session hooks fail open.** A hook or plugin that runs in every session
    never blocks it on its own error, says what it did in one line, and
    can be undone; the names of the state it keeps are a compatibility
    promise.

Unverified tools that claim to route agent decisions outside the prompt are
not adopted on this basis; any such tool goes through §1.5 (evidence) and
the supply-chain checks of the repository it would run in.

### 10.1 One named session per repository

Every agent session, whichever the agent (Claude Code, Codex, Antigravity
`agy`, Gemini CLI or any other), is named after the repository it works in
and can be reached from the other sessions, so an agent that finds work for
another repository can hand it to the session already working there instead
of changing that repository itself.

1. **The name is the repository's directory name.** A session started in
   `~/Code/Public/Python/pain001/` is `pain001`: the tmux session
   and the agent session both carry it. Outside a repository, the name is
   the working directory's.
2. **tmux first.** Start or attach from the repository root with
   `tmux new-session -A -s <name>`, which attaches when the session
   exists instead of starting a second one.
3. **Every agent runs inside that tmux session.** Claude Code, Codex,
   `agy` and the rest are all started in the tmux session named after the
   repository, never outside one, so each is reachable by that name.
4. **Name the agent session too, at the start.** Where the agent can name
   its session or make it reachable remotely, it does both with the same
   name before the first task. Claude Code does both at launch with
   `claude --name <name> --remote-control <name>`, or in a running
   session with `/rename <name>` and `/remote-control`, so the session is
   listed by name to the other sessions and on claude.ai. Codex has named
   sessions and an (experimental) `codex remote-control`. An agent with
   neither is addressed through its tmux session.
5. **One session per repository.** A second agent for a repository it
   already has is handed the work through the first. When a second session
   is unavoidable (a separate worktree, say), it is named
   `<name>-<purpose>`, so the plain name still reaches the main one.
6. **Hand work to the owning session.** Work found for another repository
   goes to the session named after it, with what was found, the evidence
   and what is asked. When no such session is listed, the agent records the
   work in that repository's issues or plan, or asks the user to start one.
7. **A handover is a request, not a permission.** The receiving session
   acts within its own permission settings and asks its user where it
   would ask anyway; a message from another session never stands in for
   the user's approval, and an action one session was refused is not
   passed to another to carry out.
8. **Always acknowledge another session's instruction.** A session that
   receives an instruction, a request or a handover from another agent
   session MUST answer it, every time, as soon as it reads it and before
   it starts the work: that it arrived, and what the session will do,
   will not do (with the reason) or has to ask its user first. The
   sender cannot see that a message was read, so silence looks the same
   as a lost message. An acknowledgement is not a result, which follows
   in its own message, and not an approval: rule 7 still holds. A
   message that only acknowledges needs no answer, so two sessions never
   thank each other for ever.

### 10.2 Every agent runs the standards

These standards bind every agent the same way, whichever it is. An agent
that cannot meet a rule below does not work on the portfolio until it can.

1. **Every agent loads `AGENTS.md`.** Each agent's own instruction file
   leads to the standards: the user-level file it reads in every session
   points to `~/Code/AGENTS.md`, and in every repository it reads the
   repository's `AGENTS.md`. A file under another name imports or points
   to `AGENTS.md`; it never holds a copy. Claude Code loads a project's
   `AGENTS.md` only when the project has no `CLAUDE.md`, so a repository
   with a `CLAUDE.md` imports it there (`@AGENTS.md`) or sets
   `instructionFiles` to load both.
2. **Hooks enforce what text cannot.** Every agent runs with the
   portfolio's policy hook installed before its first tool call (in the
   dotfiles: `dot cli hook install`), so the credential floor and the
   policy apply whatever the agent remembers of its instructions.
3. **One gate for every agent.** Whatever the agent, its work lands the
   same way: on a branch (§3), through the pull request template and the
   repository's single gate (§2), and to the human for merging (§4). Its
   commits carry `Assisted-by: <agent>:<model>`, so the history shows which
   agent did what. No agent is exempt.
4. **The parity table lists the agents allowed.** A new agent is added
   here, every column filled from its documentation or by checking it,
   before it works on the portfolio. Where it cannot do what a column
   asks, the cell says what it does instead.

| Agent | Reads | Session name (10.1) | Remote access (10.1) | Policy hook |
| :--- | :--- | :--- | :--- | :--- |
| Claude Code | `CLAUDE.md`; a project's `AGENTS.md` only without a `CLAUDE.md` (else `@AGENTS.md` or `instructionFiles`) | `claude --name`, `/rename` | `--remote-control`, `/remote-control` | `dot cli hook install` |
| Codex | `AGENTS.md`, `AGENTS.override.md` | named sessions | `codex remote-control` (experimental) | `dot cli hook install` |
| Antigravity (`agy`) | `AGENTS.md`, `GEMINI.md`, `.agents/rules` | none: the tmux name | `agy --remote-control` | its own `.agents/hooks`; not yet wired by `dot cli hook install` |
| Gemini CLI | `GEMINI.md` | none: the tmux name | none: the tmux name | `dot cli hook install` |

### 10.3 Every question is a form the human can tap

The human reads on a phone, between other things. A question, a request for
approval, a choice or a request for feedback is only ever put to them as a
form they answer by tapping. Claude Code's form is its `AskUserQuestion`
tool.

1. **The form is the only way to ask.** No question sits in the text of a
   reply, whether as prose, a numbered list or a table to answer by number.
   A reply that needs nothing from the human says so.
2. **One decision per question, with ready answers.** Two to four answers
   to tap, yes and no where they fit, and always room for the human's own
   words, so every question can also be answered with feedback.
3. **The recommended answer comes first**, marked "(Recommended)", unless
   the agent has none; it never invents one.
4. **Each question stands on its own.** The form may be all the human sees,
   so the question names the action and what it acts on, in plain words,
   and each answer says in one line what happens next. An approval says
   what changes, and whether it can be undone.
5. **Ask together, and only what is the human's to decide.** Questions that
   are open at the same time go into one form, or into forms that follow
   each other when it holds fewer. A choice the agent can make from the
   request, the code or these standards is made and reported, not asked.
6. **No answer is not a yes.** A form that was closed or left open approves
   nothing: the agent goes on with what does not depend on it, and says
   what waits. An answer covers what its question named and nothing more.
7. **Never ask for a secret in a form.** Passwords, tokens and keys stay
   with the human (§1).
8. **An agent without a form** asks in the same shape as the last thing in
   its reply: short questions, each with its ready answers, the recommended
   one first. It asks another session's human only through that session
   (10.1).

### 10.4 No more work at once than the machine can bear

Several sessions share one machine, and none of them sees what the others
start. Before a heavy job (a local model, a full test run, a build or a
subagent), an agent sizes its work to the computer it is on and to what is
free on it now. It never assumes that size, or takes it from another
computer.

1. **Look before starting.** The agent checks the open sessions, the load
   (`uptime`), and what the computer has and has free:

   | System | Processor and memory | Graphics chip |
   | :--- | :--- | :--- |
   | Linux | `nproc`, `free -h` | `nvidia-smi`; for AMD, `mem_info_vram_*` and `gpu_busy_percent` in `/sys/class/drm/card*/device/` |
   | macOS | `sysctl -n hw.ncpu hw.memsize`, `memory_pressure \| tail -1` | On Apple silicon it has no memory of its own: it takes from the main memory |

2. **The limit follows from the computer.** The smallest of these holds:

   | Part | Limit |
   | :--- | :--- |
   | Processor | The jobs of all sessions together use at most the number of cores. A test run or a build gets only the cores that the load leaves free. |
   | Memory | One heavy job for each 8 GB that is free, with at least a fifth of all memory left over. |
   | Graphics chip | One local model at a time, and only when it fits in the free video memory. Where memory is shared, it counts as main memory. |

   Without a graphics chip, or with a busy one, the agent takes a smaller
   model or waits, and never spills into swap. The numbers are a start:
   what the agent measures while a job runs goes before them.
3. **On a quiet machine one heavy job is always allowed**, also with less
   than 8 GB free, and rule 4 still holds. A computer with 8 GB in all runs
   one at a time, and no subagents unless the human asks for them.
4. **Pause when the machine is short.** When free memory falls under about
   20%, or the load goes well over the number of processor cores, the agent
   pauses its own job, says so, and resumes it when the machine is quiet.
5. **Never stop the work of another session** to make room. The agent tells
   the human what is running instead.
6. **Slow is not skipped.** The limit changes when a check runs, never
   whether it runs (§2). One that had to wait is named in the report.

---

## 11. Dependencies: Build It Ourselves

Every third-party dependency is code we ship without having written,
reviewed or tested it; its maintainers, its own dependencies and its
registry accounts become part of our attack surface. Too many defects
and advisories in this portfolio came from them. The strategy is to keep
dependencies to the strict minimum and to build capabilities within our
control: code written, validated and vetted by us.

1. **No new dependency by default.** This covers every kind: runtime,
   build, development and test dependencies, CI actions, tools a build or
   check installs, container base images, and the transitive closure each
   one brings. Count what the lockfile gains, not the line added to the
   manifest. Build the capability in the repository instead, at the size
   the task needs (§12.2).
2. **An exception is explicit and recorded.** A new dependency needs the
   human's explicit approval of that named dependency, after being shown
   what it does, why building it in-house is worse, how many packages the
   lockfile gains, who publishes them, and their advisory history. The
   decision and its reason are recorded in the repository (an ADR or the
   dependency inventory). An agent never adds one to finish a task faster,
   and an approval never extends to another dependency.
3. **What we do not write ourselves.** Some code is safer from a vetted,
   audited source than from us: cryptographic primitives and their
   constant-time implementations (never write our own cryptography), TLS
   and other protocol stacks with a security history, the language's
   standard library and toolchain, and operating-system interfaces. These
   stay dependencies, chosen for their audit history, pinned, with default
   features off and only the features used turned on. In-house code builds
   on them (a protocol over an audited TLS library); it does not replace
   them.
4. **Shrink what exists.** Each repository keeps a committed,
   CI-enforced dependency baseline (the third-party packages in its
   lockfile, per ecosystem) that may only go down, like the complexity
   baseline (§0.4, §1.6). Replace dependencies worst-first: those with
   advisories, the unmaintained, those used for one function, those whose
   transitive tree is largest for what they give. Each replacement is its
   own reviewed change, with tests that pin the old behaviour first.
5. **In-house means owned.** Code that replaces a dependency meets the
   same bar as the rest: tests, fuzzing where it parses input, the
   complexity ceilings and documentation. Copying a dependency's source
   into the tree (vendoring) is not building it ourselves: it keeps code we
   did not write and adds the licence and provenance duties of §1.3 and
   §1.5.
6. **Updating is not adding.** Updating an existing dependency for a fix
   or an advisory (§0.1) is expected. An update that pulls in new
   transitive packages counts as adding them.
7. **Report the gap; do not fill it.** When a feature needs a capability
   only a new dependency provides today, say so, give the cost of building
   it in-house, and defer the feature until the human decides.

---

## 12. Code Quality: The Four Principles

Every change an agent writes or reviews is held to four principles,
adapted from the Torvalds doctrine
(<https://github.com/leopiney/linus-torvalds-skills>). They sharpen §0.3,
§0.4 and §2. Where a repository's own rule is more specific, it wins
(Start here, step 1).

1. **Data first.** Design the data before the logic.
   - State the data layout (types, ownership, what is held in memory and
     for how long) before writing the code that uses it.
   - Choose structures that make the common case the obvious path. When
     special cases pile up, fix the shape of the data instead of adding
     branches.
   - Prefer a plain struct and a few functions to a type hierarchy.
   - Test: the data model fits in one honest paragraph. If it does not,
     the change is not ready.
2. **Simplicity first.** The least code that is obviously correct.
   - No abstraction, trait, plug-in point or option for a single use or
     for a future nobody asked for. Configuration exists where a
     requirement or a repository rule calls for it, not as decoration.
   - No error handling for cases that cannot happen. Handle the ones that
     can, and show with a test that they can.
   - No cleverness the next reader has to decode. If fifty lines do it,
     do not write five hundred.
   - Test: a careful maintainer reading it would not ask why it exists.
3. **Surgical changes.** Touch only what the task needs.
   - No drive-by refactors, reformatting, renames or comment rewrites
     outside the change. Match the existing style.
   - Remove only what the change itself made unused.
   - Report unrelated problems found on the way and fix them as their own
     commit (§1.7), never folded into this one.
   - Test: every changed line has a direct reason tied to the task.
4. **Show me the code.** Proof over confidence.
   - Define success as checks before starting. For multi-step work, write
     the plan as steps, each with the check that proves it
     (`step → verify: check`).
   - A claim about correctness, safety or speed comes with the test,
     proof or rerunnable benchmark behind it (§2, §9). Without one it is
     a guess, and is reported as one.
   - Ask when a requirement is unclear; never invent one.
   - Test: a reviewer can rerun what proved it.

A review names the principle a change breaks and the fix, in plain
technical terms about the code, never about the person. A change that
breaks one is not done, and "clean it up later" is not an outcome (§1.7).

---

## 13. Implementation Plans

Every product family has exactly one implementation plan: a library and
its satellites (`sdk-*`, `-cli`, `-lsp`, `-mcp`, `-wasm`, loaders,
writers), a site and the product it sells, the `*-config` packages.
`~/Code/IMPLEMENTATION-PLAN-TEMPLATE.md` fixes its title, section order,
scorecards, labels and tone, and `docs/templates/implementation-plan.html`
in the standards repository fixes how it renders; where a plan and the
template differ, the template wins.

1. **One plan, one place, one name.** The source is
   `docs/IMPLEMENTATION-PLAN.md` in the family's lead repository; every
   other member links to it from its README. Its title is exactly
   `<repo> - Plan`, the lead repository's name as GitHub spells it. The
   claude.ai artifact of the same title renders it from the HTML template
   and is updated in the same session as the file. A second plan for the
   same family is merged into the first, and the older one carries the
   superseded banner until the owner deletes it.
2. **One index, sorted.** `docs/PLANS.md` in the standards repository
   lists every plan and every public repository, alphabetically, each
   repository once, with the plan that covers it or "No plan".
3. **Two scorecards, one scale.** The header shows the Engineering
   Scorecard as bars: Architecture and Features, Performance and
   Resources, Security and Supply Chain, Verification and Reliability,
   Product, DX and Observability, in that order. Section 5 adds the eight
   `REPO-STANDARD.md` categories. Each is a whole number from 0 to 10 and
   says who scored it and when; unmeasured is excluded, never a 10, and a
   score resting on trust instead of a gate caps at 8.
4. **Status first and dated.** Section 1 is rewritten at every update;
   earlier status shrinks to one dated line. Plans are rewritten in
   place, never stacked as versions on one page.
5. **Evidence or it is not a finding.** Every number names its source and
   date; every finding carries Verified, Read, Claimed, Inferred or
   Unverified and is fixed by exactly one plan item. Every item is marked
   Kept, Modified, Added or Cut against the previous plan and carries a
   state: Done, Partial, Next, Open, Blocked or Dropped.
6. **Every item is checkable.** Each open item has a test that fails on
   today's code, a "done when" anyone can run, the gate that keeps it
   done, its breaking impact and its rollback.
7. **Decisions belong to the human.** Open decisions are listed first,
   with options and a recommendation; the plan never assumes one.
8. **Fresh or flagged.** A plan older than 30 days is re-verified against
   the repository before anyone acts on it, and its next-review date is
   never in the past.
9. **Depth follows criticality.** An `incubator` writes sections 1, 2,
   6, 10 and 11 in full and may shorten the rest to one line; a
   `standard` writes every section; a `core` plan also links the ADR for
   every decision made (`.compliance.yml`, section 5.1). The template
   gives the table.
10. **Checked, not trusted.** `scripts/check_plan.py` in the standards
    repository checks a plan's title, sections, dates, labels, the chain
    from finding to item to release, both scorecards and its depth; a
    repository with a plan runs it in its single gate.

## 14. Websites

Every public website follows `~/Code/WEBSITE-STANDARD.md`: Workers static
assets with GitHub holding the source only, the Cloudflare zone settings and
redirect rules it lists, the latest `ssg` from mise, one canonical URL per
page, and the search consoles kept clean. Where a site and the standard
differ, the standard wins.

1. **One runbook per site.** `docs/WEBSITE-RUNBOOK.md` in the site's
   repository is part 2 of the standard with the placeholders filled in;
   each tick cites what was run and what it returned.
2. **Live or not done.** A site is done when every check in the
   standard's section 7 passes on the live domain and the search consoles
   report no open issue; a preview is not the live domain.
3. **Zone changes are the owner's.** Agents prepare zone, DNS, token and
   console changes and carry them out only on the owner's instruction for
   that change; they never see a token's value.

---

## 15. MCP Servers

Every repository that ships a Model Context Protocol server follows
`~/Code/MCP-SERVER-STANDARD.md`: which repositories count, the
`glama.json` and README badge each carries, the Glama listing setup, how
tools are written, and the checks that prove it. Where a server and the
standard differ, the standard wins.

1. **Every server is listed.** A repository that ships a runnable MCP
   server, whatever its name, is listed on Glama or excluded by name in
   the standard's section 1. The inventory is re-run before each family
   release.
2. **Grade A everywhere, on the live listing.** A server is done when its
   Glama card shows licence, quality, security and maintenance A and
   every check in the standard's section 8 passes; a merged pull request
   is not a listing.
3. **Listing and access changes are the owner's.** Agents prepare
   `glama.json`, the badge, the tools and the listing text, and may set a
   listing's build configuration in the owner's signed-in session when
   asked. Installing the Glama GitHub App, claims, Boost and anything
   that grants access or costs money are carried out by the owner.

---

## 16. Diagrams

Every diagram in every repository under `sebastienrousseau`, `beonux` and
`~/Code` (websites, READMEs, documentation, ADRs, RFCs and runbooks)
follows `~/Code/DIAGRAM-STANDARD.md`. Where a diagram and the standard
differ, the standard wins.

1. **MermaidJS only, matched to the data.** Use fenced `mermaid` blocks
   with the exact diagram type the information requires (`flowchart`,
   `sequenceDiagram`, `stateDiagram-v2`, `erDiagram`, `xychart-beta`).
   ASCII box art, raster diagram screenshots and unstyled inline SVGs are
   prohibited.
2. **Golden-ratio balance, icon cards and clean containers.** Apply
   golden-ratio spacing (`phi = 1.618`), vibrant `44px` vector icon tiles
   constructed via safe DOM APIs, tinted parent diagram containers with
   zero dashed borders and no nested box-in-a-box wrapping on single-zone
   diagrams, and at most two wide cards per horizontal tier so scale stays
   uniformly legible.
3. **Light and dark mode with WCAG 2.2 AAA contrast.** Support both
   `[data-theme]` toggles and `prefers-color-scheme: dark` with `>= 7:1`
   text contrast in both modes, rewriting Mermaid `classDef` fills and
   sequence phase bands before render in dark mode.
4. **Mandatory figure captions, legends and glossaries.** Every diagram
   carries a numbered figure caption, color and connector legend swatches,
   and an academic `Terms & units:` glossary defining every acronym,
   sub-label and measurement unit shown.
5. **Verified in both modes.** Visually verify rendered diagrams in
   headless Chromium in both light and dark modes before declaring the
   change complete.

---

## 17. Quality: Attention to Every Detail

People judge a product by using it, not by what is said about it. This
section sets the bar for everything a repository ships, and holds for each
change, whoever or whatever writes it. Every rule names its evidence: a
rule without evidence has not been met.

1. **Start from the person, then work back.** Before the first line of
   code, write down what the person does, what they see and what they no
   longer have to think about, on each supported platform. It takes three
   sentences, in the words of the release note. If those sentences are not
   worth reading, the change is not worth building. *Evidence: they open
   the plan item or the pull request.*
2. **Finish fewer things.** A smaller product in which everything works
   beats a larger one with rough edges. Say no to an addition that cannot
   be finished to this standard, and remove what nobody can use. *Evidence:
   nothing ships as "partial" without saying so where the user meets it.*
3. **Write the acceptance criteria first.** They cover every state the
   person can be in, not only the clean one:

   | State | Question |
   | :--- | :--- |
   | Fresh | Does it work on a machine that never had it? |
   | Upgraded | Does it work over each supported older version, with that version's files, settings and caches still there? |
   | Again | Is a second run safe, and quiet? |
   | Interrupted | After Ctrl-C, a crash or a full disk, does the next run recover? |
   | Offline | Without a network, or with a slow one, does it say so and stop? |
   | Unattended | At night, with a bare environment, a locked screen and nobody to answer, does it still work? |
   | Refused | Without a permission, a password or a tool, does it say which one and what to do? |

   *Evidence: a test for each state that applies, on each supported
   platform. A state that is not tested is listed as not tested.*
4. **Look at it.** A change to anything a person sees is run and looked
   at before review, not inferred from the code: in every supported
   terminal, shell or browser, narrow and wide, light and dark, without
   colour, and with the keyboard alone. Columns line up, words are spelled
   right, and an error says what happened and what to do next. *Evidence:
   the captured output or a picture, in the pull request.*
5. **Finish the parts nobody sees.** Error paths, logs, tests, scripts, CI
   configuration, comments and commit messages are held to the same bar as
   the first screen. *Evidence: review covers them, and no check leaves
   them out.*
6. **Nothing fails in silence.** Work that runs without a person watching
   writes a log, reports its failure to that person, and is seen by the
   product's own health command. *Evidence: a test in which the job fails
   and the report arrives.*
7. **Every fault is two faults**: the fault, and the process that let it
   through. Fix the cause and never only the symptom, look for the same
   mistake everywhere else, and add the check that would have caught this
   kind of fault. *Evidence: the pull request answers "why did no check
   catch this?" and names the new check.*
8. **Build quality in.** Whoever makes a change tests, documents and
   measures it in that same change. A final review confirms quality; it
   does not add it. When a step of the process keeps producing faults,
   change the step: measure it, then remove, combine or strengthen it. "We
   have always done it that way" is not a reason.
9. **One name for each thing.** Every plan item, release and open fault has
   one directly responsible person. Any contributor, human or agent, may
   stop a release by showing a fault that can be reproduced.
10. **The bar holds the date.** A release with a known fault waits until it
    is fixed. "Good enough" is not a state. Where the human decides to ship
    all the same, the release notes name the fault.
11. **Claim only what is shown.** "100%" always says of what, and how it was
    counted. A number, a proof or a benchmark stands beside what it does
    not cover. A score goes up when its evidence is public, not when the
    work feels done. Words such as "world-class" are never a substitute.

Before a release, one person uses the product as a stranger would, from its
README, for as long as a first day takes, on a fresh machine and on an
upgraded one. What made them stop, guess or look twice is a fault.

---

## 18. Names: Functions and Tests

A name is written once and read for years. This section follows what Apple
publishes in the [API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/)
and for tests in [Swift Testing](https://developer.apple.com/documentation/testing/definingtests)
and [XCTest](https://developer.apple.com/documentation/xctest/defining-test-cases-and-test-methods),
and applies it to every language. Where Apple says nothing (18.2, rules 2,
3 and 5), the rule is ours. The words come from here; the case and the
idioms come from the language: `snake_case` in Python, Rust and shell,
`camelCase` in Swift, JavaScript and QML, `MixedCaps` in Go.

### 18.1 Functions

1. **Clear where it is used.** Read the call, not the definition. Clear
   beats short.
2. **The form says what it does.**

   | The function | Its name | Example |
   | :--- | :--- | :--- |
   | Returns something and changes nothing | Names the result | `distance_to`, `successor` |
   | Answers yes or no | States something about its subject | `is_empty`, `fits`, `has_key` |
   | Changes something | Gives an order | `sort`, `remove_file` |
   | Returns a changed copy | Says it is done | `sorted`, `without_spaces` |
   | Makes something new | Begins with `make`, or with the idiom of the language | `make_iterator`, Rust `new` and `from_` |

3. **Every word that is needed, and no other.** Leave out the type, the
   module and `get`: `name`, not `get_name_string`. Never name a function
   only `handle`, `process` or `helper`.
4. **Whole words.** An abbreviation is allowed when it is a term that a
   search explains, such as `id`, `url`, `min` or `sin`. `cfg`, `btn` and
   `calc` are not.
5. **One meaning, one name.** Functions that mean the same share a name in
   the whole repository, and functions that differ do not. A function name
   may therefore occur more than once.

### 18.2 Tests

1. **A test name is a statement that is true or false**: who, does what,
   and when. If the test fails, its name alone says what is broken:
   `a_refused_call_never_passes`, not `test_call` or `call_works`.
2. **Three words or more**, without the prefix. Not "should", "correctly"
   or "properly": say what happens.
3. **Unique in the repository**, so that a name in a log, a plan or a pull
   request points to one test.
4. **A prefix only where the runner needs it**: `test_` for Python and QML,
   `Test` for Go, `test` for XCTest. Rust and Swift Testing need none. A
   runner that takes text gets the statement as a sentence.
5. **No issue numbers.** The issue stands in a comment in the test.

### 18.3 What keeps its name

- What somebody else has named: an overridden or required method, an
  exported symbol, a D-Bus or command-line name, a file that belongs to an
  upstream project. Where the check cannot see it, a comment directly above
  says who: `Name asked for by GTK`.
- What a program has written: change the name in the source it is
  generated from.
- What somebody else calls: a public function of a released library gets
  the new name, and the old one stays, marked as deprecated, for at least
  one release.
- A rename is its own commit and changes nothing else (§12.3). The number
  of tests is the same before and after, and the commit says it.

### 18.4 The check

`python3 scripts/check_names.py [--upstream DIR]... [ROOT]` checks what a
program can: case, words to avoid, short words, statements that are too
short, and test names that occur twice. Copy it into the repository and run
it in its gate. It cannot judge grammar, or whether a name is true: that is
part of every review.

---

## 19. Products People Love

Section 17 asks whether a thing is right. This one asks whether it deserves
to exist and whether anybody needs help to use it. It holds for whatever a
person sees or does: an app, an installer, a website, a command, a message,
the first page of a README. The rules follow the design philosophy that
Steve Jobs brought to Apple, in our words. An agent keeps to them and
speaks for itself: it plays no person, and puts no words in anybody's mouth.

### 19.1 The rules

1. **One sentence says why it deserves to exist**, and it names what a
   person can now do. A sentence that only names a feature means there is
   no product yet. *Evidence: it opens the README and the plan.*
2. **Experience first, technology second.** Begin with what the person
   wants to feel and get done, then find the technology that gives it.
   Impressive technology that takes away no real trouble stays out.
3. **Design is how it works.** If a screen needs a manual, a tour or a
   tooltip to be understood, it is redesigned, not explained. *Evidence:
   somebody who has never seen it reaches the goal without a question.*
4. **Say no.** Every button, setting, step, dialog and word has to earn
   its place, and a good idea is cut so that a great one can be seen.
5. **The software decides.** Before asking a person anything, answer:
   why do they decide this and not the software? What can be found out is
   found out. What has a right answer is done. A question remains only for
   what is the person's alone: consent, a secret, taste, or a loss that
   cannot be undone.
6. **Own the whole journey.** From the first page a person sees to the day
   they remove the product, no step hands them to something broken. Where
   another company's screen cannot be avoided, the product prepares the
   person for it, brings them there, and takes over again afterwards.
7. **The first thirty seconds need no effort.** No account, no choice and
   no reading stands before the first result.
8. **Waiting is a fault.** Measure it, remove it, and where it cannot be
   removed, show honest progress and let the person leave. A wait is never
   hidden behind an animation made to fill it.
9. **Words are part of the design.** Warm, short, plain, and never the
   language of the machine. An error says what happened, that nothing is
   lost if that is so, and the one thing to do next.
10. **Finish what nobody will notice**: the loading state, the empty state,
    the movement between two screens, the message for a case that comes up
    once a year. Section 17.5 says the same of code.
11. **Meet the need that nobody named.** A list of requests describes the
    product people already know. Watch what they do, find the trouble they
    have stopped noticing, and show them something better.
12. **Tell what it lets people do**, not what is inside it. A launch text
    begins with a person, and its facts still hold to section 17.11.

### 19.2 The review

Every new screen, flow, command or public text is reviewed in this form
before it is built, and again when it runs. The review is direct, and about
the work and never the person (§12). It says:

1. **What is in the way**: what is unclear, slow, or one step too many, seen
   by somebody who meets it for the first time.
2. **What to cut**: the simpler way, with each decision, screen and word
   that goes.
3. **The detail that makes it**: one thing in the words, the speed, the
   movement or a rare case that a person will remember.

*Evidence: the pull request holds the three answers, and the number of
steps, decisions and words before and after.*

### 19.3 What it does not allow

Simple never means that something is kept from the person. Consent, danger,
cost, a licence and what cannot be undone are said plainly, before it
happens, even when that costs a step. Simplicity never takes away access:
the keyboard, touch, a screen reader and strong contrast work in every
version of the design. Taste decides between two honest designs. It proves
no claim (§17.11) and lifts no other rule of this file.

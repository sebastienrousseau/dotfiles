# MCP Server Standard

<!--
MCP server standard and per-server checklist. Global rules: see
~/Code/AGENTS.md (section 15, "MCP servers"). Distilled from the
2026-12-04 audit of the 21 servers listed on Glama under
sebastienrousseau and the 9 repositories that shipped a server without a
listing.

Placeholders, filled once per server in its pull request or runbook:
  {{REPO}}      repository name (pain001-mcp)
  {{SLUG}}      Glama listing slug; equal to {{REPO}} unless Glama
                assigned another, and then recorded in glama.json's title
  {{BIN}}       the command an MCP client launches (pain001-mcp)
  {{VERSION}}   the release the listing describes

Rules baked into this shape:
  - A server is done when every check in section 8 passes on the live
    listing, not when the repository change merges.
  - Facts about Glama's scoring are labelled with how they were learned:
    "shown" (read on a Glama page), "observed" (measured on our servers)
    or "reported" (third-party, unconfirmed). Never upgrade a label
    without new evidence.
  - Never use the em dash character; use commas, colons or parentheses.
-->

One standard for every Model Context Protocol server in the portfolio:
which repositories count as one, the files each carries, how its Glama
listing is set up, how its tools are written, and how all of it is
checked. Glama is the directory most MCP users search, so its grades are
the public face of each server. Part 1 is the rule; part 2 is the
checklist ticked for each server.

---

## Part 1: The standard

### 1. What counts as an MCP server

- A repository counts when it ships a runnable MCP server: a binary, a
  package entry point or a subcommand (`stratos mcp serve`,
  `askiso-mcp`, `ssg-mcp`) that answers `initialize` and `tools/list`
  over stdio or HTTP. The name does not decide it: `oxml-mcp` and
  `static-site-generator` (crate `ssg-mcp`) both count.
- Not counted: SDKs and transport libraries (`passmcp-sdk-*`,
  `mcp-serve`), clients and diagnostics (`passmcp`),
  gateways and connectors that relay other servers (`tunnelward`, and
  `euxis` until its gateway is shown to answer `tools/list`),
  language servers over MCP artefacts (`passmcp-lsp`), and repositories
  that vendor another repository's server (`wiserone/cloudcdn`), and
  workstation tooling whose server only audits the local machine
  (`dotfiles`, `dot mcp serve`).
- One listing per tool surface. A core library whose in-tree server is a
  subset of its companion server (`pain001 mcp` beside `pain001-mcp`) is
  listed once, as the companion; the core's README points to it.
- The inventory is re-run before each family release:

  ```sh
  grep -rlIE 'FastMCP|McpServer|@modelcontextprotocol/sdk|rmcp::|"tools/list"|serverInfo' \
    --include='*.py' --include='*.go' --include='*.rs' --include='*.js' \
    --include='*.mjs' --include='*.ts' --exclude-dir=node_modules \
    --exclude-dir=target --exclude-dir=.git ~/Code/Public
  ```

  Every hit is either listed on Glama or excluded above by name.

### 2. Repository files

Every MCP server repository carries, on its default branch:

- **`glama.json`** at the root. Glama reads `$schema` and `maintainers`
  (shown: the Discovery score row "Has valid glama.json"); the rest is
  our own shape, kept identical across servers so one script can audit
  them:

  ```json
  {
    "$schema": "https://glama.ai/api/mcp/v1/schemas/glama.json",
    "maintainers": ["sebastienrousseau"],
    "title": "{{REPO}}: <what it does, with the standards it speaks>",
    "display_name": "<Name> MCP",
    "description": "<what, for whom, the tool count, transports, assurance>",
    "version": "{{VERSION}}",
    "repository": "https://github.com/sebastienrousseau/{{REPO}}",
    "homepage": "<product site, else the repository>",
    "license": "<SPDX expression from the repository>",
    "language": "Python | Rust | Go | JavaScript | TypeScript",
    "runtime": "python | cargo | docker | node",
    "categories": ["<one to three Glama categories>"],
    "tags": ["<search terms users type>"],
    "mcpServers": { "<short name>": { "command": "{{BIN}}" } },
    "installation": { "<pip|cargo|go|npm|docker>": "<one command>" }
  }
  ```

  `version` moves with every release, in the same commit as the
  manifest. A change to `glama.json` is picked up only after the claim is
  re-run on Glama (section 3).
- **README badge**, the last badge in the README template's badge row
  (`{{GLAMA_SLUG}}` in `README-TEMPLATE.md` is `sebastienrousseau/{{SLUG}}`;
  where a repository renders its README from its own template, the badge
  goes there), pointing at the listing's real slug (a wrong slug renders "This MCP server is not listed on Glama"):

  ```html
  <a href="https://glama.ai/mcp/servers/sebastienrousseau/{{SLUG}}"><img src="https://glama.ai/mcp/servers/sebastienrousseau/{{SLUG}}/badges/score.svg" alt="Glama MCP server score" height="28" /></a>
  ```

- **The maintenance signals Glama reads** (shown: the "Maintenance" rows
  of the Discovery score page): `.github/dependabot.yml`, code scanning
  (a CodeQL workflow or CodeQL default setup; Scorecard alone does not
  count), a CI workflow that runs on every push to the default branch so
  its head commit has check runs, and a `LICENSE` that GitHub's licence
  detection recognises.
- **A server that starts without secrets.** Glama builds the server and
  calls `tools/list` to score it; a server that refuses to start without
  a credential or a data path cannot be scored. Missing configuration is
  reported per request, never at start-up (`agtmls-mcp` without
  `AGTMLS_HOME` is the model).

### 3. The Glama listing

Set once per server in the listing's **Admin** tabs, by the owner's
signed-in session:

- **Install the Glama AI GitHub App** (`https://github.com/apps/glama-ai`,
  read-only: contents, metadata, Dependabot alerts, security events,
  repository advisories) on every MCP server repository. Signing in to
  Glama with GitHub only authorises the OAuth app; without the installed
  app, GitHub-sourced maintenance rows read "data unavailable" (observed
  on all 21 servers on 2026-12-04 with Dependabot, CodeQL and CI running
  on GitHub). Installing the app and pressing "Sync Server" turned every
  row of `pain001-mcp` to passing and its maintenance grade from B to A
  the same day (observed). The public card lags the Admin page. The app
  is installed for all repositories, so a new server needs no step here.
  Installing an app grants access, so the owner does it.
- **New listings** are submitted from "Add Server" (name, one or two
  sentences, the repository URL) and wait for Glama's review; the
  Dockerfile tab is set once the listing is approved.
- **Claimed and verified.** "Author verified" on the Discovery score
  page. Re-run the claim after any `glama.json` change.
- **Listing tab.** Display name as in `glama.json`; one to three
  categories; a description that says what the server does and for whom
  in the first sentence.
- **Related servers.** Each server in a family lists its siblings (the
  ISO 20022 servers, the passmcp family, the developer-tools servers).
  "No related servers" is a Discovery score gap.
- **Dockerfile tab.** Base image `debian:trixie-slim`; build steps and
  `CMD` by language, each `CMD` starting with `mcp-proxy --`:

  | Language | Build steps | CMD |
  | :--- | :--- | :--- |
  | Python | `["uv venv --python 3.12 /opt/venv", "uv pip install --python /opt/venv/bin/python ."]` | `["mcp-proxy", "--", "/opt/venv/bin/python", "-m", "<package>.server"]` |
  | Rust | `["apt-get update && apt-get install -y --no-install-recommends build-essential && curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \| sh -s -- -y --profile minimal && . $HOME/.cargo/env && cargo install --path . --root /opt/<name> --locked"]` | `["mcp-proxy", "--", "/opt/<name>/bin/{{BIN}}"]` |
  | Go | `["apt-get update && apt-get install -y --no-install-recommends golang-go ca-certificates && rm -rf /var/lib/apt/lists/*", "GOTOOLCHAIN=auto CGO_ENABLED=0 go build -trimpath -o /usr/local/bin/{{BIN}} ./cmd/{{BIN}}"]` | `["mcp-proxy", "--", "/usr/local/bin/{{BIN}}", "<serve args>"]` |
  | Node | `["npm ci --omit=dev --ignore-scripts"]` | `["mcp-proxy", "--", "node", "<entry>.js"]` |

  The environment-variables schema lists every variable the server reads,
  each with a description; placeholder parameters are `{}` unless start-up
  needs a dummy value.
- **Releases tab.** Auto-Release on, so every GitHub release builds a
  Glama release. A Glama release is what produces the quality and
  security grades: with none, both read "not graded" (observed on
  `agtmls-mcp`).
- **Repository tab.** "Sync Server" after each release if the listing's
  last known commit is behind the default branch.

### 4. Tools

The quality grade is the Tool Definition Quality Score (TDQS) of every
tool plus a Server Coherence score, both judged by a language model
(shown: the TDQS and "Server Coherence" sections; the judge is not
deterministic, so expect variation of about 0.1).

- **Twenty-five tools or fewer per server.** Coherence "Tool Count"
  scored 2/5 at 30 tools, citing a 25-tool threshold (shown on
  `pain001-mcp`). Split a larger surface into a sibling server or fold
  rare tools into one parameterised tool.
- **Names** are `snake_case`, verb first (`validate_records`,
  `parse_camt053`), one verb per meaning across the whole family.
- **Descriptions** say what the tool does, when to use it instead of its
  nearest sibling (by name), each argument with a concrete example value,
  what it returns, and how it fails. Cross-references to siblings are what
  lift "Disambiguation".
- **Parameter prose, not schema decoration.** Enums and per-parameter
  descriptions keep schema coverage at 100%, which the judge treats as a
  baseline of 3/5; only description prose that adds meaning (examples,
  relationships between arguments) moved a score (observed on
  `pain001-mcp`). Keep enums anyway: clients validate with them.
- **Annotations** on every tool (`readOnlyHint`, `idempotentHint`,
  `destructiveHint`, `openWorldHint`), an output schema on every tool,
  and errors returned as data, never stack traces.
- **Completeness.** The surface covers the user's whole task (discover,
  validate, generate, inspect). A gap the judge names in "Completeness"
  is either filled or stated as a non-goal in the README.

### 5. Maintenance

The maintenance grade comes from these rows (shown on the Discovery score
page); the weights and the letter mapping are not published:

| Row | Passes when |
| :--- | :--- |
| Community issues | every issue at least 7 days old in the last 6 months answered or closed |
| Commit activity | commits in the last 12 weeks |
| Releases | a recent Glama release, and GitHub releases Glama can read |
| Dependabot (two rows) | Dependabot configured and no open alert |
| Code scanning | code scanning configured and no open alert |
| CI status | the default branch's head commit has passing check runs |

Every row depends on the GitHub App (section 3). The rest is the
portfolio's own hygiene rule (`AGENTS.md` section 0): zero open
Dependabot alerts, code-scanning alerts and issues, at all times. An
issue opened by a user gets a reply within 7 days, before it is fixed.

### 6. Discovery

Glama ranks search results by relevance and by the Discovery score
(shown on the Admin "Discovery score" tab): profile completion, a Glama
release, Server Coherence, TDQS, the maintenance rows, a recognised
licence, a README, recent usage, a valid `glama.json`, author
verification, related servers, and Boost. Boost is paid and changes only
placement; it is the owner's decision and never part of this standard.
"Recent usage" is seeded by running the server once with "Try in
Browser" after each release.

### 7. Release

- A server release follows `AGENTS.md`: one `feat/v<next>` pull request,
  the `glama.json` `version` moved with the manifest, signed and
  signed-off commits.
- After the GitHub release is published: the Glama release builds (Auto
  Release), the listing's last known commit matches the tag, and section 8
  passes.

### 8. Verification

| Check | How | Pass |
| :--- | :--- | :--- |
| Listed | `curl -s https://glama.ai/mcp/servers/sebastienrousseau/{{SLUG}}/badges/score.svg \| head -1` | title is not "not listed on Glama" |
| Grades | the listing's search card, or `scores` in the page's data | license A, quality A, security A, maintenance A |
| Discovery score | Admin, Discovery score | no failing row except usage and Boost |
| glama.json | `jq -e '.maintainers == ["sebastienrousseau"] and .version == "{{VERSION}}"' glama.json` | true |
| Badge slug | `grep -o 'glama.ai/mcp/servers/[^"]*badges' README.md` | the listing's slug |
| GitHub App | `https://github.com/settings/installations`, Glama AI, Configure | repository included |
| Code scanning | `gh api repos/sebastienrousseau/{{REPO}}/code-scanning/alerts?state=open --jq length` | 0, with CodeQL present |
| Dependabot | `gh api repos/sebastienrousseau/{{REPO}}/dependabot/alerts?state=open --jq length` | 0 |
| Issues | `gh issue list -R sebastienrousseau/{{REPO}} --state open` | none, or each answered within 7 days |
| CI | `gh run list -R sebastienrousseau/{{REPO}} -b main -L 1` | success on the head commit |
| Tool count | `tools/list` length | 25 or fewer |

---

## Part 2: Per-server checklist

Copy into the pull request that adds or audits a server, and tick each
line with its evidence.

```markdown
## MCP server checklist: {{REPO}} {{VERSION}}

- [ ] Counts as a server (section 1); not a duplicate surface
- [ ] glama.json in the house shape; version {{VERSION}}
- [ ] README Glama badge with slug {{SLUG}}
- [ ] dependabot.yml, CodeQL, CI on every push to main, LICENSE detected
- [ ] Starts with no secrets; tools/list answers
- [ ] 25 tools or fewer; names snake_case, verb first
- [ ] Every description: what, when instead of <sibling>, args with examples, returns, errors
- [ ] Annotations and output schema on every tool
- [ ] Glama AI GitHub App covers {{REPO}} (owner)
- [ ] Listed, claimed, author verified; glama.json claim re-run
- [ ] Listing: name, 1 to 3 categories, description, related servers
- [ ] Dockerfile tab per section 3; test build passes; Auto-Release on
- [ ] Glama release at {{VERSION}}
- [ ] Section 8: every check passes on the live listing
```

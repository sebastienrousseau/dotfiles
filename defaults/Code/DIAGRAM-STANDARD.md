# Diagram Standard

Mandatory across every repository owned by `https://github.com/sebastienrousseau`, `https://github.com/beonux`, and all portfolio workspaces under `~/Code` (`Public/`, `Private/`, `Work/`, `Forks/`). Global rules live in `~/Code/AGENTS.md` (section 16, "Diagrams"); where a diagram appears on a public website, `~/Code/WEBSITE-STANDARD.md` (section 4) also applies.

Every diagram in documentation, READMEs, websites, Architecture Decision Records (ADRs), RFCs, and runbooks MUST conform to this standard. ASCII box drawings (`+---+`, `┌─┐`), static raster screenshots of diagrams, and unstyled hand-coded inline SVGs are prohibited.

---

## 1. Diagram Format and Type Selection

All diagrams MUST be authored as fenced `mermaid` code blocks so their text stays searchable, diffable, translatable, and themable in both light and dark modes. Choose the Mermaid diagram type that natively matches the information conveyed; never default to a generic flowchart when a more accurate notation exists.

| Information conveyed | Required Mermaid type | Required structural features |
| :--- | :--- | :--- |
| Layered system architecture, trust boundaries, network topologies, multi-stage data pipelines, package dependency DAGs | `flowchart TB` or `flowchart LR` | Borderless soft-tinted zone bands, elevated icon cards, solid primary flows vs dotted verification/async links |
| Temporal request/response exchanges, wire protocols, RPC handshakes, turn dispatch lifecycles | `sequenceDiagram` | `autonumber`, `activate`/`deactivate` lifelines, role-colored actors, subtle phase `rect` bands with dark-mode AAA overrides |
| Guarded execution lifecycles, workflow states, retry/error loops | `stateDiagram-v2` | Explicit `[*]` start/end states, `<<choice>>` decision diamonds, semantic state color classes, generous state-box padding |
| Relational data models, storage schemas | `erDiagram` | Explicit cardinality notation, primary/foreign key markers, short attribute annotations |
| Quantitative benchmarks, latency/cost distributions, trend series | `xychart-beta` | Labeled axes with explicit units (`ms`, `MB`, `%`, `USD`), direct data labels or integrated series legend |

Prose beside the diagram MUST still explain the core mechanism so the page remains complete without rendering JavaScript.

---

## 2. Golden-Ratio Balance, Scale, and Container Rules

Every diagram MUST feel calm, balanced, and readable at a single glance without squinting or horizontal scrolling.

1. **Golden-ratio proportions (`phi = 1.618`).**
   - Card padding follows `phi` horizontal-to-vertical rhythm (reference: `14px` top/bottom, `22px` right, `16px` left; `16px` gap between icon tile and text).
   - Dagre layout spacing follows `phi` vertical-to-horizontal rhythm (reference: `nodeSpacing: 48`, `rankSpacing: 76`; ratio `1.58`).
   - Outer figure canvas padding gives generous breathing room (reference: `2.5rem` top, `2rem` sides).
2. **Consistent generous scale across all diagrams.**
   - Target visual scale: `44px x 44px` rounded-square icon tiles (`22px` stroke icon), `16px` bold card titles, and `13.5px` muted specification text.
   - Cap horizontal multi-card tiers at **at most two wide cards per row** (`<= 2` cards wide) and wrap card subtitles cleanly onto two short lines (`<= 30` characters per line). Never place 3+ wide cards side-by-side inside an article column, as SVG auto-scaling shrinks text below readable thresholds.
   - Auto-fit every node and cluster `foreignObject` width after render so zero characters clip across operating systems or fonts.
3. **No nested container-within-a-container; zero dashed borders.**
   - Apply the soft semantic background tint directly to the parent diagram container (`figure.mermaid-figure` / `pre.mermaid`), with five harmonious palettes: `mermaid-warm`, `mermaid-blue`, `mermaid-green`, `mermaid-purple`, and `mermaid-slate`.
   - Single-zone diagrams (such as a vertical UI pane stack or linear pipeline) MUST NOT wrap their cards in an inner `subgraph` box inside the already-tinted parent container.
   - Multi-zone diagrams MUST use **borderless soft-tinted elevation bands** (`stroke: none`, `rx: 16px`) rather than dashed borders. Dashed outlines (`stroke-dasharray`) on containers, subgraphs, and state clusters are prohibited.
   - Layout-only Mermaid spacer edges (`~~~`) MUST remain completely invisible after CSS overrides.

---

## 3. Google-Cloud-Architecture Visual Hierarchy and Icons

Architectural cards MUST carry unmistakable semantic color coding and crisp vector iconography rather than plain monochrome text boxes:

1. **Semantic color roles.** Use one consistent palette across every repository:
   - **Blue (`ingress`):** Operator interfaces, CLI/TUI, chat transports, external hosts, untrusted ingress.
   - **Amber (`control`):** Routers, supervisors, control planes, orchestrators, CLI wire-up, configuration.
   - **Emerald (`security`):** Fail-closed policy gates (OPA, RBAC, toolgates), sandboxes, OAuth/PKCE, formal proofs, verified completion.
   - **Violet (`ai`):** LLM providers, cloud model APIs, local inference/transcription engines, summarisers.
   - **Slate / Teal (`storage`):** Append-only stores, databases, volumes, health heartbeats, tamper-evident audit ledgers, SIEM egress.
   - **Red (`alert`):** Fail-closed denials, budget breaches, timeout/error terminal states.
2. **Crisp vector icon tiles.**
   - Every architectural card carries a `44px x 44px` gradient icon tile (`border-radius: 12px`) containing a monochrome white `22px x 22px` stroke-based vector SVG icon (`stroke-width: 2.15`, `fill: none`, `aria-hidden="true"`, `focusable="false"`).
   - Icons MUST be constructed locally via safe DOM APIs (`document.createElementNS("http://www.w3.org/2000/svg", ...)`), never via `innerHTML` (preventing XSS/CodeQL alerts) and never via third-party icon CDNs or inconsistent OS emoji glyphs.
3. **Typography hierarchy.**
   - Each card presents a bold primary service or component title (`16px`, `font-weight: 700`) above a concise technical specification line (`13.5px`, `font-weight: 450`).

---

## 4. Light and Dark Mode with Strict WCAG 2.2 AAA Contrast

Every diagram MUST honour both explicit theme toggles (`[data-theme="light"]`, `[data-theme="dark"]`) and operating-system preference (`@media (prefers-color-scheme: dark)`), re-rendering live on theme switches without page reload.

1. **Strict WCAG 2.2 AAA contrast floor.**
   - Normal text (card titles, specifications, edge labels, sequence messages, figure captions, legend items, glossary text): **>= 7:1 contrast ratio** (target `>= 10:1`).
   - Large text, borders, icons, and UI connectors: **>= 4.5:1 contrast ratio**.
2. **Dark-mode Mermaid `classDef` safety.**
   - Because Mermaid emits `#mermaid-<id>` inline `<style>` rules for `classDef` declarations that outrank class-only CSS selectors, the client renderer MUST rewrite light `classDef` surface fills to dark AAA surfaces (for example `#182233`, `#261E15`, `#14261D`, `#221931`, `#1E232B`, `#32181A` with `#F8FAFC` text) before `mermaid.run()` whenever dark mode is active.
3. **Dark-mode sequence and state safety.**
   - Inline light `rect rgb(...)` phase bands in `sequenceDiagram`, activation bars, notes, and `sequenceNumber` badges MUST be overridden in dark mode to low-luminance surfaces (`#162236`, `#231933`, `#13281E`, `#1E232D`) with bright `#F8FAFC` / `#FFFFFF` text (`> 12:1` contrast).

---

## 5. Mandatory Figure Captions, Legends, and Acronym Glossaries

No diagram may appear bare without a semantic caption and legend. On web and HTML outputs, every diagram MUST be wrapped in a semantic `<figure class="mermaid-figure">` paired with a `<figcaption class="mermaid-caption">` containing all three elements:

1. **Numbered figure caption:** `Figure N. <Concise title> - <one-sentence statement of the system relationship, lifecycle, or trend illustrated>`.
2. **Visual chart & figure legend:**
   - Color swatches (`aria-hidden="true"`) identifying every semantic category, data series, or actor role shown in the figure (integrated alongside direct labels in charts).
   - Connector-line legend distinguishing solid primary flows from dotted/dashed verification, return, or routed links.
3. **Academic sub-label, unit, and acronym glossary (`Terms & units:`):**
   - Explicitly defines every acronym, technical sub-label, and measurement unit appearing in the diagram (for example `TLS 1.3`, `E2EE`, `OPA`, `RBAC`, `O(1)`, `FTS5`, `fsync`, `10r/1m`, `ms`, `MB`, `UID 1000`, `:Z`, `0600`).

In plain Markdown contexts (such as GitHub `README.md` or ADR files where post-build HTML wrapping does not run), place the numbered figure caption, concise color/connector legend, and `Terms & units:` line directly beneath the fenced `mermaid` block.

---

## 6. Security, CSP, Accessibility, and Verification Gate

1. **Lazy loading & minimal CSP widening.** Load MermaidJS only on pages containing Mermaid blocks. Widen `script-src` only for the pinned Mermaid origin and strip `style-src` hashes only on Mermaid pages so CSP3 permits inline SVG styling without weakening non-diagram pages.
2. **Accessibility (WCAG 2.2 AA/AAA).**
   - Deduplicate SVG element `id` attributes across multiple diagrams on one page (WCAG F77).
   - Mark decorative icon SVGs and legend swatches `aria-hidden="true"`.
   - Maintain Pa11y WCAG 2.2 AA zero-error passes in CI alongside static AAA contrast verification.
3. **Visual verification before merge.**
   - Every new or redesigned diagram MUST be visually inspected in headless Chromium in **both light mode and dark mode** before pushing or merging, confirming zero Mermaid syntax errors, zero clipped text, zero ghost rectangles, zero dashed container clutter, and readable scale on every figure.

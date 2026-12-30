---
render_with_liquid: false
---

# ADR-012: AI Fleet — Native Local Claude Proxy and Cockpit

## Status

Accepted; command spellings superseded by [ADR-020](ADR-020-command-naming-system.md)

> **Status note (0.2.539):** the gateway and cockpit decisions hold, but
> the command surface below is the original one. Under ADR-020 the
> gateway is `dot ai gateway serve`, agents run with `dot ai run` and
> `dot ai start`, and `dot ai check` and `dot ai cost show` are the
> check and cost verbs (`dot ai --help` lists them). The old top-level
> names such as `dot cl` were removed in 0.2.538 and exit 127 with the
> new spelling. `dot ai serve`, `dot ai dashboard` and `dot ai proxy`
> still reach the old `plugins/ai/libexec/ai.sh` route through the
> domain's fallback.
>
> **Update (0.2.543):** the gateway now forwards images and returns tool
> calls (plan P1.2). The engine, still the `claude` CLI, takes stream-json
> input with image blocks, and sees a request's tools through a stub MCP
> server it may not call; the gateway ends it at the API's end of a
> tool-use turn and returns the calls to the client. The "Scope (v2)" limits
> below no longer hold for images and tools. A warm pool of engines was
> measured and not built: about 0.1 to 0.35 s off a 1.4 s request, within
> run-to-run noise, for one idle `claude` process each.
>
> **Update (0.2.548):** the "no API key anywhere" decision below is
> reversed. The gateway now runs its engine on an Anthropic API key
> (`ANTHROPIC_API_KEY`, or `dot secret`) by default and refuses to start
> without one. Running other tools on a Claude subscription sign-in is an
> explicit opt-in, `DOT_AI_GATEWAY_SUBSCRIPTION=1`, which prints Anthropic's
> terms on every start and, without a terminal, also needs
> `DOT_AI_GATEWAY_SUBSCRIPTION_ACK=1`. Claude Code's legal page says
> subscription OAuth "is designed to support ordinary use of Claude Code and
> other native Anthropic applications"; see [AI.md](../AI.md) for the
> quoted terms.

## Date

2026-06-27

## Context

The dotfiles manage a fleet of ~18 AI CLIs (claude, codex, copilot, goose,
crush, amp, cursor-agent, grok, aider, opencode, agy, sgpt, ollama, autohand, vibe,
qwen, zai, kiro-cli). Three problems had accumulated:

1. **Incoherent command surface.** The fleet was driven by three incompatible
   shapes — `dot ai <thing>`, `dot <tool>`, and `dot ai-<thing>` — with opaque
   names (`cl`, `agy`, `dash`) and no stated reason to prefer `dot ai` over
   running a tool directly.
2. **No way to share one subscription.** Each tool needed its own provider/key.
   Running the whole fleet on a single Claude subscription required a gateway,
   but adding a third-party proxy (e.g. Meridian) meant a new runtime dependency
   and 7k+ lines of engine to track.
3. **No unified cockpit.** Status, cost, and launching were scattered.

## Decision

Build the capability **in-tree**, with no third-party runtime dependency, and
present it behind a flat, verb-first surface modelled on the Claude CLI.

- **Command surface.** A single `dot ai` namespace: bare opens a cockpit; a
  bare prompt runs a one-shot on Claude; `<tool> "<prompt>"` targets a tool;
  plus `chat`, `tools`, `install`, `serve`, `cost`, `login`, `doctor`, and a
  `--style` steering flag. Old forms remain as deprecated aliases that print a
  one-line hint. (`plugins/ai/libexec/ai.sh`, `plugins/ai/libexec/ai/ai-commands.sh`.)
- **Local gateway (`dot ai serve`).** `dot-ai-serve` is a stdlib-only Python
  server that wraps the already-installed `claude` CLI in headless
  `stream-json` mode and exposes the Anthropic (`/v1/messages`) and OpenAI
  (`/v1/chat/completions`) protocols. The `claude` CLI owns auth, caching, and
  rate limits — the server only translates wire formats. There is **no API key
  anywhere**; the native Claude session is the credential.
- **Routing safety.** The primary `claude` is **never** routed through the
  gateway (it keeps its native session and claude.ai connectors). Routing is
  applied per-invocation to non-Claude tools only and is never written into the
  interactive shell environment.
- **Cockpit (`dot-ai-tui`).** A Bubble Tea (Go) TUI built on `chezmoi apply`
  via the mise-managed Go toolchain. It shells out to the `dot ai` verbs so
  behaviour has one source of truth. *Since 0.2.581 it is a Rust program with a
  list of threads, and the release's signed binary is installed
  ([ADR-026](ADR-026-terminal-programs-in-rust.md)).*

## Consequences

- **No new dependency for the headline feature.** The gateway leans on the
  `claude` CLI the user already has; the cockpit is the only Go artefact and is
  opt-in (built when `DOTFILES_AI=1` or already installed).
- **Single source of truth.** The cockpit and completions both derive from the
  `ai.sh` verb dispatch; a completion-parity test and the docs-coverage contract
  keep them from drifting.
- **Scope (v2).** The gateway does chat/completions for both protocols with
  real token-by-token streaming, model routing/aliases, cost metering
  (`/metrics`, `/v1/usage`), an optional daily budget cap, `/v1/models`, and
  `/health`. Because it wraps the `claude` CLI (an agent, not the raw API),
  tool-call passthrough and multimodal image input are handled gracefully but
  not forwarded, and session resumption stays out of scope — documented in
  [`docs/AI.md`](../AI.md).
- **Naming churn.** Existing muscle memory (`dot cl`, `dot ai dashboard`,
  `dot ai proxy`) is preserved via deprecated aliases, so nothing breaks while
  users migrate.

## References

- [`docs/AI.md`](../AI.md) — user guide for the full surface
- [ADR-004](ADR-004-cli-architecture.md) — the `dot` CLI wrapper this extends
- [ADR-008](ADR-008-alias-system-architecture.md) — the alias system the
  deprecated bridges live in

# ADR-026: Terminal programs are written in Rust with petitcarnets

Status: Accepted 2026-12-29. Replaces the part of
[ADR-022](ADR-022-family-language-go.md) that chose Go, Bubble Tea and Lip
Gloss for programs that draw in the terminal.

Status note (0.2.581): both programs are Rust. The Go source of `dot-ui` and
`dot-ai-tui` is gone.

## Context

Two programs draw in the terminal: `dot-ui`, the steps, tables and lists of
every `dot` command, and `dot-ai-tui`, the screen of `dot ai`. Both were Go
with Bubble Tea, Bubbles and Lip Gloss.

The owner of this repository also wrote
[petitcarnets](https://crates.io/crates/petitcarnets), a Rust crate for the
same kind of program: a model, messages and a view. Its width tables and its
colour conversion are made to agree with those of Bubble Tea's stack.

| | Go | Rust |
| :--- | :--- | :--- |
| what `dot-ui` needs | 22 modules (3 direct) | 1 crate, which needs none |
| what `dot-ai-tui` needs | 25 modules (5 direct) | the same crate |
| `dot-ui --version`, median of 400 runs | 15.3 to 15.9 ms | 0.42 to 0.46 ms |
| `dot-ui table`, 50 rows | 15.7 ms | 0.4 to 1.2 ms |
| the size of `dot-ui`, stripped | 3.6 MB | 0.95 MB |

Measured on 2026-12-29 on one Linux x86_64 computer, both programs in release
builds. `dot-ui` starts for every table and every list of steps, so its start
is time the user waits.

## Decision

- Programs that draw in the terminal are Rust, with petitcarnets as their only
  dependency. Today: `dot-ui` and `dot-ai-tui`.
- `dot-mcp`, `dot-policy` and `core/` stay Go. They draw nothing, and ADR-022
  holds for them.
- No `unsafe` code, clippy's pedantic lints, and every line of
  each run by a test (`rust-helpers.yml` refuses less than 99.5%, by a count
  that takes a generic function once for each type).
- Nothing changes for a user: an apply installs the release's signed binary,
  and compiles the source only when it cannot. The programs for Linux are
  static, linked against musl with Rust's own linker, so one file runs on every
  distribution.

## Consequences

- The library is ours, and so is every fault in it. Bubble Tea has a company and
  many users behind it; petitcarnets has
  one author and is at 0.0.x. Its version is pinned exactly.
- Two compiled languages in the helpers, so two toolchains in the release and
  in CI.
- petitcarnets does not support Windows. The release's Windows archives hold
  only `dot-mcp` and `dot-policy`. Nothing there used the other two: `dot.ps1`
  prints plain text.
- The programs for macOS need Apple's linker, so a macOS runner builds those
  archives. Go made them on Linux.
- Neither Go nor Rust comes with macOS or with most Linux distributions. The
  signed binary of the release is what most people get; a computer with neither
  it nor a compiler gets plain text from `dot`, and no `dot ai` screen.
- `dot-ui` is no longer fuzzed with coverage feedback. Go has that in its
  toolchain; in Rust it needs cargo-fuzz and libfuzzer-sys. Tests with
  thousands of random inputs from a fixed seed (`tests/any_input.rs`) stand in
  its place until somebody decides to take those two on. `dot-ai-tui`, which
  reads what agents write, has cargo-fuzz targets.

Related: [ADR-022](ADR-022-family-language-go.md).

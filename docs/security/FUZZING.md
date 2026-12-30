---
title: "Fuzzing"
date: 2026-05-17
---

# Fuzzing

The project ships native-Go fuzz harnesses for every user-input
parsing surface in the framework. The harnesses run locally via
`go test -fuzz`, in CI via `.github/workflows/fuzz.yml` (corpus replay
on every push and PR, a fuzzing window on PRs that touch an input
surface), through ClusterFuzzLite (`.clusterfuzzlite/`), and (pending
upstream submission) continuously on Google's OSS-Fuzz infrastructure.

## Why Go fuzzing

The framework is bash. Bash has no first-class fuzzing framework
that OpenSSF Scorecard recognises (Scorecard scores `Fuzzing` 0
unless the project ships an integration with one of: OSS-Fuzz,
ClusterFuzzLite, native Go fuzz, libFuzzer, Atheris). The
pragmatic path is to **port each user-input parsing surface
into a small Go function**, run the fuzzer against the Go port,
and keep the Go port in lockstep with the shell original via
identical regex / control-flow.

Drift between the shell and Go port IS the bug class the
fuzzer is designed to surface — if the Go port accepts a string
the shell rejects (or vice-versa), one of them has a hole.

## Where the harnesses live

The framework ships programs in Go and Rust as well as the shell. The Go
harnesses live in two modules:

| Module | Harnesses | Runs against |
|--------|-----------|--------------|
| `fuzz` | 5 | ports of the shell helpers: this is the package OSS-Fuzz and ClusterFuzzLite compile |
| `defaults/dot_local/share/dot-mcp` | 5 | the real MCP server, in-module — everything a peer can put on the wire |

The terminal programs are Rust. `dot-ai-tui` has cargo-fuzz targets
([below](#in-rust-cargo-fuzz)). `dot-ui` has none: its
[`tests/any_input.rs`](../../defaults/dot_local/share/dot-ui/tests/any_input.rs)
gives every parser thousands of random inputs from a fixed seed, on every pull
request that changes it. That finds less than a fuzzer that follows coverage.

## Harnesses today

### Ports (built by OSS-Fuzz / ClusterFuzzLite)

| Harness | Mirrors | What it proves |
|---------|---------|----------------|
| `FuzzValidateName` | `lib/dot/utils.sh:186` (`validate_name`) | Every accepted name contains only `[a-zA-Z0-9._-]` and starts with no dot; no shell metacharacter slips through; empty input refused. |
| `FuzzInitURLResolver` | `plugins/config/libexec/init.sh` (URL construction in `dot config init <user\|owner/repo\|url>`) | Accepted URLs use `https://` / `git@` / `ssh://` only; plain HTTP refused; no shell metacharacters in constructed URLs; one input shape per acceptable form. |
| `FuzzFleetInputs` | `plugins/fleet/libexec/fleet.sh` (`cmd_fleet_apply` input gates) | An accepted host name joined as `<dir>/<name>.out` stays inside `dir`; an accepted SSH target never starts with `-` and carries no shell metacharacter; `--jobs` is a positive integer. |
| `FuzzSecretKey` | `plugins/secret/libexec/secret/secrets_provider.sh` (`dot_secrets_valid_key`, `dot_secrets_valid_env_key`) | An accepted storage key stays a direct child of the store and never starts with `-` or `.`; an accepted env key is a POSIX shell identifier. |
| `FuzzGatewayGate` | `defaults/dot_local/bin/executable_dot-ai-serve` (Host and API-key gates) | Only the gateway's own loopback `Host` is allowed; a request authenticates only when a header equals the key exactly, and an empty key authenticates nothing. |

### In-module (against the real implementation)

| Module | Harnesses |
|--------|-----------|
| dot-mcp | `FuzzReadFrames`, `FuzzDecodeRequest`, `FuzzValidateArgs`, `FuzzServeSession`, `FuzzBuildCallResult` |

Each module's `FEATURES.md` maps every harness to the feature it
covers, and a matrix test fails if a harness is missing from it.

### In Rust (cargo-fuzz)

The screen of `dot ai` has its targets in
`defaults/dot_local/share/dot-ai-tui/fuzz`. `rust-helpers.yml` replays the
corpus of each and then fuzzes it for 60 seconds, on every pull request that
changes the crate. To run one, from the crate's folder:
`cargo +nightly fuzz run <target>`.

| Target | What it proves |
|--------|----------------|
| `fuzz_transcript` | Any bytes as a Claude, Codex or gateway transcript stop nothing, and a file read in two parts gives the sums of one read whole. |
| `fuzz_cost_index` | Any bytes as the cost index are refused, or written back to the same text. |
| `fuzz_event` | An accepted hook record names its agent and session with plain names, never a path. |

### Findings so far

`FuzzStepApply` and `FuzzFuzzyMatch` were `dot-ui`'s while it was Go; its tests
`the_bar_is_never_shorter_or_longer_than_itself` and
`any_choice_is_harmless_and_matches_itself` hold those two now.
`FuzzHighlight` and `FuzzRenderTranscript` were `dot-ai-tui`'s. In Rust it
colours no code by language, and `every_size_is_drawn_without_a_line_too_wide`
draws its screen in every size of window.

| Harness | Bug | Fix |
|---------|-----|-----|
| `FuzzStepApply` | `{"t":"progress","cur":-1,"total":1}` produced a negative `strings.Repeat` count and panicked the run view mid-apply. | Clamp the bar width to `[0, w]`. |
| `FuzzFuzzyMatch` | The picker compared a query **byte** against a candidate **rune**, so no non-ASCII query could match — not even the identical string. | Compare both sides as runes. |
| `FuzzHighlight` | A 5 000-character fenced-block language tag stalled every render for 13s (chroma's unknown-lexer lookup is linear in the tag length). | Validate fence tags against a short-identifier pattern and memoise the lookup. |
| `FuzzRenderTranscript` | An empty transcript on a 12-row terminal with the palette open asked the splash for a negative height and panicked on a slice bound. | Drop the "recent runs" block when it does not fit; clamp the splash height. |

### Harness files must be self-contained

`compile_native_go_fuzzer` rewrites **one** `*_test.go` file into a
regular `.go` file and builds it **without** the package's other test
files. A harness that references a symbol declared in a sibling
`_test.go` therefore passes `go test` everywhere and fails only inside
the OSS-Fuzz / ClusterFuzzLite container:

```
./secret_key_test.go_fuzz.go:117:21: undefined: dangerousChars
2026/09/07 01:14:42 failed to build packages:exit status 1
```

So a shared constant is deliberately **duplicated** per harness file
rather than factored out. If sharing is genuinely warranted, put the
symbol in a non-test `.go` file in the package — those the builder keeps.

`tools/ci/check-fuzz-harness-self-contained.sh` enforces this by
type-checking each harness alone in a scratch module; it runs in the
`Fuzz / Harness self-containment` job on every relevant PR.

Add a harness when:

- a new `dot <subcommand>` accepts user input via `$1` / `--flag`,
- a new regex appears in `lib/dot/utils.sh`,
- a new "construct a URL / path / shell-eval string" code path lands,
- a new function in `dot-mcp` parses what a peer sends: add it in-module,
- a new function in `dot-ai-tui` parses a file or what an agent writes: add a
  target to its `fuzz` folder and to the list in `rust-helpers.yml`.

## Running locally

```sh
# Ports (also what OSS-Fuzz builds)
cd fuzz
go test -run '^$' -fuzz=FuzzValidateName -fuzztime=30s ./...
go test -run '^$' -fuzz=FuzzSecretKey    -fuzztime=30s ./...

# In-module, against the real implementation
cd defaults/dot_local/share/dot-mcp
go test -run '^$' -fuzz=FuzzReadFrames -fuzztime=30s ./...

# Replay every committed corpus in a module (no fuzzing, no flakes)
go test -run '^Fuzz' -v ./...
```

Each module's README lists every harness with a copy-pasteable
command.

Failures land in `testdata/fuzz/Fuzz<Name>/` as auto-saved
reproducers. Commit them — they become permanent regression
guards, replayed by `go test ./...` and by the `replay` job in
`.github/workflows/fuzz.yml`.

## OSS-Fuzz integration (pending)

The `fuzz/oss-fuzz/` directory holds the OSS-Fuzz project files; the
harnesses it compiles are the `fuzz/` package itself:

```
fuzz/
├── oss-fuzz/
│   ├── project.yaml          # OSS-Fuzz project metadata
│   ├── Dockerfile            # build environment
│   └── build.sh              # compiles every harness in fuzz/
├── go.mod
├── validate_name_test.go
├── init_url_resolver_test.go
├── fleet_inputs_test.go
├── secret_key_test.go
└── gateway_gate_test.go
```

To onboard:

1. Fork `github.com/google/oss-fuzz`.
2. Copy `fuzz/oss-fuzz/` contents to `projects/dotfiles/` in the fork.
3. Verify locally per <https://google.github.io/oss-fuzz/getting-started/new-project-guide/#testing-locally>:

   ```sh
   python infra/helper.py build_image dotfiles
   python infra/helper.py build_fuzzers --sanitizer address dotfiles
   python infra/helper.py check_build dotfiles
   python infra/helper.py run_fuzzer dotfiles fuzz_validate_name
   ```

4. Open a PR to `google/oss-fuzz` per <https://google.github.io/oss-fuzz/getting-started/accepting-new-projects/>.
5. Once merged, OSS-Fuzz schedules continuous runs on GCP; findings land as private issues in the OSS-Fuzz tracker and are mirrored to the maintainer email in `project.yaml`.
6. Update `docs/security/SCORECARD.md`. (Scorecard's `Fuzzing` check already scores 10 from the existing native Go fuzzing and ClusterFuzzLite setup.)

The upstream PR opens the door to the **CIFuzz** GitHub Action,
which runs OSS-Fuzz-style fuzzing on every PR in this repo
(separate from the local-go-fuzz CI job).

## CI workflow

`.github/workflows/fuzz.yml` has two gates:

- **replay**: on every push to `main` and on PRs that touch a
  watched path, every committed corpus (seed entries plus the minimized
  crashers of previously-fixed findings) is replayed in both
  modules with `go test -run '^Fuzz'`. No fuzzing, so no flakes: a
  fixed crash cannot silently come back.
- **fuzz**: a 60-second window per harness (configurable via
  `workflow_dispatch`) on PRs touching an input-parsing surface:
  `lib/dot/utils.sh`, `plugins/config/libexec/init.sh`,
  `plugins/fleet/libexec/fleet.sh`, `plugins/secret/libexec/secret/secrets_provider.sh`,
  `defaults/dot_local/bin/executable_dot-ai-serve`, `fuzz/**`,
  `.clusterfuzzlite/**`, or `defaults/dot_local/share/dot-mcp/**`.

This is the local equivalent of CIFuzz and catches the
"shell-regex-change without Go-port update" drift class before
PR merge. `go-tests.yml` replays each
module's own corpus too, so the guard holds
even when only one module changes.

## See also

- `docs/security/SCORECARD.md` — `Fuzzing` check tracking.
- [Go native fuzzing tutorial](https://go.dev/doc/tutorial/fuzz).
- [OSS-Fuzz new project guide](https://google.github.io/oss-fuzz/getting-started/new-project-guide/).
- [CIFuzz GitHub Action](https://google.github.io/oss-fuzz/getting-started/continuous-integration/).

---
render_with_liquid: false
---

# Testing strategy

## Overview

The repo uses a multi-layer testing approach: unit tests for individual functions, integration tests for system-wide behavior, and performance benchmarks for resource efficiency.

## Quick start

```bash
# Run all unit tests
./tests/framework/test_runner.sh

# Run a specific test suite
./tests/framework/test_runner.sh extract

# Run integration tests
RUN_INTEGRATION=1 ./tests/framework/test_runner.sh

# Run performance benchmarks
./benches/benchmark_runner.sh

# Run unit tests in parallel (parsed per-file output, deterministic order)
./tests/framework/test_runner.sh --jobs auto
```

The runner's FINAL SUMMARY lists which test files failed (not just
the total count) so locating a regression in a run of thousands of assertions
doesn't require grepping back through the full log. Per-file failure
counts and crashed-file markers appear inline.

## Test structure

```text
tests/
├── framework/           # Test framework
│   ├── assertions.sh    # Assertion functions
│   ├── mocks.sh        # Mock utilities
│   └── test_runner.sh  # Test executor
├── unit/               # Unit tests, one directory per domain
├── integration/        # Integration tests (RUN_INTEGRATION=1)
├── regression/         # Regression tests
└── fixtures/           # Shared test data
benches/                # Benchmarks and performance budgets (repo root)
```

## Writing tests

### Test file template

```bash
#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../../framework/assertions.sh"

# Source the function under test
source "$HOME/.dotfiles/defaults/.chezmoitemplates/functions/myfunction.sh"

# Test cases
test_start "function_basic_usage"
assert_exit_code 0 "myfunction arg1"

test_start "function_no_args"
assert_exit_code 1 "myfunction"
```

### Available assertions

| Function | Description |
|----------|-------------|
| `assert_equals expected actual [msg]` | Two values are equal |
| `assert_not_equals unexpected actual [msg]` | Two values differ |
| `assert_exit_code code command` | Command exits with given code |
| `assert_output_contains needle command` | Output contains string |
| `assert_output_not_contains needle command` | Output lacks string |
| `assert_output_matches pattern command` | Output matches regex |
| `assert_file_exists path [msg]` | File exists |
| `assert_file_not_exists path [msg]` | File doesn't exist |
| `assert_dir_exists path [msg]` | Directory exists |
| `assert_dir_not_exists path [msg]` | Directory doesn't exist |
| `assert_true condition [msg]` | Condition is true |
| `assert_false condition [msg]` | Condition is false |
| `assert_empty value [msg]` | String is empty |
| `assert_not_empty value [msg]` | String isn't empty |
| `assert_file_contains file needle [msg]` | File contains text |
| `assert_contains needle actual [msg]` | String contains substring |

### Mock utilities

| Function | Description |
|----------|-------------|
| `mock_init` | Initialize mock environment |
| `mock_command name output [exit_code]` | Create a mock command |
| `mock_command_spy name [output] [exit_code]` | Create a mock that records calls |
| `mock_get_calls name` | Get spy call history |
| `mock_call_count name` | Get number of spy calls |
| `mock_file content [filename]` | Create temp file with content |
| `mock_dir [prefix]` | Create temp directory |
| `mock_archive type [content]` | Create a mock archive file |
| `mock_env var_name value` | Set an environment variable |
| `mock_cleanup` | Clean up all mocks |

## Test categories

### Unit tests (`tests/unit/`)

Test individual functions in isolation. Each file follows the `test_*.sh` naming convention and is discoverable with `ls tests/unit/`.

### Integration tests (`tests/integration/`)

Test complete workflows like the installation script and end-to-end apply behavior.

### Performance tests (`benches/`)

Measure resource efficiency with shell startup benchmarks and load tests.

### Proof replays (`tests/unit/proofs/`)

Run the real functions on the inputs in `proofs/vectors/` and compare the
answers with those of the Lean models. They need no Lean; see
[`proofs/README.md`](https://github.com/sebastienrousseau/dotfiles/blob/main/proofs/README.md).

## Coverage goals

| Category | Target |
|----------|--------|
| Module coverage | 98% (`ci.yml`, `nightly.yml`), 100% (`ci-enforced.yml`) |
| Go coverage | 98% for each helper and for `core/` (`go-tests.yml`) |
| Python coverage | 80% of the lines outside `tests/` (`coverage.yml`) |
| Unit test pass rate | 100% |

CI enforces module coverage through `reusable-test-suite.yml`, which
runs the check below with each caller's `min_coverage` input (the
script's own default is `98`):

```bash
MIN_COVERAGE=98 ./tests/framework/module_coverage.sh
```

For the current test counts, run the suite: its FINAL SUMMARY prints
them.

For a current local baseline, run:

```bash
bash ./scripts/qa/coverage-baseline.sh --with-module-coverage
```

For core internal behavior traceability, run:

```bash
bash ./scripts/qa/traceability-coverage.sh
```

## Mutation score

Line coverage says a line ran. The mutation score says whether the suite
would notice if that line were wrong. `tools/ci/mutation-test.py` plants one
small, plausible bug per eligible line (a dropped regex anchor, a flipped
exit code, a swapped comparison), runs the behavioural tests that exercise
the file, and counts a mutant as *killed* only if one of them fails.

```bash
# What CI runs on a pull request: only the lines the PR changed
python3 tools/ci/mutation-test.py --base origin/main --min-score 90

# Every eligible line of one file
python3 tools/ci/mutation-test.py --full plugins/doctor/libexec/rollback.sh

# See the mutants without running anything
python3 tools/ci/mutation-test.py --list-mutants --full plugins/doctor/libexec/rollback.sh
```

Rules that keep the score honest:

- Kills only count from behavioural tests. A test that greps or lints the
  source text would "kill" any edit, so it declares
  `# test-kind: structural` in its first 30 lines and its kills are
  ignored. `# test-kind: structural except scripts/x.sh` keeps the kills
  on a source the test does run.
- A test that fails on the unmutated tree is dropped and reported.
- A mutant with no related test counts as survived.
- A line that cannot be meaningfully mutated is opted out in place with
  `# mutation: ignore <reason>`; the reason is mandatory.

A survivor means the behaviour on that line is unprotected. Kill it with a
test that pins the observable outcome (exit status, message, file written
or not), never with a source grep. `tests/unit/ci/test_mutation_engine.sh`
checks the engine itself fails a weak suite.

## Tests must run the code

`assert_file_contains "$SCRIPT" "main()"` proves the text is there, not
that the behaviour holds: it passes with a guard inverted and fails when a
line is reworded. `tools/ci/check-source-grep-tests.py` finds assertions
whose operand is a repository source file: a text tool or a file-content
assertion on it, directly, through a variable or a loop, or inside a
command substitution such as `first=$(head -n 1 "$SCRIPT")`. Every tracked
file is source, except the tests and the documents for people, so a new
folder counts from its first day.

A workflow, a TOML table or another settings file is data. Parse it with
`tests/framework/config_query.sh` and assert on the structure, or run the
step itself:

```bash
config_query "$REPO_ROOT/defaults/.chezmoidata.toml" 'd["dotfiles_version"]'
STEP_DIR="$WORK" workflow_step .github/workflows/sbom-diff.yml generate-sbom "Generate SBOM diff"
```

```bash
python3 tools/ci/check-source-grep-tests.py            # what CI runs
python3 tools/ci/check-source-grep-tests.py --report   # counts only
python3 tools/ci/check-source-grep-tests.py --write-baseline
```

`tools/ci/source-grep-baseline.txt` can hold a ceiling per file. It is
empty and stays empty: any finding fails CI. A test whose purpose is the source text (a lint, a naming rule, a
header check) declares `# test-kind: structural` and is skipped.

A test that runs the code but throws away what it did is no better:
`bash "$SCRIPT" >/dev/null || true` followed by `assert_file_exists
"$SCRIPT"` passes with the script broken. `tools/ci/check-hollow-tests.py`
fails for a test whose only assertions are that files exist or that `true`
is true. It has no exception list: assert the output, the exit status or
what was written, or delete the test if another proves the same.


Tests run automatically on every push to main, every pull request, and weekly scheduled runs (Monday 6 AM UTC).

### GitHub Actions example

```yaml
- name: Run Tests
  run: |
    chmod +x ./tests/framework/test_runner.sh
    ./tests/framework/test_runner.sh

- name: Run Integration Tests
  run: |
    RUN_INTEGRATION=1 ./tests/framework/test_runner.sh

- name: Run Performance Benchmarks
  run: |
    ./benches/benchmark_runner.sh
```

## Environment variables

| Variable | Default | Description |
|----------|---------|-------------|
| `TEST_FILE_TIMEOUT` | `900` | Seconds a single test file may run before the runner kills it, names it as timed out and counts a failure (`0` disables) |
| `RUN_INTEGRATION` | `0` | Set to `1` to include integration tests |
| `VERBOSE` | `0` | Set to `1` for verbose output |
| `REPO_ROOT` | Auto-detected | Repository root directory |
| `TESTS_DIR` | Auto-detected | Tests directory |

## Best practices

1. **Isolation** -- Each test should be independent and self-contained.
2. **Cleanup** -- Use mocks that auto-cleanup via traps.
3. **No sleep** -- Avoid `sleep` or hardcoded delays.
4. **Descriptive names** -- Test names should describe what's being verified.
5. **Edge cases** -- Test error conditions, not just happy paths.
6. **Security** -- Include tests for dangerous input rejection.

## Troubleshooting

### Tests not found

Make sure test files match the `test_*.sh` pattern and are executable:

```bash
chmod +x tests/unit/*/test_*.sh
chmod +x tests/integration/test_*.sh
```

### Function not available

If a test reports "function not available", verify the source file exists:

```bash
ls -la defaults/.chezmoitemplates/functions/
```

### Mock cleanup issues

If mocks aren't cleaning up, make sure you aren't running with `set -e` before mock operations that might intentionally fail.

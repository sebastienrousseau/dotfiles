# Dotfiles Test Suite

A comprehensive shell testing framework for validating dotfiles functionality.

## Directory Structure

```
tests/
├── framework/
│   ├── test_runner.sh      # Main test runner
│   ├── assertions.sh       # Assert functions
│   ├── mocks.sh            # Mock utilities
│   └── mock_os.sh          # OS detection mocks
├── unit/
│   ├── aliases/            # Alias tests
│   ├── functions/          # Function tests
│   ├── shell/              # Shell startup tests
│   ├── dot-cli/            # dot CLI tests
│   ├── ops/                # Operations tests
│   ├── diagnostics/        # Diagnostics tests
│   ├── security/           # Security tests
│   ├── fish/               # Fish shell tests
│   ├── nvim/               # Neovim config tests
│   ├── install/            # Installer tests
│   ├── theme/              # Theme tests
│   ├── tools/              # Tools tests
│   ├── secrets/            # Secrets tests
│   ├── nushell/            # Nushell tests
│   └── misc/               # Miscellaneous tests
├── integration/
│   └── test_*.sh           # End-to-end tests
├── performance/
│   └── *.sh                # Benchmarks
└── README.md               # This file
```

## Quick Start

### Run All Unit Tests

```bash
./tests/framework/test_runner.sh
```

### Run Specific Test

```bash
# Run only extract tests
./tests/framework/test_runner.sh extract

# Run only backup tests
./tests/framework/test_runner.sh backup

# Run only genpass tests
./tests/framework/test_runner.sh genpass
```

### Run with Integration Tests

```bash
# Using environment variable
RUN_INTEGRATION=1 ./tests/framework/test_runner.sh

# Using flag
./tests/framework/test_runner.sh -i
```

### Run in parallel

The runner accepts `--jobs N` (number of files concurrently) and
`--jobs auto` (detected CPU count via `nproc` on Linux,
`sysctl -n hw.ncpu` on macOS). Closes [#867](https://github.com/sebastienrousseau/dotfiles/issues/867).

```bash
# Use all detected cores
./tests/framework/test_runner.sh --jobs auto

# Cap at 4 workers
./tests/framework/test_runner.sh --jobs 4

# Force serial (the default) — useful when debugging output order
./tests/framework/test_runner.sh --jobs 1

# Run integration files after a separate unit pass without duplicating units
./tests/framework/test_runner.sh --jobs auto --integration-only
```

Trade-offs:

- **Serial mode** streams each test's output live in alphabetical
  order. Best when bisecting a flake.
- **Parallel mode** captures each file's output to a private tempfile
  and replays in completion order. Aggregate totals are identical to
  serial — invariance is pinned by
  `tests/regression/test_runner_parallel_invariant.sh`.

If a future test introduces order-coupling (writes shared state at
start, expects it at end), the invariance regression test fails and
the offending file should be refactored to be hermetic.

A file that times something against a wall-clock budget carries
`# test-lane: quiet` in its first 20 lines. In parallel mode the runner
starts it only after the pool has drained, one file at a time, so the
rest of the suite does not load the machine past what it measures
(`tests/regression/test_gate_integrity.sh`, which runs the real perf
gate, is the reason this exists). Use it for timing only: a file that
merely needs isolation should be made hermetic instead.

### When something is missing

A test that needs a tool this machine lacks calls `test_skip`, with only what
is missing:

```bash
if ! command -v fish >/dev/null 2>&1; then
  test_skip "fish is not installed"
fi
```

A skip is not a pass. It has its own counter, and the summary gives the
passed, the failed and the skipped. In CI `tools/ci/check-test-skips.sh`
fails the job on a reason that `tests/allowed-skips.tsv` does not have for
that system. Never print a tick for something that did not run.

`TEST_JOBS=N` is the env-var equivalent of `--jobs N` and lets CI
configure the default without touching the command line.

### Golden snapshot tests (dot CLI output)

`tests/snapshots/` holds blessed outputs for the user-facing `dot`
commands (`dot --help`, `dot version`, `dot doctor`, `dot doctor perf show`,
`dot doctor status`). Closes part of [#881](https://github.com/sebastienrousseau/dotfiles/issues/881).

```bash
# Run the snapshot tests:
bash tests/snapshots/test_snapshots.sh

# Regenerate snapshots after an intentional CLI change:
bash tests/snapshots/update.sh
git diff tests/snapshots/    # review before committing
```

`tests/snapshots/scrub.sh` normalises machine- and time-specific
content (paths under `$HOME`, timestamps, perf timings, memory sizes,
uptime, ANSI colour codes) into stable placeholders so the same
command run on two machines produces the same scrubbed text.

When a snapshot test fails, decide:

- **The change was intentional** — the CLI gained a new line, a
  table reflowed, copy was reworded. Run `update.sh`, review the
  diff, commit the new snapshots alongside the CLI change.
- **The change is a regression** — output broke a downstream parser /
  asciinema recording / screenshot. Fix the CLI, don't regenerate
  the snapshot.

### install.sh fuzz harness

`fuzz/install/fuzz_install.sh` runs `install.sh` against a battery of
adversarial inputs (unknown flags, garbage positionals, symlink
loops in `$HOME`, empty `$PATH`, doubled flags, 4 KB-long arg
strings, NUL bytes in env vars) and asserts each one either
succeeds cleanly or fails fast with a clear non-zero exit — but
never hangs. Closes part of [#881](https://github.com/sebastienrousseau/dotfiles/issues/881).

```bash
bash fuzz/install/fuzz_install.sh
```

Requires `timeout` (Linux) or `gtimeout` (macOS, install via
`brew install coreutils`). Skips itself on systems without either.

The harness already surfaced two real bugs (`-h` alias missing;
unknown positionals triggered a 30 s+ network download attempt) —
both fixed in the same commit that introduced the harness.

CI: `.github/workflows/install-fuzz.yml` runs the harness weekly on
both Linux and macOS, on every PR touching `install.sh` or
`fuzz/install/`, and on manual dispatch.

### Run Individual Test File

```bash
# Source assertions and run directly
source ./tests/framework/assertions.sh
source ./tests/unit/functions/test_extract.sh
print_summary
```

## Test Framework

### Assertions

The framework provides these assertion functions:

| Function | Description |
|----------|-------------|
| `assert_equals expected actual [msg]` | Assert two values are equal |
| `assert_not_equals unexpected actual [msg]` | Assert two values differ |
| `assert_exit_code code command` | Assert command exits with code |
| `assert_output_contains needle command` | Assert output contains string |
| `assert_output_not_contains needle command` | Assert output lacks string |
| `assert_output_matches pattern command` | Assert output matches regex |
| `assert_file_exists path [msg]` | Assert file exists |
| `assert_file_not_exists path [msg]` | Assert file doesn't exist |
| `assert_dir_exists path [msg]` | Assert directory exists |
| `assert_dir_not_exists path [msg]` | Assert directory doesn't exist |
| `assert_true condition [msg]` | Assert condition is true |
| `assert_false condition [msg]` | Assert condition is false |
| `assert_empty value [msg]` | Assert string is empty |
| `assert_not_empty value [msg]` | Assert string is not empty |
| `assert_file_contains file needle [msg]` | Assert file contains text |

### Mocks

The mock library provides utilities for test isolation:

| Function | Description |
|----------|-------------|
| `mock_init` | Initialize mock environment |
| `mock_command name output [exit_code]` | Create mock command |
| `mock_command_spy name [output] [exit_code]` | Create mock that records calls |
| `mock_get_calls name` | Get spy call history |
| `mock_call_count name` | Get number of spy calls |
| `mock_file content [filename]` | Create temp file with content |
| `mock_dir [prefix]` | Create temp directory |
| `mock_archive type [content]` | Create mock archive file |
| `mock_env var_name value` | Set environment variable |
| `mock_cleanup` | Clean up all mocks |

## Writing Tests

### Basic Test Structure

```bash
#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/mocks.sh"

# Source function being tested
source "$REPO_ROOT/defaults/.chezmoitemplates/functions/myfunction.sh"

# Test case
test_start "my_function_basic"
output=$(myfunction "arg" 2>&1)
assert_equals "expected" "$output" "should return expected"

# Another test
test_start "my_function_error"
output=$(myfunction 2>&1)
exit_code=$?
assert_equals "1" "$exit_code" "should fail without args"
```

### Using Mocks

```bash
test_start "function_with_mock"
# Create temp directory
test_dir=$(mock_dir "test")
test_file="$test_dir/file.txt"
echo "content" > "$test_file"

# Run test
result=$(myfunction "$test_file")

# Verify
assert_equals "expected" "$result"

# Cleanup is automatic via trap
```

### Test Naming Convention

- Test files: `test_<domain>_<feature>.sh`
- Test functions: Descriptive names with `test_start`
- Example: `test_start "extract_handles_missing_file"`

## Environment Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `RUN_INTEGRATION` | `0` | Set to `1` to run integration tests |
| `VERBOSE` | `0` | Set to `1` for verbose output |
| `REPO_ROOT` | Auto-detected | Repository root directory |
| `TESTS_DIR` | Auto-detected | Tests directory |

## Test Categories

### Unit Tests

Located in `tests/unit/` organized by domain subdirectories. These test individual functions in isolation.

### Integration Tests

Located in `tests/integration/`. These test complete workflows.

## CI/CD Integration

Add to your CI pipeline:

```yaml
# GitHub Actions example
- name: Run Tests
  run: |
    chmod +x ./tests/framework/test_runner.sh
    ./tests/framework/test_runner.sh

- name: Run Integration Tests
  run: |
    RUN_INTEGRATION=1 ./tests/framework/test_runner.sh
```

## Best Practices

1. **Isolation**: Each test should be independent
2. **Cleanup**: Use mocks that auto-cleanup via traps
3. **No Sleep**: Avoid `sleep` or hardcoded delays
4. **Descriptive Names**: Test names should describe what's being tested
5. **Edge Cases**: Test error conditions, not just happy paths
6. **Security**: Include tests for dangerous input rejection

## Troubleshooting

### Tests Not Found

Ensure test files match the pattern `test_*.sh` and are executable:

```bash
chmod +x tests/unit/*/test_*.sh
chmod +x tests/integration/test_*.sh
```

### Function Not Available

If a test shows "function not available", the source file may not exist:

```bash
# Check if function file exists
ls -la .chezmoitemplates/functions/
```

### Mock Cleanup Issues

If mocks aren't cleaning up, ensure you're not running with `set -e` before mock operations that might fail.

## Contributing

When adding new functions to the dotfiles:

1. Create corresponding test file in the appropriate `unit/<domain>/` subdirectory
2. Test happy path and error conditions
3. Include security-relevant test cases
4. Run full test suite before committing

---

Made with ❤️ by [Sebastien Rousseau](https://sebastienrousseau.com)

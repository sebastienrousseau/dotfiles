#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# tools/ci/drill-newcomer.sh --print: the commands drill A1 runs are the
# README's Install block then its Quick Start block, exactly, and nothing
# else. The drill itself installs into $HOME, so it runs only in CI.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

DRILL="$REPO_ROOT/tools/ci/drill-newcomer.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/drill-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

cat >"$WORK/README.md" <<'EOF'
## Install

Text.

```bash
echo install-one
echo install-two
```

```bash
echo not-the-first-block
```

## Requirements

```bash
echo requirements
```

## Quick Start

```bash
echo quick-one
```

## Later

```bash
echo later
```
EOF

test_start "prints_install_then_quick_start"
out="$(DRILL_README="$WORK/README.md" bash "$DRILL" --print)"
assert_equals $'echo install-one\necho install-two\necho quick-one' "$out" \
  "the first bash block of each section, in order, nothing else"

test_start "a_missing_block_fails"
cat >"$WORK/no-quick.md" <<'EOF'
## Install

```bash
echo x
```
EOF
rc=0
out="$(DRILL_README="$WORK/no-quick.md" bash "$DRILL" --print 2>&1)" || rc=$?
assert_equals "1" "$rc" "no Quick Start block fails"
assert_contains "no bash block" "$out" "and says why"

# DRILL_INSTALLER: a release pull request's README pins an installer that
# is not published yet; the drill copies the branch's file in place of the
# download, and the README's digest check still runs.
cat >"$WORK/pinned.md" <<'EOF'
## Install

```bash
installer_dir="$(mktemp -d)" && curl -fsSLo "$installer_dir/dotfiles-install.sh" https://github.com/o/r/releases/download/v9.9.9/dotfiles-install-9.9.9.sh
echo "abc  $installer_dir/dotfiles-install.sh" | sha256sum -c - && bash "$installer_dir/dotfiles-install.sh"
```

## Quick Start

```bash
dot doctor
```
EOF

test_start "local_installer_replaces_only_the_download"
out="$(DRILL_INSTALLER=/repo/install.sh DRILL_README="$WORK/pinned.md" bash "$DRILL" --print)"
assert_contains "cp \"/repo/install.sh\" \"\$installer_dir/dotfiles-install.sh\"" "$out" "the download becomes a copy"
assert_contains "echo \"abc  \$installer_dir/dotfiles-install.sh\" | sha256sum -c -" "$out" "the digest check stays"
assert_equals "" "$(grep curl <<<"$out" || true)" "nothing is downloaded"

test_start "local_installer_refuses_a_block_without_a_download"
rc=0
out="$(DRILL_INSTALLER=/repo/install.sh DRILL_README="$WORK/README.md" bash "$DRILL" --print 2>&1)" || rc=$?
assert_equals "1" "$rc" "nothing to replace fails rather than running the README unchanged"
assert_contains "no installer download to replace" "$out" "and says why"

# DRILL_REPIN: a branch that changes install.sh between releases has a README
# that still pins the last release's digest; the drill then checks the copy
# against the branch's own file.
test_start "a_branch_installer_is_checked_against_its_own_digest"
echo "echo branch" >"$WORK/branch-install.sh"
digest="$(sha256sum "$WORK/branch-install.sh" 2>/dev/null || shasum -a 256 "$WORK/branch-install.sh")"
printf '## Install\n\n```bash\ncurl -fsSLo "$installer_dir/dotfiles-install.sh" https://x/i.sh\necho "%s  f" | sha256sum -c -\n```\n\n## Quick Start\n\n```bash\ndot doctor\n```\n' \
  "$(printf 'a%.0s' {1..64})" >"$WORK/repin.md"
out="$(DRILL_REPIN=1 DRILL_INSTALLER="$WORK/branch-install.sh" DRILL_README="$WORK/repin.md" bash "$DRILL" --print)"
assert_contains "echo \"${digest%% *}  f\" | sha256sum -c -" "$out" "the branch file's digest"
out="$(DRILL_INSTALLER="$WORK/branch-install.sh" DRILL_README="$WORK/repin.md" bash "$DRILL" --print)"
assert_contains "$(printf 'a%.0s' {1..64})" "$out" "without it the README's digest stays"

# --stages: the time each provisioning script took, for the job summary.
test_start "stages_lists_the_slow_scripts_first"
out="$(printf '%s\n' '   → run_onchange_10-x.sh' '   ← run_onchange_10-x.sh (rc=0, 72s)' \
  '   ← run_onchange_15-y.sh.tmpl (rc=0, 119s)' '   ← run_onchange_27-z.sh (rc=3, 9s)' \
  '   ← run_onchange_30-n.sh (rc=0, 0s)' '   ← run_onchange_15-y.sh.tmpl (rc=0, 119s)' 'drill: dot doctor --json reports 0 failure(s); 210s of a 300s budget' |
  bash "$DRILL" --stages)"
assert_equals "| 15-y | 119 | ok |
| 10-x | 72 | ok |
| 27-z | 9 | failed (3) |" "$(grep -E '^\| [0-9]' <<<"$out")" "slowest first, each once, no zeros, a failure is marked"
assert_contains "210s of a 300s budget" "$out" "and the verdict"

# An option it did not know used to run the drill, and on a workstation that
# installed the dotfiles over the ones in use. This README only makes a mark.
printf '## Install\n\n```bash\ntouch "%s/ran"\nexit 3\n```\n\n## Quick Start\n\n```bash\n:\n```\n' "$WORK" >"$WORK/mark.md"
# attempt [VAR=value...] -- [arg...]: run the drill on it, outside CI.
attempt() {
  local vars=()
  while [[ "$1" != -- ]]; do vars+=("$1") && shift; done
  shift
  rm -f "$WORK/ran"
  rc=0
  out="$(env -u GITHUB_ACTIONS -u DRILL_DISPOSABLE DRILL_README="$WORK/mark.md" ${vars[@]+"${vars[@]}"} \
    bash "$DRILL" "$@" 2>&1 </dev/null)" || rc=$?
}

test_start "an_unknown_option_runs_nothing"
attempt DRILL_DISPOSABLE=1 -- --no-such-option
assert_equals "2" "$rc" "it is a usage error"
assert_false "[ -e '$WORK/ran' ]" "even on a disposable machine"

test_start "a_workstation_is_refused"
attempt --
assert_equals "2" "$rc" "outside CI the drill refuses"
assert_contains "DRILL_DISPOSABLE=1" "$out" "and says how to run it on purpose"
assert_false "[ -e '$WORK/ran' ]" "nothing ran"

test_start "a_disposable_machine_runs_it"
attempt DRILL_DISPOSABLE=1 --
assert_true "[ -e '$WORK/ran' ]" "the README's commands ran"
attempt GITHUB_ACTIONS=true --
assert_true "[ -e '$WORK/ran' ]" "and in CI"

# dot doctor exits 1 when something is wrong, which once ended the drill
# without a word on what.
test_start "an_unhealthy_machine_is_explained"
mkdir -p "$WORK/sick/.local/bin"
printf '#!/bin/sh\necho %s\nexit 1\n' \
  "'{\"failures\":1,\"results\":[{\"check\":\"rg\",\"status\":\"fail\"}]}'" >"$WORK/sick/.local/bin/dot"
chmod +x "$WORK/sick/.local/bin/dot"
printf '## Install\n\n```bash\n:\n```\n\n## Quick Start\n\n```bash\n:\n```\n' >"$WORK/mark.md"
attempt DRILL_DISPOSABLE=1 HOME="$WORK/sick" --
assert_equals "1" "$rc" "it fails the drill"
assert_contains "failed: rg" "$out" "and names what is wrong"

test_start "repository_readme_has_both_blocks"
out="$(bash "$DRILL" --print)"
assert_contains "bash \"\$installer_dir/dotfiles-install.sh\"" "$out" "the verified installer runs"
assert_contains "dot doctor" "$out" "then the Quick Start commands"

# --judge ELAPSED: the verdict on a `dot doctor --json` report.
judge() {
  rc=0
  out="$(printf '%s' "$2" | DRILL_BUDGET=300 bash "$DRILL" --judge "$1" 2>&1)" || rc=$?
}
CLEAN='{"status":"healthy","failures":0,"warnings":1,"results":[]}'
FAILED='{"status":"degraded","failures":2,"results":[{"name":"zsh","status":"fail"},{"name":"git","status":"ok"},{"name":"mise","status":"error"}]}'

test_start "judge_passes_a_clean_report_in_budget"
judge 120 "$CLEAN"
assert_equals "0" "$rc" "no failures within 300s passes"
assert_contains "drill: passed" "$out" "and says so"

test_start "judge_fails_a_report_with_failures"
judge 120 "$FAILED"
assert_equals "1" "$rc" "doctor failures fail the drill"
assert_contains "failed: zsh" "$out" "each failed check is named"
assert_contains "failed: mise" "$out" "errors count as failures"
assert_equals "" "$(grep -F 'failed: git' <<<"$out")" "a passing check is not listed"

test_start "judge_fails_over_budget"
judge 301 "$CLEAN"
assert_equals "1" "$rc" "a clean report past the budget fails"
assert_contains "over the 300s budget" "$out" "and says why"

test_start "judge_passes_at_the_budget"
judge 300 "$CLEAN"
assert_equals "0" "$rc" "exactly the budget passes"

# What the installer did not wait for ends after the budget is judged: the
# drill waits for it, and the doctor must still find nothing wrong. Install
# starts a "setup" that ends after $LASTS seconds; dot answers from a file.
mkdir -p "$WORK/h/.local/bin" "$WORK/h/state/dot/provision"
S="$WORK/h/state/dot/provision"
printf '#!/bin/sh\n[ -e "%s/result" ] && cat "%s/after" || cat "%s/during"\n' "$S" "$WORK" "$WORK" >"$WORK/h/.local/bin/dot"
chmod +x "${WORK:?}/h/.local/bin/dot"
cat >"$WORK/slow.md" <<EOF
## Install

\`\`\`bash
bash "$WORK/setup.sh" >/dev/null 2>&1 &
sleep 0.5
\`\`\`

## Quick Start

\`\`\`bash
:
\`\`\`
EOF
cat >"$WORK/setup.sh" <<EOF
source "$REPO_ROOT/lib/dot/provision-state.sh"
echo "\$\$ \$(provision_born "\$\$")" >"$S/run"
sleep "\$LASTS"
echo "   ← run_onchange_15-ai.sh (rc=0, 9s)" >"$S/log"
echo 0 >"$S/result"
EOF
echo run_onchange_15-ai.sh >"$S/plan"
background() {
  rm -f "${S:?}/result" "${S:?}/run"
  : >"$S/status"
  printf '%s' "$CLEAN" >"$WORK/during"
  printf '%s' "$2" >"$WORK/after"
  attempt DRILL_DISPOSABLE=1 HOME="$WORK/h" XDG_STATE_HOME="$WORK/h/state" DRILL_README="$WORK/slow.md" LASTS="$1" DRILL_FINISH="$3" --
}

test_start "the_rest_is_waited_for_after_the_verdict"
background 3 "$CLEAN" 60
assert_equals "0" "$rc" "it ends, with nothing missing"
assert_contains "drill: passed" "$out" "the budget was judged before"
assert_contains "still installing in the background: ai" "$out" "what was left is named"
assert_contains "← run_onchange_15-ai.sh (rc=0, 9s)" "$out" "how it ended is shown"

test_start "a_failure_found_after_the_rest_fails_the_drill"
background 3 "$FAILED" 60
assert_equals "1" "$rc" "though it passed within the budget"
assert_contains "failed: zsh" "$out" "and is named"
assert_contains "once everything is installed" "$out" "with when it was found"

test_start "a_setup_that_never_ends_fails_the_drill"
background 8 "$CLEAN" 1
assert_equals "1" "$rc" "it is given up on"
assert_contains "not finished after" "$out" "and says so"

# --await URL: on a published release the drill starts at once, while the
# installer is uploaded by the packaging workflow about 20 s later (v0.2.555:
# drill 404 at 18:57:10, asset at 18:57:29). It waits for the asset.
# A curl stub answers 404 for the first $AVAILABLE_AFTER calls, then 200;
# a sleep stub records each wait, which comes between tries only.
mkdir -p "$WORK/bin"
cat >"$WORK/bin/curl" <<'EOF'
#!/usr/bin/env bash
n=$(($(cat "$CALLS" 2>/dev/null || echo 0) + 1))
echo "$n" >"$CALLS"
((n > AVAILABLE_AFTER))
EOF
cat >"$WORK/bin/sleep" <<'EOF'
#!/bin/sh
echo "$1" >>"$SLEEPS"
EOF
chmod +x "$WORK/bin/curl" "$WORK/bin/sleep"
await() {
  rc=0
  : >"$WORK/calls"
  : >"$WORK/sleeps"
  out="$(PATH="$WORK/bin:$PATH" CALLS="$WORK/calls" SLEEPS="$WORK/sleeps" AVAILABLE_AFTER="$1" \
    DRILL_AWAIT_TRIES=5 DRILL_AWAIT_INTERVAL=7 bash "$DRILL" --await https://x/i.sh 2>&1)" || rc=$?
}

test_start "await_waits_for_an_installer_uploaded_after_the_release"
await 2
assert_equals "0|3" "$rc|$(cat "$WORK/calls")" "two 404s, then found on the third try"
assert_equals "7 7" "$(tr '\n' ' ' <"$WORK/sleeps" | sed 's/ $//')" "a 7 s wait after each 404"
assert_contains "https://x/i.sh is published" "$out" "and says so"

test_start "await_gives_up_after_its_tries"
await 99
assert_equals "1|5" "$rc|$(cat "$WORK/calls")" "five tries, then a failure"
assert_equals "4" "$(wc -l <"$WORK/sleeps" | tr -d ' ')" "a wait between tries, none after the last"
assert_contains "https://x/i.sh is still not published" "$out" "naming the missing installer"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

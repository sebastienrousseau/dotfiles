#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash disable=SC1090,SC1091,SC2034
#
# feature_matrix_lib.sh — shared harness for the FEATURE-MATRIX regression
# suite (tests/regression/test_feature_matrix_*.sh).
#
# Lives in tests/framework/ rather than tests/regression/ for two reasons:
# it is shared test infrastructure like assertions.sh and mocks.sh, and
# docs/NAMING_CONVENTIONS.md requires every .sh under tests/{unit,integration,
# regression} to be named test_*.sh — which this is not, and must not be,
# since the runner would then execute a library as a suite.
#
# Every row of docs/reference/FEATURE-MATRIX.md names a test function that
# lives in one of the test_feature_matrix_*.sh files and is verified to exist
# by scripts/qa/check-feature-matrix.sh. This library gives those functions a
# uniform way to run the real `dot` CLI against a sandboxed HOME/XDG and
# assert on exit code and output.
#
# Safety model
# ------------
#   * HOME and all four XDG dirs point inside a mktemp -d sandbox.
#   * $HOME/.dotfiles symlinks to the repo so source-dir probes resolve.
#   * A stub `chezmoi` (and other host-mutating binaries) shadow the real
#     ones on PATH, so nothing reaches the user's machine.
#   * No network: commands that would egress are recorded "unmeasurable" in
#     the matrix and covered by a --help smoke test instead.
#
# Some commands resolve their WRITE target through lib/dot/utils.sh's
# resolve_source_dir, which probes the location of the sourced library BEFORE
# $CHEZMOI_SOURCE_DIR and $HOME. A sandboxed HOME does not protect the
# checkout from those:
#
#     dot fleet namespace set      -> <repo>/defaults/.chezmoidata.toml
#     dot fleet policy set         -> <repo>/defaults/dot_config/.../agent-profiles.json
#
# `fm_repo_copy` exists for those: it materialises a ~1 MB subset of the repo
# in the sandbox so the write lands there.
#
# `dot theme set` is NOT in that list, despite an earlier note here saying so.
# plugins/theme/libexec/switch.sh and plugins/theme/libexec/dot-theme-sync resolve the data file from
# CHEZMOI_SOURCE_DIR, then $HOME/.dotfiles, then $HOME/.local/share/chezmoi,
# and refuse when none exists — verified by pointing $HOME/.dotfiles at a
# synthetic tree while running the checkout's bin/dot: the synthetic tree was
# written, the checkout was not. It reaches the checkout HERE only because
# this harness points both CHEZMOI_SOURCE_DIR and $HOME/.dotfiles at it. It
# also drives the real OS appearance, which is why it stays a smoke row.

# shellcheck source=trace_env.sh
source "${BASH_SOURCE[0]%/*}/trace_env.sh"

[[ "${_DOT_LIB_FEATURE_MATRIX_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_FEATURE_MATRIX_LOADED=1

FM_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$FM_LIB_DIR/../.." && pwd)}"
source "$FM_LIB_DIR/assertions.sh"

FM_DOT="$REPO_ROOT/bin/dot"

# Per-invocation results, refreshed by fm_run.
FM_RC=0
FM_OUT=""
FM_ERR=""

# Default wall-clock budget for one `dot` invocation. Generous: the reliability
# suite runs files in parallel on contended CI runners, and this is a hang
# guard, not a performance gate (benches owns those).
FM_TIMEOUT="${FM_TIMEOUT:-120}"

# ---------------------------------------------------------------------------
# Sandbox
# ---------------------------------------------------------------------------

# fm_sandbox_setup — build the sandboxed HOME and export the environment.
# Call once near the top of a test file, with `trap fm_sandbox_teardown EXIT`.
fm_sandbox_setup() {
  # The HOME and checkout the sandbox must never reach; fm_assert_isolated
  # compares against these.
  FM_REAL_HOME="${FM_REAL_HOME:-$HOME}"
  FM_REAL_REPO="$(cd "$REPO_ROOT" && pwd -P)"
  FM_SANDBOX="$(mktemp -d -t dot-fm.XXXXXX)"
  export FM_SANDBOX

  mkdir -p \
    "$FM_SANDBOX/.config" \
    "$FM_SANDBOX/.local/share" \
    "$FM_SANDBOX/.local/state" \
    "$FM_SANDBOX/.cache" \
    "$FM_SANDBOX/run" \
    "$FM_SANDBOX/bin" \
    "$FM_SANDBOX/work"

  ln -sfn "$REPO_ROOT" "$FM_SANDBOX/.dotfiles"

  export HOME="$FM_SANDBOX"
  export XDG_CONFIG_HOME="$FM_SANDBOX/.config"
  export XDG_DATA_HOME="$FM_SANDBOX/.local/share"
  export XDG_STATE_HOME="$FM_SANDBOX/.local/state"
  export XDG_CACHE_HOME="$FM_SANDBOX/.cache"
  # zsh reads $ZDOTDIR before $HOME: a developer's exported ZDOTDIR would
  # run their real zshrc against this sandbox (health.sh's `zsh -i -c exit`
  # never returned under it).
  unset ZDOTDIR
  # XDG_RUNTIME_DIR matters as much as the other four, and is easy to miss
  # because most commands never touch it. plugins/doctor/libexec/rollback.sh locks
  # "${XDG_RUNTIME_DIR:-/tmp}/dotfiles-rollback.lock", so leaving it unset
  # sends that lock to a machine-global /tmp path shared by every test
  # process the runner has in flight. When another one holds it, `flock -n`
  # fails and rollback warns "Already running" and exits 0 — a rc the test
  # accepts and output it does not, which is exactly how
  # fm_rollback_clean_reports failed on CI while passing everywhere else.
  # It never reproduced on macOS because stock macOS has no `flock`, so the
  # whole locking block is skipped there.
  export XDG_RUNTIME_DIR="$FM_SANDBOX/run"
  # mise exports DOT_BUILD_ROOT at the host's build caches; `dot doctor`
  # sizes that directory (P9), so it must point inside the sandbox too.
  unset DOT_BUILD_ROOT
  export CHEZMOI_SOURCE_DIR="$REPO_ROOT"

  # Deterministic, non-interactive, machine-readable output.
  export NO_COLOR=1
  export DOTFILES_SHOW_LOGO=0
  export DOTFILES_NO_TUI=1
  export DOTFILES_NONINTERACTIVE=1
  export DOT_OPENER=true
  export BROWSER=true
  export EDITOR=true
  export VISUAL=true
  export GIT_EDITOR=true
  export PAGER=cat
  # Keep git out of the developer's real config (dot keys sign-check reads it).
  export GIT_CONFIG_GLOBAL="$FM_SANDBOX/.gitconfig"
  export GIT_CONFIG_NOSYSTEM=1
  : >"$FM_SANDBOX/.gitconfig"

  # Host-mutating binaries are shadowed before anything else on PATH. `chezmoi`
  # is a no-op success so read-only chezmoi wrappers (status/diff/apply
  # --dry-run) exercise our code rather than the real tool.
  fm_stub chezmoi 'exit 0'
  fm_stub sudo 'exit 0'
  fm_stub open 'exit 0'
  fm_stub xdg-open 'exit 0'
  fm_stub osascript 'exit 0'
  fm_stub defaults 'exit 0'
  fm_stub gsettings 'exit 0'
  fm_stub systemctl 'exit 0'
  fm_stub gum 'exit 1'

  export PATH="$FM_SANDBOX/bin:$PATH"

  cd "$FM_SANDBOX/work" || return 1
}

# fm_sandbox_isolate — give the sandbox its own copy of the checkout, for
# rows that delete or rewrite the source dir (uninstall, chaos, rollback).
# By default $HOME/.dotfiles symlinks to the real repo, and the 2026-09-24
# incident showed what a destructive command does through that: uninstall
# purged the real ~/.dotfiles. Here the working tree (tracked and untracked,
# never ignored) is copied and committed into a fresh git repo, so tests see
# uncommitted changes and rollback still has history. The commit counts as
# pushed: uninstall keeps a checkout with work that is on no remote. `dot`,
# CHEZMOI_SOURCE_DIR and $HOME/.dotfiles all point at the copy. Call after fm_sandbox_setup.
fm_sandbox_isolate() {
  local copy="$FM_SANDBOX/.dotfiles"
  rm -f "$copy"
  mkdir -p "$copy"
  (cd "$REPO_ROOT" && git ls-files -z --cached --others --exclude-standard) |
    (cd "$REPO_ROOT" && tar --null -T - -cf -) | (cd "$copy" && tar -xf - && cat >/dev/null) || return 1
  git -C "$copy" init -q &&
    git -C "$copy" add -A &&
    git -C "$copy" -c user.name=fm -c user.email=fm@example.invalid \
      -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q -m "fm snapshot" &&
    git -C "$copy" update-ref refs/remotes/origin/main HEAD || return 1
  export CHEZMOI_SOURCE_DIR="$copy"
  FM_DOT="$copy/bin/dot"
  fm_assert_isolated
}

# fm_assert_isolated — fail closed unless every path a destructive command
# can resolve is inside the sandbox: HOME, the XDG dirs, $HOME/.dotfiles,
# CHEZMOI_SOURCE_DIR and the dot binary. Exits the test file, so a broken
# setup can never fall through to running the command.
fm_assert_isolated() {
  local p real why=""
  for p in "$HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" \
    "$XDG_CACHE_HOME" "$HOME/.dotfiles" "$CHEZMOI_SOURCE_DIR" "$(dirname "$FM_DOT")"; do
    real="$(cd "$p" 2>/dev/null && pwd -P)" || {
      why="$p does not exist"
      break
    }
    case "$real/" in
      "$(cd "$FM_SANDBOX" && pwd -P)"/*) ;;
      *)
        why="$p resolves outside the sandbox ($real)"
        break
        ;;
    esac
    if [[ "$real" == "$FM_REAL_REPO" || "$real" == "$FM_REAL_HOME" ]]; then
      why="$p resolves to the real checkout or HOME ($real)"
      break
    fi
  done
  if [[ -n "$why" ]]; then
    printf 'fm_assert_isolated: refusing to continue: %s\n' "$why" >&2
    exit 97
  fi
}

# fm_chezmoi_source DIR — chezmoi names DIR as its source, which is the checkout
# restore and git-reset work on.
fm_chezmoi_source() {
  fm_stub chezmoi "[[ \$1 != source-path ]] || printf '%s\n' '$1'"
}

fm_sandbox_teardown() {
  [[ -n "${FM_SANDBOX:-}" && -d "$FM_SANDBOX" ]] || return 0
  cd /tmp || true
  rm -rf "$FM_SANDBOX"
}

# fm_stub <name> <body> — put an executable shim named <name> at the front of
# PATH. The body is bash, and receives the real argv.
fm_stub() {
  local name="$1" body="$2"
  {
    printf '#!/usr/bin/env bash\n'
    printf '%s\n' "$body"
  } >"$FM_SANDBOX/bin/$name"
  chmod +x "$FM_SANDBOX/bin/$name"
}

# fm_path_without <tool>… — echo a PATH on which the named tools do not
# resolve but everything else still does, so a row can run dot as a host
# that lacks them (rg, lsblk). Every directory on the current PATH is
# mirrored by symlink into one shadow directory — first hit wins, as PATH
# lookup does — the named tools are removed from it, and the sandbox stub
# directory stays in front so fm_stub shims still apply. Dropping whole
# PATH entries would not do: on the Ubuntu runners rg lives in /usr/bin
# next to everything else. Only executable files are mirrored, as PATH lookup
# skips anything else: a directory named like a command (a .NET tool dir's
# `tr/` resource folder) must not shadow the real one further down.
fm_path_without() {
  local shadow="$FM_SANDBOX/path-without-$1" dir tool f
  local -a files
  rm -rf "$shadow"
  mkdir -p "$shadow"
  local IFS=:
  for dir in $PATH; do
    [[ -d "$dir" && "$dir" != "$FM_SANDBOX/bin" ]] || continue
    files=()
    for f in "$dir"/*; do
      # First hit wins: an earlier directory's link is already in the shadow.
      [[ -f "$f" && -x "$f" && ! -L "$shadow/${f##*/}" ]] || continue
      files+=("$f")
    done
    ((${#files[@]})) && { ln -s "${files[@]}" "$shadow/" 2>/dev/null || true; }
  done
  for tool in "$@"; do
    rm -f "$shadow/$tool"
  done
  printf '%s\n' "$FM_SANDBOX/bin:$shadow"
}

# fm_repo_copy — materialise a minimal writable copy of the repo inside the
# sandbox and echo its path. For the handful of subcommands that write into
# the source tree (see the header). Only the subset those commands read is
# copied, so this stays about 1 MB rather than the whole checkout.
fm_repo_copy() {
  local dest="${1:-$FM_SANDBOX/repo}"
  [[ -d "$dest" ]] && {
    printf '%s\n' "$dest"
    return 0
  }
  mkdir -p "$dest/defaults/dot_config" "$dest/scripts"
  trace_copy "$REPO_ROOT/bin" "$dest/bin"
  trace_copy "$REPO_ROOT/lib" "$dest/lib"
  trace_copy "$REPO_ROOT/scripts/dot" "$dest/scripts/dot"
  trace_copy "$REPO_ROOT/plugins" "$dest/plugins"
  trace_copy "$REPO_ROOT/scripts/lib" "$dest/scripts/lib" 2>/dev/null || true
  trace_copy "$REPO_ROOT/defaults/dot_config/dotfiles" "$dest/defaults/dot_config/dotfiles"
  trace_copy "$REPO_ROOT/defaults/.chezmoidata.toml" "$dest/defaults/.chezmoidata.toml"
  trace_copy "$REPO_ROOT/.chezmoiroot" "$dest/.chezmoiroot"
  trace_copy "$REPO_ROOT/CLAUDE.md" "$dest/CLAUDE.md" 2>/dev/null || true
  if [[ -d "$REPO_ROOT/.well-known" ]]; then
    trace_copy "$REPO_ROOT/.well-known" "$dest/.well-known"
  fi
  printf '%s\n' "$dest"
}

# fm_repo_copy_aliases — a second, heavier copy that also carries
# plugins/shell (the alias manifest and cheatsheet generators) and the
# chezmoi-tracked alias templates they read. Kept separate from fm_repo_copy
# because `dot config check` walks whatever is in the tree it is pointed at, and
# dragging .chezmoitemplates into the lint copy tripled that row's runtime.
fm_repo_copy_aliases() {
  local dest="$FM_SANDBOX/repo-aliases"
  [[ -d "$dest" ]] && {
    printf '%s\n' "$dest"
    return 0
  }
  fm_repo_copy "$dest" >/dev/null
  trace_copy "$REPO_ROOT/plugins/shell" "$dest/plugins/shell" 2>/dev/null || true
  trace_copy "$REPO_ROOT/defaults/.chezmoitemplates" "$dest/defaults/.chezmoitemplates" 2>/dev/null || true
  printf '%s\n' "$dest"
}

# ---------------------------------------------------------------------------
# Invocation
# ---------------------------------------------------------------------------

# fm_run <args…> — run `dot <args…>` under the sandbox. Populates FM_RC,
# FM_OUT (stdout) and FM_ERR (stderr). Never fails the caller, so a test can
# assert on a non-zero exit code.
fm_run() {
  fm_run_bin "$FM_DOT" "$@"
}

# fm_run_route <module> <route> <args…> — run a route's command module the
# way bin/dot dispatches it, past the names layer. For routes whose old name
# is retired with no new spelling (ADR-020: chaos, smoke-test, keys,
# health-check), which stay in routes.txt until extraction.
fm_run_route() {
  local root module f
  root="$(dirname "$FM_DOT")/.."
  module="$root/scripts/dot/commands/$1.sh"
  shift
  # A module that moved into a plugin (P2.1) lives in its libexec/.
  if [[ ! -e "$module" ]]; then
    for f in "$root"/plugins/*/libexec/"${module##*/}"; do
      [[ -e "$f" ]] && module="$f"
    done
  fi
  fm_run_bin "$module" "$@"
}

# fm_run_bin <dot-path> <args…> — same, against a specific dispatcher (used
# with fm_repo_copy so writes land in the sandbox copy).
fm_run_bin() {
  local bin="$1"
  shift
  # What moves a branch or replaces a checkout's files runs only from a copy:
  # on 2026-12-29 a changed git-reset took CHEZMOI_SOURCE_DIR, which names the
  # real checkout, stashed a day's work in it and reset its branch.
  case " $* " in
    *" git-reset "* | *" restore --git "* | *" restore -g "*) fm_assert_isolated ;;
  esac
  local out_file err_file in_file=/dev/null
  out_file="$(mktemp)"
  err_file="$(mktemp)"
  # FM_STDIN, when set, is what the command reads (answers to a prompt);
  # otherwise stdin is /dev/null so nothing can block on a read.
  if [[ -n "${FM_STDIN:-}" ]]; then
    in_file="$(mktemp)"
    printf '%s\n' "$FM_STDIN" >"$in_file"
  fi
  FM_RC=0
  run_with_timeout "$FM_TIMEOUT" bash "$bin" "$@" \
    >"$out_file" 2>"$err_file" <"$in_file" || FM_RC=$?
  FM_OUT="$(cat "$out_file")"
  FM_ERR="$(cat "$err_file")"
  rm -f "$out_file" "$err_file"
  [[ "$in_file" == /dev/null ]] || rm -f "$in_file"
  return 0
}

# ---------------------------------------------------------------------------
# Assertions
#
# Each helper starts its own test case, so one matrix row's function body
# reads as a short list of expectations.
# ---------------------------------------------------------------------------

fm_pass() {
  TESTS_PASSED=$((TESTS_PASSED + 1))
  printf '  \033[0;32m✓\033[0m %s%s\n' "$CURRENT_TEST" "${1:+: $1}"
}

fm_fail() {
  TESTS_FAILED=$((TESTS_FAILED + 1))
  printf '  \033[0;31m✗\033[0m %s: %s\n' "$CURRENT_TEST" "${1:-failed}"
  if [[ -n "${FM_ERR:-}" ]]; then
    printf '%s\n' "$FM_ERR" | head -3 | sed 's/^/        stderr: /'
  fi
  if [[ -n "${FM_OUT:-}" ]]; then
    printf '%s\n' "$FM_OUT" | head -3 | sed 's/^/        stdout: /'
  fi
}

# fm_expect_rc <expected> — assert the last fm_run exit code.
fm_expect_rc() {
  local want="$1"
  if [[ "$FM_RC" == "$want" ]]; then
    fm_pass "rc=$FM_RC"
  else
    fm_fail "expected rc=$want, got rc=$FM_RC"
  fi
}

# fm_expect_rc_in <code…> — assert the exit code is one of several. For
# commands whose result legitimately depends on the host (a scorecard that
# signals "not perfect" with rc=1, say).
fm_expect_rc_in() {
  local code
  for code in "$@"; do
    if [[ "$FM_RC" == "$code" ]]; then
      fm_pass "rc=$FM_RC"
      return 0
    fi
  done
  fm_fail "expected rc in [$*], got rc=$FM_RC"
}

# fm_expect_out <substring> — assert stdout contains a literal substring.
fm_expect_out() {
  if [[ "$FM_OUT" == *"$1"* ]]; then
    fm_pass
  else
    fm_fail "stdout does not contain '$1'"
  fi
}

# fm_expect_any <substring…> — assert stdout+stderr contains at least one of
# the given literals. Use when the wording differs by platform or tool
# availability but the command must still say *something* specific.
fm_expect_any() {
  local needle
  for needle in "$@"; do
    if [[ "$FM_OUT$FM_ERR" == *"$needle"* ]]; then
      fm_pass
      return 0
    fi
  done
  fm_fail "neither of [$*] found in output"
}

# fm_expect_err <substring> — assert stderr (or stdout, since the UI helpers
# write errors to both depending on the caller) contains a literal.
fm_expect_err() {
  if [[ "$FM_ERR$FM_OUT" == *"$1"* ]]; then
    fm_pass
  else
    fm_fail "no '$1' on stderr/stdout"
  fi
}

# fm_expect_stderr <substring> — assert stderr alone contains a literal and
# stdout does not: an error or usage message is a diagnostic (ADR-020 N14).
fm_expect_stderr() {
  if [[ "$FM_ERR" != *"$1"* ]]; then
    fm_fail "no '$1' on stderr"
  elif [[ "$FM_OUT" == *"$1"* ]]; then
    fm_fail "'$1' leaked onto stdout"
  else
    fm_pass
  fi
}

# fm_expect_out_matches <ere> — assert stdout matches an extended regex.
fm_expect_out_matches() {
  # grep without -q reads all of its input, so printf never writes into a
  # closed pipe (where SIGPIPE is ignored that prints "write error").
  if printf '%s' "$FM_OUT" | grep -E "$1" >/dev/null; then
    fm_pass
  else
    fm_fail "stdout does not match /$1/"
  fi
}

# fm_expect_nonempty — assert the command printed something on stdout.
# NOTE on the test below: it looks like a job for "${FM_OUT// /}", and that is
# what it used to be. Do not go back. bash 3.2 — which is /bin/bash on the
# macOS runners — implements pattern substitution over a large string
# quadratically: on the 176 KB `dot shell alias list` output it had not finished
# after two minutes, where bash 5.3 takes 11s. That ran inside the test shell,
# not inside a `dot` invocation, so FM_TIMEOUT never applied to it, and the
# whole macOS regression tier sat silent until the job's six-hour ceiling
# cancelled it. A single anchored glob asks the same question — "is there a
# non-whitespace character in here?" — in one pass, and measures 0s on both
# 3.2 and 5.3.
fm_expect_nonempty() {
  if [[ "$FM_OUT" == *[![:space:]]* ]]; then
    fm_pass "$(printf '%s' "$FM_OUT" | wc -l | tr -d ' ') line(s)"
  else
    fm_fail "stdout was empty"
  fi
}

# fm_expect_json — assert stdout is a single valid JSON document. Skips (as a
# pass) when jq is unavailable, since that is a gap in the runner's toolbox
# rather than a regression in the CLI.
fm_expect_json() {
  if ! command -v jq >/dev/null 2>&1; then
    test_skip "jq is not installed"
    return 0
  fi
  if printf '%s' "$FM_OUT" | jq -e . >/dev/null 2>&1; then
    fm_pass "valid JSON"
  else
    fm_fail "stdout is not valid JSON"
  fi
}

# fm_expect_file <path> — assert a path exists (a command's write landed).
fm_expect_file() {
  if [[ -e "$1" ]]; then
    fm_pass
  else
    fm_fail "expected path to exist: $1"
  fi
}

# fm_expect_no_forbidden — assert stderr carries none of the breakage
# signatures the 2026-07 command audit turned up. Cheap to apply everywhere.
FM_FORBIDDEN=(
  "No such file or directory"
  "unbound variable"
  "command not found"
  "Could not open file"
  "syntax error"
)
fm_expect_no_forbidden() {
  local pattern
  for pattern in "${FM_FORBIDDEN[@]}"; do
    if [[ "$FM_ERR" == *"$pattern"* ]]; then
      # A genuinely absent third-party binary is the runner's toolbox, not a
      # regression: only fail when the named command actually resolves.
      if [[ "$pattern" == "command not found" ]]; then
        local missing
        missing="$(printf '%s' "$FM_ERR" |
          sed -nE 's/.*: ([A-Za-z0-9_.+-]+): command not found.*/\1/p' | head -1)"
        if [[ -n "$missing" ]] && ! command -v "$missing" >/dev/null 2>&1; then
          continue
        fi
      fi
      fm_fail "stderr contains '$pattern'"
      return 0
    fi
  done
  fm_pass
}

# ---------------------------------------------------------------------------
# Smoke coverage for rows the matrix records as unmeasurable
# ---------------------------------------------------------------------------

# fm_spelling <words…> — the ADR-020 spelling of an old name, from
# lib/dot/data/commands.txt: the longest old route (leg record) the words
# start with, else the alias target; anything else unchanged. Old
# names exit 127 from their release, so the matrix calls the new spelling.
fm_spelling() {
  awk -F'|' -v words="$*" '
    $1 == "alias" && $3 != "shortcut" { dep[$2] = $4 }
    $1 == "leg" && $2 != $3 { leg[$2] = $3 }
    END {
      n = split(words, w, " ")
      if (!(w[1] in dep)) { print words; exit }
      for (k = n; k >= 1; k--) {
        key = w[1]
        for (i = 2; i <= k; i++) key = key " " w[i]
        if (key in leg) { out = leg[key]; break }
      }
      if (out == "") { out = dep[w[1]]; k = 1 }
      for (i = k + 1; i <= n; i++) out = out " " w[i]
      print out
    }' "$REPO_ROOT/lib/dot/data/commands.txt"
}

# fm_smoke <cmd…> — the integration-smoke contract every "unmeasurable" row
# still has to satisfy: `dot <cmd> --help` exits 0 and prints usage for the
# right command, WITHOUT performing the command's real (destructive, network,
# or interactive) work. This is the universal --help intercept in bin/dot, so
# it is safe for every command including `dot config uninstall` and `dot chaos`.
fm_smoke() {
  local label
  label="$(printf '%s' "$*" | tr ' /-' '___')"
  test_start "fm_smoke_help_${label}"
  local spelling
  spelling="$(fm_spelling "$@")"
  # shellcheck disable=SC2086 # the spelling is words
  fm_run $spelling --help
  if [[ "$FM_RC" -ne 0 ]]; then
    fm_fail "dot $* --help exited $FM_RC"
    return 0
  fi
  # Same reasoning as fm_expect_nonempty: no pattern substitution over
  # captured output, because bash 3.2 makes that quadratic.
  if [[ "$FM_OUT" != *[![:space:]]* ]]; then
    fm_fail "dot $* --help printed nothing"
    return 0
  fi
  # The help renderer prints "dot <command>" as its heading: the old name's
  # first word, or the words of its new spelling before any flag.
  # Trailing argument words (`ai run claude`) are not in the heading.
  spelling="${spelling%% -*}"
  while [[ "$FM_OUT" != *"dot $spelling"* && "$spelling" == *" "*" "* ]]; do
    spelling="${spelling% *}"
  done
  if [[ "$FM_OUT" != *"$1"* && "$FM_OUT" != *"dot $spelling"* ]]; then
    fm_fail "help output does not mention '$1' or 'dot $spelling'"
    return 0
  fi
  fm_pass "help ok"
}

# fm_finish — print the machine-readable RESULTS: line the runner parses and
# exit non-zero if anything failed.
fm_finish() {
  echo ""
  echo "  Tests: $TESTS_RUN  Passed: $TESTS_PASSED  Failed: $TESTS_FAILED"
  printf 'RESULTS:%d:%d:%d\n' \
    "$((TESTS_PASSED + TESTS_FAILED))" "$TESTS_PASSED" "$TESTS_FAILED"
  [[ "$TESTS_FAILED" -eq 0 ]]
}

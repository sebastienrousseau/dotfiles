#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

stage="$REPO_ROOT/tools/release/stage-dot.sh"
tmp="$(mktemp -d -t dot-stage.XXXXXX)"
trap 'rm -rf "$tmp"' EXIT

test_start "stage_bundle_executes"
if bash "$stage" "$tmp/bundle"; then ((TESTS_PASSED++)) || true; else ((TESTS_FAILED++)) || true; fi

for path in Makefile bin/dot lib/dot/ui.sh plugins/config/libexec/config.sh security/remote-installers.sha256 share/man/man1/dot.1 \
  plugins/theme/dot-theme plugins/fleet/libexec/fleet.sh defaults/dot_config/dotfiles/agent-profiles.json \
  defaults/dot_config/dotfiles/mcp-registry.json; do
  test_start "stage_contains_${path//\//_}"
  assert_file_exists "$tmp/bundle/$path" "staged bundle must contain $path"
done

# The bundle is the chezmoi source a mise install applies from
# (github:sebastienrousseau/dotfiles): chezmoi must manage the same files
# from it as from the checkout. Before the whole defaults/ was staged it
# managed a handful of them, and an apply from it would have dropped the rest.
test_start "stage_is_the_whole_chezmoi_source"
if command -v chezmoi >/dev/null 2>&1; then
  mkdir -p "$tmp/cm-home"
  : >"$tmp/cm-home/chezmoi.toml"
  managed() {
    HOME="$tmp/cm-home" chezmoi --config "$tmp/cm-home/chezmoi.toml" --source "$1" \
      --destination "$tmp/cm-home" managed 2>/dev/null | sort
  }
  # The bundle takes a checkout's tracked files only, so a git-ignored file
  # in the source (a local `go build` of dot-ui or dot-ai-tui) is not part
  # of what the checkout ships: leave its target out of the comparison.
  ignored_targets() {
    git -C "$REPO_ROOT" rev-parse --git-dir >/dev/null 2>&1 || return 0
    HOME="$tmp/cm-home" chezmoi --config "$tmp/cm-home/chezmoi.toml" --source "$REPO_ROOT" \
      --destination "$tmp/cm-home" managed --path-style=source-absolute 2>/dev/null |
      git -C "$REPO_ROOT" check-ignore --stdin 2>/dev/null |
      while IFS= read -r src; do
        HOME="$tmp/cm-home" chezmoi --config "$tmp/cm-home/chezmoi.toml" --source "$REPO_ROOT" \
          --destination "$tmp/cm-home" target-path "$src" 2>/dev/null | sed "s#^$tmp/cm-home/##"
      done
  }
  ignored_targets >"$tmp/ignored.txt"
  managed "$REPO_ROOT" | grep -vxF -f "$tmp/ignored.txt" >"$tmp/managed-repo.txt" || true
  managed "$tmp/bundle" >"$tmp/managed-bundle.txt"
  assert_equals "$(wc -l <"$tmp/managed-repo.txt" | tr -d ' ')|" \
    "$(wc -l <"$tmp/managed-bundle.txt" | tr -d ' ')|$(diff "$tmp/managed-repo.txt" "$tmp/managed-bundle.txt" | head -3)" \
    "chezmoi manages the same files from the bundle as from the checkout"
else
  ((TESTS_PASSED++)) || true
  echo "  SKIP: chezmoi not installed"
fi
# An apply renders every template, run scripts included, and some of those
# hash or run files outside defaults/ (36-dot-manpages, 37-dot-completions).
# v0.2.568 shipped without them, and its mise install failed to apply.
test_start "stage_bundle_renders_every_template"
if command -v chezmoi >/dev/null 2>&1; then
  mkdir -p "$tmp/render-home"
  : >"$tmp/render-home/chezmoi.toml"
  rendered=0
  HOME="$tmp/render-home" chezmoi --config "$tmp/render-home/chezmoi.toml" --source "$tmp/bundle" --working-tree "$tmp/bundle" \
    --destination "$tmp/render-home" --no-tty apply --dry-run --force </dev/null >"$tmp/render.log" 2>&1 || rendered=$?
  assert_equals "0|" "$rendered|$(grep -m1 'chezmoi:' "$tmp/render.log" || true)" \
    "a dry-run apply from the bundle renders every template" || true
  [[ "$rendered" == 0 ]] || sed -n 1,3p "$tmp/render.log"
else
  ((TESTS_PASSED++)) || true
  echo "  SKIP: chezmoi not installed"
fi
# stage_source from a git checkout takes its tracked files only; any other
# tree is copied whole. Run against fixtures, so it holds wherever this test
# runs (the mutation runner's copy of the repository is not a git checkout).
test_start "stage_source_copies_tracked_files_from_a_checkout"
fixture="$tmp/fixture-repo"
mkdir -p "$fixture/defaults" "$fixture/install"
printf 'a\n' >"$fixture/defaults/dot_a"
printf 'b\n' >"$fixture/install/b.sh"
printf 'i\n' >"$fixture/install.sh"
inputs=(schemas/cli/flags.json schemas/cli/domains.json tools/docs/gen_manpages.py tools/docs/gen_completions.py tools/docs/man/dot.1.in)
for input in "${inputs[@]}"; do
  mkdir -p "$fixture/${input%/*}" && printf 'x\n' >"$fixture/$input"
done
printf 'not shipped\n' >"$fixture/tools/docs/other.py"
git -C "$fixture" init -q
git -C "$fixture" add defaults install install.sh schemas tools
printf 'junk\n' >"$fixture/defaults/.DS_Store"
mkdir -p "$tmp/from-git" "$tmp/from-tree"
bash -c 'source "$1"; stage_source "$2" "$3"' _ "$REPO_ROOT/tools/release/stage-source.sh" "$fixture" "$tmp/from-git"
assert_equals "defaults/dot_a install.sh install/b.sh schemas/cli/domains.json schemas/cli/flags.json tools/docs/gen_completions.py tools/docs/gen_manpages.py tools/docs/man/dot.1.in" \
  "$(cd "$tmp/from-git" && find . -type f | sed 's|^\./||' | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')" \
  "a checkout stages its tracked files, not the untracked .DS_Store"
# A repository that tracks nothing (the mutation runner's `git init` copy)
# is a plain tree: it must not stage an empty bundle.
rm -rf "$fixture/.git"
git -C "$fixture" init -q
bash -c 'source "$1"; stage_source "$2" "$3"' _ "$REPO_ROOT/tools/release/stage-source.sh" "$fixture" "$tmp/from-tree"
assert_file_exists "$tmp/from-tree/defaults/.DS_Store" "a tree that is not a checkout is copied whole"
test_start "stage_source_copies_apply_inputs_from_a_tree"
assert_equals "schemas/cli/domains.json schemas/cli/flags.json tools/docs/gen_completions.py tools/docs/gen_manpages.py tools/docs/man/dot.1.in" \
  "$(cd "$tmp/from-tree" && find schemas tools -type f 2>/dev/null | sort | tr '\n' ' ' | sed 's/ $//')" \
  "a tree stages the apply inputs, and only those, outside defaults/"

for path in install.sh install/lib/provision.sh defaults/.chezmoi.toml.tmpl; do
  test_start "stage_contains_${path//\//_}"
  assert_file_exists "$tmp/bundle/$path" "staged bundle must contain $path"
done

# A bundled plugin runs its own commands (P2.1), so a staged or installed
# tree without plugins/ fails every one of them; --help never reaches an
# entry, so this runs one for real, from the bundle and from make install.
test_start "stage_runs_a_plugin_entry"
entry_home="$(mktemp -d -t dot-stage-home.XXXXXX)"
rc=0
HOME="$entry_home" DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 DOTFILES_SHOW_LOGO=0 \
  "$tmp/bundle/bin/dot" fleet status </dev/null >"$entry_home/out" 2>&1 || rc=$?
assert_equals "0" "$rc" "dot fleet status runs from the staged bundle"
entry_root="$(mktemp -d -t dot-install.XXXXXX)"
rc=0
make -C "$tmp/bundle" install PREFIX=/usr/local DESTDIR="$entry_root" >/dev/null &&
  HOME="$entry_home" DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 DOTFILES_SHOW_LOGO=0 \
    "$entry_root/usr/local/bin/dot" fleet status </dev/null >"$entry_home/out" 2>&1 || rc=$?
assert_equals "0" "$rc" "and from a make install of it"
# The readers look under defaults/dot_config/dotfiles/, so a stage that
# flattened that directory broke every command reading agent-profiles.json.
test_start "stage_keeps_the_dotfiles_defaults_dir"
rc=0
HOME="$entry_home" DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 DOTFILES_SHOW_LOGO=0 \
  "$entry_root/usr/local/bin/dot" fleet policy show </dev/null >"$entry_home/out" 2>&1 || rc=$?
assert_equals "0" "$rc" "dot fleet policy show finds agent-profiles.json from a make install"
# dot doctor times shell startup with scripts/diagnostics/../../benches/bench.sh.
# Without benches/ in the install, bash exits 127 and doctor reported
# "nothing measured (hyperfine or jq failed)" on every packaged install.
# With no hyperfine on PATH the bench runs and exits 2: nothing measured.
test_start "stage_ships_the_startup_bench"
# An empty PATH, not /usr/bin:/bin: a host that installs hyperfine and jq
# there (Arch, CachyOS) measured every shell and exited 0. bench.sh needs
# only bash before its tool check, so bash runs by absolute path.
rc=0
no_tools="$(mktemp -d -t dot-stage-path.XXXXXX)"
PATH="$no_tools" "$BASH" "$entry_root/usr/local/lib/dotfiles/scripts/diagnostics/../../benches/bench.sh" \
  </dev/null >/dev/null 2>&1 || rc=$?
assert_equals "2" "$rc" "doctor's startup bench runs from a make install"
rm -rf "$entry_home" "$entry_root" "$no_tools"

test_start "stage_make_install_round_trip"
install_root="$(mktemp -d -t dot-install.XXXXXX)"
if make -C "$tmp/bundle" install PREFIX=/usr/local DESTDIR="$install_root" >/dev/null &&
  CHEZMOI_SOURCE_DIR="$install_root/usr/local/lib/dotfiles" \
    DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 \
    "$install_root/usr/local/bin/dot" version >/dev/null &&
  CHEZMOI_SOURCE_DIR="$install_root/usr/local/lib/dotfiles" \
    DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 \
    "$install_root/usr/local/bin/dot" cli list --available --help >/dev/null &&
  make -C "$tmp/bundle" uninstall PREFIX=/usr/local DESTDIR="$install_root" >/dev/null &&
  [[ ! -e "$install_root/usr/local/bin/dot" ]]; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST"
fi
rm -rf "$install_root"

test_start "stage_refuses_root"
if bash "$stage" / >/dev/null 2>&1; then ((TESTS_FAILED++)) || true; else ((TESTS_PASSED++)) || true; fi

test_start "stage_refuses_unrelated_directory"
if bash "$stage" "$tmp/unrelated" >/dev/null 2>&1; then ((TESTS_FAILED++)) || true; else ((TESTS_PASSED++)) || true; fi

test_start "stage_takes_a_relative_destination"
mkdir -p "$tmp/elsewhere"
(cd "$tmp/elsewhere" && bash "$stage" out/dot) >/dev/null 2>&1
assert_file_exists "$tmp/elsewhere/out/dot/share/man/man1/dot.1" "from the folder it is called in, man pages too"
assert_false '[[ -e "$REPO_ROOT/out/dot" ]]' "and writes nothing into the repository"

test_start "stage_usage"
rc=0
out="$(bash "$stage" 2>&1)" || rc=$?
assert_equals "2|Usage: stage-dot.sh DESTINATION" "$rc|$out" "no destination exits 2 with the usage"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

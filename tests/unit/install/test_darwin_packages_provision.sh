#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# install/provision/run_onchange_10-darwin-packages.sh.tmpl installs
# Brewfile.cli always and Brewfile.cask's 32 GUI apps only with
# features.gui_apps. The casks (mactex alone is about 5 GB) took 6 to 17
# minutes of a fresh install, and on a slow day drill A1 on macOS ran past
# the job's 30-minute limit.
#
# The template is rendered for darwin with chezmoi, then run against a brew
# stub that records each call. On a machine without brew it first installs
# Homebrew, from the commit security/remote-installers.sha256 pins.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/module_fixture.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi is needed to render the template"
  echo "RESULTS:0:0:0"
  exit 0
fi

TEMPLATE="$REPO_ROOT/install/provision/run_onchange_10-darwin-packages.sh.tmpl"
WORK="$(mktemp -d -t darwin-packages.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
CALLS="$WORK/calls.log"
mkdir -p "$WORK/stubs" "$WORK/cz" "$WORK/home/.config/shell"
dot_fixture_basebin "$WORK/base" sha256sum shasum
: >"$WORK/home/.config/shell/Brewfile.cli"
: >"$WORK/home/.config/shell/Brewfile.cask"
printf '#!/bin/sh\necho "brew $*" >>"%s"\n' "$CALLS" >"$WORK/stubs/brew"
chmod +x "$WORK/stubs/brew"

# provision <override-data json>: render for darwin with that data, run it,
# and print "<exit status>|<brew bundle files, space-separated>".
provision() {
  render "$1"
  run_provision "$WORK/stubs" "$REPO_ROOT"
}
# render <override-data json>: the script for darwin, in $WORK/run.sh.
render() {
  env -i HOME="$WORK/cz" PATH="$PATH" chezmoi --config "$WORK/cz/chezmoi.toml" \
    --source "$REPO_ROOT/defaults" --persistent-state "$WORK/cz/state" \
    execute-template --override-data "$1" <"$TEMPLATE" >"$WORK/run.sh"
}
# run_provision <stub dir> <source tree>: run it, and print as above.
run_provision() {
  local rc=0
  : >"$CALLS"
  env -i HOME="$WORK/home" PATH="$1:$WORK/base" DOTFILES_SOURCE_DIR="$2" HOMEBREW_PREFIX="$WORK/prefix" \
    bash "$WORK/run.sh" >"$WORK/out.txt" 2>&1 </dev/null || rc=$?
  printf '%s|%s' "$rc" "$(sed -n 's#^brew bundle --file=.*/##p' "$CALLS" | tr '\n' ' ')"
}

test_start "default_install_skips_the_gui_apps"
assert_equals "0|Brewfile.cli " "$(provision '{"chezmoi":{"os":"darwin"}}')" \
  "only Brewfile.cli is bundled"
assert_contains "gui_apps" "$(cat "$WORK/out.txt")" "the log names the flag that installs them"

test_start "gui_apps_feature_installs_the_casks"
assert_equals "0|Brewfile.cli Brewfile.cask " \
  "$(provision '{"chezmoi":{"os":"darwin"},"features":{"gui_apps":true}}')" \
  "Brewfile.cli, then Brewfile.cask"

# A Mac without Homebrew. The tree is this one with a manifest that expects
# the installer curl serves, at the URL the real manifest pins.
mkdir -p "$WORK/tree/security" "$WORK/fresh"
ln -s "$REPO_ROOT/lib" "$WORK/tree/lib"
cat >"$WORK/brew" <<EOF
#!/bin/bash
if [[ "\$1" == shellenv ]]; then echo 'export PATH="$WORK/prefix/bin:\$PATH"'; else echo "brew \$*" >>"$CALLS"; fi
EOF
chmod +x "$WORK/brew"
cat >"$WORK/installer" <<EOF
#!/bin/bash
echo "installer" >>"$CALLS"
mkdir -p "$WORK/prefix/bin"
cp "$WORK/brew" "$WORK/prefix/bin/brew"
EOF
cat >"$WORK/fresh/curl" <<EOF
#!/bin/bash
while [[ \$# -gt 0 ]]; do
  case "\$1" in -o) out="\$2"; shift ;; https://*) echo "curl \$1" >>"$CALLS" ;; esac
  shift
done
cp "$WORK/installer" "\$out"
EOF
chmod +x "$WORK/fresh/curl"
digest="$({ sha256sum "$WORK/installer" 2>/dev/null || shasum -a 256 "$WORK/installer"; } | cut -d' ' -f1)"
pinned="$(awk '$2 ~ "/Homebrew/install/" { print $2 }' "$REPO_ROOT/security/remote-installers.sha256")"
printf '%s  %s\n' "$digest" "$pinned" >"$WORK/tree/security/remote-installers.sha256"
render '{"chezmoi":{"os":"darwin"}}'

test_start "a_mac_without_homebrew_gets_it"
assert_equals "0|Brewfile.cli " "$(run_provision "$WORK/fresh" "$WORK/tree")" "it is installed, and its brew used at once"
assert_equals "curl $pinned|installer" "$(sed -n '1,2p' "$CALLS" | paste -sd'|' -)" "from the commit the manifest pins"
assert_true '[[ "$pinned" =~ /[0-9a-f]{40}/install\.sh$ ]]' "which is a commit, not a branch"

test_start "a_tampered_homebrew_installer_never_runs"
rm -rf "${WORK:?}/prefix"
echo '# changed' >>"$WORK/installer"
assert_equals "1|" "$(run_provision "$WORK/fresh" "$WORK/tree")" "the script stops"
assert_equals "curl $pinned" "$(cat "$CALLS")" "before the installer runs"
assert_contains "Installer checksum mismatch" "$(cat "$WORK/out.txt")" "and says why"

# One provider per tool: a formula whose command mise's conf.d already
# installs is downloaded twice, and mise's copy is the one on PATH.
test_start "homebrew_does_not_install_what_mise_provides"
twice="$(
  python3 - "$REPO_ROOT/defaults" <<'PY'
import pathlib, re, sys, tomllib
root = pathlib.Path(sys.argv[1])
alias = {"delta": "git-delta"}
tools = tomllib.loads((root / "dot_config/mise/conf.d/00-dotfiles.toml").read_text())["tools"]
names = {re.split(r"[:/]", t)[-1].lower() for t in tools}
names = {alias.get(n, n) for n in names}
brews = re.findall(r'^brew "([^"]+)"', (root / "dot_config/shell/Brewfile.cli").read_text(), re.M)
print(" ".join(sorted(set(brews) & names)))
PY
)"
assert_equals "" "$twice" "no formula duplicates a mise tool"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

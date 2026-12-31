#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
#
# The Homebrew, AUR, Scoop and Fedora recipes in pkg/ install the release archive
# that tools/release/stage-dot.sh builds. Each one runs here against a
# staged archive, and the installed CLI must run a bundled plugin's entry:
# an install that drops plugins/ or defaults/ answers only `dot version`.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

# The release's version; the distribute jobs write it into each recipe.
version="$(config_query "$REPO_ROOT/defaults/.chezmoidata.toml" 'd["dotfiles_version"]')"
tmp="$(mktemp -d -t dot-pkg.XXXXXX)"
trap 'rm -rf "$tmp"' EXIT
bundle="$tmp/src/dot-$version"
mkdir -p "$tmp/src" "$tmp/home"
bash "$REPO_ROOT/tools/release/stage-dot.sh" "$bundle" >/dev/null 2>&1

# entry_runs DOT: the installed CLI runs a plugin entry that reads defaults.
entry_runs() {
  HOME="$tmp/home" DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 DOTFILES_SHOW_LOGO=0 \
    "$1" fleet policy show </dev/null >"$tmp/out" 2>&1
}

test_start "archive_carries_the_licences"
assert_file_exists "$bundle/LICENSE-APACHE" "the archive ships LICENSE-APACHE"
assert_file_exists "$bundle/LICENSE-MIT" "the archive ships LICENSE-MIT"

# ── AUR: package() from the PKGBUILD, as makepkg runs it ─────────────────
# makepkg runs on Arch, with GNU install (-D); BSD install on macOS has none.
test_start "aur_package_installs_a_working_cli"
if install --version 2>/dev/null | grep -q GNU; then
  pkgdir="$tmp/aur"
  rc=0
  (
    set -e
    source "$REPO_ROOT/pkg/aur/PKGBUILD"
    pkgver="$version" # release-distribute-aur.yml sets it per tag
    srcdir="$tmp/src"
    package
  ) >/dev/null 2>&1 || rc=$?
  assert_equals "0" "$rc" "package() succeeds on the staged archive"
  assert_file_exists "$pkgdir/usr/share/licenses/dot-cli-git/LICENSE-MIT" "the package installs its licence"
  rc=0
  entry_runs "$pkgdir/usr/bin/dot" || rc=$?
  assert_equals "0" "$rc" "dot fleet policy show runs from the AUR package"
else
  test_skip "install is not GNU install"
fi

# ── A distribution: Graphviz has a command dot too, so ours is dot-cli ───
test_start "a_distribution_has_graphviz_too"
root="$tmp/both"
theirs="usr/bin/dot usr/share/man/man1/dot.1 usr/share/bash-completion/completions/dot"
for file in $theirs; do
  mkdir -p "$root/${file%/*}"
  echo "of graphviz" >"$root/$file"
done
at() { make -s -C "$bundle" "$1" COMMAND=dot-cli PREFIX=/usr DESTDIR="$root" 2>&1; }
kept() { (cd "$root" && cat $theirs | sort | uniq -c | tr -s ' '); }
at install >/dev/null
assert_contains "installcheck: OK" "$(at installcheck)" "every file of ours is there"
assert_equals " 3 of graphviz" "$(kept)" "and theirs is as it was"
rc=0
entry_runs "$root/usr/bin/dot-cli" || rc=$?
assert_equals "0" "$rc" "dot-cli fleet policy show runs"
assert_equals "system" "$(bash -c 'source "$1/usr/share/bash-completion/completions/dot-cli" && complete -p dot-cli >/dev/null || exit 1
  COMP_WORDS=(dot-cli sys) COMP_CWORD=1 && _dot && echo "${COMPREPLY[@]}"' _ "$root")" "bash completes it"
if command -v zsh >/dev/null 2>&1; then
  assert_equals "_dot-cli" "$(zsh -f -c 'fpath=($1/usr/share/zsh/site-functions $fpath); autoload -Uz compinit; compinit -D -u; echo $_comps[dot-cli]' _ "$root")" "zsh too"
fi
if command -v fish >/dev/null 2>&1; then
  assert_contains "system" "$(HOME="$tmp/home" fish -N -c "source $root/usr/share/fish/vendor_completions.d/dot-cli.fish; complete -C 'dot-cli syst'")" "and fish"
fi
at uninstall >/dev/null
assert_equals " 3 of graphviz|3" "$(kept)|$(find "$root" -type f | wc -l | tr -d ' ')" "without ours, only theirs is left"

# ── Fedora: the spec's %install, %check and %files, under a stand-in for
# rpmbuild that knows the macros it uses. install-routes.yml builds and
# installs the real package in a Fedora container.
test_start "rpm_spec_installs_a_working_cli"
cp -R "$bundle" "$tmp/rpm-src"
rc=0
HOME="$tmp/home" python3 - "$REPO_ROOT/pkg/rpm/dot.spec" "$tmp/rpm-src" "$tmp/rpm" "$version" >"$tmp/rpm.out" 2>&1 <<'PY' || rc=$?
import glob, os, re, subprocess, sys
spec, source, root, version = sys.argv[1:]
macros = {
    "pkg_version": version, "command": "dot", "buildroot": root, "_prefix": "/usr", "_bindir": "/usr/bin",
    "_datadir": "/usr/share", "_mandir": "/usr/share/man", "_pkgdocdir": "/usr/share/doc/dotfiles-cli",
}
def expand(text):
    text = re.sub(r"%\{(\??)(\w+)\}", lambda m: macros.get(m[2], "") if m[1] else macros[m[2]], text)
    return text.replace("%%", "%")
tags, sections, name = {}, {}, None
for line in open(spec, encoding="utf-8"):
    section = re.match(r"%(description|prep|build|install|check|files|changelog)\s*$", line)
    if section:
        name = section[1]
    elif name:
        sections[name] = sections.get(name, "") + line
    elif tag := re.match(r"(\w+):\s+(.*)", line):
        tags[tag[1]] = expand(tag[2])
        macros.setdefault(tag[1].lower(), tags[tag[1]])
for step in ("install", "check"):
    subprocess.run(["bash", "-e", "-c", expand(sections[step])], cwd=source, check=True)
shipped = []
for entry in expand(sections["files"]).split("\n"):
    kind = re.match(r"%(license|doc)\s+(.*)", entry)
    for path in kind[2].split() if kind else entry.split():
        found = glob.glob(os.path.join(source, path) if kind else root + path)
        if not found:
            sys.exit(f"%files names {path}, which is not there")
        shipped += [f"{kind[1]} {path}"] if kind else []
print("package", tags["License"], tags["BuildArch"], *shipped, sep="|")
PY
assert_equals "0" "$rc" "it installs, answers its version and has every file it lists ($(tail -1 "$tmp/rpm.out"))"
assert_equals "package|Apache-2.0 OR MIT|noarch|license LICENSE-APACHE|license LICENSE-MIT|doc README.md|doc CHANGELOG.md" \
  "$(tail -1 "$tmp/rpm.out")" "for any machine, with both licences"
rc=0
entry_runs "$tmp/rpm/usr/bin/dot" || rc=$?
assert_equals "0" "$rc" "dot fleet policy show runs from the Fedora package"

# ── Homebrew: the formula's install and test blocks, under a minimal ─────
# stand-in for the Formula DSL (paths and helpers the formula uses).
test_start "brew_formula_installs_a_working_cli"
if command -v ruby >/dev/null 2>&1; then
  cellar="$tmp/brew"
  rc=0
  (cd "$bundle" && HOME="$tmp/home" ruby - "$REPO_ROOT/pkg/brew/dot.rb" "$cellar" "$version") \
    >"$tmp/brew.out" 2>&1 <<'RUBY' || rc=$?
require "fileutils"
require "pathname"
formula_path, cellar, version = ARGV
class Pathname
  # Homebrew's Pathname#install: place files or trees into this directory.
  def install(*srcs)
    mkpath
    srcs.flatten.each { |src| FileUtils.cp_r(src.to_s, to_s) }
  end
end
class Formula
  def self.method_missing(*) end
  def self.license(terms)
    puts "license #{terms.fetch(:any_of).join(" OR ")}"
  end
  attr_reader :prefix
  def initialize(prefix, version)
    @prefix = Pathname(prefix)
    @version = version
  end
  def version
    @version
  end
  def bin
    prefix/"bin"
  end
  def lib
    prefix/"lib"
  end
  def libexec
    prefix/"libexec"
  end
  def man1
    man/"man1"
  end
  def man
    prefix/"share/man"
  end
  def doc
    prefix/"share/doc/dot"
  end
  def bash_completion
    prefix/"etc/bash_completion.d"
  end
  def zsh_completion
    prefix/"share/zsh/site-functions"
  end
  def fish_completion
    prefix/"share/fish/vendor_completions.d"
  end
  def testpath
    Pathname(ENV.fetch("HOME"))
  end
  def system(*cmd)
    Kernel.system(*cmd) || raise("failed: #{cmd.join(" ")}")
  end
  def shell_output(cmd)
    out = `#{cmd}`
    raise "exit #{$?.exitstatus}: #{cmd}\n#{out}" unless $?.success?
    out
  end
  def assert_match(want, got)
    raise "#{want.inspect} not in output" unless got.include?(want.to_s)
  end
  def self.test(&block)
    define_method(:run_test, &block)
  end
end
load formula_path
f = Dot.new(cellar, version)
f.install
f.run_test
RUBY
  assert_equals "0" "$rc" "the formula's install and test blocks pass ($(tail -1 "$tmp/brew.out"))"
  assert_file_contains "$tmp/brew.out" "license Apache-2.0 OR MIT" "and it names both licences"
  rc=0
  entry_runs "$cellar/bin/dot" || rc=$?
  assert_equals "0" "$rc" "dot fleet policy show runs from the Homebrew layout"
else
  test_skip "ruby is not installed"
fi

# ── Scoop: every shim target exists in the zip's tree ────────────────────
test_start "scoop_bin_entries_exist"
while IFS= read -r shim; do
  assert_file_exists "$bundle/$shim" "Scoop shims $shim"
done < <(jq -r '.bin[]' "$REPO_ROOT/pkg/scoop/dot.json")
if command -v pwsh >/dev/null 2>&1; then
  test_start "scoop_ps1_runs"
  # pwsh may be a version manager's shim (mise), which finds its tool
  # through the config under HOME: with the test's HOME it exits 1 before
  # dot.ps1 runs. Resolve the real binary while HOME is still the user's.
  pwsh_bin="$(pwsh -NoProfile -NonInteractive -Command '[Environment]::ProcessPath' 2>/dev/null)" ||
    pwsh_bin="$(command -v pwsh)"
  rc=0
  HOME="$tmp/home" NO_COLOR=1 "$pwsh_bin" -NoProfile -File "$bundle/bin/dot.ps1" version >"$tmp/out" 2>&1 || rc=$?
  assert_equals "0" "$rc" "bin/dot.ps1 version runs from the archive"
fi

print_summary

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# plugins/theme/libexec/check-render-goldens.py from the start to its status, in a
# small tree with a stand-in for chezmoi that fills in two fields: what it
# hands to chezmoi, the comparison, --update, and a render that is no render.
# The Theme Contracts job in CI runs the real renderer.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! PYTHON="$(python3 -c 'import sys; print(sys.executable)' 2>/dev/null)"; then
  test_start "render_goldens_from_start_to_end"
  test_skip "python3 is not installed"
  print_summary
  exit 0
fi
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/goldens.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
R="$WORK/repo" CHECK="plugins/theme/libexec/check-render-goldens.py"
mkdir -p "$R/plugins/theme/libexec" "$R/tests/fixtures/theme-render" "$R/defaults"/{.chezmoidata,.theme-manifest,.chezmoitemplates} "$WORK/bin" "$WORK/none"
cp "$REPO_ROOT/$CHECK" "$R/plugins/theme/libexec/"
touch "$R/defaults/.chezmoidata/apple.toml" "$R/defaults/.theme-manifest/themes.toml" "$R/defaults/.chezmoitemplates"/theme-{name,subset}
"$PYTHON" - "$R" <<'PY'
import importlib.util, pathlib, sys
sys.dont_write_bytecode = True
root = pathlib.Path(sys.argv[1])
spec = importlib.util.spec_from_file_location("g", root / "plugins/theme/libexec/check-render-goldens.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
for template in module.CONSUMERS.values():
    path = root / "defaults" / template
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(f"file = {path.name}\ntheme = @theme@\nos = @os@\n")
PY
cat >"$WORK/bin/chezmoi" <<END_C
#!$PYTHON
import json, os, pathlib, re, sys
work = pathlib.Path("$WORK")
words = dict(zip(sys.argv[1:-1:2], sys.argv[2:-1:2]))
with open(work / "asked", "a") as out:
    source = pathlib.Path(words["--source"])
    inputs = sorted(str(p.relative_to(source)) for p in source.rglob("*") if p.is_file())
    print(sys.argv[-1], os.environ["HOME"], sorted(set(os.environ) - {"__CF_USER_TEXT_ENCODING"}), inputs, pathlib.Path(words["--config"]).read_text().strip(), file=out)
wrong = (work / "wrong").read_text().strip()
if wrong == "refuse":
    sys.exit("template: no such field")
head, body = re.fullmatch(r'\{\{- \\\$fixture := fromJson ("(?:[^"\\\\]|\\\\.)*") -\}\}.*?\{\{- end -\}\}(.*)', sys.stdin.read(), re.S).groups()
data = json.loads(json.loads(head))
print(body.replace("@theme@", data["theme"]).replace("@os@", data["chezmoi"]["os"] + data["chezmoi"]["kernel"]["osrelease"]) + {"field": "<no value>"}.get(wrong, ""), end="")
END_C
chmod +x "${WORK:?}/bin/chezmoi"
# goldens WRONG [ARG...]: sets OUT and RC.
goldens() {
  echo "$1" >"$WORK/wrong"
  shift
  : >"$WORK/asked"
  RC=0
  OUT="$(env -i HOME="$WORK/none" TMPDIR="$WORK" SECRET=mine PATH="${WITH:-$WORK/bin}" "$PYTHON" "$R/$CHECK" "$@" 2>&1)" || RC=$?
}

test_start "without_goldens_the_check_fails_and_says_how_to_go_on"
goldens none
assert_equals "1|96" "$RC|$(grep -c '^missing fixture: ' <<<"$OUT")" "8 files, 4 themes, 3 systems"
assert_contains "then run plugins/theme/libexec/check-render-goldens.py --update" "$OUT" "with the command"
assert_equals "execute-template $WORK/none ['HOME', 'LANG', 'LC_ALL', 'PATH'] ['.chezmoidata/apple.toml', '.chezmoitemplates/theme-name', '.chezmoitemplates/theme-subset', '.theme-manifest/themes.toml'] {}" \
  "$(sed "s/ 'LC_CTYPE',//" "$WORK/asked" | sort -u)" "chezmoi renders, and gets nothing of this computer"

test_start "goldens_that_were_updated_match"
goldens none --update
assert_equals "0|theme-render: 96 rendered config goldens updated" "$RC|$OUT" "they are written"
assert_equals "file = kitty.conf.tmpl
theme = berlin-light
os = linuxmicrosoft-standard-WSL2" "$(cat "$R/tests/fixtures/theme-render/wsl/berlin-light/kitty.golden")" "of the theme and the system in their name"
goldens none
assert_equals "0|theme-render: 96 rendered config goldens matched" "$RC|$OUT" "and are the same the next time"

test_start "a_changed_template_shows_its_change"
printf 'new line\n' >>"$R/defaults/dot_config/foot/foot.ini.tmpl"
goldens none
assert_equals "1|12" "$RC|$(grep -c '^+new line' <<<"$OUT")" "for each theme and system"

test_start "a_render_that_is_not_whole_is_no_golden"
goldens field --update
assert_equals "1|theme-render: incomplete render: darwin/maui-dark/ghostty" "$RC|$OUT" "a field without a value"
goldens refuse
assert_equals "1" "$RC" "nor one that chezmoi refuses"
assert_contains "template: no such field" "$OUT" "whose reason is shown"
assert_equals "" "$(find "$WORK" -maxdepth 1 -name 'dot-theme-render-*')" "and nothing is left behind"

test_start "the_check_never_passes_without_chezmoi"
WITH="$WORK/none" goldens none
assert_equals "2" "$RC" "it is a mistake"
assert_contains "chezmoi is required; this gate never silently skips" "$OUT" "and says so"

print_summary

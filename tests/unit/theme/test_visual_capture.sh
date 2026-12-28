#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# =============================================================================
# tests/visual/capture_tmux.py drives kitty, tmux and X11, which only its
# container has. Here a simulated desk answers its commands, so the order of
# the steps, the captures it records and the faults it must refuse are held
# on every machine.
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cat >"$WORK/desk.py" <<'PY'
"""desk.py <capture_tmux.py> <output> quick|full [fault]: capture on a
simulated desk; the steps go to <output>.steps, the verdict to stdout."""
import importlib.util
import pathlib
import subprocess
import sys
import types


class Shot:
    """The screenshot `import` took, as PIL would open it."""

    def __init__(self, width):
        self.width, self.height = width, 400
        self.size = (width, 400)

    def convert(self, _mode):
        return self


class Desk:
    """kitty, tmux and xdotool, as far as the capture talks to them."""

    def __init__(self, fault):
        self.fault, self.steps, self.work = fault, [], None
        self.width, self.prefix = 0, "0"

    def note(self, words):
        text = " ".join(str(w) for w in words)
        if self.work is None and "/tmux.sock" in text:
            self.work = text.split("/tmux.sock")[0].split(" ")[-1]
        self.steps.append(text.replace(self.work or "\0", "WORK"))

    def answer(self, words):
        program, rest = pathlib.Path(words[0]).name, words[1:]
        reply = getattr(self, "on_" + program.replace("-", "_"), None)
        return reply(rest) if reply else ""

    def on_fc_match(self, rest):
        return "DejaVu Sans" if self.fault == "font" else rest[-1]

    def on_xdotool(self, rest):
        return "11\n22" if rest[0] == "search" else ""

    def on_kitty(self, rest):
        verb = rest[3]
        if verb == "ls":
            return "[]"
        if verb == "resize-os-window":
            # The first column goes to padding, as in some kitty versions.
            self.width = 7 if self.fault == "width" else int(rest[9]) - 1
        if verb == "send-text":
            self.prefix = "1" if rest[-1] == "\\x01" else "0"
        return self.screen() if verb == "get-text" else ""

    def screen(self):
        name = "PREFIX" if self.prefix == "1" else "DOT"
        name = "gone" if self.fault == "identity" else name
        return f"{name} project\n$" + (" #[bg=#000]" if self.fault == "style" else "") + "\nbar"

    def on_tmux(self, rest):
        if "list-clients" in rest:
            return self.prefix if rest[-1] == "#{client_prefix}" else str(self.width)
        if "show" in rest:
            return f"#({self.work}/tmux-status system) %H:%M %d %b"
        if "source-file" in rest:
            self.config = pathlib.Path(rest[-1]).read_text()
            self.note(["  config has KEY:", "KEY" in self.config,
                       "helper:", f"{self.work}/tmux-status" in self.config])
        return ""

    def on_import(self, rest):
        pathlib.Path(rest[-1]).write_bytes(b"png")
        return ""

    def run(self, args, **_kwargs):
        self.note(args)
        return types.SimpleNamespace(stdout=self.answer(list(args)))

    def popen(self, args, **_kwargs):
        self.note(["start", *args])
        return Process(self, pathlib.Path(args[0]).name)


class Process:
    def __init__(self, desk, name):
        self.desk, self.name, self.running = desk, name, True

    def poll(self):
        return None if self.running else 0

    def wait(self, timeout=None):
        self.running = False

    def terminate(self):
        self.desk.note(["terminate", self.name])

    def kill(self):
        self.desk.note(["kill", self.name])


class Clock:
    """Each look at the clock takes a second; sleeping takes none."""

    now = 0

    def monotonic(self):
        self.now += 1
        return self.now

    def sleep(self, _seconds):
        pass


def main(script, output, extent, fault=""):
    shot = Shot(100 if fault == "geometry" else 1600)
    image = types.SimpleNamespace(open=lambda _path: shot)
    sys.modules["PIL"] = types.SimpleNamespace(Image=image)
    spec = importlib.util.spec_from_file_location("capture_tmux", script)
    module = importlib.util.module_from_spec(spec)
    sys.dont_write_bytecode = True
    spec.loader.exec_module(module)
    desk = Desk(fault)
    module.time = Clock()
    module.subprocess = types.SimpleNamespace(
        run=desk.run, Popen=desk.popen, DEVNULL=subprocess.DEVNULL,
        SubprocessError=subprocess.SubprocessError)
    module.REPO = pathlib.Path(sys.argv[0]).parent / "repo"
    try:
        module.capture(pathlib.Path(output), extent == "quick")
    except (AssertionError, RuntimeError) as error:
        print(f"{type(error).__name__}: {error}")
    pathlib.Path(output + ".steps").write_text("\n".join(desk.steps) + "\n")


main(*sys.argv[1:])
PY
ln -s "$REPO_ROOT" "$WORK/repo"

desk() { # desk <name> quick|full [fault]
  python3 "$WORK/desk.py" "${CAPTURE_TMUX:-$REPO_ROOT/tests/visual/capture_tmux.py}" "$WORK/$1" "${@:2}" 2>&1
}
captured() { # captured <name> <python expression over the manifest m>
  python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' "$WORK/$1/manifest.json" "$2"
}

test_start "visual_capture_quick_covers_each_mode_font_and_state"
assert_equals "PASS: 16 real terminal captures; manifest in $WORK/quick" "$(desk quick quick)" "16 captures"
assert_equals "maui-dark-fallback-80-normal.png maui-dark-fallback-80-prefix.png maui-dark-fallback-80-zoom.png maui-dark-fallback-80-unfocused.png maui-light-fallback-80-normal.png" \
  "$(captured quick '" ".join(c["file"] for c in m["captures"][:5])')" "in this order"
assert_equals "{'file': 'maui-light-nerd-80-unfocused.png', 'theme': 'maui-light', 'font': 'JetBrainsMono Nerd Font Mono', 'columns': 80, 'state': 'unfocused', 'pixels': [1600, 400], 'sha256': '8f8cbb7dcf46e0bc7d53265749a6c17d116093a6ba95e442764060c76fd4a86c'}" \
  "$(captured quick '{k: v for k, v in m["captures"][-1].items() if k != "status_text"}')" "each with its evidence"
assert_equals "real Kitty X11 + tmux|Linux container|False|bar" \
  "$(captured quick '"|".join(str(v) for v in (m["renderer"], m["native_platform"], m["native_other_terminals"], m["captures"][0]["status_text"]))')" "and the manifest says what it is"

test_start "visual_capture_full_covers_every_width"
assert_equals "PASS: 128 real terminal captures; manifest in $WORK/full" "$(desk full full)" "128 captures"
assert_equals "[80, 100, 120, 160] ['berlin-dark', 'berlin-light', 'maui-dark', 'maui-light']" \
  "$(captured full '" ".join(str(sorted({c[k] for c in m["captures"]})) for k in ("columns", "theme"))')" "four widths, four themes"

test_start "visual_capture_steps_keep_their_order"
KITTY="kitty @ --to unix:WORK/fallback.sock"
TMUX_CMD="/usr/bin/tmux -S WORK/tmux.sock"
SCREEN="$KITTY get-text --extent screen"
assert_equals "$KITTY resize-os-window --action resize --unit cells --width 80 --height 24
$TMUX_CMD list-clients -F #{client_width}
$KITTY resize-os-window --action resize --unit cells --width 81 --height 24
$TMUX_CMD list-clients -F #{client_width}
xdotool windowfocus 22
$TMUX_CMD refresh-client -S
$SCREEN
import -window 22 OUT/maui-dark-fallback-80-normal.png
xdotool windowfocus 22
$KITTY send-text \\x01
$TMUX_CMD list-clients -F #{client_prefix}
$TMUX_CMD refresh-client -S
$SCREEN
import -window 22 OUT/maui-dark-fallback-80-prefix.png
$KITTY send-text \\x1b
$TMUX_CMD list-clients -F #{client_prefix}
xdotool windowfocus 22
$TMUX_CMD resize-pane -Z -t DOT
$TMUX_CMD refresh-client -S
$SCREEN
import -window 22 OUT/maui-dark-fallback-80-zoom.png
$TMUX_CMD resize-pane -Z -t DOT
xdotool windowfocus 22
start xterm -title focus-target -geometry 10x2+2400+1200
xdotool search --onlyvisible --name ^focus-target\$
xdotool windowfocus 22
$TMUX_CMD refresh-client -S
$SCREEN
import -window 22 OUT/maui-dark-fallback-80-unfocused.png
terminate xterm" "$(sed "s|$WORK/quick|OUT|" "$WORK/quick.steps" | sed -n '/resize-os-window/,/terminate xterm/p' | head -30)" \
  "resize until the grid fits, then one shot per state, each state undone"
assert_equals "$KITTY set-colors WORK/colors.conf
$TMUX_CMD source-file WORK/tmux.conf
  config has KEY: True helper: True
$TMUX_CMD show -gv status-right
$TMUX_CMD set -g status-right CPU 12% MEM 24% 12:34 21 Sep" "$(sed -n '/set-colors/,/status-right CPU/p' "$WORK/quick.steps" | head -5)" \
  "a theme sets the colours, the bar and fixed metrics"
assert_equals "  config has KEY: False helper: True" "$(grep 'config has' "$WORK/quick.steps" | tail -1)" \
  "the Nerd font keeps its icons"

test_start "visual_capture_cleans_up"
assert_equals "terminate kitty
$TMUX_CMD kill-server" "$(tail -2 "$WORK/quick.steps")" "kitty and the private server end with the run"

test_start "visual_capture_refuses_a_bad_screen"
assert_equals "RuntimeError: Nerd font fixture absent; do not silently substitute" "$(desk f1 quick font)" "no Nerd font"
assert_equals "AssertionError: requested 80 columns, got 7" "$(desk f2 quick width)" "a grid that never fits"
assert_equals "AssertionError: identity/location missing: maui-dark/fallback/80/normal: prefix=0 top='gone project' bottom=gone project
\$
bar" "$(desk f3 quick identity)" "no session name on the screen"
assert_equals "AssertionError: unrendered tmux style escaped into text" "$(desk f4 quick style)" "a style shown as text"
assert_equals "AssertionError: invalid screenshot geometry" "$(desk f5 quick geometry)" "a shot too small for its columns"
assert_equals "$TMUX_CMD kill-server
kill kitty" "$(tail -2 "$WORK/f5.steps")" "a refused run still ends the server and kitty"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"

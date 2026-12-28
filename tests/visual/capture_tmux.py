#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Real Kitty/X11 + tmux captures, not HTML reconstructions or native macOS claims.

Run in tests/visual/Dockerfile; mount the repo read-only and a private /output dir.
Every capture includes geometry/state/foreground/background evidence. Images are
review artifacts, not claimed native coverage for Ghostty/WezTerm/Windows terminals.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time

from PIL import Image

REPO = Path(__file__).resolve().parents[2]


def run(*args, **kwargs):
    return subprocess.run(args, check=True, capture_output=True, text=True,
                          timeout=20, **kwargs).stdout.strip()


def wait_for(fn):
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline:
        try:
            value = fn()
            if value:
                return value
        except (subprocess.SubprocessError, OSError):
            pass
        time.sleep(.1)
    raise RuntimeError("visual fixture did not become ready")


def focus(window):
    run("xdotool", "windowfocus", window)
    return True


# The themed part of tmux.conf: from the first bar section to the Linux block.
# The heading line is kept whole, so no part of it is left as a stray line.
THEME_START = "# --- Session colours"
THEME_END = "# --- LINUX SPECIFIC ---"


def theme_section(source):
    """The themed sections of a rendered tmux.conf; name the marker if one is gone."""
    for marker in (THEME_START, THEME_END):
        if marker not in source:
            raise SystemExit(f"tmux.golden has no '{marker}' heading; update capture_tmux.py to the new layout")
    start = source.index(THEME_START)
    return source[start:source.index(THEME_END, start)]


FONTS = {"fallback": "DejaVu Sans Mono", "nerd": "JetBrainsMono Nerd Font Mono"}
# The fallback font has no icons: each gets letters instead.
ASCII_ICONS = {"": "KEY", "": "TMX", "": "DIR", "": "[Z]"}
STATES = ("normal", "prefix", "zoom", "unfocused")
SHELL = "bash --noprofile --norc"
KITTY_COLOUR = re.compile(r"^(background |foreground |cursor |selection_|color\d+ )")


def check_fonts():
    subprocess.run(["fc-cache", "-f"], check=True, timeout=30)
    for label, font in FONTS.items():
        found = run("fc-match", "-f", "%{family}", font)
        if label == "nerd" and "Nerd" not in found:
            raise RuntimeError("Nerd font fixture absent; do not silently substitute")


class Server:
    """A private tmux server under `work`, with the repository's status helper."""

    def __init__(self, work):
        self.work = work
        self.project = work / "project"
        self.project.mkdir()
        socket = str(work / "tmux.sock")
        self.command = ["/usr/bin/tmux", "-S", socket]
        self.helper = work / "tmux-status"
        shutil.copyfile(REPO / "defaults/dot_local/bin/executable_tmux-status", self.helper)
        self.helper.chmod(0o700)
        wrapper = work / "tmux"
        wrapper.write_text(f'#!/bin/sh\nexec /usr/bin/tmux -S "{socket}" "$@"\n')
        wrapper.chmod(0o700)
        self.env = dict(os.environ, PATH=str(work) + ":" + os.environ["PATH"])

    def tmux(self, *args, **kwargs):
        return run(*self.command, *args, **kwargs)

    def start(self):
        where = ("-c", str(self.project), SHELL)
        self.tmux("-f", "/dev/null", "new-session", "-d", "-s", "DOT", *where, env=self.env)
        self.tmux("set", "-g", "prefix", "C-a")
        self.tmux("set", "-g", "focus-events", "on")
        self.tmux("split-window", "-h", "-t", "DOT", *where)
        self.tmux("new-session", "-d", "-s", "ssg-themes", *where)

    def client(self, field):
        return self.tmux("list-clients", "-F", "#{client_" + field + "}")

    def toggle_zoom(self):
        self.tmux("resize-pane", "-Z", "-t", "DOT")

    def apply_bar(self, golden, icons):
        """Load the themed part of a rendered tmux.conf, with fixed metrics."""
        # No plugin manager or desktop/user hooks are loaded. The
        # actual status rules and helper operate on our private server.
        theme_config = theme_section(golden).replace("~/.local/bin/tmux-status", str(self.helper))
        for icon, replacement in icons.items():
            theme_config = theme_config.replace(icon, replacement)
        config = self.work / "tmux.conf"
        config.write_text(theme_config)
        self.tmux("source-file", str(config), env=self.env)
        # Metrics/time are deterministic fixtures; session colors,
        # paths, window flags, prefix and zoom remain real tmux state.
        right = self.tmux("show", "-gv", "status-right")
        right = right.replace(f"#({self.helper} system)", "CPU 12% MEM 24%").replace("%H:%M", "12:34").replace("%d %b", "21 Sep")
        self.tmux("set", "-g", "status-right", right)

    def kill(self):
        subprocess.run([*self.command, "kill-server"], capture_output=True, timeout=5)


class Terminal:
    """One kitty window, in one font, attached to the server."""

    def __init__(self, server, label):
        self.server, self.label, self.font = server, label, FONTS[label]
        remote = "unix:" + str(server.work / (label + ".sock"))
        self.remote = ["kitty", "@", "--to", remote]
        self.window = None
        self.process = subprocess.Popen([
            "kitty", "--class", "dot-visual", "--title", "DOT visual fixture",
            "--config", "/dev/null", "--listen-on", remote,
            "-o", "allow_remote_control=yes", "-o", "linux_display_server=x11",
            "-o", "font_family=" + self.font, "-o", "font_size=12",
            "-o", "window_padding_width=8", "-o", "confirm_os_window_close=0",
            *server.command, "attach", "-t", "DOT",
        ], env=server.env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def kitty(self, *args):
        return run(*self.remote, *args)

    def wait_until_ready(self):
        wait_for(lambda: self.kitty("ls"))
        self.window = run("xdotool", "search", "--class", "dot-visual").splitlines()[-1]

    def apply_theme(self, theme):
        goldens = REPO / "tests/fixtures/theme-render/linux" / theme
        kitty = (goldens / "kitty.golden").read_text()
        colors = self.server.work / "colors.conf"
        colors.write_text("\n".join(line for line in kitty.splitlines() if KITTY_COLOUR.match(line)))
        self.kitty("set-colors", str(colors))
        icons = ASCII_ICONS if self.label == "fallback" else {}
        self.server.apply_bar((goldens / "tmux.golden").read_text(), icons)

    def resize(self, width):
        # Kitty versions differ in whether cell-based window
        # resize includes padding. Verify the actual client grid.
        requested = width
        for _attempt in range(4):
            self.kitty("resize-os-window", "--action", "resize", "--unit", "cells", "--width", str(requested), "--height", "24")
            time.sleep(.25)
            actual = int(self.server.client("width"))
            if actual == width:
                return
            requested += width - actual
        raise AssertionError(f"requested {width} columns, got {actual}")

    def screen(self):
        return self.kitty("get-text", "--extent", "screen")

    def press_prefix(self):
        self.kitty("send-text", "\\x01")
        wait_for(lambda: self.server.client("prefix") == "1")

    def leave_prefix(self):
        self.kitty("send-text", "\\x1b")
        # tmux holds a lone ESC for escape-time (500ms) before it
        # leaves the prefix table; capturing sooner shows PREFIX.
        wait_for(lambda: self.server.client("prefix") == "0")

    def close(self):
        self.process.terminate()
        self.process.wait(timeout=5)

    def kill(self):
        if self.process.poll() is None:
            self.process.kill()
            self.process.wait()


def focus_elsewhere():
    """Give the focus to a small xterm; return its process."""
    other = subprocess.Popen(["xterm", "-title", "focus-target", "-geometry", "10x2+2400+1200"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    window = wait_for(lambda: run("xdotool", "search", "--onlyvisible", "--name", "^focus-target$").splitlines()[-1])
    wait_for(lambda: focus(window))
    return other


def enter_state(terminal, state):
    """Put the terminal in `state`; return what puts it back."""
    run("xdotool", "windowfocus", terminal.window)
    if state == "zoom":
        terminal.server.toggle_zoom()
        return terminal.server.toggle_zoom
    if state == "prefix":
        terminal.press_prefix()
        return terminal.leave_prefix
    if state == "unfocused":
        other = focus_elsewhere()

        def close_other():
            other.terminate()
            other.wait(timeout=5)

        return close_other
    return lambda: None


def rendered_screen(terminal, state, where):
    """The screen's text, once the status line shows the session and the path."""
    # The session badge gives way to PREFIX while the prefix key is
    # held (#{?client_prefix, PREFIX, #S} in tmux.conf).
    identity = "PREFIX" if state == "prefix" else "DOT"

    def rendered():
        text = terminal.screen()
        return text if identity in text and "project" in text else ""

    # Poll rather than sleep a fixed interval: after a zoom or a
    # resize, kitty can show the redrawn pane before tmux's
    # status line, and a slow runner then caught a screen with
    # no bottom bar at all.
    try:
        screen = wait_for(rendered)
    except RuntimeError:
        screen = terminal.screen()
        prefix = terminal.server.client("prefix")
        top = (screen.splitlines() or [""])[0]
        raise AssertionError(f"identity/location missing: {where}: "
                             f"prefix={prefix} top={top!r} bottom={screen[-250:]}")
    if "bg=#" in screen or "fg=#" in screen:
        raise AssertionError("unrendered tmux style escaped into text")
    return screen


def shoot(terminal, theme, width, state, output):
    """One screenshot of one state, and its evidence for the manifest."""
    restore = enter_state(terminal, state)
    terminal.server.tmux("refresh-client", "-S")
    screen = rendered_screen(terminal, state, f"{theme}/{terminal.label}/{width}/{state}")
    filename = f"{theme}-{terminal.label}-{width}-{state}.png"
    target = output / filename
    run("import", "-window", terminal.window, str(target))
    image = Image.open(target).convert("RGB")
    if image.width < width * 5 or image.height < 200:
        raise AssertionError("invalid screenshot geometry")
    report = {"file": filename, "theme": theme, "font": terminal.font,
              "columns": width, "state": state, "pixels": list(image.size),
              "sha256": hashlib.sha256(target.read_bytes()).hexdigest(),
              "status_text": screen.splitlines()[-1]}
    restore()
    return report


def shoot_all(terminal, output, quick):
    """Every theme, width and state in this terminal."""
    families = ["maui"] if quick else ["maui", "berlin"]
    widths = [80] if quick else [80, 100, 120, 160]
    reports = []
    for theme in (f"{family}-{mode}" for family in families for mode in ("dark", "light")):
        terminal.apply_theme(theme)
        for width in widths:
            terminal.resize(width)
            reports += [shoot(terminal, theme, width, state, output) for state in STATES]
    return reports


def write_manifest(output, reports):
    (output / "manifest.json").write_text(json.dumps({"renderer": "real Kitty X11 + tmux",
        "native_platform": "Linux container", "native_other_terminals": False,
        "fallback_icons": "ASCII substitutions in fixture only", "captures": reports}, indent=2) + "\n")


def capture(output, quick=False):
    output.mkdir(parents=True, exist_ok=True)
    check_fonts()
    reports = []
    with tempfile.TemporaryDirectory(prefix="dot-visual-") as temporary:
        server = Server(Path(temporary))
        terminals = []
        try:
            server.start()
            for label in FONTS:
                terminal = Terminal(server, label)
                terminals.append(terminal)
                terminal.wait_until_ready()
                reports += shoot_all(terminal, output, quick)
                terminal.close()
            write_manifest(output, reports)
        finally:
            server.kill()
            for terminal in terminals:
                terminal.kill()
    print(f"PASS: {len(reports)} real terminal captures; manifest in {output}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, default=Path("/output"))
    parser.add_argument("--quick", action="store_true")
    args = parser.parse_args()
    capture(args.output, args.quick)

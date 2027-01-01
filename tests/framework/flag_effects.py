#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""What a home gets with each choice of feature flags.

    flag_effects.py TREE WORK ROWS

ROWS is proofs/vectors/effects.tsv: the system, the flags that are on, and
what comes with them. The rows are printed again with what chezmoi and
sync-ai-cli-themes.py really do. Files are compared with a home that has every
flag off, so a file that the model does not know is printed by its path, and a
folder that came only in part says so.
"""

import concurrent.futures
import json
import os
import pathlib
import re
import subprocess
import sys

# What a template writes only when the flag is on. Every template is rendered
# in one call, each after a line that names it.
TEXT = {
    "the table of aliases": ("defaults/dot_config/zsh/dot_zshrc.tmpl", "DOTFILES_ALIAS_WRAPPER:=1}"),
    "cargo-audit": ("install/provision/run_onchange_26-rust-tools.sh.tmpl", '\ninstall_cargo_tool "cargo-audit"'),
    "terraform": ("install/provision/run_onchange_10-linux-packages.sh.tmpl", "\ninfra_packages=(podman terraform "),
    "ansible-lint": ("install/provision/run_onchange_25-python-tools.sh.tmpl", '\ninstall_python_tool "ansible-lint"'),
    "Brewfile.cask": ("install/provision/run_onchange_10-darwin-packages.sh.tmpl", "\n  brew bundle --file=\"$HOME/.config/shell/Brewfile.cask\""),
    "keys for dms in niri": ("defaults/dot_config/niri/config.kdl.tmpl", '{ spawn "dms" '),
    "grey smoothing of text": ("defaults/dot_config/fontconfig/fonts.conf.tmpl", "<const>none</const>"),
    "desktop settings of kitty": ("defaults/dot_config/kitty/kitty.conf.tmpl", "\nlinux_display_server wayland"),
    "desktop settings of ghostty": ("defaults/dot_config/ghostty/config.tmpl", "\ngtk-tabs-location = top"),
}
PROVIDERS = ("codex", "claude", "gemini", "agy", "qwen", "opencode")


class Tree:
    """The source, and one home for every question, which nothing writes to."""

    def __init__(self, tree: pathlib.Path, work: pathlib.Path, flags: list[str]):
        self.tree, self.work, self.flags = tree, work, flags
        self.home = work / "home"
        self.home.mkdir(parents=True)
        self.templates = "".join(
            f"\n== {what} ==\n{(tree / name).read_text(encoding='utf-8')}" for what, (name, _) in TEXT.items()
        )
        (work / "palette").write_text("DOT_PALETTE=palette.v1\nTHEME=demo\nMODE=dark\n", encoding="utf-8")

    def config(self, host: str, on: set[str]) -> pathlib.Path:
        """The settings of a host: every flag said, each in the way a user writes it."""
        folder = self.work / host.replace(" ", "-")
        folder.mkdir()
        lines = [f"data.features.{flag} = {str(flag in on).lower()}\n" for flag in self.flags]
        (folder / "chezmoi.toml").write_text("".join(lines), encoding="utf-8")
        return folder

    def chezmoi(self, system: str, folder: pathlib.Path, *words: str, text: str = "") -> str:
        command = [
            "chezmoi", "--config", folder / "chezmoi.toml", "--source", self.tree, "--destination", self.home,
            "--persistent-state", folder / f"{system}.boltdb", "--cache", folder / f"{system}-cache",
            *words, "--override-data", json.dumps({"chezmoi": {"os": system}}),
        ]  # fmt: skip
        # Without this, chezmoi downloads the externals, even to leave them out.
        env = {"HOME": str(self.home), "PATH": os.environ["PATH"], "DOTFILES_EXTERNALS": "0"}
        done = subprocess.run(command, input=text, env=env, capture_output=True, text=True, check=False)
        if done.returncode:
            raise SystemExit(f"{system}, {folder.name}: {done.stderr[-600:]}")
        return done.stdout

    def files(self, system: str, folder: pathlib.Path) -> set[str]:
        listed = self.chezmoi(system, folder, "managed", "--include", "files,symlinks", "--exclude", "externals")
        return set(listed.splitlines())

    def texts(self, system: str, folder: pathlib.Path, files: set[str]) -> set[str]:
        """What the templates of TEXT write, by its name in the model. A file
        that this home does not get writes nothing."""
        rendered = self.chezmoi(system, folder, "execute-template", text=self.templates)
        parts = re.split("|".join(f"== ({re.escape(what)}) ==" for what in TEXT), rendered)
        parts = [part for part in parts if part is not None]
        parts = dict(zip(parts[1::2], parts[2::2]))
        return {
            what for what, (name, sign) in TEXT.items()
            if sign in "\n" + parts[what] and (name.startswith("install/") or target(name) in files)
        }  # fmt: skip

    def themes(self, folder: pathlib.Path) -> set[str]:
        """The AI tools that the theme is given to, in a home of their own."""
        script = self.tree / "plugins/theme/libexec/sync-ai-cli-themes.py"
        home = folder / "themed"
        (home / ".config/opencode").mkdir(parents=True)  # its theme needs the folder
        command = [
            sys.executable, script, "--json", "--palette", self.work / "palette", "--home", home,
            "--defaults-config", self.tree / "defaults/.chezmoidata.toml", "--machine-config", folder / "chezmoi.toml",
        ]  # fmt: skip
        done = subprocess.run(command, capture_output=True, text=True, check=False)
        answers = json.loads(done.stdout)
        rows = answers["providers"]
        if {row["provider"] for row in rows} != set(PROVIDERS):
            raise SystemExit(f"the theme knows other tools: {done.stdout[:400]}{done.stderr[-400:]}")
        return {f"theme of {row['provider']}" for row in rows if row["status"] != "disabled"}


def target(name: str) -> str:
    """Where chezmoi puts a template of the source."""
    return name.removeprefix("defaults/").removesuffix(".tmpl").replace("dot_", ".")


def named(files: set[str], every: set[str], known: list[str]) -> set[str]:
    """FILES by the names of the model: the longest path that holds each."""
    shown = set()
    groups: dict[str, set[str]] = {}
    for file in every | files:
        holders = [name for name in known if file == name or file.startswith(name + "/")]
        groups.setdefault(max(holders, key=len, default=file), set()).add(file)
    for name, group in groups.items():
        if group <= files:
            shown.add(name)
        elif group & files:
            shown.add(f"part of {name}")
    return shown


def flags_on(host: str, flags: list[str]) -> set[str]:
    if host in ("none", "all"):
        return set(flags) if host == "all" else set()
    if host.startswith("only "):
        return {host.removeprefix("only ")}
    return set(flags) - {host.removeprefix("all but ")}


def main() -> int:
    tree, work, source = (pathlib.Path(word).resolve() for word in sys.argv[1:4])
    rows = [line.split("\t") for line in source.read_text(encoding="utf-8").splitlines()]
    hosts = list(dict.fromkeys(host for _, host, _ in rows))
    systems = list(dict.fromkeys(system for system, _, _ in rows))
    flags = [host.removeprefix("only ") for host in hosts if host.startswith("only ")]
    known = list(dict.fromkeys(what for _, _, shown in rows for what in shown.split(", ") if what))
    home = Tree(tree, work, flags)
    folders = {host: home.config(host, flags_on(host, flags)) for host in hosts}
    asked = [(system, host) for system in systems for host in hosts]
    with concurrent.futures.ThreadPoolExecutor(max(2, min(8, (os.cpu_count() or 2) // 2))) as pool:
        files = dict(zip(asked, pool.map(lambda key: home.files(key[0], folders[key[1]]), asked)))
        texts = dict(zip(asked, pool.map(lambda key: home.texts(key[0], folders[key[1]], files[key]), asked)))
        themes = dict(zip(hosts, pool.map(lambda host: home.themes(folders[host]), hosts)))
    for system, host, shown in rows:
        base = files[system, "none"]
        gone = {f"no {file}" for file in base - files[system, host]}
        new = named(files[system, host] - base, files[system, "all"] - base, known)
        found = new | gone | texts[system, host] | themes[host]
        expected = shown.split(", ")
        order = [what for what in expected if what in found] + sorted(found - set(expected))
        print(system, host, ", ".join(order), sep="\t")
    return 0


if __name__ == "__main__":
    sys.exit(main())

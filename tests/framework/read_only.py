#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Run every read command of `dot` in a home of its own, and name each file
that it made, changed or removed.

    read_only.py BASH TREE WORK [--allow FILE] [--only COMMAND] [--jobs N]

A read command is one whose verb has the effect "read" in
schemas/cli/verbs.json, so a new one is in at once. TREE is a copy of the
checkout: a command must not write there either. Each run has an empty
environment, a new HOME with every XDG folder and TMPDIR in it, and a PATH of
the basic tools and of stand-ins for whatever could reach the network or the
system. What a run leaves is compared file by file: kind, mode and content.

--allow names a file of lines `command <TAB> path <TAB> reason`, with shell
patterns in the first two. An entry that no run needs is reported too, so the
list can only shrink. For the checkout the command is "the checkout". Prints one line for each fault; the status is 1 if any.
"""

import argparse
import concurrent.futures
import fnmatch
import hashlib
import json
import os
import pathlib
import shutil
import stat
import subprocess
import sys
import tempfile

TOOLS = """awk basename bash cat chmod cksum cmp column cp cut date df diff dirname du env expr find git grep gzip head
hostname id join jq ln locale ls mkdir mkfifo mktemp mv od paste perl printf ps python3 readlink realpath rm rmdir
sed seq sh sha256sum shasum sleep sort stat stty tail tar tee test timeout touch tr true tty uname uniq wc whoami which
xargs zsh zstd""".split()
# Would reach the network, another program's server or the machine's settings.
# In half the runs each of them fails, in the other half each says nothing and
# succeeds; the second list is not there at all in the first half.
STAND_INS = """brew cosign curl defaults dig docker gh gpg launchctl networksetup nmcli npm op osascript pass ping
pip3 scutil security socketfilterfw sops ssh sudo systemctl ufw wget""".split()
MORE_STAND_INS = "claude codex fc-list glow gsettings herdr hyperfine opencode tmux wasmtime".split()
# They start the agent, and hold nobody.
SANDBOX = {"bwrap": 'while [ "$1" != -- ]; do shift; done; shift; exec "$@"', "sandbox-exec": 'shift 2; exec "$@"'}
CHEZMOI = """case "$1" in
  source-path) echo "$HOME/.dotfiles" ;;
  --version) echo "chezmoi version v2.75.0" ;;
  managed) printf '.zshrc\\n.config/app/settings\\n' ;;
  status) echo " M .zshrc" ;;
  data) echo '{"profile": "laptop", "theme": "macos-blue-dark"}' ;;
esac"""
MISE = """case "$*" in *--json*) echo '{"node": [{"version": "22.1.0", "installed": true}]}' ;; *) echo "node 22.1.0" ;; esac"""
# What a command shows one of, or needs to have before it reads anything.
EXAMPLES = {
    "agent mode show": ["ask"], "agent card show": ["--json"], "agent log show": ["5"],
    "ai ask": ["what is this"], "ai pattern show": ["review"], "ai pattern export": ["--hc", "review"],
    "attest verify": ["missing.json"], "cli show": ["config"], "cli completion show": ["zsh"],
    "config diff": ["--json"], "config profile show": ["laptop"], "doctor report show": ["--json"],
    "secret show": ["A_NAME"], "shell alias show": ["ll"], "system show": ["--json"], "shell alias export": ["--output", "-"],
    "ui select": ["one"], "ai wait": ["nobody", "--timeout", "1"], "session select": ["work"],
}
SEED = {
    ".config/ai/patterns/architect.md": "# Identity: Architect\nExplain.\n",
    ".config/ai/patterns/review.md": "# Identity: Reviewer\nRead the change.\n",
    ".zshrc": "alias ll='ls -l'\n", ".zsh_history": ": 1766000000:0;ls\n: 1766000001:0;git status\n",
    ".bash_history": "ls\n", ".gitconfig": "[user]\n\tname = Tester\n\temail = tester@example.com\n",
    ".config/app/settings": "a = 1\n", ".config/atuin/config.toml": "auto_sync = false\n",
    ".local/state/dot/cli/log.jsonl": '{"schema":"log.v1","ts":"2026-12-01T10:00:00Z","level":"info","event":"start"}\n',
    ".local/share/dotfiles/backups/backup_20260101_000000/.zshrc": "old\n",
    ".local/share/dotfiles/backups/backup_20260101_000000/.backup_meta": "seq=1\n",
    ".local/state/dot/session/saved/work": "/tmp\0sh\0", "Code/app/README.md": "# App\n",
}


def read_commands(tree):
    """The built commands whose verb reads, in the order of the table."""
    effects = {v["name"]: v["effect"] for v in json.loads((tree / "schemas/cli/verbs.json").read_text())["verbs"]}
    table = json.loads((tree / "lib/dot/data/commands.json").read_text())
    return [c["spelling"] for d in table["domains"] for c in d["commands"]
            if c["built"] and effects[c["spelling"].split()[-1]] == "read"]


def runs(names):
    """Each command as it is, and with an example of what it takes."""
    for name in names:
        yield name, []
        if name in EXAMPLES:
            yield name, EXAMPLES[name]


def write_program(path, body):
    path.write_text(f"#!/bin/sh\n{body}\n")
    path.chmod(0o755)


def programs(work, bash, tree, status):
    """The folder that is the whole PATH; its stand-ins exit with status."""
    folder = work / f"bin{status}"
    folder.mkdir()
    for tool in TOOLS:
        # A Mac's own python3 is 3.9, and dot needs 3.11: the one that runs this.
        given = {"bash": bash} | ({"python3": sys.executable} if sys.platform == "darwin" else {})
        found = given.get(tool) or shutil.which(tool, path="/usr/bin:/bin:/usr/sbin:/sbin:" + os.environ["PATH"])
        if found:
            (folder / tool).symlink_to(found)
    for name in STAND_INS + ([] if status else MORE_STAND_INS):
        write_program(folder / name, f"exit {status}")
    for name, body in SANDBOX.items():
        write_program(folder / name, body)
    write_program(folder / "chezmoi", CHEZMOI)
    write_program(folder / "mise", MISE)
    (folder / "dot").symlink_to(tree / "bin/dot")
    return folder


def look(root):
    """Everything below root: kind, mode, and what is in it."""
    seen = {}
    for folder, folders, files in os.walk(root):
        for name in folders + files:
            path = os.path.join(folder, name)
            info = os.lstat(path)
            kind, held = stat.S_IFMT(info.st_mode), ""
            if stat.S_ISLNK(info.st_mode):
                held = os.readlink(path)
            elif stat.S_ISREG(info.st_mode):
                with open(path, "rb") as content:
                    held = hashlib.sha256(content.read()).hexdigest()
            seen[os.path.relpath(path, root)] = (kind, stat.S_IMODE(info.st_mode), held)
    return seen


def changes(before, after):
    """`+ made`, `- removed` and `~ changed` paths."""
    both = before.keys() & after.keys()
    return ([f"+ {p}" for p in after.keys() - both] + [f"- {p}" for p in before.keys() - both]
            + [f"~ {p}" for p in both if before[p] != after[p]])


def new_home(home, tree):
    for name, text in SEED.items():
        path = home / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    for folder in (".cache", ".claude", ".local/share", "tmp", "run"):
        (home / folder).mkdir(parents=True, exist_ok=True)
    (home / "run").chmod(0o700)
    (home / ".dotfiles").symlink_to(tree)
    git = ["git", "-C", str(home / "Code/app")]
    subprocess.run([*git, "init", "-q"], check=True, env={"PATH": os.environ["PATH"], "HOME": str(home)})
    subprocess.run([*git, "add", "README.md"], check=True, env={"PATH": os.environ["PATH"], "HOME": str(home)})


def environment(home, path):
    return {
        "HOME": str(home), "ZDOTDIR": str(home), "XDG_CONFIG_HOME": f"{home}/.config",
        "XDG_DATA_HOME": f"{home}/.local/share", "XDG_STATE_HOME": f"{home}/.local/state",
        "XDG_CACHE_HOME": f"{home}/.cache", "XDG_RUNTIME_DIR": f"{home}/run", "TMPDIR": f"{home}/tmp",
        "PATH": str(path), "USER": "tester", "TERM": "dumb", "LANG": "C", "NO_COLOR": "1",
        "DOTFILES_NONINTERACTIVE": "1", "GIT_CONFIG_NOSYSTEM": "1",
    }


def run_one(args, path, name, words):
    """What the command changed, its status and how long it took."""
    home = pathlib.Path(tempfile.mkdtemp(prefix="home", dir=args.work))
    new_home(home, args.tree)
    before = look(home)
    command = [args.bash, str(args.tree / "bin/dot"), *name.split(), *words]
    try:
        status = subprocess.run(command, cwd=home / "Code/app", env=environment(home, path), stdin=subprocess.DEVNULL,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=args.timeout, check=False)
        said, code = status.stdout.decode(errors="replace"), status.returncode
    except subprocess.TimeoutExpired as late:
        said, code = (late.stdout or b"").decode(errors="replace"), "no end"
    found = sorted(changes(before, look(home)), key=lambda c: c[2:])
    shutil.rmtree(home)
    return name, words, code, said, found


def allowances(path):
    entries = []
    for line in path.read_text().splitlines() if path else []:
        if line and not line.startswith("#"):
            entries.append(tuple(line.split("\t")))
    return entries


def allowed_by(entries, name, change):
    return [e for e in entries if fnmatch.fnmatchcase(name, e[0]) and fnmatch.fnmatchcase(change[2:], e[1])]


def without_parents(found, entries, name):
    """The changes, less each new folder that only leads to an allowed one."""
    fine = [c[2:] for c in found if allowed_by(entries, name, c)]
    return [c for c in found if not (c[0] == "+" and any(path.startswith(c[2:] + "/") for path in fine))]


def faults_of(result, entries, used):
    name, words, code, said, found = result
    called = " ".join(["dot", name, *words]) if words or name != "the checkout" else name
    faults = []
    if code == "no end" or code == 127:
        faults.append(f"{called}: did not run ({code}): {said.strip()[-200:]}")
    for change in without_parents(found, entries, name):
        fitting = allowed_by(entries, name, change)
        used.update(fitting)
        if not fitting:
            faults.append(f"{called}: {change}")
    return faults


def arguments():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("bash")
    parser.add_argument("tree", type=pathlib.Path)
    parser.add_argument("work", type=pathlib.Path)
    parser.add_argument("--allow", type=pathlib.Path)
    parser.add_argument("--only")
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--timeout", type=int, default=60)
    parser.add_argument("--show", action="store_true", help="print the status of each run")
    return parser.parse_args()


def main():
    args = arguments()
    paths = [programs(args.work, args.bash, args.tree, status) for status in (1, 0)]
    names = [args.only] if args.only else read_commands(args.tree)
    entries, used, faults = allowances(args.allow), set(), []
    tree_before = look(args.tree)
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        waiting = [pool.submit(run_one, args, path, name, words) for name, words in runs(names) for path in paths]
        for result in (w.result() for w in waiting):
            faults += faults_of(result, entries, used)
            if args.show:
                print(f"# {result[2]} dot {result[0]} {' '.join(result[1])}: {result[3].strip()[-90:]!r}")
    faults += faults_of(("the checkout", [], 0, "", changes(tree_before, look(args.tree))), entries, used)
    # A Mac's sandbox needs none of the files made for that of Linux.
    if not args.only and sys.platform != "darwin" and all(shutil.which(tool) for tool in ("zsh", "zstd")):  # else two of them end early
        faults += [f"no command needs this allowance any more: {e[0]} {e[1]}" for e in entries if e not in used]
    print("\n".join(faults or [f"{len(names)} read commands, {len(waiting)} runs: nothing changed"]))
    return 1 if faults else 0


if __name__ == "__main__":
    sys.exit(main())

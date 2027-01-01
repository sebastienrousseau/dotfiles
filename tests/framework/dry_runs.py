#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""What a dry run leaves, and what the same command does without it.

    dry_runs.py BASH TREE WORK ROWS [--allow FILE] [--jobs N] [--show]

ROWS is proofs/vectors/dry-runs.tsv: the command, its words, what it is given
(names of GIVEN, NAME=value), the words that stand for a yes, and a phrase of
the preview; then whether the preview succeeds, whether the phrase is in it,
what it changed, and whether the real run changes something in such a home.
The rows are printed again with what the real command did, each in a home of
its own. A change is one of a file, a call to a program that changes things
outside the home, or an agent that is stopped or goes on.
"""

import concurrent.futures
import hashlib
import io
import json
import os
import pathlib
import platform
import re
import select
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time

import read_forms
import read_only
import read_status

IS_MAC = platform.system() == "Darwin"
# A sandbox goes by another program on each system, and a profile is long.
IN_SANDBOX = """case " $* " in *%s*) echo "[sandbox]" ;; *) echo "[sandbox, no network]" ;; esac >>"$CALLS"\n"""
# A stand-in says here what it was told. What only looks is not a change.
CALLED = """printf '%s %s\\n' "$(basename "$0")" "$*" >>"$CALLS"\n"""
LOOKS = re.compile(
    r"chezmoi (source-path|--version|status|diff|managed|data|execute-template|verify|dump)\b.*|"
    r"chezmoi .*--dry-run.*|mise (ls|prune --dry-run|--version|which|where|current|doctor|outdated)\b.*|"
    r"tmux (-V|list-|has-session|display|show).*|systemctl (show|is-active|is-enabled|cat|status|list).*|"
    r"(ufw|resolvectl) status.*|systemctl --user is-.*|brew list .*|defaults read .*|launchctl print .*|codex --version|gsettings get .*|curl (?!.* (-X|-d|--data)).*|ssh -[GQV].*|ssh-keygen -[Fl].*")
CHANGERS = "sudo ssh scp ufw systemctl resolvectl gsettings brew npm pip3 launchctl defaults socketfilterfw networksetup".split()
SKILL = "---\nname: knit\ndescription: Knits. Use when asked to knit.\n---\nKnit.\n"
# Each name: files of the home that it adds.
GIVEN = {
    "a skill": {"knit/SKILL.md": SKILL},
    "a part that is off": {".config/dot/parts-off": "fleet\n"},
    "a fleet": {".config/dotfiles/fleet.toml": '[hosts.box]\nssh = "me@box.example"\n'},
    "a lost session": {".local/state/dot/session/saved/work2": "HOME\0sh\0"},
    "a lost link": {},
    "an agent": {},
    "a paused agent": {},
    "a repository": {},
    "a registry": {},
    "a module": {},
    "a hook": {},
    "a faulty card": {},
    "a baseline": {},
    "a choice of no sandbox": {},
    "a key": {".ssh/id_ed25519": "a stand-in\n", ".ssh/id_ed25519.pub": "a stand-in\n", ".ssh/ca_key": "a stand-in\n"},
    "wallpapers": {"Pictures/Wallpapers/sea-light.jpg": "x\n", "Pictures/Wallpapers/hill-dark.jpg": "x\n"},
    "prices": {"prices.tsv": "x\n"},
}
# Programs that are there only with these: a clock that stops, and linters.
ALSO = {"herdr-core": {"herdr-core": """echo '{"ended": false, "children": []}'"""},
        "no time": {"sleep": "exit 1"}, "linters": {"shellcheck": "exit 0", "shfmt": "exit 0"},
        "a dark desktop": {"gsettings": "echo prefer-dark"}}
# What `dot` itself did before, in that home.
DONE = {"a module": "cli install own --yes", "a hook": "cli hook install --agent claude", "a paused agent": "agent suspend PID",
        "a baseline": "doctor snapshot new --baseline", "a choice of no sandbox": "agent mode set plan --no-sandbox"}
SERVES = """case "$*" in *own.tar.gz*) while [ "$1" != -o ]; do shift; done; cat "$HOME/own.tar.gz" >"$2"; exit ;; esac\n"""


def stand_ins(base):
    for name in CHANGERS:
        read_only.write_program(base / name, CALLED + "exit 0")
    for name, body in (("chezmoi", read_status.IN_STEP), ("mise", "exit 0"), ("tmux", read_status.TMUX), ("ssh-keygen", ""), ("codex", "echo an answer"), ("curl", SERVES + read_status.CURL)):
        read_only.write_program(base / name, CALLED + body)
    read_only.write_program(base / "bwrap", """case " $* " in *" --unshare-net "*) echo "[sandbox, no network]" ;; *) echo "[sandbox]" ;; esac >>"$CALLS"\n"""
                            + read_only.SANDBOX["bwrap"])
    read_only.write_program(base / "sandbox-exec", IN_SANDBOX % '"(allow network"' + read_only.SANDBOX["sandbox-exec"])
    for name in ("open", "osascript") if IS_MAC else ():
        read_only.write_program(base / name, CALLED + "exit 0")


def entries(args):
    """What a row does not speak of: what the list allows, that a command waits
    for its turn, and the folders a sandbox on macOS has to find there."""
    return [*read_only.allowances(args.allow), ("*", ".local/state/dot/*/lock"),
            *([("*", ".local/state/dot/ai/snapshots"), ("*", ".codex")] if IS_MAC else [])]


def is_elsewhere(given):
    """A row of the other system, which its own run replays."""
    return ("on Linux" if IS_MAC else "on a Mac") in given.split(", ")


def publish(home, version):
    """The registry of the home offers the module `own` in that version."""
    with tarfile.open(home / "own.tar.gz", "w:gz") as archive:
        text = f"# own {version}\n".encode()
        entry = tarfile.TarInfo("own/dot_ownrc")
        entry.size = len(text)
        archive.addfile(entry, io.BytesIO(text))
    digest = hashlib.sha256((home / "own.tar.gz").read_bytes()).hexdigest()
    module = {"name": "own", "version": version, "description": "a stand-in", "sha256": digest, "archive_url": "https://example.com/own.tar.gz"}
    (home / "registry.json").write_text(json.dumps({"version": 1, "modules": [module]}))


def faulty(home, tree):
    """A tree whose card for other agents lacks what it signs with."""
    root = home / "faulty"
    for name in (".well-known", "defaults/dot_config/dotfiles"):
        shutil.copytree(tree / name, root / name)
    card = root / "defaults/dot_config/dotfiles/agent-card.json"
    told = json.loads(card.read_text())
    del told["security"]["cardSigning"]
    card.write_text(json.dumps(told))
    return root


def repository(home):
    """The source is a checkout with two commits."""
    source = home / ".dotfiles"
    source.unlink()
    (source / "defaults").mkdir(parents=True)
    (source / ".chezmoiroot").write_text("defaults\n")
    git = ["git", "-C", str(source), "-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false"]
    subprocess.run([*git, "init", "-q"], check=True)
    # Git tidies up in the background after a commit, and its lock would come and go.
    subprocess.run([*git, "config", "maintenance.auto", "false"], check=True)
    subprocess.run([*git, "config", "gc.auto", "0"], check=True)
    for text in ("one", "two"):
        (source / "defaults/dot_ownrc").write_text(f"{text}\n")
        subprocess.run([*git, "add", "-A"], check=True)
        subprocess.run([*git, "commit", "-q", "-m", text], check=True)


def prepare(args, home, folder, given):
    env = read_forms.prepare(home, folder, args.tree, " ".join(w for w in given if "=" in w))
    give_files(home, folder, given)
    if "a lost link" in given:
        (home / ".local/bin/gone").symlink_to(home / "nowhere")
    if {"a registry", "a module"} & set(given):
        publish(home, "1.0.0")
    if "a wrong sum" in given:
        (home / "own.tar.gz").write_bytes(b"something else")
    if "a repository" in given:
        repository(home)
    if "a faulty card" in given:
        env |= {"REPO_ROOT": str(faulty(home, args.tree))}
    return env | {"CALLS": str(home.parent / "calls")}


def give_files(home, folder, given):
    """What GIVEN and ALSO have for each name, and the programs that move."""
    for name in given:
        for path, text in GIVEN.get(name, {}).items():
            (home / path).parent.mkdir(parents=True, exist_ok=True)
            (home / path).write_text(text.replace("HOME", str(home)))
        for program, body in ALSO.get(name, {}).items():
            (folder / program).unlink(missing_ok=True)
            read_only.write_program(folder / program, CALLED + body)
    if "no codex" in given:
        (folder / "codex").unlink()
    if "the program for themes" in given:
        shutil.copy(folder / "dot-theme-sync", home / ".local/bin")


def state_of(process):
    said = subprocess.run(["ps", "-o", "stat=", "-p", str(process.pid)], capture_output=True, text=True, check=False).stdout
    return "paused" if said.startswith("T") else "works"


def start_agent(home, folder, given):
    """An agent of this test alone; its number is the only one that is named."""
    if not {"an agent", "a paused agent"} & set(given):
        return None
    (folder / "claude").unlink()
    # Not sleep: on Ubuntu that is one program for many, which goes by its name.
    shutil.copy(shutil.which("bash"), folder / "claude")
    process = subprocess.Popen([folder / "claude", "-c", "read -t 90 -r _"], cwd=home, stdin=subprocess.PIPE)
    time.sleep(0.2)
    return process


def run(args, base, command, words, given):
    """The status, what was printed, and what changed."""
    work = pathlib.Path(tempfile.mkdtemp(prefix="dry", dir=args.work))
    home, folder = work / "home", work / "bin"
    home.mkdir()
    shutil.copytree(base, folder, symlinks=True)
    env = prepare(args, home, folder, given)
    tree = args.tree
    if "a tree of its own" in given:  # for what writes into the checkout
        tree = home / "checkout"
        shutil.copytree(args.tree, tree, symlinks=True)
    agent = start_agent(home, folder, given)

    def call(words):
        words = [word.replace("PID", str(agent.pid if agent else "")).replace("~/", f"{home}/") for word in words]
        # What it leaves in the background holds this pipe, and is waited for.
        ours, its = os.pipe()
        try:
            return subprocess.run([args.bash, str(tree / "bin/dot"), *words], cwd=home / "Code/app", env=env, pass_fds=(its,),
                                  stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60, check=False)
        finally:
            os.close(its)
            select.select([ours], [], [], 30)
            os.close(ours)

    for name in DONE.keys() & set(given):
        call(DONE[name].split())
    if "a module" in given:
        # The stand-in of chezmoi did not write what the module has.
        (home / ".ownrc").write_text("# own 1.0.0\n")
        publish(home, "2.0.0")
        shutil.rmtree(home / ".cache/dotfiles/registry")
    (work / "calls").write_text("")
    before, was = read_only.look(home), agent and state_of(agent)
    try:
        done = call([*command.split(), *words])
        code, said = done.returncode, done.stdout.decode(errors="replace")
    except subprocess.TimeoutExpired:
        code, said = "no end", ""
    made = read_only.without_parents(sorted(read_only.changes(before, read_only.look(home))), args.entries, command)
    made = read_forms.written([change for change in made if not read_only.allowed_by(args.entries, command, change)])
    made += [line for line in (work / "calls").read_text().splitlines() if not LOOKS.fullmatch(line)]
    if agent:
        made += [f"the agent {state_of(agent)}"] if state_of(agent) != was else []
        agent.kill()
        agent.wait()
    shutil.rmtree(work)
    return code, said, made


def run_row(args, base, row):
    command, text, given, agreed, phrase = row[:5]
    words, given = text.split(), given.split(", ")
    code, said, left = run(args, base, command, words, given)
    _, done, real = run(args, base, command, [w for w in words if w != "--dry-run"] + agreed.split(), given)
    seen = phrase in " ".join(said.split())
    cells = [*row[:5], "yes" if code == 0 else "no", "yes" if seen else "no", ", ".join(left), "yes" if real else "no"]
    return cells, f"{code} {' '.join(said.split())[-260:]!r} REAL {real[:5]} {' '.join(done.split())[-260:]!r}"


def main():
    args = read_status.arguments()
    args.entries = entries(args)
    base = read_status.base_of(args)
    stand_ins(base)
    rows = [line.split("\t") for line in args.rows.read_text().splitlines()]
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        for cells, shown in pool.map(lambda row: run_row(args, base, row), rows):
            print("\t".join(cells))
            if args.show:
                print(f"{'|'.join(cells)}: {shown}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())

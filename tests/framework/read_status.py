#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Whether the status of a reading command says that it worked.

    read_status.py BASH TREE WORK ROWS [--allow FILE] [--jobs N] [--show]

ROWS is proofs/vectors/reads.tsv: the command, the words after it, what is
there, whether every file stayed as it was, and whether it succeeds. What is
there is "all", "only NAME, NAME" or "no NAME". The rows are printed again
with what the real command did, each in a home of its own. read_only.py makes
that home and compares it; --allow is its list of what a command may leave.
Whatever could reach a network, a server or this machine's settings is a
stand-in, and no secret is there but one made up.
"""

import argparse
import concurrent.futures
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile

import read_only

UNIT = """case "$*" in
  *ufw*) printf 'LoadState=loaded\\nActiveState=active\\nUnitFileState=enabled\\n' ;;
  *) printf 'LoadState=not-found\\nActiveState=inactive\\nUnitFileState=\\n' ;;
esac"""
DESKTOP = """case "$3" in lock-enabled) echo true ;; automount*) echo false ;; idle-delay) echo 'uint32 300' ;;
  lock-delay) echo 'uint32 0' ;; esac"""
RESOLVER = r"""printf 'Global\n  Protocols: +DNSOverTLS\n  resolv.conf mode: stub\n  DNS Servers: 1.1.1.1\n'"""
USAGE = """{"uptime_seconds":5,"requests":0,"errors":0,"streamed":0,"input_tokens":0,"output_tokens":0,"images":0,
"tool_calls":0,"cost_usd":0,"budget":{"spent_today_usd":0,"daily_usd":0},"by_model":{}}"""
# It reads the key as curl does: `printf | curl` fails when nobody does.
CURL = f"""case " $* " in *" -K - "*) cat >/dev/null ;; esac
while [ $# -gt 0 ]; do
  case "$1" in -o) to="$2" ;; file://*) from="${{1#file://}}" ;; esac
  shift
done
if [ -n "$from" ]; then cat "$from" >"$to"; else echo '{USAGE}' >"$to" && printf 200; fi"""
TMUX = """case "$1" in list-sessions) echo work ;; list-panes) echo %1 ;; has-session) case "$*" in *=work*) ;; *) exit 1 ;; esac ;; esac"""
ALIASES = "c q e l ll la lr lra lt lta h a d _ i".split()
# What an agent is started in, on Linux and on a Mac: here it only starts it.
# Each thing a command may need: programs on PATH, and files of the home.
PROGRAMS = {
    "tmux": TMUX, "systemctl": UNIT, "gsettings": DESKTOP, "resolvectl": RESOLVER, "curl": CURL,
    "fc-list": "echo 'JetBrainsMono Nerd Font'", "findmnt": "echo /dev/mapper/root",
    "lsblk": "printf 'crypt\\npart\\ndisk\\n'", "wasmtime": """[ "$1" = --version ] || cat >/dev/null; echo '{"verified": true}'""",
    "claude": "cat >/dev/null; echo an answer", "fzf": "head -n 1", "pass": "echo stand-in", "minisign": "exit 0",
    "dot-ai": "exit 0", "dot-ai-proxy": "exit 0", "dot-mcp": 'case "$*" in *no-such*) exit 64 ;; esac',
    "dot-top": '[ "$1" != --help ] || echo "  record show  report show  live view"',
    "ssh-keygen": """for last in "$@"; do :; done; echo a signature >"$last.sig\"""",
}
FILES = {
    "dot-policy": (".local/bin/dot-policy", "#!/bin/sh\n"),
    "architect": (".config/ai/patterns/architect.md", "# Identity: Architect\nExplain.\n"),
    "agent state": (".local/state/dot/cli/agents/claude/1.json",
                    '{"pane":"%1","time":"2026-12-01T10:00:00Z","state":"done"}\n'),
    "pattern": (".config/ai/patterns/review.md", "# Identity: Reviewer\nRead.\n"),
    "gateway log": (".local/state/dot/ai/serve/usage.jsonl", '{"ts":"2026-12-01T10:00:00Z","model":"m"}\n'),
    "store": (".password-store/.gpg-id", "tester@example.com\n"),
    "signing key": (".config/git/config", "[gpg]\n\tformat = ssh\n[user]\n\tsigningkey = key::ssh-ed25519 AAAA tester\n"),
    "verifier": ("verifier.wasm", "a stand-in\n"),
    "registry": ("registry.json", json.dumps({"version": 1, "modules": [{
        "name": "config", "version": "1.0.0", "description": "a stand-in", "sha256": "0" * 64,
        "archive_url": "https://example.com/config.tar.gz"}]})),
    "signature": ("registry.json.minisig", "a stand-in\n"),
    "aliases": (".config/shell/90-ux-aliases.sh", "".join(f"alias {a}='x'\n" for a in ALIASES)),
}
# Always there, in place of this machine's /etc: its firewall may be off.
ETC = {"ufw/ufw.conf": "ENABLED=yes\n", "default/ufw": 'DEFAULT_INPUT_POLICY="DROP"\n', "resolv.conf": "nameserver 1.1.1.1\n"}
# What the environment says; a made-up key, which only the stand-in curl gets.
SETTINGS = {"_DOT_PLATFORM_ID": "linux", "OSTYPE": "linux-gnu", "XDG_CURRENT_DESKTOP": "GNOME", "SHELL": "/bin/zsh"}
IN_STEP = """case "$*" in *no-such*) exit 1 ;; esac
case "$1" in source-path) echo "$HOME/.dotfiles/defaults" ;; --version) echo "chezmoi version v2.75.0" ;;
  managed) echo .zshrc ;; data) echo '{"profile": "laptop", "theme": "macos-blue-dark"}' ;; esac"""

THINGS = PROGRAMS.keys() | FILES.keys() | {"sandbox", "files in step", "key", "terminal"}
TERMINAL = [sys.executable, str(pathlib.Path(__file__).with_name("pty_run.py")), "--", "sh", "-c",
            """printf 'one\\ntwo\\n' | "$@\"""", "sh"]


def home_of(home, tree):
    read_only.new_home(home, tree)
    for name, text in [*FILES.values(), *((f"etc/{name}", text) for name, text in ETC.items())]:
        path = home / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        if text.startswith("#!"):
            path.chmod(0o755)
    (home / ".claude").mkdir(exist_ok=True)  # an agent that is installed has its folder


def lacking(world):
    """The things that are not there: "all", "no NAME" or "only NAME, ..."."""
    kind, _, names = world.partition(" ")
    if kind == "all":
        return set()
    named = set(names.split(", ")) - {""}
    unknown = named - THINGS
    if unknown:
        raise SystemExit(f"read_status.py: no such thing: {', '.join(sorted(unknown))}")
    return named if kind == "no" else THINGS - named


def take_away(home, folder, gone):
    """Remove what is gone; give what the environment then says."""
    for name in gone & FILES.keys():
        (home / FILES[name][0]).unlink()
    for name in (gone & PROGRAMS.keys()) | (read_only.SANDBOX.keys() if "sandbox" in gone else set()):
        (folder / name).unlink()
    if "files in step" in gone:
        read_only.write_program(folder / "chezmoi", IN_STEP + "\n[ \"$1\" != status ] || echo ' M .zshrc'")
    paths = {"DOT_ETC": f"{home}/etc", "DOT_SYS_WASM": f"{home}/verifier.wasm", "DOTFILES_REGISTRY_URL": f"file://{home}/registry.json"}
    return SETTINGS | paths | ({} if "key" in gone else {"DOT_AI_API_KEY": "stand-in"})


def run_row(args, base, row):
    """The row, the status, what was printed, and each change not allowed."""
    command, words, world = row[:3]
    gone = lacking(world)
    work = pathlib.Path(tempfile.mkdtemp(prefix="row", dir=args.work))
    home, folder = work / "home", work / "bin"
    home.mkdir()
    shutil.copytree(base, folder, symlinks=True)
    home_of(home, args.tree)
    env = read_only.environment(home, folder) | take_away(home, folder, gone)
    before = read_only.look(home)
    call = [args.bash, str(args.tree / "bin/dot"), *command.split(), *words.split()]
    if command == "ui select" and "terminal" not in gone:
        call = TERMINAL + call
    try:
        run = subprocess.run(call, cwd=home / "Code/app", env=env, input=b"one\ntwo\n",
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60, check=False)
        code, said = run.returncode, run.stdout.decode(errors="replace")
    except subprocess.TimeoutExpired:
        code, said = "no end", ""
    found = read_only.changes(before, read_only.look(home))
    faults = read_only.faults_of((command, [], 0, "", found), args.entries, set())
    shutil.rmtree(work)
    return row, code, said, faults


def arguments():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("bash")
    for name in ("tree", "work", "rows"):
        parser.add_argument(name, type=pathlib.Path)
    parser.add_argument("--allow", type=pathlib.Path)
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--show", action="store_true", help="say on stderr what each run printed last")
    return parser.parse_args()


def base_of(args):
    """The folder with the stand-ins that is the PATH of each run."""
    work = pathlib.Path(tempfile.mkdtemp(prefix="base", dir=args.work))
    base = read_only.programs(work, args.bash, args.tree, 0)
    for name, body in {**PROGRAMS, "chezmoi": IN_STEP}.items():
        read_only.write_program(base / name, body)
    for name, body in {"zsh": "exit 0", "zstd": "cat"}.items():  # where the machine has none
        if not (base / name).exists():
            read_only.write_program(base / name, body)
    return base


def main():
    args = arguments()
    args.entries = read_only.allowances(args.allow)
    base = base_of(args)
    rows = [line.split("\t") for line in args.rows.read_text().splitlines()]
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        for row, code, said, faults in pool.map(lambda r: run_row(args, base, r), rows):
            print("\t".join([*row[:3], "no" if faults else "yes", "yes" if code == 0 else "no"]))
            if args.show:
                print(f"{'|'.join(row[:3])}: {code} {faults or ''} {' '.join(said.split())[-170:]!r}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())

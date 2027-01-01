#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Check that every feature of the product is accounted for by a proof.

The features are read from the product: each domain, command, option and name
of lib/dot/data/commands.txt, each row of docs/reference/FEATURE-MATRIX.md,
each flag under [features] in defaults/.chezmoidata.toml, and the areas in
AREAS that are not commands. proofs/FEATURES.tsv has one line for each:

    feature <TAB> theorems <TAB> vectors <TAB> test

with theorems and vectors separated by commas. It fails when a feature has
no line; when a line names no such feature, vectors or test, or a test that
does not replay those vectors; when an area has only a routing theorem;
when a command has neither a theorem about what it decides nor, if it only
reads, a contract that is replayed against the real command; and when Lean does not know a theorem,
or it rests on `sorry` or on an axiom beyond Lean's own three.

proofs/ROUTING.txt holds how many options, matrix rows and flags have a
routing theorem only. The numbers only go down.

proofs/OPEN.txt names the commands whose theorem is still to be written. It
only shrinks: no release while it has a line.

    tools/ci/check-proof-coverage.py               # needs the built proofs
    tools/ci/check-proof-coverage.py --no-lean     # all but asking Lean
    tools/ci/check-proof-coverage.py --add         # a routing line for each
                                                   # command and flag without one,
                                                   # and the counts in the pages
"""

from __future__ import annotations

import argparse
import collections
import pathlib
import re
import subprocess
import sys
import tomllib

ROOT = pathlib.Path(__file__).resolve().parents[2]
AREAS = (
    "agent sandbox", "ai tool lookup", "alias tiers", "configuration merge", "containment of paths", "downloads", "environment",
    "generations", "hooks", "installer", "lock", "log format", "log retention", "prompt", "provisioning",
    "rollback", "secret quoting", "theme engine", "version comparison",
)
# Theorems about which code a word reaches and what a flag's value is, not
# about what that code decides or that flag turns on.
ROUTING = ("Dotfiles.Dispatch.", "Dotfiles.Listing.", "Dotfiles.Flags.")
# What holds for each command that only reads: it changes nothing, and its
# status says whether it worked. proofs/vectors/reads.tsv has its rows.
CONTRACT = "Dotfiles.Reads."
# What an option or a row of FEATURE-MATRIX.md makes of the answer of such a
# command: proofs/vectors/forms.tsv has the forms, each given to the real one.
# So have dry-runs.tsv what a command does with --dry-run and without, and
# options.tsv what each other option brings about, and scenes.tsv how a line
# that somebody types ends.
FORM = ("Dotfiles.Forms.", "Dotfiles.DryRuns.", "Dotfiles.Options.", "Dotfiles.Scenes.")
AXIOMS = {"propext", "Classical.choice", "Quot.sound"}
Line = collections.namedtuple("Line", "feature theorems vectors test")


def command_features(root: pathlib.Path) -> dict[str, str]:
    """Each feature of the command table, and the routing theorem about it."""
    found = {}
    for line in (root / "lib/dot/data/commands.txt").read_text().splitlines():
        kind, key, *rest = (line + "||").split("|")
        if kind == "cmd":
            found[f"command: {key}"] = "command_runs_its_handler" if rest[0] else "planned_command_runs_nothing"
        elif kind == "dom":
            found[f"domain: {key}"] = "dispatch_domain"
        elif kind == "obj":
            found[f"object: {key}"] = "unknown_verb_runs_nothing"
        elif kind == "flag":
            found[f"option: {key} --{rest[0]}"] = "command_runs_its_handler"
        elif kind == "run":
            found[f"spelling: {key}"] = "commands_are_sound"
        elif kind == "leg":
            found[f"old spelling: {key}"] = "commands_are_sound"
        elif kind == "alias":
            removed = rest[0] == "removed"
            found[f"old name: {key}"] = "removed_name_runs_nothing" if removed else "shortcut_is_its_target"
    return found


def effects(root: pathlib.Path) -> dict[str, str]:
    """What each command does, by the command table: "planned" without a handler."""
    rows = [line.split("|") for line in (root / "lib/dot/data/commands.txt").read_text().splitlines()]
    return {f"command: {row[1]}": row[3] if row[2] else "planned" for row in rows if row[0] == "cmd"}


def open_list(root: pathlib.Path) -> list[str]:
    path = root / "proofs/OPEN.txt"
    text = path.read_text(encoding="utf-8").splitlines() if path.is_file() else []
    return [line for line in text if line and not line.startswith("#")]


def proof_of(line: Line, effect: str) -> str:
    """How a command is proved: "own", "contract", "planned" or "" for not."""
    if decides(line):
        return "own"
    if effect == "planned" or (effect == "read" and has_contract(line)):
        return "planned" if effect == "planned" else "contract"
    return ""


def command_proofs(root: pathlib.Path, lines: list[Line]) -> dict[str, str]:
    known = effects(root)
    return {x.feature: proof_of(x, known[x.feature]) for x in lines if x.feature in known}


def unproved(root: pathlib.Path, lines: list[Line]) -> set[str]:
    return {feature for feature, proof in command_proofs(root, lines).items() if not proof}


def without_rows(root: pathlib.Path, lines: list[Line]) -> list[str]:
    """Contracts that the replay does not show both to work and to fail."""
    path, seen = root / "proofs/vectors/reads.tsv", collections.defaultdict(set)
    for row in path.read_text(encoding="utf-8").splitlines() if path.is_file() else []:
        cells = row.split("\t")
        seen[f"command: {cells[0]}"].add(cells[-1])
    return [f"{feature}: no row of reads.tsv in which it {'succeeds' if answer == 'yes' else 'fails'}"
            for feature, proof in command_proofs(root, lines).items() if proof == "contract"
            for answer in ("yes", "no") if answer not in seen[feature]]


def matrix_features(root: pathlib.Path) -> list[str]:
    rows = []
    for line in (root / "docs/reference/FEATURE-MATRIX.md").read_text().splitlines():
        cells = [c.strip() for c in re.split(r"(?<!\\)\|", line)]
        if line.startswith("| `") and len(cells) == 9:
            rows.append(f"matrix: {cells[1].replace('`', '')}: {cells[2]}")
    return rows


def flag_features(root: pathlib.Path) -> list[str]:
    def walk(prefix: str, table: dict) -> list[str]:
        names = []
        for key, value in table.items():
            names += walk(f"{prefix}{key}.", value) if isinstance(value, dict) else [f"flag: {prefix}{key}"]
        return names

    data = tomllib.loads((root / "defaults/.chezmoidata.toml").read_text())
    return walk("", data["features"])


def product(root: pathlib.Path) -> list[str]:
    return [*command_features(root), *matrix_features(root), *flag_features(root), *(f"area: {a}" for a in AREAS)]


def read_lines(path: pathlib.Path) -> tuple[list[Line], list[str]]:
    lines, problems = [], []
    for number, text in enumerate(path.read_text().splitlines(), 1):
        if not text or text.startswith("#"):
            continue
        cells = text.split("\t")
        if len(cells) != 4 or not all(cells):
            problems.append(f"line {number}: want feature, theorems, vectors and test")
            continue
        lines.append(Line(cells[0], cells[1].split(","), cells[2].split(","), cells[3]))
    return lines, problems


def repeated(names: list[str], what: str) -> list[str]:
    return [f"{what} twice: {n}" for n, count in collections.Counter(names).items() if count > 1]


def is_routing(theorem: str) -> bool:
    return theorem.startswith(ROUTING)


def decides(line: Line) -> bool:
    return not all(is_routing(t) or t.startswith((CONTRACT, *FORM)) for t in line.theorems)


def has_contract(line: Line) -> bool:
    return any(t.startswith(CONTRACT) for t in line.theorems)


def has_form(line: Line) -> bool:
    return any(t.startswith(FORM) for t in line.theorems)


def without_form(root: pathlib.Path, lines: list[Line]) -> list[str]:
    """Options and matrix rows said to have a form, or a dry run, that no vector is about."""
    told = set()
    for name, options, stands in (("forms", (1,), 9), ("dry-runs", (1, 3), None), ("options", (2,), None), ("scenes", (), 6)):
        path = root / f"proofs/vectors/{name}.tsv"
        for row in path.read_text(encoding="utf-8").splitlines() if path.is_file() else []:
            cells = row.split("\t")
            words = " ".join(cells[at] for at in options).split()
            told |= {f"option: {cells[0]} {word}" for word in words if word.startswith("--")}
            told |= {f"matrix: {row}" for row in cells[stands].split("; " if name == "forms" else " ;; ")} if stands else set()
    return [f"{x.feature}: no row of forms.tsv, dry-runs.tsv, options.tsv or scenes.tsv is about it" for x in lines if has_form(x) and x.feature not in told]


def evidence(root: pathlib.Path, vectors: str, test: str) -> str | None:
    """What is wrong with a pair of vectors and the test that replays them."""
    rows, path = root / "proofs/vectors" / f"{vectors}.tsv", root / test
    if not rows.is_file() or not rows.stat().st_size:
        return f"no vectors {vectors}"
    if not test.startswith("tests/unit/proofs/") or not path.is_file():
        return f"no test {test} under tests/unit/proofs"
    if not re.search(rf"^\s*proof_(?:replay|differences) {re.escape(vectors)}\s", path.read_text(), re.MULTILINE):
        return f"{test} does not replay {vectors}"
    return None


def wrong_routing(root: pathlib.Path, lines: list[Line]) -> list[str]:
    """Lines whose routing theorem is about something else than the feature: a
    command that got its handler after its line was written, for example. An
    option may name the stronger theorem that every declared option is taken."""
    commands, problems = command_features(root), []
    for line in lines:
        want = {f"Dotfiles.Dispatch.{commands.get(line.feature)}"}
        if line.feature.startswith("option: "):
            want.add("Dotfiles.Dispatch.declared_options_are_taken")
        got = {t for t in line.theorems if t.startswith("Dotfiles.Dispatch.")}
        if line.feature in commands and got and not got & want:
            problems.append(f"{line.feature}: the table says {' or '.join(sorted(want))}, the line {', '.join(sorted(got))}")
    return problems


def check_lines(root: pathlib.Path, features: list[str], lines: list[Line]) -> list[str]:
    known, named = set(features), {line.feature for line in lines}
    problems = repeated(features, "the product names a feature") + repeated([x.feature for x in lines], "a line is there")
    problems += [f"no line for: {f}" for f in features if f not in named]
    problems += [f"no such feature: {x.feature}" for x in lines if x.feature not in known]
    problems += [f"only routing is proved for {x.feature}" for x in lines
                 if x.feature.startswith("area: ") and not decides(x)]
    needed, still_open, known_effects = unproved(root, lines), open_list(root), effects(root)
    problems += [f"{f} only reads, and has neither a theorem about what it decides nor a contract"
                 if known_effects[f] == "read" else f"{f} changes something, and no theorem says what it decides"
                 for f in sorted(needed - set(still_open))]
    problems += without_rows(root, lines) + without_form(root, lines)
    problems += [f"proofs/OPEN.txt: {f} is not open: take the line out" for f in still_open if f not in needed]
    problems += wrong_routing(root, lines) + over_limit(root, lines)
    pairs = {(v, x.test): x.feature for x in lines for v in x.vectors}
    return problems + [f"{f}: {bad}" for (v, t), f in pairs.items() if (bad := evidence(root, v, t))]


def over_limit(root: pathlib.Path, lines: list[Line]) -> list[str]:
    """Kinds of feature with more, or fewer, routing lines than proofs/ROUTING.txt allows."""
    path = root / "proofs/ROUTING.txt"
    rows = path.read_text().splitlines() if path.is_file() else []
    limits = dict.fromkeys(("option", "matrix", "flag"), 0)
    limits |= {kind: int(number) for kind, number in (row.split() for row in rows if not row.startswith("#"))}
    have = collections.Counter(x.feature.split(":")[0] for x in lines if not decides(x) and not has_contract(x) and not has_form(x))
    return [f"{have[kind]} features of the kind {kind} have only a routing theorem, and proofs/ROUTING.txt says {limit}: "
            + ("prove what the new one decides" if have[kind] > limit else "lower it")
            for kind, limit in limits.items() if have[kind] != limit]


def ask_lean(root: pathlib.Path, theorems: list[str]) -> list[str]:
    """The theorems Lean does not vouch for, asked in one run."""
    source = "import Dotfiles\nimport Lean\nopen Lean Elab Command\nelab \"#only_theorem \" n:ident : command => do\n" \
        "  unless wasOriginallyTheorem (← getEnv) n.getId do throwError \"not a theorem\"\n"
    source += "".join(f"#only_theorem {t}\n#print axioms {t}\n" for t in theorems)
    try:
        run = subprocess.run(["lake", "env", "lean", "--stdin"], cwd=root / "proofs", input=source, text=True,
                             capture_output=True, check=False)
    except FileNotFoundError:
        return ["Lean is not installed: install it with elan (https://lean-lang.org), or use --no-lean to skip this part"]
    # One answer is a line, or several when the list of axioms is long.
    said = re.sub(r"\s+", " ", run.stdout)
    problems = [] if run.returncode == 0 else [f"Lean: {x}" for x in run.stdout.splitlines() if "error" in x][:20]
    for theorem in theorems:
        answer = re.search(rf"'{re.escape(theorem)}' (does not depend on any axioms|depends on axioms: \[([^\]]*)\])", said)
        axioms = set(filter(None, (answer[2] or "").split(", "))) if answer else {"unknown to Lean"}
        problems += [f"theorem {theorem}: {a}" for a in sorted(axioms - AXIOMS)]
    return problems


def routing_of(feature: str, commands: dict[str, str]) -> str | None:
    """The routing theorem of a command, or of the one a matrix row is about."""
    if feature in commands:
        return commands[feature]
    if not feature.startswith("matrix: "):
        return None
    names = re.split(r" → | \(retired", feature.split(": ")[1])
    name = names[1] if len(names) > 1 and names[1].startswith("dot ") else names[0]
    words = name.removeprefix("dot ").split()
    if words[0] in {"help", "version"}:
        return "help_and_version_only_show"
    kinds = ("command", "domain", "object", "spelling", "old spelling", "old name")
    for length in range(len(words), 0, -1):
        known = next((k for k in kinds if f"{k}: {' '.join(words[:length])}" in commands), None)
        if known == "domain" and length < len(words):
            return "unknown_verb_goes_to_the_plugin"
        if known:
            return commands[f"{known}: {' '.join(words[:length])}"]
    return None


def routing_line(feature: str, commands: dict[str, str]) -> Line | None:
    if feature.startswith("flag: "):
        return Line(feature, ["Dotfiles.Flags.host_decides"], ["flags"], "tests/unit/proofs/test_settings_model.sh")
    theorem = routing_of(feature, commands)
    test = "tests/unit/proofs/test_dispatch_model.sh"
    return Line(feature, [f"Dotfiles.Dispatch.{theorem}"], ["dispatch"], test) if theorem else None


def add(root: pathlib.Path, path: pathlib.Path) -> None:
    there = {line.feature for line in read_lines(path)[0]}
    commands = command_features(root)
    with path.open("a") as out:
        for feature in product(root):
            line = routing_line(feature, commands)
            if line and feature not in there:
                out.write("\t".join([feature, ",".join(line.theorems), ",".join(line.vectors), line.test]) + "\n")


def numbers(root: pathlib.Path, lines: list[Line], write: bool) -> list[str]:
    """The counts that proofs/README.md gives, when they are other ones; or, to write, correct them."""
    own = sum(decides(x) for x in lines)
    contracts = sum(has_contract(x) and not decides(x) for x in lines)
    forms = sum(has_form(x) and not decides(x) for x in lines)
    problems = []
    for page, pattern, right in (
        ("proofs/README.md", r"\*\*\d+ features have a theorem", f"**{own} features have a theorem"),
        ("proofs/README.md", r"\*\*\d+ commands have a contract", f"**{contracts} commands have a contract"),
        ("proofs/README.md", r"\*\*\d+ options and rows have a form", f"**{forms} options and rows have a form"),
        ("proofs/README.md", r"\*\*\d+ have one only", f"**{len(lines) - own - contracts - forms} have one only"),
    ):
        path = root / page
        if not path.is_file():
            continue
        text = path.read_text(encoding="utf-8")
        found = re.search(pattern, text)
        if write and found:
            path.write_text(text.replace(found[0], right), encoding="utf-8")
        elif not found or found[0] != right:
            problems.append(f"{page}: says \"{found[0] if found else 'nothing'}\", want \"{right}\": run this with --add")
    return problems


def report(root: pathlib.Path, features: list[str], lines: list[Line], theorems: list[str]) -> None:
    covered = [x for x in lines if x.feature in set(features)]
    own = sum(decides(x) for x in covered)
    print(f"proof coverage: {len(covered)} of {len(features)} features ({100 * len(covered) / len(features):.1f}%), "
          f"by {len(theorems)} theorems")
    print(f"  {own} have a theorem about a decision of their own")
    contracts = sum(has_contract(x) and not decides(x) for x in covered)
    forms = sum(has_form(x) and not decides(x) for x in covered)
    print(f"  {contracts} have a contract that is replayed: they only read")
    print(f"  {forms} have a form that is replayed: options and rows of those")
    print(f"  {len(covered) - own - contracts - forms} only about being routed, parsed, refused or set correctly")
    how = collections.Counter(command_proofs(root, lines).values())
    print(f"  of the commands, {how['own']} have a theorem about what they decide, {how['contract']} a contract, "
          f"{how['planned']} no code yet and {how['']} nothing: proofs/OPEN.txt")
    by_kind = collections.Counter((x.feature.split(":")[0], decides(x) or 2 * (has_contract(x) or has_form(x))) for x in covered)
    for kind in dict.fromkeys(f.split(":")[0] for f in features):
        print(f"  {kind:<13} {by_kind[kind, True]:>4} own {by_kind[kind, 2]:>4} contract {by_kind[kind, 0]:>4} routing")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--no-lean", action="store_true", help="do not ask Lean about the theorems")
    parser.add_argument("--add", action="store_true", help="write a routing line for each command and flag without one")
    parser.add_argument("--root", type=pathlib.Path, default=ROOT)
    args = parser.parse_args()
    path = args.root / "proofs/FEATURES.tsv"
    if args.add:
        add(args.root, path)
    features = product(args.root)
    lines, problems = read_lines(path)
    theorems = sorted({t for line in lines for t in line.theorems})
    problems += check_lines(args.root, features, lines) + numbers(args.root, lines, args.add)
    if not args.no_lean:
        problems += ask_lean(args.root, theorems)
    for problem in problems:
        print(f"proof coverage: {problem}", file=sys.stderr)
    report(args.root, features, lines, theorems)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())

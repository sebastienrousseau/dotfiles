#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Properties of the code that decides what is let through (P1.36): name and
version validation, version order, the changelog check, the archive guards of
both installers, and the colour conversion behind the themes.

Seeded and bounded: PROPERTY_SEED (577) picks the cases, PROPERTY_CASES (400)
how many. What is expected comes from a model written here, never from the
expression under test. PROPERTY_ROOT names another tree to test, such as one
with a mutation in it.
"""

from __future__ import annotations

import importlib.util
import io
import json
import os
import posixpath
import random
import string
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path

ROOT = Path(os.environ.get("PROPERTY_ROOT", Path(__file__).resolve().parents[3]))
SEED = int(os.environ.get("PROPERTY_SEED", "577"))
CASES = int(os.environ.get("PROPERTY_CASES", "400"))

NAME_CHARS = string.ascii_letters + string.digits + "._-"
# What a shell, a path or a terminal would act on, and letters that look the same.
NASTY = list(" /\\;|&$`'\"(){}<>*?~!#=:,@%^+[]\n\t\r\x1b\x7f") + ["é", "а", "١", "ａ", "$(id)", "../"]


def bash(script: str, *args: str, stdin: bytes = b"") -> subprocess.CompletedProcess:
    env = {**os.environ, "NO_COLOR": "1", "DOT_SDK": str(ROOT / "lib/dot")}
    return subprocess.run(["bash", "-c", script, "property", *args], input=stdin, env=env,
                          capture_output=True, timeout=120, check=False)


def verdicts(source: str, call: str, rows: list[tuple[str, ...]]) -> list[bool]:
    """Whether CALL (on $1, $2...) succeeds for each row, in one bash."""
    width = len(rows[0])
    script = f'''source "{ROOT}/{source}" >/dev/null 2>&1
check() {{ ( {call} ) >/dev/null 2>&1; }}
while row=(); for ((n = 0; n < {width}; n++)); do IFS= read -r -d "" "row[$n]" || exit 0; done; do
  if check "${{row[@]}}"; then printf 1; else printf 0; fi
done'''
    done = bash(script, stdin=b"".join(field.encode() + b"\0" for row in rows for field in row))
    answers = done.stdout.decode()
    if len(answers) != len(rows):
        raise AssertionError(f"{source}: {len(answers)} answers to {len(rows)} cases: {done.stderr[-400:]!r}")
    return [answer == "1" for answer in answers]


def spoil(rng: random.Random, text: str) -> str:
    """TEXT with something nasty put in at the start, the end or between."""
    at = rng.choice((0, len(text), rng.randint(0, len(text))))
    if rng.random() < 0.1:
        return text + "\n"  # some engines let `$` match before it
    return text[:at] + rng.choice(NASTY) + text[at:]


class Case(unittest.TestCase):
    def setUp(self):
        self.rng = random.Random(f"{SEED}:{self.id()}")

    def agree(self, cases, expected, actual):
        wrong = [(c, "accepted" if a else "refused")
                 for c, e, a in zip(cases, expected, actual, strict=True) if e != a]
        self.assertEqual([], wrong[:5], f"{len(wrong)} of {len(cases)} cases (PROPERTY_SEED={SEED})")


class Validation(Case):
    def test_a_name_holds_only_safe_characters(self):
        words = ["".join(self.rng.choices(NAME_CHARS, k=self.rng.randint(1, 12))) for _ in range(CASES)]
        names = [spoil(self.rng, w) if i % 2 else w for i, w in enumerate(words)] + [""]
        model = [n != "" and n[0] != "." and set(n) <= set(NAME_CHARS) for n in names]
        self.agree(names, model, verdicts("lib/dot/sdk.sh", 'validate_name "$1"', [(n,) for n in names]))

    def test_a_version_is_three_numbers(self):
        def version(i):
            parts = [str(self.rng.choice((0, 9, 10, self.rng.randint(0, 9999)))) for _ in range(3)]
            if i % 4 == 1:
                parts = parts[:2] if self.rng.random() < 0.5 else [*parts, "1"]
            text = ".".join(parts)
            return spoil(self.rng, text) if i % 4 == 3 else self.rng.choice(("v", "x")) + text if i % 4 == 2 else text

        def model(text):
            parts = text.split(".")
            return len(parts) == 3 and all(p and set(p) <= set(string.digits) for p in parts)

        versions = [version(i) for i in range(CASES)] + ["", "..", "1..2"]
        self.agree(versions, [model(v) for v in versions],
                   verdicts("scripts/version-sync.sh", 'validate_version "$1"', [(v,) for v in versions]))


class Order(Case):
    def pairs(self):
        """Pairs of versions that are often equal or differ in one part."""
        for _ in range(CASES):
            left = [self.rng.choice((0, 2, 9, 10, 11, 100)) for _ in range(3)]
            right = list(left)
            for _ in range(self.rng.randint(0, 2)):
                right[self.rng.randrange(3)] = self.rng.choice((0, 2, 9, 10, 11, 100))
            yield tuple(left), tuple(right)

    def test_versions_compare_as_numbers(self):
        pairs = list(self.pairs())
        rows = [(".".join(map(str, a)), ".".join(map(str, b))) for a, b in pairs]
        self.agree(rows, [a >= b for a, b in pairs],
                   verdicts("lib/dot/old-names.sh", '_dot_version_ge "$1" "$2"', rows))
        self.agree(rows, [b < a for a, b in pairs],
                   verdicts("install.sh", 'chezmoi_older_than "$1" "chezmoi version v$2, commit x"', rows))

    def test_a_changelog_lists_each_version_once_newest_first(self):
        check = load("tools/ci/check-changelog.py")
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "CHANGELOG.md"
            for _ in range(CASES):
                some = {tuple(self.rng.choice((0, 2, 9, 10, 30)) for _ in range(3)) for _ in range(6)}
                newest_first = sorted(some, reverse=True)
                shuffled = self.rng.sample(newest_first, len(newest_first))
                twice = [*newest_first, newest_first[-1]]
                for order in (newest_first, shuffled, twice):
                    path.write_text(changelog(order), encoding="utf-8")
                    errors = check.check_changelog(path)
                    self.assertEqual(order == newest_first, errors == [], f"{order}: {errors}")


def changelog(order) -> str:
    names = [".".join(map(str, v)) for v in order]
    sections = "".join(f"## [{n}] - 2026-01-02\n\n### Fixed\n\n- Item.\n\n" for n in names)
    return "# Changelog\n\n" + sections + "".join(f"[{n}]: https://example.com/{n}\n" for n in names)


def load(path: str):
    folder = str((ROOT / path).parent)
    if folder not in sys.path:
        sys.path.insert(0, folder)
    spec = importlib.util.spec_from_file_location(Path(path).stem.replace("-", "_"), ROOT / path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


HOSTILE = {
    "absolute": lambda p: ("/" + p, tarfile.REGTYPE),
    "climbs out": lambda p: ("../" + p, tarfile.REGTYPE),
    "climbs out from inside": lambda p: (f"{p}/../../../x", tarfile.REGTYPE),
    "ends in the parent": lambda p: (f"{p}/..", tarfile.DIRTYPE),
    "is the parent": lambda p: ("..", tarfile.REGTYPE),
    "symbolic link": lambda p: (p, tarfile.SYMTYPE),
    "hard link": lambda p: (p, tarfile.LNKTYPE),
    "named pipe": lambda p: (p, tarfile.FIFOTYPE),
    "device": lambda p: (p, tarfile.CHRTYPE),
}


class Containment(Case):
    """An archive of plain files under one folder passes; the same archive with
    one hostile entry, wherever it sits, does not."""

    REGISTRY = ("plugins/cli/libexec/registry.sh", '_registry_archive_is_safe "$1"')
    INSTALLER = ("install/lib/installers.sh",
                 'die() { echo "$*" >&2; exit 1; }; archive_paths_are_safe tar "$1"')

    def plain(self):
        for _ in range(self.rng.randint(1, 5)):
            depth = self.rng.randint(1, 4)
            words = ["".join(self.rng.choices(string.ascii_lowercase + "._-", k=self.rng.randint(3, 8)))
                     for _ in range(depth)]
            # "m" first: never "..", a chezmoi name or a leading dash.
            yield posixpath.join("module", *("m" + w for w in words)), tarfile.REGTYPE

    def write(self, path: Path, entries):
        with tarfile.open(path, "w:gz") as archive:
            for name, kind in entries:
                entry = tarfile.TarInfo(name)
                entry.type = kind
                entry.linkname = "../../x" if kind in (tarfile.SYMTYPE, tarfile.LNKTYPE) else ""
                entry.size = 4 if kind == tarfile.REGTYPE else 0
                archive.addfile(entry, io.BytesIO(b"text") if entry.size else None)

    def guarded(self, source, call, extra=None):
        kinds = HOSTILE | (extra or {})
        with tempfile.TemporaryDirectory() as folder:
            labels, expected, rows = [], [], []
            for i in range(CASES // 2):
                entries = list(self.plain())
                kind = None if i % 3 == 0 else self.rng.choice(sorted(kinds))
                if kind:
                    entries.insert(self.rng.randint(0, len(entries)), kinds[kind]("module/" + "m" * (i % 5 + 1)))
                path = Path(folder) / f"{i}.tar.gz"
                self.write(path, entries)
                labels.append((kind, entries))
                expected.append(kind is None)
                rows.append((str(path),))
            self.agree(labels, expected, verdicts(source, call, rows))

    def test_the_archive_installer_keeps_files_inside(self):
        self.guarded(*self.INSTALLER)

    def test_the_registry_installer_keeps_files_inside(self):
        active = {f"chezmoi acts on {word}": lambda p, word=word: (f"{p}/{word}", tarfile.REGTYPE)
                  for word in ("run_once_x.sh", ".chezmoiremove", "x.tmpl", "symlink_x", "remove_x", "modify_x")}
        self.guarded(*self.REGISTRY, active)

    def test_the_registry_index_holds_only_plain_fields(self):
        letters = string.ascii_lowercase + string.digits + "-"

        def model(name):
            return 1 <= len(name) <= 32 and set(name) <= set(letters) and name[0] != "-"

        modules, expected = [], []
        for i in range(CASES):
            module = {"name": "".join(self.rng.choices(letters, k=self.rng.randint(1, 34))),
                      "version": "1.2.3", "sha256": "0" * 64}
            spoilt = self.rng.choice(sorted(module)) if i % 2 else None
            if spoilt:
                module[spoilt] = spoil(self.rng, module[spoilt])
            modules.append(module)
            expected.append(model(module["name"]) and spoilt is None)
        with tempfile.TemporaryDirectory() as folder:
            rows = []
            for i, module in enumerate(modules):
                path = Path(folder) / f"{i}.json"
                more = {"description": "", "archive_url": "https://example.com/x.tar.gz"}
                path.write_text(json.dumps({"version": 1, "modules": [module | more]}), encoding="utf-8")
                rows.append((str(path),))
            self.agree(modules, expected,
                       verdicts(self.REGISTRY[0], '_registry_validate_index "$1"', rows))


class Colour(Case):
    @classmethod
    def setUpClass(cls):
        cls.maths = load("lib/dot/colour/maths.py")
        cls.extract = load("plugins/theme/libexec/extract-theme.py")
        cls.audit = load("plugins/theme/libexec/audit-palettes.py")

    def colours(self):
        corners = [(0, 0, 0), (255, 255, 255), (255, 0, 0), (0, 255, 0), (0, 0, 255), (10, 11, 12)]
        return corners + [tuple(self.rng.randrange(256) for _ in range(3)) for _ in range(CASES * 5)]

    def test_a_colour_survives_the_way_to_cielab_and_back(self):
        for rgb in self.colours():
            self.assertEqual(rgb, self.maths.hex_rgb(self.maths.rgb_hex(rgb)))
            for back in (self.maths.rgb_of(*self.maths.lab(rgb)),
                         self.extract.lab_to_rgb(*self.extract.rgb_to_lab(*rgb))):
                self.assertLessEqual(max(abs(a - b) for a, b in zip(rgb, back, strict=True)), 1, (rgb, back))

    def test_contrast_is_a_symmetric_ratio_that_every_script_agrees_on(self):
        colours = self.colours()
        for left, right in zip(colours, reversed(colours), strict=True):
            ratio = self.maths.contrast(left, right)
            self.assertEqual(ratio, self.maths.contrast(right, left))
            self.assertEqual(1.0, self.maths.contrast(left, left))
            self.assertTrue(1.0 <= ratio <= 21.0, ratio)
            self.assertAlmostEqual(ratio, self.extract.contrast_ratio(left, right), places=2)
            self.assertAlmostEqual(ratio, self.audit.contrast(left, right), places=2)
        self.assertAlmostEqual(21.0, self.maths.contrast((0, 0, 0), (255, 255, 255)), places=6)

    def test_lighter_never_measures_darker(self):
        for rgb in self.colours():
            channel = self.rng.randrange(3)
            brighter = tuple(min(255, c + 1) if i == channel else c for i, c in enumerate(rgb))
            self.assertGreaterEqual(self.maths.luminance(brighter), self.maths.luminance(rgb))

    def test_text_made_legible_reaches_seven_to_one(self):
        for rgb in self.colours()[:CASES]:
            dark = self.rng.random() < 0.5
            surface = tuple(self.rng.randrange(0, 40) if dark else self.rng.randrange(225, 256) for _ in range(3))
            text = self.maths.legible(self.maths.rgb_hex(rgb), [self.maths.rgb_hex(surface)])
            self.assertGreaterEqual(self.maths.contrast(self.maths.hex_rgb(text), surface), 7.0, (rgb, surface, text))


if __name__ == "__main__":
    unittest.main()

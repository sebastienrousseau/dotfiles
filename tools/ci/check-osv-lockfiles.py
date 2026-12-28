#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Ask osv.dev about every version this repository locks (P1.27).

Reads go.sum, Cargo.lock, package-lock.json, requirements*.txt and mise.lock
anywhere in the tree. Exit status:
  0  osv.dev answered for every version, and knows no advisory
  1  an advisory applies, or a locked tool has no advisory source
  2  osv.dev could not be asked: nothing was checked, so this is not a pass

An advisory that cannot be fixed yet is accepted in
supply-chain/osv-exceptions.toml, with a reason and an expiry date.

flake.lock is not covered, and every run says so: it locks commits of nixpkgs
and of flakes, OSV has no nixpkgs ecosystem and no advisory for those
repositories, so asking would always answer "nothing known".
"""

from __future__ import annotations

import argparse
import datetime
import http.client
import json
import pathlib
import re
import sys
import time
import tomllib
import urllib.error
import urllib.request

OSV_BATCH_URL = "https://api.osv.dev/v1/querybatch"
BATCH = 500
SKIP_DIRS = {".git", "node_modules", "vendor", "target", "_build", "build"}

# Where the advisories for each tool in mise.lock are filed: (ecosystem, package).
# A tool missing here fails the check, so a new one cannot go unscanned.
MISE_TOOLS = {
    "aqua:Nukesor/pueue/pueue": ("crates.io", "pueue"),
    "aqua:Nukesor/pueue/pueued": ("crates.io", "pueue"),
    "aqua:charmbracelet/glow": ("Go", "github.com/charmbracelet/glow/v2"),
    "aqua:charmbracelet/gum": ("Go", "github.com/charmbracelet/gum"),
    "aqua:charmbracelet/mods": ("Go", "github.com/charmbracelet/mods"),
    "aqua:golangci/golangci-lint": ("Go", "github.com/golangci/golangci-lint/v2"),
    "aqua:nushell/nushell": ("crates.io", "nu"),
    "bun": ("npm", "bun"),
    "go": ("Go", "stdlib"),
    "node": ("Bitnami", "node"),
    "opencode": ("npm", "opencode-ai"),
    "sops": ("Go", "github.com/getsops/sops/v3"),
    "starship": ("crates.io", "starship"),
    "wasmtime": ("crates.io", "wasmtime"),
    "yazi": ("crates.io", "yazi-fm"),
    "zellij": ("crates.io", "zellij"),
    "zoxide": ("crates.io", "zoxide"),
}

Pin = tuple[str, str, str]  # ecosystem, package, version


class Unreachable(Exception):
    """osv.dev gave no usable answer."""


def _go_sum(path: pathlib.Path) -> list[Pin]:
    """Return the modules whose code is used.

    A `/go.mod` line only records that a module was looked at while choosing
    versions; its code is never downloaded, let alone built.
    """
    rows = (line.split() for line in path.read_text(encoding="utf-8").splitlines())
    return [
        ("Go", r[0], r[1]) for r in rows if len(r) == 3 and not r[1].endswith("/go.mod")
    ]


def _cargo_lock(path: pathlib.Path) -> list[Pin]:
    packages = tomllib.loads(path.read_text(encoding="utf-8")).get("package", [])
    return [
        ("crates.io", p["name"], p["version"])
        for p in packages
        if p.get("source") is not None
    ]


def _package_lock(path: pathlib.Path) -> list[Pin]:
    packages = json.loads(path.read_text(encoding="utf-8")).get("packages", {})
    return [
        ("npm", p.get("name") or where.rpartition("node_modules/")[2], p["version"])
        for where, p in packages.items()
        if "node_modules/" in where and "version" in p
    ]


def _requirements(path: pathlib.Path) -> list[Pin]:
    pin = re.compile(r"^([A-Za-z0-9._-]+)(?:\[[^]]*\])?==([^\s;\\]+)", re.MULTILINE)
    return [("PyPI", n, v) for n, v in pin.findall(path.read_text(encoding="utf-8"))]


def _mise_lock(path: pathlib.Path) -> list[Pin]:
    pins: list[Pin] = []
    tools = tomllib.loads(path.read_text(encoding="utf-8")).get("tools", {})
    for tool, entries in tools.items():
        # An unmapped tool is reported by _unmapped.
        ecosystem, package = MISE_TOOLS.get(tool, ("", tool))
        pins += [(ecosystem, package, e["version"]) for e in entries]
    return pins


READERS = {
    "go.sum": _go_sum,
    "Cargo.lock": _cargo_lock,
    "package-lock.json": _package_lock,
    "requirements*.txt": _requirements,
    "mise.lock": _mise_lock,
}


def collect(root: pathlib.Path) -> dict[Pin, list[str]]:
    """Return every locked version, with the lockfiles that name it."""
    found: dict[Pin, list[str]] = {}
    for pattern, reader in READERS.items():
        for path in sorted(root.rglob(pattern)):
            name = path.relative_to(root)
            if SKIP_DIRS & set(name.parts):
                continue
            for pin in reader(path):
                files = found.setdefault(pin, [])
                if str(name) not in files:
                    files.append(str(name))
    return found


def _post(url: str, pins: list[Pin]) -> list[dict]:
    queries = [
        {"package": {"ecosystem": e, "name": n}, "version": v} for e, n, v in pins
    ]
    request = urllib.request.Request(
        url,
        data=json.dumps({"queries": queries}).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        results = json.loads(response.read().decode("utf-8")).get("results")
    if not isinstance(results, list) or len(results) != len(pins):
        raise ValueError("the answer does not cover every version asked about")
    return results


def query(url: str, pins: list[Pin], pause: float) -> list[dict]:
    """Ask about every pin, three tries a batch; Unreachable if one gets none."""
    results: list[dict] = []
    for start in range(0, len(pins), BATCH):
        chunk = pins[start : start + BATCH]
        for attempt in range(3):
            try:
                results += _post(url, chunk)
                break
            except (OSError, http.client.HTTPException, ValueError) as error:
                failure = error
                time.sleep(pause * (attempt + 1))
        else:
            raise Unreachable(str(failure))
    return results


def load_exceptions(path: pathlib.Path) -> dict[tuple[str, str], datetime.date]:
    """Return the accepted (advisory, package) pairs and when each expires."""
    if not path.exists():
        return {}
    entries = tomllib.loads(path.read_text(encoding="utf-8")).get("exception", [])
    for entry in entries:
        if not str(entry.get("reason", "")).strip():
            raise SystemExit(f"{path}: {entry.get('id')} has no reason")
    return {(e["id"], e["package"]): e["expires"] for e in entries}


def findings(
    found: dict[Pin, list[str]],
    results: list[dict],
    accepted: dict[tuple[str, str], datetime.date],
) -> list[str]:
    """Return a line for each advisory nobody has accepted."""
    today = datetime.datetime.now(datetime.UTC).date()
    lines: list[str] = []
    for (ecosystem, name, version), result in zip(found, results):
        files = ", ".join(found[ecosystem, name, version])
        for vuln in result.get("vulns") or []:
            expires = accepted.get((vuln["id"], name))
            if expires and expires >= today:
                continue
            note = f"; its exception expired on {expires}" if expires else ""
            lines.append(
                f"{vuln['id']} affects {name} {version} ({ecosystem}; {files}){note}: "
                f"https://osv.dev/vulnerability/{vuln['id']}"
            )
    return lines


def _unmapped(found: dict[Pin, list[str]]) -> list[str]:
    return [
        f"{name} (mise.lock) has no advisory source: add it to MISE_TOOLS in {__file__}"
        for ecosystem, name, _ in found
        if not ecosystem
    ]


def _say(lines: list[str]) -> None:
    for line in lines:
        print(f"check-osv-lockfiles: {line}", file=sys.stderr)


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="Ask osv.dev about every locked version.")
    ap.add_argument("--root", type=pathlib.Path, default=pathlib.Path("."))
    ap.add_argument("--url", default=OSV_BATCH_URL, help="querybatch endpoint")
    ap.add_argument("--retry-pause", type=float, default=2.0, help="seconds")
    args = ap.parse_args(argv)

    root = args.root.resolve()
    found = collect(root)
    if not found:
        _say(["no locked package found"])
        return 1
    if problems := _unmapped(found):
        _say(problems)
        return 1
    accepted = load_exceptions(root / "supply-chain" / "osv-exceptions.toml")
    try:
        results = query(args.url, list(found), args.retry_pause)
    except Unreachable as error:
        _say(
            [
                f"osv.dev could not be asked ({error}).",
                "Nothing was checked, so this is a failure and not a pass. Run it again.",
            ]
        )
        return 2
    if lines := findings(found, results, accepted):
        _say(lines)
        return 1
    files = {f for names in found.values() for f in names}
    print(
        f"check-osv-lockfiles: OK, osv.dev knows no advisory for the {len(found)} "
        f"versions in {len(files)} lockfiles (not covered: flake.lock)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))

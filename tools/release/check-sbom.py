#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Refuse a component list (SBOM) that a reader of its format cannot use.

usage: check-sbom.py [--name <name>] [--version <version>] <file>...

A CycloneDX (1.4 to 1.7) or SPDX (2.2 and 2.3) JSON file must have the fields
its specification requires, in their form; no two entries with one id; no
relation to an entry that is not there; and at least one component. With
--name and --version, it must be about that program and release.

Exit 0 when every file passes, 1 with one line per problem otherwise.
"""

from __future__ import annotations

import argparse
import datetime
import json
import pathlib
import re
import sys

SPDX_ID = re.compile(r"SPDXRef-[A-Za-z0-9.-]+\Z")
SERIAL = re.compile(r"urn:uuid:[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\Z")
TIME = re.compile(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?(Z|[+-]\d\d:\d\d)\Z")
CYCLONEDX = {"1.4", "1.5", "1.6", "1.7"}
SPDX = {"SPDX-2.2", "SPDX-2.3"}
KINDS = {
    "application",
    "framework",
    "library",
    "container",
    "platform",
    "operating-system",
    "device",
    "device-driver",
    "firmware",
    "file",
    "machine-learning-model",
    "data",
    "cryptographic-asset",
}
DIGESTS = {"MD5": 32, "SHA-1": 40, "SHA-256": 64, "SHA-384": 96, "SHA-512": 128}


def is_time(value: object) -> bool:
    if not isinstance(value, str) or not TIME.match(value):
        return False
    try:
        datetime.datetime.strptime(value[:19], "%Y-%m-%dT%H:%M:%S")
    except ValueError:
        return False
    return True


def repeated(ids: list[str]) -> list[str]:
    return (
        sorted({i for i in ids if ids.count(i) > 1})
        if len(ids) != len(set(ids))
        else []
    )


def component_problems(component: dict) -> list[str]:
    name = component.get("name")
    found = []
    if not name or not isinstance(name, str):
        return ["a component has no name"]
    if component.get("type") not in KINDS:
        found.append(
            f"{name}: type {component.get('type')!r} is not one of the format's"
        )
    for digest in component.get("hashes", []):
        size = DIGESTS.get(digest.get("alg"))
        if size and not re.fullmatch(f"[0-9a-f]{{{size}}}", str(digest.get("content"))):
            found.append(f"{name}: not a {digest['alg']}")
    return found


def cyclonedx_problems(doc: dict) -> list[str]:
    components = doc.get("components") or []
    subject = doc.get("metadata", {}).get("component", {})
    found = (
        []
        if doc.get("specVersion") in CYCLONEDX
        else [f"specVersion {doc.get('specVersion')!r} is unknown"]
    )
    if not isinstance(doc.get("version"), int) or doc["version"] < 1:
        found.append("version is not a whole number from 1")
    if "serialNumber" in doc and not SERIAL.match(str(doc["serialNumber"])):
        found.append("serialNumber is not a urn:uuid")
    if not is_time(doc.get("metadata", {}).get("timestamp")):
        found.append("metadata.timestamp is not a date and time")
    for component in components:
        found += component_problems(component)
    ids = [c["bom-ref"] for c in [subject, *components] if "bom-ref" in c]
    found += [f"two components are {i}" for i in repeated(ids)]
    known = set(ids)
    for relation in doc.get("dependencies", []):
        found += [
            f"a relation names {ref}, which is not there"
            for ref in [relation.get("ref"), *relation.get("dependsOn", [])]
            if ref not in known
        ]
    return found if components else [*found, "it lists no components"]


def package_problems(package: dict) -> list[str]:
    name = package.get("name")
    if not name:
        return ["a package has no name"]
    found = (
        []
        if SPDX_ID.match(str(package.get("SPDXID")))
        else [f"{name}: SPDXID {package.get('SPDXID')!r} is not one"]
    )
    return (
        found
        if package.get("downloadLocation")
        else [*found, f"{name}: no downloadLocation"]
    )


def spdx_problems(doc: dict) -> list[str]:
    created = doc.get("creationInfo", {})
    checks = {
        f"spdxVersion {doc.get('spdxVersion')!r} is unknown": doc.get("spdxVersion")
        in SPDX,
        "dataLicense is not CC0-1.0": doc.get("dataLicense") == "CC0-1.0",
        "SPDXID is not SPDXRef-DOCUMENT": doc.get("SPDXID") == "SPDXRef-DOCUMENT",
        "it has no name": bool(doc.get("name")),
        "documentNamespace is not an address": re.match(
            r"[a-z][a-z0-9+.-]*:[^#\s]+\Z", str(doc.get("documentNamespace"))
        ),
        "creationInfo.created is not a date and time": is_time(created.get("created")),
        "creationInfo names no creator": bool(created.get("creators")),
        "it lists no packages": bool(doc.get("packages")),
    }
    found = [problem for problem, passes in checks.items() if not passes]
    packages, files = doc.get("packages") or [], doc.get("files") or []
    for package in packages:
        found += package_problems(package)
    ids = [str(e.get("SPDXID")) for e in [*packages, *files]]
    found += [f"two entries are {i}" for i in repeated(ids)]
    known = {"SPDXRef-DOCUMENT", "NONE", "NOASSERTION", *ids}
    for relation in doc.get("relationships", []):
        found += [
            f"a relation names {ref}, which is not there"
            for ref in (
                relation.get("spdxElementId"),
                relation.get("relatedSpdxElement"),
            )
            if ref not in known and not str(ref).startswith("DocumentRef-")
        ]
    return found


def about(doc: dict) -> str:
    """What the file says it is about: `name version`, as far as it says."""
    if "bomFormat" in doc:
        subject = doc.get("metadata", {}).get("component", {})
        return f"{subject.get('name', '')} {subject.get('version', '')}".strip()
    described = [
        r.get("relatedSpdxElement")
        for r in doc.get("relationships", [])
        if r.get("relationshipType") == "DESCRIBES"
    ]
    return ", ".join(
        f"{p.get('name')} {p.get('versionInfo', '')}".strip()
        for p in doc.get("packages") or []
        if p.get("SPDXID") in described
    )


def problems(text: str, wanted: list[str]) -> list[str]:
    try:
        doc = json.loads(text)
    except ValueError as error:
        return [f"it is not JSON: {error}"]
    if not isinstance(doc, dict):
        return ["it is not an SBOM"]
    if doc.get("bomFormat") == "CycloneDX":
        found = cyclonedx_problems(doc)
    elif "spdxVersion" in doc:
        found = spdx_problems(doc)
    else:
        return ["it is neither CycloneDX nor SPDX"]
    return found + [
        f"it is about {about(doc)!r}, not {word}"
        for word in wanted
        if word not in about(doc)
    ]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--name", default="")
    parser.add_argument("--version", default="")
    parser.add_argument("files", nargs="+", type=pathlib.Path)
    args = parser.parse_args()
    failed = 0
    for path in args.files:
        text = path.read_text(encoding="utf-8") if path.is_file() else ""
        found = problems(text, [w for w in (args.name, args.version) if w])
        for problem in found[:20]:
            print(f"check-sbom: {path}: {problem}", file=sys.stderr)
        failed |= bool(found)
        if not found:
            print(f"check-sbom: {path}: a usable SBOM")
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())

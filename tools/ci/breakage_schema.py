# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""What a changed JSON schema breaks (P1.33), for tools/ci/check-breakage.py.

A schema with a version in its name may gain fields and values. It may not lose
one, change a type, or stop promising a field: that takes the next version. The
two schemas are compared as trees, through local references, so the same shape
written another way is no change.

Not compared: patterns, lengths, ranges and formats.
"""

from __future__ import annotations

import json
from collections.abc import Iterator

# Schemas of files other people write and dot reads: asking for more breaks
# them, promising less does not.
READ_BY_DOT = {"manifest.v1.schema.json"}
CONDITIONS = ("oneOf", "anyOf", "allOf", "not", "if", "then", "else")
JSON_NAMES = {str: "string", bool: "boolean", int: "integer", float: "number", type(None): "null",
              list: "array", dict: "object"}


class Side:
    """One of the two schemas, with its local references."""

    def __init__(self, root: dict):
        self.root = root

    def resolve(self, node: object) -> dict:
        while isinstance(node, dict) and str(node.get("$ref", "")).startswith("#/"):
            target: object = self.root
            for step in node["$ref"][2:].split("/"):
                target = target[step] if isinstance(target, dict) else {}
            node = target
        return node if isinstance(node, dict) else {}


def values(node: dict) -> list | None:
    if "const" in node:
        return [node["const"]]
    return node.get("enum")


def type_name(node: dict) -> str:
    declared = node.get("type")
    if declared is None:
        known = values(node)
        declared = sorted({JSON_NAMES[type(v)] for v in known}) if known else "any"
    return declared if isinstance(declared, str) else "|".join(sorted(declared))


def without_prose(node: object) -> object:
    if isinstance(node, dict):
        return {k: without_prose(v) for k, v in node.items() if k not in ("description", "title", "$comment")}
    if isinstance(node, list):
        return [without_prose(v) for v in node]
    return node


def children(node: dict) -> Iterator[tuple[str, object]]:
    """The schemas one level down, by the path a reader would write."""
    for name, spec in (node.get("properties") or {}).items():
        yield f".{name}", spec
    if isinstance(node.get("items"), dict):
        yield "[]", node["items"]
    if isinstance(node.get("additionalProperties"), dict):
        yield ".*", node["additionalProperties"]


def node_breaks(old: dict, new: dict) -> Iterator[str]:
    if type_name(old) not in ("any", type_name(new)):
        yield f"type changed from {type_name(old)} to {type_name(new)}"
        return
    kept = values(new) or []
    for value in values(old) or []:
        if value not in kept:
            yield f"value {json.dumps(value)} dropped"
    if any(without_prose(old.get(k)) != without_prose(new.get(k)) for k in CONDITIONS):
        yield "its conditions (oneOf, allOf, if) changed"


def promise_breaks(old: dict, new: dict, read_by_dot: bool) -> Iterator[tuple[str, str]]:
    before, after = set(old.get("required") or []), set(new.get("required") or [])
    if read_by_dot:
        yield from ((f".{name}", "now required") for name in sorted(after - before))
        return
    still = set(new.get("properties") or {})
    yield from ((f".{name}", "no longer always present") for name in sorted((before - after) & still))


def walk(old: Side, new: Side, nodes: tuple, path: str, seen: tuple, read_by_dot: bool) -> Iterator[str]:
    before, after = old.resolve(nodes[0]), new.resolve(nodes[1])
    if (id(before), id(after)) in seen:  # a schema that refers to itself
        return
    seen = (*seen, (id(before), id(after)))
    label = path.lstrip(".") or "(top level)"
    yield from (f"{label}: {what}" for what in node_breaks(before, after))
    yield from (f"{(path + at).lstrip('.')}: {what}" for at, what in promise_breaks(before, after, read_by_dot))
    below = dict(children(after))
    for step, spec in children(before):
        if step in below:
            yield from walk(old, new, (spec, below[step]), path + step, seen, read_by_dot)
        else:
            yield f"{(path + step).lstrip('.')}: removed"


def schema_breaks(old: dict, new: dict, name: str) -> list[str]:
    return list(walk(Side(old), Side(new), (old, new), "", (), name in READ_BY_DOT))

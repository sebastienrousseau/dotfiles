#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Generate docs/reference/API.md from lib/dot/*.sh, schemas/cli/*.schema.json,
and core/**/*.go exported symbols (P1.39 / WP-R2.4, stdlib only)."""

from __future__ import annotations

import argparse
import json
import pathlib
import re
import sys

SH_FN_RE = re.compile(r"^([a-z][a-z0-9_]*)\(\)\s*[{(]")
GO_EXPORT_RE = re.compile(r"^(?:func\s+(?:\([^)]+\)\s+)?([A-Z]\w*)\(|type\s+([A-Z]\w*)\s+)")
RULE_LINE_RE = re.compile(r"^[\s#═─=\-*_{}]+$")
SENTENCE_END_RE = re.compile(r"(?<!e\.g)(?<!i\.e)\.(?=\s+[A-Z`]|$)")
# REUSE-IgnoreStart
SKIP_COMMENT_RE = re.compile(r"^(?:!|shellcheck\b|SPDX-License-Identifier:|Copyright\b)")
# REUSE-IgnoreEnd
ANGLE_TOKEN_RE = re.compile(r"(<[A-Za-z0-9_.…|/\-\s?]+>)")


def _clean_doc_line(raw: str, fn_name: str) -> str:
    text = raw.lstrip("#").strip()
    for sep in (" — ", " - ", ": "):
        prefix = f"{fn_name}{sep}"
        if text.startswith(prefix):
            return text[len(prefix) :].strip()
    return text


def _comment_above(lines: list[str], idx: int) -> list[str]:
    block: list[str] = []
    for line in reversed(lines[:idx]):
        body = line.lstrip()
        if not body.startswith("#") or SKIP_COMMENT_RE.match(body[1:].strip()):
            break
        block.append(body.lstrip("#").strip())
    block.reverse()
    return ["" if RULE_LINE_RE.match(ln) else ln for ln in block]


def _comment_in_header(lines: list[str], fn_name: str) -> list[str]:
    """From the `# name <args> — text` line of a file that documents its
    functions in its header to the end of that comment."""
    line_re = re.compile(rf"^#+ {re.escape(fn_name)}(?: [<\[][^—]*)? — ")
    start = next((i for i, ln in enumerate(lines) if line_re.match(ln)), len(lines))
    end = next((i for i in range(start, len(lines)) if not lines[i].startswith("#")), len(lines))
    return [ln.lstrip("#").strip() for ln in lines[start:end]]


def _first_sentence(block: list[str]) -> str:
    """The text up to the first full stop, blank line or fourth line."""
    end = block.index("") if "" in block else len(block)
    text = " ".join(block[: min(end, 4)])
    stop = SENTENCE_END_RE.search(text)
    return text[: stop.start() + 1] if stop else text


def _summarize_fn(lines: list[str], idx: int, fn_name: str) -> str:
    block = _comment_above(lines, idx)
    if not any(block):
        block = _comment_in_header(lines, fn_name)
    named = [i for i, ln in enumerate(block) if ln.startswith(fn_name)]
    texts = [i for i, ln in enumerate(block) if ln]
    if not texts:
        return ""
    return _clean_doc_line(_first_sentence(block[(named or texts)[0] :]), fn_name)


def _undocumented(root: pathlib.Path) -> list[str]:
    return [f"{rel}: {name}" for rel, fns in _extract_shell_api(root) for name, doc in fns if not doc]


def _format_cell(doc: str) -> str:
    parts = doc.split("`")
    for i in range(0, len(parts), 2):
        sub = ANGLE_TOKEN_RE.sub(r"`\1`", parts[i])
        sub_parts = sub.split("`")
        for j in range(0, len(sub_parts), 2):
            sub_parts[j] = sub_parts[j].replace("_", "\\_")
        parts[i] = "`".join(sub_parts)
    return "`".join(parts).replace("|", "\\|")


def _extract_shell_api(root: pathlib.Path) -> list[tuple[str, list[tuple[str, str]]]]:
    out: list[tuple[str, list[tuple[str, str]]]] = []
    for path in sorted((root / "lib" / "dot").glob("*.sh")):
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        fns: list[tuple[str, str]] = []
        for idx, line in enumerate(lines):
            m = SH_FN_RE.match(line)
            if m:
                name = m.group(1)
                fns.append((name, _summarize_fn(lines, idx, name)))
        if fns:
            out.append((path.relative_to(root).as_posix(), fns))
    return out


def _extract_schemas(root: pathlib.Path) -> list[tuple[str, str, list[str]]]:
    out: list[tuple[str, str, list[str]]] = []
    for path in sorted((root / "schemas" / "cli").glob("*.schema.json")):
        data = json.loads(path.read_text(encoding="utf-8"))
        title = str(data.get("title") or path.name)
        props = sorted(data.get("properties", {}).keys())
        out.append((path.relative_to(root).as_posix(), title, props))
    return out


def _extract_go_api(root: pathlib.Path) -> list[tuple[str, list[str]]]:
    out: list[tuple[str, list[str]]] = []
    core_dir = root / "core"
    if not core_dir.is_dir():
        return out
    for path in sorted(core_dir.rglob("*.go")):
        if path.name.endswith("_test.go"):
            continue
        syms: list[str] = []
        for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
            m = GO_EXPORT_RE.match(line)
            if m:
                syms.append(m.group(1) or m.group(2))
        if syms:
            out.append((path.relative_to(root).as_posix(), sorted(set(syms))))
    return out


def render(root: pathlib.Path) -> str:
    lines = [
        "---",
        "render_with_liquid: false",
        "---",
        "",
        # REUSE-IgnoreStart
        "<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->",
        "<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->",
        # REUSE-IgnoreEnd
        "<!-- Generated by tools/docs/gen_api_reference.py — do not edit by hand. -->",
        "",
        "# API Reference",
        "",
        "Generated reference for the shell SDK (`lib/dot/`), CLI JSON schemas (`schemas/cli/`), and exported Go symbols (`core/`).",
        "",
        "## Shell SDK (`lib/dot/`)",
        "",
    ]
    for rel, fns in _extract_shell_api(root):
        lines.append(f"### `{rel}`")
        lines.append("")
        lines.append("| Function | Summary |")
        lines.append("| --- | --- |")
        for name, doc in fns:
            lines.append(f"| `{name}` | {_format_cell(doc)} |")
        lines.append("")

    lines.extend(["## CLI JSON Schemas (`schemas/cli/`)", ""])
    lines.append("| Schema | Title | Top-level properties |")
    lines.append("| --- | --- | --- |")
    for rel, title, props in _extract_schemas(root):
        prop_str = ", ".join(f"`{p}`" for p in props) if props else "—"
        lines.append(f"| `{rel}` | {_format_cell(title)} | {prop_str} |")
    lines.append("")

    lines.extend(["## Go Core Exports (`core/`)", ""])
    lines.append("| File | Exported symbols |")
    lines.append("| --- | --- |")
    for rel, syms in _extract_go_api(root):
        sym_str = ", ".join(f"`{s}`" for s in syms)
        lines.append(f"| `{rel}` | {sym_str} |")
    lines.append("")
    return "\n".join(lines)


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="Generate or verify docs/reference/API.md.")
    ap.add_argument("--root", default=".", help="Repository root")
    ap.add_argument("--check", action="store_true", help="Fail if docs/reference/API.md is stale")
    args = ap.parse_args(argv)
    root = pathlib.Path(args.root).resolve()
    target = root / "docs" / "reference" / "API.md"
    rendered = render(root)
    undocumented = _undocumented(root)
    for item in undocumented:
        print(f"gen_api_reference: {item} has no comment: put `# name <args> — what it does` above it", file=sys.stderr)
    if args.check and undocumented:
        return 1
    if args.check:
        if not target.is_file() or target.read_text(encoding="utf-8") != rendered:
            print("gen_api_reference: docs/reference/API.md is stale; run python3 tools/docs/gen_api_reference.py", file=sys.stderr)
            return 1
        print("gen_api_reference: docs/reference/API.md OK")
        return 0
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(rendered, encoding="utf-8")
    print(f"gen_api_reference: wrote {target}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))

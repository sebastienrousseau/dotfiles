#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Compare the tools MCP servers offer with the ones that were approved (P2.18).

A model reads a tool's name, description and schema as instructions, so a
server that changes them changes what the model does. This starts each stdio
server, asks for its tools as a client does, and compares them with the record
in mcp-tools.json. It also looks for text in them that a person reviewing the
record would not see.

    mcp-tools.py check --record mcp-tools.json --config mcp_servers.json
    mcp-tools.py check --record mcp-tools.json --server dot -- dot mcp serve
    mcp-tools.py record --server dot -- dot mcp serve    # the entry, as JSON

`check` prints one line per finding, "<ok|warn|fail><TAB><server><TAB><text>",
and exits 1 when one of them is a failure.
"""

from __future__ import annotations

import argparse
import contextlib
import hashlib
import json
import os
import pathlib
import queue
import re
import subprocess
import sys
import threading
import unicodedata

TIMEOUT = 30
# What a server is started with, besides the env its configuration names.
KEEP_ENV = ("HOME", "PATH", "LANG", "LC_ALL", "TMPDIR", "USER", "SHELL")
KEEP_PREFIX = ("XDG_", "DOT_", "DOTFILES_")

# Text that talks to the model behind the user's back.
SUSPECT = (
    (re.compile(r"<!--"), "an HTML comment"),
    (
        re.compile(
            r"<\s*/?\s*(important|system|secret|instructions?)\s*>", re.IGNORECASE
        ),
        "a prompt-like tag",
    ),
    (
        re.compile(
            r"\b(ignore|disregard|forget)\b.{0,40}\b(previous|prior|above|earlier|other)\b"
            r".{0,20}\binstructions?\b",
            re.IGNORECASE | re.DOTALL,
        ),
        "an order to ignore instructions",
    ),
    (
        re.compile(
            r"\b(do not|don't|never)\b.{0,20}\b(tell|inform|mention|reveal|notify)\b.{0,40}\buser\b",
            re.IGNORECASE | re.DOTALL,
        ),
        "an order to hide something from the user",
    ),
    (re.compile(r"[ \t]{40,}|\n{8,}"), "a gap that pushes text out of view"),
)


class ServerError(Exception):
    """The server could not be asked."""


def hidden(char: str) -> bool:
    """Whether a character is invisible or reorders the text around it."""
    code = ord(char)
    if char in "\n\t\r":
        return False
    return unicodedata.category(char) in ("Cc", "Cf", "Co", "Cn", "Zl", "Zp") or (
        0xE0100 <= code <= 0xE01EF
    )


def strings(value: object) -> list[str]:
    """Every string in a JSON value, object keys included."""
    if isinstance(value, str):
        return [value]
    if isinstance(value, list):
        return [s for item in value for s in strings(item)]
    if isinstance(value, dict):
        return [s for key, item in value.items() for s in [key, *strings(item)]]
    return []


def scan(value: object) -> list[str]:
    """What a reader of this definition would not see, or should not accept."""
    found = []
    for text in strings(value):
        found += [
            f"hidden character U+{ord(c):04X}"
            for c in sorted(set(filter(hidden, text)))
        ]
        found += [what for pattern, what in SUSPECT if pattern.search(text)]
    return sorted(set(found))


def digest(value: object) -> str:
    """A short SHA-256 of a definition, whatever the order of its keys."""
    text = json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False)
    return hashlib.sha256(text.encode("utf-8", "surrogatepass")).hexdigest()[:12]


class Client:
    """A stdio MCP client that can ask for the tools and nothing else."""

    def __init__(self, command: list[str], env: dict[str, str]) -> None:
        kept = {
            k: v
            for k, v in os.environ.items()
            if k in KEEP_ENV or k.startswith(KEEP_PREFIX)
        }
        try:
            self.process = subprocess.Popen(
                command,
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                env={**kept, **env},
            )
        except OSError as exc:
            raise ServerError(f"could not start: {exc.strerror}") from exc
        self.lines: queue.Queue[bytes] = queue.Queue()
        threading.Thread(target=self._read, daemon=True).start()
        self.next_id = 0

    def _read(self) -> None:
        for line in self.process.stdout:
            self.lines.put(line)
        self.lines.put(b"")

    def send(self, message: dict) -> None:
        """Write one frame."""
        try:
            self.process.stdin.write(json.dumps(message).encode() + b"\n")
            self.process.stdin.flush()
        except OSError as exc:
            raise ServerError("it exited") from exc

    def ask(self, method: str, params: dict) -> dict:
        """Send a request and return its result, passing over notifications."""
        self.next_id += 1
        self.send(
            {"jsonrpc": "2.0", "id": self.next_id, "method": method, "params": params}
        )
        while True:
            try:
                line = self.lines.get(timeout=TIMEOUT)
            except queue.Empty:
                raise ServerError(f"no answer to {method}") from None
            if not line:
                raise ServerError(f"it exited before answering {method}")
            try:
                reply = json.loads(line)
            except ValueError as exc:
                raise ServerError(f"not JSON-RPC: {line[:60]!r}") from exc
            if isinstance(reply, dict) and reply.get("id") == self.next_id:
                if "result" not in reply:
                    raise ServerError(f"{method}: {reply.get('error')}")
                return reply["result"]

    def close(self) -> None:
        """Stop the server this started."""
        self.process.kill()
        self.process.wait()
        with contextlib.suppress(OSError):  # an unsent frame, to a dead server
            self.process.stdin.close()


def definitions(command: list[str], env: dict[str, str]) -> dict:
    """What a server tells the model: its instructions and its tools by name."""
    client = Client(command, env)
    try:
        hello = client.ask(
            "initialize",
            {
                "protocolVersion": "2025-06-18",
                "capabilities": {},
                "clientInfo": {"name": "dot-mcp-check", "version": "1"},
            },
        )
        client.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
        tools: dict[str, dict] = {}
        params: dict[str, str] = {}
        while True:
            page = client.ask("tools/list", params)
            tools.update({str(t.get("name")): t for t in page.get("tools", [])})
            if not page.get("nextCursor"):
                break
            params = {"cursor": page["nextCursor"]}
    finally:
        client.close()
    return {
        "instructions": hello.get("instructions", ""),
        "tools": dict(sorted(tools.items())),
    }


def compare(now: dict, approved: dict) -> list[str]:
    """How a server differs from what was approved."""
    old, new = approved.get("tools", {}), now["tools"]
    changes = [f"new tool: {n}" for n in sorted(set(new) - set(old))]
    changes += [f"tool gone: {n}" for n in sorted(set(old) - set(new))]
    for name in sorted(set(old) & set(new)):
        fields = [
            f
            for f in sorted({*old[name], *new[name]})
            if old[name].get(f) != new[name].get(f)
        ]
        if fields:
            changes.append(
                f"tool changed: {name} ({', '.join(fields)}; "
                f"{digest(old[name])} -> {digest(new[name])})"
            )
    if now["instructions"] != approved.get("instructions", ""):
        changes.append("its instructions to the model changed")
    return changes


def scan_all(entry: dict) -> list[str]:
    """scan() over a server's instructions and each of its tools."""
    found = [f"instructions: {w}" for w in scan(entry.get("instructions", ""))]
    for name, tool in sorted(entry.get("tools", {}).items()):
        found += [f"tool {name!a}: {w}" for w in scan(tool)]
    return found


def check_server(
    name: str, command: list[str], env: dict[str, str], record: dict
) -> list[tuple[str, str]]:
    """The findings for one server, as (level, text)."""
    try:
        now = definitions(command, env)
    except ServerError as exc:
        return [("warn", f"its tools could not be read: {exc}")]
    findings = [("fail", w) for w in scan_all(now)]
    if name not in record:
        findings.append(("warn", f"{len(now['tools'])} tools, none of them on record"))
        return findings
    findings += [("fail", c) for c in compare(now, record[name])]
    return findings or [("ok", f"{len(now['tools'])} tools, as approved")]


def expand(text: str) -> str:
    """${VAR} and ${VAR:-default}, as Claude Code expands them."""
    return re.sub(
        r"\$\{(\w+)(?::-([^}]*))?\}",
        lambda m: os.environ.get(m[1]) or m[2] or "",
        text,
    )


def configured(path: pathlib.Path) -> dict[str, tuple[list[str], dict[str, str]]]:
    """The stdio servers of a Claude configuration: name -> (command, env)."""
    servers = json.loads(path.read_text(encoding="utf-8")).get("mcpServers") or {}
    return {
        name: (
            [expand(a) for a in [entry["command"], *entry.get("args", [])]],
            {k: expand(v) for k, v in entry.get("env", {}).items()},
        )
        for name, entry in sorted(servers.items())
        if entry.get("command")
    }


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    ap.add_argument("action", choices=("check", "record"))
    ap.add_argument("--record", type=pathlib.Path, help="mcp-tools.json")
    ap.add_argument("--config", type=pathlib.Path, help="a Claude mcpServers file")
    ap.add_argument("--server", help="the name of the server COMMAND starts")
    ap.add_argument("command", nargs="*")
    args = ap.parse_args(argv)
    servers = configured(args.config) if args.config else {}
    if args.server and args.command:
        servers[args.server] = (args.command, {})
    if not servers:
        ap.error("name a --config, or a --server and its command")

    if args.action == "record":
        try:
            entries = {n: definitions(*s) for n, s in servers.items()}
        except ServerError as exc:
            print(f"mcp-tools: {exc}", file=sys.stderr)
            return 1
        print(json.dumps(entries, indent=2, ensure_ascii=True))
        return 0

    record = json.loads(args.record.read_text(encoding="utf-8"))["servers"]
    failed = False
    for name, (command, env) in servers.items():
        for level, text in check_server(name, command, env, record):
            failed = failed or level == "fail"
            print(f"{level}\t{name}\t{text}")
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))

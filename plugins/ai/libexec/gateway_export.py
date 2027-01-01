# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""dot ai gateway export: the gateway's usage log as OpenTelemetry spans.

Reads usage.jsonl and the logs set aside from it (gateway_meter.py writes
them) and prints one OTLP JSON TracesData object a line, the form of the
OpenTelemetry file exporter, or writes it to a file. Nothing is sent. Each
request is a CLIENT span with the attribute names of the OpenTelemetry GenAI
semantic conventions v0.1.0 (gen_ai.client.inference, in development).

Only the fields named here are read, each checked: a line that lacks one, or
holds something else, is counted and left out. The log holds no prompt, answer
or error text, so neither does the export.
"""

import argparse
import calendar
import collections
import hashlib
import json
import math
import os
import pathlib
import sys
import tempfile
import time

SCHEMA = "ai/gateway-export.v1"
SPANS_A_LINE = 500  # a collector reads a line whole
CLIENT, ERROR = 3, 2  # SpanKind and StatusCode: OTLP JSON takes the integers
TOKENS = ("input", "cache_write_5m", "cache_write_1h", "cache_read", "output")


class Parser(argparse.ArgumentParser):
    def error(self, message):
        self.exit(64, f"{self.prog}: {message}\nusage: {self.prog} [--output FILE] [--since YYYY-MM-DD] [--json]\n")


def day(text):
    try:
        return calendar.timegm(time.strptime(text, "%Y-%m-%d"))
    except ValueError:
        raise argparse.ArgumentTypeError(f"{text!r} is not a date (YYYY-MM-DD)") from None


def parse_args(argv):
    parser = Parser(prog="dot ai gateway export", allow_abbrev=False)
    parser.add_argument("-o", "--output", type=pathlib.Path)
    parser.add_argument("--since", type=day, default=0)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)
    if args.output == pathlib.Path("-"):
        args.output = None  # standard output
    if args.json and args.output is None:
        parser.error("--json describes the file written: it needs --output")
    return args


def number(value, kinds):
    """value when it is a finite, non-negative number of kinds."""
    if isinstance(value, bool) or not isinstance(value, kinds) or not math.isfinite(value) or value < 0:
        raise ValueError(value)
    return value


def optional(value, check):
    return None if value is None else check(value)


def name(value):
    if not isinstance(value, str) or not value:
        raise ValueError(value)
    return value


def parse(line):
    """A log line's known fields; ValueError when it is not one."""
    rec = json.loads(line)
    if not isinstance(rec, dict) or not isinstance(rec.get("tokens"), dict):
        raise ValueError("not a usage line")
    return {
        "end": calendar.timegm(time.strptime(name(rec.get("time")), "%Y-%m-%dT%H:%M:%SZ")),
        "ms": number(rec.get("duration_ms") or 0, int),
        "model": name(rec.get("model")),
        "asked": optional(rec.get("request_model"), name),
        "tokens": {k: number(rec["tokens"].get(k, 0), int) for k in TOKENS},
        "cost": optional(rec.get("cost_usd"), lambda v: float(number(v, (int, float)))),
        "stream": rec.get("stream") is True,
        "error": rec.get("error") is True,
    }


def attributes(pairs):
    """OTLP attributes of (key, value) pairs; a None value is left out."""
    kinds = {bool: "boolValue", int: "intValue", float: "doubleValue", str: "stringValue"}
    return [{"key": key, "value": {kinds[type(value)]: str(value) if type(value) is int else value}}
            for key, value in pairs if value is not None]


def span(rec, seed):
    tokens = rec["tokens"]
    written = tokens["cache_write_5m"] + tokens["cache_write_1h"]
    end = rec["end"] * 10**9
    out = {
        "traceId": hashlib.sha256(b"trace " + seed).hexdigest()[:32],
        "spanId": hashlib.sha256(b"span " + seed).hexdigest()[:16],
        "name": f"chat {rec['asked']}" if rec["asked"] else "chat",
        "kind": CLIENT,
        "startTimeUnixNano": str(max(1, end - rec["ms"] * 10**6)),
        "endTimeUnixNano": str(end),
        "attributes": attributes([
            ("gen_ai.operation.name", "chat"),
            ("gen_ai.provider.name", "anthropic"),
            ("gen_ai.request.model", rec["asked"]),
            ("gen_ai.response.model", rec["model"]),
            ("gen_ai.request.stream", rec["stream"] or None),
            ("gen_ai.usage.input_tokens", tokens["input"] + written + tokens["cache_read"]),
            ("gen_ai.usage.cache_read.input_tokens", tokens["cache_read"] or None),
            ("gen_ai.usage.cache_write.input_tokens", written or None),
            ("gen_ai.usage.output_tokens", tokens["output"]),
            ("error.type", "_OTHER" if rec["error"] else None),
            ("dot.cost_usd", rec["cost"]),  # ours: the conventions name no cost
        ]),
    }
    if rec["error"]:
        out["status"] = {"code": ERROR}
    return out


def read_spans(logs, since, counts):
    """The logs' requests as spans. A span's ids come from its line, and from
    how many lines like it came before, so that a second export repeats them."""
    seen = collections.Counter()
    for log in logs:
        with log.open("rb") as lines:
            for line in lines:
                line = line.strip()
                seen[line] += 1
                try:
                    rec = parse(line)
                except (ValueError, RecursionError):
                    counts["skipped"] += 1
                    continue
                if rec["end"] >= since:
                    counts["spans"] += 1
                    yield span(rec, b"%d %s" % (seen[line], line))


def write_traces(spans, out):
    def flush(batch):
        out.write(json.dumps({"resourceSpans": [{
            "resource": {"attributes": attributes([("service.name", "dot-ai-serve")])},
            "scopeSpans": [{"scope": {"name": "dot.ai.gateway"}, "spans": batch}],
        }]}, separators=(",", ":")) + "\n")

    batch = []
    for item in spans:
        batch.append(item)
        if len(batch) == SPANS_A_LINE:
            flush(batch)
            batch = []
    if batch:
        flush(batch)


def write_file(spans, path):
    """The whole export under path (0600), or path as it was."""
    if path.exists() and not path.is_file():
        raise OSError(f"{path} is not a file")
    fd, temp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.")
    try:
        with open(fd, "w", encoding="utf-8") as out:
            write_traces(spans, out)
        os.replace(temp, path)
    except BaseException:
        os.unlink(temp)
        raise


def main(argv):
    args = parse_args(argv)
    state = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    folder = pathlib.Path(state, "dot", "ai", "serve")
    # A log set aside carries its time in its name: oldest first, then today's.
    logs = [*sorted(folder.glob("usage-*.jsonl")), *folder.glob("usage.jsonl")]
    if not logs:
        sys.exit(f"dot ai gateway export: no usage log in {folder}: the gateway writes one as it answers")
    counts = {"spans": 0, "skipped": 0}
    spans = read_spans(logs, args.since, counts)
    try:
        if args.output is None:
            write_traces(spans, sys.stdout)
            sys.stdout.flush()
        else:
            write_file(spans, args.output)
    except OSError as err:
        sys.exit(f"dot ai gateway export: {err}")
    if counts["skipped"]:
        lines = "1 line" if counts["skipped"] == 1 else f"{counts['skipped']} lines"
        print(f"dot ai gateway export: {lines} skipped: not a request this version can read", file=sys.stderr)
    if args.json:
        print(json.dumps({"schema": SCHEMA, "file": str(args.output.resolve()), **counts}))
    elif args.output is not None:
        print(f"dot ai gateway export: {counts['spans']} span{'' if counts['spans'] == 1 else 's'} written to {args.output}", file=sys.stderr)


if __name__ == "__main__":
    main(sys.argv[1:])

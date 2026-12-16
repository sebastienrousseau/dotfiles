#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Export local dot AI audit JSONL into OpenTelemetry GenAI span JSON (P2.14).

Local-only, zero-telemetry converter implementing OpenTelemetry GenAI semantic
conventions (`gen_ai.system`, `gen_ai.request.model`, `gen_ai.operation.name`,
`gen_ai.usage.input_tokens`, `gen_ai.usage.output_tokens`).
"""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import sys


def _hex_id(seed: str, length: int) -> str:
    return hashlib.sha256(seed.encode("utf-8")).hexdigest()[:length]


def record_to_span(rec: dict, index: int) -> dict:
    provider = str(rec.get("provider", "unknown"))
    model = str(rec.get("model", "unknown"))
    op = str(rec.get("operation", "chat"))
    ts_ns = int(rec.get("timestamp_ns", 0))
    dur_ns = int(rec.get("duration_ns", 0))
    in_tok = int(rec.get("input_tokens", 0))
    out_tok = int(rec.get("output_tokens", 0))
    seed = f"{index}:{provider}:{model}:{ts_ns}"
    return {
        "traceId": _hex_id(f"trace:{seed}", 32),
        "spanId": _hex_id(f"span:{seed}", 16),
        "name": f"{op} {model}",
        "kind": "SPAN_KIND_CLIENT",
        "startTimeUnixNano": str(ts_ns),
        "endTimeUnixNano": str(ts_ns + max(0, dur_ns)),
        "attributes": [
            {"key": "gen_ai.system", "value": {"stringValue": provider}},
            {"key": "gen_ai.request.model", "value": {"stringValue": model}},
            {"key": "gen_ai.operation.name", "value": {"stringValue": op}},
            {"key": "gen_ai.usage.input_tokens", "value": {"intValue": str(in_tok)}},
            {"key": "gen_ai.usage.output_tokens", "value": {"intValue": str(out_tok)}},
        ],
    }


def convert_jsonl(path: Path) -> dict:
    spans = []
    for idx, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        line = raw.strip()
        if not line:
            continue
        spans.append(record_to_span(json.loads(line), idx))
    return {
        "resourceSpans": [
            {
                "resource": {
                    "attributes": [
                        {"key": "service.name", "value": {"stringValue": "dot-ai"}},
                    ]
                },
                "scopeSpans": [
                    {
                        "scope": {"name": "dotfiles.genai", "version": "1.0.0"},
                        "spans": spans,
                    }
                ],
            }
        ]
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Export AI audit JSONL to OTel GenAI spans.")
    parser.add_argument("input", type=Path, help="Input JSONL audit log")
    parser.add_argument("--output", type=Path, default=None, help="Output JSON file (default: stdout)")
    args = parser.parse_args(argv)
    if not args.input.is_file():
        print(f"export-otel-genai: missing input: {args.input}", file=sys.stderr)
        return 2
    payload = json.dumps(convert_jsonl(args.input), indent=2) + "\n"
    if args.output is not None:
        args.output.write_text(payload, encoding="utf-8")
    else:
        sys.stdout.write(payload)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

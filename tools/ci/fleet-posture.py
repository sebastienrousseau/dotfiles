#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Generate and verify signed local Fleet posture reports (P2.21 / WP-N5).

Local-first, pull-based posture attestation using canonical JSON + SHA-256 or
HMAC-SHA256. Tampered fields or wrong keys fail closed with exit code 1.
"""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import hmac
import json
from pathlib import Path
import platform
import socket
import sys


def _canonical_bytes(body: dict) -> bytes:
    return json.dumps(body, sort_keys=True, separators=(",", ":")).encode("utf-8")


def _sign_body(body: dict, key: bytes | None) -> tuple[str, str]:
    raw = _canonical_bytes(body)
    if key is not None:
        return "hmac-sha256", hmac.new(key, raw, hashlib.sha256).hexdigest()
    return "sha256", hashlib.sha256(raw).hexdigest()


def generate_report(key: bytes | None, controls: dict | None = None) -> dict:
    body = {
        "schema": "fleet-posture.v1",
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "hostname": socket.gethostname(),
        "os": platform.system().lower(),
        "arch": platform.machine().lower(),
        "controls": controls or {"git_signing": True, "policy_enforced": True},
    }
    alg, digest = _sign_body(body, key)
    return {"posture": body, "signature": {"algorithm": alg, "digest": digest}}


def verify_report(doc: dict, key: bytes | None) -> tuple[bool, str]:
    posture = doc.get("posture")
    sig = doc.get("signature")
    if not isinstance(posture, dict) or not isinstance(sig, dict):
        return False, "missing posture or signature section"
    expected_alg, expected_digest = _sign_body(posture, key)
    if sig.get("algorithm") != expected_alg:
        return False, f"algorithm mismatch: got {sig.get('algorithm')}, expected {expected_alg}"
    if not hmac.compare_digest(str(sig.get("digest", "")), expected_digest):
        return False, "digest mismatch (posture report tampered or wrong key)"
    return True, "OK"


def _load_key(path: Path | None) -> bytes | None:
    if path is None:
        return None
    return path.read_bytes().strip()


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Generate or verify signed Fleet posture reports.")
    sub = parser.add_subparsers(dest="cmd", required=True)

    g = sub.add_parser("generate")
    g.add_argument("--output", type=Path, required=True)
    g.add_argument("--hmac-key", type=Path, default=None)

    v = sub.add_parser("verify")
    v.add_argument("report", type=Path)
    v.add_argument("--hmac-key", type=Path, default=None)

    args = parser.parse_args(argv)
    key = _load_key(args.hmac_key)
    if args.cmd == "generate":
        doc = generate_report(key)
        args.output.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")
        print(f"fleet-posture: wrote {args.output}")
        return 0
    if not args.report.is_file():
        print(f"fleet-posture: missing report: {args.report}", file=sys.stderr)
        return 2
    ok, msg = verify_report(json.loads(args.report.read_text(encoding="utf-8")), key)
    if not ok:
        print(f"fleet-posture: FAIL — {msg}", file=sys.stderr)
        return 1
    print("fleet-posture: OK (signature verified)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

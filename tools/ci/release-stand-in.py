#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""GitHub's release pages for one release that is not published yet.

tools/ci/drill-upgrade.sh moves a home from the last public release to the
archive a pull request built, with the update command of the public release.
That command asks GitHub for the newest release, so something has to answer in
GitHub's place: this, on 127.0.0.1, with the two paths that mise asks for:

  /releases...               the API's list of releases, `latest` or `tags/<tag>`
  /download/<tag>/<file>     the file itself

    release-stand-in.py VERSION FILE

It prints its address on one line and serves until it is stopped. Every
request goes to stderr, so the log shows who asked for what.
"""

import hashlib
import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from socketserver import TCPServer
from urllib.parse import urlsplit

STAMP = "2026-01-01T00:00:00Z"


def release(version: str, name: str, data: bytes, base: str) -> dict:
    """The release as GitHub's API describes it, as far as mise reads it."""
    tag = f"v{version}"
    asset = {
        "name": name,
        "size": len(data),
        "digest": f"sha256:{hashlib.sha256(data).hexdigest()}",
        "url": f"{base}/download/{tag}/{name}",
        "browser_download_url": f"{base}/download/{tag}/{name}",
    }
    return {
        "tag_name": tag,
        "name": tag,
        "draft": False,
        "prerelease": False,
        "created_at": STAMP,
        "published_at": STAMP,
        "assets": [asset],
    }


def answer(path: str, rel: dict, data: bytes) -> tuple[str, bytes] | None:
    """The content type and body for a path; None when there is no such page."""
    tag, name = rel["tag_name"], rel["assets"][0]["name"]
    if path == f"/download/{tag}/{name}":
        return "application/gzip", data
    pages = {"/releases": [rel], "/releases/latest": rel, f"/releases/tags/{tag}": rel}
    if path.rstrip("/") in pages:
        return "application/json", json.dumps(pages[path.rstrip("/")]).encode()
    return None


class LocalServer(ThreadingHTTPServer):
    """HTTPServer asks DNS for its own name, which a Mac may take 30 seconds over."""

    def server_bind(self) -> None:
        TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address[:2]


def server(version: str, file: Path) -> ThreadingHTTPServer:
    """A server on a free port of 127.0.0.1 that knows this one release."""
    data = file.read_bytes()

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self) -> None:
            found = answer(urlsplit(self.path).path, self.server.release, data)
            self.send_response(200 if found else 404)
            kind, body = found or ("text/plain", b"not found\n")
            self.send_header("Content-Type", kind)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            if self.command == "GET":
                self.wfile.write(body)

        do_HEAD = do_GET

    httpd = LocalServer(("127.0.0.1", 0), Handler)
    httpd.release = release(version, file.name, data, address(httpd))
    return httpd


def address(httpd: ThreadingHTTPServer) -> str:
    return f"http://127.0.0.1:{httpd.server_address[1]}"


def main(argv: list[str]) -> int:
    if len(argv) != 2 or not Path(argv[1]).is_file():
        print("usage: release-stand-in.py VERSION FILE", file=sys.stderr)
        return 2
    httpd = server(argv[0], Path(argv[1]))
    print(address(httpd), flush=True)
    httpd.serve_forever()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

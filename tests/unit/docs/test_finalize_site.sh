#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/docs/finalize-site.py.
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

test_start "finalize_site_helpers_and_argument_validation"
python3 - "$REPO_ROOT/tools/docs/finalize-site.py" <<'PY'
import base64, hashlib, importlib.util, pathlib, sys, tempfile

spec = importlib.util.spec_from_file_location("finalize_site", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

assert mod.main([]) == 64

with tempfile.TemporaryDirectory() as tmp:
    site = pathlib.Path(tmp)
    base = "https://doc.dotfiles.io/"
    (site / "guide").mkdir(parents=True)
    index = site / "index.html"
    guide = site / "guide" / "index.html"
    hidden = site / "hidden.html"
    index.write_text(
        '<link rel="canonical" href="https://doc.dotfiles.io/">'
        '<link rel="alternate" hreflang="en" href="https://doc.dotfiles.io/guide/">',
        encoding="utf-8",
    )
    guide.write_text(
        '<link rel="canonical" href="https://doc.dotfiles.io/guide/">',
        encoding="utf-8",
    )
    hidden.write_text(
        '<meta name="robots" content="noindex">'
        '<link rel="canonical" href="https://doc.dotfiles.io/hidden.html">',
        encoding="utf-8",
    )
    (site / "news-sitemap.xml").write_text("", encoding="utf-8")
    (site / "guide" / "sitemap.xml").write_text("", encoding="utf-8")
    (site / "guide" / "robots.txt").write_text("", encoding="utf-8")

    assert mod.page_for(site, base, "https://other.example/") is None
    assert mod.page_for(site, base, "https://doc.dotfiles.io/") == index
    assert mod.page_for(site, base, "https://doc.dotfiles.io/guide/") == guide

    mod.prune(site)
    assert not (site / "news-sitemap.xml").exists()
    assert not (site / "guide" / "sitemap.xml").exists()
    assert not (site / "guide" / "robots.txt").exists()

    urls = mod.canonical_urls(site, base)
    assert urls == ["https://doc.dotfiles.io/", "https://doc.dotfiles.io/guide/"], urls

    mod.write_sitemap(site, urls)
    sitemap = (site / "sitemap.xml").read_text(encoding="utf-8")
    assert "<loc>https://doc.dotfiles.io/guide/</loc>" in sitemap
    assert "hidden.html" not in sitemap

    assert mod.check(site, base, urls) == []
    problems = mod.check(site, base, ["https://doc.dotfiles.io/missing/"])
    assert len(problems) == 1 and "missing/" in problems[0]

    script = site / "app.js"
    script.write_bytes(b"ok()")
    digest = base64.b64encode(hashlib.sha384(b"ok()").digest()).decode()
    index.write_text(
        f'<script src="/app.js" integrity="sha384-{digest}"></script>'
        '<script src="https://other.example/x.js" integrity="sha384-AAAA"></script>',
        encoding="utf-8",
    )
    assert mod.check_integrity(site) == []
    script.write_bytes(b"evil()")
    wrong = ["index.html: integrity hash does not match /app.js"]
    assert mod.check_integrity(site) == wrong
    script.unlink()
    assert mod.check_integrity(site) == wrong
PY
assert_equals 0 $? "all finalize-site.py helpers pass"

test_summary

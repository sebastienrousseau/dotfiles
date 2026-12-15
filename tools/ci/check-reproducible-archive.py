#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Verify that two independent staged builds of dot-<version> produce
byte-identical .tar.gz and .zip archives (P1.22 / WP-P5.5).

Uses only the Python standard library so it works identically on Linux and macOS.
"""

from __future__ import annotations

import argparse
import gzip
import hashlib
import io
import os
import pathlib
import subprocess
import sys
import tarfile
import tempfile
import time
import zipfile


def _sha256(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def _iter_entries(root: pathlib.Path) -> list[pathlib.Path]:
    entries: list[pathlib.Path] = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames.sort()
        filenames.sort()
        base = pathlib.Path(dirpath)
        for name in dirnames:
            p = base / name
            if p.is_symlink():
                entries.append(p)
        for name in filenames:
            entries.append(base / name)
    entries.sort(key=lambda p: p.relative_to(root.parent).as_posix())
    return entries


def _normalized_mode(entry: pathlib.Path) -> int:
    if entry.is_symlink():
        return 0o777
    mode = entry.stat().st_mode
    return 0o755 if (entry.is_dir() or (mode & 0o111)) else 0o644


def build_reproducible_targz(src_dir: pathlib.Path, out_path: pathlib.Path, epoch: int) -> str:
    """Create a deterministic gzip-compressed tar archive from src_dir."""
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w", format=tarfile.GNU_FORMAT) as tf:
        for entry in _iter_entries(src_dir):
            arcname = entry.relative_to(src_dir.parent).as_posix()
            ti = tf.gettarinfo(str(entry), arcname=arcname)
            ti.uid = 0
            ti.gid = 0
            ti.uname = ""
            ti.gname = ""
            ti.mtime = epoch
            ti.mode = _normalized_mode(entry)
            if ti.isreg():
                with entry.open("rb") as f:
                    tf.addfile(ti, f)
            else:
                tf.addfile(ti)
    with out_path.open("wb") as raw, gzip.GzipFile(
        filename="", mode="wb", fileobj=raw, compresslevel=9, mtime=0
    ) as gz:
        gz.write(buf.getvalue())
    return _sha256(out_path)


def build_reproducible_zip(src_dir: pathlib.Path, out_path: pathlib.Path, epoch: int) -> str:
    """Create a deterministic zip archive from src_dir."""
    tm = time.gmtime(max(epoch, 315532800))  # ZIP epoch floor: 1980-01-01
    date_time = (tm.tm_year, tm.tm_mon, tm.tm_mday, tm.tm_hour, tm.tm_min, tm.tm_sec)
    with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for entry in _iter_entries(src_dir):
            if entry.is_symlink() or not entry.is_file():
                continue
            arcname = entry.relative_to(src_dir.parent).as_posix()
            zi = zipfile.ZipInfo(filename=arcname, date_time=date_time)
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.external_attr = (0o100000 | _normalized_mode(entry)) << 16
            zf.writestr(zi, entry.read_bytes())
    return _sha256(out_path)


def _first_diff(dir_a: pathlib.Path, dir_b: pathlib.Path) -> str:
    files_a = {p.relative_to(dir_a).as_posix(): p for p in _iter_entries(dir_a)}
    files_b = {p.relative_to(dir_b).as_posix(): p for p in _iter_entries(dir_b)}
    only_a = sorted(set(files_a) - set(files_b))
    only_b = sorted(set(files_b) - set(files_a))
    if only_a:
        return f"only in build A: {only_a[0]}"
    if only_b:
        return f"only in build B: {only_b[0]}"
    for rel in sorted(files_a):
        pa, pb = files_a[rel], files_b[rel]
        if pa.is_file() and pb.is_file() and _sha256(pa) != _sha256(pb):
            return f"content differs: {rel}"
    return "archive metadata differs"


def _stage_with_cmd_shim(stage_script: pathlib.Path, dest: pathlib.Path) -> None:
    subprocess.run(["bash", str(stage_script), str(dest)], check=True)
    if (dest / "bin" / "dot.ps1").is_file():
        (dest / "bin" / "dot.cmd").write_bytes(
            b"@echo off\r\npowershell -ExecutionPolicy Bypass -NoProfile -File \"%~dp0dot.ps1\" %*\r\n"
        )


def verify_reproducibility(repo: pathlib.Path, version: str, epoch: int) -> int:
    stage_script = repo / "tools" / "release" / "stage-dot.sh"
    with tempfile.TemporaryDirectory(prefix="dot-repro-") as tmp:
        root = pathlib.Path(tmp)
        dir_a = root / "a" / f"dot-{version}"
        dir_b = root / "b" / f"dot-{version}"
        dir_a.parent.mkdir()
        dir_b.parent.mkdir()
        _stage_with_cmd_shim(stage_script, dir_a)
        _stage_with_cmd_shim(stage_script, dir_b)
        tar_a = build_reproducible_targz(dir_a, root / "a.tar.gz", epoch)
        tar_b = build_reproducible_targz(dir_b, root / "b.tar.gz", epoch)
        zip_a = build_reproducible_zip(dir_a, root / "a.zip", epoch)
        zip_b = build_reproducible_zip(dir_b, root / "b.zip", epoch)
        if tar_a != tar_b or zip_a != zip_b:
            detail = _first_diff(dir_a, dir_b)
            print(f"reproducible-archive: FAIL ({detail})", file=sys.stderr)
            print(f"  tar.gz: A={tar_a} B={tar_b}", file=sys.stderr)
            print(f"  zip:    A={zip_a} B={zip_b}", file=sys.stderr)
            return 1
        print(f"reproducible-archive: OK tar.gz={tar_a[:16]} zip={zip_a[:16]} (epoch={epoch})")
        return 0


def _default_epoch(repo: pathlib.Path) -> int:
    env_epoch = os.environ.get("SOURCE_DATE_EPOCH")
    if env_epoch and env_epoch.isdigit():
        return int(env_epoch)
    res = subprocess.run(
        ["git", "-C", str(repo), "log", "-1", "--format=%ct"],
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode == 0 and res.stdout.strip().isdigit():
        return int(res.stdout.strip())
    return 1704067200  # 2024-01-01T00:00:00Z


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="Verify reproducible dot release archives.")
    ap.add_argument("--repo", default=".", help="Repository root")
    ap.add_argument("--version", default="0.0.0-repro", help="Archive version label")
    ap.add_argument("--epoch", type=int, default=None, help="SOURCE_DATE_EPOCH override")
    args = ap.parse_args(argv)
    repo = pathlib.Path(args.repo).resolve()
    epoch = args.epoch if args.epoch is not None else _default_epoch(repo)
    return verify_reproducibility(repo, args.version, epoch)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))

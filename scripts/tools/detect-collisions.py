#!/usr/bin/env python3
# MIT License
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# See LICENSE file for details.

import os
import re
import sys

# Post-Phase-4b (v0.2.503): chezmoi source is under the subdir
# named in .chezmoiroot (typically "defaults/"). Prefer the
# descended path; fall back to the old top-level layout for
# backwards compatibility.
# The dotfiles: $DOTFILES_DIR, which the shells export, else the ones this
# script belongs to.
_DOTFILES_ROOT = os.environ.get("DOTFILES_DIR") or os.path.abspath(
    os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
)
_CHEZMOIROOT_FILE = os.path.join(_DOTFILES_ROOT, ".chezmoiroot")


def _resolve_chezmoi_root() -> str:
    if os.path.isfile(_CHEZMOIROOT_FILE):
        with open(_CHEZMOIROOT_FILE, "r", encoding="utf-8") as _f:
            sub = _f.read().strip()
        cand = os.path.join(_DOTFILES_ROOT, sub)
        if os.path.isdir(cand):
            return cand
    return _DOTFILES_ROOT


BASE_DIR = os.path.join(_resolve_chezmoi_root(), ".chezmoitemplates")
ALIASES_DIR = os.path.join(BASE_DIR, "aliases")
FUNCTIONS_DIR = os.path.join(BASE_DIR, "functions")

definitions = {}
collisions = []

def scan_file(filepath, kind):
    with open(filepath, 'r', encoding='utf-8', errors='ignore') as f:
        content = f.read()

    # Regex for aliases: alias name='...' or alias name="..."
    # We focus on the name.
    if kind == "alias":
        # simple regex, might miss multi-line or complex cases but good enough for 99%
        matches = re.findall(r"^\s*alias\s+([a-zA-Z0-9_-]+)=['\"]", content, re.MULTILINE)
        for name in matches:
            record_definition(name, "alias", filepath)

    # Regex for functions: name() { or function name {
    if kind == "function":
        matches = re.findall(r"^([a-zA-Z0-9_-]+)\s*\(\)\s*\{", content, re.MULTILINE)
        for name in matches:
            record_definition(name, "function", filepath)

        matches_kwd = re.findall(r"^function\s+([a-zA-Z0-9_-]+)", content, re.MULTILINE)
        for name in matches_kwd:
             record_definition(name, "function", filepath)

def record_definition(name, kind, filepath):
    rel_path = os.path.relpath(filepath, BASE_DIR)

    if name in definitions:
        prev_def = definitions[name]
        # Ignore if it's the exact same file (unlikely unless file parsed twice)
        if prev_def['filepath'] != rel_path:
             collisions.append({
                 "name": name,
                 "kind": kind,
                 "conflict_with_kind": prev_def['kind'],
                 "file1": prev_def['filepath'],
                 "file2": rel_path
             })
    else:
        definitions[name] = {
            "kind": kind,
            "filepath": rel_path
        }

def scan_folder(folder, kind):
    """Scan every script below folder, which has to be there."""
    if not os.path.isdir(folder):
        sys.exit(f"Nothing was scanned: {folder} does not exist. Is DOTFILES_DIR right?")
    for root, _, files in os.walk(folder):
        for file in files:
            if file.endswith(".sh"):
                scan_file(os.path.join(root, file), kind)

def main():
    print(f"Scanning for collisions within {BASE_DIR}...")
    scan_folder(ALIASES_DIR, "alias")
    scan_folder(FUNCTIONS_DIR, "function")

    if collisions:
        print(f"\n❌ Found {len(collisions)} collisions/duplicates:")
        for c in collisions:
            print(f"  - '{c['name']}' ({c['kind']}) in {c['file2']} conflicts with ({c['conflict_with_kind']}) in {c['file1']}")
        sys.exit(1)
    else:
        print("\n✅ No collisions found between aliases and functions.")
        sys.exit(0)

if __name__ == "__main__":
    main()

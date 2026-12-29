#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""A stand-in for macOS's security(1), for tests on any system.

It reads a line of `-i` as Apple's SecurityTool does (readline and split_line
of security.c): 4095 bytes at most, the rest being the next command, and a
backslash that takes the next character as it is. Items are files in
$FAKE_KEYCHAIN: the value, and its date beside it in .dates.

$REACTION is what it does with a new value: takes (also when empty), refuses,
silent (keeps the old one without a word), halfway (changes it, then fails) or
echoes (refuses, and repeats the value in its message).
"""

import os
import pathlib
import sys
import time

LINE = 4095
BOX = pathlib.Path(os.environ["FAKE_KEYCHAIN"])


def words(line):
    found, i = [], 0
    while i < len(line):
        if line[i].isspace():
            i += 1
            continue
        quote = line[i] if line[i] in "\"'" else ""
        i += len(quote)
        word = ""
        while i < len(line) and not (line[i] == quote if quote else line[i].isspace()):
            i += line[i] == "\\"
            word += line[i : i + 1]
            i += 1
        i += len(quote)
        found.append(word)
    return found


def option(args, name):
    return args[args.index(name) + 1] if name in args else ""


def date_file(service):
    return BOX / ".dates" / service


def add(args):
    service, value = option(args, "-s"), option(args, "-w")
    reaction = os.environ.get("REACTION", "")
    if reaction == "echoes":
        print(f'unknown command "{value}"', file=sys.stderr)
    if reaction in ("refuses", "echoes"):
        print("add-generic-password: returned -61", file=sys.stderr)
        return 195
    if reaction != "silent":
        BOX.joinpath(service).write_bytes(value.encode("utf-8", "surrogateescape"))
        date_file(service).write_text(time.strftime("%Y%m%d%H%M%SZ", time.gmtime()))
    if reaction == "halfway":
        print("SecKeychainItemSetAccess: User canceled the operation.", file=sys.stderr)
        return 128
    return 0


def show(args):
    dated = date_file(option(args, "-s"))
    if not dated.exists():
        print("The specified item could not be found in the keychain.", file=sys.stderr)
        return 44
    date = dated.read_text()
    print(f'    "cdat"<timedate>=0x00  "20200101000000Z\\000"\n    "mdat"<timedate>=0x{(date + chr(0)).encode().hex()}  "{date}\\000"')
    return 0


def interactive():
    rest, status = sys.stdin.buffer.read(), 0
    while b"\n" in rest:
        end = min(rest.index(b"\n"), LINE)
        line, rest = rest[:end], rest[end + (end < LINE) :]
        args = words(line.decode("utf-8", "surrogateescape"))
        if not args:
            continue
        if args[0] == "add-generic-password":
            status = add(args)
        else:
            print(f'unknown command "{args[0]}"', file=sys.stderr)
            status = 1
    return status


def main():
    (BOX / ".dates").mkdir(parents=True, exist_ok=True)
    if sys.argv[1] == "-i":
        return interactive()
    if sys.argv[1] == "find-generic-password" and "-w" not in sys.argv and "-g" not in sys.argv:
        return show(sys.argv)
    print("this stand-in shows no value: a real one would ask the user", file=sys.stderr)
    return 1


sys.exit(main())

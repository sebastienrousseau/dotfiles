#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Run a command on a network that goes nowhere, and say whom it called.

    egress_record.py [--allow HOST[:PORT]]... -- CMD...

Only check-egress-isolation.sh --netns runs it, in network, mount, process
and user namespaces of its own (Linux). There every address is this machine: names
resolve, through a DNS server here, to addresses that stand for them, a
connection is refused at once, and a packet capture on the loopback device
sees each attempt whatever program made it and on whatever port. Nothing
leaves the machine, so a command goes no further than the first host it
needs, and where that host would have sent it is not seen.

Reported: every name looked up and every TCP or UDP destination, loopback
included. Exit 1 when one is not allowed, or when the command fails and
nothing was allowed; with --allow it is expected to fail, being offline.
"""

from __future__ import annotations

import argparse
import os
import pathlib
import socket
import struct
import subprocess
import sys
import threading
import time

ETH_P_ALL = 0x0003
A_RECORD = 1


class Recorder:
    """The hosts called, as "name", "name:port" or "address:port"."""

    def __init__(self) -> None:
        self.names: dict[str, str] = {}  # stand-in address -> name
        self.seen: set[str] = set()

    def address_for(self, name: str) -> str:
        for address, known in self.names.items():
            if known == name:
                return address
        count = len(self.names) + 1
        address = f"198.18.{count >> 8}.{count & 255}"  # RFC 2544: never real
        self.names[address] = name
        return address

    def called(self, address: str, port: int) -> None:
        self.seen.add(f"{self.names.get(address, address)}:{port}")

    def hosts(self) -> list[str]:
        """What was seen; a bare name only when nothing connected to it."""
        connected = {host.rsplit(":", 1)[0] for host in self.seen}
        looked_up = {name for name in self.names.values() if name not in connected}
        return sorted(self.seen | looked_up)

    def answer(self, query: bytes) -> bytes:
        """The DNS answer: an address for A, no record for anything else."""
        labels, pos = [], 12
        while query[pos]:
            labels.append(query[pos + 1:pos + 1 + query[pos]].decode("ascii", "replace"))
            pos += query[pos] + 1
        question = query[12:pos + 5]
        address = self.address_for(".".join(labels).lower())
        if struct.unpack("!H", query[pos + 1:pos + 3])[0] != A_RECORD:
            return query[:2] + b"\x81\x80\0\1\0\0\0\0\0\0" + question
        record = b"\xc0\x0c\0\1\0\1\0\0\0\1\0\4" + socket.inet_aton(address)
        return query[:2] + b"\x81\x80\0\1\0\1\0\0\0\0" + question + record

    def packet(self, data: bytes) -> None:
        """Note the destination of a TCP SYN or a UDP datagram."""
        if data[0] >> 4 == 4:
            start, protocol, target = (data[0] & 15) * 4, data[9], socket.inet_ntoa(data[16:20])
        else:
            start, protocol, target = 40, data[6], socket.inet_ntop(socket.AF_INET6, data[24:40])
        source_port, port = struct.unpack("!HH", data[start:start + 4])
        if protocol == socket.IPPROTO_TCP and data[start + 13] & 0x12 == 0x02:  # SYN, no ACK
            self.called(target, port)
        elif protocol == socket.IPPROTO_UDP and source_port != 53 and (target, port) != ("127.0.0.1", 53):
            self.called(target, port)


def run(*command: str) -> None:
    subprocess.run(command, check=True)


def isolate() -> None:
    """Make every address local, and the resolver the DNS server here."""
    run("ip", "link", "set", "lo", "up")
    run("ip", "route", "add", "local", "0.0.0.0/0", "dev", "lo")
    subprocess.run(["ip", "-6", "route", "add", "local", "::/0", "dev", "lo"], stderr=subprocess.DEVNULL, check=False)
    # The system's own resolver is behind a socket in /run: out of reach.
    conf = pathlib.Path("/etc/resolv.conf").resolve()
    run("mount", "-t", "tmpfs", "tmpfs", "/run")
    if conf.is_relative_to("/run"):
        conf.parent.mkdir(parents=True, exist_ok=True)
        conf.write_text("nameserver 127.0.0.1\n")
        return
    ours = pathlib.Path("/run/resolv.conf")
    ours.write_text("nameserver 127.0.0.1\n")
    run("mount", "--bind", str(ours), str(conf))


def serve_dns(recorder: Recorder, server: socket.socket) -> None:
    while True:
        query, client = server.recvfrom(4096)
        server.sendto(recorder.answer(query), client)


def capture(recorder: Recorder, tap: socket.socket) -> None:
    while True:
        recorder.packet(tap.recv(256))


def start(recorder: Recorder) -> None:
    server = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    server.bind(("127.0.0.1", 53))  # where resolv.conf points
    tap = socket.socket(socket.AF_PACKET, socket.SOCK_DGRAM, socket.htons(ETH_P_ALL))
    tap.bind(("lo", ETH_P_ALL))
    threading.Thread(target=serve_dns, args=(recorder, server), daemon=True).start()
    threading.Thread(target=capture, args=(recorder, tap), daemon=True).start()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--allow", action="append", default=[], metavar="HOST[:PORT]")
    parser.add_argument("command", nargs="+")
    args = parser.parse_args()
    recorder = Recorder()
    isolate()
    start(recorder)
    # A proxy would hide each host behind its own.
    env = {name: value for name, value in os.environ.items() if not name.lower().endswith("_proxy")}
    status = subprocess.run(args.command, stdin=subprocess.DEVNULL, env=env, check=False).returncode
    time.sleep(0.2)  # let the capture read what is queued
    bad = [host for host in recorder.hosts() if host not in args.allow and host.rsplit(":", 1)[0] not in args.allow]
    print("egress:", " ".join(recorder.hosts()) or "none", file=sys.stderr)
    if bad:
        print("egress: not allowed:", " ".join(bad), file=sys.stderr)
        return 1
    if status and not args.allow:
        print(f"egress: the command exited {status}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())

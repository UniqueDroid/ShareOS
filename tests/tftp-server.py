#!/usr/bin/env python3
"""Small TFTP server for the tests: gets and puts files of one folder, one
transfer at a time, with the blksize option, on this computer only. tftp-server.py <folder> <port> [ro]"""
import os
import socket
import struct
import sys

root, port, ro = sys.argv[1], int(sys.argv[2]), "ro" in sys.argv[3:]
main = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
main.bind(("127.0.0.1", port))


def error(s, peer, text):
    s.sendto(struct.pack("!HH", 5, 2) + text.encode() + b"\0", peer)


def ask(s, peer, packet, want):
    """send, wait for the packet type and block that must follow, repeat"""
    for _ in range(8):
        s.sendto(packet, peer)
        try:
            while True:
                data, who = s.recvfrom(70000)
                if who == peer and struct.unpack("!HH", data[:4]) == want:
                    return data
        except socket.timeout:
            continue
    raise TimeoutError


def serve(data, peer):
    op = struct.unpack("!H", data[:2])[0]
    parts = data[2:].split(b"\0")
    name = os.path.basename(parts[0].decode())
    opts = {parts[i].lower(): parts[i + 1] for i in range(2, len(parts) - 1, 2)}
    size = int(opts.get(b"blksize", 512))
    oack = struct.pack("!H", 6) + b"blksize\0%d\0" % size if b"blksize" in opts else None
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(2)
    path = os.path.join(root, name)
    if op == 1:
        if not os.path.exists(path):
            return error(s, peer, "not found")
        if oack:
            ask(s, peer, oack, (4, 0))
        with open(path, "rb") as f:
            n = 1
            while True:
                chunk = f.read(size)
                ask(s, peer, struct.pack("!HH", 3, n & 0xFFFF) + chunk, (4, n & 0xFFFF))
                n += 1
                if len(chunk) < size:
                    return None
    if op == 2:
        if ro:
            return error(s, peer, "read only")
        reply = oack or struct.pack("!HH", 4, 0)
        with open(path, "wb") as f:
            n = 1
            while True:
                chunk = ask(s, peer, reply, (3, n & 0xFFFF))[4:]
                f.write(chunk)
                reply = struct.pack("!HH", 4, n & 0xFFFF)
                n += 1
                if len(chunk) < size:
                    s.sendto(reply, peer)
                    return None
    return None


while True:
    request, client = main.recvfrom(2048)
    try:
        serve(request, client)
    except (TimeoutError, OSError) as e:
        print("tftp:", e, file=sys.stderr)

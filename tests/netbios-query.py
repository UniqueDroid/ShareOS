#!/usr/bin/env python3
"""Asks a box for a NetBIOS name, as an older camera or TV does.

  tests/netbios-query.py <address> <port> <name|*> <suffix, hex> <name|status> [raw hex to append]

Prints "address <ip>" or the names of the status answer, or "no answer".
"""
import socket
import struct
import sys

host, port, name, suffix, kind = sys.argv[1:6]
extra = bytes.fromhex(sys.argv[6]) if len(sys.argv) > 6 else b''
raw = name.encode().ljust(15, b'\0' if name == '*' else b' ') + bytes([int(suffix, 16)])
label = bytes(65 + n for b in raw for n in (b >> 4, b & 15))
qtype = 0x20 if kind == 'name' else 0x21
question = b'\x20' + label + b'\0'

s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
s.settimeout(1.5)
s.sendto(struct.pack('>6H', 0xbeef, 0x0110, 1, 0, 0, 0) + question + struct.pack('>HH', qtype, 1) + extra, (host, int(port)))
try:
    r = s.recv(1500)
except socket.timeout:
    print('no answer')
    sys.exit(0)

ident, flags, qd, an, _, _ = struct.unpack('>6H', r[:12])
assert ident == 0xbeef and flags & 0x8000 and (qd, an) == (0, 1), 'header'
assert r[12:46] == question, 'the name asked for comes back'
rtype, rclass, _, size = struct.unpack('>HHIH', r[46:56])
data = r[56:]
assert (rtype, rclass, size) == (qtype, 1, len(data)), 'record'
if kind == 'name':
    assert len(data) == 6
    print('address', socket.inet_ntoa(data[2:]))
else:
    assert len(data) == 1 + 18 * data[0] + 46, 'length of the status'
    for i in range(data[0]):
        e = data[1 + 18 * i:19 + 18 * i]
        print(f"{e[:15].decode().rstrip()}<{e[15]:02x}>{' group' if e[16] & 0x80 else ''}")

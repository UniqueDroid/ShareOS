#!/usr/bin/env python3
"""A small IPP client for test-pdfprinter.sh.

  ipp-client.py <port> attributes                     what the printer can do
  ipp-client.py <port> print <title> <type> <file>    print a file, wait for the end
  ipp-client.py <port> print-uri <address>            ask it to fetch an address
"""
import http.client, struct, sys, time

port, what = int(sys.argv[1]), sys.argv[2]
URI = f'ipp://127.0.0.1:{port}/ipp/print'


def attr(tag, name, value):
    v = value if isinstance(value, bytes) else value.encode()
    n = name.encode()
    return struct.pack('>BH', tag, len(n)) + n + struct.pack('>H', len(v)) + v


def call(op, attrs=b'', data=b''):
    body = struct.pack('>BBHI', 2, 0, op, 1) + b'\x01' + attr(0x47, 'attributes-charset', 'utf-8') + \
        attr(0x48, 'attributes-natural-language', 'en') + attr(0x45, 'printer-uri', URI) + attrs + b'\x03' + data
    c = http.client.HTTPConnection('127.0.0.1', port, timeout=120)
    try:
        c.connect()
    except OSError as e:
        sys.exit(f'no connection: {e}')
    c.request('POST', '/ipp/print', body, {'Content-Type': 'application/ipp'})
    r = c.getresponse().read()
    status, at, name, out = struct.unpack('>H', r[2:4])[0], 8, '', {}
    while at < len(r) and r[at] != 3:
        if r[at] < 0x10:
            at += 1
            continue
        tag, n = r[at], struct.unpack('>H', r[at + 1:at + 3])[0]
        name = r[at + 3:at + 3 + n].decode() or name
        at += 3 + n
        n = struct.unpack('>H', r[at:at + 2])[0]
        v = r[at + 2:at + 2 + n]
        at += 2 + n
        out.setdefault(name, []).append(struct.unpack('>i', v)[0] if tag in (0x21, 0x23) else v.decode('utf-8', 'replace'))
    return status, out


if what == 'attributes':
    s, a = call(0x000B)
    for k in ('printer-name', 'printer-make-and-model', 'document-format-supported', 'operations-supported', 'urf-supported',
              'printer-uuid', 'media-default', 'media-ready', 'media-supported'):
        print(k + '=' + ','.join(str(x) for x in a.get(k, [])))
    sys.exit(s != 0)
if what == 'print-uri':
    s, a = call(0x0003, attr(0x42, 'job-name', 'x') + attr(0x45, 'document-uri', sys.argv[3]))
    print(hex(s))
    sys.exit(s < 0x400)
data = open(sys.argv[5], 'rb').read()
s, a = call(0x0002, attr(0x42, 'requesting-user-name', 'test') + attr(0x42, 'job-name', sys.argv[3]) + attr(0x49, 'document-format', sys.argv[4]), data)
if s >= 0x400:
    print(hex(s))
    sys.exit(1)
job = a['job-id'][0]
for _ in range(400):
    s, a = call(0x0009, attr(0x21, 'job-id', struct.pack('>i', job)))
    if a.get('job-state', [0])[0] >= 7:
        break
    time.sleep(0.2)
state = a.get('job-state', [0])[0]
print({7: 'canceled', 8: 'aborted', 9: 'completed'}.get(state, f'state {state}'))
sys.exit(state != 9)

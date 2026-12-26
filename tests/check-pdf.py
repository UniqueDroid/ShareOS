#!/usr/bin/env python3
"""check-pdf.py <file> [<width mm> <height mm>]: is this a whole PDF with one
picture? (A look at the first bytes is not enough: scanimage once wrote only
the header and the picture.) The table must point at the objects, the length of
every stream must be right, the page as large as asked for."""
import re
import sys
import zlib

b = open(sys.argv[1], 'rb').read()


def fail(msg):
    print(f'{sys.argv[1]}: {msg}')
    sys.exit(1)


if not b.startswith(b'%PDF-1.') or not b.endswith(b'%%EOF\n'):
    fail('no header or no end')
m = re.search(rb'startxref\n(\d+)\n%%EOF\n$', b)
x = int(m[1]) if m else -1
t = re.match(rb'xref\n0 (\d+)\n0000000000 65535 f \n((?:\d{10} 00000 n \n)+)trailer\n<< /Size (\d+) /Root 1 0 R', b[x:]) if x > 0 else None
if not t or t[1] != t[3]:
    fail('no table of the objects')
at = [int(i) for i in re.findall(rb'(\d{10}) 00000 n', t[2])]
if len(at) + 1 != int(t[1]):
    fail('the table has the wrong size')
for n, i in enumerate(at, 1):
    if not b.startswith(b'%d 0 obj\n' % n, i):
        fail(f'object {n} is not where the table says')
    s = re.match(rb'%d 0 obj\n<<(?:(?!>>\nstream).)*?/Length (\d+) >>\nstream\n' % n, b[i:], re.S)
    if s and not b.startswith(b'\nendstream\nendobj\n', i + s.end() + int(s[1])):
        fail(f'the stream of object {n} has the wrong length')
if b.count(b'/Subtype /Image') != 1 or (b'\xff\xd8\xff' not in b and b'/FlateDecode' not in b):
    fail('no picture')
flate = re.search(rb'/Width (\d+) /Height (\d+) .*?/Colors (\d) /BitsPerComponent (\d) .*?>>\nstream\n', b, re.S)
if flate:   # print2pdf: every line with its filter byte
    w, h, c, n = (int(x) for x in flate.groups())
    if len(zlib.decompressobj().decompress(b[flate.end():])) != h * (1 + (w * c * n + 7) // 8):
        fail('the picture is not complete')
if len(sys.argv) > 3:
    box = re.search(rb'/MediaBox \[ 0 0 ([\d.]+) ([\d.]+) \]', b)
    mm = [float(v) * 25.4 / 72 for v in box.groups()]
    if any(abs(a - float(w)) > 1.5 for a, w in zip(mm, sys.argv[2:4])):
        fail(f'the page is {mm[0]:.1f} x {mm[1]:.1f} mm')

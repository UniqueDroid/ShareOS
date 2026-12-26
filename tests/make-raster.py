#!/usr/bin/env python3
"""Print data for the tests of the PDF printer (test-pdfprinter.sh):

  make-raster.py <pwg|urf> <gray|rgb|black> <pages> [<dpi>]   on standard output

An A4 page in a pattern whose colors are known: a red (gray) box from 1/4 to
1/2 of width and height on white."""
import struct, sys

kind, color, pages = sys.argv[1], sys.argv[2], int(sys.argv[3])
dpi = int(sys.argv[4]) if len(sys.argv) > 4 else 100
w, h = round(210 / 25.4 * dpi), round(297 / 25.4 * dpi)
if color == 'black': w = w // 8 * 8
px = 3 if color == 'rgb' else 1
white, box = {'rgb': (b'\xff' * 3, b'\xff\0\0'), 'gray': (b'\xff', b'\x80'), 'black': (b'\0', b'\xff')}[color]
n = w // 8 if color == 'black' else w

def run(p, k):
    out = b''
    while k:
        c = min(k, 128); out += bytes([c - 1]) + p; k -= c
    return out
def lines(row, k):
    out = b''
    while k:
        c = min(k, 256); out += bytes([c - 1]) + row; k -= c
    return out
a, b = n // 4, n // 2
plain = b'\x80' if kind == 'urf' else run(white, n)
# the box begins with pixels that are not packed
boxed = run(white, a) + bytes([257 - 4]) + box * 4 + run(box, b - a - 4) + run(white, n - b)
page = lines(plain, h // 4) + lines(boxed, h // 2 - h // 4) + lines(plain, h - h // 2)
o = sys.stdout.buffer
if kind == 'pwg':
    o.write(b'RaS2')
    head = bytearray(1796); head[0:9] = b'PwgRaster'
    def put(at, v): struct.pack_into('>I', head, at, v)
    put(276, dpi); put(280, dpi); put(372, w); put(376, h)
    bits = 1 if color == 'black' else 8
    put(384, bits); put(388, bits * px); put(392, (w * bits * px + 7) // 8); put(400, {'rgb': 19, 'gray': 18, 'black': 3}[color])
    for _ in range(pages): o.write(bytes(head) + page)
else:
    o.write(b'UNIRAST\0' + struct.pack('>I', pages))
    for _ in range(pages): o.write(struct.pack('>BBBBIIIIIII', 8 * px, 1 if px == 3 else 0, 1, 4, 0, 0, w, h, dpi, 0, 0) + page)

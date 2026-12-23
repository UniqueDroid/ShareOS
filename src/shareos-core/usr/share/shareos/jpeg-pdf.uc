// A PDF of one page around a JPEG, for shareos-scanner:
//
//   ucode -S jpeg-pdf.uc <in.jpg> <out.pdf> <dpi>
//
// scanimage can write PDF too, but asks for its position in the file while
// it does: through a pipe only the picture comes out, and in a file the table
// of the objects and the length of the picture are 0 (SANE 1.4.0).

'use strict';

import { open, stat } from 'fs';

function fail(msg) { warn('jpeg-pdf: ' + msg + '\n'); exit(1); }

let from = ARGV[0], to = ARGV[1], dpi = +ARGV[2];
let size = stat(from)?.size, f = open(from, 'r');
if (!f || !(size > 4) || !(dpi > 0)) fail('cannot read the picture');
let u16 = (b, i) => ord(b, i) * 256 + ord(b, i + 1);

// width, height and number of colors stand in the "start of frame"
let w, h, colors;
if (f.read(2) != '\xff\xd8') fail('not a JPEG');
for (let at = 2; at + 9 < size;) {
	f.seek(at);
	let b = f.read(10);
	if (length(b) < 10 || ord(b, 0) != 0xff) break;
	let m = ord(b, 1);
	if (m == 0xff) { at++; continue; }   // fill byte
	if (m >= 0xc0 && m <= 0xcf && m != 0xc4 && m != 0xc8 && m != 0xcc) {
		h = u16(b, 5); w = u16(b, 7); colors = ord(b, 9);
		break;
	}
	if (m == 0xda || m == 0xd9) break;
	at += 2 + u16(b, 2);
}
if (!w || !h || (colors != 1 && colors != 3)) fail('the picture has no size');

let out = open(to, 'wx'), pos = 0, objects = [];
if (!out) fail('cannot write');
let put = (s) => { if (out.write(s) != length(s)) fail('cannot write (drive full?)'); pos += length(s); };
let obj = (s) => { push(objects, pos); put(sprintf('%d 0 obj\n%s\nendobj\n', length(objects), s)); };

let pw = sprintf('%.2f', w * 72.0 / dpi), ph = sprintf('%.2f', h * 72.0 / dpi), t = gmtime();
let draw = `q ${pw} 0 0 ${ph} 0 0 cm /Im1 Do Q`;
put('%PDF-1.4\n%\xe2\xe3\xcf\xd3\n');
obj('<< /Type /Catalog /Pages 2 0 R >>');
obj('<< /Type /Pages /Kids [ 3 0 R ] /Count 1 >>');
obj(`<< /Type /Page /Parent 2 0 R /MediaBox [ 0 0 ${pw} ${ph} ] /Resources << /XObject << /Im1 5 0 R >> >> /Contents 4 0 R >>`);
obj(`<< /Length ${length(draw)} >>\nstream\n${draw}\nendstream`);
push(objects, pos);
put(`5 0 obj\n<< /Type /XObject /Subtype /Image /Width ${w} /Height ${h} /ColorSpace /${colors == 3 ? 'DeviceRGB' : 'DeviceGray'} /BitsPerComponent 8 /Filter /DCTDecode /Length ${size} >>\nstream\n`);
f.seek(0);
let copied = 0;
for (let b = f.read(65536); length(b); b = f.read(65536)) { put(b); copied += length(b); }
if (copied != size) fail('cannot read the picture');
put('\nendstream\nendobj\n');
obj(sprintf('<< /Producer (ShareOS) /CreationDate (D:%04d%02d%02d%02d%02d%02dZ) >>', t.year, t.mon, t.mday, t.hour, t.min, t.sec));
let xref = pos;
put(sprintf('xref\n0 %d\n0000000000 65535 f \n', length(objects) + 1));
for (let o in objects) put(sprintf('%010d 00000 n \n', o));
put(sprintf('trailer\n<< /Size %d /Root 1 0 R /Info 6 0 R >>\nstartxref\n%d\n%%%%EOF\n', length(objects) + 1, xref));
f.close();
if (!out.flush() || !out.close()) fail('cannot write (drive full?)');

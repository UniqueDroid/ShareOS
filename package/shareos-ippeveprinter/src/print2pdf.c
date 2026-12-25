/*
 * print2pdf - make a PDF of what a client sends to a printer
 *
 *   print2pdf <in> <out.pdf>
 *
 * PDF       stays as it is (the file is linked or copied)
 * PWG raster, Apple raster (URF)
 *           one page per image, compressed without loss (Flate)
 * JPEG      one page, A4 upright or lying, the picture as it is
 *
 * On success: "<format> <pages>" on standard output (pages 0 = not counted).
 * The input comes from the network: everything read is checked, and a page
 * needs memory for two lines only.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <zlib.h>

#define MAXPIXELS 20000          /* 66 inch at 300 dpi */
#define MAXPAGES 5000

static FILE *in, *out;
static const char *outname;
static long long pos;            /* written so far */
static long long *objects;       /* where they begin */
static int nobjects, room;

static void fail(const char *msg)
{
	fprintf(stderr, "ERROR: %s\n", msg);
	if (out) { fclose(out); unlink(outname); }
	exit(1);
}
static void put(const void *p, size_t n)
{
	if (fwrite(p, 1, n, out) != n) fail("cannot write (drive full?)");
	pos += n;
}
static void putf(const char *f, ...)
{
	char b[1024];
	va_list a;
	va_start(a, f);
	int n = vsnprintf(b, sizeof b, f, a);
	va_end(a);
	if (n < 0 || n >= (int)sizeof b) fail("internal error");
	put(b, n);
}
static int newobj(void)          /* reserve a number */
{
	if (nobjects + 1 >= room) {
		room += 512;
		objects = realloc(objects, room * sizeof *objects);
		if (!objects) fail("out of memory");
	}
	objects[++nobjects] = 0;
	return nobjects;
}
static void begin(int n) { objects[n] = pos; putf("%d 0 obj\n", n); }

static void get(void *p, size_t n) { if (fread(p, 1, n, in) != n) fail("the document ends too early"); }
static uint32_t be32(const unsigned char *p) { return (uint32_t)p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3]; }

/* --- pages with a picture --- */

static int pages, *pageobj;      /* object numbers of the pages */
static int root, tree;

static void addpage(int image, double w, double h, double x, double y, double iw, double ih)
{
	char draw[200];
	int n = snprintf(draw, sizeof draw, "q %.2f 0 0 %.2f %.2f %.2f cm /Im1 Do Q", iw, ih, x, y);
	int c = newobj(), p = newobj();
	begin(c); putf("<< /Length %d >>\nstream\n%s\nendstream\nendobj\n", n, draw);
	begin(p);
	putf("<< /Type /Page /Parent %d 0 R /MediaBox [ 0 0 %.2f %.2f ] /Resources << /XObject << /Im1 %d 0 R >> >> /Contents %d 0 R >>\nendobj\n", tree, w, h, image, c);
	pageobj = realloc(pageobj, (pages + 1) * sizeof *pageobj);
	if (!pageobj) fail("out of memory");
	pageobj[pages++] = p;
}

static z_stream z;
static unsigned char zbuf[65536];
static void deflated(const unsigned char *p, size_t n, int flush)
{
	z.next_in = (unsigned char *)p; z.avail_in = n;
	int r;
	do {
		z.next_out = zbuf; z.avail_out = sizeof zbuf;
		r = deflate(&z, flush);
		if (r == Z_STREAM_ERROR) fail("compression failed");
		put(zbuf, sizeof zbuf - z.avail_out);
	} while (z.avail_out == 0 || (flush == Z_FINISH && r != Z_STREAM_END));
}

/*
 * One page: both rasters pack a line the same way – a count of repeated lines,
 * then runs: 0..127 the next pixel 1..128 times, 129..255 257-n pixels as they
 * are, 128 white to the end of the line.
 */
static void rasterpage(unsigned w, unsigned h, unsigned bpp, unsigned line, int black, int bits, int colors, unsigned dpix, unsigned dpiy)
{
	if (!w || !h || w > MAXPIXELS || h > MAXPIXELS || line != (w * bpp + 7) / 8 || dpix < 50 || dpix > 2400 || dpiy < 50 || dpiy > 2400)
		fail("this size of a page is not supported");
	if (pages >= MAXPAGES) fail("too many pages");
	unsigned px = bpp < 8 ? 1 : bpp / 8;
	unsigned char white = black ? 0 : 0xff;
	unsigned char *cur = malloc(line + 1), *prev = calloc(1, line), *row = malloc(line + 1);
	if (!cur || !prev || !row) fail("out of memory");

	int image = newobj(), len = newobj();
	begin(image);
	putf("<< /Type /XObject /Subtype /Image /Width %u /Height %u /ColorSpace /%s /BitsPerComponent %d%s /Filter /FlateDecode /DecodeParms << /Predictor 15 /Colors %d /BitsPerComponent %d /Columns %u >> /Length %d 0 R >>\nstream\n",
		w, h, colors == 3 ? "DeviceRGB" : "DeviceGray", bits, black ? " /Decode [ 1 0 ]" : "", colors, bits, w, len);
	long long start = pos;
	memset(&z, 0, sizeof z);
	if (deflateInit(&z, 2) != Z_OK) fail("out of memory");
	for (unsigned y = 0; y < h;) {
		unsigned char c;
		get(&c, 1);
		unsigned repeat = c + 1u, x = 0;
		while (x < line) {
			get(&c, 1);
			if (c == 128) { memset(cur + x, white, line - x); x = line; }
			else if (c < 128) {
				unsigned n = (c + 1u) * px;
				if (n > line - x) fail("damaged raster data");
				get(cur + x, px);
				for (unsigned i = px; i < n; i++) cur[x + i] = cur[x + i - px];
				x += n;
			}
			else {
				unsigned n = (257u - c) * px;
				if (n > line - x) fail("damaged raster data");
				get(cur + x, n);
				x += n;
			}
		}
		if (repeat > h - y) repeat = h - y;
		/* PNG filter "up": the difference to the line above, mostly zeros */
		for (unsigned k = 0; k < repeat; k++) {
			row[0] = 2;
			if (k) memset(row + 1, 0, line);
			else for (unsigned i = 0; i < line; i++) row[i + 1] = cur[i] - prev[i];
			deflated(row, line + 1, Z_NO_FLUSH);
			if (!k) { unsigned char *t = prev; prev = cur; cur = t; }
		}
		y += repeat;
	}
	deflated(NULL, 0, Z_FINISH);
	deflateEnd(&z);
	long long n = pos - start;
	putf("\nendstream\nendobj\n");
	begin(len); putf("%lld\nendobj\n", n);
	free(cur); free(prev); free(row);
	double pw = w * 72.0 / dpix, ph = h * 72.0 / dpiy;
	addpage(image, pw, ph, 0, 0, pw, ph);
}

static void pwg(void)
{
	unsigned char *h = malloc(1796);
	if (!h) fail("out of memory");
	size_t n;
	while ((n = fread(h, 1, 1796, in)) == 1796) {
		unsigned w = be32(h + 372), hgt = be32(h + 376), bits = be32(h + 384), bpp = be32(h + 388), line = be32(h + 392), space = be32(h + 400);
		int colors = bpp == 24 ? 3 : 1;
		if (be32(h + 396) != 0 || !((bits == 8 && (bpp == 8 || bpp == 24)) || (bits == 1 && bpp == 1)))
			fail("this kind of raster is not supported");
		/* 3 = black (1 is ink), 18 = gray and 19 = sRGB (1 is light) */
		if (colors == 3 ? (space != 19 && space != 1 && space != 20) : (space != 3 && space != 18 && space != 0))
			fail("this color space is not supported");
		rasterpage(w, hgt, bpp, line, space == 3, bits, colors, be32(h + 276), be32(h + 280));
	}
	if (n) fail("the document ends too early");
	free(h);
}

static void urf(void)
{
	unsigned char h[32];
	size_t n;
	get(h, 4);                   /* number of pages, 0 = unknown */
	while ((n = fread(h, 1, 32, in)) == 32) {
		unsigned bpp = h[0], w = be32(h + 12), hgt = be32(h + 16), dpi = be32(h + 20);
		if (bpp != 8 && bpp != 24) fail("this kind of raster is not supported");
		if (w > MAXPIXELS) fail("this size of a page is not supported");
		rasterpage(w, hgt, bpp, w * (bpp / 8), 0, 8, bpp / 8, dpi, dpi);
	}
	if (n) fail("the document ends too early");
}

static void jpeg(void)
{
	unsigned char b[10];
	unsigned w = 0, h = 0, colors = 0;
	long at = 2;
	for (;;) {
		if (fseek(in, at, SEEK_SET)) break;
		get(b, 4);
		if (b[0] != 0xff) break;
		if (b[1] == 0xff) { at++; continue; }
		if (b[1] == 0xda || b[1] == 0xd9) break;
		if (b[1] >= 0xc0 && b[1] <= 0xcf && b[1] != 0xc4 && b[1] != 0xc8 && b[1] != 0xcc) {
			get(b + 4, 6);
			h = b[5] << 8 | b[6]; w = b[7] << 8 | b[8]; colors = b[9];
			break;
		}
		at += 2 + (b[2] << 8 | b[3]);
	}
	if (!w || !h || (colors != 1 && colors != 3)) fail("this kind of JPEG is not supported");
	fseek(in, 0, SEEK_END);
	long size = ftell(in), left = size;
	rewind(in);
	int image = newobj();
	begin(image);
	putf("<< /Type /XObject /Subtype /Image /Width %u /Height %u /ColorSpace /%s /BitsPerComponent 8 /Filter /DCTDecode /Length %ld >>\nstream\n", w, h, colors == 3 ? "DeviceRGB" : "DeviceGray", size);
	while (left > 0) {
		size_t n = fread(zbuf, 1, sizeof zbuf, in);
		if (!n) fail("the document ends too early");
		put(zbuf, n); left -= n;
	}
	putf("\nendstream\nendobj\n");
	double pw = 595.28, ph = 841.89, m = 14.17;   /* A4 with 5 mm around */
	if (w > h) { pw = 841.89; ph = 595.28; }
	double s = (pw - 2 * m) / w;
	if (h * s > ph - 2 * m) s = (ph - 2 * m) / h;
	addpage(image, pw, ph, (pw - w * s) / 2, (ph - h * s) / 2, w * s, h * s);
}

static void pdf(const char *from)
{
	/* the same drive: no second copy */
	if (link(from, outname) == 0) { printf("pdf 0\n"); return; }
	rewind(in);
	if (!(out = fopen(outname, "wb"))) fail("cannot write");
	for (size_t n; (n = fread(zbuf, 1, sizeof zbuf, in)) > 0;) put(zbuf, n);
	if (ferror(in)) fail("cannot read the document");
	if (fclose(out)) { out = NULL; unlink(outname); fail("cannot write (drive full?)"); }
	printf("pdf 0\n");
}

int main(int argc, char **argv)
{
	unsigned char m[8] = { 0 };
	const char *kind;
	void (*read_pages)(void);

	if (argc != 3) { fprintf(stderr, "Usage: print2pdf <in> <out.pdf>\n"); return 2; }
	outname = argv[2];
	if (!(in = fopen(argv[1], "rb"))) fail("cannot read the document");
	size_t n = fread(m, 1, 8, in);
	if (n >= 5 && !memcmp(m, "%PDF-", 5)) { pdf(argv[1]); return 0; }
	if (n >= 4 && !memcmp(m, "RaS2", 4)) { kind = "pwg"; read_pages = pwg; fseek(in, 4, SEEK_SET); }
	else if (n == 8 && !memcmp(m, "UNIRAST", 8)) { kind = "urf"; read_pages = urf; }
	else if (n >= 3 && !memcmp(m, "\377\330\377", 3)) { kind = "jpeg"; read_pages = jpeg; }
	else fail("this format is not supported");

	if (!(out = fopen(outname, "wb"))) fail("cannot write");
	put("%PDF-1.5\n%\342\343\317\323\n", 15);
	root = newobj(); tree = newobj();
	read_pages();
	if (!pages) fail("the document has no pages");
	begin(root); putf("<< /Type /Catalog /Pages %d 0 R >>\nendobj\n", tree);
	begin(tree); putf("<< /Type /Pages /Count %d /Kids [", pages);
	for (int i = 0; i < pages; i++) putf(" %d 0 R", pageobj[i]);
	putf(" ] >>\nendobj\n");
	int info = newobj();
	time_t now = time(NULL);
	char t[32];
	strftime(t, sizeof t, "%Y%m%d%H%M%SZ", gmtime(&now));
	begin(info); putf("<< /Producer (ShareOS) /CreationDate (D:%s) >>\nendobj\n", t);
	long long xref = pos;
	putf("xref\n0 %d\n0000000000 65535 f \n", nobjects + 1);
	for (int i = 1; i <= nobjects; i++) putf("%010lld 00000 n \n", objects[i]);
	putf("trailer\n<< /Size %d /Root %d 0 R /Info %d 0 R >>\nstartxref\n%lld\n%%%%EOF\n", nobjects + 1, root, info, xref);
	if (fclose(out)) { out = NULL; unlink(outname); fail("cannot write (drive full?)"); }
	printf("%s %d\n", kind, pages);
	return 0;
}

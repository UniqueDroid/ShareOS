/*
 * Host harness for tests/test-octeon-ndf.sh: the part of the OCTEON NAND
 * driver that builds and runs the programs of the controller, with the
 * registers replaced by a log. "ndf-body.c" is cut out of the kernel patch
 * by the test.
 */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef uint64_t u64;
typedef uint32_t u32;
typedef uint8_t u8;
typedef uint64_t dma_addr_t;

#define CVMX_ADD_IO_SEG(x) ((x) | 0x8000000000000000ull)
#define CVMX_MIO_NDF_DMA_CFG CVMX_ADD_IO_SEG(0x0001180000000168ull)
#define CVMX_MIO_NDF_DMA_INT CVMX_ADD_IO_SEG(0x0001180000000170ull)
#define CVMX_MIO_NDF_DMA_INT_EN CVMX_ADD_IO_SEG(0x0001180000000178ull)
#define A_CMD CVMX_ADD_IO_SEG(0x0001070001000000ull)
#define A_MISC CVMX_ADD_IO_SEG(0x0001070001000008ull)
#define A_DRBELL CVMX_ADD_IO_SEG(0x0001070001000030ull)
#define A_ST CVMX_ADD_IO_SEG(0x0001070001000038ull)

/* the buffer the "DMA engine" fills; its address stands in for the bus address */
static unsigned char dma_buf[8192];
#define DMA_BASE 0x10000000ull
static u64 dma_cfg;
static int stuck;	/* the read never finishes */
static int busy;	/* the controller never gets idle */

static u64 cvmx_read_csr(u64 a)
{
	if (a == A_MISC)
		return 1024ull << 7;	/* free bytes in the FIFO */
	if (a == CVMX_MIO_NDF_DMA_CFG)
		return dma_cfg;
	if (a == A_ST)
		return busy ? 0 : 1ull << 15;	/* idle */
	return 0;
}

/* the write barrier before a DMA write (SYNCW on OCTEON) */
#define wmb() printf("WMB\n")

static void cvmx_write_csr(u64 a, u64 v)
{
	static const unsigned char id[8] = { 0x20, 0xda, 0x10, 0x95, 0x44 };

	if (a == A_CMD) {
		printf("CMD 0x%016llx\n", (unsigned long long)v);
	} else if (a == CVMX_MIO_NDF_DMA_CFG) {
		/* enable, direction and size; the address is not logged */
		printf("DMA 0x%016llx %s\n", (unsigned long long)(v >> 36),
		       (v & 0xfffffffffull) == DMA_BASE ? "adr" : "0");
		dma_cfg = v;
	} else if (a == A_DRBELL) {
		printf("DRBELL 0x%016llx\n", (unsigned long long)v);
		if (dma_cfg >> 63 && !stuck) {
			u64 words = ((dma_cfg >> 36) & 0xfffff) + 1;

			memcpy(dma_buf, id, sizeof(id));
			dma_cfg = (dma_cfg & 0xfffffffffull) + words * 8;
		}
	} else if (a == A_MISC) {
		printf("MISC 0x%016llx\n", (unsigned long long)v);
	} else {
		printf("W 0x%016llx 0x%016llx\n", (unsigned long long)a,
		       (unsigned long long)v);
	}
}

#define BIT(n) (1UL << (n))
#define BIT_ULL(n) (1ULL << (n))
#define GENMASK_ULL(h, l) (((~0ULL) << (l)) & (~0ULL >> (63 - (h))))
#define FIELD_SHIFT(m) (__builtin_ffsll(m) - 1)
#define FIELD_GET(m, v) (((v) & (m)) >> FIELD_SHIFT(m))
#define FIELD_PREP(m, v) (((u64)(v) << FIELD_SHIFT(m)) & (m))
#define DIV_ROUND_UP(n, d) (((n) + (d) - 1) / (d))
#define max(a, b) ((a) > (b) ? (a) : (b))
#define round_up(x, y) ((((x) - 1) | ((y) - 1)) + 1)
#define WARN_ON(c) (c)
#define udelay(x) do { } while (0)
#define dev_err(dev, fmt, what, ...) printf("dev_err %s\n", what)
#define dev_warn(dev, ...) printf("dev_warn\n")
#define EBUSY 16
#define EROFS 30
#define EIO 5
#define ETIMEDOUT 110
#define ENOTSUPP 524
#define read_poll_timeout(op, val, cond, sleep, to, before, arg) \
	({ (val) = op(arg); (cond) ? 0 : -ETIMEDOUT; })
#define read_poll_timeout_atomic read_poll_timeout
#define READ_ONCE(x) (x)
#define module_param(name, type, perm)
#define MODULE_PARM_DESC(name, text)

static u64 octeon_get_io_clock_rate(void)
{
	return 600000000ull;	/* the CN5230 of the DNS-1200-05 */
}

struct device;
struct device_node;
struct nand_controller { int unused; };
struct nand_chip { void *priv; };
#define nand_get_controller_data(chip) ((chip)->priv)

enum nand_op_instr_type {
	NAND_OP_CMD_INSTR,
	NAND_OP_ADDR_INSTR,
	NAND_OP_DATA_IN_INSTR,
	NAND_OP_DATA_OUT_INSTR,
	NAND_OP_WAITRDY_INSTR,
};

struct nand_op_instr {
	enum nand_op_instr_type type;
	union {
		struct { u8 opcode; } cmd;
		struct { unsigned int naddrs; const u8 *addrs; } addr;
		struct {
			unsigned int len;
			union { void *in; const void *out; } buf;
		} data;
	} ctx;
};

struct nand_operation {
	unsigned int cs;
	const struct nand_op_instr *instrs;
	unsigned int ninstrs;
};

#define NAND_CMD_NONE (-1)
#define NAND_CMD_READ0 0x00
#define NAND_CMD_PAGEPROG 0x10
#define NAND_CMD_ERASE1 0x60
#define NAND_CMD_SEQIN 0x80
#define NAND_CMD_ERASE2 0xd0
#define NAND_CMD_RNDOUT 0x05
#define NAND_CMD_READSTART 0x30
#define NAND_CMD_STATUS 0x70
#define NAND_CMD_READID 0x90
#define NAND_CMD_RNDOUTSTART 0xe0
#define NAND_CMD_PARAM 0xec
#define NAND_CMD_RESET 0xff

#include "ndf-body.c"

#define CMD(o) { .type = NAND_OP_CMD_INSTR, .ctx.cmd.opcode = o }
#define ADDR(n, a) { .type = NAND_OP_ADDR_INSTR, .ctx.addr = { n, a } }
#define DIN(l) { .type = NAND_OP_DATA_IN_INSTR, .ctx.data = { .len = l, .buf.in = buf } }
#define DOUT(l) { .type = NAND_OP_DATA_OUT_INSTR, .ctx.data = { .len = l, .buf.out = buf } }
#define RDY() { .type = NAND_OP_WAITRDY_INSTR }

static struct octeon_ndf ndf;
static struct nand_chip chip = { &ndf };
static u8 buf[4096];

static void run(const char *name, const struct nand_op_instr *instrs,
		unsigned int n)
{
	struct nand_operation op = { 0, instrs, n };
	int check, ret;

	printf("== %s\n", name);
	check = octeon_ndf_exec_op(&chip, &op, true);
	ret = octeon_ndf_exec_op(&chip, &op, false);
	if (check || ret)
		printf("refused: check %d, run %d\n", check, ret);
}

#define RUN(name, x) run(name, x, sizeof(x) / sizeof(x[0]))

int main(void)
{
	static const u8 a0[] = { 0 }, a20[] = { 0x20 };
	static const u8 p0[] = { 0, 0, 0, 0, 0 };
	static const u8 p1[] = { 0, 0, 0xc3, 0xb2, 0x01 };
	static const u8 oob[] = { 0x00, 0x08, 0xc3, 0xb2, 0x01 };
	static const u8 row[] = { 0xc3, 0xb2, 0x01 };
	static const u8 row_rw[] = { 0x40, 0x2e, 0x01 };	/* 0x12e40 */
	static const u8 row_rw_end[] = { 0x00, 0x42, 0x01 };	/* 0x14200 */
	static const u8 p_rw[] = { 0, 0, 0xff, 0x41, 0x01 };	/* 0x141ff */
	static const u8 oob_rw[] = { 0x00, 0x08, 0xff, 0x41, 0x01 };
	struct nand_op_instr id[] = { CMD(0x90), ADDR(1, a0), DIN(8) };
	struct nand_op_instr id20[] = { CMD(0x90), ADDR(1, a20), DIN(4) };
	struct nand_op_instr st[] = { CMD(0x70), DIN(1) };
	struct nand_op_instr rst[] = { CMD(0xff), RDY() };
	struct nand_op_instr pg0[] = {
		CMD(0x00), ADDR(5, p0), CMD(0x30), RDY(), DIN(2112) };
	struct nand_op_instr pg1[] = {
		CMD(0x00), ADDR(5, p1), CMD(0x30), RDY(), DIN(2112) };
	struct nand_op_instr par[] = { CMD(0xec), ADDR(1, a0), RDY(), DIN(256) };
	struct nand_op_instr ob[] = {
		CMD(0x00), ADDR(5, oob), CMD(0x30), RDY(), DIN(64) };
	struct nand_op_instr dat[] = { DIN(256) };
	struct nand_op_instr erase[] = {
		CMD(0x60), ADDR(3, row), CMD(0xd0), RDY() };
	struct nand_op_instr prog[] = {
		CMD(0x80), ADDR(5, p1), DOUT(2112), CMD(0x10), RDY() };
	struct nand_op_instr erase_rw[] = {
		CMD(0x60), ADDR(3, row_rw), CMD(0xd0), RDY() };
	struct nand_op_instr erase_rw_end[] = {
		CMD(0x60), ADDR(3, row_rw_end), CMD(0xd0), RDY() };
	struct nand_op_instr prog_rw[] = {
		CMD(0x80), ADDR(5, p_rw), DOUT(2112), CMD(0x10), RDY() };
	struct nand_op_instr spare_rw[] = {
		CMD(0x80), ADDR(5, oob_rw), DOUT(64), CMD(0x10), RDY() };
	struct nand_op_instr noaddr[] = { CMD(0x10), RDY() };
	struct nand_op_instr feat[] = { CMD(0xef), ADDR(1, a0), DOUT(8), RDY() };
	struct nand_op_instr odd[] = {
		CMD(0x80), ADDR(5, p1), DOUT(2111), CMD(0x10), RDY() };
	struct nand_op_instr noend[] = { CMD(0x80), ADDR(5, p1), DOUT(2112), RDY() };
	struct nand_op_instr dout[] = { DOUT(64) };
	struct nand_op_instr spare[] = {
		CMD(0x80), ADDR(5, oob), DOUT(64), CMD(0x10), RDY() };
	struct nand_op_instr cache[] = { CMD(0x31), RDY(), DIN(2112) };
	struct nand_op_instr two[] = { CMD(0x00), DIN(8), DIN(8) };
	struct nand_op_instr big[] = { CMD(0x00), DIN(8200) };

	ndf.cs = 1;
	ndf.page_size = 2048;
	ndf.buf = dma_buf;
	ndf.buf_dma = DMA_BASE;
	octeon_ndf_set_timing(&ndf);
	printf("== init\n");
	octeon_ndf_hw_init();

	/* these seven are also what Cavium's cvmx-nand.c writes */
	RUN("readid", id);
	printf("id %02x %02x %02x %02x %02x\n", buf[0], buf[1], buf[2], buf[3],
	       buf[4]);
	RUN("readid20", id20);
	RUN("status", st);
	RUN("reset", rst);
	RUN("page 0", pg0);
	RUN("page 0x1b2c3", pg1);
	RUN("param", par);

	RUN("spare area of page 0x1b2c3", ob);
	RUN("data only", dat);

	/* nothing that changes the flash while "writes" is off */
	RUN("erase while writes is off", erase);
	RUN("program while writes is off", prog);

	/* the same with "writes": as cvmx_nand_block_erase() and _page_write() */
	writes = true;
	RUN("erase", erase);
	RUN("program", prog);
	RUN("program of the spare area", spare);
	RUN("program, data not in whole words", odd);
	RUN("program without PAGEPROG", noend);
	RUN("data out alone", dout);
	busy = 1;
	RUN("erase that never finishes", erase);
	busy = 0;
	writes = false;

	/* without "writes": only pages inside the range of the device tree
	 * (cfg2 of the DNS-1200-05: pages 0x12e00 to 0x141ff) */
	ndf.rw_first = 0x12e00;
	ndf.rw_end = 0x14200;
	memset(buf, 0xff, sizeof(buf));
	RUN("erase in the writable range", erase_rw);
	RUN("program in the writable range", prog_rw);
	RUN("spare area in the writable range", spare_rw);
	/* a bad-block marker: the first byte of the spare area */
	buf[0] = 0;
	RUN("bad-block marker in the writable range", spare_rw);
	buf[0] = 0xff;
	buf[2048] = 0;
	RUN("page with a bad-block marker in the writable range", prog_rw);
	buf[2048] = 0xff;
	RUN("erase of the first page behind the range", erase_rw_end);
	RUN("erase outside the range", erase);
	RUN("program outside the range", prog);
	RUN("program without an address", noaddr);
	ndf.rw_first = ndf.rw_end = 0;

	/* nothing the driver cannot do */
	RUN("set features", feat);
	RUN("cache read", cache);
	RUN("two reads", two);
	RUN("read longer than the buffer", big);

	/* a read that never ends leaves the controller empty again */
	stuck = 1;
	RUN("timeout", st);
	stuck = 0;
	dma_cfg = 0;
	RUN("status after the timeout", st);
	return 0;
}

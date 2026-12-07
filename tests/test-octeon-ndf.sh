#!/bin/sh
#
# DNS-1200-05: the driver for the NAND flash controller of the OCTEON CN52XX
# (kernel patch 0002 of board/dlink/octeon). Nothing emulates that
# controller, so this checks what can be checked on the host: the words the
# driver puts into the command FIFO for the operations of the NAND core, that
# it refuses to program or erase while its parameter "writes" is off, and
# that it refuses every command it does not know.
#
# The expected words for READ ID, READ STATUS, RESET, READ PARAMETER PAGE and
# the page reads are those of Cavium's cvmx-nand.c (OCTEON SDK, ONFI mode 0,
# 600 MHz, chip select 1), taken from a run of that code. Erase and page
# program use the same CLE, ALE and wait words; their order and the WR word
# (data bytes, tWP, tWH) follow cvmx_nand_block_erase() and
# cvmx_nand_page_write(), checked one by one below.
#
#   tests/test-octeon-ndf.sh
#
TOP=$(cd "$(dirname "$0")/.." && pwd)
PATCH=$(ls "$TOP"/board/dlink/octeon/patches/linux/*OCTEON-NAND*.patch)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
check() { if eval "$2"; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL  $1"; fi; }

# the driver out of the patch, then its part between the registers and the
# glue to the NAND core
sed -n '/^+++ b\/drivers\/mtd\/nand\/raw\/octeon_ndf.c/,$p' "$PATCH" | sed -n 's/^+//p' | sed 1d > "$W/octeon_ndf.c"
sed -n '/^\/\* Registers of the controller/,/^static int octeon_ndf_attach_chip/p' "$W/octeon_ndf.c" | sed '$d' > "$W/ndf-body.c"
check "the driver is in the patch" "[ \"\$(wc -l < '$W/ndf-body.c')\" -gt 200 ]"

cc -O1 -Wall -Wextra -Werror -Wno-unused-function -Wno-unused-parameter -Wno-unused-but-set-variable \
	-I"$W" -o "$W/harness" "$TOP/tests/octeon-ndf/harness.c" || { echo "FAIL  build"; exit 1; }
"$W/harness" > "$W/out" || { echo "FAIL  run"; exit 1; }

check "command words as expected (diff below)" "diff -u '$TOP/tests/octeon-ndf/words.expected' '$W/out'"
section() { sed -n "/^== $1\$/,/^== /p" "$W/out" | sed '1d;/^== /d'; }
for op in 'program' 'program of the spare area' 'program in the writable range' 'spare area in the writable range'; do
	check "$op: the write barrier comes before the first word (the DMA engine must see the new data)" \
		"[ \"\$(section '$op' | head -1)\" = WMB ]"
done
check "reads, erases and status: no write barrier" \
	"! section 'page 0' | grep -q WMB && ! section 'erase' | grep -q WMB && ! section status | grep -q WMB"
check "READ ID returns the bytes the DMA engine delivered" "section readid | grep -q '^id 20 da 10 95 44\$'"
check "a page read is one program: 18 words, one doorbell" \
	"[ \"\$(section 'page 0' | grep -c '^CMD')\" = 18 ] && [ \"\$(section 'page 0' | grep -c '^DRBELL')\" = 1 ]"
check "page and spare area are read in one piece (2112 bytes)" "section 'page 0' | grep -q '^DMA 0x0000000008000107 adr\$'"
for op in 'erase while writes is off' 'program while writes is off'; do
	check "$op: refused (EROFS), no word reaches the controller" \
		"section '$op' | grep -q '^refused: check -30, run -30\$' && ! section '$op' | grep -q '^CMD\\|^DRBELL\\|^DMA'"
done
check "without writes, inside the range of the device tree: erase and program run (cfg2)" \
	"section 'erase in the writable range' | grep -qx 'CMD 0x00012e400a8c0305' && section 'erase in the writable range' | grep -q '^DRBELL' && ! section 'erase in the writable range' | grep -q refused && section 'program in the writable range' | grep -qx 'CMD 0x41ff00000a8c0505' && ! section 'program in the writable range' | grep -q refused"
check "without writes, inside the range: the spare area without a marker is programmed" \
	"section 'spare area in the writable range' | grep -qx 'CMD 0x41ff08000a8c0505' && ! section 'spare area in the writable range' | grep -q refused"
for op in 'bad-block marker in the writable range' 'page with a bad-block marker in the writable range'; do
	check "without writes, $op: refused (EROFS), no word reaches the controller" \
		"section '$op' | grep -q '^refused: check -30, run -30\$' && ! section '$op' | grep -q '^CMD\\|^DRBELL\\|^DMA'"
done
for op in 'erase of the first page behind the range' 'erase outside the range' 'program outside the range' 'program without an address'; do
	check "without writes, $op: refused (EROFS), no word reaches the controller" \
		"section '$op' | grep -q '^refused: check -30, run -30\$' && ! section '$op' | grep -q '^CMD\\|^DRBELL\\|^DMA'"
done
check "the range comes from the device tree, in whole blocks" \
	"grep -q 'shareos,always-writable = <0x9700000 0x0a00000>;' $PATCH && grep -q 'of_property_read_u32_array(ndf->np,' $PATCH"
check "erase: ERASE1, three row cycles, ERASE2, wait until ready, one doorbell" \
	"section erase | grep -qx 'CMD 0x0000000000c86004' && section erase | grep -qx 'CMD 0x0001b2c30a8c0305' && section erase | grep -qx 'CMD 0x0000000000c8d004' && section erase | grep -qx 'CMD 0x0000000000000212' && [ \"\$(section erase | grep -c '^DRBELL')\" = 1 ] && ! section erase | grep -q '^DMA\\|refused'"
check "program: SEQIN, five address cycles, WR of 2112 bytes (tWP 1, tWH 2), PAGEPROG, wait" \
	"section program | grep -qx 'CMD 0x0000000000c88004' && section program | grep -qx 'CMD 0xb2c300000a8c0505' && section program | grep -qx 'CMD 0x0000000011008408' && section program | grep -qx 'CMD 0x0000000000c81004' && section program | grep -qx 'CMD 0x0000000000000212'"
check "program: the DMA engine reads page and spare area from memory (RW set)" \
	"section program | grep -qx 'DMA 0x000000000c000107 adr' && [ \"\$(section program | grep -n '^DMA' | cut -d: -f1)\" -lt \"\$(section program | grep -n '0x0000000011008408' | cut -d: -f1)\" ]"
check "program of the spare area: 64 bytes at column 2048" \
	"section 'program of the spare area' | grep -qx 'CMD 0xb2c308000a8c0505' && section 'program of the spare area' | grep -qx 'CMD 0x0000000011000408' && section 'program of the spare area' | grep -qx 'DMA 0x000000000c000007 adr'"
for op in 'program, data not in whole words' 'program without PAGEPROG' 'data out alone' 'set features' 'cache read' 'two reads' 'read longer than the buffer'; do
	check "$op: refused, no word reaches the controller" \
		"section '$op' | grep -q '^refused: check -524, run -524\$' && ! section '$op' | grep -q '^CMD\\|^DRBELL\\|^DMA'"
done
check "a read that never ends: error, FIFO reset, DMA off" \
	"section timeout | grep -q '^dev_err read timed out\$' && section timeout | grep -q '^MISC 0x0000000000020005\$' && section timeout | grep -q '^DMA 0x0000000000000000 0\$' && section timeout | grep -q '^refused: check 0, run -110\$'"
check "an erase that does not finish: error, FIFO reset" \
	"section 'erase that never finishes' | grep -q '^dev_err program or erase timed out\$' && section 'erase that never finishes' | grep -q '^refused: check 0, run -110\$'"
check "the next program runs after that" "[ \"\$(section 'status after the timeout' | grep -c '^CMD')\" = 15 ] && ! section 'status after the timeout' | grep -q refused"
# eight commands that only read, four that program or erase, nothing else
check "only read commands are accepted without \"writes\"" \
	"[ \"\$(sed -n '/^static bool octeon_ndf_opcode_ok/,/^}/p' '$W/octeon_ndf.c' | grep -c 'case NAND_CMD_')\" = 8 ] && ! sed -n '/^static bool octeon_ndf_opcode_ok/,/^}/p' '$W/octeon_ndf.c' | grep -q 'ERASE\\|SEQIN\\|PAGEPROG\\|SET_FEATURES\\|RNDIN'"
check "programs and erases only with \"writes\": SEQIN, PAGEPROG, ERASE1, ERASE2" \
	"[ \"\$(sed -n '/^static bool octeon_ndf_opcode_changes/,/^}/p' '$W/octeon_ndf.c' | grep -c 'case NAND_CMD_')\" = 4 ] && sed -n '/^static int octeon_ndf_check_op/,/^}/p' '$W/octeon_ndf.c' | grep -q 'if (!READ_ONCE(writes))'"
check "\"writes\" is off when the module is loaded" "grep -qx 'static bool writes;' '$W/octeon_ndf.c' && grep -qx 'module_param(writes, bool, 0644);' '$W/octeon_ndf.c'"
check "page and spare area are programmed in one piece" "grep -q 'chip->ecc.write_page_raw = nand_monolithic_write_page_raw;' '$W/octeon_ndf.c'"
# it has read the flash of the box correctly (1 Dec 2026): mdev's coldplug may
# load it through its alias
check "loaded at boot: module alias for the device tree node" "grep -q '^MODULE_DEVICE_TABLE(of, octeon_ndf_of_match);' '$W/octeon_ndf.c'"
# without high resolution timers a sleep is a whole tick: 10 ms per page
check "waits for a program without sleeping first" "sed -n '/^static int octeon_ndf_wait/,/^}/p' '$W/octeon_ndf.c' | grep -q read_poll_timeout_atomic && [ \"\$(grep -c 'read_poll_timeout' '$W/octeon_ndf.c')\" = 2 ]"
# never written: the bootloader, D-Link's settings and logs
check "u-boot, cfg1 and other are read-only in the device tree, nothing else" \
	"[ \"\$(grep -c '^+[[:space:]]*label = ' '$PATCH')\" = 9 ] && [ \"\$(grep -c '^+[[:space:]]*read-only;' '$PATCH')\" = 3 ] && [ \"\$(grep -A2 '^+[[:space:]]*label = \"\\(u-boot\\|cfg1\\|other\\)\"' '$PATCH' | grep -c 'read-only')\" = 3 ]"

echo "test-octeon-ndf: $pass passed, $fail failed"
[ "$fail" = 0 ]

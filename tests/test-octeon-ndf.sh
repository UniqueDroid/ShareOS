#!/bin/sh
#
# DNS-1200-05: the read-only driver for the NAND flash controller of the
# OCTEON CN52XX (kernel patch 0002 of board/dlink/octeon). Nothing emulates
# that controller, so this checks what can be checked on the host: the words
# the driver puts into the command FIFO for the operations of the NAND core,
# and that it refuses everything that would change the flash.
#
# The expected words for READ ID, READ STATUS, RESET, READ PARAMETER PAGE and
# the page reads are those of Cavium's cvmx-nand.c (OCTEON SDK, ONFI mode 0,
# 600 MHz, chip select 1), taken from a run of that code.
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
check "READ ID returns the bytes the DMA engine delivered" "section readid | grep -q '^id 20 da 10 95 44\$'"
check "a page read is one program: 18 words, one doorbell" \
	"[ \"\$(section 'page 0' | grep -c '^CMD')\" = 18 ] && [ \"\$(section 'page 0' | grep -c '^DRBELL')\" = 1 ]"
check "page and spare area are read in one piece (2112 bytes)" "section 'page 0' | grep -q '^DMA 0x0000000008000107 adr\$'"
for op in erase program 'set features' 'cache read' 'two reads' 'read longer than the buffer'; do
	check "$op: refused, no word reaches the controller" \
		"section '$op' | grep -q '^refused: check -524, run -524\$' && ! section '$op' | grep -q '^CMD\\|^DRBELL\\|^DMA'"
done
check "a read that never ends: error, FIFO reset, DMA off" \
	"section timeout | grep -q '^dev_err read timed out\$' && section timeout | grep -q '^MISC 0x0000000000020005\$' && section timeout | grep -q '^DMA 0x0000000000000000 0\$' && section timeout | grep -q '^refused: check 0, run -110\$'"
check "the next program runs after that" "[ \"\$(section 'status after the timeout' | grep -c '^CMD')\" = 15 ] && ! section 'status after the timeout' | grep -q refused"
# no opcode of a write or erase command anywhere in the list the driver accepts
check "only read commands are accepted" \
	"[ \"\$(sed -n '/^static bool octeon_ndf_opcode_ok/,/^}/p' '$W/octeon_ndf.c' | grep -c 'case NAND_CMD_')\" = 8 ] && ! sed -n '/^static bool octeon_ndf_opcode_ok/,/^}/p' '$W/octeon_ndf.c' | grep -q 'ERASE\\|SEQIN\\|PAGEPROG\\|SET_FEATURES\\|RNDIN'"
check "the MTD device is registered without MTD_WRITEABLE" "grep -q 'mtd->flags &= ~MTD_WRITEABLE;' '$W/octeon_ndf.c'"
# it has read the flash of the box correctly (1 Dec 2026): mdev's coldplug may
# load it through its alias
check "loaded at boot: module alias for the device tree node" "grep -q '^MODULE_DEVICE_TABLE(of, octeon_ndf_of_match);' '$W/octeon_ndf.c'"
# without high resolution timers a sleep is a whole tick: 10 ms per page
check "waits for a program without sleeping first" "sed -n '/^static int octeon_ndf_wait/,/^}/p' '$W/octeon_ndf.c' | grep -q read_poll_timeout_atomic && [ \"\$(grep -c 'read_poll_timeout' '$W/octeon_ndf.c')\" = 2 ]"
check "every partition in the device tree is read-only" \
	"[ \"\$(grep -c '^+[[:space:]]*label = ' '$PATCH')\" = 9 ] && [ \"\$(grep -c '^+[[:space:]]*read-only;' '$PATCH')\" = 9 ]"

echo "test-octeon-ndf: $pass passed, $fail failed"
[ "$fail" = 0 ]

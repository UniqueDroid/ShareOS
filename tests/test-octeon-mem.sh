#!/bin/sh
#
# DNS-1200-05: how the kernel reads "mem=" from Cavium's bootloader (kernel
# patch 0003 of board/dlink/octeon). The fixed boot command of the box ends
# in "mem=1024" and means megabytes, like the kernels of the OCTEON SDK read
# it; mainline's memparse() alone would give the box 1024 bytes of memory.
# This builds octeon_parse_mem() out of the patch with memparse() as in
# lib/cmdline.c and checks the numbers.
#
#   tests/test-octeon-mem.sh
#
TOP=$(cd "$(dirname "$0")/.." && pwd)
PATCH=$(ls "$TOP"/board/dlink/octeon/patches/linux/*plain-mem*.patch)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
check() { if eval "$2"; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL  $1"; fi; }

sed -n '/^+static u64 __init octeon_parse_mem/,/^+}/p' "$PATCH" | sed 's/^+//' > "$W/fn.c"
check "the function is in the patch" "grep -q 'memparse(s, end)' '$W/fn.c'"
check "the patch uses it for the bootloader's arguments" \
	"grep -q '^+.*max_memory = octeon_parse_mem(arg + 4, &p);' '$PATCH'"
check "the built-in command line keeps memparse()" \
	"! grep -q '^-.*arcs_cmdline, \"mem=\"' '$PATCH'"

cat > "$W/t.c" <<'C'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef unsigned long long u64;
#define __init
#define SZ_1M 0x00100000
static u64 simple_strtoull(const char *s, char **end, unsigned int base)
{
	return strtoull(s, end, base);
}
/* lib/cmdline.c */
static u64 memparse(const char *ptr, char **retptr)
{
	char *endptr;
	u64 ret = simple_strtoull(ptr, &endptr, 0);

	switch (*endptr) {
	case 'E': case 'e': ret <<= 10; /* fall through */
	case 'P': case 'p': ret <<= 10; /* fall through */
	case 'T': case 't': ret <<= 10; /* fall through */
	case 'G': case 'g': ret <<= 10; /* fall through */
	case 'M': case 'm': ret <<= 10; /* fall through */
	case 'K': case 'k': ret <<= 10; endptr++; /* fall through */
	default: break;
	}
	if (retptr)
		*retptr = endptr;
	return ret;
}
#include "fn.c"
int main(int argc, char **argv)
{
	for (int i = 1; i < argc; i++) {
		char *p;
		u64 v = octeon_parse_mem(argv[i], &p);

		printf("%s %llu %s\n", argv[i], v, *p ? p : "-");
	}
	return 0;
}
C
cc -std=c99 -Wall -Wextra -Werror -o "$W/t" "$W/t.c" || { echo "FAIL  build"; exit 1; }
r() { "$W/t" "$1" | cut -d' ' -f2-; }

check "mem=1024 of the box: 1024 MiB" "[ \"\$(r 1024)\" = '1073741824 -' ]"
check "mem=512: 512 MiB" "[ \"\$(r 512)\" = '536870912 -' ]"
check "mem=1024M: unchanged" "[ \"\$(r 1024M)\" = '1073741824 -' ]"
check "mem=1G: unchanged" "[ \"\$(r 1G)\" = '1073741824 -' ]"
check "mem=64k: 64 KiB, as before (a suffix is never megabytes)" "[ \"\$(r 64k)\" = '65536 -' ]"
check "mem=1073741824: bytes, as before" "[ \"\$(r 1073741824)\" = '1073741824 -' ]"
check "mem=1048576 (1 MiB): bytes, as before" "[ \"\$(r 1048576)\" = '1048576 -' ]"
check "mem=0: 0 (the caller makes that \"all memory\")" "[ \"\$(r 0)\" = '0 -' ]"
check "mem=0x400: 1024 MiB" "[ \"\$(r 0x400)\" = '1073741824 -' ]"
check "mem=0x1e (hex digit e, no suffix): 30 MiB" "[ \"\$(r 0x1e)\" = '31457280 -' ]"
check "mem=1024@16M: 1024 MiB, stops at the @" "[ \"\$(r 1024@16M)\" = '1073741824 @16M' ]"

echo "test-octeon-mem: $pass passed, $fail failed"
[ "$fail" = 0 ]

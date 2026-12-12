#!/bin/bash
#
# Builds sosload.img, the serial loader of dns323-ramboot.py:
#   board/dlink/dns323/ramboot/build-sosload.sh [outdir]
# Needs arm-linux-gnueabi binutils and mkimage. SOURCE_DATE_EPOCH (if set)
# fixes the time stamp in the image header.
#
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); OUT=$(mkdir -p "${1:-.}" && cd "${1:-.}" && pwd)
X=${CROSS_COMPILE:-arm-linux-gnueabi-}
"${X}as" -o "$OUT/sosload.o" "$HERE/sosload.S"
"${X}ld" -Ttext=0x03c00000 -o "$OUT/sosload.elf" "$OUT/sosload.o"
"${X}objcopy" -O binary "$OUT/sosload.elf" "$OUT/sosload.bin"
# a "kernel" image: this U-Boot refuses standalone images; it calls the
# kernel entry like a function, so the loader can return to the prompt
mkimage -A arm -O linux -T kernel -C none -a 0x03c00000 -e 0x03c00000 \
	-n sosload -d "$OUT/sosload.bin" "$OUT/sosload.img" >/dev/null
echo "$OUT/sosload.img: $(stat -c %s "$OUT/sosload.img") bytes"

#!/bin/bash
#
# ShareOS post-image (Cavium OCTEON boxes: D-Link DNS-1200-05): the files the
# box's U-Boot 1.1.1 (Cavium SDK) can start, laid out like D-Link's firmware.
#
#   ….uImage            the kernel (ELF file with the small initramfs that
#                       mounts the system) in the wrapper D-Link's own start
#                       uses (type kernel, mips64, uncompressed): "bootoctlinux
#                       <address>" checks that header before it reads the ELF
#   ….elf               the same ELF file without the wrapper
#   ….squashfs          the system, for a bank's raw partition (app1/app2)
#   ….uRamdisk          an empty initramfs in the ramdisk wrapper: bootoctlinux
#                       insists on one at rd_start (D-Link's start passes it)
#   ….bin               kernel, ramdisk and system in one firmware file for
#                       the box's own web interface (Management -> Firmware
#                       Upgrade), laid out like D-Link's (mk-fwbin.py): written
#                       to the bank that is not running, started once from
#                       there – without boot loader and microcontroller firmware
#   ….app1.img          for a test from the console: the squashfs (padded to
#                       whole erase blocks) and the uImage behind it, written
#                       to app1 in one go; ….app1.txt has the values
#                       for U-Boot (nand read, crc32)
#   ….sysupgrade.tar    the update from ShareOS itself (shareos-update): the
#                       kernel partition of a bank as JFFS2 and the system
#                       (mk-sysupgrade.sh)
#
# D-Link's own start loads the uImage from the JFFS2 of a bank to 0x20000000
# and uRamdisk to 0x20e00000: the uImage must not be larger than 14 MiB.
# U-Boot unpacks the ELF segments to 0x1100000.
#
# A model with status "devtest" is being added (BOARD_DEVTEST=1 in board.sh,
# root keeps the password "shareos"): its files are named
# ShareOS-<version>-<name>-devtest.* and are never part of a release. A
# "release" model's files go into the release: .bin (first installation
# through D-Link's web interface) and .sysupgrade.tar (updates).
#
set -euo pipefail

BOARD_DIR="$(dirname "$0")"
TOP_DIR="$(cd "$BOARD_DIR/../../.." && pwd)"
B="$BINARIES_DIR"
MKIMAGE="$HOST_DIR/bin/mkimage"

VERSION="$("$TOP_DIR/scripts/version.sh")"
# uRamdisk follows at 0x20e00000 in D-Link's start
UIMAGE_MAX=$((0xe00000))
# a bank's raw partition (app1/app2)
APP_MAX=$((80 * 1024 * 1024))
ERASE_BLOCK=$((128 * 1024))
APP1_FLASH=$((0x2900000))

#   firmware name        status
MODELS="
DNS-1200-05-rev-Ax   release
"

[ -s "$B/vmlinux" ] || { echo "post-image: vmlinux missing"; exit 1; }
[ -s "$B/rootfs.squashfs" ] || { echo "post-image: rootfs.squashfs missing"; exit 1; }
STRIP=$(ls "$HOST_DIR"/bin/*-linux-*-strip 2>/dev/null | head -1)
[ -x "$STRIP" ] || { echo "post-image: no strip of the toolchain in $HOST_DIR/bin"; exit 1; }

# without symbols and debug sections: U-Boot only needs the program headers
cp "$B/vmlinux" "$B/vmlinux.stripped"
"$STRIP" --strip-all "$B/vmlinux.stripped"

desc=$(file -b "$B/vmlinux.stripped")
case "$desc" in
	"ELF 64-bit MSB executable, MIPS"*) ;;
	*) echo "post-image: vmlinux is not a 64-bit big-endian MIPS executable: $desc"; exit 1 ;;
esac

[ "$(head -c 4 "$B/rootfs.squashfs")" = hsqs ] || { echo "post-image: rootfs.squashfs is not a squashfs"; exit 1; }
sq=$(stat -c %s "$B/rootfs.squashfs")

# an empty cpio archive (xz, the only compression of this kernel) as a ramdisk
: | cpio -o -H newc 2>/dev/null | xz --check=crc32 > "$B/empty.cpio.xz"

rm -f "$B"/ShareOS-*
echo "$MODELS" | while read -r name status; do
	[ -n "$name" ] || continue
	suffix=
	[ "$status" = devtest ] && suffix=-devtest
	out="$B/ShareOS-$VERSION-$name$suffix"
	cp "$B/vmlinux.stripped" "$out.elf"
	# load and entry address 0 like D-Link's uImage: U-Boot takes both from the ELF file
	"$MKIMAGE" -A mips64 -O linux -T kernel -C none -a 0 -e 0 \
		-n "ShareOS $VERSION" -d "$B/vmlinux.stripped" "$out.uImage" >/dev/null
	"$MKIMAGE" -A mips64 -O linux -T ramdisk -C none -a 0 -e 0 \
		-n "ShareOS empty" -d "$B/empty.cpio.xz" "$out.uRamdisk" >/dev/null
	cp "$B/rootfs.squashfs" "$out.squashfs"

	ui=$(stat -c %s "$out.uImage")
	if [ "$ui" -gt "$UIMAGE_MAX" ]; then
		echo "post-image: the kernel (uImage) has $ui bytes, more than the $UIMAGE_MAX of D-Link's start"
		exit 1
	fi
	python3 "$BOARD_DIR/mk-fwbin.py" --kernel "$out.uImage" --ramdisk "$out.uRamdisk" \
		--system "$out.squashfs" --version "$VERSION" --out "$out.bin"

	# console test: squashfs, then the uImage at the next erase block
	koff=$(( (sq + ERASE_BLOCK - 1) / ERASE_BLOCK * ERASE_BLOCK ))
	if [ $((koff + ui)) -gt "$APP_MAX" ]; then
		echo "post-image: system ($sq bytes) and kernel ($ui bytes) do not fit app1 ($APP_MAX bytes)"
		exit 1
	fi
	cp "$B/rootfs.squashfs" "$out.app1.img"
	truncate -s "$koff" "$out.app1.img"
	cat "$out.uImage" >> "$out.app1.img"
	read_len=$(( (ui + ERASE_BLOCK - 1) / ERASE_BLOCK * ERASE_BLOCK ))
	crc=$(python3 -c 'import sys,zlib; print("%08x" % (zlib.crc32(open(sys.argv[1],"rb").read()) & 0xffffffff))' "$out.uImage")
	cat > "$out.app1.txt" <<EOF
ShareOS $VERSION – test from the console (app1)
system   (squashfs): offset 0 in app1, $sq bytes
kernel   (uImage):   offset $(printf '0x%x' "$koff") in app1, $ui bytes
U-Boot:  nand read 0x20000000 $(printf '0x%x' $((APP1_FLASH + koff))) $(printf '0x%x' "$read_len")
         crc32 0x20000000 $(printf '0x%x' "$ui")   -> $crc
EOF

	MKFS_JFFS2="$HOST_DIR/sbin/mkfs.jffs2" "$BOARD_DIR/mk-sysupgrade.sh" "$out.uImage" "$out.uRamdisk" \
		"$B/rootfs.squashfs" "$TARGET_DIR/etc/shareos-release" "$name" "$out.sysupgrade.tar"

	for f in "$out.bin" "$out.sysupgrade.tar" "$out.elf" "$out.uImage" "$out.uRamdisk" "$out.squashfs" "$out.app1.img" "$out.app1.txt"; do
		(cd "$B" && sha256sum "$(basename "$f")" > "$(basename "$f").sha256")
	done
	echo "post-image: $(basename "$out"): uImage $ui bytes (max $UIMAGE_MAX), squashfs $sq bytes"
	cat "$out.app1.txt"
done
rm -f "$B/vmlinux.stripped" "$B/empty.cpio.xz"

#!/bin/bash
#
# The update bundle of the DNS-1200-05 for shareos-update (an update from
# ShareOS itself, which writes the bank that is not running):
#
#   kernel.jffs2     the kernel partition of a bank (kernel1-initrd1 or
#                    kernel2-initrd2) as D-Link's boot loader reads it: a JFFS2
#                    file system (big endian, 128 KiB erase blocks) with the
#                    files uImage and uRamdisk, uncompressed, without
#                    cleanmarkers (NAND keeps them in the spare area). The
#                    updater erases the whole partition first, so no node of
#                    an earlier kernel is left beside it.
#   rootfs.squashfs  the system, for the raw partition of the bank (app1/app2)
#   shareos-release  version and SHAREOS_FWNAME of the bundle
#   SHA256SUMS       of the three
#
#   mk-sysupgrade.sh <uImage> <uRamdisk> <squashfs> <shareos-release> <fwname> <out.tar>
#
# MKFS_JFFS2: the mkfs.jffs2 to use (the build's host tool; default: from PATH)
#
set -euo pipefail
[ $# = 6 ] || { echo "usage: mk-sysupgrade.sh <uImage> <uRamdisk> <squashfs> <shareos-release> <fwname> <out.tar>" >&2; exit 2; }
UIMAGE=$1 URAMDISK=$2 SQUASHFS=$3 RELEASE=$4 FWNAME=$5 OUT=$6
MKFS=${MKFS_JFFS2:-mkfs.jffs2}
# a bank's kernel partition (30 MiB)
KERNEL_PART=$((0x1e00000))

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir "$T/k" "$T/b"
cp "$UIMAGE" "$T/k/uImage"
cp "$URAMDISK" "$T/k/uRamdisk"
"$MKFS" --big-endian --eraseblock=0x20000 --no-cleanmarkers --compression-mode=none \
	--root="$T/k" --output="$T/b/kernel.jffs2"
size=$(stat -c %s "$T/b/kernel.jffs2")
[ "$size" -le "$KERNEL_PART" ] || { echo "mk-sysupgrade: kernel.jffs2 has $size bytes, a bank's kernel partition $KERNEL_PART" >&2; exit 1; }
cp "$SQUASHFS" "$T/b/rootfs.squashfs"
sed "s/^SHAREOS_FWNAME=.*/SHAREOS_FWNAME=\"$FWNAME\"/" "$RELEASE" > "$T/b/shareos-release"
grep -q "^SHAREOS_FWNAME=\"$FWNAME\"\$" "$T/b/shareos-release" || echo "SHAREOS_FWNAME=\"$FWNAME\"" >> "$T/b/shareos-release"
(cd "$T/b" && sha256sum kernel.jffs2 rootfs.squashfs > SHA256SUMS \
	&& rm -f "$OUT" && tar -cf "$OUT" kernel.jffs2 rootfs.squashfs shareos-release SHA256SUMS)
echo "mk-sysupgrade: $(basename "$OUT"): kernel.jffs2 $size bytes"

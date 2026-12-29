#!/bin/bash
#
# Builds ShareOS Lite for the D-Link DNS-323 from a finished DNS-320L build:
# the userland is the same (ARMv5, musl), only kernel and start system differ.
#
#   board/dlink/dns323/build.sh <linux-source-dir> <ShareOS-…-DNS-320L-rev-Ax.sysupgrade.tar> [outdir]
#
#   <linux-source-dir>  kernel source of the version the firmware uses
#                       (BR2_LINUX_KERNEL_CUSTOM_VERSION_VALUE; in a Buildroot
#                       tree: output/dns320l/build/linux-<version>). The patches
#                       in linux-patches/ are applied to it.
#   <…sysupgrade.tar>   its rootfs.squashfs becomes the system, its start
#                       system gives the programs of ours
#
# Needs an ARM cross compiler (CROSS_COMPILE, default arm-linux-gnueabi-),
# mkimage (u-boot-tools), cpio, xz, depmod (kmod), patch, unsquashfs and
# mksquashfs (squashfs-tools), gcc (for dns323-fw).
#
# Result in <outdir> (default out-dns323):
#   ShareOS-<version>-DNS-323-Lite.bin             kernel + start system, for the
#                                                  flash (D-Link/Alt-F web interface)
#   ShareOS-<version>-DNS-323-Lite.sysupgrade.tar  the same plus the system
#                                                  (updates, USB stick)
#   uImage, urootfs                                for board/dlink/dns323/ramboot
#
# LITE_VERSION=<version>  another version than the DNS-320L bundle has (test
#            builds between releases; with OVERLAY=1)
# OVERLAY=1  put this tree's version of the files in SYSFILES into the system
#            (a build between releases: the DNS-320L system of a release does
#            not know the DNS-323 yet). Needs root or fakeroot.
# DEBUG=1    adds debug.fragment (early messages on the serial console)
#
set -euo pipefail
KSRC=$(cd "$1" && pwd); SU=$(readlink -f "$2"); OUT=$(mkdir -p "${3:-out-dns323}" && cd "${3:-out-dns323}" && pwd)
BOARD=$(cd "$(dirname "$0")" && pwd); TOP=$(cd "$BOARD/../../.." && pwd)
export ARCH=arm CROSS_COMPILE=${CROSS_COMPILE:-arm-linux-gnueabi-}
KO=$OUT/kbuild; T=$OUT/tmp; rm -rf "$T"; mkdir -p "$KO" "$T"
FWNAME=DNS-323-Lite

# limits of the stock U-Boot of the DNS-323 = its flash partitions
KERNEL_MAX=1572864
START_REV=$(sed -n 's/^rev=\([0-9][0-9]*\)$/\1/p' "$BOARD/START_REV")
[ -n "$START_REV" ] || { echo "build: no revision in $BOARD/START_REV"; exit 1; }
INITRD_MAX=6488064

# files of the system that know ShareOS Lite (OVERLAY=1)
OV=board/dlink/dns320l/rootfs-overlay
SYSFILES="
$OV/usr/lib/shareos/board.sh:usr/lib/shareos/board.sh
$OV/usr/sbin/shareos-board:usr/sbin/shareos-board
$OV/usr/sbin/shareos-lite:usr/sbin/shareos-lite
$OV/etc/init.d/S21lite:etc/init.d/S21lite
$OV/etc/init.d/S97lite:etc/init.d/S97lite
src/shareos-core/usr/sbin/shareos-storage:usr/sbin/shareos-storage
src/shareos-core/usr/sbin/shareos-update:usr/sbin/shareos-update
src/shareos-core/usr/sbin/shareos-usb:usr/sbin/shareos-usb
src/shareos-core/usr/sbin/shareos-flash-bin:usr/sbin/shareos-flash-bin
src/shareos-core/usr/share/rpcd/acl.d/shareos.json:usr/share/rpcd/acl.d/shareos.json
src/shareos-core/www/app.js:www/app.js
src/shareos-core/usr/share/rpcd/ucode/shareos.uc:usr/share/rpcd/ucode/shareos.uc
src/shareos-core/usr/share/shareos/texts.uc:usr/share/shareos/texts.uc
src/shareos-core/usr/share/shareos/texts.json:usr/share/shareos/texts.json
src/shareos-core/usr/lib/shareos/err.sh:usr/lib/shareos/err.sh
src/shareos-core/usr/sbin/shareos-text:usr/sbin/shareos-text
src/shareos-core/usr/sbin/shareos-notify:usr/sbin/shareos-notify
"
# (the plugin and the tools import texts.uc – the texts of the box, with the
# errors of shareos-storage and shareos-usb; a system older than 0.4.0-beta.7
# does not have it)

# the start system is unpacked and packed again with its device nodes
[ "$(id -u)" = 0 ] || { echo "build: run as root (sudo) – the start system has device nodes (/dev/console)"; exit 1; }
for t in "${CROSS_COMPILE}gcc" mkimage cpio xz depmod patch unsquashfs mksquashfs gcc; do
	command -v "$t" >/dev/null || { echo "build: $t missing"; exit 1; }
done

# 0. kernel patches (skipped when already applied)
for p in "$BOARD"/linux-patches/*.patch; do
	if patch -p1 -R -s -f --dry-run -d "$KSRC" <"$p" >/dev/null 2>&1; then continue; fi
	patch -p1 -s -f -d "$KSRC" <"$p"
done

# 1. kernel: orion5x_defconfig + fragment, zImage and modules
make -s -C "$KSRC" O="$KO" orion5x_defconfig
cp "$BOARD/ksyms-keep" "$KO/ksyms-keep"
FRAGS="$BOARD/linux.fragment"; [ "${DEBUG:-0}" = 1 ] && FRAGS="$FRAGS $BOARD/debug.fragment"
# shellcheck disable=SC2086
"$KSRC/scripts/kconfig/merge_config.sh" -m -O "$KO" "$KO/.config" $FRAGS >/dev/null
make -s -C "$KSRC" O="$KO" olddefconfig
make -s -C "$KSRC" O="$KO" -j"$(nproc)" zImage modules
KVER=$(make -s -C "$KSRC" O="$KO" kernelrelease)

# 2. what the DNS-320L build gives: system, version, programs of the start system
tar -xf "$SU" -C "$T" urootfs rootfs.squashfs shareos-release
VERSION=$(sed -n 's/^SHAREOS_VERSION="\?\([^"]*\)"\?$/\1/p' "$T/shareos-release")
[ -n "$VERSION" ] || { echo "build: no version in $SU"; exit 1; }
# a test build between two releases gets its own version: the web interface
# loads its files by version, and with the same one a browser keeps the old ones
if [ -n "${LITE_VERSION:-}" ]; then
	[ "${OVERLAY:-0}" = 1 ] || { echo "build: LITE_VERSION needs OVERLAY=1 (the version is in the system too)"; exit 1; }
	VERSION=$LITE_VERSION
fi

# U-Boot passes mach-id 526; the board file needs 1542 (0x606):
# 'mov r1,#0x600; orr r1,r1,#6' in front of the zImage (Alt-F's prologue)
printf '\x06\x1c\xa0\xe3\x06\x10\x81\xe3' > "$T/prologue"
cat "$T/prologue" "$KO/arch/arm/boot/zImage" > "$T/tImage"
mkimage -A arm -O linux -T kernel -C none -a 0x00008000 -e 0x00008000 \
	-n "ShareOS-$VERSION Lite, kernel $KVER" -d "$T/tImage" "$OUT/uImage" >/dev/null
ks=$(stat -c %s "$OUT/uImage")
[ "$ks" -le $KERNEL_MAX ] || { echo "uImage is $ks bytes, too big by $((ks - KERNEL_MAX))"; exit 1; }
echo "uImage: $ks of $KERNEL_MAX bytes ($(( (KERNEL_MAX - ks) / 1024 )) KB free)"
# kernel and modules belong together: the start system keeps the modules of
# this kernel on the volume under this name
KID=$(sha256sum "$OUT/uImage" | cut -c1-12)

# 3. the system (OVERLAY=1: with this tree's files)
if [ "${OVERLAY:-0}" = 1 ]; then
	unsquashfs -q -d "$T/sys" "$T/rootfs.squashfs" >/dev/null
	sh "$TOP/src/shareos-core/build-parts.sh" "$TOP/src/shareos-core" >/dev/null
	echo "$SYSFILES" | while IFS=: read -r src dst; do
		[ -n "$src" ] || continue
		install -D -m 0755 "$TOP/$src" "$T/sys/$dst"
	done
	chmod 0644 "$T/sys/usr/lib/shareos/board.sh" "$T/sys/www/app.js" "$T/sys/usr/share/rpcd/ucode/shareos.uc" \
		"$T/sys/usr/share/shareos/texts.uc" "$T/sys/usr/share/shareos/texts.json" "$T/sys/usr/lib/shareos/err.sh"
	# the translations of this tree's web interface
	install -m 0644 "$TOP"/src/shareos-core/www/i18n/*.json "$T/sys/www/i18n/"
	if [ -n "${LITE_VERSION:-}" ]; then
		echo "$VERSION" > "$T/sys/www/version.txt"
		sed -i "s/^SHAREOS_VERSION=.*/SHAREOS_VERSION=\"$VERSION\"/" "$T/sys/etc/shareos-release"
	fi
	rm -f "$T/rootfs.squashfs"
	mksquashfs "$T/sys" "$T/rootfs.squashfs" -comp xz -b 131072 -noappend -no-progress >/dev/null
else
	unsquashfs -q -d "$T/sys" "$T/rootfs.squashfs" sbin usr/sbin lib usr/lib >/dev/null
fi

# 4. start system: the DNS-320L one without its flash tools and modules, plus
#    what finds and checks the system on a disk, plus every module of our kernel
dd if="$T/urootfs" of="$T/ur.cpio.xz" bs=64 skip=1 status=none
mkdir "$T/root"; (cd "$T/root" && xz -dc "$T/ur.cpio.xz" | cpio -idm --quiet)
R=$T/root
rm -rf "$R/lib/modules" "$R/init" "$R"/usr/sbin/ubi* "$R/usr/sbin/nanddump" "$R/usr/sbin/nandwrite" \
	"$R/usr/sbin/shareos-install-ubi" "$R/usr/sbin/shareos-firstinstall"
READELF=${CROSS_COMPILE}readelf
sysfile() {   # name -> its path in the system (a program or a library)
	for d in sbin usr/sbin lib usr/lib; do
		[ -e "$T/sys/$d/$1" ] && { echo "$d/$1"; return 0; }
	done
	echo "build: $1 is not in the system" >&2; return 1
}
take() {   # path in the system, with what a link points to and the libraries it needs
	local p=$1 l
	[ -e "$R/$p" ] && return 0
	mkdir -p "$R/$(dirname "$p")"; cp -a "$T/sys/$p" "$R/$p"
	if [ -L "$T/sys/$p" ]; then
		take "$(cd "$T/sys/$(dirname "$p")" && realpath -m --relative-to="$T/sys" "$(readlink "$T/sys/$p")")"
		return 0
	fi
	for l in $("$READELF" -d "$T/sys/$p" 2>/dev/null | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p'); do
		take "$(sysfile "$l")"
	done
}
for b in mdadm e2fsck blkid; do take "$(sysfile $b)"; done
# applets the DNS-320L start system has no link for
for a in dmesg hexdump; do
	[ -e "$R/sbin/$a" ] || [ -e "$R/bin/$a" ] || [ -e "$R/usr/bin/$a" ] || ln -s ../bin/busybox "$R/sbin/$a"
done
# reboot and poweroff of the rescue console: PID 1 of the start system is a
# script, which a plain "reboot" only asks – and it does not answer (seen on
# the box). Always the forced call; nothing is mounted for writing there.
for a in reboot poweroff; do
	rm -f "$R/sbin/$a" "$R/bin/$a" "$R/usr/bin/$a" "$R/usr/sbin/$a"
	printf '#!/bin/sh\nsync\nexec busybox %s -f\n' "$a" > "$R/sbin/$a"
	chmod 0755 "$R/sbin/$a"
done
install -D -m 0644 "$TOP/$OV/usr/lib/shareos/board.sh" "$R/usr/lib/shareos/board.sh"
install -m 0755 "$BOARD/initramfs/init" "$R/init"
install -D -m 0755 "$BOARD/initramfs/usr/sbin/shareos-lite-fetch" "$R/usr/sbin/shareos-lite-fetch"
install -D -m 0644 "$BOARD/initramfs/usr/lib/shareos/lite-signal.sh" "$R/usr/lib/shareos/lite-signal.sh"
echo "$KID" > "$R/etc/shareos-kernel-id"
echo "$START_REV" > "$R/etc/shareos-start-rev"
[ -z "${LITE_VERSION:-}" ] || sed -i "s/^SHAREOS_VERSION=.*/SHAREOS_VERSION=\"$VERSION\"/" "$R/etc/shareos-release"
mkdir -p "$R/mnt/vol" "$R/mnt/ro" "$R/mnt/rw" "$R/mnt/src" "$R/newroot"
make -s -C "$KSRC" O="$KO" INSTALL_MOD_PATH="$R" INSTALL_MOD_STRIP=1 DEPMOD=true modules_install
rm -f "$R/lib/modules/$KVER/build" "$R/lib/modules/$KVER/source"
depmod -b "$R" "$KVER"
# 1 MiB dictionary: the box has 64 MB, the kernel's decoder needs dictionary + 1 MiB
(cd "$R" && find . | LC_ALL=C sort | cpio -o -H newc --quiet | xz --check=crc32 --lzma2=preset=9e,dict=1MiB) > "$T/initramfs.cpio.xz"
# load address 0x02800040: above the kernel and its decompressor, tested
mkimage -A arm -O linux -T ramdisk -C none -a 0x02800040 -e 0x02800040 \
	-n "ShareOS-$VERSION Lite, initrd" -d "$T/initramfs.cpio.xz" "$OUT/urootfs" >/dev/null
is=$(stat -c %s "$OUT/urootfs")
[ "$is" -le $INITRD_MAX ] || { echo "urootfs is $is bytes, too big by $((is - INITRD_MAX))"; exit 1; }
echo "urootfs: $is of $INITRD_MAX bytes ($(( (INITRD_MAX - is) / 1024 )) KB free), kernel id $KID"

# 5. .bin in the D-Link format, signature of the DNS-323 (7/1/1/1/4/0)
gcc -O2 -w -o "$T/dns323-fw" "$TOP/src/alt-f-utils/dns323-fw.c"
NAME=ShareOS-$VERSION-$FWNAME
"$T/dns323-fw" -m -q -p 7 -c 1 -l 1 -u 1 -v 4 -t 0 -k "$OUT/uImage" -i "$OUT/urootfs" "$OUT/$NAME.bin"
"$T/dns323-fw" -s -q -k "$T/k" -i "$T/i" "$OUT/$NAME.bin"
cmp "$T/k" "$OUT/uImage"; cmp "$T/i" "$OUT/urootfs"
(cd "$OUT" && sha1sum "$NAME.bin" > "$NAME.sha1" && sha256sum "$NAME.bin" > "$NAME.bin.sha256")

# 6. the bundle (as the other boxes': uImage, urootfs, rootfs.squashfs)
P=$T/su; mkdir "$P"
cp "$OUT/uImage" "$OUT/urootfs" "$P/"; mv "$T/rootfs.squashfs" "$P/rootfs.squashfs"
sed "s/^SHAREOS_FWNAME=.*/SHAREOS_FWNAME=\"$FWNAME\"/; s/^SHAREOS_BOARD=.*/SHAREOS_BOARD=\"dns323\"/; s/^SHAREOS_VERSION=.*/SHAREOS_VERSION=\"$VERSION\"/; /^SHAREOS_START_REV=/d" "$T/shareos-release" > "$P/shareos-release"
echo "SHAREOS_START_REV=\"$START_REV\"" >> "$P/shareos-release"
(cd "$P" && sha256sum uImage urootfs rootfs.squashfs > SHA256SUMS \
	&& tar -cf "$OUT/$NAME.sysupgrade.tar" uImage urootfs rootfs.squashfs shareos-release SHA256SUMS)
(cd "$OUT" && sha256sum "$NAME.sysupgrade.tar" > "$NAME.sysupgrade.tar.sha256")
rm -rf "$T"
echo "created $OUT/$NAME.bin and $OUT/$NAME.sysupgrade.tar"

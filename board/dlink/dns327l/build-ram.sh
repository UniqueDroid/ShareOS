#!/bin/bash
#
# Builds the test image of the D-Link DNS-327L that runs from memory only: a
# kernel of its own for the Armada 370, and the system of the DNS-320L (its
# ARMv5 programs run on ARMv7). Loaded over the network by the U-Boot of the
# box, see README.md. Nothing it contains can write to the flash – except with
# INSTALL=1.
#
#   board/dlink/dns327l/build-ram.sh <linux-source-dir> <ShareOS-…-DNS-320L-rev-Ax.sysupgrade.tar> [outdir]
#
#   <linux-source-dir>  source of the kernel version the firmware uses, with the
#                       patches of patches/linux applied (in a Buildroot tree:
#                       output/dns320l/build/linux-<version>, a copy of it:
#                       linux-patches/ is applied to it)
#
# RAM_VERSION=<version>  version of the test image (default: that of the bundle
#                        with "-327ram")
# QEMU=1  the same with the "virt" board of QEMU in the kernel: tries the start
#         without the box (tests/run-dns327l-qemu.sh)
#
# INSTALL=1  the files for the installation into the flash instead: kernel327,
#         start327, system327 (exactly what the flash will hold; kernel, start
#         system and system can be written, all other partitions cannot) and
#         install327, the script that writes them (it knows their checksums)
#
# Needs root (device nodes), an ARM cross compiler (CROSS_COMPILE, default
# arm-linux-gnueabi-), mkimage, cpio, depmod, patch, squashfs-tools.
# Result in <outdir> (default out-dns327l): sos327.img (kernel), sos327.rd
# (start system with the system in it), SHA256SUMS. And the three parts as the
# flash will hold them: sos327.img, urootfs327 (the start system of ShareOS) and
# rootfs.squashfs. U-Boot loads the first two, shareos.netroot=<pc> fetches the
# third one – that tries the start from the flash without writing it.
#
set -euo pipefail
KSRC=$(cd "$1" && pwd); SU=$(readlink -f "$2"); OUT=$(mkdir -p "${3:-out-dns327l}" && cd "${3:-out-dns327l}" && pwd)
BOARD=$(cd "$(dirname "$0")" && pwd); TOP=$(cd "$BOARD/../../.." && pwd)
export ARCH=arm CROSS_COMPILE=${CROSS_COMPILE:-arm-linux-gnueabi-}
KO=$OUT/kbuild; T=$OUT/tmp; rm -rf "$T"; mkdir -p "$KO" "$T"
[ "$(id -u)" = 0 ] || { echo "build: run as root (sudo) - the start system has device nodes"; exit 1; }
for t in "${CROSS_COMPILE}gcc" fdtget mkimage cpio xz depmod patch unsquashfs mksquashfs; do
	command -v "$t" >/dev/null || { echo "build: $t missing"; exit 1; }
done

# where the U-Boot of the box puts the two files (README.md). The data of the
# start system stays where it is: its load address is the address of its data.
KERNEL_AT=0x02000000
INITRD_AT=0x03000000
INITRD_LOAD=0x03000040
# In the flash: the stock U-Boot reads 4 MB kernel to 0xa00000 and 3 MB start
# system to 0xf00000, and copies the latter to the load address of its header.
# Alt-F's 0x800000 is inside our unpacked kernel (to 0x978000); 0x1200000 is
# above everything, also above the 3 MB at 0xf00000 it is copied from.
# 3 MB for both, as on the other boxes.
KERNEL_MAX=3145728
UROOTFS_MAX=3145728
UROOTFS_LOAD=0x01200000

INSTALL=${INSTALL:-0}; QEMU=${QEMU:-0}
patched() { patch -p1 -R -s -f --dry-run -d "$KSRC" <"$1" >/dev/null 2>&1; }
for p in "$BOARD"/linux-patches/*.patch "$BOARD"/qemu-patches/*.patch; do
	want=1
	case "$p" in
		*ramtest*) [ "$INSTALL" = 1 ] && want=0 ;;	# in the flash the bad block table must be kept up
		*/qemu-patches/*) want=$QEMU ;;
	esac
	if patched "$p"; then
		[ "$want" = 1 ] || patch -p1 -R -s -f -d "$KSRC" <"$p"
	elif [ "$want" = 1 ]; then
		patch -p1 -s -f -d "$KSRC" <"$p"
	fi
done

# 1. kernel with its device tree
DTS=$KSRC/arch/arm/boot/dts/marvell/armada-370-dns327l.dts
RW=
cp "$BOARD/dts/armada-370-dns327l.dts" "$DTS"
if [ "$INSTALL" = 1 ]; then
	RW="partition@500000 partition@a00000 partition@f00000"
	for p in $RW; do sed -i "/$p {/,/};/{/read-only;/d}" "$DTS"; done
fi
make -s -C "$KSRC" O="$KO" mvebu_v7_defconfig
FRAGS="$BOARD/../dns320l/linux.fragment $BOARD/linux.fragment"
[ "$QEMU" = 1 ] && FRAGS="$FRAGS $BOARD/qemu.fragment"
[ "$QEMU$INSTALL" = 11 ] && FRAGS="$FRAGS $BOARD/qemu-install.fragment"
# shellcheck disable=SC2086
"$KSRC/scripts/kconfig/merge_config.sh" -m -O "$KO" "$KO/.config" $FRAGS >/dev/null
make -s -C "$KSRC" O="$KO" olddefconfig
for c in MACH_ARMADA_370 KUSER_HELPERS ARM_ATAG_DTB_COMPAT MTD_NAND_MARVELL MVNETA PCI_MVEBU SATA_MV \
	OVERLAY_FS SQUASHFS_XZ BLK_DEV_LOOP TMPFS; do
	grep -q "^CONFIG_$c=y" "$KO/.config" || { echo "build: CONFIG_$c is not in the kernel"; exit 1; }
done
make -s -C "$KSRC" O="$KO" -j"$(nproc)" zImage modules marvell/armada-370-dns327l.dtb
KVER=$(make -s -C "$KSRC" O="$KO" kernelrelease)
DTB=$KO/arch/arm/boot/dts/marvell/armada-370-dns327l.dtb
# the flash partitions are read-only in the device tree that is built in, for
# the installation all but kernel, start system and system
parts=$(fdtget -l "$DTB" "$(fdtget -t s "$DTB" /__symbols__ nand_controller 2>/dev/null || echo /soc/internal-regs/nand-controller@d0000)/nand@0/partitions")
for p in $parts; do
	ro=0; fdtget "$DTB" "/soc/internal-regs/nand-controller@d0000/nand@0/partitions/$p" read-only >/dev/null 2>&1 && ro=1
	case " $RW " in *" $p "*) want=0 ;; *) want=1 ;; esac
	[ $ro = $want ] || { echo "build: flash partition $p: read-only is $ro, not $want"; exit 1; }
done
[ "$(echo "$parts" | wc -w)" = 7 ] || { echo "build: not 7 flash partitions: $parts"; exit 1; }

# 2. the system: that of the DNS-320L with the modules of this kernel
tar -xf "$SU" -C "$T" rootfs.squashfs shareos-release urootfs
VERSION=${RAM_VERSION:-$(sed -n 's/^SHAREOS_VERSION="\?\([^"]*\)"\?$/\1/p' "$T/shareos-release")-327ram}
unsquashfs -q -d "$T/sys" "$T/rootfs.squashfs" >/dev/null
rm -rf "$T/sys/lib/modules"
make -s -C "$KSRC" O="$KO" INSTALL_MOD_PATH="$T/sys" INSTALL_MOD_STRIP=1 DEPMOD=true modules_install
rm -f "$T/sys/lib/modules/$KVER/build" "$T/sys/lib/modules/$KVER/source"
depmod -b "$T/sys" "$KVER"
if [ "$INSTALL" != 1 ]; then
	install -m 0755 "$BOARD/test327" "$T/sys/usr/sbin/test327"
	install -m 0755 "$BOARD/check327" "$T/sys/usr/sbin/check327"
	# before S20storage: the disks in the box stay as they are
	install -m 0755 "$BOARD/S19readonly" "$T/sys/etc/init.d/S19readonly"
fi
# USB 3 (Renesas on PCIe); the other boxes have only ehci-orion
echo xhci-pci > "$T/sys/etc/modules-load.d/dns327l.conf"
install -m 0644 "$TOP/board/dlink/dns320l/rootfs-overlay/usr/lib/shareos/board.sh" "$T/sys/usr/lib/shareos/board.sh"
# newer than in the bundle: what the tests on the box corrected
install -m 0755 "$TOP/board/dlink/dns320l/rootfs-overlay/usr/sbin/shareos-board" "$T/sys/usr/sbin/shareos-board"
install -m 0755 "$TOP/src/shareos-core/usr/sbin/shareos-altf" "$T/sys/usr/sbin/shareos-altf"
sed -i "s/^SHAREOS_VERSION=.*/SHAREOS_VERSION=\"$VERSION\"/; s/^SHAREOS_FWNAME=.*/SHAREOS_FWNAME=\"DNS-327L-rev-Ax\"/" "$T/sys/etc/shareos-release"
echo "$VERSION" > "$T/sys/www/version.txt"
rm -f "$T/rootfs.squashfs"

# 3. start system: busybox, its library, init, and the system as a file
R=$T/root; mkdir -p "$R"/{bin,sbin,lib,usr/bin,usr/sbin,proc,sys,dev,mnt,etc}
cp -aL "$T/sys/lib/ld-musl-arm.so.1" "$R/lib/"
take() {   # program or library in the system, with the libraries it needs
	local l d
	cp -aL "$T/sys/$1" "$R/$2/"
	for l in $("${CROSS_COMPILE}readelf" -d "$T/sys/$1" | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p'); do
		[ -e "$R/lib/$l" ] && continue
		for d in lib usr/lib; do
			[ -e "$T/sys/$d/$l" ] && { take "$d/$l" lib; continue 2; }
		done
		echo "build: library $l is not in the system"; exit 1
	done
}
take bin/busybox bin
for a in sh mount umount mkdir mv switch_root setsid cttyhack sleep ls cat dmesg; do ln -s busybox "$R/bin/$a"; done
install -m 0755 "$BOARD/initramfs/init" "$R/init"
mknod -m 600 "$R/dev/console" c 5 1; mknod -m 666 "$R/dev/null" c 1 3
mksquashfs "$T/sys" "$R/rootfs.squashfs" -comp xz -b 131072 -noappend -no-progress >/dev/null
# not packed again: the system in it is
(cd "$R" && find . | LC_ALL=C sort | cpio -o -H newc --quiet) > "$T/initramfs.cpio"

# 4. the start system of ShareOS, as it will be in the flash: that of the bundle
# with the modules of this kernel and the scripts of this tree
I=$T/uroot; mkdir -p "$I"
dd if="$T/urootfs" bs=64 skip=1 status=none | xz -dc | (cd "$I" && cpio -idm --quiet)
OLD=$(cd "$I/lib/modules" && find . -name '*.ko' -printf '%f\n' | sed 's/\.ko$//')
rm -rf "$I/lib/modules"; M=lib/modules/$KVER; mkdir -p "$I/$M"
for m in $OLD xhci-hcd xhci-pci xhci-pci-renesas; do
	line=$(grep -E "(^|/)$m\.ko:" "$T/sys/$M/modules.dep") || { echo "build: module $m not found"; exit 1; }
	for f in ${line%%:*} ${line#*:}; do install -D -m 0644 "$T/sys/$M/$f" "$I/$M/$f"; done
done
cp "$T/sys/$M"/modules.{builtin,builtin.modinfo,order} "$I/$M/"
depmod -b "$I" "$KVER"
S=$TOP/board/dlink/dns320l
install -m 0755 "$S/initramfs/init" "$I/init"
install -m 0755 "$S/initramfs/usr/sbin/shareos-install-ubi" "$S/initramfs/usr/sbin/shareos-firstinstall" "$I/usr/sbin/"
install -m 0644 "$S/rootfs-overlay/usr/lib/shareos/board.sh" "$I/usr/lib/shareos/board.sh"
cp "$T/sys/etc/shareos-release" "$I/etc/shareos-release"
# reboot and poweroff: missing in the start systems of the releases up to
# 0.4.0-beta.6 (#327), and the bundle may be one of those
for a in reboot poweroff; do
	rm -f "$I/sbin/$a"
	printf '#!/bin/sh\nsync\nexec busybox %s -f\n' "$a" > "$I/sbin/$a"
	chmod 0755 "$I/sbin/$a"
done
(cd "$I" && find . | LC_ALL=C sort | cpio -o -H newc --quiet) > "$T/uroot.cpio"
xz -f --check=crc32 -9 "$T/uroot.cpio"
mkimage -A arm -O linux -T ramdisk -C none -a $UROOTFS_LOAD -e $UROOTFS_LOAD \
	-n "ShareOS-$VERSION, initrd" -d "$T/uroot.cpio.xz" "$OUT/urootfs327" >/dev/null
us=$(stat -c %s "$OUT/urootfs327")
[ "$us" -le $UROOTFS_MAX ] || { echo "build: the start system would not fit into the flash ($us bytes)"; exit 1; }
echo "start system for the flash: $us bytes, $(( (UROOTFS_MAX - us) / 1024 )) KB free"
cp "$R/rootfs.squashfs" "$OUT/rootfs.squashfs"

# 5. the files for U-Boot
cat "$KO/arch/arm/boot/zImage" "$DTB" > "$T/zImage-dtb"
mkimage -A arm -O linux -T kernel -C none -a 0x00008000 -e 0x00008000 \
	-n "ShareOS-$VERSION, kernel $KVER" -d "$T/zImage-dtb" "$OUT/sos327.img" >/dev/null
if [ "$INSTALL" = 1 ]; then
	ks=$(stat -c %s "$OUT/sos327.img")
	[ "$ks" -le $KERNEL_MAX ] || { echo "build: the kernel would not fit into the flash"; exit 1; }
	cd "$OUT"
	mv sos327.img kernel327; mv urootfs327 start327; mv rootfs.squashfs system327; rm -f sos327.rd
	sums=$(sha256sum kernel327 start327 system327)
	awk -v s="$sums" -v v="$VERSION" '/^@SUMS@$/ { print s; next } { sub(/@VERSION@/, v); print }' "$BOARD/install327" > install327
	grep -q '@SUMS@\|@VERSION@' install327 && { echo "build: install327 is not complete"; exit 1; }
	sha256sum kernel327 start327 system327 install327 > SHA256SUMS
	cp "$DTB" .; cp "$KO/.config" kernel.config; rm -rf "$T"
	echo "installation files, version $VERSION:"; stat -c '%n %s bytes' kernel327 start327 system327 install327
	exit 0
fi
mkimage -A arm -O linux -T ramdisk -C none -a $INITRD_LOAD -e $INITRD_LOAD \
	-n "ShareOS 327L RAM test" -d "$T/initramfs.cpio" "$OUT/sos327.rd" >/dev/null
ks=$(stat -c %s "$OUT/sos327.img"); is=$(stat -c %s "$OUT/sos327.rd")
[ $((KERNEL_AT + ks)) -lt $((INITRD_AT)) ] || { echo "build: kernel and start system overlap in memory"; exit 1; }
echo "kernel: $ks bytes (limit $KERNEL_MAX, $(( (KERNEL_MAX - ks) / 1024 )) KB free), version $VERSION"
[ "$ks" -le $KERNEL_MAX ] || { echo "build: the kernel would not fit into the flash"; exit 1; }
echo "start system with the system: $is bytes"
(cd "$OUT" && sha256sum sos327.img sos327.rd urootfs327 rootfs.squashfs > SHA256SUMS)
cp "$DTB" "$OUT/"; cp "$KO/.config" "$OUT/kernel.config"
rm -rf "$T"

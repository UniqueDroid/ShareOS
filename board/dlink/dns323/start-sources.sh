#!/bin/sh
#
# Prints a checksum over what kernel and start system of ShareOS Lite are made
# from in this repository: the kernel version, its configuration and patches,
# and the files of the start system. START_REV names the checksum its revision
# stands for; tests/test-lite.sh fails when the two differ.
#
# After a change to one of these files:
#   - it has to reach the boxes (a fix in the start system, a kernel change):
#     raise "rev" in START_REV by one and put the new checksum in. The next
#     release then writes kernel and start system to the flash of every box.
#   - it changes nothing on a box (a comment): put the new checksum in only.
#
B=$(cd "$(dirname "$0")" && pwd); TOP=$(cd "$B/../../.." && pwd)
{
	sed -n 's/^BR2_LINUX_KERNEL_CUSTOM_VERSION_VALUE=//p' "$TOP/configs/shareos_dns320l_defconfig"
	cd "$B" && for f in linux.fragment ksyms-keep $(ls linux-patches/*.patch | LC_ALL=C sort) $(find initramfs -type f | LC_ALL=C sort); do
		echo "== $f"; cat "$f"
	done
	# sourced by its init (the rest comes with the start system of the DNS-320L)
	echo "== overlay-set-aside.sh"; cat "$TOP/src/shareos-core/usr/lib/shareos/overlay-set-aside.sh"
} | sha256sum | cut -c1-64

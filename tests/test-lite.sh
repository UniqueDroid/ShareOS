#!/bin/bash
#
# Host test of ShareOS Lite (system on a volume, DNS-323):
#  - board.sh knows the box from /proc/cpuinfo (no device tree)
#  - the start system (board/dlink/dns323/initramfs/init): which slot starts,
#    a staged update, going back after a system that did not come up, the
#    kernel's modules on the volume
#  - shareos-lite in the system: install from RAM, confirm, holds
#  - shareos-lite-fetch: a package from a folder, checked; a package with
#    another kernel is written to the flash (files stand in for it)
#
#   tests/test-lite.sh
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
O=$TOP/board/dlink/dns320l/rootfs-overlay
INIT=$TOP/board/dlink/dns323/initramfs/init
FETCH=$TOP/board/dlink/dns323/initramfs/usr/sbin/shareos-lite-fetch
export SHAREOS_BOARD_LIB=$O/usr/lib/shareos/board.sh
export SHAREOS_SIGNAL_LIB=$TOP/board/dlink/dns323/initramfs/usr/lib/shareos/lite-signal.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; [ -n "${3:-}" ] && echo "      $3"; failed=$((failed+1)); fi; }

# a fake root of a DNS-323
R=$T/root; mkdir -p "$R/proc" "$R/etc" "$R/tmp" "$R/lib/modules/$(uname -r)/kernel" "$R/sys/block"
printf 'processor\t: 0\nHardware\t: D-Link DNS-323\nRevision\t: 0001\n' > "$R/proc/cpuinfo"
echo abc123def456 > "$R/etc/shareos-kernel-id"
echo mod > "$R/lib/modules/$(uname -r)/kernel/x.ko"
S=$T/stub; mkdir -p "$S"
printf '#!/bin/sh\nexit 0\n' > "$S/logger"; printf '#!/bin/sh\necho "$*" >> "%s/notify.log"\n' "$T" > "$S/shareos-notify"
printf '#!/bin/sh\nexit 0\n' > "$S/sync"; chmod 755 "$S"/*
export PATH=$S:$PATH

# --- board.sh ------------------------------------------------------------------
b() { SHAREOS_ROOT=$R sh -c ". $SHAREOS_BOARD_LIB; board_detect; echo \"\$$1\""; }
check "board: DNS-323 from /proc/cpuinfo" '[ "$(b BOARD_ID)" = dns323 ]'
check "board: release files are named DNS-323-Lite" '[ "$(b BOARD_FWNAME)" = DNS-323-Lite ]'
check "board: the system lives on the disk" '[ "$(b BOARD_SYSTEM)" = disk ]'
check "board: 64 MB count as small RAM, fan and temperature through the kernel" '[ "$(b BOARD_RAM_SMALL)$(b BOARD_CONTROL)" = 1hwmon ]'
mkdir -p "$T/r2/proc/device-tree"; printf 'D-Link DNS-320L\0' > "$T/r2/proc/device-tree/model"
check "board: a box with the system in flash says so" '[ "$(SHAREOS_ROOT=$T/r2 sh -c ". $SHAREOS_BOARD_LIB; board_detect; echo \$BOARD_SYSTEM")" = flash ]'

# --- start system: slots ---------------------------------------------------------
L=$T/vol/.shareos/lite
init() { SHAREOS_ROOT=$R SHAREOS_INIT_ROOT=$R sh -c ". $INIT; $*" 2>>"$T/init.log"; }
sqfs() { mkdir -p "$1"; printf 'hsqs%s' "$2" > "$1/rootfs.squashfs"; echo "$2" > "$1/version"; }
fresh() { rm -rf "$T/vol"; mkdir -p "$L"; sqfs "$L/slot-a" 1.0; echo a > "$L/current"; }

fresh
check "start: the current slot" '[ "$(init pick_slot "$L")" = a ]'
fresh; rm "$L/current"
check "start: no marker means slot a" '[ "$(init pick_slot "$L")" = a ]'

fresh; mkdir "$L/upgrade"; printf 'hsqs2.0' > "$L/upgrade/rootfs.squashfs"; echo 2.0 > "$L/upgrade/version"
sha256sum "$L/upgrade/rootfs.squashfs" | sed "s|$L/upgrade/||" > "$L/upgrade/rootfs.squashfs.sha256"
s=$(init pick_slot "$L")
check "update: the staged system starts from the other slot" '[ "$s" = b ] && [ "$(cat "$L/slot-b/version")" = 2.0 ]'
check "update: it is on trial, the current slot stays" '[ "$(cat "$L/trying")" = b ] && [ "$(cat "$L/current")" = a ] && [ ! -e "$L/upgrade" ]'
check "update: the previous system is kept" '[ "$(cat "$L/slot-a/version")" = 1.0 ]'
# the system came up and confirms (shareos-lite, /overlay = the lite folder)
mkdir -p "$T/sysroot/proc" "$T/sysroot/tmp"; cp "$R/proc/cpuinfo" "$T/sysroot/proc/"; ln -s "$T/vol/.shareos/lite" "$T/sysroot/overlay"
: > "$T/sysroot/proc/mounts"
lite() { SHAREOS_ROOT=$T/sysroot sh "$O/usr/sbin/shareos-lite" "$@"; }
lite confirm >/dev/null
check "confirm: the new slot is the current one, the result is ok" '[ "$(cat "$L/current")" = b ] && [ ! -e "$L/trying" ] && grep -q "^ok 2.0" "$L/upgrade-result"'
check "start: after the confirmation slot b" '[ "$(init pick_slot "$L")" = b ]'

# the revisions ShareOS has not run on are announced once
: > "$T/notify.log"; lite confirm >/dev/null
check "revision: rev B1 gets no note" '! grep -q lite-rev "$T/notify.log"'
sed -i 's/0001/0002/' "$T/sysroot/proc/cpuinfo"; lite confirm >/dev/null; lite confirm >/dev/null
check "revision: rev C1 is told once that its fan is untested" '[ "$(grep -c "lite-rev.*rev C1: fan" "$T/notify.log")" = 1 ] && [ -e "$L/rev-note" ]'
rm "$L/rev-note"; sed -i 's/0002/0000/' "$T/sysroot/proc/cpuinfo"; : > "$T/notify.log"; lite confirm >/dev/null
check "revision: rev A1 is told that it is untested" 'grep -q "lite-rev.*rev A1: not tested" "$T/notify.log"'
rm -f "$L/rev-note"; sed -i 's/0000/0001/' "$T/sysroot/proc/cpuinfo"

fresh; sqfs "$L/slot-b" 2.0; echo b > "$L/trying"
s=$(init pick_slot "$L")
check "fallback: a slot that was tried and not confirmed is left" '[ "$s" = a ] && [ ! -e "$L/trying" ]'
check "fallback: the result says so" 'grep -q "^failed 2.0" "$L/upgrade-result"'
# the previous system is up again: nothing waits for a restart any more
echo "2.0 slot-b" > "$L/upgrade-pending"
lite confirm >/dev/null
check "fallback: the previous system clears the pending restart and keeps the result" '[ ! -e "$L/upgrade-pending" ] && [ "$(cat "$L/current")" = a ] && grep -q "^failed 2.0" "$L/upgrade-result"'

fresh; mkdir "$L/upgrade"; printf 'hsqsBAD' > "$L/upgrade/rootfs.squashfs"; echo 0000 > "$L/upgrade/rootfs.squashfs.sha256"
s=$(init pick_slot "$L")
check "update: a damaged staged system is ignored" '[ "$s" = a ] && [ ! -e "$L/slot-b" ] && grep -q "^failed" "$L/upgrade-result"'

fresh; printf 'junk' > "$L/slot-a/rootfs.squashfs"; sqfs "$L/slot-b" 0.9
s=$(init pick_slot "$L")
check "start: a broken current slot falls back to the other one" '[ "$s" = b ] && [ "$(cat "$L/current")" = b ]'
fresh; printf 'junk' > "$L/slot-a/rootfs.squashfs"
check "start: no usable slot is an error (the system is fetched again)" '! init pick_slot "$L" >/dev/null'

# --- start system: modules ----------------------------------------------------------
fresh; mkdir "$L/modules-old0000"
m=$(init modules_dir "$L")
check "modules: copied to the volume under the kernel's id" '[ "$m" = "$L/modules-abc123def456" ] && [ -f "$m/kernel/x.ko" ]'
check "modules: those of an older kernel are removed" '[ ! -e "$L/modules-old0000" ]'
echo keep > "$m/mark"; init modules_dir "$L" >/dev/null
check "modules: not copied again for the same kernel" '[ -f "$m/mark" ]'

# --- start system: where the system is looked for -----------------------------------
printf 'major minor  #blocks  name\n   8  0  100 sda\n   8  1  10 sda1\n   8  2  90 sda2\n   9  127  90 md127\n   31  0  64 mtdblock0\n' > "$R/proc/partitions"
check "search: arrays first, then partitions, no whole disks, no flash" '[ "$(init candidates | tr "\n" " ")" = "md127 sda1 sda2 " ]'
# swap: every swap partition on a built-in disk, whatever its label – not on USB
mkdir -p "$R/sys/devices/sata/host0/sda/sda1" "$R/sys/devices/sata/host1/sdb/sdb1" "$R/sys/devices/usb1/1-1/host2/sdc/sdc1" "$R/sys/class/block"
ln -sfn ../../devices/sata/host0/sda/sda1 "$R/sys/class/block/sda1"; ln -sfn ../../devices/sata/host1/sdb/sdb1 "$R/sys/class/block/sdb1"
ln -sfn ../../devices/usb1/1-1/host2/sdc/sdc1 "$R/sys/class/block/sdc1"
# (the start script sets its own PATH: blkid is a function here)
check "swap: partitions of another firmware on built-in disks are used, a USB disk is not" '[ "$(init "blkid() { [ \"\$*\" = \"-o device -t TYPE=swap\" ] && printf \"/dev/sda1\\n/dev/sdb1\\n/dev/sdc1\\n\"; }; swap_parts" | tr "\n" " ")" = "/dev/sda1 /dev/sdb1 " ]'
check "search: disks that are there end the wait" 'SHAREOS_INIT_DISK_WAIT=3 init wait_disks'
printf 'major minor  #blocks  name\n   31  0  64 mtdblock0\n' > "$R/proc/partitions"
check "search: no disk is noticed" '! SHAREOS_INIT_DISK_WAIT=2 init wait_disks'

# --- shareos-lite: install from RAM ---------------------------------------------------
rm -rf "$T/sysroot"; SR=$T/sysroot; mkdir -p "$SR/proc" "$SR/tmp" "$SR/overlay/live" "$SR/overlay/upper/etc/config" "$SR/mnt/data"
cp "$R/proc/cpuinfo" "$SR/proc/"
printf 'hsqs%s' "$(head -c 2000 /dev/zero | tr '\0' x)" > "$SR/overlay/live/rootfs.squashfs"; echo 0.3.0 > "$SR/overlay/live/version"
echo "config volume 'data'" > "$SR/overlay/upper/etc/config/storage"
echo "/dev/sda2 /mnt/data ext4 rw 0 0" > "$SR/proc/mounts"
check "lite: running from RAM is 'live'" '[ "$(lite status)" = "mode=live" ]'
check "lite: a volume that is not mounted is refused" '! lite install nope >/dev/null 2>&1'
lite install data > "$T/install.log" 2>&1
D=$SR/mnt/data/.shareos/lite
check "lite: install puts the system into slot a" 'cmp -s "$SR/overlay/live/rootfs.squashfs" "$D/slot-a/rootfs.squashfs" && [ "$(cat "$D/current")" = a ] && [ "$(cat "$D/slot-a/version")" = 0.3.0 ]' "$(cat "$T/install.log")"
check "lite: the settings made so far go along" 'grep -q "volume .data" "$D/upper/etc/config/storage" && [ -d "$D/work" ]'
check "lite: the web interface is told to restart" 'grep -q "lite-installed" "$T/notify.log"'
check "lite: a box that was claimed stays claimed (no claim marker)" '[ ! -e "$D/claim" ]'
echo changed > "$SR/overlay/upper/etc/config/network"; lite finish
check "lite: at shutdown the settings are written once more" '[ "$(cat "$D/upper/etc/config/network")" = changed ]'
check "lite: the start system finds this system" '[ "$(init pick_slot "$D")" = a ]'
check "lite: nothing is erased while running from RAM" '! lite holds sda'

# running from disk: /overlay is on sda2
rm -rf "$SR/overlay"; ln -s "$D" "$SR/overlay"
echo "/dev/sda2 /overlay ext4 rw 0 0" >> "$SR/proc/mounts"
check "lite: running from a volume is 'disk'" 'lite status | grep -q "^mode=disk$" && lite status | grep -q "^version=0.3.0$"'
check "lite: the disk of the system is held" 'lite holds sda && ! lite holds sdb'
sed -i 's|^/dev/sda2 /overlay|/dev/md127 /overlay|' "$SR/proc/mounts"; mkdir -p "$SR/sys/block/md127/slaves/sdb2" "$SR/sys/block/md127/slaves/sda2"
check "lite: both disks of a mirror are held" 'lite holds sda && lite holds sdb && ! lite holds sdc'
check "lite: install is refused when not running from RAM" '! lite install data >/dev/null 2>&1'

# --- shareos-lite-fetch ----------------------------------------------------------------
P=$T/pkg; mkdir -p "$P" "$T/src" "$T/dev"
uimg() { { printf '\047\005\031\126'; head -c 28 /dev/zero; printf '%-32s' "$1" | tr ' ' '\0'; printf '%s' "$2"; } > "$3"; }
uimg "ShareOS-0.3.0 Lite, kernel" KERNEL1 "$P/uImage"; uimg "ShareOS-0.3.0 Lite, initrd" INITRD1 "$P/urootfs"
printf 'hsqsSYSTEM' > "$P/rootfs.squashfs"
printf 'SHAREOS_VERSION="0.3.0"\nSHAREOS_FWNAME="DNS-323-Lite"\n' > "$P/shareos-release"
pack() { (cd "$P" && sha256sum uImage urootfs rootfs.squashfs > SHA256SUMS && tar -cf "$T/src/ShareOS-0.3.0-$1.sysupgrade.tar" uImage urootfs rootfs.squashfs shareos-release SHA256SUMS); }
pack DNS-323-Lite
printf 'mtd2: 00180000 00010000 "Linux Kernel"\nmtd3: 00630000 00010000 "File System"\n' > "$T/mtd"
printf 'SHAREOS_VERSION="0.3.0"\nSHAREOS_FWNAME="DNS-320L-rev-Ax"\n' > "$T/release"
flash() { cp "$P/uImage" "$T/dev/mtd2"; cp "$P/urootfs" "$T/dev/mtd3"; }
# FI_API: an address that is never reached – since 0.4.0-beta.1 the real
# releases have packages for this box, and a CI runner has network
fetch() { SHAREOS_SIGNAL_LIB=/nonexistent SHAREOS_ROOT=$R FI_API=http://127.0.0.1:9/releases FI_SRC_DIR=$T/src FI_MTD=$T/mtd FI_DEV=$T/dev FI_RELEASE=$T/release FI_WORK=$T/w FI_LOG=$T/fetch FI_KEYS=/nonexistent sh "$FETCH" "$T/live" 2>>"$T/fetch.out"; }
flash; fetch; rc=$?
check "fetch: a package from a folder, same kernel as the flash" '[ $rc = 0 ] && [ "$(cat "$T/live/rootfs.squashfs")" = hsqsSYSTEM ] && [ "$(cat "$T/live/version")" = 0.3.0 ]' "$(cat "$T/fetch.err" 2>/dev/null)"
uimg "ShareOS-0.3.0 Lite, kernel" KERNEL2 "$P/uImage"; pack DNS-323-Lite
rm -rf "$T/live"; fetch; rc=$?
check "fetch: another kernel is written to the flash, then a restart is asked for" '[ $rc = 3 ] && cmp -s "$P/uImage" "$T/dev/mtd2" && [ ! -e "$T/live/rootfs.squashfs" ]'
fetch; rc=$?
check "fetch: after that the same package is used" '[ $rc = 0 ]'
printf 'hsqsOTHER' > "$P/rootfs.squashfs"; (cd "$P" && tar -cf "$T/src/ShareOS-0.3.0-DNS-323-Lite.sysupgrade.tar" uImage urootfs rootfs.squashfs shareos-release SHA256SUMS)
rm -rf "$T/live"; fetch; rc=$?
check "fetch: a system that does not fit SHA256SUMS is refused" '[ $rc = 1 ] && grep -q damaged "$T/fetch.err"'
printf 'hsqsSYSTEM' > "$P/rootfs.squashfs"; sed -i 's/DNS-323-Lite/DNS-325-rev-Ax/' "$P/shareos-release"; pack DNS-323-Lite
fetch; rc=$?
check "fetch: a package for another box is refused" '[ $rc = 1 ] && grep -q "another device" "$T/fetch.err"'
sed -i 's/DNS-325-rev-Ax/DNS-323-Lite/' "$P/shareos-release"; uimg "Alt-F kernel" X "$P/uImage"; pack DNS-323-Lite; flash
fetch; rc=$?
check "fetch: a kernel that is not ShareOS is never written" '[ $rc = 1 ] && grep -q "not valid ShareOS" "$T/fetch.err"'
rm -f "$T/src"/*; fetch; rc=$?
check "fetch: no package and no network is an error with a reason" '[ $rc = 1 ] && [ -s "$T/fetch.err" ]'

# the start system has no reboot link of its own (seen on the box: "reboot: not found")
check "init: restarts through busybox and does not go on after it" '! grep "reboot -f" "$TOP/board/dlink/dns323/initramfs/init" | grep -qv "busybox reboot -f" && grep -q "busybox reboot -f" "$TOP/board/dlink/dns323/initramfs/init"'
check "build: reboot and poweroff of the rescue console are the forced calls" 'grep -q "exec busybox %s -f" "$TOP/board/dlink/dns323/build.sh" && grep -q "for a in reboot poweroff" "$TOP/board/dlink/dns323/build.sh"'

# --- the stick as the way out: older packages, the reset button, the LEDs --------
ver() { SHAREOS_ROOT=$R FI_RELEASE=$T/release FI_WORK=$T/w FI_LOG=$T/fetch sh -c "$(sed -n '/^ver_older()/,/^}/p' "$FETCH"); ver_older $1 $2"; }
check "fetch: versions are compared as releases" 'ver 0.3.0-beta.23 0.3.0-beta.23.2 && ver 0.3.0-beta.23.2 0.3.0 && ver 0.3.0-beta.9 0.3.0-beta.23 && ver 0.2.9 0.3.0-beta.1 && ! ver 0.3.0 0.3.0 && ! ver 0.3.0 0.3.0-rc.1 && ! ver 0.3.10 0.3.9 && ! ver 0.3.0-beta.23.2 0.3.0-beta.23'
printf 'SHAREOS_VERSION="0.3.0"\nSHAREOS_FWNAME="DNS-323-Lite"\n' > "$P/shareos-release"
uimg "ShareOS-0.3.0 Lite, kernel" KERNEL1 "$P/uImage"; uimg "ShareOS-0.3.0 Lite, initrd" INITRD1 "$P/urootfs"
printf 'hsqsSYSTEM' > "$P/rootfs.squashfs"; rm -f "$T/src"/*; pack DNS-323-Lite
uimg "ShareOS-0.4.0 Lite, kernel" KERNEL4 "$T/dev/mtd2"; uimg "ShareOS-0.4.0 Lite, initrd" INITRD4 "$T/dev/mtd3"
cp "$T/dev/mtd2" "$T/mtd2.before"
printf 'SHAREOS_VERSION="0.4.0"\nSHAREOS_FWNAME="DNS-320L-rev-Ax"\n' > "$T/release"
rm -rf "$T/live"; fetch; rc=$?
check "fetch: an older package is refused and the flash stays as it is" '[ $rc = 1 ] && grep -q "is older than the box" "$T/fetch.err" && cmp -s "$T/mtd2.before" "$T/dev/mtd2" && [ ! -e "$T/live/rootfs.squashfs" ]' "rc=$rc $(cat "$T/fetch.err" 2>/dev/null)"
: > "$T/src/allow-older"; fetch; rc=$?
check "fetch: going back on purpose (allow-older) writes it" '[ $rc = 3 ] && cmp -s "$P/uImage" "$T/dev/mtd2"'
rm -f "$T/src/allow-older"
# the revision of kernel and start system decides before the content does
revpkg() { printf 'SHAREOS_VERSION="%s"\nSHAREOS_FWNAME="DNS-323-Lite"\nSHAREOS_START_REV="%s"\n' "$1" "$2" > "$P/shareos-release"; rm -f "$T/src"/*.tar; pack DNS-323-Lite; }
rfetch() { FI_START_REV=$T/own-rev fetch; }
echo 3 > "$T/own-rev"
uimg "ShareOS-0.4.0 Lite, kernel" KERNEL4 "$T/dev/mtd2"; uimg "ShareOS-0.4.0 Lite, initrd" INITRD4 "$T/dev/mtd3"; cp "$T/dev/mtd2" "$T/mtd2.before"
uimg "ShareOS-0.5.0 Lite, kernel" KERNEL5 "$P/uImage"; uimg "ShareOS-0.5.0 Lite, initrd" INITRD5 "$P/urootfs"
revpkg 0.5.0 3; rm -rf "$T/live"; rfetch; rc=$?
check "fetch: the same revision – the flash stays although the images differ, the system is used" '[ $rc = 0 ] && cmp -s "$T/mtd2.before" "$T/dev/mtd2" && [ "$(cat "$T/live/version")" = 0.5.0 ]' "rc=$rc $(cat "$T/fetch.err" 2>/dev/null)"
revpkg 0.5.0 2; rm -rf "$T/live"; rfetch; rc=$?
check "fetch: a lower revision is older, whatever the version says – refused" '[ $rc = 1 ] && grep -q "is older than the box" "$T/fetch.err" && cmp -s "$T/mtd2.before" "$T/dev/mtd2"'
revpkg 0.3.0 4; rm -rf "$T/live"; rfetch; rc=$?
check "fetch: a higher revision is written to the flash" '[ $rc = 3 ] && cmp -s "$P/uImage" "$T/dev/mtd2"'
# the button reader of the start system ends with it (seen on the box: sh, dd,
# od and head of it still ran in the system)
cat > "$T/keystop.sh" <<X
. $INIT
( sleep 300 | cat ) & KEYW=\$!
sleep 0.5; kids=\$(grep -l "^[0-9]* (.*) [A-Z] \$KEYW " /proc/[0-9]*/stat 2>/dev/null | cut -d/ -f3 | tr '\n' ' ')
key_stop; sleep 0.5
for p in \$KEYW \$kids; do grep -q "^[0-9]* (.*) [^Z] " /proc/\$p/stat 2>/dev/null && echo "alive \$p"; done
[ -n "\$kids" ] && echo "had-children"
X
# as on the box: the reader reads in a command substitution (its dd, od and
# head are grandchildren), and key_held runs before key_stop
cat > "$T/keyheld.sh" <<X
. $INIT
( while :; do ev=\$(sleep 300 | cat); done ) >/dev/null 2>&1 & KEYW=\$!
sleep 0.5; all=\$KEYW; for i in 1 2 3; do for p in \$all; do all="\$all \$(grep -l "^[0-9]* (.*) [A-Z] \$p " /proc/[0-9]*/stat 2>/dev/null | cut -d/ -f3 | tr '\n' ' ')"; done; done
key_held; key_stop; sleep 0.5
# a process that has ended but is not reaped yet (Z) counts as gone
n=0; for p in \$all; do grep -q "^[0-9]* (.*) [^Z] " /proc/\$p/stat 2>/dev/null && n=\$((n + 1)); done
echo "\$(echo \$all | wc -w) \$n"
X
kh=$(SHAREOS_ROOT=$R SHAREOS_INIT_ROOT=$R sh "$T/keyheld.sh" 2>/dev/null)
check "start: after the button was asked, no part of its reader stays behind" '[ "${kh% *}" -ge 4 ] && [ "${kh#* }" = 0 ]' "processes, still running: $kh"
check "start: the button reader is ended while /proc is still there" 'awk "/^key_stop\$/ { k = NR } /^umount \\/proc/ { u = NR } END { exit !(k && u && k < u) }" "$TOP/board/dlink/dns323/initramfs/init"'
check "start: the button reader and what it started are ended before the system takes over" '[ "$(SHAREOS_ROOT=$R SHAREOS_INIT_ROOT=$R sh "$T/keystop.sh" 2>/dev/null)" = had-children ] && sed -n "/^key_stop\$/,/^exec switch_root/p" "$TOP/board/dlink/dns323/initramfs/init" | grep -q "^exec switch_root"'
check "build: the revision goes into the start system and into the package" 'grep -q "shareos-start-rev" "$TOP/board/dlink/dns323/build.sh" && grep -q "SHAREOS_START_REV" "$TOP/board/dlink/dns323/build.sh" && grep -q "start-rev" "$TOP/board/dlink/dns323/initramfs/init"'
check "kernel: every box has ACLs, the rights on a share (SMB refused every write on the DNS-323 without them)" '! grep -L "^CONFIG_EXT4_FS_POSIX_ACL=y" "$TOP"/board/dlink/dns320l/linux.fragment "$TOP"/board/dlink/dns323/linux.fragment "$TOP"/board/dlink/octeon/linux.fragment | grep -q .'
check "START_REV names the sources of kernel and start system (see start-sources.sh when this fails)" '[ "$(sh "$TOP/board/dlink/dns323/start-sources.sh")" = "$(sed -n "s/^sources=//p" "$TOP/board/dlink/dns323/START_REV")" ] && grep -qE "^rev=[0-9]+$" "$TOP/board/dlink/dns323/START_REV"'
printf 'SHAREOS_VERSION="0.3.0"\nSHAREOS_FWNAME="DNS-323-Lite"\n' > "$P/shareos-release"
uimg "ShareOS-0.3.0 Lite, kernel" KERNEL1 "$P/uImage"; uimg "ShareOS-0.3.0 Lite, initrd" INITRD1 "$P/urootfs"; rm -f "$T/src"/*.tar; pack DNS-323-Lite
printf 'SHAREOS_VERSION="0.3.0-beta.1"\nSHAREOS_FWNAME="DNS-320L-rev-Ax"\n' > "$T/release"
uimg "ShareOS-0.3.0-beta.1 Lite, kernel" KERNEL0 "$T/dev/mtd2"; fetch; rc=$?
check "fetch: a newer package is written as before" '[ $rc = 3 ] && cmp -s "$P/uImage" "$T/dev/mtd2"'

check "start: the reset button held down is seen in the first event" 'init "key_reset_down \"0000000 1 2 3 4 1 408 1 0\""'
check "start: other keys and a released button are not" '! init "key_reset_down \"0000000 1 2 3 4 1 116 1 0\"" && ! init "key_reset_down \"0000000 1 2 3 4 1 408 0 0\"" && ! init "key_reset_down \"0000000 1 2 3 4 0 0 0 0\""'
check "start: the button makes the box start from RAM although a disk has a system" 'sed -n "/^key_watch\$/,/^fi\$/p" "$INIT" | grep -A2 "if key_held" | grep -q "REASON=button; signal ack; LIVE=1"'
check "start: a volume that cannot be mounted is no dead end (RAM, not rescue)" '! grep -q "rescue \"cannot mount the system volume" "$INIT" && grep -q "REASON=mount; return 1" "$INIT" && grep -q "REASON=modules; return 1" "$INIT"'
check "start: an ext4 drive that cannot be read is named as the reason" '[ "$(init "candidates() { echo md127; }; is_ext4() { :; }; mount() { return 1; }; find_system 2>/dev/null; echo \$? \$REASON \$VOLDEV" | tail -n 1)" = "1 mount /dev/md127" ]'
check "start: disks without ext4 give no such reason" '[ "$(init "candidates() { echo sda1; }; is_ext4() { return 1; }; find_system; echo \$?/\$REASON/\$VOLDEV" | tail -n 1)" = "1//" ]'
check "rescue: a stick that is plugged in is noticed" 'init "disk_added \"sda sdb \" \"sda sdb sdc \"" && ! init "disk_added \"sda sdb \" \"sda sdb \"" && ! init "disk_added \"sda sdb sdc \" \"sda sdb \"" && init "disk_added \"\" \"sda \""'
check "rescue: a stick plugged in while GitHub was tried is new, too" 'grep -q "LOG.disks" "$FETCH" && sed -n "/^wait_package()/,/^}/p" "$INIT" | grep -q "lite-fetch.disks"'
check "rescue: the stick is searched without a second try on GitHub" 'sed -n "/^wait_package()/,/^}/p" "$INIT" | grep -q "FI_LOCAL_ONLY=1 shareos-lite-fetch" && grep -q "FI_LOCAL_ONLY" "$FETCH"'
check "fetch: members of an array, swap and disks with partitions are not tried" 'sed -n "/^find_local()/,/^}/p" "$FETCH" | grep -q "linux_raid_member|swap) continue" && sed -n "/^find_local()/,/^}/p" "$FETCH" | grep -q "holders"'
check "start: the reason is told for each case" '[ "$(init "REASON=button; live_why")" = "reset button held at the start – the disks stay as they are" ] && init "REASON=mount; VOLDEV=/dev/md127; live_why" | grep -q "/dev/md127) cannot be mounted" && [ "$(init live_why)" = "no ShareOS system on a disk" ]'
check "start: the web interface gets the reason" 'grep -q "echo \"\${REASON:-none} \${VOLDEV#/dev/}\" > /mnt/rw/live-reason" "$INIT"'

LD=$T/leds; mkdir -p "$LD/left:amber" "$LD/right:amber" "$T/run"
for l in left right; do echo timer > "$LD/$l:amber/trigger"; echo 0 > "$LD/$l:amber/brightness"; done
sig() { SHAREOS_ROOT=$R SHAREOS_LEDS=$LD SHAREOS_INIT_RUN=$T/run sh -c ". $SHAREOS_BOARD_LIB; board_detect; . $SHAREOS_SIGNAL_LIB; $*"; }
seen() { n=0 out=; while [ $n -lt 12 ]; do out="$out$(cat "$LD/left:amber/brightness")$(cat "$LD/right:amber/brightness") "; sleep 0.1; n=$((n+1)); done; echo "$out"; }
sig "signal broken; sleep 1.4" & sp=$!; sleep 0.1; o=$(seen); wait $sp
check "LEDs: a drive that cannot be used blinks left and right in turn" 'echo "$o" | grep -q "10 " && echo "$o" | grep -q "01 " && ! echo "$o" | grep -q "11 "' "$o"
kill "$(cat "$T/run/lite-signal.pid")" 2>/dev/null
sig "signal flash; sleep 1.4" & sp=$!; sleep 0.1; o=$(seen); wait $sp
check "LEDs: writing the flash blinks both together" 'echo "$o" | grep -q "11 " && echo "$o" | grep -q "00 " && ! echo "$o" | grep -q "10 "' "$o"
sig "signal off"
check "LEDs: off stops the sign and frees the LEDs" '[ ! -e "$T/run/lite-signal.pid" ] && [ "$(cat "$LD/left:amber/brightness")$(cat "$LD/right:amber/brightness")" = 00 ] && [ "$(cat "$LD/left:amber/trigger")" = none ]'
check "fetch: the flash sign is set before the flash is written" 'grep -B1 -A8 "signal flash" "$FETCH" | grep -q flash_part'
check "build: the LED signs are packed into the start system" 'grep -q "lite-signal.sh" "$TOP/board/dlink/dns323/build.sh"'

echo; echo "$pass passed, $failed failed"
[ $failed = 0 ]

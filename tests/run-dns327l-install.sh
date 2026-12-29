#!/bin/bash
#
# The installation of the DNS-327L in QEMU with a simulated NAND flash (same
# partitions, same bad blocks as the box of #61): refusals, a stop in the
# middle, a flash page that fails, the installation, and a start from what is
# in the flash afterwards, read the way the boot loader reads it.
#
#   QEMU=1 INSTALL=1 board/dlink/dns327l/build-ram.sh <linux> <…DNS-320L…sysupgrade.tar> <outdir>
#   tests/run-dns327l-install.sh <outdir> [<…DNS-327L…sysupgrade.tar>]
#
# With a package (build.sh, FILES=<outdir>) an update with it follows.
#
# Needs qemu-system-arm, dtc (fdtput), python3, sshpass, cpio, curl.
#
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
O=$(cd "$1" && pwd); T=$(mktemp -d); PASS=0; FAIL=0; PIDS=()
trap 'for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null; done; rm -rf "$T"' EXIT
check() { if eval "$2" >/dev/null 2>&1; then echo "PASS $1"; PASS=$((PASS+1)); else echo "FAIL $1"; FAIL=$((FAIL+1)); fi; }
SSH=${SSH:-12330}; TFTP=${TFTP:-16979}
M="-M virt,highmem=off,gic-version=2 -cpu cortex-a15 -m 768"
# 1024 blocks: u-boot uImage ramdisk image mini-firmware config my-dlink; the
# bad blocks of the box; page 3 of the second block of ramdisk fails later
NAND="nandsim.id_bytes=0xec,0xf1,0x00,0x15 nandsim.parts=40,40,40,624,120,80,80 nandsim.badblocks=264,870"
WEAK="nandsim.weakpages=5187:1"

# shellcheck disable=SC2086
qemu-system-arm $M -machine "dumpdtb=$T/v.dtb" -nographic >/dev/null 2>&1
fdtput -t s "$T/v.dtb" / model "D-Link DNS-327L"
PW=shareos; WEB=${WEB:-18327}
box() { sshpass -p "$PW" ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5 -p "$SSH" root@127.0.0.1 "$@"; }
web() { curl -s -m 5 "http://127.0.0.1:$WEB/" | grep -qi shareos; }
rpc() {   # method json – of shareos.setup, before anybody has signed in
	curl -s -m 20 -H 'Content-Type: application/json' "http://127.0.0.1:$WEB/ubus" \
		-d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"call\",\"params\":[\"00000000000000000000000000000000\",\"shareos.setup\",\"$1\",$2]}"
}
READY="box true"
start() {   # kernel initrd console append [more]
	local k=$1 i=$2 c=$3 a=$4; shift 4
	# shellcheck disable=SC2086
	qemu-system-arm $M -kernel "$k" -initrd "$i" -dtb "$T/v.dtb" -append "console=ttyAMA0 panic=-1 $a" \
		-no-reboot -display none -monitor none -serial "file:$c" \
		-netdev "user,id=n,hostfwd=tcp:127.0.0.1:$SSH-:22,hostfwd=tcp:127.0.0.1:$WEB-:80" -device virtio-net-device,netdev=n "$@" &
	QPID=$!; PIDS+=("$QPID")
	for _ in $(seq 1 100); do $READY 2>/dev/null && return 0; kill -0 "$QPID" 2>/dev/null || return 1; sleep 2; done
	return 1
}
strip() { dd if="$1" of="$2" bs=64 skip=1 status=none; }   # U-Boot's header

# --- 1. the rescue system, started from memory ---------------------------------
mkdir "$T/pc"; cp "$O"/{kernel327,start327,system327,install327} "$T/pc/"
strip "$O/start327" "$T/i"
start "$O/kbuild/arch/arm/boot/zImage" "$T/i" "$T/console" "shareos.rescue $NAND $WEAK"
python3 "$HERE/tftp-server.py" "$T/pc" "$TFTP" & PIDS+=($!)
check "rescue system runs, seven flash partitions" "[ \"\$(box 'grep -c ^mtd /proc/mtd')\" = 7 ]"
# what Alt-F has there
box 'head -c 2000000 /dev/urandom > /tmp/a; head -c 3000000 /dev/urandom > /tmp/b
	nandwrite -q -p /dev/mtd1 /tmp/a; nandwrite -q -p /dev/mtd2 /tmp/b; nandwrite -q -p /dev/mtd3 /tmp/b; rm /tmp/a /tmp/b'
sum() { box "for m in $1; do nanddump -q --bb=skipbad /dev/mtd\$m; done | sha256sum" | cut -c1-64; }
altf=$(sum "1 2"); all=$(sum "1 2 3"); others=$(sum "0 4 5 6")
box "tftp -g -r install327 10.0.2.2 $TFTP"
inst() { echo "$1" | box "INSTALL_PORT=$TFTP sh install327 10.0.2.2" > "$T/out" 2>&1; }

inst yes; rc=$?
check "another answer than INSTALL: nothing written" "[ $rc = 1 ] && grep -q 'Nothing was written' $T/out && [ \"\$(sum '1 2 3')\" = '$all' ]"
printf x | dd of="$T/pc/start327" bs=1 seek=5000 conv=notrunc status=none
inst INSTALL; rc=$?
check "damaged file: refused, nothing written" "[ $rc = 1 ] && grep -q 'STOPPED: start327 is damaged' $T/out && [ \"\$(sum '1 2 3')\" = '$all' ]"
cp "$O/start327" "$T/pc/"
rm "$T/pc/system327"; inst INSTALL; rc=$?
check "file missing on the PC: refused" "[ $rc = 1 ] && grep -q 'STOPPED: system327 cannot be fetched' $T/out"
cp "$O/system327" "$T/pc/"

# power cut while the system is written: everything is killed
box "(while ! pidof ubiupdatevol; do :; done; kill -9 \$(pidof ubiupdatevol); touch /tmp/was-cut) >/dev/null 2>&1 &
	echo INSTALL | INSTALL_PORT=$TFTP sh install327 10.0.2.2" > "$T/cut" 2>&1
check "cut off while the system is written: stops there, says that Alt-F still starts" "box '[ -e /tmp/was-cut ]' && grep -q 'STOPPED: the system could not be written' $T/cut && grep -q 'Alt-F still starts' $T/cut"
check "... kernel and start system of Alt-F are untouched" "[ \"\$(sum '1 2')\" = '$altf' ]"

inst INSTALL; rc=$?
check "installation after that: done" "[ $rc = 0 ] && grep -q '^DONE' $T/out"
check "three parts read back" "[ \$(grep -c '^OK    .*read back' $T/out) = 3 ]"
check "the failing flash page: its block was marked bad and left out" "[ \"\$(box cat /sys/class/mtd/mtd2/bad_blocks)\" = 1 ]"
check "boot loader, rescue firmware, settings of Alt-F: unchanged" "[ \"\$(sum '0 4 5 6')\" = '$others' ]"
check "the boot loader partition cannot be written" "! box 'flash_erase -q /dev/mtd0 0 1'"
check "log on the PC" "grep -q '^DONE' $T/pc/dns327l-install.txt"

# --- 2. start from the flash -----------------------------------------------------
# U-Boot: nand read.e 4 MB of uImage, 3 MB of ramdisk, bad blocks left out
box 'nanddump -q --bb=skipbad /dev/mtd1 | head -c 4194304' > "$T/f-kernel"
box 'nanddump -q --bb=skipbad /dev/mtd2 | head -c 3145728' > "$T/f-start"
box 'nanddump -q --bb=skipbad /dev/mtd3' > "$T/f-image"
# the last line of install327 (missing in start systems up to 0.4.0-beta.6, #327)
timeout 20 sshpass -p shareos ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -p "$SSH" root@127.0.0.1 'reboot -f' >/dev/null 2>&1
for _ in $(seq 1 20); do kill -0 "$QPID" 2>/dev/null || break; sleep 1; done
check "reboot -f restarts the rescue system" "! kill -0 $QPID && grep -q 'reboot: Restarting system' $T/console"
kill "$QPID" 2>/dev/null; wait "$QPID" 2>/dev/null
check "kernel and start system as the boot loader reads them" \
	"cmp -n \$(stat -c %s $O/kernel327) $T/f-kernel $O/kernel327 && cmp -n \$(stat -c %s $O/start327) $T/f-start $O/start327"
size() { echo $((0x$(dd if="$1" bs=1 skip=12 count=4 status=none | od -An -tx1 | tr -d ' \n'))); }
# without the device tree of the box behind the kernel: QEMU has its own
Z=$O/kbuild/arch/arm/boot/zImage
[ "$(size "$T/f-kernel")" = $(($(stat -c %s "$Z") + $(stat -c %s "$O/armada-370-dns327l.dtb"))) ] || echo "note: unexpected size of the kernel in the flash"
tail -c +65 "$T/f-kernel" | head -c "$(stat -c %s "$Z")" > "$T/k2"
tail -c +65 "$T/f-start" | head -c "$(size "$T/f-start")" > "$T/i2"
# the simulated flash is empty after a restart: fill it before the start system
mkdir "$T/pre"; cat > "$T/pre/pre-init" <<'P'
#!/bin/sh
export PATH=/sbin:/bin:/usr/sbin:/usr/bin
mount -t proc proc /proc; mount -t sysfs sysfs /sys; mount -t devtmpfs devtmpfs /dev
dd if=/dev/vda bs=131072 2>/dev/null | nandwrite -q -p /dev/mtd3 - >/dev/null 2>&1
umount /dev /sys /proc
exec /init
P
chmod +x "$T/pre/pre-init"
# padded to 4 bytes between the two archives
{ (cd "$T/pre" && echo pre-init | cpio -o -H newc --quiet); cat "$T/i2"; } > "$T/i3"
# a new box: nobody signs in with the factory password, somebody at the box
# plugs in a USB device and chooses a password in the web interface
READY=web
start "$T/k2" "$T/i3" "$T/console2" "root=/dev/ram rdinit=/pre-init $NAND" -drive "file=$T/f-image,format=raw,if=none,id=v" -device virtio-blk-device,drive=v \
	-device qemu-xhci,id=xhci -qmp "unix:$T/qmp,server=on,wait=off"
READY="box true"
check "starts from the flash: web interface answers" web
check "new box: waits to be claimed" "rpc claim_state '{}' | grep -q '\"unclaimed\": *true'"
check "new box: root / shareos is refused" "! box true"
check "new box: no password from the network alone" "rpc claim '{\"password\":\"Test-327-claim\"}' | grep -q 'press the USB'"
sleep 100   # USB devices count from 90 seconds after the start
python3 - "$T/qmp" <<'P'
import json, socket, sys
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); f = s.makefile("rw")
f.readline()
for c in ({"execute": "qmp_capabilities"},
          {"execute": "device_add", "arguments": {"driver": "usb-kbd", "bus": "xhci.0", "id": "stick"}}):
    f.write(json.dumps(c) + "\n"); f.flush(); print(f.readline().strip())
P
for _ in $(seq 1 20); do rpc claim_state '{}' | grep -q '"window": *true' && break; sleep 1; done
check "USB device plugged in: the box can be claimed" "rpc claim '{\"password\":\"Test-327-claim\"}' | grep -q '\"ok\"'"
PW=Test-327-claim
check "sign-in with the password chosen" "box true"
check "the box takes part in multicast (IGMP)" "box test -e /proc/net/igmp"
check "system from UBI, settings in the flash" "box 'grep -q \"^/dev/ubiblock0_[0-9]* /rom squashfs\" /proc/mounts && grep -q \" /overlay ubifs rw\" /proc/mounts'"
check "version of the installation" "box cat /etc/shareos-release | grep -q \"\$(sed -n 's/^# DNS-327L: installs ShareOS \\([^ ]*\\) .*/\\1/p' $O/install327)\""
check "settings can be written" "box 'touch /etc/config/x327 && sync && [ -e /overlay/upper/etc/config/x327 ]'"
check "nothing of the test images is in it" "box '[ ! -e /etc/init.d/S19readonly ] && [ ! -e /usr/sbin/check327 ]'"
check "web interface answers" "box 'wget -q -O /dev/null http://127.0.0.1/'"
check "no error" "! grep -Eqi 'oops|kernel panic|undefined instruction|segfault|RESCUE MODE|UBIFS error|ubi0 error' $T/console2"

# --- 3. an update, the way of System - Firmware - Install firmware file -----------
if [ -n "${2:-}" ]; then
	mkdir "$T/up"; tar -xf "$2" -C "$T/up"
	sed -i 's/^SHAREOS_VERSION=.*/SHAREOS_VERSION="9.9.9"/' "$T/up/shareos-release"
	(cd "$T/up" && tar -cf ../up.tar uImage urootfs rootfs.squashfs shareos-release SHA256SUMS)
	box 'cat > /tmp/up.tar' < "$T/up.tar"
	check "update: package accepted for this box" "box 'shareos-update local /tmp/up.tar' | grep -q '\"state\": *\"ready\"'"
	box 'shareos-update apply local unsigned' > "$T/apply" 2>&1
	check "update: kernel and start system written, system staged" \
		"grep -q '\"state\": *\"flashed\"' $T/apply && box '[ -s /overlay/upgrade/rootfs.squashfs ]'"
	box 'sync; mount -o remount,ro /overlay 2>/dev/null; sync'
	box 'nanddump -q --bb=skipbad /dev/mtd1 | head -c 4194304' > "$T/f-kernel"
	box 'nanddump -q --bb=skipbad /dev/mtd2 | head -c 3145728' > "$T/f-start"
	box 'nanddump -q --bb=skipbad /dev/mtd3' > "$T/f-image"
	kill "$QPID"; wait "$QPID" 2>/dev/null
	check "update: the flash holds the new kernel and start system" \
		"cmp -n \$(stat -c %s $T/up/uImage) $T/f-kernel $T/up/uImage && cmp -n \$(stat -c %s $T/up/urootfs) $T/f-start $T/up/urootfs"
	tail -c +65 "$T/f-start" | head -c "$(size "$T/f-start")" > "$T/i2"
	{ (cd "$T/pre" && echo pre-init | cpio -o -H newc --quiet); cat "$T/i2"; } > "$T/i3"
	start "$T/k2" "$T/i3" "$T/console3" "root=/dev/ram rdinit=/pre-init $NAND" -drive "file=$T/f-image,format=raw,if=none,id=v" -device virtio-blk-device,drive=v
	check "update: the start system installed the staged system" "box cat /overlay/upgrade-result | grep -qx 'ok 9.9.9'"
	check "update: the settings are still there" "box '[ -e /etc/config/x327 ]'"
	check "update: no error" "! grep -Eqi 'oops|kernel panic|RESCUE MODE|UBIFS error|ubi0 error' $T/console3"
fi
[ "${SHOW:-0}" = 1 ] && { cat "$T/out"; echo ==== cut; cat "$T/cut"; echo ==== log; cat "$T/pc/dns327l-install.txt"; echo ==== boot; tail -45 "$T/console2"; }
echo; echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]

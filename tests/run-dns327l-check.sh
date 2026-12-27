#!/bin/bash
#
# The parts of the DNS-327L as the flash will hold them, started in QEMU with
# the system from TFTP (shareos.netroot), and "check327" on a made-up flash:
# everything right, one damaged part, a PC that takes no files.
#
#   QEMU=1 board/dlink/dns327l/build-ram.sh <linux> <…DNS-320L…sysupgrade.tar> <outdir>
#   tests/run-dns327l-check.sh <outdir>
#
# Needs qemu-system-arm, dtc (fdtput), python3, sshpass, e2fsprogs, mkimage.
#
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
O=$(cd "$1" && pwd); T=$(mktemp -d); PASS=0; FAIL=0; PIDS=()
trap 'for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null; done; rm -rf "$T"' EXIT
check() { if eval "$2" >/dev/null 2>&1; then echo "PASS $1"; PASS=$((PASS+1)); else echo "FAIL $1"; FAIL=$((FAIL+1)); fi; }
SSH=${SSH:-12328}; TFTP=${TFTP:-16969}
M="-M virt,highmem=off,gic-version=2 -cpu cortex-a15 -m 512"

# U-Boot takes the header off the start system
check "start system: load address above kernel and flash copy" "mkimage -l $O/urootfs327 | grep -q 'Load Address: 01200000'"
dd if="$O/urootfs327" of="$T/initrd" bs=64 skip=1 status=none
mkdir "$T/pc" "$T/web"; cp "$O/rootfs.squashfs" "$T/web/"
truncate -s 600M "$T/disk"; mkfs.ext4 -q -F "$T/disk"; before=$(sha256sum < "$T/disk")

# shellcheck disable=SC2086
qemu-system-arm $M -machine "dumpdtb=$T/v.dtb" -nographic >/dev/null 2>&1
fdtput -t s "$T/v.dtb" / model "D-Link DNS-327L"
# shellcheck disable=SC2086
qemu-system-arm $M -kernel "$O/kbuild/arch/arm/boot/zImage" -initrd "$T/initrd" -dtb "$T/v.dtb" \
	-append "console=ttyAMA0 panic=-1 shareos.netroot=10.0.2.2" -no-reboot -display none -monitor none -serial "file:$T/console" \
	-netdev "user,id=n,tftp=$T/web,hostfwd=tcp:127.0.0.1:$SSH-:22" -device virtio-net-device,netdev=n \
	-device virtio-scsi-device -drive "file=$T/disk,format=raw,if=none,id=d" -device scsi-hd,drive=d &
PIDS+=($!)
python3 "$HERE/tftp-server.py" "$T/pc" "$TFTP" & PIDS+=($!)
python3 "$HERE/tftp-server.py" "$T/pc" $((TFTP + 1)) ro & PIDS+=($!)
box() { sshpass -p shareos ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5 -p "$SSH" root@127.0.0.1 "$@"; }
for _ in $(seq 1 90); do box true 2>/dev/null && break; kill -0 "${PIDS[0]}" 2>/dev/null || break; sleep 2; done
check "start system of the flash fetches the system over the network" "grep -q 'network root from tftp' $T/console && grep -q 'running from RAM' $T/console"
check "the system runs from it, nothing in the flash" "box 'grep -q \"/rom squashfs\" /proc/mounts && grep -q \"tmpfs /overlay\" /proc/mounts'"
check "no kernel error" "! grep -Eqi 'oops|kernel panic|undefined instruction|segfault|RESCUE MODE' $T/console"
check "driver of the USB 3 port is in the start system" "xz -dc <(dd if=$T/initrd status=none) | cpio -t --quiet | grep xhci-pci-renesas.ko"
check "the disk is write-protected" "[ \"\$(box cat /sys/block/sda/ro)\" = 1 ]"

# a flash made of files: nanddump of the box is replaced by a copy
F=$T/flash; mkdir "$F"
pad() { truncate -s "$1" "$2"; }
cp "$O/sos327.img" "$F/mtd2"; pad 5242880 "$F/mtd2"
cp "$O/urootfs327" "$F/mtd3"; pad 5242880 "$F/mtd3"
{ printf '00:11:22:33:44:55\n' | dd bs=2048 conv=sync status=none; cat "$O/sos327.img"; } > "$F/mtd1"; pad 6291456 "$F/mtd1"
head -c 3000001 /dev/urandom > "$T/sq"
{ echo "sqimage_size=3000001; sqimage_md5s=$(md5sum "$T/sq" | cut -c1-32);" | dd bs=2048 conv=sync status=none; cat "$T/sq"; } > "$F/mtd4"; pad 4194304 "$F/mtd4"
head -c 1048576 /dev/urandom > "$F/mtd0"
cat > "$F/nanddump" <<'S'
#!/bin/sh
while [ $# -gt 0 ]; do case "$1" in -f) out=$2; shift ;; /dev/*) in=${1#/dev/} ;; esac; shift; done
cp "/tmp/flash/$in" "$out"
S
chmod +x "$F/nanddump"
cat > "$F/proc-mtd" <<'S'
dev:    size   erasesize  name
mtd0: 00100000 00020000 "u-boot"
mtd1: 00600000 00020000 "mini firmware"
mtd2: 00500000 00020000 "uImage"
mtd3: 00500000 00020000 "ramdisk"
mtd4: 00400000 00020000 "image"
S
tar -C "$T" -cf - flash | box 'tar -C /tmp -xf -'
run() { box "PATH=/tmp/flash:\$PATH CHECK_PROC_MTD=/tmp/flash/proc-mtd CHECK_PORT=$1 check327 $2"; }

run "$TFTP" "" > "$T/good" 2>&1; rc=$?
check "all fine: result OK, exit 0" "[ $rc = 0 ] && grep -q '^RESULT: everything is fine' $T/good"
check "checksums: kernel, start system, rescue firmware, packages" "[ \$(grep -c '^OK .*checksums\\? right' $T/good) = 4 ]"
check "disk: speed measured" "grep -q '^OK .*sda: read 512 MB' $T/good"
check "all five partitions on the PC, the same bytes" "for i in 0 1 2 3 4; do cmp $F/mtd\$i $T/pc/dns327l-mtd\$i-*.bin || exit 1; done"
check "checksum file and result on the PC" "(cd $T/pc && sha256sum -c dns327l-SHA256SUMS) && grep -q '^RESULT: OK' $T/pc/dns327l-check.txt"
check "no MAC address in the result" "! grep -Eiq '([0-9a-f]{2}:){5}[0-9a-f]{2}' $T/pc/dns327l-check.txt"
box 'printf x | dd of=/tmp/flash/mtd3 bs=1 seek=100000 conv=notrunc 2>/dev/null'
run "$TFTP" "" > "$T/bad" 2>&1; rc=$?
check "damaged start system: found, exit not 0" "[ $rc != 0 ] && grep -q '^FAIL  start system.*WRONG' $T/bad && grep -q '^RESULT: not everything' $T/bad"
run $((TFTP + 1)) backup > "$T/ro" 2>&1; rc=$?
check "PC takes no files: says what to do" "[ $rc != 0 ] && grep -q 'TFTP security' $T/ro"
check "the disk is unchanged" "[ \"\$(sha256sum < $T/disk)\" = '$before' ]"
[ "${SHOW:-0}" = 1 ] && { cat "$T/good" "$T/bad" "$T/ro"; tail -30 "$T/console"; }
echo; echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]

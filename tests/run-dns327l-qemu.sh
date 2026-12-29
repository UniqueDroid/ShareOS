#!/bin/bash
#
# Starts the memory test image of the DNS-327L in QEMU ("virt", ARMv7) and
# checks it over the network: the ARMv5 programs of ShareOS on an ARMv7 kernel,
# the start system, web server, login and SSH. The hardware of the box (flash,
# disks, microcontroller) does not exist there.
#
#   QEMU=1 board/dlink/dns327l/build-ram.sh <linux> <…DNS-320L…sysupgrade.tar> <outdir>
#   tests/run-dns327l-qemu.sh <outdir>
#
# Needs qemu-system-arm, dtc (fdtput), curl, python3, sshpass, e2fsprogs.
#
set -uo pipefail
O=$(cd "$1" && pwd); T=$(mktemp -d); PASS=0; FAIL=0; Q=
trap '[ -n "$Q" ] && kill "$Q" 2>/dev/null; rm -rf "$T"' EXIT
check() { if eval "$2" >/dev/null 2>&1; then echo "PASS $1"; PASS=$((PASS+1)); else echo "FAIL $1"; FAIL=$((FAIL+1)); fi; }
HTTP=${HTTP:-18327}; SSH=${SSH:-12327}
M="-M virt,highmem=off,gic-version=2 -cpu cortex-a15 -m 512"
dd if="$O/sos327.rd" of="$T/initrd" bs=64 skip=1 status=none
# the scripts of ShareOS know the box by its name in the device tree
# shellcheck disable=SC2086
qemu-system-arm $M,dumpdtb="$T/v.dtb" -nographic >/dev/null 2>&1 || qemu-system-arm -M virt,highmem=off,gic-version=2,dumpdtb="$T/v.dtb" -cpu cortex-a15 -m 512 -nographic >/dev/null 2>&1
fdtput -t s "$T/v.dtb" / model "D-Link DNS-327L"
# a disk with data, as the box may have it
truncate -s 64M "$T/disk"; mkfs.ext4 -q -F "$T/disk"; before=$(sha256sum < "$T/disk")
# shellcheck disable=SC2086
qemu-system-arm $M -kernel "$O/kbuild/arch/arm/boot/zImage" -initrd "$T/initrd" -dtb "$T/v.dtb" \
	-append "console=ttyAMA0 panic=-1" -no-reboot -display none -monitor none -serial "file:$T/console" \
	-netdev "user,id=n,hostfwd=tcp:127.0.0.1:$HTTP-:80,hostfwd=tcp:127.0.0.1:$SSH-:22" -device virtio-net-device,netdev=n \
	-device virtio-scsi-device -drive "file=$T/disk,format=raw,if=none,id=d" -device scsi-hd,drive=d &
Q=$!
for _ in $(seq 1 120); do
	kill -0 $Q 2>/dev/null || break
	curl -s -m 2 "http://127.0.0.1:$HTTP/" | grep -qi shareos && break
	sleep 2
done
sleep 15
rpc() {   # session object method json
	curl -s -m 20 -H 'Content-Type: application/json' "http://127.0.0.1:$HTTP/ubus" \
		-d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"call\",\"params\":[\"$1\",\"$2\",\"$3\",$4]}"
}
check "kernel: start system runs from memory" "grep -q 'test from memory' $T/console"
check "no kernel error, no killed program" "! grep -Eqi 'oops|kernel panic|undefined instruction|segfault|unhandled fault|STOPPED' $T/console"
check "web page answers" "curl -s -m 5 http://127.0.0.1:$HTTP/ | grep -qi shareos"
S=$(rpc 00000000000000000000000000000000 session login '{"username":"root","password":"shareos"}' | python3 -c 'import json,sys; print(json.load(sys.stdin)["result"][1]["ubus_rpc_session"])' 2>/dev/null)
check "signing in with root / shareos (test from memory: no claiming)" "[ ${#S} = 32 ]"
rpc "$S" shareos.system info '{}' > "$T/info"
check "the box is known as DNS-327L" "grep -q 'DNS-327L' $T/info"
check "SSH answers" "python3 -c \"import socket; s=socket.create_connection(('127.0.0.1',$SSH),10); s.settimeout(20); assert s.recv(40).startswith(b'SSH-2.0')\""
box() {   # command on the box
	sshpass -p shareos ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -p "$SSH" root@127.0.0.1 "$@"
}
check "the disk is write-protected" "[ \"\$(box cat /sys/block/sda/ro)\" = 1 ]"
check "the box takes part in multicast (IGMP)" "box test -e /proc/net/igmp"
box 'mkfs.ext4 -F /dev/sda; dd if=/dev/zero of=/dev/sda bs=4096 count=16; sync' > "$T/write" 2>&1
check "formatting it fails, the data is unchanged" "[ \"\$(sha256sum < $T/disk)\" = '$before' ] && [ -s $T/write ]"
# the guided test, every question answered (no hardware: only that it gets to its end)
yes y | box test327 > "$T/guided" 2>&1
check "guided test runs to its end" "grep -q '^Done. Result' $T/guided"
check "guided test: fan control runs again afterwards" "box pidof shareos-board"
[ "${SHOW:-0}" = 1 ] && cat "$T/write" "$T/guided"
[ "${SHOW:-0}" = 1 ] && { cat "$T/console"; cat "$T/info"; }
echo; echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]

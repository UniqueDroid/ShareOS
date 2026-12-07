#!/bin/bash
#
# Tests board/dlink/octeon/rootfs-overlay/usr/sbin/shareos-bank (which bank of
# the DNS-1200-05 starts) on the build host: imagecfg is a file of two
# 128 KiB blocks, nanddump/flash_erase/nandwrite are fakes that work on it
# and log, the parameter "writes" of the flash driver is a file. Checks: the
# running bank from the states, confirming only the bank the system came from,
# only the first two bytes change, the rest of the block stays, "writes" is
# set only around the write and cleared even when it fails.
#
#   tests/test-octeon-bank.sh
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
B="$TOP/board/dlink/octeon/rootfs-overlay/usr/sbin/shareos-bank"
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
R=$W/root F=$W/bin
mkdir -p "$R/proc" "$R/dev" "$R/overlay" "$R/tmp" "$R/sys/module/octeon_ndf/parameters" "$F"
cat > "$R/proc/mtd" <<'M'
dev:    size   erasesize  name
mtd0: 000c0000 00020000 "u-boot"
mtd1: 00040000 00020000 "imagecfg"
mtd2: 01e00000 00020000 "kernel1-initrd1"
mtd4: 05000000 00020000 "app1"
mtd5: 01e00000 00020000 "kernel2-initrd2"
mtd7: 05000000 00020000 "app2"
M
pass=0; fails=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; fails=$((fails+1)); fi; }

# imagecfg: "<states>2.0", then a pattern that must survive, padded with 0xff
mkcfg() {
	{ printf '%s2.0' "$1"; head -c 3000 /dev/zero | tr '\0' 'k'; } > "$W/blk"
	head -c 262144 /dev/zero | tr '\0' '\377' > "$R/dev/mtd1"
	dd if="$W/blk" of="$R/dev/mtd1" conv=notrunc 2>/dev/null
	echo N > "$R/sys/module/octeon_ndf/parameters/writes"
	: > "$W/log"
}

# fakes: the flash tools on the file, and they note the parameter
cat > "$F/nanddump" <<'S'
#!/bin/sh
echo "nanddump $* writes=$(cat $SHAREOS_ROOT/sys/module/octeon_ndf/parameters/writes)" >> "$LOG"
while [ $# -gt 1 ]; do case "$1" in -l) l=$2; shift ;; -f) f=$2; shift ;; esac; shift; done
head -c "$l" "$1" > "$f"
S
cat > "$F/flash_erase" <<'S'
#!/bin/sh
echo "flash_erase $* writes=$(cat $SHAREOS_ROOT/sys/module/octeon_ndf/parameters/writes)" >> "$LOG"
[ -f "$LOG.failerase" ] && exit 1
# as on the box: refused by the driver, but exit code 0
[ -f "$LOG.silenterase" ] && exit 0
# a reboot during the write: busybox init sends TERM to shareos-bank
[ -f "$LOG.termerase" ] && { kill -TERM "$PPID"; sleep 1; }
head -c 131072 /dev/zero | tr '\0' '\377' | dd of="$1" conv=notrunc 2>/dev/null
S
cat > "$F/nandwrite" <<'S'
#!/bin/sh
echo "nandwrite $* writes=$(cat $SHAREOS_ROOT/sys/module/octeon_ndf/parameters/writes)" >> "$LOG"
dd if="$3" of="$2" conv=notrunc 2>/dev/null
S
printf '#!/bin/sh\n:\n' > "$F/logger"
# mount -t jffs2 -o ro <R/dev/mtdblockN> <dir>: the files of $W/jffs/mtdblockN
cat > "$F/mount" <<'S'
#!/bin/sh
for a; do :; done
dev=$(eval echo "\${$(($# - 1))}")
echo "mount $*" >> "$LOG"
src=$JFFS/$(basename "$dev")
[ -d "$src" ] || exit 1
cp "$src"/* "$a"/ 2>/dev/null; exit 0
S
cat > "$F/umount" <<'S'
#!/bin/sh
rm -f "$1"/*
S
chmod 755 "$F"/*
# the box runs busybox: its tr differs from GNU's (tr -c with a class), so
# the script runs with busybox' tools when the host has busybox
if command -v busybox >/dev/null; then
	for c in tr cut sed; do ln -s "$(command -v busybox)" "$F/$c"; done
	echo "(with busybox' tr, cut and sed)"
fi
export SHAREOS_ROOT=$R LOG=$W/log PATH="$F:$PATH" JFFS=$W/jffs
# a bank: <n> <uImage name>, or <n> "" for no kernel; app with a squashfs
mkbank() {
	rm -rf "$W/jffs/mtdblock$3"; mkdir -p "$W/jffs/mtdblock$3"
	if [ -n "$2" ]; then
		{ head -c 32 /dev/zero; printf '%-32s' "$2" | tr ' ' '\0'; head -c 100 /dev/zero; } > "$W/jffs/mtdblock$3/uImage"
		printf 'rd' > "$W/jffs/mtdblock$3/uRamdisk"
	fi
	printf 'hsqs' > "$R/dev/mtd$4"
}
run() { sh "$B" "$@"; }
js() { python3 -c "import json,sys; d=json.load(sys.stdin); sys.exit(0 if ($1) else 1)"; }
cfg() { head -c 5 "$R/dev/mtd1"; }

mkcfg 01; echo app2 > "$R/overlay/shareos-bank"
check "D-Link in bank 2: image 1 runs, no trial start" "run status | js \"d['imagecfg']=='012.0' and d['running_image']==1 and not d['trial'] and d['system_bank']=='app2'\""

mkcfg 21; echo app1 > "$R/overlay/shareos-bank"
check "trial start of bank 1 (21): image 0 runs" "run status | js \"d['running_image']==0 and d['trial']\""
check "confirm: imagecfg 21 -> 10" "run confirm 2>/dev/null && [ \"\$(cfg)\" = 102.0 ]"
check "only the two state bytes changed, the rest of the block is there" "cmp -s <(tail -c +3 $W/blk) <(head -c 3005 $R/dev/mtd1 | tail -c +3) && [ \"\$(tail -c +131073 $R/dev/mtd1 | tr -d '\\377' | wc -c)\" = 0 ]"
check "one block read, erased, checked and written" "grep -c . $W/log | grep -qx 4 && grep -q '^nanddump -l 131072 -f ' $W/log && grep -q '^flash_erase $R/dev/mtd1 0 1 ' $W/log && grep -q '^nandwrite -p $R/dev/mtd1 ' $W/log"
check "\"writes\" set only for erase and write, cleared afterwards" "grep -q '^nanddump .* writes=N\$' $W/log && grep -q '^flash_erase .* writes=Y\$' $W/log && grep -q '^nandwrite .* writes=Y\$' $W/log && [ \"\$(cat $R/sys/module/octeon_ndf/parameters/writes)\" = N ]"
: > "$W/log"
check "confirmed again: nothing written" "run confirm >/dev/null && ! grep -q flash_erase $W/log && [ \"\$(cfg)\" = 102.0 ]"

mkcfg 12; echo app2 > "$R/overlay/shareos-bank"
check "trial start of bank 2 (12): confirmed as 01" "run confirm 2>/dev/null && [ \"\$(cfg)\" = 012.0 ]"

mkcfg 21; echo app2 > "$R/overlay/shareos-bank"
check "image 0 runs but the system came from app2: not confirmed" "! run confirm 2>/dev/null && [ \"\$(cfg)\" = 212.0 ] && ! grep -q flash_erase $W/log"

mkcfg 99; echo app1 > "$R/overlay/shareos-bank"
check "unknown state: not confirmed" "! run confirm 2>/dev/null && ! grep -q flash_erase $W/log"

mkcfg 21; echo app1 > "$R/overlay/shareos-bank"; touch "$W/log.failerase"
check "erase fails: error, \"writes\" cleared again" "! run confirm 2>/dev/null && [ \"\$(cat $R/sys/module/octeon_ndf/parameters/writes)\" = N ]"
rm -f "$W/log.failerase"

mkcfg 21; echo app1 > "$R/overlay/shareos-bank"; touch "$W/log.silenterase"
check "erase refused but reported as success: nothing written, imagecfg as before" "! run confirm 2>/dev/null && ! grep -q nandwrite $W/log && [ \"\$(cfg)\" = 212.0 ] && [ \"\$(cat $R/sys/module/octeon_ndf/parameters/writes)\" = N ]"
rm -f "$W/log.silenterase"

mkcfg 21; echo app1 > "$R/overlay/shareos-bank"; touch "$W/log.termerase"
check "TERM during the erase: erase, write and read-back still finish" "run confirm 2>/dev/null; [ \"\$(cfg)\" = 102.0 ] && [ \"\$(cat $R/sys/module/octeon_ndf/parameters/writes)\" = N ] && [ -z \"\$(ls $R/tmp | grep '^shareos-bank\\.[0-9]')\" ]"
rm -f "$W/log.termerase"

mkcfg 21; echo app1 > "$R/overlay/shareos-bank"
( flock 9; sleep 3 ) 9>"$R/tmp/shareos-bank.lock" & holder=$!; sleep 0.5
check "another shareos-bank holds the lock: busy, nothing written" "! run confirm 2>/dev/null && [ \"\$(cfg)\" = 212.0 ] && ! grep -q flash_erase $W/log"
wait $holder

mkcfg 21; rm "$R/sys/module/octeon_ndf/parameters/writes"
check "driver without the parameter: refused, nothing erased" "! run confirm 2>/dev/null && ! grep -q flash_erase $W/log"

# bank 2 with D-Link (kernel 2 = mtd5/mtdblock5, app2 = mtd7), ShareOS confirmed in bank 1
mkcfg 10; echo app1 > "$R/overlay/shareos-bank"
mkbank 2 "Linux-2.6.32.13-Cavium" 5 7
check "status: the other bank holds D-Link" "run status | js \"d['running_image']==0 and d['other_bank']=='dlink'\""
check "switch: bank 2 starts next (10 -> 01), only the state bytes" "run switch 2>/dev/null && [ \"\$(cfg)\" = 012.0 ] && cmp -s <(tail -c +3 $W/blk) <(head -c 3005 $R/dev/mtd1 | tail -c +3)"
check "the kernel partition was mounted read-only" "grep -q '^mount -t jffs2 -o ro $R/dev/mtdblock5 ' $W/log"
check "status after the switch: image 0 still runs, image 1 starts next" "run status | js \"d['imagecfg']=='012.0' and d['running_image']==0 and d['next_image']==1 and d['other_bank']=='dlink'\""
: > "$W/log"
check "switch again before the restart: nothing written, bank 2 stays" "run switch | grep -q 'starts from the next start on already' && [ \"\$(cfg)\" = 012.0 ] && ! grep -q flash_erase $W/log"
mkcfg 10; mkbank 2 "ShareOS 0.0-20261205-abc" 5 7
check "status: the other bank holds an older ShareOS" "run status | js \"d['other_bank']=='shareos'\""
check "switch to an older ShareOS names it" "run switch 2>&1 | grep -q 'bank 2 (shareos) starts'"
mkcfg 10; mkbank 2 "" 5 7
check "other bank without a kernel: not switched" "! run switch 2>/dev/null && [ \"\$(cfg)\" = 102.0 ] && ! grep -q flash_erase $W/log"
mkcfg 10; mkbank 2 "Linux" 5 7; printf 'xxxx' > "$R/dev/mtd7"
check "other bank without a squashfs: not switched" "! run switch 2>/dev/null && [ \"\$(cfg)\" = 102.0 ] && ! grep -q flash_erase $W/log"

# trial start after an update wrote the other bank (shareos-update)
mkcfg 10; echo app1 > "$R/overlay/shareos-bank"; mkbank 2 "ShareOS 0.0-20261206-new" 5 7
check "trial: bank 2 with ShareOS starts once (10 -> 13), only the state bytes" "run trial 2>/dev/null && [ \"\$(cfg)\" = 132.0 ] && cmp -s <(tail -c +3 $W/blk) <(head -c 3005 $R/dev/mtd1 | tail -c +3)"
mkcfg 01; echo app2 > "$R/overlay/shareos-bank"; mkbank 1 "ShareOS 0.0-20261206-new" 2 4
check "trial: bank 1 from bank 2 (01 -> 31)" "run trial 2>/dev/null && [ \"\$(cfg)\" = 312.0 ]"
mkcfg 10; echo app1 > "$R/overlay/shareos-bank"; mkbank 2 "Linux-2.6.32.13-Cavium" 5 7
check "trial: refused when the other bank holds no ShareOS" "! run trial 2>/dev/null && [ \"\$(cfg)\" = 102.0 ] && ! grep -q flash_erase $W/log"

# the outcome of an update for the web interface (/overlay/upgrade-result)
mkcfg 12; echo app2 > "$R/overlay/shareos-bank"; echo '0.3.0 app2' > "$R/overlay/upgrade-pending"; rm -f "$R/overlay/upgrade-result"
check "update started from its bank and confirmed: result ok, pending gone" "run confirm 2>/dev/null && [ \"\$(cat $R/overlay/upgrade-result)\" = 'ok 0.3.0' ] && [ ! -e $R/overlay/upgrade-pending ]"
mkcfg 10; echo app1 > "$R/overlay/shareos-bank"; echo '0.3.0 app2' > "$R/overlay/upgrade-pending"; rm -f "$R/overlay/upgrade-result"
printf '#!/bin/sh\nexit 1\n' > "$F/ip"; printf '#!/bin/sh\nexit 1\n' > "$F/pidof"; printf '#!/bin/sh\n:\n' > "$F/sleep"; chmod 755 "$F/ip" "$F/pidof" "$F/sleep"
check "back on the old bank after an update: result failed, reported at once" "run wait-confirm 2>/dev/null; grep -q '^failed 0.3.0: the new system did not start' $R/overlay/upgrade-result && [ ! -e $R/overlay/upgrade-pending ]"
rm -f "$F/ip" "$F/pidof" "$F/sleep" "$R/overlay/upgrade-result"

check "start script closes the flash writes unless an update writes" "grep -q 'shareos-update busy' $TOP/board/dlink/octeon/rootfs-overlay/etc/init.d/S98bank && grep -q 'echo N > /sys/module/octeon_ndf/parameters/writes' $TOP/board/dlink/octeon/rootfs-overlay/etc/init.d/S98bank"
check "start script confirms in the background" "grep -q 'start-stop-daemon -S -q -b -x /usr/sbin/shareos-bank -- wait-confirm' $TOP/board/dlink/octeon/rootfs-overlay/etc/init.d/S98bank"
check "waits for network and web interface for a minute" "sed -n '/^cmd_wait_confirm/,/^}/p' $B | grep -q 'pidof uhttpd' && sed -n '/^cmd_wait_confirm/,/^}/p' $B | grep -q 'ok -ge 12'"
check "network: a global address on any port, not only eth0" "sed -n '/^cmd_wait_confirm/,/^}/p' $B | grep -q 'ip -4 addr show scope global' && ! grep -q 'addr show eth0' $B"
check "mtd-utils in the OCTEON build" "grep -qx 'BR2_PACKAGE_MTD=y' $TOP/configs/shareos_octeon_defconfig"

echo
echo "$pass passed, $fails failed"
[ "$fails" = 0 ]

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
head -c 131072 /dev/zero | tr '\0' '\377' | dd of="$1" conv=notrunc 2>/dev/null
S
cat > "$F/nandwrite" <<'S'
#!/bin/sh
echo "nandwrite $* writes=$(cat $SHAREOS_ROOT/sys/module/octeon_ndf/parameters/writes)" >> "$LOG"
dd if="$3" of="$2" conv=notrunc 2>/dev/null
S
printf '#!/bin/sh\n:\n' > "$F/logger"
chmod 755 "$F"/*
export SHAREOS_ROOT=$R LOG=$W/log PATH="$F:$PATH"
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

mkcfg 21; rm "$R/sys/module/octeon_ndf/parameters/writes"
check "driver without the parameter: refused, nothing erased" "! run confirm 2>/dev/null && ! grep -q flash_erase $W/log"

check "start script confirms in the background" "grep -q 'start-stop-daemon -S -q -b -x /usr/sbin/shareos-bank -- wait-confirm' $TOP/board/dlink/octeon/rootfs-overlay/etc/init.d/S98bank"
check "waits for network and web interface for a minute" "sed -n '/^cmd_wait_confirm/,/^}/p' $B | grep -q 'pidof uhttpd' && sed -n '/^cmd_wait_confirm/,/^}/p' $B | grep -q 'ok -ge 12'"
check "mtd-utils in the OCTEON build" "grep -qx 'BR2_PACKAGE_MTD=y' $TOP/configs/shareos_octeon_defconfig"

echo
echo "$pass passed, $fails failed"
[ "$fails" = 0 ]

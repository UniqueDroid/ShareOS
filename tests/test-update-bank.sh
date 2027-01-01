#!/bin/bash
#
# Host test for shareos-update on a box with two banks (DNS-1200-05): an
# uploaded bundle (kernel.jffs2, rootfs.squashfs) is written into the bank
# that is not running – both partitions erased, written and read back while
# the flash driver's "writes" is set – and that bank is started once
# (shareos-bank trial). Flash partitions are plain files, the flash tools and
# shareos-bank are shell stand-ins.
#
#   tests/test-update-bank.sh <ucode-binary>
#
set -u
UCODE=$(realpath "${1:?ucode binary}")
TOP=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT="$TOP/src/shareos-core/usr/sbin/shareos-update"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
ROOT=$T/root B=$T/bin
FWN=DNS-1200-05-rev-Ax
KSIZE=$((4 * 1048576)) ASIZE=$((8 * 1048576))

mkdir -p "$ROOT/etc/config" "$ROOT/tmp/sys" "$ROOT/dev" "$ROOT/overlay" "$ROOT/proc" \
	"$ROOT/sys/module/octeon_ndf/parameters" "$B"
cp "$TOP/src/shareos-core/etc/config/shareos" "$ROOT/etc/config/"
printf 'SHAREOS_VERSION="0.3.0-beta.20"\nSHAREOS_BOARD="octeon"\nSHAREOS_FWNAME="%s"\n' $FWN > "$ROOT/etc/shareos-release"
# no device tree on this box: the model comes from board.sh (/tmp/sys/board.env)
printf 'BOARD_ID="dns1200"\nBOARD_NAME="D-Link DNS-1200-05 rev A"\nBOARD_FWNAME="%s"\nBOARD_MODEL="DNS-1200-05"\n' $FWN > "$ROOT/tmp/sys/board.env"
printf 'dev:    size   erasesize  name
mtd1: 00040000 00020000 "imagecfg"
mtd2: %08x 00020000 "kernel1-initrd1"
mtd4: %08x 00020000 "app1"
mtd5: %08x 00020000 "kernel2-initrd2"
mtd6: 00a00000 00020000 "cfg2"
mtd7: %08x 00020000 "app2"
' $KSIZE $ASIZE $KSIZE $ASIZE > "$ROOT/proc/mtd"
echo "overlay / overlay rw 0 0" > "$ROOT/proc/mounts"
blank() { head -c "$2" /dev/zero | tr '\0' '\377' > "$ROOT/dev/$1"; }
fresh() { blank mtd2 $KSIZE; blank mtd4 $ASIZE; blank mtd5 $KSIZE; blank mtd7 $ASIZE; : > "$T/log"; echo N > "$ROOT/sys/module/octeon_ndf/parameters/writes"; }

# flash tools on the files; each notes the driver's parameter
W="$ROOT/sys/module/octeon_ndf/parameters/writes"
cat > "$B/flash_erase" <<EOF
#!/bin/sh
# flash_erase -q <dev> 0 0: the whole partition
echo "flash_erase \$2 writes=\$(cat $W)" >> $T/log
head -c "\$(stat -c %s "\$2")" /dev/zero | tr '\\000' '\\377' > "\$2.e" && mv "\$2.e" "\$2"
EOF
cat > "$B/nandwrite" <<EOF
#!/bin/sh
# nandwrite -q -p <dev> <file>
echo "nandwrite \$3 \$(basename "\$4") writes=\$(cat $W)" >> $T/log
dd if="\$4" of="\$3" conv=notrunc status=none
EOF
cat > "$B/nanddump" <<'EOF'
#!/bin/sh
# nanddump -q -l <len> -f <out> <dev>
head -c "$3" "$6" > "$5"
EOF
# shareos-bank: status from $T/bank.json, "trial" noted (fails with $T/trial-fails)
cat > "$B/shareos-bank" <<EOF
#!/bin/sh
case "\$1" in
	status) cat $T/bank.json ;;
	trial) echo "trial writes=\$(cat $W)" >> $T/log; [ ! -e $T/trial-fails ] || { echo "imagecfg was not erased" >&2; exit 1; } ;;
esac
EOF
chmod 755 "$B"/*
bank() { # <running image> <trial true|false>
	printf '{"imagecfg":"x","running_image":%s,"trial":%s}\n' "$1" "$2" > "$T/bank.json"
}

# bundle <name> <version> [fwname] [kernel bytes] [jffs2|uimage]
bundle() {
	local d=$T/b/$1 fw=${3:-$FWN} ks=${4:-3000000}
	rm -rf "$d"; mkdir -p "$d"
	if [ "${5:-jffs2}" = jffs2 ]; then
		{ printf '\031\205\340\001'; head -c "$ks" /dev/urandom; } > "$d/kernel.jffs2"
	else
		head -c "$ks" /dev/urandom > "$d/kernel.jffs2"
	fi
	{ printf hsqs; head -c 5000000 /dev/urandom; } > "$d/rootfs.squashfs"
	printf 'SHAREOS_VERSION="%s"\nSHAREOS_BOARD="octeon"\nSHAREOS_FWNAME="%s"\n' "$2" "$fw" > "$d/shareos-release"
	(cd "$d" && sha256sum kernel.jffs2 rootfs.squashfs > SHA256SUMS && tar -cf "$T/$1.tar" kernel.jffs2 rootfs.squashfs shareos-release SHA256SUMS)
}
upload() { cp "$T/$1.tar" "$ROOT/tmp/up.tar"; run local "$ROOT/tmp/up.tar" >/dev/null; }

pass=0; failed=0
run() { PATH="$B:$PATH" SHAREOS_ROOT=$ROOT SHAREOS_BANK="$B/shareos-bank" "$UCODE" -S "$SCRIPT" "$@" 2>&1; }
check() { # name, json, python expression on d
	if printf '%s' "$2" | python3 -c "import json,sys; d=json.loads(sys.stdin.read()); sys.exit(0 if ($3) else 1)" 2>/dev/null; then
		echo "PASS  $1"; pass=$((pass+1))
	else
		echo "FAIL  $1"; echo "      output: $2"; failed=$((failed+1))
	fi
}
ok() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; failed=$((failed+1)); fi; }

bundle good 0.3.0-beta.21
fresh; bank 0 false; upload good
o=$(run apply local)
check "running bank 1: the update goes to bank 2, which starts once" "$o" "d['state']=='flashed' and d['flashed']['bank']==2"
ok "kernel2-initrd2 and app2 written, bank 1 untouched" "cmp -s -n \$(stat -c %s $T/b/good/kernel.jffs2) $T/b/good/kernel.jffs2 $ROOT/dev/mtd5 && cmp -s -n \$(stat -c %s $T/b/good/rootfs.squashfs) $T/b/good/rootfs.squashfs $ROOT/dev/mtd7 && [ -z \"\$(tr -d '\\377' < $ROOT/dev/mtd2)\" ] && [ -z \"\$(tr -d '\\377' < $ROOT/dev/mtd4)\" ]"
ok "each partition erased completely before it is written (no old JFFS2 nodes)" "grep -q \"^flash_erase $ROOT/dev/mtd5 \" $T/log && grep -q \"^flash_erase $ROOT/dev/mtd7 \" $T/log && [ \$(grep -n \"flash_erase $ROOT/dev/mtd5\" $T/log | cut -d: -f1) -lt \$(grep -n \"nandwrite $ROOT/dev/mtd5\" $T/log | cut -d: -f1) ]"
ok "\"writes\" set for erase and write, cleared before the trial start" "! grep -E '^(flash_erase|nandwrite).*writes=N' $T/log && grep -q '^trial writes=N' $T/log && [ \"\$(cat $W)\" = N ]"
ok "the outcome is reported after the next start (upgrade-pending)" "[ \"\$(cat $ROOT/overlay/upgrade-pending)\" = '0.3.0-beta.21 app2' ]"
echo app1 > "$ROOT/overlay/shareos-bank"
check "status: restart pending" "$(run status)" "d.get('pending_reboot') and 'trial' not in d"
echo app2 > "$ROOT/overlay/shareos-bank"; mv "$ROOT/tmp/shareos-update" "$T/state.keep"
check "status: restarted, the new system runs but is not confirmed: no restart asked for" "$(run status)" "d.get('trial') is True and 'pending_reboot' not in d and 'last_upgrade' not in d"
mv "$ROOT/overlay/upgrade-pending" "$T/pending.keep"; echo 'ok 0.3.0-beta.21' > "$ROOT/overlay/upgrade-result"
check "status: confirmed: only the result" "$(run status)" "d['last_upgrade']=='ok 0.3.0-beta.21' and 'trial' not in d and 'pending_reboot' not in d"
rm "$ROOT/overlay/upgrade-result" "$ROOT/overlay/shareos-bank"; mv "$T/pending.keep" "$ROOT/overlay/upgrade-pending"; rm -rf "$ROOT/tmp/shareos-update"; mv "$T/state.keep" "$ROOT/tmp/shareos-update"

fresh; bank 1 false; rm -f "$ROOT/overlay/upgrade-pending"; upload good
o=$(run apply local)
check "running bank 2: the update goes to bank 1" "$o" "d['state']=='flashed' and d['flashed']['bank']==1"
ok "kernel1-initrd1 and app1 written" "cmp -s -n \$(stat -c %s $T/b/good/kernel.jffs2) $T/b/good/kernel.jffs2 $ROOT/dev/mtd2 && [ -z \"\$(tr -d '\\377' < $ROOT/dev/mtd5)\" ] && [ \"\$(cut -d' ' -f2 $ROOT/overlay/upgrade-pending)\" = app1 ]"

fresh; bank 0 true; upload good
o=$(run apply local)
check "a start that is not confirmed yet: refused (the other bank is the way back)" "$o" "d['state']=='error' and d.get('error_kind')=='update-start-unconfirmed'"
ok "nothing written then" "[ ! -s $T/log ]"

fresh; bank 0 false; upload good; touch "$T/trial-fails"
o=$(run apply local)
check "trial start cannot be set: error" "$o" "d['state']=='error' and d.get('error_kind')=='update-bank-not-set'"
ok "\"writes\" cleared after the error" "[ \"\$(cat $W)\" = N ]"
rm -f "$T/trial-fails"

fresh; bank 0 false; bundle big 0.3.0-beta.22 $FWN $((KSIZE)); cp "$T/big.tar" "$ROOT/tmp/up.tar"
o=$(run local "$ROOT/tmp/up.tar")
check "kernel.jffs2 larger than a bank's kernel partition: refused" "$o" "d['state']=='error' and d.get('error_kind')=='update-bank-size'"

bundle notjffs 0.3.0-beta.23 $FWN 3000000 uimage; cp "$T/notjffs.tar" "$ROOT/tmp/up.tar"
o=$(run local "$ROOT/tmp/up.tar")
check "kernel.jffs2 that is no JFFS2: refused" "$o" "d['state']=='error' and d.get('error_kind')=='update-not-jffs2'"

bundle other 0.3.0-beta.24 DNS-320L-rev-Ax; cp "$T/other.tar" "$ROOT/tmp/up.tar"
o=$(run local "$ROOT/tmp/up.tar")
check "bundle of another box: refused" "$o" "d['state']=='error' and d.get('error_kind')=='update-wrong-box'"

# a DNS-320L bundle (uImage, urootfs, rootfs.squashfs) on this box
d=$T/b/m; mkdir -p "$d"; : > "$d/uImage"; : > "$d/urootfs"; printf hsqs > "$d/rootfs.squashfs"
printf 'SHAREOS_VERSION="0.3.0-beta.25"\nSHAREOS_FWNAME="%s"\n' $FWN > "$d/shareos-release"
(cd "$d" && sha256sum uImage urootfs rootfs.squashfs > SHA256SUMS && tar -cf "$ROOT/tmp/up.tar" uImage urootfs rootfs.squashfs shareos-release SHA256SUMS)
o=$(run local "$ROOT/tmp/up.tar")
check "a bundle without kernel.jffs2: refused" "$o" "d['state']=='error' and d.get('error_kind')=='update-sums-missing'"

# another model in board.env (the model check of apply)
fresh; bank 0 false; upload good
sed -i 's/BOARD_NAME=.*/BOARD_NAME="D-Link DNS-320L rev A"/' "$ROOT/tmp/sys/board.env"
o=$(run apply local)
check "board.sh names another model: refused" "$o" "d['state']=='error' and d.get('error_kind')=='update-wrong-board'"
ok "nothing written then" "[ ! -s $T/log ]"

echo
echo "test-update-bank: $pass passed, $failed failed"
[ "$failed" = 0 ]

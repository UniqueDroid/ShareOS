#!/bin/bash
#
# Host test of the small initramfs of the OCTEON boxes (board/dlink/octeon/
# initramfs/init): which bank's system it starts. mount/umount are replaced by
# a stub that "mounts" by copying a directory (<device>.d) and checks the
# options; SHAREOS_INIT_ROOT moves all paths into a test directory.
#
#   tests/test-octeon-init.sh
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
INIT=$TOP/board/dlink/octeon/initramfs/init
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }

mkdir -p "$W/bin"
cat > "$W/bin/mount" <<'EOF'
#!/bin/bash
# mount stub: -t <type> [-o <opts>] <src> <dst>  |  --move <src> <dst>
echo "mount $*" >> "$STUB_LOG"
if [ "$1" = --move ]; then
	mkdir -p "$3"; cp -a "$2/." "$3/"; rm -rf "${2:?}"/* ; exit 0
fi
t= o= pos=()
while [ $# -gt 0 ]; do
	case "$1" in
		-t) t=$2; shift 2 ;;
		-o) o=$2; shift 2 ;;
		*) pos+=("$1"); shift ;;
	esac
done
src=${pos[0]} dst=${pos[1]}
case "$t" in
	squashfs)
		[ "$o" = ro ] || { echo "squashfs not read-only: $o" >&2; exit 1; }
		[ -d "$src.d" ] || exit 1
		cp -a "$src.d/." "$dst/" ;;
	overlay)
		low=$(echo "$o" | sed -n 's/.*lowerdir=\([^,]*\).*/\1/p')
		cp -a "$low/." "$dst/" ;;
	tmpfs) ;;
	jffs2)
		# mtd:cfg2: the files of <root>/dev/cfg2.d (an erased cfg2: none)
		[ "$src" = mtd:cfg2 ] || { echo "jffs2 not by name: $src" >&2; exit 1; }
		if [ -d "$SHAREOS_INIT_ROOT/dev/cfg2.d" ]; then cp -a "$SHAREOS_INIT_ROOT/dev/cfg2.d/." "$dst/"; fi ;;
	*) exit 1 ;;
esac
EOF
cat > "$W/bin/umount" <<'EOF'
#!/bin/bash
echo "umount $*" >> "$STUB_LOG"
rm -rf "${1:?}"/*
EOF
chmod 755 "$W/bin/mount" "$W/bin/umount"

# a box: /proc/mtd with D-Link's partitions, a system per bank
box() { # <dir> <build id of the kernel> <app1: id|none|dlink> <app2: …>
	local R=$1
	rm -rf "$R"; mkdir -p "$R/proc" "$R/dev" "$R/etc"
	echo "$2" > "$R/etc/shareos-build-id"
	cat > "$R/proc/mtd" <<'EOF'
dev:    size   erasesize  name
mtd2: 01e00000 00020000 "kernel1-initrd1"
mtd3: 00a00000 00020000 "cfg1"
mtd4: 05000000 00020000 "app1"
mtd5: 01e00000 00020000 "kernel2-initrd2"
mtd6: 00040000 00020000 "cfg2"
mtd7: 05000000 00020000 "app2"
EOF
	# cfg2 (two erase blocks): erased
	head -c 262144 /dev/zero | tr '\0' '\377' > "$R/dev/mtdblock6"
	local n=4 s
	for s in "$3" "$4"; do
		: > "$R/dev/mtdblock$n"
		case "$s" in
			none) ;;
			dlink) mkdir -p "$R/dev/mtdblock$n.d/sbin"; touch "$R/dev/mtdblock$n.d/sbin/init" ;;
			*) mkdir -p "$R/dev/mtdblock$n.d/etc" "$R/dev/mtdblock$n.d/sbin"
			   echo "$s" > "$R/dev/mtdblock$n.d/etc/shareos-build-id"
			   printf '#!/bin/sh\n' > "$R/dev/mtdblock$n.d/sbin/init"
			   chmod 755 "$R/dev/mtdblock$n.d/sbin/init" ;;
		esac
		n=7
	done
}

run() { # <dir> -> output, exit code in $rc
	export STUB_LOG=$1.log; : > "$STUB_LOG"
	out=$(PATH="$W/bin:$PATH" SHAREOS_INIT_ROOT=$1 SHAREOS_INIT_NOEXEC=1 sh "$INIT" 2>&1); rc=$?
}
# cfg2 as JFFS2: <dir> <block 0> <block 1> with "jffs2", "ff" or other data each; files in <dir>/dev/cfg2.d
cfg2() {
	local R=$1 b
	: > "$R/dev/mtdblock6"
	for b in "$2" "$3"; do
		if [ "$b" = jffs2 ]; then printf '\031\205\040\003' >> "$R/dev/mtdblock6"; head -c 131068 /dev/zero >> "$R/dev/mtdblock6"
		elif [ "$b" = ff ]; then head -c 131072 /dev/zero | tr '\0' '\377' >> "$R/dev/mtdblock6"
		else printf 'D-Link' >> "$R/dev/mtdblock6"; head -c 131066 /dev/zero >> "$R/dev/mtdblock6"; fi
	done
	mkdir -p "$R/dev/cfg2.d"
}

R=$W/r
box "$R" A A B; run "$R"
[ $rc = 0 ] && echo "$out" | grep -q "system from app1" && ok "same build in app1: started from app1" || bad "app1: $rc $out"
echo "$out" | grep -q "switch_root $R/newroot /sbin/init" && ok "switches to the overlay" || bad "switch: $out"
[ "$(cat "$R/newroot/rom/etc/shareos-build-id" 2>/dev/null)" = A ] && ok "system read-only at /rom" || bad "/rom"
[ -d "$R/newroot/overlay/upper" ] && ok "writable layer at /overlay" || bad "/overlay"
grep -q "lowerdir=$R/mnt/ro,upperdir=$R/mnt/rw/upper,workdir=$R/mnt/rw/work" "$R.log" && ok "overlay of the system and the settings" || bad "overlay options"
grep -q "^mount -t jffs2 -o ro mtd:cfg2 $R/mnt/rw\$" "$R.log" && grep -q "^mount -t jffs2 mtd:cfg2 $R/mnt/rw\$" "$R.log" && ! grep -q "tmpfs" "$R.log" && ok "erased cfg2: looked at read-only, then the settings in it (JFFS2)" || bad "cfg2 not used: $(cat "$R.log")"
[ -e "$R/newroot/overlay/.shareos-settings" ] && [ -e "$R/newroot/overlay/claim" ] && ok "new settings: marked as ShareOS', the box waits to be claimed" || bad "marker/claim missing"
! grep -q mtdblock7 "$R.log" && ok "app2 not touched" || bad "app2 mounted although app1 matched"
[ "$(cat "$R/newroot/overlay/shareos-bank" 2>/dev/null)" = app1 ] && ok "records the bank: app1 (/overlay/shareos-bank)" || bad "bank not recorded for app1"

# /etc/dropbear: a leftover in the settings (a whiteout on the box; any
# non-directory here) is removed, a directory with the host keys stays
box "$R" A A B; cfg2 "$R" jffs2 jffs2; : > "$R/dev/cfg2.d/.shareos-settings"; mkdir -p "$R/dev/cfg2.d/upper/etc"; : > "$R/dev/cfg2.d/upper/etc/dropbear"; run "$R"
[ $rc = 0 ] && [ ! -e "$R/newroot/overlay/upper/etc/dropbear" ] && echo "$out" | grep -q "leftover of /etc/dropbear removed" && ok "leftover of /etc/dropbear in the settings: removed" || bad "dropbear leftover: $rc $out"
box "$R" A A B; cfg2 "$R" jffs2 jffs2; : > "$R/dev/cfg2.d/.shareos-settings"; mkdir -p "$R/dev/cfg2.d/upper/etc/dropbear"; : > "$R/dev/cfg2.d/upper/etc/dropbear/key"; run "$R"
[ -e "$R/newroot/overlay/upper/etc/dropbear/key" ] && ! echo "$out" | grep -q leftover && ok "host keys in the settings: kept" || bad "host keys lost"

# settings kept: ShareOS' JFFS2 in cfg2
box "$R" A A B; cfg2 "$R" jffs2 jffs2; : > "$R/dev/cfg2.d/.shareos-settings"; mkdir -p "$R/dev/cfg2.d/upper/etc"; echo x > "$R/dev/cfg2.d/upper/etc/hostname"; run "$R"
[ $rc = 0 ] && [ "$(cat "$R/newroot/overlay/upper/etc/hostname" 2>/dev/null)" = x ] && ! [ -e "$R/newroot/overlay/claim" ] && ok "settings of an earlier start: used, not claimed again" || bad "kept settings: $rc $out"

box "$R" A A B; cfg2 "$R" ff jffs2; : > "$R/dev/cfg2.d/.shareos-settings"; mkdir -p "$R/dev/cfg2.d/upper"; : > "$R/dev/cfg2.d/factory-reset"; run "$R"
[ $rc = 0 ] && ! [ -e "$R/newroot/overlay/factory-reset" ] && [ -e "$R/newroot/overlay/claim" ] && echo "$out" | grep -q "factory reset" && ok "factory reset: settings dropped, the box waits to be claimed" || bad "factory reset: $rc $out"

box "$R" A A B; cfg2 "$R" jffs2 jffs2; mkdir -p "$R/dev/cfg2.d/dlink"; run "$R"
[ $rc = 0 ] && echo "$out" | grep -q "not ShareOS'" && grep -q "^mount -t tmpfs" "$R.log" && ! grep -q "^mount -t jffs2 mtd:cfg2" "$R.log" && ok "JFFS2 in cfg2 with other files: only looked at, settings in RAM" || bad "foreign JFFS2: $rc $out $(cat "$R.log")"

box "$R" A A B; cfg2 "$R" jffs2 other; run "$R"
[ $rc = 0 ] && echo "$out" | grep -q "neither erased nor JFFS2" && ! grep -q "jffs2" "$R.log" && grep -q "^mount -t tmpfs" "$R.log" && ok "other data in cfg2: never mounted, settings in RAM" || bad "foreign data: $rc $out"

box "$R" A A B; cfg2 "$R" ff ff; mkdir -p "$R/sys/class/mtd/mtd6"; echo 80 > "$R/sys/class/mtd/mtd6/bad_blocks"; run "$R"
[ $rc = 0 ] && echo "$out" | grep -q "80 blocks marked bad" && ! grep -q "jffs2" "$R.log" && grep -q "^mount -t tmpfs" "$R.log" && ok "blocks of cfg2 marked bad: never mounted, settings in RAM" || bad "bad blocks: $rc $out"
rm -rf "$R/sys"

box "$R" B A B; run "$R"
[ $rc = 0 ] && echo "$out" | grep -q "system from app2" && ok "other build in app1: started from app2" || bad "app2: $rc $out"
grep -q "umount $R/mnt/ro" "$R.log" && ok "the other build was unmounted again" || bad "no umount"
[ "$(cat "$R/newroot/overlay/shareos-bank" 2>/dev/null)" = app2 ] && ok "records the bank: app2" || bad "bank not recorded for app2"

box "$R" C A B; run "$R"
[ $rc = 1 ] && echo "$out" | grep -q "no system of this build (C)" && ok "no matching build: restart" || bad "mismatch: $rc $out"
! echo "$out" | grep -q switch_root && ok "nothing started then" || bad "started a foreign system"

box "$R" A dlink none; run "$R"
[ $rc = 1 ] && ok "D-Link's system in app1, nothing in app2: restart" || bad "dlink: $rc $out"

box "$R" A none A; run "$R"
[ $rc = 0 ] && echo "$out" | grep -q "system from app2" && ok "no squashfs in app1: app2" || bad "none/app2: $rc $out"

box "$R" "" A A; run "$R"
[ $rc = 1 ] && echo "$out" | grep -q "no build id" && ok "initramfs without build id: restart" || bad "no id: $rc $out"

# the build id must come from the system of the same build, and the builder
# must put it into the initramfs
grep -q 'random/uuid > "$1/etc/shareos-build-id"' "$TOP/board/dlink/octeon/post-build.sh" && ok "post-build writes a new build id" || bad "post-build"
grep -q '^copy etc/shareos-build-id' "$TOP/board/dlink/octeon/mk-initramfs.sh" && ok "mk-initramfs takes it from the target" || bad "mk-initramfs"
for a in sh mount umount mkdir cat sed sleep sync reboot switch_root dd rm; do
	grep -q "\b$a\b" "$TOP/board/dlink/octeon/mk-initramfs.sh" || bad "applet $a missing in mk-initramfs.sh"
done
ok "all applets of init are in the initramfs"

grep -q 'install -d -m 0700 "$1/etc/dropbear"' "$TOP/board/dlink/octeon/post-build.sh" && ok "post-build: /etc/dropbear a directory in the system" || bad "post-build dropbear"

# cfg2 (JFFS2) is the overlay's upper layer: it needs xattrs for opaque
# directories, or mkdir over a whiteout (S50dropbear: /etc/dropbear) fails
grep -q '^CONFIG_JFFS2_FS_XATTR=y' "$TOP/board/dlink/octeon/linux.fragment" && ok "JFFS2 with xattrs for the overlay" || bad "CONFIG_JFFS2_FS_XATTR missing"

# rclone (Cloud) for the OCTEON boxes is rclone's 32-bit linux-mips build
grep -q '^CONFIG_MIPS32_O32=y' "$TOP/board/dlink/octeon/linux.fragment" && ok "kernel runs 32-bit programs (rclone linux-mips)" || bad "CONFIG_MIPS32_O32 missing"

echo
[ $fails = 0 ] && echo "test-octeon-init: all ok" || { echo "test-octeon-init: $fails failed"; exit 1; }

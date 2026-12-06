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
mtd7: 05000000 00020000 "app2"
EOF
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

R=$W/r
box "$R" A A B; run "$R"
[ $rc = 0 ] && echo "$out" | grep -q "system from app1" && ok "same build in app1: started from app1" || bad "app1: $rc $out"
echo "$out" | grep -q "switch_root $R/newroot /sbin/init" && ok "switches to the overlay" || bad "switch: $out"
[ "$(cat "$R/newroot/rom/etc/shareos-build-id" 2>/dev/null)" = A ] && ok "system read-only at /rom" || bad "/rom"
[ -d "$R/newroot/overlay/upper" ] && ok "writable layer at /overlay" || bad "/overlay"
grep -q "lowerdir=$R/mnt/ro,upperdir=$R/mnt/rw/upper,workdir=$R/mnt/rw/work" "$R.log" && ok "overlay of squashfs and tmpfs" || bad "overlay options"
! grep -q mtdblock7 "$R.log" && ok "app2 not touched" || bad "app2 mounted although app1 matched"
[ "$(cat "$R/newroot/overlay/shareos-bank" 2>/dev/null)" = app1 ] && ok "records the bank: app1 (/overlay/shareos-bank)" || bad "bank not recorded for app1"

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
for a in sh mount umount mkdir cat sed sleep sync reboot switch_root; do
	grep -q "\b$a\b" "$TOP/board/dlink/octeon/mk-initramfs.sh" || bad "applet $a missing in mk-initramfs.sh"
done
ok "all applets of init are in the initramfs"

echo
[ $fails = 0 ] && echo "test-octeon-init: all ok" || { echo "test-octeon-init: $fails failed"; exit 1; }

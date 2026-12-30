#!/bin/bash
#
# Tests shareos-storage and the shareos.storage rpcd methods with the built
# ARM userland (qemu-user) on loop devices of the build host.
#
#   sudo tests/test-storage.sh [output/dns320l]
#
# Covers the "single" layout, re-setup of a used disk, mount/umount/forget,
# shutdown/boot and the status call. The mirror layout needs the md driver
# in the host kernel and is skipped when /proc/mdstat is missing.
#
# own UTS name space: start scripts of the box set the host name, which
# would otherwise change the host name of the build machine
[ -n "${SHAREOS_TEST_UTS:-}" ] || exec unshare --uts env SHAREOS_TEST_UTS=1 "$0" "$@"
set -u
OUT=${1:-output/dns320l}
TOP=$(cd "$(dirname "$0")/.." && pwd)
case "$OUT" in /*) ;; *) OUT="$TOP/$OUT" ;; esac
SQFS="$OUT/images/rootfs.squashfs"
UNSQ="$OUT/host/bin/unsquashfs"
QEMU=$(command -v qemu-arm-static) || { echo "install qemu-user-static"; exit 1; }
[ -f "$SQFS" ] || { echo "no $SQFS"; exit 1; }

T=$(mktemp -d /tmp/shareos-storage-test.XXXX)
R=$T/root
LOOPS=
NOWATCH=
WATCH=
MON=
EV=$T/events.log
cleanup() {
	[ -n "$WATCH" ] && kill $WATCH 2>/dev/null
	[ -n "$MON" ] && kill $MON 2>/dev/null
	# swap was switched on inside the chroot; switch it off there (the host sees other paths)
	[ -d "$R/proc/self" ] && chroot "$R" /bin/sh -c 'for s in $(awk "NR>1 && /loop/ {print \$1}" /proc/swaps); do swapoff $s; done' 2>/dev/null
	for m in $(grep " $R/" /proc/mounts | awk '{print $2}' | sort -r); do umount -l "$m" 2>/dev/null; done
	for l in $LOOPS; do losetup -d "$l" 2>/dev/null; done
	[ -n "$NOWATCH" ] && { rm -f "$NOWATCH"; udevadm control --reload 2>/dev/null; }
	if grep -q " $R/" /proc/mounts; then echo "still mounted below $R – not removed" >&2; else rm -rf "$T"; fi
}
trap cleanup EXIT

if [ ! -e /proc/sys/fs/binfmt_misc/qemu-arm ]; then
	[ -e /proc/sys/fs/binfmt_misc/register ] || mount -t binfmt_misc binfmt_misc /proc/sys/fs/binfmt_misc
	echo ":qemu-arm:M::\x7fELF\x01\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x28\x00:\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff:$QEMU:F" \
		> /proc/sys/fs/binfmt_misc/register
fi

"$UNSQ" -q -d "$R" "$SQFS" >/dev/null
mount -t proc proc "$R/proc"
mount -t sysfs sysfs "$R/sys"
mount --bind /dev "$R/dev"
mount -t tmpfs tmpfs "$R/tmp"
mkdir -p "$R/var/run/ubus"

# The udev of this machine watches disks: whenever a program closes one it had
# open for writing (wipefs, sfdisk, mkfs), udev reads the partition table again
# and the partitions go and come back – in the middle of the next step
# ("mkswap: stat of /dev/loop1p1 failed", a file system that cannot be mounted
# a moment after it was made). The box has no udev (mdev). Switch that watch
# off for loop devices while the test runs.
NOWATCH=
if command -v udevadm >/dev/null 2>&1 && [ -d /run/udev ]; then
	NOWATCH=/run/udev/rules.d/99-shareos-test-nowatch.rules
	mkdir -p /run/udev/rules.d
	printf 'ACTION!="remove", SUBSYSTEM=="block", KERNEL=="loop[0-9]*", OPTIONS+="nowatch"\n' > "$NOWATCH"
	udevadm control --reload 2>/dev/null
fi
for i in 1 2 3; do
	truncate -s 300M "$T/disk$i.img"
	l=$(losetup -fP --show "$T/disk$i.img") || { echo "losetup failed"; exit 1; }
	LOOPS="$LOOPS $l"
done
# apply the rule to the new devices and let udev finish what it has started
if [ -n "$NOWATCH" ]; then
	# shellcheck disable=SC2086
	udevadm trigger --action=change $LOOPS 2>/dev/null
	udevadm settle --timeout=20 2>/dev/null
fi
set -- $LOOPS
A=${1#/dev/} B=${2#/dev/} C=${3#/dev/}
# qemu-user does not pass BLKRRPART on to the kernel, so the partitions sfdisk
# writes inside the chroot would never show up; re-read them from the host –
# only when the table on the disk differs from the kernel's partitions:
# "partx -u" (util-linux 2.39) removes and adds every partition each time,
# even an unchanged one, so on every round each partition that is not in use
# was gone for a moment, and a step that opened it just then failed ("did not
# appear", a mount or an adopt that found nothing).
#
# Evidence for the day a check fails because a new partition could not be
# opened for a moment (seen three times on the CI machine, each time at another
# step): what this loop added to or removed from the kernel's partitions, and
# the kernel's block events, with the same clock (seconds since the start of
# the machine). A failing check prints the last lines of it.
now() { cut -d' ' -f1 /proc/uptime; }
: > "$EV"
( declare -A last
while :; do
	for l in $LOOPS; do
		n=${l#/dev/}
		disk=$(partx -g -o NR,START,SECTORS "$l" 2>/dev/null | awk '{print $1 ":" $2 ":" $3}' | sort)
		kern=$(for p in /sys/block/$n/${n}p*; do [ -e "$p/partition" ] && echo "$(cat "$p/partition"):$(cat "$p/start"):$(cat "$p/size")"; done | sort)
		[ "$disk" = "$kern" ] && continue
		# what changed, and a state other than "all as it was" once per change
		# (a disk without a partition table says so on every round)
		m=$(partx -u -v "$l" 2>&1 | grep -iE 'added|removed|delet|fail|error' | tr '\n' ';')
		[ "$m" = "${last[$l]:-}" ] && ! echo "$m" | grep -qiE 'added|removed|delet' && continue
		last[$l]=$m
		echo "[$(now)] partx $l: ${m:-ok}" >> "$EV"
	done
	sleep 0.3
done ) &
WATCH=$!
if command -v udevadm >/dev/null 2>&1; then
	udevadm monitor --kernel --subsystem-match=block >> "$EV" 2>/dev/null &
	MON=$!
fi
echo "test disks: $A $B"

run() { chroot "$R" /usr/bin/env SHAREOS_STORAGE_DISKS='loop[0-9]+' /bin/sh -c "$*" 2>&1; }
pass=0; failed=0
# a message of the box with that key is there and marked as done (the list is
# JSON; a message holds its values as an object of its own)
note_done() {
	run shareos-notify list | python3 -c 'import json, sys
items = json.loads(sys.stdin.read().strip().splitlines()[-1])["items"]
sys.exit(0 if any(x["key"] == sys.argv[1] and x.get("resolved") for x in items) else 1)' "$1"
}
check() {
	if eval "$2"; then
		echo "PASS  $1"; pass=$((pass+1))
	else
		echo "FAIL  $1"; failed=$((failed+1))
		echo "      at $(now) s; partitions: $(awk '/loop/ {printf "%s ", $4}' /proc/partitions) swaps: $(awk 'NR>1 {printf "%s ", $1}' /proc/swaps)"
		echo "      last block events (partx loop of this test, kernel):"
		tail -n 60 "$EV" | sed 's/^/        /'
	fi
	echo "[$(now)] check: $1" >> "$EV"
}
mounted() { grep -q " $R/mnt/$1 " /proc/mounts; }
swapping() { run cat /proc/swaps | grep -q "^/dev/$1 "; }

o=$(run shareos-storage setup single foo=$A)
check "setup refuses without --yes" "echo \"\$o\" | grep -q 'add --yes'"
o=$(run shareos-storage setup single "BAD=$A" --yes)
check "invalid name rejected" "run shareos-storage job | grep -q 'state=error'"
o=$(run shareos-storage setup single "x=sdz" --yes)
check "unknown disk rejected" "run shareos-storage job | grep -q 'error=disk-invalid.*disk=sdz'"

o=$(run shareos-storage setup single "daten=$A" "backup=$B" --swap=64 --yes); echo "$o" | sed 's/^/      /'
check "single setup of two disks finished" "run shareos-storage job | grep -q 'state=done'"
check "swap partitions created and active" "swapping ${A}p1 && swapping ${B}p1"
check "app area on the first volume" "run uci get storage.global.apps | grep -qx daten && [ -d $R/mnt/daten/.shareos ]"
check "both volumes mounted" "mounted daten && mounted backup"
check "volumes in UCI with uuid" "run uci get storage.daten.uuid | grep -qE '^[0-9a-f-]{36}$' && run uci get storage.backup.layout | grep -qx single"
check "ext4 label set on the data partition" "run blkid -s LABEL -o value /dev/${A}p2 | grep -qx daten"
echo hello > "$R/mnt/daten/file"

o=$(run shareos-storage umount daten)
check "umount" "! mounted daten && run uci get storage.daten.enabled | grep -qx 0"
o=$(run shareos-storage mount daten)
check "mount again, data still there" "mounted daten && grep -qx hello $R/mnt/daten/file"

run shareos-storage shutdown >/dev/null
check "shutdown unmounts all and stops swap" "! mounted daten && ! mounted backup && ! swapping ${A}p1"
run shareos-storage boot >/dev/null
check "boot mounts enabled volumes and swap" "mounted daten && mounted backup && swapping ${A}p1"

o=$(run shareos-storage setup single "neu=$B" --swap=0 --yes)
check "re-setup of a used disk releases the old volume (no swap now)" "run shareos-storage job | grep -q 'state=done' && ! run uci -q get storage.backup >/dev/null && mounted neu && ! mounted backup && ! swapping ${B}p1"

echo keep > $R/mnt/neu/keep
o=$(run shareos-storage forget neu)
check "forget removes from config" "! run uci -q get storage.neu >/dev/null && ! mounted neu"
# take over a partition that already has a file system (e.g. from Alt-F)
P=$(run blkid -L neu | tr -d '\r')
o=$(run shareos-storage adopt alt "${P#/dev/}")
check "adopt: existing file system taken over, data kept" "mounted alt && grep -qx keep $R/mnt/alt/keep && run uci get storage.alt.layout | grep -qx single && run uci get storage.alt.fstype | grep -qx ext4" "$o"
o=$(run shareos-storage adopt alt2 "${P#/dev/}")
check "adopt: a mounted partition is refused" "echo \"\$o\" | grep -q 'dev-mounted'" "$o"
run shareos-storage umount alt >/dev/null
o=$(run shareos-storage adopt alt2 "${P#/dev/}")
check "adopt: the same file system twice is refused" "echo \"\$o\" | grep -q 'dev-is-volume.*name=alt'" "$o"
o=$(run shareos-storage adopt alt3 sdz9)
check "adopt: unknown partition refused" "echo \"\$o\" | grep -q 'dev-missing'" "$o"
run shareos-storage forget alt >/dev/null
o=$(run shareos-storage spindown 30)
check "spindown stored" "run uci get storage.global.spindown | grep -qx 30"

# rpcd: status call through ubus
mkdir -p "$R/var/log"
run '/etc/init.d/S12ubus start && /etc/init.d/S13rpcd start' >/dev/null
i=0; until run ubus list shareos.storage >/dev/null 2>&1 || [ $i -ge 20 ]; do sleep 0.5; i=$((i + 1)); done
S=$(run ubus call shareos.storage status)
[ -n "${VERBOSE:-}" ] && echo "$S" | head -20
check "status: volume daten mounted with size" "echo '$S' | python3 -c \"import json,sys; d=json.load(sys.stdin); v=[x for x in d['volumes'] if x['name']=='daten'][0]; sys.exit(0 if v['mounted'] and v['size']>0 and v['layout']=='single' else 1)\""
check "status: job and spindown reported" "echo '$S' | python3 -c \"import json,sys; d=json.load(sys.stdin); sys.exit(0 if d['spindown']==30 and d['job']['state']=='done' else 1)\""
# the status must not touch the disks (it is polled every 15 s and would keep
# them from sleeping, #155): count the reads on the test disks around a call
# (after a first one, as on the box, where the poll repeats)
ios() { for l in $A $B $C; do awk '{printf "%s ", $1}' /sys/block/$l/stat; done; }
# (the partition watcher of this test reads the disks itself: paused meanwhile)
run ubus call shareos.storage status >/dev/null
kill -STOP $WATCH; sleep 1
io1=$(ios); run ubus call shareos.storage status >/dev/null; io2=$(ios)
kill -CONT $WATCH
check "status: no reads on the disks (mounted volumes need no probe)" "[ '$io1' = '$io2' ]"
[ "$io1" = "$io2" ] || echo "      reads before: $io1 after: $io2"
# disk health: self-test schedule into the crontab, test on an unknown disk refused
E=$(run ubus call shareos.storage smart_schedule "'{\"mode\":\"short_weekly\"}'")
check "smart: weekly short self-test scheduled (crontab)" "echo '$E' | grep -q short_weekly && run uci get storage.global.smart_test | grep -qx short_weekly && grep -q 'shareos-storage smart-test short' $R/etc/crontabs/root && run ubus call shareos.storage status | grep -q '\"smart_schedule\": \"short_weekly\"'"
E=$(run ubus call shareos.storage smart_schedule "'{\"mode\":\"long_monthly\"}'")
check "smart: monthly long self-test replaces it" "grep -q '^30 3 1 \* \* /usr/sbin/shareos-storage smart-test long' $R/etc/crontabs/root && ! grep -q 'smart-test short' $R/etc/crontabs/root"
E=$(run ubus call shareos.storage smart_schedule "'{\"mode\":\"\"}'")
check "smart: schedule off removes the entry" "! grep -q smart-test $R/etc/crontabs/root && ! run uci -q get storage.global.smart_test"
E=$(run ubus call shareos.storage smart_schedule "'{\"mode\":\"hourly\"}'")
check "smart: invalid schedule rejected" "echo '$E' | grep -q 'invalid value'"
E=$(run ubus call shareos.storage smart_test "'{\"disk\":\"sdz\",\"type\":\"short\"}'")
check "smart: self-test on an unknown disk refused" "echo '$E' | grep -q 'disk-invalid'"
o=$(run shareos-storage smart-test short; echo rc=$?)
check "smart-test without disks in bays: nothing to do, no error" "echo '$o' | grep -q 'rc=0'"
o=$(run shareos-storage smart-test medium; echo rc=$?)
check "smart-test with an invalid type refused" "echo '$o' | grep -q 'rc=2'"
E=$(run ubus call shareos.storage setup "'{\"layout\":\"mirror\",\"name\":\"x\",\"disks\":[\"sda\",\"sda\"],\"confirm\":true}'")
check "rpc: mirror with the same disk twice rejected" "echo '$E' | grep -q 'two different disks'"
E=$(run ubus call shareos.storage setup "'{\"layout\":\"stripe\",\"name\":\"x\",\"disks\":[\"sda\"],\"confirm\":true}'")
check "rpc: RAID 0 with one disk rejected" "echo '$E' | grep -q 'two different disks'"
E=$(run ubus call shareos.storage setup "'{\"layout\":\"raid5\",\"name\":\"x\",\"disks\":[\"sda\",\"sdb\"],\"confirm\":true}'")
check "rpc: unknown layout rejected" "echo '$E' | grep -q 'unknown layout'"
E=$(run ubus call shareos.storage repair "'{\"name\":\"daten\",\"disk\":\"sda\",\"confirm\":true}'")
check "rpc: repair of a volume that is no mirror rejected" "echo '$E' | grep -q 'not a mirror'"
E=$(run ubus call shareos.storage repair "'{\"name\":\"daten\",\"disk\":\"sda\"}'")
check "rpc: repair needs confirm" "echo '$E' | grep -q confirm"
E=$(run ubus call shareos.storage setup "'{\"layout\":\"single\",\"volumes\":[{\"name\":\"x\",\"disk\":\"sda\"}]}'")
check "rpc: setup needs confirm" "echo '$E' | grep -q confirm"
E=$(run ubus call shareos.storage volume "'{\"name\":\"../etc\",\"action\":\"mount\"}'")
check "rpc: invalid volume name rejected" "echo '$E' | grep -q 'invalid name'"
run '/etc/init.d/S13rpcd stop; /etc/init.d/S12ubus stop' >/dev/null 2>&1

if [ -e /proc/mdstat ]; then
	o=$(run shareos-storage setup mirror spiegel $A $B --swap=32 --yes)
	# qemu-user does not pass on the md calls of mdadm ("Not a tty")
	if echo "$o" | grep -q 'failed to set array info.*Not a tty'; then MD_EMU=0; else MD_EMU=1; fi
	[ $MD_EMU = 1 ] || echo "SKIP  mirror, stripe, span (this emulator does not pass on the md calls of mdadm)"
	[ $MD_EMU = 1 ] &&
	check "mirror setup" "run shareos-storage job | grep -q 'state=done' && mounted spiegel && grep -q md /proc/mdstat"
	[ $MD_EMU = 0 ] || run shareos-storage job | grep -q 'state=done' || { echo "      job: $(run shareos-storage job | tr '\n' ' ')"; echo "      mdstat: $(tr '\n' ' ' < /proc/mdstat)"; echo "      partitions: $(awk '/loop/ {printf "%s ", $4}' /proc/partitions) swaps: $(awk 'NR>1 {printf "%s ", $1}' /proc/swaps) udev: $(udevadm --version 2>/dev/null) watch: $(ls /run/udev/watch 2>/dev/null | wc -l)"; echo "      output: $(echo "$o" | tail -n 6 | tr '\n' ' ' | cut -c1-900)"; }
	run shareos-storage shutdown >/dev/null
	for l in stripe span; do
		[ $MD_EMU = 1 ] || break
		run shareos-storage setup $l gross $A $B --swap=0 --yes >/dev/null
		check "$l setup (RAID 0 / JBOD)" "run shareos-storage job | grep -q 'state=done' && mounted gross && run uci get storage.gross.layout | grep -qx $l"
		run shareos-storage job | grep -q 'state=done' || echo "      job: $(run shareos-storage job | tr '\n' ' ')"
		run shareos-storage shutdown >/dev/null
	done
else
	echo "SKIP  mirror (no md driver on this host)"
fi

# --- file systems (the host kernel here may lack exfat/ntfs3/btrfs: then only
# mkfs and the partition type are checked, the mount is expected to fail) ---
hostfs() { grep -qw "$1" /proc/filesystems; }
ptype() { run sfdisk -d /dev/$1 | sed -n "s/.*$2.*type=\([^,]*\).*/\1/p" | head -1; }
for f in btrfs exfat ntfs ext3 ext2 vfat; do
	run shareos-storage setup single "v$f=$B:$f" --swap=0 --yes >/dev/null
	t=$(run blkid -s TYPE -o value /dev/${B}p1)
	# what a failure looked like (seen once with vfat, cause unknown so far)
	if [ "$t" != "$f" ] || { hostfs "$([ $f = ntfs ] && echo ntfs3 || echo $f)" && ! mounted v$f; }; then
		echo "      v$f: blkid type '$t', mounted: $(mounted v$f && echo yes || echo no), fstype in UCI: '$(run uci -q get storage.v$f.fstype)'"
		echo "      job: $(run shareos-storage job | tr '\n' ' ' | cut -c1-600)"
		echo "      partitions: $(run sfdisk -d /dev/$B 2>&1 | tr '\n' ' ' | cut -c1-300)"
	fi
	if hostfs "$([ $f = ntfs ] && echo ntfs3 || echo $f)"; then
		check "volume with $f: created, mounted, fstype in UCI" "[ '$t' = '$f' ] && mounted v$f && run uci get storage.v$f.fstype | grep -qx $f"
	else
		check "volume with $f: file system created (host cannot mount $f)" "[ '$t' = '$f' ] && run shareos-storage job | grep -q 'mounting v$f failed'"
	fi
done
check "FAT32 volume label in upper case, 11 characters" "[ \"\$(run blkid -s LABEL -o value /dev/${B}p1)\" = VVFAT ]"
check "exFAT/NTFS volumes get the Windows partition type" "ptype $B ${B}p1 | grep -qi EBD0A0A2"
# --- the check before mounting: ext2 and ext3 (disks of older firmware) ---
dirty() { debugfs -w -R "set_super_value state $2" "/dev/$1" >/dev/null 2>&1; }   # 0: not unmounted cleanly, 3: errors
fsstate() { tune2fs -l "/dev/$1" 2>/dev/null | sed -n 's/^Filesystem state: *//p'; }
again() { run "SHAREOS_BOOT_CHECK_MB=${2:-65536} shareos-storage mount $1"; }
P=${B}p1
for f in ext2 ext3; do
	hostfs $f || { echo "SKIP  $f check (no $f on this host)"; continue; }
	run shareos-storage setup single "v$f=$B:$f" --swap=0 --yes >/dev/null
	run shareos-storage umount v$f >/dev/null
	check "$f: clean after unmounting" "[ '$(fsstate $P)' = clean ]"
	o=$(again v$f); run shareos-storage umount v$f >/dev/null
	check "$f: clean -> no check, mounted" "! echo \"\$o\" | grep -q 'checking' && echo \"\$o\" | grep -q 'mounted (/dev/$P)'"
	tune2fs -C 100 -c 20 /dev/$P >/dev/null 2>&1
	o=$(again v$f); run shareos-storage umount v$f >/dev/null
	check "$f: the periodic full check is not done at mounting" "! echo \"\$o\" | grep -q 'checking' && [ \"\$(tune2fs -l /dev/$P | sed -n 's/^Mount count: *//p')\" -ge 100 ]"
	dirty $P 3
	o=$(again v$f); m=no; mounted v$f && m=yes; run shareos-storage umount v$f >/dev/null
	check "$f: errors recorded, small -> checked, mounted, clean afterwards" "echo \"\$o\" | grep -q 'checking it' && [ $m = yes ] && [ '$(fsstate $P)' = clean ]"
	# hours on a large drive: the box must not wait for it during the start
	dirty $P 3
	o=$(again v$f 1); m=no; mounted v$f && m=yes
	check "$f: errors recorded, large -> mounted with a message, not checked" "echo \"\$o\" | grep -q 'errors are recorded.*too large for a check' && [ $m = yes ] && run shareos-notify list | grep -q 'fsck-v$f'"
	o=$(run "SHAREOS_BOOT_CHECK_MB=1 shareos-storage check v$f"); m=no; mounted v$f && m=yes; run shareos-storage umount v$f >/dev/null
	check "$f: then checked at a chosen time, clean, message done" "echo \"\$o\" | grep -q 'no errors left' && [ $m = yes ] && [ '$(fsstate $P)' = clean ] && note_done fsck-v$f"
done
if hostfs ext2; then
	run shareos-storage setup single "vext2=$B:ext2" --swap=0 --yes >/dev/null
	run shareos-storage umount vext2 >/dev/null
	dirty $P 0
	o=$(again vext2); run shareos-storage umount vext2 >/dev/null
	check "ext2: not unmounted cleanly, small -> checked at mounting" "echo \"\$o\" | grep -q 'checking it' && [ '$(fsstate $P)' = clean ]"
	dirty $P 0
	o=$(again vext2 1); m=no; mounted vext2 && m=yes
	check "ext2: not unmounted cleanly, large -> mounted with a message, not checked" "echo \"\$o\" | grep -q 'too large for a check' && [ $m = yes ] && run shareos-notify list | grep -q 'fsck-vext2'"
	o=$(run "SHAREOS_BOOT_CHECK_MB=0 shareos-storage check vext2"); m=no; mounted vext2 && m=yes
	[ -n "${VERBOSE:-}" ] && echo "$o"
	check "ext2: shareos-storage check -> checked and mounted again, message done" "echo \"\$o\" | grep -q 'no errors left' && [ $m = yes ] && note_done fsck-vext2"
	run shareos-storage umount vext2 >/dev/null
	check "ext2: clean after the check" "[ '$(fsstate $P)' = clean ]"
fi
check "check: an unknown volume is refused" "run shareos-storage check nosuch | grep -q 'vol-unknown.*name=nosuch'"
run shareos-storage setup single "bad=$B:fat" --yes >/dev/null
check "unknown file system rejected" "run shareos-storage job | grep -q 'error=fs-invalid'"
o=$(run shareos-storage repair nur $A 2>&1); check "repair needs --yes" "echo '$o' | grep -q 'add --yes'"
run shareos-storage repair nur $A --yes >/dev/null
check "repair of a volume that is no mirror refused" "run shareos-storage job | grep -q 'error=not-mirror'"
# an error is a kind with values; the box makes the sentence in its language
# (texts.uc, texts.json and shareos-text are part of the firmware)
o=$(run "shareos-text line \"\$(shareos-storage job | sed -n 's/^error=//p')\"")
check "… and the box makes the sentence of that error" "[ '$o' = 'nur is not a mirror.' ]" "$o"
o=$(run SHAREOS_LANG=de shareos-text say not-mirror name=nur)
check "… in German when that is the language" "[ '$o' = 'nur ist kein Spiegel.' ]" "$o"
run shareos-storage setup single "nur=$B:exfat" --swap=0 --yes >/dev/null
check "no app area on exFAT" "! run uci -q get storage.global.apps | grep -qx nur"

# --- USB drives (loop device $C stands in for a stick) ---
usb() { chroot "$R" /usr/bin/env SHAREOS_USB_DISKS="$C" /bin/sh -c "$*" 2>&1; }
o=$(usb shareos-usb format $C ext4 Stick)
check "usb format refuses without --yes" "echo \"\$o\" | grep -q 'add --yes'"
o=$(usb shareos-usb format $C ext4 "'Mein Stick'" --yes); [ -n "${VERBOSE:-}" ] && echo "$o"
check "usb: formatted with ext4 and mounted at /mnt/usb-mein_stick" "grep -q \" $R/mnt/usb-mein_stick \" /proc/mounts && usb shareos-usb list | grep -q '/mnt/usb-mein_stick ext4'"
check "usb: MBR partition type 83" "ptype $C ${C}p1 | grep -qx 83"
echo data > $R/mnt/usb-mein_stick/f
usb shareos-usb umount-all >/dev/null
check "usb: umount-all" "! grep -q \" $R/mnt/usb-mein_stick \" /proc/mounts && [ ! -d $R/mnt/usb-mein_stick ]"
o=$(usb shareos-usb mount-all 2>&1)
grep -qx data $R/mnt/usb-mein_stick/f 2>/dev/null || echo "      mount-all: $(echo "$o" | tr '\n' ' ' | cut -c1-400) | list: $(usb shareos-usb list 2>&1 | tr '\n' ' ' | cut -c1-300) | blkid: $(run "blkid /dev/${C}p1" 2>&1 | cut -c1-200)"
check "usb: mount-all finds it again, data there" "grep -qx data $R/mnt/usb-mein_stick/f"
check "usb: internal disks are not touched by mount-all" "! grep -q \" $R/mnt/usb-.*${B}\" /proc/mounts"
usb shareos-usb umount-all >/dev/null
chroot "$R" /usr/bin/env SHAREOS_USB_DISKS="$C" ACTION=add MDEV=${C}p1 /usr/sbin/shareos-usb hotplug; sleep 4
check "usb: plugged in (mdev hotplug) -> mounted" "grep -q \" $R/mnt/usb-mein_stick \" /proc/mounts"

# --- a volume on a USB disk (#260): mounted once, at /mnt/<volume> -------------
# The stick is mounted at /mnt/usb-mein_stick now, as the USB auto-mount of the
# versions before left a volume's partition. Make its file system a volume.
both() { chroot "$R" /usr/bin/env SHAREOS_USB_DISKS="$C" SHAREOS_STORAGE_DISKS='loop[0-9]+' /bin/sh -c "$*" 2>&1; }
nmounts() { grep -c "^/dev/${C}p1 " /proc/mounts; }
vsize() { run ubus call shareos.storage status | tr -d '\n' | grep -o '"name": "usbvol"[^}]*' | grep -c '"size": [1-9]'; }
UU=$(run blkid -s UUID -o value /dev/${C}p1)
run "uci set storage.usbvol=volume; uci set storage.usbvol.uuid=$UU; uci set storage.usbvol.fstype=ext4; uci set storage.usbvol.layout=single; uci set storage.usbvol.enabled=1; uci commit storage" >/dev/null
run '/etc/init.d/S12ubus start; /etc/init.d/S13rpcd start' >/dev/null; sleep 1
mkdir -p "$R/mnt/usbvol"; chroot "$R" mount -t ext4 /dev/${C}p1 /mnt/usbvol
check "usb volume: (the old state) mounted twice, sizes are reported all the same" "[ \$(nmounts) = 2 ] && [ \$(vsize) = 1 ]"
chroot "$R" umount /mnt/usbvol
o=$(both shareos-storage mount usbvol); [ -n "${VERBOSE:-}" ] && echo "$o"
check "usb volume: mounting it releases /mnt/usb-*, one mount is left" "mounted usbvol && [ \$(nmounts) = 1 ] && [ ! -d $R/mnt/usb-mein_stick ]"
check "usb volume: the file system was checked, no false error" "! echo \"\$o\" | grep -q 'left errors'"
check "usb volume: size, used and free in the status" "[ \$(vsize) = 1 ]"
run '/etc/init.d/S13rpcd stop; /etc/init.d/S12ubus stop' >/dev/null 2>&1
both shareos-usb mount-all >/dev/null
check "usb volume: mount-all leaves it to shareos-storage" "[ \$(nmounts) = 1 ] && ! grep -q \" $R/mnt/usb-\" /proc/mounts"
chroot "$R" umount /mnt/usbvol
chroot "$R" /usr/bin/env SHAREOS_USB_DISKS="$C" SHAREOS_STORAGE_DISKS='loop[0-9]+' ACTION=add MDEV=${C}p1 /usr/sbin/shareos-usb hotplug
# the hotplug works in the background: 2 s, then shareos-storage with its check
# (seconds here, far longer under the emulator on a busy CI machine)
i=0; until mounted usbvol || [ $i -ge 90 ]; do sleep 1; i=$((i + 1)); done
mounted usbvol || echo "      after ${i}s: $(grep "^/dev/${C}" /proc/mounts | tr '\n' ' ') | job dir: $(ls "$R/tmp/shareos-storage" 2>&1 | tr '\n' ' ') | volume: $(run uci -q show storage.usbvol | tr '\n' ' ') | blkid: $(run blkid /dev/${C}p1 | cut -c1-160)"
check "usb volume: plugged in -> mounted as the volume, not as a USB drive" "mounted usbvol && [ \$(nmounts) = 1 ]"
# pulled without unmounting (the device node is gone), then plugged in again
mv /dev/${C}p1 /dev/${C}p1.gone
chroot "$R" /usr/bin/env SHAREOS_USB_DISKS="$C" SHAREOS_STORAGE_DISKS='loop[0-9]+' ACTION=remove MDEV=${C}p1 /usr/sbin/shareos-usb hotplug
mv /dev/${C}p1.gone /dev/${C}p1
check "usb volume: pulled -> its mount does not stay behind" "! mounted usbvol && [ \$(nmounts) = 0 ]"
chroot "$R" /usr/bin/env SHAREOS_USB_DISKS="$C" SHAREOS_STORAGE_DISKS='loop[0-9]+' ACTION=add MDEV=${C}p1 /usr/sbin/shareos-usb hotplug
i=0; until mounted usbvol || [ $i -ge 90 ]; do sleep 1; i=$((i + 1)); done
check "usb volume: plugged in again -> mounted as the volume" "mounted usbvol && [ \$(nmounts) = 1 ]"
run "uci set storage.usbvol.enabled=0; uci commit storage" >/dev/null; chroot "$R" umount /mnt/usbvol
both shareos-usb mount-all >/dev/null
check "usb volume: switched off by the user -> stays unmounted" "[ \$(nmounts) = 0 ]"
run "uci delete storage.usbvol; uci commit storage" >/dev/null; rmdir "$R/mnt/usbvol" 2>/dev/null
usb shareos-usb mount-all >/dev/null
check "usb volume: forgotten -> a USB drive again" "grep -q \" $R/mnt/usb-mein_stick \" /proc/mounts"
# --- USB copy (short press of the USB button) ---------------------------------
V=$(for v in daten backup; do grep -q " $R/mnt/$v " /proc/mounts && { echo $v; break; }; done)
if [ -n "$V" ]; then
	o=$(usb shareos-usb copy; echo rc=$?)
	check "usb copy: no target set -> error, nothing copied" "echo '$o' | grep -q rc=1 && grep -q 'error=no target set' $R/tmp/shareos-usb.copy/state"
	run "uci set shareos.usbcopy=usbcopy; uci set shareos.usbcopy.enabled=1; uci set shareos.usbcopy.volume=$V; uci commit shareos" >/dev/null
	o=$(usb shareos-usb copy; echo rc=$?)
	check "usb copy: the stick into a new dated folder on $V" "echo '$o' | grep -q rc=0 && grep -qx data \"$R/mnt/$V/USB copies/\"*-mein_stick/f && grep -q state=done $R/tmp/shareos-usb.copy/state && grep -q files=1 $R/tmp/shareos-usb.copy/state"
	usb shareos-usb copy >/dev/null
	check "usb copy: again -> a second folder, nothing overwritten" "[ \$(ls -d \"$R/mnt/$V/USB copies/\"*mein_stick* | wc -l) = 2 ]"
	check "usb copy: the stick stays mounted" "grep -q \" $R/mnt/usb-mein_stick \" /proc/mounts"
	run "uci set shareos.usbcopy.path='../x'; uci commit shareos" >/dev/null
	o=$(usb shareos-usb copy; echo rc=$?)
	check "usb copy: a target outside the drive is refused" "echo '$o' | grep -q rc=1 && grep -q 'invalid target' $R/tmp/shareos-usb.copy/state"
	run "uci delete shareos.usbcopy; uci commit shareos" >/dev/null
	# the default folder is named in the language of the box and kept once saved (rpcd)
	run '/etc/init.d/S12ubus start; /etc/init.d/S13rpcd start' >/dev/null; sleep 1
	run "uci set shareos.ui.lang=de; uci commit shareos" >/dev/null
	o=$(run ubus call shareos.storage usb_copy_config "'{\"enabled\":false,\"volume\":\"\",\"path\":\"\"}'")
	check "usb copy: default folder in the language of the box (de: USB-Kopien), kept after a language change" "[ \"\$(run uci -q get shareos.usbcopy.path)\" = USB-Kopien ] && run 'uci set shareos.ui.lang=en; uci commit shareos' >/dev/null && run ubus call shareos.storage status | grep -q '\"path\": \"USB-Kopien\"'"
	run "uci delete shareos.usbcopy; uci -q delete shareos.ui.lang; uci commit shareos" >/dev/null
	check "usb copy: default folder of an English box" "run ubus call shareos.storage status | grep -q '\"path\": \"USB copies\"'"
else
	echo "SKIP  usb copy (no volume mounted here)"
fi
chroot "$R" /usr/bin/env ACTION=add MDEV=${B}p1 /usr/sbin/shareos-usb hotplug; sleep 3
check "usb: hotplug ignores internal disks" "! grep -q \"^/dev/${B}p1 $R/mnt/usb-\" /proc/mounts"
usb shareos-usb eject $C >/dev/null
check "usb: eject unmounts" "! grep -q \" $R/mnt/usb-mein_stick \" /proc/mounts"
for f in exfat vfat ntfs; do
	usb shareos-usb format $C $f Stick --yes >/dev/null
	want=$f; t=$(run blkid -s TYPE -o value /dev/${C}p1)
	check "usb: formatted with $f" "[ '$t' = '$want' ]"
done
check "usb: NTFS/exFAT partition type 7" "ptype $C ${C}p1 | grep -qx 7"
o=$(usb shareos-usb format $B ext4 X --yes)
check "usb format refuses a non-USB disk" "echo \"\$o\" | grep -q 'not-usb'"

echo; echo "$pass passed, $failed failed"
[ $failed -eq 0 ]

#!/bin/bash
#
# Tests overlay-set-aside.sh (sourced by the start systems): system files
# changed on the box (in the overlay's upper layer under usr, bin, sbin, lib)
# go to <overlay>/replaced-<version>/ when the system below changed; the
# settings, the kernel modules of ShareOS Lite and the rclone link stay or go
# as they should.
#
#   tests/test-overlay-set-aside.sh
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; failed=$((failed+1)); fi; }
RW=$T/rw LO=$T/ro
mkdir -p "$LO/etc" "$RW"
ver() { echo "SHAREOS_VERSION=\"$1\"" > "$LO/etc/shareos-release"; }
run() { ${SH:-sh} -c '. "$1"; overlay_set_aside "$2" "$3"' x "$TOP/src/shareos-core/usr/lib/shareos/overlay-set-aside.sh" "$RW" "$LO"; }

# a new overlay: nothing there, the version is noted
ver 0.4.0-beta.3
o=$(run); check "a new overlay: the version is noted, nothing said" "[ \"\$(cat $RW/system-version)\" = 0.4.0-beta.3 ] && [ -z '$o' ] && ! ls -d $RW/replaced-* >/dev/null 2>&1"

# changes on the box
mkdir -p "$RW/upper/usr/sbin" "$RW/upper/usr/bin" "$RW/upper/etc/config" "$RW/upper/lib/modules/6.18.66" "$RW/upper/usr/share/empty" "$RW/upper/root"
echo changed > "$RW/upper/usr/sbin/shareos-ftp"
ln -s /mnt/data/.shareos/bin/rclone "$RW/upper/usr/bin/rclone"
ln -s busybox "$RW/upper/usr/bin/vi"
echo settings > "$RW/upper/etc/config/shareos"
echo ko > "$RW/upper/lib/modules/6.18.66/ext4.ko"
echo mine > "$RW/upper/root/notes"
WH=0; mknod "$RW/upper/usr/bin/gone" c 0 0 2>/dev/null && WH=1   # a deleted file (needs root)
o=$(run); check "same version: nothing moves" "[ -f $RW/upper/usr/sbin/shareos-ftp ] && [ -z '$o' ]"

ver 0.4.0-beta.4
o=$(run)
D=$RW/replaced-0.4.0-beta.4
check "an update: a changed system file goes aside, the same path below the folder" "[ ! -e $RW/upper/usr/sbin/shareos-ftp ] && [ \"\$(cat $D/usr/sbin/shareos-ftp)\" = changed ]"
check "a link of the user goes aside as a link" "[ -L $D/usr/bin/vi ] && [ ! -e $RW/upper/usr/bin/vi ] && [ ! -L $RW/upper/usr/bin/vi ]"
check "the rclone link of S70shares is removed, not listed" "[ ! -L $RW/upper/usr/bin/rclone ] && [ ! -e $D/usr/bin/rclone ] && ! grep -q rclone $D/.list"
check "settings, /root and the kernel modules of ShareOS Lite stay" "[ -f $RW/upper/etc/config/shareos ] && [ -f $RW/upper/root/notes ] && [ -f $RW/upper/lib/modules/6.18.66/ext4.ko ]"
check "the list names the files" "grep -qx /usr/sbin/shareos-ftp $D/.list && grep -qx /usr/bin/vi $D/.list"
check "folders left empty are gone, lib/modules stays" "[ ! -e $RW/upper/usr ] && [ -d $RW/upper/lib/modules/6.18.66 ]"
check "the new version is noted and the move is said" "[ \"\$(cat $RW/system-version)\" = 0.4.0-beta.4 ] && echo '$o' | grep -q 'set aside to /replaced-0.4.0-beta.4'"
[ $WH = 1 ] && check "a deleted system file (whiteout) goes aside too" "[ -c $D/usr/bin/gone ] && [ ! -e $RW/upper/usr/bin/gone ] && grep -qx /usr/bin/gone $D/.list"

o=$(run); check "the next start with the same version: nothing more" "[ -z '$o' ] && [ \$(grep -c . $D/.list) -ge 2 ]"
rm -f "$LO/etc/shareos-release"; mkdir -p "$RW/upper/usr/sbin"; echo again > "$RW/upper/usr/sbin/x"
o=$(run); check "no version below (damaged system): nothing is touched" "[ -f $RW/upper/usr/sbin/x ] && [ -z '$o' ]"

echo; echo "$pass passed, $failed failed"
[ $failed -eq 0 ]

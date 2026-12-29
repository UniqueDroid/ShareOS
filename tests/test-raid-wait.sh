#!/bin/bash
#
# Tests the wait for late RAID members at boot (shareos-storage boot,
# wait_members, #65) on the build host with a fake mdadm: disks that come up
# one after the other, a disk that never comes, foreign members, no
# mdadm.conf. The real md driver is covered on the box (docs/TESTING.md).
#
#   tests/test-raid-wait.sh
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT=$TOP/src/shareos-core/usr/sbin/shareos-storage
# the test runs a changed copy of the tool: tell it where its error helpers are
export SHAREOS_ERR_SH=$TOP/src/shareos-core/usr/lib/shareos/err.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass + 1)); else echo "FAIL  $1"; fail=$((fail + 1)); fi; }

mkdir -p $T/bin
# fake mdadm: members/<part> holds the UUID of a partition, need/<uuid> how
# many members start the array; state in $T/st
cat > $T/bin/mdadm <<'SH'
#!/bin/sh
S=$FAKE/st; echo "$*" >> $S/calls
case "$*" in
	"--examine --export /dev/"*) p=${3#/dev/}; [ -f $S/members/$p ] && echo "MD_UUID=$(cat $S/members/$p)"; exit 0 ;;
	"--incremental --run --scan") for d in $S/added/*; do [ -d "$d" ] && touch $S/running/${d##*/}; done; exit 0 ;;
	"--incremental /dev/"*) p=${2#/dev/}; u=$(cat $S/members/$p); mkdir -p $S/added/$u $FAKE/sys/$p/holders; touch $S/added/$u/$p $FAKE/sys/$p/holders/md0
		[ $(ls $S/added/$u | wc -l) -ge $(cat $S/need/$u) ] && touch $S/running/$u; exit 0 ;;
	"--detail --scan") for d in $S/added/*; do [ -d "$d" ] || continue; u=${d##*/}
		if [ -e $S/running/$u ]; then echo "ARRAY /dev/md/v metadata=1.0 name=box:v UUID=$u"; else echo "INACTIVE-ARRAY /dev/md127 metadata=1.0 name=box:v UUID=$u"; fi; done; exit 0 ;;
esac
exit 0
SH
# sleep: one second passes; late partitions appear at their second
cat > $T/bin/sleep <<'SH'
#!/bin/sh
n=$(( $(cat $FAKE/st/slept) + 1 )); echo $n > $FAKE/st/slept
[ -f $FAKE/late.$n ] && cat $FAKE/late.$n >> $FAKE/partitions
exit 0
SH
printf '#!/bin/sh\necho "$*" >> $FAKE/st/log\n' > $T/bin/logger
printf '#!/bin/sh\nexit 1\n' > $T/bin/uci
printf '#!/bin/sh\nexit 0\n' > $T/bin/hdparm
cp $T/bin/hdparm $T/bin/blkid
chmod +x $T/bin/*

U1=11111111:22222222:33333333:44444444
U2=aaaaaaaa:bbbbbbbb:cccccccc:dddddddd
setup() {   # fresh state: setup <conf-uuids...>
	export FAKE=$T/case; rm -rf $FAKE; mkdir -p $FAKE/st/members $FAKE/st/need $FAKE/st/added $FAKE/st/running $FAKE/sys
	echo 0 > $FAKE/st/slept; : > $FAKE/st/calls; : > $FAKE/st/log
	printf 'major minor  #blocks  name\n\n   8        0  3907018584 sda\n' > $FAKE/partitions
	if [ $# -gt 0 ]; then
		{ echo "# written by shareos-storage"; echo "DEVICE partitions"; echo "HOMEHOST <ignore>"
		  for u in "$@"; do echo "ARRAY /dev/md/v metadata=1.0 name=box:v UUID=$u"; done; } > $FAKE/mdadm.conf
	fi
}
part() { echo "   8        2   3906000000 $1" >> $FAKE/partitions; mkdir -p $FAKE/sys/$1/holders; echo $2 > $FAKE/st/members/$1; }
late() { echo "   8       18   3906000000 $1" >> $FAKE/late.$3; mkdir -p $FAKE/sys/$1/holders; echo $2 > $FAKE/st/members/$1; }
need() { echo $2 > $FAKE/st/need/$1; }
# the script with its paths pointed at the fake box
boot() {
	sed -e "s|^PATH=.*|PATH=$T/bin:/usr/bin:/bin|" -e "s|^MDCONF=.*|MDCONF=$FAKE/mdadm.conf|" -e "s|^PARTITIONS=.*|PARTITIONS=$FAKE/partitions|" \
		-e "s|^SYSBLOCK=.*|SYSBLOCK=$FAKE/sys|" -e "s|^RAID_WAIT=.*|RAID_WAIT=${WAIT:-40}|" $SCRIPT > $T/storage
	grep -q "^RAID_WAIT=${WAIT:-40}\$" $T/storage || { echo "cannot point the script at the fake box"; exit 1; }
	timeout 20 dash $T/storage boot >/dev/null 2>&1
}
slept() { cat $FAKE/st/slept; }
ran() { grep -qx -- "$1" $FAKE/st/calls; }

setup $U1; need $U1 2; part sda2 $U1; part sdb2 $U1; boot
check "both disks there: mirror complete at once, no waiting" "[ -e \$FAKE/st/running/$U1 ] && [ \$(slept) = 0 ] && ! ran '--incremental --run --scan'"

setup $U1; need $U1 2; part sda2 $U1; late sdb2 $U1 9; boot
check "second disk 9 s late: waits for it, mirror complete, not started with one disk" "[ -e \$FAKE/st/running/$U1 ] && [ \$(slept) = 9 ] && ! ran '--incremental --run --scan' && [ ! -s \$FAKE/st/log ]"

setup $U1; need $U1 2; late sda2 $U1 3; late sdb2 $U1 5; boot
check "stripe/span whose disks are both late: started when the last one is there" "[ -e \$FAKE/st/running/$U1 ] && [ \$(slept) = 5 ]"

WAIT=6; setup $U1; need $U1 2; part sda2 $U1; boot; WAIT=40
check "disk never comes: after the limit the mirror starts degraded, logged" "[ -e \$FAKE/st/running/$U1 ] && [ \$(slept) = 6 ] && ran '--incremental --run --scan' && grep -q 'RAID incomplete after 6s' \$FAKE/st/log"

setup $U1; need $U1 2; part sda2 $U1; part sdb2 $U1; part sdc1 $U2; boot
check "foreign RAID member (not in mdadm.conf) is left alone" "! ran '--incremental /dev/sdc1' && [ ! -d \$FAKE/st/added/$U2 ]"

setup $U1 $U2; need $U1 2; need $U2 2; part sda2 $U1; part sdb2 $U1; part sda3 $U2; late sdb3 $U2 4; boot
check "two arrays, one complete, one late: waits for the late one only" "[ -e \$FAKE/st/running/$U1 ] && [ -e \$FAKE/st/running/$U2 ] && [ \$(slept) = 4 ]"

setup $U1; need $U1 2; part sda2 $U1; part sdb2 $U1; mkdir -p $FAKE/sys/sda2/holders; touch $FAKE/sys/sda2/holders/md0; touch $FAKE/st/running/$U1; mkdir -p $FAKE/st/added/$U1; boot
check "partitions already in an array are not examined again" "! ran '--examine --export /dev/sda2'"

setup; part sda2 $U1; part sdb2 $U1; boot
check "no mdadm.conf: no waiting, nothing examined" "[ \$(slept) = 0 ] && ! grep -q -- '--examine' \$FAKE/st/calls && grep -q -- '^--assemble --scan --config=' \$FAKE/st/calls"
check "no mdadm.conf: assembled with one that names only disks (never the raw flash)" "grep -qx 'DEVICE /dev/sd\*' \$FAKE/mdadm.conf && ! grep -q 'DEVICE partitions' \$FAKE/mdadm.conf"

setup $U1; need $U1 2; part sda2 $U1; part sdb2 $U1; boot
check "mdadm.conf of an older version: 'DEVICE partitions' becomes disks only, arrays kept" "grep -qx 'DEVICE /dev/sd\*' \$FAKE/mdadm.conf && ! grep -q 'DEVICE partitions' \$FAKE/mdadm.conf && grep -q 'UUID=$U1' \$FAKE/mdadm.conf"

setup $U1; need $U1 1; part sda1 $U1; boot
check "a mirror left with one disk on purpose (superblock: 1 active) starts at once" "[ -e \$FAKE/st/running/$U1 ] && [ \$(slept) = 0 ]"

# --- repair: what a new member of a mirror must hold --------------------------
# a mirror made of a 240 GB and a 250 GB disk is as large as the smaller one;
# with the smaller one gone, it must be accepted back (the partition of the
# larger disk is not the measure)
M=$T/md; mkdir -p $M/md/dev-sdb2; echo 466497536 > $M/size; echo 264192 > $M/md/dev-sdb2/offset
fn() { dash -c "$(sed -n '/^mirror_data()/p; /^mirror_member()/,/^}/p' $SCRIPT); $1"; }
check "repair: the measure is the data of the mirror" "[ \"\$(fn 'mirror_data $M')\" = 466497536 ]"
check "repair: a member needs the data and what precedes it" "[ \"\$(fn 'mirror_member $M')\" = 466761728 ]"
check "repair: the smaller disk of an unequal mirror fits (240 GB next to 250 GB)" "[ \$((468862128 - 1024 * 2048 - 4096)) -ge \$(fn 'mirror_data $M') ] && [ 466761728 -ge \$(fn 'mirror_member $M') ]"
check "repair: no longer measured by the partition of the disk that is left" "! sed -n '/^cmd_repair()/,/^}/p' $SCRIPT | grep -q 'need=\$(cat /sys/class/block/\$sl/size)'"
rm -rf $M/md; check "repair: no offset known – the data alone" "[ \"\$(fn 'mirror_member $M')\" = 466497536 ]"

# a disk that was a member of the mirror before is taken back as it is
O=$T/old; mkdir -p $O/bin $O/sys/sda $O/sys/sda1 $O/sys/sda2 $O/sys/sdb $O/sys/sdb2 $O/sys/sdaa1
cat > $O/bin/mdadm <<SH
#!/bin/sh
case "\$*" in
	"--detail --export /dev/md127") echo "MD_LEVEL=raid1"; echo "MD_UUID=$U1" ;;
	"--examine --export /dev/sda2") echo "MD_UUID=$U1" ;;
	"--examine --export /dev/sdc2") echo "MD_UUID=$U2" ;;
	"--examine --export /dev/sdaa1") echo "MD_UUID=$U1" ;;
esac
exit 0
SH
chmod +x $O/bin/mdadm; mkdir -p $O/sys/sdc $O/sys/sdc2
om() { PATH=$O/bin:$PATH dash -c "SYSBLOCK=$O/sys; $(sed -n '/^of_disk()/p; /^old_member()/,/^}/p' $SCRIPT); old_member $1 $2"; }
check "repair: the old member of the mirror is found on the disk" "[ \"\$(om /dev/md127 sda)\" = /dev/sda2 ]"
check "repair: a member of another array is not taken" "! om /dev/md127 sdc"
check "repair: a disk without a member (and no array) gives nothing" "! om /dev/md127 sdb && ! om /dev/md0 sda"
check "repair: the old member is taken back before anything is erased" "sed -n '/^cmd_repair()/,/^}/p' $SCRIPT | awk '/old_member/{a=NR} /release_disk/{b=NR} END{exit !(a && b && a<b)}' && sed -n '/^cmd_repair()/,/^}/p' $SCRIPT | grep -q -- '--re-add \$p'"

# --- a disk is released for a new setup: D-Link keeps its swap on a small
# RAID 1 of its own; swapped on, the array cannot be stopped (#330)
F=$T/rd; mkdir -p $F/sys/md0/slaves $F/sys/md5/slaves
touch $F/sys/md0/slaves/sda1 $F/sys/md5/slaves/sdc1
printf 'Filename Type Size Used Priority\n/dev/md0 partition 1 0 -2\n/dev/md5 partition 1 0 -3\n/dev/sda3 partition 1 0 -4\n' > $F/swaps
: > $F/mounts
cat > $F/run.sh <<'SH'
uci() { :; }; umount() { :; }; partn() { :; }
swapoff() { echo "swapoff $1" >> $F/calls; sed -i "\\#^$1 #d" $F/swaps; }
mdadm() { if grep -q "^$2 " $F/swaps; then echo "busy $2"; else echo "stopped $2"; fi >> $F/calls; }
SH
sed -n '/^of_disk() /p; /^release_disk() {/,/^}/p' "$SCRIPT" | sed "s#/sys/block#$F/sys#g; s#/proc/swaps#$F/swaps#g; s#/proc/mounts#$F/mounts#g" >> $F/run.sh
F=$F bash -c '. $F/run.sh; release_disk sda'
check "release: swap on an array is turned off before the array is stopped" "[ \"\$(head -2 $F/calls | tr '\\n' ' ')\" = 'swapoff /dev/md0 stopped /dev/md0 ' ]"
check "release: swap on the disk itself is turned off, too" "grep -qx 'swapoff /dev/sda3' $F/calls"
check "release: an array of another disk and its swap stay" "! grep -q md5 $F/calls"

echo "$pass passed, $fail failed"
[ $fail = 0 ]

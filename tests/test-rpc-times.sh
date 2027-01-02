#!/bin/bash
#
# Tests the stopwatch of the rpcd plugin (shareos.system rpc_times): how long
# rpcd was busy with each method. rpcd answers one call at a time, so this is
# the time everybody else waited.
#
#   sudo tests/test-rpc-times.sh [output/dns320l]
#
# With the built ARM userland (qemu-user) in a chroot, like test-apps.sh. To
# try it against an rpcd that already runs (a build for the host):
#
#   SHAREOS_TEST_UBUS="ubus -s /tmp/ubus.sock" tests/test-rpc-times.sh
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; failed=$((failed+1)); fi; }
# an answer that is not JSON (an error of ubus) fails the check without a trace
LOAD="
try: d = json.load(sys.stdin)
except ValueError: sys.exit(1)
"
js() { python3 -c "import json,sys$LOAD
sys.exit(0 if ($1) else 1)"; }

if [ -n "${SHAREOS_TEST_UBUS:-}" ]; then
	rpc() { $SHAREOS_TEST_UBUS call "$1" "$2" "$3" 2>&1; }
	methods() { $SHAREOS_TEST_UBUS -v list 'shareos.*' 2>/dev/null; }
else
	# own UTS name space: start scripts of the box set the host name, which
	# would otherwise change the host name of the build machine
	[ -n "${SHAREOS_TEST_UTS:-}" ] || exec unshare --uts env SHAREOS_TEST_UTS=1 "$0" "$@"
	OUT=${1:-output/dns320l}
	case "$OUT" in /*) ;; *) OUT="$TOP/$OUT" ;; esac
	SQFS="$OUT/images/rootfs.squashfs"
	UNSQ="$OUT/host/bin/unsquashfs"
	QEMU=$(command -v qemu-arm-static) || { echo "install qemu-user-static"; exit 1; }
	[ -f "$SQFS" ] || { echo "no $SQFS"; exit 1; }

	T=$(mktemp -d /tmp/shareos-rpc-times-test.XXXX)
	R=$T/root
	cleanup() {
		chroot "$R" /bin/sh -c '/etc/init.d/S13rpcd stop; /etc/init.d/S12ubus stop' >/dev/null 2>&1
		for m in $(grep " $R/" /proc/mounts | awk '{print $2}' | sort -r); do umount -l "$m" 2>/dev/null; done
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
	mount --bind /dev "$R/dev"
	mount -t tmpfs tmpfs "$R/tmp"
	mkdir -p "$R/var/run/ubus" "$R/var/log"

	run() { chroot "$R" /bin/sh -c "$*" 2>&1; }
	rpc() { run "ubus call $1 $2 '$3'"; }
	methods() { run "ubus -v list 'shareos.*'"; }
	run '/etc/init.d/S12ubus start && /etc/init.d/S13rpcd start' >/dev/null
	i=0; until run 'ubus list shareos.system' | grep -q system || [ $i -ge 40 ]; do sleep 0.5; i=$((i + 1)); done
fi

# the entry of a method in an answer of rpc_times (None when it is not there)
ENTRY="e = lambda n: next((m for m in d['methods'] if m['name'] == n), None)"
jt() { python3 -c "import json,sys$LOAD
$ENTRY
sys.exit(0 if ($1) else 1)"; }

rpc shareos.system rpc_times '{"reset":true}' >/dev/null
START=$(date +%s)
for _ in 1 2 3; do rpc shareos.system info '{}' >/dev/null; done
rpc shareos.system log '{}' >/dev/null
o=$(rpc shareos.system rpc_times '{}')
check "a method is counted once per call" "echo '$o' | jt \"e('shareos.system.info')['n'] == 3 and e('shareos.system.log')['n'] == 1\"" || echo "  $o"
check "sum and highest value in whole milliseconds, the highest not above the sum" \
	"echo '$o' | jt \"all(type(m[k]) is int and m[k] >= 0 for m in d['methods'] for k in ('n', 'ms', 'max')) and all(m['max'] <= m['ms'] for m in d['methods'])\"" || echo "  $o"
check "the method that kept rpcd busy longest comes first" \
	"echo '$o' | js \"[m['ms'] for m in d['methods']] == sorted((m['ms'] for m in d['methods']), reverse=True)\"" || echo "  $o"
check "since: when the counting began" "echo '$o' | js \"$START - 5 <= d['since'] <= $START + 5\"" || echo "  $o"
check "the answer of a measured method is unchanged" "rpc shareos.system info '{}' | js \"'uptime' in d and 'hostname' in d\""
check "a method that does not exist is not counted" \
	"rpc shareos.system no_such_method '{}' >/dev/null; rpc shareos.system rpc_times '{}' | jt \"e('shareos.system.no_such_method') is None\""

# reset: the answer still holds what was counted, the next one starts anew
o=$(rpc shareos.system rpc_times '{"reset":true}')
check "reset: the answer still holds what was counted" "echo '$o' | jt \"e('shareos.system.info')['n'] == 4\"" || echo "  $o"
o=$(rpc shareos.system rpc_times '{}')
check "reset: the next answer holds only rpc_times itself" \
	"echo '$o' | js \"[m['name'] for m in d['methods']] == ['shareos.system.rpc_times'] and d['methods'][0]['n'] == 1\"" || echo "  $o"

# at most 50 entries: call every method that only reads and takes no argument
READS='status|get|list|zones|volumes|state|sensors|roots|remotes|power_schedule|openers|log|jobs|installed|info|desk_get|ddns_get|claim_state|chips|ca_get|bootlogs|bin_status|bin_info|acme_get|store_get'
rpc shareos.system rpc_times '{"reset":true}' >/dev/null
called=0
for om in $(methods | awk -v reads="^($READS)\$" '
	/^.shareos\./ { o = $1; gsub(/[^a-z._]/, "", o); next }
	o && /^\t"[a-z_]+":\{\}/ { m = $1; gsub(/[^a-z_]/, "", m); if (m ~ reads) print o ":" m }'); do
	rpc "${om%%:*}" "${om##*:}" '{}' >/dev/null; called=$((called + 1))
done
o=$(rpc shareos.system rpc_times '{}')
# rpc_times itself is counted, too (the call that reset the table)
if [ $called -ge 50 ]; then
	check "at most 50 methods in an answer ($called were called)" "echo '$o' | js \"len(d['methods']) == 50\"" || echo "  $o"
else
	check "every called method is in the answer ($called were called)" "echo '$o' | js \"len(d['methods']) == $called + 1\"" || echo "  $o"
fi

echo
echo "$pass passed, $failed failed"
[ $failed -eq 0 ]

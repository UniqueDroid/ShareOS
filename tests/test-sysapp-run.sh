#!/bin/bash
#
# Starts every program of the packed system apps once under the emulator,
# against the firmware's libraries – catches a program that was built for the
# wrong processor, misses a library or crashes at once (the packages for the
# DNS-1200-05 are never run by the other tests, which use the ARM emulator).
# Each program gets one version or help option; any exit code counts as
# started except "not found / not executable" (126, 127), a crash (signal)
# and a missing library. A program still running after 20 s started too.
#
#   tests/test-sysapp-run.sh <qemu-user> <firmware target> <dir with .sapp>
#   e.g. tests/test-sysapp-run.sh qemu-mips64-static output/octeon/target output/sysapps_octeon/sapp
#
set -u
QEMU=$1 FW=$(cd "$2" && pwd) DIR=$3
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0 fail=0
ok() { echo "PASS  $1"; pass=$((pass + 1)); }
bad() { echo "FAIL  $1"; fail=$((fail + 1)); }

# the option that makes a program say its version (and exit); -h else
opt() {
	case "$1" in
		ffmpeg|ffprobe) echo -version ;;
		strace|minidlnad|upsd|upsc|upsdrvctl|upsmon|zabbix_agentd|zabbix_get|transmission-daemon|transmission-remote|openvpn|p910nd) echo -V ;;
		airsaned) echo --help ;;   # (ends with 255)
		*) echo --version ;;
	esac
}

n=0
for p in "$DIR"/*.sapp; do
	[ -e "$p" ] || continue
	id=$(basename "$p" .sapp)
	d=$T/$id; mkdir -p "$d"
	tar -xzf "$p" -C "$d" || { bad "$id: cannot unpack"; continue; }
	[ -d "$d/bin" ] || continue
	for b in "$d"/bin/*; do
		n=$((n + 1))
		name=$(basename "$b")
		# the firmware's folders by name: qemu falls back to the host's file for a
		# path the firmware lacks (musl also searches /usr/local/lib)
		o=$(LD_LIBRARY_PATH=$d/lib:$FW/lib:$FW/usr/lib timeout 20 "$QEMU" -L "$FW" "$b" "$(opt "$name")" </dev/null 2>&1); rc=$?
		if [ $rc -eq 126 ] || [ $rc -eq 127 ] || { [ $rc -gt 128 ] && [ $rc -ne 124 ] && [ "$name/$rc" != airsaned/255 ]; } \
			|| echo "$o" | grep -qiE 'error (while )?loading shared librar|Illegal instruction|Segmentation fault|exec format error'; then
			bad "$id: $name (exit $rc) $(echo "$o" | head -3 | tr '\n' ' ')"
		else
			ok "$id: $name starts (exit $rc)"
		fi
	done
done
[ $n -gt 0 ] || bad "no programs in $DIR"

echo
echo "$pass passed, $fail failed"
[ "$fail" = 0 ]

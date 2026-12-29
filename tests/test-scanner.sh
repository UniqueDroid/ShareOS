#!/bin/bash
#
# Tests shareos-scanner (system app "scanner", #294) with the real programs of
# the app and the virtual scanner of SANE (backend "test"): finding scanners,
# sharing them (eSCL, announcement), scanning into a share and into a
# Paperless inbox, refused input, cancel, switching off.
#
#   tests/test-scanner.sh <unpacked app> [<qemu-user> <firmware target>]
#   e.g. tests/test-scanner.sh app qemu-arm-static output/dns320l/target
#
# <unpacked app>: folder with bin/, lib/ and share/ of the .sapp, or the .sapp.
# Needs python3, curl, readelf, ucode and uci in PATH (else the firmware's, with <qemu-user>).
# TARGET_CC=<compiler for the target>: needed for MIPS64, see getifaddrs-lo.c.
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
P="$TOP/src/shareos-core/usr/sbin/shareos-scanner"
T=$(readlink -f "$(mktemp -d)")
cleanup() { sh "$P" stop-all >/dev/null 2>&1; [ -n "${DEBUG:-}" ] || rm -rf "$T"; }
trap cleanup EXIT
SRC=$(readlink -f "$1")
mkdir -p "$T/app"
if [ -d "$SRC" ]; then cp -r "$SRC/." "$T/app/"; else tar -xzf "$SRC" -C "$T/app"; fi
# stack of a thread: MemSiz of GNU_STACK in the program's header (#335)
STACK=$(($(readelf -lW "$T/app/bin/airsaned" 2>/dev/null | awk '$1 == "GNU_STACK" { print $6 }')))
if [ -n "${2:-}" ]; then
	FW=$(cd "$3" && pwd)
	PRE=
	if [ -n "${TARGET_CC:-}" ]; then
		$TARGET_CC -shared -fPIC -o "$T/getifaddrs-lo.so" "$TOP/tests/getifaddrs-lo.c" || exit 1
		PRE="-E LD_PRELOAD=$T/getifaddrs-lo.so"
	fi
	for b in airsaned scanimage; do
		mv "$T/app/bin/$b" "$T/app/bin/$b.elf"
		printf '#!/bin/sh\nexec %s -L %s %s -E LD_LIBRARY_PATH=%s:%s:%s %s "$@"\n' "$2" "$FW" "$PRE" "$T/app/lib" "$FW/lib" "$FW/usr/lib" "$T/app/bin/$b.elf" > "$T/app/bin/$b"
		chmod 755 "$T/app/bin/$b"
	done
	mkdir -p "$T/host"
	printf '#!/bin/sh\nexec %s -L %s -E LD_LIBRARY_PATH=%s:%s %s -L "%s/usr/lib/ucode/*.so" "$@"\n' "$2" "$FW" "$FW/lib" "$FW/usr/lib" "$FW/usr/bin/ucode" "$FW" > "$T/host/ucode"
	chmod 755 "$T/host/ucode"; PATH=$T/host:$PATH
	if ! command -v uci >/dev/null; then   # the firmware's own
		printf '#!/bin/sh\nexec %s -L %s -E LD_LIBRARY_PATH=%s:%s %s "$@"\n' "$2" "$FW" "$FW/lib" "$FW/usr/lib" "$(find "$FW/sbin/uci" "$FW/usr/bin/uci" "$FW/usr/sbin/uci" "$FW/bin/uci" 2>/dev/null | head -1)" > "$T/host/uci"
		chmod 755 "$T/host/uci"
	fi
fi
mkdir -p "$T/etc/config" "$T/sys/bus/usb/devices/1-1" "$T/sys/bus/usb/devices/1-1:1.0" "$T/mnt/data/scans" "$T/mnt/data/tresor" "$T/mnt/data/home/anna/Paperless" "$T/conf"
# only the virtual scanner
cp "$T"/app/share/sane.d/*.conf "$T/conf/"; echo test > "$T/conf/dll.conf"
export SHAREOS_STORE_FILE="$TOP/src/shareos-core/usr/lib/shareos/store-file.sh"
export SHAREOS_SCANNER_JPEGPDF="$TOP/src/shareos-core/usr/share/shareos/jpeg-pdf.uc"
export SHAREOS_ROOT=$T SHAREOS_SCANNER_SYS=$T/sys SHAREOS_SCANNER_APP=$T/app SHAREOS_SCANNER_CONF=$T/conf SHAREOS_SCANNER_AS_ROOT=1 SHAREOS_SCANNER_PORT=$((18095 + RANDOM % 500))
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass + 1)); else echo "FAIL  $1"; failed=$((failed + 1)); fi; }
run() { sh "$P" "$@"; }
st() { run status | sed -n "s/^$1=//p" | head -1; }
waitjob() { i=0; while [ "$(st job_state)" = scanning ] && [ $i -lt 300 ]; do sleep 0.3; i=$((i + 1)); done; st job_state; }
usb() { echo "$1" > "$T/sys/bus/usb/devices/1-1/idVendor"; echo "$2" > "$T/sys/bus/usb/devices/1-1/idProduct"; echo 1 > "$T/sys/bus/usb/devices/1-1/busnum"; echo "$3" > "$T/sys/bus/usb/devices/1-1/devnum"; echo 00 > "$T/sys/bus/usb/devices/1-1/bDeviceClass"; echo ff > "$T/sys/bus/usb/devices/1-1:1.0/bInterfaceClass"; }
conf() { printf "config scanner 'main'\n\toption enabled '%s'\n" "$1" > "$T/etc/config/scanner"; }
usb 04a9 220d 4
cat > "$T/etc/config/shares" <<'E'
config share 'scans'
	option volume 'data'
config share 'tresor'
	option volume 'data'
	option vault '1'
config share 'gone'
	option volume 'data'
config share 'linked'
	option volume 'data'
E
ln -s "$T/etc" "$T/mnt/data/linked"
cat > "$T/etc/config/paperless" <<'E'
config global 'global'
config inbox 'u_anna'
	option owner 'anna'
config inbox 'secret'
	option share 'tresor'
	option path '/mnt/data/tresor/in'
config inbox 'office'
	option share 'scans'
E
printf "config user 'anna'\n\toption home 'data'\n" > "$T/etc/config/accounts"
printf "config global 'global'\n" > "$T/etc/config/storage"

conf 0
run apply
D=$(st scanner | cut -d'|' -f1)
check "airsaned: 2 MB of stack for a scan, not the 128 KB of musl (#335)" "[ $STACK = 2097152 ]"
check "the scanner is found, with modes and size" "[ '$D' = test:0 ] && run status | grep -q '^scanner=test:0|Noname|frontend-tester|Gray+Color|75,100,150,200,300,400,600|200|200$'"
check "resolutions stop at 600 dpi" "! run status | grep '^scanner=' | grep -q 1200"
check "not shared while switched off" "[ \"\$(st running)\" = 0 ] && ! ls $T/etc/avahi/services/*.service >/dev/null 2>&1"

# --- the Scan button
for f in pdf jpeg png; do
	case $f in pdf) ext=pdf magic='PDF document' ;; jpeg) ext=jpg magic='JPEG image' ;; png) ext=png magic='PNG image' ;; esac
	rm -f "$T"/mnt/data/scans/*
	run scan test:0 color 75 $f a4 share:scans
	r=$(waitjob); n=$(st job_file)
	check "scan as $f into a share" "[ '$r' = done ] && echo '$n' | grep -qE '^Scan_[0-9-]+_[0-9-]+\.$ext\$' && file -b '$T/mnt/data/scans/$n' | grep -q '$magic'"
	[ $f = pdf ] || check "the $f is whole, to its last byte" "python3 -c 'import sys; b=open(sys.argv[1],\"rb\").read(); sys.exit(not b.endswith((b\"\\xff\\xd9\", b\"IEND\\xaeB\\x60\\x82\")))' '$T/mnt/data/scans/$n'"
	[ $f = pdf ] && check "the PDF is whole: table, lengths, size of the page" "'$TOP/tests/check-pdf.py' '$T/mnt/data/scans/$n' 200 200"
done
check "no half-written file is left" "[ \"\$(ls -A $T/mnt/data/scans | wc -l)\" = 1 ]"
run scan test:0 gray 100 pdf full inbox:u_anna; r=$(waitjob)
check "scan into a personal Paperless inbox" "[ $r = done ] && [ -s \"$T/mnt/data/home/anna/Paperless/\$(st job_file)\" ]"
check "a gray page as PDF: whole too" "'$TOP/tests/check-pdf.py' \"$T/mnt/data/home/anna/Paperless/\$(st job_file)\" 200 200"
run scan test:0 gray 75 pdf a5 inbox:office; r=$(waitjob)
check "scan into a shared Paperless inbox" "[ $r = done ] && [ -s \"$T/mnt/data/scans/\$(st job_file)\" ]"

# links in the place of the file, planted by a user of the share
mkdir "$T/outside"; now=$(date +%s)
for i in 0 1 2 3 4 5 6 7 8; do ln -s "$T/outside" "$T/mnt/data/scans/Scan_$(date -d "@$((now + i))" '+%Y-%m-%d_%H-%M-%S').pdf" 2>/dev/null; done
run scan test:0 gray 75 pdf a5 share:scans; r=$(waitjob); n=$(st job_file)
check "a link in the place of the file is not followed" "[ $r = done ] && [ -f '$T/mnt/data/scans/$n' ] && [ ! -L '$T/mnt/data/scans/$n' ] && [ -z \"\$(ls -A $T/outside)\" ]"

# --- refused
check "refused: a vault" "run scan test:0 gray 75 pdf a4 share:tresor | grep -q 'not into a vault'"
check "refused: a vault, by an inbox with a folder of its own" "run scan test:0 gray 75 pdf a4 inbox:secret | grep -q 'not into a vault'"
check "refused: a folder that is not there" "run scan test:0 gray 75 pdf a4 share:gone | grep -q 'does not exist'"
check "refused: a folder that is a link" "run scan test:0 gray 75 pdf a4 share:linked | grep -q 'is a link'"
check "refused: unknown share, inbox and kind" "run scan test:0 gray 75 pdf a4 share:nope | grep -q 'unknown target' && run scan test:0 gray 75 pdf a4 inbox:nope | grep -q 'unknown target' && run scan test:0 gray 75 pdf a4 '/etc' | grep -q 'unknown target'"
check "refused: unknown scanner, resolution, format, mode" "run scan 'x;id' gray 75 pdf a4 share:scans | grep -q 'no such scanner' && run scan test:0 gray 1200 pdf a4 share:scans | grep -q 'invalid resolution' && run scan test:0 gray 75 exe a4 share:scans | grep -q 'invalid format' && run scan test:0 sepia 75 pdf a4 share:scans | grep -q 'invalid mode'"
check "refused: a mode the scanner does not have" "run scan test:0 lineart 75 pdf a4 share:scans | grep -q 'does not have this mode'"

# --- a slow scan: only one at a time, cancel
sed -i 's/^read-delay .*/read-delay true/; s/^read-delay-duration .*/read-delay-duration 200000/' "$T/conf/test.conf"
rm -f "$T"/mnt/data/scans/* "$T"/mnt/data/scans/.[!.]*
run scan test:0 color 300 png a4 share:scans; sleep 2
check "a second scan has to wait" "run scan test:0 gray 75 pdf a4 share:scans | grep -q 'already running'"
check "progress while scanning" "[ \"\$(st job_state)\" = scanning ] && st job_percent | grep -qE '^[0-9]*$'"
check "while it is written: hidden, in a folder closed to others" "[ \"\$(stat -c %a $T/mnt/data/scans/.scan.*)\" = 700 ] && [ \"\$(ls $T/mnt/data/scans | wc -l)\" = 0 ]"
run cancel
check "cancel: stopped, nothing left behind" "[ \"\$(st job_state)\" = canceled ] && [ -z \"\$(ls -A $T/mnt/data/scans)\" ] && ! pgrep -f '$T/app.*scanimage' >/dev/null"

# --- in the network
conf 1
run apply
U=http://127.0.0.1:$SHAREOS_SCANNER_PORT/eSCL
check "switched on: shared and running" "[ \"\$(st running)\" = 1 ]"
check "announced as _uscan._tcp with its port" "grep -q '<type>_uscan._tcp</type>' $T/etc/avahi/services/shareos-scanner-1.service && grep -q '<port>$SHAREOS_SCANNER_PORT</port>' $T/etc/avahi/services/shareos-scanner-1.service && grep -q 'rs=eSCL' $T/etc/avahi/services/shareos-scanner-*.service"
check "the announcements are well-formed XML" "python3 -c 'import sys, xml.dom.minidom as m; [m.parse(f) for f in sys.argv[1:]]' $T/etc/avahi/services/*.service"
check "eSCL: capabilities, nothing above 600 dpi" "curl -s $U/ScannerCapabilities | grep -q 'frontend-tester' && ! curl -s $U/ScannerCapabilities | grep -qE 'Resolution>(1200|800)<'"
sed -i 's/^read-delay .*/read-delay false/' "$T/conf/test.conf"
kill "$(cat "$T/tmp/shareos-scanner/airsaned.pid")"; sleep 1; run apply
J=$(curl -s -D - -o /dev/null -X POST -H 'Content-Type: text/xml' --data '<?xml version="1.0"?><scan:ScanSettings xmlns:scan="http://schemas.hp.com/imaging/escl/2011/05/03" xmlns:pwg="http://www.pwg.org/schemas/2010/12/sm"><pwg:Version>2.0</pwg:Version><pwg:ScanRegions><pwg:ScanRegion><pwg:XOffset>0</pwg:XOffset><pwg:YOffset>0</pwg:YOffset><pwg:Width>1200</pwg:Width><pwg:Height>1200</pwg:Height><pwg:ContentRegionUnits>escl:ThreeHundredthsOfInches</pwg:ContentRegionUnits></pwg:ScanRegion></pwg:ScanRegions><pwg:InputSource>Platen</pwg:InputSource><scan:ColorMode>RGB24</scan:ColorMode><scan:XResolution>75</scan:XResolution><scan:YResolution>75</scan:YResolution><pwg:DocumentFormat>image/jpeg</pwg:DocumentFormat></scan:ScanSettings>' "$U/ScanJobs" | tr -d '\r' | sed -n 's/^[Ll]ocation: *//p' | sed 's#^.*/eSCL#/eSCL#')
curl -s --max-time 120 -o "$T/net.jpg" "${U%/eSCL}$J/NextDocument"
check "eSCL: a page scanned over the network is a JPEG" "file -b $T/net.jpg | grep -q 'JPEG image'"

check "eSCL: that JPEG is whole" "python3 -c 'import sys; sys.exit(not open(sys.argv[1],\"rb\").read().endswith(b\"\\xff\\xd9\"))' $T/net.jpg"

# --- unplugged, switched off
a=$(cat "$T/tmp/shareos-scanner/airsaned.pid"); run apply
check "nothing changed: nothing restarted" "[ \"\$(cat $T/tmp/shareos-scanner/airsaned.pid)\" = $a ]"
usb 04a9 2225 7; run apply
check "another USB device: looked again, restarted" "[ \"\$(cat $T/tmp/shareos-scanner/airsaned.pid)\" != $a ] && [ \"\$(st running)\" = 1 ]"
: > "$T/conf/dll.conf"; usb 04a9 2225 8; run apply
check "no scanner left: service off, announcement gone" "[ \"\$(st running)\" = 0 ] && ! ls $T/etc/avahi/services/*.service >/dev/null 2>&1"
echo test > "$T/conf/dll.conf"; run refresh
check "search again by hand" "[ \"\$(st running)\" = 1 ]"
conf 0; run apply
check "switched off: not in the network any more" "[ \"\$(st running)\" = 0 ] && ! ls $T/etc/avahi/services/*.service >/dev/null 2>&1"
check "boot while switched off: nothing starts" "run boot && [ \"\$(st running)\" = 0 ]"

echo
echo "test-scanner: $pass passed, $failed failed"
[ $failed = 0 ]

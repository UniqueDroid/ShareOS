#!/bin/sh
#
# Scanners that are in the network by themselves (shareos-escl and the Scan
# button of shareos-scanner), against tests/escl-device.py: finding with mDNS,
# adding, scanning into shares, busy and refusing scanners, cancel. The system
# app "scanner" is not there on purpose.
#
#   tests/test-escl.sh <qemu-user> <firmware target>
#
# ucode and uci come from the firmware; needs python3 and curl.
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
[ $# = 2 ] || { sed -n '3,12s/^# \{0,1\}//p' "$0"; exit 2; }
FW=$(cd "$2" && pwd)
T=$(mktemp -d); PORT=$((20000 + $$ % 9000)); MDNS=$((PORT + 1)); DEV=
trap '[ -n "$DEV" ] && kill $DEV 2>/dev/null; rm -rf "$T"' EXIT
pass=0 failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass + 1)); else echo "FAIL  $1"; failed=$((failed + 1)); fi; }

mkdir -p "$T/bin" "$T/etc/config" "$T/tmp" "$T/mnt/data/scans" "$T/mnt/data/tresor" "$T/dev"
for b in ucode uci; do
	p=$(find "$FW/usr/bin/$b" "$FW/sbin/$b" "$FW/usr/sbin/$b" "$FW/bin/$b" 2>/dev/null | head -1)
	printf '#!/bin/sh\nexec %s -L %s -E LD_LIBRARY_PATH=%s:%s %s "$@"\n' "$1" "$FW" "$FW/lib" "$FW/usr/lib" "$p$([ $b = ucode ] && echo " -L '$FW/usr/lib/ucode/*.so'")" > "$T/bin/$b"
	chmod 755 "$T/bin/$b"
done
PATH=$T/bin:$PATH
printf "config share 'scans'\n\toption volume 'data'\nconfig share 'tresor'\n\toption volume 'data'\n\toption vault '1'\n" > "$T/etc/config/shares"
printf "config scanner 'main'\n\toption enabled '0'\n" > "$T/etc/config/scanner"
export SHAREOS_STORE_FILE="$TOP/src/shareos-core/usr/lib/shareos/store-file.sh"
export SHAREOS_ROOT="$T" SHAREOS_SCANNER_SYS="$T/sys" SHAREOS_SCANNER_APP="$T/no-app" SHAREOS_SCANNER_AS_ROOT=1
export SHAREOS_ESCL_MDNS="127.0.0.1:$MDNS" SHAREOS_SCANNER_ESCL="ucode $TOP/src/shareos-core/usr/sbin/shareos-escl"
escl() { ucode "$TOP/src/shareos-core/usr/sbin/shareos-escl" "$@"; }
run() { "$TOP/src/shareos-core/usr/sbin/shareos-scanner" "$@"; }
st() { run status | sed -n "s/^$1=//p" | head -1; }
waitjob() { i=0; while [ "$(st job_state)" = scanning ] && [ $i -lt 300 ]; do sleep 0.3; i=$((i + 1)); done; st job_state; }
mode() { echo "$1" > "$T/mode"; }

python3 "$TOP/tests/escl-device.py" $PORT $MDNS "$T/log" & DEV=$!
i=0; until curl -s -o /dev/null "http://127.0.0.1:$PORT/" || [ $i -gt 50 ]; do sleep 0.1; i=$((i + 1)); done

check "nothing added: no scanner in the status, app not installed" "run status | grep -q '^installed=0' && ! run status | grep -q '^scanner='"
escl find > "$T/found"
check "found with mDNS (broken answers ignored, address asked for)" "[ \"\$(cat $T/found)\" = 'http://127.0.0.1:$PORT/eSCL|ACME Tank 5100' ]"
check "refused: a public address, a name, a command" "(for a in 8.8.8.8 printer.local '10.0.0.1;id' 'http://1.1.1.1/eSCL' 'http://10.0.0.1/../x' \"http://10.0.0.1/a'b\" 172.32.0.1 10.0.0.300; do escl add \"\$a\" | grep -q '^error: a private IPv4' || exit 1; done)"
check "refused: nobody there" "escl add 127.0.0.1:1 | grep -q '^error: no scanner answers'"
mode feeder
check "refused: a scanner without a glass" "escl add 127.0.0.1:$PORT | grep -q '^error: the scanner has no glass'"
mode ok
check "added by address" "[ \"\$(escl add 127.0.0.1:$PORT)\" = net1 ]"
check "added twice: still one" "[ \"\$(escl add http://127.0.0.1:$PORT/eSCL)\" = net1 ] && [ \"\$(escl list | wc -l)\" = 1 ]"
check "in the status with what it can do, nothing above 600 dpi" "[ \"\$(st scanner)\" = 'escl:net1|ACME|Tank 5100 x series|Color+Gray+Black|75,100,150,200,300,400,600|215.9|297.0|pdf,jpeg|http://127.0.0.1:$PORT/eSCL|2.63' ]"
check "its serial number is not kept" "! grep -rq SECRET $T/etc"

r=$(run scan escl:net1 color 300 pdf a4 share:scans; waitjob); n=$(st job_file)
check "scan as PDF into a share" "[ '$r' = done ] && [ \"\$(head -c 8 '$T/mnt/data/scans/$n')\" = '%PDF-1.7' ]"
check "asked for the right page" "grep -q '<pwg:Version>2.63</pwg:Version>.*<pwg:Width>2480</pwg:Width><pwg:Height>3508</pwg:Height>.*<scan:ColorMode>RGB24<.*<scan:XResolution>300<' $T/log.xml && python3 -c 'import sys, xml.dom.minidom as m; m.parse(sys.argv[1])' $T/log.xml"
run scan escl:net1 lineart 150 jpeg full share:scans; r=$(waitjob); n=$(st job_file)
check "scan as JPEG, black and white, whole glass" "[ $r = done ] && echo '$n' | grep -q 'jpg\$' && grep -q '<pwg:Width>2550</pwg:Width><pwg:Height>3508</pwg:Height>.*BlackAndWhite1.*image/jpeg' $T/log.xml"
check "the job is ended at the scanner" "grep -q '^DELETE /eSCL/ScanJobs/job1' $T/log"
check "refused: PNG, a vault, an unknown scanner" "run scan escl:net1 gray 150 png a4 share:scans | grep -q 'invalid format' && run scan escl:net1 gray 150 pdf a4 share:tresor | grep -q 'not into a vault' && run scan escl:net9 gray 150 pdf a4 share:scans | grep -q 'no such scanner'"

rm -f "$T"/mnt/data/scans/*
mode busy; run scan escl:net1 gray 150 pdf a4 share:scans; r=$(waitjob)
check "busy at first: waits for it" "[ $r = done ]"
rm -f "$T"/mnt/data/scans/*
for x in "refuse:refused the job (409)" "nopage:sent no page" "evil:refused the job (no address)"; do
	mode "${x%%:*}"; run scan escl:net1 gray 150 pdf a4 share:scans; r=$(waitjob)
	check "${x%%:*}: failed, with the reason, nothing left behind" "[ $r = failed ] && st job_error | grep -qF '${x#*:}' && [ -z \"\$(ls -A $T/mnt/data/scans)\" ]"
done
for m in slow always-busy; do
	mode $m; : > "$T/log"; run scan escl:net1 gray 150 pdf a4 share:scans; sleep 3
	check "$m: scanning, only one at a time" "[ \"\$(st job_state)\" = scanning ] && run scan escl:net1 gray 150 pdf a4 share:scans | grep -q 'already running'"
	s=$(date +%s); run cancel
	check "$m: canceled at once, nothing left behind" "[ \$((\$(date +%s) - $s)) -lt 6 ] && [ \"\$(st job_state)\" = canceled ] && [ -z \"\$(ls -A $T/mnt/data/scans)\" ]"
done
kill $DEV; wait $DEV 2>/dev/null; DEV=
run scan escl:net1 gray 150 pdf a4 share:scans; r=$(waitjob)
check "switched off: does not answer" "[ $r = failed ] && st job_error | grep -q 'does not answer'"
check "removed" "escl remove net1 && ! run status | grep -q '^scanner=' && escl remove net1 | grep -q 'no such scanner' && escl remove main | grep -q 'no such scanner'"

echo
echo "test-escl: $pass passed, $failed failed"
[ $failed = 0 ]

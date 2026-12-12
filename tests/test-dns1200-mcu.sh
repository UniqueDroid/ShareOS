#!/bin/sh
#
# DNS-1200-05: dns1200-mcu against a simulated microcontroller on a pseudo
# terminal – the frames it sends, the acknowledgement it waits for and the
# answers it reads (protocol: D-Link's up_send_ctl/up_read_daemon, checked
# on a box under D-Link's firmware).
#
#   tests/test-dns1200-mcu.sh
#
TOP=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d)
trap 'kill $SIM 2>/dev/null; rm -rf "$W"' EXIT
cc -O2 -Wall -Wextra -Werror -o "$W/dns1200-mcu" "$TOP/src/dns1200-mcu/dns1200-mcu.c" || { echo "FAIL  build"; exit 1; }

# the microcontroller: acknowledges every frame, answers clock and version
# requests, logs what it got; "noack" in $W/mode makes it stay silent
cat > "$W/sim.py" <<'EOF'
import os, pty, sys, threading, time, tty
w = sys.argv[1]
master, slave = pty.openpty()
tty.setraw(slave)
os.symlink(os.ttyname(slave), w + '/port')
# a button pressed at the box: <w>/press holds the type byte (hex)
def buttons():
    while True:
        try:
            t = int(open(w + '/press').read(), 16)
            os.unlink(w + '/press')
            os.write(master, bytes([0xfa, t, 0, 0, 0, 0, 0xfb]))
        except FileNotFoundError:
            pass
        time.sleep(0.05)
threading.Thread(target=buttons, daemon=True).start()
clock = {1: 0x42, 2: 0x27, 3: 0x17, 5: 0x28, 6: 0x11, 7: 0x26}
buf = b''
while True:
    buf += os.read(master, 64)
    while b'\xfb' in buf:
        f, buf = buf.split(b'\xfb', 1)
        f = f[f.find(b'\xfa'):] + b'\xfb'
        with open(w + '/log', 'a') as l:
            l.write(f.hex(' ') + '\n')
        if os.path.exists(w + '/noack'):
            continue
        # a button pressed just while a command waits for its acknowledgement
        if os.path.exists(w + '/button'):
            os.write(master, bytes([0xfa, int(open(w + '/button').read(), 16), 0, 0, 0, 0, 0xfb]))
            os.unlink(w + '/button')
        os.write(master, bytes([0xfa, 0x30, 0, 0, 0, 0, 0xfb]))
        if f[1] == 0x01 and f[3] == 0x01:
            os.write(master, bytes([0xfa, 0x01, f[2], 0x01, 0, clock[f[2]], 0xfb]))
        if f[1] == 0x03 and f[2] == 0x05:
            os.write(master, bytes([0xfa, 0x03, 0x05, 0x00, 0, 0x0e, 0xfb]))
EOF
python3 "$W/sim.py" "$W" & SIM=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -e "$W/port" ] && break; sleep 0.2; done
export DNS1200_MCU_PORT="$W/port" DNS1200_MCU_EVENTS="$W/events"

pass=0; failed=0
check() { # name, expected, got
	if [ "$2" = "$3" ]; then echo "PASS  $1"; pass=$((pass+1))
	else echo "FAIL  $1"; echo "      want: $2"; echo "      got:  $3"; failed=$((failed+1)); fi
}
run() { : > "$W/log"; "$W/dns1200-mcu" "$@"; }
sent() { tr '\n' '|' < "$W/log"; }

run ready; check "ready (DeviceReady)" "fa 03 01 00 00 00 fb|" "$(sent)"

out=$(run version); check "version: 0x0e -> 0.00b14" "0.00b14" "$out"
check "version: frame" "fa 03 05 00 00 00 fb|" "$(sent)"

out=$(run time); check "time: six registers read as BCD" "2026-11-28 17:27:42 UTC" "$out"
check "time: frames for year, month, day, hour, minute, second" \
	"fa 01 07 01 01 00 fb|fa 01 06 01 01 00 fb|fa 01 05 01 01 00 fb|fa 01 03 01 01 00 fb|fa 01 02 01 01 00 fb|fa 01 01 01 01 00 fb|" "$(sent)"

run name ShareOS; check "name: length and ASCII" "fa 04 01 00 07 53 68 61 72 65 4f 53 fb|" "$(sent)"
run name "" 2>/dev/null; check "name: empty is refused, nothing sent" "1:" "$?:$(sent)"
run name "123456789012345678901" 2>/dev/null; check "name: longer than 20 is refused" "1:" "$?:$(sent)"
run name "$(printf 'a\tb')" 2>/dev/null; check "name: control characters are refused" "1:" "$?:$(sent)"

run ip 1 10.241.1.125; check "ip: port 1, two half bytes per byte, low half first" "fa 04 02 01 08 0a 00 01 0f 01 00 0d 07 fb|" "$(sent)"
run ip 2 192.168.0.1; check "ip: port 2" "fa 04 02 02 08 00 0c 08 0a 00 00 01 00 fb|" "$(sent)"
run ip 1 none; check "ip: port 1 without address (SysIP1Dis)" "fa 04 02 04 00 00 fb|" "$(sent)"
run ip 2 none; check "ip: port 2 without address (SysIP2Dis)" "fa 04 02 08 00 00 fb|" "$(sent)"
run ip 3 10.0.0.1 2>/dev/null; check "ip: port 3 is refused" "1:" "$?:$(sent)"
run ip 1 10.0.0.256 2>/dev/null; check "ip: bad address is refused" "1:" "$?:$(sent)"

run disk 1 1; check "disk: bay 1 with a disk (HDDExist: flag, then the bay as a bit)" "fa 04 03 01 01 01 fb|" "$(sent)"
run disk 2 1; check "disk: bay 2 with a disk" "fa 04 03 01 01 02 fb|" "$(sent)"
run disk 5 0; check "disk: bay 5 empty" "fa 04 03 00 01 10 fb|" "$(sent)"
run disk 6 1 2>/dev/null; check "disk: bay 6 is refused" "1:" "$?:$(sent)"
run disk 1 2 2>/dev/null; check "disk: only 0 or 1" "1:" "$?:$(sent)"
run fan half; check "fan half" "fa 02 00 01 00 00 fb|" "$(sent)"
run fan full; check "fan full" "fa 02 00 02 00 00 fb|" "$(sent)"
run fan off; check "fan off" "fa 02 00 00 00 00 fb|" "$(sent)"
run fan max 2>/dev/null; check "fan max is refused" "1:" "$?:$(sent)"

run shutdown 2>/dev/null; check "unknown command (shutdown): nothing sent" "2:" "$?:$(sent)"

run off; check "off (DeviceShutdown 30)" "fa 03 03 01 01 1e fb|" "$(sent)"
run restart; check "restart (MCUReset 30)" "fa 03 03 02 01 1e fb|" "$(sent)"

# buttons: a press while another command talks is kept, not taken as its answer
rm -f "$W/events"; echo 24 > "$W/button"
run fan half; rc=$?
check "button during a command: the command still gets its acknowledgement" "0:fa 02 00 01 00 00 fb|" "$rc:$(sent)"
check "button during a command: kept for watch" "reset-push" "$(cat "$W/events" 2>/dev/null)"
"$W/dns1200-mcu" watch > "$W/watch.out" & WATCH=$!
sleep 1; echo 22 > "$W/press"; sleep 1; echo 25 > "$W/press"; sleep 1
run fan full >/dev/null 2>&1; echo 23 > "$W/press"; sleep 1
kill $WATCH 2>/dev/null; wait $WATCH 2>/dev/null
check "watch: kept and new presses, one per line, in order" "reset-push|reset|function-push|power-push|" "$(tr '\n' '|' < "$W/watch.out")"
check "watch: the event file is emptied" "" "$(cat "$W/events" 2>/dev/null)"
check "watch: the fan command in between still worked" "fa 02 00 02 00 00 fb|" "$(sent)"
echo 21 > "$W/press"; sleep 0.3
out=$(run listen 1); check "listen: shows the press itself" "power: fa 21 00 00 00 00 fb" "$out"

touch "$W/noack"
run fan full 2>/dev/null; rc=$?
check "no acknowledgement: ten tries, then an error" "1:10" "$rc:$(grep -c . "$W/log")"
rm -f "$W/noack"

echo
echo "$pass passed, $failed failed"
[ $failed = 0 ]

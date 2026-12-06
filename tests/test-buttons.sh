#!/bin/bash
#
# Tests the reset/USB button handling (shareos-buttons) with recorded input
# events and the access reset (shareos-reset-access) on a fake root.
#
#   LD_LIBRARY_PATH=<hostroot>/lib tests/test-buttons.sh <hostroot>/bin
#
set -u
BIN=${1:?path to the host ucode/uci binaries}
TOP=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; echo "      $3"; failed=$((failed+1)); fi; }

# recorded events: (time, code, value); 0x198 = reset, 0x85 = USB, value 2 = repeat
python3 - "$T" <<'PY'
import struct, sys
T = sys.argv[1]
def ev(t, code, val):
    s = int(t); return struct.pack('<IIHHi', s, round((t - s) * 1e6), 1, code, val)
syn = lambda t: struct.pack('<IIHHi', int(t), 0, 0, 0, 0)
R, U = 0x198, 0x85
seqs = {'short': [(100, R, 1), (102.5, R, 0)],
        'access': [(100, R, 1), (100.5, R, 2), (107.2, R, 0)],
        'cancel': [(100, R, 1), (112, R, 0)],
        'factory': [(100, R, 1), (116, R, 0)],
        'usb': [(100, U, 1), (100.2, U, 0)],
        'usb-long': [(100, U, 1), (100.5, U, 2), (103.6, U, 0)],
        'power': [(100, 0x74, 1), (100.2, 0x74, 0)],
        'release-only': [(100, R, 0)]}
for n, q in seqs.items():
    open(f'{T}/{n}.ev', 'wb').write(b''.join(ev(*e) + syn(e[0]) for e in q))
PY
mkdir -p $T/conf; : > $T/conf/shareos
# claimed box (root has a hash) and a new box (root locked); never the host's /etc/shadow
echo 'root:$6$salt$abcdefghijklmnopqrstuv:20000:0:99999:7:::' > $T/shadow
echo 'root:!:20000:0:99999:7:::' > $T/shadow-locked
btn() { SHAREOS_BUTTONS_SHADOW=${SHADOW:-$T/shadow} SHAREOS_BUTTONS_CONF=$T/conf SHAREOS_BUTTONS_DDPID=$T/dd.pid SHAREOS_BUTTONS_DEV=$T/$1.ev SHAREOS_BUTTONS_DRY=1 SHAREOS_BUTTONS_USB="${2:-}" \
	"$BIN/ucode" -L "$(dirname "$BIN")/lib/ucode" -S "$TOP/src/shareos-core/usr/sbin/shareos-buttons" 2>&1; }

o=$(btn short);   check "reset < 5 s: nothing" "! echo \"\$o\" | grep -q '^run:'" "$o"
o=$(SHADOW=$T/shadow-locked btn short); check "new box (root locked): reset < 5 s opens the claim window (boxes without a USB button)" "echo \"\$o\" | grep -qx 'run: mkdir -p /run/shareos && touch /run/shareos/claim-window'" "$o"
o=$(SHADOW=$T/shadow-locked btn access); check "new box (root locked): reset 5-10 s stays the access reset" "echo \"\$o\" | grep -qx 'run: /usr/sbin/shareos-reset-access --yes'" "$o"
check "the PID of the dd is written for S05board" "grep -qE '^[0-9]+\$' $T/dd.pid" "$(cat $T/dd.pid 2>&1)"
o=$(btn access);  check "reset 5-10 s: access reset" "echo \"\$o\" | grep -qx 'run: /usr/sbin/shareos-reset-access --yes'" "$o"
o=$(btn cancel);  check "reset 10-15 s: cancelled" "! echo \"\$o\" | grep -q '^run:' && echo \"\$o\" | grep -q cancelled" "$o"
o=$(btn factory); check "reset >= 15 s: factory reset" "echo \"\$o\" | grep -qx 'run: /usr/sbin/shareos-factory-reset --yes'" "$o"
o=$(btn release-only); check "release without press ignored" "[ -z \"\$o\" ]" "$o"
o=$(SHAREOS_UPDATE=/bin/false btn power); check "power button: shuts down" "echo \"\$o\" | grep -qx 'run: /sbin/poweroff'" "$o"
printf '#!/bin/sh\n[ "$1" = busy ]\n' > $T/updater; chmod 755 $T/updater
o=$(SHAREOS_UPDATE=$T/updater btn power); check "power button while firmware is being written: ignored" "! echo \"\$o\" | grep -q '^run:' && echo \"\$o\" | grep -q 'firmware is being written'" "$o"
o=$(btn usb "$(printf '/dev/sdc1 /mnt/usb-A vfat\n/dev/sdc2 /mnt/usb-B ext4\n/dev/sdd1 /mnt/usb-C exfat')")
check "USB button ejects every USB disk once" "[ \"\$(echo \"\$o\" | grep -c '^run: /usr/sbin/shareos-usb eject')\" = 2 ] && echo \"\$o\" | grep -q 'eject sdc$' && echo \"\$o\" | grep -q 'eject sdd$'" "$o"
o=$(btn usb "");  check "USB button without drives: only a log line" "! echo \"\$o\" | grep -q '^run:' && echo \"\$o\" | grep -q 'no USB drive'" "$o"
printf "config usbcopy 'usbcopy'\n\toption enabled '1'\n" > $T/conf/shareos
o=$(btn usb "/dev/sdc1 /mnt/usb-A vfat"); check "USB copy on: a short press copies (in the background), removes nothing" "echo \"\$o\" | grep -qx 'run: start-stop-daemon -S -b -x /usr/sbin/shareos-usb -- copy' && ! echo \"\$o\" | grep -q eject" "$o"
o=$(btn usb-long "/dev/sdc1 /mnt/usb-A vfat"); check "USB copy on: held 3 s or longer removes" "echo \"\$o\" | grep -qx 'run: /usr/sbin/shareos-usb eject sdc' && ! echo \"\$o\" | grep -q copy" "$o"
: > $T/conf/shareos

# which input device is the buttons' (the kernel names it after the device-tree node)
find_dev() {   # name of the input device or "-" for none
	mkdir -p "$T/sys/event0/device" "$T/sys/event1/device"
	echo "other" > "$T/sys/event0/device/name"; rm -f "$T/sys/event1/device/name"
	[ "$1" = - ] || echo "$1" > "$T/sys/event1/device/name"
	SHAREOS_BUTTONS_SYS=$T/sys SHAREOS_BUTTONS_FIND=1 \
		"$BIN/ucode" -L "$(dirname "$BIN")/lib/ucode" -S "$TOP/src/shareos-core/usr/sbin/shareos-buttons" 2>&1
}
check "input device named gpio-keys (DNS-320L)" "[ \"\$(find_dev gpio-keys)\" = /dev/input/event1 ]" "$(find_dev gpio-keys)"
check "input device named gpio_keys (DNS-325)" "[ \"\$(find_dev gpio_keys)\" = /dev/input/event1 ]" "$(find_dev gpio_keys)"
check "no gpio-keys input device: none found" "[ \"\$(find_dev -)\" = none ]" "$(find_dev -)"

o=$(SHADOW=$T/shadow-locked btn usb "/dev/sdc1 /mnt/usb-A vfat"); check "new box (root locked): USB button opens the claim window, removes nothing" "echo \"\$o\" | grep -qx 'run: mkdir -p /run/shareos && touch /run/shareos/claim-window' && ! echo \"\$o\" | grep -q eject" "$o"

# DNS-1200-05: events of its microcontroller (dns1200-mcu watch), one per line
mcu() { printf '%s\n' "$@" > $T/mcu.ev; SHAREOS_BUTTONS_SHADOW=${SHADOW:-$T/shadow} SHAREOS_BUTTONS_CONF=$T/conf SHAREOS_BUTTONS_MCU=$T/mcu.ev SHAREOS_BUTTONS_DRY=1 \
	"$BIN/ucode" -L "$(dirname "$BIN")/lib/ucode" -S "$TOP/src/shareos-core/usr/sbin/shareos-buttons" 2>&1; }
o=$(SHADOW=$T/shadow-locked SHAREOS_UPDATE=/bin/false mcu reset); check "1200, new box: reset held – claim window at once, the next reboot through the microcontroller, no restart now" "echo \"\$o\" | grep -qx 'run: mkdir -p /run/shareos && touch /run/shareos/claim-window /tmp/.mcu-restart-pending' && ! echo \"\$o\" | grep -q 'poweroff\|reset-access'" "$o"
o=$(SHAREOS_UPDATE=/bin/false mcu reset); check "1200, claimed box: reset held – access reset without its own reboot, then restart through the microcontroller" "echo \"\$o\" | grep -qx 'run: /usr/sbin/shareos-reset-access --yes --no-reboot' && echo \"\$o\" | grep -qx 'run: touch /tmp/.mcu-restart && /sbin/poweroff' && ! echo \"\$o\" | grep -q claim-window" "$o"
o=$(SHAREOS_UPDATE=$T/updater mcu reset); check "1200: reset held while firmware is being written – no restart" "! echo \"\$o\" | grep -q 'mcu-restart' && echo \"\$o\" | grep -q 'firmware is being written'" "$o"
o=$(SHAREOS_UPDATE=/bin/false mcu power); check "1200: power held – shut down" "echo \"\$o\" | grep -qx 'run: /sbin/poweroff'" "$o"
o=$(SHAREOS_UPDATE=$T/updater mcu power); check "1200: power held while firmware is being written – ignored" "! echo \"\$o\" | grep -q '^run:' && echo \"\$o\" | grep -q 'firmware is being written'" "$o"
o=$(mcu alarm unknown power-push reset-push function-push); check "1200: other events ignored" "! echo \"\$o\" | grep -q '^run:'" "$o"

# access reset on a fake root
R=$T/root; mkdir -p "$R/etc/config"
cp "$TOP/src/shareos-core/etc/config/network" "$TOP/src/shareos-core/etc/config/shareos" "$R/etc/config/"
U="$BIN/uci -c $R/etc/config"
$U set network.lan.proto=static; $U set network.lan.ipaddr=10.9.9.9; $U set network.lan.gateway=10.9.9.1; $U set network.lan.fallback=off; $U commit network
$U set shareos.web.redirect=1; $U set shareos.web.cert=/mnt/x/own.crt; $U commit shareos
o=$(SHAREOS_UCI=$BIN/uci SHAREOS_ROOT=$R sh "$TOP/src/shareos-core/usr/sbin/shareos-reset-access" --yes --no-reboot 2>&1)
check "access reset: network back to DHCP with fallback" "[ \"\$($U get network.lan.proto)\" = dhcp ] && [ -z \"\$($U get network.lan.ipaddr)\" ] && [ \"\$($U get network.lan.fallback)\" = 192.168.0.32 ]" "$o"
check "access reset: http without redirect, own certificate dropped" "[ \"\$($U get shareos.web.redirect)\" = 0 ] && ! $U get shareos.web.cert >/dev/null 2>&1" "$o"
# a USB device plugged in or removed opens the claim window of a new box (mdev)
CU=$T/cu; mkdir -p $CU/etc $CU/proc $CU/bin; printf '#!/bin/sh\necho "logger $*" >> %s/log\n' "$CU" > $CU/bin/logger; chmod 755 $CU/bin/logger
cu() { # <shadow hash> <uptime> <ACTION>
	rm -rf $CU/run; : > $CU/log; echo "root:$1:19000:0:99999:7:::" > $CU/etc/shadow; echo "$2.17 10.00" > $CU/proc/uptime
	ACTION=$3 PATH="$CU/bin:$PATH" SHAREOS_CLAIM_ROOT=$CU sh "$TOP/src/shareos-core/usr/sbin/shareos-claim-usb"
}
cu '!' 300 add; check "USB stick plugged into a new box: claim window" "[ -e $CU/run/shareos/claim-window ] && grep -q 'USB device plugged in' $CU/log" "$(cat $CU/log)"
cu '!' 300 remove; check "USB stick removed from a new box: claim window" "[ -e $CU/run/shareos/claim-window ] && grep -q 'USB device removed' $CU/log"
cu '$6$x$y' 300 add; check "USB stick on a claimed box: nothing" "[ ! -e $CU/run ]"
cu '!' 30 add; check "USB device in the first 90 seconds of a start: nothing" "[ ! -e $CU/run ]"
cu '!' 300 ''; check "coldplug (no ACTION): nothing" "[ ! -e $CU/run ]"
check "mdev runs it for every USB device, before any other rule" "grep -q \"sed -i '1i -\\\$DEVTYPE=usb_device.*shareos-claim-usb'\" $TOP/board/dlink/dns320l/post-build.sh"

# DNS-1200-05: after a held reset button the next reboot is a restart through the microcontroller
RB=$T/rb; mkdir -p $RB/bin; printf '#!/bin/sh\necho "busybox $*"\n' > $RB/bin/busybox; chmod 755 $RB/bin/busybox
sed -e "s|/tmp/|$RB/|g; s|/sbin/poweroff|echo poweroff|; s|/bin/busybox|$RB/bin/busybox|" "$TOP/board/dlink/dns320l/rootfs-overlay/sbin/reboot" > $RB/reboot
o=$(sh $RB/reboot); check "reboot without a pending restart: a plain reboot" "[ \"\$o\" = 'busybox reboot' ] && [ ! -e $RB/.mcu-restart ]" "$o"
: > $RB/.mcu-restart-pending; o=$(sh $RB/reboot); check "reboot after a held reset button: halt, the microcontroller restarts the box" "[ \"\$o\" = 'poweroff' ] && [ -e $RB/.mcu-restart ]" "$o"

o=$(sh "$TOP/src/shareos-core/usr/sbin/shareos-reset-access" 2>&1); check "access reset needs --yes" "echo \"\$o\" | grep -q 'Nothing done'" "$o"

echo; echo "$pass passed, $failed failed"
[ $failed -eq 0 ]

#!/bin/bash
#
# Host test of the model descriptions (/usr/lib/shareos/board.sh) and the
# scripts that use them: shareos-boardinfo, shareos-leds, shareos-board (fan
# and temperature backends), on a fake root per model.
#
#   tests/test-boards.sh
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
O=$TOP/board/dlink/dns320l/rootfs-overlay
export SHAREOS_BOARD_LIB=$O/usr/lib/shareos/board.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export SHAREOS_ROOT=$T/root
S=$T/stub; mkdir -p $S
# stand-ins: no uci settings (defaults), logger silent
printf '#!/bin/sh\nexit 1\n' > $S/uci; printf '#!/bin/sh\nexit 0\n' > $S/logger; chmod 755 $S/*
export PATH=$S:$PATH

pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; failed=$((failed+1)); fi; }
box() {   # model string -> fresh fake root
	rm -rf $SHAREOS_ROOT; mkdir -p $SHAREOS_ROOT/proc/device-tree $SHAREOS_ROOT/tmp/sys $SHAREOS_ROOT/sys/class/leds $SHAREOS_ROOT/sys/class/hwmon
	printf '%s\0' "$1" > $SHAREOS_ROOT/proc/device-tree/model
}
leds() { for l in "$@"; do mkdir -p $SHAREOS_ROOT/sys/class/leds/$l; echo none > $SHAREOS_ROOT/sys/class/leds/$l/trigger; echo 0 > $SHAREOS_ROOT/sys/class/leds/$l/brightness; done; }
trig() { cat $SHAREOS_ROOT/sys/class/leds/$1/trigger; }
info() { sh $O/usr/sbin/shareos-boardinfo "$@"; }

# --- detection of every model (device-tree model strings of the kernel / our DTS)
for x in "D-Link DNS-320L-rev-Ax NAS:dns320l:DNS-320L-rev-Ax:DNS320L:mcu" \
	"D-Link DNS-320-rev-Bx NAS:dns320b:DNS-320-rev-Bx:DNS320B:mcu" \
	"D-Link DNS-320 NAS (Rev A1):dns320a:DNS-320-rev-Ax:DNS323D1:mcu-temp" \
	"D-Link DNS-325 NAS (Rev A1):dns325:DNS-325-rev-Ax:DNS-325:hwmon" \
	"D-Link DNR-322L-rev-Ax NAS:dnr322l:DNR-322L-rev-Ax:DNR-322:mcu-temp" \
	"D-Link DNS-327L:dns327l:DNS-327L-rev-Ax:DNS327L:mcu"; do
	IFS=: read -r model id fw sig ctl <<< "$x"
	box "$model"
	check "$id: detected from \"$model\"" "[ \"\$(info id)\" = $id ] && [ \"\$(info fwname)\" = $fw ] && [ \"\$(info sig)\" = $sig ] && [ \"\$(info control)\" = $ctl ]"
done
box "Some other NAS"
check "unknown box: id unknown, no firmware name" "[ \"\$(info id)\" = unknown ] && [ -z \"\$(info fwname)\" ]"
# Cavium OCTEON: no device-tree model, the board type is the "system type" of /proc/cpuinfo
box ""; rm $SHAREOS_ROOT/proc/device-tree/model
printf 'system type\t\t: EBH5200 (CN5230p2.0-600-SCP)\nprocessor\t\t: 0\n' > $SHAREOS_ROOT/proc/cpuinfo
check "dns1200: detected from the system type EBH5200" "[ \"\$(info id)\" = dns1200 ] && [ \"\$(info fwname)\" = DNS-1200-05-rev-Ax ] && [ \"\$(info control)\" = mcu1200 ]"
check "dns1200: released (no devtest: claimed with a button, a root password of its own), tested on the box" "[ \"\$(info devtest)\" = 0 ] && [ \"\$(info tested)\" = 1 ]"
printf 'system type\t\t: UBNT_E100 (CN5020p1.1-500-SCP)\n' > $SHAREOS_ROOT/proc/cpuinfo
check "another OCTEON board stays unknown and is no devtest" "[ \"\$(info id)\" = unknown ] && [ \"\$(info devtest)\" = 0 ]"
box "D-Link DNS-320L-rev-Ax NAS"
check "boardinfo prints all keys" "[ \$(info | grep -c '^BOARD_') -ge 16 ] && info | grep -qx 'BOARD_TESTED=\"1\"'"
box "D-Link DNR-322L-rev-Ax NAS"
check "DNR-322L: installation and rescue mode blink the power LED (no USB LED on the front)" "info | grep -qx 'BOARD_LED_INSTALL=\"dns320:blue:power\"'"
check "DNR-322L: devtest (being added)" "[ \"\$(info devtest)\" = 1 ]"
box "D-Link DNS-327L"
check "DNS-327L: released, no LED on the pin of the microcontroller" "[ \"\$(info devtest)\" = 0 ] && info | grep -qx 'BOARD_LED_USB=\"\"' && info | grep -qx 'BOARD_LED_STATUS=\"\"'"
check "DNS-327L: installation and rescue mode blink the right disk LED" "info | grep -qx 'BOARD_LED_INSTALL=\"dns327l:amber:sata-r\"'"
box "D-Link DNS-320L-rev-Ax NAS"
check "other models: no own install LED (the USB LED is used)" "info | grep -qx 'BOARD_LED_INSTALL=\"\"'"
box "D-Link DNS-325 NAS (Rev A1)"
check "the DNS-325 counts as tested (users' boxes, discussion #88)" "[ \"\$(info tested)\" = 1 ]"
box "D-Link DNS-320-rev-Bx NAS"
check "an untested model (DNS-320 rev B) does not count as tested" "[ \"\$(info tested)\" = 0 ]"

# --- devtest: a model that is being added, and an unknown one
check "known models are no devtest" "[ \"\$(info devtest)\" = 0 ] && info | grep -qx 'BOARD_DEVTEST=\"0\"'"
box "Some other NAS"
check "an unknown model is no devtest either (claimed as usual)" "[ \"\$(info devtest)\" = 0 ]"
# a model that is being added: its case in board.sh sets BOARD_DEVTEST=1 – here
# a copy of board.sh with such a case for the unknown model
sed 's/BOARD_LED_DISK2= ;;/BOARD_LED_DISK2= BOARD_DEVTEST=1 ;;/' $O/usr/lib/shareos/board.sh > $T/board-devtest.sh
check "a case with BOARD_DEVTEST=1 counts as devtest" "[ \"\$(sh -c '. $T/board-devtest.sh; board_detect; echo \$BOARD_DEVTEST')\" = 1 ]"
# S03claim leaves root alone on a devtest box
cl() { # model -> root hash after S03claim (fake /etc, /overlay)
	box "$1"; mkdir -p $T/c/etc $T/c/overlay; : > $T/c/overlay/claim
	h=$(openssl passwd -1 -salt abcdefgh shareos); echo "root:$h:19000:0:99999:7:::" > $T/c/shadow
	sed -e "s|/proc/cmdline|$T/c/cmdline|; s|/overlay/claim|$T/c/overlay/claim|g; s|/etc/shadow|$T/c/shadow|g" $O/etc/init.d/S03claim > $T/c/S03claim
	printf '#!/bin/sh\nexec sh %s "$@"\n' $O/usr/sbin/shareos-boardinfo > $S/shareos-boardinfo
	printf '#!/bin/sh\n[ "$1" = -P ] && { read -r p <&0; openssl passwd -1 -salt abcdefgh "$p"; }\n' > $S/mkpasswd; chmod 755 $S/*
	: > $T/c/cmdline; sh $T/c/S03claim start; cut -d: -f2 $T/c/shadow
}
if command -v openssl >/dev/null; then
	check "S03claim: a new DNS-320L gets root locked" "[ \"\$(cl 'D-Link DNS-320L-rev-Ax NAS')\" = '!' ]"
	check "S03claim: the DNR-322L (devtest) keeps root / shareos" "case \"\$(cl 'D-Link DNR-322L-rev-Ax NAS')\" in '\$1\$'*) true ;; *) false ;; esac"
	check "S03claim: an unknown model gets root locked too" "[ \"\$(cl 'Some other NAS')\" = '!' ]"
	check "S03claim: a devtest box keeps root / shareos" "case \"\$(SHAREOS_BOARD_LIB=$T/board-devtest.sh cl 'Some other NAS')\" in '\$1\$'*) true ;; *) false ;; esac"
fi

# --- shareos-deviceinfo: masked for public issues, --full on request
D=$O/usr/sbin/shareos-deviceinfo
box "D-Link DNR-322L"; mkdir -p $SHAREOS_ROOT/sys/class/net/eth0 $SHAREOS_ROOT/dev $SHAREOS_ROOT/sys/class/leds/dnr:blue:power
echo "[none] timer heartbeat" > "$SHAREOS_ROOT/sys/class/leds/dnr:blue:power/trigger"
echo 00:50:43:12:ab:cd > $SHAREOS_ROOT/sys/class/net/eth0/address
printf 'Processor\t: Feroceon 88FR131 rev 1 (v5l)\nSerial\t\t: 1234567890abcdef\n' > $SHAREOS_ROOT/proc/cpuinfo
printf 'dev:    size   erasesize  name\nmtd0: 00100000 00020000 "u-boot"\nmtd1: 00020000 00020000 "u-boot-env"\n' > $SHAREOS_ROOT/proc/mtd
printf 'ABCDbootcmd=nand read 0xa00000 0x100000 0x300000\0ethaddr=00:50:43:12:ab:cd\0serialno=XYZ123456\0\0' > $SHAREOS_ROOT/dev/mtd1
printf 'console=ttyS0,115200\0' > $SHAREOS_ROOT/proc/cmdline
printf '#!/bin/sh\necho "[    0.000] Booting Linux, MAC 00:50:43:12:ab:cd"\n' > $S/dmesg; chmod 755 $S/dmesg
# GPIO chips as kernel 6.18 shows them without GPIO_SYSFS: /sys/bus/gpio
# links to the controller, its device tree node has "ngpios"
G=$SHAREOS_ROOT/sys/devices/platform/ocp/f1010100.gpio
mkdir -p $G/gpiochip0/of_node $SHAREOS_ROOT/sys/bus/gpio/devices
printf '\000\000\000\040' > $G/gpiochip0/of_node/ngpios
ln -s ../../../devices/platform/ocp/f1010100.gpio/gpiochip0 $SHAREOS_ROOT/sys/bus/gpio/devices/gpiochip0
sh $D > $T/di.txt 2>&1; sh $D --full > $T/full.txt 2>&1
check "deviceinfo: model, flash, U-Boot environment, LEDs, kernel log" "grep -q 'DNR-322L' $T/di.txt && grep -q 'u-boot-env' $T/di.txt && grep -q 'bootcmd=nand read' $T/di.txt && grep -q 'dnr:blue:power: none' $T/di.txt && grep -q 'Booting Linux' $T/di.txt"
check "deviceinfo: MAC addresses and serial numbers masked by default" "! grep -qi '00:50:43:12:ab:cd\\|XYZ123456\\|1234567890abcdef' $T/di.txt && grep -q 'xx:xx:xx:xx:ab:cd' $T/di.txt && grep -q 'serialno=(masked)' $T/di.txt"
check "deviceinfo: a MAC address inside an IPv6 address and public IPv6 addresses are masked, others stay" "[ \"\$(printf 'a fe80::250:43ff:fe12:abcd/64\nb 2001:db8::11:22ff:fe0a:3/64 2a02:1:2:3:4:5:6:7 3fff::1\nc fd00::1:2:3:4\nusb 2109:3431\nt 2026-12-25 12:17:15\n' | sh -c \"\$(sed -n '/^mask() {/,/^}/p' $D); mask\" | tr '\n' ' ')\" = 'a fe80::xxxx:xxff:fexx:abcd/64 b (public IPv6 masked)/64 (public IPv6 masked) (public IPv6 masked) c fd00::1:2:3:4 usb 2109:3431 t 2026-12-25 12:17:15 ' ]"
check "deviceinfo: GPIO chips from /sys/bus/gpio with controller and number of lines" "grep -qx 'gpiochip0: f1010100.gpio ngpio=32' $T/di.txt"
check "deviceinfo --full: everything as it is" "grep -q 'ethaddr=00:50:43:12:ab:cd' $T/full.txt && grep -q 'serialno=XYZ123456' $T/full.txt && grep -q 'NOT MASKED' $T/full.txt"

# --- LEDs
box "D-Link DNS-320L-rev-Ax NAS"; leds dns320l:blue:usb dns320l:red:sata0 dns320l:red:sata1; mkdir -p $SHAREOS_ROOT/tmp/sys/power_led
sh $O/usr/sbin/shareos-leds
check "DNS-320L: status LED heartbeat, disk LEDs off, power LED through the MCU" "[ \"\$(trig dns320l:blue:usb)\" = heartbeat ] && [ \"\$(trig dns320l:red:sata0)\" = none ] && [ \"\$(cat $SHAREOS_ROOT/tmp/sys/power_led/brightness)\" = 1 ]"
box "D-Link DNS-325 NAS (Rev A1)"; leds dns325:white:usb dns325:red:l_hdd dns325:red:r_hdd dns325:white:power
sh $O/usr/sbin/shareos-leds
check "DNS-325: its own LED names, power LED on a GPIO" "[ \"\$(trig dns325:white:usb)\" = heartbeat ] && [ \"\$(cat $SHAREOS_ROOT/sys/class/leds/dns325:white:power/brightness)\" = 1 ] && [ ! -e $SHAREOS_ROOT/tmp/sys/power_led ]"
box "D-Link DNS-320 NAS (Rev A1)"
check "missing LEDs are no error" "sh $O/usr/sbin/shareos-leds"

# --- fan and temperature
hw() { mkdir -p $SHAREOS_ROOT/sys/class/hwmon/$1; echo $2 > $SHAREOS_ROOT/sys/class/hwmon/$1/name; }
box "D-Link DNS-325 NAS (Rev A1)"; hw hwmon0 lm75; hw hwmon1 gpio_fan
echo 52000 > $SHAREOS_ROOT/sys/class/hwmon/hwmon0/temp1_input
SHAREOS_BOARD_ONCE=1 sh $O/usr/sbin/shareos-board
check "DNS-325: lm75 temperature copied, 52 °C -> fan full on gpio-fan" "[ \"\$(cat $SHAREOS_ROOT/tmp/sys/temp1_input)\" = 52000 ] && [ \"\$(cat $SHAREOS_ROOT/sys/class/hwmon/hwmon1/pwm1)\" = 255 ] && [ \"\$(cat $SHAREOS_ROOT/sys/class/hwmon/hwmon1/pwm1_enable)\" = 1 ] && [ \"\$(cat $SHAREOS_ROOT/tmp/sys/pwm1)\" = 255 ]"
echo 30000 > $SHAREOS_ROOT/sys/class/hwmon/hwmon0/temp1_input
SHAREOS_BOARD_ONCE=1 sh $O/usr/sbin/shareos-board
check "DNS-325: 30 °C -> half speed" "[ \"\$(cat $SHAREOS_ROOT/sys/class/hwmon/hwmon1/pwm1)\" = 100 ]"
# DNS-323 rev C1: no fan controller, two GPIOs behind the kernel's dns323c_fan
# (a pwm1 with off, slow and fast); the box has no device tree
box "x"; rm -f $SHAREOS_ROOT/proc/device-tree/model; printf 'Hardware\t: D-Link DNS-323\n' > $SHAREOS_ROOT/proc/cpuinfo
hw hwmon0 lm75; hw hwmon1 dns323c_fan
echo 52000 > $SHAREOS_ROOT/sys/class/hwmon/hwmon0/temp1_input
SHAREOS_BOARD_ONCE=1 sh $O/usr/sbin/shareos-board
check "DNS-323 rev C1: the fan of dns323c_fan is driven (52 °C -> full)" "[ \"\$(cat $SHAREOS_ROOT/sys/class/hwmon/hwmon1/pwm1)\" = 255 ] && [ \"\$(cat $SHAREOS_ROOT/sys/class/hwmon/hwmon1/pwm1_enable)\" = 1 ]"
rm -f $SHAREOS_ROOT/proc/cpuinfo
box "D-Link DNS-320L-rev-Ax NAS"; hw hwmon0 gpio_fan
echo 56000 > $SHAREOS_ROOT/tmp/sys/temp1_input
SHAREOS_BOARD_ONCE=1 sh $O/usr/sbin/shareos-board
check "DNS-320L: MCU temperature -> pwm1 for the daemon, kernel fans left alone" "[ \"\$(cat $SHAREOS_ROOT/tmp/sys/pwm1)\" = 255 ] && [ ! -e $SHAREOS_ROOT/sys/class/hwmon/hwmon0/pwm1 ]"

echo 30000 > $SHAREOS_ROOT/tmp/sys/temp1_input; echo 100 > $SHAREOS_ROOT/tmp/sys/pwm1
touch -d '10 minutes ago' $SHAREOS_ROOT/tmp/sys/temp1_input
SHAREOS_BOARD_ONCE=1 sh $O/usr/sbin/shareos-board
check "DNS-320L: one cycle without a fresh reading changes nothing" "[ \"\$(cat $SHAREOS_ROOT/tmp/sys/pwm1)\" = 100 ]"
SHAREOS_BOARD_ONCE=1 SHAREOS_BOARD_MISS_MAX=1 sh $O/usr/sbin/shareos-board
check "DNS-320L: stale temperature (MCU silent) -> fan to full speed" "[ \"\$(cat $SHAREOS_ROOT/tmp/sys/pwm1)\" = 255 ]"
touch $SHAREOS_ROOT/tmp/sys/temp1_input; echo 100 > $SHAREOS_ROOT/tmp/sys/pwm1
SHAREOS_BOARD_ONCE=1 SHAREOS_BOARD_MISS_MAX=1 sh $O/usr/sbin/shareos-board
check "DNS-320L: a fresh reading of 30 °C leaves the fan at half speed" "[ \"\$(cat $SHAREOS_ROOT/tmp/sys/pwm1)\" = 100 ]"
# the daemon stores its first reading before the clock is set: years old by its date
echo 56000 > $SHAREOS_ROOT/tmp/sys/temp1_input; echo 100 > $SHAREOS_ROOT/tmp/sys/pwm1
touch -d '1970-01-01 01:00:16' $SHAREOS_ROOT/tmp/sys/temp1_input; echo '27.31 20.11' > $SHAREOS_ROOT/proc/uptime
SHAREOS_BOARD_ONCE=1 SHAREOS_BOARD_MISS_MAX=9 sh $O/usr/sbin/shareos-board
check "DNS-320L: a reading from before the clock was set counts 27 s after the start (56 °C -> full)" "[ \"\$(cat $SHAREOS_ROOT/tmp/sys/pwm1)\" = 255 ]"
echo 100 > $SHAREOS_ROOT/tmp/sys/pwm1; echo '600.02 500.11' > $SHAREOS_ROOT/proc/uptime
SHAREOS_BOARD_ONCE=1 SHAREOS_BOARD_MISS_MAX=9 sh $O/usr/sbin/shareos-board
check "DNS-320L: the same reading ten minutes after the start is stale" "[ \"\$(cat $SHAREOS_ROOT/tmp/sys/pwm1)\" = 100 ]"
rm -f $SHAREOS_ROOT/proc/uptime; touch $SHAREOS_ROOT/tmp/sys/temp1_input
# the presets come from one file (the web interface reads the same one)
printf '#!/bin/sh\n[ "$*" = "-q get shareos.fan.preset" ] && { echo quiet; exit 0; }\nexit 1\n' > $S/uci
echo 30000 > $SHAREOS_ROOT/tmp/sys/temp1_input
SHAREOS_BOARD_ONCE=1 sh $O/usr/sbin/shareos-board
check "preset quiet from the preset file: 30 °C -> fan off" "[ \"\$(cat $SHAREOS_ROOT/tmp/sys/pwm1)\" = 0 ]"
echo 56000 > $SHAREOS_ROOT/tmp/sys/temp1_input
SHAREOS_BOARD_ONCE=1 sh $O/usr/sbin/shareos-board
check "preset quiet: 56 °C -> full" "[ \"\$(cat $SHAREOS_ROOT/tmp/sys/pwm1)\" = 255 ]"
printf '#!/bin/sh\n[ "$*" = "-q get shareos.fan.preset" ] && { echo nonsense; exit 0; }\nexit 1\n' > $S/uci
echo 30000 > $SHAREOS_ROOT/tmp/sys/temp1_input; echo 100 > $SHAREOS_ROOT/tmp/sys/pwm1
SHAREOS_BOARD_ONCE=1 sh $O/usr/sbin/shareos-board
check "unknown preset: the fan never stops" "[ \"\$(cat $SHAREOS_ROOT/tmp/sys/pwm1)\" = 100 ]"
printf '#!/bin/sh\nexit 1\n' > $S/uci

# --- sleeping disks: shareos.fan.sleep_off, and disks that ignore their own
# spin-down timer. Stand-ins: hdparm keeps the power mode in $T/mode.<disk>
# and logs its calls, every cycle moves the uptime on by $STEP seconds.
printf '#!/bin/sh\nd=${2##*/}; [ "$1" = -q ] && d=${3##*/}\ncase "$*" in\n-C*) echo "ask $d" >> %s; echo " drive state is:  $(cat %s.$d)" ;;\n"-q -y"*) echo "stop $d" >> %s; [ -e %s ] || echo standby > %s.$d ;;\nesac\n' \
	$T/hdparm.log $T/mode $T/hdparm.log $T/deaf $T/mode > $S/hdparm
printf '#!/bin/sh\ncat %s; exit $(cat %s)\n' $T/selftest $T/selftest.rc > $S/smartctl
printf '#!/bin/sh\nshift 2; echo "$*" >> %s\n' $T/logger.log > $S/logger
# uci: values from $T/uci; asked once per cycle for the preset, the clock moves then
printf '#!/bin/sh\ncase "$3" in shareos.fan.preset) read -r u _ < %s; echo "$((${u%%%%.*} + $(cat %s))).00 0" > %s ;; esac\ngrep "^$3=" %s | cut -d= -f2 | grep .\n' \
	$SHAREOS_ROOT/proc/uptime $T/step $SHAREOS_ROOT/proc/uptime $T/uci > $S/uci
chmod 755 $S/*
disk() { # name, path below /sys/devices, power mode
	mkdir -p "$SHAREOS_ROOT/sys/devices/$2/$1" $SHAREOS_ROOT/sys/block
	ln -sfn "../devices/$2/$1" $SHAREOS_ROOT/sys/block/$1
	echo '10 0 80 5 20 0 160 9 0 0 0' > $SHAREOS_ROOT/sys/block/$1/stat; echo "$3" > $T/mode.$1
}
selftest() { printf 'Self-test execution status:      ( %3s)\tThe previous self-test routine completed\n' "$1" > $T/selftest; echo "${2:-0}" > $T/selftest.rc; }
sleepbox() { # power mode of sda and sdb, °C, then the uci values
	box "D-Link DNS-320L-rev-Ax NAS"; echo '1000.00 0' > $SHAREOS_ROOT/proc/uptime
	disk sda platform/ata1/host0 "$1"; disk sdb platform/ata2/host1 "$2"; disk sdc platform/usb1/1-1/host2 active/idle
	echo "${3}000" > $SHAREOS_ROOT/tmp/sys/temp1_input; shift 3
	printf '%s\n' "$@" > $T/uci; echo 5 > $T/step; selftest 0; rm -f $T/deaf; : > $T/hdparm.log; : > $T/logger.log
}
cycles() { SHAREOS_BOARD_ONCE=$1 sh $O/usr/sbin/shareos-board; }
pwm() { cat $SHAREOS_ROOT/tmp/sys/pwm1 2>/dev/null || echo half; }   # no change: still at half speed
ON="shareos.fan.sleep_off=1"
sleepbox standby standby 41 $ON; cycles 1
check "sleeping disks: fan off at 41 °C although balanced never stops it, a USB disk does not count" "[ \"\$(pwm)\" = 0 ] && grep -q 'fan off (disks asleep)' $T/logger.log && ! grep -q sdc $T/hdparm.log"
sleepbox standby standby 41 shareos.fan.sleep_off=0 storage.global.spindown=0; echo 60 > $T/step; cycles 30
check "sleeping disks: without the switch and without a spin-down time the fan keeps running and no disk is asked" "[ \"\$(pwm)\" = half ] && [ ! -s $T/hdparm.log ]"
sleepbox standby active/idle 41 $ON; cycles 1
check "sleeping disks: one disk awake -> the fan keeps running" "[ \"\$(pwm)\" = half ]"
sleepbox standby standby 46 $ON; cycles 1
check "sleeping disks: 46 °C -> not switched off (balanced: 2 °C below the limit of 47)" "[ \"\$(pwm)\" = half ]"
sleepbox standby standby 56 $ON; cycles 1
check "sleeping disks: 56 °C -> full" "[ \"\$(pwm)\" = 255 ]"
sleepbox standby standby 41 $ON shareos.fan.preset=cool shareos.fan.sleep_temp=60; cycles 1
check "sleeping disks: the limit is at least 3 °C below full speed (cool: 42 °C)" "[ \"\$(pwm)\" = half ]"
sleepbox standby standby 41 $ON shareos.fan.preset=nonsense shareos.fan.sleep_temp=x; cycles 1
check "sleeping disks: an unusable limit counts as 50 °C, and never above 47 with balanced" "[ \"\$(pwm)\" = 0 ]"
box "D-Link DNS-320L-rev-Ax NAS"; echo '1000.00 0' > $SHAREOS_ROOT/proc/uptime; echo 41000 > $SHAREOS_ROOT/tmp/sys/temp1_input; echo $ON > $T/uci; cycles 1
check "no disk in the bays: the fan follows the curve" "[ \"\$(pwm)\" = half ]"
# one cycle = 60 s, 20 minutes + 120 s of grace
sleepbox active/idle active/idle 41 $ON storage.global.spindown=20; echo 60 > $T/step; cycles 20
check "disks in use until now: not asked for the power mode before the time is over" "[ \"\$(sort $T/hdparm.log | uniq -c | tr -s ' ' | tr '\n' ',')\" = ' 1 ask sda, 1 ask sdb,' ] && [ \"\$(pwm)\" = half ]"
sleepbox active/idle active/idle 41 $ON storage.global.spindown=20; echo 60 > $T/step; cycles 32
check "a disk that ignores its timer is stopped, then the fan" "[ \"\$(grep -c stop $T/hdparm.log)\" = 2 ] && [ \"\$(pwm)\" = 0 ] && grep -q 'sda did not sleep by itself' $T/logger.log"
sleepbox active/idle active/idle 41 storage.global.spindown=20; echo 60 > $T/step; cycles 60
check "without the fan switch such a disk is stopped too, once" "[ \"\$(grep -c stop $T/hdparm.log)\" = 2 ] && [ \"\$(pwm)\" = half ]"
sleepbox active/idle active/idle 41 $ON storage.global.spindown=0; echo 60 > $T/step; cycles 60
check "SPINDOWN never: no disk is stopped" "! grep -q stop $T/hdparm.log"
sleepbox active/idle active/idle 41 $ON storage.global.spindown=20; selftest 249; echo 60 > $T/step; cycles 32
check "a running SMART self-test: the disks are not stopped" "! grep -q stop $T/hdparm.log"
sleepbox active/idle active/idle 41 $ON storage.global.spindown=20; : > $T/selftest; echo 60 > $T/step; cycles 32
check "no answer about the self-test: the disks are not stopped" "! grep -q stop $T/hdparm.log"
sleepbox active/idle active/idle 41 $ON storage.global.spindown=20; echo "Self-test execution status: unknown" > $T/selftest; echo 60 > $T/step; cycles 32
check "an unusable answer about the self-test: the disks are not stopped" "! grep -q stop $T/hdparm.log"
sleepbox active/idle active/idle 41 $ON storage.global.spindown=20; selftest 0 4; echo 60 > $T/step; cycles 32
check "smartctl reports a failed command: the disks are not stopped" "! grep -q stop $T/hdparm.log"
sleepbox active/idle active/idle 41 $ON storage.global.spindown=20; selftest 0 192; echo 60 > $T/step; cycles 32
check "smartctl reports old errors in the disk's log: the disks are stopped all the same" "[ \"\$(grep -c stop $T/hdparm.log)\" = 2 ]"
sleepbox unknown unknown 41 $ON storage.global.spindown=20; echo 60 > $T/step; cycles 32
check "unknown power mode: not stopped, the fan keeps running" "! grep -q stop $T/hdparm.log && [ \"\$(pwm)\" = half ]"
sleepbox active/idle active/idle 41 $ON storage.global.spindown=20; touch $T/deaf; echo 60 > $T/step; cycles 40
check "a disk that does not stop: tried once per spin-down time" "[ \"\$(grep -c 'stop sda' $T/hdparm.log)\" = 1 ]"
sleepbox active/idle active/idle 41 $ON storage.global.spindown=20; echo '10 0 80 5 20 0 160 9 1 0 0' > $SHAREOS_ROOT/sys/block/sda/stat; echo 60 > $T/step; cycles 32
check "a request under way: this disk is not stopped, the other one is" "! grep -q 'stop sda' $T/hdparm.log && grep -q 'stop sdb' $T/hdparm.log"
sleepbox standby active/idle 41 $ON storage.global.spindown=20; mkdir -p $SHAREOS_ROOT/sys/block/sdb/queue; echo 0 > $SHAREOS_ROOT/sys/block/sdb/queue/rotational; echo 60 > $T/step; cycles 32
check "an SSD does not count and is left alone" "[ \"\$(pwm)\" = 0 ] && ! grep -q sdb $T/hdparm.log"
sleepbox standby standby 41 $ON storage.global.spindown=20; disk sdd platform/1d040000.compact-flash/ata5/host4 active/idle; echo 60 > $T/step; cycles 32
check "a CompactFlash card does not count and is left alone" "[ \"\$(pwm)\" = 0 ] && ! grep -q sdd $T/hdparm.log"
sleepbox standby standby 41 $ON; cp $S/hdparm $T/hdparm.ok; printf '#!/bin/sh\necho hang >> %s\nexec sleep 20\n' $T/hdparm.log > $S/hdparm; a=$(date +%s); cycles 3; a=$(($(date +%s) - a))
check "a disk that does not answer: 5 s once, no second command, the fan keeps running" "[ $a -lt 10 ] && [ \"\$(grep -c hang $T/hdparm.log)\" = 1 ] && [ \"\$(pwm)\" = half ]"
cp $T/hdparm.ok $S/hdparm
# things that change while the program runs: "<cycle> <file> <text>" in $T/later
cp $S/uci $T/uci.ok
{ echo '#!/bin/sh'; echo "if [ \"\$3\" = shareos.fan.preset ]; then echo x >> $T/count; read -r c f x < $T/later; [ \"\$(wc -l < $T/count)\" != \"\$c\" ] || echo \"\$x\" > \"\$f\"; fi"; echo "exec $T/uci.ok \"\$@\""; } > $S/uci
sleepbox standby standby 41 $ON; rm -f $T/count; echo "3 $SHAREOS_ROOT/tmp/sys/temp1_input 47000" > $T/later; cycles 5
check "sleeping disks: at the limit the stopped fan starts at half speed, not full" "[ \"\$(pwm)\" = 100 ] && grep -q 'fan off (disks asleep)' $T/logger.log && ! grep -q 'fan full' $T/logger.log"
sleepbox standby standby 41 $ON; rm -f $T/count; echo "3 $SHAREOS_ROOT/tmp/sys/temp1_input 46000" > $T/later; cycles 5
check "sleeping disks: just below the limit the fan stays off" "[ \"\$(pwm)\" = 0 ]"
sleepbox standby standby 51 $ON; rm -f $T/count; echo "2 $SHAREOS_ROOT/tmp/sys/temp1_input 46000" > $T/later; cycles 4
check "sleeping disks: from full speed the fan does not stop at 46 °C (off and full in turns)" "[ \"\$(pwm)\" = 255 ]"
sleepbox standby standby 51 $ON; rm -f $T/count; echo "2 $SHAREOS_ROOT/tmp/sys/temp1_input 44000" > $T/later; cycles 4
check "sleeping disks: from full speed the fan stops below 45 °C" "[ \"\$(pwm)\" = 0 ]"
sleepbox standby standby 41 storage.global.spindown=20; rm -f $T/count; echo "3 $T/mode.sda active/idle" > $T/later; echo 60 > $T/step; cycles 45
check "a disk woken without a read or write is stopped again, also without the fan switch" "[ \"\$(grep -c 'stop sda' $T/hdparm.log)\" = 1 ]"
cp $T/uci.ok $S/uci
# a read wakes the disks: the counter changes while the program runs
sleepbox standby standby 41 $ON storage.global.spindown=20
printf '#!/bin/sh\necho "$*" >> %s\n' $T/logger.log > $S/logger
printf '#!/bin/sh\n[ "$3" != storage.global.spindown ] || { echo x >> %s; [ "$(wc -l < %s)" != 3 ] || echo "11 0 88 5 20 0 160 9 0 0 0" > %s; }\n[ "$3" = shareos.fan.sleep_off ] && echo 1 && exit 0\n[ "$3" = storage.global.spindown ] && echo 20 && exit 0\nexit 1\n' \
	$T/count $T/count $SHAREOS_ROOT/sys/block/sda/stat > $S/uci
rm -f $T/count; cycles 2; a=$(pwm); rm -f $T/count; cycles 4
check "a read on a sleeping disk starts the fan within one cycle" "[ \"$a\" = 0 ] && [ \"\$(pwm)\" = 100 ]"
rm -f $S/hdparm $S/smartctl $SHAREOS_ROOT/proc/uptime
printf '#!/bin/sh\nexit 0\n' > $S/logger; printf '#!/bin/sh\nexit 1\n' > $S/uci; chmod 755 $S/*

# DNS-1200-05: G751 air temperature, fan through the microcontroller
# (a stand-in dns1200-mcu logs what it was asked), D-Link's curve as balanced
dns1200() { # fake root of a DNS-1200-05 with its two sensors
	box ""; rm $SHAREOS_ROOT/proc/device-tree/model
	printf 'system type\t\t: EBH5200 (CN5230p2.0-600-SCP)\n' > $SHAREOS_ROOT/proc/cpuinfo
	hw hwmon0 g751; hw hwmon1 w83l771; echo 40000 > $SHAREOS_ROOT/sys/class/hwmon/hwmon1/temp2_input
	mkdir -p $SHAREOS_ROOT/sys/bus/i2c/devices/i2c-1; : > $T/mcu.log
}
printf '#!/bin/sh\necho "$*" >> %s\n[ "$*" != "fan full" ] || [ ! -e %s ]\n' $T/mcu.log $T/mcu-refuses > $S/dns1200-mcu; chmod 755 $S/dns1200-mcu
fan1200() { # air °C -> what the microcontroller was told, and pwm1
	echo "${1}000" > $SHAREOS_ROOT/sys/class/hwmon/hwmon0/temp1_input; : > $T/mcu.log
	SHAREOS_BOARD_ONCE=1 sh $O/usr/sbin/shareos-board
	echo "$(grep '^fan' $T/mcu.log) $(cat $SHAREOS_ROOT/tmp/sys/pwm1 2>/dev/null)"
}
dns1200
check "DNS-1200-05: both sensors are announced on I2C bus 1" "fan1200 25 >/dev/null; grep -qx 'g751 0x49' $SHAREOS_ROOT/sys/bus/i2c/devices/i2c-1/new_device || grep -q 'w83l771 0x4c' $SHAREOS_ROOT/sys/bus/i2c/devices/i2c-1/new_device"
dns1200
check "DNS-1200-05: 25 °C air -> fan off (D-Link: off below 33 °C)" "[ \"\$(fan1200 25)\" = 'fan off 0' ] && [ \"\$(cat $SHAREOS_ROOT/tmp/sys/temp1_input)\" = 25000 ]"
check "DNS-1200-05: 37 °C -> half" "[ \"\$(fan1200 37)\" = 'fan half 100' ]"
check "DNS-1200-05: 39 °C -> full" "[ \"\$(fan1200 39)\" = 'fan full 255' ]"
cpu1200() { # CPU diodes over the cycles (°C) with 25 °C air -> fan commands sent
	dns1200; echo 25000 > $SHAREOS_ROOT/sys/class/hwmon/hwmon0/temp1_input
	printf '%s\n' "$@" > $T/cpu.seq; n=$#
	# a stand-in cat: temp2_input follows the sequence, one value per cycle
	printf '#!/bin/sh\ncase "$1" in *temp2_input) v=$(sed -n 1p %s); [ "$(wc -l < %s)" -gt 1 ] && sed -i 1d %s; echo "${v}000" ;; *) exec /bin/cat "$@" ;; esac\n' $T/cpu.seq $T/cpu.seq $T/cpu.seq > $S/cat; chmod 755 $S/cat
	SHAREOS_BOARD_ONCE=$n sh $O/usr/sbin/shareos-board
	rm $S/cat
	grep '^fan' $T/mcu.log | uniq | tr '\n' ' '
}
check "DNS-1200-05: CPU at 62–91 °C keeps the fan off (idle it settles at 87–88 °C)" "[ \"\$(cpu1200 62 78 85 88 91)\" = 'fan off ' ]"
check "DNS-1200-05: CPU around 92 °C does not switch the fan back and forth" "[ \"\$(cpu1200 92 91 88 92 86 90)\" = 'fan half ' ]"
check "DNS-1200-05: CPU from 92 °C -> half, stays half down to 85 °C, off below" "[ \"\$(cpu1200 88 92 87 85 84)\" = 'fan off fan half fan off ' ]"
check "DNS-1200-05: CPU from 97 °C -> full, back to half below 92 °C" "[ \"\$(cpu1200 97 93 91)\" = 'fan full fan half ' ]"
printf '#!/bin/sh\n[ "$1" = -t ] && shift 2; echo "$*" >> %s\n' $T/cpu-log > $S/logger; : > $T/cpu-log
cpu1200 88 93 91 84 >/dev/null
check "DNS-1200-05: the log names the CPU when it switches the fan" "grep -qx 'temperature 25000m°C, CPU 93000m°C, fan half (CPU)' $T/cpu-log && grep -qx 'temperature 25000m°C, CPU 84000m°C, fan off' $T/cpu-log"
printf '#!/bin/sh\nexit 0\n' > $S/logger
echo 40000 > $SHAREOS_ROOT/sys/class/hwmon/hwmon1/temp2_input
touch $T/mcu-refuses; echo 0 > $SHAREOS_ROOT/tmp/sys/pwm1
check "DNS-1200-05: a fan command the microcontroller did not take leaves pwm1 alone" "[ \"\$(fan1200 45)\" = 'fan full 0' ]"
rm -f $T/mcu-refuses
dns1200; rm $SHAREOS_ROOT/sys/class/hwmon/hwmon0/name
# the display: host name and the address of each port, sent again only when they change
printf '#!/bin/sh\n[ "$*" = "-4 -o addr show dev eth0" ] && echo "2: eth0    inet $(cat %s)/24 brd x scope global eth0"\nexit 0\n' $T/addr > $S/ip
printf '#!/bin/sh\necho nas1200\n' > $S/hostname; chmod 755 $S/ip $S/hostname
echo 10.0.0.7 > $T/addr; dns1200; mkdir -p $SHAREOS_ROOT/sys/class/net/eth0; echo 1 > $SHAREOS_ROOT/sys/class/net/eth0/carrier
check "DNS-1200-05: display gets host name, eth0's address, no address for port 2" "fan1200 25 >/dev/null; grep -qx 'name nas1200' $T/mcu.log && grep -qx 'ip 1 10.0.0.7' $T/mcu.log && grep -qx 'ip 2 none' $T/mcu.log"
echo 0 > $SHAREOS_ROOT/sys/class/net/eth0/carrier
check "DNS-1200-05: cable pulled -> port 1 shown as disconnected although it keeps its address" "fan1200 25 >/dev/null; grep -qx 'ip 1 none' $T/mcu.log"
# the bays: a disk behind ata1 (bay 1, as on the box), a USB disk (no bay)
mkdir -p $SHAREOS_ROOT/sys/block; rm -f $SHAREOS_ROOT/sys/block/sd*
ln -s ../devices/pci0000:01/0000:01:00.0/ata1/host0/target0:0:0/0:0:0:0/block/sda $SHAREOS_ROOT/sys/block/sda
ln -s ../devices/platform/usb/1-1/1-1:1.0/host6/target6:0:0/6:0:0:0/block/sdb $SHAREOS_ROOT/sys/block/sdb
ln -s ../devices/platform/1d040000.compact-flash/ata5/host4/target4:0:0/4:0:0:0/block/sdd $SHAREOS_ROOT/sys/block/sdd
: > $T/mcu.log
check "DNS-1200-05: display bays: bay 1 with a disk, 2–5 empty, the USB disk and a CompactFlash card (ata5) in none" "SHAREOS_BOARD_ONCE=1 sh $O/usr/sbin/shareos-board; [ \"\$(grep '^disk' $T/mcu.log | tr '\\n' ' ')\" = 'disk 1 1 disk 2 0 disk 3 0 disk 4 0 disk 5 0 ' ]"
ln -s ../devices/pci0000:02/0000:02:00.0/ata4/host3/target3:0:0/3:0:0:0/block/sdc $SHAREOS_ROOT/sys/block/sdc
: > $T/mcu.log
check "DNS-1200-05: display bays sent again only when they change (twice: once each)" "SHAREOS_BOARD_ONCE=2 sh $O/usr/sbin/shareos-board; [ \"\$(grep '^disk' $T/mcu.log | tr '\\n' ' ')\" = 'disk 1 1 disk 2 0 disk 3 0 disk 4 1 disk 5 0 ' ]"
rm -f $SHAREOS_ROOT/sys/block/sd*
rm $S/ip $S/hostname
dns1200; rm $SHAREOS_ROOT/sys/class/hwmon/hwmon0/name
check "DNS-1200-05: no air sensor -> after the misses, full speed" "SHAREOS_BOARD_ONCE=1 SHAREOS_BOARD_MISS_MAX=1 sh $O/usr/sbin/shareos-board; grep -qx 'fan full' $T/mcu.log"
dns1200; echo 25000 > $SHAREOS_ROOT/sys/class/hwmon/hwmon0/temp1_input
SHAREOS_BOARD_ONCE=5 sh $O/usr/sbin/shareos-board
check "DNS-1200-05: the fan setting is repeated every other cycle" "[ \"\$(grep -c '^fan off' $T/mcu.log)\" = 3 ]"

# a lost fan command after the misses: tried again in the next cycles, logged once
dns1200; rm $SHAREOS_ROOT/sys/class/hwmon/hwmon0/name
printf '#!/bin/sh\necho "$*" >> %s\nn=$(grep -c "fan full" %s)\n[ "$*" != "fan full" ] || [ "$n" -ge 3 ]\n' $T/mcu.log $T/mcu.log > $S/dns1200-mcu
printf '#!/bin/sh\n[ "$1" = -t ] && shift 2; echo "$*" >> %s\n' $T/logger.log > $S/logger; chmod 755 $S/dns1200-mcu $S/logger; : > $T/logger.log
SHAREOS_BOARD_ONCE=5 SHAREOS_BOARD_MISS_MAX=1 sh $O/usr/sbin/shareos-board
check "DNS-1200-05: full speed is asked for again until the microcontroller takes it" "[ \"\$(grep -c '^fan full' $T/mcu.log)\" -ge 3 ] && [ \"\$(cat $SHAREOS_ROOT/tmp/sys/pwm1)\" = 255 ]"
check "DNS-1200-05: a refused fan command is logged once" "[ \"\$(grep -c 'did not take fan full' $T/logger.log)\" = 1 ]"
printf '#!/bin/sh\nexit 0\n' > $S/logger
printf '#!/bin/sh\necho "$*" >> %s\n[ "$*" != "fan full" ] || [ ! -e %s ]\n' $T/mcu.log $T/mcu-refuses > $S/dns1200-mcu; chmod 755 $S/dns1200-mcu
printf '#!/bin/sh\n[ "$*" = "-q get shareos.fan.preset" ] && { echo cool; exit 0; }\nexit 1\n' > $S/uci
dns1200
check "DNS-1200-05: its own cool preset (half from 34 °C) wins over the general one" "[ \"\$(fan1200 35)\" = 'fan half 100' ]"
printf '#!/bin/sh\nexit 1\n' > $S/uci
box "D-Link DNS-325 NAS (Rev A1)"; hw hwmon0 lm75; hw hwmon1 gpio_fan; : > $T/mcu.log
echo 35000 > $SHAREOS_ROOT/sys/class/hwmon/hwmon0/temp1_input
SHAREOS_BOARD_ONCE=1 sh $O/usr/sbin/shareos-board
check "other boxes keep the general presets (35 °C, balanced -> half)" "[ \"\$(cat $SHAREOS_ROOT/sys/class/hwmon/hwmon1/pwm1)\" = 100 ] && [ ! -s $T/mcu.log ]"

# --- DNS-1200-05: MAC addresses from D-Link's settings partition (shareos-mac-dlink)
# stand-ins: mount puts the files of $T/cfg into the mount point, ip sets the address
printf '#!/bin/sh\necho "modprobe $*" >> %s\n' $T/mac.log > $S/modprobe
printf '#!/bin/sh\necho "mount $*" >> %s\n[ -e %s ] && exit 32\nfor d; do :; done\ncp %s/* "$d"/ 2>/dev/null\nexit 0\n' $T/mac.log $T/mount-fails $T/cfg > $S/mount
printf '#!/bin/sh\necho "umount $*" >> %s\nrm -f "$1"/*\n' $T/mac.log > $S/umount
printf '#!/bin/sh\necho "ip $*" >> %s\n[ "$1 $2 $3" = "link set dev" ] && echo "$6" > %s/sys/class/net/$4/address\nexit 0\n' $T/mac.log $SHAREOS_ROOT > $S/ip
chmod 755 $S/modprobe $S/mount $S/umount $S/ip
mac1200() {   # contents of mac_address, of mac_address2 ("-" = no file) -> exit code; addresses of the two ports
	dns1200; mkdir -p $SHAREOS_ROOT/proc $SHAREOS_ROOT/sys/class/net/eth0 $SHAREOS_ROOT/sys/class/net/eth1
	printf 'dev:    size   erasesize  name\nmtd3: 00a00000 00020000 "cfg1"\n' > $SHAREOS_ROOT/proc/mtd
	echo 00:de:ad:10:75:02 > $SHAREOS_ROOT/sys/class/net/eth0/address; echo 00:de:ad:10:75:03 > $SHAREOS_ROOT/sys/class/net/eth1/address
	rm -rf $T/cfg; mkdir $T/cfg; : > $T/mac.log; echo secret > $T/cfg/shadow
	[ "$1" = - ] || printf '%s\n' "$1" > $T/cfg/mac_address
	[ "$2" = - ] || printf '%s\n' "$2" > $T/cfg/mac_address2
	sh $O/usr/sbin/shareos-mac-dlink 2>/dev/null; echo "$? $(cat $SHAREOS_ROOT/sys/class/net/eth0/address) $(cat $SHAREOS_ROOT/sys/class/net/eth1/address)"
}
check "DNS-1200-05 MAC: both files -> both ports" "[ \"\$(mac1200 02:11:22:33:44:7D 02:11:22:33:44:7E)\" = '0 02:11:22:33:44:7d 02:11:22:33:44:7e' ]"
check "DNS-1200-05 MAC: mounted read-only from mtd:cfg1, unmounted again, nothing left behind" "grep -q '^mount -t jffs2 -o ro,noatime mtd:cfg1 ' $T/mac.log && grep -q '^umount ' $T/mac.log && [ ! -e $SHAREOS_ROOT/tmp/.dlink-cfg ]"
check "DNS-1200-05 MAC: the flash driver is loaded first" "[ \"\$(sed -n 1p $T/mac.log)\" = 'modprobe octeon_ndf' ]"
check "DNS-1200-05 MAC: text after the address is ignored" "[ \"\$(mac1200 '02:11:22:33:44:7d  eth0' -)\" = '0 02:11:22:33:44:7d 02:11:22:33:44:7e' ]"
check "DNS-1200-05 MAC: no second file -> the next address, with carry" "[ \"\$(mac1200 02:11:22:33:ff:ff -)\" = '0 02:11:22:33:ff:ff 02:11:22:34:00:00' ]"
check "DNS-1200-05 MAC: second file equal to the first -> the next address" "[ \"\$(mac1200 02:11:22:33:44:7d 02:11:22:33:44:7d)\" = '0 02:11:22:33:44:7d 02:11:22:33:44:7e' ]"
for bad in - garbage 01:11:22:33:44:55 00:00:00:00:00:00 02:11:22:33:44 '02:11:22:33:44:7d:99'; do
	check "DNS-1200-05 MAC: \"$bad\" as first address -> ports keep theirs" "[ \"\$(mac1200 '$bad' 02:11:22:33:44:7e)\" = '1 00:de:ad:10:75:02 00:de:ad:10:75:03' ]"
done
check "DNS-1200-05 MAC: cfg1 cannot be mounted -> ports keep theirs, no folder left" "touch $T/mount-fails; [ \"\$(mac1200 02:11:22:33:44:7d -)\" = '1 00:de:ad:10:75:02 00:de:ad:10:75:03' ] && [ ! -e $SHAREOS_ROOT/tmp/.dlink-cfg ]; r=\$?; rm -f $T/mount-fails; [ \$r = 0 ]"
check "DNS-1200-05 MAC: no partition cfg1 -> nothing mounted" "dns1200; : > $T/mac.log; mkdir -p $SHAREOS_ROOT/proc; : > $SHAREOS_ROOT/proc/mtd; ! sh $O/usr/sbin/shareos-mac-dlink 2>/dev/null && ! grep -q '^mount' $T/mac.log"
check "DNS-1200-05 MAC: only the two address files are read" "! grep -n 'cat\\|cp \\|ls ' $O/usr/sbin/shareos-mac-dlink | grep -v 'sys/class/net' | grep -q . && [ \"\$(grep -c '\\\$D/' $O/usr/sbin/shareos-mac-dlink)\" = 2 ]"
check "S05board calls it for the DNS-1200-05 only" "grep -B1 'shareos-mac-dlink' $O/etc/init.d/S05board | grep -q 'BOARD_ID\" = dns1200'"
rm $S/modprobe $S/mount $S/umount $S/ip

echo; echo "$pass passed, $failed failed"
[ $failed -eq 0 ]

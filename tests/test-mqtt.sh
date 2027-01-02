#!/bin/bash
#
# Tests shareos-mqtt with the real programs of the system app "mosquitto":
# switching on, devices and their passwords, what a sensor and a program may
# do, removing a device while it is connected, retained messages over a
# restart, the log.
#
#   tests/test-mqtt.sh <mosquitto-*.sapp or unpacked app> <qemu-…-static> <target of the firmware>
#
[ $# -eq 3 ] || { sed -n '3,9p' "$0"; exit 2; }
TOP=$(cd "$(dirname "$0")/.." && pwd)
QEMU=$2; FW=$(cd "$3" && pwd)
T=$(mktemp -d); PORT=$((21883 + RANDOM % 2000))
PIDS=
trap 'kill $PIDS $(cat "$T/tmp/shareos-mqtt/pid" 2>/dev/null) 2>/dev/null; rm -rf "$T"' EXIT
mkdir -p "$T/app" "$T/opt/shareos/bin" "$T/etc/config" "$T/tmp" "$T/mnt/data"
if [ -d "$1" ]; then cp -r "$1/." "$T/app/"; else tar -xzf "$1" -C "$T/app"; fi
for b in mosquitto mosquitto_passwd mosquitto_pub mosquitto_sub; do
	printf '#!/bin/sh\nexec %s -L %s -E LD_LIBRARY_PATH=%s:%s:%s %s "$@"\n' "$QEMU" "$FW" "$T/app/lib" "$FW/lib" "$FW/usr/lib" "$T/app/bin/$b" > "$T/opt/shareos/bin/$b"
	chmod 755 "$T/opt/shareos/bin/$b"
done
cp "$TOP/src/shareos-core/etc/config/mqtt" "$T/etc/config/"
printf "config global 'global'\n\toption apps 'data'\n" > "$T/etc/config/storage"
export SHAREOS_ROOT=$T SHAREOS_MQTT_AS_ROOT=1
run() { "$QEMU" -L "$FW" -E LD_LIBRARY_PATH="$FW/lib:$FW/usr/lib" "$FW/usr/bin/ucode" -L "$FW/usr/lib/ucode/*.so" -S "$TOP/src/shareos-core/usr/sbin/shareos-mqtt" "$@"; }
in_() { echo "$2" | run "$1"; }
js() { python3 -c "import json,sys; d=json.load(sys.stdin); sys.exit(0 if ($1) else 1)"; }
get() { python3 -c "import json,sys; print(json.load(sys.stdin)$1)"; }
pub() { u=$1; p=$2; shift 2; timeout 20 "$T/opt/shareos/bin/mosquitto_pub" -h 127.0.0.1 -p $PORT -u "$u" -P "$p" "$@" >/dev/null 2>&1; }
sub() { u=$1; p=$2; f=$3; shift 3; "$T/opt/shareos/bin/mosquitto_sub" -h 127.0.0.1 -p $PORT -u "$u" -P "$p" -v "$@" > "$T/$f" 2>/dev/null & PIDS="$PIDS $!"; }
soon() { for _ in $(seq 40); do eval "$1" && return 0; sleep 0.25; done; return 1; }
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass + 1)); else echo "FAIL  $1"; failed=$((failed + 1)); fi; }

check "off by default, installed, nobody may sign in" "run status | js \"d['installed'] and not d['enabled'] and not d['running'] and d['devices']==[] and d['port']==1883\""
check "boot: stays off" "run boot | js \"d=={'started': False}\""
for p in 80 8200 70000 '"x"'; do check "port $p is refused" "in_ set '{\"enabled\":true,\"port\":$p}' | js \"d.get('error_kind')=='mqtt-port-invalid'\""; done
for n in '' Room1 1room 'a b' 'a/b' 'a#' '../x' shareos sensors $'a\\nuser x' aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa; do
	check "name '$n' is refused" "in_ add '{\"name\":\"$n\"}' | js \"d.get('error_kind')=='mqtt-name-invalid'\""; done
for w in short 'with space1' 'with:colon1' 'with\nline1' 'grün-grün1'; do
	check "password '$w' is refused" "in_ add '{\"name\":\"room1\",\"password\":\"$w\"}' | js \"d.get('error_kind')=='mqtt-password-invalid'\""; done

o=$(in_ add '{"name":"room1"}'); P1=$(echo "$o" | get "['password']")
check "add: the box makes a password" "[ ${#P1} = 16 ] && echo '$o' | js \"d['devices']==[{'name':'room1','full':False,'password':True,'connected':None}]\""
check "it is kept only as a hash, for root alone" "grep -q '^room1:\\\$7\\\$' $T/etc/shareos/mqtt.passwd && ! grep -rq '$P1' $T/etc && [ \$(stat -c %a $T/etc/shareos/mqtt.passwd) = 600 ]"
check "nothing of it is left in a temporary file" "! ls /tmp/shareos-mqtt.?????? >/dev/null 2>&1"
check "a name is taken only once" "in_ add '{\"name\":\"room1\"}' | js \"d.get('error_kind')=='mqtt-name-taken'\""
in_ add '{"name":"room-2","password":"own-password-2"}' >/dev/null
in_ add '{"name":"hub","full":true,"password":"hub\"pass\\word"}' >/dev/null
check "own passwords, a program with all rights" "run status | js \"[(x['name'],x['full']) for x in d['devices']]==[('hub',True),('room-2',False),('room1',False)]\""

check "switched on: it runs" "in_ set '{\"enabled\":true,\"port\":$PORT}' | js \"d['running'] and d['enabled'] and d['port']==$PORT\""
check "only over IPv4, without anonymous access" "grep -qx 'socket_domain ipv4' $T/tmp/shareos-mqtt/mosquitto.conf && grep -qx 'allow_anonymous false' $T/tmp/shareos-mqtt/mosquitto.conf"
sub hub 'hub"pass\word' hub.txt -t '#'
sub room-2 own-password-2 room2.txt -t '#'
check "status names who is connected" "soon \"run status | js \\\"{x['name']: (x['connected'] or {}).get('ip') for x in d['devices']}=={'hub':'127.0.0.1','room-2':'127.0.0.1','room1':None}\\\"\""
check "a sensor sends its value" "pub room1 $P1 -t sensors/room1/temperature -m 21.5 -r"
pub room1 "$P1" -t sensors/room-2/temperature -m 99
pub room1 "$P1" -t zigbee2mqtt/lamp/set -m ON
pub room1 "$P1" -t sensors/room1/end -m 1
check "the program reads it, but nothing sent under another name" "soon \"grep -q '/end 1' $T/hub.txt\" && [ \"\$(cat $T/hub.txt)\" = 'sensors/room1/temperature 21.5
sensors/room1/end 1' ]"
check "a sensor does not see the others" "[ ! -s $T/room2.txt ]"
check "wrong password, no name: refused" "! pub room1 wrong-password -t sensors/room1/x -m 1 && ! timeout 20 $T/opt/shareos/bin/mosquitto_pub -h 127.0.0.1 -p $PORT -t sensors/room1/x -m 1 >/dev/null 2>&1"
check "status shows where refused sign-ins came from" "soon \"run status | js \\\"[(x['ip'],x['count']) for x in d['refused']]==[('127.0.0.1',2)]\\\"\""

in_ remove '{"name":"room-2"}' >/dev/null
check "removed: the open connection ends, the others stay" "soon \"run status | js \\\"[(x['name'], bool(x['connected'])) for x in d['devices']]==[('hub',True),('room1',False)]\\\"\" && ! pub room-2 own-password-2 -t sensors/room-2/x -m 1"
check "no trace of its password" "! grep -q room-2 $T/etc/shareos/mqtt.passwd $T/etc/config/mqtt $T/tmp/shareos-mqtt/acl"
N=$(in_ password '{"name":"room1"}' | get "['password']")
sleep 1
check "new password: the new one works, the old one does not" "[ '$N' != '$P1' ] && pub room1 '$N' -t sensors/room1/x -m 2 && ! pub room1 '$P1' -t sensors/room1/x -m 3"
check "unknown device: an error" "in_ password '{\"name\":\"nobody\"}' | js \"d.get('error_kind')=='mqtt-device-unknown'\" && in_ remove '{\"name\":\"nobody\"}' | js \"d.get('error_kind')=='mqtt-device-unknown'\""

check "nothing is written to the drive while it runs" "[ -z \"\$(ls $T/mnt/data/.shareos/mqtt)\" ]"
for i in $(seq 1500); do echo "1798042033: Client filler-$i [10.0.0.9:$i] disconnected: exceeded timeout."; done >> "$T/tmp/shareos-mqtt/log"
run trim
check "a long log is shortened, who is connected stays known" "[ \$(stat -c %s $T/tmp/shareos-mqtt/log) -lt 65536 ] && run status | js \"[bool(x['connected']) for x in d['devices'] if x['name']=='hub']==[True]\""
pub room1 "$N" -t sensors/room1/after -m 1
check "the broker goes on writing to it" "soon \"tail -n 3 $T/tmp/shareos-mqtt/log | grep -q \\\"u'room1'\\\"\""
run restart >/dev/null
sub hub 'hub"pass\word' again.txt -t 'sensors/#'
check "the last value is still there after a restart" "soon \"grep -q '^sensors/room1/temperature 21.5' $T/again.txt\""
check "switched off: it stops and stays off" "in_ set '{\"enabled\":false}' | js \"not d['running'] and not d['enabled']\" && run boot | js \"d=={'started': False}\""
python3 -c "
import socket,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('0.0.0.0',$PORT)); s.listen(); time.sleep(20)" & PIDS="$PIDS $!"
sleep 1
check "a port in use gives a clear error" "in_ set '{\"enabled\":true}' | js \"d.get('error_kind')=='mqtt-not-started' and 'in use' in d['error_args']['detail']\""

echo "$pass passed, $failed failed"
[ $failed -eq 0 ]

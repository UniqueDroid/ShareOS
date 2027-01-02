#!/bin/bash
#
# Tests shareos-sensors (history of the sensor values): what counts as a value,
# when something is written to the drive, points, hours and days over a year
# with both clock changes, a drive that comes late, a power cut, removing a
# series – and once the whole way through the real broker.
#
#   tests/test-sensors.sh <mosquitto-*.sapp or unpacked app> <qemu-…-static> <target of the firmware>
#
[ $# -eq 3 ] || { sed -n '3,10p' "$0"; exit 2; }
TOP=$(cd "$(dirname "$0")/.." && pwd)
QEMU=$2; FW=$(cd "$3" && pwd)
T=$(mktemp -d); PORT=$((24883 + RANDOM % 2000))
trap 'kill $(cat "$T"/tmp/shareos-*/pid 2>/dev/null) 2>/dev/null; rm -rf "$T"' EXIT
mkdir -p "$T/app" "$T/opt/shareos/bin" "$T/etc/config" "$T/tmp/shareos-sensors" "$T/mnt/data"
if [ -d "$1" ]; then cp -r "$1/." "$T/app/"; else tar -xzf "$1" -C "$T/app"; fi
for b in mosquitto mosquitto_passwd mosquitto_pub mosquitto_sub; do
	printf '#!/bin/sh\nexec %s -L %s -E LD_LIBRARY_PATH=%s:%s:%s %s "$@"\n' "$QEMU" "$FW" "$T/app/lib" "$FW/lib" "$FW/usr/lib" "$T/app/bin/$b" > "$T/opt/shareos/bin/$b"
	chmod 755 "$T/opt/shareos/bin/$b"
done
cp "$TOP/src/shareos-core/etc/config/mqtt" "$T/etc/config/"
printf "config global 'global'\n\toption apps 'data'\n" > "$T/etc/config/storage"
export SHAREOS_ROOT=$T SHAREOS_MQTT_AS_ROOT=1 TZ=CET-1CEST,M3.5.0,M10.5.0/3
for p in sensors mqtt; do
	printf '#!/bin/sh\nPATH='"$T"'/bin:$PATH exec %s -L %s -E LD_LIBRARY_PATH=%s "%s" -L "%s" -S %s "$@"\n' "$QEMU" "$FW" "$FW/lib:$FW/usr/lib" "$FW/usr/bin/ucode" "$FW/usr/lib/ucode/*.so" "$TOP/src/shareos-core/usr/sbin/shareos-$p" > "$T/$p"
	chmod 755 "$T/$p"
done
# awk of the firmware (BusyBox), not the one of this computer
mkdir -p "$T/bin"; printf '#!/bin/sh\nexec %s -L %s %s awk "$@"\n' "$QEMU" "$FW" "$FW/bin/busybox" > "$T/bin/awk"; chmod 755 "$T/bin/awk"
S=$T/sensors D=$T/mnt/data/.shareos/sensors
export SHAREOS_IO=1
js() { python3 -c "import json,sys; d=json.load(sys.stdin); s={x['device']+'/'+x['name']: x for x in d.get('series', []) if isinstance(x, dict)}; sys.exit(0 if ($1) else (print(json.dumps(d)[:900], file=sys.stderr), 1)[1])"; }
at() { date -d "$1" +%s; }
msg() { echo "$SHAREOS_NOW.123456789 $(printf '%s' "$2" | od -An -v -tx1 | tr -d ' \n') $1" >> "$T/tmp/shareos-sensors/raw"; }   # topic payload
data() { echo "{\"ids\":[$1],\"from\":$2,\"to\":$3}" | $S data; }
soon() { for _ in $(seq 40); do eval "$1" 2>/dev/null && return 0; sleep 0.25; done; return 1; }
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass + 1)); else echo "FAIL  $1"; failed=$((failed + 1)); fi; }

export SHAREOS_NOW; SHAREOS_NOW=$(at '2026-12-23 10:05')
check "nothing yet" "$S list | js \"d['series']==[] and d['drive'] and not d['running']\""
msg sensors/room1/temperature 21.5
msg sensors/room1/sensor/humidity/state ' 48 '
msg sensors/room2 '{"temperature": 19.25, "humidity": 55, "name": "x", "ok": true, "DHT22": {"Dew point": -3.5}}'
msg sensors/room1/status online
msg sensors/room1/debug '[D] 12'
msg sensors/room1/nan nan
msg sensors/room1/big 1e30
msg sensors/room1/break $'1\n1798016700.0 39 sensors/room3/temperature'
msg sensors/Bad/temperature 1
msg other/room1/temperature 1
echo "garbage" >> "$T/tmp/shareos-sensors/raw"
check "numbers, ESPHome's topics and JSON become series, nothing else does" "$S list | js \"{k: v['value'] for k, v in s.items()}=={'room1/temperature':21.5,'room1/humidity':48,'room2/temperature':19.25,'room2/humidity':55,'room2/DHT22_Dew_point':-3.5}\""
msg sensors/room1/temperature 22
SHAREOS_NOW=$((SHAREOS_NOW + 10)); msg sensors/room1/temperature 23
ID=$($S list | python3 -c "import json,sys; print(next(x['id'] for x in json.load(sys.stdin)['series'] if x['device']=='room1' and x['name']=='temperature'))")
check "the last value counts, but only one point in 30 seconds is kept" "$S list | js \"s['room1/temperature']['value']==23\" && data $ID $((SHAREOS_NOW - 3600)) $((SHAREOS_NOW + 1)) | js \"[p[1] for p in d['series']['$ID']]==[21.5] and d['step']==0\""
for q in '{"ids":[]}' '{"ids":["1"],"from":0,"to":1}' '{"ids":[1],"from":5,"to":5}' '{"ids":[1],"from":"0","to":1}' '[]'; do
	check "question $q is refused" "echo '$q' | $S data | js \"'error' in d\""; done

check "questions about the last hours leave the drive alone" "[ ! -e $T/mnt/data/.shareos/sensors/days ]"

# when the drive is written to
files() { find "$D" -name '*.csv' 2>/dev/null | wc -l; }
$S tick
check "first tick: nothing is written" "[ \$(files) = 0 ]"
SHAREOS_NOW=$((SHAREOS_NOW + 4000)); msg sensors/room1/temperature 20; $S tick
check "an hour later, nobody uses the drive: still nothing" "[ \$(files) = 0 ]"
SHAREOS_IO=2; $S tick
check "somebody used it: written, but only full hours" "[ \"\$(cat $D/points/2026-12-23.csv | wc -l)\" = 5 ] && grep -q ' $ID 21.5 21.5 21.5 1\$' $D/hours/2026-12.csv"
SHAREOS_NOW=$((SHAREOS_NOW + 1200)); SHAREOS_IO=3; $S tick
check "not again within the hour" "[ \"\$(cat $D/points/2026-12-23.csv | wc -l)\" = 5 ]"
SHAREOS_NOW=$((SHAREOS_NOW + 7200)); SHAREOS_IO=asleep; $S tick
check "a sleeping drive is left alone" "[ \"\$(cat $D/points/2026-12-23.csv | wc -l)\" = 5 ]"
SHAREOS_NOW=$((SHAREOS_NOW + 80000)); $S tick
check "after a day it is written anyway" "[ \"\$(cat $D/points/2026-12-23.csv | wc -l)\" = 6 ]"
check "root only" "[ \$(stat -c %a $D) = 700 ]"

# a year in one go: every 20 minutes 20 +/- 10 degrees, day by day
rm -rf "$D" "$T/tmp/shareos-sensors"; mkdir -p "$T/tmp/shareos-sensors"
python3 - "$T" <<'P'
import os, sys, subprocess, time
T = sys.argv[1]; raw = T + '/tmp/shareos-sensors/raw'
os.environ['TZ'] = 'CET-1CEST,M3.5.0,M10.5.0/3'; time.tzset()
start = int(time.mktime((2026, 1, 1, 0, 0, 0, 0, 0, -1))); end = int(time.mktime((2026, 12, 23, 12, 0, 0, 0, 0, -1)))
# (points right into RAM: the way in is tested above)
subprocess.run([T + '/sensors', 'tick'], env={**os.environ, 'SHAREOS_NOW': str(start), 'SHAREOS_IO': '0'}, check=True)
import json
p = T + '/tmp/shareos-sensors/state.json'
s = json.load(open(p)); s['series'] = {'room1/temperature': {'id': 1, 'first': start, 'time': start, 'value': 1, 'point': start}}; s['next'] = 2; json.dump(s, open(p, 'w'))
t = start; n = 0
while t < end:
    step = 7 * 86400
    with open(T + '/tmp/shareos-sensors/recent', 'a') as f:
        for x in range(t, min(t + step, end), 1200):
            f.write('%d 1 %d\n' % (x, 10 + (x // 1200) % 3 * 10))
    t = min(t + step, end); n += 1
    subprocess.run([T + '/sensors', 'tick'], env={**os.environ, 'SHAREOS_NOW': str(t + 60), 'SHAREOS_IO': str(n)}, check=True)
P
SHAREOS_NOW=$(at '2026-12-23 12:01')
check "a year: 356 days with minimum, mean, maximum, none twice" "[ \$(wc -l < $D/days/2026.csv) = 356 ] && [ \$(cut -d' ' -f1 $D/days/2026.csv | sort -u | wc -l) = 356 ] && ! awk '\$3 != 10 || \$5 != 30 || \$4 != 20' $D/days/2026.csv | grep -q ."
check "the days of the clock changes have 23 and 25 hours" "grep -q \"^$(at '2026-03-29 00:00') 1 .* 69\$\" $D/days/2026.csv && grep -q \"^$(at '2026-10-25 00:00') 1 .* 75\$\" $D/days/2026.csv"
check "single values only of the last 31 days" "[ \"\$(ls $D/points | head -n 1)\" = 2026-11-22.csv ] && [ \$(ls $D/points | wc -l) = 32 ]"
check "graph of the year: days, today included" "data 1 $(at '2026-01-01') $(at '2027-01-01') | js \"d['step']==86400 and len(d['series']['1'])==357 and d['series']['1'][-1][0]==$(at '2026-12-23') and d['series']['1'][0][1:]==[20,10,30]\""
check "graph of a month: hours, up to now" "data 1 $(at '2026-12-01') $(at '2027-01-01') | js \"d['step']==3600 and len(d['series']['1'])==22*24+12 and all(p[1:]==[20,10,30] for p in d['series']['1'])\""
check "graph of a past day: every value" "data 1 $(at '2026-12-10') $(at '2026-12-11') | js \"d['step']==0 and len(d['series']['1'])==72\""
check "graph of today: every value once" "data 1 $(at '2026-12-22 12:00') $(at '2026-12-23 12:00') | js \"len(d['series']['1'])==72 and len({p[0] for p in d['series']['1']})==72\""

# restart, power cut
$S stop
rm -rf "$T/tmp/shareos-sensors"; mkdir -p "$T/tmp/shareos-sensors"
printf '1798022400 1 1' >> "$D/hours/2026-12.csv"          # a line cut off
$S start
check "after a restart the day is there again" "data 1 $(at '2026-12-22 12:00') $(at '2026-12-23 12:00') | js \"len(d['series']['1'])==72\""
SHAREOS_NOW=$((SHAREOS_NOW + 60)); msg sensors/room1/temperature 20; $S stop
check "a line cut off by a power cut spoils nothing" "tail -n 1 $D/hours/2026-12.csv | grep -qE '^[0-9]+ 1 20 20 20 1\$' && data 1 $(at '2026-12-01') $(at '2027-01-01') | js \"len(d['series']['1'])==22*24+13\""

# 26 hours back from 00:30 is the day before yesterday
rm -rf "$T/tmp/shareos-sensors"; mkdir -p "$T/tmp/shareos-sensors"
SAVED=$SHAREOS_NOW; SHAREOS_NOW=$(at '2026-12-23 00:30'); $S start
check "restart after midnight: yesterday is there completely" "data 1 $(at '2026-12-22 00:00') $(at '2026-12-23 00:00') | js \"len(d['series']['1'])==72\""
SHAREOS_NOW=$SAVED

# the drive comes after the broker
rm -rf "$T/tmp/shareos-sensors"; mkdir -p "$T/tmp/shareos-sensors"; mv "$T/mnt/data" "$T/mnt/away"
SHAREOS_NOW=$((SHAREOS_NOW + 600)); $S start; msg sensors/cellar/humidity 70; msg sensors/room1/temperature 20
check "without a drive the values are kept in RAM" "$S list | js \"not d['drive'] and len(d['series'])==2\""
mv "$T/mnt/away" "$T/mnt/data"; $S stop
check "the drive comes later: its history stays, new series join" "$S list | js \"s['room1/temperature']['id']==1 and s['cellar/humidity']['id']==2\" && tail -n 1 $D/points/2026-12-23.csv | grep -q ' 1 20\$' && [ \$(wc -l < $D/days/2026.csv) = 356 ]"

echo '{"id":1}' | $S forget >/dev/null
check "forget: gone from RAM and drive, the others stay" "$S list | js \"list(s)==['cellar/humidity']\" && ! grep -rhqE '^[0-9]+ 1 ' $D/points $D/hours $D/days && grep -rhqE '^[0-9]+ 2 70' $D/points"
check "forget: unknown series" "echo '{\"id\":99}' | $S forget | js \"d.get('error_kind')=='sens-series-unknown'\""

# a device that sends far too much: 200 series, the memory for them full
rm -rf "$T/tmp/shareos-sensors" "$D"; mkdir -p "$T/tmp/shareos-sensors"; $S tick
python3 - "$T/tmp/shareos-sensors" "$SHAREOS_NOW" <<'P'
import json, sys
d, now = sys.argv[1], int(sys.argv[2]); n = 0; t = now - 80000
s = json.load(open(d + '/state.json'))
s['series'] = {'room1/v%d' % i: {'id': i, 'first': t, 'time': t, 'value': 1, 'point': t} for i in range(1, 201)}; s['next'] = 201
json.dump(s, open(d + '/state.json', 'w'))
with open(d + '/recent', 'w') as f:
    while n < 4 * 1048576 - 4000:
        for i in range(1, 201): n += f.write('%d %d 21.125\n' % (t, i))
        t += 80
P
for i in $(seq 1 200); do msg "sensors/room1/v$i" 5.555; done; msg sensors/room1/one-more 1
START=$(date +%s); lap() { echo "      ($1: $(($(date +%s) - START)) s in the emulator)"; START=$(date +%s); }
check "too much: the memory stays within its limit, the last value counts" "$S list 2>/dev/null | js \"len(d['series'])==200 and s['room1/v200']['value']==5.555\" && [ \$(stat -c %s $T/tmp/shareos-sensors/recent) -le 4194304 ]"
lap list
check "the graph of the day still works" "data 1,2,3,4,5,6,7,8 $((SHAREOS_NOW - 86400)) $SHAREOS_NOW | js \"all(len(v)>500 for v in d['series'].values())\""
lap graph
SHAREOS_NOW=$((SHAREOS_NOW + 90000)); $S tick 2>/dev/null; lap writing
check "it goes to the drive, then there is room again" "[ \$(cat $D/hours/*.csv | wc -l) -gt 2000 ] && [ \$(stat -c %s $T/tmp/shareos-sensors/recent) -lt 200000 ]"

# a day of 12 series with a value every 30 seconds: 34,560 points (#374)
rm -rf "$T/tmp/shareos-sensors" "$D"; mkdir -p "$T/tmp/shareos-sensors"; $S tick
python3 - "$T/tmp/shareos-sensors" "$SHAREOS_NOW" <<'P'
import json, sys
d, now = sys.argv[1], int(sys.argv[2])
s = json.load(open(d + '/state.json'))
s['series'] = {'room%d/temperature' % i: {'id': i, 'first': now - 93600, 'time': now, 'value': 1, 'point': now} for i in range(1, 13)}; s['next'] = 13
json.dump(s, open(d + '/state.json', 'w'))
with open(d + '/recent', 'w') as f:
    for t in range(now - 93600, now, 30):
        for i in range(1, 13): f.write('%d %d %s\n' % (t, i, -i if t % 300 < 30 else i + 0.5))
    f.write('%d 3\n' % (now - 5))        # cut off
P
ALL=1,2,3,4,5,6,7,8,9,10,11,12
START=$(date +%s)
data $ALL $((SHAREOS_NOW - 86400)) $SHAREOS_NOW > "$T/day.json"; lap "a day of 12 series"
check "a day of 12 series: means of 5 minutes, all of them, in order, with minimum and maximum" "js \"d['step']==300 and len(d['series'])==12 and all(287<=len(v)<=289 and v==sorted(v) and v[9]==[v[9][0],round((int(i)+0.5)*0.9-int(i)*0.1,3),-int(i),int(i)+0.5] and v[9][0]%300==0 for i,v in d['series'].items())\" < $T/day.json"
check "it is far below what one answer may have" "[ \$(stat -c %s $T/day.json) -lt 400000 ]"
check "one series of it: every value, the line that was cut off is left out" "data 3 $((SHAREOS_NOW - 86400)) $SHAREOS_NOW | js \"d['step']==0 and len(d['series']['3'])==2880 and set(p[1] for p in d['series']['3'])=={-3,3.5}\""
check "the last minutes of all: every value" "data $ALL $((SHAREOS_NOW - 300)) $SHAREOS_NOW | js \"d['step']==0 and all(len(v)==10 for v in d['series'].values())\""
check "the same in steps, as asked" "echo '{\"ids\":[1],\"from\":$((SHAREOS_NOW / 300 * 300 - 300)),\"to\":$SHAREOS_NOW,\"step\":300}' | $S data | js \"d['step']==300 and len(d['series']['1'])<=2 and d['series']['1'][0][1]==1.25\""
cp $T/tmp/shareos-sensors/recent $T/keep; echo "$((SHAREOS_NOW - 3600)) 2 -7.12345" >> $T/tmp/shareos-sensors/recent
check "the clock was put back: no step twice, the value is in it, unchanged" "data $ALL $((SHAREOS_NOW - 86400)) $SHAREOS_NOW | js \"len({p[0] for p in d['series']['2']})==len(d['series']['2']) and [p[2] for p in d['series']['2']].count(-7.12345)==1\""
mv $T/keep $T/tmp/shareos-sensors/recent
check "another step is refused" "echo '{\"ids\":[1],\"from\":1,\"to\":2,\"step\":7}' | $S data | js \"d.get('error_kind')=='sens-step-invalid'\""
check "a week: hours, from what is in RAM" "data $ALL $((SHAREOS_NOW - 604800)) $SHAREOS_NOW | js \"d['step']==3600 and all(26<=len(v)<=27 and v[5][1:]==[round((int(i)+0.5)*0.9-int(i)*0.1,3),-int(i),int(i)+0.5] for i,v in d['series'].items())\""
# (a question that is being answered does not hold up the next one)
data $ALL $((SHAREOS_NOW - 86400)) $SHAREOS_NOW > /dev/null &
check "two questions at a time" "data $ALL $((SHAREOS_NOW - 86400)) $SHAREOS_NOW | js \"d['step']==300\""
wait
# India is 5:30 ahead: its hours do not begin at a multiple of 3600
check "hours in a time zone with half an hour" "TZ=IST-5:30 data 1 $((SHAREOS_NOW - 604800)) $SHAREOS_NOW | js \"all(p[0]%3600==1800 for p in d['series']['1'])\""

# the whole way: sensor -> broker -> reader -> list
unset SHAREOS_NOW; rm -rf "$T/tmp/shareos-sensors" "$D"
export SHAREOS_SENSORS=$S
echo '{"name":"room1","password":"test-room-1"}' | "$T/mqtt" add >/dev/null
echo "{\"enabled\":true,\"port\":$PORT}" | "$T/mqtt" set > "$T/set.json"
check "the broker starts the history" "js \"d['running'] and d['history']\" < $T/set.json && $S list | js \"d['running'] and d['enabled']\""
check "the box's own account may not be used by a device" "echo '{\"name\":\"shareos\"}' | $T/mqtt add | js \"'error' in d\""
check "the reader does not hold the lock" "[ -z \"\$(ls -l /proc/\$(cat $T/tmp/shareos-sensors/pid)/fd | grep shareos-sensors/lock)\" ]"
pub() { timeout 20 "$T/opt/shareos/bin/mosquitto_pub" -h 127.0.0.1 -p $PORT -u room1 -P test-room-1 "$@"; }
sleep 2; pub -t sensors/room1/temperature -m 21.5 -r
check "a value sent to the broker is in the list" "soon \"$S list | js \\\"s['room1/temperature']['value']==21.5\\\"\""
echo '{"name":"room2"}' | "$T/mqtt" add >/dev/null; sleep 1; pub -t sensors/room1/temperature -m 22.5
check "still reading after a new device" "soon \"$S list | js \\\"s['room1/temperature']['value']==22.5\\\"\""
kill "$(cat "$T/tmp/shareos-sensors/pid")"; sleep 1; $S tick; sleep 2; pub -t sensors/room1/temperature -m 23.5
check "a reader that ended is started again" "soon \"$S list | js \\\"s['room1/temperature']['value']==23.5\\\"\""
"$T/mqtt" restart >/dev/null; sleep 2
check "restart: the values went to the drive, the retained one does not count again" "grep -q ' 1 21.5\$' $D/points/*.csv && [ \$(cat $D/points/*.csv | wc -l) -le 2 ]"
echo '{"history":false}' | "$T/mqtt" set > "$T/set.json"
check "history off: nothing reads along" "js \"d['running'] and not d['history']\" < $T/set.json && $S list | js \"not d['running'] and not d['enabled']\" && ! grep -q shareos $T/tmp/shareos-mqtt/acl.user 2>/dev/null && ! grep -q '^user shareos' $T/tmp/shareos-mqtt/acl"

echo "$pass passed, $failed failed"
[ $failed -eq 0 ]

#!/bin/bash
#
# Tests SMART: the tool shareos-smart (smartctl -> values, rating and reasons,
# kept in /tmp/shareos-storage/smart-<disk>.json) with smartctl JSON of a
# healthy disk, a worn SSD and a failing disk (tests/smart/*.json), and the
# part of the rpcd plugin that only reads what the tool has written – rpcd
# answers one call at a time, and smartctl takes more than a second per disk.
# On the host ucode, with a stand-in for smartctl.
#
#   LD_LIBRARY_PATH=<hostroot>/lib tests/test-smart.sh <hostroot>/bin/ucode
#
set -u
UC=${1:?path to the host ucode binary}
TOP=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; echo "      $(cut -c1-400 $T/out 2>/dev/null)"; failed=$((failed+1)); fi; }
LIB="$(dirname "$(dirname "$UC")")/lib/ucode"
R=$T/root; D=$R/tmp/shareos-storage
mkdir -p "$D" "$T/bin" "$T/sysblock/sda" "$T/sysblock/sdb" "$T/usb1/sdk"; ln -s "$T/usb1/sdk" "$T/sysblock/sdk"
# the tool with a fake root, fake bays (sda, sdb; sdk hangs on USB) and a
# stand-in for smartctl first in the PATH
SM() { SHAREOS_ROOT=$R SHAREOS_TEST_SYSBLOCK=$T/sysblock PATH=$T/bin:$PATH "$UC" -L "$LIB" -S "$TOP/src/shareos-core/usr/sbin/shareos-smart" "$@"; }
p() { SM parse "$1" > $T/out 2>&1; }
F=$TOP/tests/smart
js() { python3 -c "import json,sys; d=json.load(open('$T/out')); sys.exit(0 if ($1) else 1)"; }

p $F/hdd-ok.json
check "healthy HDD: good, no reasons" "js \"d['rating']=='good' and d['reasons']==[] and d['ssd'] is False\""
check "healthy HDD: values (hours, starts, max temperature, last test, test minutes)" "js \"d['power_on_hours']==4321 and d['start_stops']==412 and d['temperature_max']==47 and d['last_test']['passed'] and d['test_minutes']=={'short':2,'long':461} and d['test_running'] is None\""
check "healthy HDD: attribute table" "js \"len(d['attributes'])==8 and d['attributes'][0]['name']=='Raw_Read_Error_Rate' and d['attributes'][0]['prefail']\""
p $F/ssd-wear.json
check "worn SSD: life left from Wear_Leveling_Count, written bytes, CRC" "js \"d['ssd'] and d['life_left']==15 and d['written']==195312500000*512 and d['crc_errors']==3\""
check "worn SSD: warn with wearing and crc" "js \"d['rating']=='warn' and sorted(d['reasons'])==['crc','wearing']\""
p $F/hdd-failing.json
check "failing HDD: bad with all reasons" "js \"d['rating']=='bad' and d['reasons'][:4]==['failed','attr_now:Reallocated_Sector_Ct','test_failed','reallocated'] and {'pending','attr_past:Reported_Uncorrect','uncorrectable','errors','warm'} <= set(d['reasons'])\""
check "failing HDD: running self-test shows" "js \"d['test_running']['remaining']==70 and d['error_count']==731\""
# endurance indicator of the device statistics wins over the vendor attribute
python3 - "$TOP/tests/smart/ssd-wear.json" > $T/devstat.json <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
d['ata_device_statistics'] = {'pages': [{'number': 7, 'table': [{'name': 'Percentage Used Endurance Indicator', 'value': 4}]}]}
print(json.dumps(d))
PY
p $T/devstat.json
check "SSD: device statistics (4 % used) give 96 % left" "js \"d['life_left']==96 and d['rating']=='warn' and d['reasons']==['crc']\""

# --- reading a disk: smartctl -> cache file ----------------------------------
# The stand-in notes the disk, waits if told to, and answers with the JSON put
# into answer-<disk>, or "asleep" as smartctl -n standby does.
cat > $T/bin/smartctl <<FAKE
#!/bin/sh
for a in "\$@"; do d=\${a#/dev/}; done
case " \$* " in *" -t "*|*" -X "*) echo "\$*" >> $T/smartctl.tests; [ -f $T/refuse ] && { echo "SMART command failed"; echo "Read SMART Data failed: scsi error aborted command"; exit 4; }; echo "Testing has begun."; exit 0 ;; esac
echo "\$d" >> $T/smartctl.calls
[ -f $T/slow ] && sleep 2
if [ -f $T/asleep-\$d ]; then echo '{"smartctl":{"exit_status":2,"messages":[{"string":"Device is in STANDBY mode, exit(2)"}]}}'; exit 2; fi
cat $T/answer-\$d 2>/dev/null
FAKE
chmod +x $T/bin/smartctl
calls() { sort $T/smartctl.calls 2>/dev/null | tr '\n' ' '; }
left() { ls $D | tr '\n' ' '; }
cp $F/hdd-ok.json $T/answer-sda; cp $F/hdd-failing.json $T/answer-sdb
SM read sda > $T/out 2>&1
check "read: the values of the disk, as JSON" "js \"d['rating']=='good' and d['power_on_hours']==4321 and d['time']>0\""
check "read: kept in the cache file, whole, and nothing else is left" "python3 -c \"import json; d=json.load(open('$D/smart-sda.json')); assert d['rating']=='good' and len(d['attributes'])==8\" && [ \"\$(left)\" = 'smart-sda.json ' ]"
touch $T/asleep-sdb; SM read sdb > $T/out 2>&1
check "read: a sleeping disk says standby and gets no cache file" "js \"d=={'standby':True}\" && [ ! -e $D/smart-sdb.json ]"
rm -f $T/asleep-sdb; : > $T/answer-sdb; SM read sdb > $T/out 2>&1
check "read: no answer of smartctl is an error, and nothing is kept" "js \"d.get('error_kind')=='smart-no-data'\" && [ ! -e $D/smart-sdb.json ]"
SM read 'sda;id' > $T/out 2>&1; check "read: not the name of a disk" "js \"d.get('error_kind')=='disk-invalid' and d['error_args']=={'disk':'sda;id'}\""
SM read sdz > $T/out 2>&1; check "read: a disk that is not there" "js \"d.get('error_kind')=='disk-invalid'\""

# --- refresh: every disk in a bay whose values are missing or old -------------
cp $F/hdd-failing.json $T/answer-sdb; : > $T/smartctl.calls
SM refresh 1800 > $T/out 2>&1
check "refresh: reads the disk without values – not the one read a moment ago, not the USB disk" "[ \"\$(calls)\" = 'sdb ' ] && [ \"\$(left)\" = 'smart-sda.json smart-sdb.json ' ]"
touch -d '40 minutes ago' $D/smart-sda.json; : > $T/smartctl.calls
SM refresh 1800 > $T/out 2>&1
check "refresh: reads values older than the given age again" "[ \"\$(calls)\" = 'sda ' ] && [ \$(( \$(date +%s) - \$(stat -c %Y $D/smart-sda.json) )) -lt 60 ]"
touch -d '40 minutes ago' $D/smart-sda.json $D/smart-sdb.json; : > $T/smartctl.calls; touch $T/slow
SM refresh 1800 > /dev/null 2>&1 & first=$!
sleep 0.7; SM refresh 1800 > $T/out 2>&1; second=$(calls)
wait $first; rm -f $T/slow
check "refresh: one at a time – a second one while the first runs reads nothing" "[ \"$second\" = 'sda ' ] && [ \"\$(calls)\" = 'sda sdb ' ]"
check "refresh: nothing is left behind but the values" "[ \"\$(left)\" = 'smart-sda.json smart-sdb.json ' ]"
mkdir -p $D/smart-refresh.lock; touch -d '20 minutes ago' $D/smart-refresh.lock; touch -d '40 minutes ago' $D/smart-sda.json; : > $T/smartctl.calls
SM refresh 1800 > $T/out 2>&1
check "refresh: a lock left behind by a run that died does not stop it for good" "[ \"\$(calls)\" = 'sda ' ] && [ ! -e $D/smart-refresh.lock ]"

# --- self-test: started (or stopped), then the values are read again -----------
: > $T/smartctl.calls; SM test sda short > $T/out 2>&1
check "test: a short self-test is started and the values are read right away" "grep -qx -- '-t short /dev/sda' $T/smartctl.tests && [ \"\$(calls)\" = 'sda ' ] && js \"d['rating']=='good'\""
SM test sda long > /dev/null 2>&1; SM test sda abort > /dev/null 2>&1
check "test: long and abort" "grep -qx -- '-t long /dev/sda' $T/smartctl.tests && grep -qx -- '-X /dev/sda' $T/smartctl.tests"
: > $T/smartctl.tests; SM test sda quick > $T/out 2>&1
check "test: another kind of test is refused" "js \"d.get('error_kind')=='smart-test-invalid'\" && [ ! -s $T/smartctl.tests ]"
SM test sdk short > $T/out 2>&1
check "test: not on a USB disk" "js \"d.get('error_kind')=='disk-invalid'\" && [ ! -s $T/smartctl.tests ]"
touch $T/refuse; SM test sda short > $T/out 2>&1; rm -f $T/refuse
check "test: what smartctl says when the disk refuses" "js \"d.get('error_kind')=='smart-test-refused' and d['error_args']=={'detail':'Read SMART Data failed: scsi error aborted command'}\""

# --- the rpcd plugin: reads the file, starts the tool, never smartctl ---------
"$TOP/src/shareos-core/build-parts.sh"   # shareos.uc is put together from its parts
PLUGIN=$TOP/src/shareos-core/usr/share/rpcd/ucode/shareos.uc
check "the plugin does not run smartctl itself any more (comments aside)" "! grep -v '^[[:space:]]*//' $PLUGIN | grep -n 'smartctl' > $T/out"
# smart_read() of the plugin with stand-ins for what it calls: a program it
# starts is noted, not run
{
	cat <<UC
import { readfile, writefile, stat } from 'fs';
const SMART_DIR = '$D', SMART_MAX_AGE = 1800, SMART = 'shareos-smart';
let STARTED = [], ASLEEP = {}, MEMO = {}, TTL = {};
function shq(s) { return "'" + s + "'"; }
function jparse(s) { try { return json(s); } catch (e) { return null; } }
function system(c) { push(STARTED, 'bg: ' + c); return 0; }
function sh(c) { push(STARTED, 'wait: ' + c); return { rc: 0, out: '{"rating":"good","time":5}' }; }
function sh_quiet(c) { return sh(c); }
function memo(key, stamp, ttl, fn) { TTL[key] = ttl; MEMO[key] ??= [ fn() ]; return MEMO[key][0]; }
function disk_standby_memo(d) { return ASLEEP[d] ?? false; }
UC
	sed -n '/^function smart_read(/,/^}/p' $PLUGIN
	cat <<'UC'
let r = {};
r.fresh = smart_read('sda', false); r.fresh_started = STARTED; STARTED = [];
r.old = smart_read('sdb', false); r.old_again = smart_read('sdb', false); r.old_started = STARTED; STARTED = [];
ASLEEP.sdb = true; MEMO = {};
r.asleep = smart_read('sdb', false); r.asleep_started = STARTED; STARTED = []; ASLEEP = {}; MEMO = {};
r.none = smart_read('sdc', false); r.none_again = smart_read('sdc', false); r.none_started = STARTED; STARTED = []; MEMO = {};
ASLEEP.sdc = true;
r.none_asleep = smart_read('sdc', false); r.none_asleep_started = STARTED; STARTED = []; ASLEEP = {}; MEMO = {};
r.now = smart_read('sda', true); r.now_started = STARTED;
r.ttl = TTL;
print(sprintf('%J\n', r));
UC
} > $T/plugin.uc
grep -q '^function smart_read' $T/plugin.uc || { echo "smart_read not found in shareos.uc"; exit 1; }
touch $D/smart-sda.json; touch -d '40 minutes ago' $D/smart-sdb.json
"$UC" -L "$LIB" $T/plugin.uc > $T/out 2>&1
check "status, values read a moment ago: from the file, nothing is started" "js \"d['fresh']['rating']=='good' and d['fresh_started']==[]\""
check "status, old values: the old values at once, and the tool is started in the background – once" "js \"d['old']['rating']=='bad' and d['old_again']['rating']=='bad' and len(d['old_started'])==1 and d['old_started'][0].startswith('bg: ') and 'shareos-smart refresh' in d['old_started'][0] and d['old_started'][0].rstrip().endswith('&')\""
check "status, old values and the disk asleep: standby and the full model name from the old values, nothing is started" "js \"d['asleep']=={'standby':True,'model':'ST2000DM001'} and d['asleep_started']==[]\""
check "status, no values yet (after a start of the box): none, and the tool is started in the background – once" "js \"d['none'] is None and d['none_again'] is None and len(d['none_started'])==1 and d['none_started'][0].startswith('bg: ') and 'shareos-smart refresh' in d['none_started'][0] and d['none_started'][0].rstrip().endswith('&')\""
check "a disk that gives no values is not asked every minute: old values once a minute, none once in ten minutes (as the check of the box)" "js \"d['ttl']=={'smart-refresh':60,'smart-first':600}\""
check "status, no values yet and the disk asleep: standby, nothing is started" "js \"d['none_asleep']=={'standby':True} and d['none_asleep_started']==[]\""
check "reading a disk on request waits for the tool and hands on its answer" "js \"d['now']=={'rating':'good','time':5} and d['now_started']==[\\\"wait: shareos-smart read 'sda'\\\"]\""

echo "$pass passed, $failed failed"
[ $failed = 0 ]

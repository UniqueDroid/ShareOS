#!/bin/bash
#
# Tests shareos-camera (IP cameras: live view and recording with MediaMTX or
# go2rtc) on the build host with fake tools: the choice of the program, the
# generated configurations (cameras with their accounts, the viewer account
# only from private networks, no protocols that are not needed, recording into
# a share, HTTPS with the box's certificate, go2rtc without modules that run
# programs), checks of addresses and folders, passwords only in root-only files
# and the configuration (never on a command line), the addresses for viewers
# and the size limit of the recordings.
#
#   tests/test-camera.sh [dir with ucode]   (LD_LIBRARY_PATH for its libraries)
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
BIN=${1:-}
UCODE=${BIN:+$BIN/}ucode
P="$TOP/src/shareos-core/usr/sbin/shareos-camera"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
R=$T/root F=$T/fake
mkdir -p "$R/etc/config" "$R/proc/sys/kernel" "$R/tmp" "$R/run" "$R/opt/shareos/bin" "$R/mnt/data/Videos" "$R/etc/ssl/shareos" "$F"
cp "$TOP/src/shareos-core/etc/config/camera" "$R/etc/config/camera"
: > "$R/etc/config/shareos"; : > "$R/etc/config/storage"
echo box > "$R/proc/sys/kernel/hostname"
echo "/dev/md127 /mnt/data ext4 rw 0 0" > "$R/proc/mounts"

# fake tools: start-stop-daemon makes a process 99994242 (above any real number: the shell's own kill is a real one) with the command line
cat > "$F/start-stop-daemon" <<'S'
#!/bin/sh
echo "start-stop-daemon $*" >> "$FAKE/log"
while [ $# -gt 0 ]; do case "$1" in -p) pidf=$2; shift ;; --) shift; break ;; esac; shift; done
p=99994242; case "$pidf" in *xiaomi*) p=99994343; d=$(dirname "$pidf")/go2rtc; cp "$d/go2rtc.yaml" "$FAKE/helper.yaml"; [ -f "$FAKE/xiaomi.dead" ] || : > "$d/socket" ;; esac
echo $p > "$pidf"; mkdir -p "$SHAREOS_ROOT/proc/$p"; printf '%s' "$2" > "$SHAREOS_ROOT/proc/$p/cmdline"
S
cat > "$F/kill" <<'S'
#!/bin/sh
echo "kill $*" >> "$FAKE/log"; for p; do :; done; rm -rf "$SHAREOS_ROOT/proc/$p"
S
cat > "$F/curl" <<'S'
#!/bin/sh
for a; do u=$a; done
echo "curl $u" >> "$FAKE/log"
# go2rtc's Xiaomi page: the answer is in xiaomi.answer (status, then the body);
# a good sign-in leaves the token in the helper's configuration
case "$*" in *--unix-socket*)
	echo "curl $*" >> "$FAKE/log"
	d=$SHAREOS_ROOT/run/shareos-camera-xiaomi; cp "$d/body" "$FAKE/body" 2>/dev/null
	s=$(sed -n 1p "$FAKE/xiaomi.answer"); sed 1d "$FAKE/xiaomi.answer"
	[ "$s" = 200 ] && [ -f "$d/body" ] && printf 'xiaomi:\n  "8150001": V1:tok+en/x==\n' >> "$d/go2rtc/go2rtc.yaml"
	printf '\n%s' "$s"; exit ;;
esac
if [ -d "$SHAREOS_ROOT/proc/99994242" ] && [ ! -f "$FAKE/dead" ]; then cat "$FAKE/api.json" 2>/dev/null || printf '{}'; printf '\n200'; else printf '\n000'; fi
S
for t in adduser addgroup chown shareos-cron sleep arp; do printf '#!/bin/sh\necho "%s $*" >> "$FAKE/log"\n' "$t" > "$F/$t"; done
chmod 755 "$F"/*

export SHAREOS_ROOT=$R FAKE=$F SHAREOS_CAMERA_PATH="$F:/usr/bin:/bin"
run() { "$UCODE" -L "${BIN:+$BIN/../lib/ucode}" "$P" "$@"; }
printf '#!/bin/sh\nexec "%s" -L "%s" "%s" "$@"\n' "$UCODE" "${BIN:+$BIN/../lib/ucode}" "$P" > "$F/tool"; chmod 755 "$F/tool"; export SHAREOS_CAMERA_SELF=$F/tool
runj() { local c=$1; shift; printf '%s' "$c" | run "$@"; }
js() { python3 -c "import json,sys; d=json.load(sys.stdin); sys.exit(0 if ($1) else 1)"; }
conf() { python3 -c "import json,sys; d=json.load(open('$R/tmp/shareos-camera/config.yml')); sys.exit(0 if ($1) else 1)"; }
log() { cat "$F/log" 2>/dev/null; }
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; failed=$((failed+1)); fi; }

check "without a program: nothing installed" "run status | js \"not d['installed']['mediamtx'] and not d['installed']['go2rtc'] and d['backend'] is None\""
check "without a program: switching on is refused" "runj '{\"enabled\":true}' set | js \"d.get('error_kind')=='cam-no-program'\""

check "camera: added with an id from its name" "runj '{\"name\":\"Front door\",\"url\":\"rtsp://192.168.1.60:554/stream1\",\"sub_url\":\"rtsp://192.168.1.60:554/stream2\",\"user\":\"cam@home\",\"password\":\"p:w/1\",\"record\":true}' cam-set | js \"d['id']=='front-door' and d['cameras'][0]['password'] and d['cameras'][0]['record']\""
check "camera password: root only (0600), folder 0700" "[ \"\$(stat -c %a $R/etc/shareos/camera/front-door.pw)\" = 600 ] && [ \"\$(stat -c %a $R/etc/shareos/camera)\" = 700 ]"
check "same name again: its own id" "runj '{\"name\":\"Front door\",\"url\":\"rtsp://192.168.1.61/live\"}' cam-set | js \"d['id']=='front-door-2'\""
check "account inside the address: refused" "runj '{\"name\":\"x\",\"url\":\"rtsp://a:b@192.168.1.62/live\"}' cam-set | js \"d.get('error_kind')=='cam-account-in-url'\""
check "other scheme: refused" "runj '{\"name\":\"x\",\"url\":\"exec:rm -rf /\"}' cam-set | js \"d.get('error_kind')=='cam-url-invalid'\""
check "address with a line break: refused" "runj '{\"name\":\"x\",\"url\":\"rtsp://192.168.1.62/a\\nb\"}' cam-set | js \"d.get('error_kind')=='cam-url-invalid'\""
check "unknown camera: refused" "runj '{\"id\":\"nope\",\"name\":\"x\"}' cam-set | js \"d.get('error_kind')=='cam-unknown'\""
check "camera removed" "run cam-remove front-door-2 | js \"len(d['cameras'])==1\""

check "folder outside a share: refused" "runj '{\"folder\":\"/etc\"}' set | js \"d.get('error_kind')=='cam-folder-outside'\""
check "folder in .shareos: refused" "runj '{\"folder\":\"/mnt/data/.shareos/x\"}' set | js \"d.get('error_kind')=='cam-folder-outside'\""
check "folder on a volume that is not mounted: refused" "runj '{\"folder\":\"/mnt/usb1/Cameras\"}' set | js \"d.get('error_kind')=='cam-folder-unmounted'\""
check "an existing folder of a share: refused, never taken over" "runj '{\"folder\":\"/mnt/data/Videos\"}' set | js \"d.get('error_kind')=='cam-folder-taken'\" && ! grep -qs 'chown.*Videos' $F/log"
ln -s /etc "$R/mnt/data/link"
check "folder behind a link: refused" "runj '{\"folder\":\"/mnt/data/link/cams\"}' set | js \"d.get('error_kind')=='cam-folder-link'\""
check "folder that is a link: refused" "runj '{\"folder\":\"/mnt/data/link\"}' set | js \"d.get('error_kind')=='cam-folder-link'\""
check "keep_days out of range: refused" "runj '{\"keep_days\":0}' set | js \"d.get('error_kind')=='cam-keep-days'\""

touch "$R/opt/shareos/bin/mediamtx" "$R/opt/shareos/bin/go2rtc"
# a state folder another account made first (here a link) is not used
rm -rf "$R/tmp/shareos-camera"; mkdir -p "$R/planted"; ln -s "$R/planted" "$R/tmp/shareos-camera"
: > "$F/log"
check "both installed, none chosen: MediaMTX starts" "runj '{\"enabled\":true,\"folder\":\"/mnt/data/Cameras\",\"keep_days\":14,\"keep_gb\":1}' set | js \"d['backend']=='mediamtx' and d['running'] and d['record_supported'] and d['folder_ok']\""
check "state folder put there first as a link: replaced by one of its own" "[ ! -L $R/tmp/shareos-camera ] && [ -f $R/tmp/shareos-camera/config.yml ] && [ -z \"\$(ls -A $R/planted)\" ]"
check "recordings folder: created and marked by the box, then handed to camera" "[ -f $R/mnt/data/Cameras/.shareos-camera ] && grep -q 'chown -h camera:camera $R/mnt/data/Cameras' $F/log"
check "recordings folder: its own folder can be chosen again" "runj '{\"folder\":\"/mnt/data/Cameras\"}' set | js \"d['folder_ok'] and not d.get('error')\""
check "started as the user camera with a memory limit" "log | grep -q 'start-stop-daemon -S -b -m -p .* -c camera ' && grep -q 'GOMEMLIMIT=40MiB' $R/proc/99994242/cmdline"
check "cron: the size limit is set up" "log | grep -qx 'shareos-cron sync'"
check "configuration: readable only by the service user (0600)" "[ \"\$(stat -c %a $R/tmp/shareos-camera/config.yml)\" = 600 ] && log | grep -q 'chown camera .*config.yml'"
check "MediaMTX: camera with its account, encoded" "conf \"d['paths']['front-door']['source']=='rtsp://cam%40home:p%3Aw%2F1@192.168.1.60:554/stream1'\""
check "MediaMTX: second stream on demand, not recorded" "conf \"d['paths']['front-door_sub']['sourceOnDemand'] and not d['paths']['front-door_sub']['record']\""
check "MediaMTX: recorded camera always connected" "conf \"d['paths']['front-door']['record'] and not d['paths']['front-door']['sourceOnDemand']\""
check "MediaMTX: recordings into the share, deleted after 14 days" "conf \"d['pathDefaults']['recordPath'].startswith('/mnt/data/Cameras/%path/') and d['pathDefaults']['recordDeleteAfter']=='336h' and d['pathDefaults']['recordFormat']=='fmp4'\""
check "MediaMTX: viewer only from private networks, read and playback" "conf \"[u for u in d['authInternalUsers'] if u['user']=='viewer'][0]['ips']==['127.0.0.1/32','::1/128','10.0.0.0/8','172.16.0.0/12','192.168.0.0/16','100.64.0.0/10','fc00::/7','fe80::/10'] and [p['action'] for p in [u for u in d['authInternalUsers'] if u['user']=='viewer'][0]['permissions']]==['read','playback']\""
check "MediaMTX: API only on the box itself, no publishing for anyone" "conf \"d['apiAddress']=='127.0.0.1:9997' and all(p['action']!='publish' for u in d['authInternalUsers'] for p in u['permissions'])\""
check "MediaMTX: the API needs an account, also on the box itself (no user without a password)" "conf \"all(u['pass'] for u in d['authInternalUsers']) and [u['pass'] for u in d['authInternalUsers'] if u['user']=='shareos']==['\$(cat $R/etc/shareos/camera/api.pw)'] and len('\$(cat $R/etc/shareos/camera/api.pw)')==32\""
check "API account: root only (0600), curl reads it from a file" "[ \"\$(stat -c %a $R/etc/shareos/camera/api.pw)\" = 600 ] && [ \"\$(stat -c %a $R/etc/shareos/camera/api.netrc)\" = 600 ] && grep -qx \"machine 127.0.0.1 login shareos password \$(cat $R/etc/shareos/camera/api.pw)\" $R/etc/shareos/camera/api.netrc"
check "MediaMTX: RTMP, SRT, MoQ, metrics and pprof off" "conf \"not d['rtmp'] and not d['srt'] and not d['moq'] and not d['metrics'] and not d['pprof']\""
check "MediaMTX: without HTTPS no encryption" "conf \"'webrtcEncryption' not in d\""
for f in "$R"/etc/shareos/camera/*.pw; do
	grep -qF "$(cat "$f")" "$F/log" && { echo "FAIL  password $(basename "$f") on a command line"; failed=$((failed+1)); }
done
check "no password on a command line" "true"

echo '{"items":[{"name":"front-door","available":true,"ready":true,"readerCount":2}]}' > "$F/api.json"
check "status: camera live with two viewers" "run status | js \"d['cameras'][0]['ready'] and d['cameras'][0]['viewers']==2\""
check "access: viewer account and addresses" "run access | js \"d['user']=='viewer' and len(d['password'])==24 and d['cameras']['front-door']['whep']=='http://box:8889/front-door/whep' and d['cameras']['front-door']['sub']=='front-door_sub' and d['playback']=='http://box:9996'\""
check "access: the same viewer password as in the configuration" "pw=\$(run access | python3 -c 'import json,sys;print(json.load(sys.stdin)[\"password\"])') && conf \"[u for u in d['authInternalUsers'] if u['user']=='viewer'][0]['pass']=='\$pw'\""

printf 'x' > "$R/etc/ssl/shareos/server.crt"; printf 'y' > "$R/etc/ssl/shareos/server.key"
check "HTTPS: the box's certificate for WebRTC, HLS and playback" "run restart >/dev/null && conf \"d['webrtcEncryption'] and d['hlsEncryption'] and d['playbackEncryption'] and d['webrtcServerCert'].endswith('/tls.crt')\" && [ \"\$(stat -c %a $R/tmp/shareos-camera/tls.key)\" = 600 ]"
check "HTTPS: addresses with https" "run access | js \"d['tls'] and d['cameras']['front-door']['whep'].startswith('https://box:8889/')\""

check "program chosen: go2rtc instead" "runj '{\"backend\":\"go2rtc\"}' set | js \"d['backend']=='go2rtc' and d['running'] and not d['record_supported']\""
check "go2rtc: memory limit, its own configuration" "grep -q 'GOMEMLIMIT=32MiB' $R/proc/99994242/cmdline && grep -q -- '-config ' $R/proc/99994242/cmdline"
check "go2rtc: no module that runs programs" "conf \"not set(d['app']['modules']) & {'exec','ffmpeg','echo','expr'}\""
check "go2rtc: no config editor, restart or exit" "conf \"not set(d['api']['allow_paths']) & {'/api/config','/api/restart','/api/exit',''}\""
check "go2rtc: no /api/streams (it adds, deletes and forwards streams)" "conf \"'/api/streams' not in d['api']['allow_paths'] and not [p for p in d['api']['allow_paths'] if p.startswith('/api/streams')]\""
check "go2rtc: password for the API and RTSP, HTTPS port 1985, plain port only local" "conf \"d['api']['password']==d['rtsp']['password'] and len(d['api']['password'])==24 and d['api']['tls_listen']==':1985' and d['api']['listen']=='127.0.0.1:1984'\""
check "go2rtc: both streams of the camera" "conf \"d['streams']['front-door']==['rtsp://cam%40home:p%3Aw%2F1@192.168.1.60:554/stream1'] and 'front-door_sub' in d['streams']\""
check "go2rtc: whether a camera is live is unknown (null)" "run status | js \"d['cameras'][0]['ready'] is None and d['cameras'][0]['viewers'] is None\" && ! grep -q 'curl.*/api/streams' $F/log"
check "go2rtc: addresses for WebRTC and MSE" "run access | js \"d['cameras']['front-door']['webrtc']=='https://box:1985/api/webrtc?src=front-door' and d['cameras']['front-door']['mse']=='wss://box:1985/api/ws?src=front-door' and not d['cameras']['front-door']['recorded'] and 'playback' not in d\""
# Xiaomi cameras (go2rtc only)
X='xiaomi://192.168.1.61?did=100000001&model=chuangmi.camera.026c02&region=de'
xa() { printf '%s\n%s' "$1" "${2:-}" > "$F/xiaomi.answer"; }
xtok="V1:tok+en/x=="
check "Xiaomi: camera before the sign-in is kept, but has no stream" "runj '{\"name\":\"Baby\",\"url\":\"'\"\$X\"'\",\"sub_url\":\"'\"\$X\"'&subtype=sd\",\"mac\":\"02:00:00:AA:BB:0C\"}' cam-set | js \"d['id']=='baby' and d['cameras'][1]['missing']=='account' and d['xiaomi'] is None\" && conf \"'baby' not in d['streams'] and 'xiaomi' not in d['app']['modules']\""
check "Xiaomi: list without an account refused" "run xiaomi-list de | js \"d.get('error_kind')=='cam-xiaomi-sign-in-first'\""
check "web apps: the CGI passes every field the box takes" "python3 - $TOP/src/shareos-core <<'PY'
import re,sys
rpc=open(sys.argv[1]+'/parts/rpc/camera.uc').read(); cgi=open(sys.argv[1]+'/www-apps/_shareos/cgi/camera').read()
def l(t,r): return re.findall(r'\w+', re.search(r+r'\[(.*?)\]', t).group(1))
sys.exit(any(l(rpc,'const '+c+' = ')!=l(cgi,r'\b'+o+': ') for c,o in (('CAM_SET','set'),('CAM_FIELDS','cam_set'),('CAM_XIAOMI','xiaomi_login'))))
PY"
check "Xiaomi: says before the sign-in that it needs the internet and an account" "runj '{\"username\":\"me\",\"password\":\"pw\"}' xiaomi-login | js \"d.get('error_kind')=='cam-xiaomi-cloud'\" && [ ! -e $R/run/shareos-camera-xiaomi/pid ]"
check "Xiaomi: password without a user name refused" "runj '{\"password\":\"x\"}' xiaomi-login | js \"d.get('error_kind')=='cam-xiaomi-login-input'\""
xa 500 'wrong password'
check "Xiaomi: refused sign-in tells the reason, nothing runs or stays" "runj '{\"username\":\"me@home.org\",\"password\":\"p&w=1\",\"cloud\":true}' xiaomi-login | js \"d['state']=='error' and d.get('error_kind')=='cam-xiaomi-refused' and d['error_args']['detail']=='wrong password'\" && [ ! -e $R/run/shareos-camera-xiaomi/pid ] && [ ! -e $R/run/shareos-camera-xiaomi/go2rtc ] && [ ! -e $R/etc/shareos/camera/xiaomi.json ]"
check "Xiaomi: user name and password encoded in a file, not on a command line" "[ \"\$(cat $F/body)\" = 'username=me%40home.org&password=p%26w%3D1' ] && ! grep -q 'p%26w\|p&w' $F/log && [ ! -e $R/run/shareos-camera-xiaomi/body ]"
check "Xiaomi: the helper opens no port, only its Xiaomi page on a socket" "grep -q 'listen: \"\"' $F/helper.yaml && grep -q 'modules: \[ api, xiaomi \]' $F/helper.yaml && grep -q 'allow_paths: \[ /api/xiaomi \]' $F/helper.yaml"
xa 401 '{"captcha":"iVBORw0K"}'
check "Xiaomi: a picture code is asked for, the helper waits" "runj '{\"username\":\"me\",\"password\":\"pw\",\"cloud\":true}' xiaomi-login | js \"d['state']=='captcha' and d['captcha']=='iVBORw0K'\" && [ -e $R/run/shareos-camera-xiaomi/pid ]"
xa 401 '{"verify_email":"m***@home.org"}'
check "Xiaomi: then a code by e-mail" "runj '{\"captcha\":\"abcd\"}' xiaomi-login | js \"d['state']=='verify' and d['verify']=='m***@home.org'\" && [ \"\$(cat $F/body)\" = captcha=abcd ]"
xa 200
check "Xiaomi: signed in, the helper ends" "runj '{\"verify\":\"123456\"}' xiaomi-login | js \"d['state']=='signed-in' and d['account']=='8150001'\" && [ ! -e $R/run/shareos-camera-xiaomi/pid ] && [ ! -e $R/run/shareos-camera-xiaomi/go2rtc ]"
xa 401 '{"error":"other"}'
check "Xiaomi: an unknown answer is an error, not a question for a code" "runj '{\"username\":\"me\",\"password\":\"pw\",\"cloud\":true}' xiaomi-login | js \"d['state']=='error' and d['account']=='8150001'\""
xa 500
check "Xiaomi: a refusal without words is an error of its own, no sentence ends in a colon" "runj '{\"username\":\"me\",\"password\":\"pw\",\"cloud\":true}' xiaomi-login | js \"d['state']=='error' and d.get('error_kind')=='cam-xiaomi-failed'\""
check "Xiaomi: the error is kept as a kind, so it is said in the language of the day it is read" "run xiaomi-state | js \"d['state']=='error' and d.get('error_kind')=='cam-xiaomi-failed'\" && grep -q '\"error_kind\": *\"cam-xiaomi-failed\"' $R/run/shareos-camera-xiaomi/state.json"
check "Xiaomi: the token root only (0600), never in an answer or on a command line" "[ \"\$(stat -c %a $R/etc/shareos/camera/xiaomi.json)\" = 600 ] && ! run status | grep -qF \"\$xtok\" && ! run xiaomi-state | grep -qF \"\$xtok\" && ! grep -qF \"\$xtok\" $F/log"
check "Xiaomi: the running service has both streams now" "conf \"d['streams']['baby']==['xiaomi://8150001:de@192.168.1.61?did=100000001&model=chuangmi.camera.026c02'] and d['streams']['baby_sub'][0].endswith('&subtype=sd') and d['xiaomi']=={'8150001':'\$xtok'} and 'xiaomi' in d['app']['modules']\" && run status | js \"d['cameras'][1]['missing'] is None and d['cameras'][0]['missing'] is None\""
check "Xiaomi: viewers do not reach go2rtc's Xiaomi page" "conf \"not [p for p in d['api']['allow_paths'] if 'xiaomi' in p]\""
check "Xiaomi: the camera's hardware address is set while the service runs" "grep -qx 'arp -s 192.168.1.61 02:00:00:aa:bb:0c' $F/log && run stop-all >/dev/null && grep -qx 'arp -d 192.168.1.61' $F/log && run boot >/dev/null"
rm -rf "$R/proc/99994242"; : > "$F/log"
check "Xiaomi: the program ended by itself, a start first takes the old hardware address away" "run boot >/dev/null && [ \"\$(grep '^arp' $F/log | tr '\n' ';')\" = 'arp -d 192.168.1.61;arp -s 192.168.1.61 02:00:00:aa:bb:0c;' ]"
xa 200 '{"sources":[{"name":"Baby","info":"ip: 192.168.1.61, mac: 02:00:00:AA:BB:0C","url":"xiaomi://8150001:de@192.168.1.61?did=100000001&model=chuangmi.camera.026c02"},{"name":"Away","info":"ip: , mac: 02:00:00:00:00:01","url":"xiaomi://8150001:de@?did=1&model=chuangmi.camera.026c02"}]}'
check "Xiaomi: list with addresses that can be saved, without the account" "run xiaomi-list de | js \"d['state']=='list' and d['cameras']==[{'name':'Baby','url':'\$X','mac':'02:00:00:aa:bb:0c'}]\""
xa 404 'no sources'
check "Xiaomi: a region without cameras is an empty list" "run xiaomi-list us | js \"d['state']=='list' and d['cameras']==[]\""
check "Xiaomi: unknown region refused" "run xiaomi-list 'de&x=1' | js \"d.get('error_kind')=='cam-xiaomi-region'\""
check "Xiaomi: addresses outside the pattern refused" "for u in 'xiaomi://192.168.1.61?did=1' 'xiaomi://cam.lan?did=1&model=a.b.c&region=de' \"\$X&x=1\" 'xiaomi://1:de@192.168.1.61?did=1&model=a.b.c&region=de'; do runj '{\"name\":\"x\",\"url\":\"'\"\$u\"'\"}' cam-set | js \"d.get('error_kind') in ('cam-url-invalid','cam-account-in-url')\" || exit 1; done"
check "Xiaomi: wrong hardware address refused" "runj '{\"id\":\"baby\",\"mac\":\"x; reboot\"}' cam-set | js \"d.get('error_kind')=='cam-mac-invalid'\""
printf '#!/bin/sh\necho "$*" > "$FAKE/self"\n' > "$F/self"; chmod 755 "$F/self"
check "Xiaomi: bg comes back at once, the job file is root only" "SHAREOS_CAMERA_SELF=$F/self run xiaomi-list de bg | js \"d['state']=='running'\" && [ \"\$(stat -c %a $R/run/shareos-camera-xiaomi/job)\" = 600 ]"
check "Xiaomi: no second request meanwhile" "run xiaomi-list de | js \"d.get('error_kind')=='cam-xiaomi-busy'\""
check "Xiaomi: no sign-out while a request runs" "run xiaomi-logout | js \"d.get('error_kind')=='cam-xiaomi-busy'\" && [ -e $R/etc/shareos/camera/xiaomi.json ]"
xa 404 'no sources'
check "Xiaomi: the job leaves its result, not its input" "run xiaomi-job list; run xiaomi-state | js \"d['state']=='list' and d['region']=='de'\" && [ ! -e $R/run/shareos-camera-xiaomi/job ]"
check "MediaMTX chosen: the Xiaomi camera is left out and says why" "runj '{\"backend\":\"mediamtx\"}' set | js \"d['cameras'][1]['missing']=='program'\" && conf \"'baby' not in d['paths'] and 'front-door' in d['paths']\""
check "Xiaomi: a job without its input ends with an error" "run xiaomi-job list; run xiaomi-state | js \"d['state']=='error' and d.get('error_kind')=='cam-xiaomi-failed'\""
check "MediaMTX chosen: no address for the Xiaomi camera" "run access | js \"list(d['cameras'])==['front-door']\""
check "MediaMTX chosen: a new Xiaomi camera is refused" "runj '{\"name\":\"y\",\"url\":\"'\"\$X\"'\"}' cam-set | js \"d.get('error_kind')=='cam-xiaomi-needs-go2rtc'\""
runj '{"backend":"go2rtc"}' set >/dev/null
check "Xiaomi: signed out, the token and the streams are gone" "run xiaomi-logout | js \"d['account'] is None and d['state']=='idle'\" && [ ! -e $R/etc/shareos/camera/xiaomi.json ] && conf \"'baby' not in d['streams'] and d['xiaomi']=={}\""
run cam-remove baby >/dev/null
check "chosen program removed: nothing runs" "rm $R/opt/shareos/bin/go2rtc && run stop-all >/dev/null && run boot | js \"d.get('started') is False\""
check "back to automatic: MediaMTX" "runj '{\"backend\":\"auto\"}' set | js \"d['backend']=='mediamtx' and d['chosen'] is None\""

check "new viewer password" "old=\$(run access | python3 -c 'import json,sys;print(json.load(sys.stdin)[\"password\"])'); run viewer-reset >/dev/null; [ \"\$(run access | python3 -c 'import json,sys;print(json.load(sys.stdin)[\"password\"])')\" != \"\$old\" ]"

# size limit: 1 GB; three old segments of 400 MB, the newest is not touched
D=$R/mnt/data/Cameras/front-door
mkdir -p "$D"
for i in 1 2 3 4; do
	f="$D/2026-12-0${i}_10-00-00-000000_+0100.mp4"; truncate -s 400M "$f"; touch -d "2026-12-0$i 10:00" "$f"
done
truncate -s 900M "$D/holiday.mp4"
check "size limit: the oldest go until 1 GB is left" "run prune | js \"d['removed']==2\" && [ ! -e $D/2026-12-01_10-00-00-000000_+0100.mp4 ] && [ ! -e $D/2026-12-02_10-00-00-000000_+0100.mp4 ] && [ -e $D/2026-12-03_10-00-00-000000_+0100.mp4 ]"
check "size limit: the newest segment and other files stay" "[ -e $D/2026-12-04_10-00-00-000000_+0100.mp4 ] && [ -e $D/holiday.mp4 ]"

check "switched off: stopped" "runj '{\"enabled\":false}' set | js \"not d['running']\""

echo
echo "$pass passed, $failed failed"
[ "$failed" = 0 ]

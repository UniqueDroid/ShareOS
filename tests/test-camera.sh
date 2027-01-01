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
mkdir -p "$R/etc/config" "$R/proc/sys/kernel" "$R/tmp" "$R/opt/shareos/bin" "$R/mnt/data/Videos" "$R/etc/ssl/shareos" "$F"
cp "$TOP/src/shareos-core/etc/config/camera" "$R/etc/config/camera"
: > "$R/etc/config/shareos"; : > "$R/etc/config/storage"
echo box > "$R/proc/sys/kernel/hostname"
echo "/dev/md127 /mnt/data ext4 rw 0 0" > "$R/proc/mounts"

# fake tools: start-stop-daemon makes a process 4242 with the command line
cat > "$F/start-stop-daemon" <<'S'
#!/bin/sh
echo "start-stop-daemon $*" >> "$FAKE/log"
while [ $# -gt 0 ]; do case "$1" in -p) pidf=$2; shift ;; --) shift; break ;; esac; shift; done
echo 4242 > "$pidf"; mkdir -p "$SHAREOS_ROOT/proc/4242"; printf '%s' "$2" > "$SHAREOS_ROOT/proc/4242/cmdline"
S
cat > "$F/kill" <<'S'
#!/bin/sh
echo "kill $*" >> "$FAKE/log"; rm -rf "$SHAREOS_ROOT/proc/4242"
S
cat > "$F/curl" <<'S'
#!/bin/sh
for a; do u=$a; done
echo "curl $u" >> "$FAKE/log"
if [ -d "$SHAREOS_ROOT/proc/4242" ] && [ ! -f "$FAKE/dead" ]; then cat "$FAKE/api.json" 2>/dev/null || printf '{}'; printf '\n200'; else printf '\n000'; fi
S
for t in adduser addgroup chown shareos-cron sleep; do printf '#!/bin/sh\necho "%s $*" >> "$FAKE/log"\n' "$t" > "$F/$t"; done
chmod 755 "$F"/*

export SHAREOS_ROOT=$R FAKE=$F SHAREOS_CAMERA_PATH="$F:/usr/bin:/bin"
run() { "$UCODE" -L "${BIN:+$BIN/../lib/ucode}" "$P" "$@"; }
runj() { local c=$1; shift; printf '%s' "$c" | run "$@"; }
js() { python3 -c "import json,sys; d=json.load(sys.stdin); sys.exit(0 if ($1) else 1)"; }
conf() { python3 -c "import json,sys; d=json.load(open('$R/tmp/shareos-camera/config.yml')); sys.exit(0 if ($1) else 1)"; }
log() { cat "$F/log" 2>/dev/null; }
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; failed=$((failed+1)); fi; }

check "without a program: nothing installed" "run status | js \"not d['installed']['mediamtx'] and not d['installed']['go2rtc'] and d['backend'] is None\""
check "without a program: switching on is refused" "runj '{\"enabled\":true}' set | js \"'no camera program' in d.get('error','')\""

check "camera: added with an id from its name" "runj '{\"name\":\"Front door\",\"url\":\"rtsp://192.168.1.60:554/stream1\",\"sub_url\":\"rtsp://192.168.1.60:554/stream2\",\"user\":\"cam@home\",\"password\":\"p:w/1\",\"record\":true}' cam-set | js \"d['id']=='front-door' and d['cameras'][0]['password'] and d['cameras'][0]['record']\""
check "camera password: root only (0600), folder 0700" "[ \"\$(stat -c %a $R/etc/shareos/camera/front-door.pw)\" = 600 ] && [ \"\$(stat -c %a $R/etc/shareos/camera)\" = 700 ]"
check "same name again: its own id" "runj '{\"name\":\"Front door\",\"url\":\"rtsp://192.168.1.61/live\"}' cam-set | js \"d['id']=='front-door-2'\""
check "account inside the address: refused" "runj '{\"name\":\"x\",\"url\":\"rtsp://a:b@192.168.1.62/live\"}' cam-set | js \"'user and password' in d.get('error','')\""
check "other scheme: refused" "runj '{\"name\":\"x\",\"url\":\"exec:rm -rf /\"}' cam-set | js \"'invalid address' in d.get('error','')\""
check "address with a line break: refused" "runj '{\"name\":\"x\",\"url\":\"rtsp://192.168.1.62/a\\nb\"}' cam-set | js \"'invalid address' in d.get('error','')\""
check "unknown camera: refused" "runj '{\"id\":\"nope\",\"name\":\"x\"}' cam-set | js \"'unknown camera' in d.get('error','')\""
check "camera removed" "run cam-remove front-door-2 | js \"len(d['cameras'])==1\""

check "folder outside a share: refused" "runj '{\"folder\":\"/etc\"}' set | js \"'inside a share' in d.get('error','')\""
check "folder in .shareos: refused" "runj '{\"folder\":\"/mnt/data/.shareos/x\"}' set | js \"'inside a share' in d.get('error','')\""
check "folder on a volume that is not mounted: refused" "runj '{\"folder\":\"/mnt/usb1/Cameras\"}' set | js \"'not mounted' in d.get('error','')\""
check "an existing folder of a share: refused, never taken over" "runj '{\"folder\":\"/mnt/data/Videos\"}' set | js \"'new folder' in d.get('error','')\" && ! grep -qs 'chown.*Videos' $F/log"
ln -s /etc "$R/mnt/data/link"
check "folder behind a link: refused" "runj '{\"folder\":\"/mnt/data/link/cams\"}' set | js \"'link' in d.get('error','')\""
check "folder that is a link: refused" "runj '{\"folder\":\"/mnt/data/link\"}' set | js \"'link' in d.get('error','')\""
check "keep_days out of range: refused" "runj '{\"keep_days\":0}' set | js \"'keep_days' in d.get('error','')\""

touch "$R/opt/shareos/bin/mediamtx" "$R/opt/shareos/bin/go2rtc"
# a state folder another account made first (here a link) is not used
rm -rf "$R/tmp/shareos-camera"; mkdir -p "$R/planted"; ln -s "$R/planted" "$R/tmp/shareos-camera"
: > "$F/log"
check "both installed, none chosen: MediaMTX starts" "runj '{\"enabled\":true,\"folder\":\"/mnt/data/Cameras\",\"keep_days\":14,\"keep_gb\":1}' set | js \"d['backend']=='mediamtx' and d['running'] and d['record_supported'] and d['folder_ok']\""
check "state folder put there first as a link: replaced by one of its own" "[ ! -L $R/tmp/shareos-camera ] && [ -f $R/tmp/shareos-camera/config.yml ] && [ -z \"\$(ls -A $R/planted)\" ]"
check "recordings folder: created and marked by the box, then handed to camera" "[ -f $R/mnt/data/Cameras/.shareos-camera ] && grep -q 'chown -h camera:camera $R/mnt/data/Cameras' $F/log"
check "recordings folder: its own folder can be chosen again" "runj '{\"folder\":\"/mnt/data/Cameras\"}' set | js \"d['folder_ok'] and not d.get('error')\""
check "started as the user camera with a memory limit" "log | grep -q 'start-stop-daemon -S -b -m -p .* -c camera ' && grep -q 'GOMEMLIMIT=40MiB' $R/proc/4242/cmdline"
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
check "go2rtc: memory limit, its own configuration" "grep -q 'GOMEMLIMIT=32MiB' $R/proc/4242/cmdline && grep -q -- '-config ' $R/proc/4242/cmdline"
check "go2rtc: no module that runs programs" "conf \"not set(d['app']['modules']) & {'exec','ffmpeg','echo','expr'}\""
check "go2rtc: no config editor, restart or exit" "conf \"not set(d['api']['allow_paths']) & {'/api/config','/api/restart','/api/exit',''}\""
check "go2rtc: no /api/streams (it adds, deletes and forwards streams)" "conf \"'/api/streams' not in d['api']['allow_paths'] and not [p for p in d['api']['allow_paths'] if p.startswith('/api/streams')]\""
check "go2rtc: password for the API and RTSP, HTTPS port 1985, plain port only local" "conf \"d['api']['password']==d['rtsp']['password'] and len(d['api']['password'])==24 and d['api']['tls_listen']==':1985' and d['api']['listen']=='127.0.0.1:1984'\""
check "go2rtc: both streams of the camera" "conf \"d['streams']['front-door']==['rtsp://cam%40home:p%3Aw%2F1@192.168.1.60:554/stream1'] and 'front-door_sub' in d['streams']\""
check "go2rtc: whether a camera is live is unknown (null)" "run status | js \"d['cameras'][0]['ready'] is None and d['cameras'][0]['viewers'] is None\" && ! grep -q 'curl.*/api/streams' $F/log"
check "go2rtc: addresses for WebRTC and MSE" "run access | js \"d['cameras']['front-door']['webrtc']=='https://box:1985/api/webrtc?src=front-door' and d['cameras']['front-door']['mse']=='wss://box:1985/api/ws?src=front-door' and not d['cameras']['front-door']['recorded'] and 'playback' not in d\""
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

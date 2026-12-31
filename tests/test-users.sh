#!/bin/bash
#
# Tests accounts (shareos-users), shares (shareos-shares) and the rpcd methods
# shareos.accounts / shareos.shares / shareos.me with the built ARM userland
# (qemu-user) in a chroot. Services (ksmbd, nfsd) are not started – they need
# the box kernel; their configuration files are checked instead.
#
#   sudo tests/test-users.sh [output/dns320l]
#
# own UTS name space: start scripts of the box set the host name, which
# would otherwise change the host name of the build machine
[ -n "${SHAREOS_TEST_UTS:-}" ] || exec unshare --uts env SHAREOS_TEST_UTS=1 "$0" "$@"
set -u
OUT=${1:-output/dns320l}
TOP=$(cd "$(dirname "$0")/.." && pwd)
case "$OUT" in /*) ;; *) OUT="$TOP/$OUT" ;; esac
SQFS="$OUT/images/rootfs.squashfs"
UNSQ="$OUT/host/bin/unsquashfs"
QEMU=$(command -v qemu-arm-static) || { echo "install qemu-user-static"; exit 1; }
[ -f "$SQFS" ] || { echo "no $SQFS"; exit 1; }

T=$(mktemp -d /tmp/shareos-users-test.XXXX)
R=$T/root
cleanup() {
	chroot "$R" /bin/sh -c '/etc/init.d/S13rpcd stop; /etc/init.d/S12ubus stop' >/dev/null 2>&1
	for m in $(grep " $R/" /proc/mounts | awk '{print $2}' | sort -r); do umount -l "$m" 2>/dev/null; done
	if grep -q " $R/" /proc/mounts; then echo "still mounted below $R – not removed" >&2; else rm -rf "$T"; fi
}
trap cleanup EXIT

if [ ! -e /proc/sys/fs/binfmt_misc/qemu-arm ]; then
	[ -e /proc/sys/fs/binfmt_misc/register ] || mount -t binfmt_misc binfmt_misc /proc/sys/fs/binfmt_misc
	echo ":qemu-arm:M::\x7fELF\x01\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x28\x00:\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff:$QEMU:F" \
		> /proc/sys/fs/binfmt_misc/register
fi

"$UNSQ" -q -d "$R" "$SQFS" >/dev/null
mount -t proc proc "$R/proc"
mount -t sysfs sysfs "$R/sys"
mount --bind /dev "$R/dev"
mount -t tmpfs tmpfs "$R/tmp"
mkdir -p "$R/var/run/ubus" "$R/var/log" "$R/mnt/daten"
# a "volume" for shares and home folders
mount -t tmpfs tmpfs "$R/mnt/daten"

run() { chroot "$R" /bin/sh -c "$*" 2>&1; }
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; failed=$((failed+1)); fi; }
rpc() { run "ubus call $1 $2 '$3'"; }
js() { python3 -c "import json,sys; d=json.load(sys.stdin); sys.exit(0 if ($1) else 1)"; }

run "uci set storage.daten=volume; uci set storage.daten.uuid=0; uci commit storage"
run "uci set shares.global.smb=0; uci set shares.global.nfs=0; uci commit shares"

# --- shareos-users ------------------------------------------------------------
o=$(run "shareos-users group-add familie --desc=Familie")
check "group added" "run 'uci get accounts.familie' | grep -qx group && grep -q '^familie:x:1[0-9][0-9][0-9]:' $R/etc/group"
o=$(run "echo geheim-1 | shareos-users add jan admin --fullname=Jan --groups=familie --home=daten")
check "admin added" "grep -q '^jan:x:1[0-9][0-9][0-9]:100:Jan:/mnt/daten/home/jan:/bin/sh\$' $R/etc/passwd"
o=$(run "echo anna1234 | shareos-users add anna user --groups=familie --quota=5000")
check "user added without SSH shell" "grep -q '^anna:.*:/bin/false\$' $R/etc/passwd"
o=$(run "echo tvtvtv-1 | shareos-users add tv share")
check "share-only user added" "run 'uci get accounts.tv.role' | grep -qx share"
o=$(run "echo short | shareos-users add bob share")
check "short password rejected" "echo \"\$o\" | grep -q 'user-password-short' && ! grep -q '^bob:' $R/etc/passwd"
o=$(run "echo geheim-1 | shareos-users add root share")
check "reserved name rejected" "echo \"\$o\" | grep -q reserved"
o=$(run "echo geheim-1 | shareos-users add Bad share")
check "invalid name rejected" "echo \"\$o\" | grep -q 'account-name-invalid'"
check "group members written" "grep -qE '^familie:x:[0-9]+:(jan,anna|anna,jan)\$' $R/etc/group"
check "home folder created, private" "[ -d $R/mnt/daten/home/jan ] && [ \"\$(stat -c %a $R/mnt/daten/home/jan)\" = 700 ]"
check "web login for the admin" "run 'uci get rpcd.acc_jan.read' | grep -qx '\*'"
check "web login for the user (own area)" "run 'uci get rpcd.acc_anna.read' | grep -qx shareos-user"
check "no web login for share-only" "! run 'uci -q get rpcd.acc_tv' | grep -q login"
check "Linux password set (sha512)" "grep -q '^anna:\\\$6\\\$' $R/etc/shadow"
check "SMB password set" "grep -q '^anna:' $R/etc/ksmbd/ksmbdpwd.db"
o=$(run "shareos-users set anna --web=0")
check "web access can be withdrawn" "! run 'uci -q get rpcd.acc_anna' | grep -q login"
run "shareos-users set anna --web=1" >/dev/null

# --- rpcd: login, bind, me, accounts ----------------------------------------
run '/etc/init.d/S12ubus start && /etc/init.d/S13rpcd start' >/dev/null
i=0; until run "ubus list shareos.me" >/dev/null 2>&1 || [ $i -ge 30 ]; do sleep 0.5; i=$((i + 1)); done
L=$(rpc session login '{"username":"anna","password":"anna1234"}')
SID=$(echo "$L" | python3 -c 'import json,sys; print(json.load(sys.stdin)["ubus_rpc_session"])' 2>/dev/null)
check "user can log in" "[ -n \"\$SID\" ]"
# the web interface checks a stored session on reload and ends it on logout
check "user may check and end the own session" "echo '$L' | js \"sorted(d['acls']['ubus']['session'])==['access','destroy']\""
check "user session is valid (reload)" "rpc session access '{\"ubus_rpc_session\":\"$SID\",\"scope\":\"ubus\",\"object\":\"session\",\"function\":\"access\"}' | js \"d['access']\""
check "user has only the own-area ACL" "echo '$L' | js \"'shareos.me' in d['acls']['ubus'] and 'shareos.system' not in d['acls']['ubus']\""
check "share-only user cannot log in" "! rpc session login '{\"username\":\"tv\",\"password\":\"tvtvtv-1\"}' | grep -q ubus_rpc_session"
check "bind with a wrong password fails" "rpc shareos.me bind '{\"username\":\"anna\",\"password\":\"nope\",\"ubus_rpc_session\":\"$SID\"}' | grep -q 'login failed'"
B=$(rpc shareos.me bind "{\"username\":\"anna\",\"password\":\"anna1234\",\"ubus_rpc_session\":\"$SID\"}")
check "bind returns the own account" "echo '$B' | js \"d['name']=='anna' and d['role']=='user' and d['quota']==5000\""
check "me: session is linked" "rpc shareos.me get '{\"ubus_rpc_session\":\"$SID\"}' | js \"d['name']=='anna'\""
check "me: other sessions are not" "rpc shareos.me get '{\"ubus_rpc_session\":\"0123456789abcdef0123456789abcdef\"}' | grep -q 'not bound'"
check "me: password change needs the old one" "rpc shareos.me passwd '{\"old\":\"x\",\"password\":\"neu12345\",\"ubus_rpc_session\":\"$SID\"}' | grep -q wrong"
check "me: password changed" "rpc shareos.me passwd '{\"old\":\"anna1234\",\"password\":\"neu12345\",\"ubus_rpc_session\":\"$SID\"}' | js \"d['ok']\" && rpc session login '{\"username\":\"anna\",\"password\":\"neu12345\"}' | grep -q ubus_rpc_session"
A=$(rpc shareos.accounts list '{}')
check "accounts list" "echo '$A' | js \"[u['name'] for u in d['users']]==['anna','jan','tv'] and d['groups'][0]['members']==['anna','jan'] or d['groups'][0]['members']==['jan','anna']\""
check "rpc: add with an invalid role rejected" "rpc shareos.accounts add '{\"name\":\"max\",\"role\":\"boss\",\"password\":\"geheim-1\"}' | grep -q 'invalid role'"
check "rpc: add" "rpc shareos.accounts add '{\"name\":\"max\",\"role\":\"share\",\"password\":\"geheim-1\",\"groups\":[\"familie\"]}' | js \"any(u['name']=='max' for u in d['users'])\""
check "rpc: unknown group rejected" "rpc shareos.accounts set '{\"name\":\"max\",\"groups\":[\"nope\"]}' | grep -q '\"error_kind\": *\"group-unknown\"'"

# --- shares -------------------------------------------------------------------
S1=$(rpc shareos.shares set '{"name":"fotos","volume":"daten","path":"Fotos","comment":"Familienfotos","smb":true,"rw":["jan"],"ro":["@familie"]}')
check "share created" "echo '$S1' | js \"d['shares'][0]['name']=='fotos' and d['shares'][0]['mounted']\""
check "share description: a line break or a bracket is refused (#194)" "rpc shareos.shares set '{\"name\":\"fotos\",\"volume\":\"daten\",\"path\":\"Fotos\",\"comment\":\"x\\nguest ok = yes\",\"smb\":true,\"rw\":[\"jan\"]}' | grep -q 'invalid description' && rpc shareos.shares set '{\"name\":\"fotos\",\"volume\":\"daten\",\"path\":\"Fotos\",\"comment\":\"a [b\",\"smb\":true,\"rw\":[\"jan\"]}' | grep -q 'invalid description'"
aclwait() { local i=0; until run "getfacl -p $1 2>/dev/null" | grep -q "$2" || [ $i -ge 40 ]; do sleep 0.25; i=$((i + 1)); done; }
aclwait /mnt/daten/Fotos 'group:familie:r-x'
check "share folder created (owner root)" "[ \"\$(stat -c '%U' $R/mnt/daten/Fotos)\" = root ] && [ -d $R/mnt/daten/Fotos ]"
check "share folder: rights as ACL (jan rwx, @familie r-x, others nothing)" "run 'getfacl -p /mnt/daten/Fotos' | grep -qx 'user:jan:rwx' && run 'getfacl -p /mnt/daten/Fotos' | grep -qx 'group:familie:r-x' && run 'getfacl -p /mnt/daten/Fotos' | grep -qx 'other::---' && run 'getfacl -p /mnt/daten/Fotos' | grep -qx 'group::---' && run 'getfacl -p /mnt/daten/Fotos' | grep -qx 'default:user:jan:rwx'"
check "ksmbd share section" "grep -q '^\[fotos\]' $R/etc/ksmbd/ksmbd.conf && grep -q 'path = /mnt/daten/Fotos' $R/etc/ksmbd/ksmbd.conf"
check "ksmbd access lists" "grep -q 'valid users = jan @familie' $R/etc/ksmbd/ksmbd.conf && grep -q 'write list = jan' $R/etc/ksmbd/ksmbd.conf && grep -q 'read list = @familie' $R/etc/ksmbd/ksmbd.conf"
# personal folders over SMB: ksmbd has no [homes]/%H – one section per account (#183)
KC=$R/etc/ksmbd/ksmbd.conf
check "ksmbd: the personal folder is a section of its own, for its account only" "grep -A8 '^\[jan\]' $KC | grep -q 'path = /mnt/daten/home/jan' && grep -A8 '^\[jan\]' $KC | grep -q 'valid users = jan\$' && grep -A8 '^\[jan\]' $KC | grep -q 'browseable = no'"
check "ksmbd: no [homes], no %H" "! grep -q '^\[homes\]' $KC && ! grep -q '%H' $KC"
check "ksmbd: no section for accounts without a personal folder" "! grep -q '^\[anna\]' $KC && ! grep -q '^\[tv\]' $KC"
check "share: the name of an account with a personal folder is refused" "rpc shareos.shares set '{\"name\":\"jan\",\"volume\":\"daten\"}' | grep -q 'account with a personal folder' && [ \"\$(grep -c '^\[jan\]' $KC)\" = 1 ]"
# … but a share of that name that is already there is opened instead (and keeps working)
run "uci set shares.jan=share; uci set shares.jan.volume=daten; uci set shares.jan.path=home/jan; uci set shares.jan.smb=1; uci add_list shares.jan.rw=jan; uci commit shares; shareos-shares apply" >/dev/null
check "ksmbd: an existing share with the name of an account wins" "[ \"\$(grep -c '^\[jan\]' $KC)\" = 1 ] && grep -A12 '^\[jan\]' $KC | grep -q 'write list = jan'"
check "ksmbd: a share on a personal folder keeps new files private" "grep -A12 '^\[jan\]' $KC | grep -q 'create mask = 0600' && grep -A12 '^\[jan\]' $KC | grep -q 'directory mask = 0700'"
run "uci delete shares.jan; uci commit shares; shareos-shares apply" >/dev/null
check "ksmbd: without that share the personal folder is back" "grep -A8 '^\[jan\]' $KC | grep -q 'comment = personal folder'"
check "share: the folder for personal folders cannot be shared" "rpc shareos.shares set '{\"name\":\"alle\",\"volume\":\"daten\",\"path\":\"home\"}' | grep -q 'holds the personal folders'"
check "share: nor a folder in it that is no account's" "rpc shareos.shares set '{\"name\":\"alle\",\"volume\":\"daten\",\"path\":\"home/ghost\"}' | grep -q 'holds the personal folders' && [ ! -e $R/mnt/daten/home/ghost ]"
check "share: nor the apps area" "rpc shareos.shares set '{\"name\":\"alle\",\"volume\":\"daten\",\"path\":\".shareos/userdata\"}' | grep -q 'belongs to the apps'"
check "share: a folder that only starts with home is fine" "rpc shareos.shares set '{\"name\":\"hw\",\"volume\":\"daten\",\"path\":\"homework\",\"smb\":true,\"rw\":[\"jan\"]}' | js \"any(x['name']=='hw' for x in d['shares'])\""
rpc shareos.shares del '{"name":"hw"}' >/dev/null
check "SMB 3 by default (no max protocol)" "! grep -q 'server max protocol' $R/etc/ksmbd/ksmbd.conf"
G=$(rpc shareos.shares global '{"smb_compat":true}')
check "compatibility mode: at most SMB 2.1" "echo '$G' | js \"d['smb_compat']\" && grep -q 'server max protocol = SMB2_10' $R/etc/ksmbd/ksmbd.conf"
G=$(rpc shareos.shares global '{"smb_compat":false}')
check "compatibility mode off again" "echo '$G' | js \"not d['smb_compat']\" && ! grep -q 'server max protocol' $R/etc/ksmbd/ksmbd.conf"
G=$(rpc shareos.shares global '{"smb":false,"netbios":true}')
check "NetBIOS option is kept" "echo '$G' | js \"d['netbios'] and not d['smb_enabled']\" && grep -q \"option netbios '1'\" $R/etc/config/shares"
G=$(rpc shareos.shares global '{"smb":true,"netbios":false}')
check "NetBIOS option off again" "echo '$G' | js \"not d['netbios']\""
check "unknown user in a share rejected" "rpc shareos.shares set '{\"name\":\"x\",\"volume\":\"daten\",\"rw\":[\"ghost\"]}' | grep -q 'unknown user'"
check "path escaping the volume rejected" "rpc shareos.shares set '{\"name\":\"x\",\"volume\":\"daten\",\"path\":\"../etc\"}' | grep -q 'invalid folder'"
S2=$(rpc shareos.shares set '{"name":"medien","volume":"daten","smb":true,"guest":true,"nfs":true,"nfs_rw":false,"nfs_hosts":["10.0.0.0/24"]}')
check "guest share" "grep -A8 '^\[medien\]' $R/etc/ksmbd/ksmbd.conf | grep -q 'guest ok = yes'"
check "NFS export" "grep -q '^/mnt/daten/medien 10.0.0.0/24(ro,sync,no_subtree_check,all_squash,anonuid=65534,anongid=100)' $R/etc/exports"
# a share on a personal folder: nobody never gets in there (0700) – exported as its owner (#178)
JUID=$(grep '^jan:' $R/etc/passwd | cut -d: -f3)
rpc shareos.shares set '{"name":"janhome","volume":"daten","path":"home/jan","smb":false,"nfs":true,"nfs_rw":true,"nfs_hosts":["10.0.0.0/24"]}' >/dev/null
check "NFS export of a personal folder acts as its owner" "grep -q '^/mnt/daten/home/jan 10.0.0.0/24(rw,sync,no_subtree_check,all_squash,anonuid='$JUID',anongid=100)' $R/etc/exports && [ \"\$(stat -c %a $R/mnt/daten/home/jan)\" = 700 ]"
rpc shareos.shares set '{"name":"janhome","volume":"daten","path":"home/jan/Musik","smb":false,"nfs":true,"nfs_rw":false,"nfs_hosts":["10.0.0.0/24"]}' >/dev/null
check "… also of a folder in it" "grep -q '^/mnt/daten/home/jan/Musik 10.0.0.0/24(ro,sync,no_subtree_check,all_squash,anonuid='$JUID',anongid=100)' $R/etc/exports"
check "a folder made for a share in a personal folder is the account's, private" "[ \"\$(stat -c '%u %a' $R/mnt/daten/home/jan/Musik)\" = \"$JUID 700\" ]"
# "New folder" while the share is made: root's folder, the account could not write
mkdir -p $R/mnt/daten/home/jan/Neu; chown 0:0 $R/mnt/daten/home/jan/Neu; chmod 775 $R/mnt/daten/home/jan/Neu
run "uci set shares.janhome.path=home/jan/Neu; uci commit shares; shareos-shares apply" >/dev/null
check "a folder of root's in a personal folder becomes the account's with the share" "[ \"\$(stat -c '%u %a' $R/mnt/daten/home/jan/Neu)\" = \"$JUID 700\" ] && run 'su -s /bin/sh jan -c \"touch /mnt/daten/home/jan/Neu/a\"' && [ -f $R/mnt/daten/home/jan/Neu/a ]"
mkdir -p $R/mnt/daten/fremd; chown 0:0 $R/mnt/daten/fremd; chmod 755 $R/mnt/daten/fremd; ln -s /mnt/daten/fremd $R/mnt/daten/home/jan/link
run "uci set shares.janhome.path=home/jan/link; uci commit shares; shareos-shares apply" >/dev/null
check "… but not through a link to somewhere else" "[ \"\$(stat -c '%u %g %a' $R/mnt/daten/fremd)\" = '0 0 755' ]"
rm -f $R/mnt/daten/home/jan/link
rm -rf $R/mnt/daten/fremd
# (such a share can no longer be made in the interface; one from an older version)
run "uci set shares.janhome.path=home/nobody; uci commit shares; shareos-shares apply" >/dev/null
check "a share from an older version on a folder under home that is no account's: the folder is not made" "[ ! -e $R/mnt/daten/home/nobody ]"
check "a folder under home that is no account's stays with nobody" "grep -q '^/mnt/daten/home/nobody 10.0.0.0/24(ro,sync,no_subtree_check,all_squash,anonuid=65534,anongid=100)' $R/etc/exports"
rpc shareos.shares del '{"name":"janhome"}' >/dev/null
# accounts and personal folders
rpc shareos.shares set '{"name":"paul","volume":"daten","smb":true,"rw":["jan"]}' >/dev/null
o=$(run "echo paulpaul-1 | shareos-users add paul user --home=daten")
check "users: no personal folder for an account that has the name of a share" "echo \"\$o\" | grep -q 'user-name-is-share.*name=paul' && ! grep -q '^paul:' $R/etc/passwd"
rpc shareos.shares del '{"name":"paul"}' >/dev/null
mkdir -p $R/mnt/daten/home/eva
o=$(run "echo evaeva-12 | shareos-users add eva user --home=daten")
check "users: a folder of that name that belongs to someone else is not taken over" "echo \"\$o\" | grep -q 'user-home-taken.*name=eva.*volume=daten.*owner=root' && ! grep -q '^eva:' $R/etc/passwd && [ \"\$(stat -c %u $R/mnt/daten/home/eva)\" = 0 ]"
rmdir $R/mnt/daten/home/eva
T1=$(run "echo tomtom-12 | shareos-users add tom share >/dev/null 2>&1; id -u tom; mkdir -p /etc/shareos/desktop; echo {} > /etc/shareos/desktop/tom.json; shareos-users del tom >/dev/null 2>&1")
T2=$(run "echo timtim-12 | shareos-users add tim share >/dev/null 2>&1; id -u tim; shareos-users del tim >/dev/null 2>&1")
check "account deleted: its desktop layout goes, too" "[ -d $R/etc/shareos/desktop ] && [ ! -e $R/etc/shareos/desktop/tom.json ]"
check "users: the id of a deleted account is not given out again" "[ -n \"$T1\" ] && [ \"$T2\" -gt \"$T1\" ]"
run "shareos-users set jan --home=" >/dev/null
check "users: without a personal folder there is no section and no home directory" "! grep -q '^\[jan\]' $KC && grep -q '^jan:[^:]*:[^:]*:[^:]*:[^:]*:/:' $R/etc/passwd && [ -d $R/mnt/daten/home/jan ]"
run "shareos-users set jan --home=daten" >/dev/null
check "users: … and it is back with the folder" "grep -q '^\[jan\]' $KC && grep -q '^jan:.*:/mnt/daten/home/jan:' $R/etc/passwd"
check "user sees own shares" "rpc shareos.me get '{\"ubus_rpc_session\":\"$SID\"}' | js \"sorted((s['name'],s['access']) for s in d['shares'])==[('fotos','ro'),('medien','ro')]\""
check "share removed, folder kept" "rpc shareos.shares del '{\"name\":\"medien\"}' | js \"[s['name'] for s in d['shares']]==['fotos']\" && [ -d $R/mnt/daten/medien ] && ! grep -q medien $R/etc/exports"

# --- vault shares (#88): locked by default, unlocked for some minutes ----------
check "vault: guests or NFS refused" "rpc shareos.shares set '{\"name\":\"tresor\",\"volume\":\"daten\",\"smb\":true,\"guest\":true,\"rw\":[\"jan\"],\"vault\":true}' | grep -q 'without guests and NFS' && rpc shareos.shares set '{\"name\":\"tresor\",\"volume\":\"daten\",\"smb\":true,\"nfs\":true,\"nfs_hosts\":[\"10.0.0.1\"],\"rw\":[\"jan\"],\"vault\":true}' | grep -q 'without guests and NFS'"
V1=$(rpc shareos.shares set '{"name":"tresor","volume":"daten","smb":true,"rw":["jan"],"ro":["anna"],"vault":true,"vault_ttl":30}')
aclwait /mnt/daten/tresor 'user::rwx'; sleep 1
vacl() { run 'getfacl -p /mnt/daten/tresor'; }
check "vault: created locked (not exported, only root in the folder)" "echo '$V1' | js \"[(s['vault'],s['vault_ttl'],s['vault_open']) for s in d['shares'] if s['name']=='tresor']==[(True,30,[])]\" && ! grep -q '^\[tresor\]' $R/etc/ksmbd/ksmbd.conf && ! vacl | grep -q '^user:jan:' && ! vacl | grep -q '^user:anna:' && vacl | grep -qx 'other::---'"
check "vault: inside the share's rights stay (default ACL)" "vacl | grep -qx 'default:user:jan:rwx'"
check "vault: cron locks what runs out" "grep -q 'shareos-shares vault-expire' $R/etc/crontabs/root"
check "vault: shown to anna, locked" "rpc shareos.me get '{\"ubus_rpc_session\":\"$SID\"}' | js \"[(s['vault'],s['vault_until'],s['access']) for s in d['shares'] if s['name']=='tresor']==[(True,0,'ro')]\""
# what a user reaches over the network (for servers beside SMB: shareos-ftp)
check "access: a locked vault is not among what anna reaches" "! run 'shareos-shares access anna' | grep -q '^tresor '"
check "access: an unknown account is an error" "run 'shareos-shares access ghost' | grep -q 'user-unknown.*name=ghost'"
# FTP per share: on its own (without SMB), off for a share over SMB, and a
# share saved before the switch existed follows SMB
rpc shareos.shares set '{"name":"ftpnur","volume":"daten","smb":false,"ftp":true,"rw":["jan"]}' >/dev/null
rpc shareos.shares set '{"name":"smbnur","volume":"daten","smb":true,"ftp":false,"rw":["jan"]}' >/dev/null
check "FTP per share: an FTP-only share is reached over FTP, not shared over SMB" "run 'shareos-shares access jan' | grep -q '^ftpnur rw ' && ! grep -q '^\[ftpnur\]' $R/etc/ksmbd/ksmbd.conf"
check "FTP per share: a share with FTP off is not reached over FTP" "! run 'shareos-shares access jan' | grep -q '^smbnur '"
run "uci delete shares.smbnur.ftp; uci commit shares" >/dev/null
check "FTP per share: a share saved before the switch follows SMB (list and access)" "run 'shareos-shares access jan' | grep -q '^smbnur rw ' && rpc shareos.shares list '{}' | js \"[x['ftp'] for x in d['shares'] if x['name']=='smbnur']==[True]\""
# Time Machine (#291): in ksmbd.conf for that share only; needs SMB
check "Time Machine: off for a share that does not ask for it" "! grep -q 'time machine' $R/etc/ksmbd/ksmbd.conf"
rpc shareos.shares set '{"name":"tmziel","volume":"daten","smb":true,"timemachine":true,"rw":["jan"]}' >/dev/null
check "Time Machine: written for its share" "[ \$(grep -c 'time machine = yes' $R/etc/ksmbd/ksmbd.conf) = 1 ] && sed -n '/^\[tmziel\]/,/^\[/p' $R/etc/ksmbd/ksmbd.conf | grep -q 'time machine = yes'"
check "Time Machine: ksmbd-tools of the firmware knows the option" "grep -q 'time machine' $R/usr/libexec/ksmbd.tools"
rpc shareos.shares set '{"name":"tmziel","volume":"daten","smb":true,"rw":["jan"]}' >/dev/null
check "Time Machine: kept when a caller does not know the switch" "rpc shareos.shares list '{}' | js \"[x['timemachine'] for x in d['shares'] if x['name']=='tmziel']==[True]\""
check "Time Machine: refused without SMB" "rpc shareos.shares set '{\"name\":\"tmziel\",\"volume\":\"daten\",\"smb\":false,\"timemachine\":true}' | grep -q 'shared over SMB'"
# ShareOS Lite: the detected board counts, the system image names the DNS-320L
run 'mkdir -p /tmp/sys; [ ! -f /tmp/sys/board.env ] || cp /tmp/sys/board.env /tmp/sys/board.keep; echo "BOARD_ID=\"dns323\"" > /tmp/sys/board.env; shareos-shares apply' >/dev/null
check "Time Machine: not on the DNS-323 (its start system has another kernel)" "rpc shareos.shares list '{}' | js \"d['tm_supported']==False\" && rpc shareos.shares set '{\"name\":\"tmziel\",\"volume\":\"daten\",\"smb\":true,\"timemachine\":true}' | grep -q 'cannot be a Time Machine target' && ! grep -q 'time machine = yes' $R/etc/ksmbd/ksmbd.conf"
check "DNS-323: SMB limited to 4 MB in flight per connection (#307)" "[ \$(sed -n '/^\[global\]/,/^\[[^g]/p' $R/etc/ksmbd/ksmbd.conf | grep -cE '^	smb2 max (read = 262144|write = 262144|trans = 262144|credits = 64)$') = 4 ]"
run 'rm -f /tmp/sys/board.env; [ ! -f /tmp/sys/board.keep ] || mv /tmp/sys/board.keep /tmp/sys/board.env; shareos-shares apply' >/dev/null
run 'cp /tmp/sys/board.env /tmp/sys/board.keep 2>/dev/null; printf "BOARD_ID=\"dns320a\"\nBOARD_RAM_SMALL=\"1\"\n" > /tmp/sys/board.env; shareos-shares apply' >/dev/null
check "128 MB RAM: SMB limited to 16 MB in flight per connection (#307)" "[ \$(grep -cE '^	smb2 max (read = 1048576|write = 1048576|trans = 1048576|credits = 256)$' $R/etc/ksmbd/ksmbd.conf) = 4 ]"
run 'rm -f /tmp/sys/board.env; [ ! -f /tmp/sys/board.keep ] || mv /tmp/sys/board.keep /tmp/sys/board.env; shareos-shares apply' >/dev/null
check "other boxes: no such limit" "! grep -q 'smb2 max' $R/etc/ksmbd/ksmbd.conf"
check "Time Machine: there on the other boxes" "rpc shareos.shares list '{}' | js \"d['tm_supported']==True\" && grep -q 'time machine = yes' $R/etc/ksmbd/ksmbd.conf"
rpc shareos.shares del '{"name":"tmziel"}' >/dev/null
rpc shareos.shares del '{"name":"ftpnur"}' >/dev/null; rpc shareos.shares del '{"name":"smbnur"}' >/dev/null
check "vault: wrong password refused" "rpc shareos.me vault_unlock '{\"ubus_rpc_session\":\"$SID\",\"share\":\"tresor\",\"password\":\"falsch\"}' | grep -q 'wrong password' && ! grep -q '^\[tresor\]' $R/etc/ksmbd/ksmbd.conf"
check "vault: a share that is no vault cannot be unlocked" "rpc shareos.me vault_unlock '{\"ubus_rpc_session\":\"$SID\",\"share\":\"fotos\",\"password\":\"neu12345\"}' | grep -q '\"error_kind\": *\"share-not-vault\"'"
U1=$(rpc shareos.me vault_unlock "{\"ubus_rpc_session\":\"$SID\",\"share\":\"tresor\",\"minutes\":10,\"password\":\"neu12345\"}")
check "vault: unlocked for anna for 10 minutes" "echo '$U1' | js \"d['ok'] and 590<=d['until']-__import__('time').time()<=610 and [s['vault_until'] for s in d['shares'] if s['name']=='tresor']==[d['until']]\""
check "vault: exported for anna only" "grep -A12 '^\[tresor\]' $R/etc/ksmbd/ksmbd.conf | grep -q 'valid users = anna ' && grep -A12 '^\[tresor\]' $R/etc/ksmbd/ksmbd.conf | grep -q 'guest ok = no'"
check "access: unlocked, anna reaches the vault with her rights – jan, who did not unlock it, does not" "run 'shareos-shares access anna' | grep -qx 'tresor ro /mnt/daten/tresor' && ! run 'shareos-shares access jan' | grep -q '^tresor '"
check "vault: folder open for anna (read only), not for jan" "vacl | grep -qx 'user:anna:r-x' && ! vacl | grep -q '^user:jan:'"
check "vault: admin list shows who unlocked it" "rpc shareos.shares list '{}' | js \"[[o['user'] for o in s['vault_open']] for s in d['shares'] if s['name']=='tresor']==[['anna']]\""
check "vault: admin locks it now" "rpc shareos.shares vault_lock '{\"name\":\"tresor\"}' | js \"[s['vault_open'] for s in d['shares'] if s['name']=='tresor']==[[]]\" && ! grep -q '^\[tresor\]' $R/etc/ksmbd/ksmbd.conf && ! vacl | grep -q '^user:anna:'"
check "access: locked by the admin, gone again" "! run 'shareos-shares access anna' | grep -q '^tresor '"
rpc shareos.me vault_unlock "{\"ubus_rpc_session\":\"$SID\",\"share\":\"tresor\",\"minutes\":5,\"password\":\"neu12345\"}" >/dev/null
check "vault: anna locks it herself" "rpc shareos.me vault_lock '{\"ubus_rpc_session\":\"$SID\",\"share\":\"tresor\"}' | js \"[s['vault_until'] for s in d['shares'] if s['name']=='tresor']==[0]\" && ! grep -q '^\[tresor\]' $R/etc/ksmbd/ksmbd.conf"
rpc shareos.me vault_unlock "{\"ubus_rpc_session\":\"$SID\",\"share\":\"tresor\",\"minutes\":5,\"password\":\"neu12345\"}" >/dev/null
echo "anna $(( $(date +%s) - 5 ))" > $R/tmp/shareos-vault/tresor
run 'shareos-shares vault-expire' >/dev/null
check "vault: the time ran out – locked again by cron" "[ ! -e $R/tmp/shareos-vault/tresor ] && ! grep -q '^\[tresor\]' $R/etc/ksmbd/ksmbd.conf && ! vacl | grep -q '^user:anna:'"
check "vault: invalid time refused" "rpc shareos.me vault_unlock '{\"ubus_rpc_session\":\"$SID\",\"share\":\"tresor\",\"minutes\":999,\"password\":\"neu12345\"}' | grep -q '\"error_kind\": *\"vault-time-invalid\"'"
check "vault: tool refuses users without rights" "run 'shareos-shares vault-unlock tresor tv 5' | grep -q 'share-no-access'"
run 'shareos-shares apply' >/dev/null; sleep 1
check "vault: apply keeps it locked" "! vacl | grep -q '^user:[a-z]' && vacl | grep -qx 'default:user:jan:rwx'"
for i in 1 2 3 4 5; do rpc shareos.me vault_unlock "{\"ubus_rpc_session\":\"$SID\",\"share\":\"tresor\",\"password\":\"x$i\"}" >/dev/null; done
check "vault: five wrong passwords block unlocking for 10 minutes" "rpc shareos.me vault_unlock '{\"ubus_rpc_session\":\"$SID\",\"share\":\"tresor\",\"password\":\"neu12345\"}' | grep -q 'too many'"
rm -f $R/tmp/shareos-vault-fails.anna
V2=$(rpc shareos.shares set '{"name":"tresor","volume":"daten","smb":true,"rw":["jan"],"ro":["anna"],"vault":false}')
aclwait /mnt/daten/tresor 'user:jan:rwx'
check "vault switched off: normal share with its full ACL again, no cron entry" "grep -q '^\[tresor\]' $R/etc/ksmbd/ksmbd.conf && vacl | grep -qx 'user:jan:rwx' && vacl | grep -qx 'user:anna:r-x' && ! grep -q 'vault-expire' $R/etc/crontabs/root"
rpc shareos.shares del '{"name":"tresor"}' >/dev/null

# --- file browser, own look ---------------------------------------------------
o=$(run "echo lisa1234 | shareos-users add lisa user --home=daten --files=1")
L2=$(rpc session login '{"username":"lisa","password":"lisa1234"}')
SL=$(echo "$L2" | python3 -c 'import json,sys; print(json.load(sys.stdin)["ubus_rpc_session"])' 2>/dev/null)
rpc shareos.me bind "{\"username\":\"lisa\",\"password\":\"lisa1234\",\"ubus_rpc_session\":\"$SL\"}" >/dev/null
fs() { rpc shareos.files "$1" "{\"ubus_rpc_session\":\"$SL\"${2:+,$2}}"; }
check "files: users get the file browser in their ACL" "echo '$L2' | js \"'shareos.files' in d['acls']['ubus'] and 'ticket' in d['acls']['ubus']['shareos.files']\""
check "files: allowed user sees the flag" "rpc shareos.me get '{\"ubus_rpc_session\":\"$SL\"}' | js \"d['files'] and d['ui']=={'theme':None,'accent':None,'style':None}\""
check "files: the box has what a background job measures with (nice, du -sk --)" "run 'nice du -sk -- /etc | awk \"{ s += \\\$1 } END { print s + 0 }\"' | grep -Eq '^[1-9][0-9]*\$'"
check "files: users may stop their background jobs (an unknown one is refused)" "fs job_cancel '\"id\":\"0123456789abcdef\"' | grep -q 'unknown job'"
check "files: user without the right is refused" "rpc shareos.files roots '{\"ubus_rpc_session\":\"$SID\"}' | grep -q 'not allowed'"
check "files: user without shares: the personal folder only" "fs roots '' | js \"d['roots']==[{'name':'home','home':True,'ro':False}]\""
check "files: user cannot pick a volume" "fs list '\"root\":\"daten\",\"path\":\"\"' | grep -q 'unknown folder'"
check "files: mkdir as the user" "fs mkdir '\"root\":\"home\",\"path\":\"\",\"name\":\"Docs\"' | js \"d['ok']\" && [ \"\$(run 'stat -c %U /mnt/daten/home/lisa/Docs')\" = lisa ]"
check "files: .. is rejected" "fs list '\"root\":\"home\",\"path\":\"../jan\"' | grep -q 'invalid path'"
check "files: bad names rejected" "fs mkdir '\"root\":\"home\",\"path\":\"\",\"name\":\"a/b\"' | grep -q 'invalid name'"
ln -s /mnt/daten/home/jan "$R/mnt/daten/home/lisa/esc"
check "files: symlink out of the folder is not followed" "fs list '\"root\":\"home\",\"path\":\"esc\"' | grep -q 'not found'"
rm -f "$R/mnt/daten/home/lisa/esc"
TK=$(fs ticket '"root":"home","path":"Docs","name":"a b.txt","mode":"put"' | python3 -c 'import json,sys; print(json.load(sys.stdin)["url"].split("t=")[1])')
printf 'hallo welt\n' > "$R/tmp/up.txt"
o=$(run "QUERY_STRING=t=$TK REQUEST_METHOD=POST CONTENT_LENGTH=11 /www/cgi-bin/files < /tmp/up.txt")
check "files: upload through the CGI" "echo \"\$o\" | grep -q 'Status: 200' && [ \"\$(cat '$R/mnt/daten/home/lisa/Docs/a b.txt')\" = 'hallo welt' ] && [ \"\$(run 'stat -c %U \"/mnt/daten/home/lisa/Docs/a b.txt\"')\" = lisa ]"
o=$(run "QUERY_STRING=t=$TK REQUEST_METHOD=POST CONTENT_LENGTH=11 /www/cgi-bin/files < /tmp/up.txt")
check "files: a ticket works only once" "echo \"\$o\" | grep -q 'Status: 403'"
check "files: existing file needs overwrite" "fs ticket '\"root\":\"home\",\"path\":\"Docs\",\"name\":\"a b.txt\",\"mode\":\"put\"' | grep -q 'already exists'"
TK=$(fs ticket '"root":"home","path":"Docs","name":"a b.txt","mode":"get"' | python3 -c 'import json,sys; print(json.load(sys.stdin)["url"].split("t=")[1])')
o=$(run "QUERY_STRING=t=$TK REQUEST_METHOD=GET /www/cgi-bin/files")
check "files: download through the CGI" "echo \"\$o\" | grep -q 'Content-Length: 11' && echo \"\$o\" | grep -q \"filename\*=UTF-8''a%20b.txt\" && echo \"\$o\" | grep -q '^hallo welt'"
check "files: list shows the file" "fs list '\"root\":\"home\",\"path\":\"Docs\"' | js \"[(e['name'],e['type'],e['size']) for e in d['entries']]==[('a b.txt','file',11)]\""
check "files: rename" "fs rename '\"root\":\"home\",\"path\":\"Docs\",\"name\":\"a b.txt\",\"to\":\"c.txt\"' | js \"d['ok']\" && [ -f $R/mnt/daten/home/lisa/Docs/c.txt ]"
check "files: copy" "fs move '\"root\":\"home\",\"path\":\"Docs\",\"names\":[\"c.txt\"],\"dest\":\"\",\"copy\":true' | js \"d['ok']\" && [ -f $R/mnt/daten/home/lisa/c.txt ] && [ -f $R/mnt/daten/home/lisa/Docs/c.txt ]"
check "files: folder cannot go into itself" "fs move '\"root\":\"home\",\"path\":\"\",\"names\":[\"Docs\"],\"dest\":\"Docs\"' | grep -q 'into itself'"
# --- trash (on by default): delete moves into <root>/.shareos-trash ---------------
check "files: delete goes into the trash (hidden in the list)" "fs delete '\"root\":\"home\",\"path\":\"\",\"names\":[\"c.txt\",\"Docs\"]' | js \"d['ok'] and d['trash']\" && [ -z \"\$(ls $R/mnt/daten/home/lisa)\" ] && fs list '\"root\":\"home\",\"path\":\"\",\"hidden\":true' | js \"'.shareos-trash' not in [e['name'] for e in d['entries']]\" && [ \"\$(run 'stat -c %U /mnt/daten/home/lisa/.shareos-trash')\" = lisa ]"
TL=$(fs trash_list '"root":"home"')
check "trash: both entries with name, folder and account" "echo '$TL' | js \"d['enabled'] and d['days']==30 and sorted(x['name'] for x in d['items'])==['Docs','c.txt'] and all(x['path']=='' and x['user']=='lisa' for x in d['items']) and [x['size'] for x in d['items'] if x['name']=='c.txt']==[11]\""
ID1=$(echo "$TL" | python3 -c 'import json,sys; print([x["id"] for x in json.load(sys.stdin)["items"] if x["name"]=="Docs"][0])')
ID2=$(echo "$TL" | python3 -c 'import json,sys; print([x["id"] for x in json.load(sys.stdin)["items"] if x["name"]=="c.txt"][0])')
printf 'neu\n' > $R/mnt/daten/home/lisa/c.txt; run 'chown lisa /mnt/daten/home/lisa/c.txt'
check "trash: restore puts it back; a taken name gets (2)" "fs trash_restore '\"root\":\"home\",\"ids\":[\"$ID1\",\"$ID2\"]' | js \"sorted(x['name'] for x in d['restored'])==['Docs','c (2).txt']\" && [ -f $R/mnt/daten/home/lisa/Docs/c.txt ] && [ \"\$(cat $R/mnt/daten/home/lisa/c\ \(2\).txt)\" = 'hallo welt' ] && fs trash_list '\"root\":\"home\"' | js \"d['items']==[]\""
check "trash: permanent delete skips it" "fs delete '\"root\":\"home\",\"path\":\"\",\"names\":[\"c.txt\"],\"permanent\":true' | js \"d['ok'] and not d.get('trash')\" && [ ! -e $R/mnt/daten/home/lisa/c.txt ] && fs trash_list '\"root\":\"home\"' | js \"d['items']==[]\""
fs delete '"root":"home","path":"","names":["c (2).txt","Docs"]' >/dev/null
check "trash: empty one entry, then all" "I=\$(fs trash_list '\"root\":\"home\"' | python3 -c 'import json,sys; print(json.load(sys.stdin)[\"items\"][0][\"id\"])') && fs trash_empty \"\\\"root\\\":\\\"home\\\",\\\"ids\\\":[\\\"\$I\\\"]\" | js \"d['removed']==1\" && fs trash_empty '\"root\":\"home\"' | js \"d['removed']==1\" && [ -z \"\$(ls -A $R/mnt/daten/home/lisa/.shareos-trash)\" ]"
check "trash: invalid ids refused" "fs trash_restore '\"root\":\"home\",\"ids\":[\"../x\"]' | grep -q 'nothing selected' && fs trash_empty '\"root\":\"home\",\"ids\":[\"../../etc\"]' | grep -q 'invalid entry'"
# an entry older than the configured days goes when the trash is used next
run 'su -s /bin/sh lisa -c "echo alt > /mnt/daten/home/lisa/.shareos-trash/1000-aaaaaaaa"'
printf '{"name":"alt.txt","path":"","time":1000,"user":"lisa","type":"file","size":4}' > $R/mnt/daten/home/lisa/.shareos-trash/1000-aaaaaaaa.json
check "trash: entries older than 30 days are purged" "fs trash_list '\"root\":\"home\"' | js \"d['items']==[]\" && [ ! -e $R/mnt/daten/home/lisa/.shareos-trash/1000-aaaaaaaa ]"
check "trash: settings only for admins" "fs trash_config '\"enabled\":false,\"days\":7' | grep -q 'not allowed'"
# --- "Share with" of the installed app: into <personal folder>/Shared ----------
st() { rpc shareos.me share_ticket "{\"ubus_rpc_session\":\"${2:-$SL}\",\"name\":\"$1\"}"; }
S1=$(st 'Foto 1.jpg')
TK=$(echo "$S1" | python3 -c 'import json,sys; print(json.load(sys.stdin)["url"].split("t=")[1])')
o=$(run "QUERY_STRING=t=$TK REQUEST_METHOD=POST CONTENT_LENGTH=11 /www/cgi-bin/files < /tmp/up.txt")
check "share: ticket into Shared, folder made for the user (0700), upload" "echo '$S1' | js \"d['name']=='Foto 1.jpg' and d['folder']=='Shared'\" && echo \"\$o\" | grep -q 'Status: 200' && [ \"\$(cat '$R/mnt/daten/home/lisa/Shared/Foto 1.jpg')\" = 'hallo welt' ] && [ \"\$(run 'stat -c %U:%a /mnt/daten/home/lisa/Shared')\" = lisa:700 ]"
check "share: a taken name gets a number, nothing is replaced" "st 'Foto 1.jpg' | js \"d['name']=='Foto 1 (2).jpg'\" && st 'notiz' | js \"d['name']=='notiz'\""
check "share: bad names rejected" "st 'a/b' | grep -q 'invalid name' && st '.profile' | grep -q 'invalid name'"
check "share: account without a personal folder is refused" "st 'x.txt' '$SID' | grep -q 'no personal folder'"
check "me: drives of the personal folder with free space" "rpc shareos.me get '{\"ubus_rpc_session\":\"$SL\"}' | js \"[v['name'] for v in d['volumes']]==['daten'] and d['volumes'][0]['avail']>0 and d['volumes'][0]['size']>=d['volumes'][0]['used']\""
# the folder is named in the language of the box; one made earlier in another language is kept
rm -rf "$R/mnt/daten/home/lisa/Shared"
run 'su -s /bin/sh lisa -c "mkdir /mnt/daten/home/lisa/Geteilt"'
check "share: a folder made earlier in another language (Geteilt) is used as it is" "st 'b.txt' | js \"d['folder']=='Geteilt'\" && [ ! -e '$R/mnt/daten/home/lisa/Shared' ]"
rm -rf "$R/mnt/daten/home/lisa/Geteilt"
run "uci set shareos.ui.lang=fr; uci commit shareos" >/dev/null
check "share: a new folder gets the name in the language of the box (fr: Partagé)" "st 'c.txt' | js \"d['folder']=='Partagé'\" && [ -d '$R/mnt/daten/home/lisa/Partagé' ]"
run "uci -q delete shareos.ui.lang; uci commit shareos" >/dev/null
rm -rf "$R/mnt/daten/home/lisa/Partagé"
LJ=$(rpc session login '{"username":"jan","password":"geheim-1"}')
SJ=$(echo "$LJ" | python3 -c 'import json,sys; print(json.load(sys.stdin)["ubus_rpc_session"])' 2>/dev/null)
rpc shareos.me bind "{\"username\":\"jan\",\"password\":\"geheim-1\",\"ubus_rpc_session\":\"$SJ\"}" >/dev/null
check "files: admins see whole volumes" "rpc shareos.files list '{\"ubus_rpc_session\":\"$SJ\",\"root\":\"daten\",\"path\":\"\"}' | js \"'home' in [e['name'] for e in d['entries']] and d['free']>0\""
check "trash: admin switches it off, then delete is direct" "rpc shareos.files trash_config '{\"ubus_rpc_session\":\"$SJ\",\"enabled\":false,\"days\":7}' | js \"d=={'enabled':False,'days':7}\" && run 'uci get shareos.files.trash' | grep -qx 0 && printf x > $R/mnt/daten/home/lisa/off.txt && fs delete '\"root\":\"home\",\"path\":\"\",\"names\":[\"off.txt\"]' | js \"d['ok'] and not d.get('trash')\" && [ ! -e $R/mnt/daten/home/lisa/off.txt ] && rpc shareos.files roots '{\"ubus_rpc_session\":\"$SL\"}' | js \"d['trash']['enabled']==False\""
check "trash: invalid settings refused, on again" "rpc shareos.files trash_config '{\"ubus_rpc_session\":\"$SJ\",\"enabled\":true,\"days\":999}' | grep -q 'invalid value' && rpc shareos.files trash_config '{\"ubus_rpc_session\":\"$SJ\",\"enabled\":true,\"days\":30}' | js \"d['enabled']\""
# --- shares in the file browser and in apps: by rights, enforced by Linux too ---
run "shareos-users set anna --files=1" >/dev/null
fa() { rpc shareos.files "$1" "{\"ubus_rpc_session\":\"$SID\"${2:+,$2}}"; }
check "shares: anna (no personal folder) sees fotos read-only" "fa roots '' | js \"d['roots']==[{'name':'fotos','home':False,'ro':True}]\""
printf 'bild\n' > $R/mnt/daten/Fotos/urlaub.txt; run 'chown jan /mnt/daten/Fotos/urlaub.txt'
run 'shareos-shares apply' >/dev/null; sleep 1
check "shares: anna lists fotos" "fa list '\"root\":\"fotos\",\"path\":\"\"' | js \"'urlaub.txt' in [e['name'] for e in d['entries']]\""
check "shares: read-only refuses mkdir, rename, delete, upload" "fa mkdir '\"root\":\"fotos\",\"path\":\"\",\"name\":\"neu\"' | grep -q 'read only' && fa rename '\"root\":\"fotos\",\"path\":\"\",\"name\":\"urlaub.txt\",\"to\":\"x.txt\"' | grep -q 'read only' && fa delete '\"root\":\"fotos\",\"path\":\"\",\"names\":[\"urlaub.txt\"]' | grep -q 'read only' && fa ticket '\"root\":\"fotos\",\"path\":\"\",\"name\":\"up.txt\",\"mode\":\"put\"' | grep -q 'read only'"
check "shares: read-only allows download" "fa ticket '\"root\":\"fotos\",\"path\":\"\",\"name\":\"urlaub.txt\",\"mode\":\"get\"' | grep -q url"
check "Linux: anna can read but not write in fotos" "run 'su -s /bin/sh anna -c \"cat /mnt/daten/Fotos/urlaub.txt\"' | grep -qx bild && ! run 'su -s /bin/sh anna -c \"touch /mnt/daten/Fotos/hack\"' >/dev/null && [ ! -e $R/mnt/daten/Fotos/hack ]"
check "Linux: lisa (no rights) cannot even list fotos" "! run 'su -s /bin/sh lisa -c \"ls /mnt/daten/Fotos\"' >/dev/null"
check "shares: lisa does not see fotos" "! fs roots '' | grep -q fotos"
rpc shareos.shares set '{"name":"fotos","volume":"daten","path":"Fotos","comment":"Familienfotos","smb":true,"rw":["jan","lisa"],"ro":["@familie"]}' >/dev/null
aclwait /mnt/daten/Fotos/urlaub.txt 'user:lisa:rw-'
check "shares: lisa with write rights sees fotos writable" "fs roots '' | js \"{'name':'fotos','home':False,'ro':False} in d['roots']\""
check "shares: lisa creates a folder, owned by her" "fs mkdir '\"root\":\"fotos\",\"path\":\"\",\"name\":\"Neu\"' | js \"d['ok']\" && [ \"\$(run 'stat -c %U /mnt/daten/Fotos/Neu')\" = lisa ]"
check "Linux: the new folder inherits the rights (anna reads, cannot write)" "run 'getfacl -p /mnt/daten/Fotos/Neu' | grep -qx 'group:familie:r-x' && run 'su -s /bin/sh anna -c \"ls /mnt/daten/Fotos/Neu\"' >/dev/null && ! run 'su -s /bin/sh anna -c \"touch /mnt/daten/Fotos/Neu/x\"' >/dev/null"
check "Linux: existing files got the new right" "run 'su -s /bin/sh lisa -c \"echo mehr >> /mnt/daten/Fotos/urlaub.txt\"' >/dev/null && grep -qx mehr $R/mnt/daten/Fotos/urlaub.txt"
# clipboard of the file browser: copy / move between roots (personal folder <-> share)
run 'su -s /bin/sh lisa -c "echo notiz > /mnt/daten/home/lisa/notiz.txt"'
check "files: copy from the personal folder into a share" "fs move '\"root\":\"home\",\"path\":\"\",\"names\":[\"notiz.txt\"],\"dest\":\"Neu\",\"dest_root\":\"fotos\",\"copy\":true' | js \"d['ok']\" && [ \"\$(cat $R/mnt/daten/Fotos/Neu/notiz.txt)\" = notiz ] && [ -f $R/mnt/daten/home/lisa/notiz.txt ] && [ \"\$(run 'stat -c %U /mnt/daten/Fotos/Neu/notiz.txt')\" = lisa ]"
check "files: same name in the target is refused" "fs move '\"root\":\"home\",\"path\":\"\",\"names\":[\"notiz.txt\"],\"dest\":\"Neu\",\"dest_root\":\"fotos\",\"copy\":true' | grep -q 'already exists'"
check "files: move from a share into the personal folder" "fs mkdir '\"root\":\"home\",\"path\":\"\",\"name\":\"Docs2\"' >/dev/null && fs move '\"root\":\"fotos\",\"path\":\"Neu\",\"names\":[\"notiz.txt\"],\"dest\":\"Docs2\",\"dest_root\":\"home\"' | js \"d['ok']\" && [ -f $R/mnt/daten/home/lisa/Docs2/notiz.txt ] && [ ! -e $R/mnt/daten/Fotos/Neu/notiz.txt ]"
check "files: unknown target root refused" "fs move '\"root\":\"home\",\"path\":\"\",\"names\":[\"notiz.txt\"],\"dest\":\"\",\"dest_root\":\"daten\"' | grep -q 'unknown folder'"
check "files: anna (read-only) cannot paste into fotos" "fa move '\"root\":\"fotos\",\"path\":\"\",\"names\":[\"urlaub.txt\"],\"dest\":\"Neu\",\"copy\":true' | grep -q 'read only'"
rpc shareos.shares set '{"name":"fotos","volume":"daten","path":"Fotos","comment":"Familienfotos","smb":true,"rw":["jan"],"ro":["@familie"]}' >/dev/null
aclwait /mnt/daten/Fotos/Neu 'group:familie:r-x'; sleep 1
check "Linux: a right taken away is gone everywhere" "! run 'getfacl -p -R /mnt/daten/Fotos' | grep -q 'user:lisa' && ! run 'su -s /bin/sh lisa -c \"ls /mnt/daten/Fotos\"' >/dev/null"
check "files: right can be withdrawn" "run 'shareos-users set lisa --files=0' >/dev/null; fs roots '' | grep -q 'not allowed'"
check "look: own theme and accent" "rpc shareos.me ui_set '{\"ubus_rpc_session\":\"$SL\",\"theme\":\"light\",\"accent\":\"green\"}' | js \"d=={'theme':'light','accent':'green','style':None}\" && rpc shareos.me get '{\"ubus_rpc_session\":\"$SL\"}' | js \"d['ui']['theme']=='light'\""
check "look: invalid accent rejected" "rpc shareos.me ui_set '{\"ubus_rpc_session\":\"$SL\",\"accent\":\"pink\"}' | grep -q 'invalid accent'"
check "look: the new accents (grey, violet, orange, teal)" "rpc shareos.me ui_set '{\"ubus_rpc_session\":\"$SL\",\"accent\":\"grey\"}' | js \"d['accent']=='grey'\" && rpc shareos.me ui_set '{\"ubus_rpc_session\":\"$SL\",\"accent\":\"violet\"}' | js \"d['accent']=='violet'\" && rpc shareos.me ui_set '{\"ubus_rpc_session\":\"$SL\",\"accent\":\"orange\"}' | js \"d['accent']=='orange'\" && rpc shareos.me ui_set '{\"ubus_rpc_session\":\"$SL\",\"accent\":\"teal\"}' | js \"d['accent']=='teal'\""
check "look: own style (glass)" "rpc shareos.me ui_set '{\"ubus_rpc_session\":\"$SL\",\"style\":\"glass\"}' | js \"d['style']=='glass'\" && rpc shareos.me get '{\"ubus_rpc_session\":\"$SL\"}' | js \"d['ui']['style']=='glass'\""
check "look: invalid style rejected" "rpc shareos.me ui_set '{\"ubus_rpc_session\":\"$SL\",\"style\":\"neon\"}' | grep -q 'invalid style'"
check "look: back to the look for everyone" "rpc shareos.me ui_set '{\"ubus_rpc_session\":\"$SL\",\"theme\":\"\",\"accent\":\"\",\"style\":\"\"}' | js \"d=={'theme':None,'accent':None,'style':None}\""
check "fav: none at first, bar on" "rpc shareos.me get '{\"ubus_rpc_session\":\"$SL\"}' | js \"d['fav']=={'apps':[],'bar':True,'text':True}\""
check "fav: own favourites (doubles dropped) and bar off" "rpc shareos.me fav_set '{\"ubus_rpc_session\":\"$SL\",\"apps\":[\"notes\",\"webpad\",\"notes\"],\"bar\":false,\"text\":false}' | js \"d=={'apps':['notes','webpad'],'bar':False,'text':False}\" && rpc shareos.me get '{\"ubus_rpc_session\":\"$SL\"}' | js \"d['fav']['apps']==['notes','webpad'] and not d['fav']['bar']\""
check "fav: a missing key stays" "rpc shareos.me fav_set '{\"ubus_rpc_session\":\"$SL\",\"bar\":true}' | js \"d=={'apps':['notes','webpad'],'bar':True,'text':False}\""
check "fav: invalid app id rejected" "rpc shareos.me fav_set '{\"ubus_rpc_session\":\"$SL\",\"apps\":[\"../x\"]}' | grep -q 'invalid app id'"
RS=fedcba9876543210fedcba9876543210; mkdir -p $R/tmp/shareos-sessions; echo root > $R/tmp/shareos-sessions/$RS
check "fav: root keeps its own (in shareos.ui)" "rpc shareos.me fav_set '{\"ubus_rpc_session\":\"$RS\",\"apps\":[\"webpad\"]}' | js \"d=={'apps':['webpad'],'bar':True,'text':True}\" && run 'uci -q get shareos.ui.fav' | grep -qx webpad && rpc shareos.me get '{\"ubus_rpc_session\":\"$SL\"}' | js \"d['fav']['apps']==['notes','webpad']\""
check "files: root gets home/root as its personal folder first (apps keep files there)" "rpc shareos.files roots '{\"ubus_rpc_session\":\"$RS\"}' | js \"d['roots'][0]=={'name':'home','home':True,'ro':False} and any(r['name']=='daten' for r in d['roots'])\" && [ \"\$(run 'stat -c %a:%U /mnt/daten/home/root')\" = 700:root ]"
rm -f $R/tmp/shareos-sessions/$RS
run "shareos-users del lisa" >/dev/null

# --- delete, Alt-F import -----------------------------------------------------
check "rpc: delete" "rpc shareos.accounts del '{\"name\":\"tv\"}' | js \"all(u['name']!='tv' for u in d['users'])\" && ! grep -q '^tv:' $R/etc/passwd $R/etc/shadow"
mkdir -p $R/etc/shareos/altf/samba
printf 'root:x:0:0:root:/root:/bin/sh\nmaria:x:1001:100:Maria,,,:/home/maria:/bin/sh\nBad.Name:x:1002:100::/:/bin/sh\n' > $R/etc/shareos/altf/passwd
printf 'maria:$1$abcdefgh$0123456789abcdefghijk.:19000:0:99999:7:::\n' > $R/etc/shareos/altf/shadow
printf 'users:x:100:\nmusik:x:1005:maria\n' > $R/etc/shareos/altf/group
printf 'maria:1001:AAD3B435B51404EEAAD3B435B51404EE:8846F7EAEE8FB117AD06BDD830B7586C:[U          ]:LCT-00000000:\n' > $R/etc/shareos/altf/samba/smbpasswd
I=$(rpc shareos.accounts import_altf '{}')
check "Alt-F: users imported, bad names skipped" "echo '$I' | js \"d['imported']==['maria'] and 'Bad.Name' in d['skipped']\""
check "Alt-F: group and membership" "grep -q '^musik:x:[0-9]*:maria\$' $R/etc/group"
check "Alt-F: Linux password hash kept" "grep -q '^maria:\\\$1\\\$abcdefgh\\\$0123456789abcdefghijk\\.:' $R/etc/shadow"
check "Alt-F: SMB hash kept" "grep -qx 'maria:iEb36u6PsRetBr3YMLdYbA==' $R/etc/ksmbd/ksmbdpwd.db"

# --- settings backup ------------------------------------------------------------
run "shareos-ca init" >/dev/null 2>&1; run "shareos-ca issue drucker 10.0.0.5" >/dev/null 2>&1
run "shareos-cert ensure" >/dev/null 2>&1
O=$(rpc shareos.backup offer '{}')
check "backup: offers certificate and CA with one issued certificate" "echo '$O' | js \"d['certificate'] and d['ca'] and d['ca_certs']==1\""
E1=$(rpc shareos.backup export '{}')
echo "$E1" | python3 -c 'import json,sys; print(json.load(sys.stdin)["content"])' > $T/plain.json
check "backup: plain JSON (v2) with accounts, shares and the app list" "python3 -c \"import json; d=json.load(open('$T/plain.json')); assert d['shareos_backup']==2 and any(l.startswith('jan:') for l in d['accounts']['passwd']) and 'fotos' in d['configs']['shares'] and isinstance(d['apps'], list)\""
check "backup: no keys in a plain backup" "! grep -q 'PRIVATE KEY' $T/plain.json"
check "backup: keys only encrypted" "rpc shareos.backup export '{\"certificate\":true}' | grep -q 'encrypted backup'"
check "backup: short password rejected" "rpc shareos.backup export '{\"password\":\"abc\"}' | grep -q '6 characters'"
E2=$(rpc shareos.backup export '{"password":"backup-pw","certificate":true,"ca":true}')
echo "$E2" | python3 -c 'import json,sys; print(json.load(sys.stdin)["content"])' > $T/enc.json
check "backup: encrypted file hides the content, date and box readable" "python3 -c \"import json; d=json.load(open('$T/enc.json')); assert d['encrypted'] and 'accounts' not in d and d['host'] and d['created'] > 0\" && ! grep -q 'jan:' $T/enc.json"   # 'jan:' = a passwd line; plain 'jan' turns up in the base64 of the ciphertext by chance
check "backup: summary names certificate, CA and the issued certificate" "echo '$E2' | js \"d['certificate'] and d['ca'] and d['ca_certs']==['drucker'] and 'familie' in d['groups']\""
cat > $T/req.py <<'PY'
import json, sys
c = open(sys.argv[1]).read()
print(json.dumps({"content": c, "password": sys.argv[2], "apply": sys.argv[3] == "1"}))
PY
python3 $T/req.py $T/enc.json nope 0 > $R/tmp/req-wrong.json
check "restore: wrong password" "run 'ubus call shareos.backup restore \"\$(cat /tmp/req-wrong.json)\"' | grep -q 'wrong password'"
python3 $T/req.py $T/enc.json backup-pw 0 > $R/tmp/req-preview.json
python3 $T/req.py $T/enc.json backup-pw 1 > $R/tmp/req-apply.json
P=$(run 'ubus call shareos.backup restore "$(cat /tmp/req-preview.json)"')
check "restore: preview of the encrypted backup" "echo '$P' | js \"d['preview'] and 'jan' in d['users'] and 'fotos' in d['shares'] and d['ca']\""
grep '^root:' $R/etc/shadow > $T/rootsh
KEY=$(md5sum < $R/etc/ssl/shareos/server.key)
# a "new" box: other root password, users, share, CA and certificate gone
run "echo root:neuneu1 | chpasswd >/dev/null 2>&1"
run "shareos-users del max" >/dev/null; run "uci delete shares.fotos; uci commit shares" >/dev/null
run "rm -rf /etc/shareos/ca; shareos-cert selfsigned" >/dev/null 2>&1
check "restore: (root password, max, the share and the CA are different now)" "! grep '^root:' $R/etc/shadow | cmp -s - $T/rootsh && ! grep -q '^max:' $R/etc/passwd && ! run 'uci -q get shares.fotos' | grep -q share && [ ! -e $R/etc/shareos/ca/ca.key ]"
A2=$(run 'ubus call shareos.backup restore "$(cat /tmp/req-apply.json)"')
check "restore: essentials taken over, recovery mode next" "echo '$A2' | js \"d['ok'] and d['recovery'] and 'root' in d['essentials']\" && grep '^root:' $R/etc/shadow | cmp -s - $T/rootsh"
check "restore: users and shares wait for the recovery mode" "! grep -q '^max:' $R/etc/passwd && ! run 'uci -q get shares.fotos' | grep -q share"
check "restore: recovery file private" "[ \"\$(stat -c %a $R/etc/shareos/recovery.json)\" = 600 ]"
S=$(rpc shareos.recovery status '{}')
check "recovery: status lists the parts" "echo '$S' | js \"d['active'] and 'max' in d['users'] and 'fotos' in d['shares'] and d['certificate'] and d['ca_certs']==['drucker']\""
A3=$(rpc shareos.recovery apply '{"users":true,"shares":true,"certificate":true,"ca":true}')
check "recovery: applied" "echo '$A3' | js \"d['ok'] and 'users' in d['done'] and 'ca' in d['done'] and 'certificate:reused' in d['done']\""
check "recovery: users back (passwd, shadow, web login)" "grep -q '^max:' $R/etc/passwd && grep -q '^max:' $R/etc/shadow && run 'uci get rpcd.acc_jan.read' | grep -qx '\*'"
check "recovery: share back" "run 'uci get shares.fotos' | grep -qx share"
check "recovery: CA with the issued certificate back" "[ -s $R/etc/shareos/ca/ca.key ] && [ -s $R/etc/shareos/ca/certs/drucker.crt ] && [ \"\$(stat -c %a $R/etc/shareos/ca/ca.key)\" = 600 ]"
check "recovery: certificate reused" "[ \"\$(md5sum < $R/etc/ssl/shareos/server.key)\" = \"$KEY\" ]"
check "recovery: finished" "[ ! -e $R/etc/shareos/recovery.json ] && rpc shareos.recovery status '{}' | js \"not d['active']\""
# second round: keep only the essentials, new certificate
run 'ubus call shareos.backup restore "$(cat /tmp/req-apply.json)"' >/dev/null
A4=$(rpc shareos.recovery apply '{"certificate":false}')
check "recovery: certificate not reused -> the box keeps its own" "echo '$A4' | js \"'certificate:kept' in d['done']\" && [ \"\$(md5sum < $R/etc/ssl/shareos/server.key)\" = \"$KEY\" ]"
run 'ubus call shareos.backup restore "$(cat /tmp/req-apply.json)"' >/dev/null
check "recovery: discard" "rpc shareos.recovery discard '{}' | js \"d['ok']\" && [ ! -e $R/etc/shareos/recovery.json ]"
# apps of the backup: installed one after the other, failures stay for the apps page
printf 'webpad\nbad\n' > $R/etc/shareos/recovery-apps
printf '#!/bin/sh\n[ "$2" = webpad ]\n' > $R/tmp/fake-apps; chmod +x $R/tmp/fake-apps
run "SHAREOS_APPS=/tmp/fake-apps shareos-restore-apps"
check "apps: installed app leaves the list, the failed one stays" "[ \"\$(cat $R/etc/shareos/recovery-apps)\" = bad ]"
check "apps: pending in the status" "rpc shareos.recovery status '{}' | js \"d['pending_apps']==['bad']\""
check "apps: dismiss" "rpc shareos.recovery apps_dismiss '{}' | js \"d['ok']\" && [ ! -e $R/etc/shareos/recovery-apps ]"

# --- claiming a new box: root locked until the USB button + first password ---
cp $R/etc/shadow $R/tmp/shadow.keep
run "echo 'root:shareos' | chpasswd -c sha512" >/dev/null
mkdir -p $R/overlay $R/run/shareos; rm -f $R/overlay/claim $R/run/shareos/claim-window
run 'uci set shareos.setup=setup; uci set shareos.setup.done=0; uci commit shareos'
run '/etc/init.d/S03claim start'
check "claim: S03claim leaves a box without the new-box mark alone (update)" "grep -q '^root:\\\$6\\\$' $R/etc/shadow"
: > $R/overlay/claim
run '/etc/init.d/S03claim start'
check "claim: new box with the factory password: root locked" "grep -q '^root:!:' $R/etc/shadow"
check "claim: state unclaimed, no button yet" "rpc shareos.setup claim_state '{}' | js \"d['unclaimed'] and not d['window']\""
check "claim: setup status says no factory password (wizard skips the step)" "rpc shareos.setup status '{}' | js \"d['default_password']==False\""
check "claim: refused without the USB or reset button" "rpc shareos.setup claim '{\"password\":\"geheim123\"}' | grep -q 'press the USB or reset button'"
touch $R/run/shareos/claim-window
check "claim: short password refused" "rpc shareos.setup claim '{\"password\":\"kurz\"}' | grep -q 'too short'"
check "claim: window open after the button" "rpc shareos.setup claim_state '{}' | js \"d['window']\""
check "claim: first password set, mark and window gone" "rpc shareos.setup claim '{\"password\":\"geheim123\"}' | js \"d['ok']\" && ! grep -q '^root:!:' $R/etc/shadow && [ ! -e $R/overlay/claim ] && [ ! -e $R/run/shareos/claim-window ]"
check "claim: second claim refused" "rpc shareos.setup claim '{\"password\":\"geheim456\"}' | grep -q 'already claimed' && rpc shareos.setup claim_state '{}' | js \"not d['unclaimed']\""
: > $R/overlay/claim; run '/etc/init.d/S03claim start'
check "claim: own password is never locked" "! grep -q '^root:!:' $R/etc/shadow"
cp $R/tmp/shadow.keep $R/etc/shadow; rm -f $R/overlay/claim

echo; echo "$pass passed, $failed failed"
[ $failed -eq 0 ]

#!/bin/sh
#
# Tests smb_announce of shareos-shares: the service file avahi announces the
# SMB server with must be readable by avahi (it runs as its own user). The
# file was written with the umask of whoever called first and never touched
# again - with 077 the box was not announced any more. Then netbios: when
# shareos-nbns is started and stopped.
#
#   tests/test-smb-announce.sh
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/avahi/services"
printf '#!/bin/sh\necho "$*" >> %s/avahi.calls\n' "$T" > "$T/bin/avahi-daemon"; chmod 755 "$T/bin/avahi-daemon"
sed -n '/^tm_shares() {/p; /^smb_announce() {/,/^}/p' "$TOP/src/shareos-core/usr/sbin/shareos-shares" > "$T/fn.sh"
F=$T/avahi/services/smb.service
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; failed=$((failed+1)); fi; }
A() { ( umask "$1"; PATH=$T/bin:$PATH; AVAHI_SMB=$F; SMBCONF=$T/ksmbd.conf; . "$T/fn.sh"; smb_announce "$2" ); }
calls() { wc -l < "$T/avahi.calls" 2>/dev/null || echo 0; }

check "the function was found" "grep -q '_smb._tcp' $T/fn.sh"
A 077 1
check "written under umask 077: readable for avahi" "[ \"\$(stat -c %a $F)\" = 644 ]"
check "avahi told to read its services again" "[ \"\$(calls)\" -eq 1 ]"
A 022 1
check "nothing to do: avahi left alone" "[ \"\$(calls)\" -eq 1 ]"
chmod 600 "$F"
A 022 1
check "a file left unreadable by an older version is repaired" "[ \"\$(stat -c %a $F)\" = 644 ] && [ \"\$(calls)\" -eq 2 ]"
check "no Time Machine share: none announced" "! grep -q _adisk $F"
printf '[global]\n\tserver string = x\n\n[backup]\n\tpath = /mnt/d/b\n\ttime machine = yes\n\n[photos]\n\tpath = /mnt/d/p\n\n[mac2]\n\tpath = /mnt/d/m\n\ttime machine = yes\n' > "$T/ksmbd.conf"
A 022 1
check "Time Machine: its shares, and only those, are announced as backup disks" "grep -q '_adisk._tcp' $F && grep -q 'dk0=adVN=backup,adVF=0x82' $F && grep -q 'dk1=adVN=mac2,adVF=0x82' $F && ! grep -q photos $F && [ \"\$(calls)\" -eq 3 ]"
check "the service file is well-formed XML" "python3 -c 'import sys,xml.dom.minidom as m; m.parse(sys.argv[1])' $F"
A 022 1
check "unchanged: avahi left alone" "[ \"\$(calls)\" -eq 3 ]"
: > "$T/ksmbd.conf"; A 022 1
check "the last one switched off: no backup disk announced any more" "! grep -q _adisk $F && [ \"\$(calls)\" -eq 4 ]"
A 022 0
check "SMB off: file removed, avahi told" "[ ! -e $F ] && [ \"\$(calls)\" -eq 5 ]"
A 022 0
check "already off: avahi left alone" "[ \"\$(calls)\" -eq 5 ]"
rmdir "$T/avahi/services"
A 022 1
check "no avahi on the box: nothing written" "[ ! -e $T/avahi/services ]"

# NetBIOS: the service runs only with the option on and SMB running
sed -n '/^netbios() {/,/^}/p' "$TOP/src/shareos-core/usr/sbin/shareos-shares" > "$T/nb.sh"
printf '#!/bin/sh\n[ -e %s/nb.runs ]\n' "$T" > "$T/bin/pidof"
printf '#!/bin/sh\necho start >> %s/nb.calls; : > %s/nb.runs\n' "$T" "$T" > "$T/bin/start-stop-daemon"
printf '#!/bin/sh\n[ -e %s/nb.runs ] || exit 1\necho stop >> %s/nb.calls; rm %s/nb.runs\n' "$T" "$T" "$T" > "$T/bin/killall"
chmod 755 "$T/bin/"*
NB() { ( PATH=$T/bin:$PATH; opt=$1; global() { echo "$opt"; }; . "$T/nb.sh"; netbios "$2" ); }
nb_calls() { tr '\n' ' ' < "$T/nb.calls"; }
: > "$T/nb.calls"
NB '' 1
check "NetBIOS: off by default" "[ -z \"\$(nb_calls)\" ]"
NB 1 1; NB 1 1
check "NetBIOS on: started once" "[ \"\$(nb_calls)\" = 'start ' ]"
NB 0 1
check "NetBIOS switched off: stopped" "[ \"\$(nb_calls)\" = 'start stop ' ]"
NB 1 1; NB 1 0
check "SMB off: NetBIOS stopped too" "[ \"\$(nb_calls)\" = 'start stop start stop ' ]"
check "NetBIOS follows wherever SMB is announced (also when a vault is unlocked)" "! grep 'smb_announce [01]' $TOP/src/shareos-core/usr/sbin/shareos-shares | grep -qv 'netbios [01]'"

echo "test-smb-announce: $pass passed, $failed failed"
[ "$failed" = 0 ]

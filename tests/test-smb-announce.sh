#!/bin/sh
#
# Tests smb_announce of shareos-shares: the service file avahi announces the
# SMB server with must be readable by avahi (it runs as its own user). The
# file was written with the umask of whoever called first and never touched
# again - with 077 the box was not announced any more.
#
#   tests/test-smb-announce.sh
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/avahi/services"
printf '#!/bin/sh\necho "$*" >> %s/avahi.calls\n' "$T" > "$T/bin/avahi-daemon"; chmod 755 "$T/bin/avahi-daemon"
sed -n '/^smb_announce() {/,/^}/p' "$TOP/src/shareos-core/usr/sbin/shareos-shares" > "$T/fn.sh"
F=$T/avahi/services/smb.service
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; failed=$((failed+1)); fi; }
A() { ( umask "$1"; PATH=$T/bin:$PATH; AVAHI_SMB=$F; . "$T/fn.sh"; smb_announce "$2" ); }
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
A 022 0
check "SMB off: file removed, avahi told" "[ ! -e $F ] && [ \"\$(calls)\" -eq 3 ]"
A 022 0
check "already off: avahi left alone" "[ \"\$(calls)\" -eq 3 ]"
rmdir "$T/avahi/services"
A 022 1
check "no avahi on the box: nothing written" "[ ! -e $T/avahi/services ]"

echo "test-smb-announce: $pass passed, $failed failed"
[ "$failed" = 0 ]

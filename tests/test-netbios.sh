#!/bin/bash
#
# Tests shareos-nbns on the build host: which NetBIOS questions get an
# answer, what is in it, and that broken packets do not end the service.
#
#   tests/test-netbios.sh [dir with ucode]   (LD_LIBRARY_PATH for its libraries)
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
BIN=${1:-}
UCODE=${BIN:+$BIN/}ucode
PORT=$((20000 + $$ % 10000))
T=$(mktemp -d); PID=
trap '[ -n "$PID" ] && kill "$PID" 2>/dev/null; rm -rf "$T"' EXIT
mkdir -p "$T/etc/config" "$T/proc/sys/kernel"
echo my-box > "$T/proc/sys/kernel/hostname"
printf "config global 'global'\n\toption workgroup 'HOME'\n" > "$T/etc/config/shares"
pass=0; failed=0
check() { if [ "$2" = "$3" ]; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1: $2"; failed=$((failed+1)); fi; }
ask() { python3 "$TOP/tests/netbios-query.py" 127.0.0.1 "$PORT" "$@" 2>&1; }

SHAREOS_ROOT=$T SHAREOS_NETBIOS_PORT=$PORT "$UCODE" -S "$TOP/src/shareos-core/usr/sbin/shareos-nbns" & PID=$!
for _ in $(seq 20); do [ "$(ask '*' 00 name)" = 'no answer' ] || break; done

check "who is there: the address on that network" "$(ask '*' 00 name)" "address 127.0.0.1"
check "its own name, server" "$(ask MY-BOX 20 name)" "address 127.0.0.1"
check "its own name, workstation" "$(ask MY-BOX 00 name)" "address 127.0.0.1"
check "its own name, a service it does not have" "$(ask MY-BOX 1b name)" "no answer"
check "another name" "$(ask OTHER 20 name)" "no answer"
check "status: names and workgroup" "$(ask '*' 00 status | paste -sd, -)" "MY-BOX<00>,MY-BOX<20>,HOME<00> group"
echo a-very-long-box-name > "$T/proc/sys/kernel/hostname"
check "a new name counts at once, cut to 15 characters" "$(ask A-VERY-LONG-BOX 20 name)" "address 127.0.0.1"

python3 - "$PORT" <<'P'
import os, socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
to = ('127.0.0.1', int(sys.argv[1]))
head = b'\0\1\1\x10\0\1' + bytes(6)
for p in (b'', b'x', bytes(49), bytes(60), b'\xff' * 500, head + b'\x20' + b'z' * 32 + b'\0\0\x20\0\1', head + b'\xc0\x0c' + bytes(40)):
    s.sendto(p, to)
for n in range(200):
    s.sendto(head + os.urandom(n), to)
P
check "broken packets: still there" "$(ask '*' 00 name)" "address 127.0.0.1"

echo "test-netbios: $pass passed, $failed failed"
[ "$failed" = 0 ]

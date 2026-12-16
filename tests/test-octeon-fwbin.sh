#!/bin/bash
#
# Tests board/dlink/octeon/mk-fwbin.py, the firmware file for the web
# interface of the DNS-1200-05: a check written apart from the generator reads
# the file the way the box's fwUpdate does (identification, offsets, the XOR
# checksums of all parts) and makes sure it never touches the boot loader or
# the microcontroller. Wrong parts are refused.
#
#   tests/test-octeon-fwbin.sh
#   DLINK_BIN=<D-Link's firmware file> tests/test-octeon-fwbin.sh
#       also checks that the check accepts one of D-Link's own files (they are
#       not part of the repository: https://ftp.dlink.ru/pub/NAS/)
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
MK="$TOP/board/dlink/octeon/mk-fwbin.py"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; failed=$((failed+1)); fi; }

# the check, as fwUpdate reads a file: prints what it found, exit 1 on an error
cat > "$T/fwcheck.py" <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
le = lambda o: int.from_bytes(d[o:o + 4], 'little')
def xor_words(b):
    s = 0
    for i in range(0, len(b) - len(b) % 4, 4):
        s ^= int.from_bytes(b[i:i + 4], 'little')
    return s
err = []
if d[0x3c:0x48] != bytes.fromhex('55aa') + b'DNS-357-U' + bytes.fromhex('aa'):
    err.append('identification')
names = ['kernel', 'ramdisk', 'system', 'bootloader', 'script']
end = 0xa4
for i, n in enumerate(names):
    off, ln, ck = le(8 * i), le(8 * i + 4), le(0x28 + 4 * i)
    if off != end:
        err.append('%s not right behind the part before' % n)
    if off + ln > len(d):
        err.append('%s beyond the end' % n)
    if xor_words(d[off:off + ln]) != ck:
        err.append('checksum of %s' % n)
    print('%s %d %d' % (n, off, ln))
    end = off + ln
up_off, up_len, up_ck = le(0x6c), le(0x70), le(0x74)
if xor_words(d[up_off:up_off + up_len]) != up_ck:
    err.append('checksum of uP')
print('up %d %d switch %d' % (up_off, up_len, d[0x78]))
print('bootver %r' % d[0x97:0xa4].split(b'\0')[0].decode())
print('upver %r' % d[0x79:0x97].split(b'\0')[0].decode())
v = d[0x52:0x6c].split(b'\0')[0].decode()
print('version %s %s' % (v.rstrip('\n'), 'newline' if v.endswith('\n') else 'no-newline'))
print('flags %s' % d[0x48:0x52].hex())
print('size %d end %d' % (len(d), max(end, up_off + up_len)))
for e in err:
    print('ERROR ' + e)
sys.exit(1 if err else 0)
PY

# parts: uImages with a real header (magic, data size, type), a squashfs whose
# length is no multiple of 4 (the rest bytes must not count)
cat > "$T/mkparts.py" <<'PY'
import struct, sys, os
def uimage(path, typ, size):
    data = os.urandom(size)
    h = bytearray(64)
    struct.pack_into('>III', h, 0, 0x27051956, 0, 0)
    struct.pack_into('>I', h, 12, len(data))
    h[28], h[29], h[30], h[31] = 5, 5, typ, 0
    open(path, 'wb').write(bytes(h) + data)
d = sys.argv[1]
uimage(d + '/k.uImage', 2, 11720672 - 64)
uimage(d + '/r.uRamdisk', 3, 1000)
uimage(d + '/big.uImage', 2, 0xe00000)
open(d + '/s.squashfs', 'wb').write(b'hsqs' + os.urandom(14110717))
open(d + '/bad.squashfs', 'wb').write(b'xxxx' + os.urandom(100))
PY
python3 "$T/mkparts.py" "$T"

mk() { python3 "$MK" --kernel "${K:-$T/k.uImage}" --ramdisk "${R:-$T/r.uRamdisk}" --system "${S:-$T/s.squashfs}" --version "${V:-0.3.0-beta.21}" --out "$T/out.bin" 2>"$T/err"; }
info() { python3 "$T/fwcheck.py" "$T/out.bin"; }

check "file made" "mk && [ -s $T/out.bin ]"
info > "$T/info"; rc=$?
check "fwUpdate's check: identification, offsets and all checksums right" "[ $rc = 0 ]"
check "kernel, ramdisk, system right behind the header" "grep -qx 'kernel 164 11720672' $T/info && grep -qx 'ramdisk 11720836 1064' $T/info && grep -qx 'system 11721900 14110721' $T/info"
check "no boot loader: length 0, version empty" "grep -q '^bootloader [0-9]* 0$' $T/info && grep -qx \"bootver ''\" $T/info"
check "no microcontroller firmware: length 0, switch 0, version empty" "grep -q '^up [0-9]* 0 switch 0$' $T/info && grep -qx \"upver ''\" $T/info"
check "no script" "grep -q '^script [0-9]* 0$' $T/info"
check "version text with a line break, flags as D-Link's" "grep -qx 'version 0.3.0-beta.21 newline' $T/info && grep -qx 'flags 00000001000101010100' $T/info"
check "the file ends with the system" "grep -qx 'size 25832621 end 25832621' $T/info"
cmp -s <(tail -c 14110721 "$T/out.bin") "$T/s.squashfs"; rc=$?
check "the system unchanged in the file" "[ $rc = 0 ]"
cmp -s <(head -c $((164 + 11720672)) "$T/out.bin" | tail -c 11720672) "$T/k.uImage"; rc=$?
check "the kernel unchanged in the file" "[ $rc = 0 ]"

cp "$T/out.bin" "$T/broken.bin"
# flip the byte: the file is random data, a fixed value is already there once in 256 runs
python3 -c 'import sys; f = open(sys.argv[1], "r+b"); f.seek(20000000); b = f.read(1)[0]; f.seek(20000000); f.write(bytes([b ^ 0xff]))' "$T/broken.bin"
check "the check finds a changed byte" "! python3 $T/fwcheck.py $T/broken.bin >/dev/null"
cp "$T/out.bin" "$T/tail.bin"
printf '\x01' | dd of="$T/tail.bin" bs=1 seek=25832620 conv=notrunc 2>/dev/null
check "a rest byte at the end does not count (as on the box)" "python3 $T/fwcheck.py $T/tail.bin >/dev/null"

check "kernel over 14 MiB: refused" "(K=$T/big.uImage; ! mk) && grep -q 'more than the 14680064' $T/err"
check "kernel that is no uImage: refused" "(K=$T/s.squashfs; ! mk) && grep -q 'not a uImage' $T/err"
check "ramdisk of the type kernel: refused" "(R=$T/k.uImage; ! mk) && grep -q 'ramdisk is not a uImage' $T/err"
check "system that is no squashfs: refused" "(S=$T/bad.squashfs; ! mk) && grep -q 'not a squashfs' $T/err"
check "version text too long: refused" "(V=0123456789012345678901234567; ! mk) && grep -q 'version text' $T/err"

if [ -n "${DLINK_BIN:-}" ]; then
	python3 "$T/fwcheck.py" "$DLINK_BIN" > "$T/dlink"; rc=$?
	check "D-Link's own file passes the same check" "[ $rc = 0 ]"
	check "D-Link's file has the same flags" "grep -qx 'flags 00000001000101010100' $T/dlink"
	cmp -s <(head -c $((0x52)) "$DLINK_BIN" | tail -c $((0x52 - 0x3c))) <(head -c $((0x52)) "$T/out.bin" | tail -c $((0x52 - 0x3c))); rc=$?
	check "identification and flags byte for byte as in D-Link's file" "[ $rc = 0 ]"
fi

echo
echo "$pass passed, $failed failed"
[ "$failed" = 0 ]

#!/bin/bash
#
# DNS-1200-05: the update bundle (board/dlink/octeon/mk-sysupgrade.sh). Its
# kernel.jffs2 is what D-Link's boot loader reads from a bank's kernel
# partition: a reader like U-Boot's JFFS2 loader (nodes in flash order, data
# of each file put together by offset) must get uImage and uRamdisk back
# byte for byte, from big-endian nodes without compression.
#
#   tests/test-octeon-sysupgrade.sh        (needs mkfs.jffs2, mtd-utils)
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
MK=$TOP/board/dlink/octeon/mk-sysupgrade.sh
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fails=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; fails=$((fails+1)); fi; }
command -v mkfs.jffs2 >/dev/null || { echo "FAIL  mkfs.jffs2 missing (mtd-utils)"; exit 1; }

head -c 11720672 /dev/urandom > "$W/uImage"
head -c 164 /dev/urandom > "$W/uRamdisk"
{ printf hsqs; head -c 2000000 /dev/urandom; } > "$W/rootfs.squashfs"
printf 'SHAREOS_VERSION="0.3.0-beta.21"\nSHAREOS_BOARD="octeon"\nSHAREOS_FWNAME=""\n' > "$W/release"
bash "$MK" "$W/uImage" "$W/uRamdisk" "$W/rootfs.squashfs" "$W/release" DNS-1200-05-rev-Ax "$W/b.tar" >/dev/null
check "bundle built" "[ -s $W/b.tar ]"
mkdir "$W/x" && tar -xf "$W/b.tar" -C "$W/x"
check "bundle holds kernel.jffs2, rootfs.squashfs, shareos-release, SHA256SUMS" \
	"[ \"\$(tar -tf $W/b.tar | tr '\\n' ' ')\" = 'kernel.jffs2 rootfs.squashfs shareos-release SHA256SUMS ' ]"
check "SHA256SUMS covers kernel.jffs2 and rootfs.squashfs" "(cd $W/x && sha256sum -c SHA256SUMS >/dev/null) && [ \$(wc -l < $W/x/SHA256SUMS) = 2 ]"
check "shareos-release names this box" "grep -qx 'SHAREOS_FWNAME=\"DNS-1200-05-rev-Ax\"' $W/x/shareos-release && grep -qx 'SHAREOS_VERSION=\"0.3.0-beta.21\"' $W/x/shareos-release"
check "the system is the squashfs, unchanged" "cmp -s $W/rootfs.squashfs $W/x/rootfs.squashfs"

# a reader of the JFFS2 image like the boot loader's
cat > "$W/read.py" <<'EOF'
import struct, sys
img = open(sys.argv[1], 'rb').read()
names, data, compr, le = {}, {}, set(), 0
o = 0
while o + 12 <= len(img):
    magic, ntype, tot = struct.unpack('>HHI', img[o:o + 8])
    if magic == 0xffff:
        o += 4
        continue
    if magic == 0x8519:
        le += 1
    if magic != 0x1985 or tot < 12:
        sys.exit('no node at 0x%x' % o)
    n = img[o:o + tot]
    if ntype == 0xe001:            # directory entry
        pino, ver, ino, mctime, nsize = struct.unpack('>IIIIB', n[12:29])
        names[n[40:40 + nsize].decode()] = ino
    elif ntype == 0xe002:          # inode with data
        ino, ver = struct.unpack('>II', n[12:20])
        off, csize, dsize, cm = struct.unpack('>IIIB', n[44:57])
        compr.add(cm)
        data.setdefault(ino, {})[off] = n[68:68 + csize]
    o += (tot + 3) & ~3
for f in sys.argv[2:]:
    ino = names.get(f.split('/')[-1])
    if ino is None:
        sys.exit('missing ' + f)
    got = b''.join(d for _, d in sorted(data[ino].items()))
    if got != open(f, 'rb').read():
        sys.exit('differs: ' + f)
print('compr', ' '.join(str(c) for c in sorted(compr)), 'files', len(names), 'le', le)
EOF
out=$(python3 "$W/read.py" "$W/x/kernel.jffs2" "$W/uImage" "$W/uRamdisk" 2>&1)
check "kernel.jffs2: uImage and uRamdisk read back byte for byte ($out)" "[ \$? = 0 ] && echo '$out' | grep -q '^compr'"
check "only these two files, big-endian nodes" "echo '$out' | grep -q 'files 2 le 0\$'"
check "no compression (U-Boot reads the nodes as they are)" "echo '$out' | grep -q '^compr 0 '"
check "the image starts with a JFFS2 node (what shareos-update checks)" "[ \"\$(head -c 2 $W/x/kernel.jffs2 | od -An -tx1 | tr -d ' ')\" = 1985 ]"

# a kernel that does not fit a bank's kernel partition (30 MiB)
head -c $((31 * 1048576)) /dev/urandom > "$W/huge"
check "a kernel larger than the partition: refused" "! bash $MK $W/huge $W/uRamdisk $W/rootfs.squashfs $W/release DNS-1200-05-rev-Ax $W/c.tar >/dev/null 2>&1 && [ ! -e $W/c.tar ]"

check "post-image builds the bundle for each model of the release" \
	"grep -q 'mk-sysupgrade.sh' $TOP/board/dlink/octeon/post-image.sh && grep -q '^BR2_PACKAGE_HOST_MTD=y' $TOP/configs/shareos_octeon_defconfig"

echo
echo "test-octeon-sysupgrade: $pass passed, $fails failed"
[ "$fails" = 0 ]

#!/bin/bash
#
# Builds the firmware files of the D-Link DNS-327L from a finished DNS-320L
# build: the system is the same (its ARMv5 programs run on ARMv7), kernel,
# modules and the header of the start system differ.
#
#   board/dlink/dns327l/build.sh <linux-source-dir> <ShareOS-…-DNS-320L-rev-Ax.sysupgrade.tar> [outdir]
#
#   <linux-source-dir>  source of the kernel version the firmware uses, with the
#                       patches of patches/linux applied (see build-ram.sh)
#
# Needs root and the tools of build-ram.sh, and gcc (for dns323-fw).
#
# Result in <outdir> (default out-dns327l), named like those of the other boxes:
#   ShareOS-<version>-DNS-327L-rev-Ax.bin             kernel + start system in
#                       D-Link's format (+ .sha256, .sha1)
#   ShareOS-<version>-DNS-327L-rev-Ax.sysupgrade.tar  the same plus the system:
#                       updates, installation from a USB stick (+ .sha256)
# While the model is being added (BOARD_DEVTEST=1 in board.sh) the names end in
# "-devtest" and never go into a release. The tested model: take
# BOARD_DEVTEST=1 out of board.sh (and out of tests/test-boards.sh), nothing else.
#
# FILES=<dir>  take kernel327, start327 and system327 of an INSTALL=1 build
#
set -euo pipefail
SU=$(readlink -f "$2"); OUT=$(mkdir -p "${3:-out-dns327l}" && cd "${3:-out-dns327l}" && pwd)
BOARD=$(cd "$(dirname "$0")" && pwd); TOP=$(cd "$BOARD/../../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# name of the files: board.sh knows the model and whether it is still a devtest
mkdir -p "$T/root/proc/device-tree"; printf 'D-Link DNS-327L\0' > "$T/root/proc/device-tree/model"
eval "$(SHAREOS_ROOT=$T/root sh -c '. "$1"; board_detect; echo "FWNAME=$BOARD_FWNAME DEVTEST=$BOARD_DEVTEST SIG=$BOARD_SIG"' - \
	"$TOP/board/dlink/dns320l/rootfs-overlay/usr/lib/shareos/board.sh")"
[ "$FWNAME" = DNS-327L-rev-Ax ] || { echo "build: board.sh does not know the DNS-327L"; exit 1; }
FILE=$FWNAME; [ "$DEVTEST" = 1 ] && FILE=$FWNAME-devtest

tar -xf "$SU" -C "$T" shareos-release
VERSION=$(sed -n 's/^SHAREOS_VERSION="\?\([^"]*\)"\?$/\1/p' "$T/shareos-release")
[ -n "$VERSION" ] || { echo "build: no version in $SU"; exit 1; }
if [ -n "${FILES:-}" ]; then
	F=$(cd "$FILES" && pwd)
else
	F=$OUT/parts
	RAM_VERSION=$VERSION INSTALL=1 "$BOARD/build-ram.sh" "$1" "$SU" "$F"
fi
P=$T/su; mkdir "$P"
cp "$F/kernel327" "$P/uImage"; cp "$F/start327" "$P/urootfs"; cp "$F/system327" "$P/rootfs.squashfs"
sed "s/^SHAREOS_FWNAME=.*/SHAREOS_FWNAME=\"$FWNAME\"/" "$T/shareos-release" > "$P/shareos-release"

# D-Link's format, signature of the model (legacy/alt-f/mkfw.sh), split again
# and compared
gcc -O2 -w -o "$T/dns323-fw" "$TOP/src/alt-f-utils/dns323-fw.c"
BIN=ShareOS-$VERSION-$FILE.bin; TAR=ShareOS-$VERSION-$FILE.sysupgrade.tar
rm -f "$OUT/$BIN" "$OUT/$TAR"
"$T/dns323-fw" -m -q -p 0 -c 8 -l 13 -u 1 -v 1 -t 7 -k "$P/uImage" -i "$P/urootfs" "$OUT/$BIN"
"$T/dns323-fw" -s -k "$T/k" -i "$T/i" "$OUT/$BIN" | grep -q "^signature is \"$SIG\"" || { echo "build: wrong signature in $BIN"; exit 1; }
cmp "$T/k" "$P/uImage"; cmp "$T/i" "$P/urootfs"

(cd "$P" && sha256sum uImage urootfs rootfs.squashfs > SHA256SUMS \
	&& tar -cf "$OUT/$TAR" uImage urootfs rootfs.squashfs shareos-release SHA256SUMS)
cd "$OUT"
chmod 0644 "$BIN"
sha1sum "$BIN" > "${BIN%.bin}.sha1"      # Alt-F's firmware page takes it
sha256sum "$BIN" > "$BIN.sha256"; sha256sum "$TAR" > "$TAR.sha256"
echo "created $BIN ($(stat -c %s "$BIN") bytes) and $TAR ($(stat -c %s "$TAR") bytes)"

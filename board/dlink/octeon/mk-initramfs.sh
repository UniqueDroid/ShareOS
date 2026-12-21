#!/bin/bash
#
# The small initramfs of the Cavium OCTEON boxes (built into the kernel):
# busybox with the loader and libraries it needs, initramfs/init and the build
# id of the system. Replaces buildroot's rootfs.cpio (the whole system), which
# the kernel would otherwise take as its initramfs – see external.mk.
#
#   mk-initramfs.sh <TARGET_DIR> <BINARIES_DIR> <HOST_DIR> <BOARD_DIR>
#
# Result: <BINARIES_DIR>/rootfs.cpio (uncompressed: the kernel compresses it).
#
set -euo pipefail
TARGET=$1 OUT=$2 HOSTD=$3 BOARD=$4

R=$(mktemp -d)
trap 'rm -rf "$R"' EXIT

copy() { # copy a path from the target, keeping symlinks
	local p=$1
	[ -e "$TARGET/$p" ] || [ -L "$TARGET/$p" ] || { echo "mk-initramfs: missing $p" >&2; exit 1; }
	mkdir -p "$R/$(dirname "$p")"
	cp -a "$TARGET/$p" "$R/$p"
	if [ -L "$TARGET/$p" ]; then
		local t; t=$(cd "$TARGET/$(dirname "$p")" && realpath -m --relative-to="$TARGET" "$(readlink "$TARGET/$p")")
		[ -e "$R/$t" ] || copy "$t"
	fi
}

copy bin/busybox
# the applets init uses
for a in sh mount umount mkdir cat sed sleep sync reboot switch_root echo dd printf rm find mv rmdir grep; do
	ln -sf busybox "$R/bin/$a"
done
mkdir -p "$R/sbin"
ln -sf ../bin/busybox "$R/sbin/switch_root"

# loader and libraries (NEEDED, recursively)
READELF=$(ls "$HOSTD"/bin/*-readelf | head -1)
interp=$("$READELF" -l "$TARGET/bin/busybox" | sed -n 's/.*Requesting program interpreter: \/\(.*\)\]/\1/p')
[ -n "$interp" ] || { echo "mk-initramfs: busybox has no program interpreter" >&2; exit 1; }
copy "$interp"
for _ in 1 2 3; do
	for lib in $(find "$R" -type f -perm /111 -exec "$READELF" -d {} \; 2>/dev/null \
			| sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p' | sort -u); do
		for d in lib usr/lib; do
			if [ -e "$TARGET/$d/$lib" ]; then [ -e "$R/$d/$lib" ] || copy "$d/$lib"; break; fi
		done
	done
done

copy etc/shareos-build-id
# changed system files go aside after an update (sourced by init)
copy usr/lib/shareos/overlay-set-aside.sh
install -m 0755 "$BOARD/initramfs/init" "$R/init"
mkdir -p "$R"/{proc,sys,dev,mnt,newroot}

"$HOSTD/bin/fakeroot" -- bash -c "
	chown -R 0:0 '$R'
	mknod -m 600 '$R/dev/console' c 5 1
	mknod -m 666 '$R/dev/null' c 1 3
	cd '$R' && find . | LC_ALL=C sort | cpio --quiet -o -H newc
" > "$OUT/rootfs.cpio"

echo "mk-initramfs: $(du -sh "$R" | cut -f1) unpacked, $(stat -c %s "$OUT/rootfs.cpio") bytes, build id $(cat "$R/etc/shareos-build-id")"

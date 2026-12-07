#!/bin/bash
#
# ShareOS post-build (Cavium OCTEON boxes): the steps of the other boxes with
# the names of this platform. $1 = TARGET_DIR
#
set -e
BOARD_DIR="$(dirname "$0")"
SHAREOS_BOARD=octeon SHAREOS_FWNAME=DNS-1200-05-rev-Ax \
	"$BOARD_DIR/../dns320l/post-build.sh" "$@"

# The kernel's small initramfs looks for the system with the same build id in
# app1 and app2 (initramfs/init): one id per build, in both
# (mk-initramfs.sh copies it from here).
cat /proc/sys/kernel/random/uuid > "$1/etc/shareos-build-id"

# SSH host keys: a directory instead of Buildroot's link to /var/run/dropbear.
# S50dropbear would replace the link with a directory, which the overlay
# cannot do on JFFS2 (cfg2); the keys are kept in the settings this way.
if [ -L "$1/etc/dropbear" ]; then
	rm "$1/etc/dropbear"
	install -d -m 0700 "$1/etc/dropbear"
fi

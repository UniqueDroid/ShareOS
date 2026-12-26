# Sourced by shareos-scanner and shareos-pdfprinter (uses their R, uget and die):
# put a file into a share, a Paperless inbox or the personal folder of an
# account, as root and without being led astray by links.
# shellcheck shell=sh disable=SC2034

# where a file goes: sets DIR and OWNER ("" = files of the share, else the
# account whose personal inbox or folder it is)
target() {   # share:<name> | inbox:<name> | user:<account>
	n=${1#*:}
	echo "$n" | grep -qE '^[a-z0-9_]{1,32}$' || die "unknown target"
	OWNER=
	sh=$n
	if [ "${1%%:*}" = inbox ]; then
		[ "$(uget paperless.$n)" = inbox ] || die "unknown target"
		sh=$(uget paperless.$n.share)
		DIR=$(uget paperless.$n.path)
		if [ -z "$sh" ]; then
			OWNER=$(uget paperless.$n.owner); v=$(uget accounts.$OWNER.home)
			[ -n "$OWNER" ] && [ -n "$v" ] || die "unknown target"
			[ -n "$DIR" ] || DIR=/mnt/$v/home/$OWNER/Paperless
		fi
	elif [ "${1%%:*}" = share ]; then DIR=
	elif [ "${1%%:*}" = user ]; then
		[ "$(uget accounts.$n)" = user ] || die "there is no user with this name"
		OWNER=$n; sh=; v=$(uget accounts.$n.home)
		[ -n "$v" ] || die "this account has no personal folder"
		DIR=/mnt/$v/home/$n
	else die "unknown target"; fi
	# (an inbox can have a folder of its own inside its share)
	[ -n "$sh" ] && [ "$(uget shares.$sh.vault)" = 1 ] && die "not into a vault"
	if [ -n "$sh" ] && [ -z "$DIR" ]; then
		[ "$(uget shares.$sh)" = share ] || die "unknown target"
		p=$(uget shares.$sh.path); DIR=/mnt/$(uget shares.$sh.volume)/${p:-$sh}
	fi
	case "$DIR" in /mnt/?*/?*) ;; *) die "unknown target" ;; esac
	case "$DIR" in *..*) die "unknown target" ;; esac
	v=${DIR#/mnt/}; v=${v%%/*}
	[ -n "$SHAREOS_ROOT" ] || grep -q " /mnt/$v " /proc/mounts || die "the drive $v is not mounted"
	DIR=$R$DIR
	[ -d "$DIR" ] || die "the folder does not exist"
	# a folder that is a link could lead out of the share
	[ "$(readlink -f "$DIR")" = "$DIR" ] || die "the folder is a link"
}

# standard input into a new file of the folder; prints its name. Users can write
# into the folder of a share, and this runs as root there (the group "users" has
# no access to a share with rights of its own): so no file is opened under a name
# they could have taken with a link. It is written in a closed folder of its own
# - hidden, so that Paperless does not take half a page -, checked after going
# in, and "mv -T" does not follow a link in the place of the new name.
#   $1 folder, $2 file name, $3 umask, $4 file with the exit code of the program
#   that writes,
#   $5 resolution: the page is a JPEG that becomes a PDF ("" = keep it as it is)
SAVE='
cd "$1" && [ "$(pwd -P)" = "$1" ] || exit 3
d=$(mktemp -d ./.scan.XXXXXX) && cd "$d" || exit 3
[ "$(pwd -P)" = "$1/${d#./}" ] && [ "$(stat -c %u .)" = "$(id -u)" ] || exit 3
umask "$3"; e=3
if cat > page; then
	e=0
	if [ "$(cat "$4")" = 0 ] && [ -s page ] && [ -n "$5" ]; then
		ucode -S "$6" page page.pdf "$5" && mv page.pdf page || { e=3; : > page; }
	fi
	if [ "$(cat "$4")" = 0 ] && [ -s page ]; then
		[ "$(id -u)" != 0 ] || chown root:users page 2>/dev/null
		n=$2 i=2
		while [ -e "../$n" ] || [ -L "../$n" ]; do n=${2%.*}_$i.${2##*.}; i=$((i + 1)); done
		if mv -n -T page "../$n" && [ ! -e page ]; then echo "$n"; else e=3; fi
	fi
fi
rm -f page page.pdf; cd -P .. && rmdir "$d"
exit $e'

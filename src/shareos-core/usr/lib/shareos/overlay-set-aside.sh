# Sourced by the start systems (initramfs/init) before they mount the
# overlay; plain BusyBox sh.
#
# A system file changed on the box (sed -i on /usr/sbin/…, a file copied to
# /usr/bin, a file deleted) lives in the writable layer (/overlay/upper) and
# stays in front of the system below it – also after an update that brings a
# new version of that very file. So when the system below changed (another
# SHAREOS_VERSION than at the last start), such copies under usr, bin, sbin
# and lib are moved – not deleted – to /overlay/replaced-<new version>/, with
# a list of them in .list there; shareos-notify reports it once. The settings
# (/etc), /root, /home and /opt are not touched, nor are the kernel modules
# that ShareOS Lite keeps in the overlay (lib/modules) and the rclone link
# that S70shares sets at every start (usr/bin/rclone, simply removed).
#
#   overlay_set_aside <dir with upper/> <root of the system below>
#
# The version of the last start is in <dir>/system-version.
overlay_set_aside() {
	_rw=$1
	_ver=$(sed -n 's/^SHAREOS_VERSION="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$2/etc/shareos-release" 2>/dev/null)
	[ -n "$_ver" ] || return 0
	[ "$(cat "$_rw/system-version" 2>/dev/null)" = "$_ver" ] && return 0
	_to=$_rw/replaced-$_ver
	for _d in usr bin sbin lib; do
		[ -d "$_rw/upper/$_d" ] && [ ! -L "$_rw/upper/$_d" ] || continue
		# files, links and whiteouts (deleted files: character devices 0/0)
		find "$_rw/upper/$_d" ! -type d | while read -r _f; do
			_p=${_f#"$_rw"/upper/}
			case "$_p" in
				lib/modules/*) continue ;;
				usr/bin/rclone) rm -f "$_f"; continue ;;
			esac
			mkdir -p "$_to/${_p%/*}" && mv "$_f" "$_to/$_p" && echo "/$_p" >> "$_to/.list"
		done
		# the folders left empty (also those that hid the system's folder below)
		find "$_rw/upper/$_d" -depth -type d | while read -r _f; do
			case "${_f#"$_rw"/upper/}" in lib/modules|lib/modules/*) continue ;; esac
			rmdir "$_f" 2>/dev/null
		done
	done
	[ -s "$_to/.list" ] && echo "overlay: changed system files set aside to ${_to#"$_rw"} ($(grep -c . "$_to/.list"))"
	echo "$_ver" > "$_rw/system-version"
	sync
	return 0
}

#!/bin/bash
#
# Tests the processor check of system apps on the build host: pack.py reads
# the processor from the ELF header of the programs and writes it into app.json
# and <package>.arch ("any" without programs); shareos-apps offers a system app
# from the catalog only to boxes with that processor (versions without "arch",
# from releases before it, count as Kirkwood) and refuses a package whose
# programs are built for another one. The box's own processor comes from its
# /bin/busybox; here a fake ELF header for the Kirkwood boxes and the OCTEON.
#
#   tests/test-sysapp-arch.sh [dir with ucode]   (LD_LIBRARY_PATH for its libraries)
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
UC=${1:+$1/}ucode
APPS=$TOP/src/shareos-core/usr/sbin/shareos-apps
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0 fail=0
ok() { echo "PASS  $1"; pass=$((pass + 1)); }
bad() { echo "FAIL  $1"; fail=$((fail + 1)); }

# 20 bytes of an ELF header: class, data (1 little, 2 big endian), machine
elf() {	# file class data machine
	python3 - "$@" <<'EOF'
import sys
f, cls, data, m = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4])
h = b'\x7fELF' + bytes([cls, data, 1]) + bytes(9) + (2).to_bytes(2, 'little' if data == 1 else 'big') + m.to_bytes(2, 'little' if data == 1 else 'big')
open(f, 'wb').write(h + bytes(44))
EOF
}

# pack.py: the processor of a file
arch_of() { (cd "$TOP/tools/sysapps" && python3 -c "import sys, pack; print(pack.elf_arch(sys.argv[1]))" "$1"); }
elf "$T/arm" 1 1 40; elf "$T/mips" 2 2 8; elf "$T/x86" 2 1 62; printf '#!/bin/sh\n' > "$T/sh"
[ "$(arch_of "$T/arm")" = armv5 ] && ok "pack.py: ARM 32 bit little endian is armv5" || bad "pack.py armv5: $(arch_of "$T/arm")"
[ "$(arch_of "$T/mips")" = mips64 ] && ok "pack.py: MIPS 64 bit big endian is mips64" || bad "pack.py mips64: $(arch_of "$T/mips")"
[ "$(arch_of "$T/x86")" = elf-2-1-62 ] && ok "pack.py: another processor named by its header" || bad "pack.py other: $(arch_of "$T/x86")"
[ "$(arch_of "$T/sh")" = None ] && ok "pack.py: a script is no program" || bad "pack.py script: $(arch_of "$T/sh")"

# packing for the OCTEON boxes: <id>-<version>.mips64.sapp, only packages with
# programs, a system app whose program was not built is left out
mkdir -p "$T/fw/lib" "$T/tgt/usr/bin" "$T/tgt/usr/share/terminfo/x"; echo t > "$T/tgt/usr/share/terminfo/x/xterm"
HV=$(python3 -c "import json; print(json.load(open('$TOP/sysapps/htop/app.json'))['version'])")
elf "$T/tgt/usr/bin/htop" 2 2 8
o=$(cd "$T" && SAPP_PLATFORM=octeon FIRMWARE_TARGET=$T/fw python3 "$TOP/tools/sysapps/pack.py" "$T/tgt" "$T/out" htop cloud syncthing 2>&1)
[ -f "$T/out/htop-$HV.mips64.sapp" ] && [ "$(cat "$T/out/htop-$HV.mips64.sapp.arch")" = mips64 ] && grep -q "htop-$HV.mips64.sapp" "$T/out/htop-$HV.mips64.sapp.sha256" && ok "octeon: htop-$HV.mips64.sapp with .arch mips64" || bad "octeon package: $o $(ls "$T/out")"
[ "$(tar -xzOf "$T/out/htop-$HV.mips64.sapp" app.json | python3 -c 'import json,sys; print(json.load(sys.stdin).get("arch"))')" = mips64 ] && ok "octeon: arch mips64 in the packed app.json" || bad "octeon: arch in app.json"
echo "$o" | grep -q "cloud: no programs" && ! ls "$T/out" | grep -q '^cloud' && ok "octeon: a system app without programs left to the Kirkwood build" || bad "octeon cloud: $o"
echo "$o" | grep -q "syncthing: usr/bin/syncthing not built for octeon" && ! ls "$T/out" | grep -q '^syncthing' && ok "octeon: a system app Buildroot cannot build for MIPS64 – no package" || bad "octeon syncthing: $o"
o=$(cd "$T" && SAPP_PLATFORM=octeon FIRMWARE_TARGET=$T/fw python3 "$TOP/tools/sysapps/pack.py" "$T/tgt" "$T/out" nano 2>&1) \
	&& bad "octeon nano: packed without its program" || { echo "$o" | grep -q "nano: usr/bin/nano missing" && ok "octeon: any other missing program stops the build" || bad "octeon nano: $o"; }
rm -rf "$T/out"; elf "$T/tgt/usr/bin/htop" 1 1 40
o=$(cd "$T" && FIRMWARE_TARGET=$T/fw python3 "$TOP/tools/sysapps/pack.py" "$T/tgt" "$T/out" htop 2>&1)
[ -f "$T/out/htop-$HV.sapp" ] && [ "$(cat "$T/out/htop-$HV.sapp.arch")" = armv5 ] && ok "Kirkwood: htop-$HV.sapp, the name older boxes know" || bad "Kirkwood package: $o $(ls "$T/out")"
elf "$T/tgt/usr/bin/htop" 1 1 40
o=$(cd "$T" && SAPP_PLATFORM=octeon FIRMWARE_TARGET=$T/fw python3 "$TOP/tools/sysapps/pack.py" "$T/tgt" "$T/out2" htop 2>&1)
echo "$o" | grep -q "programs for armv5, octeon needs mips64" && ok "octeon: a program of the wrong toolchain refused" || bad "octeon wrong toolchain: $o"

# both system app configurations build the same programs
m='# --- nothing else of a system ---'
diff <(sed -n "/^$m/,\$p" "$TOP/configs/shareos_sysapps_defconfig") <(sed -n "/^$m/,\$p" "$TOP/configs/shareos_sysapps_octeon_defconfig") >/dev/null \
	&& ok "shareos_sysapps_octeon_defconfig: the same programs as shareos_sysapps_defconfig" || bad "the two system app configurations differ below \"$m\""

# a box: its busybox, the store's catalog with system apps for both processors
box() {	# root class data machine
	rm -rf "$1"; mkdir -p "$1/bin" "$1/etc/config" "$1/tmp/shareos-apps" "$1/www-apps" "$1/opt/shareos/sysapps"
	elf "$1/bin/busybox" "$2" "$3" "$4"
	printf "config store 'store'\n\toption channel 'beta'\n" > "$1/etc/config/apps"
	S=$(printf '%064d' 0)
	cat > "$1/tmp/shareos-apps/catalogs.json" <<EOF
[ { "url": "https://example.org/index.json", "signed": true, "apps": [
  { "id": "htop", "type": "system", "versions": [
    { "version": "3.4.2", "arch": "armv5",
      "packages": { "mips64": { "url": "https://example.org/htop-3.4.2.mips64.sapp", "sha256": "$S" } } },
    { "version": "3.4.1", "url": "https://example.org/htop-3.4.1.sapp", "sha256": "$S", "arch": "armv5",
      "packages": { "mips64": { "url": "https://example.org/htop-3.4.1.mips64.sapp", "sha256": "$S", "size": 7 } } },
    { "version": "3.4.0", "url": "https://example.org/htop-3.4.0.sapp", "sha256": "$S", "arch": "armv5" },
    { "version": "3.3.0", "url": "https://example.org/htop-3.3.0.sapp", "sha256": "$S" } ] },
  { "id": "cloud", "type": "system", "versions": [
    { "version": "1.1.0", "url": "https://example.org/cloud-1.1.0.sapp", "sha256": "$S", "arch": "any" },
    { "version": "1.0.0", "url": "https://example.org/cloud-1.0.0.sapp", "sha256": "$S" } ] },
  { "id": "armonly", "type": "system", "versions": [
    { "version": "1.0.0", "url": "https://example.org/armonly-1.0.0.sapp", "sha256": "$S", "arch": "armv5" } ] },
  { "id": "armonly-ui", "type": "webapp", "versions": [
    { "version": "1.0.0", "url": "https://example.org/armonly-ui-1.0.0.sapp", "sha256": "$S", "requires": [ "armonly" ] } ] },
  { "id": "notes", "type": "webapp", "versions": [
    { "version": "2.0.0", "url": "https://example.org/notes-2.0.0.sapp", "sha256": "$S" } ] } ] } ]
EOF
}
versions() {	# root id [field] -> versions offered (or that field of each)
	SHAREOS_ROOT=$1 "$UC" "$APPS" cached | python3 -c "
import json, sys
a = [x for x in json.load(sys.stdin)['apps'] if x['id'] == sys.argv[1]]
print(','.join(str(v.get(sys.argv[2])) for v in a[0]['versions']) if a else '-')" "$2" "${3:-version}"
}

K=$T/kirkwood; box "$K" 1 1 40
O=$T/octeon; box "$O" 2 2 8
[ "$(versions "$K" htop)" = 3.4.1,3.4.0,3.3.0 ] && ok "Kirkwood: its system app and the versions without arch" || bad "Kirkwood htop: $(versions "$K" htop)"
[ "$(versions "$K" htop url)" = https://example.org/htop-3.4.1.sapp,https://example.org/htop-3.4.0.sapp,https://example.org/htop-3.3.0.sapp ] \
	&& ok "Kirkwood: the package in url, never one of packages" || bad "Kirkwood htop url: $(versions "$K" htop url)"
[ "$(versions "$O" htop)" = 3.4.2,3.4.1 ] && ok "OCTEON: only the versions with a package for mips64" || bad "OCTEON htop: $(versions "$O" htop)"
[ "$(versions "$O" htop url)" = https://example.org/htop-3.4.2.mips64.sapp,https://example.org/htop-3.4.1.mips64.sapp ] && [ "$(versions "$O" htop arch)" = mips64,mips64 ] && [ "$(versions "$O" htop size)" = None,7 ] \
	&& ok "OCTEON: url, sha256 and size of its package from packages" || bad "OCTEON htop url: $(versions "$O" htop url) $(versions "$O" htop arch) $(versions "$O" htop size)"
[ "$(versions "$O" cloud)" = 1.1.0 ] && ok "OCTEON: a system app without programs (any); older ones without arch left out" || bad "OCTEON cloud: $(versions "$O" cloud)"
[ "$(versions "$K" cloud)" = 1.1.0,1.0.0 ] && ok "Kirkwood: a system app without programs, all versions" || bad "Kirkwood cloud: $(versions "$K" cloud)"
[ "$(versions "$O" notes)" = 2.0.0 ] && ok "web apps: on every box" || bad "OCTEON notes: $(versions "$O" notes)"
[ "$(versions "$K" armonly-ui)" = 1.0.0 ] && [ "$(versions "$O" armonly-ui)" = - ] \
	&& ok "a web app whose system app is not there for the processor: not offered" || bad "armonly-ui: Kirkwood $(versions "$K" armonly-ui), OCTEON $(versions "$O" armonly-ui)"

# packages: an uploaded system app with programs for the other processor
pkg() {	# out id arch-in-app.json prog-class prog-data prog-machine
	local d=$T/pkg-$2; rm -rf "$d"; mkdir -p "$d/bin"
	elf "$d/bin/$2" "$4" "$5" "$6"
	local arch=""; [ -n "$3" ] && arch=", \"arch\": \"$3\""
	printf '{ "id": "%s", "name": "%s", "version": "1.0.0", "type": "system", "commands": [ "%s" ]%s }\n' "$2" "$2" "$2" "$arch" > "$d/app.json"
	tar -C "$d" -cf - app.json bin | gzip -c > "$1"
}
wpkg() {	# out id: a web app
	local d=$T/wpkg-$2; rm -rf "$d"; mkdir -p "$d"
	printf '{ "id": "%s", "name": "%s", "version": "1.0.0", "type": "webapp" }\n' "$2" "$2" > "$d/app.json"
	echo '<!doctype html><title>x</title>' > "$d/index.html"
	tar -C "$d" -cf - app.json index.html | gzip -c > "$1"
}
# mount --bind <dir> <root>/www-apps: a link instead, and the line in proc/mounts
mkdir -p "$T/fakebin"
printf '#!/bin/sh\n[ "$1" = --bind ] || exit 1\nmv "$3" "$3.below" && ln -s "$2" "$3" && echo "/dev/sda1 /www-apps ext4 rw 0 0" >> "${3%%/www-apps}/proc/mounts"\n' > "$T/fakebin/mount"
chmod 755 "$T/fakebin/mount"
install() { PATH=$T/fakebin:$PATH SHAREOS_ROOT=$1 "$UC" "$APPS" install-file "$2" 2>&1; }

pkg "$T/a.sapp" tool-a armv5 1 1 40
r=$(install "$O" "$T/a.sapp")
case "$r" in *'"error_kind": "app-arch"'*'"arch": "armv5"'*'"box": "mips64"'*) ok "OCTEON: a package for armv5 refused";; *) bad "OCTEON armv5 package: $r";; esac
[ ! -e "$O/opt/shareos/sysapps/tool-a" ] && [ -z "$(ls -A "$O/www-apps")" ] && ok "refused: nothing left behind" || bad "refused package left files"
pkg "$T/b.sapp" tool-b "" 1 1 40
r=$(install "$O" "$T/b.sapp")
case "$r" in *'"error_kind": "app-arch-file"'*'"file": "bin/tool-b"'*) ok "OCTEON: a package without arch, its programs checked";; *) bad "OCTEON package without arch: $r";; esac
pkg "$T/c.sapp" tool-c "" 2 2 8
r=$(install "$K" "$T/c.sapp")
case "$r" in *'"error_kind": "app-arch-file"'*'"arch": "mips64"'*'"box": "armv5"'*) ok "Kirkwood: a program for mips64 refused";; *) bad "Kirkwood mips64 package: $r";; esac

# the DNS-1200-05: its flash only holds the settings (JFFS2 under /overlay)
mkdir -p "$O/proc"; echo "mtd:cfg2 /overlay jffs2 rw,noatime 0 0" > "$O/proc/mounts"
pkg "$T/d.sapp" tool-d mips64 2 2 8
r=$(install "$O" "$T/d.sapp")
case "$r" in *"need an apps drive on this box"*) ok "OCTEON without apps drive: a system app refused";; *) bad "OCTEON without drive: $r";; esac
wpkg "$T/w.sapp" notes-w
r=$(install "$O" "$T/w.sapp")
case "$r" in *"need an apps drive on this box"*) ok "OCTEON without apps drive: a web app refused too";; *) bad "OCTEON web app without drive: $r";; esac
[ ! -e "$O/opt/shareos/sysapps/tool-d" ] && [ -z "$(ls -A "$O/www-apps")" ] && [ -z "$(ls -A "$O/tmp/shareos-apps" | grep -v '\.json$')" ] \
	&& ok "refused: nothing in the flash, nothing left in RAM" || bad "OCTEON without drive left files: $(ls -A "$O/www-apps" "$O/tmp/shareos-apps")"
printf "config global 'global'\n\toption apps 'vol1'\n" > "$O/etc/config/storage"; mkdir -p "$O/mnt/vol1/.shareos"
r=$(install "$O" "$T/d.sapp")
[ -L "$O/opt/shareos/sysapps/tool-d" ] && [ -d "$O/mnt/vol1/.shareos/sysapps/tool-d/bin" ] \
	&& ok "OCTEON with apps drive: a small system app goes to the drive too" || bad "OCTEON with drive: $r $(ls -la "$O/opt/shareos/sysapps" 2>&1)"
mkdir -p "$O/www-apps/older"; echo '{}' > "$O/www-apps/older/app.json"; echo x > "$O/www-apps/index.html"
r=$(install "$O" "$T/w.sapp")
[ "$(readlink "$O/www-apps")" = "$O/mnt/vol1/.shareos/www-apps" ] && [ -f "$O/mnt/vol1/.shareos/www-apps/notes-w/index.html" ] \
	&& ok "OCTEON: web apps on the apps drive, mounted over /www-apps" || bad "OCTEON web app with drive: $r $(ls -la "$O/www-apps" "$O/mnt/vol1/.shareos" 2>&1)"
[ -f "$O/mnt/vol1/.shareos/www-apps/older/app.json" ] && [ -f "$O/mnt/vol1/.shareos/www-apps/index.html" ] \
	&& ok "OCTEON: web apps in the flash moved to the drive first" || bad "OCTEON flash web apps: $(ls -A "$O/mnt/vol1/.shareos/www-apps")"
r=$(PATH=$T/fakebin:$PATH SHAREOS_ROOT=$O "$UC" "$APPS" webapps-mount 2>&1)
[ "$(grep -c ' /www-apps ' "$O/proc/mounts")" = 1 ] && ok "OCTEON: mounted once (webapps-mount again: nothing)" || bad "OCTEON webapps-mount twice: $r $(cat "$O/proc/mounts")"
# the files of the firmware for the web apps (/_shareos): on every new drive,
# the ones of this firmware after an update, and never taken out of the system
sdk() { mkdir -p "$O/rom/www-apps/_shareos/cgi"; echo "$1" > "$O/rom/www-apps/_shareos/app.js"; echo cgi > "$O/rom/www-apps/_shareos/cgi/fs"; }
remount() {
	rm -rf "$O/www-apps.below"; rm -f "$O/www-apps"
	mkdir -p "$O/www-apps"; cp -a "$O/rom/www-apps/_shareos" "$O/www-apps/"
	echo "mtd:cfg2 /overlay jffs2 rw,noatime 0 0" > "$O/proc/mounts"
	PATH=$T/fakebin:$PATH SHAREOS_ROOT=$O "$UC" "$APPS" webapps-mount >/dev/null 2>&1
}
D=$O/mnt/vol1/.shareos/www-apps
sdk new; remount
[ "$(cat "$D/_shareos/app.js" 2>&1)" = new ] && [ -f "$D/_shareos/cgi/fs" ] && ok "OCTEON: a drive without the files of the firmware gets them" || bad "OCTEON: _shareos on a new drive: $(ls -A "$D")"
sdk newer; echo x > "$D/_shareos/gone.js"; remount
[ "$(cat "$D/_shareos/app.js")" = newer ] && [ ! -e "$D/_shareos/gone.js" ] && [ ! -e "$D/_shareos/_shareos" ] && [ -f "$D/older/app.json" ] \
	&& ok "OCTEON: after an update the ones of the new firmware, apps stay" || bad "OCTEON: _shareos after an update: $(ls -AR "$D/_shareos")"
[ -f "$O/www-apps.below/_shareos/app.js" ] && ok "OCTEON: they stay in the system" || bad "OCTEON: _shareos taken out of the system: $(ls -A "$O/www-apps.below")"
r=$(PATH=$T/fakebin:$PATH SHAREOS_ROOT=$K "$UC" "$APPS" webapps-mount 2>&1)
[ ! -L "$K/www-apps" ] && ok "Kirkwood: web apps stay in the flash" || bad "Kirkwood webapps-mount: $r"

echo
echo "$pass passed, $fail failed"
[ "$fail" = 0 ]

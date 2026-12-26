#!/bin/bash
#
# Tests shareos-pdfprinter (system app "pdfprinter", #296) with the real
# programs of the app: printers with their names and targets, printing every
# format, what is refused, switching off.
#
#   tests/test-pdfprinter.sh <unpacked app> [<qemu-user> <firmware target>]
#   e.g. tests/test-pdfprinter.sh app qemu-arm-static output/dns320l/target
#
# <unpacked app>: folder with bin/ (and lib/) of the .sapp, or the .sapp.
# Needs python3, curl, ucode and uci in PATH (else the firmware's, with <qemu-user>).
# TARGET_CC=<compiler for the target>: needed for MIPS64, see getifaddrs-lo.c.
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
P="$TOP/src/shareos-core/usr/sbin/shareos-pdfprinter"
T=$(readlink -f "$(mktemp -d /tmp/pdfprinter-test.XXXXXX)")
cleanup() { sh "$P" stop-all >/dev/null 2>&1; [ -n "${DEBUG:-}" ] || find "$T" -delete; }
trap cleanup EXIT
SRC=$(readlink -f "$1")
mkdir -p "$T/app" "$T/host"
if [ -d "$SRC" ]; then cp -r "$SRC/." "$T/app/"; else tar -xzf "$SRC" -C "$T/app"; fi
if [ -n "${2:-}" ]; then
	FW=$(cd "$3" && pwd)
	PRE=
	if [ -n "${TARGET_CC:-}" ]; then
		$TARGET_CC -shared -fPIC -o "$T/getifaddrs-lo.so" "$TOP/tests/getifaddrs-lo.c" || exit 1
		PRE="-E LD_PRELOAD=$T/getifaddrs-lo.so"
	fi
	for b in ippeveprinter print2pdf; do
		mv "$T/app/bin/$b" "$T/app/bin/$b.elf"
		# (the command of a job is a script of the host: without the firmware's libraries)
		printf '#!/bin/sh\nunset LD_LIBRARY_PATH\nexec %s -L %s %s -E LD_LIBRARY_PATH=%s:%s:%s %s "$@"\n' "$2" "$FW" "$PRE" "$T/app/lib" "$FW/lib" "$FW/usr/lib" "$T/app/bin/$b.elf" > "$T/app/bin/$b"
		chmod 755 "$T/app/bin/$b"
	done
	printf '#!/bin/sh\nexec %s -L %s -E LD_LIBRARY_PATH=%s:%s %s -L "%s/usr/lib/ucode/*.so" "$@"\n' "$2" "$FW" "$FW/lib" "$FW/usr/lib" "$FW/usr/bin/ucode" "$FW" > "$T/host/ucode"
	chmod 755 "$T/host/ucode"
	if ! command -v uci >/dev/null; then   # the firmware's own
		printf '#!/bin/sh\nexec %s -L %s -E LD_LIBRARY_PATH=%s:%s %s "$@"\n' "$2" "$FW" "$FW/lib" "$FW/usr/lib" "$(find "$FW/sbin/uci" "$FW/usr/bin/uci" "$FW/usr/sbin/uci" "$FW/bin/uci" 2>/dev/null | head -1)" > "$T/host/uci"
		chmod 755 "$T/host/uci"
	fi
	PATH=$T/host:$PATH
fi
mkdir -p "$T/etc/config" "$T/tmp" "$T/mnt/data/prints" "$T/mnt/data/tresor" "$T/mnt/data/home/anna/Paperless" "$T/mnt/apps/.shareos"
export SHAREOS_STORE_FILE="$TOP/src/shareos-core/usr/lib/shareos/store-file.sh"
PORT=$((28631 + RANDOM % 500))
export SHAREOS_ROOT=$T SHAREOS_PDFPRINTER_APP=$T/app SHAREOS_PDFPRINTER_AS_ROOT=1 SHAREOS_PDFPRINTER_PORT=$PORT
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass + 1)); else echo "FAIL  $1"; failed=$((failed + 1)); fi; }
run() { sh "$P" "$@"; }
st() { run status | sed -n "s/^$1=//p" | head -1; }
ipp() { python3 "$TOP/tests/ipp-client.py" "$@"; }
raster() { python3 "$TOP/tests/make-raster.py" "$@"; }
cp "$TOP/src/shareos-core/etc/config/pdfprinter" "$T/etc/config/"
cat > "$T/etc/config/shares" <<'X'
config share 'prints'
	option volume 'data'
config share 'tresor'
	option volume 'data'
	option vault '1'
X
printf "config global 'global'\nconfig inbox 'u_anna'\n\toption owner 'anna'\n" > "$T/etc/config/paperless"
printf "config user 'anna'\n\toption home 'data'\nconfig user 'bert'\n" > "$T/etc/config/accounts"
printf "config global 'global'\n\toption apps 'apps'\n" > "$T/etc/config/storage"

# --- printers
check "a new printer" "[ \"\$(run add 'PrinterJan' share:prints)\" = p1 ]"
check "a name with spaces, umlauts and &" "[ \"\$(run add 'Büro & Küche' user:anna)\" = p2 ]"
check "one for a Paperless inbox" "[ \"\$(run add 'Paperless' inbox:u_anna)\" = p3 ]"
check "refused: the same name, no name, a name that is too long" "run add PrinterJan share:prints | grep -q 'this name' && run add '' share:prints | grep -q '1 to 63' && run add \"\$(printf '%064d' 1)\" share:prints | grep -q '1 to 63'"
check "refused: characters a shell would read" "run add 'a\$(id)' share:prints | grep -q 'not allowed' && run add \"a'b\" share:prints | grep -q 'not allowed' && run add \"\$(printf 'a\\nb')\" share:prints | grep -q 'not allowed'"
check "refused: a vault, an unknown share, an account without a folder" "run add x share:tresor | grep -q 'not into a vault' && run add x share:nope | grep -q 'unknown target' && run add x user:bert | grep -q 'no personal folder' && run add x user:nobody_here | grep -q 'there is no user'"
check "nothing runs while switched off" "[ \"\$(st running)\" = 0 ] && ! ls $T/etc/avahi/services/*.service >/dev/null 2>&1"
run start
check "switched on: every printer runs, on a port of its own" "[ \"\$(st running)\" = 1 ] && [ \"\$(run status | grep -c '^printer=.*|1|[0-9]')\" = 3 ] && run status | grep -q '^printer=p2|Büro & Küche|user:anna|$((PORT + 1))|1|'"
run status | sed -n 's/^printer=\(p[0-9]\).*|\([0-9]*\)$/      memory of \1: \2 kB/p'
check "announced for AirPrint, well-formed" "python3 -c 'import sys, xml.dom.minidom as m; d=m.parse(sys.argv[1]); assert d.getElementsByTagName(\"name\")[0].firstChild.data==\"Büro & Küche\"' $T/etc/avahi/services/shareos-pdfprinter-p2.service && grep -q '_universal._sub._ipp._tcp' $T/etc/avahi/services/shareos-pdfprinter-p1.service && grep -q '<port>$PORT</port>' $T/etc/avahi/services/shareos-pdfprinter-p1.service && grep -q 'pdl=.*application/pdf' $T/etc/avahi/services/shareos-pdfprinter-p1.service && grep -qE 'UUID=[0-9a-f-]{36}' $T/etc/avahi/services/shareos-pdfprinter-p1.service"
ipp $PORT attributes > "$T/attr"
check "it says what it can do" "grep -q '^printer-name=PrinterJan' $T/attr && grep -q 'image/urf' $T/attr && grep -q 'image/pwg-raster' $T/attr && grep -q 'RS300' $T/attr"
uuid() { sed -n 's/.*UUID=\([0-9a-f-]*\).*/\1/p' "$T/etc/avahi/services/shareos-pdfprinter-$1.service"; }
u1=$(uuid p1)
check "an identifier of its own for every printer, the same in both places" "[ -n '$u1' ] && [ $u1 != \$(uuid p2) ] && [ \$(uuid p2) != \$(uuid p3) ] && ! echo $u1 | grep -q 00000000 && grep -q '^printer-uuid=urn:uuid:$u1' $T/attr"
check "A4 is the default, A5 and 10x15 are loaded, Letter can be chosen" "grep -q '^media-default=iso_a4_210x297mm' $T/attr && grep -q '^media-ready=iso_a4_210x297mm,iso_a5_148x210mm,na_index-4x6_4x6in' $T/attr && grep '^media-supported=' $T/attr | grep -q na_letter"
check "systems that show the model: the name is in it, the maker once" "grep -q 'ty=ShareOS PDF Printer (PrinterJan)' $T/etc/avahi/services/shareos-pdfprinter-p1.service && grep -q 'usb_MFG=ShareOS<' $T/etc/avahi/services/shareos-pdfprinter-p1.service && grep -q 'usb_MDL=PDF Printer (PrinterJan)<' $T/etc/avahi/services/shareos-pdfprinter-p1.service"
for x in -sm '' -lg; do curl -s -o "$T/icon$x.png" "http://127.0.0.1:$PORT/icon$x.png"; done
check "the picture of the printer is ours, in three sizes" "cmp $T/icon-sm.png '$TOP/package/shareos-ippeveprinter/src/printer-sm.png' && cmp $T/icon.png '$TOP/package/shareos-ippeveprinter/src/printer.png' && cmp $T/icon-lg.png '$TOP/package/shareos-ippeveprinter/src/printer-lg.png'"
check "no fetching of addresses (Print-URI 3, Send-URI 7)" "! grep '^operations' $T/attr | grep -qE '[=,](3|7)(,|\$)' && ipp $PORT print-uri file:///etc/passwd | grep -q 0x5"
check "no web page with everybody's print jobs" "[ \"\$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:$PORT/)\" = 404 ]"

# --- printing
D=$T/mnt/data/prints
raster urf rgb 2 > "$T/a.urf"; raster pwg gray 1 > "$T/a.pwg"; raster pwg black 1 300 > "$T/b.pwg"
"$T/app/bin/print2pdf" "$T/a.pwg" "$T/a.pdf" >/dev/null
check "a PDF: stored unchanged, with time and title in the name" "[ \"\$(ipp $PORT print 'Rechnung.pdf' application/pdf $T/a.pdf)\" = completed ] && ls $D | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{4} Rechnung\.pdf\$' && cmp $T/a.pdf $D/*Rechnung.pdf"
check "Apple raster with two pages" "[ \"\$(ipp $PORT print 'Foto' image/urf $T/a.urf)\" = completed ] && grep -aq '/Count 2 ' $D/*Foto.pdf"
check "PWG raster, gray" "[ \"\$(ipp $PORT print 'Grau' image/pwg-raster $T/a.pwg)\" = completed ] && '$TOP/tests/check-pdf.py' $D/*Grau.pdf 210 297"
check "PWG raster, black" "[ \"\$(ipp $PORT print 'Schwarz' image/pwg-raster $T/b.pwg)\" = completed ] && '$TOP/tests/check-pdf.py' $D/*Schwarz.pdf"
check "the format is found without being told" "[ \"\$(ipp $PORT print 'Auto' application/octet-stream $T/a.urf)\" = completed ] && [ -s $D/*Auto.pdf ]"
check "the same title twice: both are kept" "ipp $PORT print 'Foto' image/urf $T/a.urf >/dev/null && [ \"\$(ls $D | grep -c Foto)\" = 2 ]"
check "a title with a path and other nasty things" "ipp $PORT print '../../etc/x:y*z\"\$(id)' application/pdf $T/a.pdf >/dev/null && ls $D | grep -qE '^[0-9 -]+ etc x y z \\\$\(id\)\.pdf\$'"
check "a long title: cut, no half letter" "ipp $PORT print \"\$(python3 -c 'print(\"ü\"*150)')\" application/pdf $T/a.pdf >/dev/null && ls $D | python3 -c 'import sys; sys.exit(not any(l.strip().endswith(\"ü\"*39+\".pdf\") for l in open(0, encoding=\"utf-8\", errors=\"strict\")))'"
check "no title: the name of the printer" "ipp $PORT print '' application/pdf $T/a.pdf >/dev/null && ls $D | grep -qE '^[0-9-]+ [0-9]{4} PrinterJan\.pdf\$' && ! ls $D | grep -q Untitled"
check "into a personal folder: only its owner may read it" "[ \"\$(ipp $((PORT + 1)) print 'Brief' application/pdf $T/a.pdf)\" = completed ] && [ \"\$(stat -c %a $T/mnt/data/home/anna/*Brief.pdf)\" = 600 ]"
check "into a Paperless inbox" "[ \"\$(ipp $((PORT + 2)) print 'Beleg' application/pdf $T/a.pdf)\" = completed ] && [ -s $T/mnt/data/home/anna/Paperless/*Beleg.pdf ]"
n=$(ls "$D" | wc -l)
head -c 700 "$T/a.pwg" > "$T/cut"; head -c 5000 /dev/urandom > "$T/junk"
check "damaged data: the job fails, no file" "ipp $PORT print Kaputt image/pwg-raster $T/cut | grep -q aborted && ipp $PORT print Muell image/urf $T/junk | grep -q aborted && [ \"\$(ls $D | wc -l)\" = $n ]"
mv "$D" "$D.x"
check "the folder is gone: the job fails" "ipp $PORT print Weg application/pdf $T/a.pdf | grep -q aborted"
mv "$D.x" "$D"
check "nothing is left behind" "[ -z \"\$(find $T/mnt/apps/.shareos/pdfprinter -type f ! -name announce)\" ] && [ -z \"\$(ls -A $D | grep '^\.')\" ]"
check "the log says what came: format, size, pages" "grep -qE 'PrinterJan: image/urf, [0-9]+ bytes, pages: 2 -> share:prints .*Foto.pdf' $T/tmp/shareos-pdfprinter/messages && grep -qE 'application/pdf, [0-9]+ bytes -> share:prints .*Rechnung.pdf' $T/tmp/shareos-pdfprinter/messages"

# --- changes
check "refused: changing to a taken name, to an unknown place, a printer that is not there" "run change p1 Paperless share:prints | grep -q 'this name' && run change p1 PrinterJan share:nope | grep -q 'unknown target' && run change p9 x share:prints | grep -q 'no such printer'"
b=$(cat "$T/tmp/shareos-pdfprinter/p3.pid")
run change p1 'Drucker eins' user:anna
check "another name and place: at once, same port and identifier, the others go on" "run status | grep -q '^printer=p1|Drucker eins|user:anna|$PORT|1|' && [ \"\$(uuid p1)\" = $u1 ] && [ \"\$(cat $T/tmp/shareos-pdfprinter/p3.pid)\" = $b ] && grep -q '<name>Drucker eins</name>' $T/etc/avahi/services/shareos-pdfprinter-p1.service && [ \"\$(ipp $PORT print Neu application/pdf $T/a.pdf)\" = completed ] && [ -s $T/mnt/data/home/anna/*Neu.pdf ]"
SHAREOS_PDFPRINTER_LATER=1 run change p1 PrinterJan share:prints
check "from the web interface: the settings first, the programs with apply" "grep -q 'Drucker eins' $T/etc/avahi/services/shareos-pdfprinter-p1.service && run apply && grep -q '<name>PrinterJan</name>' $T/etc/avahi/services/shareos-pdfprinter-p1.service && [ \"\$(st busy)\" = 0 ]"
sed -i '/option uuid/d' "$T/etc/config/pdfprinter"
run apply
check "a printer of the first test version gets an identifier" "[ \"\$(grep -c 'option uuid' $T/etc/config/pdfprinter)\" = 3 ] && ! grep -q 00000000 $T/etc/avahi/services/shareos-pdfprinter-p1.service"
a=$(cat "$T/tmp/shareos-pdfprinter/p1.pid")
check "one is removed: the others go on" "run remove p2 && [ ! -f $T/etc/avahi/services/shareos-pdfprinter-p2.service ] && [ \"\$(cat $T/tmp/shareos-pdfprinter/p1.pid)\" = $a ] && ! ipp $((PORT + 1)) attributes 2>/dev/null"
check "refused: removing what is not there" "run remove p9 | grep -q 'no such printer' && run remove main | grep -q 'no such printer'"
run stop
check "switched off: nothing runs, nothing is announced" "[ \"\$(st running)\" = 0 ] && ! run status | grep -q '|1|[0-9]' && ! ls $T/etc/avahi/services/*.service >/dev/null 2>&1 && ! pgrep -f '$T/app/bin/ippeveprinter' >/dev/null"

echo; echo "$pass passed, $failed failed"
[ "$failed" = 0 ]

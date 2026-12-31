#!/bin/bash
#
# Tests the texts of the box (usr/share/shareos/texts.uc): a tool reports an
# error as its kind and its values – "disk-held disk=sda by=md0" – and the box
# makes the sentence in its language. Tested through the helper shareos-text
# (what a shell tool calls) and through shareos-notify (a message that carries
# an error), on a fake root with the host ucode and a small file of texts.
#
#   LD_LIBRARY_PATH=<hostroot>/lib tests/test-texts.sh <hostroot>/bin
#
set -u
BIN=${1:?path to the host ucode/uci binaries}
TOP=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
R=$T/root; mkdir -p "$R/etc/config"
cp "$TOP/src/shareos-core/etc/config/shareos" "$R/etc/config/"
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; echo "      ${3:-}"; failed=$((failed+1)); fi; }
TAB=$(printf '\t')
cat > "$T/texts.json" <<'EOF'
{
	"en": {
		"disk-held": ["{disk} is still in use by {by} – restart the box and try again."],
		"mkfs-failed": ["Creating the file system ({fs}) on {dev} failed. {detail}"],
		"no-disks": ["No disks given."],
		"only-english": ["Only in English: {x}"],
		"job-failed": ["Storage job failed", "{@error}"],
		"check-needed": ["Volume {name}: check needed", "On this drive: {@reason}. Named: {reason}"],
		"reason-errors": ["errors are recorded in the file system"],
		"vol-full": ["Volume “{name}” {used} % full", "Free some space."],
		"app-needs": ["“{app}” is needed and could not be installed: {@error}"]
	},
	"de": {
		"disk-held": ["{disk} wird noch von {by} benutzt – die Box neu starten und es noch einmal versuchen."],
		"mkfs-failed": ["Das Dateisystem ({fs}) auf {dev} konnte nicht angelegt werden. {detail}"],
		"no-disks": ["Keine Platten angegeben."],
		"job-failed": ["Speicher-Auftrag fehlgeschlagen", "{@error}"],
		"check-needed": ["Laufwerk {name}: Prüfung nötig", "Auf diesem Laufwerk: {@reason}. Genannt: {reason}"],
		"reason-errors": ["im Dateisystem sind Fehler vermerkt"],
		"vol-full": ["Laufwerk „{name}“ zu {used} % voll", "Bitte Platz schaffen."],
		"app-needs": ["„{app}“ wird gebraucht und ließ sich nicht installieren: {@error}"]
	}
}
EOF
export SHAREOS_TEXTS=$T/texts.json
# no options with a dash: ucode takes those for its own, also behind the script
UC() { SHAREOS_ROOT=$R SHAREOS_NOTIFY_DRY=1 "$BIN/ucode" -L "$(dirname "$BIN")/lib/ucode" -S "$TOP/src/shareos-core/usr/sbin/$1" "${@:2}" 2>&1; }
X() { UC shareos-text "$@"; }
N() { UC shareos-notify "$@"; }
U="$BIN/uci -c $R/etc/config"
js() { python3 -c "import json,sys; d=json.loads(sys.stdin.read().strip().splitlines()[-1]); sys.exit(0 if ($1) else 1)"; }

# --- shareos-text: the sentence of a kind ------------------------------------
o=$(X say disk-held disk=sda by=md0)
check "a kind with its values: the English sentence (the box is English)" "[ \"\$o\" = 'sda is still in use by md0 – restart the box and try again.' ]" "$o"
$U set shareos.ui.lang=de; $U commit shareos
o=$(X say disk-held disk=sda by=md0)
check "box in German: the German sentence" "[ \"\$o\" = 'sda wird noch von md0 benutzt – die Box neu starten und es noch einmal versuchen.' ]" "$o"
o=$(SHAREOS_LANG=en X say disk-held disk=sda by=md0)
check "SHAREOS_LANG=en: English whatever the language of the box (the log)" "[ \"\$o\" = 'sda is still in use by md0 – restart the box and try again.' ]" "$o"
o=$(X say only-english x=1)
check "a kind the language has no text for: English" "[ \"\$o\" = 'Only in English: 1' ]" "$o"
o=$(X say mkfs-failed fs=ext4 dev=/dev/md0 "detail=mke2fs: Device size reported to be zero")
check "a value with spaces" "[ \"\$o\" = 'Das Dateisystem (ext4) auf /dev/md0 konnte nicht angelegt werden. mke2fs: Device size reported to be zero' ]" "$o"
o=$(X say mkfs-failed fs=ext4 dev=/dev/md0 detail=)
check "an empty value leaves no space at the end" "[ \"\$o\" = 'Das Dateisystem (ext4) auf /dev/md0 konnte nicht angelegt werden.' ]" "$o"
o=$(X say no-disks)
check "a kind without values" "[ \"\$o\" = 'Keine Platten angegeben.' ]" "$o"
o=$(X say not-known-yet disk=sda why=later)
check "a kind without a text (a tool newer than the texts): the kind and its values" "[ \"\$o\" = 'not-known-yet disk=sda why=later' ]" "$o"
o=$(X say disk-held "disk=sda${TAB}by=md0")
check "a value never carries a tab into the sentence" "! printf '%s' \"\$o\" | grep -q \"\$TAB\"" "$o"

# the line a tool hands to a program: kind and values, apart by tabs
o=$(X line "disk-held${TAB}disk=sda${TAB}by=md0")
check "line: the sentence of an error line" "[ \"\$o\" = 'sda wird noch von md0 benutzt – die Box neu starten und es noch einmal versuchen.' ]" "$o"
o=$(X line "mkfs-failed${TAB}fs=ext4${TAB}dev=/dev/md0${TAB}detail=bad superblock: try again")
check "line: a value with spaces and a colon" "[ \"\$o\" = 'Das Dateisystem (ext4) auf /dev/md0 konnte nicht angelegt werden. bad superblock: try again' ]" "$o"
o=$(X line "rclone: failed to copy: quota exceeded")
check "line: a text that is no kind stays as it is" "[ \"\$o\" = 'rclone: failed to copy: quota exceeded' ]" "$o"
o=$(X line "failed")
check "line: one word that is no known kind stays as it is" "[ \"\$o\" = 'failed' ]" "$o"
o=$(X json "disk-held${TAB}disk=sda${TAB}by=md0")
check "json: sentence, kind and values (for the page)" "echo '$o' | js \"d['text'].startswith('sda wird noch von md0') and d['kind']=='disk-held' and d['args']=={'disk':'sda','by':'md0'}\"" "$o"
o=$(X json "rclone: quota exceeded")
check "json: a text that is no kind has no kind" "echo '$o' | js \"d=={'text':'rclone: quota exceeded'}\"" "$o"

# --- a message that carries an error -----------------------------------------
$U set shareos.ui.lang=en; $U commit shareos
N send error storage storage-job job-failed "error=disk-held${TAB}disk=sda${TAB}by=md0" >/dev/null
L=$(N list)
check "{@error}: the error of a job is a text of its own, with its values" "echo '$L' | js \"d['items'][0]['text']=='sda is still in use by md0 – restart the box and try again.'\"" "$L"
$U set shareos.ui.lang=de; $U commit shareos
L=$(N list)
check "… and follows the language of the box afterwards" "echo '$L' | js \"d['items'][0]['title']=='Speicher-Auftrag fehlgeschlagen' and d['items'][0]['text'].startswith('sda wird noch von md0 benutzt')\"" "$L"
N delete all >/dev/null
N send error storage storage-job job-failed "error=mdadm: cannot open /dev/sda2: Device or resource busy" >/dev/null
L=$(N list)
check "{@error} with a text that is no kind: shown as it is" "echo '$L' | js \"d['items'][0]['text']=='mdadm: cannot open /dev/sda2: Device or resource busy'\"" "$L"
N delete all >/dev/null
N send warn storage fsck-data check-needed name=data reason=reason-errors >/dev/null
L=$(N list)
check "{@reason}: the value is looked up; {reason}: it is shown as it is" "echo '$L' | js \"d['items'][0]['text']=='Auf diesem Laufwerk: im Dateisystem sind Fehler vermerkt. Genannt: reason-errors'\"" "$L"
N delete all >/dev/null
# a message stored by 0.4.0-beta.7 marked such a value with "@"
N send warn storage fsck-data check-needed name=data reason=@reason-errors >/dev/null
L=$(N list)
check "a value stored as \"@kind\" (0.4.0-beta.7) is still looked up" "echo '$L' | js \"d['items'][0]['text'].startswith('Auf diesem Laufwerk: im Dateisystem sind Fehler vermerkt.')\"" "$L"
N delete all >/dev/null
# what somebody wrote is never taken for a kind: {name} is not looked up
N send warn storage vol-full-x vol-full name=@vol-full used=91 >/dev/null
L=$(N list)
check "a value of {name} that looks like a reference stays as it is" "echo '$L' | js \"d['items'][0]['title']=='Laufwerk „@vol-full“ zu 91 % voll'\"" "$L"

# --- a ucode tool reports its errors that way (failure() of texts.uc) ---------
# what it prints as JSON: the sentence in the language of the box, the kind and
# the values; a value can be an error itself or what another program said
cat > "$T/tool.uc" <<EOF
import { failure, line_of, shown } from '$TOP/src/shareos-core/usr/share/shareos/texts.uc';
const what = ARGV[0];
let e = failure('disk-held', { disk: 'sda', by: 'md0' });
if (what == 'one') print(sprintf('%J\\n', e));
else if (what == 'nested') print(sprintf('%J\\n', failure('app-needs', { app: 'ffmpeg', error: e })));
else if (what == 'foreign') print(sprintf('%J\\n', failure('app-needs', { app: 'ffmpeg', error: 'curl: (6) no host' })));
else if (what == 'line') print(line_of(e), '\\n');
else if (what == 'shown') print(sprintf('%J\\n', shown({ state: 'error', id: 'x', error: 'old sentence', error_kind: 'disk-held', error_args: { disk: 'sdb', by: 'md1' } })));
else if (what == 'shown-old') print(sprintf('%J\\n', shown({ state: 'error', error: 'a sentence of an older version' })));
else if (what == 'unknown') print(sprintf('%J\\n', failure('not-in-texts', { a: 1 })));
EOF
T1() { SHAREOS_ROOT=$R "$BIN/ucode" -L "$(dirname "$BIN")/lib/ucode" -S "$T/tool.uc" "$@" 2>&1; }
$U set shareos.ui.lang=en; $U commit shareos
o=$(T1 one)
check "failure(): the English sentence, the kind and the values" "echo '$o' | js \"d=={'error':'sda is still in use by md0 – restart the box and try again.','error_kind':'disk-held','error_args':{'disk':'sda','by':'md0'}}\"" "$o"
$U set shareos.ui.lang=de; $U commit shareos
o=$(T1 one)
check "failure(): box in German – the German sentence" "echo '$o' | js \"d['error'].startswith('sda wird noch von md0 benutzt') and d['error_kind']=='disk-held'\"" "$o"
o=$(T1 nested)
check "an error as the value of another: both in the language of the box" "echo '$o' | js \"d['error']=='„ffmpeg“ wird gebraucht und ließ sich nicht installieren: sda wird noch von md0 benutzt – die Box neu starten und es noch einmal versuchen.' and d['error_args']['error']['error_kind']=='disk-held'\"" "$o"
o=$(T1 foreign)
check "what another program said as the value: shown as it is" "echo '$o' | js \"d['error'].endswith('installieren: curl: (6) no host')\"" "$o"
o=$(T1 line)
check "line_of(): kind and values apart by tabs (for shareos-notify and the shell)" "[ \"\$o\" = \"disk-held${TAB}by=md0${TAB}disk=sda\" ]" "$o"
o=$(T1 shown)
check "shown(): an error kept in a file is said in the language of today" "echo '$o' | js \"d['error'].startswith('sdb wird noch von md1 benutzt') and d['state']=='error' and d['id']=='x'\"" "$o"
o=$(T1 shown-old)
check "shown(): a sentence of an older version stays as it is" "echo '$o' | js \"d=={'state':'error','error':'a sentence of an older version'}\"" "$o"
o=$(T1 unknown)
check "a kind there is no text for: its name and values, still a kind" "echo '$o' | js \"d['error']=='not-in-texts a=1' and d['error_kind']=='not-in-texts'\"" "$o"
$U set shareos.ui.lang=de; $U commit shareos

# --- a shell tool reports its errors that way (usr/lib/shareos/err.sh) ---------
# with the real texts of the box from here on (built from po/)
"$TOP/src/shareos-core/build-parts.sh"
unset SHAREOS_TEXTS
ERR=$TOP/src/shareos-core/usr/lib/shareos/err.sh
o=$(sh -c ". $ERR; err_line mkfs-failed fs=ext4 dev=/dev/md0 'detail=bad superblock
try again'")
check "err_line: kind and values apart by tabs, in one line" "[ \"\$o\" = \"mkfs-failed${TAB}fs=ext4${TAB}dev=/dev/md0${TAB}detail=bad superblock try again\" ]" "$o"
o=$(sh -c ". $ERR; err_plain \"\$(err_line disk-held disk=sda by=md0)\"")
check "err_plain: the same with spaces, for the log" "[ \"\$o\" = 'disk-held disk=sda by=md0' ]" "$o"
o=$(sh -c ". $ERR; fail disk-held disk=sda by=md0" 2>&1 >/dev/null)
check "fail: to a program the line, on the error output" "[ \"\$o\" = \"error: disk-held${TAB}disk=sda${TAB}by=md0\" ]" "$o"

# the tools themselves, with an input they refuse before they touch a disk
ST=$TOP/src/shareos-core/usr/sbin/shareos-storage; USB=$TOP/src/shareos-core/usr/sbin/shareos-usb
o=$(cd "$T" && sh "$ST" adopt 'Bad Name' sda1 2>&1 >/dev/null); rc=$?
check "shareos-storage: an invalid name is the error name-invalid with the name, exit 1" "[ $rc = 1 ] && [ \"\$o\" = \"error: name-invalid${TAB}name=Bad Name\" ]" "$rc $o"
line=${o#error: }
$U set shareos.ui.lang=de; $U commit shareos
o=$(X line "$line")
check "… and the box says it in German" "[ \"\$o\" = 'Ungültiger Name „Bad Name“ – Kleinbuchstaben a–z, Ziffern und _, höchstens 16 Zeichen, nicht mit _ beginnend.' ]" "$o"
o=$(cd "$T" && sh "$USB" eject sda 2>&1 >/dev/null); rc=$?
check "shareos-usb: a disk that is no USB drive is the error not-usb, exit 1" "[ $rc = 1 ] && [ \"\$o\" = \"error: not-usb${TAB}disk=sda\" ]" "$rc $o"
o=$(cd "$T" && sh "$ST" check 'no such' 2>&1 >/dev/null); rc=$?
check "shareos-storage check: an unknown volume, exit 2" "[ $rc = 2 ] && [ \"\$o\" = \"error: vol-unknown${TAB}name=no such\" ]" "$rc $o"
# every error of the catalog has its sentence in every language of the box
o=$(python3 - "$TOP" <<'PY'
import json, sys
top = sys.argv[1]
cat = json.load(open(top + '/tools/i18n/catalog.json', encoding='utf-8'))
texts = json.load(open(top + '/src/shareos-core/usr/share/shareos/texts.json', encoding='utf-8'))
langs = [l['code'] for l in json.load(open(top + '/po/languages.json', encoding='utf-8'))]
bad = [f'{l}:{k}' for l in langs for k, e in cat['errors'] if not texts.get(l, {}).get(k, [''])[0] or (l != 'en' and texts[l][k][0] == e)]
print(len(cat['errors']), len(langs), ' '.join(bad))
PY
)
check "every error has its sentence in every language (216 errors, 11 languages)" "[ \"\$o\" = '216 11 ' ]" "$o"

# --- the rpcd plugin hands the sentence to the page ----------------------------
# tool_error() of the plugin with the texts of the box; the import of the
# plugin is relative to its file, here the file is named
PLUGIN=$TOP/src/shareos-core/usr/share/rpcd/ucode/shareos.uc
{
	echo "import { error_of } from '$TOP/src/shareos-core/usr/share/shareos/texts.uc';"
	sed -n '/^function line_error(/,/^}/p; /^function tool_error(/,/^}/p; /^function kind_error(/p' "$PLUGIN"
	cat <<'UC'
let r = {};
r.kind = tool_error("ERROR: disk-held disk=sda by=md0\nerror: disk-held\tdisk=sda\tby=md0\n");
r.text = tool_error("error: rclone: quota exceeded\n");
r.bare = tool_error("mdadm: cannot open /dev/sda2\n");
r.none = tool_error("", "adopt failed");
r.job = line_error("mkfs-failed\tfs=ext4\tdev=/dev/md0\tdetail=");
r.own = kind_error('not-usb', 'disk=sda');
print(sprintf('%J\n', r));
UC
} > "$T/plugin.uc"
grep -q '^function tool_error' "$T/plugin.uc" || { echo "tool_error not found in shareos.uc"; exit 1; }
o=$(SHAREOS_ROOT=$R "$BIN/ucode" -L "$(dirname "$BIN")/lib/ucode" "$T/plugin.uc" 2>&1)
check "plugin: the error of a tool becomes the sentence, with its kind and values" "echo '$o' | js \"d['kind']=={'error':'sda wird noch von md0 benutzt (RAID oder eine andere Firmware) – die Box neu starten und es noch einmal versuchen.','error_kind':'disk-held','error_args':{'disk':'sda','by':'md0'}}\"" "$o"
check "plugin: a text that is no kind is handed on as it is" "echo '$o' | js \"d['text']=={'error':'rclone: quota exceeded'} and d['bare']=={'error':'mdadm: cannot open /dev/sda2'}\"" "$o"
check "plugin: no output at all: the fallback" "echo '$o' | js \"d['none']=={'error':'adopt failed'}\"" "$o"
check "plugin: the error of a job (job file) – an empty value leaves no gap" "echo '$o' | js \"d['job']['error']=='Das Dateisystem (ext4) auf /dev/md0 konnte nicht angelegt werden.' and d['job']['error_kind']=='mkfs-failed'\"" "$o"
check "plugin: an error it reports itself, the same way" "echo '$o' | js \"d['own']=={'error':'sda ist kein USB-Laufwerk.','error_kind':'not-usb','error_args':{'disk':'sda'}}\"" "$o"
check "the plugin imports the texts relative to its own file" "grep -q \"^import { error_of, shown } from '../../shareos/texts.uc';\" '$PLUGIN'"

echo "$pass passed, $failed failed"
[ $failed = 0 ]

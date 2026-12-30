#!/bin/bash
#
# Tests shareos-notify (messages, dedup, checks, delivery commands) on a
# fake root with the host ucode; deliveries are printed (SHAREOS_NOTIFY_DRY).
#
#   LD_LIBRARY_PATH=<hostroot>/lib tests/test-notify.sh <hostroot>/bin
#
set -u
BIN=${1:?path to the host ucode/uci binaries}
TOP=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
R=$T/root; mkdir -p "$R/etc/config" "$R/proc" "$R/tmp/sys" "$R/tmp/shareos-storage" "$R/tmp/shareos-update"
cp "$TOP/src/shareos-core/etc/config/shareos" "$TOP/src/shareos-core/etc/config/storage" "$R/etc/config/"
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; echo "      ${3:-}"; failed=$((failed+1)); fi; }
# the texts of the messages in every language: built from po/ (not kept in
# the repository)
"$TOP/src/shareos-core/build-parts.sh"
export SHAREOS_TEXTS=$TOP/src/shareos-core/usr/share/shareos/texts.json
N() { SHAREOS_ROOT=$R SHAREOS_NOTIFY_DRY=1 "$BIN/ucode" -L "$(dirname "$BIN")/lib/ucode" -S "$TOP/src/shareos-core/usr/sbin/shareos-notify" "$@" 2>&1; }
U="$BIN/uci -c $R/etc/config"
js() { python3 -c "import json,sys; d=json.loads(sys.stdin.read().strip().splitlines()[-1]); sys.exit(0 if ($1) else 1)"; }

o=$(N send warn storage test-1 'Titel' 'Title' 'Text' 'Text en'); check "send stores a message" "echo '$o' | js \"d['ok'] and d['sent']\"" "$o"
o=$(N send warn storage test-1 'Titel' 'Title'); check "same key again: counted, not sent again" "echo '$o' | js \"d['ok'] and not d['sent']\" && N list | js \"len(d['items'])==1 and d['items'][0]['count']==2 and d['unread']==1\"" "$o"
m1=$(stat -c %Y.%s "$R/etc/shareos/notifications.json"); sleep 1
o=$(N send warn storage test-1 'Titel' 'Title'); check "same message again within an hour: the list in the flash is not rewritten" "[ \"\$(stat -c %Y.%s $R/etc/shareos/notifications.json)\" = '$m1' ] && N list | js \"d['items'][0]['count']==2\"" "$o"
o=$(N send oops storage x T T); check "invalid level rejected" "echo '$o' | grep -q usage" "$o"
N clear test-1 >/dev/null
o=$(N send warn storage test-1 'Titel' 'Title'); check "after clear: a new message" "N list | js \"len(d['items'])==2 and d['unread']==1\"" "$o"
id=$(N list | python3 -c 'import json,sys; print(json.load(sys.stdin)["items"][0]["id"])')
N read "$id" >/dev/null; check "read marks it" "N list | js \"d['unread']==0\""
N delete all >/dev/null; check "delete all" "N list | js \"d['items']==[]\""

# A message of the box is a kind (vol-full) with its values: the text is made
# when it is shown or sent, in the language of the box – every language of the
# interface, not German and English only.
o=$(N send warn storage vol-full-daten vol-full name=daten used=91); check "a message by its kind and values" "echo '$o' | js \"d['ok'] and d['sent']\"" "$o"
L=$(N list)
check "box in English: the English text with the values" "echo '$L' | js \"d['items'][0]['title']=='Volume “daten” 91 % full' and d['items'][0]['text']=='Please free some space or move old files.'\"" "$L"
check "the list still has the German and the English text under their old names" "echo '$L' | js \"d['items'][0]['title_de']=='Laufwerk „daten“ zu 91 % voll' and d['items'][0]['title_en']=='Volume “daten” 91 % full' and d['items'][0]['text_de'].startswith('Bitte Platz')\"" "$L"
$U set shareos.ui=ui; $U set shareos.ui.lang=de; $U commit shareos
check "box in German: the German text" "N list | js \"d['items'][0]['title']=='Laufwerk „daten“ zu 91 % voll'\""
$U set shareos.ui.lang=fr; $U commit shareos
L=$(N list)
check "box in French: a French text, not the English one" "echo '$L' | js \"'daten' in d['items'][0]['title'] and '91' in d['items'][0]['title'] and d['items'][0]['title'] not in (d['items'][0]['title_en'], d['items'][0]['title_de']) and d['items'][0]['text']!=d['items'][0]['text_en']\"" "$L"
$U set shareos.ui.lang=xx; $U commit shareos
check "a language without texts: English" "N list | js \"d['items'][0]['title']=='Volume “daten” 91 % full'\""
$U set shareos.ui.lang=de; $U commit shareos
o=$(N send warn storage fsck-daten fsck-needed name=daten fs=ext3 reason=@fsck-reason-errors)
L=$(N list)
check "a value that is a text of its own (@kind) comes in the language, too" "echo '$L' | js \"'Im Dateisystem sind Fehler vermerkt (ext3)' in d['items'][0]['text'] and 'errors are recorded in the file system' in d['items'][0]['text_en'] and 'shareos-storage check daten' in d['items'][0]['text']\"" "$L"
o=$(N send warn cloud cloud-fotos cloud-failed job=fotos 'error=rclone: quota = exceeded'); check "a value may hold blanks and = (what rclone said stays as it is)" "N list | js \"d['items'][0]['title']=='Cloud-Sync „fotos“ fehlgeschlagen' and d['items'][0]['text']=='rclone: quota = exceeded'\"" "$o"
o=$(N send warn storage x vol-full name=daten 'used=9 1' bad); check "an argument that is not name=value is rejected" "echo '$o' | grep -q usage" "$o"
# A kind is known by its shape – a word of small letters and dashes with
# nothing but name=value behind it –, also when this box has no text for it:
# the file of the texts cannot be read, or a tool is newer than the texts. The
# message is kept as a kind and gets its text as soon as there is one.
one() { js "(lambda x: $2)([x for x in d['items'] if x['key']=='$1'][0])"; }
o=$( (export SHAREOS_TEXTS=$T/no-texts.json; N send warn storage vol-full-later vol-full name=later used=92) )
L=$( (export SHAREOS_TEXTS=$T/no-texts.json; N list) )
check "no texts on the box: the message names its kind and its values, not a value as its title" "echo '$L' | one vol-full-later \"x['title']=='vol-full' and 'name=later' in x['text'] and 'used=92' in x['text']\"" "$L"
L=$(N list)
check "the texts are back: the message has its text, in the language of the box" "echo '$L' | one vol-full-later \"x['title']=='Laufwerk „later“ zu 92 % voll'\"" "$L"
o=$(N send warn storage kind-newer disk-on-fire name=sda); L=$(N list)
check "a kind this version has no text for is kept as a kind" "echo '$L' | one kind-newer \"x['title']=='disk-on-fire' and x['text']=='name=sda'\"" "$L"
o=$(N send warn scripts one-word fehler error); L=$(N list)
check "a text of one word with a second text behind it is still a text given as it is" "echo '$L' | one one-word \"x['title']=='fehler' and x['title_en']=='error'\"" "$L"
o=$(N send warn scripts kind-like backup 'done=yes' 'Sicherung fertig'); L=$(N list)
check "a word with name=value and a sentence behind it is still a text given as it is" "echo '$L' | one kind-like \"x['title']=='backup' and x['text']=='Sicherung fertig'\"" "$L"
o=$(N send warn apps app-pinger-nas 'Pinger: NAS offline' 'Pinger: NAS offline' 'No answer' 'No answer'); check "a text given as it is (apps, own scripts) is kept as it is in every language" "N list | js \"d['items'][0]['title']=='Pinger: NAS offline' and d['items'][0]['text']=='No answer' and d['items'][0]['title_de']=='Pinger: NAS offline'\"" "$o"
$U set shareos.notify=notify; $U set shareos.notify.email=1; $U set shareos.notify.smtp_host=mail.example.org; $U set shareos.notify.mail_to=a@example.org; $U commit shareos
o=$(N send error storage vol-missing-daten vol-missing name=daten); check "e-mail in the language of the box" "echo \"\$o\" | grep -q 'Das Laufwerk ist nicht eingehängt'" "$o"
$U set shareos.ui.lang=en; $U set shareos.notify.email=0; $U commit shareos
N delete all >/dev/null

# delivery: nothing configured -> nothing sent; e-mail and ntfy
o=$(N send error storage k1 'A' 'A'); check "no channel switched on: nothing delivered" "! echo '$o' | grep -q '^deliver:'" "$o"
$U set shareos.notify=notify; $U set shareos.notify.email=1; $U set shareos.notify.smtp_host=mail.example.org; $U set shareos.notify.smtp_user=jan; $U set shareos.notify.smtp_pass=geheim
$U set shareos.notify.mail_to='a@example.org, b@example.org'; $U set shareos.notify.push=1; $U set shareos.notify.push_type=ntfy; $U set shareos.notify.push_url=https://ntfy.example.org/nas; $U commit shareos
o=$(N send error storage k2 'Äpfel' 'Apples' 'Text' 'Text'); check "e-mail over SMTP with STARTTLS to both recipients" "echo \"\$o\" | grep -q 'smtp://mail.example.org:587' && echo \"\$o\" | grep -q -- '--ssl-reqd' && echo \"\$o\" | grep -q 'mail-rcpt b@example.org' && echo \"\$o\" | grep -q 'Subject: =?UTF-8?B?' && echo \"\$o\" | grep -q -- '--netrc-file' && ! echo \"\$o\" | grep -q geheim" "$o"
check "ntfy push as JSON to the server with topic" "echo \"\$o\" | grep -q 'https://ntfy.example.org' && echo \"\$o\" | grep -q '\"topic\": \"nas\"' && echo \"\$o\" | grep -q '\"priority\": 5'" "$o"
o=$(N send info storage k3 'Info' 'Info'); check "info is below the default level warn: kept, not delivered" "! echo '$o' | grep -q '^deliver:'" "$o"
$U set shareos.notify.push_type=gotify; $U set shareos.notify.push_url=https://gotify.example.org; $U set shareos.notify.push_token=tok; $U set shareos.notify.email=0; $U commit shareos
o=$(N test); check "test message: Gotify with its key" "echo \"\$o\" | grep -q 'https://gotify.example.org/message' && echo \"\$o\" | grep -q 'X-Gotify-Key: tok'" "$o"
$U set shareos.notify.push_type=telegram; $U set shareos.notify.push_token=123456789:AAH-telegram_secret_token_abcdefgh; $U set shareos.notify.push_chat=-100123; $U commit shareos
o=$(N test); check "test message: Telegram bot, token not on the command line" "echo \"\$o\" | grep -q 'api.telegram.org/bot<token>/sendMessage' && echo \"\$o\" | grep -q '\"chat_id\": \"-100123\"' && ! echo \"\$o\" | grep -q 'telegram_secret'" "$o"
$U set shareos.notify.push_chat=; $U commit shareos
o=$(N test); check "Telegram without chat ID reported" "echo '$o' | grep -q 'notify-telegram-chat'" "$o"
$U set shareos.notify.push_chat=-100123; $U set shareos.notify.push_token=kaputt; $U commit shareos
o=$(N test); check "invalid Telegram token reported" "echo '$o' | grep -q 'notify-telegram-token'" "$o"
o=$(N telegram-chats); check "telegram-chats answers JSON" "echo '$o' | grep -q 'notify-telegram-token'" "$o"
$U set shareos.notify.push_type=gotify; $U set shareos.notify.push_url='ftp://x'; $U commit shareos
o=$(N test); check "invalid push address reported" "echo '$o' | grep -q 'invalid address'" "$o"
$U set shareos.notify.push=0; $U commit shareos
N delete all >/dev/null

# checks
printf 'md0 : active raid1 sda2[0]\n      3906886464 blocks super 1.2 [2/1] [U_]\n' > "$R/proc/mdstat"
echo 61000 > "$R/tmp/sys/temp1_input"
echo '{"time":1,"passed":true,"reallocated":8,"pending":0}' > "$R/tmp/shareos-storage/smart-sdb.json"
echo '{"check":{"update_available":true,"latest":"0.1.0-beta.9"}}' > "$R/tmp/shareos-update/state.json"
$U set storage.daten=volume; $U set storage.daten.enabled=1; $U commit storage
: > "$R/proc/mounts"
N check >/dev/null
L=$(N list)
check "check: degraded RAID is an error" "echo '$L' | js \"any(x['key']=='raid-md0' and x['level']=='error' for x in d['items'])\"" "$L"
check "check: missing volume, temperature, SMART, update" "echo '$L' | js \"{'vol-missing-daten','temp','smart-sdb','update-0.1.0-beta.9'} <= {x['key'] for x in d['items']}\"" "$L"
N check >/dev/null
check "check again: no duplicates" "N list | js \"len(d['items'])==5\""
printf 'BOARD_ID="unknown"\nBOARD_DEVTEST="1"\n' > "$R/tmp/sys/board.env"
N check >/dev/null
check "check: a devtest box gets the reminder with the device info" "N list | js \"any(x['key']=='devtest' and x['level']=='info' and 'deviceinfo' in x['text_en'] for x in d['items'])\""
N delete "$(N list | python3 -c 'import json,sys; print([x["id"] for x in json.load(sys.stdin)["items"] if x["key"]=="devtest"][0])')" >/dev/null; rm "$R/tmp/sys/board.env"
check "the reminder removed again, the other messages stay" "N list | js \"len(d['items'])==5\""
printf 'md0 : active raid1 sdb2[1] sda2[0]\n      3906886464 blocks super 1.2 [2/2] [UU]\n' > "$R/proc/mdstat"
echo 40000 > "$R/tmp/sys/temp1_input"
N check >/dev/null
check "check: RAID complete and cool again -> resolved" "N list | js \"all(x['resolved'] for x in d['items'] if x['key'] in ('raid-md0','temp'))\""
# SMART values with a rating (0.2.0-beta.12): reasons in the text, bad = error
echo '{"time":1,"passed":false,"reallocated":3920,"pending":24,"crc_errors":0,"life_left":null,"rating":"bad","reasons":["failed","attr_now:Reallocated_Sector_Ct","reallocated","pending"]}' > "$R/tmp/shareos-storage/smart-sdc.json"
echo '{"time":1,"passed":true,"ssd":true,"life_left":15,"crc_errors":3,"rating":"warn","reasons":["crc","wearing"]}' > "$R/tmp/shareos-storage/smart-sdd.json"
echo '{"time":1,"passed":true,"rating":"good","reasons":[]}' > "$R/tmp/shareos-storage/smart-sdb.json"
N check >/dev/null
L=$(N list)
check "SMART rating bad: error with the reasons" "echo '$L' | js \"any(x['key']=='smart-sdc' and x['level']=='error' and 'umgelagerte Sektoren: 3920' in x['text_de'] and 'Reallocated_Sector_Ct' in x['text_en'] for x in d['items'])\"" "$L"
check "SMART rating warn: SSD wear and CRC" "echo '$L' | js \"any(x['key']=='smart-sdd' and x['level']=='warn' and 'noch 15 %' in x['text_de'] and 'CRC' in x['text_en'] for x in d['items'])\"" "$L"
check "SMART good again: resolved" "echo '$L' | js \"all(x['resolved'] for x in d['items'] if x['key']=='smart-sdb')\"" "$L"

# SMART is read by the check itself: it has shareos-smart read every disk in a
# bay whose values are older than 6 hours. Not through rpcd – it answers one
# call at a time, and smartctl takes more than a second per disk.
cat > "$T/smart" <<EOF
#!/bin/sh
echo "\$*" >> "$T/smart.calls"
echo '{"time":2,"passed":false,"rating":"bad","reasons":["failed"]}' > "$R/tmp/shareos-storage/smart-sda.json"
EOF
chmod +x "$T/smart"
cat > "$T/ubus" <<EOF
#!/bin/sh
echo "\$*" >> "$T/ubus.calls"
EOF
chmod +x "$T/ubus"
rm -f "$R/tmp/shareos-storage/smart-sda.json"
SHAREOS_TEST_SMART="$T/smart" SHAREOS_TEST_UBUS="$T/ubus" N check >/dev/null
check "check has shareos-smart read the SMART values that are older than 6 hours" "[ \"\$(cat $T/smart.calls)\" = 'refresh 21600' ]" "$(cat "$T/smart.calls" 2>&1)"
check "and does not ask rpcd for them" "[ ! -s $T/ubus.calls ]" "$(cat "$T/ubus.calls" 2>&1)"
check "the freshly read values raise the message" "N list | js \"any(x['key']=='smart-sda' and x['level']=='error' and not x.get('resolved') for x in d['items'])\""

# temperature: a box with fan control and no fresh reading
echo 'BOARD_CONTROL="mcu"' > "$R/tmp/sys/board.env"
touch -d '10 minutes ago' "$R/tmp/sys/temp1_input"
N check >/dev/null
check "stale temperature on a box with fan control: error" "N list | js \"any(x['key']=='temp-sensor' and x['level']=='error' and not x.get('resolved') for x in d['items'])\""
touch "$R/tmp/sys/temp1_input"
N check >/dev/null
check "reading is back: resolved" "N list | js \"all(x['resolved'] for x in d['items'] if x['key']=='temp-sensor')\""
# the first reading of a start is stored before the clock is set (the RTC is
# read a moment later): its date is years old, but /tmp is not older than the uptime
N delete all >/dev/null
echo 32000 > "$R/tmp/sys/temp1_input"; touch -d '1970-01-01 01:00:16' "$R/tmp/sys/temp1_input"
echo '27.31 20.11' > "$R/proc/uptime"
N check >/dev/null
check "reading from before the clock was set, 27 s after the start: no message" "N list | js \"not any(x['key']=='temp-sensor' for x in d['items'])\""
echo '600.02 500.11' > "$R/proc/uptime"
N check >/dev/null
check "the same reading ten minutes after the start: error" "N list | js \"any(x['key']=='temp-sensor' and x['level']=='error' and not x.get('resolved') for x in d['items'])\""
rm -f "$R/proc/uptime"
echo 'BOARD_CONTROL="none"' > "$R/tmp/sys/board.env"; rm -f "$R/tmp/sys/temp1_input"
N delete all >/dev/null; N check >/dev/null
check "box without fan control and without a sensor: no message" "N list | js \"not any(x['key']=='temp-sensor' for x in d['items'])\""

# changed system files set aside by an update (overlay-set-aside.sh): said once
N delete all >/dev/null
mkdir -p "$R/overlay/replaced-0.4.0-beta.4/usr/sbin"; printf '/usr/sbin/shareos-ftp\n/usr/bin/foo\n' > "$R/overlay/replaced-0.4.0-beta.4/.list"
N check >/dev/null
check "set aside by an update: one warning naming the files and the folder" "N list | js \"[x['key'] for x in d['items'] if x['key'].startswith('set-aside')]==['set-aside-0.4.0-beta.4'] and any('/usr/sbin/shareos-ftp' in (x.get('text_en') or x.get('text') or str(x)) and '/overlay/replaced-0.4.0-beta.4' in str(x) for x in d['items'])\"" "$(N list)"
N delete all >/dev/null; N check >/dev/null
check "set aside: said only once" "N list | js \"not any(x['key'].startswith('set-aside') for x in d['items'])\""

# The error of a tool as a value of a message ({@error}): a kind with its
# values behind a tab – the message gets its sentence in every language. Last in
# this file: the list then holds a tab, which the "echo" of the checks above
# would not hand on as it is.
N delete all >/dev/null
o=$(N send warn cloud cloud-akten cloud-failed job=akten "error=cloud-rclone-exit$(printf '\t')code=3")
check "cloud-failed: the error of the tool is a kind – the message has its sentence in every language" "N list | js \"d['items'][0]['text_de']=='rclone endete mit einem Fehler (Exit-Code 3).' and d['items'][0]['text_en']=='rclone ended with an error (exit code 3).'\"" "$o $(N list)"
N delete all >/dev/null
o=$(N send warn network ddns-error ddns-failed "error=ddns-http$(printf '\t')code=500$(printf '\t')detail=oops")
check "ddns-failed: the same, with what the provider said behind the sentence" "N list | js \"d['items'][0]['text_de']=='System → Netzwerk → DynDNS: Der Anbieter antwortete mit HTTP 500. oops' and d['items'][0]['text_en']=='System → Network → DynDNS: The provider answered with HTTP 500. oops'\"" "$o $(N list)"
N delete all >/dev/null
o=$(N send warn storage snapshot-fotos snapshot-failed job=fotos "error=snapshot-target-drive$(printf '\t')target=backup")
check "snapshot-failed: the error of shareos-snapshot is a kind" "N list | js \"d['items'][0]['text_de']=='Das Ziellaufwerk ist nicht da (backup).' and d['items'][0]['text_en']=='The target drive is not there (backup).'\"" "$o $(N list)"

echo; echo "$pass passed, $failed failed"
[ $failed -eq 0 ]

#!/bin/bash
#
# Tests the uploads of the file browser (www/cgi-bin/files) and of the apps
# (www-apps/_shareos/cgi/file) against links planted in a folder: the part
# that is written first must never be a fixed name that a link could take
# (root would write through it), and saving a document must not write through
# a link that took the document's place. Runs both CGIs on the build host as
# root (the account of an admin's ticket).
#
#   tests/test-upload-links.sh
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
FILES=$TOP/src/shareos-core/www/cgi-bin/files
APPFILE=$TOP/src/shareos-core/www-apps/_shareos/cgi/file
T=$(mktemp -d); trap 'rm -rf "$T" /tmp/shareos-files/$TK /tmp/shareos-appfiles/$TK' EXIT
TK=0123456789abcdef$(printf '%016x' $$)
pass=0; fail=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass + 1)); else echo "FAIL  $1"; fail=$((fail + 1)); fi; }
mkdir -p /tmp/shareos-files /tmp/shareos-appfiles
exp=$(( $(date +%s) + 60 ))
ticket() {   # dir mode path [app]
	if [ "$1" = files ]; then printf '%s\nroot\n%s\n%s\nx\n' "$2" "$3" $exp > /tmp/shareos-files/$TK
	else printf '%s\nroot\n%s\n%s\napp\nx\n' "$2" "$3" $exp > /tmp/shareos-appfiles/$TK; fi
}
send() {   # script method body
	printf '%s' "$3" | REQUEST_METHOD=$2 CONTENT_LENGTH=${#3} QUERY_STRING=t=$TK sh "$1" 2>/dev/null
}
D=$T/share; mkdir -p $D
echo secret > $T/target

# file browser: links with the old fixed part names are left alone
ln -s $T/target $D/.new.txt.part
ln -s $T/missing $D/.new2.txt.part
ticket files put $D/new.txt
check "file browser: upload works" "send $FILES POST hello | grep -q '\"ok\":true' && [ \"\$(cat $D/new.txt)\" = hello ]"
check "file browser: no write through a planted link" "[ \"\$(cat $T/target)\" = secret ] && [ -L $D/.new.txt.part ]"
ticket files put $D/new2.txt
send $FILES POST hello >/dev/null
check "file browser: no file created at a dangling link's target" "[ ! -e $T/missing ]"
check "file browser: the upload is readable for the group (664)" "[ \"\$(stat -c %a $D/new.txt)\" = 664 ]"
check "file browser: no part stays behind" "[ -z \"\$(ls -A $D | grep shareos-part)\" ]"

# apps: upload (put) and save (edit)
ln -s $T/target $D/.up.bin.part
ticket app put $D/up.bin
check "apps: upload works" "send $APPFILE PUT 12345 | grep -q '\"size\":5' && [ \"\$(cat $D/up.bin)\" = 12345 ]"
check "apps: no write through a planted link" "[ \"\$(cat $T/target)\" = secret ]"
check "apps: the upload has 664" "[ \"\$(stat -c %a $D/up.bin)\" = 664 ]"
echo old > $D/doc.txt; chmod 640 $D/doc.txt
ln -s $T/target $D/.doc.txt.part
ticket app edit $D/doc.txt
check "apps: saving a document works, its rights stay" "send $APPFILE PUT NEW | grep -q '\"ok\":true' && [ \"\$(cat $D/doc.txt)\" = NEW ] && [ \"\$(stat -c %a $D/doc.txt)\" = 640 ]"
ticket app edit $D/fresh.txt
check "apps: saving a new document (create) works" "send $APPFILE PUT abc | grep -q '\"ok\":true' && [ \"\$(cat $D/fresh.txt)\" = abc ]"
rm $D/doc.txt; ln -s $T/target $D/doc.txt; ticket app edit $D/doc.txt
check "apps: saving refuses a link that took the document's place" "send $APPFILE PUT BAD | grep -q 'saving failed' && [ \"\$(cat $T/target)\" = secret ]"
check "apps: no part stays behind" "[ -z \"\$(ls -A $D | grep shareos-part)\" ]"
P=$T/ro; mkdir -p $P; chmod 555 $P
ticket app put $P/x
if [ "$(id -u)" = 0 ]; then echo "SKIP  read-only folder (root writes anyway)"
else check "apps: a folder that cannot be written gives an error" "send $APPFILE PUT abc | grep -q 'not writable'"; fi

echo "test-upload-links: $pass passed, $fail failed"
[ $fail = 0 ]

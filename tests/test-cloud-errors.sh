#!/bin/sh
# Tests how shareos-cloud reports an error: as its kind and its values in one
# line (usr/lib/shareos/err.sh), never as a sentence of its own – the sentence
# is made in the language of the box where it is shown (docs/TRANSLATING.md,
# "Errors of the tools").
#
# Runs the tool from the source tree with a uci of the test; only the errors
# that need no rclone, no volume and no installed module are reached here –
# the others run in the ARM emulator (tests/test-cloud-paperless.sh), and
# tests/check-i18n.py holds every "die <kind>" of the tool against the catalog.
#
#   tests/test-cloud-errors.sh <dir with ucode>      (for the sentences)
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
BIN=${1:-}
TOOL=$TOP/src/shareos-core/usr/sbin/shareos-cloud
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
check() {
	if eval "$2"; then pass=$((pass + 1)); echo "PASS  $1"
	else fail=$((fail + 1)); echo "FAIL  $1"; [ -n "${3:-}" ] && printf '        %s\n' "$3" | head -8; fi
	return 0
}
TAB=$(printf '\t')

mkdir -p "$T/bin"
cat > "$T/bin/uci" <<'EOT'
#!/bin/sh
# the uci of the test: one account "anna" without a personal folder, no apps area
[ "$1" = -q ] && shift
[ "$1" = get ] || exit 0
case "$2" in accounts.anna) echo user ;; *) exit 1 ;; esac
EOT
printf '#!/bin/sh\nexit 0\n' > "$T/bin/logger"
chmod +x "$T/bin/uci" "$T/bin/logger"
cloud() { SHAREOS_TEST_PATH=$T/bin SHAREOS_ERR_SH=$TOP/src/shareos-core/usr/lib/shareos/err.sh sh "$TOOL" "$@" 2>&1 < /dev/null | grep -v 'etc/config'; }
# the line of an error, as a program gets it
is() { [ "$(printf '%s\n' "$1" | grep '^error: ')" = "error: $2" ]; }

o=$(cloud run fotos)
check "run without the module: cloud-off" "is \"\$o\" 'cloud-off'" "$o"
o=$(cloud install)
check "install without an apps area: cloud-no-apps" "is \"\$o\" 'cloud-no-apps'" "$o"
o=$(cloud remote-add - 'Bad Name' webdav)
check "remote-add with a bad name: cloud-name-invalid with the name" "is \"\$o\" \"cloud-name-invalid${TAB}name=Bad Name\"" "$o"
o=$(cloud remote-add ghost dav webdav)
check "remote-add for an unknown user: cloud-user-unknown" "is \"\$o\" \"cloud-user-unknown${TAB}user=ghost\"" "$o"
o=$(cloud remote-add anna dav webdav)
check "remote-add for a user without personal folder: cloud-no-home" "is \"\$o\" \"cloud-no-home${TAB}user=anna\"" "$o"
o=$(cloud auth-start - webdav)
check "auth-start for a service without sign-in: cloud-auth-type" "is \"\$o\" \"cloud-auth-type${TAB}type=webdav\"" "$o"
o=$(cloud auth-finish - 'http://127.0.0.1:53682/?code=x')
check "auth-finish without a sign-in started: cloud-auth-restart" "is \"\$o\" 'cloud-auth-restart'" "$o"
o=$(cloud remote-del - nix)
check "remote-del of an unknown connection: cloud-remote-unknown" "is \"\$o\" \"cloud-remote-unknown${TAB}name=nix\"" "$o"
o=$(cloud stop fotos)
check "stop of a job that does not run: cloud-job-idle" "is \"\$o\" \"cloud-job-idle${TAB}job=fotos\"" "$o"
o=$(SHAREOS_TEST_PATH=$T/bin SHAREOS_ERR_SH=$TOP/src/shareos-core/usr/lib/shareos/err.sh sh "$TOOL" remote-add - 2>&1 < /dev/null); rc=$?
check "remote-add without its arguments: the usage, exit 2, no kind" "[ $rc = 2 ] && echo \"\$o\" | grep -q 'usage: ' && ! echo \"\$o\" | grep -q '^error: '" "$rc $o"
o=$(SHAREOS_TEST_PATH=$T/bin SHAREOS_ERR_SH=$T/missing.sh sh "$TOOL" stop fotos 2>&1 < /dev/null | grep '^error: ')
check "without err.sh the error is still its kind and values in one line" "echo \"\$o\" | grep -q '^error: cloud-job-idle.*job=fotos'" "$o"
check "no sentence of an error is left in the tool" "! grep -qE '(die|fail_run|fail_install) \"[^\$]|echo \"error: ' $TOOL" "$(grep -nE '(die|fail_run|fail_install) "[^$]|echo "error: ' "$TOOL" | head -5)"

if [ -n "$BIN" ] && [ -x "$BIN/ucode" ]; then
	say() { l=$1; shift; SHAREOS_LANG=$l "$BIN/ucode" "$TOP/src/shareos-core/usr/sbin/shareos-text" say "$@" 2>&1; }
	check "the sentence: English" "[ \"\$(say en cloud-job-idle job=fotos)\" = 'The job “fotos” is not running.' ]" "$(say en cloud-job-idle job=fotos)"
	check "the sentence: German" "[ \"\$(say de cloud-job-idle job=fotos)\" = 'Der Auftrag „fotos“ läuft nicht.' ]" "$(say de cloud-job-idle job=fotos)"
	check "what rclone said is set in as it is" "[ \"\$(say en cloud-test-failed 'detail=401 Unauthorized')\" = 'The connection does not work. 401 Unauthorized' ]" "$(say en cloud-test-failed 'detail=401 Unauthorized')"
	check "the exit code of rclone as a value of the message cloud-failed" "SHAREOS_LANG=de $BIN/ucode $TOP/src/shareos-core/usr/sbin/shareos-text line \"cloud-rclone-exit${TAB}code=3\" | grep -q 'Exit-Code 3'" "$(SHAREOS_LANG=de "$BIN/ucode" "$TOP/src/shareos-core/usr/sbin/shareos-text" line "cloud-rclone-exit${TAB}code=3" 2>&1)"
else
	echo "SKIP  the sentences (no ucode given)"
fi

echo
echo "$pass passed, $fail failed"
[ "$fail" = 0 ]

#!/bin/sh
#
# Tests shareos-ftp (system app "ftp") without vsftpd: which folders every
# user is shown (bind mounts as shareos-shares access says, read-only where
# the share is), what follows a change, the configuration for vsftpd, and
# which addresses the gate lets in. mount, umount, ip, tcpsvd and
# shareos-shares are stand-ins; the mounts live in a file.
#
#   tests/test-ftp.sh [dir with uci]
#
TOP=$(cd "$(dirname "$0")/.." && pwd)
P="$TOP/src/shareos-core/usr/sbin/shareos-ftp"
T=$(mktemp -d)
trap 'kill $(cat $T/tmp/shareos-ftp/tcpsvd.pid 2>/dev/null) 2>/dev/null; rm -rf "$T"' EXIT
S=$T/stub
export PATH="$S:${1:+$1:}$PATH"
command -v uci >/dev/null || { echo "uci missing (give its folder)"; exit 1; }
mkdir -p $T/etc/config $T/etc/ssl/shareos $T/proc $T/tmp $T/opt/shareos/bin $T/opt/shareos/sysapps/ftp/bin $S \
	$T/mnt/data/home/anna $T/mnt/data/home/ben $T/mnt/data/fotos $T/mnt/data/musik $T/mnt/usb/filme
: > $T/proc/mounts
# mount --bind <src> <target> | mount -o remount,ro,bind <target>
cat > $S/mount <<X
#!/bin/sh
echo "mount \$*" >> $T/calls
[ -f $T/fail-ro ] && [ "\$1" = -o ] && exit 1
if [ "\$1" = --bind ]; then echo "\$2 \$3 none rw 0 0" >> $T/proc/mounts
else sed -i "s# \$3 none rw # \$3 none ro #" $T/proc/mounts; fi
X
cat > $S/umount <<X
#!/bin/sh
echo "umount \$*" >> $T/calls
for a; do t=\$a; done
grep -v " \$t none " $T/proc/mounts > $T/proc/mounts.n; mv $T/proc/mounts.n $T/proc/mounts
X
# what shareos-shares access <user> answers: the file access-<user>
printf '#!/bin/sh\n[ "$1" = access ] && cat %s/access-$2 2>/dev/null\nexit 0\n' $T > $S/shareos-shares
printf '#!/bin/sh\ncat %s/addrs 2>/dev/null\n' $T > $S/ip
printf '#!/bin/sh\nexit 0\n' > $S/logger
# the folders belong to root on the box; the test need not be root
printf '#!/bin/sh\nexit 0\n' > $S/chown
# tcpsvd: stays in the background, notes how it was called
printf '#!/bin/sh\necho "tcpsvd $*" >> %s/calls\nsleep 300 & c=$!\ntrap "kill $c; exit 0" TERM\nwait\n' $T > $S/tcpsvd
# start-stop-daemon -S -q -b -m -p <pid file> -x <program> -- <arguments>
cat > $S/start-stop-daemon <<'X'
#!/bin/sh
while [ $# -gt 0 ]; do case "$1" in -p) pf=$2; shift ;; -x) x=$2; shift ;; --) shift; break ;; esac; shift; done
"$x" "$@" >/dev/null 2>&1 </dev/null & echo $! > "$pf"
X
chmod 755 $S/*
printf '#!/bin/sh\necho "vsftpd $*"\n' > $T/opt/shareos/bin/vsftpd; chmod 755 $T/opt/shareos/bin/vsftpd
cp $T/opt/shareos/bin/vsftpd $T/opt/shareos/sysapps/ftp/bin/vsftpd
export SHAREOS_ROOT=$T SHAREOS_FTP_SELF="$P" SHAREOS_FTP_TCPSVD=$S/tcpsvd
run() { sh "$P" "$@" 2>&1; }
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; failed=$((failed+1)); fi; }
conf() { printf "config ftp 'main'\n" > $T/etc/config/ftp; for kv; do printf "\toption %s '%s'\n" "${kv%%=*}" "${kv#*=}" >> $T/etc/config/ftp; done; }
mnt() { grep -c . $T/proc/mounts; }
is() { grep -q "^$T$2 $T/tmp/shareos-ftp/roots/$1 none $3 " $T/proc/mounts; }   # user/name source mode
C=$T/tmp/shareos-ftp/vsftpd.conf

printf "config user 'root'\nconfig user 'anna'\nconfig user 'ben'\nconfig user 'gast'\nconfig user 'neu'\nconfig user 'carl'\n" > $T/etc/config/accounts
: > $T/etc/config/shareos
# gast is locked, neu has no password yet
printf 'root:$6$x$y:1:0:99999:7:::\nanna:$6$a$b:1:0:99999:7:::\nben:$6$c$d:1:0:99999:7:::\ngast:!$6$e$f:1:0:99999:7:::\nneu::1:0:99999:7:::\ncarl:$6$g$h:1:0:99999:7:::\n' > $T/etc/shadow
printf 'home rw %s/mnt/data/home/anna\nfotos rw %s/mnt/data/fotos\nmusik ro %s/mnt/data/musik\nfilme ro %s/mnt/usb/filme\n' $T $T $T $T > $T/access-anna
printf 'home rw %s/mnt/data/home/ben\nmusik ro %s/mnt/data/musik\n' $T $T > $T/access-ben
printf 'home rw %s/mnt/data/home/anna\n' $T > $T/access-root; cp $T/access-root $T/access-gast; cp $T/access-root $T/access-neu
echo cert > $T/etc/ssl/shareos/server.crt; echo key > $T/etc/ssl/shareos/server.key

# --- not installed, not possible
conf enabled=1
mv $T/opt/shareos/bin/vsftpd $T/vsftpd.away
check "start without the system app: says so, nothing mounted" "run start | grep -q 'ftp-not-installed' && [ \$(mnt) = 0 ]"
mv $T/vsftpd.away $T/opt/shareos/bin/vsftpd
check "start on a firmware without tcpsvd: says so" "SHAREOS_FTP_TCPSVD= sh '$P' start 2>&1 | grep -q 'ftp-no-tcpsvd' && [ \$(mnt) = 0 ]"

# --- the folders of the users
o=$(run start)
check "start: the port is held by tcpsvd, which starts the gate" "[ -z \"\$o\" ] && grep -q '^tcpsvd -c 30 -C 10 0 21 .*shareos-ftp gate' $T/calls && run status | grep -qx running=1"
check "a user is shown the personal folder and the shares" "is anna/home /mnt/data/home/anna rw && is anna/fotos /mnt/data/fotos rw && is ben/home /mnt/data/home/ben rw"
check "a share a user may only read is mounted read-only" "is anna/musik /mnt/data/musik ro && is anna/filme /mnt/usb/filme ro && is ben/musik /mnt/data/musik ro"
check "root, a locked account and one without a password get nothing" "[ \$(mnt) = 6 ] && [ ! -e $T/tmp/shareos-ftp/roots/root ] && [ ! -e $T/tmp/shareos-ftp/roots/gast ] && [ ! -e $T/tmp/shareos-ftp/roots/neu ]"
check "only these accounts may sign in" "[ \"\$(tr '\n' ' ' < $T/tmp/shareos-ftp/users)\" = 'anna ben carl ' ]"
check "an account that may reach no share still gets its (empty) folder – no \"500 OOPS\" at login" "[ -d $T/tmp/shareos-ftp/roots/carl ] && [ \"\$(stat -c %a $T/tmp/shareos-ftp/roots/carl)\" = 755 ] && ! grep -q 'roots/carl/' $T/proc/mounts"
check "the folder a user is locked into belongs to root" "[ \"\$(stat -c %a $T/tmp/shareos-ftp/roots/anna)\" = 755 ]"

# --- changes
: > $T/calls
run refresh
check "refresh without a change touches nothing" "! grep -q 'mount' $T/calls"
printf 'home rw %s/mnt/data/home/anna\nfotos ro %s/mnt/data/fotos\nfilme ro %s/mnt/usb/filme\n' $T $T $T > $T/access-anna
run refresh
check "refresh: rights taken away – read-only now" "is anna/fotos /mnt/data/fotos ro"
check "refresh: a share that is no longer shown is gone, the folder too" "! grep -q 'roots/anna/musik ' $T/proc/mounts && [ ! -e $T/tmp/shareos-ftp/roots/anna/musik ] && is ben/musik /mnt/data/musik ro"
sed -i '/ben/d' $T/etc/config/accounts
run refresh
check "refresh: an account that was removed loses its folders" "! grep -q 'roots/ben/' $T/proc/mounts && [ ! -e $T/tmp/shareos-ftp/roots/ben ] && [ \"\$(tr '\n' ' ' < $T/tmp/shareos-ftp/users)\" = 'anna carl ' ]"
run release usb
check "release: the mounts of a drive that is unmounted are let go, the others stay" "! grep -q '/mnt/usb/' $T/proc/mounts && is anna/home /mnt/data/home/anna rw && is anna/fotos /mnt/data/fotos ro"
run refresh
check "refresh brings the drive's shares back" "is anna/filme /mnt/usb/filme ro"
# a read-only mount that cannot be made: the share is left out, not shown writable
touch $T/fail-ro; printf 'home rw %s/mnt/data/home/anna\nmusik ro %s/mnt/data/musik\n' $T $T > $T/access-anna
run refresh
check "a share that cannot be protected against writing is not shown" "! grep -q 'roots/anna/musik ' $T/proc/mounts"
rm -f $T/fail-ro
printf 'bad/name rw %s/mnt/data/fotos\nfotos xx %s/mnt/data/fotos\n' $T $T >> $T/access-anna
run refresh
check "lines of shareos-shares that make no sense are ignored" "! grep -q 'roots/anna/bad' $T/proc/mounts && ! grep -q 'roots/anna/fotos ' $T/proc/mounts"

# --- vsftpd.conf
check "conf: no anonymous logins, users locked into their folder, only listed users" "grep -qx anonymous_enable=NO $C && grep -qx chroot_local_user=YES $C && grep -qx 'local_root=$T/tmp/shareos-ftp/roots/\$USER' $C && grep -qx userlist_deny=NO $C"
check "conf: started per connection, passive ports named" "grep -qx listen=NO $C && grep -qx pasv_min_port=50000 $C && grep -qx pasv_max_port=50099 $C"
check "conf: TLS offered with the certificate of the web interface, not forced" "grep -qx ssl_enable=YES $C && grep -qx 'rsa_cert_file=$T/etc/ssl/shareos/server.crt' $C && grep -qx force_local_logins_ssl=NO $C"
run stop
check "stop: tcpsvd gone, every mount let go" "run status | grep -qx running=0 && [ \$(mnt) = 0 ]"
conf enabled=1 port=2121 secure=1
: > $T/calls; run start
check "secure: logins and data only over TLS, the port from the settings" "grep -qx force_local_logins_ssl=YES $C && grep -qx force_local_data_ssl=YES $C && grep -q '^tcpsvd .* 0 2121 ' $T/calls && run status | grep -qx secure=1"
run stop
mv $T/etc/ssl/shareos/server.key $T/key.away
check "secure without a certificate: refused, nothing started" "run start | grep -q 'ftp-needs-cert' && run status | grep -qx running=0 && [ \$(mnt) = 0 ]"
conf enabled=1
run start
check "without a certificate plain FTP works, TLS is not offered" "run status | grep -qx tls=0 && ! grep -q ssl_enable $C && run status | grep -qx running=1"
run stop
mv $T/key.away $T/etc/ssl/shareos/server.key
conf enabled=0
run boot
check "boot: stays off when it is switched off" "run status | grep -qx running=0"
conf enabled=1 port=99999
run boot
check "boot starts it; a port that makes no sense falls back to 21" "run status | grep -qx running=1 && run status | grep -qx port=21"

# --- the gate: who is let in
printf '1: lo    inet 127.0.0.1/8 scope host lo\n2: eth0    inet 192.168.7.20/24 brd 192.168.7.255 scope global eth0\n3: eth1    inet 141.30.5.9/26 scope global eth1\n' > $T/addrs
# BusyBox' tcpsvd names the other side as TCPREMOTEADDR=<address>:<port>
# (the tcpsvd of ipsvd as TCPREMOTEIP, see gate_ip below)
gate() { TCPREMOTEADDR=$1:40123 sh "$P" gate 2>&1; }
gate_ip() { TCPREMOTEIP=$1 sh "$P" gate 2>&1; }
for a in 127.0.0.1 192.168.7.33 192.168.200.1 10.241.1.23 172.16.0.1 172.31.255.254 100.64.0.1 100.101.102.103 169.254.3.4 141.30.5.60; do
	check "gate: $a is let in" "gate $a | grep -q '^vsftpd $C'"
done
for a in 8.8.8.8 172.32.0.1 172.15.255.255 100.63.255.255 100.128.0.1 141.30.5.70 193.99.144.80 '' 1.2.3 300.1.1.1 '10.0.0.1;id'; do
	check "gate: '$a' is turned away" "gate '$a' | grep -q '^421 ' && ! gate '$a' | grep -q vsftpd"
done
check "gate: an address given as TCPREMOTEIP is read too" "gate_ip 10.241.1.23 | grep -q '^vsftpd $C' && gate_ip 8.8.8.8 | grep -q '^421 '"
check "gate: without any address nobody is let in" "sh '$P' gate 2>&1 | grep -q '^421 '"
run stop

# --- links: a share folder swapped for a link to / (someone who may write to
# the folder above it) is not shown; a state folder another account made
# first (here a link) is not used
printf 'home rw %s/mnt/data/home/anna\nfotos rw %s/mnt/data/fotos\nmusik ro %s/mnt/data/musik\n' $T $T $T > $T/access-anna
mv $T/mnt/data/fotos $T/mnt/data/fotos.real; ln -s / $T/mnt/data/fotos
run start >/dev/null
check "a share folder that is a link is not mounted, the others are" "! grep -q 'roots/anna/fotos ' $T/proc/mounts && is anna/musik /mnt/data/musik ro && is anna/home /mnt/data/home/anna rw"
run stop
rm $T/mnt/data/fotos; mv $T/mnt/data/fotos.real $T/mnt/data/fotos
rm -rf $T/tmp/shareos-ftp; mkdir $T/planted; ln -s $T/planted $T/tmp/shareos-ftp
run start >/dev/null
check "a state folder put there first as a link is replaced by a folder of its own" "[ ! -L $T/tmp/shareos-ftp ] && [ -d $T/tmp/shareos-ftp ] && [ -f $C ] && [ -z \"\$(ls -A $T/planted)\" ] && is anna/fotos /mnt/data/fotos rw"
run stop

echo; echo "$pass passed, $failed failed"
[ $failed -eq 0 ]

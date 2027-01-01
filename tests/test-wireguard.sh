#!/bin/bash
#
# Tests shareos-wireguard (WireGuard: the box as an endpoint and as a client)
# on the build host with fake ip, wg and modprobe: the commands for both
# interfaces, keys only in files (never on a command line), devices with their
# configuration, the home network through the tunnel and IP forwarding,
# cleaning of imported configurations, full and split tunnel, status.
#
#   tests/test-wireguard.sh [dir with ucode]   (LD_LIBRARY_PATH for its libraries)
#
set -u
TOP=$(cd "$(dirname "$0")/.." && pwd)
BIN=${1:-}
UCODE=${BIN:+$BIN/}ucode
P="$TOP/src/shareos-core/usr/sbin/shareos-wireguard"
# the sentences of the errors: built from po/ (not kept in the repository)
"$TOP/src/shareos-core/build-parts.sh"
export SHAREOS_TEXTS=$TOP/src/shareos-core/usr/share/shareos/texts.json
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
R=$T/root F=$T/fake
mkdir -p "$R/etc/config" "$R/proc/sys/kernel" "$R/proc/sys/net/ipv4" "$R/sys/class/net" "$R/tmp" "$R/opt/shareos/bin" "$F"
: > "$R/etc/config/vpn"
echo box > "$R/proc/sys/kernel/hostname"
echo 0 > "$R/proc/sys/net/ipv4/ip_forward"

cat > "$F/ip" <<'S'
#!/bin/sh
echo "ip $*" >> "$FAKE/log"
case "$*" in
	"-4 -o addr show dev eth0") echo "2: eth0    inet 192.168.1.50/24 brd 192.168.1.255 scope global eth0" ;;
	"-4 route show default") echo "default via 192.168.1.1 dev eth0" ;;
	"link add "*) mkdir -p "$SHAREOS_ROOT/sys/class/net/$3" ;;
	"link del "*) rmdir "$SHAREOS_ROOT/sys/class/net/$3" 2>/dev/null ;;
esac
exit 0
S
cat > "$F/modprobe" <<'S'
#!/bin/sh
echo "modprobe $*" >> "$FAKE/log"
mkdir -p "$SHAREOS_ROOT/sys/module/wireguard"
S
# fake wg: real-looking keys (32 bytes, base64), the public key derived from the private one
cat > "$F/wg" <<'S'
#!/bin/sh
case "$1" in
	genkey|genpsk) head -c 32 /dev/urandom | base64 ;;
	pubkey) read -r k; python3 -c "import hashlib,base64,sys;print(base64.b64encode(hashlib.sha256(sys.argv[1].encode()).digest()).decode())" "$k" ;;
	show) echo "wg $*" >> "$FAKE/log"; [ -f "$FAKE/$2.$3" ] && cat "$FAKE/$2.$3" ;;
	*) echo "wg $*" >> "$FAKE/log" ;;
esac
exit 0
S
chmod 755 "$F"/*

export SHAREOS_ROOT=$R FAKE=$F SHAREOS_WG_PATH="$F:/usr/bin:/bin"
run() { "$UCODE" -L "${BIN:+$BIN/../lib/ucode}" "$P" "$@"; }
runj() { local c=$1; shift; printf '%s' "$c" | run "$@"; }
js() { python3 -c "import json,sys; d=json.load(sys.stdin); sys.exit(0 if ($1) else 1)"; }
log() { cat "$F/log" 2>/dev/null; }
pass=0; failed=0
check() { if eval "$2"; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; failed=$((failed+1)); fi; }

check "without the system app: not installed" "run status | js \"not d['installed'] and not d['server']['running']\""
check "without the system app: server refuses to start" "runj '{\"enabled\":true}' server-set | js \"d.get('error_kind')=='wg-not-installed'\""

cp "$F/wg" "$R/opt/shareos/bin/wg"
: > "$F/log"
check "server on: running, public key shown" "runj '{\"enabled\":true}' server-set | js \"d['running'] and d['enabled'] and len(d['public_key'])==44 and d['port']==51820\""
check "server: interface, port, private key from a file, address .1" "log | grep -qx 'ip link add wg-box type wireguard' && log | grep -q \"wg set wg-box listen-port 51820 private-key $R/etc/shareos/vpn/wg/box.key\" && log | grep -qx 'ip addr add 10.9.0.1/24 dev wg-box' && log | grep -qx 'ip link set wg-box up'"
check "server: kernel module loaded" "log | grep -qx 'modprobe wireguard'"
check "server key: root only (0600), keys folder 0700" "[ \"\$(stat -c %a $R/etc/shareos/vpn/wg/box.key)\" = 600 ] && [ \"\$(stat -c %a $R/etc/shareos/vpn/wg)\" = 700 ]"

: > "$F/log"
out=$(run peer-add phone)
check "device added: next address, configuration with keys" "echo '$out' | js \"d['ip']=='10.9.0.2' and 'PrivateKey = ' in d['config'] and 'PresharedKey = ' in d['config']\""
check "device configuration: the box as endpoint (home address), only the VPN network" "echo '$out' | js \"'Endpoint = 192.168.1.50:51820' in d['config'] and 'AllowedIPs = 10.9.0.0/24\\\\n' in d['config'] and 'PersistentKeepalive = 25' in d['config']\""
pub=$(python3 -c "import hashlib,base64;print(base64.b64encode(hashlib.sha256(open('$R/etc/shareos/vpn/wg/box.key').read().strip().encode()).digest()).decode())")
check "device configuration: PublicKey is the box's" "echo '$out' | js \"'PublicKey = $pub' in d['config']\""
check "running server takes the device: its /32 with the pre-shared key from a file" "log | grep -q \"peer .* preshared-key $R/etc/shareos/vpn/wg/peers/phone.psk allowed-ips 10.9.0.2/32\""
check "second device: .3" "run peer-add laptop | js \"d['ip']=='10.9.0.3'\""
check "same name again: refused" "run peer-add Phone | js \"d.get('error_kind')=='vpn-device-exists'\""
check "invalid name: refused" "run peer-add 'a b;rm' | js \"d.get('error_kind')=='vpn-device-name-invalid'\""
check "configuration again: the same device key" "run peer-config phone | js \"d['config'].split('PrivateKey = ')[1].split(chr(10))[0]=='\$(cat $R/etc/shareos/vpn/wg/peers/phone.key)'\""

for k in "$R"/etc/shareos/vpn/wg/box.key "$R"/etc/shareos/vpn/wg/peers/*.key "$R"/etc/shareos/vpn/wg/peers/*.psk; do
	grep -qF "$(cat "$k")" "$F/log" && { echo "FAIL  key $(basename "$k") on a command line"; failed=$((failed+1)); }
done
check "no private or pre-shared key on a command line" "true"

check "VPN network = home network: refused" "runj '{\"net\":\"192.168.1.0\"}' server-set | js \"d.get('error_kind')=='vpn-net-is-lan'\""
check "new VPN network while devices exist: refused" "runj '{\"net\":\"10.20.0.0\"}' server-set | js \"d.get('error_kind')=='wg-net-has-devices'\""
check "home network on: forwarding on, devices get its route" "runj '{\"lan\":true}' server-set >/dev/null && [ \"\$(cat $R/proc/sys/net/ipv4/ip_forward)\" = 1 ] && run peer-config phone | js \"'AllowedIPs = 10.9.0.0/24, 192.168.1.0/24' in d['config']\""
check "home network off: forwarding off again (was off before)" "runj '{\"lan\":false}' server-set >/dev/null && [ \"\$(cat $R/proc/sys/net/ipv4/ip_forward)\" = 0 ]"
echo 1 > "$R/proc/sys/net/ipv4/ip_forward"
check "forwarding that was on before stays on" "runj '{\"lan\":true}' server-set >/dev/null && runj '{\"lan\":false}' server-set >/dev/null && [ \"\$(cat $R/proc/sys/net/ipv4/ip_forward)\" = 1 ]"
echo 0 > "$R/proc/sys/net/ipv4/ip_forward"
mkdir -p "$R/tmp/shareos-vpn-server"; : > "$R/tmp/shareos-vpn-server/forward-ours"
check "OpenVPN server with its own mark: forwarding stays on when WireGuard lets go" "runj '{\"lan\":true}' server-set >/dev/null && runj '{\"lan\":false}' server-set >/dev/null && [ \"\$(cat $R/proc/sys/net/ipv4/ip_forward)\" = 1 ]"
rm -rf "$R/tmp/shareos-vpn-server" "$R/tmp/shareos-forward"; echo 0 > "$R/proc/sys/net/ipv4/ip_forward"

ppub=$(grep -A3 "wgp_phone" "$R/etc/config/vpn" | sed -n "s/.*option pub '\(.*\)'/\1/p")
now=$(date +%s)
printf 'x\tx\t51820\toff\n%s\t(none)\t203.0.113.9:40000\t10.9.0.2/32\t%s\t1000\t2000\t25\n' "$ppub" "$now" > "$F/wg-box.dump"
check "status: device online (handshake), bytes, endpoint" "run status | js \"[x for x in d['server']['devices'] if x['name']=='phone' and x['online'] and x['rx']==1000 and x['endpoint']=='203.0.113.9:40000'] and d['server']['online']==1\""
rm -f "$F/wg-box.dump"

: > "$F/log"
check "device removed: taken from the running server, keys gone" "run peer-remove phone | js \"[x['name'] for x in d['devices']]==['laptop']\" && log | grep -q \"peer $ppub remove\" && [ ! -e $R/etc/shareos/vpn/wg/peers/phone.key ]"
check "server off: interface gone" "runj '{\"enabled\":false}' server-set | js \"not d['running']\" && [ ! -d $R/sys/class/net/wg-box ]"

# --- the box connects to a remote endpoint ---
K1=$(head -c 32 /dev/urandom | base64); K2=$(head -c 32 /dev/urandom | base64); K3=$(head -c 32 /dev/urandom | base64)
conf=$(printf '[Interface]\nPrivateKey = %s\nAddress = 10.66.0.2/32, fd00::2/128\nDNS = 1.1.1.1\nPostUp = rm -rf /\nMTU = 1420\n\n[Peer]\nPublicKey = %s\nPresharedKey = %s\nEndpoint = vpn.example.net:51820\nAllowedIPs = 0.0.0.0/0, ::/0\nPersistentKeepalive = 25\n' "$K1" "$K2" "$K3")
imp() { python3 -c "import json,sys; print(json.dumps({'text': sys.argv[1], 'full': sys.argv[2]=='1'}))" "$1" "${2:-1}"; }
check "import: scripts and DNS left out, endpoint, all traffic possible" "imp \"\$conf\" | run import office | js \"d['ok'] and d['removed']==['DNS','PostUp'] and d['endpoint']=='vpn.example.net:51820' and d['full_possible']\""
check "import: the stored profile is root only" "[ \"\$(stat -c %a $R/etc/shareos/vpn/wg/client/office.json)\" = 600 ]"
check "import: same name again refused" "imp \"\$conf\" | run import office | js \"d.get('error_kind')=='vpn-profile-exists'\""
check "import: invalid private key refused" "imp \"\$(echo \"\$conf\" | sed 's/^PrivateKey = .*/PrivateKey = abc/')\" | run import bad | js \"d.get('error_kind')=='wg-no-privatekey'\""
check "import: no endpoint refused" "imp \"\$(echo \"\$conf\" | grep -v Endpoint)\" | run import bad | js \"d.get('error_kind')=='wg-no-endpoint'\""
check "import: unknown section refused" "imp \"\$(printf '[Foo]\nx = 1\n')\" | run import bad | js \"d.get('error_kind')=='wg-section-unknown' and d['error_args']=={'section':'Foo'}\""

: > "$F/log"
printf 'PUB\t203.0.113.20:51820\n' > "$F/wg-out.endpoints"
# a state folder another account made first (here a link) is not used
rm -rf "$R/tmp/shareos-wireguard"; mkdir -p "$R/planted"; ln -s "$R/planted" "$R/tmp/shareos-wireguard"
check "connect (all traffic): interface up" "run connect office | js \"d['running'] and d['profile']=='office'\""
check "connect: keys from files, peer with endpoint and keepalive, address, MTU" "log | grep -q \"wg set wg-out private-key $R/tmp/shareos-wireguard/key\" && log | grep -q \"peer $K2 preshared-key $R/tmp/shareos-wireguard/psk0 endpoint vpn.example.net:51820 persistent-keepalive 25 allowed-ips 0.0.0.0/0,::/0\" && log | grep -qx \"ip addr add 10.66.0.2/32 dev wg-out\" && log | grep -qx 'ip link set wg-out mtu 1420 up'"
check "connect: the key went into a folder of its own (0700), not into one put there first" "[ ! -L $R/tmp/shareos-wireguard ] && [ \"\$(stat -c %a $R/tmp/shareos-wireguard)\" = 700 ] && [ -z \"\$(ls -A $R/planted)\" ]"
check "connect: key files removed again" "[ ! -e $R/tmp/shareos-wireguard/key ] && [ ! -e $R/tmp/shareos-wireguard/psk0 ]"
check "all traffic: endpoint past the tunnel, then 0/1 and 128/1 through it" "log | grep -qx 'ip route add 203.0.113.20/32 via 192.168.1.1 dev eth0' && log | grep -qx 'ip route add 0.0.0.0/1 dev wg-out' && log | grep -qx 'ip route add 128.0.0.0/1 dev wg-out'"
check "no IPv6 address without IPv6" "! log | grep -q 'fd00::2'"
grep -qF "$K1" "$F/log" && { echo "FAIL  private key of the profile on a command line"; failed=$((failed+1)); } || { echo "PASS  private key of the profile never on a command line"; pass=$((pass+1)); }
: > "$F/log"
check "disconnect: interface and the endpoint route gone" "run disconnect | js \"not d['running']\" && log | grep -qx 'ip link del wg-out' && log | grep -qx 'ip route del 203.0.113.20/32 via 192.168.1.1 dev eth0'"

check "set: only the networks of the peer" "runj '{\"full\":false}' set office | js \"not d['profiles'][0]['full']\""
: > "$F/log"
run connect office >/dev/null
check "split tunnel: no default routes" "! log | grep -q '0.0.0.0/1' && ! log | grep -q 'via 192.168.1.1'"
run disconnect >/dev/null
conf2=$(printf '[Interface]\nPrivateKey = %s\nAddress = 10.66.0.2/32\n[Peer]\nPublicKey = %s\nEndpoint = 198.51.100.4:51820\nAllowedIPs = 10.66.0.0/24, 172.20.0.0/16\n' "$K1" "$K2")
imp "$conf2" 0 | run import lab >/dev/null
: > "$F/log"
run connect lab >/dev/null
check "split tunnel: a route for each network of the peer" "log | grep -qx \"ip route add 172.20.0.0/16 dev wg-out\" && log | grep -qx \"ip route add 10.66.0.0/24 dev wg-out\""
check "one connection at a time: connecting another disconnects first" "run connect office >/dev/null && run status | js \"d['connection']['profile']=='office'\""
check "autostart: one profile" "runj '{\"autostart\":true}' set lab >/dev/null && runj '{\"autostart\":true}' set office | js \"[p['name'] for p in d['profiles'] if p['autostart']]==['office']\""
run disconnect >/dev/null
runj '{"enabled":true}' server-set >/dev/null; run disconnect >/dev/null; rmdir "$R/sys/class/net/wg-box"
check "boot: server and the autostart profile come up" "run boot | js \"d['running'] and d['profile']=='office'\" && [ -d $R/sys/class/net/wg-box ]"
check "stop-all: both down" "run stop-all >/dev/null; [ ! -d $R/sys/class/net/wg-box ] && [ ! -d $R/sys/class/net/wg-out ]"
check "remove profile" "run remove lab | js \"[p['name'] for p in d['profiles']]==['office']\" && [ ! -e $R/etc/shareos/vpn/wg/client/lab.json ]"

# an English box says the sentences as before (the app NetTunnel of older
# versions recognizes them); a box in another language says them in its own
check "English box: the sentence is the one the VPN app knows" "run peer-add 'a b;rm' | js \"d['error']=='invalid device name (letters, digits, - _ .)'\""
check "German box: the sentence is German, the kind the same" "SHAREOS_LANG=de run peer-add 'a b;rm' | js \"d['error_kind']=='vpn-device-name-invalid' and d['error'].startswith('Ungültiger Gerätename')\""

echo "$pass passed, $failed failed"
[ "$failed" = 0 ]

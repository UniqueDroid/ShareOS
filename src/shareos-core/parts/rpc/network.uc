/* ---------- network ---------- */

function ip4_ok(a) {
	let m = match(a ?? '', /^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$/);
	if (!m) return false;
	for (let i = 1; i <= 4; i++) if (+m[i] > 255) return false;
	return true;
}

function pow2(n) {
	let v = 1;
	for (let i = 0; i < n; i++) v *= 2;
	return v;
}

function ip4_num(a) {
	let p = split(a, '.');
	return ((+p[0] * 256 + +p[1]) * 256 + +p[2]) * 256 + +p[3];
}

// prefix length of a netmask, null if the mask is not contiguous
function mask_prefix(m) {
	if (!ip4_ok(m)) return null;
	let n = ip4_num(m), bits = 0;
	for (let i = 31; i >= 0; i--) {
		let b = int(n / (pow2(i))) % 2;
		if (b == 1 && bits == 31 - i) bits++;
		else if (b == 1) return null;
	}
	return bits;
}

// the ports of this box: section and interface (eth1 on the DNS-1200-05)
function net_ports() {
	let p = [ { sec: 'lan', ifname: 'eth0' } ];
	if (stat('/sys/class/net/eth1')) push(p, { sec: 'lan2', ifname: 'eth1' });
	return p;
}

function net_port(c, sec) {
	let pr = c.get('network', sec, 'proto');
	return {
		proto: pr == 'static' ? 'static' : (sec != 'lan' && (pr == null || pr == 'off')) ? 'off' : 'dhcp',
		ipaddr: c.get('network', sec, 'ipaddr') ?? '',
		netmask: c.get('network', sec, 'netmask') ?? '255.255.255.0',
		gateway: c.get('network', sec, 'gateway') ?? '',
		mtu: +(c.get('network', sec, 'mtu') ?? 1500) || 1500
	};
}

function net_settings() {
	let c = cursor();
	let dns = c.get('network', 'lan', 'dns') ?? '';
	if (type(dns) == 'array') dns = join(' ', dns);
	let r = {
		...net_port(c, 'lan'),        // the first port at the top level, as before
		ports: map(net_ports(), (x) => ({ ...x, ...net_port(c, x.sec) })),
		gateway_port: c.get('network', 'globals', 'gateway_port') == 'lan2' ? 'lan2' : 'lan',
		dns: filter(split(trim(dns), /[ ,]+/), (x) => x != '')
	};
	if (length(r.ports) < 2) r.gateway_port = 'lan';
	return r;
}

// checks the settings of one port; returns an error or null
function net_port_check(p, gwport) {
	if (!(p.proto in { dhcp: 1, static: 1, off: 1 })) return 'invalid mode';
	let mtu = p.mtu ?? 1500;
	if (type(mtu) != 'int' || mtu < 576 || mtu > 9000) return 'invalid MTU (576–9000)';
	if (p.proto != 'static') return null;
	if (!ip4_ok(p.ipaddr)) return 'invalid IP address';
	let pfx = mask_prefix(p.netmask);
	if (pfx == null || pfx < 8 || pfx > 30) return 'invalid subnet mask';
	let net = (x) => int(ip4_num(x) / (pow2(32 - pfx)));
	let host = ip4_num(p.ipaddr) % (pow2(32 - pfx));
	if (host == 0 || host == pow2(32 - pfx) - 1) return 'the IP address is the network or broadcast address';
	let gw = p.gateway ?? '';
	if (gw != '' && gwport) {
		if (!ip4_ok(gw)) return 'invalid gateway';
		if (net(gw) != net(p.ipaddr)) return 'the gateway is not in the same network';
		if (gw == p.ipaddr) return 'gateway and IP address are the same';
	}
	return null;
}

function net_state() {
	let pending = read_int(NET_ST + '/pending');
	return {
		pending: pending != null ? { until: pending, left: (pending > time() ? pending - time() : 0) } : null,
		result: read_trim(NET_ST + '/result')
	};
}

function cert_info_read() {
	let r = sh(CERT + ' info');
	let i = { san: [] };
	for (let line in split(r.out, '\n')) {
		let m = match(line, /^([a-z]+)=(.*)$/);
		if (!m) continue;
		if (m[1] == 'san') push(i.san, m[2]);
		else i[m[1]] = m[2];
	}
	i.selfsigned = !!(i.issuer && i.issuer == i.subject);
	return i;
}
function cert_info() {
	let c = cursor(), crt = c.get('shareos', 'web', 'cert') ?? '/etc/ssl/shareos/server.crt';
	return memo('cert', crt + '|' + fstamp(crt), 0, cert_info_read);
}

// where the web certificate comes from: ca (own CA), acme (Let's Encrypt), '' (self-signed/own)
function web_source(v) {
	let c = cursor();
	c.set('shareos', 'web', 'web');
	if (v) c.set('shareos', 'web', 'source', v); else c.delete('shareos', 'web', 'source');
	c.commit('shareos');
}

// both web servers (admin interface and apps) run under shareos-uhttpd,
// which starts them again and reads settings and certificate anew
function restart_uhttpd() {
	system('(sleep 1; killall uhttpd) >/dev/null 2>&1 &');
}

// our self-signed certificate names hostname and IP: renew it after a change
function cert_refresh() {
	if (cursor().get('shareos', 'web', 'https') == '0') return false;
	let r = sh(CERT + ' ensure'); forget('cert');
	if (!match(r.out, /renewed/)) return false;
	restart_uhttpd();
	return true;
}

/* ========== methods (joined after the helpers of all parts, see build-parts.sh) ========== */

add_methods({
	'shareos.net': {
		get: {
			call: function() {
				return { ...net_settings(), ...net_state(), timeout: NET_TIMEOUT };
			}
		},

		// takes effect at once; rolled back unless confirmed within NET_TIMEOUT
		set: {
			// lan2: the second port (only on boxes with eth1); gateway_port: lan or lan2
			args: { proto: '', ipaddr: '', netmask: '', gateway: '', mtu: 0, dns: [], lan2: {}, gateway_port: '', confirm: false },
			call: function(req) {
				let a = req.args;
				if (!a.confirm) return { error: 'confirm required' };
				if (net_state().pending) return { error: 'a network change is still waiting for confirmation' };
				let two = length(net_ports()) > 1;
				let gp = (two && a.gateway_port == 'lan2') ? 'lan2' : 'lan';
				let lan = { proto: a.proto, ipaddr: a.ipaddr, netmask: a.netmask, gateway: a.gateway ?? '', mtu: a.mtu || 1500 };
				let lan2 = (two && type(a.lan2) == 'object' && a.lan2.proto) ? { ...a.lan2, mtu: a.lan2.mtu || 1500 } : null;
				if (lan.proto == 'off') return { error: 'the first port cannot be switched off' };
				let e = net_port_check(lan, gp == 'lan');
				if (e) return { error: e };
				if (lan2) {
					e = net_port_check(lan2, gp == 'lan2');
					if (e) return { error: 'LAN 2: ' + e };
					if (gp == 'lan2' && lan2.proto == 'off') return { error: 'the port with the gateway cannot be off' };
					if (lan.proto == 'static' && lan2.proto == 'static' && lan.ipaddr == lan2.ipaddr) return { error: 'both ports have the same IP address' };
				}
				else if (gp == 'lan2') return { error: 'the port with the gateway cannot be off' };
				let dns = filter(a.dns ?? [], (x) => x != '');
				if ((gp == 'lan2' ? lan2 : lan).proto == 'static') {
					if (length(dns) > 3) return { error: 'at most 3 DNS servers' };
					for (let d in dns) if (!ip4_ok(d)) return { error: 'invalid DNS server ' + d };
				}
				system('mkdir -p /etc/shareos && cp /etc/config/network ' + NET_ROLLBACK);
				let c = cursor();
				let put = (sec, ifname, p) => {
					c.set('network', sec, 'interface');
					c.set('network', sec, 'ifname', ifname);
					c.set('network', sec, 'proto', p.proto);
					c.set('network', sec, 'mtu', '' + p.mtu);
					if (p.proto == 'static') {
						c.set('network', sec, 'ipaddr', p.ipaddr);
						c.set('network', sec, 'netmask', p.netmask);
						c.set('network', sec, 'gateway', p.gateway ?? '');
					}
				};
				put('lan', 'eth0', lan);
				if (lan2) put('lan2', 'eth1', lan2);
				if (two) {
					c.set('network', 'globals', 'globals');
					c.set('network', 'globals', 'gateway_port', gp);
				}
				if ((gp == 'lan2' ? lan2 : lan).proto == 'static') c.set('network', 'lan', 'dns', join(' ', dns));
				c.commit('network');
				system(sprintf('rm -f %s/result; start-stop-daemon -S -b -x %s -- apply %d', NET_ST, NET, NET_TIMEOUT));
				return { ok: true, timeout: NET_TIMEOUT, address: lan.proto == 'static' ? lan.ipaddr : null };
			}
		},

		confirm: {
			call: function() {
				if (!net_state().pending) return { ok: true, pending: false };
				system(NET + ' confirm');
				return { ok: true, cert_renewed: cert_refresh() };
			}
		},

		// hide the "rolled back" message
		dismiss: {
			call: function() {
				unlink(NET_ST + '/result');
				return { ok: true };
			}
		}
	}
});

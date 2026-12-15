/* ---------- FTP server (vsftpd, shareos-ftp) ---------- */

const FTP = '/usr/sbin/shareos-ftp';
// ports other services of the box listen on
const FTP_PORTS_TAKEN = { 22: 1, 53: 1, 80: 1, 111: 1, 139: 1, 443: 1, 445: 1, 2049: 1, 8081: 1, 8200: 1 };

function ftp_status() {
	let st = {}, sessions = [];
	for (let l in split(sh(FTP + ' status').out, '\n')) {
		let m = match(l, /^([a-z]+)=(.*)$/);
		if (!m) continue;
		if (m[1] == 'session') { let f = split(m[2], '|'); push(sessions, { user: f[0], ip: f[1] }); }
		else st[m[1]] = m[2];
	}
	return { installed: st.installed == '1', enabled: st.enabled == '1', running: st.running == '1', port: +(st.port ?? 21),
		secure: st.secure == '1', tls: st.tls == '1', pasv: st.pasv ?? '', sessions,
		hostname: trim(readfile('/proc/sys/kernel/hostname') ?? '') };
}

/* ========== methods (joined after the helpers of all parts, see build-parts.sh) ========== */

add_methods({
	'shareos.ftp': {
		status: { call: function() { return ftp_status(); } },

		set: {
			args: { enabled: false, port: 21, secure: false },
			call: function(req) {
				let a = req.args, port = a.port ?? 21;
				if (type(port) != 'int' || port < 1 || port > 65535 || FTP_PORTS_TAKEN[port] || (port >= 50000 && port <= 50099))
					return { error: 'this port cannot be used' };
				let c = cursor();
				c.set('ftp', 'main', 'ftp');
				c.set('ftp', 'main', 'enabled', a.enabled === true ? '1' : '0');
				c.set('ftp', 'main', 'port', '' + port);
				c.set('ftp', 'main', 'secure', a.secure === true ? '1' : '0');
				c.commit('ftp');
				let r = sh(FTP + (a.enabled === true ? ' restart' : ' stop'));
				let m = match(r.out, /error: ([^\n]*)/);
				if (m || r.rc != 0) return { error: m ? m[1] : (trim(r.out) || 'failed') };
				return ftp_status();
			}
		}
	}
});

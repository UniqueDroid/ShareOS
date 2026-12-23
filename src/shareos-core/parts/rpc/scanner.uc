/* ---------- scanners (system app "scanner": SANE, AirSane; #294) ---------- */

const SCANNER = '/usr/sbin/shareos-scanner';
const ESCL = '/usr/sbin/shareos-escl';   // scanners in the network, without the app

// where the Scan button can put a page: shares (no vault), Paperless inboxes
function scanner_targets(c) {
	let out = [];
	c.foreach('shares', 'share', (x) => {
		if (x.vault != '1') push(out, { id: 'share:' + x['.name'], kind: 'share', name: x['.name'] });
	});
	c.foreach('paperless', 'inbox', (x) => {
		push(out, { id: 'inbox:' + x['.name'], kind: 'inbox', name: x.share || x.owner || x['.name'] });
	});
	return out;
}

function scanner_status() {
	let st = {}, scanners = [];
	for (let l in split(sh(SCANNER + ' status').out, '\n')) {
		let m = match(l, /^([a-z_]+)=(.*)$/);
		if (!m) continue;
		if (m[1] == 'scanner') {
			let f = split(m[2], '|');
			// the names of the modes differ by driver: Color24, Gray8, Binary …
			let modes = filter(split(f[3] ?? '', '+'), (x) => x != '');
			let has = (re) => !length(modes) || length(filter(modes, (x) => match(x, re))) > 0;
			push(scanners, { id: f[0], vendor: f[1], model: f[2],
				modes: [ ...(has(/^colou?r/i) ? [ 'color' ] : []), ...(has(/^gr[ae]y/i) ? [ 'gray' ] : []),
					...(length(modes) && has(/^(lineart|binary|black)/i) ? [ 'lineart' ] : []) ],
				resolutions: map(filter(split(f[4] ?? '', ','), (x) => x != ''), (x) => +x),
				width: +(f[5] || 0), height: +(f[6] || 0),
				formats: f[7] ? split(f[7], ',') : [ 'pdf', 'jpeg', 'png' ], address: f[8] || null });
		}
		else st[m[1]] = m[2];
	}
	return { installed: st.installed == '1', enabled: st.enabled == '1', running: st.running == '1', searching: st.searching == '1',
		port: +(st.port ?? 0), scanners, targets: scanner_targets(cursor()),
		job: st.job_state ? { state: st.job_state, file: st.job_file || null, target: st.job_dest || null, scanner: st.job_scanner || null, error: st.job_error || null,
			percent: st.job_percent ? +st.job_percent : null } : null };
}

/* ========== methods (joined after the helpers of all parts, see build-parts.sh) ========== */

add_methods({
	'shareos.scanner': {
		status: { call: function() { return scanner_status(); } },

		// share the scanners in the network
		set: {
			args: { enabled: false },
			call: function(req) {
				let c = cursor();
				c.set('scanner', 'main', 'scanner');
				c.set('scanner', 'main', 'enabled', req.args.enabled === true ? '1' : '0');
				c.commit('scanner');
				// opening a scanner can take longer than a call may: in the
				// background, "searching" in the status until it is done
				system(SCANNER + ' apply >/dev/null 2>&1 &');
				sleep(300);
				return scanner_status();
			}
		},

		// look for scanners again; takes seconds, "searching" in the status
		refresh: {
			call: function() {
				system(SCANNER + ' refresh >/dev/null 2>&1 &');
				sleep(300);
				return scanner_status();
			}
		},

		// scanners in the network: look for them (about 3 s), keep one, forget it
		find: {
			call: function() {
				let known = {}, out = [];
				for (let x in scanner_status().scanners) if (x.address) known[x.address] = true;
				for (let l in split(sh(ESCL + ' find').out, '\n')) {
					let f = split(l, '|');
					if (length(f) == 2) push(out, { address: f[0], name: f[1], known: !!known[f[0]] });
				}
				return { found: out };
			}
		},
		add: {
			args: { address: '' },
			call: function(req) {
				let a = trim(req.args.address ?? '');
				if (length(a) > 100) return { error: 'no scanner answers at this address' };
				let r = sh(ESCL + ' add ' + shq(a)), m = match(r.out, /error: ([^\n]*)/);
				if (m || r.rc != 0) return { error: m ? m[1] : 'failed' };
				return scanner_status();
			}
		},
		remove: {
			args: { scanner: '' },
			call: function(req) {
				let m = match(req.args.scanner ?? '', /^escl:(net[0-9]+)$/);
				if (!m) return { error: 'no such scanner' };
				let r = sh(ESCL + ' remove ' + m[1]), e = match(r.out, /error: ([^\n]*)/);
				if (e || r.rc != 0) return { error: e ? e[1] : 'failed' };
				return scanner_status();
			}
		},

		scan: {
			args: { scanner: '', mode: '', dpi: 0, format: '', size: '', target: '' },
			call: function(req) {
				let a = req.args;
				if (!match(a.scanner ?? '', /^[A-Za-z0-9_]+:[A-Za-z0-9_.:-]+$/)) return { error: 'no such scanner' };
				if (!(a.mode in { color: 1, gray: 1, lineart: 1 })) return { error: 'invalid mode' };
				if (!(a.format in { pdf: 1, jpeg: 1, png: 1 })) return { error: 'invalid format' };
				if (!(a.size in { a4: 1, a5: 1, letter: 1, full: 1 })) return { error: 'invalid size' };
				if (type(a.dpi) != 'int' || a.dpi < 50 || a.dpi > 600) return { error: 'invalid resolution' };
				if (!match(a.target ?? '', /^(share|inbox):[a-z0-9_]{1,32}$/)) return { error: 'unknown target' };
				let r = sh(join(' ', [ SCANNER, 'scan', shq(a.scanner), a.mode, a.dpi, a.format, a.size, shq(a.target) ]));
				let m = match(r.out, /error: ([^\n]*)/);
				if (m || r.rc != 0) return { error: m ? m[1] : 'failed' };
				return scanner_status();
			}
		},

		cancel: {
			call: function() { sh(SCANNER + ' cancel'); return scanner_status(); }
		}
	}
});

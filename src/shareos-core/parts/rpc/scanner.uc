/* ---------- scanners (system app "scanner": SANE, AirSane; #294) ---------- */

const SCANNER = '/usr/sbin/shareos-scanner';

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
				width: +(f[5] || 0), height: +(f[6] || 0) });
		}
		else st[m[1]] = m[2];
	}
	return { installed: st.installed == '1', enabled: st.enabled == '1', running: st.running == '1', searching: st.searching == '1',
		port: +(st.port ?? 0), scanners, targets: scanner_targets(cursor()),
		job: st.job_state ? { state: st.job_state, file: st.job_file || null, target: st.job_dest || null, error: st.job_error || null,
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

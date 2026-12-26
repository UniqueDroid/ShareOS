/* ---------- printers that make PDF files (system app "pdfprinter"; #296) ---------- */

const PDFPRINTER = '/usr/sbin/shareos-pdfprinter';

function pdfprinter_status() {
	let st = {}, printers = [], c = cursor(), targets = scanner_targets(c);
	c.foreach('accounts', 'user', (x) => {
		if (x.home) push(targets, { id: 'user:' + x['.name'], kind: 'user', name: x['.name'] });
	});
	for (let l in split(sh(PDFPRINTER + ' status').out, '\n')) {
		let m = match(l, /^([a-z_]+)=(.*)$/);
		if (!m) continue;
		if (m[1] == 'printer') {
			let f = split(m[2], '|');
			push(printers, { id: f[0], name: f[1], target: f[2], port: +f[3], running: f[4] == '1' });
		}
		else st[m[1]] = m[2];
	}
	return { installed: st.installed == '1', enabled: st.enabled == '1', busy: st.busy == '1', printers, targets };
}

// starting a printer takes a moment: in the background, "busy" in the status
// until it is done
function pdfprinter_apply() {
	system(PDFPRINTER + ' apply >/dev/null 2>&1 &');
	sleep(300);
	return pdfprinter_status();
}
function pdfprinter_do(args) {
	let r = sh('SHAREOS_PDFPRINTER_LATER=1 ' + PDFPRINTER + ' ' + join(' ', map(args, shq))), m = match(r.out, /error: ([^\n]*)/);
	if (m || r.rc != 0) return { error: m ? m[1] : 'failed' };
	return pdfprinter_apply();
}
function pdfprinter_switch(on) {
	let c = cursor();
	c.load('pdfprinter');
	c.set('pdfprinter', 'main', 'pdfprinter');
	c.set('pdfprinter', 'main', 'enabled', on ? '1' : '0');
	c.commit('pdfprinter');
}

/* ========== methods (joined after the helpers of all parts, see build-parts.sh) ========== */

add_methods({
	'shareos.pdfprinter': {
		status: { call: function() { return pdfprinter_status(); } },

		set: {
			args: { enabled: false },
			call: function(req) {
				pdfprinter_switch(req.args.enabled === true);
				return pdfprinter_apply();
			}
		},

		// id "" = a new printer; the first one switches printing on
		save: {
			args: { id: '', name: '', target: '' },
			call: function(req) {
				let id = req.args.id ?? '', name = trim(req.args.name ?? ''), target = req.args.target ?? '';
				if (id != '' && !match(id, /^p[0-9]{1,3}$/)) return { error: 'no such printer' };
				if (!match(target, /^(share|inbox|user):[a-z0-9_]{1,32}$/)) return { error: 'unknown target' };
				if (id != '') return pdfprinter_do([ 'change', id, name, target ]);
				let first = !length(pdfprinter_status().printers), r = pdfprinter_do([ 'add', name, target ]);
				if (r.error || !first) return r;
				pdfprinter_switch(true);
				return pdfprinter_apply();
			}
		},

		remove: {
			args: { id: '' },
			call: function(req) {
				if (!match(req.args.id ?? '', /^p[0-9]{1,3}$/)) return { error: 'no such printer' };
				return pdfprinter_do([ 'remove', req.args.id ]);
			}
		}
	}
});

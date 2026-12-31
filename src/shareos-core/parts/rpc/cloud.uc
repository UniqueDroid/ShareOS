/* ---------- cloud (rclone) ---------- */

const CLOUD = '/usr/sbin/shareos-cloud';
// What goes wrong in the tool or here is a kind with values (docs/TRANSLATING.md,
// "Errors of the tools"): the page gets the sentence in the language of the box.
// A function, not a constant: the language can change while rpcd runs.
function cloud_off() { return kind_error('cloud-off'); }
// the error of a job or of the installation as the state file holds it: a
// kind with values, or what rclone said
function cloud_error(line) {
	if (!line) return { error: '', error_kind: null };
	let e = line_error(line);
	return { error: e.error, error_kind: e.error_kind ?? null };
}
const CLOUD_ST = '/tmp/shareos-cloud';
const REMOTE_KEYS = {
	webdav: { plain: [ 'url', 'vendor', 'user' ], secret: [ 'pass' ] },
	s3: { plain: [ 'provider', 'endpoint', 'region', 'access_key_id' ], secret: [ 'secret_access_key' ] },
	sftp: { plain: [ 'host', 'port', 'user' ], secret: [ 'pass' ] },
	ftp: { plain: [ 'host', 'port', 'user' ], secret: [ 'pass' ] },
	smb: { plain: [ 'host', 'user', 'domain' ], secret: [ 'pass' ] },
	mega: { plain: [ 'user' ], secret: [ 'pass' ] },
	b2: { plain: [ 'account' ], secret: [ 'key' ] },
	koofr: { plain: [ 'provider', 'user' ], secret: [ 'password' ] },
	// signed in with OAuth first (shareos-cloud auth-start/auth-finish)
	gdrive: { plain: [], secret: [] }, gphotos: { plain: [], secret: [] }, onedrive: { plain: [], secret: [] },
	dropbox: { plain: [], secret: [] }, box: { plain: [], secret: [] }, pcloud: { plain: [], secret: [] }, yandex: { plain: [], secret: [] }
};
const OAUTH_TYPES = { gdrive: 1, gphotos: 1, onedrive: 1, dropbox: 1, box: 1, pcloud: 1, yandex: 1 };

function cloud_auth_start(owner, type) {
	if (!OAUTH_TYPES[type]) return { error: 'no sign-in for this type' };
	let r = tool_result(sh(sprintf('%s auth-start %s %s', CLOUD, shq(owner == '' ? '-' : owner), shq(type))));
	if (r.error) return r;
	let m = match(r.output, /url=(https?:\/\/[^ \t\n]+)/);
	return m ? { url: m[1] } : { error: 'no sign-in address' };
}
function cloud_auth_finish(owner, url) {
	if (type(url) != 'string' || length(url) > 4096) return { error: 'invalid address' };
	return tool_result(sh(sprintf('%s auth-finish %s %s', CLOUD, shq(owner == '' ? '-' : owner), shq(url))));
}
const CLOUD_MODES = { upload: 1, download: 1, mirror_up: 1, mirror_down: 1 };

function kv_file(path) {
	let o = {};
	for (let l in split(readfile(path) ?? '', '\n')) {
		let m = match(l, /^([a-z_]+)=(.*)$/);
		if (m) o[m[1]] = m[2];
	}
	return o;
}

function cloud_status() {
	let st = {};
	for (let l in split(sh(CLOUD + ' status').out, '\n')) {
		let m = match(l, /^([a-z_]+)=(.*)$/);
		if (m) st[m[1]] = m[2];
	}
	let e = st.install_state == 'error' ? cloud_error(st.install_error || 'cloud-download-failed') : null;
	return { installed: !!st.rclone, version: st.version ?? null, apps: st.apps || null,
		installing: st.install_state == 'installing', install_error: e?.error ?? null, install_error_kind: e?.error_kind ?? null };
}

function cloud_remotes(owner) {
	let list = [];
	for (let l in split(sh(CLOUD + ' remotes ' + shq(owner ?? '-')).out, '\n')) {
		let m = match(l, /^([^:]+):(.+)$/);
		if (m) push(list, { name: m[1], type: m[2] });
	}
	return list;
}

// is the rclone of a job alive? (shareos-cloud keeps its PID while it runs)
function cloud_job_alive(n) {
	let pid = +trim(readfile(CLOUD_ST + '/' + n + '.pid') ?? '0');
	return pid > 1 && stat('/proc/' + pid) != null;
}
// Start a job in the background. "running" is noted at once so the page shows
// it without waiting for rclone; shareos-cloud replaces it with the result –
// also when the run cannot start. A job that is running is left alone.
function cloud_job_start(n) {
	if (cloud_job_alive(n)) return kind_error('cloud-job-running', 'job=' + n);
	system(sprintf('mkdir -p %s; printf "state=running\\nstarted=%%s\\n" "$(date +%%s)" > %s/%s.state; start-stop-daemon -S -b -x %s -- run %s',
		CLOUD_ST, CLOUD_ST, n, CLOUD, n));
	return { started: true };
}

function cloud_jobs(c, owner) {   // owner null = all
	let list = [];
	c.foreach('cloud', 'job', (x) => {
		let o = x.owner ?? '';
		if (owner != null && o != owner) return;
		let n = x['.name'];
		let st = kv_file(CLOUD_ST + '/' + n + '.state');
		if (!st.state) {
			let a = c.get('storage', 'global', 'apps');
			if (a) st = kv_file('/mnt/' + a + '/.shareos/cloud/logs/' + n + '.state');
		}
		// "running" without a living rclone (killed, box out of memory): an
		// interrupted run, not one that goes on for ever. The first seconds
		// after the start the PID is not written yet.
		if (st.state == 'running' && !cloud_job_alive(n) && time() - +(st.started ?? 0) > 20) {
			st.state = 'error';
			st.error = 'cloud-run-interrupted';
			st.ended = st.started;
		}
		push(list, { name: n, owner: o, remote: x.remote ?? '', remote_path: x.remote_path ?? '', local: x.local ?? '',
			mode: x.mode ?? 'upload', schedule: x.schedule ?? '', bwlimit: x.bwlimit ?? '', enabled: x.enabled != '0',
			state: st.state ?? null, started: +(st.started ?? 0), ended: +(st.ended ?? 0), summary: st.summary ?? '', ...cloud_error(st.error) });
	});
	return sort(list, (a, b) => a.name < b.name ? -1 : 1);
}

// a folder below a share: "Music/Live" – relative, no "." / ".." parts,
// no control characters (stored in uci lists, read line by line)
function sub_ok(sub) {
	if (sub == null || sub == '') return true;
	if (type(sub) != 'string' || length(sub) > 200 || match(sub, /[[:cntrl:]]/)) return false;
	for (let p in split(sub, '/'))
		if (p == '' || p == '.' || p == '..') return false;
	return true;
}

// "share:<name>" or "share:<name>/<sub>" -> { share, sub } (null: not a share)
function share_ref(x) {
	let m = match(x ?? '', /^share:([a-z0-9][a-z0-9_-]{0,15})(\/(.+))?$/);
	return m && sub_ok(m[3]) ? { share: m[1], sub: m[3] ?? '' } : null;
}

// the folder of a share plus an optional subfolder, if it exists and stays
// inside the share (no symlink out of it)
function share_subdir(c, share, sub) {
	if (c.get('shares', share) != 'share' || !sub_ok(sub)) return null;
	let v = c.get('shares', share, 'volume'), rel = c.get('shares', share, 'path') ?? share;
	if (!v) return null;
	let base = realpath('/mnt/' + v + '/' + rel), dir = sub ? realpath('/mnt/' + v + '/' + rel + '/' + sub) : base;
	if (!base || !dir || (dir != base && index(dir, base + '/') != 0) || stat(dir)?.type != 'directory') return null;
	return dir;
}

// may this owner use this local folder? ('home', 'home:<sub>', 'share:<name>'
// or 'share:<name>/<sub>')
function cloud_local_ok(c, owner, local, mode) {
	let h = match(local ?? '', /^home:(.+)$/);
	if (local == 'home' || (h && sub_ok(h[1])))
		return owner != '' && !!c.get('accounts', owner, 'home');
	let ref = share_ref(local), m = ref ? [ null, ref.share ] : null;
	if (!m || c.get('shares', m[1]) != 'share') return false;
	if (ref.sub != '' && !share_subdir(c, ref.share, ref.sub)) return false;
	if (owner == '') return true;
	let tags = [ owner, ...map(list_of(c.get('accounts', owner, 'groups')), (g) => '@' + g) ];
	let rw = list_of(c.get('shares', m[1], 'rw')), ro = list_of(c.get('shares', m[1], 'ro'));
	let can_w = length(filter(tags, (t) => index(rw, t) >= 0)) > 0;
	let can_r = can_w || length(filter(tags, (t) => index(ro, t) >= 0)) > 0;
	return (mode == 'download' || mode == 'mirror_down') ? can_w : can_r;
}

function cloud_job_save(c, owner, a) {
	if (!match(a.name ?? '', /^[a-z][a-z0-9_]{0,31}$/)) return { error: 'invalid name (a-z, 0-9 and _)' };
	let existing = c.get('cloud', a.name);
	if (existing && existing != 'job') return { error: 'invalid name' };
	if (existing && (c.get('cloud', a.name, 'owner') ?? '') != owner) return { error: 'this name is taken' };
	if (!CLOUD_MODES[a.mode]) return { error: 'invalid mode' };
	if (index(map(cloud_remotes(owner == '' ? '-' : owner), (r) => r.name), a.remote) < 0) return { error: 'unknown connection' };
	if (match(a.remote_path ?? '', /[\n\r]|\.\./)) return { error: 'invalid remote folder' };
	if (!cloud_local_ok(c, owner, a.local, a.mode)) return { error: 'this folder is not allowed for this job' };
	if (a.schedule && !match(a.schedule, /^[0-9*\/,-]+( [0-9*\/,-]+){4}$/)) return { error: 'invalid schedule' };
	if (a.bwlimit && !match(a.bwlimit, /^[0-9]+(\.[0-9]+)?[KMG]?$/)) return { error: 'invalid bandwidth limit (e.g. 2M)' };
	c.set('cloud', a.name, 'job');
	c.set('cloud', a.name, 'owner', owner);
	for (let k in [ 'remote', 'remote_path', 'local', 'mode', 'schedule', 'bwlimit' ]) c.set('cloud', a.name, k, a[k] ?? '');
	c.set('cloud', a.name, 'enabled', a.enabled === false ? '0' : '1');
	c.commit('cloud');
	sh(CRON + ' sync');
	return { ok: true };
}

function cloud_remote_add(owner, a) {
	let o = owner == '' ? '-' : owner;
	if (!match(a.name ?? '', /^[a-z][a-z0-9_]{0,31}$/)) return { error: 'invalid name (a-z, 0-9 and _)' };
	if (a.type == 'raw') {
		if (!match(a.raw ?? '', /^\[[A-Za-z0-9_-]+\]\n/)) return { error: 'paste an rclone.conf section starting with [name]' };
		return tool_result(sh_in(sprintf('%s remote-add %s %s raw', CLOUD, shq(o), shq(a.name)), a.raw + '\n'));
	}
	let keys = REMOTE_KEYS[a.type];
	if (!keys) return { error: 'unknown type' };
	let args = [], secrets = [];
	for (let k in keys.plain) if (a.params?.[k]) {
		if (match('' + a.params[k], /[\n\r]/)) return { error: 'invalid ' + k };
		push(args, shq(k + '=' + a.params[k]));
	}
	for (let k in keys.secret) if (a.params?.[k]) {
		if (match('' + a.params[k], /[\n\r]/)) return { error: 'invalid ' + k };
		push(secrets, k + '=' + a.params[k]);
	}
	return tool_result(sh_in(sprintf('%s remote-add %s %s %s %s', CLOUD, shq(o), shq(a.name), a.type, join(' ', args)), join('\n', secrets) + '\n'));
}

function cloud_log(c, name) { return '/mnt/' + (c.get('storage', 'global', 'apps') ?? '-') + '/.shareos/cloud/logs/' + name + '.log'; }

function me_cloud_allowed(u) { return u != 'root' && cursor().get('accounts', u, 'cloud') == '1' && !!cursor().get('accounts', u, 'home'); }

/* ========== methods (joined after the helpers of all parts, see build-parts.sh) ========== */

add_methods({
	'shareos.cloud': {
		status: { call: function() { if (!module_on('cloud')) return cloud_off(); return cloud_status(); } },

		install: {
			call: function() { if (!module_on('cloud')) return cloud_off();
				let st = cloud_status();
				if (!st.apps) return kind_error('cloud-no-apps');
				system('mkdir -p ' + CLOUD_ST + ' && echo state=installing > ' + CLOUD_ST + '/install');
				system('start-stop-daemon -S -b -x ' + CLOUD + ' -- install');
				return { started: true };
			}
		},

		remotes: { call: function() { if (!module_on('cloud')) return cloud_off(); return { remotes: cloud_remotes('-') }; } },

		remote_add: {
			args: { name: '', type: '', params: {}, raw: '' },
			call: function(req) { if (!module_on('cloud')) return cloud_off(); let r = cloud_remote_add('', req.args); return r.error ? r : { ok: true, remotes: cloud_remotes('-') }; }
		},

		auth_start: {
			args: { type: '' },
			call: function(req) { if (!module_on('cloud')) return cloud_off(); return cloud_auth_start('', req.args.type); }
		},

		auth_finish: {
			args: { url: '' },
			call: function(req) { if (!module_on('cloud')) return cloud_off(); return cloud_auth_finish('', req.args.url); }
		},

		remote_del: {
			args: { name: '' },
			call: function(req) { if (!module_on('cloud')) return cloud_off();
				if (!match(req.args.name ?? '', /^[a-z][a-z0-9_]{0,31}$/)) return { error: 'invalid name' };
				let r = tool_result(sh(CLOUD + ' remote-del - ' + shq(req.args.name)));
				return r.error ? r : { ok: true, remotes: cloud_remotes('-') };
			}
		},

		remote_test: {
			args: { name: '' },
			call: function(req) { if (!module_on('cloud')) return cloud_off();
				if (!match(req.args.name ?? '', /^[a-z][a-z0-9_]{0,31}$/)) return { error: 'invalid name' };
				let r = sh(CLOUD + ' remote-test - ' + shq(req.args.name));
				let m = match(r.out, /ok folders=([0-9]+)/);
				return m ? { ok: true, folders: +m[1] } : tool_result(r);
			}
		},

		jobs: { call: function() { if (!module_on('cloud')) return cloud_off(); return { jobs: cloud_jobs(cursor(), null) }; } },

		job_set: {
			args: { name: '', remote: '', remote_path: '', local: '', mode: '', schedule: '', bwlimit: '', enabled: true },
			call: function(req) { if (!module_on('cloud')) return cloud_off();
				let c = cursor();
				// the admin edits system jobs here; a user's job keeps its owner
				let owner = c.get('cloud', req.args.name) == 'job' ? (c.get('cloud', req.args.name, 'owner') ?? '') : '';
				let r = cloud_job_save(c, owner, req.args);
				return r.error ? r : { ok: true, jobs: cloud_jobs(cursor(), null) };
			}
		},

		job_del: {
			args: { name: '' },
			call: function(req) { if (!module_on('cloud')) return cloud_off();
				let c = cursor();
				if (c.get('cloud', req.args.name) != 'job') return { error: 'unknown job' };
				c.delete('cloud', req.args.name); c.commit('cloud');
				sh(CRON + ' sync');
				return { ok: true, jobs: cloud_jobs(cursor(), null) };
			}
		},

		job_run: {
			args: { name: '' },
			call: function(req) { if (!module_on('cloud')) return cloud_off();
				if (cursor().get('cloud', req.args.name) != 'job') return { error: 'unknown job' };
				return cloud_job_start(req.args.name);
			}
		},

		job_stop: {
			args: { name: '' },
			call: function(req) { if (!module_on('cloud')) return cloud_off();
				if (cursor().get('cloud', req.args.name) != 'job') return { error: 'unknown job' };
				return tool_result(sh(CLOUD + ' stop ' + shq(req.args.name)));
			}
		},

		job_log: {
			args: { name: '' },
			call: function(req) { if (!module_on('cloud')) return cloud_off();
				let c = cursor();
				if (c.get('cloud', req.args.name) != 'job') return { error: 'unknown job' };
				return joblog_end(cloud_log(c, req.args.name));
			}
		},

		job_log_file: {   // a one-time address of the whole log
			args: { name: '' },
			call: function(req) { if (!module_on('cloud')) return cloud_off();
				let c = cursor(), n = req.args.name;
				if (c.get('cloud', n) != 'job') return { error: 'unknown job' };
				let f = cloud_log(c, n);
				return stat(f) ? files_ticket('get', 'root', f, 'cloud-' + n + '.log') : { error: 'not found' };
			}
		}
	}
});

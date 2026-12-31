/* ---------- snapshots (rsync with hard links, shareos-snapshot) ---------- */

const SNAP = '/usr/sbin/shareos-snapshot';
const SNAP_ST = '/tmp/shareos-snapshots';
const SNAP_JOB_RE = /^[a-z][a-z0-9_]{0,31}$/;
const SNAP_KEEP = [ 'keep_last', 'keep_daily', 'keep_weekly', 'keep_monthly' ];

function snap_tool(args) {
	let r = sh(SNAP + ' ' + join(' ', map(args, shq)));
	let j = null;
	try { j = json(trim(r.out) || 'null'); } catch (e) { }
	return type(j) == 'object' ? j : { error: trim(r.out) || 'failed' };
}

function snap_running(job) {
	let p = +trim(readfile(SNAP_ST + '/' + job + '.pid') ?? '0');
	return p > 1 && index(readfile('/proc/' + p + '/cmdline') ?? '', 'shareos-snapshot') >= 0;
}

function snap_jobs() {
	let list = [];
	cursor().foreach('snapshots', 'job', (x) => {
		let n = x['.name'];
		let st = null;
		try { st = json(readfile(SNAP_ST + '/' + n + '.state') ?? readfile('/mnt/' + (x.target ?? '-') + '/Snapshots/' + n + '/.state.json') ?? 'null'); } catch (e) { }
		st = shown(st);   // an error kept there: the sentence in the language of the box now
		// the list of snapshots: read again when the job's state changed, a
		// snapshot was deleted (forget below) or after 30 s – not at every poll
		let l = memo('snaplist:' + n, fstamp(SNAP_ST + '/' + n + '.state') + (x.target ?? ''), 30, () => snap_tool([ 'list', n ]));
		let job = { name: n, source: x.source ?? '', target: x.target ?? '', every: x.every ?? 'day', time: x.time ?? '03:15',
			exclude: type(x.exclude) == 'array' ? x.exclude : (x.exclude ? [ x.exclude ] : []), enabled: x.enabled != '0',
			running: snap_running(n), last: type(st) == 'object' ? st : null, snapshots: l.snapshots ?? [], path: l.path ?? null,
			mounted: l.mounted ?? false };
		for (let k in SNAP_KEEP) job[k] = +(x[k] ?? 0);
		if (job.last?.state == 'running' && !job.running) job.last.state = 'error';
		push(list, job);
	});
	return sort(list, (a, b) => a.name < b.name ? -1 : 1);
}

function snap_save(a) {
	if (!match(a.name ?? '', SNAP_JOB_RE)) return { error: 'invalid name' };
	let c = cursor(), exists = c.get('snapshots', a.name) == 'job';
	if (a.new && exists) return { error: 'name already in use' };
	if (!a.new && !exists) return { error: 'unknown job' };
	if (c.get('snapshots', a.name) && !exists) return { error: 'name already in use' };
	let src = snap_tool([ 'sources' ]);
	if (!filter(src.sources ?? [], (x) => x.id == a.source)[0]) return { error: 'unknown source' };
	let vol = filter(src.volumes ?? [], (x) => x.name == a.target)[0];
	if (!vol) return { error: 'unknown target drive' };
	if (!vol.links) return { error: 'the target drive (' + vol.fstype + ') has no hard links – use ext4 or Btrfs' };
	if (!(a.every in { hour: 1, '6h': 1, day: 1, week: 1 })) return { error: 'invalid interval' };
	if (!match(a.time ?? '', /^([01][0-9]|2[0-3]):[0-5][0-9]$/)) return { error: 'invalid time' };
	let keep = {}, total = 0;
	for (let k in SNAP_KEEP) {
		let v = int(+(a[k] ?? 0));
		if (!(v >= 0 && v <= 999)) return { error: 'invalid number to keep' };
		keep[k] = v; total += v;
	}
	if (total < 1) return { error: 'keep at least one snapshot' };
	let ex = filter(map(type(a.exclude) == 'array' ? a.exclude : [], (e) => trim('' + e)), (e) => e != '');
	if (length(ex) > 30 || length(filter(ex, (e) => length(e) > 200 || match(e, /[\n\r]/))) > 0) return { error: 'invalid exclusions' };
	if (!exists) c.set('snapshots', a.name, 'job');
	c.set('snapshots', a.name, 'source', a.source);
	c.set('snapshots', a.name, 'target', a.target);
	c.set('snapshots', a.name, 'every', a.every);
	c.set('snapshots', a.name, 'time', a.time);
	for (let k in SNAP_KEEP) c.set('snapshots', a.name, k, '' + keep[k]);
	c.delete('snapshots', a.name, 'exclude');
	if (length(ex)) c.set('snapshots', a.name, 'exclude', ex);
	c.set('snapshots', a.name, 'enabled', a.enabled === false ? '0' : '1');
	c.commit('snapshots');
	sh(CRON + ' sync');
	return { ok: true };
}

function snap_log(c, n) { return '/mnt/' + (c.get('snapshots', n, 'target') ?? '-') + '/Snapshots/' + n + '/.log'; }

/* ========== methods (joined after the helpers of all parts, see build-parts.sh) ========== */

add_methods({
	'shareos.snapshots': {
		status: {
			call: function() {
				let src = snap_tool([ 'sources' ]);
				return { jobs: snap_jobs(), volumes: src.volumes ?? [], sources: src.sources ?? [], rsync: stat('/usr/bin/rsync') != null };
			}
		},

		job_set: {
			args: { name: '', new: false, source: '', target: '', every: '', time: '', keep_last: 0, keep_daily: 0, keep_weekly: 0,
				keep_monthly: 0, exclude: [], enabled: true },
			call: function(req) {
				let r = snap_save(req.args);
				return r.error ? r : { ok: true, jobs: snap_jobs() };
			}
		},

		// data: also remove the snapshots of the job (in the background)
		job_del: {
			args: { name: '', data: false },
			call: function(req) {
				let n = req.args.name, c = cursor();
				if (!match(n ?? '', SNAP_JOB_RE) || c.get('snapshots', n) != 'job') return { error: 'unknown job' };
				if (snap_running(n)) return { error: 'the snapshot is running – stop it first' };
				if (req.args.data === true) {
					let r = sh(SNAP + ' purge ' + shq(n));
					if (r.rc != 0) return { error: trim(r.out) || 'failed' };
				}
				c.delete('snapshots', n); c.commit('snapshots');
				sh(CRON + ' sync');
				return { ok: true, jobs: snap_jobs() };
			}
		},

		run: {
			args: { name: '' },
			call: function(req) {
				let n = req.args.name;
				if (!match(n ?? '', SNAP_JOB_RE) || cursor().get('snapshots', n) != 'job') return { error: 'unknown job' };
				if (snap_running(n)) return { error: 'already running' };
				system('start-stop-daemon -S -b -x ' + SNAP + ' -- run ' + shq(n));
				// the worker writes its pid at once; show "running" right away
				for (let i = 0; i < 20 && !snap_running(n); i++) system('sleep 0.1');
				return { started: true };
			}
		},

		stop: {
			args: { name: '' },
			call: function(req) {
				let n = req.args.name;
				if (!match(n ?? '', SNAP_JOB_RE) || cursor().get('snapshots', n) != 'job') return { error: 'unknown job' };
				return snap_tool([ 'stop', n ]);
			}
		},

		remove: {
			args: { name: '', snapshot: '' },
			call: function(req) {
				let n = req.args.name;
				if (!match(n ?? '', SNAP_JOB_RE) || cursor().get('snapshots', n) != 'job') return { error: 'unknown job' };
				let r = snap_tool([ 'delete', n, req.args.snapshot ?? '' ]);
				forget('snaplist:' + n);
				return r.error ? r : { ok: true, jobs: snap_jobs() };
			}
		},

		log: {
			args: { name: '' },
			call: function(req) {
				let n = req.args.name, c = cursor();
				if (!match(n ?? '', SNAP_JOB_RE) || c.get('snapshots', n) != 'job') return { error: 'unknown job' };
				return joblog_end(snap_log(c, n));
			}
		},

		log_file: {   // a one-time address of the whole log
			args: { name: '' },
			call: function(req) {
				let n = req.args.name, c = cursor();
				if (!match(n ?? '', SNAP_JOB_RE) || c.get('snapshots', n) != 'job') return { error: 'unknown job' };
				let f = snap_log(c, n);
				return stat(f) ? files_ticket('get', 'root', f, 'snapshots-' + n + '.log') : { error: 'not found' };
			}
		}
	}
});

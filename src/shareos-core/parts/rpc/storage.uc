/* ---------- storage ---------- */

const STORAGE = '/usr/sbin/shareos-storage';
const SMART_DIR = '/tmp/shareos-storage';
const SMART_MAX_AGE = 1800;     // s; SMART reads keep disks awake, so cache them
// asks the disks (smartctl) and keeps their values in SMART_DIR – not rpcd
const SMART = '/usr/sbin/shareos-smart';

// names of volumes and shares are uci section names: letters, digits and "_"
// only – uci drops a section with "-" at the commit without an error (#253)
function valid_name(n) { return type(n) == 'string' && match(n, /^[a-z0-9][a-z0-9_]{0,15}$/); }
function valid_disk(d) { return type(d) == 'string' && match(d, /^sd[a-z]$/) && stat('/sys/block/' + d); }
const USB = '/usr/sbin/shareos-usb';
const FS_DISK = { ext4: 1, ext3: 1, ext2: 1, btrfs: 1, exfat: 1, ntfs: 1, vfat: 1 };
const FS_USB = { exfat: 1, vfat: 1, ntfs: 1, ext4: 1 };
// USB sticks/disks hang below a USB host in sysfs; the bays are SATA
function is_usb(d) { return valid_disk(d) && index(realpath('/sys/block/' + d) ?? '', '/usb') >= 0; }
// Is an internal disk asleep? CHECK POWER MODE (hdparm -C) does not wake it.
// true/false; null when it cannot be told (USB disk, hdparm failed).
function disk_standby(d) {
	if (is_usb(d)) return null;
	let o = sh('hdparm -C /dev/' + d).out;
	return match(o, /drive state is:\s*(standby|sleeping)/) ? true : (match(o, /drive state is:/) ? false : null);
}
// The disks for the overview and the apps: USB or bay, asleep or not, and the
// SMART rating from the values read last (good | warn | bad; null: none yet).
// Asked at most once a minute.
function disks_state() {
	return memo('disks-state', '', 60, () => map(disks(), (d) => {
		let s = null;
		try { s = json(readfile(SMART_DIR + '/smart-' + d.name + '.json')); } catch (e) { }
		return { ...d, usb: is_usb(d.name), standby: disk_standby(d.name), smart: type(s) == 'object' ? (s.rating ?? null) : null };
	}));
}
// mounted USB partitions: { dev, path, fs }
// (asked on every file operation and every status: "shareos-usb list" runs
// only when the mounts or the list of USB partitions changed)
function usb_mounts() {
	return memo('usb-mounts', (readfile('/proc/mounts') ?? '') + join(',', lsdir('/tmp/shareos-usb') ?? []), 0, () => {
		let l = [];
		for (let line in split(sh(USB + ' list').out, '\n')) {
			let f = split(trim(line), ' ');
			if (length(f) == 3) push(l, { dev: f[0], path: f[1], fs: f[2] });
		}
		return l;
	});
}

function ubiblock_major() {
	let m = match(readfile('/proc/devices') ?? '', /\n *([0-9]+) ubiblock\n/);
	return m ? m[1] : null;
}

function lsblk_read() {
	// -e: leave out mtdblock (31), ram (1) and ubiblock devices – only disks matter here
	let r = sh_quiet('lsblk -J -b -e 1,31,' + (ubiblock_major() ?? '31') + ' -o NAME,TYPE,SIZE,FSTYPE,LABEL,UUID,MOUNTPOINT,MODEL,SERIAL,TRAN,RM,ROTA');
	let j = null;
	try { j = json(r.out); } catch (e) { }
	return j?.blockdevices ?? [];
}
// The storage page asks every few seconds: the answer is kept for 20 s while
// the block devices and the mounts are the same. While a storage job runs
// (it formats, builds arrays) nothing is kept.
function lsblk() {
	if (stat(SMART_DIR + '/lock')) { forget('lsblk'); return lsblk_read(); }
	return memo('lsblk', join(',', glob('/sys/class/block/*')) + (readfile('/proc/mounts') ?? ''), 20, lsblk_read);
}
// the sleep state for the storage page: asked at most every 30 s per disk
function disk_standby_memo(d) { return memo('standby:' + d, '', 30, () => disk_standby(d)); }

// USB copy (USB button / interface): settings and the state of the last run
function usb_copy_info() {
	let c = cursor(), st = {};
	for (let line in split(readfile('/tmp/shareos-usb.copy/state') ?? '', '\n')) {
		let m = match(line, /^([a-z]+)=(.*)$/);
		if (m) st[m[1]] = match(m[2], /^[0-9]+$/) ? +m[2] : m[2];
	}
	if (st.state == 'running' && !stat('/tmp/shareos-usb.copy.lock')) { st.state = 'error'; st.error ??= 'stopped'; }
	return { enabled: c.get('shareos', 'usbcopy', 'enabled') == '1', volume: c.get('shareos', 'usbcopy', 'volume') ?? '',
		path: c.get('shareos', 'usbcopy', 'path') ?? folder_name('usb'), last: length(st) ? st : null };
}

// SMART values of a disk. smartctl takes more than a second per disk and rpcd
// answers one call at a time, so the status only reads what shareos-smart has
// kept: old values are handed on as they are, and the tool reads new ones in
// the background (they are there at the next poll). refresh: ask the disk now
// and wait for it – the button on Storage → Health, a self-test.
function smart_read(disk, refresh) {
	if (refresh)
		return jparse(sh_quiet(SMART + ' read ' + shq(disk)).out) ?? kind_error('smart-no-data');
	let cache = SMART_DIR + '/smart-' + disk + '.json';
	let st = stat(cache);
	let c = st ? jparse(readfile(cache) ?? '') : null;
	if (c && time() - st.mtime < SMART_MAX_AGE)
		return c;
	// old values or none, and the disk asleep (asked every 30 s at most): it
	// stays asleep. The old values still know its full model name – the kernel
	// has the first 16 characters only.
	if (disk_standby_memo(disk) === true)
		return c?.model ? { standby: true, model: c.model } : { standby: true };
	// One start a minute at most, whatever the number of disks and of polls.
	// No values yet: after a start of the box the first status asks for them
	// (the check of the box comes 10 minutes later) – and then every 10 minutes
	// at most, so that a disk which gives none is not asked again and again.
	memo(c ? 'smart-refresh' : 'smart-first', '', c ? 60 : 600, () => { system(SMART + ' refresh ' + SMART_MAX_AGE + ' >/dev/null 2>&1 </dev/null &'); return true; });
	return c;
}

function mdstat() {
	let arrays = {};
	let cur = null;
	for (let line in split(readfile('/proc/mdstat') ?? '', '\n')) {
		let m = match(line, /^(md[0-9]+) : (\S+) (\S+) (.*)$/);
		if (m) {
			cur = { name: m[1], state: m[2], level: m[3], members: map(split(trim(m[4]), ' '), (x) => replace(x, /\[[0-9]+\](\(.\))?/, '')) };
			arrays[m[1]] = cur;
			continue;
		}
		if (!cur) continue;
		let h = match(line, /\[([0-9]+)\/([0-9]+)\] \[([U_]+)\]/);
		if (h) { cur.disks = +h[1]; cur.active = +h[2]; cur.health = h[3]; }
		let p = match(line, /(resync|recovery|check|reshape) *= *([0-9.]+)%.*finish=([0-9.]+min)/);
		if (p) { cur.sync = { action: p[1], percent: +p[2], finish: p[3] }; }
		let d = match(line, /(resync|recovery)=DELAYED/);
		if (d) cur.sync = { action: d[1], percent: 0, delayed: true };
	}
	return arrays;
}

// A mirror with a disk missing: disks that were a member of it before and are
// there again (pulled, dropped out) – "back". shareos-storage repair takes
// such a disk back as it is; the page says so instead of announcing an erase.
function mark_back(arrays) {
	for (let name, a in arrays) {
		if (a.level != 'raid1' || !match(a.health ?? '', /_/)) continue;
		let parts = filter(map(glob('/sys/class/block/sd[a-z]*[0-9]'), (p) => replace(p, /^.*\//, '')), (p) => index(a.members, p) < 0);
		if (!length(parts)) continue;
		a.back = memo('mdback:' + name, join(',', parts) + '|' + join(',', a.members), 120, () => {
			let u = match(sh('mdadm --detail --export ' + shq('/dev/' + name) + ' 2>/dev/null').out, /MD_UUID=([0-9a-f:]+)/);
			let back = [];
			if (!u) return back;
			for (let p in parts) {
				let m = match(sh('mdadm --examine --export ' + shq('/dev/' + p) + ' 2>/dev/null').out, /MD_UUID=([0-9a-f:]+)/);
				let disk = replace(p, /[0-9]+$/, '');
				if (m && m[1] == u[1] && index(back, disk) < 0) push(back, disk);
			}
			return back;
		});
	}
	return arrays;
}

function storage_job() {
	let j = {};
	for (let line in split(readfile(SMART_DIR + '/job') ?? '', '\n')) {
		let m = match(line, /^([a-z]+)=(.*)$/);
		if (m) j[m[1]] = m[2];
	}
	if (j.state == 'running' && !stat(SMART_DIR + '/lock')) {
		j.state = 'error';
		j.error = j.error ?? 'job-ended';
	}
	// the error of a job is a kind with values: the sentence in the language of the box
	if (j.error != null) j = { ...j, ...line_error(j.error) };
	return length(j) ? j : null;
}

// the device of a volume. Must not touch the disks: this runs on every poll of
// the storage page and the status page, and a probe wakes sleeping disks
// (issue #155). A mounted volume: from /proc/mounts. Otherwise blkid – it
// reads every partition – kept for 10 minutes and as long as the same block
// devices exist.
function volume_device(uuid, mp, mounts) {
	for (let line in split(mounts, '\n')) {
		let f = split(line, ' ');
		if (f[1] == mp && index(f[0], '/dev/') == 0) return f[0];
	}
	if (!uuid) return null;
	return memo('voldev:' + uuid, join(',', glob('/sys/class/block/*')), 600, () => {
		let d = trim(sh('blkid -o device -t UUID=' + shq(uuid) + ' /dev/sd[a-z]* /dev/md[0-9]* /dev/loop[0-9]* 2>/dev/null | head -1').out);
		return length(d) ? d : null;
	});
}

function volumes() {
	let list = [];
	let c = cursor();
	let mounts = readfile('/proc/mounts') ?? '';
	c.foreach('storage', 'volume', function(s) {
		let name = s['.name'];
		let mp = '/mnt/' + name;
		let dev = volume_device(s.uuid, mp, mounts);
		let mounted = index(mounts, ' ' + mp + ' ') >= 0;
		// the file system as it is mounted; the one noted in the settings only
		// while the volume is not mounted
		let mfs = mounted ? match(mounts, regexp('(^|\n)\\S+ ' + mp + ' (\\S+) '))?.[2] : null;
		let v = { name, uuid: s.uuid, fstype: mfs ?? s.fstype, layout: s.layout, enabled: s.enabled != '0',
			device: dev, mountpoint: mp, mounted };
		push(list, v);
	});
	// sizes: one df for all mounted volumes
	let mps = map(filter(list, (v) => v.mounted), (v) => v.mountpoint);
	if (length(mps)) {
		let by = {};
		// -P: one line per file system, also with a long device name. A device
		// that is mounted twice is named once, under its first mount point –
		// so the rows are found by device, then by mount point.
		for (let line in split(sh('df -kP ' + join(' ', map(mps, shq))).out, '\n')) {
			let f = split(trim(line), /\s+/);
			if (length(f) >= 6 && match(f[1], /^[0-9]+$/)) { by[f[0]] ??= f; by[f[5]] = f; }
		}
		for (let v in list) {
			let f = by[v.mountpoint] ?? (v.mounted && v.device ? by[v.device] : null);
			if (f) { v.size = +f[1] * 1024; v.used = +f[2] * 1024; v.avail = +f[3] * 1024; }
		}
	}
	return list;
}

function spawn_storage(args) {
	system(sprintf('start-stop-daemon -S -b -x %s -- %s', STORAGE, join(' ', map(args, shq))));
	return { started: true };
}

/* ========== methods (joined after the helpers of all parts, see build-parts.sh) ========== */

add_methods({
	'shareos.storage': {
		// only the volumes (name, mounted, size): for pages that need no disks,
		// SMART or arrays – one df instead of a dozen programs
		volumes: {
			call: function() { return { volumes: volumes(), apps: cursor().get('storage', 'global', 'apps') }; }
		},

		status: {
			call: function() {
				let disks = [];
				for (let d in lsblk()) {
					if (d.type != 'disk' || !match(d.name, /^sd[a-z]$/)) continue;
					d.usb = is_usb(d.name);
					d.smart = d.usb ? null : smart_read(d.name, false);
					// CHECK POWER MODE does not wake a sleeping disk
					d.standby = disk_standby_memo(d.name);
					push(disks, d);
				}
				let c = cursor();
				let swaps = [];
				for (let line in slice(split(readfile('/proc/swaps') ?? '', '\n'), 1)) {
					let f = split(trim(line), /\s+/);
					if (length(f) >= 4) push(swaps, { device: f[0], size: +f[2] * 1024, used: +f[3] * 1024 });
				}
				return {
					disks,
					swaps,
					apps: c.get('storage', 'global', 'apps'),
					arrays: mark_back(mdstat()),
					volumes: volumes(),
					spindown: +(c.get('storage', 'global', 'spindown') ?? 0),
					smart_schedule: c.get('storage', 'global', 'smart_test') ?? '',
					usb: usb_mounts(),
					usb_copy: usb_copy_info(),
					job: storage_job()
				};
			}
		},

		smart: {
			args: { disk: '' },
			call: function(req) {
				if (!valid_disk(req.args.disk))
					return kind_error('disk-invalid', 'disk=' + (req.args.disk ?? ''));
				return smart_read(req.args.disk, true);
			}
		},

		// SMART self-test: short (minutes) | long (hours, reads the whole
		// disk) | abort; the disk wakes up for it. The values are read again
		// right away, so the running test shows.
		smart_test: {
			args: { disk: '', type: '' },
			call: function(req) {
				let d = req.args.disk, t = req.args.type;
				if (!valid_disk(d) || is_usb(d)) return kind_error('disk-invalid', 'disk=' + (d ?? ''));
				if (!({ short: 1, long: 1, abort: 1 })[t]) return kind_error('smart-test-invalid');
				return jparse(sh_quiet(SMART + ' test ' + shq(d) + ' ' + shq(t)).out) ?? kind_error('smart-test-refused', 'detail=');
			}
		},

		// self-tests by schedule: '' (none) | short_weekly (Sunday 03:30) |
		// long_monthly (1st of the month, 03:30) – see shareos-cron
		smart_schedule: {
			args: { mode: '' },
			call: function(req) {
				let m = req.args.mode ?? '';
				if (index([ '', 'short_weekly', 'long_monthly' ], m) < 0) return { error: 'invalid value' };
				let c = cursor();
				if (c.get('storage', 'global') != 'global') c.set('storage', 'global', 'global');
				if (m == '') c.delete('storage', 'global', 'smart_test'); else c.set('storage', 'global', 'smart_test', m);
				c.save('storage'); c.commit('storage');
				system(CRON + ' sync >/dev/null 2>&1');
				return { ok: true, mode: m };
			}
		},

		setup: {
			// layout mirror (RAID 1) | stripe (RAID 0) | span (JBOD): name + disks[2];
			// layout single: volumes [{name, disk}]
			// fs: ext4 (default), ext3, ext2, btrfs, exfat, ntfs, vfat – volumes may carry their own
			args: { layout: '', name: '', disks: [], volumes: [], swap: 1024, fs: '', confirm: false },
			call: function(req) {
				// formatting and checking load the box: not while firmware is written
				if (flash_busy()) return { error: FLASH_BUSY };
				let a = req.args;
				if (a.confirm !== true)
					return { error: 'confirm must be true' };
				let swap = a.swap == null ? 1024 : +a.swap;
				if (!(swap >= 0 && swap <= 8192))
					return { error: 'invalid swap size' };
				let sw = '--swap=' + int(swap);
				let fs = a.fs || 'ext4';
				if (!FS_DISK[fs]) return { error: 'invalid file system' };
				let j = storage_job();
				if (j?.state == 'running')
					return { error: 'a storage job is already running' };
				if (a.layout == 'mirror' || a.layout == 'stripe' || a.layout == 'span') {
					if (!valid_name(a.name)) return { error: 'invalid name' };
					if (type(a.disks) != 'array' || length(a.disks) != 2 || a.disks[0] == a.disks[1] ||
					    !valid_disk(a.disks[0]) || !valid_disk(a.disks[1]))
						return { error: 'two different disks are needed' };
					if (is_usb(a.disks[0]) || is_usb(a.disks[1]))
						return { error: 'USB drives are formatted with usb_format' };
					return spawn_storage([ 'setup', a.layout, a.name, a.disks[0], a.disks[1], sw, '--fs=' + fs, '--yes' ]);
				}
				if (a.layout == 'single') {
					if (type(a.volumes) != 'array' || !length(a.volumes))
						return { error: 'no disks given' };
					let args = [ 'setup', 'single' ], seen = {};
					for (let v in a.volumes) {
						if (!valid_name(v?.name) || !valid_disk(v?.disk) || seen[v.name] || seen[v.disk])
							return { error: 'invalid name or disk' };
						if (v.fs && !FS_DISK[v.fs]) return { error: 'invalid file system' };
						if (is_usb(v.disk)) return { error: 'USB drives are formatted with usb_format' };
						seen[v.name] = seen[v.disk] = true;
						push(args, v.name + '=' + v.disk + ':' + (v.fs || fs));
					}
					push(args, sw, '--yes');
					return spawn_storage(args);
				}
				return { error: 'unknown layout' };
			}
		},

		// a mirror with a missing disk: erase a disk and add it
		repair: {
			args: { name: '', disk: '', confirm: false },
			call: function(req) {
				// formatting and checking load the box: not while firmware is written
				if (flash_busy()) return { error: FLASH_BUSY };
				let a = req.args;
				if (a.confirm !== true) return { error: 'confirm must be true' };
				if (!valid_name(a.name)) return { error: 'invalid name' };
				if (cursor().get('storage', a.name, 'layout') != 'mirror') return { error: 'not a mirror' };
				if (!valid_disk(a.disk)) return { error: 'invalid disk' };
				if (is_usb(a.disk)) return { error: 'USB drives cannot be part of a mirror' };
				if (storage_job()?.state == 'running') return { error: 'a storage job is already running' };
				return spawn_storage([ 'repair', a.name, a.disk, '--yes' ]);
			}
		},

		// a partition that already has a file system (Alt-F, D-Link) becomes
		// a volume as it is – nothing is erased
		adopt: {
			args: { name: '', part: '' },
			call: function(req) {
				let n = req.args.name, p = req.args.part;
				if (!valid_name(n)) return { error: 'invalid name' };
				if (!match(p ?? '', /^(sd[a-z]+[0-9]+|md[0-9]+)$/)) return { error: 'invalid partition' };
				if (storage_job()?.state == 'running') return { error: 'a storage job is running' };
				let r = sh(STORAGE + ' adopt ' + shq(n) + ' ' + shq(p));
				if (r.rc != 0) return tool_error(r.out, 'adopt failed');
				system(USERS + ' sync >/dev/null 2>&1');
				return { ok: true };
			}
		},

		volume: {
			args: { name: '', action: '' },
			call: function(req) {
				let n = req.args.name, act = req.args.action;
				if (!valid_name(n)) return { error: 'invalid name' };
				if (!(act in { mount: 1, umount: 1, forget: 1 })) return { error: 'unknown action' };
				let r = sh(STORAGE + ' ' + act + ' ' + shq(n));
				if (r.rc == 0) system(USERS + ' sync >/dev/null 2>&1');
				return r.rc == 0 ? { ok: true } : tool_error(r.out, act + ' failed');
			}
		},

		// USB stick/disk: unmount and power down, then it can be pulled
		usb_eject: {
			args: { disk: '' },
			call: function(req) {
				if (!is_usb(req.args.disk)) return kind_error('not-usb', 'disk=' + req.args.disk);
				let r = sh(USB + ' eject ' + req.args.disk);
				if (r.rc != 0) return tool_error(r.out, 'eject failed');
				return { ok: true };
			}
		},

		// erase a USB stick/disk: one partition, fs: exfat (default), vfat, ntfs, ext4
		// USB button: short press copies the USB drives into volume/path
		usb_copy_config: {
			args: { enabled: false, volume: '', path: '' },
			call: function(req) {
				let a = req.args, c = cursor();
				if (type(a.enabled) != 'bool') return { error: 'invalid value' };
				let path = trim(a.path ?? '') || folder_name('usb');
				for (let part in split(path, '/')) if (!name_ok(part) || substr(part, 0, 1) == '.') return { error: 'invalid folder' };
				if (a.enabled || a.volume) {
					if (!valid_name(a.volume) || c.get('storage', a.volume) != 'volume') return { error: 'unknown volume' };
				}
				if (c.get('shareos', 'usbcopy') != 'usbcopy') c.set('shareos', 'usbcopy', 'usbcopy');
				c.set('shareos', 'usbcopy', 'enabled', a.enabled ? '1' : '0');
				c.set('shareos', 'usbcopy', 'volume', a.volume ?? '');
				c.set('shareos', 'usbcopy', 'path', path);
				c.save('shareos'); c.commit('shareos');
				return usb_copy_info();
			}
		},

		// copy now (like a short press of the USB button)
		usb_copy: {
			call: function() {
				let i = usb_copy_info();
				if (!i.volume) return { error: 'no target set' };
				if (stat('/tmp/shareos-usb.copy.lock')) return { error: 'already running' };
				if (!length(usb_mounts())) return { error: 'no USB drive' };
				system(sprintf('start-stop-daemon -S -b -x %s -- copy', USB));
				return { started: true };
			}
		},

		usb_format: {
			args: { disk: '', fs: '', name: '', confirm: false },
			call: function(req) {
				// formatting and checking load the box: not while firmware is written
				if (flash_busy()) return { error: FLASH_BUSY };
				let a = req.args;
				if (a.confirm !== true) return { error: 'confirm must be true' };
				if (!is_usb(a.disk)) return kind_error('not-usb', 'disk=' + a.disk);
				let fs = a.fs || 'exfat';
				if (!FS_USB[fs]) return { error: 'invalid file system' };
				if (type(a.name) != 'string' || !match(a.name, /^[A-Za-z0-9 _-]{1,16}$/)) return { error: 'invalid name' };
				if (storage_job()?.state == 'running') return { error: 'a storage job is already running' };
				system(sprintf('start-stop-daemon -S -b -x %s -- format %s %s %s --yes', USB, a.disk, fs, shq(a.name)));
				return { started: true };
			}
		},

		// hide the message of a finished or failed setup job
		job_clear: {
			call: function() {
				if (storage_job()?.state == 'running')
					return { error: 'a storage job is running' };
				unlink(SMART_DIR + '/job');
				return { ok: true };
			}
		},

		spindown: {
			args: { minutes: 0 },
			call: function(req) {
				let m = +req.args.minutes;
				if (m < 0 || m > 330) return { error: 'invalid value' };
				let r = sh(STORAGE + ' spindown ' + m);
				return r.rc == 0 ? { ok: true, minutes: m } : { error: trim(r.out) };
			}
		}
	}
});

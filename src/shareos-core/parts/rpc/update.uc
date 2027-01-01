// "an update is under way": what it is doing is part of the kind
function update_busy_error(state) {
	if (state == 'downloading') return kind_error('update-busy-downloading');
	if (state == 'verifying') return kind_error('update-busy-verifying');
	if (state == 'flashing') return kind_error('update-busy-flashing');
	return kind_error('update-busy', 'state=' + state);
}

/* ========== methods (joined after the helpers of all parts, see build-parts.sh) ========== */

add_methods({
	'shareos.update': {
		// the one setting of the Firmware page. It has a method of its own, so
		// that web sessions need no general write access to the settings (uci)
		set_channel: {
			args: { channel: '' },
			call: function(req) {
				if (!channel_ok(req.args.channel)) return { error: 'invalid channel' };
				let c = cursor();
				c.set('shareos', 'update', 'update');
				c.set('shareos', 'update', 'channel', req.args.channel);
				c.commit('shareos');
				return { ok: true, channel: req.args.channel };
			}
		},

		check: {
			args: { channel: 'stable' },
			call: function(req) {
				let ch = req.args.channel;
				return run_updater(ch ? [ 'check', ch ] : [ 'check' ]);
			}
		},

		// The check the interface starts by itself: in the background. Asking
		// GitHub takes up to a minute on a box without internet, and rpcd
		// answers one call at a time – the result comes with "status". Also
		// "Check now" uses it: a check inside rpcd blocked every other call, on
		// a slow box long enough for the session check of uhttpd to fail (the
		// page showed Offline and then the login).
		check_auto: {
			args: { channel: '' },
			call: function(req) {
				let ch = req.args.channel;
				return spawn_updater(channel_ok(ch) ? [ 'auto', ch ] : [ 'auto' ]);
			}
		},

		status: {
			// asked every few seconds by the interface: only when the update state changed
			call: function() {
				let d = '/tmp/shareos-update';
				return memo('update', fstamp(d + '/state.json', d + '/dl/fw.tar.part', d + '/dl/fw.tar',
					'/overlay/upgrade-result', '/overlay/upgrade-pending', '/overlay/upgrade/rootfs.squashfs', '/etc/shareos-release',
					'/etc/config/shareos'), 60,
					() => run_updater([ 'status' ]));
			}
		},

		download: {
			args: { tag: '' },
			call: function(req) {
				if (!req.args.tag)
					return { error: 'tag missing' };
				let s = run_updater([ 'status' ]);
				if (s.state == 'downloading' || s.state == 'verifying' || s.state == 'flashing')
					return update_busy_error(s.state);
				return spawn_updater([ 'download', req.args.tag ]);
			}
		},

		apply: {
			// "confirm" must be true: flashing is the one step that cannot be undone
			// "unsigned": an uploaded file without a signature of the project
			// (an own build) – the user was asked
			args: { tag: '', confirm: false, unsigned: false },
			call: function(req) {
				if (req.args.confirm !== true)
					return { error: 'confirm must be true' };
				let s = run_updater([ 'status' ]);
				if (s.state != 'ready' || s.release?.tag != req.args.tag)
					return { error: 'release not downloaded and verified' };
				let unsigned = s.release?.local && req.args.unsigned === true;
				if (s.signing && s.release?.signature != 'valid' && !unsigned)
					return kind_error('update-not-ours');
				return spawn_updater(unsigned ? [ 'apply', req.args.tag, 'unsigned' ] : [ 'apply', req.args.tag ]);
			}
		},

		cancel: {
			call: function() {
				return run_updater([ 'cancel' ]);
			}
		},

		// hide the "last update" message
		ack: {
			call: function() {
				return run_updater([ 'ack' ]);
			}
		},

		// update without internet: upload the .sysupgrade.tar of a release
		local_ticket: {
			call: function() {
				system('mkdir -p ' + FILES_TICKETS + ' /tmp/shareos-fw && chmod 700 ' + FILES_TICKETS + ' /tmp/shareos-fw; rm -f /tmp/shareos-fw/upload.tar');
				let t = new_token();
				writefile(FILES_TICKETS + '/' + t, sprintf('put\nroot\n/tmp/shareos-fw/upload.tar\n%d\nupload.tar\n', time() + 300));
				return { url: '/cgi-bin/files?t=' + t };
			}
		},

		local: {
			// sha256: content of the release's .sha256 file (optional)
			// sig: the release's .sig file, base64 (optional; without it the
			// file counts as unsigned)
			args: { sha256: '', sig: '' },
			call: function(req) {
				let sha = req.args.sha256 ?? '';
				let m = match(sha, /[0-9a-f]{64}/);
				if (sha != '' && !m) return kind_error('update-checksum-invalid');
				if (!stat('/tmp/shareos-fw/upload.tar')) return kind_error('update-no-upload');
				let s = run_updater([ 'status' ]);
				if (s.state == 'downloading' || s.state == 'verifying' || s.state == 'flashing')
					return update_busy_error(s.state);
				let sigfile = '';
				unlink('/tmp/shareos-fw/upload.sig');
				if ((req.args.sig ?? '') != '') {
					let raw = b64dec(req.args.sig);
					if (!raw || length(raw) < 8 || length(raw) > 1024) return { error: 'signature file is invalid' };
					put_file('/tmp/shareos-fw/upload.sig', raw, true);
					sigfile = '/tmp/shareos-fw/upload.sig';
				}
				return spawn_updater([ 'local', '/tmp/shareos-fw/upload.tar', m ? m[0] : '', sigfile ]);
			}
		},

		// another firmware file in D-Link format (.bin), e.g. back to Alt-F
		bin_ticket: {
			call: function() {
				system('mkdir -p ' + FILES_TICKETS + ' /tmp/shareos-fw && chmod 700 ' + FILES_TICKETS + ' /tmp/shareos-fw; rm -f /tmp/shareos-fw/upload.bin');
				let t = new_token();
				writefile(FILES_TICKETS + '/' + t, sprintf('put\nroot\n/tmp/shareos-fw/upload.bin\n%d\nupload.bin\n', time() + 300));
				return { url: '/cgi-bin/files?t=' + t };
			}
		},

		bin_info: {
			call: function() {
				if (!stat('/tmp/shareos-fw/upload.bin')) return kind_error('update-no-upload');
				let r = sh('/usr/sbin/shareos-flash-bin info /tmp/shareos-fw/upload.bin'), o = {};
				if (r.rc != 0) { unlink('/tmp/shareos-fw/upload.bin'); return tool_error(r.out); }
				for (let l in split(r.out, '\n')) { let m = match(l, /^([a-z_]+)=(.*)$/); if (m) o[m[1]] = m[2]; }
				return o;
			}
		},

		bin_write: {
			args: { confirm: false },
			call: function(req) {
				if (req.args.confirm !== true) return { error: 'confirm must be true' };
				if (!stat('/tmp/shareos-fw/upload.bin')) return kind_error('update-no-upload');
				// a NOR flash takes minutes for this (ShareOS Lite): started
				// detached, the page asks bin_status for the result
				if (board().system == 'disk') {
					unlink('/tmp/shareos-fw/bin.out');
					writefile('/tmp/shareos-fw/bin.run', '');
					system('start-stop-daemon -S -q -b -m -p /tmp/shareos-fw/bin.pid -x /bin/sh -- -c ' + shq('/usr/sbin/shareos-flash-bin write /tmp/shareos-fw/upload.bin --yes > /tmp/shareos-fw/bin.tmp 2>&1; echo "rc=$?" >> /tmp/shareos-fw/bin.tmp; rm -f /tmp/shareos-fw/upload.bin; mv /tmp/shareos-fw/bin.tmp /tmp/shareos-fw/bin.out; rm -f /tmp/shareos-fw/bin.run'));
					return { started: true };
				}
				let r = sh('/usr/sbin/shareos-flash-bin write /tmp/shareos-fw/upload.bin --yes');
				unlink('/tmp/shareos-fw/upload.bin');
				if (r.rc != 0) return tool_error(r.out);
				let m = match(r.out, /kind=([a-z]+)/);
				return { ok: true, kind: m ? m[1] : 'other' };
			}
		},

		// result of a write that was started detached
		bin_status: {
			call: function() {
				let out = readfile('/tmp/shareos-fw/bin.out');
				if (out == null) return stat('/tmp/shareos-fw/bin.run') ? { running: true } : { error: 'no firmware write was started' };
				let rc = match(out, /(^|\n)rc=([0-9]+)/);
				if (!rc || rc[2] != '0') {
					return tool_error(out, 'writing the firmware failed');
				}
				let m = match(out, /kind=([a-z]+)/);
				return { ok: true, kind: m ? m[1] : 'other' };
			}
		}
	}
});

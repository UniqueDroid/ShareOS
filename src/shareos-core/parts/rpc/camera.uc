/* ---------- permission "camera": IP cameras of the box (MediaMTX or go2rtc, admins) ---------- */

// shareos-camera <args> (JSON on stdin for set, cam-set); every value is
// checked there, camera passwords go in and never come out
const CAMERA = '/usr/sbin/shareos-camera';
const CAM_SET = [ 'enabled', 'backend', 'folder', 'keep_days', 'keep_gb' ];
const CAM_FIELDS = [ 'id', 'name', 'url', 'sub_url', 'user', 'password', 'record', 'mac' ];
const CAM_XIAOMI = [ 'username', 'password', 'captcha', 'verify', 'cloud' ];
function cam_tool(args, input) {
	let cmd = CAMERA + ' ' + join(' ', map(args, shq));
	let f = null;
	if (input != null) {
		f = '/tmp/.shareos-cam-in.' + substr(new_token(), 0, 12);
		system('umask 077; : > ' + shq(f));
		writefile(f, sprintf('%J', input));
		cmd += ' < ' + shq(f);
	}
	let r = sh(cmd);
	if (f) unlink(f);
	let j = jparse(trim(r.out) || 'null');
	return type(j) == 'object' ? j : { error: trim(r.out) || 'failed' };
}
function cam_call(grant, args, input) {
	return app_grant_perm(grant, 'camera') ? cam_tool(args, input) : { error: 'no access' };
}

/* ========== methods (joined after the helpers of all parts, see build-parts.sh) ========== */

add_methods({
	// called only by /_shareos/cgi/camera (as root, local ubus socket): the
	// box's cameras for apps with "files" + "camera", admin accounts only
	'shareos.appcamera': {
		status: { args: { grant: '' }, call: function(req) { return cam_call(req.args.grant, [ 'status' ]); } },
		log: { args: { grant: '' }, call: function(req) { return cam_call(req.args.grant, [ 'log' ]); } },
		restart: { args: { grant: '' }, call: function(req) { return cam_call(req.args.grant, [ 'restart' ]); } },
		// address, viewer account and stream addresses for the browser
		access: { args: { grant: '' }, call: function(req) { return cam_call(req.args.grant, [ 'access' ]); } },
		viewer_reset: { args: { grant: '' }, call: function(req) { return cam_call(req.args.grant, [ 'viewer-reset' ]); } },
		set: {
			args: { grant: '', enabled: false, backend: '', folder: '', keep_days: 0, keep_gb: 0 },
			call: function(req) {
				let a = req.args, i = {};
				for (let k in CAM_SET) if (a[k] != null) i[k] = a[k];
				return cam_call(a.grant, [ 'set' ], i);
			}
		},
		cam_set: {
			args: { grant: '', id: '', name: '', url: '', sub_url: '', user: '', password: '', record: false, mac: '' },
			call: function(req) {
				let a = req.args, i = {};
				for (let k in CAM_FIELDS) if (a[k] != null) i[k] = a[k];
				return cam_call(a.grant, [ 'cam-set' ], i);
			}
		},
		cam_remove: {
			args: { grant: '', id: '' },
			call: function(req) { return cam_call(req.args.grant, [ 'cam-remove', req.args.id ?? '' ]); }
		},
		// Xiaomi answers slowly: login and list come back at once, the result
		// is in xiaomi_state
		xiaomi_login: {
			args: { grant: '', username: '', password: '', captcha: '', verify: '', cloud: false },
			call: function(req) {
				let a = req.args, i = {};
				for (let k in CAM_XIAOMI) if (a[k] != null) i[k] = a[k];
				return cam_call(a.grant, [ 'xiaomi-login', '--bg' ], i);
			}
		},
		xiaomi_list: {
			args: { grant: '', region: '' },
			call: function(req) { return cam_call(req.args.grant, [ 'xiaomi-list', req.args.region ?? '', '--bg' ]); }
		},
		xiaomi_state: { args: { grant: '' }, call: function(req) { return cam_call(req.args.grant, [ 'xiaomi-state' ]); } },
		xiaomi_logout: { args: { grant: '' }, call: function(req) { return cam_call(req.args.grant, [ 'xiaomi-logout' ]); } }
	}
});

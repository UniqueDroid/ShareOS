/* ---------- MQTT broker (Mosquitto, shareos-mqtt) ---------- */

const MQTT = '/usr/sbin/shareos-mqtt';
const SENSORS = '/usr/sbin/shareos-sensors';

function mqtt_call(cmd, input, tool) {
	cmd = (tool ?? MQTT) + ' ' + cmd;
	let r = input == null ? sh(cmd) : sh_in(cmd, sprintf('%J', input)), j = null;
	try { j = json(r.out); } catch (e) { }
	return type(j) == 'object' ? j : { error: trim(r.out) || 'failed' };
}

/* ========== methods (joined after the helpers of all parts, see build-parts.sh) ========== */

add_methods({
	'shareos.mqtt': {
		status: { call: function() { return mqtt_call('status'); } },

		set: {
			args: { enabled: false, port: 1883, history: true },
			call: function(req) { return mqtt_call('set', { enabled: req.args.enabled, port: req.args.port, history: req.args.history }); }
		},

		// the answer of these two holds the password, the only time it can be read
		add: {
			args: { name: '', full: false, password: '' },
			call: function(req) { return mqtt_call('add', { name: req.args.name, full: req.args.full === true, password: req.args.password }); }
		},

		password: {
			args: { name: '', password: '' },
			call: function(req) { return mqtt_call('password', { name: req.args.name, password: req.args.password }); }
		},

		remove: {
			args: { name: '' },
			call: function(req) { return mqtt_call('remove', { name: req.args.name }); }
		},

		// the history: all series with their last value; removing one
		sensors: { call: function() { return mqtt_call('list', null, SENSORS); } },
		forget: {
			args: { id: 0 },
			call: function(req) { return mqtt_call('forget', { id: req.args.id }, SENSORS); }
		}
	},

	// the same for apps with the permission "sensors" (/_shareos/cgi/sensors): reading only
	'shareos.appsensors': {
		list: {
			args: { grant: '' },
			call: function(req) { return app_grant_perm(req.args.grant, 'sensors') ? mqtt_call('list', null, SENSORS) : { error: 'no access' }; }
		},
		data: {
			args: { grant: '', ids: [], from: 0, to: 0 },
			call: function(req) {
				if (!app_grant_perm(req.args.grant, 'sensors')) return { error: 'no access' };
				return mqtt_call('data', { ids: req.args.ids, from: req.args.from, to: req.args.to }, SENSORS);
			}
		}
	}
});

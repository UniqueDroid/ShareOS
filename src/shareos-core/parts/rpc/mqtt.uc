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

	// apps with the permission "sensors" (/_shareos/cgi/sensors) read the same.
	// Only the right is checked here: the history of a day can be more than rpcd
	// can hand over (#374)
	'shareos.appsensors': {
		allowed: {
			args: { grant: '' },
			call: function(req) { return { ok: !!app_grant_perm(req.args.grant, 'sensors') }; }
		}
	}
});

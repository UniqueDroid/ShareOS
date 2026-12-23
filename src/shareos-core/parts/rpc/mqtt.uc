/* ---------- MQTT broker (Mosquitto, shareos-mqtt) ---------- */

const MQTT = '/usr/sbin/shareos-mqtt';

function mqtt_call(cmd, input) {
	let r = input == null ? sh(MQTT + ' ' + cmd) : sh_in(MQTT + ' ' + cmd, sprintf('%J', input)), j = null;
	try { j = json(r.out); } catch (e) { }
	return type(j) == 'object' ? j : { error: trim(r.out) || 'failed' };
}

/* ========== methods (joined after the helpers of all parts, see build-parts.sh) ========== */

add_methods({
	'shareos.mqtt': {
		status: { call: function() { return mqtt_call('status'); } },

		set: {
			args: { enabled: false, port: 1883 },
			call: function(req) { return mqtt_call('set', { enabled: req.args.enabled, port: req.args.port }); }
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
		}
	}
});

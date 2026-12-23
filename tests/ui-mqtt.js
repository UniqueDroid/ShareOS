// The MQTT page (Services → MQTT) in Chromium with Playwright, against the mock
// box (tests/mock-ubus.py): the hint while the system app is missing, switching
// on, a sensor with its lines for ESPHome, a program, new password, removing.
//
//   node tests/ui-mqtt.js        (needs playwright and python3)
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function box(b, env, fn) {
	const port = 20900 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const e = { ...process.env };
	delete e.MOCK_MQTT;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore', env: { ...e, ...env } });
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		await fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
			body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, 'shareos.setup', 'apply', {}] }) });
		const p = await (await b.newContext({ viewport: { width: 1440, height: 1100 } })).newPage();
		const errors = [];
		p.on('pageerror', (err) => errors.push(err.message));
		await p.goto(url);
		await p.waitForSelector('#login-form');
		if (await p.locator('[data-view="classic"]').count()) await p.click('[data-view="classic"]');
		await p.fill('input[name=user]', 'root');
		await p.fill('input[name=pass]', 'shareos');
		await p.click('#login-form button[type=submit]');
		await sleep(1200);
		await p.goto(url + '#/services/mqtt');
		await fn(p);
		check(`no script errors (${JSON.stringify(env)})`, !errors.length, errors.join(' | '));
	} finally { srv.kill(); }
}

(async () => {
	const b = await chromium.launch();
	try {
		await box(b, { MOCK_MQTT: 'missing' }, async (p) => {
			await p.waitForSelector('text=Install from the store (Mosquitto)');
			check('not installed: the page leads to the store', await p.locator('#f-mqtt').count() === 0);
		});
		await box(b, {}, async (p) => {
			await p.waitForSelector('#f-mqtt');
			check('off, no device yet', await p.locator('text=No device yet').count() === 1 && await p.locator('#f-mqtt input[name=enabled]').isChecked() === false);
			await p.fill('#f-mqtt input[name=port]', '8200');
			await p.check('#f-mqtt input[name=enabled]');
			await p.click('#f-mqtt button[type=submit]');
			await p.waitForSelector('text=this port cannot be used');
			await sleep(300);
			check('a port in use is refused, the page shows the saved one', await p.inputValue('#f-mqtt input[name=port]') === '1883');
			await p.check('#f-mqtt input[name=enabled]');
			await p.click('#f-mqtt button[type=submit]');
			await p.waitForSelector('#f-mqtt .tag.ok');
			check('switched on: running, refused sign-ins with their address', await p.locator('text=10.241.1.77').count() === 1);

			await sleep(300);
			check('history on, values with their last state', await p.locator('#f-mqtt input[name=history]').isChecked() && await p.locator('#mqtt-sensors tbody tr').count() === 3 && await p.locator('#mqtt-sensors tr:has-text("temperature"):has-text("21.5")').count() === 1);
			await p.click('#mqtt-sensors tr:has-text("cellar") [data-act="sensor-del"]');
			await p.click('dialog button[value=yes]');
			await sleep(400);
			check('one series deleted', await p.locator('#mqtt-sensors tbody tr').count() === 2);
			await p.fill('#f-mqttadd input[name=name]', 'Living Room');
			await p.click('#f-mqttadd button[type=submit]');
			check('a name with capitals and a space is not sent', await p.locator('#mqtt-new').count() === 0);
			await p.fill('#f-mqttadd input[name=name]', 'living-room');
			await p.click('#f-mqttadd button[type=submit]');
			await p.waitForSelector('#mqtt-new');
			const y = await p.inputValue('#mqtt-yaml');
			check('a sensor: password and lines for ESPHome', await p.textContent('#mqtt-pass') === 'Kq7mWz3TnXb9RdH4' && y === 'mqtt:\n  broker: 127.0.0.1\n  username: living-room\n  password: "Kq7mWz3TnXb9RdH4"\n  topic_prefix: sensors/living-room\n  discovery: false\n  log_topic: null', y);
			if (process.env.SHOT) await p.screenshot({ path: process.env.SHOT, fullPage: true });
			await p.evaluate(() => { delete Navigator.prototype.clipboard; });
			await p.click('[data-act="mqtt-copy"]');
			check('Copy marks the lines also without https', await p.evaluate(() => document.activeElement.id === 'mqtt-yaml' && String(getSelection()).startsWith('mqtt:')));
			await p.click('[data-act="mqtt-done"]');
			check('Done: the password is gone from the page', !(await p.content()).includes('Kq7mWz3TnXb9RdH4'));
			check('the device is connected and limited to its topics', await p.locator('tr:has([data-act^="mqtt-"]):has-text("living-room") .tag.ok').count() === 1 && await p.locator('tr:has([data-act^="mqtt-"]):has-text("living-room") code:text("sensors/living-room/…")').count() === 1);

			await p.fill('#f-mqttadd input[name=name]', 'homeassistant');
			await p.selectOption('#f-mqttadd select[name=full]', '1');
			await p.fill('#f-mqttadd input[name=password]', 'my-own-password');
			await p.click('#f-mqttadd button[type=submit]');
			await p.waitForSelector('#mqtt-new');
			check('a program: its own password, no lines for ESPHome', await p.textContent('#mqtt-pass') === 'my-own-password' && await p.locator('#mqtt-yaml').count() === 0);
			await p.click('tr:has([data-act^="mqtt-"]):has-text("living-room") [data-act="mqtt-pass"]');
			await p.click('dialog button[value=yes]');
			await p.waitForSelector('#mqtt-yaml');
			check('new password: shown for that device', await p.textContent('#mqtt-new .tag') === 'living-room');
			await p.goto(p.url().replace(/#.*/, '#/services/status'));
			await sleep(300);
			await p.goto(p.url().replace(/#.*/, '#/services/mqtt'));
			await p.waitForSelector('#f-mqtt');
			check('after leaving the page the password is not shown again', await p.locator('#mqtt-new').count() === 0);
			await p.click('tr:has([data-act^="mqtt-"]):has-text("living-room") [data-act="mqtt-del"]');
			await p.click('dialog button[value=yes]');
			await sleep(400);
			check('removed', await p.locator('tr:has([data-act^="mqtt-"]):has-text("living-room")').count() === 0 && await p.locator('tr:has-text("homeassistant")').count() === 1);
		});
	} finally { await b.close(); }
	console.log(`${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

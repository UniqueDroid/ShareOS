// The update channel on System → Firmware, in Chromium with Playwright against
// the mock box (tests/mock-ubus.py, MOCK_NO_CHECK=1: no check yet since the
// box started, as after an update). The page shows the channel that is set,
// not "Stable" because there is no check to read it from.
//
//   node tests/ui-update-channel.js        (needs playwright and python3)
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

(async () => {
	const port = 19800 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore', env: { ...process.env, MOCK_NO_CHECK: '1' } });
	const b = await chromium.launch();
	const call = (obj, m, args) => fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, m, args] }) });
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		await call('shareos.setup', 'apply', {});
		await call('shareos.update', 'set_channel', { channel: 'beta' });
		const p = await (await b.newContext({ viewport: { width: 1440, height: 1000 } })).newPage();
		const errors = [];
		p.on('pageerror', (err) => errors.push(err.message));
		await p.goto(url);
		await p.waitForSelector('#login-form');
		if (await p.locator('[data-view="classic"]').count()) await p.click('[data-view="classic"]');
		await p.fill('input[name=user]', 'root');
		await p.fill('input[name=pass]', 'shareos');
		await p.click('#login-form button[type=submit]');
		await sleep(1000);
		await p.goto(url + '#/system/firmware');
		await p.waitForSelector('#channel');
		await sleep(800);
		check('no check yet: the channel that is set is selected', await p.locator('#channel').inputValue() === 'beta', await p.locator('#channel').inputValue());
		const head = await p.locator('.k span', { hasText: 'Latest' }).first().innerText();
		check('no check yet: the newest version is named with that channel', /Beta/i.test(head), head);
		await p.selectOption('#channel', 'stable');
		await sleep(1500);
		await p.reload();
		await p.waitForSelector('#channel');
		await sleep(800);
		check('a channel chosen on the page is still selected after reloading it', await p.locator('#channel').inputValue() === 'stable', await p.locator('#channel').inputValue());
		check('no script errors', !errors.length, errors.join(' | '));
	} finally { await b.close(); srv.kill(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

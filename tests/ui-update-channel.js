// The update channel on System → Firmware, in Chromium with Playwright against
// the mock box (tests/mock-ubus.py, MOCK_NO_CHECK=1: no check yet since the
// box started, as after an update). The page shows the channel that is set,
// not "Stable" because there is no check to read it from. On the channel Stable
// without a finished release it says so instead of "up to date", and the setup
// of a new box with a test version offers Beta first.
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
	} finally { srv.kill(); }

	// a check on the channel Stable: every release of the mock is a pre-release
	const port2 = port + 100, url2 = `http://127.0.0.1:${port2}/`;
	const srv2 = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port2)], { stdio: 'ignore' });
	const call2 = (obj, m, args) => fetch(url2 + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, m, args] }) }).then((r) => r.json()).then((d) => d.result[1]);
	const login = async () => {
		const p = await (await b.newContext({ viewport: { width: 1440, height: 1000 } })).newPage();
		await p.goto(url2);
		await p.waitForSelector('#login-form');
		if (await p.locator('[data-view="classic"]').count()) await p.click('[data-view="classic"]');
		await p.fill('input[name=user]', 'root');
		await p.fill('input[name=pass]', 'shareos');
		await p.click('#login-form button[type=submit]');
		await sleep(1200);
		return p;
	};
	const toUpdates = async (p) => {
		for (let i = 0; i < 6 && !(await p.locator('input[name=fr-channel]').count()); i++) { await p.click('[data-act="fr-next"]'); await sleep(200); }
		return p.locator('input[name=fr-channel]:checked').inputValue();
	};
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url2); break; } catch (err) { await sleep(150); } }
		await call2('shareos.update', 'set_channel', { channel: 'stable' });
		// the setup of a new box
		let p = await login();
		check('new box with a test version: the setup offers Beta first', await toUpdates(p) === 'beta');
		const card = await p.locator('label', { has: p.locator('input[name=fr-channel][value=stable]') }).innerText();
		check('… and does not recommend Stable, but says that it brings no updates', /gets no updates/.test(card) && !/recommended/.test(card), card);
		// skipped
		await p.click('[data-act="fr-skip"]');
		await p.locator('dialog button, .dlg button, .modal button', { hasText: 'Skip' }).last().click();
		await sleep(1200);
		check('setup skipped: the channel is Beta', (await call2('shareos.update', 'status', {})).channel === 'beta');
		// the firmware page
		await p.goto(url2 + '#/system/firmware');
		await p.waitForSelector('#channel');
		await sleep(800);
		check('channel Beta: no note about finished versions', await p.locator('#no-stable').count() === 0);
		await p.selectOption('#channel', 'stable');
		await p.waitForSelector('#no-stable', { timeout: 15000 }).catch(() => { });
		check('channel Stable without a finished release: the page names Beta', /Choose the channel Beta/.test(await p.locator('#no-stable').innerText().catch(() => '')));
		await sleep(4500);
		await p.click('[data-act="check"]');
		const toast = p.locator('#toast, .toast', { hasText: 'no finished version' });
		await toast.first().waitFor({ timeout: 15000 }).catch(() => { });
		check('Check now says so, too', await toast.count() > 0);
		check('… and not "up to date"', !/up to date/i.test(await p.locator('body').innerText()));
		// a box that is set up: the channel somebody chose stays
		await call2('shareos.setup', 'reset', {});
		p = await login();
		check('setup shown again: the channel that was chosen stays', await toUpdates(p) === 'stable');
	} finally { await b.close(); srv2.kill(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

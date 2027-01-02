// "Check now" on System → Firmware, in Chromium with Playwright against the
// mock box (tests/mock-ubus.py). The check runs on the box in the background
// (check_auto) and the page waits for its result in the status: a check inside
// the ubus call blocked rpcd, and on the DNS-323 the page went Offline and
// back to the login meanwhile. Second run with MOCK_CHECK_FAIL: no internet.
//
// Third: a system that runs for the first time after an update (DNS-1200-05,
// DNS-323) is not confirmed yet – the page must not ask for a restart.
//
//   node tests/ui-update-check.js        (needs playwright and python3)
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function run(b, env, page = null) {
	const port = 19700 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore', env: { ...process.env, ...env } });
	const calls = [];
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		await fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
			body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, 'shareos.setup', 'apply', {}] }) });
		const p = await (await b.newContext({ viewport: { width: 1440, height: 1000 } })).newPage();
		const errors = [];
		p.on('pageerror', (err) => errors.push(err.message));
		p.on('request', (r) => { if (r.url().endsWith('/ubus')) { try { const j = JSON.parse(r.postData()); calls.push(j.params[1] + '.' + j.params[2]); } catch (err) { /* not JSON */ } } });
		await p.goto(url);
		await p.waitForSelector('#login-form');
		if (await p.locator('[data-view="classic"]').count()) await p.click('[data-view="classic"]');
		await p.fill('input[name=user]', 'root');
		await p.fill('input[name=pass]', 'shareos');
		await p.click('#login-form button[type=submit]');
		await sleep(1000);
		await p.goto(url + '#/system/firmware');
		await p.waitForSelector('[data-act="check"]');
		await sleep(500);
		if (page) return await page(p);
		calls.length = 0;
		await p.click('[data-act="check"]');
		const toast = await p.waitForFunction(() => [...document.querySelectorAll('.toast, #toasts *')].map((e) => e.textContent).join(' | ').match(/available|up to date|Check failed[^|]*/)?.[0], null, { timeout: 20000 }).then((h) => h.jsonValue()).catch(() => '');
		return { toast, calls: [...calls], login: await p.locator('#login-form').isVisible(), errors };
	} finally { srv.kill(); }
}

(async () => {
	const b = await chromium.launch();
	try {
		let r = await run(b, {});
		check('Check now starts the check in the background, not inside the ubus call', r.calls.includes('shareos.update.check_auto') && !r.calls.includes('shareos.update.check'), r.calls.join(' '));
		check('its result arrives with the status and is shown', /available|up to date/.test(r.toast), r.toast);
		check('the session stays', !r.login);
		check('no script errors', !r.errors.length, r.errors.join(' | '));
		r = await run(b, { MOCK_CHECK_FAIL: '1' });
		check('no internet: the reason of the failed check is shown', /Check failed: \u2063?GitHub could not be reached\. curl: \(6\)/.test(r.toast), r.toast);
		check('no internet: the session stays', !r.login);
		const t = Date.now();
		r = await run(b, { MOCK_CHECK_ERROR: '1' });
		check('an error of the updater itself is shown at once, not after the timeout', /Check failed: \u2063?The firmware name of this box is not known/.test(r.toast) && Date.now() - t < 15000, r.toast);
		await run(b, { MOCK_TRIAL: '15' }, async (p) => {
			const text = () => p.locator('#main, main').first().innerText();
			let s = await text();
			check('a system on trial: the page says that it runs and is being checked', /The new system is running/.test(s) && /Do not restart it yet/.test(s), s.slice(0, 200));
			check('and has no message or button that asks for a restart', !/Reboot needed|Reboot now/.test(s) && !await p.locator('main .banner [data-act="reboot"]').count());
			// the buttons of System → Power & reset warn as well (Cancel: nothing happens)
			const dialog = async (act) => {
				await p.evaluate(() => { location.hash = '#/system/power'; });
				await p.click(`[data-act="${act}"]`);
				const d = await p.waitForSelector('dialog.dlg');
				const t2 = await d.innerText();
				await d.$eval('button[value=no]', (x) => x.click());
				await p.waitForSelector('dialog.dlg', { state: 'detached' });
				return t2;
			};
			s = await dialog('reboot');
			check('System → Power & reset: Restart warns that the box goes back to the previous version', /goes back to the previous version/.test(s) && /Reboot anyway/i.test(s), s);
			s = await dialog('poweroff');
			check('and Power off too', /starts with the previous version/.test(s) && /Power off anyway/i.test(s), s);
			await p.click('[data-act="factory"]');
			const refused = await p.waitForFunction(() => /still checking the new system/.test([...document.querySelectorAll('.toast')].map((x) => x.textContent).join()), null, { timeout: 5000 }).then(() => true, () => false);
			check('a factory reset does not begin meanwhile', refused && !await p.locator('dialog.dlg').count());
			await p.evaluate(() => { location.hash = '#/system/firmware'; });
			const done = await p.waitForFunction(() => /installed successfully/.test(document.body.innerText), null, { timeout: 20000 }).then(() => true).catch(() => false);
			s = await text();
			check('the result of the update appears without loading the page again', done && !/The new system is running/.test(s), s.slice(0, 200));
			s = await dialog('reboot');
			check('confirmed: the usual question', /reconnects on its own/.test(s) && !/previous version/.test(s), s);
		});
	} finally { await b.close(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

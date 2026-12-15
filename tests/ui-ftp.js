// The FTP server page (Services → FTP server) in Chromium with Playwright,
// against the mock box (tests/mock-ubus.py): the hint while the system app is
// missing, the settings, what is refused, and what the page shows once it runs.
//
//   node tests/ui-ftp.js        (needs playwright and python3)
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function box(b, env, fn) {
	const port = 19900 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const e = { ...process.env };
	delete e.MOCK_FTP;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore', env: { ...e, ...env } });
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		await fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
			body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, 'shareos.setup', 'apply', {}] }) });
		const p = await (await b.newContext({ viewport: { width: 1440, height: 1000 } })).newPage();
		const errors = [];
		p.on('pageerror', (err) => errors.push(err.message));
		await p.goto(url);
		await p.waitForSelector('#login-form');
		if (await p.locator('[data-view="classic"]').count()) await p.click('[data-view="classic"]');
		await p.fill('input[name=user]', 'root');
		await p.fill('input[name=pass]', 'shareos');
		await p.click('#login-form button[type=submit]');
		await sleep(1200);
		await p.goto(url + '#/services/ftp');
		await fn(p);
		check(`no script errors (${JSON.stringify(env)})`, !errors.length, errors.join(' | '));
	} finally { srv.kill(); }
}

(async () => {
	const b = await chromium.launch();
	try {
		await box(b, { MOCK_FTP: 'missing' }, async (p) => {
			await p.waitForSelector('text=Install from the store (FTP server)');
			check('not installed: the page leads to the store, no settings', await p.locator('#f-ftp').count() === 0 && await p.locator('a[href="#/apps/store"]').count() === 1);
			check('the tab is in the menu of Services', await p.locator('.subtabs a.on[href="#/services/ftp"]').innerText() === 'FTP SERVER');
		});
		await box(b, {}, async (p) => {
			await p.waitForSelector('#f-ftp');
			let t = await p.locator('main').innerText();
			check('installed and off: says so, port 21, not only encrypted', /The FTP server is switched off\./.test(t) && await p.inputValue('#f-ftp input[name=port]') === '21'
				&& !(await p.isChecked('#f-ftp input[name=secure]')) && !(await p.isChecked('#f-ftp input[name=enabled]')));
			check('the notes name who may connect and warn about plain FTP', /local network and from VPNs/.test(t) && /Without encryption/.test(t) && /root cannot sign in/.test(t));
			await p.check('#f-ftp input[name=enabled]');
			await p.fill('#f-ftp input[name=port]', '80');
			await p.click('#f-ftp button[type=submit]');
			await p.waitForSelector('.toast', { timeout: 5000 }).catch(() => {});
			check('a port another service uses is refused with the box\'s words', /this port cannot be used/.test(await p.locator('body').innerText()));
			await p.waitForSelector('#f-ftp');
			await p.fill('#f-ftp input[name=port]', '2121');
			await p.check('#f-ftp input[name=enabled]');
			await p.check('#f-ftp input[name=secure]');
			await p.click('#f-ftp button[type=submit]');
			await p.waitForSelector('text=CONNECTED', { timeout: 8000 }).catch(() => {});
			t = await p.locator('main').innerText();
			check('switched on: running, only encrypted, the address with its port', /running/.test(t) && /only encrypted/.test(t) && /ftp:\/\/127\.0\.0\.1:2121\//.test(t), t.slice(0, 200));
			check('who is connected is listed', /anna/.test(t) && /10\.241\.1\.23/.test(t));
		});
	} finally { await b.close(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

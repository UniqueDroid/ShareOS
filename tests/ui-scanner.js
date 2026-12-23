// The scanner page (Services → Scanners) in Chromium with Playwright, against
// the mock box (tests/mock-ubus.py): the hint while the system app is missing,
// no scanner, the Scan button with progress and cancel, the network switch.
//
//   node tests/ui-scanner.js        (needs playwright and python3)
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
	const port = 20000 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const e = { ...process.env };
	delete e.MOCK_SCANNER;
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
		await p.goto(url + '#/services/scanner');
		await fn(p);
		check(`no script errors (${JSON.stringify(env)})`, !errors.length, errors.join(' | '));
	} finally { srv.kill(); }
}

(async () => {
	const b = await chromium.launch();
	try {
		await box(b, { MOCK_SCANNER: 'missing' }, async (p) => {
			await p.waitForSelector('text=Install from the store (SANE + AirSane)');
			check('not installed: the page leads to the store, nothing to scan', await p.locator('#f-scan, #f-scn').count() === 0);
			// a scanner in the network needs no app
			await p.fill('#f-scnnet input[name=address]', '192.168.0.99');
			await p.click('#f-scnnet button[type=submit]');
			await p.waitForSelector('text=no scanner answers at this address');
			await p.locator('#f-scnnet input[name=address]').blur();
			await p.click('[data-act="scn-find"]');
			await p.click('[data-act="scn-add"]');
			await p.waitForSelector('#f-scan');
			if (process.env.SHOT_NET) await p.screenshot({ path: process.env.SHOT_NET, fullPage: true });
			check('found, added: the Scan form without the app', await p.locator('.tag:text("network scanner")').count() === 1 && await p.locator('.tag.ok:text("added")').count() === 1 && await p.locator('#f-scn').count() === 0);
			check('only the formats it has', (await p.locator('#f-scan select[name=format] option').allInnerTexts()).join() === 'PDF,JPEG');
			await p.click('#f-scan button[type=submit]');
			await p.waitForSelector('text=The scanner is scanning …');
			await p.waitForSelector('text=Scan_2026-12-22_21-30-05.pdf', { timeout: 15000 });
			await p.click('[data-act="scn-remove"]');
			await p.click('.modal button:text("Remove"), dialog button:text("Remove"), .dlg button:text("Remove")');
			await sleep(500);
			check('removed: the Scan form is gone', await p.locator('#f-scan').count() === 0 && await p.locator('.tag:text("network scanner")').count() === 0);
			check('the tab is in the menu of Services', await p.locator('.subtabs a.on[href="#/services/scanner"]').innerText() === 'SCANNERS');
		});
		await box(b, { MOCK_SCANNER: 'none' }, async (p) => {
			await p.waitForSelector('text=No USB scanner found.');
			check('no scanner: no Scan form, but the search and the switch', await p.locator('#f-scan').count() === 0 && await p.locator('[data-act="scn-refresh"]').count() === 1 && await p.locator('#f-scn').count() === 1);
		});
		await box(b, {}, async (p) => {
			await p.waitForSelector('#f-scan');
			if (process.env.SHOT) await p.screenshot({ path: process.env.SHOT, fullPage: true });
			const f = (n) => `#f-scan select[name=${n}]`;
			check('defaults: color, 300 dpi, A4, PDF', await p.inputValue(f('mode')) === 'color' && await p.inputValue(f('dpi')) === '300' && await p.inputValue(f('size')) === 'a4' && await p.inputValue(f('format')) === 'pdf');
			check('targets: shares and Paperless inboxes', (await p.locator(f('target') + ' option').allInnerTexts()).join() === 'photos,media,Paperless: anna');
			// the other scanner has fewer resolutions
			await p.selectOption(f('dpi'), '400');
			await p.selectOption(f('scanner'), { label: 'Canon CanoScan LiDE 70' });
			await sleep(200);
			check('another scanner: its resolutions, the nearest one chosen', (await p.locator(f('dpi') + ' option').count()) === 4 && await p.inputValue(f('dpi')) === '300', await p.inputValue(f('dpi')));
			await p.selectOption(f('target'), 'inbox:u_anna');
			await p.selectOption(f('format'), 'png');
			const sent = p.waitForRequest((r) => r.method() === 'POST' && /"scan"/.test(r.postData() || '') && /shareos\.scanner/.test(r.postData()));
			await p.click('#f-scan button[type=submit]');
			const a = JSON.parse((await sent).postData()), args = (Array.isArray(a) ? a[0] : a).params[3];
			check('Scan sends what was chosen', args.scanner === 'canon_lide70:libusb:001:005' && args.target === 'inbox:u_anna' && args.format === 'png' && args.dpi === 300 && args.mode === 'color' && args.size === 'a4', JSON.stringify(args));
			await p.waitForSelector('[data-act="scn-cancel"]');
			check('while it scans: no second scan, Cancel', await p.isDisabled('#f-scan button[type=submit]'));
			await p.waitForSelector('text=Scan_2026-12-22_21-30-05.png', { timeout: 15000 });
			check('done: the file and where it is', /saved/.test(await p.innerText('#scn-job')) && /Paperless: anna/.test(await p.innerText('#scn-job')));
			check('the choice stays', await p.inputValue(f('target')) === 'inbox:u_anna' && await p.inputValue(f('format')) === 'png');
			await p.click('#f-scan button[type=submit]');
			await p.click('[data-act="scn-cancel"]');
			await p.waitForSelector('text=The scan was canceled.');
			check('Cancel', !(await p.isDisabled('#f-scan button[type=submit]')));
			await p.check('#f-scn input[name=enabled]');
			await p.click('#f-scn button[type=submit]');
			await p.waitForSelector('.tag.ok:text("in the network")');   // (the label of the switch says it too)
			check('shared in the network', await p.isChecked('#f-scn input[name=enabled]') && await p.locator('.tag.ok:text("in the network")').count() === 2);
			// the page looks again by itself while a list is open: not redrawn
			await p.focus(f('size'));
			await p.evaluate(() => { document.querySelector('#f-scan select[name=size]').dataset.same = '1'; });
			await p.evaluate(() => loadScanner());
			await sleep(400);
			check('an open field is not redrawn', await p.locator('#f-scan select[data-same="1"]').count() === 1);
		});
	} finally { await b.close(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

// The fields for choosing a file, in Chromium with Playwright against the mock
// box: our own words in the chosen language, the name of the file, the keyboard,
// a redraw, an emptied form.
//
//   node tests/ui-file-fields.js        (needs playwright and python3)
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
	const port = 20200 + Math.floor(Math.random() * 90), url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore' });
	const b = await chromium.launch();
	const ubus = (obj, method, args) => fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, method, args] }) }).then((r) => r.json());
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		await ubus('shareos.setup', 'apply', {});
		if (process.env.UI_LANG) await ubus('shareos.ui', 'set', { lang: process.env.UI_LANG });
		const p = await (await b.newContext({ viewport: { width: 1440, height: 1000 } })).newPage();
		const errors = [];
		p.on('pageerror', (err) => errors.push(err.message));
		await p.goto(url);
		await p.waitForSelector('#login-form');
		if (await p.locator('[data-view="classic"]').count()) await p.click('[data-view="classic"]');
		await p.fill('input[name=user]', 'root');
		await p.fill('input[name=pass]', 'shareos');
		await p.click('#login-form button[type=submit]');
		await p.waitForSelector('#tabs a.tab');
		const T = process.env.UI_LANG === 'de' ? ['Datei auswählen', 'Keine gewählt'] : ['Choose file', 'No file chosen'];
		const texts = () => p.locator('#main .fpick').evaluateAll((l) => l.map((x) => x.querySelector('b').textContent + '|' + x.querySelector('i').textContent));
		const file = (name) => ({ name, mimeType: 'application/octet-stream', buffer: Buffer.from('x') });

		for (const [page, min] of [['system/firmware', 2], ['system/backup', 1], ['system/network', 2], ['apps/store', 1]]) {
			await p.goto(url + '#/' + page);
			await p.waitForSelector('#main .fpick', { timeout: 8000 }).catch(() => {});
			await sleep(200);
			const l = await texts();
			check(`${page}: our own words`, l.length >= min && l.every((x) => x === T.join('|')), l.join(' ; ') || 'no field');
			check(`${page}: no field of the browser in sight`, await p.evaluate(() => [...document.querySelectorAll('#main input[type=file]:not([hidden])')].every((x) => x.closest('.fpick') && getComputedStyle(x).opacity === '0')));
		}

		await p.goto(url + '#/system/firmware');
		const one = p.locator('#main .fpick').first(), inp = one.locator('input'), name = one.locator('i');
		await inp.waitFor({ state: 'attached' });
		check('the real field covers all of it', await one.evaluate((x) => { const a = x.getBoundingClientRect(), f = x.querySelector('input'); return [[4, 4], [a.width - 4, a.height - 4], [a.width / 2, a.height / 2]].every(([dx, dy]) => document.elementFromPoint(a.left + dx, a.top + dy) === f) || a.top > innerHeight; }));
		const [dlg] = await Promise.all([p.waitForEvent('filechooser', { timeout: 5000 }), one.click()]);
		await dlg.setFiles(file('Installed.tar'));
		check('a click opens the choice, the name shows, untranslated', await name.textContent() === 'Installed.tar', await name.textContent());
		await p.evaluate(() => renderMain());
		await sleep(200);
		check('kept when the page is drawn again', await name.textContent() === 'Installed.tar' && await inp.evaluate((x) => x.files.length) === 1, await name.textContent());
		await inp.evaluate((x) => x.form.reset());
		await sleep(100);
		check('an emptied form says so again', await name.textContent() === T[1], await name.textContent());
		await inp.focus();
		const [byKey] = await Promise.all([p.waitForEvent('filechooser', { timeout: 5000 }), p.keyboard.press('Enter')]);
		check('works with the keyboard', !!byKey);
		if (process.env.SHOT) await p.locator('#main form:has(.fpick)').first().screenshot({ path: process.env.SHOT });
		check('no script errors', !errors.length, errors.join(' | '));
	} finally { await b.close(); srv.kill(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

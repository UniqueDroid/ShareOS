// "Open with" in the file browser, in Chromium with Playwright against the mock
// box (tests/mock-ubus.py): which apps fbOpeners() offers for a file name, and
// in which order. An app that opens only its own files names them with an
// extension of several parts (".recipevault.json") and is not offered for
// every other ".json"; the longest matching extension comes first, then
// editors before viewers.
//
//   node tests/ui-open-with.js        (needs playwright and python3)
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const APPS = [
	{ id: 'webpad', opens: [{ ext: ['.txt', '.json', '.md'], mode: 'edit' }] },
	{ id: 'viewer', opens: [{ ext: ['.json', '.log'], mode: 'view' }] },
	{ id: 'recipevault', opens: [{ ext: ['.recipevault.json'], mode: 'edit' }] },
	{ id: 'board', opens: [{ ext: ['.board.json'], mode: 'view' }, { ext: ['.json'], mode: 'edit' }] },
];

(async () => {
	const port = 19900 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore' });
	const b = await chromium.launch();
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

		const offered = (name) => p.evaluate(([apps, n]) => { S.fbApps = { apps }; return fbOpeners(n).map((a) => a.id); }, [APPS, name]);
		const eq = (a, b) => JSON.stringify(a) === JSON.stringify(b);

		let r = await offered('config.json');
		check('a plain .json: only the apps that open any JSON, editors first', eq(r, ['webpad', 'board', 'viewer']), JSON.stringify(r));
		r = await offered('Rezepte.RecipeVault.json');
		check('its own file: the app of the two-part extension first, whatever the case', eq(r, ['recipevault', 'webpad', 'board', 'viewer']), JSON.stringify(r));
		r = await offered('plan.board.json');
		check('the longer extension wins over the mode of a shorter one', eq(r, ['board', 'webpad', 'viewer']), JSON.stringify(r));
		r = await offered('.recipevault.json');
		check('a name that is only the extension is not taken for it', !r.includes('recipevault'), JSON.stringify(r));
		r = await offered('notes.jsonx');
		check('an extension must end the name', eq(r, []), JSON.stringify(r));
		r = await offered('README');
		check('a name without extension: no app', eq(r, []), JSON.stringify(r));
		// the row of a file: size, date and its buttons in one line
		await p.evaluate(() => { location.hash = '#/shares/files'; });
		await p.waitForSelector('.fbt tbody tr');
		await p.evaluate(() => {
			// two apps next to Download, whatever the mock box has: the same cells as in filesView
			const tr = document.querySelector('.fbt tbody tr'), td = tr.lastElementChild;
			td.innerHTML = '<button class="btn sm ghost">JAPT ↗</button> <button class="btn sm ghost">TinyPDF ↗</button><button class="btn sm ghost"><svg width="16" height="16"></svg></button>';
			tr.children[2].textContent = '40.7 KB'; tr.children[3].textContent = '26/12/2026, 13:48';
			tr.children[1].querySelector('span:last-child').textContent = '2026-12-25 2318 Gmail - screencapture-shareos-2026-12-24-12_51_33.pdf';
		});
		const lines = () => p.evaluate(() => {
			const td = document.querySelector('.fbt tbody tr').children, r = document.createRange(), one = (el) => { r.selectNodeContents(el); return new Set([...r.getClientRects()].map((x) => Math.round(x.top + x.height / 2) >> 4)).size; };
			return { buttons: new Set([...td[4].children].map((x) => Math.round(x.getBoundingClientRect().top + x.getBoundingClientRect().height / 2))).size, size: one(td[2]), date: one(td[3]), name: td[1].offsetWidth };
		});
		await p.setViewportSize({ width: 1300, height: 900 });
		let l = await lines();
		check('two apps and Download in one line, size and date too', l.buttons === 1 && l.size === 1 && l.date === 1 && l.name > 200, JSON.stringify(l));
		if (process.env.SHOT) await p.screenshot({ path: process.env.SHOT });
		await p.setViewportSize({ width: 800, height: 900 });
		l = await lines();
		check('a narrow window: the name keeps some room', l.name > 150, JSON.stringify(l));
		check('no script errors', !errors.length, errors.join(' | '));
	} finally { await b.close(); srv.kill(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

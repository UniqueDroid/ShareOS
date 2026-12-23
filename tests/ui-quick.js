// Quick links at the right of the main menu (System → Appearance), in Chromium
// with Playwright against the mock box: choosing, the three looks, the page one
// is on, too little room, a phone, an area that is switched off.
//
//   node tests/ui-quick.js        (needs playwright and python3)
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
	const port = 20100 + Math.floor(Math.random() * 90), url = `http://127.0.0.1:${port}/`;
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
		check('nothing chosen: the menu as before', await p.locator('.qk').count() === 0);

		await p.goto(url + '#/system/appearance');
		const sel = p.locator('.opt-quick');
		await sel.nth(0).selectOption('services/dlna');
		await sel.nth(1).selectOption('shares/files');
		await sel.nth(2).selectOption('system/logs');
		const links = () => p.locator('.qk a').evaluateAll((l) => l.map((a) => a.getAttribute('href')).join());
		check('three pages, in the chosen order', await links() === '#/services/dlna,#/shares/files,#/system/logs', await links());
		const geo = () => p.evaluate(() => { const q = document.querySelector('.qk').getBoundingClientRect(), t = document.querySelector('#tabs > a.tab').getBoundingClientRect(), n = document.querySelector('#tabs').getBoundingClientRect(); return { row: Math.abs(q.top - t.top) < 2, h: Math.round(q.height - t.height), right: Math.round(n.right - q.right), tight: document.querySelector('.qk').classList.contains('tight') }; });
		for (const s of ['tile', 'outline', 'bar']) {
			await p.selectOption('#opt-quickstyle', s);
			await sleep(200);
			const g = await geo();
			check(`${s}: in the row of the menu, as high, at the right`, g.row && g.h === 0 && g.right === 0, JSON.stringify(g));
			if (process.env.SHOT) await p.screenshot({ path: `${process.env.SHOT}-${s}.png`, clip: { x: 0, y: 160, width: 1440, height: 110 } });
		}
		if (process.env.SHOT) await p.locator('.panel', { has: p.locator('#opt-quickstyle') }).screenshot({ path: `${process.env.SHOT}-panel.png` });
		await sel.nth(2).selectOption('services/dlna');
		check('a page chosen twice moves', await links() === '#/shares/files,#/services/dlna' && await sel.nth(0).inputValue() === '', await links());
		await p.click('.qk a[href="#/shares/files"]');
		await sleep(300);
		check('a click opens the page, its link is marked', await p.evaluate(() => location.hash === '#/shares/files' && document.querySelector('.qk a.on')?.getAttribute('href') === '#/shares/files' && document.querySelectorAll('.qk a.on').length === 1));
		await p.reload();
		await p.waitForSelector('.qk');
		check('kept on the box', await links() === '#/shares/files,#/services/dlna' && await p.locator('.qk-bar').count() === 1);

		await p.setViewportSize({ width: 900, height: 900 });
		await sleep(300);
		const wrapped = await geo();
		check('no room: never wider than the page', await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth), JSON.stringify(wrapped));
		await p.setViewportSize({ width: 390, height: 800 });
		await sleep(300);
		check('phone: a line of their own, over the full width', await p.evaluate(() => { const q = document.querySelector('.qk').getBoundingClientRect(), n = document.querySelector('#tabs').getBoundingClientRect(); return Math.abs(q.width - n.width) < 2 && document.documentElement.scrollWidth <= innerWidth; }));
		await p.setViewportSize({ width: 1440, height: 1000 });

		await ubus('shareos.ui', 'set', { quick: ['apps/store', 'system/nowhere', 'system/logs'], areas: { apps: false } });
		await p.reload();
		await p.waitForSelector('.qk');
		check('an area that is off and an unknown page are left out', await links() === '#/system/logs', await links());
		check('no script errors', !errors.length, errors.join(' | '));
	} finally { await b.close(); srv.kill(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

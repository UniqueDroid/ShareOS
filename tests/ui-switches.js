// Three small switches in Chromium with Playwright, against the mock box
// (tests/mock-ubus.py): the own tab of a module (Apps -> Installed), messages
// in the header (System -> Messages), removing the certificate authority
// (System -> Network).
//
//   node tests/ui-switches.js        (needs playwright and python3)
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
	const port = 20300 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const e = { ...process.env };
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
		await p.goto(url + '#/apps/installed');
		await fn(p);
		check(`no script errors (${JSON.stringify(env)})`, !errors.length, errors.join(' | '));
	} finally { srv.kill(); }
}

(async () => {
	const b = await chromium.launch();
	try {
		await box(b, { MOCK_VIEWS: '1' }, async (p) => {
			const go = async (h) => { await p.evaluate((x) => { location.hash = x; }, h); await sleep(700); };
			const tab = (id) => p.locator(`#tabs a[href="#/${id}"]`);
			// --- own tab of a module
			await p.evaluate(async () => {
				for (const id of ['paperless']) if (!S.apps.installed.apps.some((a) => a.id === id)) await rpc('shareos.apps', 'install', { id });
			}).catch(() => {});
			await sleep(4000);
			await go('#/overview'); await go('#/apps/installed');
			await p.waitForSelector('.app-tab');
			const ids = await p.locator('.app-tab').evaluateAll((l) => l.map((x) => x.dataset.id));
			check('only modules with a tab have the switch', ids.length > 0 && ids.every((x) => ['cloud', 'paperless', 'dnsfilter'].includes(x)), ids.join());
			const m = ids[0], sw = `.app-tab[data-id="${m}"]`;
			check('on at first, the tab is there', await p.isChecked(sw) && await tab(m).count() === 1);
			if (process.env.SHOT_APPS) await p.screenshot({ path: process.env.SHOT_APPS, fullPage: true });
			await p.uncheck(sw);
			await p.waitForFunction((x) => !document.querySelector(`#tabs a[href="#/${x}"]`), m);
			check('off: the tab is gone, the others stay', await p.locator('#tabs a.tab').count() >= 6);
			await p.click(`.card a.btn[href="#/${m}"], td a.btn[href="#/${m}"]`);
			await sleep(600);
			check('"Open" still opens the page', await p.evaluate(() => S.route.tab) === m);
			await p.reload(); await sleep(1500);
			check('kept on the box: still hidden after a reload, the page too', await tab(m).count() === 0 && await p.evaluate(() => S.route.tab) === m);
			await p.click('[data-act="side-view"]');
			await sleep(1200);
			check('sidebar view: hidden there, too', await p.locator(`.sd-g:not(.sd-q) a[href="#/${m}"]`).count() === 0);
			// --- messages
			check('sidebar view: messages in the bar', await p.locator('#hd a.chip[href="#/system/notifications"]').count() === 1);
			await go('#/system/notifications');
			await p.waitForSelector('#note-chip');
			check('messages: on at first', await p.isChecked('#note-chip'));
			await p.uncheck('#note-chip');
			await p.waitForSelector('text=The header shows no messages now, not even errors.');
			check('off: gone from the bar, the list stays', await p.locator('#hd a.chip[href="#/system/notifications"]').count() === 0 && await p.locator('.note-item').count() > 0);
			await p.click('[data-act="classic-view"]');
			await sleep(1200);
			check('classic view: gone from the header', await p.locator('#tabs a.tab').count() > 0 && await p.locator('#hd a.chip[href="#/system/notifications"]').count() === 0);
			if (process.env.SHOT_NOTES) await p.screenshot({ path: process.env.SHOT_NOTES });
			await p.reload(); await sleep(1500);
			check('kept on the box', await p.locator('#hd a.chip[href="#/system/notifications"]').count() === 0 && !await p.isChecked('#note-chip'));
			await p.check('#note-chip');
			await p.waitForSelector('#hd a.chip[href="#/system/notifications"]');
			check('on again: back in the header', true);
			await go('#/apps/installed');
			await p.check(sw);
			await p.waitForSelector(`#tabs a[href="#/${m}"]`);
			check('the tab is back', true);
			// --- certificate authority
			await go('#/system/network');
			await p.click('[data-act="ca-init"]');
			await p.waitForSelector('[data-act="ca-remove"]');
			if (process.env.SHOT_CA) await p.locator('.panel', { has: p.locator('[data-act="ca-remove"]') }).screenshot({ path: process.env.SHOT_CA });
			await p.click('[data-act="ca-remove"]');
			check('asks first; the box does not use it: no word about that', !/self-signed/.test(await p.innerText('.dlg')) && /cannot be undone/.test(await p.innerText('.dlg')));
			await p.click('.dlg button:text-is("Cancel")');
			check('Cancel: it stays', await p.locator('[data-act="ca-remove"]').count() === 1);
			await p.click('[data-act="ca-web"]');
			await p.click('.dlg .btn.primary, .dlg .btn.danger');
			await p.waitForSelector('text=this box uses it', { timeout: 15000 });
			await p.click('[data-act="ca-remove"]');
			check('the box uses it: says that a self-signed one follows', /new self-signed certificate/.test(await p.innerText('.dlg')));
			await p.click('.dlg button:text-is("Remove")');
			await p.waitForSelector('[data-act="ca-init"]');
			check('removed: it can be created again', await p.locator('[data-act="ca-remove"]').count() === 0);
		});
	} finally { await b.close(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

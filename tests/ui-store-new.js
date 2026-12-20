// "New" in the app store, in Chromium with Playwright against the mock box
// (tests/mock-ubus.py, MOCK_NEW_APPS: apps the box first saw two days ago).
// The store has a category "New" with those apps and a NEW tag on their
// rows; the STORE tab counts the apps that came after the account's last
// visit of the store, and opening the store counts as that visit.
//
//   node tests/ui-store-new.js        (needs playwright and python3)
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function run(b, env) {
	const port = 19700 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore', env: { ...process.env, ...env } });
	const call = (obj, m, args) => fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, m, args] }) });
	const ctx = await b.newContext({ viewport: { width: 1440, height: 1000 } });
	const p = await ctx.newPage();
	const errors = [];
	p.on('pageerror', (err) => errors.push(err.message));
	for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
	await call('shareos.setup', 'apply', {});
	await p.goto(url);
	await p.waitForSelector('#login-form');
	if (await p.locator('[data-view="classic"]').count()) await p.click('[data-view="classic"]');
	await p.fill('input[name=user]', 'root');
	await p.fill('input[name=pass]', 'shareos');
	await p.click('#login-form button[type=submit]');
	await sleep(1000);
	await p.goto(url + '#/apps/installed');
	await p.waitForSelector('nav.subtabs a[href="#/apps/store"]');
	await sleep(1200);
	return { p, url, errors, done: async () => { await ctx.close(); srv.kill(); } };
}

const storeTab = (p) => p.locator('nav.subtabs a[href="#/apps/store"]').innerText();

(async () => {
	const b = await chromium.launch();
	try {
		// two new apps
		let r = await run(b, { MOCK_NEW_APPS: 'webpad,htop' });
		let tab = await storeTab(r.p);
		check('the STORE tab counts the new apps before the first visit', /STORE\s*2/.test(tab), tab);
		await r.p.goto(r.url + '#/apps/store');
		await r.p.waitForSelector('[data-act="app-cat"][data-cat="new"]');
		const btn = await r.p.locator('[data-act="app-cat"][data-cat="new"]').innerText();
		check('the store has a category "New" with the number of new apps', /New\s*2/.test(btn), btn);
		const tags = await r.p.locator('table.store td b + .tag.ok', { hasText: 'NEW' }).count();
		check('the new apps carry a NEW tag in the list', tags === 2, String(tags));
		await r.p.click('[data-act="app-cat"][data-cat="new"]');
		await sleep(400);
		const rows = await r.p.locator('table.store tr[data-q]').count();
		check('"New" shows only the new apps', rows === 2, String(rows));
		await r.p.goto(r.url + '#/apps/installed');
		await sleep(800);
		tab = await storeTab(r.p);
		check('after the visit of the store the counter is gone', !/\d/.test(tab), tab);
		await r.p.goto(r.url + '#/apps/store');
		await sleep(800);
		check('the NEW tags stay after the visit', await r.p.locator('table.store .tag.ok', { hasText: 'NEW' }).count() === 2);
		check('no script errors', !r.errors.length, r.errors.join(' | '));
		await r.done();

		// no new app: no counter, no category
		r = await run(b, {});
		tab = await storeTab(r.p);
		check('no new app: no counter on the STORE tab', !/\d/.test(tab), tab);
		await r.p.goto(r.url + '#/apps/store');
		await r.p.waitForSelector('[data-act="app-cat"][data-cat="all"]');
		check('no new app: no category "New"', await r.p.locator('[data-act="app-cat"][data-cat="new"]').count() === 0);
		check('no new app: no NEW tag', await r.p.locator('table.store .tag.ok', { hasText: 'NEW' }).count() === 0);
		await r.done();
	} finally { await b.close(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

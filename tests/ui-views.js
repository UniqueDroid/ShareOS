// The views of the interface in Chromium with Playwright, against the mock box
// (tests/mock-ubus.py): the card "VIEWS" under System -> Appearance with the
// choice of the view and the switches for the login page and the header, the
// choice in the settings of a plain user.
//
//   node tests/ui-views.js        (needs playwright and python3)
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
	const port = 20400 + Math.floor(Math.random() * 90);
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
		await p.goto(url + '#/system/appearance');
		await fn(p);
		check(`no script errors (${JSON.stringify(env)})`, !errors.length, errors.join(' | '));
	} finally { srv.kill(); }
}

(async () => {
	const b = await chromium.launch();
	try {
		await box(b, {}, async (p) => {
			const card = p.locator('.panel', { has: p.locator('.opt-view') }), hd = () => p.locator('#hd [data-act="desk-view"], #hd [data-act="side-view"], #hd [data-act="classic-view"]').count();
			const login = async (user, pass) => { await p.fill('input[name=user]', user); await p.fill('input[name=pass]', pass); await p.click('#login-form button[type=submit]'); };
			await p.waitForSelector('.opt-view');
			check('at first: classic view, both switches on, buttons for the other two in the header', await hd() === 2 && await p.locator('.opt-view:checked').count() === 2 && await card.locator('.vbtn.on[data-view="classic"]').count() === 1);
			check('all three views are there, without an app', await card.locator('.vbtn').count() === 3);
			if (process.env.SHOT) await p.screenshot({ path: process.env.SHOT, fullPage: true });
			await p.uncheck('.opt-view[data-k="view_header"]');
			await p.waitForFunction(() => !document.querySelector('#hd [data-act="desk-view"]'));
			check('header switched off: no buttons, at once', await hd() === 0);
			await p.check('.opt-view[data-k="view_header"]');
			await p.waitForSelector('#hd [data-act="desk-view"]');
			check('and on again', await hd() === 2);
			await p.uncheck('.opt-view[data-k="view_header"]');
			await p.uncheck('.opt-view[data-k="view_login"]');
			await sleep(400);
			// the choice in the card
			await card.locator('.vbtn[data-view="side"]').click();
			await p.waitForSelector('.sd .opt-view');
			check('Sidebar chosen in the card: this view, same page, no buttons in the bar', await p.evaluate(() => location.hash) === '#/system/appearance' && await hd() === 0 && await card.locator('.vbtn.on[data-view="side"]').count() === 1);
			await card.locator('.vbtn[data-view="desktop"]').click();
			await p.waitForSelector('#dk .dk-ico');
			check('Desktop chosen in the card', true);
			// the login page: no choice, but the view stays
			await p.click('[data-dk=start]');
			await p.click('#dk-start [data-dk=logout]');
			await p.waitForSelector('#login-form');
			check('login page: no choice', await p.locator('.viewpick').count() === 0);
			if (process.env.SHOT_LOGIN) await p.screenshot({ path: process.env.SHOT_LOGIN });
			await login('root', 'shareos');
			await p.waitForSelector('#dk .dk-ico');
			check('after signing in: the view this browser had', true);
			await p.click('#dk-av');
			await p.click('#dk-menu [data-dk="classic"]');
			await p.waitForSelector('#tabs a.tab');
			check('the desktop has its own way back', true);
			await p.evaluate(() => { location.hash = '#/system/appearance'; });
			await p.waitForSelector('.opt-view');
			await p.check('.opt-view[data-k="view_login"]');
			await sleep(400);
			await p.click('[data-act="logout"]');
			await p.waitForSelector('#login-form .viewpick');
			check('switched on: the choice on the login page', await p.locator('#login-form .vbtn').count() === 3 && await p.locator('#login-form .vbtn.on[data-view="classic"]').count() === 1);
			// a plain user has no Appearance page
			await login('anna', 'anna123');
			await sleep(1200);
			await p.evaluate(() => { location.hash = '#/settings'; });
			await p.waitForSelector('#f-mypass');
			check('plain user: the choice in the settings, no switches', await p.locator('.viewpick .vbtn').count() === 3 && await p.locator('.opt-view').count() === 0);
			if (process.env.SHOT_USER) await p.screenshot({ path: process.env.SHOT_USER, fullPage: true });
			await p.click('.viewpick .vbtn[data-view="side"]');
			await p.waitForSelector('.sd');
			check('plain user: changes the view', true);
			await p.setViewportSize({ width: 390, height: 844 });
			await sleep(300);
			check('fits on a phone', await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
		});
	} finally { await b.close(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

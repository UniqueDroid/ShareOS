// Sidebar view (sidebar.js): menu at the side, one bar at the top, the pages of
// the classic view – in Chromium with Playwright against the mock box: choosing
// it on the login page and in the header, menu, look, a plain user, a phone.
//
//   node tests/ui-sidebar.js        (needs playwright and python3)
//   SHOTS=/tmp/side node tests/ui-sidebar.js   also writes screenshots
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
const SHOTS = process.env.SHOTS;
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

(async () => {
	const port = 20300 + Math.floor(Math.random() * 90), url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore', env: { ...process.env, MOCK_VIEWS: '1' } });
	const b = await chromium.launch();
	const ubus = (obj, method, args) => fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, method, args] }) }).then((r) => r.json());
	const errors = [];
	const open = async (viewport) => {
		const p = await (await b.newContext({ viewport })).newPage();
		p.on('pageerror', (err) => errors.push(err.message));
		await p.goto(url);
		await p.waitForSelector('#login-form');
		return p;
	};
	const login = async (p, user, pass) => {
		await p.fill('input[name=user]', user);
		await p.fill('input[name=pass]', pass);
		await p.click('#login-form button[type=submit]');
	};
	const shot = (p, n) => SHOTS && p.screenshot({ path: SHOTS + '-' + n + '.png' });
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		await ubus('shareos.setup', 'apply', {});
		if (process.env.UI_LANG) await ubus('shareos.ui', 'set', { lang: process.env.UI_LANG });
		await ubus('shareos.ui', 'set', { quick: ['shares/files', 'system/logs'] });
		const p = await open({ width: 1440, height: 900 });
		check('login: third button for the view', await p.locator('.vbtn[data-view]').count() === 3);
		await p.click('[data-view="side"]');
		check('login: its name is shown', await p.locator('[data-vname="side"]').isVisible() && !await p.locator('[data-vname="desktop"]').isVisible());
		await shot(p, 'login');
		await login(p, 'root', 'shareos');
		await p.waitForSelector('.sd .sd-nav a');
		await p.waitForSelector('.sd-foot dl');
		check('menu at the side, no header, menu or footer of the classic view', await p.locator('.sd-side').isVisible() && await p.locator('.hd, .tabs, .ft').count() === 0);
		const links = await p.locator('.sd-g:not(.sd-q) a').evaluateAll((l) => l.map((a) => a.getAttribute('href').slice(2)).join());
		check('all areas in the menu', links === 'overview,storage,shares,services,apps,cloud,paperless,dnsfilter,system', links);
		check('quick links in the sidebar', await p.locator('.sd-q a').evaluateAll((l) => l.map((a) => a.getAttribute('href').slice(2)).join()) === 'shares/files,system/logs');
		check('host at the top, address and version at the foot', (await p.textContent('.sd-host')).includes('skynet-nas') && (await p.textContent('.sd-foot')).includes('10.241.1.106'));
		await shot(p, 'overview');
		await p.click('.sd-nav a[href="#/storage"]');
		await p.waitForSelector('#main .subtabs');
		check('page of the classic view with its sub pages', await p.locator('#main .subtabs a.st').count() === 4);
		check('the menu and the title show where one is', await p.locator('.sd-a.on').getAttribute('href') === '#/storage' && await p.locator('.sd-title b').count() === 1 && await p.locator('.sd-title span').count() === 1);
		let bad = '';
		for (const h of ['shares/users', 'services/mqtt', 'apps/store', 'cloud', 'paperless', 'dnsfilter', 'system/appearance', 'system/firmware']) {
			await p.goto(url + '#/' + h);
			await sleep(400);
			if (await p.locator('#main [data-act="page-reload"]').count() || (await p.textContent('#main')).length < 80 || await p.evaluate(() => document.documentElement.scrollWidth > innerWidth)) bad += h + ' ';
		}
		check('every area opens, nothing wider than the window', !bad, bad);
		await p.click('.sd-burger');
		check('only the icons', (await p.locator('.sd-side').boundingBox()).width < 80 && !await p.locator('.sd-a span').first().isVisible());
		await p.reload();
		await p.waitForSelector('.sd .sd-nav a');
		check('… also after a reload, and still this view', await p.locator('.sd.slim').count() === 1);
		await p.click('.sd-burger');
		await ubus('shareos.ui', 'set', { style: 'glass', theme: 'light', accent: 'teal' });
		await p.reload();
		await p.waitForSelector('.sd .sd-nav a');
		check('look: glass, light, accent colour', await p.locator('#app.side-view.glass.light.acc-teal').count() === 1);
		await shot(p, 'glass-light');
		await p.click('[data-act="classic-view"]');
		await p.waitForSelector('#tabs a.tab');
		check('button to the classic view', await p.locator('.sd').count() === 0 && await p.locator('#app.side-view').count() === 0);
		await p.click('[data-act="side-view"]');
		await p.waitForSelector('.sd .sd-nav a');
		check('… and back', await p.locator('.tabs').count() === 0);
		await p.click('[data-act="desk-view"]');
		await p.waitForSelector('#dk');
		await p.click('#dk-av');
		await p.click('#dk-menu [data-dk="side"]');
		await p.waitForSelector('.sd .sd-nav a');
		check('to the desktop and back', await p.locator('#dk').count() === 0);
		await p.click('[data-act="logout"]');
		await p.waitForSelector('#login-form');
		check('login page: this view is remembered, its frame is gone', await p.locator('.vbtn.on[data-view="side"]').count() === 1 && await p.locator('#app.side-view').count() === 0);
		await login(p, 'anna', 'anna123');
		await p.waitForSelector('.sd .sd-nav a');
		check('a plain user: "My ShareOS" in the sidebar, no address of the box', await p.locator('.sd-nav a[href="#/me"].on').count() === 1 && await p.locator('.sd-nav a[href="#/system"]').count() === 0 && await p.locator('.sd-foot dl').count() === 0);

		const m = await open({ width: 390, height: 800 });
		await m.click('[data-view="side"]');
		await login(m, 'root', 'shareos');
		await m.waitForSelector('.sd .sd-nav a', { state: 'attached' });
		check('phone: the menu is out of the way, no sideways scrolling', !await m.locator('.sd-side').isVisible() && await m.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
		await m.click('.sd-burger');
		await sleep(400);
		check('phone: the button brings it in', await m.locator('.sd-side').isVisible() && await m.locator('.sd-side').evaluate((e) => { const r = e.getBoundingClientRect(); return r.left >= 0 && r.right <= innerWidth; }));
		await shot(m, 'phone');
		await m.click('.sd-nav a[href="#/storage"]');
		await sleep(400);
		check('phone: a click opens the page and closes the menu', !await m.locator('.sd-side').isVisible() && await m.locator('#main .subtabs').count() === 1);
		check('no script errors', !errors.length, errors.join(' | '));
	} catch (err) { check('test ran through', false, err.message.split('\n')[0]); }
	await b.close(); srv.kill();
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

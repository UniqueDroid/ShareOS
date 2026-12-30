// The screenshots of the website (website/assets/shots) in the look of a new box:
// dark, blue, style Glass, English. Taken in Chromium with Playwright against the
// sample box (tests/mock-ubus.py), so nothing in them comes from a real box.
//
//   node tools/screenshots.js <version> [catalog.json]     (needs playwright, python3)
//
// version: what the pictures show as the version of the box, e.g. 0.4.0-beta.7
// catalog.json: the catalog of ShareOS-Apps for the picture of the app store;
// without it the store shows the three apps of the sample box.
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const OUT = path.join(TOP, 'website/assets/shots');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function box(b, port, env, size, fn) {
	const url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore', env: { ...process.env, ...env } });
	const ubus = (obj, method, args = {}) => fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, method, args] }) }).then((r) => r.json());
	try {
		for (let i = 0; i < 60; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		await ubus('shareos.ui', 'set', { theme: 'dark', accent: 'blue', style: 'glass', lang: 'en' });
		const p = await (await b.newContext({ viewport: size, locale: 'en-GB', reducedMotion: 'reduce' })).newPage();
		p.on('pageerror', (err) => { console.error('script error: ' + err.message); process.exitCode = 1; });
		await fn(p, url, ubus);
	} finally { srv.kill(); }
}

async function login(p, url, view) {
	await p.goto(url);
	await p.waitForSelector('#login-form');
	await p.click(`[data-view="${view}"]`);
	await p.fill('input[name=user]', 'root');
	await p.fill('input[name=pass]', 'shareos');
	await p.click('#login-form button[type=submit]');
	await sleep(1500);
}

// WebP, written by the browser itself: a third of the size of the PNG
const shot = async (p, name) => {
	const png = (await p.screenshot()).toString('base64');
	const q = await p.context().newPage();
	const webp = await q.evaluate(async (d) => {
		const i = new Image(); i.src = 'data:image/png;base64,' + d; await i.decode();
		const c = Object.assign(document.createElement('canvas'), { width: i.width, height: i.height });
		c.getContext('2d').drawImage(i, 0, 0);
		return c.toDataURL('image/webp', 0.92).split(',')[1];
	}, png);
	await q.close();
	fs.writeFileSync(path.join(OUT, name + '.webp'), Buffer.from(webp, 'base64'));
	console.log(name);
};

(async () => {
	const version = process.argv[2];
	if (!version) { console.error('usage: node tools/screenshots.js <version> [catalog.json]'); process.exit(2); }
	fs.mkdirSync(OUT, { recursive: true });
	const demo = { MOCK_DEMO: version, ...(process.argv[3] ? { SHAREOS_MOCK_CATALOG: path.resolve(process.argv[3]) } : {}) };
	const b = await chromium.launch();
	try {
		await box(b, 20701, demo, { width: 1280, height: 960 }, async (p, url, ubus) => {
			await ubus('shareos.setup', 'apply');
			await login(p, url, 'classic');
			for (const [name, page] of [['overview', 'overview'], ['storage', 'storage'], ['shares', 'shares'], ['files', 'shares/files'],
				['cloud', 'cloud'], ['dnsfilter', 'dnsfilter'], ['store', 'apps/store']]) {
				await p.goto(url + '#/' + page);
				// the overview draws its curves from a few samples
				await sleep(name === 'overview' ? 32000 : 1500);
				await shot(p, name);
			}
		});
		await box(b, 20702, demo, { width: 1440, height: 960 }, async (p, url, ubus) => {
			await ubus('shareos.setup', 'apply');
			await login(p, url, 'desktop');
			await p.waitForSelector('#dk .dk-ico');
			// two windows side by side
			for (const [id, x] of [['files', 110], ['storage', 770]]) {
				await p.dblclick(`.dk-ico[data-open="${id}"]`);
				await sleep(1200);
				await p.evaluate(([i, left]) => Object.assign(document.querySelector(`.dk-win[data-id="${i}"]`).style, { left: left + 'px', top: '70px', width: '640px', height: '780px' }), [id, x]);
			}
			await sleep(500);
			await shot(p, 'desktop');
		});
		await box(b, 20703, { ...demo, MOCK_DISKS: 'empty' }, { width: 1280, height: 960 }, async (p, url) => {
			await login(p, url, 'classic');
			await shot(p, 'wizard');
		});
	} finally { await b.close(); }
})();

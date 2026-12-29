// The header on a phone. Its row – notices, ONLINE, the buttons – is aligned to
// the right and does not wrap, so what does not fit left the page on the left:
// at 390 px the "+5" of the hidden notices was cut in half, and an unread error
// was nowhere to be seen. Checked in German (the longest texts) against the
// mock box (tests/mock-ubus.py), which has one unread error and four notices.
//
//   node tests/ui-phone.js        (needs playwright and python3)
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
	const port = 20200 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore' });
	const b = await chromium.launch();
	const ubus = (obj, method, args = {}) => fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, method, args] }) }).then((r) => r.json());
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		await ubus('shareos.setup', 'apply');
		await ubus('shareos.ui', 'set', { lang: 'de' });
		// 390: a current iPhone, 360: a common Android phone, 320: the smallest still in use
		for (const width of [390, 360, 320]) {
			const p = await (await b.newContext({ viewport: { width, height: 800 } })).newPage();
			const errors = [];
			p.on('pageerror', (err) => errors.push(err.message));
			await p.goto(url);
			await p.waitForSelector('#login-form');
			if (await p.locator('[data-view="classic"]').count()) await p.click('[data-view="classic"]');
			await p.fill('input[name=user]', 'root');
			await p.fill('input[name=pass]', 'shareos');
			await p.click('#login-form button[type=submit]');
			await p.waitForSelector('#hd .side .row .chip.keep');
			await p.waitForFunction(() => document.querySelector('#hd .side .row .chip.err, #hd .side .row .chip.more:not([hidden])'));
			await sleep(700);
			const row = await p.$$eval('#hd .side .row > *', (l) => l.filter((e) => !e.hidden && e.offsetWidth).map((e) => {
				const r = e.getBoundingClientRect();
				return { what: e.textContent.trim().slice(0, 12) || e.getAttribute('aria-label') || e.className, left: Math.round(r.left), right: Math.round(r.right) };
			}));
			const out = row.filter((e) => e.left < 0 || e.right > width);
			check(`${width} px: everything in the header row is on the page`, !out.length, out.map((e) => `${e.what}: ${e.left}…${e.right}`).join(', '));
			const red = await p.$$eval('#hd .side .row .chip.err', (l) => l.some((e) => !e.hidden && e.offsetWidth));
			check(`${width} px: the unread error shows in red, as a notice or on the "+n" of the hidden ones`, red);
			check(`${width} px: the page is not wider than the phone`, await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
			check(`${width} px: no script errors`, !errors.length, errors.join(' | '));
			await p.context().close();
		}
	} catch (e) {
		check('the test ran to its end', false, e.message.split('\n')[0]);
	} finally { await b.close(); srv.kill(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

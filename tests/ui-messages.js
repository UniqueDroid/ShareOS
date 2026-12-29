// System -> Messages in the language of the box. A message of the box is kept
// as its kind and its values, and the box makes the text in its language
// (shareos-notify, usr/share/shareos/notify.json) – the page shows it as it
// comes. Before, a message had a German and an English text: every other
// language got the English one, half translated by the interface ("Mettre à
// jour available: …"). A message of an app is a text as it is and stays so.
// Against the mock box (tests/mock-ubus.py), which lists messages as the box does.
//
//   node tests/ui-messages.js        (needs playwright and python3)
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
// the texts of the messages are built from po/, not kept in the repository
require('child_process').execFileSync(path.join(TOP, 'src/shareos-core/build-parts.sh'), { stdio: 'inherit' });
const TEXTS = JSON.parse(fs.readFileSync(path.join(TOP, 'src/shareos-core/usr/share/shareos/notify.json'), 'utf8'));
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const fill = (s, a) => s.replace(/\{([a-z_]+)\}/g, (x, k) => a[k] ?? '');

(async () => {
	const port = 20300 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore', env: { ...process.env, MOCK_APP_NOTE: '1' } });
	const b = await chromium.launch();
	const ubus = (obj, method, args = {}) => fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, method, args] }) }).then((r) => r.json());
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		await ubus('shareos.setup', 'apply');
		const p = await (await b.newContext({ viewport: { width: 1440, height: 1000 } })).newPage();
		const errors = [];
		p.on('pageerror', (err) => errors.push(err.message));
		let first = true;
		for (const lang of ['en', 'de', 'fr', 'ar']) {
			await ubus('shareos.ui', 'set', { lang });
			await p.goto(url);
			if (first) {
				await p.waitForSelector('#login-form');
				if (await p.locator('[data-view="classic"]').count()) await p.click('[data-view="classic"]');
				await p.fill('input[name=user]', 'root');
				await p.fill('input[name=pass]', 'shareos');
				await p.click('#login-form button[type=submit]');
				first = false;
			}
			await p.waitForSelector('#main');
			await p.goto(url + '#/system/notifications');
			await p.waitForSelector('.note-item');
			await sleep(500);
			const titles = await p.$$eval('.note-item b.name', (l) => l.map((x) => x.textContent.trim()));
			const bodies = await p.$$eval('.note-item p', (l) => l.map((x) => x.textContent.trim()));
			const T = TEXTS[lang];
			const raid = [fill(T['raid-degraded'][0], { md: 'md0' }), fill(T['raid-degraded'][1], { health: 'U_' })];
			check(`${lang}: the RAID message with the title of that language`, titles.includes(raid[0]), titles.join(' | '));
			check(`${lang}: and its text, whole`, bodies.includes(raid[1]), bodies.join(' | '));
			check(`${lang}: "Update available" with the version`, titles.includes(fill(T['update-available'][0], { version: '0.1.0-beta.9' })), titles.join(' | '));
			// the message of an app: its own words, also where they are words of the interface
			check(`${lang}: the message of an app stays as the app wrote it`, titles.includes('Pinger: Check and Recovery') && bodies.includes('Services stopped and running again'), titles.concat(bodies).join(' | '));
		}
		check('English and German differ, French and Arabic are neither', new Set(['en', 'de', 'fr', 'ar'].map((l) => TEXTS[l]['raid-degraded'][0])).size === 4);
		check('no script errors', !errors.length, errors.join(' | '));
	} catch (e) {
		check('the test ran to its end', false, e.message.split('\n')[0]);
	} finally { await b.close(); srv.kill(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

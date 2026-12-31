// The log of a snapshot or cloud job in Chromium with Playwright, against the
// mock box (tests/mock-ubus.py): it grows while the job runs, stays at its end
// unless someone scrolled up, has its last lines when the job has ended, and
// can be downloaded in full.
//
//   node tests/ui-joblog.js        (needs playwright and python3)
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const box = (p) => p.evaluate(() => { const b = document.querySelector('pre.joblog'); return b && { text: b.textContent, lines: b.textContent.split('\n').length, top: b.scrollTop, end: b.scrollHeight - b.scrollTop - b.clientHeight < 24 }; });

(async () => {
	const port = 20800 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore' });
	const b = await chromium.launch();
	const ubus = (obj, method, args = {}) => fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, method, args] }) }).then((r) => r.json());
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		await ubus('shareos.setup', 'apply');
		const p = await (await b.newContext({ viewport: { width: 1440, height: 1000 }, acceptDownloads: true })).newPage();
		const errors = [];
		p.on('pageerror', (err) => errors.push(err.message));
		await p.goto(url);
		await p.waitForSelector('#login-form');
		if (await p.locator('[data-view="classic"]').count()) await p.click('[data-view="classic"]');
		await p.fill('input[name=user]', 'root');
		await p.fill('input[name=pass]', 'shareos');
		await p.click('#login-form button[type=submit]');
		await p.waitForSelector('#main .sec');

		for (const [what, hash, act, job] of [['snapshots', '#/storage/snapshots', 'sn-log', 'photos'], ['cloud', '#/cloud', 'cl-jlog', 'nc_documents']]) {
			if (what === 'snapshots') await ubus('shareos.snapshots', 'run', { name: job });
			await p.evaluate((h) => { location.hash = h; }, hash);
			await p.click(`[data-act="${act}"][data-name="${job}"]`);
			await p.waitForSelector('pre.joblog');
			const a = await box(p);
			check(`${what}: a running job has a log`, a.lines > 10, a.text.slice(0, 60));
			check(`${what}: the end of the log is in view`, a.end);
			await sleep(5000);
			const c = await box(p);
			check(`${what}: the log grows by itself`, c && c.lines > a.lines, `${a.lines} -> ${c && c.lines}`);
			check(`${what}: and stays at its end`, c.end);
			await p.evaluate(() => { document.querySelector('pre.joblog').scrollTop = 40; });
			await sleep(5000);
			const d = await box(p);
			check(`${what}: scrolled up, the place is kept`, d.lines > c.lines && Math.abs(d.top - 40) < 3, `${c.lines} -> ${d.lines}, ${d.top}`);
			await p.waitForSelector('text=Only the end of the log is shown', { timeout: 30000 });
			check(`${what}: a long log says that this is only its end`, true);
			const [dl] = await Promise.all([p.waitForEvent('download'), p.click('[data-act$="-logget"]')]);
			check(`${what}: download with the name of the job`, dl.suggestedFilename() === `${what}-${job}.log`, dl.suggestedFilename());
			if (what === 'snapshots') {
				await ubus('shareos.snapshots', 'stop', { name: job });
				await sleep(4000);
				check('snapshots: the last lines are there when the job has ended', (await box(p)).text.includes('rsync 0'));
			}
			await p.click('[data-act$="-logclose"]');
			await sleep(5000);
			check(`${what}: closed, it stays closed`, !await box(p));
		}
		check('no error in the page', !errors.length, errors.join('; '));
	} finally {
		await b.close();
		srv.kill();
	}
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

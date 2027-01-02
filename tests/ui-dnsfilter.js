// The page of the DNS filter, in Chromium with Playwright against the mock box
// (tests/mock-ubus.py): a change is a job in the background – the page waits for
// its result without losing what was typed – and a box with little memory is
// told so before the filter is switched on.
//
//   node tests/ui-dnsfilter.js        (needs playwright and python3)
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function run(b, env, test) {
	const port = 19800 + Math.floor(Math.random() * 90), url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore', env: { ...process.env, ...env } });
	const call = (obj, method, args = {}) => fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, method, args] }) });
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		await call('shareos.setup', 'apply');
		const p = await (await b.newContext({ viewport: { width: 1440, height: 1000 } })).newPage();
		const errors = [];
		p.on('pageerror', (err) => errors.push(err.message));
		await p.goto(url);
		await p.waitForSelector('#login-form');
		if (await p.locator('[data-view="classic"]').count()) await p.click('[data-view="classic"]');
		await p.fill('input[name=user]', 'root');
		await p.fill('input[name=pass]', 'shareos');
		await p.click('#login-form button[type=submit]');
		await sleep(1000);
		await p.goto(url + '#/dnsfilter');
		await p.waitForSelector('#f-df');
		await test(p, () => p.locator('.dfv').innerText());
		check('no script errors', !errors.length, errors.join(' | '));
	} finally { srv.kill(); }
}

(async () => {
	const b = await chromium.launch();
	try {
		await run(b, { MOCK_DNS_SLOW: '3' }, async (p, text) => {
			check('a box with enough memory: no warning', !/little memory/.test(await text()));
			await p.check('#f-df input[name=enabled]');
			await p.click('#f-df button[type=submit]');
			await p.waitForSelector('#df-busy:not([hidden])', { timeout: 3000 });
			check('switching on: the page says that it is being applied, its buttons wait', await p.isDisabled('#f-df button[type=submit]'));
			const starting = await p.waitForFunction(() => /is starting and loading/.test(document.querySelector('.dfv')?.innerText || ''), null, { timeout: 12000 }).then(() => true, () => false);
			check('then that it starts', starting, (await text()).slice(0, 200));
			await p.waitForSelector('#f-dfrw', { timeout: 20000 });
			check('and that it runs, with lists and entries', /AdGuard DNS filter/.test(await text()) && /printer\.skynet\.lan/.test(await text()));
			await p.fill('#f-dfrw input[name=domain]', 'nas2.home.lan');
			await p.click('#f-dfrw button[type=submit]');
			await p.waitForSelector('.toast', { timeout: 8000 });
			check('a refused entry: the reason is shown, what was typed stays', /a host name such as/.test(await p.locator('.toast').first().innerText())
				&& await p.inputValue('#f-dfrw input[name=domain]') === 'nas2.home.lan' && !await p.isDisabled('#f-dfrw button[type=submit]'));
			await p.fill('#f-dfrw input[name=answer]', '192.168.1.7');
			await p.click('#f-dfrw button[type=submit]');
			const added = await p.waitForFunction(() => [...document.querySelectorAll('.dfv td')].some((x) => x.textContent === 'nas2.home.lan'), null, { timeout: 10000 }).then(() => true, () => false);
			check('a good one is in the table', added);
			await p.click('[data-act="df-pause"][data-s="600"]');
			const paused = await p.waitForFunction(() => /filtering again in/.test(document.querySelector('.dfv')?.innerText || ''), null, { timeout: 10000 }).then(() => true, () => false);
			check('pause', paused);
		});
		await run(b, { MOCK_RAM: '119,0' }, async (p, text) => {
			check('128 MB without swap: warned before switching on', /little memory and no swap space/.test(await text()), (await text()).slice(0, 200));
		});
		await run(b, { MOCK_RAM: '58,1023' }, async (p, text) => {
			check('little memory with swap: it takes longer', /can take several minutes/.test(await text()), (await text()).slice(0, 200));
			await p.check('#f-df input[name=enabled]');
			await p.click('#f-df button[type=submit]');
			const ok = await p.waitForFunction(() => /is starting and loading the block lists\./.test(document.querySelector('.dfv')?.innerText || ''), null, { timeout: 12000 }).then(() => true, () => false);
			check('and while it starts nothing promises a minute', ok && !/about a minute/.test(await text()));
			if (process.env.SHOT) await p.screenshot({ path: process.env.SHOT });
		});
	} finally { await b.close(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

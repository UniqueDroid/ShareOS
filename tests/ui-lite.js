// ShareOS Lite and the last step of the first-time setup in Chromium with
// Playwright, against the mock box (tests/mock-ubus.py):
//   - a box that still runs from memory says so on every page, asks for the
//     restart once a drive has taken the system, and shows why it failed
//   - the last step of the first-time setup says what is on the disks: data
//     that can be taken over (then it does not lead into the erasing wizard),
//     or nothing
//
//   node tests/ui-lite.js        (needs playwright and python3)
//   SHOTS=/tmp/lite node tests/ui-lite.js   also writes screenshots
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const path = require('path'), fs = require('fs');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
const SHOTS = process.env.SHOTS;
if (SHOTS) fs.mkdirSync(SHOTS, { recursive: true });

let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// env: MOCK_* of the mock box; setup: skip the first-time setup before the login
async function box(b, env, setup, fn) {
	const port = 19500 + Math.floor(Math.random() * 400);
	const url = `http://127.0.0.1:${port}/`;
	const e = { ...process.env };
	for (const k of ['MOCK_LITE', 'MOCK_LITE_REASON', 'MOCK_DISKS', 'MOCK_BOOT']) delete e[k];
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore', env: { ...e, ...env } });
	const rpc = (obj, method, args = {}) => fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, method, args] }) }).then((r) => r.json()).then((r) => r.result?.[1]);
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		if (setup) await rpc('shareos.setup', 'apply', {});
		const p = await (await b.newContext({ viewport: { width: 1440, height: 1000 } })).newPage();
		const errors = [];
		p.on('pageerror', (err) => errors.push(err.message));
		await p.goto(url);
		await p.waitForSelector('#login-form');
		if (await p.locator('[data-view="classic"]').count()) await p.click('[data-view="classic"]');
		await p.fill('input[name=user]', 'root');
		await p.fill('input[name=pass]', 'shareos');
		await p.click('#login-form button[type=submit]');
		await sleep(1200);
		await fn(p, url);
		check(`no script errors (${JSON.stringify(env)})`, !errors.length, errors.join(' | '));
	} finally { srv.kill(); }
}

// to the last step of the first-time setup
async function lastStep(p) {
	for (let i = 0; i < 6 && !(await p.locator('[data-act="fr-finish"]').count()); i++) { await p.click('[data-act="fr-next"]'); await sleep(150); }
}

(async () => {
	const b = await chromium.launch();
	try {
		await box(b, { MOCK_LITE: 'live', MOCK_DISKS: 'empty' }, true, async (p, url) => {
			const t = await p.locator('main .banner').first().innerText();
			check('live: the overview says that ShareOS is not installed yet', /not installed yet/.test(t) && /lost at the next restart/.test(t), t);
			check('live: the banner leads to Storage', await p.locator('main .banner a[href="#/storage"]').count() === 1);
			if (SHOTS) await p.screenshot({ path: path.join(SHOTS, 'lite-live.png') });
			await p.goto(url + '#/shares'); await sleep(500);
			check('live: the banner is on other pages too', /not installed yet/.test(await p.locator('main .banner').first().innerText()));
			await p.goto(url + '#/storage'); await sleep(700);
			check('live: on the storage page the banner has no link to itself', await p.locator('main .banner a[href="#/storage"]').count() === 0);
			await p.click('[data-act="wiz-start"]'); await sleep(300);
			check('live: the storage wizard says that the drive takes the system', /installed on the drive that is set up here/.test(await p.locator('main').innerText()));
		});
		await box(b, { MOCK_LITE: 'live', MOCK_LITE_REASON: 'button', MOCK_DISKS: 'data' }, true, async (p) => {
			const t = await p.locator('main .banner').first().innerText();
			const fsn = await p.evaluate(() => typeof flashProgress === 'function' ? ['erase File System', 'write File System', 'verify Linux Kernel', 'write ramdisk', 'check bundle'].map(x => { const r = flashProgress(x); return r.n + '/' + r.of + ' ' + r.text; }) : null);
			check('update: the steps of the two NOR partitions are shown as the known steps', JSON.stringify(fsn) === JSON.stringify(['3/8 Boot system: erasing flash', '4/8 Writing the boot system', '8/8 Checking the kernel', '4/8 Writing the boot system', '1/8 Checking the package again']), JSON.stringify(fsn));
			const all = await p.locator('main').innerText();
			check('overview: free flash is about kernel and start system, not settings', /for kernel & start system/.test(all) && !/for settings & packages/.test(all));
			check('reset button: the banner says that the drive was left alone', /started from memory with the reset button/.test(t) && /unchanged/.test(t) && !/not installed yet/.test(t), t);
		});
		await box(b, { MOCK_LITE: 'live', MOCK_LITE_REASON: 'mount', MOCK_DISKS: 'data' }, true, async (p) => {
			const t = await p.locator('main .banner').first().innerText();
			check('damaged drive: the banner names it and what to do', /cannot be read/.test(t) && /md127/.test(t) && /Set the drive up again/.test(t), t);
		});
		await box(b, { MOCK_LITE: 'installed' }, true, async (p) => {
			const d = p.locator('dialog.dlg');
			check('installed: a dialog asks for the restart', await d.count() === 1 && /ShareOS is installed/.test(await d.innerText()), await d.count() ? await d.innerText() : 'no dialog');
			if (SHOTS) await p.screenshot({ path: path.join(SHOTS, 'lite-installed.png') });
			await d.locator('button[value=no]').click(); await sleep(200);
			const t = await p.locator('main .banner').first().innerText();
			check('installed: the banner stays with "Restart now"', /installed on the drive/.test(t) && await p.locator('main .banner [data-act="lite-restart"]').count() === 1, t);
			await sleep(6000);
			check('installed: the dialog does not come back with every status', await p.locator('dialog.dlg').count() === 0);
		});
		await box(b, { MOCK_LITE: 'error', MOCK_DISKS: 'empty' }, true, async (p) => {
			const t = await p.locator('main .banner').first().innerText();
			check('error: the banner names the reason', /Installation failed/.test(t) && /too small/.test(t), t);
		});
		await box(b, {}, true, async (p) => {
			check('no Lite box: no banner', !/not installed yet/.test(await p.locator('main').innerText()));
		});
		await box(b, { MOCK_DISKS: 'data' }, false, async (p, url) => {
			await lastStep(p);
			const t = await p.locator('main .banner').innerText();
			check('setup, disks with data: the last step says so and names them', /Data found on the disks/.test(t) && /sda2 · ext3/.test(t) && /without erasing/.test(t), t);
			check('setup, disks with data: the button takes over instead of setting up', await p.locator('[data-act="fr-finish"][data-next="drives"]').count() === 1
				&& await p.locator('[data-act="fr-finish"][data-next="storage"]').count() === 0);
			if (SHOTS) await p.screenshot({ path: path.join(SHOTS, 'setup-data.png') });
			await p.click('[data-act="fr-finish"][data-next="drives"]'); await sleep(900);
			check('setup, disks with data: the storage page opens without the erasing wizard', p.url().endsWith('#/storage') && await p.locator('.wiz-disk').count() === 0
				&& await p.locator('[data-act="adopt"]').count() === 2, p.url());
		});
		await box(b, { MOCK_DISKS: 'empty' }, false, async (p) => {
			await lastStep(p);
			const t = await p.locator('main .banner').innerText();
			check('setup, blank disks: the last step says that the storage has to be set up', /No file system found/.test(t) && /Done & set up storage/.test(t), t);
			check('setup, blank disks: the button leads into the wizard', await p.locator('[data-act="fr-finish"][data-next="storage"]').count() === 1);
			if (SHOTS) await p.screenshot({ path: path.join(SHOTS, 'setup-empty.png') });
		});
		await box(b, { MOCK_LITE: 'live', MOCK_DISKS: 'data' }, false, async (p) => {
			await lastStep(p);
			const t = await p.locator('main .banner').innerText();
			check('setup on a Lite box, ext3 disks: it says that the system needs ext4', /None of them has ext4/.test(t), t);
		});
		await box(b, { MOCK_LITE: 'live', MOCK_LITE_REASON: 'mount', MOCK_DISKS: 'empty' }, false, async (p) => {
			await p.waitForSelector('main .banner');
			await p.waitForTimeout(800);
			check('damaged drive, setup not done: no first-time setup in the way', await p.getByText('FIRST-TIME SETUP').count() === 0);
			const t = await p.locator('main .banner').first().innerText();
			check('damaged drive: the banner offers the storage wizard', /cannot be read/.test(t) && await p.locator('[data-act="lite-storage"]').count() === 1, t);
			await p.locator('[data-act="lite-storage"]').click();
			await p.waitForSelector('text=SET UP STORAGE · WIZARD', { timeout: 8000 }).catch(() => {});
			check('damaged drive: the button opens the wizard on the storage page', /#\/storage/.test(p.url()) && await p.getByText('SET UP STORAGE · WIZARD').count() === 1, p.url());
		});
		await box(b, { MOCK_LITE: 'live', MOCK_DISKS: 'empty' }, false, async (p) => {
			await p.waitForTimeout(1200);
			check('first installation (no drive had a system): the first-time setup comes as before', await p.getByText('FIRST-TIME SETUP').count() === 1);
		});
		// a box that runs from its drive: another firmware file replaces what is
		// in the NOR flash, which takes minutes – the box writes on its own
		await box(b, { MOCK_BOOT: 'disk' }, true, async (p, url) => {
			// the NOR flash: only kernel and start system are in it
			await p.goto(url + '#/overview'); await p.waitForSelector('.mbars'); await sleep(800);
			const bars = await p.locator('.mbars').innerText(), tiles = await p.locator('[data-part="status"], .stat, .kpi').allInnerTexts().catch(() => []);
			const all = await p.locator('main, #main, body').first().innerText();
			check('overview of a Lite box: a FLASH bar with what kernel and start system use of the flash', /FLASH\s+6 MB$/.test(bars), JSON.stringify(bars));
			check('overview of a Lite box: free flash for kernel & start system', /FLASH FREE\s+2 MB\s+for kernel & start system/i.test(all) && !/for settings & packages/.test(all), tiles.join(' | ').slice(0, 300));
			await p.goto(url + '#/system/firmware'); await p.waitForSelector('#f-bin');
			const plan = await p.locator('ol.plan').innerText(), kept = await p.locator('aside .panel').first().innerText();
			check('update steps on a Lite box: the flash only for a new kernel or start system, and the way back is named', /Only when the release brings a new kernel or start system/.test(plan) && !/initramfs/.test(plan) && /goes back to the previous one/.test(kept), plan);
			const t = await p.locator('#f-bin').innerText();
			check('firmware file on a Lite box: ShareOS stays on the drive, nothing about the flash', /stay on the drive/.test(t) && !/stay in flash/.test(t), t.slice(0, 300));
			await p.setInputFiles('#f-bin input[name=file]', { name: 'Alt-F-1.0-DNS-323-rev-AxBxCx.bin', mimeType: 'application/octet-stream', buffer: Buffer.alloc(4096) });
			await p.click('#f-bin button[type=submit]'); await p.waitForSelector('#bin-write');
			const n = await p.locator('#bin-info').innerText();
			check('firmware file on a Lite box: the note says what starts afterwards', /Afterwards Alt-F starts\. ShareOS stays on the drive/.test(n) && !/extra packages/.test(n), n);
			await p.click('#bin-write'); await p.locator('.modal .btn.danger, dialog .btn.danger').last().click();
			await sleep(1500);
			check('firmware file on a Lite box: the page waits while the box writes', await p.getByText('Writing firmware').count() === 1 && await p.getByText('Restart now?').count() === 0);
			await p.waitForSelector('text=Restart now?', { timeout: 15000 }).catch(() => {});
			check('firmware file on a Lite box: the result comes when the box is done', await p.getByText('Alt-F is in flash. Restart now?').count() === 1);
		});
		await box(b, {}, false, async (p) => {
			await lastStep(p);
			check('setup, drives set up already: no banner', await p.locator('main .banner').count() === 0);
		});
	} finally { await b.close(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

// The page of the PDF printers (Services → PDF printers) in Chromium with
// Playwright, against the mock box (tests/mock-ubus.py): the hint while the
// system app is missing, a new printer, renaming, the switch, deleting.
//
//   node tests/ui-pdfprinter.js        (needs playwright and python3)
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
	const port = 20200 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const e = { ...process.env };
	delete e.MOCK_PDFPRINTER;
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
		await p.goto(url + '#/services/pdfprinter');
		await fn(p);
		check(`no script errors (${JSON.stringify(env)})`, !errors.length, errors.join(' | '));
	} finally { srv.kill(); }
}

(async () => {
	const b = await chromium.launch();
	try {
		await box(b, { MOCK_PDFPRINTER: 'missing' }, async (p) => {
			await p.waitForSelector('text=Install from the store (PDF Printer)');
			check('not installed: the page leads to the store', await p.locator('[data-act="pdf-new"]').count() === 0);
			check('the tab is in the menu of Services, next to the real printers', await p.locator('.subtabs a.on[href="#/services/pdfprinter"]').innerText() === 'PDF PRINTERS' && await p.locator('.subtabs a[href="#/services/printer"]').count() === 1);
		});
		await box(b, {}, async (p) => {
			await p.waitForSelector('text=No PDF printer yet.');
			check('no printer: no switch', await p.locator('#f-pdfon').count() === 0);
			await p.click('[data-act="pdf-new"]');
			check('the form says that Windows does not find names with umlauts', /umlauts/.test(await p.innerText('#f-pdf')));
			check('places in groups: shares, personal folders, Paperless', (await p.locator('#f-pdf optgroup').evaluateAll((l) => l.map((x) => x.label + ':' + x.children.length))).join() === 'Shares:2,Personal folders:1,Paperless:1');
			await p.click('#f-pdf button[type=submit]');
			check('no name: not sent', await p.locator('#f-pdf input:invalid').count() === 1);
			await p.fill('#f-pdf input[name=name]', 'PrinterJan');
			await p.selectOption('#f-pdf select', 'user:anna');
			// the page looks again by itself: the form stays
			await p.evaluate(() => { document.activeElement.blur(); return loadPdfPrinter(); });
			check('an open form is not redrawn', await p.inputValue('#f-pdf input[name=name]') === 'PrinterJan');
			await p.click('#f-pdf button[type=submit]');
			await p.waitForSelector('.tag:text-is("starting")');
			await p.waitForSelector('.tag.ok:text-is("ready")', { timeout: 6000 });
			const card = await p.locator('#pdf-cards .panel').first().innerText();
			check('the first printer switches printing on; name as typed, place, both addresses', /PrinterJan/.test(card) && /anna · Personal folder/.test(card) && /ipp:\/\/127\.0\.0\.1:8631\/ipp\/print/.test(card) && /http:\/\/127\.0\.0\.1:8631\/ipp\/print/.test(card) && await p.isChecked('#f-pdfon input[name=enabled]'), card);
			await p.click('[data-act="pdf-new"]');
			await p.fill('#f-pdf input[name=name]', 'PrinterJan');
			await p.click('#f-pdf button[type=submit]');
			await p.waitForSelector('text=there is a printer with this name');
			check('a name twice: refused, the form stays', await p.inputValue('#f-pdf input[name=name]') === 'PrinterJan');
			await p.fill('#f-pdf input[name=name]', 'Büro <b>&');
			await p.click('#f-pdf button[type=submit]');
			await p.waitForFunction(() => document.querySelectorAll('#pdf-cards .tag.ok').length === 2, null, { timeout: 6000 });
			check('a second one, special characters stay text', (await p.locator('#pdf-cards .panel .pt').nth(1).innerText()) === 'Büro <b>&' && await p.locator('#pdf-cards .panel .pt b').count() === 0);
			if (process.env.SHOT) await p.screenshot({ path: process.env.SHOT, fullPage: true });
			const on = await p.locator('#f-pdfon').boundingBox(), how = await p.locator('.panel', { hasText: 'HOW TO PRINT' }).last().boundingBox(), c2 = await p.locator('#pdf-cards .panel').nth(1).boundingBox();
			check('switch and instructions side by side, in line with the printers, each as high as its text', on.y === how.y && on.height < how.height && Math.abs(how.x - c2.x) < 2 && Math.abs(how.width - c2.width) < 2, JSON.stringify([on, how, c2]));
			await p.click('[data-act="pdf-edit"][data-id="p2"]');
			check('the closed list says what it is', (await p.locator('#f-pdf option').allInnerTexts()).join() === 'photos,media,home/anna,Paperless: anna');
			check('Edit: name and place are filled in', await p.inputValue('#f-pdf input[name=name]') === 'Büro <b>&' && await p.inputValue('#f-pdf select') === 'share:photos');
			await p.fill('#f-pdf input[name=name]', 'Office');
			await p.selectOption('#f-pdf select', 'inbox:u_anna');
			if (process.env.SHOT_FORM) await p.screenshot({ path: process.env.SHOT_FORM, fullPage: true });
			await p.click('#f-pdf button[type=submit]');
			await p.waitForSelector('#pdf-cards .pt:text-is("Office")');
			check('renamed, another place, still two', /anna · Paperless/.test(await p.locator('#pdf-cards .panel').nth(1).innerText()) && await p.locator('#pdf-cards .panel').count() === 2);
			await p.uncheck('#f-pdfon input[name=enabled]');
			await p.click('#f-pdfon button[type=submit]');
			await p.waitForFunction(() => [...document.querySelectorAll('#pdf-cards .tag')].filter((t) => t.textContent === 'off').length === 2);
			check('switched off', true);
			await p.click('[data-act="pdf-remove"][data-id="p1"]');
			await p.click('.dlg button:text-is("Cancel")');
			check('Delete asks first', await p.locator('#pdf-cards .panel').count() === 2);
			await p.click('[data-act="pdf-remove"][data-id="p1"]');
			await p.click('.dlg button:text-is("Delete")');
			await p.waitForFunction(() => document.querySelectorAll('#pdf-cards .panel').length === 1);
			check('deleted', await p.locator('#pdf-cards .pt').innerText() === 'Office');
			// a phone: nothing sticks out
			await p.setViewportSize({ width: 390, height: 844 });
			await sleep(300);
			check('fits on a phone', await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
			await p.evaluate(() => { S.pdf.printers[0].target = 'share:gone'; renderMain(); });
			check('a place that was deleted is said', await p.locator('#pdf-cards .tag.err').innerText().then((t) => /does not exist any more/i.test(t)));
		});
	} finally { await b.close(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

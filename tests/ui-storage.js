// The drives on Storage and on Storage -> Health in Chromium with Playwright,
// against the mock box (tests/mock-ubus.py, MOCK_SMART_BAD=1: the disks as a
// real box shows them – the kernel knows the first 16 characters of a model
// name only, sda sleeps, sdb is an old disk that is failing).
//
// What a card of a drive says must stay readable at every width: a number
// stays with its unit, a path is not cut in the middle, no separator is left
// alone at the end or at the start of a line, and every partition has its own
// line. The model name is the full one of the SMART values, and a number
// reads the same in the reasons and in the table of Storage -> Health.
//
//   node tests/ui-storage.js        (needs playwright and python3)
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
const WIDTHS = [1440, 1180, 1024, 900, 768, 600, 480, 430, 390, 360];
const MODEL = 'WDC WD40EFPX-68C6CN0';
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// the lines a text takes on the page (1 = not broken), for every place it has below root
const linesOf = (p, root, text) => p.evaluate(([root, text]) => {
	const out = [];
	for (const el of document.querySelectorAll(root)) {
		const w = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
		for (let n = w.nextNode(); n; n = w.nextNode()) {
			const i = n.data.indexOf(text);
			if (i < 0) continue;
			const r = document.createRange();
			r.setStart(n, i); r.setEnd(n, i + text.length);
			out.push(new Set([...r.getClientRects()].filter((x) => x.width > 0).map((x) => Math.round(x.top))).size);
		}
	}
	return out;
}, [root, text]);

// Separators (· | →) that have nothing before or nothing behind them on their
// line – written as text or drawn by the style sheet in front of an element
// (::before). One the style sheet cuts off (clip-path) is not there: a point
// in it does not hit the element.
const lonely = (p, root) => p.evaluate((root) => {
	const SEP = /^[·|→]$/, bad = [];
	for (const el of document.querySelectorAll(root)) {
		el.scrollIntoView({ block: 'center' });
		const marks = [];   // everything that is drawn: { top, bottom, left, right, sep, txt }
		const w = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
		for (let n = w.nextNode(); n; n = w.nextNode()) {
			for (let i = 0; i < n.data.length; i++) {
				if (/\s/.test(n.data[i])) continue;
				const r = document.createRange();
				r.setStart(n, i); r.setEnd(n, i + 1);
				const b = r.getBoundingClientRect();
				if (b.width > 0) marks.push({ top: b.top, bottom: b.bottom, left: b.left, right: b.right, sep: SEP.test(n.data[i]), txt: n.data.trim().slice(0, 40) });
			}
		}
		for (const e of el.querySelectorAll('*')) {
			const cs = getComputedStyle(e, '::before'), c = cs.content.replace(/^"|"( \/ "")?$/g, '');
			if (!SEP.test(c)) continue;
			const b = e.getBoundingClientRect(), x = b.left + (parseFloat(cs.left) || 0) + (parseFloat(cs.width) || 4) / 2, y = b.top + b.height / 2;
			const hit = document.elementFromPoint(x, y);
			if (hit && (hit === e || e.contains(hit)))
				marks.push({ top: b.top, bottom: b.bottom, left: x - 1, right: x + 1, sep: true, txt: '::before of “' + e.textContent.trim().slice(0, 30) + '”' });
		}
		const same = (a, b) => Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > Math.min(a.bottom - a.top, b.bottom - b.top) / 2;
		for (const s of marks.filter((m) => m.sep)) {
			const line = marks.filter((m) => m !== s && !m.sep && same(m, s));
			if (!line.some((m) => m.left >= s.right - 1)) bad.push('nothing behind: ' + s.txt);
			else if (!line.some((m) => m.right <= s.left + 1)) bad.push('nothing before: ' + s.txt);
		}
	}
	return bad;
}, root);

// Lists of values (.dots) below root in which not every two neighbours of a
// line have a separator between them: the style sheet draws it in front of
// the second one, and it is to be seen (a point in it hits the element).
const gaps = (p, root) => p.evaluate((root) => {
	const bad = [];
	for (const el of document.querySelectorAll(root + ' .dots')) {
		el.scrollIntoView({ block: 'center' });
		const items = [...el.querySelectorAll(':scope > span')];
		// values of one line overlap in height (a tag is higher than a text)
		let lines = 0, bottom = -1;
		for (const r of items.map((e) => e.getBoundingClientRect()).sort((x, y) => x.top - y.top)) {
			if (r.top + r.height / 2 > bottom) lines++;
			bottom = Math.max(bottom, r.bottom);
		}
		const seen = items.filter((e) => {
			const cs = getComputedStyle(e, '::before'), b = e.getBoundingClientRect();
			const hit = document.elementFromPoint(b.left + (parseFloat(cs.left) || 0) + (parseFloat(cs.width) || 4) / 2, b.top + b.height / 2);
			return /[·→]/.test(cs.content) && hit && (hit === e || e.contains(hit));
		}).length;
		if (seen !== items.length - lines) bad.push(`${seen} separators for ${items.length} values in ${lines} lines: ${el.textContent.replace(/\s+/g, ' ').trim().slice(0, 50)}`);
	}
	return bad;
}, root);

// the card of a drive on Storage: [model line, lines of the partitions]
const card = (p, disk) => p.evaluate((disk) => {
	const c = [...document.querySelectorAll('.card.drive')].find((x) => x.querySelector('.name')?.textContent.includes('· ' + disk));
	if (!c) return null;
	const items = (el) => [...el.querySelectorAll(':scope > span')].map((s) => s.textContent.replace(/\s+/g, ' ').trim());
	return { model: c.querySelector('.desc')?.textContent.replace(/\s+/g, ' ').trim() || '',
		parts: [...c.querySelectorAll('.parts li')].map((li) => [li.querySelector('b')?.textContent, items(li.querySelector('.dots') || li)]),
		text: c.innerText.replace(/\s+/g, ' ') };
}, disk);

(async () => {
	const port = 20600 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore', env: { ...process.env, MOCK_SMART_BAD: '1' } });
	const b = await chromium.launch();
	const ubus = (obj, method, args = {}) => fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, method, args] }) }).then((r) => r.json());
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		await ubus('shareos.setup', 'apply');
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

		/* --- Storage: the cards of the drives --- */
		await p.goto(url + '#/storage');
		await p.waitForSelector('.card .name');
		await sleep(600);
		const sda = await card(p, 'sda'), sdb = await card(p, 'sdb'), sdc = await card(p, 'sdc');
		check('the full model name of the SMART values, not the 16 characters of the kernel', !!sdb && sdb.model.includes(MODEL), sdb?.model);
		check('a sleeping disk keeps its full model name (from the values read before)', !!sda && sda.model.includes(MODEL) && sda.text.includes('ASLEEP'), sda?.model);
		check('every partition has its own line: its name, then what it is',
			JSON.stringify(sdb?.parts) === JSON.stringify([['sdb1', ['swap', 'shareos-swap']], ['sdb2', ['RAID member of md0 (data)']]]), JSON.stringify(sdb?.parts));
		check('a partition of a USB drive: file system, name, where it is mounted', JSON.stringify(sdc?.parts) === JSON.stringify([['sdc1', ['exFAT', 'STICK', '/mnt/usb-stick']]]), JSON.stringify(sdc?.parts));
		check('no “|” between partitions and no “[SWAP]” as a place', !!sdb && !/\||\[SWAP\]/.test(sdb.text), sdb?.text);
		check('days powered on: the number as everywhere (2,574)', !!sdb && sdb.text.includes('2,574 days powered on'), sdb?.text);

		const broken = [], cut = [], alone = [], missing = [];
		for (const w of WIDTHS) {
			await p.setViewportSize({ width: w, height: 1000 });
			await sleep(150);
			const days = await linesOf(p, '.card.drive', 'days powered on'), temp = await linesOf(p, '.card.drive', '41 °C');
			const full = await linesOf(p, '.card.drive', '2,574 days powered on'), plain = await linesOf(p, '.card.drive', '2574 days powered on');
			if (!days.length || !temp.length || [...full, ...plain, ...temp].some((n) => n !== 1) || !(full.length + plain.length)) broken.push(`${w}px: ${JSON.stringify([full, plain, temp])}`);
			const mnt = await linesOf(p, '.card.drive', '/mnt/usb-stick');
			if (!mnt.length || mnt.some((n) => n !== 1)) cut.push(`${w}px: ${JSON.stringify(mnt)}`);
			const l = await lonely(p, '.card.drive');
			if (l.length) alone.push(`${w}px: ${[...new Set(l)].join('; ')}`);
			const g = await gaps(p, '.card.drive');
			if (g.length) missing.push(`${w}px: ${g.join('; ')}`);
		}
		check('a number stays on one line with its unit, at every width', !broken.length, broken.join(' | '));
		check('two values of a line have a separator between them, at every width', !missing.length, missing.join(' | '));
		check('a mount path is not cut in the middle, at every width', !cut.length, cut.join(' | '));
		check('no separator alone at the end or at the start of a line, at every width', !alone.length, alone.join(' | '));
		await p.setViewportSize({ width: 1440, height: 1000 });

		// the same as a table
		await p.click('button.vt[data-id="stdisks"]');
		await p.waitForSelector('table.t');
		await sleep(300);
		const rows = await p.locator('table.t tbody tr').evaluateAll((tr) => tr.map((r) => r.innerText.replace(/\s+/g, ' ')));
		const row = rows.find((r) => /· sdb\b/.test(r)) || '';
		check('table of the drives: the full model name and a line per partition', row.includes(MODEL) && /sdb1 swap/.test(row) && !/\||\[SWAP\]/.test(row), row);
		const tl = await lonely(p, 'table.t tbody td'), size = await linesOf(p, 'table.t tbody', '32 GB');
		check('table of the drives: no separator alone, the size on one line', !tl.length && size.length === 1 && size[0] === 1, [...new Set(tl)].join('; ') + ' ' + JSON.stringify(size));
		await p.click('button.vt[data-id="stdisks"]');

		/* --- Storage -> Health --- */
		await p.goto(url + '#/storage/health');
		await p.waitForSelector('.hreasons');
		await sleep(400);
		const health = await p.locator('.panel', { has: p.locator('.hreasons') }).first().innerText();
		const heads = await p.locator('.panel .ph + .mut').evaluateAll((e) => e.map((x) => x.textContent.replace(/\s+/g, ' ').trim()));
		check('Health: the full model name, also of the sleeping disk', heads.length >= 2 && heads.slice(0, 2).every((h) => h.startsWith(MODEL)), JSON.stringify(heads));
		check('Health: the reasons write a number as the table does (5,896)',
			health.includes('5,896 sectors could not be read.') && health.includes('5,896 sectors are uncertain') && !/\b5896\b/.test(health), health.replace(/\n/g, ' | ').slice(0, 500));

		/* --- German --- */
		await ubus('shareos.ui', 'set', { lang: 'de' });
		await p.reload();
		await p.waitForSelector('.hreasons');
		await sleep(700);
		const de = await p.locator('.panel', { has: p.locator('.hreasons') }).first().innerText();
		check('German: reasons and table with the German number (5.896)', de.includes('5.896 Sektoren waren nicht lesbar.') && !/\b5896\b|5,896/.test(de), de.replace(/\n/g, ' | ').slice(0, 500));
		await p.goto(url + '#/storage');
		await p.waitForSelector('.card .name');
		await sleep(700);
		const dsdb = await card(p, 'sdb');
		check('German: the lines of the partitions are translated, the names are not',
			JSON.stringify(dsdb?.parts) === JSON.stringify([['sdb1', ['swap', 'shareos-swap']], ['sdb2', ['RAID-Mitglied von md0 (data)']]]), JSON.stringify(dsdb?.parts));
		check('German: days powered on with the German number', !!dsdb && dsdb.text.includes('2.574 Tage Laufzeit'), dsdb?.text);
		const dl = [];
		for (const w of [1440, 768, 390]) {
			await p.setViewportSize({ width: w, height: 1000 });
			await sleep(150);
			const n = await linesOf(p, '.card.drive', '2.574 Tage Laufzeit');
			if (n.length !== 1 || n[0] !== 1) dl.push(`${w}px: ${JSON.stringify(n)}`);
			const l = await lonely(p, '.card.drive');
			if (l.length) dl.push(`${w}px: ${[...new Set(l)].join('; ')}`);
		}
		check('German: number with unit on one line, no separator alone', !dl.length, dl.join(' | '));
		check('no script errors', !errors.length, errors.join(' | '));
	} finally { await b.close(); srv.kill(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

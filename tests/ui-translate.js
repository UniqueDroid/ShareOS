// The page of the website where a native speaker reads a translation
// (website/translate.html), in Chromium with Playwright: the site is built
// (website/build.py) and served from a temporary folder. A text is confirmed,
// one is corrected, the work survives a reload, and what the page hands to
// GitHub is taken by tools/i18n/apply-review.py into a copy of po/ru.po.
//
//   node tests/ui-translate.js        (needs playwright and python3; axe-core when installed)
'use strict';
const { chromium } = require('playwright');
const { spawn, spawnSync } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

(async () => {
	const T = fs.mkdtempSync(path.join(os.tmpdir(), 'sos-translate-'));
	const site = path.join(T, 'site');
	const built = spawnSync('python3', [path.join(TOP, 'website/build.py'), site], { encoding: 'utf8' });
	check('the site builds, with the translations in it', built.status === 0 && fs.existsSync(path.join(site, 'po/ru.po')) && fs.existsSync(path.join(site, 'po/languages.json')) && fs.existsSync(path.join(site, 'translate.html')), built.stderr.slice(-200));
	const port = 21000 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', ['-m', 'http.server', String(port), '--bind', '127.0.0.1', '--directory', site], { stdio: 'ignore' });
	const b = await chromium.launch();
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		const ctx = await b.newContext({ viewport: { width: 1280, height: 900 } });
		// what the page would open on GitHub is noted instead
		await ctx.addInitScript(() => { window.__opened = []; window.open = (u) => { window.__opened.push(u); return null; }; });
		const p = await ctx.newPage();
		const errors = [];
		p.on('pageerror', (err) => errors.push(err.message));
		await p.goto(url + 'translate.html#ru');
		await p.waitForSelector('.tr-card');
		// every entry but the header (the one with the empty msgid at the top)
		const total = fs.readFileSync(path.join(TOP, 'po/ru.po'), 'utf8').split('\n').filter((l) => /^msgid "/.test(l)).length - 1;
		check('Russian is chosen by the address, the first 20 texts that are not read yet are shown', await p.inputValue('[data-language]') === 'ru' && await p.locator('.tr-card').count() === 20
			&& await p.locator('.tr-card[data-status="todo"]').count() === 20);
		const prog = await p.locator('[data-progress]').innerText();
		check('the page says how much of the language has been read', /^\d[\d,]* of [\d,]+ texts read by a native speaker/.test(prog) && prog.includes(total.toLocaleString('en')), prog);
		check('nothing to send yet: the bar for it is not there', await p.locator('[data-sendbar]').isHidden());

		// the first text is right
		const first = p.locator('.tr-card').first(), en1 = await first.locator('.tr-src p').first().innerText();
		const id1 = await first.getAttribute('data-id');
		await first.locator('[data-ok]').click();
		check('"Correct as it is" takes the text out of the list of those to read', await p.locator(`.tr-card[data-id="${id1}"]`).count() === 0);
		// the next one gets a correction
		const second = p.locator('.tr-card').first(), id2 = await second.getAttribute('data-id');
		await second.locator('textarea').fill('Исправленный перевод');
		await second.locator('[data-fix]').click();
		check('the bar says what is waiting to be sent', (await p.locator('[data-count]').innerText()) === '1 confirmed, 1 corrected' && await p.locator('[data-send]').isEnabled());

		// a correction must keep the values of the English text
		await p.fill('[data-q]', 'is not a USB drive');
		await p.waitForSelector('.tr-card');
		const usb = p.locator('.tr-card').first(), id3 = await usb.getAttribute('data-id');
		await usb.locator('textarea').fill('Это не USB-накопитель.');
		check('a correction without {disk}: the page says what to keep', await usb.locator('.tr-warn').isVisible() && (await usb.locator('.tr-warn').innerText()).includes('{disk}'));
		await usb.locator('[data-fix]').click();
		check('… and does not take it', (await p.locator('[data-count]').innerText()) === '1 confirmed, 1 corrected' && await p.locator(`.tr-card[data-id="${id3}"]`).getAttribute('data-status') === 'todo');
		await p.fill('[data-q]', '');

		// the work is kept
		await p.reload();
		await p.waitForSelector('.tr-card');
		check('after a reload the work is still there', (await p.locator('[data-count]').innerText()) === '1 confirmed, 1 corrected');
		await p.click('[data-show] [data-v="mine"]');
		const mine = await p.locator('.tr-card').evaluateAll((c) => c.map((x) => [x.dataset.id, x.dataset.status, x.querySelector('textarea').value]));
		check('"Read by me" shows the two, the correction with its text', mine.length === 2 && mine.some(([i, s]) => i === id1 && s === 'ok') && mine.some(([i, s, t]) => i === id2 && s === 'fix' && t === 'Исправленный перевод'), JSON.stringify(mine));

		// sending: an issue on GitHub, filled in
		await p.fill('[data-name]', 'Olga');
		await p.click('[data-send]');
		const opened = await p.evaluate(() => window.__opened);
		const u = new URL(opened[0] || 'http://none/');
		const body = u.searchParams.get('body') || '';
		check('"Send" opens a new issue of the repository with title and body', opened.length === 1 && u.origin + u.pathname === 'https://github.com/UniqueDroid/ShareOS/issues/new'
			&& /^Translation review: Русский \(ru\) – 1 confirmed, 1 corrected$/.test(u.searchParams.get('title') || ''), opened[0]);
		check('the body carries the review: language, name, one line per text', body.includes('ShareOS translation review v1\nlang: ru\nreviewer: Olga\n') && body.includes(`ok ${id1} `) && body.includes(`fix ${id2} `) && body.includes('"Исправленный перевод"'), body);
		// … which the tool of the repository takes
		const po = path.join(T, 'po');
		fs.mkdirSync(po);
		fs.copyFileSync(path.join(TOP, 'po/ru.po'), path.join(po, 'ru.po'));
		fs.writeFileSync(path.join(T, 'issue.txt'), body);
		const r = spawnSync('python3', [path.join(TOP, 'tools/i18n/apply-review.py'), path.join(T, 'issue.txt')], { encoding: 'utf8', env: { ...process.env, SHAREOS_PO: po } });
		const after = fs.readFileSync(path.join(po, 'ru.po'), 'utf8');
		check('apply-review.py takes it: 1 confirmed, 1 corrected, the new text is in the file', r.status === 0 && r.stdout.includes('1 confirmed, 1 corrected') && after.includes('msgstr "Исправленный перевод"') && after.includes('# read by Olga'), r.stdout + r.stderr);
		check('… and the English text it confirmed is no longer marked fuzzy', (() => {
			const i = after.indexOf('msgid ' + JSON.stringify(en1));
			return i > 0 && !/#, fuzzy\n(?:msgctxt .*\n)?$/.test(after.slice(Math.max(0, i - 200), i));
		})());
		await p.click('[data-done]');
		check('"I sent it": nothing is waiting any more, the texts are marked as sent', (await p.locator('[data-count]').innerText()) === '0 confirmed, 0 corrected'
			&& JSON.stringify(await p.locator('.tr-card').evaluateAll((c) => c.map((x) => x.dataset.status))) === '["sent","sent"]');

		// a long review does not fit into an address
		await p.click('[data-show] [data-v="todo"]');
		await p.waitForSelector('.tr-card[data-status="todo"]');
		for (let n = 0; n < 2; n++) {
			for (let i = 0; i < 20; i++) await p.locator('.tr-card [data-ok]').first().click();
		}
		const long = await p.evaluate(() => { const r = window.ShareOSReview, w = JSON.parse(localStorage.getItem('sos-review-work-ru')); const big = {}; for (let i = 0; i < 400; i++) big[('000000000000' + i.toString(16)).slice(-12)] = { ok: true, seen: '00000000' };
			return [Object.keys(w).length, r.issueOf('ru', 'Русский', '', w).url !== null, r.issueOf('ru', 'Русский', '', big).url]; });
		check('40 confirmed texts still go as a link, 400 do not (they are pasted or sent as a file)', long[0] === 40 && long[1] === true && long[2] === null, JSON.stringify(long));

		// Arabic is written from the right
		await p.selectOption('[data-language]', 'ar');
		await p.waitForSelector('.tr-card textarea[lang="ar"]');
		check('Arabic: the field is written from right to left, the work of Russian is not shown', await p.locator('.tr-card textarea').first().getAttribute('dir') === 'rtl' && (await p.locator('[data-count]').innerText()) === '0 confirmed, 0 corrected');

		// phone
		await p.setViewportSize({ width: 390, height: 800 });
		await sleep(200);
		check('phone: the page is not wider than the screen', await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
		await p.setViewportSize({ width: 1280, height: 900 });

		const foot = await p.locator('footer p').last().innerHTML();
		check('the last line of the footer', foot === 'Free domain by <a href="https://open-domains.net/">Open Domains</a> · Made by JanGadget with Ai', foot);

		let axe = null;
		try { axe = fs.readFileSync(require.resolve('axe-core/axe.min.js'), 'utf8'); } catch (err) { console.log('SKIP  accessibility (axe-core is not installed)'); }
		if (axe) {
			for (const theme of ['dark', 'light']) {
				await p.evaluate((t) => { document.documentElement.dataset.theme = t; }, theme);
				await sleep(150);
				await p.evaluate(axe);
				const f = await p.evaluate(async () => (await axe.run(document, { runOnly: ['wcag2a', 'wcag2aa'] })).violations.flatMap((v) => v.nodes.map((n) => v.id + ': ' + n.html.replace(/\s+/g, ' ').slice(0, 80) + ' – ' + ((n.any[0] || n.all[0] || {}).message || '').slice(0, 110))));
				check(`accessibility (axe-core, WCAG 2 A/AA), ${theme}`, !f.length, [...new Set(f)].join(' | '));
			}
		}
		check('no script errors', !errors.length, errors.join(' | '));
	} finally { await b.close(); srv.kill(); fs.rmSync(T, { recursive: true, force: true }); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

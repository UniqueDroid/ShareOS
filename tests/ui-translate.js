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

		// --- a language ShareOS does not have yet ---
		const potTotal = fs.readFileSync(path.join(TOP, 'po/shareos.pot'), 'utf8').split('\n').filter((l) => /^msgid "/.test(l)).length - 1;
		check('the site has the template and the list of the languages in the making', fs.existsSync(path.join(site, 'po/shareos.pot')) && fs.readFileSync(path.join(site, 'po/draft/index.json'), 'utf8').trim().startsWith('['));
		check('the list of languages ends with "Add a language …", its form is not shown yet', (await p.locator('[data-language] option').last().innerText()) === 'Add a language …' && await p.locator('[data-new]').isHidden());
		await p.selectOption('[data-language]', '+');
		check('choosing it shows the form', await p.locator('[data-new]').isVisible());
		await p.fill('[data-new-name]', 'Nederlands'); await p.fill('[data-new-code]', 'en');
		await p.click('[data-new] button[type="submit"]');
		check('English cannot be added: the form says why', await p.locator('[data-new-msg]').isVisible() && /English/.test(await p.locator('[data-new-msg]').innerText()));
		await p.fill('[data-new-code]', 'NL');
		await p.click('[data-new] button[type="submit"]');
		await p.waitForSelector('.tr-card textarea[lang="nl"]');
		const nlOpt = await p.locator('[data-language] option[value="nl"]').innerText();
		check('the new language is chosen and marked as in the making', await p.inputValue('[data-language]') === 'nl' && nlOpt === 'Nederlands (nl) – in the making' && await p.locator('[data-new]').isHidden(), nlOpt);
		const nlProg = await p.locator('[data-progress]').innerText();
		check('every English text waits for its translation', nlProg.startsWith('0 of ' + potTotal.toLocaleString('en') + ' texts translated') && await p.locator('.tr-card[data-status="todo"]').count() === 20, nlProg);
		const nl1 = p.locator('.tr-card').first();
		check('an empty text has nothing to confirm: only "Save my translation"', await nl1.locator('[data-ok]').count() === 0 && (await nl1.locator('[data-fix]').innerText()) === 'Save my translation'
			&& (await nl1.locator('.tag').innerText()).toLowerCase() === 'not translated yet' && (await nl1.locator('textarea').inputValue()) === '', [await nl1.locator('[data-ok]').count(), await nl1.locator('[data-fix]').innerText(), await nl1.locator('.tag').innerText()].join(' / '));
		const nlEn = await nl1.locator('.tr-src p').first().innerText(), nlId = await nl1.getAttribute('data-id');
		await nl1.locator('[data-fix]').click();
		check('saving an empty field saves nothing', (await p.locator('[data-count]').innerText()) === '0 translated' && await p.locator('[data-sendbar]').isHidden());
		await p.locator(`.tr-card[data-id="${nlId}"] textarea`).fill('Nederlandse vertaling');
		await p.locator(`.tr-card[data-id="${nlId}"] [data-fix]`).click();
		check('a translation waits to be sent', (await p.locator('[data-count]').innerText()) === '1 translated' && await p.locator('[data-send]').isEnabled());
		await p.evaluate(() => { window.__opened = []; });
		await p.click('[data-send]');
		const nlUrl = new URL((await p.evaluate(() => window.__opened))[0]);
		const nlBody = nlUrl.searchParams.get('body');
		check('the issue says that it is a new language and names it', nlUrl.searchParams.get('title') === 'New language: Nederlands (nl) – 1 translated'
			&& nlBody.includes('ShareOS translation review v1\nlang: nl\nname: Nederlands\n') && nlBody.includes(`fix ${nlId} `) && nlBody.includes('"Nederlandse vertaling"'), nlUrl.searchParams.get('title') + ' ' + nlBody);
		// … which the tool keeps as a language in the making
		fs.copyFileSync(path.join(TOP, 'po/shareos.pot'), path.join(po, 'shareos.pot'));
		fs.writeFileSync(path.join(T, 'new.txt'), nlBody);
		const r2 = spawnSync('python3', [path.join(TOP, 'tools/i18n/apply-review.py'), path.join(T, 'new.txt')], { encoding: 'utf8', env: { ...process.env, SHAREOS_PO: po } });
		const made = fs.existsSync(path.join(po, 'draft/nl.po')) ? fs.readFileSync(path.join(po, 'draft/nl.po'), 'utf8') : '';
		check('apply-review.py starts po/draft/nl.po with it', r2.status === 0 && r2.stdout.includes('new language “Nederlands”') && r2.stdout.includes('1 translated')
			&& made.includes('msgid ' + JSON.stringify(nlEn) + '\nmsgstr "Nederlandse vertaling"') && made.includes('"Language-Team: Nederlands\\n"'), r2.stdout + r2.stderr);
		await p.click('[data-done]');
		check('"I sent it": the text is marked as sent', (await p.locator('[data-count]').innerText()) === '0 translated' && await p.locator(`.tr-card[data-id="${nlId}"]`).count() === 0);
		// the maintainers merged it and the site was built again: the language comes from the site now
		fs.copyFileSync(path.join(po, 'draft/nl.po'), path.join(site, 'po/draft/nl.po'));
		fs.writeFileSync(path.join(site, 'po/draft/index.json'), JSON.stringify([{ code: 'nl', name: 'Nederlands' }]));
		await p.evaluate(() => { localStorage.removeItem('sos-review-new'); });
		await p.goto(url + 'translate.html#nl'); await p.reload();
		await p.waitForSelector('.tr-card textarea[lang="nl"]');
		const nlProg2 = await p.locator('[data-progress]').innerText();
		check('a language in the making of the site: listed, with what is translated so far', (await p.locator('[data-language] option[value="nl"]').innerText()) === 'Nederlands (nl) – in the making'
			&& nlProg2.startsWith('1 of ' + potTotal.toLocaleString('en') + ' texts translated'), nlProg2);
		await p.click('[data-show] [data-v="done"]');
		await p.waitForSelector('.tr-card');
		check('… the translated text is shown as read and can still be corrected', (await p.locator('.tr-card textarea').first().inputValue()) === 'Nederlandse vertaling' && await p.locator('.tr-card [data-ok]').count() === 1);
		await p.click('[data-show] [data-v="todo"]');
		// a whole language is longer than one issue takes: it goes in parts
		const parts = await p.evaluate(() => { const r = window.ShareOSReview, w = {}; for (let i = 0; i < 3000; i++) w[('000000000000' + i.toString(16)).slice(-12)] = { text: 'Een vertaalde tekst nummer ' + i + ' die wat langer is dan de meeste', seen: 'da39a3ee' };
			const i = r.issueOf('nl', 'Nederlands', '', w, { name: 'Nederlands' }); return [i.body.length, i.ids.length, i.more]; });
		check('3000 translations: an issue carries the first part (under 65,536 characters), the rest waits', parts[0] < 65536 && parts[1] > 300 && parts[1] + parts[2] === 3000, JSON.stringify(parts));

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

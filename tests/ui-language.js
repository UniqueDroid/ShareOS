// The choice of the language in Chromium with Playwright, against the mock box
// (tests/mock-ubus.py). Most of the languages were translated by a machine
// and are not read by a native speaker to the end: the list marks them, and a note
// below it says what the mark means – under System -> Appearance and in the
// first step of the first-time setup. A language is marked while its
// po/<code>.po has translations no native speaker has read yet (gettext:
// "#, fuzzy"; Weblate: "needs editing") – through i18n/languages.json, which is
// built from the .po files.
//
//   node tests/ui-language.js        (needs playwright and python3)
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
const MACHINE = fs.readdirSync(path.join(TOP, 'po')).filter((f) => f.endsWith('.po'))
	.filter((f) => /^#, fuzzy$/m.test(fs.readFileSync(path.join(TOP, 'po', f), 'utf8'))).map((f) => f.slice(0, -3)).sort();
// French as the list shows it: with the mark while it has texts nobody has read
const FR = 'Français' + (MACHINE.includes('fr') ? ' *' : '');
const NOTE_EN = '* Has texts translated by a machine that no native speaker has read yet. Corrections are welcome: docs/TRANSLATING.md';
const NOTE_DE = '* Enthält maschinell übersetzte Texte, die noch kein Muttersprachler gelesen hat. Korrekturen sind willkommen: docs/TRANSLATING.md';
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// the options of a list: [code, text]
const options = (p, sel) => p.locator(sel + ' option').evaluateAll((o) => o.map((x) => [x.value, x.textContent.trim()]));
const marked = (opts) => opts.filter(([, t]) => / \*$/.test(t)).map(([c]) => c).sort();

(async () => {
	const port = 20500 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore', env: { ...process.env } });
	const b = await chromium.launch();
	const ubus = (obj, method, args = {}) => fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, method, args] }) }).then((r) => r.json());
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		check('German has no text that is marked as not read by a native speaker', !MACHINE.includes('de'), MACHINE.join(' '));
		const p = await (await b.newContext({ viewport: { width: 1440, height: 1000 } })).newPage();
		const errors = [];
		p.on('pageerror', (err) => errors.push(err.message));
		const login = async () => {
			await p.goto(url);
			await p.waitForSelector('#login-form');
			if (await p.locator('[data-view="classic"]').count()) await p.click('[data-view="classic"]');
			await p.fill('input[name=user]', 'root');
			await p.fill('input[name=pass]', 'shareos');
			await p.click('#login-form button[type=submit]');
			await sleep(1200);
		};

		// first-time setup, step 1
		await login();
		await p.waitForSelector('#fr-lang');
		let o = await options(p, '#fr-lang');
		check('first-time setup: the machine-translated languages are marked, English and German are not', JSON.stringify(marked(o)) === JSON.stringify(MACHINE), JSON.stringify(o));
		check('first-time setup: the note says what the mark means', (await p.locator('main').innerText()).includes(NOTE_EN));

		// System -> Appearance
		await ubus('shareos.setup', 'apply');
		await p.goto(url + '#/system/appearance');
		await p.reload();
		await p.waitForSelector('#opt-lang');
		o = await options(p, '#opt-lang');
		check('System -> Appearance: the same marks', JSON.stringify(marked(o)) === JSON.stringify(MACHINE), JSON.stringify(o));
		check('the names of the languages are as they are, the mark behind them', o.some(([c, t]) => c === 'fr' && t === FR) && o.some(([c, t]) => c === 'de' && t === 'Deutsch') && o.some(([c, t]) => c === 'en' && t === 'English'), JSON.stringify(o));
		check('the note below the list', (await p.locator('.panel', { has: p.locator('#opt-lang') }).innerText()).includes(NOTE_EN));

		// the note in the language of the box
		await ubus('shareos.ui', 'set', { lang: 'de' });
		await p.reload();
		await p.waitForSelector('#opt-lang');
		await sleep(600);
		const panel = await p.locator('.panel', { has: p.locator('#opt-lang') }).innerText();
		check('German: the note is German', panel.includes(NOTE_DE), panel.replace(/\n/g, ' | '));
		o = await options(p, '#opt-lang');
		check('German: the names of the languages are not translated', o.some(([c, t]) => c === 'fr' && t === FR) && o.some(([c, t]) => c === 'en' && t === 'English'), JSON.stringify(o));
		check('no script errors', !errors.length, errors.join(' | '));
	} finally { await b.close(); srv.kill(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

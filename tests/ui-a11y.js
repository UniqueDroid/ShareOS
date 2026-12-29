// Accessibility of the pages in Chromium with Playwright and axe-core (the
// rules of WCAG 2 A and AA), against the mock box (tests/mock-ubus.py): enough
// contrast between a text and what is behind it, ARIA attributes only where
// they are allowed and with the values they need, names for buttons and
// fields. Looked at in the dark and in the light look of the standard colour;
// with --all in all sixteen (eight colours, dark and light).
//
// axe-core finds what a program can find – roughly a third of what WCAG asks
// for. A page without findings is not thereby accessible; one with findings
// certainly has a problem.
//
//   node tests/ui-a11y.js [--all]     (needs playwright, axe-core and python3)
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
const AXE = fs.readFileSync(require.resolve('axe-core/axe.min.js'), 'utf8');
const PAGES = ['overview', 'storage', 'storage/health', 'shares', 'shares/users', 'services', 'apps/installed', 'apps/store',
	'system', 'system/appearance', 'system/network', 'system/firmware', 'system/messages', 'files'];
const ACCENTS = ['blue', 'green', 'red', 'white', 'grey', 'violet', 'orange', 'teal'];
const LOOKS = process.argv.includes('--all') ? ACCENTS.flatMap((a) => [['dark', a], ['light', a]]) : [['dark', 'blue'], ['light', 'blue']];
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '\n        ' + info)); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// what axe finds on the page: "rule: element – why"
const findings = async (p) => {
	await p.evaluate(AXE);
	return p.evaluate(async () => {
		const r = await axe.run(document, { runOnly: ['wcag2a', 'wcag2aa'] });
		return r.violations.flatMap((v) => v.nodes.map((n) => v.id + ': ' + n.html.replace(/\s+/g, ' ').slice(0, 90) + ' – '
			+ ((n.any[0] || n.all[0] || n.none[0] || {}).message || '').replace(/\s+/g, ' ').slice(0, 130)));
	});
};

(async () => {
	const port = 20900 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	// MOCK_SMART_BAD: a failing disk, so that the marks for "critical" are there too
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
		for (const [theme, accent] of LOOKS) {
			await ubus('shareos.ui', 'set', { theme, accent });
			await p.reload();
			await sleep(1200);
			const look = await p.evaluate(() => document.querySelector('.sos').className);
			check(`${theme} ${accent}: the look is set`, look.includes('acc-' + accent) && look.includes('light') === (theme === 'light'), look);
			for (const pg of PAGES) {
				await p.goto(url + '#/' + pg);
				await sleep(700);
				const f = await findings(p);
				check(`${theme} ${accent}: ${pg}`, !f.length, [...new Set(f)].join('\n        '));
			}
			// an error at the bottom of the page and a dialog
			await p.evaluate(() => { toast('Saved.'); toast('Storage: mkfs (ext4) on /dev/md0 failed', true); });
			await sleep(300);
			const f = await findings(p);
			check(`${theme} ${accent}: a confirmation and an error at the bottom of the page`, !f.length, [...new Set(f)].join('\n        '));
			await p.evaluate(() => document.querySelectorAll('#toast > div').forEach((d) => d.remove()));
		}
		check('no script errors', !errors.length, errors.join(' | '));
	} finally { await b.close(); srv.kill(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

// The notices at the bottom of the page (toast()) in Chromium with Playwright,
// against the mock box (tests/mock-ubus.py).
//
// A confirmation ("Saved.") goes away by itself. An error stays until it is
// closed: the answer of mkfs or rclone cannot be read in the seven seconds it
// had. That must not fill the page – the same error is shown once, at most
// five stand there – and what is a state and not an answer ("Box not
// reachable", an expired session) still goes away by itself.
//
//   node tests/ui-errors.js        (needs playwright and python3)
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
const LONG = 'Storage: mkfs (ext4) on /dev/md0 failed: mke2fs: Device size reported to be zero. Invalid partition specified, or partition table wasn\'t reread after running fdisk, due to a modified partition being busy and in use.';
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// the notices that are shown: [text without the button, is an error]
const shown = (p) => p.evaluate(() => [...document.querySelectorAll('#toast > div')].map((d) => [(d.querySelector('span') || d).textContent, d.classList.contains('bad')]));
const say = (p, msg, bad) => p.evaluate(([m, b]) => toast(m, b), [msg, bad]);

(async () => {
	const port = 20700 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore', env: { ...process.env, MOCK_CLOUD_KIND: '1' } });
	const b = await chromium.launch();
	const ubus = (obj, method, args = {}) => fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, method, args] }) }).then((r) => r.json());
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		await ubus('shareos.setup', 'apply');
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
		await login();

		// a confirmation and an error, side by side
		await say(p, 'Saved.', false);
		await say(p, LONG, true);
		let s = await shown(p);
		check('both are shown, the error as an error', s.length === 2 && s[0][0] === 'Saved.' && !s[0][1] && s[1][0] === LONG && s[1][1], JSON.stringify(s));
		const bad = p.locator('#toast > div.bad');
		check('an error is announced at once (role="alert")', await bad.getAttribute('role') === 'alert');
		const close = bad.locator('button');
		check('an error has a button to close it, with a name', await close.count() === 1 && await close.getAttribute('aria-label') === 'Close', await close.getAttribute('aria-label').catch(() => 'no button'));
		check('a confirmation has none', await p.locator('#toast > div:not(.bad) button').count() === 0);
		await sleep(8000);
		s = await shown(p);
		check('after 8 seconds the confirmation is gone and the error still there', s.length === 1 && s[0][0] === LONG, JSON.stringify(s));
		const box = await close.boundingBox();
		check('the button is large enough to hit (24 px)', !!box && box.width >= 24 && box.height >= 24, JSON.stringify(box));
		await close.focus();
		check('the button can be reached with the keyboard', await p.evaluate(() => document.activeElement?.closest('#toast') != null));
		await p.keyboard.press('Enter');
		check('closing removes the error', (await shown(p)).length === 0, JSON.stringify(await shown(p)));

		// the same error again and again (a page that asks every few seconds)
		for (let i = 0; i < 4; i++) await say(p, 'Storage: no answer', true);
		s = await shown(p);
		check('the same error is shown once', s.length === 1, JSON.stringify(s));
		// many different errors
		for (let i = 1; i <= 7; i++) await say(p, 'Error number ' + i, true);
		s = await shown(p);
		check('at most five errors stand there, the newest ones', s.length === 5 && s[0][0] === 'Error number 3' && s[4][0] === 'Error number 7', JSON.stringify(s.map((x) => x[0])));
		const inView = await p.evaluate(() => { const r = document.querySelector('#toast').getBoundingClientRect(); return r.top >= 0 && r.bottom <= innerHeight; });
		check('they fit on the page', inView);
		await p.evaluate(() => document.querySelectorAll('#toast > div').forEach((d) => d.remove()));

		// a state, not an answer
		await say(p, 'Box not reachable', true);
		await say(p, 'Shares: Session expired – please log in again.', true);
		check('"Box not reachable" and an expired session are shown …', (await shown(p)).length === 2, JSON.stringify(await shown(p)));
		check('… without a button', await p.locator('#toast button').count() === 0);
		await sleep(7600);
		check('… and go away by themselves', (await shown(p)).length === 0, JSON.stringify(await shown(p)));

		// phone
		await p.setViewportSize({ width: 390, height: 800 });
		await say(p, LONG, true);
		await sleep(200);
		const fit = await p.evaluate(() => { const d = document.querySelector('#toast > div.bad').getBoundingClientRect(), b = document.querySelector('#toast button').getBoundingClientRect();
			return { left: d.left, right: d.right, w: innerWidth, btn: b.right <= d.right && b.left >= d.left, scroll: document.documentElement.scrollWidth <= innerWidth }; });
		check('phone: a long error fits the screen, the button inside it', fit.left >= 0 && fit.right <= fit.w && fit.btn && fit.scroll, JSON.stringify(fit));
		await p.evaluate(() => document.querySelectorAll('#toast > div').forEach((d) => d.remove()));
		await p.setViewportSize({ width: 1440, height: 1000 });

		// German
		await ubus('shareos.ui', 'set', { lang: 'de' });
		await p.reload();
		await sleep(1500);
		await say(p, 'Saved.', false);
		await say(p, 'Error number 1', true);
		await sleep(400);
		s = await shown(p);
		check('German: the text of a notice is translated as before', s.length === 2 && s[0][0] === 'Gespeichert.', JSON.stringify(s));
		check('German: the button is called "Schließen"', await p.locator('#toast button').getAttribute('aria-label') === 'Schließen', await p.locator('#toast button').getAttribute('aria-label').catch(() => ''));
		await say(p, 'Error number 1', true);
		check('German: the same error is still shown once', (await shown(p)).filter((x) => x[1]).length === 1, JSON.stringify(await shown(p)));
		// The error of a tool comes from the box as a sentence in its language,
		// with its kind (rpc() -> boxText()): the page shows it as it is. Here
		// with words the page would otherwise translate once more.
		await p.evaluate(() => document.querySelectorAll('#toast > div').forEach((d) => d.remove()));
		await p.evaluate(() => toast('Storage: ' + boxText({ error: 'sda wird noch von md0 benutzt – Check and Recovery', error_kind: 'disk-held' }), true));
		await p.evaluate(() => toast('Storage: ' + boxText({ error: 'mirror data is complete' }), true));
		await sleep(400);
		s = await shown(p);
		check('German: a sentence of the box is shown as it is, only what the page wrote is translated', s[0]?.[0] === 'Speicher: sda wird noch von md0 benutzt – Check and Recovery', JSON.stringify(s));
		check('German: an error without a kind is still translated by the page as before', s[1]?.[0].startsWith('Speicher: ') && !/[\u2063\u0002]/.test(s.map((x) => x[0]).join('')), JSON.stringify(s));
		// The same on a page that shows the error of a job from a list (Cloud):
		// the sentence of the box stays as it is, in the card and in the tooltip.
		await p.goto(url + '#/cloud'); await sleep(900);
		const BOX = 'rclone endete mit einem Fehler (Exit-Code 3) – Check and Recovery';
		const job = await p.evaluate(() => { const c = [...document.querySelectorAll('.card')].find((x) => /photos_b2/.test(x.textContent)); return c ? [...c.querySelectorAll('.desc')].map((d) => d.textContent.trim()) : null; });
		check('German: the error of a cloud job is the sentence of the box, not translated again', !!job && job.includes(BOX), JSON.stringify(job));
		const tip = await p.evaluate(() => [...document.querySelectorAll('.tag.err[title]')].map((x) => x.getAttribute('title')));
		check('German: … in the tooltip of the job, too', tip.some((t) => t.replace(/[\u2063]/g, '') === BOX), JSON.stringify(tip));
		// … and of a snapshot job (Storage → Snapshots)
		await p.goto(url + '#/storage/snapshots'); await sleep(900);
		const SNAP = 'Das Ziellaufwerk ist nicht da (usb) – Check and Recovery';
		const snap = await p.evaluate(() => [...document.querySelectorAll('.desc')].map((d) => d.textContent.trim()));
		check('German: the error of a snapshot job is the sentence of the box, not translated again', snap.includes(SNAP), JSON.stringify(snap.slice(0, 12)));
		// … and of a source of the app store (Apps → Store)
		await p.goto(url + '#/apps/store'); await sleep(900);
		const STORE = 'https://example.org/apps.json: Der Store war nicht erreichbar. – Check and Recovery';
		const notes = await p.evaluate(() => [...document.querySelectorAll('p.note')].map((d) => d.textContent.trim()));
		check('German: what the store says about a source is the sentence of the box, not translated again', notes.includes(STORE), JSON.stringify(notes.slice(0, 12)));
		// … and of the update (System → Firmware): the error kept in its state
		await p.goto(url + '#/system/firmware'); await sleep(900);
		const UPD = 'Die Firmware ist für „DNS-325-rev-Ax“, diese Box braucht „DNS-320L-rev-Ax“ – Check and Recovery';
		const ban = await p.evaluate(() => [...document.querySelectorAll('.banner span')].map((d) => d.textContent.trim()));
		check('German: the error of the update is the sentence of the box, not translated again', ban.some((t) => t.endsWith(UPD)), JSON.stringify(ban.slice(0, 6)));
		// … and of Let's Encrypt (System → Network): the error the tool kept
		await p.goto(url + '#/system/network'); await sleep(1200);
		const le = await p.evaluate(() => [...document.querySelectorAll('p.note')].map((d) => d.textContent.trim()));
		check('German: the error of Let\'s Encrypt is the sentence of the box, not translated again', le.includes('Erst DynDNS einschalten – Check and Recovery'), JSON.stringify(le.filter((t) => /DynDNS|Recovery|Prüfung/.test(t)).slice(0, 4)));
		// … and of the move to another drive (Storage → Move): the error kept in its state
		// is shown with the step it belongs to, not instead of the page
		await p.goto(url + '#/storage/move'); await sleep(1200);
		const mv = await p.evaluate(() => ({ ban: [...document.querySelectorAll('.banner span')].map((d) => d.textContent.trim()), sw: !!document.querySelector('[data-act="mig-switch"]') }));
		check('German: the error of the move is the sentence of the box, and the step stays on the page', mv.sw && mv.ban.includes('Ein Cloud-Auftrag läuft noch – Check and Recovery'), JSON.stringify(mv));
		check('no script errors', !errors.length, errors.join(' | '));
	} finally { await b.close(); srv.kill(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

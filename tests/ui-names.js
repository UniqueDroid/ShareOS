// Names are never translated. The interface is translated after it is drawn
// (i18n.js), and names that happen to be English words of the interface – a
// folder "Media", a share "shared", a comment "Films and music" – were shown
// in the language of the box instead of as they are on the disk. This draws
// the pages in German against the mock box (tests/mock-ubus.py) with such
// names and looks for them, letter for letter.
//
//   node tests/ui-names.js        (needs playwright and python3)
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// what the box holds, and what the German interface made of it before
const FOLDERS = ['Services', 'Backup and Recovery', 'running shoes', 'Media'];
const SHARE = { name: 'shared', comment: 'Films and music' };
const USER = { name: 'store', fullname: 'Check and Recovery' };
const GROUP = { name: 'jobs', desc: 'Start and Stop' };
const VOLUME = 'copies';
// descriptions of two apps of the mock store
const APP_DE = 'Texteditor im Browser im Stil von Notepad++: Syntaxhervorhebung, Tabs, Suchen und Ersetzen. Läuft komplett offline.';
const APP_EN = ['Text editor in the browser in the style of Notepad++. Works fully offline.', 'Shows running processes, CPU and memory use live in the terminal.'];

(async () => {
	const port = 20100 + Math.floor(Math.random() * 90);
	const url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore' });
	const b = await chromium.launch();
	const ubus = (obj, method, args = {}) => fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, method, args] }) }).then((r) => r.json());
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		await ubus('shareos.setup', 'apply');
		await ubus('shareos.ui', 'set', { lang: 'de' });
		for (const name of FOLDERS.slice(0, 3)) await ubus('shareos.files', 'mkdir', { root: 'data', path: '', name });
		await ubus('shareos.shares', 'set', { name: SHARE.name, volume: 'data', path: 'Media', comment: SHARE.comment, smb: true, ftp: false, timemachine: false, nfs: false, guest: false, rw: ['jan'], ro: [], nfs_rw: false, nfs_hosts: [] });
		await ubus('shareos.accounts', 'group_add', { name: GROUP.name, desc: GROUP.desc });
		await ubus('shareos.accounts', 'add', { name: USER.name, role: 'user', fullname: USER.fullname, groups: [GROUP.name], home: 'data', password: 'store1234' });

		const p = await (await b.newContext({ viewport: { width: 1440, height: 1000 } })).newPage();
		const errors = [];
		p.on('pageerror', (err) => errors.push(err.message));
		await p.goto(url);
		await p.waitForSelector('#login-form');
		if (await p.locator('[data-view="classic"]').count()) await p.click('[data-view="classic"]');
		await p.fill('input[name=user]', 'root');
		await p.fill('input[name=pass]', 'shareos');
		await p.click('#login-form button[type=submit]');
		await p.waitForSelector('#main');
		// a name stands as the whole text of an element of the page
		const shown = (name) => p.$$eval('#main *', (l, n) => l.some((e) => e.textContent.trim() === n), name);
		const open = async (page, wait) => { await p.goto(url + '#/' + page); await p.waitForSelector(wait); await sleep(400); };

		await open('shares/files', '.fbt');
		check('the page itself is German', await p.locator('#main', { hasText: 'Neuer Ordner' }).count() === 1);
		const files = await p.$$eval('.fbt td.nm', (l) => l.map((x) => x.textContent.trim()));
		for (const f of FOLDERS) check(`file browser: folder "${f}" keeps its name`, files.includes(f), files.join(' | '));
		await p.click('.fbt button[data-name="Backup and Recovery"]');
		await p.waitForFunction(() => document.querySelectorAll('.crumbs button').length === 2);
		check('file browser: the path names the folder as it is', (await p.locator('.crumbs button').nth(1).textContent()).trim() === 'Backup and Recovery');

		await open('shares/shares', '#main .t, #main .tile, #main .name');
		check(`shares: share "${SHARE.name}" keeps its name`, await shown(SHARE.name));
		check(`shares: comment "${SHARE.comment}" stays as written`, await shown(SHARE.comment));

		await open('shares/users', '#main .t, #main .tile, #main .name');
		check(`users: account "${USER.name}" keeps its name`, await shown(USER.name));
		// the tile names the groups of the account behind the full name
		check(`users: full name "${USER.fullname}" stays as written`, await shown(USER.fullname + ' · ' + GROUP.name));

		await open('shares/groups', '#main .t');
		check(`groups: group "${GROUP.name}" keeps its name`, await shown(GROUP.name));
		check(`groups: description "${GROUP.desc}" stays as written`, await shown(GROUP.desc));

		// a drive of that name (the mock box has only "data")
		await open('storage/volumes', '#main .gh');
		await p.waitForFunction(() => S.storage?.volumes?.length);
		await p.evaluate((n) => { S.storage.volumes[0].name = n; S.storage.volumes[0].mountpoint = '/mnt/' + n; renderMain(); }, VOLUME);
		await sleep(300);
		check(`storage: drive "${VOLUME}" keeps its name`, await shown(VOLUME));

		// What an app says about itself comes in its own languages (app.json:
		// "description": { "en": …, "de": … }) and is not a text of the interface.
		await open('apps/store', '#main .t, #main .tile');
		check('store, German box: the German description of an app', await shown(APP_DE));
		// a language the app does not have: English, the source language – not German
		await ubus('shareos.ui', 'set', { lang: 'fr' });
		await p.reload();
		await open('apps/store', '#main .t, #main .tile');
		check('the page is French now', await p.locator('#main', { hasText: 'Installer' }).count() === 1);
		check('store, French box: the English description of an app, not the German one', await shown(APP_EN[0]));
		check('store, French box: an English description stays whole ("running processes")', await shown(APP_EN[1]));

		check('no script errors', !errors.length, errors.join(' | '));
	} catch (e) {
		check('the test ran to its end', false, e.message.split('\n')[0]);
	} finally { await b.close(); srv.kill(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

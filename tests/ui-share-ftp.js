// "Access via FTP" in the share editor, in Chromium with Playwright against
// the mock box (tests/mock-ubus.py): a share can be shared over FTP only, the
// list tags it FTP, and the switch is sent with the share. Likewise the switch
// for Time Machine (#291), which needs SMB, and the one for NetBIOS below the
// list (Services → SMB).
//
//   node tests/ui-share-ftp.js        (needs playwright and python3)
'use strict';
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const path = require('path');

const TOP = path.resolve(__dirname, '..');
const SID = 'c0ffee00c0ffee00c0ffee00c0ffee00';
let pass = 0, fail = 0;
function check(name, ok, info = '') { console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok || !info ? '' : '  (' + info + ')')); ok ? pass++ : fail++; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

(async () => {
	const port = 19790 + Math.floor(Math.random() * 9);
	const url = `http://127.0.0.1:${port}/`;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore' });
	const call = (obj, m, args) => fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, m, args] }) }).then((r) => r.json());
	const b = await chromium.launch();
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (err) { await sleep(150); } }
		await call('shareos.setup', 'apply', {});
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
		await p.goto(url + '#/shares/shares');
		await p.waitForSelector('[data-act="sh-new"]');
		await sleep(500);
		const tags = await p.locator('.card', { hasText: 'photos' }).first().innerText();
		check('the list tags the shares that are on for FTP', /FTP/.test(tags), tags.slice(0, 200));

		await p.click('[data-act="sh-new"]');
		await p.waitForSelector('#f-share input[name=ftp]');
		check('a new share has "Share via FTP" switched on', await p.isChecked('#f-share input[name=ftp]'));
		check('the editor has a section ACCESS VIA FTP', /ACCESS VIA FTP/.test(await p.locator('#f-share').innerText()));
		await p.fill('#f-share input[name=name]', 'ftponly');
		await p.uncheck('#f-share input[name=smb]');
		await p.click('#f-share button[type=submit]');
		await sleep(900);
		const l = (await call('shareos.shares', 'list', {})).result[1].shares.find((x) => x.name === 'ftponly');
		check('a share over FTP only is saved with smb off and ftp on', l && l.smb === false && l.ftp === true, JSON.stringify(l));
		const row = await p.locator('.card', { hasText: 'ftponly' }).first().innerText();
		check('it is tagged FTP, not "no protocol"', /FTP/.test(row) && !/no protocol/.test(row), row);

		await p.click('[data-act="sh-new"]');
		await p.waitForSelector('#f-share input[name=timemachine]');
		check('Time Machine is off for a new share', !await p.isChecked('#f-share input[name=timemachine]'));
		await p.check('#f-share input[name=timemachine]');
		await p.uncheck('#f-share input[name=smb]');
		check('without SMB there is no Time Machine', !await p.isChecked('#f-share input[name=timemachine]') && await p.isDisabled('#f-share input[name=timemachine]'));
		await p.check('#f-share input[name=smb]');
		await p.check('#f-share input[name=timemachine]');
		await p.fill('#f-share input[name=name]', 'macs');
		await p.click('#f-share button[type=submit]');
		await sleep(900);
		const m = (await call('shareos.shares', 'list', {})).result[1].shares.find((x) => x.name === 'macs');
		check('a Time Machine share is saved with the switch on', m && m.timemachine === true && m.smb === true, JSON.stringify(m));
		check('it is tagged TIME MACHINE', /TIME MACHINE/.test(await p.locator('.card', { hasText: 'macs' }).first().innerText()));
		check('NetBIOS is off at first', !await p.isChecked('#opt-netbios'));
		await p.check('#opt-netbios');
		await sleep(900);
		const n = (await call('shareos.shares', 'list', {})).result[1];
		check('NetBIOS is saved and leaves the compatibility mode alone', n.netbios === true && n.smb_compat === false, JSON.stringify([n.netbios, n.smb_compat]));
		check('the switch shows it', await p.isChecked('#opt-netbios'));
		check('no script errors', !errors.length, errors.join(' | '));
	} finally { await b.close(); srv.kill(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

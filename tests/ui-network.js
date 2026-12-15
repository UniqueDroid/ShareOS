// Network page with two ports (DNS-1200-05) in Chromium with Playwright,
// against the mock box (tests/mock-ubus.py with MOCK_TWO_PORTS=1): one panel
// per port, the fields follow the chosen mode, the gateway field follows the
// port with the default route, and "Apply" sends both ports. A second run
// without the second port shows the page as before (one port, no choice).
//
//   node tests/ui-network.js        (needs playwright and python3)
//   SHOTS=/tmp/net node tests/ui-network.js   also writes screenshots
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

// Storage: what "Repair mirror" announces – a new disk is erased, a disk that
// was a member of the mirror before comes back as it is
async function repairDialog(b, back) {
	const port = 18900 + Math.floor(Math.random() * 600), url = `http://127.0.0.1:${port}/`;
	const env = { ...process.env, MOCK_DEGRADED: '1' };
	delete env.MOCK_TWO_PORTS;
	if (back) env.MOCK_BACK = '1'; else delete env.MOCK_BACK;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore', env });
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (e) { await sleep(150); } }
		await fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
			body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, 'shareos.setup', 'apply', {}] }) });
		const p = await (await b.newContext({ viewport: { width: 1440, height: 1000 } })).newPage();
		await p.goto(url);
		await p.waitForSelector('#login-form');
		if (await p.locator('[data-view="classic"]').count()) await p.click('[data-view="classic"]');
		await p.fill('input[name=user]', 'root');
		await p.fill('input[name=pass]', 'shareos');
		await p.click('#login-form button[type=submit]');
		await sleep(800);
		await p.goto(url + '#/storage');
		await p.waitForSelector('[data-act="vol-repair"]');
		await p.click('[data-act="vol-repair"]');
		await p.waitForSelector('dialog[open] p');
		const t = await p.locator('dialog[open] p').innerText(), ok = await p.locator('dialog[open] button[value=yes]').innerText();
		if (back) check('repair, a disk that was in the mirror before: nothing about erasing it at once', /sdb/.test(t) && /taken back as it is/.test(t) && /nothing on it is erased/.test(t) && !/is erased completely/.test(t) && /Repair mirror/i.test(ok), t + ' | ' + ok);
		else check('repair, a new disk: the dialog says that it is erased', /sdb/.test(t) && /is erased completely/.test(t) && /Erase & repair/i.test(ok), t + ' | ' + ok);
	} finally {
		srv.kill();
	}
}

async function run(b, two) {
	const port = 18900 + Math.floor(Math.random() * 600);
	const url = `http://127.0.0.1:${port}/`;
	const env = { ...process.env };
	if (two) env.MOCK_TWO_PORTS = '1'; else delete env.MOCK_TWO_PORTS;
	const srv = spawn('python3', [path.join(TOP, 'tests/mock-ubus.py'), String(port)], { stdio: 'ignore', env });
	const rpc = (obj, method, args = {}) => fetch(url + 'ubus', { method: 'POST', headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'call', params: [SID, obj, method, args] }) }).then((r) => r.json()).then((r) => r.result?.[1]);
	try {
		for (let i = 0; i < 40; i++) { try { await fetch(url); break; } catch (e) { await sleep(150); } }
		await rpc('shareos.setup', 'apply', {});
		const p = await (await b.newContext({ viewport: { width: 1440, height: 1000 } })).newPage();
		const errors = [];
		p.on('pageerror', (e) => errors.push(e.message));
		await p.goto(url);
		await p.waitForSelector('#login-form');
		if (await p.locator('[data-view="classic"]').count()) await p.click('[data-view="classic"]');
		await p.fill('input[name=user]', 'root');
		await p.fill('input[name=pass]', 'shareos');
		await p.click('#login-form button[type=submit]');
		await sleep(800);
		await p.goto(url + '#/system/network');
		await p.waitForSelector('#f-net');
		await sleep(300);
		const tag = two ? 'two ports' : 'one port';
		if (SHOTS) await p.screenshot({ path: path.join(SHOTS, `${two ? 2 : 1}-ports.png`), fullPage: false });

		if (!two) {
			check(`${tag}: one panel for the port, no choice of the gateway port`, await p.locator('select[name=l1_proto]').count() === 1
				&& await p.locator('select[name=l2_proto]').count() === 0 && await p.locator('select[name=gwport]').count() === 0);
			check(`${tag}: no "off" for the only port`, await p.locator('select[name=l1_proto] option[value=off]').count() === 0);
			await p.selectOption('select[name=l1_proto]', 'static');
			check(`${tag}: static shows address, mask, gateway and DNS`, await p.isVisible('input[name=l1_ipaddr]') && await p.isVisible('input[name=l1_gateway]') && await p.isVisible('input[name=dns]'));
			check(`${tag}: no page errors`, !errors.length, errors.join(' | '));
			return;
		}

		// the update page names the flashing steps of every model (system-firmware.js)
		const fp = await p.evaluate(() => typeof flashProgress !== 'function' ? null : ['check bundle', 'stage rootfs', 'write ramdisk', 'verify uImage', 'erase File System', 'write Linux Kernel',
			'erase kernel2-initrd2', 'write app2', 'verify app1', 'start bank 2 once', 'something new'].map((s) => { const r = flashProgress(s); return r.n + '/' + r.of + ' ' + r.text; }));
		check('update: DNS-320L steps as before', fp && fp[0] === '1/8 Checking the package again' && fp[1] === '2/8 Preparing the system for the restart' && fp[2] === '4/8 Writing the boot system' && fp[3] === '8/8 Checking the kernel', JSON.stringify(fp));
		check('update: the NOR partitions of ShareOS Lite are the same steps', fp && fp[4] === '3/8 Boot system: erasing flash' && fp[5] === '7/8 Writing the kernel', JSON.stringify(fp));
		check('update: the DNS-1200-05 walks through kernel, system and the start of the bank', fp && fp[6] === '2/8 Kernel: erasing flash' && fp[7] === '6/8 Writing the system' && fp[8] === '7/8 Checking the system' && fp[9] === '8/8 Setting the start of the new system', JSON.stringify(fp));
		check('update: an unknown step stays at the beginning', fp && fp[10] === '1/8 Starting', JSON.stringify(fp));
		check(`${tag}: a panel per port and the gateway choice`, await p.locator('select[name=l1_proto]').count() === 1
			&& await p.locator('select[name=l2_proto]').count() === 1 && await p.locator('select[name=gwport]').count() === 1);
		check(`${tag}: LAN 2 starts off, without MTU field`, await p.inputValue('select[name=l2_proto]') === 'off' && !await p.isVisible('select[name=l2_mtu]'));
		check(`${tag}: the first port cannot be switched off`, await p.locator('select[name=l1_proto] option[value=off]').count() === 0);
		check(`${tag}: DHCP on the gateway port: no DNS field`, !await p.isVisible('input[name=dns]'));

		await p.selectOption('select[name=l2_proto]', 'static');
		check(`${tag}: LAN 2 static shows address and mask, MTU`, await p.isVisible('input[name=l2_ipaddr]') && await p.isVisible('select[name=l2_mtu]'));
		check(`${tag}: no gateway field on the port without the default route`, !await p.isVisible('input[name=l2_gateway]'));
		await p.selectOption('select[name=gwport]', 'lan2');
		check(`${tag}: the gateway field moves to LAN 2`, await p.isVisible('input[name=l2_gateway]') && !await p.isVisible('input[name=l1_gateway]'));
		check(`${tag}: static gateway port shows the DNS field`, await p.isVisible('input[name=dns]'));
		await p.selectOption('select[name=gwport]', 'lan');
		check(`${tag}: and back to LAN 1`, !await p.isVisible('input[name=l2_gateway]') && !await p.isVisible('input[name=dns]'));

		await p.fill('input[name=l2_ipaddr]', '10.0.5.2');
		await p.fill('input[name=l2_netmask]', '255.255.255.0');
		await p.selectOption('select[name=l1_mtu]', '9000');
		if (SHOTS) await p.screenshot({ path: path.join(SHOTS, '2-ports-static.png') });
		await p.click('#f-net button[type=submit]');
		await p.waitForSelector('.modal, dialog, [role=dialog]', { timeout: 3000 }).catch(() => {});
		await sleep(200);
		const ok = p.locator('button:has-text("Apply")').last();
		await ok.click();
		await sleep(1500);
		const n = await rpc('shareos.net', 'get');
		const l2 = n?.ports?.[1] || {};
		check(`${tag}: Apply sends both ports`, l2.proto === 'static' && l2.ipaddr === '10.0.5.2' && l2.netmask === '255.255.255.0', JSON.stringify(n?.ports));
		check(`${tag}: MTU and gateway port sent`, n?.mtu === 9000 && n?.gateway_port === 'lan', JSON.stringify({ mtu: n?.mtu, gp: n?.gateway_port }));
		check(`${tag}: no page errors`, !errors.length, errors.join(' | '));
	} finally {
		srv.kill();
	}
}

(async () => {
	const b = await chromium.launch({ executablePath: process.env.CHROMIUM || '/opt/pw-browsers/chromium' });
	try {
		await run(b, true);
		await run(b, false);
		await repairDialog(b, false);
		await repairDialog(b, true);
	} finally { await b.close(); }
	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

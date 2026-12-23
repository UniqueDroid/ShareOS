/* ---------- scanners (Services -> Scanners): USB with the system app "scanner" (SANE,
   AirSane), scanners in the network (eSCL) without it ---- */

async function loadScanner() {
	clearTimeout(S.scnTimer);
	try { S.scn = await rpcData('shareos.scanner', 'status'); } catch (e) { toast('Scanner: ' + e.message, true); }
	scannerShow();
}

// draw and look again: quickly while something runs, now and then otherwise
function scannerShow() {
	clearTimeout(S.scnTimer);
	if (S.route.tab !== 'services' || S.route.sub !== 'scanner') return;
	const d = S.scn;
	S.scnTimer = setTimeout(loadScanner, d?.job?.state === 'scanning' || d?.searching ? 1500 : 20000);
	if (!document.activeElement?.matches('input,select')) renderMain();
	else scannerProgress();
}

const SCAN_MODES = { color: 'Color', gray: 'Gray', lineart: 'Black and white' };
const SCAN_SIZES = { a4: 'A4', a5: 'A5', letter: 'Letter', full: 'Whole glass' };
function scanForm() {   // the last choice, kept in this browser
	let last = {};
	try { last = JSON.parse(store.get('scan-form') || '{}'); } catch (e) { /* unreadable: the defaults */ }
	return { mode: 'color', dpi: 300, format: 'pdf', size: 'a4', ...last };
}
const scanTarget = (t) => t.kind === 'inbox' ? 'Paperless: ' + t.name : t.name;

function scanJobView(d) {
	const j = d.job;
	if (!j) return '';
	const t = d.targets.find((x) => x.id === j.target), where = t ? scanTarget(t) : '';
	if (j.state === 'scanning' && (j.scanner || '').startsWith('escl:')) return html`<div class="empty" style="padding:14px 0 0"><div class="spin" style="margin:0"></div><span>The scanner is scanning …</span></div>`;
	if (j.state === 'scanning') return html`<div class="bar" style="margin-top:14px"><i style="width:${j.percent || 0}%"></i></div>
		<p class="note">${j.percent ? `Scanning … ${j.percent} %` : 'The scanner warms up …'}</p>`;
	if (j.state === 'done') return html`<p class="note"><span class="tag ok">saved</span> <span data-i18n-skip><b>${j.file}</b>${where ? ' · ' + where : ''}</span></p>`;
	if (j.state === 'canceled') return html`<p class="note">The scan was canceled.</p>`;
	return html`<p class="note"><span class="tag err">failed</span> <span>${j.error || 'the scan was stopped'}</span></p>`;
}
function scannerProgress() { const el = $('#scn-job'); if (el && S.scn) el.innerHTML = String(html`${scanJobView(S.scn)}`); }

// the scanners in the network: found ones to add, or an address
function netScannersView() {
	const f = S.scnFound;
	return html`<section class="sec"><form class="panel" id="f-scnnet" style="max-width:820px">
		<div class="ph"><span class="pt">SCANNERS IN THE NETWORK</span></div>
		<p class="note">Most multifunction printers of the last years can scan over the network without a driver (AirPrint, Mopria). Add yours, and the Scan button puts its pages straight into a share or a Paperless inbox. Give it a fixed address in the router.</p>
		${Array.isArray(f) ? f.length ? html`<div class="tw" style="margin:12px 0"><table class="t"><tbody>${f.map((x) => html`<tr><td data-i18n-skip><b>${x.name}</b></td><td data-i18n-skip>${x.address.replace(/^https?:\/\/|:(80|443)\/.*$|\/.*$/g, '')}</td><td style="text-align:right">${x.known ? html`<span class="tag ok">added</span>` : html`<button class="btn" type="button" data-act="scn-add" data-address="${x.address}">Add</button>`}</td></tr>`)}</tbody></table></div>`
			: html`<p class="note">None found. A scanner in another network does not answer the search – enter its address.</p>` : ''}
		<div class="fields"><label class="f"><span>ADDRESS</span><input name="address" placeholder="192.168.0.20" autocomplete="off" spellcheck="false" data-i18n-skip></label></div>
		<div class="acts" style="margin-top:14px"><button class="btn primary" type="submit">Add</button><button class="btn" type="button" data-act="scn-find"${f === 'busy' ? raw(' disabled') : ''}>${f === 'busy' ? 'Searching …' : 'Search the network'}</button></div>
	</form></section>`;
}

function scannerView() {
	const d = S.scn;
	if (!d) return html`<div class="panel"><div class="empty"><div class="spin" style="margin:0"></div><span>Loading scanners …</span></div></div>`;
	const store_hint = d.installed ? '' : html`<section class="sec"><div class="panel"><div class="empty">${svg(I.info)}<div>
		<span>Scanners are a system app: a USB scanner – also an old one without a driver for current Windows, such as the CanoScan LiDE – scans over the network, or with the Scan button here straight into a share.</span>
		<div class="acts" style="margin-top:12px"><a class="btn primary" href="#/apps/store">Install from the store (SANE + AirSane)</a></div></div></div></div></section>`;
	const again = !d.installed ? '' : html`<button class="btn" type="button" data-act="scn-refresh"${d.searching ? raw(' disabled') : ''}>Search again</button>`;
	const usable = d.scanners.filter((x) => x.resolutions.length);
	const p = S.scnForm || (S.scnForm = scanForm());
	const cur = usable.find((x) => x.id === p.scanner) || usable[0], busy = d.job?.state === 'scanning';
	const opts = (list, val) => list.map(([v, l]) => html`<option value="${v}"${String(v) === String(val) ? raw(' selected') : ''}>${l}</option>`);
	const near = cur && cur.resolutions.reduce((a, b) => Math.abs(b - p.dpi) < Math.abs(a - p.dpi) ? b : a);
	return html`${d.scanners.length || d.installed ? html`<section class="sec">
		${d.scanners.length ? html`<div class="g2">${d.scanners.map((x) => html`<div class="panel">
			<div class="ph"><span class="pt" data-i18n-skip>${(x.vendor + ' ' + x.model).trim()}</span>${!x.resolutions.length ? html`<span class="tag err ml">not usable</span>` : x.address ? html`<span class="tag ml">network scanner</span>` : d.running ? html`<span class="tag ok ml">in the network</span>` : html`<span class="tag ml">only here</span>`}</div>
			${x.resolutions.length ? html`<dl class="kv"><dt>Resolution</dt><dd data-i18n-skip>${x.resolutions[0]}–${x.resolutions[x.resolutions.length - 1]} dpi</dd>${x.address ? html`<dt>Address</dt><dd data-i18n-skip>${x.address.split('/')[2].replace(/:(80|443)$/, '')}</dd>` : html`<dt>Driver</dt><dd data-i18n-skip>${x.id.split(':')[0]}</dd>`}</dl>${x.address ? html`<div class="acts" style="margin-top:12px"><button class="btn" type="button" data-act="scn-remove" data-id="${x.id}" data-name="${(x.vendor + ' ' + x.model).trim()}">Remove</button></div>` : ''}`
			: html`<p class="note">The scanner was found, but it does not answer. Unplug it, plug it in again and search again.</p>`}
		</div>`)}</div>`
		: html`<div class="panel"><div class="empty">${d.searching ? html`<div class="spin" style="margin:0"></div><span>Looking for scanners …</span>` : html`${svg(I.info)}<div><span>No USB scanner found. Plug one in – it shows up here after a few seconds. Multifunction printers with IPP over USB belong to Printers.</span><div class="acts" style="margin-top:12px">${again}</div></div>`}</div></div>`}
	</section>` : ''}
	${cur ? html`<section class="sec"><form class="panel" id="f-scan" style="max-width:820px">
		<div class="ph"><span class="pt">SCAN</span></div>
		${d.targets.length ? html`<div class="fields">
			${usable.length > 1 ? html`<label class="f"><span>SCANNER</span><select name="scanner" data-i18n-skip>${opts(usable.map((x) => [x.id, (x.vendor + ' ' + x.model).trim()]), cur.id)}</select></label>` : ''}
			<label class="f"><span>SAVE TO</span><select name="target" data-i18n-skip>${opts(d.targets.map((t) => [t.id, scanTarget(t)]), p.target)}</select></label>
			<label class="f"><span>COLORS</span><select name="mode">${opts(cur.modes.map((m) => [m, SCAN_MODES[m]]), p.mode)}</select></label>
			<label class="f"><span>RESOLUTION</span><select name="dpi" data-i18n-skip>${opts(cur.resolutions.map((r) => [r, r + ' dpi']), near)}</select></label>
			<label class="f"><span>PAGE</span><select name="size">${opts(Object.entries(SCAN_SIZES), p.size)}</select></label>
			<label class="f"><span>FORMAT</span><select name="format" data-i18n-skip>${opts(cur.formats.map((f) => [f, f.toUpperCase()]), p.format)}</select></label>
		</div>
		<div id="scn-job">${scanJobView(d)}</div>
		<div class="acts" style="margin-top:14px"><button class="btn primary" type="submit"${busy || d.searching ? raw(' disabled') : ''}>Scan</button>${busy ? html`<button class="btn" type="button" data-act="scn-cancel">Cancel</button>` : again}</div>
		<p class="note">300 dpi is right for documents. Higher resolutions take several minutes on the box.</p>`
		: html`<p class="note">There is no share yet that a page could be saved to. Create one under <a href="#/shares/shares">Shares</a>.</p>`}
	</form></section>` : ''}
	${netScannersView()}
	${store_hint}
	${d.installed ? html`<section class="sec"><form class="panel" id="f-scn" style="max-width:820px">
		<div class="ph"><span class="pt">USB SCANNERS</span>${d.enabled ? html`<span class="tag ok ml">on</span>` : html`<span class="tag ml">off</span>`}</div>
		<label class="chk"><input type="checkbox" name="enabled"${d.enabled ? raw(' checked') : ''}>Share scanners in the network (also starts after a restart)</label>
		<p class="note">macOS, Mopria Scan on Android and NAPS2 then find the scanner by themselves, without a driver. In Windows 10/11 add it once: Settings → Printers & scanners → Add device; after that the app “Scan” has it. Everyone in the network can scan, without signing in – also a page that was left on the glass.</p>
		<div class="acts" style="margin-top:14px"><button class="btn primary" type="submit">Save</button></div>
	</form></section>` : ''}`;
}

function scannerAfter() {
	if (!S.scn) { loadScanner(); return; }
	if (!S.scnTimer) S.scnTimer = setTimeout(loadScanner, 20000);
	$('#f-scan')?.addEventListener('change', (e) => {
		const f = e.currentTarget;
		for (const k of ['scanner', 'target', 'mode', 'size', 'format']) if (f[k]) S.scnForm[k] = f[k].value;
		if (f.dpi) S.scnForm.dpi = +f.dpi.value;
		store.set('scan-form', JSON.stringify(S.scnForm));
		if (e.target.name === 'scanner') { e.target.blur(); renderMain(); }
	});
	$('#f-scan')?.addEventListener('submit', async (e) => {
		e.preventDefault();
		const f = e.target, b = $('button[type=submit]', f); b.disabled = true;
		const usable = S.scn.scanners.filter((x) => x.resolutions.length);
		try { S.scn = await rpc('shareos.scanner', 'scan', { scanner: f.scanner ? f.scanner.value : usable[0].id, mode: f.mode.value, dpi: +f.dpi.value, format: f.format.value, size: f.size.value, target: f.target.value }); }
		catch (err) { toast('Scan: ' + err.message, true); b.disabled = false; return; }
		document.activeElement?.blur();
		scannerShow();
	});
	$('#f-scnnet')?.addEventListener('submit', (e) => {
		e.preventDefault();
		const a = e.target.address.value.trim();
		if (a) scannerAdd(a, $('button[type=submit]', e.target));
	});
	$('#f-scn')?.addEventListener('submit', async (e) => {
		e.preventDefault();
		const f = e.target, b = $('button[type=submit]', f); b.disabled = true;
		try { S.scn = await rpc('shareos.scanner', 'set', { enabled: f.enabled.checked }); toast('Scanners saved.'); }
		catch (err) { toast('Scanner: ' + err.message, true); }
		document.activeElement?.blur();
		loadScanner();
	});
}

async function scannerAdd(address, button) {
	button.disabled = true;
	try {
		S.scn = await rpc('shareos.scanner', 'add', { address });
		if (Array.isArray(S.scnFound)) for (const x of S.scnFound) if (x.address === address) x.known = true;
		toast('Scanner added.');
	} catch (e) { toast('Scanner: ' + e.message, true); button.disabled = false; return; }
	document.activeElement?.blur();
	scannerShow();
}

/* --- clicks (data-act) --- */

Object.assign(ACTIONS, {
	async 'scn-refresh'(el) {
		el.disabled = true;
		try { S.scn = await rpcData('shareos.scanner', 'refresh'); } catch (e) { toast('Scanner: ' + e.message, true); }
		scannerShow();
	},
	async 'scn-find'(el) {
		el.disabled = true; S.scnFound = 'busy';
		renderMain();
		try { S.scnFound = (await rpc('shareos.scanner', 'find', {})).found || []; } catch (e) { S.scnFound = null; toast('Scanner: ' + e.message, true); }
		scannerShow();
	},
	'scn-add'(el) { return scannerAdd(el.dataset.address, el); },
	async 'scn-remove'(el) {
		if (!await confirmDlg(`Remove scanner “${el.dataset.name}”?`, 'It can be added again at any time.', 'Remove')) return;
		try { S.scn = await rpc('shareos.scanner', 'remove', { scanner: el.dataset.id }); S.scnFound = null; } catch (e) { toast('Scanner: ' + e.message, true); }
		scannerShow();
	},
	async 'scn-cancel'(el) {
		el.disabled = true;
		try { S.scn = await rpcData('shareos.scanner', 'cancel'); } catch (e) { toast('Scan: ' + e.message, true); }
		scannerShow();
	}
});

/* ---------- printers that make PDF files (Services -> PDF printers; system app
   "pdfprinter") ---- */

async function loadPdfPrinter() {
	clearTimeout(S.pdfTimer);
	try { S.pdf = await rpcData('shareos.pdfprinter', 'status'); } catch (e) { toast('Printer: ' + e.message, true); }
	pdfPrinterShow();
}

// draw and look again: quickly while printers start, now and then otherwise
function pdfPrinterShow() {
	clearTimeout(S.pdfTimer);
	if (S.route.tab !== 'services' || S.route.sub !== 'pdfprinter') return;
	S.pdfTimer = setTimeout(loadPdfPrinter, S.pdf?.busy ? 1500 : 20000);
	if (!S.pdfEdit && !document.activeElement?.matches('input,select')) renderMain();
}

const PDF_KINDS = { share: ['Shares', ''], user: ['Personal folders', 'Personal folder'], inbox: ['Paperless', 'Paperless'] };
const PDF_PRE = { share: '', user: 'home/', inbox: 'Paperless: ' };   // the closed list shows the entry without its group
const PDF_HOWTO = [
	['Windows', 'Settings → Printers & scanners → Add device. If it is not found: add manually, by address, device type IPP, with the address for Windows.'],
	['macOS', 'System Settings → Printers & Scanners → Add Printer.'],
	['iPhone, iPad', 'Share → Print. The printer must be in the same network.'],
	['Android', 'Print → All printers. If it is not found: add it with its address in the print service.'],
	['ChromeOS', 'Settings → Printing: save the printer that was found. ChromeOS sends no title, so the file gets the name of the printer.'],
	['Linux', 'Add the printer that was found and choose the driver “IPP Everywhere”. “Generic IPP Everywhere Printer” sends pictures, their text cannot be searched.']
];
const pdfTarget = (t) => html`<span data-i18n-skip><b>${t.name}</b></span>${PDF_KINDS[t.kind][1] ? html` · <span>${PDF_KINDS[t.kind][1]}</span>` : ''}`;

function pdfPrinterCard(x, d) {
	const t = d.targets.find((y) => y.id === x.target), at = `${location.hostname}:${x.port}/ipp/print`;
	const tag = !d.enabled ? html`<span class="tag ml">off</span>` : x.running ? html`<span class="tag ok ml">ready</span>` : d.busy ? html`<span class="tag ml">starting</span>` : html`<span class="tag err ml">not running</span>`;
	return html`<div class="panel">
		<div class="ph"><span class="pt" style="text-transform:none" data-i18n-skip>${x.name}</span>${tag}</div>
		<dl class="kv"><dt>Saves to</dt><dd>${t ? pdfTarget(t) : html`<span class="tag err">does not exist any more</span>`}</dd>
			<dt>Address</dt><dd data-i18n-skip>ipp://${at}</dd><dt>For Windows</dt><dd data-i18n-skip>http://${at}</dd></dl>
		<div class="acts" style="margin-top:12px"><button class="btn" type="button" data-act="pdf-edit" data-id="${x.id}">Edit</button><button class="btn" type="button" data-act="pdf-remove" data-id="${x.id}" data-name="${x.name}">Delete</button></div>
	</div>`;
}

function pdfPrinterForm(d) {
	const e = S.pdfEdit;
	const group = (kind) => {
		const l = d.targets.filter((t) => t.kind === kind);
		return l.length ? html`<optgroup label="${PDF_KINDS[kind][0]}">${l.map((t) => html`<option value="${t.id}" data-i18n-skip${t.id === e.target ? raw(' selected') : ''}>${PDF_PRE[t.kind]}${t.name}</option>`)}</optgroup>` : '';
	};
	return html`<section class="sec"><form class="panel" id="f-pdf" style="max-width:820px">
		<div class="ph"><span class="pt">${e.id ? 'EDIT PDF PRINTER' : 'NEW PDF PRINTER'}</span></div>
		${d.targets.length ? html`<div class="fields">
			<label class="f"><span>NAME</span><input name="name" value="${e.name}" maxlength="63" required placeholder="Invoices" autocomplete="off" spellcheck="false"></label>
			<label class="f"><span>SAVE TO</span><select name="target">${group('share')}${group('user')}${group('inbox')}</select></label>
		</div>
		<p class="note">Computers and phones show the printer under this name. In a personal folder only its owner can read the files.</p>
		<p class="note" style="color:var(--amber)">For Windows use only plain letters and digits: it does not find a printer with umlauts, accents or other special characters in its name.</p>`
		: html`<p class="note">There is no share yet that a page could be saved to. Create one under <a href="#/shares/shares">Shares</a>.</p>`}
		<div class="acts" style="margin-top:14px">${d.targets.length ? html`<button class="btn primary" type="submit">Save</button>` : ''}<button class="btn ghost" type="button" data-act="pdf-cancel">Cancel</button></div>
	</form></section>`;
}

function pdfPrinterView() {
	const d = S.pdf;
	if (!d) return html`<div class="panel"><div class="empty"><div class="spin" style="margin:0"></div><span>Loading printers …</span></div></div>`;
	if (!d.installed) return html`<section class="sec"><div class="panel"><div class="empty">${svg(I.info)}<div>
		<span>PDF printers are a system app: the box appears as a printer in the network, and what is printed to it is saved as a PDF – in a share, a personal folder or a Paperless inbox. Without a driver, from computers and phones.</span>
		<div class="acts" style="margin-top:12px"><a class="btn primary" href="#/apps/store">Install from the store (PDF Printer)</a></div></div></div></div></section>`;
	const add = html`<button class="btn primary" type="button" data-act="pdf-new"${d.printers.length >= 8 ? raw(' disabled') : ''}>New PDF printer</button>`;
	return html`<section class="sec">
		${d.printers.length ? html`<div class="g2" id="pdf-cards">${d.printers.map((x) => pdfPrinterCard(x, d))}</div>
			<div class="acts" style="margin-top:14px">${S.pdfEdit ? '' : add}</div>`
		: S.pdfEdit ? '' : html`<div class="panel"><div class="empty">${svg(I.info)}<div><span>No PDF printer yet. Each one has a name and a place where its files go, for example one for invoices and one for a Paperless inbox.</span><div class="acts" style="margin-top:12px">${add}</div></div></div></div>`}
	</section>
	${S.pdfEdit ? pdfPrinterForm(d) : ''}
	<section class="sec"><div class="g2" style="align-items:start">
	${d.printers.length ? html`<form class="panel" id="f-pdfon">
		<div class="ph"><span class="pt">PDF PRINTERS</span>${d.enabled ? html`<span class="tag ok ml">on</span>` : html`<span class="tag ml">off</span>`}</div>
		<label class="chk"><input type="checkbox" name="enabled"${d.enabled ? raw(' checked') : ''}>PDF printers in the network (also start after a restart)</label>
		<p class="note">Everyone in the network can print to them without signing in, and the pages travel unencrypted. Only private addresses are answered.</p>
		<div class="acts" style="margin-top:14px"><button class="btn primary" type="submit">Save</button></div>
	</form>` : ''}
	<div class="panel">
		<div class="ph"><span class="pt">HOW TO PRINT</span></div>
		${PDF_HOWTO.map(([sys, how]) => html`<p style="margin:0 0 10px"><b data-i18n-skip>${sys}</b><br><span>${how}</span></p>`)}
		<p class="note">The search works within one network only. From another VLAN or over a VPN, add the printer with its address.</p>
	</div></div></section>`;
}

function pdfPrinterAfter() {
	if (!S.pdf) { loadPdfPrinter(); return; }
	if (!S.pdfTimer) S.pdfTimer = setTimeout(loadPdfPrinter, 20000);
	const send = async (form, method, args, done) => {
		const b = $('button[type=submit]', form); b.disabled = true;
		try { S.pdf = await rpc('shareos.pdfprinter', method, args); } catch (err) { toast('Printer: ' + err.message, true); b.disabled = false; return; }
		S.pdfEdit = null;
		toast(done);
		document.activeElement?.blur();
		pdfPrinterShow();
	};
	$('#f-pdf')?.addEventListener('submit', (e) => {
		e.preventDefault();
		send(e.target, 'save', { id: S.pdfEdit.id, name: e.target.name.value.trim(), target: e.target.target.value }, 'PDF printer saved.');
	});
	$('#f-pdfon')?.addEventListener('submit', (e) => {
		e.preventDefault();
		send(e.target, 'set', { enabled: e.target.enabled.checked }, 'PDF printers saved.');
	});
}

/* --- clicks (data-act) --- */

Object.assign(ACTIONS, {
	'pdf-new'() { S.pdfEdit = { id: '', name: '', target: '' }; renderMain(); $('#f-pdf input')?.focus(); },
	'pdf-edit'(el) {
		const x = S.pdf.printers.find((y) => y.id === el.dataset.id);
		S.pdfEdit = { id: x.id, name: x.name, target: x.target };
		renderMain(); $('#f-pdf input')?.focus();
	},
	'pdf-cancel'() { S.pdfEdit = null; renderMain(); },
	async 'pdf-remove'(el) {
		if (!await confirmDlg(`Delete PDF printer “${el.dataset.name}”?`, 'Its files stay. Computers that have added it cannot print to it any more.', 'Delete', true)) return;
		try { S.pdf = await rpc('shareos.pdfprinter', 'remove', { id: el.dataset.id }); S.pdfEdit = null; } catch (e) { toast('Printer: ' + e.message, true); }
		pdfPrinterShow();
	}
});

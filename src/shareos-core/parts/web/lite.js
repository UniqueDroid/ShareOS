/* ---------- ShareOS Lite: the system on a drive ------------------------------- */

// A box whose system lives on a drive (DNS-323) starts from memory until a
// drive has taken it: info.lite = { mode: 'live', volume, error }. Every page
// says so – without that step nothing is kept – and once the system is on a
// drive the restart is asked for, not left to a message.
function liteLive() { const l = S.info?.lite; return l?.mode === 'live' ? l : null; }

// a drive holds a system and the box still runs from memory: why (info.lite.reason)
const LITE_WHY = {
	button: ['ShareOS was started from memory with the reset button.', 'The system on the drive was not started and is unchanged. Restart the box to run from the drive again. To install ShareOS anew, take over or set up a drive under Storage – the settings made here then replace the old ones.'],
	mount: ['The drive with ShareOS cannot be read.', 'Its file system is damaged, so the box runs from memory: settings are lost at the next restart. Set the drive up again under Storage (this erases it) – ShareOS is installed on it.'],
	slots: ['The system on the drive is damaged.', 'The box runs from memory: settings are lost at the next restart. Take over the drive under Storage – ShareOS is installed on it again and the data on it stays.'],
	modules: ['The drive with ShareOS is full.', 'The modules of the kernel do not fit on it, so the box runs from memory: settings are lost at the next restart. Take over the drive under Storage and free some space.']
};

// running from memory although a drive had a system: a repair, not a first installation
function liteRepair(l) { return l?.mode === 'live' && !l.volume && !!LITE_WHY[l.reason]; }

function liteBanner() {
	const l = liteLive();
	if (!l || isUser()) return html``;
	if (l.volume) return html`<div class="banner" style="border-color:var(--accent)">${svg(I.info)}<span style="flex:1"><b>ShareOS is installed on the drive.</b> <span>Restart the box now: after that it runs from the drive and settings are kept.</span></span>
		<button class="btn primary" type="button" data-act="lite-restart">Restart now</button></div>`;
	const w = LITE_WHY[l.reason];
	return html`<div class="banner">${svg(I.warn)}<span style="flex:1">${w
		? html`<b>${w[0]}</b>${l.device && l.reason !== 'button' ? html` <span data-i18n-skip>(${l.device})</span>` : ''} <span>${w[1]}</span>`
		: html`<b>ShareOS is not installed yet.</b> <span>The box runs from memory: settings are lost at the next restart. Set up a drive – the system is installed on it.</span>`}
		${l.error ? html`<br><b>Installation failed:</b> <span data-i18n-skip>${l.error}</span>` : ''}</span>
		${l.reason === 'mount' ? (S.wiz ? '' : html`<button class="btn primary" type="button" data-act="lite-storage">Set up storage</button>`)
			: S.route.tab === 'storage' ? '' : html`<a class="btn primary" href="#/storage">Storage</a>`}</div>`;
}

async function liteRestart() {
	if (!await confirmDlg('ShareOS is installed', 'The system and the settings are on the drive now. Restart the box so that it runs from the drive – until then nothing else is kept.', 'Restart now')) return;
	await rebootBox('Rebooting', 'ShareOS starts from the drive');
}

// called with every status of the box: the drive took the system, or it failed
function liteWatch(prev) {
	const l = liteLive();
	if (!l || isUser()) return;
	const p = prev?.lite || {};
	if (l.volume === p.volume && l.error === p.error) return;
	if (!S.fr && !S.rec) renderMain();
	if (l.volume && !S.liteAsked) { S.liteAsked = true; liteRestart(); }
	else if (l.error && prev && !l.volume) confirmDlg('ShareOS could not be installed', l.error, 'OK');
}

Object.assign(ACTIONS, {
	'lite-restart'() { liteRestart(); },
	// straight into the storage wizard (the drive has to be set up anew)
	'lite-storage'() {
		if (S.route.tab === 'storage' && S.storage) ACTIONS['wiz-start']();
		else { S.wizAfterLoad = true; location.hash = '#/storage'; }
	}
});

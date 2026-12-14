/* ---------- ShareOS Lite: the system on a drive ------------------------------- */

// A box whose system lives on a drive (DNS-323) starts from memory until a
// drive has taken it: info.lite = { mode: 'live', volume, error }. Every page
// says so – without that step nothing is kept – and once the system is on a
// drive the restart is asked for, not left to a message.
function liteLive() { const l = S.info?.lite; return l?.mode === 'live' ? l : null; }

function liteBanner() {
	const l = liteLive();
	if (!l || isUser()) return html``;
	if (l.volume) return html`<div class="banner" style="border-color:var(--accent)">${svg(I.info)}<span style="flex:1"><b>ShareOS is installed on the drive.</b> <span>Restart the box now: after that it runs from the drive and settings are kept.</span></span>
		<button class="btn primary" type="button" data-act="lite-restart">Restart now</button></div>`;
	return html`<div class="banner">${svg(I.warn)}<span style="flex:1"><b>ShareOS is not installed yet.</b> <span>The box runs from memory: settings are lost at the next restart. Set up a drive – the system is installed on it.</span>
		${l.error ? html`<br><b>Installation failed:</b> <span data-i18n-skip>${l.error}</span>` : ''}</span>
		${S.route.tab === 'storage' ? '' : html`<a class="btn primary" href="#/storage">Storage</a>`}</div>`;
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
	'lite-restart'() { liteRestart(); }
});

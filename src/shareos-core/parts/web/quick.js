/* ---------- quick links: up to three pages of the menus at the right of the main menu ----
   (System -> Appearance, for everyone; the look is one of QUICK_STYLES) */

const QUICK_STYLES = { tile: 'Tiles (icon above the name)', outline: 'Outline (like the menu, see-through)', bar: 'Bar (one capsule with a star)' };
const QUICK_MAX = 3;

// the pages to choose from: main menu -> its sub pages
const quickMenus = () => [['storage', STO_SUBS], ['shares', SHR_SUBS], ['services', SVC_SUBS], ['apps', APP_SUBS], ['system', SYS_SUBS]];
const QUICK_ICON = {
	storage: I.disk, 'storage/health': I.ok, 'storage/snapshots': I.clock, 'storage/move': I.move,
	shares: I.net, 'shares/files': I.folder, 'shares/users': I.user, 'shares/groups': I.users,
	services: I.bus, 'services/autostart': I.reboot, 'services/dlna': '<rect x="3" y="5" width="18" height="12" rx="2"/><path d="M10 9l4 2-4 2zM8 21h8"/>',
	'services/ftp': I.ul, 'services/printer': '<path d="M6 9V3h12v6"/><rect x="3" y="9" width="18" height="8" rx="2"/><path d="M7 14h10v7H7z"/>',
	'services/pdfprinter': '<path d="M6 9V3h8l4 4v2"/><path d="M6 17H3V9h18v8h-3"/><path d="M7 14h10v7H7z" fill="currentColor"/>',
	'services/scanner': '<path d="M4 11 20 4"/><rect x="3" y="13" width="18" height="7" rx="2"/><path d="M7 16.5h7"/>',
	'services/ups': '<rect x="7" y="3" width="10" height="18" rx="2"/><path d="M12.5 7 10 12h4l-2.5 5"/>', 'services/torrent': I.dl,
	apps: I.grid, 'apps/store': I.box, 'apps/sources': I.globe,
	system: '<path d="M4 7h10M18 7h2M4 17h2M10 17h10"/><circle cx="16" cy="7" r="2"/><circle cx="8" cy="17" r="2"/>',
	'system/appearance': '<circle cx="12" cy="12" r="9"/><path d="M12 3a9 9 0 0 0 0 18z" fill="currentColor"/>', 'system/network': I.globe,
	'system/notifications': I.info, 'system/logs': I.list, 'system/terminal': I.term, 'system/time': I.clock, 'system/power': I.power, 'system/firmware': I.chip
};
const quickIcon = (id) => svg(QUICK_ICON[id] || QUICK_ICON[id.split('/')[0]]);

// the chosen pages that exist and whose area is on: [address, name]
function quickLinks() {
	return (S.quick || []).map((id) => {
		const [tab, sub] = id.split('/'), menu = quickMenus().find((m) => m[0] === tab), page = tabOn(tab) && menu?.[1].find((p) => p[0] === sub);
		return page ? [id, page[1]] : null;
	}).filter(Boolean);
}
function quickHtml() {
	const list = quickLinks(), here = S.route.tab + '/' + S.route.sub;
	if (!list.length) return '';
	return html`<div class="qk qk-${QUICK_STYLES[S.quickStyle] ? S.quickStyle : 'tile'}" role="group" aria-label="Quick links">${S.quickStyle === 'bar' ? html`<span class="qs">${svg(I.star)}</span>` : ''}${list.map(([id, name]) =>
		html`<a class="tab${id === here ? ' on' : ''}" href="#/${id}" title="${name}">${quickIcon(id)}<span class="tl">${name}</span></a>`)}</div>`.s;
}

// the menu gets another size: window, font, the names in another language
const quickRO = window.ResizeObserver ? new ResizeObserver(() => fitQuick()) : null;
// no room next to the menu: only the icons; still none: a line of their own
function fitQuick() {
	const q = $('#tabs .qk'), tab = $('#tabs > a.tab');
	if (!q || !tab) return;
	quickRO?.observe(q.parentElement);
	q.classList.remove('tight');
	const below = () => q.offsetTop >= tab.offsetTop + tab.offsetHeight;
	if (!below()) return;
	q.classList.add('tight');
	if (below()) q.classList.remove('tight');
}

/* --- System -> Appearance --- */

function quickPanel() {
	const cur = S.quick || [];
	return html`<div class="panel" style="max-width:560px;margin-top:16px">
		<div class="ph"><span class="pt">QUICK LINKS</span><span class="tag ml">applies to everyone</span></div>
		<div class="fields" style="grid-template-columns:1fr">
			${Array.from({ length: QUICK_MAX }, (_, i) => html`<label class="f"><span>LINK ${i + 1}</span><select class="opt-quick">
				<option value="">– none –</option>
				${quickMenus().filter((m) => tabOn(m[0])).map(([tab, subs]) => html`<optgroup label="${TABS.find((t) => t[0] === tab)[1]}">${subs.map(([sub, name]) =>
					html`<option value="${tab}/${sub}"${cur[i] === tab + '/' + sub ? raw(' selected') : ''}>${name}</option>`)}</optgroup>`)}
			</select></label>`)}
			<label class="f"><span>STYLE</span><select id="opt-quickstyle">
				${Object.entries(QUICK_STYLES).map(([v, t]) => html`<option value="${v}"${(S.quickStyle || 'tile') === v ? raw(' selected') : ''}>${t}</option>`)}
			</select></label>
		</div>
		<p class="note">Up to three pages at the right of the main menu, one click away. Without enough room they show only their icons.</p>
	</div>`;
}

function quickAfter() {
	const save = async (v) => {
		const old = { quick: S.quick, quickStyle: S.quickStyle };
		if (v.quick) S.quick = v.quick; else S.quickStyle = v.quick_style;
		renderTabs();
		try { await rpc('shareos.ui', 'set', v); }
		catch (e) { Object.assign(S, old); renderTabs(); renderMain(); toast('Appearance: ' + e.message, true); }
	};
	document.querySelectorAll('.opt-quick').forEach((s) => s.addEventListener('change', () => {
		const all = [...document.querySelectorAll('.opt-quick')];
		// a page chosen twice moves here
		all.forEach((o) => { if (o !== s && s.value && o.value === s.value) o.value = ''; });
		save({ quick: all.map((o) => o.value) });
	}));
	$('#opt-quickstyle')?.addEventListener('change', (e) => save({ quick_style: e.target.value }));
}

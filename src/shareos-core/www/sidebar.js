/* ShareOS – sidebar view: the menu at the side, one bar at the top.
 *
 * Only the frame is new: what header, main menu and footer of the classic view
 * show is in the top bar and in the sidebar. The pages (#main) are the ones of
 * the classic view. Loaded by app.js when this view is chosen (sideStart) and,
 * like desktop.js, a classic script of the same page: it uses S, html, svg, I …
 * and app.js calls sideFrame, sideNav and sideHeader while S.side is set. */
'use strict';

const SD_ICON = { overview: '<rect x="3" y="3" width="8" height="10" rx="2"/><rect x="13" y="3" width="8" height="6" rx="2"/><rect x="13" y="11" width="8" height="10" rx="2"/><rect x="3" y="15" width="8" height="6" rx="2"/>',
	storage: I.disk, shares: I.folder, services: I.bus, apps: I.grid, cloud: '<path d="M7 18a4.5 4.5 0 0 1-.5-9A6 6 0 0 1 18 8.5 4.8 4.8 0 0 1 17.5 18z"/>',
	paperless: '<path d="M6 3h8l4 4v14H6z"/><path d="M14 3v4h4M9 12h6M9 16h6"/>', dnsfilter: '<path d="M12 3l7 3v5c0 5-3 8-7 10-4-2-7-5-7-10V6z"/><path d="m9 12 2 2 4-4"/>',
	system: QUICK_ICON.system, me: I.user, files: I.folder, settings: QUICK_ICON.system };
const SD_GROUPS = [['', ['overview']], ['STORAGE & FILES', ['storage', 'shares']], ['SERVICES & APPS', ['services', 'apps', 'cloud', 'paperless', 'dnsfilter']], ['ADMINISTRATION', ['system']]];
const SD_SUBS = { storage: STO_SUBS, shares: SHR_SUBS, services: SVC_SUBS, apps: APP_SUBS, system: SYS_SUBS };

function sideRun() {
	S.side = true;
	applyTheme();
	if (isUser()) renderUserShell(); else renderShell();
}

function sideFrame() {
	return html`
		<div class="sd${store.get('side.slim') === '1' ? ' slim' : ''}">
			<aside class="sd-side" id="sd-side">
				<div class="sd-top" id="sd-top"></div>
				<nav class="sd-nav" id="tabs" aria-label="Main menu"></nav>
				<div class="sd-foot" id="ft"></div>
			</aside>
			<div class="sd-veil" data-act="side-menu"></div>
			<div class="sd-body">
				<header class="sd-bar" id="hd"></header>
				<main id="main"></main>
			</div>
		</div>`.s;
}

/* --- the menu --- */

const sideLink = (id, label, on, icon, isNew) => html`<a class="sd-a${on ? ' on' : ''}" href="#/${id}" title="${label}"${on ? raw(' aria-current="page"') : ''}>${svg(icon)}<span>${label}</span>${isNew ? html`<b class="nb">NEW</b>` : ''}</a>`;

function sideNav() {
	const nav = $('#tabs');
	if (isUser()) {
		nav.innerHTML = html`<div class="sd-g">${userTabs().map(([id, label]) => sideLink(id, label, S.utab === id, SD_ICON[id] || I.grid))}</div>`.s;
	} else {
		const here = S.route.tab + '/' + S.route.sub, quick = quickLinks();
		nav.innerHTML = SD_GROUPS.map(([name, ids]) => {
			const list = ids.map((id) => TABS.find((t) => t[0] === id)).filter((t) => t && tabOn(t[0]));
			return list.length ? html`<div class="sd-g">${name ? html`<h2>${name}</h2>` : ''}${list.map(([id, label, isNew]) => sideLink(id, label, S.route.tab === id, SD_ICON[id], isNew))}</div>`.s : '';
		}).join('') + (quick.length ? html`<div class="sd-g sd-q"><h2>QUICK LINKS</h2>${quick.map(([id, name]) => sideLink(id, name, id === here, QUICK_ICON[id] || QUICK_ICON[id.split('/')[0]]))}</div>`.s : '');
	}
	$('.sd').classList.remove('open');
	sideTitle();
}

// where one is: area › page
function sideTitle() {
	const el = $('.sd-title');
	if (!el) return;
	const user = isUser(), tab = user ? userTabs().find((t) => t[0] === S.utab) : TABS.find((t) => t[0] === S.route.tab);
	const sub = !user && SD_SUBS[S.route.tab]?.find((x) => x[0] === S.route.sub);
	el.innerHTML = html`<b>${tab ? tab[1] : ''}</b>${sub ? html`<i aria-hidden="true">›</i><span>${sub[1]}</span>` : ''}`.s;
}

/* --- top bar and the foot of the sidebar --- */

function sideHeader() {
	const user = isUser(), i = S.info || {}, r = i.release || {}, m = S.me || {}, ip = i.network?.eth0?.ipv4?.address;
	const now = user ? new Date() : boxNow(), upd = !user && S.check?.update_available ? S.check.latest : null;
	const nu = user ? [] : (S.notes?.items || []).filter((x) => !x.read && !x.resolved && !(upd && x.source === 'update'));
	$('#sd-top').innerHTML = html`<a class="sd-logo" href="#/${user ? 'me' : 'overview'}">${brand()}<img class="sd-mark" src="favicon.png" alt="" style="filter:${logoFilter()}"></a>
		<div class="sd-host"><b data-i18n-skip>${user ? m.host || '' : i.hostname || '…'}</b>${user ? '' : html`<span data-i18n-skip>${(i.model || '').replace(/ NAS$/, '')}</span>`}</div>`.s;
	$('#hd').innerHTML = html`
		<button class="ib sd-burger" type="button" data-act="side-menu" aria-label="Show or hide the menu" title="Show or hide the menu">${svg(I.side)}</button>
		<div class="sd-title"></div>
		<div class="side"><div class="row">
			${nu.length ? html`<a class="chip ${nu.some((x) => x.level === 'error') ? 'err' : 'warn'}" href="#/system/notifications"><i></i>${nu.length === 1 ? '1 MESSAGE' : nu.length + ' MESSAGES'}</a>` : ''}
			${upd ? html`<a class="chip warn" href="#/system/firmware"><i></i>UPDATE ${upd.replace(/^v/, '')} <small>available</small></a>` : ''}
			${chipsHtml()}
			<button class="chip more" type="button" data-act="chips-more" hidden></button>
			${user ? '' : S.offline ? html`<span class="chip warn keep"><i></i>OFFLINE</span>` : html`<span class="chip keep sd-on"><i></i>ONLINE</span>`}
			<span class="who" title="Signed in">${svg(I.user)}<b data-i18n-skip>${user ? m.fullname || m.name : S.user}</b></span>
			<span class="sd-when" title="Time of the box"><span class="clock">${now ? now.toLocaleTimeString(LOC, { hour: '2-digit', minute: '2-digit' }) : '–'}</span><small>${now ? now.toLocaleDateString(LOC, { weekday: 'short', day: 'numeric', month: 'short' }) : ''}</small></span>
			${viewButtons()}
			<button class="ib" type="button" data-act="theme" aria-label="Toggle light/dark" title="Toggle light/dark">${svg(I.moon)}</button>
			<button class="ib" type="button" data-act="logout" aria-label="Log out" title="Log out">${svg(I.power)}</button>
		</div></div>`.s;
	$('#ft').innerHTML = html`<div class="sd-ver"><b>ShareOS</b> <span data-i18n-skip>${r.version || ''}</span></div>
		${user ? '' : html`<dl><dt>Address</dt><dd>${ip || '–'}</dd><dt>Uptime</dt><dd>${fmtUptime(i.uptime)}</dd><dt>Load</dt><dd>${(i.load || []).map((x) => x.toFixed(2)).join(' ')}</dd><dt>Kernel</dt><dd>${i.kernel || ''}</dd></dl>`}
		<a href="https://github.com/UniqueDroid/ShareOS" target="_blank" rel="noopener">GitHub</a> <span>· GPLv2</span>`.s;
	sideTitle();
	fitChips();
}

Object.assign(ACTIONS, {
	// wide: only the icons or all of it (this browser remembers); narrow: in and out
	'side-menu'() {
		const sd = $('.sd');
		if (matchMedia('(max-width:900px)').matches) { sd.classList.toggle('open'); return; }
		store.set('side.slim', sd.classList.toggle('slim') ? '1' : '0');
		fitChips();
	}
});
document.addEventListener('keydown', (e) => { if (e.key === 'Escape') $('.sd.open')?.classList.remove('open'); });

/* ---------- DNS filter (module "dnsfilter", AdGuard Home) ------------------------ */

// The box asks AdGuard Home in the background and hands on what it knows: an
// older state (fresh: false) is shown and asked for again.
async function loadDnsfilter() {
	clearTimeout(S.dfTimer);
	try {
		const d = await rpc('shareos.dnsfilter', 'status');
		if (!d.loading || !S.df) S.df = d;
		const starting = !d.start_error && (d.starting || (d.enabled && !d.running && S.dfStarting));
		if (!starting && !d.loading) S.dfStarting = false;
		if (!d.fresh) S.dfTimer = setTimeout(loadDnsfilter, 2000);
		else if (starting) S.dfTimer = setTimeout(loadDnsfilter, 4000);
		// a timed pause: show the time that is left, and the end when it comes
		else if (d.pause_left > 0) S.dfTimer = setTimeout(loadDnsfilter, Math.min(d.pause_left + 1, 10) * 1000);
	} catch (e) { if (e.code !== 'auth') toast('DNS filter: ' + e.message, true); }
	if (S.route.tab === 'dnsfilter' && !S.dfBusy && !document.activeElement?.matches('input,select,textarea')) renderMain();
}

// a change: the box does it in the background; waits for its result (an error
// is thrown), then the new state is there as well
async function dfDo(method, args) {
	const { job } = await rpc('shareos.dnsfilter', method, args);
	// what was typed stays on the page until the result is there
	S.dfBusy = true; dfBusy();
	try {
		for (let i = 0; i < 300; i++) {
			await new Promise((ok) => setTimeout(ok, i < 5 ? 500 : 2000));
			const d = await rpc('shareos.dnsfilter', 'status', { job });
			if (!d.job) continue;
			if (d.job.error) throw new RpcError(boxText(d.job), 'app', d.job.error_kind);
			S.df = d;
			return;
		}
		throw new RpcError('AdGuard Home does not answer.', 'app');
	} finally { S.dfBusy = false; dfBusy(); }
}
function dfBusy() {
	const t = $('#df-busy');
	if (!t) return;      // another page is open
	t.hidden = !S.dfBusy;
	document.querySelectorAll('.dfv .btn, .dfv .df-en').forEach((x) => { x.disabled = S.dfBusy; });
}

function dnsfilterView() {
	const d = S.df;
	if (!d || d.loading) return html`<div class="panel"><div class="empty"><div class="spin" style="margin:0"></div><span>Loading …</span></div></div>`;
	const host = location.hostname, num = (n) => (n ?? 0).toLocaleString(LOC);
	const starting = !d.ready && !d.start_error && (d.starting || S.dfStarting);
	const state = d.ready ? html`<span class="tag ok ml">running</span>` : starting ? html`<span class="tag warn ml">starting …</span>`
		: d.start_error ? html`<span class="tag err ml">Error</span>` : html`<span class="tag ml">off</span>`;
	// how long the pause still runs, in s, min, or h and min
	const left = (t) => t < 90 ? t + ' s' : t < 5400 ? Math.round(t / 60) + ' min' : Math.floor(t / 3600) + ' h ' + Math.round(t % 3600 / 60) + ' min';
	const paused = d.ready && d.protection === false;
	return html`<div class="dfv">
	<section class="sec">
		<h2 class="gh">DNS FILTER <span>AdGuard Home${d.version ? ' ' + d.version : ''}</span></h2>
		${!d.drive ? html`<div class="panel" style="margin-bottom:12px"><div class="empty">${svg(I.warn)}<span>The DNS filter needs the apps drive (Storage → Drives).</span></div></div>` : ''}
		<div class="g2">
			<div class="panel">
				<div class="ph"><span class="pt">STATUS</span>${state}${paused ? html`<span class="tag warn">filtering paused</span>` : ''}<span class="tag warn" id="df-busy" hidden>applying the change …</span></div>
				${d.ready ? html`<div class="tiles dft" style="margin:0">
					<div class="tile"><div class="k">QUERIES</div><div class="v">${num(d.queries)}</div></div>
					<div class="tile"><div class="k">BLOCKED</div><div class="v">${num(d.blocked)}</div></div>
					<div class="tile"><div class="k">RULES</div><div class="v">${num(d.rules)}</div></div>
					<div class="tile"><div class="k">RAM</div><div class="v">${d.rss_mb != null ? Math.round(d.rss_mb) + ' MB' : '–'}</div></div></div>
					<p class="note"><span>Estimated need with these lists:</span> ~${d.estimate_mb} MB</p>
					${d.warn ? html`<p class="note" style="color:var(--amber)">Many rules: large lists cost a lot of memory. Better stay with the default list.</p>` : ''}
					<div class="dfpause">
						${paused ? html`<span class="mut">${d.pause_left > 0 ? `Paused – filtering again in ${left(d.pause_left)}` : 'Filtering is off until you switch it on again.'}</span>
							<button class="btn sm" type="button" data-act="df-resume">Filter again now</button>`
						: html`<span class="k">PAUSE FILTERING</span>
							${[[30, '30 seconds'], [60, '1 minute'], [600, '10 minutes'], [3600, '1 hour'], [-1, 'Until tomorrow']].map(([n, t]) => html`<button class="btn sm ghost" type="button" data-act="df-pause" data-s="${n}">${t}</button>`)}`}
					</div>`
				: starting ? html`<div class="empty" style="padding:8px 0"><div class="spin" style="margin:0"></div><span>${d.small_ram ? 'AdGuard Home is starting and loading the block lists.' : 'AdGuard Home is starting and loading the block lists – this takes about a minute.'}</span></div>`
				: d.start_error ? html`<p class="mut" style="margin:0;font-size:13px"><span>Start failed:</span> <code data-i18n-skip>${d.start_error}</code></p>`
				: html`<p class="mut" style="margin:0;font-size:13px">Switch it on below.</p>`}
				${d.small_ram && !d.ready ? html`<p class="note" style="color:var(--amber)">${d.swap_mb > 0
					? 'This box has little memory. Starting the DNS filter can take several minutes, and the box is slow meanwhile.'
					: 'This box has little memory and no swap space. The DNS filter may not start here, and the box becomes very slow.'}</p>` : ''}
			</div>
			<div class="panel">
				<div class="ph"><span class="pt">HOW TO USE IT</span></div>
				<ol class="plan" style="padding-left:20px">
					<li><span>Enter the address of the box as DNS server in the router – or only on single devices:</span> <code>${S.info?.network?.eth0?.ipv4?.address || host}</code></li>
					<li>Do not enter a second DNS server, otherwise devices ask past the box. While the box is off or restarting, the devices have no DNS.</li>
					<li>Fine settings, query log and statistics in the interface of AdGuard Home.</li>
				</ol>
				<div class="acts">${d.ready ? html`<a class="btn" href="${d.https ? `https://${host}:${d.https_port}/` : `http://${host}:${d.web_port}/`}" target="_blank" rel="noopener">Open AdGuard Home ↗</a>` : ''}
					<button class="btn" type="button" data-act="df-pass">Show login</button></div>
				${S.dfPass ? html`<dl class="kv" style="margin-top:12px"><dt>User</dt><dd><code>${S.dfPass.user}</code></dd><dt>Password</dt><dd><code>${S.dfPass.password}</code></dd></dl>` : ''}
				${d.ready ? html`<p class="note">${d.https_forced ? 'Encrypted (HTTPS) with the box\'s certificate; HTTP requests are redirected.'
					: d.https ? html`<span>Encrypted (HTTPS) with the box's self-signed certificate – the browser warns as with the interface. HTTP is only redirected once the box has a trusted certificate (own CA or Let's Encrypt under</span> <a href="#/system/network">System → Network</a>).`
					: 'Without a certificate of the box only unencrypted (HTTP).'}</p>` : ''}
			</div>
		</div>
	</section>
	<section class="sec"><div class="g2">
		<form class="panel" id="f-df">
			<div class="ph"><span class="pt">SETTINGS</span></div>
			<label class="chk"><input type="checkbox" name="enabled"${d.enabled ? raw(' checked') : ''}>Switch on the DNS filter (also starts after a restart)</label>
			${d.ready ? html`<label class="chk" style="margin-top:8px;display:flex"><input type="checkbox" name="protection"${!paused || d.pause_left > 0 ? raw(' checked') : ''}>Filtering on (off = only forward)</label>` : ''}
			<div class="fields" style="margin-top:12px">
				<label class="f"><span>PORT OF THE ADGUARD INTERFACE</span><input name="web_port" type="number" min="1024" max="65535" value="${d.web_port}"></label>
				<label class="f"><span>HTTPS PORT OF THE ADGUARD INTERFACE</span><input name="https_port" type="number" min="1024" max="65535" value="${d.https_port || d.web_port + 1}"></label>
			</div>
			<div class="acts" style="margin-top:12px"><button class="btn primary" type="submit"${starting ? raw(' disabled') : ''}>Save</button>
				${starting ? html`<span class="mut" style="font-size:12px">You can save again once it is running.</span>` : ''}</div>
		</form>
		${d.ready ? html`<div class="panel">
			<div class="ph"><span class="pt">NAME RESOLUTION</span></div>
			<div class="fields" style="grid-template-columns:1fr">
				<label class="f"><span>UPSTREAM SERVERS (ONE PER LINE)</span><textarea name="upstream" form="f-df" rows="3">${(d.upstream || []).join('\n')}</textarea></label>
			</div>
			${d.local?.names?.length ? html`<dl class="kv" style="margin-top:12px"><dt>Local names</dt><dd><code>${d.local.names.join(', ')}</code> → <code>${d.local.ip}</code></dd>
				${(d.local.domains || []).map((x) => html`<dt>Local domain</dt><dd><code>${x}</code> → <span>DNS server of the network</span></dd>`)}</dl>` : ''}
			<div class="acts" style="margin-top:12px"><button class="btn" type="submit" form="f-df">Save</button></div>
		</div>` : ''}
	</div></section>
	${d.ready ? html`<section class="sec">
		<h2 class="gh">LOCAL ENTRIES <span>${d.rewrites.length}</span></h2>
		${d.rewrites.length ? html`<div class="tw" style="margin-bottom:12px"><table class="t" style="min-width:480px"><thead><tr><th>NAME</th><th>ADDRESS</th><th></th></tr></thead>
			<tbody>${d.rewrites.map((w) => html`<tr><td><code>${w.domain}</code></td><td><code>${w.answer}</code></td>
				<td><button class="btn sm ghost" type="button" data-act="df-rwdel" data-domain="${w.domain}" data-answer="${w.answer}">Remove</button></td></tr>`)}</tbody></table></div>` : ''}
		<form class="panel" id="f-dfrw">
			<div class="fields dfrow"><label class="f"><span>NAME</span><input name="domain" maxlength="253" placeholder="printer.${d.local?.domains?.[0] || 'home.lan'}" autocapitalize="off" spellcheck="false"></label>
				<label class="f"><span>IP ADDRESS</span><input name="answer" maxlength="253" placeholder="192.168.1.50" autocapitalize="off" spellcheck="false"></label>
				<div class="acts"><button class="btn" type="submit">Add entry</button></div></div>
			<p class="note"><span>For devices with a fixed IP address that the router does not know.</span> <code>*.name</code> <span>applies to all names below it. ShareOS sets the box's own names itself.</span></p>
		</form>
	</section>
	<section class="sec">
		<h2 class="gh">BLOCK LISTS <span>${d.filters.length}</span></h2>
		<div class="tw" style="margin-bottom:12px"><table class="t" style="min-width:640px"><thead><tr><th>LIST</th><th>RULES</th><th>ACTIVE</th><th></th></tr></thead>
			<tbody>${d.filters.map((f) => html`<tr><td><b>${f.name}</b><div class="mut" style="font-size:12px;word-break:break-all">${f.url}</div></td>
				<td>${num(f.rules)}</td>
				<td><input type="checkbox" class="df-en" data-url="${f.url}"${f.enabled ? raw(' checked') : ''}></td>
				<td><button class="btn sm ghost" type="button" data-act="df-del" data-url="${f.url}">Remove</button></td></tr>`)}</tbody></table></div>
		<form class="panel" id="f-dfadd">
			<div class="fields dfrow"><label class="f"><span>NAME</span><input name="name" maxlength="64"></label>
				<label class="f"><span>ADDRESS OF THE LIST</span><input name="url" inputmode="url" placeholder="https://…"></label>
				<div class="acts"><button class="btn" type="submit">Add list</button>
					<button class="btn" type="button" data-act="df-refresh">Update lists</button></div></div>
			<p class="note">Every rule costs memory (about 0.1 KB). From 300,000 rules on, ShareOS warns.</p>
		</form>
	</section>` : ''}</div>`;
}

/* --- after the page is drawn: listeners, loading --- */

Object.assign(VIEWS_AFTER, {
	dnsfilter() {
		if (!S.df) { loadDnsfilter(); return; }
		dfBusy();
		$('#f-df')?.addEventListener('submit', async (e) => {
			e.preventDefault();
			const f = e.target, args = { enabled: f.enabled.checked, web_port: +f.web_port.value, https_port: +f.https_port.value };
			// only when it was changed here: a timed pause shows as "on" and must not be made permanent by saving something else
			if (f.protection && f.protection.checked !== f.protection.defaultChecked) args.protection = f.protection.checked;
			if (f.upstream) args.upstream = f.upstream.value.split('\n').map((x) => x.trim()).filter(Boolean);
			const b = $('button[type=submit]', f); b.disabled = true;
			try {
				const was = S.df.running;
				await dfDo('set', args);
				// switched on: show "starting …" at once, the status follows
				if (args.enabled && !S.df.ready) { S.dfStarting = true; S.df = { ...S.df, start_error: null }; }
				toast(args.enabled && !was ? 'DNS filter is starting …' : 'Saved.');
				document.activeElement?.blur();
				renderMain(); loadDnsfilter();
			} catch (err) { b.disabled = false; toast('DNS filter: ' + err.message, true); }
		});
		$('#f-dfadd')?.addEventListener('submit', async (e) => {
			e.preventDefault();
			const f = e.target;
			try { await dfDo('filter_add', { name: f.name.value.trim(), url: f.url.value.trim() }); toast('List added.'); loadDnsfilter(); }
			catch (err) { toast('List: ' + err.message, true); }
		});
		$('#f-dfrw')?.addEventListener('submit', async (e) => {
			e.preventDefault();
			const f = e.target;
			try { await dfDo('rewrite_add', { domain: f.domain.value.trim(), answer: f.answer.value.trim() }); f.reset(); toast('Entry added.'); loadDnsfilter(); }
			catch (err) { toast('Entry: ' + err.message, true); }
		});
		document.querySelectorAll('.df-en').forEach((c) => c.addEventListener('change', async () => {
			try { await dfDo('filter_enable', { url: c.dataset.url, enabled: c.checked }); loadDnsfilter(); }
			catch (err) { toast('List: ' + err.message, true); }
		}));
	}
});

/* --- clicks (data-act) --- */

Object.assign(ACTIONS, {
	async 'df-pass'() { try { S.dfPass = S.dfPass ? null : await rpc('shareos.dnsfilter', 'password'); renderMain(); } catch (e) { toast(e.message, true); } },
	// pause the filtering for a while (seconds; -1 = until tomorrow), as AdGuard Home offers it on its overview
	async 'df-pause'(el) {
		try { await dfDo('set', { pause: +el.dataset.s }); toast('Filtering paused.'); loadDnsfilter(); }
		catch (e) { toast('DNS filter: ' + e.message, true); }
	},
	async 'df-resume'() {
		try { await dfDo('set', { protection: true }); toast('Filtering is on again.'); loadDnsfilter(); }
		catch (e) { toast('DNS filter: ' + e.message, true); }
	},
	async 'df-refresh'() { try { await dfDo('refresh'); toast('Lists updated.'); loadDnsfilter(); } catch (e) { toast(e.message, true); } },
	async 'df-rwdel'(el) {
		if (!await confirmDlg('Remove entry?', el.dataset.domain + ' → ' + el.dataset.answer, 'Remove', true)) return;
		try { await dfDo('rewrite_remove', { domain: el.dataset.domain, answer: el.dataset.answer }); toast('Entry removed.'); loadDnsfilter(); } catch (e) { toast(e.message, true); }
	},
	async 'df-del'(el) {
		if (!await confirmDlg('Remove list?', el.dataset.url, 'Remove', true)) return;
		try { await dfDo('filter_remove', { url: el.dataset.url }); toast('List removed.'); loadDnsfilter(); } catch (e) { toast(e.message, true); }
	}
});

/* ---------- FTP server (Services -> FTP server, vsftpd) --------------------------- */

async function loadFtp() {
	clearTimeout(S.ftpTimer);
	try { S.ftp = await rpc('shareos.ftp', 'status'); } catch (e) { toast('FTP server: ' + e.message, true); }
	if (S.route.tab === 'services' && S.route.sub === 'ftp') {
		if (!document.activeElement?.matches('input,select')) renderMain();
		if (S.ftp?.running) S.ftpTimer = setTimeout(loadFtp, 15000);
	}
}

function ftpView() {
	const d = S.ftp;
	if (!d) return html`<div class="panel"><div class="empty"><div class="spin" style="margin:0"></div><span>Loading FTP server …</span></div></div>`;
	if (!d.installed) return html`<section class="sec"><div class="panel"><div class="empty">${svg(I.info)}<div>
		<span>The FTP server is a system app: every user reaches the shares and the personal folder with an FTP program, with the same name and password as everywhere else.</span>
		<div class="acts" style="margin-top:12px"><a class="btn primary" href="#/apps/store">Install from the store (FTP server)</a></div></div></div></div></section>`;
	const host = location.hostname, port = d.port === 21 ? '' : ':' + d.port;
	return html`<section class="sec">
		<div class="g2">
			<div class="panel">
				<div class="ph"><span class="pt">FTP SERVER</span>${d.running ? html`<span class="tag ok ml">running</span>` : html`<span class="tag ml">off</span>`}${d.running && d.secure ? html` <span class="tag">only encrypted</span>` : ''}</div>
				${d.running ? html`<p class="note" style="margin-top:0"><span>Address for FTP programs:</span> <code>ftp://${host}${port}/</code></p>
					${d.sessions.length ? html`<div class="pt" style="margin:12px 0 6px">CONNECTED</div><div style="display:grid;gap:4px;font-size:13px">${d.sessions.map((c) => html`<div data-i18n-skip><b>${c.user}</b> <span class="mut">· ${c.ip}</span></div>`)}</div>`
					: html`<p class="mut" style="margin:0;font-size:13px">Nobody is connected.</p>`}`
				: html`<p class="mut" style="margin:0;font-size:13px">The FTP server is switched off.</p>`}
			</div>
			<div class="panel">
				<div class="ph"><span class="pt">NOTES</span></div>
				<p class="mut" style="margin:0;font-size:13px;line-height:1.6"><span>Every user signs in with the name and password of the account and sees the shares switched on for FTP (<a href="#/shares/shares">Shares</a>), with the same rights as over SMB, and the personal folder as “home”. root cannot sign in over FTP.</span> <span>Connections are accepted from the local network and from VPNs (WireGuard, OpenVPN, Tailscale) only, not from the internet.</span> <span>Without encryption FTP sends the password and the files readable for everyone in the network: choose “FTP over TLS (explicit)” in the FTP program, or allow nothing else here.</span></p>
			</div>
		</div>
	</section>
	<section class="sec"><form class="panel" id="f-ftp" style="max-width:820px">
		<div class="ph"><span class="pt">SETTINGS</span></div>
		<label class="chk"><input type="checkbox" name="enabled"${d.enabled ? raw(' checked') : ''}>FTP server switched on (also starts after a restart)</label>
		<label class="chk" style="margin-top:8px"><input type="checkbox" name="secure"${d.secure ? raw(' checked') : ''}${d.tls ? '' : raw(' disabled')}>Only encrypted connections (FTP over TLS)</label>
		${d.tls ? '' : html`<p class="note">The web interface has no certificate yet, so FTP cannot be encrypted.</p>`}
		<div class="fields" style="margin-top:12px"><label class="f"><span>PORT</span><input name="port" type="number" min="1" max="65535" value="${d.port}" style="max-width:140px"></label></div>
		<p class="note"><span>Passive mode uses the ports</span> <span data-i18n-skip>${d.pasv}</span>.</p>
		<div class="acts" style="margin-top:12px"><button class="btn primary" type="submit">Save</button></div>
	</form></section>`;
}

function ftpAfter() {
	if (!S.ftp) { loadFtp(); return; }
	$('#f-ftp')?.addEventListener('submit', async (e) => {
		e.preventDefault();
		const f = e.target, port = +f.port.value;
		if (!Number.isInteger(port) || port < 1 || port > 65535) { toast('Enter a port between 1 and 65535.', true); return; }
		const b = $('button[type=submit]', f); b.disabled = true;
		try { S.ftp = await rpc('shareos.ftp', 'set', { enabled: f.enabled.checked, port, secure: f.secure.checked }); toast('FTP server saved.'); }
		catch (err) { toast('FTP server: ' + err.message, true); }
		loadFtp();
	});
}

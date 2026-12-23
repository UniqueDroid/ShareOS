/* ---------- MQTT broker (Services -> MQTT, Mosquitto) --------------------------- */

async function loadMqtt() {
	clearTimeout(S.mqttTimer); S.mqttTimer = null;
	try {
		S.mqtt = await rpc('shareos.mqtt', 'status');
		S.sensors = S.mqtt.installed ? await rpc('shareos.mqtt', 'sensors') : null;
	} catch (e) { toast('MQTT: ' + e.message, true); }
	if (S.route.tab !== 'services' || S.route.sub !== 'mqtt') return;
	// not while somebody types or marks the password
	if (!document.activeElement?.matches('input,select,textarea')) renderMain();
	S.mqttTimer = setTimeout(loadMqtt, 15000);
}
function mqttShow() {
	document.activeElement?.blur();
	renderMain();
}

// what goes into the file of an ESPHome device; quoted like JSON, which YAML reads
function mqttYaml(n, port) {
	return ['mqtt:', '  broker: ' + location.hostname, ...(port === 1883 ? [] : ['  port: ' + port]), '  username: ' + n.name,
		'  password: ' + JSON.stringify(n.password), '  topic_prefix: sensors/' + n.name, '  discovery: false', '  log_topic: null'].join('\n');
}

// the password just made or set: shown until the page is left
function mqttNewView(n, d) {
	const full = d.devices.find((x) => x.name === n.name)?.full;
	return html`<section class="sec"><div class="panel" id="mqtt-new" style="max-width:820px">
		<div class="ph"><span class="pt">ACCESS DATA</span><span class="tag ok ml" data-i18n-skip>${n.name}</span></div>
		<p class="note" style="margin-top:0">The password is shown only now. The box keeps just a check value of it.</p>
		<dl class="kv"><dt>Server</dt><dd data-i18n-skip>${location.hostname}</dd><dt>Port</dt><dd data-i18n-skip>${d.port}</dd><dt>User name</dt><dd data-i18n-skip>${n.name}</dd><dt>Password</dt><dd><code id="mqtt-pass" data-i18n-skip>${n.password}</code></dd>
			${full ? '' : html`<dt>Topics</dt><dd data-i18n-skip><code>sensors/${n.name}/…</code></dd>`}</dl>
		${full ? '' : html`<div class="pt" style="margin:16px 0 6px">FOR ESPHOME</div>
			<textarea id="mqtt-yaml" class="logbox" readonly rows="${d.port === 1883 ? 7 : 8}" spellcheck="false" style="width:100%;resize:vertical;color:var(--text)" data-i18n-skip>${mqttYaml(n, d.port)}</textarea>
			<p class="note">Goes into the file of the device in place of a block “api:”. Every sensor in it then sends its values by itself.</p>`}
		<div class="acts" style="margin-top:12px">${full ? '' : html`<button class="btn primary" type="button" data-act="mqtt-copy">Copy</button>`}<button class="btn" type="button" data-act="mqtt-done">Done</button></div>
	</div></section>`;
}

function mqttView() {
	const d = S.mqtt;
	if (!d) return html`<div class="panel"><div class="empty"><div class="spin" style="margin:0"></div><span>Loading MQTT …</span></div></div>`;
	if (!d.installed) return html`<section class="sec"><div class="panel"><div class="empty">${svg(I.info)}<div>
		<span>The MQTT broker is a system app: sensors and smart home devices in the home network, for example an ESP32 with ESPHome, send their values to the box, and programs such as Home Assistant read them there.</span>
		<div class="acts" style="margin-top:12px"><a class="btn primary" href="#/apps/store">Install from the store (Mosquitto)</a></div></div></div></div></section>`;
	return html`${S.mqttNew ? mqttNewView(S.mqttNew, d) : ''}
	<section class="sec"><form class="panel" id="f-mqtt" style="max-width:820px">
		<div class="ph"><span class="pt">MQTT BROKER</span>${d.running ? html`<span class="tag ok ml">running</span>` : html`<span class="tag ml">off</span>`}</div>
		<label class="chk"><input type="checkbox" name="enabled"${d.enabled ? raw(' checked') : ''}>MQTT broker switched on (also starts after a restart)</label>
		<div class="fields" style="margin-top:12px"><label class="f"><span>PORT</span><input name="port" type="number" min="1024" max="65535" value="${d.port}" style="max-width:140px"></label></div>
		<label class="chk" style="margin-top:12px"><input type="checkbox" name="history"${d.history ? raw(' checked') : ''}>Keep the values of the sensors</label>
		<p class="note"><span>For the home network: MQTT is not encrypted, so do not open this port in the router.</span> <span>Messages stay in memory and do not wake up sleeping drives.</span></p>
		<div class="acts" style="margin-top:12px"><button class="btn primary" type="submit">Save</button></div>
	</form></section>
	<section class="sec"><div class="panel">
		<div class="ph"><span class="pt">DEVICES</span></div>
		${d.devices.length ? html`<div class="tw"><table class="t"><thead><tr><th>NAME</th><th>MAY</th><th>CONNECTION</th><th></th></tr></thead><tbody>${d.devices.map((x) => html`<tr>
			<td data-i18n-skip><b>${x.name}</b></td>
			<td>${x.full ? html`<span>read and send everything</span>` : html`<span>only its own values:</span> <code data-i18n-skip>sensors/${x.name}/…</code>`}</td>
			<td>${x.connected ? html`<span class="tag ok">connected</span> <span class="mut" data-i18n-skip>${x.connected.ip}</span>` : !x.password ? html`<span class="tag err">no password</span>` : html`<span class="mut">not connected</span>`}</td>
			<td style="text-align:right;white-space:nowrap"><button class="btn sm" type="button" data-act="mqtt-pass" data-name="${x.name}">New password</button> <button class="btn sm danger" type="button" data-act="mqtt-del" data-name="${x.name}">Remove</button></td></tr>`)}</tbody></table></div>`
		: html`<p class="mut" style="margin:0;font-size:13px">No device yet. Nobody can sign in without one.</p>`}
		${d.refused.length ? html`<div class="pt" style="margin:16px 0 6px">REFUSED</div><p class="note" style="margin-top:0">Wrong name or password:</p><div style="display:grid;gap:4px;font-size:13px">${d.refused.map((x) => html`<div data-i18n-skip><b>${x.ip}</b> <span class="mut">· ${fmtTime(x.time)} · ${x.count}×</span></div>`)}</div>` : ''}
		<form id="f-mqttadd" style="margin-top:18px">
			<div class="pt" style="margin-bottom:8px">ADD DEVICE</div>
			<div class="fields">
				<label class="f"><span>NAME</span><input name="name" required maxlength="32" pattern="[a-z][a-z0-9_\\-]*" placeholder="living-room" autocomplete="off" autocapitalize="none" spellcheck="false"></label>
				<label class="f"><span>KIND</span><select name="full"><option value="0">Sensor: own values only</option><option value="1">Program: everything</option></select></label>
				<label class="f"><span>PASSWORD</span><input name="password" minlength="8" maxlength="64" placeholder="empty: the box makes one" autocomplete="off" autocapitalize="none" spellcheck="false"></label>
			</div>
			<p class="note">Name: small letters a–z, digits, - and _. Home Assistant, Zigbee2MQTT, Tasmota and Shelly need “everything”: they use topics of their own.</p>
			<div class="acts" style="margin-top:12px"><button class="btn primary" type="submit">Add</button></div>
		</form>
	</div></section>${S.sensors ? sensorsView(S.sensors) : ''}`;
}

// the history of the values (shareos-sensors); the graphs are the work of an app
function sensorsView(h) {
	if (!h.enabled && !h.series.length) return '';
	return html`<section class="sec"><div class="panel" id="mqtt-sensors">
		<div class="ph"><span class="pt">VALUES</span></div>
		${h.series.length ? html`<div class="tw"><table class="t"><thead><tr><th>DEVICE</th><th>VALUE</th><th>LAST</th><th>TIME</th><th></th></tr></thead><tbody>${h.series.map((x) => html`<tr>
			<td data-i18n-skip><b>${x.device}</b></td><td data-i18n-skip>${x.name}</td><td data-i18n-skip>${x.value}</td><td class="mut" data-i18n-skip>${fmtTime(x.time)}</td>
			<td style="text-align:right"><button class="btn sm danger" type="button" data-act="sensor-del" data-id="${x.id}" data-name="${x.device} · ${x.name}">Delete</button></td></tr>`)}</tbody></table></div>`
		: html`<p class="mut" style="margin:0;font-size:13px">No values yet. Everything a device sends below sensors/ as a number appears here.</p>`}
		<p class="note">${h.drive ? html`<span>Kept: single values for 31 days, hours for two years, days for good.</span> <span>They are written to the apps drive while it is in use anyway, at least once a day; a power cut can cost the values since then.</span>`
			: html`<span>Without an apps drive the box keeps only the last 26 hours, and a restart clears them.</span>`}</p>
	</div></section>`;
}

function mqttAfter() {
	if (!S.mqtt) { loadMqtt(); return; }
	if (!S.mqttTimer) S.mqttTimer = setTimeout(loadMqtt, 1000);
	$('#f-mqtt')?.addEventListener('submit', async (e) => {
		e.preventDefault();
		const f = e.target, b = $('button[type=submit]', f); b.disabled = true;
		try { S.mqtt = await rpc('shareos.mqtt', 'set', { enabled: f.enabled.checked, port: +f.port.value, history: f.history.checked }); toast('MQTT broker saved.'); }
		catch (err) { toast('MQTT: ' + err.message, true); document.activeElement?.blur(); loadMqtt(); return; }
		mqttShow();
		loadMqtt();   // the values, if the history was switched
	});
	$('#f-mqttadd')?.addEventListener('submit', async (e) => {
		e.preventDefault();
		const f = e.target, b = $('button[type=submit]', f); b.disabled = true;
		try { mqttTake(await rpc('shareos.mqtt', 'add', { name: f.name.value, full: f.full.value === '1', password: f.password.value })); }
		catch (err) { toast('MQTT: ' + err.message, true); b.disabled = false; return; }
		f.reset();
		mqttShow();
		$('#mqtt-new')?.scrollIntoView({ block: 'center' });
	});
}
function mqttTake(r) {
	S.mqttNew = { name: r.name, password: r.password };
	delete r.password;
	S.mqtt = r;
}

/* --- clicks (data-act) --- */

Object.assign(ACTIONS, {
	'mqtt-copy'() { return copyText($('#mqtt-yaml').value, '#mqtt-yaml'); },
	'mqtt-done'() { S.mqttNew = null; mqttShow(); },
	async 'mqtt-pass'(el) {
		if (!await confirmDlg(`New password for “${el.dataset.name}”?`, 'The old one stops working at once; the device has to get the new one.', 'New password')) return;
		try { mqttTake(await rpc('shareos.mqtt', 'password', { name: el.dataset.name, password: '' })); } catch (e) { toast('MQTT: ' + e.message, true); return; }
		mqttShow();
		$('#mqtt-new')?.scrollIntoView({ block: 'center' });
	},
	async 'mqtt-del'(el) {
		if (!await confirmDlg(`Remove “${el.dataset.name}”?`, 'The device can no longer sign in; an open connection ends.', 'Remove', true)) return;
		try { S.mqtt = await rpc('shareos.mqtt', 'remove', { name: el.dataset.name }); if (S.mqttNew?.name === el.dataset.name) S.mqttNew = null; } catch (e) { toast('MQTT: ' + e.message, true); }
		mqttShow();
	},
	async 'sensor-del'(el) {
		if (!await confirmDlg(`Delete “${el.dataset.name}”?`, 'All kept values of it are deleted. If the device goes on sending it, it starts anew.', 'Delete', true)) return;
		try { await rpc('shareos.mqtt', 'forget', { id: +el.dataset.id }); } catch (e) { toast('MQTT: ' + e.message, true); }
		document.activeElement?.blur();
		return loadMqtt();
	}
});

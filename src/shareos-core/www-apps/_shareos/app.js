/*
 * ShareOS app SDK – served by the apps web server, works offline.
 *   <link rel="stylesheet" href="/_shareos/theme.css">
 *   <script src="/_shareos/app.js"></script>
 *
 * ShareOS.app                 id of this app (first part of the path)
 * ShareOS.theme               { theme: 'dark'|'light', accent, style: 'classic'|'glass' }
 *                             – applied to <html> (data-theme, data-accent, data-style)
 * ShareOS.onTheme(fn)         called when the user changes the look
 * ShareOS.file                the file the app was opened with, or null:
 *   .name, .mode ('view'|'edit')   (after await ShareOS.file.info())
 *   await .text() / .blob()        content
 *   await .save(textOrBlob)        write back (mode 'edit' only)
 *   .url                           address of the content (byte ranges work,
 *                                  e.g. <audio>/<video src> for seeking)
 * ShareOS.menu(el, spec)      classic menu bar (File | Edit | View …):
 *   spec = [{ label: 'Datei', items: [{ label: 'Speichern', kbd: 'Ctrl+S',
 *            action: fn, disabled: bool, checked: bool }, '-', …] }, …]
 * ShareOS.openApp(id, {width, height})
 *                             open another app of the box in its own window
 *                             (the same window ShareOS uses for it), with the
 *                             look, language and account of this one; an app
 *                             with "files" passes the user's folders on to it
 *                             (if it asks for no more permissions than this
 *                             one has; ShareOS 0.2.0-beta.13+)
 * ShareOS.on(type, fn) / ShareOS.emit(type, data)
 *                             messages between the apps (BroadcastChannel
 *                             'shareos'; every app hears them – no secrets)
 * ShareOS.lang                language of the ShareOS interface ('de', 'en', 'pt' …;
 *                             '' when opened without ShareOS) – for apps with
 *                             their own translations (0.2.0-beta.6+)
 * ShareOS.user                the account the app was opened by ('guest' when
 *                             opened without ShareOS)
 * ShareOS.appInfo()           promise of what the app's app.json says: {id, name,
 *                             version, publisher} – the version in one place
 *                             only (0.3.0-beta.14+). And without a line of
 *                             script: an element with the attribute
 *                             data-sos-version gets the version as its text
 *                             (what it holds before stays if app.json cannot
 *                             be read):  <span data-sos-version></span>
 * ShareOS.embedded            true when shown inside the ShareOS interface
 * ShareOS.fs                  folders of the user, for apps with the permission
 *                             "files" (null otherwise); all calls return promises:
 *   .roots()                       [{name, home, usb, ro, private, personal, share}] –
 *                                  users: personal folder ("home") and their
 *                                  shares, ro = read only; accounts without
 *                                  "Dateien": first the app's own folder "app"
 *                                  (home and private: true) on the apps drive,
 *                                  then (0.2.0-beta.11+) the personal folder
 *                                  ("home", personal: true) and the shares
 *                                  (ShareOS 0.2.0-beta.9+; before: fs was null)
 *   .list(root, path, hidden)      {entries: [{name, type, size, mtime}], free, size}
 *   .mkdir(root, path, name)   .rename(root, path, name, to)
 *   .copy(root, path, names, destRoot, dest, { onProgress })   .move(…same…)
 *   .remove(root, path, names)
 *   .upload(root, path, name, blob, { onProgress })
 *                                  a file from the computer into a folder, of any
 *                                  size (0.3.0-beta.14+; .save() of an opened file
 *                                  stops at 64 MB). onProgress as above; cancelled:
 *                                  { cancelled: true }, the part sent is removed
 *                                  onProgress (ShareOS 0.3.0-beta.14+, fs.progress
 *                                  is true there) is called about every 1.5 s
 *                                  while the box goes on in the background:
 *                                  { total, done } in bytes (null while the box
 *                                  is still counting) and cancel() to stop it –
 *                                  the promise then resolves to { cancelled: true },
 *                                  what was copied so far stays
 *   .open(root, path, name, {write, create})   a file like ShareOS.file
 *   .pick({ title, ext: ['.mp3', …], multiple, save, name, folder })
 *                                  file dialog of the box: resolves to
 *                                  [{ root, path, name }] (save: the chosen
 *                                  folder and file name; folder: [{ root,
 *                                  path }] of the chosen folder) or null
 * ShareOS.torrent             the account's own Transmission daemon, for apps
 *                             with the permissions "files" and "torrent"
 *                             (ShareOS 0.2.0-beta.4+):
 *   .rpc(method, args)             Transmission RPC, resolves to its "arguments";
 *                                  folders as "<root>/<path>" (ShareOS.fs roots);
 *                                  session-set "watch-dir" + "watch-dir-enabled":
 *                                  a folder the daemon watches for .torrent files
 *                                  (0.2.0-beta.20+; kept by the box, restarts the
 *                                  daemon; session-get also gives
 *                                  "watch-dir-autobrr": true when autobrr uses it);
 *                                  remote access for Transmission programs
 *                                  (0.3.0-beta.6+): "shareos-remote-get" ->
 *                                  { on, box_enabled, user, host, port, https,
 *                                  https_port, path }, "shareos-remote-set"
 *                                  { on, regen } -> the same, plus "password"
 *                                  when the box made a new one (shown once)
 * ShareOS.syncthing           the account's own Syncthing (system app
 *                             "syncthing"), for apps with the permissions
 *                             "files" and "syncthing" (ShareOS 0.2.0-beta.20+):
 *   .api(method, path, query, body)  Syncthing's REST API (the parts a remote
 *                                  control needs: devices, folders, pending
 *                                  requests, status), resolves to its answer;
 *                                  folder paths as "<root>/<path>" (ShareOS.fs
 *                                  roots); rejects with err.status (HTTP) and
 *                                  err.installed (false: system app missing)
 *   .qr(deviceId)                  the device ID as a QR code (data: URL)
 *   .restart()                     settings that need a restart
 * ShareOS.media               media jobs of the account on the box (ffmpeg system
 *                             app), for apps with the permissions "files" and
 *                             "media" (ShareOS 0.2.0-beta.5+):
 *   .probe(root, path, name)       {format, duration, size, streams: [{type, codec, …}]}
 *   .start({ input: {root, path, name}, output: {root, path, name},
 *            action: 'remux'|'audio', format, bitrate, stream, start, duration })
 *                                  {id, output}; runs in the background
 *   .jobs()   .cancel(id)   .remove(id)
 * ShareOS.vpn                 the box as an OpenVPN client, for apps with the
 *                             permissions "files" and "vpn" – admin accounts
 *                             only (ShareOS 0.2.0-beta.6+):
 *   .list()                        {profiles: [{name, remote, autostart, full,
 *                                  needs_auth, auth, removed}], status}
 *   .status()                      {installed, running, profile, state
 *                                  (CONNECTED …), ip, remote, since, bytes_in/out}
 *   .importProfile(name, text, {user, pass, full})   {removed: [options]}
 *   .set(name, {autostart, full, user, pass})   .remove(name)
 *   .connect(name)   .disconnect()   .log()  {log}
 *   .server.status()   .server.set({enabled, port, proto, net, host, lan})
 *   .server.addDevice(name) {profile}   .server.profile(name)   .server.removeDevice(name)
 *   .server.log()                  devices connecting to the box (own CA)
 *   .wg.status()                   WireGuard (system app "wireguard", ShareOS
 *                                  0.3.0-beta.20+): {installed, kernel, server:
 *                                  {enabled, running, port, net, host, lan,
 *                                  public_key, devices: [{name, ip, online,
 *                                  handshake, rx, tx, endpoint}]}, profiles:
 *                                  [{name, endpoint, autostart, full,
 *                                  full_possible, removed}], connection:
 *                                  {running, profile, connected, endpoint, rx, tx}}
 *   .wg.setServer({enabled, port, net, host, lan})   the box as an endpoint
 *   .wg.addDevice(name) {ip, config}   .wg.config(name)   .wg.removeDevice(name)
 *   .wg.importProfile(name, text, {full}) {removed, endpoint, full_possible}
 *   .wg.set(name, {autostart, full})   .wg.remove(name)
 *   .wg.connect(name)   .wg.disconnect()   the box connects to an endpoint
 * ShareOS.tailscale           remote access with Tailscale (system app
 *                             "tailscaled"), for apps with the permissions
 *                             "files" and "tailscale" – admin accounts only
 *                             (ShareOS 0.2.0-beta.7+):
 *   .status()                      {installed, running, state (NeedsLogin,
 *                                  Running, Stopped …), auth_url, self {name,
 *                                  dns, ips, key_expiry}, tailnet {name, suffix},
 *                                  peers [{name, dns, os, ips, online, last_seen,
 *                                  direct, rx, tx}], version}
 *   .up({authKey})                 connect; without a key the answer has
 *                                  auth_url (sign-in link, e.g. as QR code)
 *   .login()   .down()   .logout()   .log() {log}
 *   .ping(ip)                      {ms, via, direct}
 * ShareOS.autobrr             the box's autobrr (system app "autobrr"), for
 *                             apps with the permissions "files" and "autobrr" –
 *                             admin accounts only (ShareOS 0.2.0-beta.9+, null
 *                             otherwise):
 *   .status()                      {installed, running, ready, enabled, ui, port,
 *                                  user, account, drop, drive, host}
 *   .start()   .log() {log}   .accounts() [{name, fullname}]
 *   .set({enabled, ui, account})   ui: autobrr's own web interface on
 *                                  http://<box>:7474 (user "admin"); account:
 *                                  whose Transmission gets the torrents –
 *                                  autobrr's action "Watch dir" with the
 *                                  folder status().drop
 *   .password(pw)                  password of "admin" for that interface
 *   .api(method, path, body)       autobrr's REST API, e.g. api('GET',
 *                                  '/api/filters'); resolves to the JSON answer
 *                                  (not /api/keys or /api/auth)
 * ShareOS.zabbix              the box's Zabbix agent (system app
 *                             "zabbix-agent"), for apps with the permissions
 *                             "files" and "zabbix" – admin accounts only
 *                             (ShareOS 0.2.0-beta.20+):
 *   .status()                      {installed, enabled, running, server,
 *                                  hostname, hostname_used, metadata,
 *                                  psk_identity, psk (true/false – the key is
 *                                  never sent back), passive, allow, port,
 *                                  disk_interval}
 *   .set({enabled, server, hostname, metadata, psk_identity, psk, passive,
 *         allow, port, disk_interval})   as `shareos-zabbix set`: all optional,
 *                                  server/allow as "a,b" strings, psk hex (32+
 *                                  digits, "" removes it), disk_interval 10, 15,
 *                                  20, 30 or 60; resolves to the new status,
 *                                  rejects with the reason of a wrong value
 *   .restart()   .log()            {log}: the last lines of the agent's log
 * ShareOS.camera              the box's IP cameras (system app "mediamtx" or
 *                             "go2rtc", only one runs), for apps with the
 *                             permissions "files" and "camera" – admin
 *                             accounts only (ShareOS 0.3.0-beta.21+, null
 *                             otherwise). The box relays the cameras' RTSP
 *                             streams without converting them:
 *   .status()                      {installed {mediamtx, go2rtc}, backend,
 *                                  chosen, enabled, running, record_supported,
 *                                  folder, folder_ok, keep_days, keep_gb, tls,
 *                                  ports, max, cameras [{id, name, url, sub_url,
 *                                  user, password (true/false – never sent
 *                                  back), record, ready, viewers}]} – ready and
 *                                  viewers null with go2rtc (it does not tell);
 *                                  a Xiaomi camera also has mac and missing:
 *                                  null, "program" (go2rtc must be chosen) or
 *                                  "account" (sign in); xiaomi: the id of the
 *                                  Xiaomi account or null
 *   .set({enabled, backend, folder, keep_days, keep_gb})   backend "auto",
 *                                  "mediamtx" or "go2rtc"; folder: recordings,
 *                                  /mnt/<volume>/… inside a share (MediaMTX
 *                                  only); keep_days 1–365; keep_gb 0 = no size
 *                                  limit; resolves to the new status
 *   .saveCamera({id, name, url, sub_url, user, password, record})   without
 *                                  id a new camera (at most 8), with id a
 *                                  change; url/sub_url rtsp://host[:port]/path
 *                                  (the account in user/password, not in the
 *                                  address); password "" removes it; resolves
 *                                  to the status with the camera's id. A
 *                                  Xiaomi camera: url and mac from the list
 *                                  below (url + "&subtype=sd" as sub_url for
 *                                  the small picture), no user and password
 *   .removeCamera(id)
 *   .xiaomi (ShareOS 0.4.0+)       cameras of Mi Home, with go2rtc only:
 *     .login({username, password, cloud: true})   then, if asked, {captcha}
 *                                  or {verify}. cloud: the user has read that
 *                                  these cameras need the internet and a
 *                                  Xiaomi account; without it login refuses
 *     .list(region)                  cn, de (Europe), i2, ru, sg, tw or us
 *     .state()                       both come back at once with state
 *                                  "running"; ask here until it is another:
 *                                  {account, state "idle", "captcha" {captcha:
 *                                  picture, base64}, "verify" {verify: where
 *                                  the code went}, "signed-in", "list" {region,
 *                                  cameras [{name, url, mac}]}}; rejects with
 *                                  the reason when Xiaomi refused
 *     .logout()                      the box forgets the account
 *   .access()                      {backend, running, host, tls, user
 *                                  ("viewer"), password, cameras {<id>: MediaMTX
 *                                  {rtsp, whep, hls, sub, recorded} | go2rtc
 *                                  {rtsp, webrtc, mse, hls, snapshot, sub}},
 *                                  playback (MediaMTX with recordings)} – the
 *                                  viewer account works from private networks
 *                                  only (home, Tailscale, VPN)
 *   .resetViewer()                 a new password for "viewer"
 *   .restart()   .log()            {log}: the last lines of the log
 * ShareOS.sensors             the values of the sensors at the box's MQTT broker
 *                             (system app "mosquitto") and their history, for
 *                             apps with the permissions "files" and "sensors"
 *                             – every account, reading only (null otherwise;
 *                             ShareOS 0.4.0-beta.5+):
 *   .list()                        {enabled, running, drive (false: only the
 *                                  last 26 hours are kept), now, series [{id,
 *                                  device, name, value, time, first}]}
 *   .data(ids, from, to)           times in seconds, up to 16 series: {step,
 *                                  series {<id>: […]}}. Up to 2 days step 0 and
 *                                  every value [time, value], up to 100 days
 *                                  3600 and [time, mean, min, max] per hour,
 *                                  else 86400 and the same per day. More than
 *                                  12,000 values in up to 2 days: step 300 and
 *                                  the same per 5 minutes (0.4.0-beta.8+)
 *   .data(ids, from, to, 300)      always per 5 minutes, to fetch only what is
 *                                  new of such an answer (0.4.0-beta.8+; an
 *                                  older box ignores it: look at step)
 * ShareOS.sysinfo             the box's values, for apps with the permissions
 *                             "files" and "sysinfo" – admin accounts only
 *                             (ShareOS 0.2.0-beta.11+):
 *   .info()                        {model, board, version, hostname, kernel,
 *                                  uptime, load, cpu {total, idle} (jiffies –
 *                                  CPU use from two samples), cores, memory
 *                                  {memtotal, memavailable …}, temperature (m°C),
 *                                  fan_pwm (0–255), network {speed, rx_bytes,
 *                                  tx_bytes}, volumes [{name, mount, fs, usb,
 *                                  size, used, avail}], disks [{name, model,
 *                                  size, removable, standby}]}
 *   .processes()                   {cpu, hz, uptime, processes [{pid, ppid, name,
 *                                  cmd, kernel, user, state, threads, nice,
 *                                  ticks, start, rss}]}
 *   .kill(pid, signal)             TERM (default), KILL or HUP; not init,
 *                                  kernel threads or what ShareOS needs
 * ShareOS.netcheck            checks from the box, for apps with the
 *                             permissions "files" and "netcheck" – admin
 *                             accounts only (ShareOS 0.2.0-beta.11+):
 *   .check([{kind: 'ping', host, count}, {kind: 'tcp', host, port},
 *           {kind: 'http', url}])  up to 32 side by side; resolves to one
 *                                  result per check {ok, ms, error, …}
 *                                  (ping: sent, received, loss, min, max, ip;
 *                                  tcp: ip; http: status, cert_ok)
 *   .ping(host, count)   .tcp(host, port)   .http(url)   one check
 * ShareOS.docker              Docker hosts of the homelab (Docker Engine API,
 *                             http://host:2375 or https://host:2376), for apps
 *                             with the permissions "files" and "docker" –
 *                             admin accounts only (ShareOS 0.2.0-beta.11+):
 *   .hosts()                       [{name, label, url, insecure}]
 *   .setHost({name, label, url, insecure})   .removeHost(name)
 *   .version(host)   .info(host)   .images(host)   Docker's answer
 *   .containers(host, all)         like /containers/json (all: also stopped)
 *   .inspect(host, id)   .stats(host, id)   .logs(host, id, tail) (text)
 *   .action(host, id, 'start'|'stop'|'restart'|'pause'|'unpause')
 * ShareOS.notify              messages through the box's notification service
 *                             (web interface, e-mail, push), for apps with the
 *                             permissions "files" and "notify" – admin
 *                             accounts only (ShareOS 0.2.0-beta.12+, null
 *                             otherwise); scheduled tasks use the command
 *                             shareos-app-notify instead:
 *   .send(level, key, title, text)  level info|warn|error; the same key is one
 *                                  message (counted, sent again after 24 h at
 *                                  most); key 1–32 characters A-Z a-z 0-9 . _ -,
 *                                  title ≤ 100 (the app's name is put in
 *                                  front), text ≤ 1000; at most 20 an hour
 *   .clear(key)                    the cause is gone
 * ShareOS.tuya                Tuya smart-home devices in the local network
 *                             (protocol 3.3/3.4, no cloud), for apps with the
 *                             permissions "files" and "tuya" – admin accounts
 *                             only (ShareOS 0.2.0-beta.11+):
 *   .discover(seconds)             [{ip, id, product, version}] – devices that
 *                                  announce themselves (UDP 6666/6667, 1–20 s)
 *   .status({ip, id, key, version})          data points {"1": true, "19": 1234 …}
 *   .set({ip, id, key, version}, {"1": false})   switch; resolves to the
 *                                  changed data points
 * ShareOS.vault               vault shares: SMB shares that stay locked and
 *                             are unlocked on demand for some minutes, for
 *                             apps with the permissions "files" and "vault"
 *                             (ShareOS 0.3.0-beta.5+):
 *   .status()                      {user, host, vaults [{name, comment, access
 *                                  'rw'|'ro', ttl (default minutes), until (epoch
 *                                  seconds, 0 = locked for this user), open_for
 *                                  (users it is unlocked for)}]} – the vaults
 *                                  this account may unlock
 *   .unlock({share, ttl, password}) the account's password again; ttl in
 *                                  minutes 1–480 (default: the share's); the
 *                                  share appears as \\<host>\<share> for this
 *                                  account only; resolves to {share, until}.
 *                                  Five wrong passwords block it for 10 minutes
 *   .lock(share)                   locks it for this account now (admins: for
 *                                  everybody); open connections lose access
 *   .set({share, vault, default_ttl})   admins: make a share a vault (SMB
 *                                  only, no guests, no NFS) or not, change the
 *                                  default time
 * ShareOS.status              a chip in the header of the ShareOS interface,
 *                             for apps with the permissions "files" and
 *                             "status" (ShareOS 0.2.0-beta.6+):
 *   .set({ text, state: 'ok'|'warn'|'err'|'info', ttl })   text max. 24
 *                                  characters; it goes after ttl seconds
 *                                  (10–600, default 300) unless set again
 *   .clear()
 *
 * Which of these objects exist: ShareOS.fs and all the objects after it are
 * there as soon as the app has the permission "files", and null without it.
 * The second permission (and the admin account, where one is needed) is
 * checked by the box: without it the calls of that object are rejected
 * ("no access").
 *
 * Storage per account: the apps share one web origin, so ShareOS keeps the
 * browser storage of the accounts apart – localStorage and IndexedDB of an
 * app see only the data of the account that opened it (key and database
 * names get the prefix "u:<account>:" behind the scenes; root keeps the
 * plain names). Load this script before the app's own scripts. In one
 * browser this separates, it does not protect: what must stay private goes
 * to the user's folders on the box (ShareOS.fs), checked by the box.
 *
 * URL parameters set by ShareOS: theme, accent, style, file (ticket), name, origin,
 * fs (grant for ShareOS.fs), user (account), lang.
 */
(function () {
	'use strict';
	var q = new URLSearchParams(location.search);
	var root = document.documentElement;
	var appId = location.pathname.split('/')[1] || '';
	var adminOrigin = q.get('origin') || '';
	var embedded = window.parent !== window;
	var themeFns = [];
	var de = /^de/i.test(q.get('lang') || document.documentElement.lang || navigator.language || '');

	/* browser storage per account (see above) */
	var NAME_RE = /^[a-z0-9][a-z0-9._-]{0,31}$/i;
	var user = q.get('user');
	try {
		if (user && NAME_RE.test(user)) sessionStorage.setItem('sos-user', user);
		else user = sessionStorage.getItem('sos-user');
	} catch (e) { }
	if (!user || !NAME_RE.test(user)) user = 'guest';
	var prefix = user === 'root' ? '' : 'u:' + user + ':';
	var nativeLS = null;
	try { nativeLS = window.localStorage; } catch (e) { }
	function mine(k) { return prefix ? k.indexOf(prefix) === 0 : k.indexOf('u:') !== 0; }
	function scoped(ls) {
		function keys() {
			var out = [];
			for (var i = 0; i < ls.length; i++) { var k = ls.key(i); if (k !== null && mine(k)) out.push(k.slice(prefix.length)); }
			return out;
		}
		// methods on the prototype: the proxy target itself has no own keys
		var proto = {
			getItem: function (k) { return ls.getItem(prefix + k); },
			setItem: function (k, v) { ls.setItem(prefix + k, String(v)); },
			removeItem: function (k) { ls.removeItem(prefix + k); },
			clear: function () { keys().forEach(function (k) { ls.removeItem(prefix + k); }); },
			key: function (i) { var l = keys(); return i < l.length ? l[i] : null; }
		};
		Object.defineProperty(proto, 'length', { get: function () { return keys().length; } });
		var st = Object.create(proto);
		return new Proxy(st, {
			get: function (t, p) { if (p in t || typeof p === 'symbol') return t[p]; var v = ls.getItem(prefix + p); return v === null ? undefined : v; },
			set: function (t, p, v) { if (p in t) return false; ls.setItem(prefix + p, String(v)); return true; },
			deleteProperty: function (t, p) { ls.removeItem(prefix + p); return true; },
			has: function (t, p) { return p in t || ls.getItem(prefix + p) !== null; },
			ownKeys: function () { return keys(); },
			getOwnPropertyDescriptor: function (t, p) {
				var v = typeof p === 'string' ? ls.getItem(prefix + p) : null;
				return v === null ? undefined : { value: v, enumerable: true, configurable: true, writable: true };
			}
		});
	}
	if (nativeLS && window.Proxy) {
		var mineLS = scoped(nativeLS);
		try { Object.defineProperty(window, 'localStorage', { configurable: true, enumerable: true, get: function () { return mineLS; } }); } catch (e) { }
	}
	if (window.IDBFactory && IDBFactory.prototype.open) {
		var F = IDBFactory.prototype, idbOpen = F.open, idbDel = F.deleteDatabase, idbList = F.databases;
		if (prefix) {
			F.open = function (name, v) { return v === undefined ? idbOpen.call(this, prefix + name) : idbOpen.call(this, prefix + name, v); };
			F.deleteDatabase = function (name) { return idbDel.call(this, prefix + name); };
		}
		if (idbList) F.databases = function () {
			return idbList.call(this).then(function (l) {
				return l.filter(function (d) { return mine(d.name); }).map(function (d) { return { name: d.name.slice(prefix.length), version: d.version }; });
			});
		};
	}

	// the look is the same for everybody in this browser: plain keys
	function store(k, v) { try { if (v === undefined) return nativeLS.getItem(k); nativeLS.setItem(k, v); } catch (e) { return null; } }

	function applyTheme(theme, accent, style) {
		if (theme !== 'light' && theme !== 'dark')
			theme = window.matchMedia && matchMedia('(prefers-color-scheme: light)').matches ? 'light' : 'dark';
		if (['blue', 'green', 'red', 'white', 'grey', 'violet', 'orange', 'teal'].indexOf(accent) < 0) accent = 'blue';
		if (style !== 'glass') style = 'classic';
		root.setAttribute('data-theme', theme);
		root.setAttribute('data-accent', accent);
		root.setAttribute('data-style', style);
		api.theme = { theme: theme, accent: accent, style: style };
		themeFns.forEach(function (fn) { try { fn(api.theme); } catch (e) { } });
	}

	/* messages between apps */
	var chan = 'BroadcastChannel' in window ? new BroadcastChannel('shareos') : null;
	var handlers = {};
	if (chan) chan.onmessage = function (ev) {
		var m = ev.data || {};
		(handlers[m.type] || []).forEach(function (fn) { try { fn(m.data, m.from); } catch (e) { } });
	};

	/* messages from the ShareOS interface (look changed) */
	window.addEventListener('message', function (ev) {
		if (!adminOrigin || ev.origin !== adminOrigin) return;
		var m = ev.data || {};
		if (m.sos === 'theme') {
			store('sos-theme', m.theme); store('sos-accent', m.accent); store('sos-style', m.style || '');
			applyTheme(m.theme, m.accent, m.style);
		}
	});
	function toAdmin(msg) {
		if (!adminOrigin) return;
		var target = embedded ? window.parent : window.opener;
		try { if (target) target.postMessage(msg, adminOrigin); } catch (e) { }
	}
	// An app in a window of the desktop view cannot close itself (it is a frame):
	// window.close() asks the desktop to close its window instead.
	if (embedded) window.close = function () { toAdmin({ sos: 'close' }); };

	/* the opened file */
	function check(r) {
		if (r.ok) return r;
		return r.json().catch(function () { return {}; }).then(function (j) { throw new Error(j.error || ('HTTP ' + r.status)); });
	}
	function makeFile(ticket, name, mode) {
		var fileUrl = '/_shareos/cgi/file?t=' + ticket;
		var file = {
		name: name || '',
		url: fileUrl,
		mode: mode || null,
		info: function () {
			return fetch(fileUrl + '&info=1', { cache: 'no-store' }).then(check).then(function (r) { return r.json(); }).then(function (j) {
				file.name = decodeURIComponent(j.name); file.mode = j.mode; file.size = j.size;
				return j;
			});
		},
		text: function () { return fetch(fileUrl, { cache: 'no-store' }).then(check).then(function (r) { return r.text(); }); },
		blob: function () { return fetch(fileUrl, { cache: 'no-store' }).then(check).then(function (r) { return r.blob(); }); },
		save: function (data) {
			// the box refuses more before it reads it – the browser would only see a cut connection
			if (data && data.size > 64 * 1048576) return Promise.reject(new Error('file too large (at most 64 MB)'));
			return fetch(fileUrl, { method: 'PUT', body: data }).then(check).then(function (r) { return r.json(); }).then(function (j) {
				toAdmin({ sos: 'file-saved', app: appId, name: file.name });
				return j;
			});
		}
		};
		return file;
	}
	var ticket = q.get('file');
	var file = ticket && /^[0-9a-f]{32}$/.test(ticket) ? makeFile(ticket, q.get('name')) : null;

	/* the user's folders (permission "files"); the grant survives a reload */
	var grant = q.get('fs');
	try {
		if (grant && /^[0-9a-f]{32}$/.test(grant)) sessionStorage.setItem('sos-fs-' + appId, grant);
		else grant = sessionStorage.getItem('sos-fs-' + appId);
	} catch (e) { }
	function fsCall(op, args) {
		args = args || {}; args.op = op;
		return fetch('/_shareos/cgi/fs?g=' + grant, { method: 'POST', body: JSON.stringify(args), cache: 'no-store' })
			.then(function (r) { return r.json().catch(function () { return { error: 'HTTP ' + r.status }; }); })
			.then(function (j) { if (j.error) throw new Error(j.error); return j; });
	}
	/* copy, move and remove: the box goes on in the background with what takes
	   longer than a few seconds ({ running, job }) – wait here for the result,
	   so the promise resolves when the files are where they should be */
	function fsLong(op, args, opts) {
		var on = opts && typeof opts.onProgress === 'function' ? opts.onProgress : null;
		return fsCall(op, args).then(function wait(j) {
			if (!j.running) return j;
			var id = j.job;
			if (on) {
				try {
					on({ total: j.total_kb != null ? j.total_kb * 1024 : null, done: j.done_kb != null ? j.done_kb * 1024 : null,
						cancel: function () { return fsCall('job_cancel', { id: id }); } });
				} catch (e) { /* the app's display must not stop the waiting */ }
			}
			return new Promise(function (res) { setTimeout(res, 1500); })
				.then(function () { return fsCall('job', { id: id }); })
				.then(function (n) { if (n.running) n.job = id; return wait(n); });
		});
	}
	// a file from the computer into a folder, of any size, with progress
	function fsUpload(root, path, name, data, opts) {
		var on = opts && typeof opts.onProgress === 'function' ? opts.onProgress : null;
		return fsCall('open', { root: root, path: path || '', name: name, write: true, create: true, upload: true }).then(function (t) {
			return new Promise(function (resolve, reject) {
				var x = new XMLHttpRequest(), total = data.size != null ? data.size : null;
				var cancel = function () { x.abort(); return Promise.resolve(); };
				var tell = function (done) { if (on) try { on({ total: total, done: done, cancel: cancel }); } catch (e) { /* display only */ } };
				x.open('PUT', '/_shareos/cgi/file?t=' + t.ticket);
				x.upload.onprogress = function (ev) { tell(ev.loaded); };
				x.onload = function () {
					var j = {};
					try { j = JSON.parse(x.responseText); } catch (e) { /* no JSON */ }
					if (x.status === 200 && j.ok) resolve(j); else reject(new Error(j.error || 'HTTP ' + x.status));
				};
				x.onerror = function () { reject(new Error('connection lost')); };
				x.onabort = function () { resolve({ ok: true, cancelled: true }); };
				tell(0);
				x.send(data);
			});
		});
	}
	var fs = grant && /^[0-9a-f]{32}$/.test(grant) ? {
		roots: function () { return fsCall('roots').then(function (j) { return j.roots; }); },
		list: function (root, path, hidden) { return fsCall('list', { root: root, path: path || '', hidden: !!hidden }); },
		mkdir: function (root, path, name) { return fsCall('mkdir', { root: root, path: path || '', name: name }); },
		rename: function (root, path, name, to) { return fsCall('rename', { root: root, path: path || '', name: name, to: to }); },
		progress: true,
		upload: fsUpload,
		copy: function (root, path, names, destRoot, dest, opts) { return fsLong('move', { root: root, path: path || '', names: names, dest_root: destRoot || root, dest: dest || '', copy: true }, opts); },
		move: function (root, path, names, destRoot, dest, opts) { return fsLong('move', { root: root, path: path || '', names: names, dest_root: destRoot || root, dest: dest || '' }, opts); },
		remove: function (root, path, names) { return fsLong('delete', { root: root, path: path || '', names: names }); },
		open: function (root, path, name, o) {
			o = o || {};
			return fsCall('open', { root: root, path: path || '', name: name, write: !!o.write, create: !!o.create }).then(function (j) {
				var f = makeFile(j.ticket, j.name, j.mode); f.size = j.size; f.exists = j.exists; return f;
			});
		}
	} : null;

	/* file dialog of the box (ShareOS.fs.pick) */
	var T = de ? { open: 'Öffnen', save: 'Speichern', cancel: 'Abbrechen', name: 'Dateiname', empty: 'Keine passenden Dateien',
			up: 'Übergeordneter Ordner', title: 'Datei von der Box', titleSave: 'Auf der Box speichern', exists: 'überschreiben?', all: 'Alle markieren', folder: 'Ordner wählen', titleFolder: 'Ordner auf der Box' }
		: { open: 'Open', save: 'Save', cancel: 'Cancel', name: 'File name', empty: 'No matching files',
			up: 'Parent folder', title: 'File from the box', titleSave: 'Save to the box', exists: 'overwrite?', all: 'Select all', folder: 'Choose folder', titleFolder: 'Folder on the box' };
	var PICK_CSS = '.sos-pick{position:fixed;inset:0;z-index:99999;display:flex;align-items:center;justify-content:center;background:rgba(0,0,0,.5);font:13px var(--sos-font,system-ui,sans-serif)}'
		+ '.sos-pick>div{width:min(640px,94vw);max-height:84vh;display:flex;flex-direction:column;gap:10px;padding:16px 18px;border:1px solid var(--sos-line,#15253b);border-radius:12px;background:var(--sos-panel,#0b111a);color:var(--sos-text,#c6dff5);box-shadow:0 16px 48px rgba(0,0,0,.45)}'
		+ '.sos-pick h2{margin:0;font-size:13px;letter-spacing:.1em;text-transform:uppercase;color:var(--sos-accent,#3da5ff)}'
		+ '.sos-pick .row{display:flex;gap:8px;align-items:center;flex-wrap:wrap}.sos-pick .path{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;color:var(--sos-muted,#6f90ad)}'
		+ '.sos-pick ul{list-style:none;margin:0;padding:0;overflow:auto;min-height:160px;flex:1;border:1px solid var(--sos-line,#15253b);border-radius:8px;background:var(--sos-bg,#06090d)}'
		+ '.sos-pick li{display:flex;gap:10px;align-items:center;padding:6px 10px;cursor:pointer;border-bottom:1px solid var(--sos-line,#15253b)}.sos-pick li:hover{background:var(--sos-bar,#0e1726)}'
		+ '.sos-pick li.sel{background:var(--sos-dim,#1d4f80);color:#fff}.sos-pick li .n{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.sos-pick li .s{color:var(--sos-muted,#6f90ad);font-size:12px}'
		+ '.sos-pick .empty{padding:20px;text-align:center;color:var(--sos-muted,#6f90ad);cursor:default}'
		+ '.sos-pick select,.sos-pick input{min-height:32px;padding:0 10px;border:1px solid var(--sos-line,#15253b);border-radius:8px;background:var(--sos-bg,#06090d);color:var(--sos-text,#c6dff5);font:inherit}.sos-pick input{flex:1}'
		+ '.sos-pick button{min-height:32px;padding:0 12px;border:1px solid var(--sos-line,#15253b);border-radius:8px;background:var(--sos-panel,#0b111a);color:var(--sos-text,#c6dff5);font:600 12px inherit;cursor:pointer}'
		+ '.sos-pick button.primary{background:var(--sos-accent,#3da5ff);border-color:var(--sos-accent,#3da5ff);color:var(--sos-ink,var(--sos-bg,#06090d))}.sos-pick button:disabled{opacity:.5;cursor:default}'
		+ '.sos-pick .err{color:var(--sos-err,#ff5f5f)}';
	function el(tag, cls, text) { var e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; }
	function fmtSize(b) { var u = ['B', 'KB', 'MB', 'GB', 'TB'], i = 0; while (b >= 1000 && i < 4) { b /= 1000; i++; } return (i ? b.toFixed(1) : b) + ' ' + u[i]; }
	function pick(o) {
		o = o || {};
		var exts = (o.ext || []).map(function (x) { return String(x).toLowerCase(); });
		if (!document.getElementById('sos-pick-css')) { var st = el('style'); st.id = 'sos-pick-css'; st.textContent = PICK_CSS; document.head.appendChild(st); }
		return new Promise(function (resolve) {
			var wrap = el('div', 'sos-pick'), box = el('div');
			wrap.setAttribute('role', 'dialog'); wrap.setAttribute('aria-modal', 'true');
			var h = el('h2', null, o.title || (o.folder ? T.titleFolder : o.save ? T.titleSave : T.title));
			var top = el('div', 'row'), rootSel = el('select'), upB = el('button', null, '↑'), pathEl = el('span', 'path');
			upB.type = 'button'; upB.title = T.up; rootSel.setAttribute('aria-label', 'Volume');
			top.appendChild(rootSel); top.appendChild(upB); top.appendChild(pathEl);
			var list = el('ul'), msg = el('div', 'err');
			var bottom = el('div', 'row'), nameIn = el('input');
			nameIn.placeholder = T.name; nameIn.value = o.name || '';
			var cancelB = el('button', null, T.cancel), okB = el('button', 'primary', o.folder ? T.folder : o.save ? T.save : T.open);
			cancelB.type = okB.type = 'button';
			if (o.save && !o.folder) bottom.appendChild(nameIn); else bottom.appendChild(el('span', 'path'));
			bottom.appendChild(cancelB); bottom.appendChild(okB);
			[h, top, list, msg, bottom].forEach(function (x) { box.appendChild(x); });
			wrap.appendChild(box); document.body.appendChild(wrap);
			var cur = { root: '', path: '' }, entries = [], sel = {};
			function done(v) { document.removeEventListener('keydown', onKey, true); wrap.remove(); resolve(v); }
			function onKey(ev) { if (ev.key === 'Escape') { ev.stopPropagation(); done(null); } }
			document.addEventListener('keydown', onKey, true);
			function chosen() { return Object.keys(sel).map(function (n) { return { root: cur.root, path: cur.path, name: n }; }); }
			function update() {
				okB.disabled = o.folder ? !cur.root : o.save ? !nameIn.value.trim() || /\//.test(nameIn.value) : !Object.keys(sel).length;
				[].forEach.call(list.children, function (li) { li.classList.toggle('sel', !!sel[li.dataset.name] && li.dataset.type === 'file'); });
			}
			function load() {
				msg.textContent = ''; sel = {};
				pathEl.textContent = '/' + cur.path; upB.disabled = !cur.path;
				fs.list(cur.root, cur.path).then(function (r) {
					entries = (r.entries || []).filter(function (e) {
						if (e.type === 'dir' || e.type === 'dirlink') return true;
						if (e.type !== 'file' || o.folder) return false;
						if (!exts.length) return true;
						var n = e.name.toLowerCase();
						return exts.some(function (x) { return n.slice(-x.length) === x; });
					});
					list.innerHTML = '';
					if (!entries.length) list.appendChild(el('li', 'empty', T.empty));
					entries.forEach(function (e) {
						var dir = e.type !== 'file', li = el('li');
						li.dataset.name = e.name; li.dataset.type = dir ? 'dir' : 'file';
						li.appendChild(el('span', null, dir ? '📁' : '📄'));
						li.appendChild(el('span', 'n', e.name));
						li.appendChild(el('span', 's', dir ? '' : fmtSize(e.size || 0)));
						li.addEventListener('click', function (ev) {
							if (dir) { cur.path = (cur.path ? cur.path + '/' : '') + e.name; load(); return; }
							if (o.save) { nameIn.value = e.name; update(); return; }
							if (!(o.multiple && (ev.ctrlKey || ev.metaKey || ev.shiftKey))) sel = {};
							if (sel[e.name]) delete sel[e.name]; else sel[e.name] = true;
							update();
						});
						li.addEventListener('dblclick', function () { if (!dir && !o.save) { sel = {}; sel[e.name] = true; done(chosen()); } });
						list.appendChild(li);
					});
					update();
				}).catch(function (err) { msg.textContent = err.message; });
			}
			upB.addEventListener('click', function () { cur.path = cur.path.split('/').slice(0, -1).join('/'); load(); });
			rootSel.addEventListener('change', function () { cur.root = rootSel.value; cur.path = ''; load(); });
			nameIn.addEventListener('input', update);
			nameIn.addEventListener('keydown', function (ev) { if (ev.key === 'Enter' && !okB.disabled) okB.click(); });
			cancelB.addEventListener('click', function () { done(null); });
			wrap.addEventListener('click', function (ev) { if (ev.target === wrap) done(null); });
			okB.addEventListener('click', function () {
				if (o.folder) { done([{ root: cur.root, path: cur.path }]); return; }
				if (!o.save) { done(chosen()); return; }
				var n = nameIn.value.trim();
				var hit = entries.some(function (e) { return e.name === n && e.type === 'file'; });
				if (hit && !confirm('„' + n + '“ ' + T.exists)) return;
				done([{ root: cur.root, path: cur.path, name: n, exists: hit }]);
			});
			if (o.multiple && !o.save) {
				var allB = el('button', null, T.all); allB.type = 'button';
				allB.addEventListener('click', function () { sel = {}; entries.forEach(function (e) { if (e.type === 'file') sel[e.name] = true; }); update(); });
				bottom.insertBefore(allB, cancelB);
			}
			fs.roots().then(function (roots) {
				// saving needs a folder that can be written
				if (o.save) roots = roots.filter(function (r) { return !r.ro; });
				roots.forEach(function (r) {
					var t = r.private ? (de ? 'App-Daten' : 'App data') : r.home || r.personal ? (de ? 'Mein Ordner' : 'My folder')
						: r.name + (r.ro ? (de ? ' (nur lesen)' : ' (read only)') : '');
					var op = el('option', null, t); op.value = r.name; rootSel.appendChild(op);
				});
				if (!roots.length) { msg.textContent = de ? 'Kein Ordner auf der Box erreichbar.' : 'No folder on the box available.'; return; }
				cur.root = roots[0].name; load();
			}).catch(function (err) { msg.textContent = err.message; });
			update();
		});
	}
	if (fs) fs.pick = pick;

	/* media jobs of the account (permissions "files" + "media") */
	function mediaCall(op, args) { return cgiCall('media', op, args); }
	/* the CGIs of the platform share one calling convention */
	function cgiCall(cgi, op, args) {
		var body = { op: op };
		for (var k in (args || {})) if (k !== 'op') body[k] = args[k];
		return fetch('/_shareos/cgi/' + cgi + '?g=' + grant, { method: 'POST', body: JSON.stringify(body), cache: 'no-store' })
			.then(function (r) { return r.json().catch(function () { return { error: 'HTTP ' + r.status }; }); })
			.then(function (j) { if (j.error) throw new Error(j.error); return j; });
	}
	/* the box as a VPN client (permissions "files" + "vpn", admins) */
	var vpn = fs ? {
		list: function () { return cgiCall('vpn', 'list'); },
		status: function () { return cgiCall('vpn', 'status'); },
		log: function () { return cgiCall('vpn', 'log'); },
		importProfile: function (name, text, o) { o = o || {}; return cgiCall('vpn', 'import', { name: name, text: text, user: o.user, pass: o.pass, full: o.full !== false }); },
		set: function (name, o) { var a = { name: name }; for (var k in (o || {})) a[k] = o[k]; return cgiCall('vpn', 'set', a); },
		remove: function (name) { return cgiCall('vpn', 'remove', { name: name }); },
		connect: function (name) { return cgiCall('vpn', 'connect', { name: name }); },
		disconnect: function () { return cgiCall('vpn', 'disconnect'); },
		server: {
			status: function () { return cgiCall('vpn', 'server_status'); },
			log: function () { return cgiCall('vpn', 'server_log'); },
			set: function (o) { return cgiCall('vpn', 'server_set', o || {}); },
			addDevice: function (name) { return cgiCall('vpn', 'device_add', { name: name }); },
			profile: function (name) { return cgiCall('vpn', 'device_profile', { name: name }); },
			removeDevice: function (name) { return cgiCall('vpn', 'device_remove', { name: name }); }
		},
		/* WireGuard (system app "wireguard", ShareOS 0.3.0-beta.20+) */
		wg: {
			status: function () { return cgiCall('vpn', 'wg_status'); },
			setServer: function (o) { return cgiCall('vpn', 'wg_server_set', o || {}); },
			addDevice: function (name) { return cgiCall('vpn', 'wg_peer_add', { name: name }); },
			config: function (name) { return cgiCall('vpn', 'wg_peer_config', { name: name }); },
			removeDevice: function (name) { return cgiCall('vpn', 'wg_peer_remove', { name: name }); },
			importProfile: function (name, text, o) { return cgiCall('vpn', 'wg_import', { name: name, text: text, full: !o || o.full !== false }); },
			set: function (name, o) { var a = { name: name }; for (var k in (o || {})) a[k] = o[k]; return cgiCall('vpn', 'wg_set', a); },
			remove: function (name) { return cgiCall('vpn', 'wg_remove', { name: name }); },
			connect: function (name) { return cgiCall('vpn', 'wg_connect', { name: name }); },
			disconnect: function () { return cgiCall('vpn', 'wg_disconnect'); }
		}
	} : null;
	/* the box's autobrr (permissions "files" + "autobrr", admins) */
	var autobrr = fs ? {
		status: function () { return cgiCall('autobrr', 'status'); },
		log: function () { return cgiCall('autobrr', 'log'); },
		start: function () { return cgiCall('autobrr', 'start'); },
		accounts: function () { return cgiCall('autobrr', 'accounts').then(function (j) { return j.accounts; }); },
		set: function (o) { var a = {}; o = o || {}; ['enabled', 'ui', 'account'].forEach(function (k) { if (o[k] != null) a[k] = o[k]; }); return cgiCall('autobrr', 'set', a); },
		password: function (pw) { return cgiCall('autobrr', 'password', { password: pw }); },
		api: function (method, path, body) {
			return cgiCall('autobrr', 'api', { method: method || 'GET', path: path, body: body }).then(function (j) {
				if (j.status >= 400) throw new Error((j.data && (j.data.message || j.data.error)) || j.text || ('HTTP ' + j.status));
				return j.data != null ? j.data : j.text;
			});
		}
	} : null;
	/* the box's values (permissions "files" + "sysinfo", admins) */
	var sysinfo = fs ? {
		info: function () { return cgiCall('sysinfo', 'info'); },
		processes: function () { return cgiCall('sysinfo', 'processes'); },
		kill: function (pid, signal) { return cgiCall('sysinfo', 'kill', { pid: pid, signal: signal || 'TERM' }); }
	} : null;
	/* the box's Zabbix agent (permissions "files" + "zabbix", admins) */
	var zabbix = fs ? {
		status: function () { return cgiCall('zabbix', 'status'); },
		log: function () { return cgiCall('zabbix', 'log'); },
		restart: function () { return cgiCall('zabbix', 'restart'); },
		set: function (o) {
			var a = {}; o = o || {};
			['enabled', 'server', 'hostname', 'metadata', 'psk_identity', 'psk', 'passive', 'allow', 'port', 'disk_interval'].forEach(function (k) { if (o[k] != null) a[k] = o[k]; });
			return cgiCall('zabbix', 'set', a);
		}
	} : null;
	/* sensor values at the MQTT broker (permissions "files" + "sensors") */
	var sensors = fs ? {
		list: function () { return cgiCall('sensors', 'list'); },
		data: function (ids, from, to, step) {
			var q = { ids: ids, from: Math.floor(from), to: Math.floor(to) };
			if (step) q.step = step;
			return cgiCall('sensors', 'data', q);
		}
	} : null;

	/* the box's IP cameras (permissions "files" + "camera", admins) */
	var camera = fs ? {
		status: function () { return cgiCall('camera', 'status'); },
		log: function () { return cgiCall('camera', 'log'); },
		restart: function () { return cgiCall('camera', 'restart'); },
		access: function () { return cgiCall('camera', 'access'); },
		resetViewer: function () { return cgiCall('camera', 'viewer_reset'); },
		set: function (o) {
			var a = {}; o = o || {};
			['enabled', 'backend', 'folder', 'keep_days', 'keep_gb'].forEach(function (k) { if (o[k] != null) a[k] = o[k]; });
			return cgiCall('camera', 'set', a);
		},
		saveCamera: function (o) {
			var a = {}; o = o || {};
			['id', 'name', 'url', 'sub_url', 'user', 'password', 'record', 'mac'].forEach(function (k) { if (o[k] != null) a[k] = o[k]; });
			return cgiCall('camera', 'cam_set', a);
		},
		removeCamera: function (id) { return cgiCall('camera', 'cam_remove', { id: id }); },
		xiaomi: {
			login: function (o) {
				var a = {}; o = o || {};
				['username', 'password', 'captcha', 'verify', 'cloud'].forEach(function (k) { if (o[k] != null) a[k] = o[k]; });
				return cgiCall('camera', 'xiaomi_login', a);
			},
			list: function (region) { return cgiCall('camera', 'xiaomi_list', { region: region }); },
			state: function () { return cgiCall('camera', 'xiaomi_state'); },
			logout: function () { return cgiCall('camera', 'xiaomi_logout'); }
		}
	} : null;
	/* checks from the box (permissions "files" + "netcheck", admins) */
	var netcheck = fs ? {
		check: function (list) { return cgiCall('netcheck', 'check', { checks: list }).then(function (j) { return j.results; }); },
		ping: function (host, count) { return netcheck.check([{ kind: 'ping', host: host, count: count || 1 }]).then(function (r) { return r[0]; }); },
		tcp: function (host, port) { return netcheck.check([{ kind: 'tcp', host: host, port: port }]).then(function (r) { return r[0]; }); },
		http: function (url) { return netcheck.check([{ kind: 'http', url: url }]).then(function (r) { return r[0]; }); }
	} : null;
	/* Docker hosts of the homelab (permissions "files" + "docker", admins) */
	function dockerCall(op, args) {
		return cgiCall('docker', op, args).then(function (j) { return j.text != null ? j.text : j.data; });
	}
	var docker = fs ? {
		hosts: function () { return cgiCall('docker', 'hosts').then(function (j) { return j.hosts; }); },
		setHost: function (o) { o = o || {}; return cgiCall('docker', 'host_set', { name: o.name, label: o.label, url: o.url, insecure: !!o.insecure }).then(function (j) { return j.hosts; }); },
		removeHost: function (name) { return cgiCall('docker', 'host_del', { name: name }).then(function (j) { return j.hosts; }); },
		version: function (host) { return dockerCall('version', { host: host }); },
		info: function (host) { return dockerCall('info', { host: host }); },
		images: function (host) { return dockerCall('images', { host: host }); },
		containers: function (host, all) { return dockerCall('containers', { host: host, all: all !== false }); },
		inspect: function (host, id) { return dockerCall('inspect', { host: host, id: id }); },
		stats: function (host, id) { return dockerCall('stats', { host: host, id: id }); },
		logs: function (host, id, tail) { return dockerCall('logs', { host: host, id: id, tail: tail || 200 }); },
		action: function (host, id, action) { return dockerCall('action', { host: host, id: id, action: action }); }
	} : null;
	/* messages (permissions "files" + "notify", admins) */
	var notify = fs ? {
		send: function (level, key, title, text) { return cgiCall('notify', 'send', { level: level || 'info', key: key, title: title, text: text || '' }); },
		clear: function (key) { return cgiCall('notify', 'clear', { key: key }); }
	} : null;
	/* vault shares (permissions "files" + "vault") */
	var vault = fs ? {
		status: function () { return cgiCall('vault', 'status'); },
		unlock: function (o) {
			o = o || {};
			return cgiCall('vault', 'unlock', { share: o.share, minutes: o.ttl || 0, password: o.password || '' }).then(function (j) { return { share: j.share, until: j.until }; });
		},
		lock: function (share) { return cgiCall('vault', 'lock', { share: share }); },
		set: function (o) {
			o = o || {}; var a = { share: o.share };
			if (o.vault != null) a.vault = !!o.vault;
			if (o.default_ttl) a.default_ttl = o.default_ttl;
			return cgiCall('vault', 'set', a);
		}
	} : null;
	/* Tuya devices (permissions "files" + "tuya", admins) */
	function tuyaDev(d) { d = d || {}; return { ip: d.ip, id: d.id, key: d.key, version: d.version || '3.3' }; }
	var tuya = fs ? {
		discover: function (seconds) { return cgiCall('tuya', 'discover', { seconds: seconds || 6 }).then(function (j) { return j.devices; }); },
		status: function (d) { return cgiCall('tuya', 'status', tuyaDev(d)).then(function (j) { return j.dps; }); },
		set: function (d, dps) { var a = tuyaDev(d); a.dps = dps; return cgiCall('tuya', 'set', a).then(function (j) { return j.dps; }); }
	} : null;
	/* remote access with Tailscale (permissions "files" + "tailscale", admins) */
	var tailscale = fs ? {
		status: function () { return cgiCall('tailscale', 'status'); },
		log: function () { return cgiCall('tailscale', 'log'); },
		up: function (o) { return cgiCall('tailscale', 'up', { authkey: (o && o.authKey) || '' }); },
		login: function () { return cgiCall('tailscale', 'login'); },
		down: function () { return cgiCall('tailscale', 'down'); },
		logout: function () { return cgiCall('tailscale', 'logout'); },
		ping: function (ip) { return cgiCall('tailscale', 'ping', { ip: ip }); }
	} : null;
	/* a chip in the header of the ShareOS interface (permissions "files" + "status") */
	var status = fs ? {
		set: function (o) { o = o || {}; return cgiCall('status', 'set', { text: o.text, state: o.state || 'info', ttl: o.ttl || 300 }); },
		clear: function () { return cgiCall('status', 'clear'); }
	} : null;
	var media = fs ? {
		probe: function (root, path, name) { return mediaCall('probe', { root: root, path: path || '', name: name }); },
		start: function (o) { return mediaCall('start', o || {}); },
		jobs: function () { return mediaCall('jobs'); },
		cancel: function (id) { return mediaCall('cancel', { id: id }); },
		remove: function (id) { return mediaCall('remove', { id: id }); }
	} : null;

	/* the account's own Transmission daemon (permissions "files" + "torrent") */
	var torrent = fs ? {
		rpc: function (method, args) {
			return fetch('/_shareos/cgi/transmission?g=' + grant, { method: 'POST', cache: 'no-store',
				body: JSON.stringify({ method: method, arguments: args || {} }) })
				.then(function (r) { return r.json().catch(function () { return { result: 'HTTP ' + r.status }; }); })
				.then(function (j) { if (j.result !== 'success') throw new Error(j.result || 'failed'); return j.arguments || {}; });
		}
	} : null;

	/* the account's own Syncthing (permissions "files" + "syncthing") */
	var syncthing = fs ? (function () {
		function call(method, path, query, body) {
			return fetch('/_shareos/cgi/syncthing?g=' + grant, { method: 'POST', cache: 'no-store',
				body: JSON.stringify({ method: method, path: path, query: query || {}, body: body }) })
				.then(function (r) { return r.json().catch(function () { return { error: 'HTTP ' + r.status }; }); })
				.then(function (j) {
					var msg = j.error || (j.status >= 300 ? (j.text || (j.data && j.data.error) || 'HTTP ' + j.status) : null);
					if (msg) { var e = new Error(msg); e.status = j.status; e.installed = j.installed; throw e; }
					return j.data;
				});
		}
		return {
			api: call,
			qr: function (id) { return call('GET', '/qr', { text: id }); },
			restart: function () { return call('POST', '/rest/system/restart'); }
		};
	})() : null;

	/* classic menu bar */
	function keyOf(ev) {
		var k = ev.key.length === 1 ? ev.key.toUpperCase() : ev.key;
		return (ev.ctrlKey || ev.metaKey ? 'Ctrl+' : '') + (ev.altKey ? 'Alt+' : '') + (ev.shiftKey ? 'Shift+' : '') + k;
	}
	function menu(el, spec) {
		var shortcuts = {};
		el.classList.add('sos-menubar');
		el.setAttribute('role', 'menubar');
		el.innerHTML = '';
		var openOne = null;
		function close() { if (openOne) { openOne.classList.remove('open'); openOne = null; } }
		spec.forEach(function (m) {
			var li = document.createElement('div');
			li.className = 'sos-menuitem';
			var b = document.createElement('button');
			b.type = 'button'; b.textContent = m.label; b.setAttribute('aria-haspopup', 'true');
			var ul = document.createElement('div');
			ul.className = 'sos-menu'; ul.setAttribute('role', 'menu');
			(m.items || []).forEach(function (it) {
				if (it === '-') { ul.appendChild(document.createElement('hr')); return; }
				var ib = document.createElement('button');
				ib.type = 'button'; ib.setAttribute('role', 'menuitem');
				var span = document.createElement('span'); span.textContent = it.label;
				if (it.checked) span.className = 'sos-check';
				ib.appendChild(span);
				if (it.kbd) { var k = document.createElement('kbd'); k.textContent = it.kbd; ib.appendChild(k); shortcuts[it.kbd] = it; }
				ib.disabled = !!it.disabled;
				ib.addEventListener('click', function () { close(); if (it.action) it.action(); });
				ul.appendChild(ib);
			});
			b.addEventListener('click', function () {
				var was = openOne === li; close();
				if (!was) { li.classList.add('open'); openOne = li; var first = ul.querySelector('button:not(:disabled)'); if (first) first.focus(); }
			});
			b.addEventListener('mouseenter', function () { if (openOne && openOne !== li) { close(); li.classList.add('open'); openOne = li; } });
			li.appendChild(b); li.appendChild(ul); el.appendChild(li);
		});
		document.addEventListener('click', function (ev) { if (!el.contains(ev.target)) close(); });
		document.addEventListener('keydown', function (ev) {
			if (ev.key === 'Escape') { close(); return; }
			var it = shortcuts[keyOf(ev)];
			if (it && !it.disabled && it.action) { ev.preventDefault(); close(); it.action(); }
		});
		return { close: close };
	}

	// another app in its own window; returns the window (null: pop-up blocked)
	function openApp(id, size) {
		if (!/^[a-z][a-z0-9-]{1,31}$/.test(id || '')) return null;
		size = size || {};
		var p = new URLSearchParams({ theme: (api.theme || {}).theme || '', accent: (api.theme || {}).accent || '', style: (api.theme || {}).style || '', user: user, lang: de ? 'de' : (q.get('lang') || '') });
		if (adminOrigin) p.set('origin', adminOrigin);
		var w = Math.max(400, Math.min(+size.width || 1000, screen.availWidth || 4000));
		var h = Math.max(300, Math.min(+size.height || 700, screen.availHeight || 4000));
		var entry = 'index.html';
		var url = function () { return '/' + id + '/' + entry + '?' + p.toString(); };
		var feat = 'popup,width=' + w + ',height=' + h;
		// with "files": the other app gets the user's folders too (its own grant,
		// ShareOS 0.2.0-beta.13+). The window opens at once – a pop-up opened
		// after waiting for the box would be blocked – and loads the app then.
		if (!fs) return window.open(url(), 'sosapp-' + id, feat);
		var win = window.open('', 'sosapp-' + id, feat);
		if (!win) return null;
		// the box also names the entry of the app's current installation, so the
		// browser does not take files it kept from an older one
		fsCall('grant_app', { app: id }).then(function (j) { p.set('fs', j.grant); if (/^[A-Za-z0-9._/-]+$/.test(j.entry || '') && !/\.\./.test(j.entry)) entry = j.entry; }, function () { })
			.then(function () { try { win.location.href = url(); } catch (e) { } });
		return win;
	}

	// what the app's own app.json says (read once)
	var infoP = null;
	function appInfo() {
		if (!infoP) infoP = fetch('/' + appId + '/app.json', { cache: 'no-store' })
			.then(function (r) { if (!r.ok) throw new Error('HTTP ' + r.status); return r.json(); })
			.then(function (a) { return { id: appId, name: String(a.name || appId), version: String(a.version || ''), publisher: String(a.publisher || '') }; });
		return infoP;
	}
	function fillVersion() {
		var els = document.querySelectorAll('[data-sos-version]');
		if (els.length) appInfo().then(function (a) { if (a.version) els.forEach(function (e) { e.textContent = a.version; }); }, function () { });
	}
	if (document.readyState === 'loading') addEventListener('DOMContentLoaded', fillVersion); else fillVersion();

	var api = {
		app: appId,
		appInfo: appInfo,
		openApp: openApp,
		user: user,
		lang: (q.get('lang') || '').toLowerCase().replace(/[^a-z-]/g, '').slice(0, 8),
		embedded: embedded,
		theme: null,
		onTheme: function (fn) { themeFns.push(fn); if (api.theme) fn(api.theme); },
		file: file,
		fs: fs,
		torrent: torrent,
		syncthing: syncthing,
		media: media,
		vpn: vpn,
		tailscale: tailscale,
		autobrr: autobrr,
		zabbix: zabbix,
		camera: camera,
		sensors: sensors,
		sysinfo: sysinfo,
		netcheck: netcheck,
		docker: docker,
		tuya: tuya,
		notify: notify,
		vault: vault,
		status: status,
		menu: menu,
		on: function (type, fn) { (handlers[type] = handlers[type] || []).push(fn); },
		emit: function (type, data) { if (chan) chan.postMessage({ type: type, data: data, from: appId }); },
		resize: function () { if (embedded) toAdmin({ sos: 'resize', app: appId, height: document.documentElement.scrollHeight }); }
	};
	window.ShareOS = api;

	if (q.get('theme')) { store('sos-theme', q.get('theme')); store('sos-accent', q.get('accent') || ''); store('sos-style', q.get('style') || ''); }
	applyTheme(q.get('theme') || store('sos-theme'), q.get('accent') || store('sos-accent'), q.get('style') || store('sos-style'));
	if (embedded) {
		root.setAttribute('data-embedded', '');
		if ('ResizeObserver' in window)
			addEventListener('DOMContentLoaded', function () { new ResizeObserver(api.resize).observe(document.documentElement); });
	}
})();

# The parts of the web interface and of the rpcd plugin

`www/app.js` and `usr/share/rpcd/ucode/shareos.uc` are not in the repository.
`../build-parts.sh` joins them from the files here; the package build, the
mock (`tests/mock-ubus.py`) and the checks in `tests/` call it.

- One file per area. The same area has the same name on both sides
  (`web/cloud.js` and `rpc/cloud.uc`).
- A new area gets a file of its own and a line in `ORDER`. No part should grow
  beyond about 600 lines; split it by sub-area before that.
- To find the part a line of the joined file comes from:
  `grep -rn 'text of the line' src/shareos-core/parts`.

## web/ → www/app.js

Classic script, one global scope. A part adds its pages, its set-up after
drawing and its clicks to the tables of `core.js`: `Object.assign(SYS, …)`,
`Object.assign(VIEWS_AFTER, …)`, `afterSystemPage(…)`, `Object.assign(ACTIONS, …)`.

| Part | Area | Lines |
|---|---|---|
| `core.js` | language, helpers, icons, RPC, state, the tables the parts fill | 289 |
| `ui.js` | dialogs, toasts, tiles or table | 169 |
| `joblog.js` | the log of a cloud or snapshot job | 36 |
| `session.js` | sign-in, share target, polling | 229 |
| `layout.js` | header, menu, status chips | 481 |
| `overview.js` | Overview | 166 |
| `services.js` | Services: Status, Autostart | 94 |
| `shares.js` | Shares, users, groups, vaults | 336 |
| `dnsfilter.js` | DNS filter | 213 |
| `paperless.js` | Paperless | 160 |
| `cloud.js` | Cloud (admin and users) | 315 |
| `media.js` | Media server, remote access for Transmission programs | 162 |
| `ftp.js` | FTP server | 59 |
| `mqtt.js` | MQTT broker, values of the sensors | 140 |
| `snapshots.js` | Snapshots | 201 |
| `devices.js` | Printers, UPS | 154 |
| `scanner.js` | Scanners | 170 |
| `pdfprinter.js` | PDF printers | 125 |
| `me.js` | "My ShareOS" for plain users | 216 |
| `storage.js` | Drives, set-up wizard, USB | 432 |
| `smart.js` | Disk health (SMART) | 203 |
| `quick.js` | Quick links in the main menu | 107 |
| `system-general.js` | System: General, Appearance, Time, Power & reset, Terminal | 508 |
| `system-network.js` | System: Network, HTTPS, dynamic DNS, own CA | 382 |
| `system-firmware.js` | System: Firmware, update flow | 245 |
| `system-messages.js` | System: Messages, Logs | 106 |
| `deviceinfo.js` | System: device info (hidden page `#/deviceinfo`), devtest banner | 69 |
| `firstrun.js` | First-run wizard, recovery mode | 243 |
| `pwa.js` | installed app (PWA) and widget status | 154 |
| `files.js` | File browser | 432 |
| `apps.js` | Apps, store, sources | 514 |
| `events.js` | click and change dispatch, page changes, timers | 88 |
| `start.js` | start | 37 |

## rpc/ → usr/share/rpcd/ucode/shareos.uc

A part has its helper functions first and, below the line `methods`, its ubus
objects in `add_methods({ … })`. ucode knows a function only after its
definition, and methods use helpers of other parts, so `build-parts.sh` joins
all helpers first (in the order of `ORDER`) and all methods after them.
`tests/check-ucode-order.py` checks the result.

| Part | ubus objects / content | Lines |
|---|---|---|
| `core.uc` | imports, shell helpers, cached results, writing files, the method table | 385 |
| `joblog.uc` | the end of the log of a cloud or snapshot job | 19 |
| `storage.uc` | shareos.storage; the SMART values `shareos-smart` keeps | 475 |
| `web.uc` | shareos.ui, shareos.web (language, logo, HTTPS) | 286 |
| `network.uc` | shareos.net | 162 |
| `system.uc` | shareos.system, service, hw, setup | 438 |
| `time.uc` | shareos.time | 171 |
| `accounts.uc` | shareos.accounts, shares, vault shares | 432 |
| `me.uc` | shareos.me | 290 |
| `paperless.uc` | shareos.paperless | 178 |
| `cloud.uc` | shareos.cloud | 314 |
| `devices.uc` | shareos.printer, ups | 106 |
| `scanner.uc` | shareos.scanner | 128 |
| `pdfprinter.uc` | shareos.pdfprinter | 80 |
| `snapshots.uc` | shareos.snapshots | 168 |
| `deviceinfo.uc` | shareos.deviceinfo (hardware facts of a new model) | 23 |
| `apps.uc` | shareos.apps, appstatus | 278 |
| `files.uc` | shareos.files, appfs | 559 |
| `files-jobs.uc` | copy, move and delete in the background: result, progress, stop | 78 |
| `trash.uc` | trash of the file browser | 133 |
| `media.uc` | shareos.dlna, appmedia, media jobs | 349 |
| `ftp.uc` | shareos.ftp | 47 |
| `mqtt.uc` | shareos.mqtt, shareos.appsensors | 57 |
| `torrent.uc` | shareos.apptorrent, tremote | 288 |
| `app-perms.uc` | permissions of apps: appsys, appnet, appvault, appnotify, appdocker, apptuya | 214 |
| `app-services.uc` | apptailscale, appautobrr, appzabbix, appvpn, appsyncthing, dnsfilter | 471 |
| `camera.uc` | shareos.appcamera (IP cameras, permission "camera") | 60 |
| `backup.uc` | shareos.backup, recovery | 336 |
| `notify.uc` | shareos.notify, status, widget | 110 |
| `update.uc` | shareos.update | 140 |
| `end.uc` | returns the method table to rpcd | 3 |

Regular expressions in ucode are POSIX ERE: inside a bracket expression a
backslash does not escape. `[A-Za-z0-9.:\[\]_-]` ends at the `]` after `\[`
and matches nothing useful. Put `]` first (`[]...]`), or match brackets apart –
for an address: `([A-Za-z0-9._-]+|\[[0-9A-Fa-f:.]+\])`.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="branding/header/shareos-header-dark.svg">
    <img src="branding/header/shareos-header-light.svg" alt="ShareOS – A modern system for your NAS" width="100%">
  </picture>
</p>

# ShareOS

ShareOS is a free, open source alternative firmware for discontinued
D-Link ShareCenter NAS boxes that have reached their end of support and
no longer get firmware from the vendor: the DNS-320L, DNS-320 (rev A/B),
DNS-325, DNS-327L, DNS-323 (as *ShareOS Lite*) and the five-bay DNS-1200-05. It is not meant
for devices D-Link still sells or supports, and it is not a D-Link
product – see [Trademarks and disclaimer](#trademarks-and-disclaimer).

It is a fork of [Alt-F](http://sourceforge.net/projects/alt-f) by João
Cardoso. All credit for the original design, the hardware support and
years of work goes to the Alt-F project — see [NOTICE](NOTICE) for its
copyright notice and [COPYING](COPYING) for the GPLv2 terms.

> **Built by an AI.** Apart from importing Alt-F, ShareOS was developed by
> Claude (Anthropic): architecture, all code, builds, tests and docs. Jan
> started the project, made the decisions and tested on the real box.
>
> **Website:** [uniquedroid.github.io/ShareOS](https://uniquedroid.github.io/ShareOS/) – features, downloads, app store and the docs as a wiki. Is ShareOS in your language? [Read its translation](https://uniquedroid.github.io/ShareOS/translate.html) and confirm or correct it.
>
> Timeline with timestamps and screenshots:
> **[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)** ([Deutsch](docs/ENTWICKLUNG.md)).
>
> Testing and installing: [docs/TESTING.md](docs/TESTING.md) ([Deutsch](docs/TESTEN.md)).
> **First sign-in:** `http://<box-IP>/` – a new box has no known password (0.3.0-beta.2+): press the **USB button** on the front (or the reset button briefly, under 5 s; or plug in or remove a USB stick), then choose the password for **root** on the page (also for SSH). Older versions: user **root**, password **shareos**.
> Translating the web interface: [docs/TRANSLATING.md](docs/TRANSLATING.md).

![ShareOS web interface](website/assets/shots/overview.webp)

## Status: public test versions (beta)

**DNS-320L:** the main device, tested on hardware with every release; the white **DNS-320LW** (rev A2) is the same box and uses the DNS-320L files (tested with 0.2.0-beta.20).
**More models** from 0.2.0-beta.3: DNS-320 rev B, DNS-325 rev A, DNS-320 rev A – built; the DNS-325 rev A1 boots from flash (from 0.2.0-beta.9) and its buttons work (from 0.2.0-beta.10), the DNS-320 rev A1 is tested ([#185](https://github.com/UniqueDroid/ShareOS/issues/185)), the DNS-320 rev B has a first test report ([#314](https://github.com/UniqueDroid/ShareOS/issues/314)); more testers wanted: [docs/DEVICES.md](docs/DEVICES.md). A new model starts with a **devtest image** (root / `shareos`, no claiming) and the **device info** page `http://<box>/deviceinfo`, which collects what is needed to add it (0.3.0-beta.17).
**DNS-1200-05** (ShareCenter Pro 1200, five bays, Cavium OCTEON) from 0.3.0-beta.20: installed through D-Link's own web interface, settings kept in its flash, updates from ShareOS into the second bank; tested on a rev A1, also the update from ShareOS; see [below](#install-on-the-dns-1200-05). From 0.3.0-beta.21 the store has system apps built for it (all but *Printer*, *autobrr* and *Syncthing*) and *Cloud*; apps live on the apps drive there, as its flash holds only the settings – *Cloud* and system apps such as nano installed and running on the rev A1.
**DNS-327L** (Armada 370, 512 MB) from 0.4.0-beta.7: a kernel of its own, otherwise the system of the DNS-320L. One user's box runs it from its flash and takes updates from ShareOS ([#61](https://github.com/UniqueDroid/ShareOS/issues/61)); it was installed there over the serial console – **the way through the web interface of D-Link or Alt-F has not been tried yet**, see [docs/DEVICES.md](docs/DEVICES.md).
**DNS-323** (64 MB RAM, 8 MB flash): *ShareOS Lite* (beta, in the releases from 0.4.0-beta.1 on) – kernel and start system in the flash, the system on a volume of the disk. It was tested on one rev B1; two owners run it on a rev C1 from the disk (0.4.0-beta.4, [#307](https://github.com/UniqueDroid/ShareOS/issues/307)), an update that writes the flash is untested there; rev A1 is untested; the guide for owners is [docs/DNS-323.md](docs/DNS-323.md) ([Deutsch](docs/DNS-323-ANLEITUNG.md)), what was checked is in [docs/DEVICES.md](docs/DEVICES.md#shareos-lite-d-link-dns-323).

ShareOS runs from flash on the DNS-320L (kernel, initramfs and the system in
UBI with a persistent overlay for settings and packages). Test releases
(`v0.4.0-beta.x`, before that `v0.3.0-beta.x`, `v0.2.0-beta.x` and `v0.1.0-beta.x`; pre-releases, for test devices
only) are published on
[GitHub Releases](https://github.com/UniqueDroid/ShareOS/releases); a running
ShareOS updates itself from there.

ShareOS is built on a current, maintainable base while keeping what made
Alt-F easy to use: the stock U-Boot and the stock flash layout.

## Install – from Alt-F or the D-Link firmware

No serial console, no soldering; the data on the disks is not touched.
Details and troubleshooting: [docs/SWITCHING.md](docs/SWITCHING.md) ([Deutsch](docs/UMSTIEG.md)).

1. From the [latest release](https://github.com/UniqueDroid/ShareOS/releases) download the two files with **your model's name** (DNS-320L: `DNS-320L-rev-Ax`; other models: [docs/DEVICES.md](docs/DEVICES.md)):
   `ShareOS-<version>-<model>.bin` and `ShareOS-<version>-<model>.sysupgrade.tar`.
2. Keep the `.bin` of your current firmware (e.g. Alt-F) for the way back.
3. Copy the `.sysupgrade.tar` to a USB stick (FAT32, exFAT or ext4) and plug it into the box.
   Without a stick the box downloads it from GitHub (network cable, DHCP).
4. Flash the ShareOS `.bin` on the **firmware page of Alt-F or of the D-Link interface**. Do not cut the power.
5. The box restarts and installs the system from the stick (**orange USB LED blinks fast**, a few minutes), then restarts once more into ShareOS.
6. Open `http://<box-IP>/` (or `http://<device-name>.local/`), press the **USB button** on the front (or the reset button briefly) to claim the box, choose the password for **root** and follow the setup wizard (versions before 0.3.0-beta.2: **root** / **shareos**); add your disks under **Storage** – the data stays.

Updates afterwards: **System → Firmware** (from GitHub, or the `.sysupgrade.tar` as a file).

## Install on the DNS-1200-05

No serial console needed; the data on the disks is not touched. Details:
[docs/DEVICES.md](docs/DEVICES.md#cavium-octeon-d-link-dns-1200-05).

1. From the [latest release](https://github.com/UniqueDroid/ShareOS/releases) download `ShareOS-<version>-DNS-1200-05-rev-Ax.bin`.
2. In D-Link's web interface: **System Management → Firmware Upgrade**, choose the `.bin`, **Apply**. The box restarts by itself into ShareOS (same IP address).
3. Open `http://<box-IP>/`, then **plug in or remove a USB stick** (or hold the reset button for 6–7 seconds until the display shows "Reboot System"), choose the password for **root** and follow the setup wizard.

> **D-Link's firmware stays in the second bank – until the first update.**
> Until then, `shareos-bank switch` (SSH) and a restart bring D-Link back.
> **The first update from ShareOS (System → Firmware) writes that second bank:
> D-Link's firmware is gone from the flash afterwards.** Later updates switch
> between two ShareOS versions; a new version that does not come up falls
> back to the previous one by itself.

## Back to Alt-F (or the D-Link firmware)

1. In ShareOS: **System → Firmware → Install firmware file** → choose the Alt-F `.bin` → **Install**. ShareOS checks the file (format, checksums, device) and reads it back after writing.
2. **Restart**: Alt-F starts, at the same IP address.
3. Flash the same Alt-F `.bin` once more on Alt-F's firmware page to get its add-on packages back.
4. To the D-Link firmware: from Alt-F, as with Alt-F itself ([docs/SWITCHING.md](docs/SWITCHING.md)).

If ShareOS does not start, U-Boot starts the D-Link rescue system ("mini firmware"), from which Alt-F can be flashed.

## Features

Version in brackets = first release with the feature.

**Storage**
- Setup wizard: one disk, two separate disks, a mirror (RAID 1), RAID 0 or JBOD (mdadm; RAID 0/JBOD from beta.9), optional swap partition per disk
- Take over disks with data from Alt-F or the D-Link firmware as they are, nothing erased (Storage → Drives → *Take over*, 0.2.0-beta.17)
- File system per volume: **ext4** (recommended: owners, storage limit per user, personal folders, apps), **Btrfs**, **exFAT**, **NTFS** (beta.7), **ext3**, **ext2**, **FAT32** (beta.9); checked before mounting (ext3 and ext2 from 0.4.0-beta.5)
- Share rights are also set as POSIX ACLs on the share folders (ext4, Btrfs), so every program of a user is held to them, not only SMB (0.2.0-beta.6)
- **Snapshots:** dated states of shares, personal folders or whole drives on another drive (hourly to weekly, hard links like rsnapshot, keep the last N plus days/weeks/months), restore with the file browser (0.2.0-beta.6); a log that fills while the job runs, to download (0.4.0-beta.7; cloud jobs too)
- SMART values and health, disk standby, RAID status with sync progress, repair a mirror with a new disk (beta.9), mount/unmount/remove volumes
- **Disk change:** move everything from an old drive to a new one – shares, personal folders, app area – with progress, cancel and resume, then switch over in one step; the new disk can be in the second bay or a USB case (0.3.0-beta.16, on the box from 0.3.0-beta.18)
- Disk health page: rating with reasons, SSD life left, all SMART attributes, short/long self-tests by hand or by schedule (0.2.0-beta.12)
- **USB sticks and disks:** mounted at `/mnt/usb-<name>` when plugged in (FAT32, exFAT, NTFS, ext4, Btrfs), **Safely remove**, **Format** with exFAT, FAT32, NTFS or ext4 (beta.7); a USB disk that was taken over as a volume is mounted as that volume, once (0.3.0-beta.24)

**Shares, users, files**
- USB printers in the network: current printers without a driver (IPP over USB: AirPrint, Mopria, Windows), scanning over the network (eSCL), older printers over port 9100 (system app "printer", 0.2.0-beta.18)
- PDF printers: the box appears as a printer in the network, and what is printed to it is saved as a PDF in a share, a personal folder or a Paperless inbox – up to eight printers, each with a name and a place of its own, without a driver from Windows, macOS, Linux, ChromeOS, iPhone, iPad and Android (system app "pdfprinter", 0.4.0-beta.6)
- USB scanners: older flatbed scanners such as the Canon CanoScan LiDE work again without a driver on the computer – over the network (eSCL/AirScan: Windows 10/11, macOS, Mopria) or with a *Scan* button straight into a share or a Paperless inbox (system app "scanner", 0.4.0-beta.5)
- Scanners in the network: the *Scan* button also works with multifunction printers that scan over the network (eSCL/AirScan) – no driver, no app; found by themselves or added by address (0.4.0-beta.5)
- UPS over USB: charge and runtime, messages on a power failure, clean shutdown on battery (low battery, a percentage or minutes), other computers over the network (system app "nut", 0.2.0-beta.18)
- SMB 2/3 (ksmbd) and NFS v4 shares with read/write permissions per user and group, guest access optional; the crypto engine of the SoC computes the SMB 3 signatures (about three times as fast, 0.2.0-beta.17); compatibility mode up to SMB 2.1 for difficult clients (0.2.0-beta.17); named streams, so the iOS Files app can write (0.2.0-beta.19); every personal folder is its own share `\\box\<account>`, for that account only (0.3.0-beta.14); an NFS share on a personal folder acts as its account (0.3.0-beta.14); a switch for cameras, TVs and scanners that look for a NAS by NetBIOS only (0.4.0-beta.7)
- Vault shares: locked and invisible in the network, unlocked by a user with their password for some minutes – only for them – and locked again automatically; protects confidential folders from ransomware on mapped PCs (0.3.0-beta.5)
- Users and groups; one account for shares, web interface and apps; storage limit per user (ext4); import of Alt-F users with their passwords
- "My ShareOS": users with web access manage their own password, look, shares, storage, cloud and Paperless
- File browser in the web interface: admins for all drives and USB drives, users for their personal folder and the shares they have rights to (enabled per user; read-only shares stay read-only, also for apps); upload/download with progress, drag and drop, large files; trash per folder with restore and automatic emptying (0.2.0-beta.12); copy/cut and paste, also between drives, shares and the personal folder (0.3.0-beta.2)

**Apps and integrations**
- APPS area with a store from [ShareOS-Apps](https://github.com/UniqueDroid/ShareOS-Apps) – 43 web apps for files and office, media, network, security, development and everyday life: one-click install/update with SHA-256 check, the official catalog signed (0.3.0-beta.16, checked on the box from 0.3.0-beta.19), own `.sapp` packages, more catalogs, visibility per user/group; apps run on their own port (8081/8444) (beta.6); apps new to the box marked *New*, with a counter on the store tab (0.4.0-beta.3)
- App permissions: scheduled tasks (`cron`) as a restricted app user, schedule editable in the interface (beta.7)
- Open files from the file browser in apps (e.g. Webpad), save back; app SDK and ShareOS look for apps (`/_shareos/theme.css`, `/_shareos/app.js`), apps inside the interface (permission `embed`) (beta.9)
- App permission `files`: apps work with the folders of the box with the user's rights – ShareCommander (two-pane file manager), Webpad saves on the box; music and videos stream with seeking (beta.11)
- System apps: native programs for the terminal from the store – nano, htop (0.2.0-beta.1); strace, iperf3 (0.2.0-beta.2); bash (0.2.0-beta.5); store in sections with search (0.2.0-beta.5)
- Feature lock 0.2.0-beta.2: faster interface (results kept between requests, store refresh in the background), smaller system without OpenSSL, GIO and unused tools
- App data per account in the browser, file dialog of the box for apps (WinWeb Player plays music from the box) (0.2.0-beta.1)
- Cloud sync with rclone (Nextcloud/WebDAV, S3, SFTP, Google Drive …) for the device and per user, with schedule and bandwidth limit (beta.4); a subfolder of a share as the local folder, picked in a folder browser (0.3.0-beta.2); a module from the store since 0.3.0-beta.5
- Paperless-ngx: inbox folders per user or shared (e.g. for a scanner), upload through the Paperless API (beta.4); a module from the store since 0.3.0-beta.3 – the tab is there only when it is installed
- DNS filter with AdGuard Home (module from the store, 0.3.0-beta.4): the box answers the network's DNS and blocks ads, trackers and malicious sites, encrypted to the internet; about 40 MB of RAM with the default list; the interface over HTTPS, the box keeps its local name, own local entries (name → IP) on the tab (0.3.0-beta.5); the web interface does not wait for it, and a box with little memory is warned (0.4.0-beta.8)
- Installable as an app (PWA), status address for widget apps (beta.4)
- "Share with" on Android: the installed app saves shared photos, files and links into `Geteilt` in the personal folder (0.2.0-beta.11)
- Remote access with Tailscale (system app `tailscaled`, starts by itself, admins only, permission `tailscale` for apps): the box in a tailnet without port forwarding, also behind DS-Lite (0.2.0-beta.7)
- Monitoring with Zabbix (system app `zabbix-agent`): the classic C agent in active mode, a few MB of memory, no open port, encrypted with PSK; SMART of every disk, RAID state, box temperature and fan as items with a Zabbix template – see [docs/MONITORING.md](docs/MONITORING.md) (0.2.0-beta.15); apps can set it up (permission `zabbix`, admins, 0.2.0-beta.20)
- Folders in sync with PCs and phones without a cloud: Syncthing per user (system app `syncthing`, app Syncthing, permission `syncthing`), only the user's own folders, no open web port (0.2.0-beta.20)
- Download automation with autobrr (system app, one for the box, admins only, permission `autobrr` for apps): IRC announces and RSS feeds, matching torrents go to the Transmission of a chosen account (0.2.0-beta.9)
- Apps keep their data on the box also for accounts without file access: a private folder per app and account (0.2.0-beta.9)
- Admins get a personal folder for apps too (their home, for root `home/root` on the apps drive), so app data no longer lands at the top of a drive (0.2.0-beta.10)
- App permissions `sysinfo`, `netcheck`, `docker` and `tuya` (admins only): SysMon, HomePing, DockerDeck and TuyaPulse show real data – the box's values, checks from the box, Docker hosts of the homelab, Tuya devices locally without the cloud (0.2.0-beta.11)
- App permission `notify`: apps send messages through the box's notifications (web interface, e-mail, push) – from their scheduled tasks with `shareos-app-notify`, from the browser with `ShareOS.notify` (admins); at most 20 an hour per app (0.2.0-beta.12)
- App permission `vault`: `ShareOS.vault` lists, unlocks and locks the user's vault shares (0.3.0-beta.5)
- IP cameras without a cloud ([#226](https://github.com/UniqueDroid/ShareOS/issues/226)): the system apps `mediamtx` and `go2rtc` relay the cameras' RTSP streams unchanged to browsers (WebRTC, HLS) and players; MediaMTX also records into a share and deletes after days or by size. A viewer account from the home network, Tailscale or a VPN only; admins set it up with an app (permission `camera`, `ShareOS.camera`) (0.3.0-beta.21); Xiaomi cameras (Mi Home) with `go2rtc` – these need the internet and a Xiaomi account, for now set up over SSH (0.4.0-beta.8)
- Apps copy and move with progress and can cancel (`onProgress`), upload files of any size (`ShareOS.fs.upload`) and know their own version (`ShareOS.appInfo()`, `data-sos-version`); an app update is never run from an old browser copy (0.3.0-beta.14)
- The header shows the signed-in account next to the clock; apps installed from an uploaded package are marked "uploaded" (0.3.0-beta.15)
- File dialog of the apps with the personal folder and the user's shares, also for accounts without file access (0.2.0-beta.11)
- System apps declare their service in `app.json` (`"service"`), ShareOS starts and stops it through the firmware's controller; how to submit a system app: `sysapps/README.md` (0.2.0-beta.9)
- Large system apps on the apps drive (link in `/opt`), the flash stays free (0.2.0-beta.7); the store offers a system app only for the box's processor and checks its programs before installing; on the DNS-1200-05 every app goes to the apps drive (0.3.0-beta.21)
- FTP server (vsftpd as a system app): the shares and the personal folder with the account's name and password and the same rights as over SMB, FTP over TLS, only from the local network and VPNs (0.4.0-beta.1); on or off per share, also FTP-only shares (0.4.0-beta.4)
- MQTT broker (Mosquitto as a system app) for sensors and the smart home: a name and a password per device, a sensor may only send its own values, lines for ESPHome to paste, history of the values for web apps – with graphs in the app *SensorBoard* (0.4.0-beta.5), also for a dozen sensors and more (0.4.0-beta.8)
- Time Machine (experimental, 0.4.0-beta.5): a share switched on for it takes the backups of a Mac over SMB and shows up there by itself; not on the DNS-323
- Media server (DLNA/UPnP AV, MiniDLNA as a system app): TVs and players play music, videos and pictures from chosen shares (0.2.0-beta.6) or subfolders of them (0.3.0-beta.2)
- VPN for the box in both directions (OpenVPN as a system app, app NetTunnel, admins only): as client with cleaned profiles, as server with its own CA and a ready-made profile per device; status chips of services and apps in the header (0.2.0-beta.6)
- WireGuard in the kernel (system app `wireguard`, app NetTunnel): devices connect to the box with a ready-made configuration, or the box connects to an endpoint ([#230](https://github.com/UniqueDroid/ShareOS/issues/230), 0.3.0-beta.20)
- Transmission with own torrents per user: system app `transmission-daemon`, app permission `torrent`; apps bring the system apps they need (`"requires"`) (0.2.0-beta.4); lighter defaults for the small CPU (fewer peers, download queue, µTP off, lower priority, 0.2.0-beta.20); a watch folder for .torrent files, set by the app (0.2.0-beta.20); an own peer port per account, set by the app, for port forwarding (0.3.0-beta.1); remote access for Transmission programs on the PC or phone (Transmission Remote GUI, Transmissionic …) with a separate password per user, home network and VPN only, switched on under *Services → Torrents* (0.3.0-beta.6)
- Media jobs: FFmpeg as a system app, app permission `media` – convert audio, change the container of videos, cut, in the background with the user's rights (MediaTranscoder) (0.2.0-beta.5)

**Firmware and system**
- Online updates from GitHub Releases: checked every 6 hours, SHA-256 verified, progress for download, check and installation (beta.1); releases are signed and the box installs nothing from GitHub without a valid signature (0.3.0-beta.10); *Check now* runs in the background and keeps the web interface usable on slow boxes (0.4.0-beta.2)
- First installation from the Alt-F or D-Link web interface: the `.bin` fetches the system from a USB stick or from GitHub (beta.7; tested on real hardware, step by step: [SWITCHING.md](docs/SWITCHING.md) · [UMSTIEG.md](docs/UMSTIEG.md))
- Back to Alt-F (or any D-Link `.bin`) from the firmware page, checked and read back (beta.7)
- First-run assistant, network settings with automatic rollback (both ports of the DNS-1200-05, 0.3.0-beta.24), name via mDNS (`<name>.local`), fallback address `192.168.0.32` without DHCP
- HTTPS with a self-signed certificate that follows name and IP, own certificate possible; own certificate authority for the home network and Let's Encrypt over DNS (0.2.0-beta.18)
- Dynamic DNS: DuckDNS, dynv6, Cloudflare, No-IP or any dyndns2 address, IPv4 and IPv6 (0.2.0-beta.18)
- Power schedule: switch off and on per weekday (switching on through the wake-up alarm of the DNS-320L/320 rev B/327L; 0.2.0-beta.15; switching off works from 0.2.0-beta.17, the overview shows the date of the next switch-on)
- Start log: the logs of the last 3 starts are kept on the flash (System → Logs → *Start log*), so a box that was unreachable after a start can be looked into afterwards (0.2.0-beta.15)
- Reset button: access reset (5–10 s: network, root password, certificate) or factory reset (≥ 15 s), USB button removes USB drives (beta.9) or copies them into a dated folder (0.2.0-beta.12); the buttons work again on the DNS-320L and DNS-325 (0.2.0-beta.10)
- Messages: RAID, volumes, temperature, SMART, updates, failed cloud jobs and app tasks – in the interface, by e-mail (SMTP) and push (ntfy, Gotify, webhook) (beta.9), Telegram bot (beta.12); the chip in the header can be switched off (0.4.0-beta.6); in the language of the box (0.4.0-beta.7)
- Terminal in the browser (System → Terminal, root shell, beta.12); Apps can be switched off (beta.12); Paperless, Cloud and the DNS filter are modules from the store (0.3.0-beta.3 … beta.5), their tabs can be hidden (0.4.0-beta.6)
- Services with autostart, fan curve and LEDs, the fan can stop while the drives sleep (0.4.0-beta.7), logs, settings backup and restore (JSON, optionally AES-256; recovery mode picks users, shares, services, apps, certificate and own CA), messages that can be closed
- Look: light/dark/system, eight accent colours (blue, teal, green, orange, red, violet, grey, white; 0.3.0-beta.6), style Classic or Glass (translucent panes, also for apps; 0.3.0-beta.17; Glass on a new box since 0.4.0-beta.7), tiles or tables, per user; up to three quick links in the main menu (0.4.0-beta.5); Appearance page in two columns on wide screens (0.2.0-beta.10)
- Three views of the interface – Classic, Desktop and Sidebar – on every box (0.4.0-beta.6), chosen per browser under *System → Appearance → Views* or in the settings of *My ShareOS*; the choice is also on the login page and in the header, unless switched off there
- Sidebar view (0.4.0-beta.6): the pages of the classic view with the menu at the side and one bar at the top
- Desktop view (0.3.0-beta.5; up to 0.4.0-beta.5 a module from the store): the interface as a desktop in the browser – icons, start menu with search, windows to move, resize and snap, bar with CPU/RAM/network and messages, control panel with categories, own wallpaper from the box; layout per account; a right-click menu of its own on the desktop and its icons (0.3.0-beta.22); the classic view stays
- FAV APPS: favourite apps per account as an icon bar above the overview status, the installed apps and in *My ShareOS* (with names or icons only, 0.2.0-beta.10)
- *My ShareOS*: tab *Settings* with look and password, storage as a table per drive with own use, limit and free space (0.2.0-beta.11)
- 11 languages: English, German, Chinese, Hindi, Spanish, French, Arabic (right to left), Bengali, Portuguese, Russian, Greek (beta.7; more: [docs/TRANSLATING.md](docs/TRANSLATING.md)). Only English and German are written and read by people: the other nine were translated by a machine, the list of languages marks them with a `*`, and corrections by native speakers are very welcome (the files are `po/<code>.po`, for Poedit or any gettext editor); the box's error messages translated too (0.3.0-beta.23; those of the tools from 0.4.0-beta.7)
- Time: time zone, NTP on/off with own servers (e.g. the router), sync now, set the clock by hand; the battery clock follows (beta.7)
- SSH/SFTP (Dropbear), rescue system in the initramfs (SSH after pressing the USB button, flash tools)

## D-Link firmware, Alt-F and ShareOS compared (DNS-320L)

| | D-Link firmware (ShareCenter) | Alt-F | ShareOS |
|---|---|---|---|
| Last release | 1.11 (last version listed for CVE-2024-3273); product end of life | 1.0 (Oct 2017); trunk r3935 (basis of ShareOS) | 0.4.0 betas (2026), updated continuously |
| Linux kernel | 2.6.31 ¹ | 3.10.32 (0.1RC4, 2014), 4.4.86 (1.0), 4.14.268 (trunk) | **6.18 LTS** |
| Boot loader | Marvell U-Boot 1.1.4 | stock U-Boot (unchanged) | stock U-Boot (unchanged, never written) |
| Build system / toolchain | D-Link GPL sources, uClibc ¹ | buildroot 2009.08 fork, GCC 7.4, uClibc-ng 1.0.44 (trunk) | buildroot 2026.08.3 (`BR2_EXTERNAL`), GCC 15.3, musl 1.2.6 |
| System layout | own image formats | squashfs/jffs2, packages in the flash or on disk | squashfs in UBI + UBIFS overlay for settings and packages |
| SMB | Samba 3.x, SMB1 ¹ | Samba 3.6.25: SMB1 and SMB2 (1.0); Samba 4.15 as an optional package | ksmbd (in the kernel): SMB 2.1/3 |
| NFS | ¹ | nfs-utils | NFS v4 (nfs-utils 2.8) |
| SSH | none (only via fun_plug workarounds) | Dropbear (OpenSSH as a package) | Dropbear 2026.91, SFTP |
| Web interface | ShareCenter UI | BusyBox httpd + shell CGIs | uhttpd + ubus/rpcd (ucode), new interface, light/dark, per user |
| Configuration | own config files | many scattered files | UCI (OpenWrt style), backup/restore as JSON |
| Updates | manual upload of a `.bin` | manual upload of a `.bin` | online from GitHub Releases, verified, every 6 h checked |
| File systems | ext3/ext4; FAT32/NTFS via FUSE ¹ | ext2/3/4, FAT, NTFS (ntfs-3g), btrfs, LVM2 | ext4, Btrfs, exFAT, NTFS (kernel ntfs3), FAT32 |
| RAID | own metadata format ¹ | mdadm (RAID 0/1/5, JBOD), LVM | mdadm RAID 1 (mirror), RAID 0, JBOD |
| USB drives | mounted ¹ | mounted on plug-in | mounted on plug-in, safely remove, format (4 file systems) |
| Users and rights | users, groups, quota ¹ | users, groups, quota | users, groups, rights per share, storage limit per user, users with their own web area |
| Extensions | add-ons (discontinued) | ipkg packages with a web page | app store (ShareOS-Apps): web apps on their own port, system apps (nano, htop, strace, iperf3, bash, Transmission, FFmpeg, MiniDLNA, OpenVPN, WireGuard, Tailscale, autobrr, Syncthing, AdGuard Home) |
| Cloud / documents | – | – (single packages) | rclone cloud sync, Paperless-ngx inbox |
| HTTPS | ¹ | self-signed or Let's Encrypt | self-signed (follows name/IP) or own certificate |
| Security | unpatched remote code execution (CVE-2024-3273, CVE-2024-3274); D-Link advises to retire the devices | last release 2017; old kernel and Samba | current kernel and libraries, updates via GitHub |
| Install | factory | `.bin` via the D-Link/Alt-F web page | `.bin` via the D-Link/Alt-F web page + system from USB stick/GitHub, or serial console; back to Alt-F from the web page |

¹ Details of the D-Link firmware are taken from vendor pages and community
reports and were not checked on a box. Alt-F data from its release notes
(`legacy/alt-f/NEWS`) and its build configuration (branch
[`alt-f-reference`](https://github.com/UniqueDroid/ShareOS/tree/alt-f-reference)). Sources:
[CVE-2024-3273](https://cve.circl.lu/vuln/cve-2024-3273),
[D-Link storage security notice](https://www.dlink.com/de/de/support/storagesecurity),
[DNS-320L boot loader banners](https://hackaday.io/project/179084-rebuilding-the-linux-for-dns-320l-nas).

**Installing:** flash the ShareOS `.bin` from the Alt-F or D-Link firmware
page; ShareOS then installs its system from a USB stick or from GitHub by
itself (since 0.1.0-beta.7, tested on the DNS-320L). The way over the
serial console (TFTP boot) stays available. **Back to Alt-F** works from the
ShareOS firmware page. Details: [docs/TESTING.md](docs/TESTING.md),
[docs/HARDWARE-DNS320L.md](docs/HARDWARE-DNS320L.md). The backend can be run on
a build host with qemu (`tests/run-stack-qemu.sh`), the web interface with
sample data via `tests/mock-ubus.py`.

## Roadmap

- Hardware tests of the current betas, then a public beta
- More native apps in the same store: system apps for the terminal (0.2.0-beta.1), Transmission (0.2.0-beta.4), FFmpeg (0.2.0-beta.5), the media server MiniDLNA and OpenVPN (0.2.0-beta.6), Tailscale (0.2.0-beta.7), autobrr (0.2.0-beta.9) and Syncthing (0.2.0-beta.20) are there
- More of the app platform: "open with" defaults per file type
- Storage: **LVM2**; RAID 5 only makes sense with three or more disks (the DNS-320L has two bays)
- More devices: hardware tests of the DNS-320 rev B and of the ways to install the DNS-327L ([#61](https://github.com/UniqueDroid/ShareOS/issues/61))

## Layout

```
configs/                 buildroot defconfigs (shareos_<board>_defconfig)
board/dlink/dns320l/     device tree, kernel fragment, rootfs overlay, image scripts
package/                 ShareOS buildroot packages
src/alt-f-utils/         Alt-F device tools (MCU daemon, dns323-fw, sysctrl)
patches/                 hashes/patches for buildroot packages
src/shareos-core/        backend: rpcd ucode plugin, updater, UCI defaults, init scripts
sysapps/                 system apps (native programs and services) for the store
tests/                   host and emulator tests (updater, network, users/shares, storage, cloud/Paperless, qemu stack), UI mock
scripts/                 helper scripts
legacy/                  two files of Alt-F the code refers to; the whole tree is in the branch alt-f-reference
```

## Apps: where to submit what

- **Web apps** (HTML/JS, run in the browser, use the app SDK) →
  [ShareOS-Apps](https://github.com/UniqueDroid/ShareOS-Apps).
- **System apps** (native programs for the box, and services/daemons) → here,
  in [`sysapps/`](sysapps/README.md): they are built with the firmware's
  toolchain, and a service needs its controller in the firmware. The README
  there has an example of each kind.

## Building

See [docs/BUILD.md](docs/BUILD.md). In short:

```sh
make dns320l
# -> output/dns320l/images/ShareOS-<version>-DNS-320L-rev-Ax.bin
```

## License

ShareOS is free software under the
[GNU General Public License, version 2](COPYING). It is a fork of Alt-F;
the copyright notice of the Alt-F project is in [NOTICE](NOTICE). The
programs the firmware is built from (the packages of buildroot, the apps)
keep their own licenses.

## Trademarks and disclaimer

ShareOS is an independent, non-commercial open source project. It is
**not affiliated with, endorsed by, sponsored by or supported by D-Link**.

- *D-Link* and *ShareCenter* are trademarks or registered trademarks of
  D-Link Corporation and its subsidiaries. Model names such as DNS-320L,
  DNS-320, DNS-325, DNS-327L and DNS-1200-05 belong to their owner. They are used
  here only to say which devices ShareOS runs on.
- ShareOS is meant for devices that have reached their **end of support**
  and no longer get firmware updates from the vendor. It is not a
  replacement firmware for products D-Link currently sells or supports.
- Installing ShareOS replaces the vendor's firmware. You do that at your
  own risk; the software comes **without any warranty** (see
  [COPYING](COPYING)). Do not ask D-Link for support for a box that runs
  ShareOS.

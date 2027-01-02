# Testing and installing ShareOS (DNS-320L)

*Deutsche Version: [TESTEN.md](TESTEN.md)*

As of 2026-10-18, ShareOS is in its **test phase**. There are two ways to
install it:

- **Way A – from the Alt-F or D-Link firmware page** (no serial console, from
  0.1.0-beta.7 on). Tested on real hardware (there and back, 20 Oct 2026) –
  step by step in [SWITCHING.md](SWITCHING.md).
- **Way B – over the serial console** (header JP1, three soldered wires, see
  [HARDWARE-DNS320L.md](HARDWARE-DNS320L.md)): tested, steps 1–3 below.

Once ShareOS is installed, updates go through the web interface. Going back to
Alt-F works from the web interface too (see [Back to Alt-F](#back-to-alt-f)).

## Way A: from the Alt-F or D-Link firmware page

From the GitHub release you need:

- `ShareOS-<version>-DNS-320L-rev-Ax.bin` (kernel and boot system, about 3.3 MB)
- recommended: `ShareOS-<version>-DNS-320L-rev-Ax.sysupgrade.tar` on a USB
  stick (FAT32, exFAT or ext4; top folder or folder `shareos`). Without a
  stick the box downloads the bundle from GitHub itself – the network cable
  must be plugged in and the router must hand out an address (DHCP).

1. Plug the USB stick with the bundle into the box (if you have one).
2. In the Alt-F (or D-Link) web interface, select the ShareOS `.bin` on the
   firmware page and flash it. Alt-F only writes the kernel and boot system.
3. The box restarts. ShareOS notices that there is no system in flash yet and
   installs it: from the USB stick, otherwise from GitHub (the checksum is
   verified; a download must carry the project's signature). The **orange USB LED blinks fast**; this takes a few minutes.
   Alt-F's extra packages in flash are replaced.
4. The box then restarts on its own – now with ShareOS. Continue with
   [4. Web interface](#4-web-interface).

If the installation fails (no stick, no network, damaged bundle), the box
stays in **rescue mode** (orange USB LED blinks slowly). The reason is on the
serial console and, over SSH (`ssh root@<ip>`, password `shareos`), in
`/tmp/firstinstall.err`; the log is `/tmp/firstinstall.log`. Fix: copy the
bundle to a USB stick, plug it in, switch the box off and on again.

## Way B: over the serial console

### What you need

- the update bundle `ShareOS-<version>-DNS-320L-rev-Ax.sysupgrade.tar` from a
  GitHub release
- a USB-TTL adapter (3.3 V) on JP1: pin 4 = box TX, 3 = GND, 1 = box RX; leave
  pin 2 (3.3 V) unconnected. Settings: 115200 8N1
- a PC with a TFTP server, for example `dnsmasq`

### Connecting the serial console (three soldered wires)

JP1 sits next to the USB port and is not populated. A pin header cannot simply
be pushed in: the holes are still filled with solder and would have to be
cleared first (desoldering wick or pump). It is easier to solder three wires
(TX, RX, GND) straight to the pads and leave the 3.3 V pin free. Pin 1 is the
square pad (arrow on the board); there is a gap between pin 1 and pin 2.

| JP1 pinout | What it looks like connected |
|---|---|
| ![JP1 pinout](images/hw-jp1.jpg) | ![JP1 with wires](images/hw-jp1-kabel.jpg) |

| Setup with a USB-serial adapter | Board overview |
|---|---|
| ![Setup](images/hw-seriell-aufbau.jpg) | ![Board](images/hw-platine.jpg) |

On the PC: `screen /dev/ttyUSB0 115200` (or PuTTY/minicom). The adapter must be
set to **3.3 V** – 5 V can damage the box. TX and RX are crossed: the adapter's
TXD goes to pin 1 (box RX), RXD to pin 4.

## 1. Prepare the PC

```sh
sudo mkdir -p /srv/tftp && sudo rm -f /srv/tftp/*
sudo tar xf ShareOS-*.sysupgrade.tar -C /srv/tftp
cd /srv/tftp && sha256sum -c SHA256SUMS
sudo dnsmasq --no-daemon --port=0 --enable-tftp --tftp-root=/srv/tftp --tftp-single-port
```
The PC's firewall must let UDP port 69 through, for example
`sudo ufw allow from <net>/24 to any port 69 proto udp`.

## 2. Boot from RAM (writes nothing)

Power the box on and immediately type **space, 1, space, 1 …** until
`Marvell>>` appears. Then:
```
setenv ipaddr <free ip>
setenv serverip <pc ip>
setenv netmask 255.255.255.0
setenv bootargs shareos.netroot=<pc ip>
tftpboot 0xa00000 uImage
tftpboot 0xf00000 urootfs
bootm 0xa00000 0xf00000
```
Never type `saveenv`. Log in as `root` / `shareos`. Run `shareos-check` to
check the hardware.

## 3. Write the system to flash

On the box, still in the network boot from step 2:
```sh
shareos-install-ubi tftp://<pc ip>/rootfs.squashfs --yes
shareos-flash-boot tftp://<pc ip> --yes
```
- The first command writes the system to the `image` partition. This
  replaces Alt-F's extra packages; Alt-F itself still boots.
- The second command writes the kernel and initramfs. It first backs up
  Alt-F's partitions to `/root/boot-backup`. Copy that backup to your PC:
  `scp -O -r root@<ip>:/root/boot-backup .`

Then `reboot`: the box starts ShareOS on its own.

## 4. Web interface

Open `http://shareos.local` (or `http://shareos.fritz.box`, `http://<ip>`) and
log in as `root` / `shareos`. Change the password right away under
**System → General**.

- The box gets its address by **DHCP** from the router and registers its name there.
- Via **mDNS** it also answers as `<name>.local` (Windows 10/11, macOS, iOS, Android, Linux).
- If no DHCP server answers (box connected straight to a PC), it takes the **fallback address `192.168.0.32`** after about 15 s. Set the PC to e.g. `192.168.0.10/24`. As soon as a DHCP server answers, the box switches by itself.
- The self-signed HTTPS certificate names the hostname, `<name>.local` and the current IP. After a change it is reissued (the browser asks once more).

## 5. Updates

- **Automatically:** the box looks at GitHub every 6 hours. A new release shows up at the top as **UPDATE … available** once GitHub has built the update bundle (about 45 minutes after publishing).
- **From the web interface:** System → Firmware → *Check now*. For test
  versions, choose the **Beta** channel.
- **By hand**, with a bundle on the box:
  ```sh
  cd /tmp && mkdir u && tar xf ShareOS-*.sysupgrade.tar -C u
  shareos-flash-boot /tmp/u --yes
  mkdir -p /overlay/upgrade && cp /tmp/u/rootfs.squashfs /overlay/upgrade/
  cd /overlay/upgrade && sha256sum rootfs.squashfs > rootfs.squashfs.sha256 && echo <version> > version
  sync && reboot
  ```
  During boot the console shows `upgrade: installing system … done`.

Settings and installed packages are kept across updates.

**Versions up to 0.1.0-beta.1:** curl does not find the CA certificates there,
and the check against GitHub reports "certificate is not correctly signed".
Run this once on the box, then the update works (not needed from 0.1.0-beta.2):
```sh
echo 'cacert = /etc/ssl/certs/ca-certificates.crt' > /root/.curlrc
```

## 6. Network

A static IP can be set under **System → Network**. The change takes effect at
once; the box then waits 2 minutes for a confirmation from the new address.
The web interface opens the new address itself and confirms. Without a
confirmation (typo, wrong network) the box restores the old settings. Last
resort: factory reset (DHCP) from the serial console with
`shareos-factory-reset --yes`.

## 7. Shares and users

Create accounts under **Shares → Users** (role, personal folder, storage
limit), share folders under **Shares → Shares** and set permissions per user or
group. Windows: `\\<box>\<share>`, macOS/Linux: `smb://<box>/<share>`. Users
with web access see "My ShareOS" after login (own storage, shares, password,
Paperless, cloud).

## 8. Paperless-ngx

Paperless is a **module** (0.3.0-beta.3+): the *PAPERLESS* tab appears once the
system app **Paperless** is installed under **Apps → Store**. A box that had
Paperless set up before the update gets the module by itself at the first start.

0. **Apps → Store → Paperless → Install.** The *PAPERLESS* tab appears behind *CLOUD*.
1. In Paperless: Profile → create an **API token**.
2. In ShareOS under **Paperless** enter the address (e.g. `http://192.168.1.20:8000`) and save.
3. **New inbox**: personal (folder `Paperless` in a user's personal folder) or shared (folder of a share, e.g. for the scanner), enter the token, **Test connection**.
4. Put a PDF into the inbox folder. Within 2 minutes (or at once with **Send now**) the log shows "processing", then "accepted", and the document is in Paperless.

Files Paperless rejects (e.g. duplicates) are moved to `.paperless/failed` in
the inbox folder. If Paperless cannot be reached, the file stays and is sent on
the next run.

**Remove and reinstall the module:**

1. **Apps → Installed → Paperless → Remove.** The *PAPERLESS* tab disappears, "My ShareOS" has no Paperless part.
2. Over SSH: `grep shareos-paperless /etc/crontabs/root` finds nothing; the inbox folders are still there.
3. Restart the box: the module does **not** come back by itself.
4. Install it again: address and inboxes are as before, files are sent again.

**Update of a box with Paperless set up** (from 0.3.0-beta.2): after the
restart the *PAPERLESS* tab is there, **Apps → Installed** lists "Paperless"
(module), `cat /etc/shareos/module-migrated.paperless` shows the time.

## 8a. DNS filter (0.3.0-beta.4)

Pause (0.3.0-beta.12): with the filter running, *PAUSE FILTERING → 1 minute* in the *STATUS* box. The box shows "filtering paused" and "Paused – filtering again in …" with *Filter again now*; a blocked name (e.g. `nslookup doubleclick.net <box>`) gets its real address. After the minute the tag is gone by itself and the name is answered with `0.0.0.0` again. *Until tomorrow* ends at midnight. Saving the settings during a pause does not end it and does not make it permanent.

The DNS filter is a **module** (AdGuard Home). It needs the apps drive.

1. **Apps → Store → DNS filter → Install.** The *DNS FILTER* tab appears behind *PAPERLESS*.
2. **DNS FILTER → "Switch on the DNS filter" → Save.** At the first start the box sets AdGuard Home up (takes a moment). Then: status "running", rules of the default list (about 190,000).
3. Over SSH:
   ```
   nslookup doubleclick.net 127.0.0.1      # blocked: 0.0.0.0
   nslookup github.com 127.0.0.1           # normal answer
   cat /proc/$(cat /tmp/shareos-dnsfilter/pid)/status | grep VmRSS   # RAM, expected about 40–45 MB
   ```
4. **Show login → Open AdGuard Home ↗**: sign in with `admin` and the password shown.
5. On a PC enter the box as DNS server (or in the router) and open a few pages: *QUERIES* and *BLOCKED* count up.
6. Add a list (e.g. `https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts`), switch it off, remove it. With many rules (> 300,000) the warning appears.
7. Restart the box: the filter runs again by itself, the settings are still there.
8. **Disk sleep:** wait a few hours with the filter running – does the disk still go to sleep? (Storage → Health)
9. **Apps → Installed → DNS filter → Remove:** tab gone, `nslookup … 127.0.0.1` no longer answers. Install again: lists and password are as before.
10. **HTTPS (0.3.0-beta.5):** after the update *DNS FILTER → Save* once (restarts the filter). The link *Open AdGuard Home ↗* now opens `https://<box>:8054`. With the self-signed certificate the browser warns once, `http://<box>:8053` stays open. With the own CA (*System → Certificate*, CA installed on the PC) `http://<box>:8053` redirects to HTTPS and the browser shows no warning.
11. **Local name (0.3.0-beta.5):** PC/Chromebook with the box as DNS server: `https://shareos.skynet.lan` (your box name) opens the box; `nslookup shareos.skynet.lan <box-ip>` answers the box's address; another local device (e.g. the router by name) still resolves. The tab lists the names under *Local names*.
12. **Local entries (0.3.0-beta.5):** *DNS FILTER → LOCAL ENTRIES*: name `printer.skynet.lan`, IP `192.168.1.50` → *Add entry*. `nslookup printer.skynet.lan <box-ip>` answers `192.168.1.50`; the entry also appears in AdGuard under *Filter → DNS rewrites*. The box's own name is refused. *Remove* removes it again.

**The box's names after a cold start (0.3.0-beta.13):** switch the box off (power button or *Schedule*), on again, wait 2 minutes. `shareos-dnsfilter status` shows the box's address, its names and the local domain under `local` – not `"ip": null`. `nslookup <name of the box>.<domain> 127.0.0.1` answers with the box's address. `grep shareos-net /var/log/messages` tells whether the box started on its fallback address ("no answer from a DHCP server") – the names must be right then of all times. Set them again by hand: `shareos-dnsfilter local-names`.

## 9. Cloud sync

Cloud is a **module** (0.3.0-beta.5+): the *CLOUD* tab appears once the system
app **Cloud** is installed under **Apps → Store**. A box that used cloud sync
before the update (job, account or rclone) gets the module by itself at the
first start (`cat /etc/shareos/module-migrated.cloud`).

0. **Apps → Store → Cloud → Install.** The *CLOUD* tab appears behind *APPS*.
1. **Cloud → install rclone** (downloads rclone from GitHub, needs an apps area).
2. **Add account**: Nextcloud/WebDAV, S3 or SFTP directly; Google Drive, OneDrive, Dropbox: run `rclone config` on a PC and paste the finished section from `rclone.conf`. **Test** shows whether the login works.
3. **New job**: folder on the NAS, account, folder in the cloud, direction (upload is the safe choice, mirroring deletes on the target side), schedule. **Start now** and look at the **log**: it fills while the job runs, and *Download* gives all of it.

Users may create their own accounts and jobs when "May create own cloud sync
jobs" is set in their account (needs a personal folder). Their jobs run with
their permissions.

## 9a. Desktop view (0.3.0-beta.5)

The desktop view is on every box since 0.4.0-beta.6 (before, it was an app from the store).

1. **System → Appearance → Views:** choose the second button, **Desktop**. The view changes at once.
2. **Look around.** Bar at the top (start menu, CPU/RAM rings, network, bell, search, account, clock), icons on the left.
3. Click **Storage**: a window with the storage area itself (no page inside, opens at once); *Drives / Health / Snapshots* are a bar under the title. **Move** it by the title bar, **resize** it at the edges, drag it to the left/right edge (half the screen), to the top (whole screen), double click the title, minimise it and bring it back from the bar.
4. **Control panel** → *Network*: opens the window *Settings* at the network part; *Time* afterwards uses the same window. Type into the search at the top. Open several windows: each keeps what it shows.
4a. **Terminal** icon: the shell fills the window. **Task manager:** load and status, live.
4b. Click a **web app** icon (e.g. Webpad): it opens as a window of the desktop, not as a browser window. In **Files** open a text file with it: a second window with the file.
5. **Start menu** → type "log" → *Logs*.
6. **Account (letter at the top right) → Wallpaper:** pick an image on the box, try *Fill/Fit/Tile*, *ShareOS (default)* back.
7. **Account → Toggle light/dark:** the desktop and all windows change. Change *Appearance* in the settings window: the desktop follows.
8. Drag an icon somewhere else, reload the page (F5): windows, places and wallpaper are back – also in another browser with the same account.
9. **Account → Classic view:** the normal page; the card *Views* leads back, or the desktop icon at the top right when *Show in the header* is on.
10. Log in as a **plain user**: desktop with *My ShareOS*, files, apps, settings.
11. On a **phone**: windows fill the screen.

### The card "Views" (0.4.0-beta.6)

1. **System → Appearance → Views** on a new box: *Classic* is chosen, both switches are on: the choice is on the login page, and the header has buttons for the other two views.
2. Switch **Show in the header** off: the buttons are gone at once. Switch **Show on the login page** off and log out: no choice above *Log in*.
3. With both off, choose *Sidebar*, log out and in: the sidebar is still there – the browser keeps its view.
4. Log in as a **plain user**: the choice is under *Settings*, without the two switches.
5. **Update of a box with the app "Desktop view":** after the restart the app is neither under *Apps → Installed* nor in the store, and the desktop shows the same windows, icons and wallpaper as before.

## 9b. Sidebar view (0.4.0-beta.6)

1. *System → Appearance → Views*: choose the third button, **Sidebar**: the menu is at the left, one bar at the top, no header, main menu or footer.
2. Click through all areas: the pages and their sub pages are the ones of the classic view. The bar shows where you are.
3. The button at the left of the bar shrinks the menu to its icons; it stays that way after F5.
4. *System → Appearance*: other accent colours, *Light*, *Glass* – sidebar and bar follow. Quick links appear at the bottom of the menu.
5. With *Show in the header* on, the buttons in the bar lead to the classic view and to the desktop, and both have one back. The desktop has entries in its account menu in any case.
6. Log in as a **plain user**: *My ShareOS*, files, apps, settings in the sidebar.
7. On a **phone**: the menu comes in with the button and closes after a click.

## 10. App and widgets

- **As an app:** Chrome and Edge offer "Install app" only over HTTPS with a trusted certificate (e.g. Let's Encrypt, install it under System → Network). Over http:// "Add to home screen" works (bookmark icon). Long-pressing the app icon shows the shortcuts.
- **Widgets:** enable under **System → General → Status for widgets** and copy the address. It returns JSON, e.g.:
  ```sh
  curl "http://<box>/cgi-bin/status?token=<token>"
  ```
  In KWGT (Android) values can be shown with `$wg("<address>", json, ".volumes[0].used_pct")$`. **New key** makes the old address invalid.

## 11. File browser and own look

- **Admins:** Shares → **Files** shows every mounted drive: create folders, upload (also by dragging), download, rename, move, copy, delete.
- **Users:** enable "Files" in the user account. "My ShareOS" then has a **Files** tab with the own folder and the shares the user has rights to (from 0.2.0-beta.6, see 14m).
- **Look:** users with web access set light/dark and the accent colour for themselves under **Appearance** (eight colours since 0.3.0-beta.6, among them grey: logo, browser icon and an open app take it on). "Same as for everyone" goes back to the admin's choice.
- **Look of a new box** (from 0.4.0-beta.7): dark, blue, *Glass*, on the login page too. After an update a box keeps the look it had.
- **Style Glass:** System → Appearance → **Style: Glass** – every page (classic and desktop view, login page) shows translucent, blurred panes over a soft background in dark and light, with the same element sizes and corners as Classic; the scanline option is hidden. Change it back to Classic: the old look, unchanged. A user can pick a style of their own; "Same as for everyone" follows the admin again.
- Test idea: upload a large file (e.g. 1 GB) and download it again. It must not stop after 60 s.

## 12. Apps (store)

- **APPS → Store → Refresh now** loads the catalog from the [ShareOS-Apps](https://github.com/UniqueDroid/ShareOS-Apps) repository. **Install** next to **Webpad**: the box downloads the package, checks its SHA-256 and installs it.
- **APPS → Installed → Open ↗** starts the app in a new tab on port **8081** (8444 with HTTPS) – deliberately another address than the admin interface.
- **Users** decides who sees the app in "My ShareOS" (everyone, single users, groups).
- **Uploaded app:** upload a `.sapp` file under Store → *Install package* (built with `tools/build.py` from the app repository). It is marked "uploaded – not checked".
- **More sources** (own catalogs) under APPS → Sources.
- **Scheduled tasks** (from beta.7, for apps with the permission `cron`): the install dialog lists the permissions. **APPS → Installed → Tasks** shows schedule, on/off and the last run; *Run now*, then *Log* shows the output. A changed schedule stays after an app update. Check with `crontab -l` (line `shareos-apps run-job`) and `ps` (the job runs as user `app-<id>`).

## 12a. Update without internet

- Download `ShareOS-<version>-DNS-320L-rev-Ax.sysupgrade.tar` and its `.sha256` from a release on the PC.
- **System → Firmware → Install firmware file**: choose the `.tar` as *File* and the `.sha256` as *Checksum*, **Upload & check**. After about half a minute the update panel shows "<version> install" with "Uploaded file – verified …".
- **Install**, then **Restart now** – the same as an update from GitHub.
- Wrong `.sha256`, a file for another device or a damaged file are refused with a message.

## 12b. Signed releases

From the first version with a release key on the box (*System → Firmware* then shows the field *SIGNATURE (.SIG, OPTIONAL)* under *INSTALL FIRMWARE FILE*):

1. Update from GitHub to a newer release: after the download the note reads "… The signature of the ShareOS project is valid." **Install** works as before.
2. *Install firmware file* with the `.tar` and its `.sig` from the release: same note.
3. The `.tar` without the `.sig`: the note reads "Not signed by the ShareOS project."; **Install** first asks *Install unsigned firmware?*. **Cancel** leaves everything as it is.
4. The `.tar` with the `.sig` of another release: refused ("The signature does not match this file.").
5. A release from before signing, picked in the list of versions: refused ("This release is not signed – it is not installed."); it can only be installed as a file (step 3).
6. The seal: *Latest* and the versions from 0.3.0-beta.10 on in the list carry **SIGNED** (a shield in the list), older ones do not. After an update from GitHub and the reboot, *Installed* carries **SIGNED** (from the second update after 0.3.0-beta.12 on – the version that installs has to know the seal). After step 3 and the reboot, *Installed* says "Installed from a file without signature" and has no seal.
7. On the PC: `openssl dgst -sha256 -verify release.pub -signature ShareOS-<version>-DNS-320L-rev-Ax.sysupgrade.tar.sig ShareOS-<version>-DNS-320L-rev-Ax.sysupgrade.tar` prints `Verified OK` (`release.pub` from the repository, `src/shareos-core/etc/shareos/`).

## 13. File systems and USB drives

- **Storage → Wizard**: in the "Name" step every volume gets a choice of **ext4** (recommended, everything), **Btrfs** (no storage limit per user), **exFAT** and **NTFS** (also readable on Windows/macOS; no permissions per user, no storage limit, no personal folders, no apps). The summary shows the chosen file system. "Erase & format" on a disk has the same field.
- **Plug in a USB stick**: it shows up under Storage → Disks as "USB · sdX" and is mounted at `/mnt/usb-<name>` after a few seconds (FAT32, exFAT, NTFS, ext4, Btrfs). Admins see it in the file browser.
- **Safely remove** writes everything, unmounts and powers the stick down, then shows "sdX can be unplugged now". If a stick is pulled without it, ShareOS cleans up the mount point.
- **Format** (on a USB drive): choose a name and a file system – **exFAT** (recommended), **FAT32**, **NTFS** or **ext4**. The stick gets one partition (MBR) so every computer, camera and TV can read it.
- The disks in the bays are never mounted automatically; the USB functions do not touch them.

- **Two disks:** besides "Mirror (RAID 1)" and "two separate volumes" the wizard offers **RAID 0** and **JBOD**; the summary shows the size (RAID 0: twice the smaller disk, JBOD: both together). `cat /proc/mdstat` shows `raid0` or `linear`.
- File systems **ext3**, **ext2** and **FAT32** can be chosen for disks too (FAT32: files up to 4 GB).
- **Repair a mirror:** with a disk of a mirror missing (card: "one disk missing (U_)") and a disk in the free bay, *Repair mirror* erases that disk and adds it; the card then shows "Recovery … %".
- **Mirror after a reboot (disks that spin up one after the other, e.g. DNS-325):** reboot with a complete mirror several times; each time `cat /proc/mdstat` shows `[2/2] [UU]` and `dmesg | grep md/raid1` shows "active with 2 out of 2 mirrors", even when the second disk comes up seconds later (`dmesg | grep 'SATA link up'`). With one disk pulled the box waits up to 40 s, then starts the mirror with one disk and logs "RAID incomplete after 40s" (`grep shareos-storage /var/log/messages`).
- **Health (SMART):** *Storage → Health* shows a card per disk. With a healthy disk: *GOOD*, "Nothing unusual.", temperature, running time, sectors 0. *Read again* wakes a sleeping disk and reads again. *Short test* starts the self-test: the card shows "Running – … % left" and *Abort test*; after about 2 minutes (*Read again*) the last test reads *OK*. In the terminal: `smartctl -l selftest /dev/sda` shows the same test. *All values* opens the attribute table. With an SSD: "SSD life" with a bar. Schedule *Short test every Sunday (3:30 am)*: `grep smart-test /etc/crontabs/root` shows `30 3 * * 0 … smart-test short`; run it by hand with `shareos-storage smart-test short`, after a few minutes `grep shareos-storage /var/log/messages` shows "SMART short self-test started".
- **Sleeping disks (0.3.0-beta.8):** set *Storage → Settings → SPIN DISKS DOWN AFTER* 10 minutes and leave *Storage → Drives* open in the browser. After 10 idle minutes `hdparm -C /dev/sda` says `standby` and stays so while the tab keeps polling (before, every poll woke the disks). Within a minute the *Overview* shows the drive with a dimmed dot and *ASLEEP*; a USB disk never shows *ASLEEP*.

## 14. Time and languages

- **System → Time:** the box's clock runs live in its time zone. Change the time zone, switch NTP off and on, enter own time servers (e.g. `fritz.box`), *Sync now*. With NTP off the clock can be set by hand or taken from the browser. Logs then show the local time.
- **System → Appearance → Language:** 11 languages (English, German, Chinese, Hindi, Spanish, French, Arabic, Bengali, Portuguese, Russian, Greek). Arabic switches the page to right to left. Translations other than German/English are machine-made – please report mistakes.

## 14a. Open files in apps

- Install **Webpad 1.1** (store). In the file browser a `.txt` file shows **Webpad ↗**; click it (or the file name): Webpad opens in its own window with the file.
- Change something, **Ctrl+S**: the message says "saved"; the file browser shows the new size and time. Owner and rights of the file stay.
- Look: switch light/dark, the accent colour or the style (Classic/Glass) in ShareOS – an open app follows.
- Users with a personal folder can do the same with their files.

- **Name and icons (beta.10):** open ShareOS by its IP (`https://10.241.1.106`). Under **Apps → Installed** Webpad and WebTerm show their icon. **Open** starts the app under the certificate's name (`https://shareos.skynet.lan:8444/…`) without a certificate warning. **System → Network → Box name for links** shows the name from the certificate as suggestion; a name of your own is saved there, empty = automatic.

- **Seeking (beta.11):** open a large MP3 or MP4 file with **WinWeb Player ↗** in the file browser: it starts at once and the slider jumps to any position.

- **File access for apps (beta.11):** install ShareCommander 1.1 and Webpad 1.3 from the store – before installing it says "Access to files". Open ShareCommander: the right pane shows `BOX:// <volume>`. Copy a file from the left pane (browser) to the box with **F5**, **F7** new folder, **F2** rename, **Del** delete – everything shows up in the ShareOS file browser. Open a text file of the box with **F4** in Webpad, change it, Ctrl+S: the file on the box is changed. Try *File → Save to the Box…* in Webpad. As a user without a personal folder ShareCommander only shows the browser file system.

## 14b. Messages

- **System → Messages**: e-mail (mail server, STARTTLS/SSL, user, password, sender, recipients) and/or push (ntfy: `https://ntfy.sh/<topic>`, subscribe to the topic in the ntfy app; Gotify: server and app token; webhook). **Save**, then **Test message** – it must arrive.
- Provoke a message: pull a disk of a mirror (or wait for a real one) – within 10 minutes "RAID md0 degraded" appears, the header shows "1 MESSAGE" and it is sent. After the repair it is shown as resolved.
- Check by hand: `shareos-notify check`, list: `shareos-notify list`.
- **Language (0.4.0-beta.7):** in the terminal `shareos-notify send warn storage demo vol-full name=demo used=91`. *System → Messages* shows *Volume “demo” 91 % full*. Choose another language under *System → Appearance* (French, Chinese …): after at most a minute the same message, its text and all others are in that language, and so are e-mail and push (**Test message**). Back to your language, then remove the message: `shareos-notify clear demo`.

## 14c. New in beta.12

- **Terminal:** System → Terminal → *Open terminal*: a root shell appears in the window (e.g. `uptime`, `tail /var/log/messages`). *End* or leaving the page ends it.
- **Areas:** System → Appearance → Areas: switch *Cloud* off – the CLOUD tab disappears, scheduled cloud jobs no longer run. Switch it on again.
- **Telegram:** System → Messages → Push → service *Telegram (bot)*: enter the bot token from @BotFather, save, write to the bot, *Find chat ID*, save, *Test message*.
- **Cloud:** Cloud → add account → *Google Drive*: "Sign in at Google Drive ↗", sign in, paste the address from the browser bar (http://127.0.0.1:53682/…), *Take over*, *Add*, *Check*.
- **Language:** System → Appearance → language *English*: click through all pages – no German should be visible.

## 14d. System apps (0.2.0-beta.1)

1. Apps → Store → *Install package*: choose `nano-8.7.0.sapp`, *Upload & install*. Same with `htop-3.4.1.sapp`.
2. Apps → Installed: both with the tag "System app · terminal" and the button *Terminal* (no *Open*, no *Users*).
3. System → Terminal shows "From system apps: nano · htop". *Open terminal*:
   - `htop` – processes, CPU and memory appear in colour; quit with `q`.
   - `nano /tmp/test.txt` – type something, save with Ctrl+O, Enter, quit with Ctrl+X; `cat /tmp/test.txt`. Umlauts (äöü) must look right.
   - `which nano` → `/opt/shareos/bin/nano`.
4. The same over SSH (`ssh root@<box>`, then `htop`).
5. Firmware update (or reboot): nano and htop are still there.
6. Apps → Installed → htop → *Remove*: `htop` in the terminal → "not found".

## 14e. Apps per account and files of the box (0.2.0-beta.1)

1. Install Webpad 1.4 and WinWeb Player 1.1 (store, or the `.sapp` files).
2. As **root**: open Webpad, type "secret of root", close the window.
3. Sign out, sign in as a **user** (with web access), open Webpad from *My ShareOS*: the text of root is **not** there. Type something, close.
4. As root again: Webpad shows "secret of root".
5. WinWeb Player → **+ From the box**: a dialog with your folders (user: personal folder; root: volumes and USB drives). Choose a folder with MP3s, select several with Ctrl+click, *Open*: they are in the playlist, play at once, the slider seeks. **+ From this computer** still works.
6. WebTerm: `webpad <file>` while Webpad is closed – Webpad opens in its **own window** (not a tab) with the file.
7. System → Terminal over **HTTPS** (`https://<box>/`): the shell appears (no "Press ↵ to Reconnect").

## 14f. Feature lock (0.2.0-beta.2)

1. Click through all pages: everything as before, pages appear faster (above all *Apps*, *System → Services*, the overview after signing in).
2. Apps → Store → *Refresh now*: the interface stays usable while the store asks its sources; the list updates by itself.
3. System → Terminal over HTTPS: works (now with mbedtls instead of OpenSSL).
4. Install `strace-6.19.0.sapp` and `iperf3-3.20.0.sapp` if needed: `strace -V`, `iperf3 -s` in the terminal.
5. Time zone, certificate (System → General), users and storage limits, messages: unchanged.

Telegram (14c) has been tested on the real box on 20 Oct 2026: bot, chat ID and test message work.

## 14g. Models (0.2.0-beta.3)

On the DNS-320L everything must work as before:
1. System → About: device "D-Link DNS-320L rev A", firmware name `DNS-320L-rev-Ax`, no "not tested yet".
2. System → Terminal: `shareos-boardinfo` lists `BOARD_ID="dns320l"`, `BOARD_CONTROL="mcu"`; `cat /tmp/sys/board.env`.
3. Fan presets, temperature, status LED, disk LEDs, power button, reset and USB button, time after a restart without network – as before.
4. System → Firmware → *Install firmware file* with `ShareOS-<ver>-DNS-325-rev-Ax.bin`: refused ("the file is for another device …").
5. An update from GitHub picks the `DNS-320L-rev-Ax` files.

Other models: [DEVICES.md](DEVICES.md) (tester guide).

## 14h. Transmission per account (0.2.0-beta.4)

Needs a drive (Storage) and the files `transmission-daemon-4.1.0.sapp` (release of the firmware) and `transmission-1.1.0.sapp` (app store, or from the ShareOS-Apps release).

1. Apps → Store → *Install package*: `transmission-daemon-4.1.0.sapp`, then `transmission-1.1.0.sapp` (or Transmission from the store). The install dialog shows "Own torrents (Transmission)".
2. As **root**: open Transmission. After a few seconds "● Connected"; *Settings* shows the download folder `data/Downloads` (your volume) and the peer port 51413.
3. *+ Torrent* → link tab: a magnet link (e.g. of a Linux ISO), *Browse* → choose a folder, *Add*: it downloads into that folder.
4. Sign in as a **user** with web access and file browser, open Transmission from *My ShareOS*: an empty list (root's torrents are not there), download folder "My folder/Downloads". Add a torrent: the files belong to the user (file browser).
5. In the terminal: `ps | grep transmission-daemon` – one daemon per account (root and the user); `ls /tmp/shareos-transmission/`.
6. Restart the box: the torrents go on by themselves, without opening the app.
7. Apps → Installed → transmission-daemon → *Remove*: the daemons stop, the app shows "The Transmission service is not installed". Downloads stay.

## 14i. Converting media with FFmpeg (0.2.0-beta.5)

Needs a drive, some media on it (a video, e.g. `.mkv` or `.mp4`, and a music file) and the files `ffmpeg-6.1.5.sapp` (release of the firmware) and `mediatranscoder-1.0.0.sapp` (app store, or from the ShareOS-Apps release).

1. Apps → Store: install MediaTranscoder (brings the system app `ffmpeg` along) – or *Install package* with `ffmpeg-6.1.5.sapp`, then `mediatranscoder-1.0.0.sapp`. The install dialog shows the permission "Convert media (FFmpeg)".
2. As **root** open MediaTranscoder: "FFmpeg ready" at the top right.
3. *Choose file …* → a video: length, size, video and audio tracks appear; preset is *Change container* to MP4 (MKV for an MP4 file). *Start converting*: the job runs with progress, the new file is in the same folder and plays in WinWeb Player (*Play in WinWeb Player*).
4. *Convert / extract audio*, format MP3, 192 kbit/s, *Excerpt* from `00:01:00`, length `30`, change the target folder: a 30 s MP3 in the chosen folder. On the box this takes about as long as the piece itself or less.
5. Start a long job and *Cancel*: state "cancelled", no (half) file in the folder (no hidden `.name.<id>.mp3` either).
6. The same file name again: "A file with this name already exists in the target folder." – nothing is overwritten.
7. As a **user** with web access and file browser: MediaTranscoder in *My ShareOS*, only the own folder can be chosen, root's jobs are not shown; the result belongs to the user (file browser).
8. In the terminal during a job: `ps | grep ffmpeg` – runs with `nice` 19; `ls /tmp/shareos-media/jobs/`.
9. Apps → Installed → ffmpeg → *Remove* (asks, because MediaTranscoder needs it): running jobs stop, the app shows "FFmpeg missing".

**Store sections and Bash (0.2.0-beta.5):** Apps → Store: under "Available apps" the sections (Media, Network, Tools, System …) with counts; a click shows only that section, *All* everything again; "Search …" filters while typing. Install Bash from the store (section Tools), in the terminal `bash`, then `echo $BASH_VERSION` → `5.2.37…`, `exit`.

## 14j. Snapshots (0.2.0-beta.6)

Needs two drives with ext4 or Btrfs (e.g. the disk and a USB disk) and a share with some files.

1. Storage → **Snapshots** → *New snapshot job*: name `photos`, *WHAT TO SAVE* = the share, *TARGET DRIVE* = the other drive, *Daily* 03:15, keep 3 · 7 · 4 · 6, exclusion `*.tmp` → *Save*. A FAT32/exFAT drive is greyed out as a target.
2. *Back up now*: "running", then "OK" with the number of files and the size. The first snapshot copies everything – with many GB that takes a while (disk to disk about as long as copying).
3. In the share change a file, delete one, add one; *Back up now*: "N changed" is small, the second snapshot is quick.
4. *Snapshots (2)* → on the older one *Open in the file browser*: the deleted file is there, with the old content of the changed one. Copy the file back into the share.
5. In the terminal: `du -sh /mnt/<target>/Snapshots/photos/*` – the second snapshot takes almost nothing (hard links); `ls -ld /mnt/<target>/Snapshots` → `drwx------ root`.
6. Save a big folder, after a few seconds *Stop*: "cancelled"; the next *Back up now* continues.
7. *Log* on the job while it runs: the copied files appear line by line and the view stays at the end; scroll up and it stays where you are. When it has ended: the summary of rsync. *Download* gives the whole log as `snapshots-photos.log`. Unplug the target USB disk, *Back up now*: "Error" and a message (bell, e-mail/push if set up).
8. `cat /etc/crontabs/root`: a line `15 3 * * * /usr/sbin/shareos-snapshot run photos`. The next morning the snapshot of 3:15 is there.
9. *Remove* → "Delete the snapshots too?" → *Delete snapshots*: job and folder are gone.

## 14k. Media server (0.2.0-beta.6)

Needs a drive with a share with music (MP3/FLAC) and one with videos (MP4/MKV) and the file `minidlna-1.3.3.sapp` (release of the firmware; or MiniDLNA from the store). Plus a TV or VLC in the same network.

1. Services → **Media server**: without the system app a hint with *Install from the store*. Install MiniDLNA (store or *Install package*).
2. *Settings*: music share → "music only", video share → "videos only", name e.g. "Living room", *Media server switched on* → *Save*: "running", "reading folders …", the numbers go up.
3. VLC (View → Playlist → Local Network → Universal Plug'n'Play) or the TV (sources/media server): "Wohnzimmer" shows up, music and videos play, seek in a video.
4. Copy a new file into the music share: after a short while "TRACKS" counts one more, without a restart.
5. Services → Status: "Media server (DLNA)" runs; restart the box: the server starts by itself and does not read everything again (the library is in `/mnt/<drive>/.shareos/minidlna`).
6. *Read everything again*: "reading folders …", afterwards the same numbers.
7. Switch it off → *Save*: TV/VLC no longer see the server (after a few minutes).
8. Apps → Installed → minidlna → *Remove*: the server stops, the page shows the hint again.

## 14l. VPN with NetTunnel (client and server) and header indicators (0.2.0-beta.6)

Needs an OpenVPN profile (`.ovpn`, e.g. from the office router or a VPN provider) with embedded certificates, the file `openvpn-2.6.20.sapp` (release of the firmware) and NetTunnel (store or `nettunnel-1.0.0.sapp`).

1. As **root**: Apps → Store → install NetTunnel (brings `openvpn` along). NetTunnel opens inside the interface.
2. *From the computer …* → the `.ovpn`: keep the name; if the profile asks for a login, enter user name/password → *Import*. If the profile had e.g. an `up` script, NetTunnel says "Removed: up".
3. *Connect*: after a few seconds "VPN connected" with the tunnel address; in the header of the ShareOS interface the chip **VPN · 10.x.x.x**, a click opens NetTunnel.
4. In the terminal: `ip addr show tun0`, `ip route` – with "All traffic of the box through the tunnel" two routes `0.0.0.0/1` and `128.0.0.0/1` via tun0; without, only the VPN networks. A computer in the VPN network answers `ping`.
5. *Edit* → *Connect when the box starts* → restart the box: the connection comes up by itself after about half a minute.
6. A profile with `ca /path/ca.crt` instead of `<ca>…</ca>`: "The profile refers to files …". A server profile: refused.
7. As a **user** (not admin): NetTunnel is not visible or says "administrators only".
8. A user's Transmission downloads something → header chip **TORRENT · ↓ 1** (from 0.2.0-beta.7 only while something is downloaded or uploaded; paused: no chip) (admin: own service; user: in "My ShareOS"). System → Appearance → *HEADER INDICATORS*: untick → the chip disappears (this browser only).
9. Apps → Installed → openvpn → *Remove*: the connection ends, the chip goes.

**Server mode** (reach home from anywhere; needs a phone with the app "OpenVPN Connect" and mobile data instead of Wi-Fi):

10. Install openvpn again, NetTunnel → *Box as server*. Address in the internet (DynDNS name of the router), port 1194, UDP, VPN network 10.8.0.0, *Server switched on* → *Save*: the first time takes a while (certificates), then "running"; header chip **VPN-SERVER · 0 devices**. VPN network = home network (e.g. 192.168.1.0): refused.
11. Set up the port forwarding from the hint in the router (UDP 1194 → IP of the box).
12. Name `handy-test` → *Add device*: `ShareOS-handy-test.ovpn` is downloaded. Bring it to the phone (or *Save on the box* and fetch it from the share on the phone), import it in OpenVPN Connect, Wi-Fi off, connect.
13. NetTunnel lists the device as "connected" with VPN address 10.8.0.2 and traffic; the chip shows **1 device**. On the phone, browser `http://10.8.0.1` → the ShareOS interface.
14. *Make the home network reachable too* + static route 10.8.0.0/24 → IP of the box in the router: the phone reaches the router (e.g. `http://192.168.1.1`).
15. *Remove* the device: the connection on the phone drops and does not come back. Restart the box: the server runs again by itself.

## 14m. Shares by rights – for apps and Linux too (0.2.0-beta.6)

Needs a drive with ext4 or Btrfs, the users **anna** and **lisa** (role user, "Files" switched on) and ShareCommander 1.3 (store).

1. Shares → new share `photos`: anna *read & write*, lisa *read only*, copy a few files into it.
2. Sign in as **anna** → *My ShareOS* → **Files**: choice "Personal folder" and "photos". Create a folder in `photos`: works.
3. As **lisa**: "photos (read only)"; *New folder*, *Upload*, *Rename*, *Delete* are greyed out, downloading works.
4. lisa opens **ShareCommander**: left the personal folder, right "🔒 photos (read only)". **F7** in photos: "read only – you may not change anything here". No `/etc` in the browser storage any more.
5. A user without rights on `photos` does not see the share anywhere.
6. A user without "Files": ShareCommander shows the hint "No access to the folders of the box …" instead of silently showing only the browser storage.
7. Linux level in the terminal (as root): `getfacl /mnt/<drive>/<photos folder>` shows `user:anna:rwx`, `user:lisa:r-x`, `other::---`. `su -s /bin/sh lisa -c 'touch /mnt/<drive>/<photos folder>/x'` → "Permission denied".
8. Over SMB from a computer: lisa can read, not write; anna both; lisa can open new files of anna.
9. Change the rights (remove lisa) → after a short while (longer with many files, it runs in the background) lisa has no access any more, not even to subfolders.
10. Over SMB, access through a group: put lisa in a group `family`, give the share `photos` to the group (`@family`) only and remove lisa as a user of it. Sign in from macOS (Finder) as lisa: the share opens (before ksmbd-tools 3.5.3 the Finder said "the original item can't be found").
## 14n. Tailscale and large system apps on the drive (0.2.0-beta.7)

Needs a Tailscale account (free), a phone or computer with Tailscale, the file `tailscaled-<version>.sapp` (release of the firmware) and an app with the permission `tailscale` (ShareOS-Apps).

1. Before the update note `df -h /` in the terminal. After the update (restart) the box moves large system apps (FFmpeg, Transmission, MiniDLNA, OpenVPN) to the drive: `ls -l /opt/shareos/sysapps` shows `-> /mnt/<drive>/.shareos/sysapps/…` for them, nano/htop/bash stay folders. `df -h /` shows more free. Transmission, media server and VPN work as before.
2. Apps → Store → system apps → install **tailscaled**: `ls -l /opt/shareos/sysapps/tailscaled` is a link to the drive, `df -h /` hardly changes. Without anything else the daemon runs: `ps | grep [t]ailscaled` (from 0.2.0-beta.9).
3. Open the Tailscale app → *Connect*: a sign-in link (or QR code) appears. Open it on the phone, confirm with the Tailscale account. After a few seconds "connected", header chip **TAILSCALE · 100.x.y.z**.
4. On the phone (mobile data, Wi-Fi off, Tailscale on): `http://100.x.y.z` → the ShareOS interface; shares over SMB at `\\100.x.y.z`.
5. In the terminal: `ip addr show tailscale0`; `TS_BE_CLI=1 tailscaled --socket=/tmp/shareos-tailscale/tailscaled.sock status` lists the devices. `ps` shows `tailscaled`, `cat /proc/$(cat /tmp/shareos-tailscale/pid)/status | grep VmRSS` – below about 60 MB.
6. Restart the box: after about a minute it is back in the tailnet by itself.
7. In the app *Disconnect*: the chip shows "disconnected"; *Log out*: the box leaves the tailnet (Tailscale admin console).
8. Apps → Installed → tailscaled → *Remove*: the service stops, the folder on the drive is gone.

## 14o. Apps in the page (0.2.0-beta.7)

1. Apps → Installed → NetTunnel → *Open*: instead of "INSTALLED APPS" the top says "NETTUNNEL", the app below in the full width; the address is `#/apps/run/nettunnel`. No box over the page.
2. Wait a few seconds (the interface refreshes): NetTunnel stays as it is (no reload).
3. *In its own window ↗*: NetTunnel opens in a window of its own (without tabs and address bar), the page goes back to the list.
4. Set NetTunnel to *Own window*: *Open* now opens a window. Back to *In the page*.
5. Webpad (without `embed`) → *Open ↗*: a window of its own, not a new tab.
6. As a user in "My ShareOS": an app with `embed` opens in the page (`#/app/<id>`), ✕ goes back.

## 14w. Trash in the file browser (0.2.0-beta.12)

1. *Shares → Files* (or *My ShareOS → Files* as a user): select a file and a folder, *Delete* → the dialog says "to the trash", the entries disappear from the list.
2. *Trash*: both entries with origin and time. Select one → *Restore*: it is back in its folder. If a file with that name exists by then, it comes back as `name (2).ext`.
3. *Delete for good* / *Empty trash* remove for good. In the terminal: `ls -la /mnt/<drive>/home/<user>/.shareos-trash/` (personal folder) or `ls -la /mnt/<drive>/<share folder>/.shareos-trash/`.
4. Below the browser (admins): switch the trash off → *Delete* deletes at once again (red dialog). Days: 7–90 or never; older entries go when that trash is opened or used next.
5. Over SMB from a PC a deleted file is gone at once (the `.shareos-trash` folder is hidden; leave it alone).
## 14x. USB copy with the USB button (0.2.0-beta.12)

1. *Storage → Settings → USB button*: tick, target drive (e.g. `data`), folder `USB copies` (the default, named in the language of the box), *Save*.
2. Plug in a USB stick with a few files. Press the USB button briefly: the USB light blinks; afterwards a message "USB copy done" with the number of files. `ls "/mnt/data/USB copies/"` shows `2026-…_…-<stick name>` with the files. The stick stays mounted.
3. Press again: a second folder, the first one is untouched.
4. Hold the button 3 s or longer: the stick is ejected (as before).
5. *Copy now* on the page does the same. A stick larger than the free space: message "Not enough space", nothing copied.
6. Untick: a short press only ejects again.

## 14v. My ShareOS, "Share with", file dialog with shares (0.2.0-beta.11)

1. Log in as a plain user: the tabs read *MY SHAREOS*, (*FILES*,) *SETTINGS*. *Settings* has the look on the left and *Change password* on the right; changing the password works as before. The old address `#/appearance` opens *Settings*.
2. *My ShareOS*: *STORAGE* is a table over the full width – one row per drive with what lies there (personal folder, shares), own use, limit, bar and free space. With a limit the bar shows the share of the limit, without one how full the drive is.
3. "Share with" (Android, Chrome, interface opened with a trusted certificate, e.g. `https://shareos.skynet.lan`): menu ⋮ → *Install app*. Then share a photo from the gallery → *ShareOS*. ShareOS opens; after the login (if needed) the toast says "1 file(s) saved to “Shared” …" and the file browser shows `Personal folder / Shared` (on a German box `Geteilt`; a folder made earlier in another language is used as it is). In the terminal: `ls -la /mnt/<drive>/home/<user>/Shared/` – the file belongs to the user, the folder is `drwx------`.
4. Share the same photo again: it arrives as `name (2).jpg`. Share a link from the browser: a file `Link <date time>.txt` with the address.
5. An account without a personal folder: sharing shows "no personal folder"; the shared item is dropped and does not come back at the next login.
6. File dialog of an app for an account **without** *Files* (e.g. Webpad → *Open*): the list of folders shows *App data* first, then *My folder* and the user's shares; read-only shares are marked and are missing when saving. The app still keeps its own files in *App data*.

## 14zzf. Scanners, sensors, Time Machine, quick links (0.4.0-beta.5)

1. **Kernel:** after the update *Overview* (or `uname -r`) shows Linux 6.18.70. On the DNS-323 this update also writes kernel and start system to the flash (up to ten minutes, do not cut the power); afterwards `cat /overlay/start-rev` says 4.
2. **Shares after the update:** open a share from a computer, copy a file there and back, rename a folder, delete the file. The SMB server has changed for every share. Then make a new share on a folder made with *New folder* – also one in a personal folder – and copy a file there as a user with write access.
3. **Terminal:** `mkdir /tmp/Größe`, then `ls /tmp` – the name is shown with its umlaut.
4. **Quick links:** *System → Appearance → Quick links*, choose up to three pages and a style. They are at the right of the main menu, on a narrow window only their icons.
5. **Scanner in the network:** *Services → Scanners* finds a multifunction printer with eSCL/AirScan or takes its address; *Scan* puts a page as PDF into a share. No app is needed for it.
6. **USB scanner:** install the system app *scanner*, plug the scanner in, switch it on under *Services → Scanners*. Scan from the page; on Windows 10/11 add it with *Add device* (the network must be set to *Private*).
7. **MQTT:** install the system app *mosquitto*, switch the broker on under *Services → MQTT* and add a device `room1` with a password. Send a value, wait a minute, send another one:
   `/opt/shareos/bin/mosquitto_pub -h 127.0.0.1 -p 1883 -u room1 -P <password> -t sensors/room1/temperature -m 21.5`
   *VALUES* shows it. With a wrong password the command is refused.
8. **History:** restart the box, then `shareos-sensors list` – the last value is still there. The app *SensorBoard* from the store shows it as a graph.
9. **Time Machine** (experimental; keep another backup of the Mac): create a share, tick "Time Machine: Macs can back up to this share", and add it on the Mac under *System Settings → General → Time Machine*. Set a disk usage limit there. Run a first backup, change some files, back up again, restore a file. If a large first backup breaks off, start it again – it goes on where it stopped – and tell us in #291.
10. **Drives with ext3 or ext2:** they are mounted as before. `shareos-storage check <name>` unmounts such a drive, checks it and mounts it again; it refuses while the drive is in use. It goes on when the terminal window is closed; *Logs* shows start, duration and result. From 0.4.0-beta.6 on, a drive of more than 64 GB with recorded errors does not hold up the start: the box is reachable, the drive is mounted, and *Messages* says that a check is needed.
11. **Glass look:** open a selection field, for example under *System → Appearance* – light text on dark blue (light theme: dark text on a light ground).

Steps 1–4, 7 and 8 passed on a DNS-320L with test images before the release (without the new share in step 2), step 5 with an HP Smart Tank 5100 and step 6 with a CanoScan LiDE 70 on a DNS-320 (December 2026).

## 14zzg. PDF printers (0.4.0-beta.6)

1. Install the system app *PDF Printer* and make a printer under *Services → PDF printers*: a name and the place for its files. Windows does not find a printer with umlauts, accents or other special characters in its name ("Büro" is missing, "Buero" appears at once); Linux, Android and ChromeOS do. The first one switches printing on; the card says *ready* after a moment. Make a second one with another place.
2. **Windows:** *Settings → Printers & scanners → Add device*. If it is not found: add it manually, by address, device type *IPP*, with the address *For Windows* of the card (`http://<box>:8631/ipp/print`). Print a page of text and a photo.
3. **Linux:** the settings of the desktop find it. Choose the driver *IPP Everywhere*, not *Generic IPP Everywhere Printer*: that one sends pictures, and the text of the PDF cannot be searched. On the command line:
   `sudo lpadmin -p MyPrinter -E -v ipp://<box>:8631/ipp/print -m everywhere`
4. **Phone:** iPhone and iPad with *Share → Print*, Android with *Print → All printers*. The name, A4 and the blue printer picture are shown.
   **ChromeOS:** *Settings → Printing* finds the printers, save them. It sends no title of the document, so the file gets the name of the printer (`2026-12-26 1348 MyPrinter.pdf`).
5. The files are called like `2026-12-26 0950 Title.pdf` and lie in the chosen place. In a personal folder only its owner can read them.
6. Rename a printer and give it another place: computers that have added it by address go on printing. Switch all of them off: nothing answers any more.
7. The search works within one network only. From another VLAN or over a VPN, the printer is added with its address (ports 8631 and following); an mDNS reflector in the router (e.g. the package *Avahi* of pfSense) carries the search across.
8. `grep shareos-pdfprinter: /var/log/messages` says what every device has sent.

## 14zzh. Small switches (0.4.0-beta.6)

1. **Own tab of a module:** *Apps → Installed*, switch *Own tab* off at Paperless, Cloud or the DNS filter. The tab leaves the main menu and the sidebar, *Open* still leads to the page, and the module goes on working. The switch applies to every browser.
2. **Messages in the header:** *System → Messages*, switch *Show in the header* off. The red or yellow chip is gone, also for errors; the list, e-mail and push stay.
3. **Certificate authority:** *System → Network*, *Remove certificate authority*. The box asks first. When it uses a certificate of this CA itself, it comes back with a new self-signed one – reload the page and accept it. Delete the root certificate on PCs and phones yourself.

## 14zzj. Kernel 6.18.71, buildroot 2026.08.3, state folders (0.4.0-beta.8)

1. **Kernel:** after the update *Overview* (or `uname -r`) shows Linux 6.18.71. On the DNS-323 this update also writes kernel and start system to the flash (up to ten minutes, do not cut the power); afterwards `cat /overlay/start-rev` says 5.
2. **Shares after the update:** SMB from Windows and macOS (also a *read only* share and the personal folder) and NFS work as before; Bonjour/Avahi still announces the box (expat 2.11.0).
3. **System apps** rebuilt with buildroot 2026.08.3 – update them under *Apps*: the MQTT broker (Mosquitto 2.1.4) takes a value (step 7 of 14zzf); OpenVPN (OpenSSL 3.5.10) and Tailscale (Go 1.27.4) connect; FTP over TLS works.
4. **FTP:** log in as a user: the shares are there as before. Over SSH `ls -ld /tmp/shareos-ftp` belongs to `root`.
5. **Cameras (MediaMTX):** the cameras are live and record as before. Over SSH `curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:9997/v3/paths/list` answers `401` (the API needs its account now); `ls -l /etc/shareos/camera/api.pw` is `-rw-------`.
6. **WireGuard (outgoing VPN), PDF printers, scanner, sensors:** connect, print a page, scan a page, send a value – as before. `ls -ld /tmp/shareos-wireguard /tmp/shareos-pdfprinter /tmp/shareos-scanner /tmp/shareos-sensors /tmp/shareos-mqtt`: all belong to `root`, the WireGuard folder is `drwx------`.

## 14zze. FTP per share, system files set aside (0.4.0-beta.4)

Step 1 **before** the update to 0.4.0-beta.4 (still on 0.4.0-beta.3), best on a box of the DNS-320L family. The DNS-323 sets files aside only with the next revision of its start system.

1. In the terminal of the box (*System → Terminal*) change a system file: `echo '# test' >> /usr/sbin/shareos-ftp`. Then install the update to 0.4.0-beta.4.
2. After the restart: *Messages* shows "Changed system files set aside" once, naming `/usr/sbin/shareos-ftp`. In the terminal: `cat /overlay/replaced-*/.list` names the file, and `tail -n 1 /usr/sbin/shareos-ftp` no longer shows `# test`. After another restart the message does not come again.
3. FTP server installed and running: *Shares → New share*. The editor has the section *ACCESS VIA FTP*, "Share via FTP" is ticked. Enter a name, untick *Share via SMB*, give a user read and write, save. The list shows the share with the tag *FTP* (not "no protocol").
4. Sign in with an FTP program as that user: the new share is there, writing works. In Windows Explorer (`\\<box>`) it is missing.
5. Untick *Share via FTP* for another share and save: at the next FTP sign-in it is missing there, over SMB it is still there.
6. Shares from before the update: they are reachable over FTP when SMB is on – as before.
7. A user without shares (or a box whose RAID is still being assembled at boot): the FTP sign-in works without "500 OOPS: cannot change directory"; he sees his folder "home" (if there is one) or an empty folder.
8. Login page: the logo is smaller (at most 250 px wide).

## 14zzd. Store "New", flash of ShareOS Lite, console before the setup, device info (0.4.0-beta.3)

1. *APPS → STORE* after the update: no category *New*, no NEW tags and no number on the *STORE* tab – the box knows all apps of the catalog from before.
2. To see it once: in the terminal of the box `sed -i 's/"htop": *0, *//; s/, *"htop": *0//' /etc/shareos/apps-seen.json`, then *Refresh now* in the store. *htop* gets a NEW tag, the category *New* lists it, and after going to *INSTALLED* the *STORE* tab shows `1`. Open the store again: the number is gone, the NEW tag stays.
3. DNS-323 only: the overview shows a *FLASH* bar of about 6 MB and *Flash free* of about 2 MB (not 0 B / 8 MB).
4. Serial console, before the first-time setup: above `login:` the box says that root can sign in after the first-time setup, with the address of the web interface. Without a network cable the start line says "no network link"; plug the cable in – within about 30 s the console names the address from the DHCP server.
5. `http://<box>/deviceinfo`: the section *GPIO chips* lists `gpiochip0` and `gpiochip1` with their controller and `ngpio=…` (before: *(none)*).
6. DNS-325: *System → General* no longer says *not tested yet*.

## 14zzc. Check now, update channel, flash of ShareOS Lite (0.4.0-beta.2)

Best on a DNS-323 (the slowest box); steps 1–3 work on every model.

1. *System → Firmware*, *Check now*: while the check runs, the header does not show *Offline* and the page does not go back to the login; other pages (*Overview*) can be opened meanwhile. At the end a message says whether an update is there.
2. Choose the other update channel (*Beta* or *Stable*): the check starts by itself and ends the same way. Restart the box and open *System → Firmware* before the first check: the channel that is set is selected, the newest version is named with it.
3. Without internet (unplug the router's internet line or set a wrong gateway under *System → Network*), *Check now*: after a while the message names the reason (e.g. *Could not resolve host*), and the session stays.
4. DNS-323 only, *Overview*: there is a *FLASH* bar and a tile *Flash free – for kernel & start system*. The line below the bars names the box.
5. DNS-323 only, after the update to this version (the flash is written once, up to ten minutes): in the terminal `ps | grep -E ' (dd|od) '` lists no `dd` or `od` of the start system. *System → Power & Reset → Power off*: the box switches off without a kernel warning on the serial console.

## 14zzb. FTP server (0.4.0-beta.1, discussion #88)

Needs the system app *FTP server* from the store, an account with a password (not root), a share it may write to, one it may only read, and an FTP program (FileZilla, WinSCP, `curl`). The box is `<box>` below.

1. *Services → FTP server*: without the app the page leads to the store. Install *FTP server*, open the page again, tick *FTP server switched on*, *Save*: the panel says *running* and shows `ftp://<box>/`.
2. Sign in with the account's name and password. The top folder shows one folder per share the account reaches over SMB and `home` – nothing else, and there is no way up from it.
3. Upload a file into the share with write rights and into `home`: both work; the files belong to the account (*Shares → Files*).
4. Upload into the share that is read-only for the account, and into the top folder: both are refused. Downloading from the read-only share works.
5. Sign in as `root`, with a wrong password and without a name (anonymous): all three are refused.
6. In the FTP program choose "FTP over TLS (explicit)": the certificate of the web interface is shown, sign-in and transfers work.
7. Tick *Only encrypted connections*, *Save*: a plain FTP sign-in is refused now, FTP over TLS still works. The panel shows *only encrypted*.
8. While a program is connected, the page lists the account and its address under *CONNECTED*.
9. *Shares*: take the write right of the account away from the share (read only), *Save*. After a new listing in the FTP program an upload into it is refused. Remove the account from the share: its folder is gone.
10. A vault: it is missing from the top folder while it is locked, there after unlocking it (*My ShareOS*), gone again after locking.
11. Restart the box: the FTP server runs again. Untick *FTP server switched on*: the port is closed.
12. From outside (only if the box can be reached from the internet at all, e.g. a port forwarding on the router for the test): the connection gets "421 Only from the local network or a VPN." and no question for a password. Over WireGuard, OpenVPN or Tailscale the sign-in works.
Steps 1–11 passed on a DNS-320L with 0.4.0-beta.1 (16 Dec 2026). That the FTP server lets go of a drive before it is unmounted is checked by `tests/test-ftp.sh`: on a box there is no drive with shares that can be unmounted while the box runs.

## 14zza. A volume on a USB disk (0.3.0-beta.24, #260)

A USB stick or disk with ext4 that may be used for the test.

1. Take it over as a volume. *Storage* shows USB disks as USB drives only, so over SSH (the partition is e.g. `sdc1`, mounted at `/mnt/usb-<name>`):
   `umount /mnt/usb-<name>`
   `shareos-storage adopt usbtest sdc1`
2. Restart the box. Then
   `grep sdc1 /proc/mounts`
   has one line, `/mnt/usbtest` – none with `/mnt/usb-`.
3. *Storage* shows the volume `usbtest` with used and total space (not "– free of –"), and *Messages* has no new "file system errors" for it.
4. Pull the stick: `grep usbtest /proc/mounts` prints nothing (no line with `shutdown`). Plug it in again: after a few seconds the line with `/mnt/usbtest` is back.
5. `shareos-storage forget usbtest`, then pull and plug in: it is a USB drive at `/mnt/usb-<name>` again.

## 14zz9. Two network ports (DNS-1200-05, 0.3.0-beta.24)

Cable in LAN 1 (as now). Optionally a second cable from LAN 2 to the same or another switch.

1. *System → Network* shows **LAN 1 · eth0**, **LAN 2 · eth1** (off) and **Gateway & DNS** with *Default route (internet) via LAN 1*.
2. LAN 2 → *Automatic (DHCP)* → *Apply* → confirm. Over SSH:
   `ip -4 addr show dev eth1`
   shows an address (with a cable), and
   `ip route show default`
   still has only one line, via eth0. `cat /etc/resolv.conf` has no line ending in `# eth1`.
3. The display shows both addresses.
4. LAN 2 static, e.g. `10.0.5.2` / `255.255.255.0` → *Apply*: the box stays reachable over LAN 1 and confirms. `ip -4 addr show dev eth1` shows `10.0.5.2/24`.
5. MTU of LAN 1 to 9000 → *Apply*. `ip link show eth0` shows `mtu 9000` – or the log (*System → Logs*) says `MTU 9000 not possible on eth0`. Afterwards back to 1500.
6. Default route via LAN 2 (only with a cable and a router behind LAN 2): `ip route show default` now goes via eth1. Back to LAN 1.
7. Rollback: LAN 1 static with a wrong address → *Apply*, do not confirm → after 120 s the old settings are back on both ports.
8. LAN 2 *Off* → *Apply*: `ip link show eth1` is `DOWN`.

## 14zz8. Share names and translated error messages (0.3.0-beta.23, #253, #254)

Interface in German (or another language that is not English).

1. *Shares → Shares → New share*, name `test-share` → the form refuses to save and names the allowed characters (a–z, 0–9 and _). `test_share` saves; over SSH `uci show shares.test_share` shows the share, `cat /etc/exports` lists it when NFS is on.
2. A user with a personal folder (e.g. `jan1`): a new share named `jan1` is refused with a message **in the interface's language** (German: „das ist der Name eines Kontos mit persönlichem Ordner – wähle einen anderen Namen“), not in English.
3. Another message of the box: *System → Time*, time server `bad_server!` → *Save* → the message is in the interface's language (German: „Zeit: ungültiger Server: bad_server!“).
4. A share that already has the name of an account (e.g. the account got its personal folder later): the amber note under the share says that it opens over SMB in place of the account's personal folder, that the folder is not touched, and to delete the share and create it under another name.
5. Delete `test_share` again.

## 14zz7. Bays on the display of the DNS-1200-05 (0.3.0-beta.22)

1. With a disk in bay 1: after the start the top box of the bay column on the display is filled, the other four are empty (as under D-Link's firmware).
2. `box 'dns1200-mcu disk 3 1'` fills the third box, `box 'dns1200-mcu disk 3 0'` empties it again (within 10 s shareos-board shows the real state again).
3. If there are more disks: put one into another bay (box switched off), start – its box is filled. Note which bay, and `for d in /sys/block/sd*; do echo "$d -> $(readlink -f $d)"; done` (ata1 = bay 1 is measured, ata2–ata4 are assumed in order; ata5 is the CompactFlash slot; bay 5 is not known yet).

## 14zz6. System apps on the DNS-1200-05 (0.3.0-beta.21)

1. Without an apps drive: Apps → Store → system apps → install **htop** → refused (`… need an apps drive on this box …`); `df -k /overlay` shows the same free space as before.
2. Set up an apps drive (Storage), install **htop** and **Tailscale**: `ls -l /opt/shareos/sysapps/` shows both as links to `/mnt/<volume>/.shareos/sysapps/…`; `htop` runs over SSH; Tailscale signs in.
3. The store lists neither *autobrr*, *Syncthing* nor *Printer*, nor the web apps *autobrr* and *Syncthing* that need them.
4. Web apps: without an apps drive, installing one (e.g. Webpad) is refused too. With the apps drive: `grep www-apps /proc/mounts` shows `/www-apps`; `ls /mnt/<volume>/.shareos/www-apps/` holds the web apps (also those installed before, moved from the flash); the app opens. After a restart the same.
5. On a DNS-320L nothing changed: small system apps (e.g. htop) stay in `/opt/shareos/sysapps/` as folders, web apps in `/www-apps` (`grep www-apps /proc/mounts` → nothing).

## 14zz5. Cloud on the DNS-1200-05 (0.3.0-beta.21)

Needs the DNS-1200-05 with an apps drive and internet.

1. Over SSH: `zcat /proc/config.gz | grep MIPS32_O32` → `CONFIG_MIPS32_O32=y`.
2. Apps → Store → system apps → install **Cloud**, then in *Cloud* install rclone. Over SSH: `rclone version | head -1` → `rclone v1.75.2`; `head -c 6 $(readlink -f /usr/bin/rclone) | od -An -tx1` → `7f 45 4c 46 01 02` (a 32-bit MIPS program).
3. Set up a cloud target and copy a test file there and back; the file arrives unchanged (`sha256sum` before and after).

## 14zz4. IP cameras: MediaMTX and go2rtc (0.3.0-beta.21, #226)

Needs an apps drive, a share for the recordings (e.g. `Cameras`) and an IP camera with RTSP (Tapo: an account under *Advanced settings → Camera account* in the Tapo app; streams `stream1` HD, `stream2` SD). There is no web app yet: the steps use `shareos-camera` over SSH. The aim is to measure both programs on the 256 MB box before one is chosen.

1. Apps → Store → system apps → install **MediaMTX** and **go2rtc**. Services → Status lists *Cameras* once.
2. Add the camera (address of your camera, without the account in it):
   `echo '{"name":"Front door","url":"rtsp://192.168.1.60:554/stream1","sub_url":"rtsp://192.168.1.60:554/stream2","user":"<camera account>","password":"<its password>","record":true}' | shareos-camera cam-set`
   → `"id": "front-door"`. `ls -l /etc/shareos/camera` shows `front-door.pw` as `-rw-------` root.
3. Switch on with recordings into the share – into a folder that does not exist yet, the box creates it for the camera service: `echo '{"enabled":true,"folder":"/mnt/<volume>/Cameras/Recordings","keep_days":7}' | shareos-camera set` → `"backend": "mediamtx"`, `"running": true`. `ps | grep [m]ediamtx` runs as `camera`; `ps | grep [m]ediamtx | grep -c <its password>` → `0`. `ls -la /mnt/<volume>/Cameras/Recordings` belongs to `camera` and holds `.shareos-camera`. An existing folder is refused: `echo '{"folder":"/mnt/<volume>/Cameras"}' | shareos-camera set` → `choose a new folder …`.
4. `shareos-camera access` shows the viewer account (`viewer` and a password) and the addresses. VLC on the PC: open `rtsp://<box>:8554/front-door`, sign in as `viewer` – the picture runs. With a wrong password: refused.
5. After 10 minutes: `ls -l /mnt/<volume>/Cameras/Recordings/front-door/` holds a `.mp4` of about 10 minutes; over SMB the file opens in VLC.
6. **Measure MediaMTX** (VLC playing, recording on): `grep VmRSS /proc/$(cat /tmp/shareos-camera/pid)/status` and `top -b -n 3 -d 5 | grep [m]ediamtx` (CPU). Note both values, then also with the VLC window closed.
7. **Measure go2rtc:** `echo '{"backend":"go2rtc"}' | shareos-camera set` → `"backend": "go2rtc"`, `"record_supported": false`. Same VLC address (`rtsp://<box>:8554/front-door`, `viewer`): the picture runs. `curl -sk -u viewer:<password> -X DELETE 'https://<box>:1985/api/streams?src=front-door'` → `404` (go2rtc's stream API is closed); the picture keeps running. Note VmRSS and CPU as in step 6.
8. Size limit: `echo '{"backend":"auto","keep_gb":1}' | shareos-camera set`; `grep shareos-camera /etc/crontabs/root` shows the job every 10 minutes. `shareos-camera prune` → `"removed"` and the folder stays below 1 GB.
9. Restart the box: the camera service runs again (`shareos-camera status`: `"running": true`). Switch off: `echo '{"enabled":false}' | shareos-camera set` → stopped, also after a restart.
10. **Xiaomi camera (Mi Home, go2rtc only):** `echo '{"backend":"go2rtc"}' | shareos-camera set`. Sign in: `echo '{"username":"<Xiaomi account>","password":"<its password>","cloud":true}' | shareos-camera xiaomi-login` → `"signed-in"`, or `"captcha"` (a picture, base64) or `"verify"` (a code was sent): answer with `echo '{"captcha":"…"}'` or `echo '{"verify":"…"}'` and the same command. `ls -l /etc/shareos/camera/xiaomi.json` → `-rw-------` root. Without `"cloud":true` it refuses and says that the camera needs the internet and a Xiaomi account.
11. `shareos-camera xiaomi-list de` (the region of the account) lists the cameras with `name`, `url` and `mac`. Add one: `echo '{"name":"Baby","url":"<url>","sub_url":"<url>&subtype=sd","mac":"<mac>"}' | shareos-camera cam-set`; switch on (step 3 without a folder). VLC: `rtsp://<box>:8554/baby` as `viewer` – the picture runs, also after a restart of the box. Reserve the address of the camera in the router: ShareOS keeps the one it had when it was added. `curl -sk -u viewer:<password> 'https://<box>:1985/api/xiaomi'` → `404`.
12. `echo '{"backend":"mediamtx"}' | shareos-camera set` → the Xiaomi camera has `"missing": "program"`. `shareos-camera xiaomi-logout` → the file of step 10 is gone.

## 14zz3. Kernel 6.18.66, buildroot 2026.08.2, uploads (0.3.0-beta.20)

1. Over SSH: `uname -r` → `6.18.66`; `curl --version | head -1` → `curl 8.23.0`; `rsync --version | head -1` → `3.5.2`.
2. SMB from Windows and macOS (also a share with *read only* and the personal folder), NFS and the web interface work as before; Tailscale and OpenVPN (if installed) connect.
3. *Files*: upload a file into a share and into your personal folder: it arrives complete; over SSH `ls -l` shows `-rw-rw-r--` in the share and `-rw-------` in the personal folder (as before). Cancel a large upload: no file `.shareos-part.*` stays in the folder.
4. Open a text file with an app (e.g. Webpad), change it, save twice: the content is saved, owner and rights of the file stay (`ls -l` before and after).
5. Upload a firmware file (*System → Firmware → FILE*) and an app package (*Apps → Store* → *INSTALL PACKAGE*): both are accepted as before.

## 14zz2. Signed app catalog on the box (0.3.0-beta.19)

In 0.3.0-beta.16 to beta.18 the key `/etc/shareos/catalog.pub` was missing from the firmware: every app in the store and every app installed from it was marked *not signed by the ShareOS project*.

1. Over SSH: `ls -l /etc/shareos/*.pub` lists three keys – `catalog.pub`, `release.pub` and `release-reserve.pub`. `shareos-apps catalog >/dev/null; echo $?` prints `0`.
2. *Apps → Store* → refresh: no app of the official catalog carries *not signed by the ShareOS project*; installing one asks for no extra confirmation.
3. *Apps → Installed*: apps that were installed or updated with beta.16 to beta.18 read *from the store* again after the refresh (table view: no tag). Only an app from a package you uploaded stays *uploaded – not checked*, and one from a source you added yourself stays *not signed by the ShareOS project*.
4. Install an app from the store, then `uci get apps.app_<id>.sha256` (a `-` in the id becomes `_`): 64 hex digits, the same as the `sha256` of that version in the catalog; `uci get apps.app_<id>.verified` prints `1`.
5. Disk change: with a cloud sign-in open that still waits for its code (*Add account*, code not entered yet), *Switch now* is no longer refused because of it; a running cloud job still stops it.

## 14zz1. Layout (0.3.0-beta.18)

1. *System → Firmware* on a wide screen: the left column (versions, *Changes in …*) ends at the same height as the right one; the release notes fill the space and scroll when they are longer. On a narrow screen (columns below each other) the notes are 220 px high as before.
2. *Apps → Installed* in the table view: *Open ↗*, *User* and *Remove* sit on one line; the same for *Download* and *Notes ↗* under *System → Firmware*.

## 14zz. Device info, devtest images (0.3.0-beta.17)

1. On any box, signed in as admin: open `http://<box>/deviceinfo`. The page *DEVICE INFO* opens (classic view: under *System*, no tab; desktop view: in the *Settings* window). It shows the model, `/proc/mtd`, the CPU, LEDs, hwmon sensors, input devices, the U-Boot environment and the kernel log. MAC addresses read `xx:xx:xx:xx:..:..`, serial numbers `(masked)`.
2. Tick *Show MAC addresses and serial numbers*: the report is read again, complete, with "NOT MASKED" at the top. *Download* saves `shareos-deviceinfo-<model>-<date>-full.txt`, *Copy* puts it on the clipboard (only over HTTPS or on localhost – otherwise the page says to use *Download*).
3. Over SSH: `shareos-deviceinfo | head -40` and `shareos-deviceinfo --full | grep ethaddr`. Nothing is written: `md5sum /dev/mtd*` before and after is the same.
4. Rescue system (TFTP boot with `shareos.rescue`): the start message names `shareos-deviceinfo`; `shareos-deviceinfo > /tmp/info.txt` works there too, `scp root@<box>:/tmp/info.txt .` fetches it.
5. Devtest image (only with a model that has the status `devtest`, e.g. a pull request for a new model): after flashing, `root` / `shareos` works in the browser and over SSH without pressing a button; the overview shows the yellow note *Test image for a new model* with the link, *Messages* the same within 10 minutes.

## 14zy. Disk change (0.3.0-beta.16, on the box from 0.3.0-beta.18)

In 0.3.0-beta.16 and beta.17 the program `shareos-migrate` was missing from the firmware: the page showed "shareos-migrate: not found" and kept loading. From beta.18 first check over SSH: `shareos-migrate state` prints `{"state":"none"}` (or the state of a running change).

Needs a second disk (bay or USB case) that may be erased. **Not on a box with data you cannot lose without a backup.**

1. *Storage → Drives*: set up the second disk as a single drive with ext4 (e.g. `neu`). *Storage → DISK CHANGE*: old drive = the drive with your data, new drive = `neu`, *Check*: shares, personal folders, app area and the amount of data are listed. Choosing the same drive twice, or a drive with data, shows the reason and *Start copying* stays off.
2. *Start copying*: the bar moves; shares stay usable. *Cancel* in between, then *Go on copying*: it goes on and copies only the rest.
3. When everything is copied: start a copy in *Files* that takes a while and press *Switch now* meanwhile – it is refused ("… is still running – wait until it is done"). When the copy is done: change a file on a share, then *Switch now*. Shares are gone for a moment and come back; afterwards *Shares* shows the new drive for every share, *Users* the new drive for personal folders, *Storage* the app area on `neu`, *Snapshots* the new drive for jobs that save the personal folders or the whole drive. The changed file is there, apps start, Transmission and the media server work.
4. Transmission (if used): its download folder (*Settings* in the app) and the folders of the existing torrents are on `neu`; a new download lands on `neu`. Syncthing (if used): the folders point to `neu` (`grep path= /mnt/neu/home/<account>/.config/syncthing/config.xml`).
5. Over SMB: open a share and a personal folder, compare a few files and their rights (a read-only user still cannot write). The old drive is unchanged; *Close* ends the wizard.
6. Optional: shut down, put the new disk into bay 1 (the old one out), start: everything comes up from the new disk.

## 14zx. Signed-in name, uploaded apps (0.3.0-beta.15, #191)

1. Sign in as an administrator: left of the clock, a field with a person icon shows the account name; hovering it says "Signed in". Make the window narrow: the field moves left with the clock.
2. Install an app from a `.sapp` file (*APPS → Store → INSTALL PACKAGE*): the list marks it "uploaded", its card says "uploaded – not checked". An app from the store has no mark in the list; its card says "from the store".
3. In an app that hides a button with `hidden` (Transmission 1.4.1, *Remote access* without a password – 1.4.2 and later hide it themselves): the button is not shown.

## 14zw. Personal folder over SMB (0.3.0-beta.14, #183)

Needs an account with a personal folder (here `jan` on the drive `daten`; the box is `shareos`, 10.242.1.20) and a Windows or Linux computer. Before this version `\\shareos\jan` answered "The network name cannot be found".

1. On the box: `grep -A9 '^\[jan\]' /etc/ksmbd/ksmbd.conf` – a section `[jan]` with `path = /mnt/daten/home/jan`, `valid users = jan`, `browseable = no`. `grep -c homes /etc/ksmbd/ksmbd.conf` gives 0.
2. Windows, signed in to the box as jan: `dir \\shareos\jan` (or the address in File Explorer) shows the personal folder. Linux: `smbclient //10.242.1.20/jan -U jan -c 'ls'`.
3. Create a file there. On the box: `ls -l /mnt/daten/home/jan` – it belongs to `jan`, mode `-rw-------`.
4. As another account: `smbclient //10.242.1.20/jan -U anna -c 'ls'` – access denied. `smbclient -L 10.242.1.20 -U jan` does not list `jan` (the personal folders are not in the list of shares).
5. *Shares → New share* with the name `jan`: refused, "this is the name of an account with a personal folder". A share with the folder `home`: refused; with `home/jan`: accepted (that is the personal folder as a normal share).
6. Delete an account (its folder is kept) and add another one: `id -u <new>` is higher than every id before – the old folder is not the new account's. Adding an account with the name of the deleted one and a personal folder on the same drive is refused until the old folder is moved or removed.

## 14zv. NFS share on a personal folder (0.3.0-beta.14, #178)

*Offer NFS shares* in *Shares* must be on. Needs a Linux computer in the network as NFS client and an account with a personal folder (here `jan` on the drive `daten`; the box is 10.242.1.20).

1. *Shares → New share*: name `janhome`, drive `daten`, folder `home/jan`, *Share via NFS* and *NFS clients may write*, the client's address or network under *NFS CLIENTS*, *Save*.
2. On the box: `cat /etc/exports` – the line of `/mnt/daten/home/jan` holds `anonuid=<uid of jan>` (`id -u jan`), every other share `anonuid=65534`. `ls -ld /mnt/daten/home/jan` still shows `drwx------ jan users`.
3. On the client: `sudo mount 10.242.1.20:/mnt/daten/home/jan /mnt/test && ls /mnt/test && touch /mnt/test/from-nfs` – reading and writing work.
4. On the box: `ls -l /mnt/daten/home/jan/from-nfs` – the file belongs to `jan:users`; jan sees it over SMB and under *My ShareOS*.
5. Delete the share again (the folder stays): the line is gone from `/etc/exports`.

## 14zu. Progress of a copy in apps (0.3.0-beta.14)

Needs ShareExplorer or ShareFinder 1.1.0 or newer (APPS → Store) and a large file (a few GB) on the box.

1. Open ShareExplorer, copy the large file (Ctrl+C) and paste it into another folder (Ctrl+V). After about 3 seconds a window appears at the bottom right: "Copying 1 item", a bar, "… % · … of …", after a few seconds speed and time left.
2. Meanwhile by SSH: `ls /tmp/shareos-filejobs/*/` shows `total`, `done`, `pid`; `cat /tmp/shareos-filejobs/*/total /tmp/shareos-filejobs/*/done` (KB) fits the display. `top` shows `cp` and now and then `du` – the interface stays usable.
3. Wait for the end: the window goes, "Pasted.", the file is there with the same size (`ls -l`). `/tmp/shareos-filejobs` is empty.
4. Copy again and press **Cancel** in the window: "Stopped. What was copied so far stays." – `ps | grep -E 'cp |du '` shows none of it any more; the target folder holds an incomplete file that can be deleted.
5. Move into a folder of the **same** drive: done at once, no window. Move to **another** drive (e.g. USB): the window as for a copy, "Moving".
6. The same once in ShareFinder.
7. **Upload:** drag a file of more than 64 MB (a few GB at best) from the computer into ShareExplorer. The window shows "Uploading 1 item" with amount, speed and time left; at the end "Uploaded.", the file is there with the same size. Again and **Cancel**: nothing stays in the folder (`ls -la` shows no `.….part`).
8. **Tree:** create a folder in ShareExplorer (Ctrl+Shift+N) – it is in the tree on the left at once; the same for renaming and deleting.

## 14zt. Wake-up alarm of the MCU (0.3.0-beta.13)

DNS-320L, DNS-320 rev B, DNS-327L only (boxes with the MCU clock). If switching on fails the box stays off and is started with the power button – no data is at risk.

1. By SSH: `shareos-power status` – `alarm` holds the wake-up alarm or "Wakeup alarm disabled".
2. `dns320l-daemon -x ReadAlarm` three times: the same line each time. Reading no longer changes anything in the MCU.
3. System → Power & reset → *Schedule*: switch it on, set switching off today in 5 minutes and switching on 10 minutes later, *Save*.
4. `dns320l-daemon -x ReadAlarm` shows "Wakeup alarm set to: <today> <switch-on time>" – without "(elapsed)".
5. The box shuts down at the switch-off time and comes on by itself at the switch-on time. Afterwards `grep shareos-power /var/log/messages` shows "scheduled switch-off, back on …".
6. Switch the schedule off again (or enter your own times), *Save*: `dns320l-daemon -x ReadAlarm` shows "Wakeup alarm disabled" or the next switch-on.

## 14zs. Review fixes (0.3.0-beta.9)

Nothing new to operate; these steps check that the corrections work on a real box. All commands as root over SSH.

**Browser cache**

1. Install the update from *System → Firmware* as usual, with the page open in a second browser tab as well.
2. After the restart the page shows the new version without clearing the browser cache, and the second tab reloads by itself once ("ShareOS was updated – loading the new interface …").
3. `curl -sk https://<box>/version.txt` shows the installed version.

**Displays**

4. *Overview*: a disk in standby has a dimmed dot and ASLEEP (wait for the standby time or run `hdparm -y /dev/sda`).
5. *Services*: stop and start a service – the list follows within seconds. `killall ksmbd.mountd`: the page shows the service as stopped after its next refresh (at most 30 s) without reloading.
6. Pull the network cable for 30 s: the header shows OFFLINE, with the cable back ONLINE.
7. *System → Firmware*: change the *Update channel* to beta and back; `uci get shareos.update.channel` follows each time.

**Temperature and supervision** (takes about 15 minutes; the fan keeps its current speed while the daemon is stopped)

8. `killall dns320l-daemon`. After about 90 s the overview shows "–" for the temperature and the hardware page no longer says the device control is active.
9. `shareos-notify check`: *System → Messages* shows *Temperature of the box cannot be read*.
10. `/etc/init.d/S05board restart`: temperature and fan are back; after the next `shareos-notify check` the message is gone.
11. `killall rpcd`: the web interface is back after a few seconds (sign in again); `grep shareos-supervise /var/log/messages` shows the restart.

**SMART**

12. `rm -f /tmp/shareos-storage/smart-*.json; shareos-notify check`: the files are there again (the check reads SMART itself when the values are older than 6 hours). A disk in standby is not woken for it.
    Since 0.4.0-beta.7 a tool of its own asks the disks (`shareos-smart`), not the service behind the web interface, which answers one call at a time. With the disks awake: `touch -d @$(( $(date +%s) - 2400 )) /tmp/shareos-storage/smart-*.json; time ubus call shareos.storage status >/dev/null` answers in well under a second (it took more than a second per disk), and within a minute `ls -l /tmp/shareos-storage/` shows the files with the current time.

**Secrets**

13. *Shares → Users*: set a new password for a user and sign in to a share with it from a PC (the SMB password goes to `ksmbd.adduser` on its standard input now).
14. *Cloud*: add a WebDAV or SFTP connection with a password, run a job with it. `grep -A6 '^\[<name>\]' /etc/shareos/cloud/rclone.conf` shows `pass = ` with an obscured value.
15. *System → Notifications*: *Test message* arrives (e-mail and push).
16. If used: dynamic DNS *Refresh now*, the DNS filter page, autobrr, Syncthing and Tailscale (*Connect* with an auth key) work as before.
17. While clicking through 13–16: `while :; do ps w | grep -E 'curl|mkpasswd|ksmbd.adduser|rclone' | grep -v grep; sleep 0.2; done` in a second SSH window shows no password, token or key.

**Files**

18. *Files*: copy a folder of several GB – the interface stays usable while it runs, and the folder is complete afterwards.

**Switching off during an update**

19. Start an update and press *Reboot* in a second tab while the kernel or the system is written: refused with "Not now: the update is being installed. Wait until it has finished." and the page stays as it is (no "Rebooting" screen). When the update is written, the Firmware page asks for the reboot. (The power button is ignored in that phase too – do not test that by holding the button.)

**Rescue mode** (do not provoke it; only if the box ever ends there – slow blinking orange USB LED)

20. `ssh root@<IP>` is refused. Press the USB button (or the reset button): the LED blinks fast, `ssh root@<IP>` (password `shareos`) works for 30 minutes.

## 14zr. DNS filter: switching off and on (0.3.0-beta.7)

Needs the DNS filter on with the default list. Best with the router handing out the box as DNS server.

1. *Services*: the DNS filter shows "running" (green).
2. `cat /etc/resolv.conf`: if the box's own address is the only DNS server from the network, the router follows as a second `nameserver` line.
3. DNS FILTER tab: untick *Switch on the DNS filter*, *Save* → "off"; *Services* shows it as stopped. On the box `nslookup github.com` still answers (through the router).
4. Tick it again, *Save* → "starting …" for about a minute, then "running" with the rule count of the list (not 0). The moment it shows "running", `nslookup doubleclick.net 127.0.0.1` answers `0.0.0.0`.
5. Wait two minutes: still "running"; `uci get dnsfilter.main.enabled` = `1`; *Services* shows it running.
6. The status shows *Local names* (the box's names); `nslookup <box name>.<local domain> 127.0.0.1` gives the box's address, and another device of the local domain resolves through the router.
7. Restart the box: the filter is on again after the boot, as before.

## 14zq. Remote access for Transmission programs (0.3.0-beta.6)

Needs the system app `transmission-daemon`, the Transmission app 1.4.0+ (ShareOS-Apps) and a user with *Files*, e.g. `anna`. On a PC or phone in the home network: Transmission Remote GUI, Transmissionic or Tremotesf.

1. *Services → Torrents*: "Switched off". Tick *Switch on remote access for torrent programs*, ports 9091/9092, *Save* → tag "running", address `http://<box>:9091/transmission/rpc` (and `https://<box>:9092/…` with HTTPS on). In the terminal: `netstat -ltn | grep 909` shows both ports.
2. Log in as `anna`, Transmission app → *Settings* → tab *Remote access*: tick *Allow remote programs for my account* → a password like `k7wm-…` is shown once (*Copy*). The tab lists host, port, RPC path `/transmission/rpc` and the user name.
3. In the remote program: host = the box, port 9091, path `/transmission/rpc`, user `anna`, the password. It shows anna's torrents; download folders appear as `/home/Downloads` (`/<root>/<path>`). Add a magnet link, pause, change the folder to `/home/<folder>`: works. A folder outside anna's (`/etc`, another user's) is refused with a message.
4. With the box password or a wrong password: "401" / sign-in fails. Five wrong passwords in a row: the program gets "too many wrong passwords" for 10 minutes (`ls /tmp/shareos-tremote/`).
5. `curl -u anna:<password> -H 'Origin: http://x' -d '{"method":"session-get"}' http://<box>:9091/transmission/rpc` → 403 (no browser access); `http://<box>:9091/` in the browser → 404, there is no web interface.
6. From outside the home network (e.g. a port forwarding to 9091 for the test, phone on mobile data): refused (403 "only from the home network"). Over Tailscale or the VPN of the box it works.
7. App → *New password*: the program loses access until the new one is entered. Admin → *Services → Torrents* → *Revoke password* for anna: the same. App: untick → `/etc/shareos/tremote/anna` is gone.
8. Switch the remote access off under *Services → Torrents*: ports 9091/9092 are closed; after a restart it stays off (or on, if it was on).

## 14zp. Vault shares (0.3.0-beta.5)

Needs a drive with ext4 (or Btrfs) and two users with SMB access, e.g. `jan` (admin) and `anna`.
1. *Shares → New share* `vault`, *jan* and *anna* "read & write", tick *As a vault …*, default time 15 minutes, *Save*. *Guests* and *NFS* are greyed out. The card shows *VAULT* and *locked*.
2. On a PC: `\\<box>` does not list `vault`, `\\<box>\vault` is refused. In the terminal: `getfacl /mnt/<drive>/vault` shows no `user:anna` / `user:jan`.
3. Log in as `anna` → *My ShareOS*: the card *vault* has *Unlock*. A wrong password: "wrong password". The right one with 5 minutes: *open until HH:MM*, `\\<box>\vault` works for anna (copy a file in). Log in to the share as `jan` from another PC: refused.
4. Admin *Shares*: the card shows *anna: open until …* and *Lock now*. Wait until the time is over (or *Lock now*): within a minute the share disappears; an open Explorer window of anna gets "access denied".
5. `reboot`: every vault is locked after the start.
6. Edit the share, untick *As a vault*: it is a normal share again for jan and anna.

## 14zo. Redraws keep input and scroll position (0.3.0-beta.2)

1. *System → Firmware*: *FILE* → choose a `.sysupgrade.tar` and take your time in the dialog (> 30 s): the file is shown at the first try.
2. Same page: open the release notes, scroll down, wait 1 minute: the page stays where it is.
3. First-run wizard (or *User → New user*): type a password slowly, wait 10 s: the fields keep their content.
4. Save a user: the form closes as before; *New user* starts empty.
5. New (claimed) box: right after the login the setup wizard appears, not the overview first.

## 14zn. Hardening (0.3.0-beta.2)

1. After the update, in the terminal: `sysctl kernel.kptr_restrict kernel.sysrq net.ipv4.conf.all.rp_filter` → `2`, `176`, `2`.
2. *System → Logs*: the kernel log still shows (read by the box as root).
3. Tailscale / OpenVPN (if installed) connect as before; SMB, NFS and the web interface work.

## 14zm. Claiming a new box (0.3.0-beta.2)

Needs a box you may reset (factory reset deletes the settings, not the data disks).
1. Update a box that is in use: it keeps its password, SSH works as before (no lock on updates).
2. *System → Power & reset → Reset to factory settings* (or reset button ≥ 15 s). After the restart the login page says "This box is not set up yet …"; `ssh root@<box>` is refused.
3. Choose a password without pressing the button: "Set password" stays greyed out.
4. Press the USB button on the front briefly: the page says "Button detected …". The same with a short press of the reset button (under 5 s). Type a password twice (min. 8), *Set password*: you are logged in, the wizard has no password step. SSH works with the new password.
5. Wait more than 2 minutes after the button: the window is closed again ("press the USB button first").
6. Reset button 5–10 s (access reset): after the restart the box asks to be claimed again; data, users and shares are kept.
7. ShareOS Desktop 0.2.3, *Set up box* on such a box: it asks for the USB button and the password, then continues with the setup.

## 14zl. Folder browser, copy and paste (0.3.0-beta.2)

1. *Shares → New share* → *Browse …*: the folders of the chosen drive appear. Go into a folder, *Up* goes back. *New folder* creates one and opens it. *Choose this folder* fills in "FOLDER ON THE DRIVE".
2. *Services → Media server* → *Add subfolder*: first the shares, then their folders (e.g. `Medien/TV Shows` – with a space). Choose, set *videos only*, *Save*. In the terminal: `grep media_dir /tmp/shareos-dlna/minidlna.conf` shows `media_dir=V,/mnt/<drive>/Medien/TV Shows`; the TV shows only that folder.
3. *Remove* on the row and *Save*: the folder is gone from the media server.
4. *Cloud → New job*: choose a share, *Browse …* next to *SUBFOLDERS*, pick a folder, upload. Only that folder arrives in the cloud. The job list shows `Freigabe <name> / <folder>`.
5. As a plain user with *Files* under *MY CLOUD*: the browser shows only the own shares and the personal folder. Without *Files*: the dialog says the folder has to be typed.
6. *Shares → Files*: select files, *Copy* → *Paste (n)* appears. Go into another folder (or switch the drive/share), *Paste*: the files are there, the originals too. *Paste* again: "already exists". *×* removes the button.
7. *Cut* → paste in another folder: the files are moved, the button is gone. In a read-only share *Paste* is greyed out; *Copy* still works there.

## 14zk. Plain users stay logged in (0.3.0-beta.1)

1. Log in to the web interface as a plain user (not an admin), open any page, reload it (F5): the page stays, no login.
2. Log out, then use the browser's back button and reload: the login appears (the session was ended on the box).

## 14zj. Transmission: own peer port (0.3.0-beta.1)

1. Transmission app → settings → connection: set the peer port to e.g. `52140`, save. The app shows 52140 afterwards (also after closing and opening it again).
2. On the box: `cat /mnt/<drive>/home/<account>/.config/transmission-daemon/.shareos-peerport` → `52140`; `netstat -ltn | grep 52140` shows the daemon.
3. Forward the port in the router; *test port* in the app: open.
4. Invalid values give an error instead of "saved": `80`, `70000`, `22000` (Syncthing), `8200` (DLNA), another account's port.
5. Restart the box: the port stays 52140.

## 14zi. Settings backup with recovery mode (0.3.0-beta.1)

1. System → General → *BACK UP*: without a password, *Include the HTTPS certificate (with key)* and *Include the own CA* are greyed out. Enter a password (at least 6 characters): both can be chosen. *Download backup*. The file shows `host`, `created` and `version` in plain text, everything else is encrypted.
2. Change something that differs from the backup (e.g. delete a user, delete a share).
3. *Restore*: choose the file, password, *Verify*. The preview lists users, groups, shares, services, apps, certificate and own CA. *Restore* → *Restore and restart*.
4. After the restart, log in with the root password **from the backup**: the **recovery mode** page appears. Everything is ticked; network and device name are already right.
5. Untick an app, for example, then *Apply and restart*. Afterwards users and shares are back (Shares → User; log in over SMB from a PC with the old password).
6. Apps → *Installed*: the chosen apps are installed after the start (internet needed; `grep shareos-restore-apps /var/log/messages`). Without internet, *APPS FROM THE BACKUP* with *Install apps from the backup* shows up at the top.
7. With an own CA: the certificates issued for other devices are listed again under certificates, and a PC with the CA installed keeps trusting the box. If *Reuse the HTTPS certificate from the backup* was chosen, the fingerprint is the same as before.
8. Restore once more and choose *Take over nothing else* in recovery mode: the box stays as it is; only password, network, name, time zone and drives came from the backup.

## 14zh. Syncthing, Transmission on a small CPU, Zabbix for apps (0.2.0-beta.20)

1. **Syncthing:** Apps → Store → **Syncthing** (brings the system app "syncthing", 12 MB). Open it as root: after a few seconds *● Running*. *ID of this device* shows the ID and a QR code.
2. On a PC (Syncthing installed) or a phone (Syncthing app): add the box's ID as a device. The app shows the request at the top → *Add …* → *Save*. *Other devices* shows it as *connected*.
3. *＋ Folder*: name `Test`, folder `data/SyncTest` (it is created), share with the PC → *Save*. On the PC, accept the folder. A file put into it on the PC arrives on the box (file browser), and one put in on the box arrives on the PC. The folder shows *up to date*.
4. Share a folder from the PC to the box: the app shows *… wants to share the folder …* → *Accept …*, choose the folder, *Save*.
5. A **user** opens Syncthing from *My ShareOS*: a different ID, no devices or folders of root. Folders only inside "My folder" and the user's shares; synced files belong to the user. `ps` shows one `syncthing serve` per account, `netstat -ltn` no port 8384; the sync ports are 22000 (root) and 22000 + n.
6. `top` in System → Terminal: note the memory of `syncthing` (expected about 40–60 MB per account).
7. **Transmission:** on a new account (or after deleting `.shareos-defaults` and the `settings.json` in its state folder), Transmission's preferences show 60/30 peers, a download queue of 3 and µTP off; `top` shows `transmission-daemon` with NI 10. Change a value and restart the box: the value stays.
8. **Firmware page:** System → Firmware → *Verify*: *VERSIONS from GitHub* lists 3 versions, *Show all (n)* the rest, *Show fewer* folds them again.
9. **Transmission watch folder** (once the Transmission app offers it): set a watch folder in "My folder", copy a `.torrent` file into it with the app closed – the torrent shows up in the app, the file is renamed to `.torrent.added`. It is still set after a restart of the box. For the account autobrr hands its torrents to, the watch folder cannot be set.
10. **Zabbix for apps** (once the Zabbix Agent Config app uses `ShareOS.zabbix`): as an admin, change the server in the app → `shareos-zabbix status` shows it; set a PSK → the app only shows that a key is set. As a user, the app gets no access.

## 14zg. iPhone/iPad: SMB shares writable (0.2.0-beta.19)

1. `grep -c 'vfs objects = streams_xattr' /etc/ksmbd/ksmbd.conf` counts every share on ext4/Btrfs (and the section of every personal folder); shares on FAT/exFAT/NTFS don't have it.
2. iPhone/iPad, *Files* app → *Connect to Server* → `smb://<box>`, as a user with write access: create a folder, upload a file, rename, delete – all of it works (read-only before).
3. Windows and macOS write as before.

## 14zf. Dynamic DNS, certificates, printers, UPS (0.2.0-beta.18)

1. **Dynamic DNS:** create a name at duckdns.org. System → Network → DynDNS: *DuckDNS*, name and token, *Save*. After a few seconds the right side shows *up to date* with the public address; `nslookup <name>.duckdns.org 1.1.1.1` shows it. A wrong token: *Error* and a message.
2. **Own CA:** *Create certificate authority*, *Use for this box* (the page reconnects), download *Root certificate* and install it on the PC as a trusted root CA: `https://<box>/` opens without a warning. Issue a certificate for another device (e.g. `router.home.lan, 192.168.1.1`), download certificate and key.
3. **Let's Encrypt** (dynamic DNS with DuckDNS or Cloudflare): *Get certificate* with *Test mode (test CA, browsers warn)* – after up to 3 minutes *active (test)*. Then without test mode. On errors: `cat /tmp/shareos-acme.log`. *Switch off* goes back to the self-signed certificate.
4. **Printers:** install the system app *ipp-usb + p910nd*, connect the printer over USB, Services → Printer → *Share printers in the network*. A current printer shows *Without driver (IPP over USB)*; Windows 10/11 finds it under "Add printer", a multifunction device scans with the "Scan" app or "Mopria Scan". An older printer shows port 9100; *Test page*. Unplug the printer: it disappears after a few seconds.
5. **UPS:** install the system app *Network UPS Tools*, connect the UPS over USB, Services → UPS → *Monitor the UPS*, shutdown *After some time on battery*, 2 minutes. Charge and model show up. Pull the UPS's mains plug: message "Power failure", after 2 minutes the box shuts down, then the UPS switches off; plug it back in: UPS and box come on. On problems: `shareos-ups status`, `cat /tmp/shareos-ups/driver.log`.

## 14ze. Take over an existing drive (0.2.0-beta.17)

1. Put in a disk with data (e.g. from Alt-F, ext4) that ShareOS does not know yet. Storage → Drives: the disk shows **“Take over sdX2”**.
2. Click it, enter a name (e.g. `data`): the drive appears mounted, `ls /mnt/data` shows the old folders, nothing was erased. If there was no apps area yet, it is on this drive now (`APPS`).
3. Shares → new share on an existing folder: the files are visible over SMB.
4. Restart: the drive is mounted again. The button is gone for this partition.

## 14zd. SMB compatibility mode (0.2.0-beta.17)

1. Shares → Services → SMB: switch on *Compatibility mode (SMB 2.1 at most)*. `grep protocol /etc/ksmbd/ksmbd.conf` shows `server max protocol = SMB2_10`.
2. On Windows close all Explorer windows of the box, `net use * /delete /y`, open the share again. `Get-SmbConnection | Select-Object ServerName,Dialect,Signed` shows `2.1`. Copy a large file: with signing about 9–14 MB/s (DNS-320L), with SMB 3 and the crypto engine (default) about 19–23.
3. Switch it off: the line is gone, after reconnecting `3.1.1` again.
4. Crypto engine: `lsmod | grep cesa` shows `marvell_cesa`; after a signed copy `dmesg | grep AES-CMAC` shows "AES-CMAC signatures through cbc(aes)", `top` while copying shows `irq/…-f1030000` instead of a ksmbd thread at over 60 %.

## 14zd. SMB, taking over disks, schedule, header (0.2.0-beta.17)

1. SMB signing through the crypto engine: `lsmod | grep marvell_cesa` shows the module, `cat /sys/module/ksmbd/parameters/cbc_cmac` shows `Y`. Copy a big file from a Windows PC: about 18–23 MB/s (6–11 before). In PowerShell `Get-SmbConnection | fl Dialect,Signed` shows `3.1.1` and `True`.
2. Shares → Services → SMB → switch on *Compatibility mode (SMB 2.1 at most)*, *Save*; reconnect on the PC: `Dialect` is `2.1`. Switch it off again: `3.1.1`.
3. Put in a disk with data from Alt-F or the D-Link firmware: Storage → Drives shows **“Take over <partition>”**. Click it: the volume appears, the files are there, nothing was erased. A RAID 1 from Alt-F shows up as a mirror.
4. System → Power & reset: without times it shows *No times set up.* and *off*. *Set up* opens the table; enter today *off* 3 minutes and *on* 6 minutes ahead, *Save*: the overview shows the day with *on … · off …*, the next switch-on with its date and *active*. The box switches itself off at the off time and on again at the on time. *Power off* at the top right names the next switch-on in its dialog.
5. Header with several notices (update, message, VPN, apps) in a narrow window: everything stays on one line, the rest is behind **+N**; a click opens the list, a click elsewhere closes it. The "update available" message is not counted in *MESSAGE* while *UPDATE* is shown.
6. As a user: *My ShareOS* has the tab **APPS** with all apps; the start page shows only the favourites. As admin: System → General shows *DEVICE & ACCESS* between *App & Widgets* and *About*.
7. DNS-320 rev A (testers wanted): after flashing the box starts and stays up.

## 14zc. OneDrive (0.2.0-beta.16)

Needs a Microsoft account with OneDrive and rclone (Cloud → *Install rclone*).

1. Cloud → *Add account* → Microsoft OneDrive: sign in, paste the address, *Add*. `grep -A6 '^\[<name>\]' /etc/shareos/cloud/rclone.conf` shows `drive_id` and `drive_type`. *Test* lists the folders; a download job runs without SSH.
2. The same as a user under *My ShareOS* → Cloud: the account goes into the user's `~/.config/rclone/rclone.conf`.
3. A share with its path in a user's personal folder (e.g. `home/anna`), an admin job *Download* into it, *Start now*: `ls -la /mnt/<volume>/home/anna` shows the new files as `anna users`; the user opens them over SMB.

## 14za. Zabbix agent (0.2.0-beta.15)

Needs a Zabbix server 7.0 or newer in the network (e.g. the one at work or a test server in Proxmox).

1. Apps → Store → system apps → install **Zabbix Agent**. `ls -l /opt/shareos/sysapps/` shows `zabbix-agent` as a folder on the flash (no link to the drive). `shareos-zabbix status`: `"installed": true`, `"running": false` – without a server it does not start.
2. `echo '{"enabled": true, "server": "<zabbix-server>"}' | shareos-zabbix set` → `"running": true`. `ps | grep [z]abbix` shows three processes of the user `zabbix` (main, collector, active checks), `netstat -tln | grep 10050` is empty.
3. Memory: `for p in $(pgrep zabbix-agentd); do grep VmRSS /proc/$p/status; done` – only a few MB together (please note the numbers).
4. In the Zabbix server import the template `docs/zabbix/shareos_template.yaml`, add a host with the box's name (templates *Linux by Zabbix agent active* and *ShareOS by Zabbix agent active*). After 1–2 minutes *Latest data* shows CPU, memory, network and `Box: temperature`. *Discovery rules → Disks in the bays / RAID arrays → Execute now*: the disks (without USB sticks) and the RAID appear, with temperature and rating as under *Storage → Health*.
5. Encrypted: `openssl rand -hex 32` (on the PC), then `echo '{"psk_identity": "<box> PSK", "psk": "<key>"}' | shareos-zabbix set`; on the host in Zabbix *Encryption → PSK* with the same values. The values keep coming, `shareos-zabbix log` shows no TLS errors.
6. Let a disk sleep (`hdparm -y /dev/sdb`), wait 30 minutes: `shareos-zabbix get disk sdb standby` → `1`, the temperature stays the last value, `hdparm -C /dev/sdb` still says *standby*.
7. `grep zabbix /etc/crontabs/root` shows `*/30 … shareos-zabbix collect`. Restart the box: the agent runs again (Services → Status: "Monitoring (Zabbix agent)"). `echo '{"enabled": false}' | shareos-zabbix set`: stopped, no cron line, stays off after a restart.
8. Remove the system app: the agent stops.

## 14zb. Start log and power schedule (0.2.0-beta.15)

1. Restart the box, wait 6 minutes. System → Logs → *Start log …*: the start is listed with its date; it shows system log, kernel, addresses, routes, ports, processes, mounts and RAID. In the terminal: `shareos-bootlog list`, `ls -l /etc/shareos/bootlog` (a few KB each).
2. Restart three more times: `shareos-bootlog list` shows only the newest 3.
3. System → Power & reset → *Schedule*: switch it on, set switching off today in 5 minutes and switching on 10 minutes later, *Save*. The page shows the next switch-off and switch-on; `shareos-power status` shows the same times and the wake-up alarm under `alarm`.
4. At the switch-off time the box shuts down cleanly; at the switch-on time it comes on by itself (DNS-320L, DNS-320 rev B, DNS-327L). `grep shareos-power /var/log/messages` or the start log shows "scheduled switch-off, back on …".
5. While a RAID rebuild runs the switch-off is skipped (noted in the log). Switch the schedule off: `shareos-power status` has no next switch-on/off, `grep shareos-power /etc/crontabs/root` is empty.

## 14z. New in 0.2.0-beta.13 / beta.14

1. Open *Paperless*, then *Shares*: the shares page appears (before, the Paperless page stayed).
2. System → Terminal → *In its own window ↗*: a window (not a tab) opens with a working shell; the page says "The terminal runs in its own window", *Show here* brings it back into the page.
3. BeatBox → *⚡ To WinWeb*: WinWeb Player opens and can open files from the box (*+ From the box*).
4. SysMon, NetTunnel or another app with more permissions is **not** given access when a simpler app opens it (no files in that window).
5. (beta.14) `ls -ld /mnt/*/.shareos` shows `drwx--x--x`; the system app autobrr starts (APPS → autobrr, or `shareos-autobrr start`).

## 14y. Permission notify (0.2.0-beta.12)

Needs an app with the permission `notify` (e.g. HomePing in a version that uses it) – or an own test app with a job that calls `shareos-app-notify warn test "Test" "Hello"`.

1. APPS → the app → *Permissions*: the tag *Send notifications* with its explanation.
2. Run the app's task (APPS → Tasks → *Run now*): System → Messages shows "<App>: Test" with the text; with e-mail or push set up it also arrives there.
3. A task that calls `shareos-app-notify clear test` marks the message as resolved.
4. More than 20 messages an hour are refused (`too many messages` in the task's log).
5. Remove the app: its open messages are marked as resolved.

## 14u. Permissions sysinfo, netcheck, docker, tuya (0.2.0-beta.11)

Needs the apps SysMon, HomePing and DockerDeck in a version with these permissions (ShareOS-Apps) – or an own test app.

1. As root open SysMon: CPU, memory, temperature and fan match the ShareOS overview; the process list shows e.g. `rpcd`, `uhttpd`, `smbd`/`ksmbd`. Start `sleep 600 &` in the terminal and end it in SysMon: `ps | grep [s]leep` is empty. Ending `rpcd` is refused.
2. HomePing: add the router (ping), the box itself (`tcp` port 22) and a web interface (`http://…`) – green with times. A device switched off turns red.
3. DockerDeck: add a Docker host with its API open (`http://<server>:2375`; on the server e.g. `-H tcp://0.0.0.0:2375`, home network only). The containers appear with their state; *Restart* really restarts a container (`docker ps` on the server), *Log* shows its output.
4. TuyaPulse (version with `tuya`): *Search* finds the Tuya devices on the home network (IP, device id, protocol). Add a device with its local key (from the Tuya cloud, e.g. with `tinytuya wizard`): the switch switches the real device, the state matches the Smart Life app. A wrong local key gives an error. In the terminal the same works with `shareos-tuya discover 6` and `shareos-tuya status <ip> <id> <key> 3.3`.
5. Open them as a normal user (e.g. anna): the apps report "no access".
6. System → Backup: the file contains `dockerhosts`.

## 14t. Personal folder for admins (0.2.0-beta.10)

1. As root open ShareNotes (or another app with `files`) and add a note: the bottom line reads `Box: 🏠 home/notes/`. In the terminal: `ls -la /mnt/<apps drive>/home/root/notes/` shows the note; `/mnt/<apps drive>/home/root` is `drwx------ root`.
2. No new folder `notes` appears at the top of the drive (`ls /mnt/<drive>/`).
3. In root's file browser "Personal folder" comes first, then the drives as before.
4. An admin account with its own personal folder (e.g. jan): apps store their files under `/mnt/<drive>/home/jan/`.
5. Move old notes from the top: `mkdir -p /mnt/data/home/root && chmod 700 /mnt/data/home/root`, then `mv /mnt/data/notes /mnt/data/home/root/` – ShareNotes shows them again.

## 14s. FAV APPS and Appearance (0.2.0-beta.10)

1. As root: Apps → Installed – every web app has a small star at the top right (system apps like nano do not). Click two: the star fills, and the bar **FAV APPS** with both apps appears above "Installed apps" (in the order they were marked). In the table view the star is next to the name.
2. Overview: the bar sits directly above "Status". A click on an icon opens the app (in the page or in a window of its own, as set).
3. System → Appearance → **FAV APPS**: "Show names below the icons" off → icons only; "Show the “FAV APPS” app bar" off → the bar is gone from the overview and Apps. Switch it on again. In the terminal: `uci show shareos.ui | grep fav`.
4. Log in as a user (e.g. anna): My ShareOS → My apps has stars; a favourite appears as a bar at the top. anna's favourites are independent of root's; Appearance → both switches only affect anna (`uci show accounts.anna | grep fav`).
5. Appearance in a wide window: the panels stand in two columns; narrow window (or phone): one below the other, full width.
6. The tabs Apps, Cloud and Paperless no longer show "NEW".
7. Log in over SSH: the greeting reads `ShareOS 0.2.0-beta.10 on <model>: web interface http://<ip>/, link … Mbit/s.` (no "test system", no password).

## 14r. autobrr (0.2.0-beta.9)

Needs an apps drive, the system apps `autobrr` and `transmission-daemon` and an app with the permission `autobrr` (ShareOS-Apps).

1. Apps → Store → system apps → install **autobrr**. After about a minute: `ps | grep [a]utobrr` shows the service as the user `autobrr`; Services → Status: "Download automation (autobrr)" running.
2. In the terminal: `/usr/sbin/shareos-autobrr status` – `"ready": true`; `ls -la /mnt/<drive>/.shareos/autobrr` belongs to `autobrr` (0700), `/etc/shareos/autobrr/secret.json` root only.
3. In the app choose the account for the hand-over (e.g. anna): `ls -ld /mnt/<drive>/.shareos/autobrr-drop` → `drwxrws--- anna autobrr`. Restart anna's Transmission: its `watch-dir` is that folder.
4. Switch the web interface on and set a password: `http://<box>:7474` opens autobrr, sign in with `admin` and the password. Add an indexer/IRC and a filter with the action *Watch dir* → `/mnt/<drive>/.shareos/autobrr-drop`.
5. Copy a `.torrent` file into the hand-over folder for a test (as root, `chown anna:autobrr`): it disappears after a few seconds and is in anna's Transmission.
6. `cat /proc/$(cat /tmp/shareos-autobrr/pid)/status | grep VmRSS` – about 40–60 MB. Restart the box: autobrr runs again. In the app: switched off → stays off, also after a restart.

## 14q. App folders for accounts without "Files" (0.2.0-beta.9)

1. Users → an account (e.g. lisa) with web interface but **without** "Files".
2. Sign in as lisa → My ShareOS → open ShareNotes: no notice "No access to the folders of the box", the bottom line says `Box: 🏠 app/notes/`.
3. Create a note. In the terminal (as root): `ls -la /mnt/<apps drive>/.shareos/userdata/lisa/notes/notes/` shows `note_….json`, owner lisa; the folder `userdata/lisa` is `drwx------`.
4. As lisa: My ShareOS still shows no file browser; over SMB the folder is not visible.
5. Restart the box or open the app again: the note is still there (also in another browser).
6. Apps → Installed → remove ShareNotes: `userdata/lisa/notes` is gone. Delete the account lisa with "delete data": `userdata/lisa` is gone.

## 14p. Services of system apps (0.2.0-beta.9)

1. After the update in the terminal: `ls /etc/init.d` shows `S90services`, no more `S93tailscale`, `S94vpn`, `S95transmission`, `S96dlna`; `/usr/lib/shareos/apphooks` is gone.
2. `shareos-apps services list` lists the installed services, e.g. `tailscaled` with `control` `tailscale`. Packages from before beta.9 show `"legacy": true`.
3. Services → Status: Remote access (Tailscale), VPN (OpenVPN), Torrents (Transmission), Media server (DLNA) – depending on the installed system apps – with "running" / "stopped". Tailscale *Stop*: `ps | grep [t]ailscaled` is empty; *Start*: runs again.
4. Services → Autostart: untick *start* for Tailscale, restart the box: `tailscaled` does not run. Tick it again, restart: it runs (the box is back in the tailnet by itself).
5. After a restart in the system log (`grep shareos- /var/log/messages`): `shareos-services` reports the started services, the controllers (`shareos-tailscale`, `shareos-transmission` …) their output.
6. Remove the system app *tailscaled* and install it again: the service stops, and runs right after installing.
7. Upload an own system app with `"service": { "control": "nothere" }`: refused with "this ShareOS has no service controller".

## 14ze. DNS-1200-05 (0.3.0-beta.20)

Before the first update from ShareOS, D-Link's firmware is still in the
second bank; **the first update writes that bank, D-Link is gone
afterwards.** Test the way back first.

1. D-Link's web interface: *System Management → Firmware Upgrade* →
   `ShareOS-<version>-DNS-1200-05-rev-Ax.bin` → *Apply*. The box restarts
   by itself into ShareOS.
2. `http://<box-IP>/`, plug in or remove a USB stick (from 90 seconds after
   the start on): the page lets you choose the root password; follow the
   wizard. `grep shareos-claim /var/log/messages` shows the USB device.
3. After a minute: `shareos-bank status` shows the running bank confirmed
   (state `1` for it, `0` for the other).
4. Change a setting (e.g. the device name), restart: the setting is still
   there (`mount | grep overlay` shows `jffs2` on `mtd:cfg2`). SSH works
   before and after the restart, with the same host key (`/etc/dropbear` is a
   directory).
5. Factory reset in the web interface, then claim with the reset button held
   until the display shows "Reboot System": the page lets you choose the
   password at once; the next `reboot` goes through the microcontroller (off,
   on again about 30 seconds later) and the display shows the name again.
6. Hold the power button until the display shows "Shutdown System": the box
   shuts down and switches itself off about 30 seconds later.
7. Way back (only before the first update): `shareos-bank switch`, restart –
   D-Link starts and confirms its bank.
8. Update: install ShareOS again as in step 1, then on the firmware page
   install a newer `.sysupgrade.tar` (from GitHub or as a file). The box
   restarts into the other bank; the firmware page shows the result, the
   settings are kept. `shareos-bank status` shows two ShareOS banks.

## 14zg. First-time setup: what is on the disks

The last step of the first-time setup (*System → General → Run first-time
setup again* shows it again):

1. Disks with a file system or RAID of another firmware (Alt-F, D-Link,
   another ShareOS) and no drive set up yet: *Data found on the disks* with the
   partitions; the button is *Done & take over drives* and leads to *Storage*
   **without** the wizard (it would erase) – *Take over …* is at the disk.
2. Blank disks: *No file system found on the disks*; the button is *Done & set
   up storage* and opens the wizard.
3. No disk: *No hard disk found.* Drives set up already: no banner.

## 14zf. ShareOS Lite on the DNS-323 (in development)

Only with a serial console attached (115200 8N1): kernel and start system are
in the flash once. Files: the release, or the artifact `shareos-dns323-lite` of a build. Never `saveenv`.

1. **Start without a system on a disk**, a USB stick (FAT/exFAT/ext4) with
   `ShareOS-<ver>-DNS-323-Lite.sysupgrade.tar` plugged in. The console says
   `no ShareOS system on a disk – fetching it into RAM (live)`, then
   `package on sdb1 …` and ShareOS starts. A package with another kernel than
   the flash is written first (`writing uImage … do not switch off`) and the
   box restarts by itself.
2. **Without a stick and without a release on GitHub:** `RESCUE MODE`, the
   reset button opens SSH for 30 minutes; a package copied with
   `scp -O … root@<box>:/tmp/pkg/` is taken and the start goes on.
3. **Live:** every page has the banner *ShareOS is not installed yet* with a
   button to *Storage*; *Overview* says *Booted from RAM*; *System → Firmware*
   installs nothing while the system runs from RAM.
4. **Storage → set up a disk** with ext4 (the wizard says that the drive takes
   the system). A dialog *ShareOS is installed* asks for the restart; after
   *Cancel* the banner keeps the button *Restart now*. A drive with another
   file system: the banner says *Installation failed* with the reason.
5. **From the disk:** the console says `system: slot a, ShareOS <ver> on
   /dev/sd…`; settings and users are still there; *Overview* says *Booted from
   Disk*, *Settings are kept*; no message about file system errors.
6. **Update** (*System → Firmware*, the file upload with the next
   `.sysupgrade.tar`): after the restart `update: system <ver> goes into slot
   b`, `system: slot b …`, and `system in slot b confirmed` at the end of the
   start.
7. **Power:** off from the web interface and by the power button (the box
   switches off), on by the button – it starts from the disk again.
8. The disk with the system cannot be erased under *Storage* while it runs.
9. **The stick as the way out, reset button:** the box runs from a disk, the
   stick with the current package is plugged in. Switch off, switch on and
   hold the reset button until both disk LEDs flash three times. Console:
   `reset button held at the start – the disks stay as they are – fetching it
   into RAM (live)`. The banner says *ShareOS was started from memory with the
   reset button.* Restart without the button: `system: slot …` from the disk,
   settings as before.
10. **An older package on the stick** (and none beside it): start as in 9.
    The console says `the package (ShareOS <old>) is older than the box
    (ShareOS <ver>) – not used`, the flash is not written, the box waits in
    rescue mode (right disk LED slow).
11. **Signs of the LEDs:** right fast while the system is fetched, both fast
    together while `writing urootfs/uImage` is on the console (a newer
    package), right slow in rescue mode. Left and right in turn belongs to a
    drive whose file system cannot be mounted – only try it with a disk that
    may be damaged on purpose.

## 14zzi. Fan, sleeping drives and NetBIOS (0.4.0-beta.7)

1. *System → Power & reset → Fan*: switch on *Stop the fan while the drives sleep*. When all hard disks sleep and the box is cooler than the temperature set there, the fan stops; when a disk wakes up, it runs again. SSDs and USB drives do not count.
2. A drive that ignores its spin-down time (*Storage → Drives*): about two minutes after that time ShareOS stops it itself, and it shows as asleep.
3. *Shares → Services → SMB*: switch on *Visible to older devices (NetBIOS)*. In the terminal `pidof shareos-nbns` shows a number; from a Linux PC with Samba's tools `nmblookup -A <address of the box>` lists the name of the box and the workgroup. Switched off, there is no number and no answer.

## 14zzk. Many sensors, the page after an update (0.4.0-beta.8)

1. With a dozen sensors that send a value every 30 seconds, leave *SensorBoard* open on *Day* for a few minutes: the graphs are there and nobody is signed out. In the terminal `pidof rpcd` shows the same number before and after.
2. Without that many sensors: `echo '{"ids":[1],"from":'$(($(date +%s) - 86400))',"to":'$(date +%s)',"step":300}' | shareos-sensors data` answers with `"step": 300` and a mean, a minimum and a maximum for every five minutes of the first sensor.
3. DNS-1200-05: after the restart of an update open *System → Firmware* at once. It says *The new system is running* and asks for no restart; within about a minute the result of the update appears without loading the page again. Within that minute *Restart* and *Power off* under *System → Power & reset* warn that the box would go back to the previous version – choose *Cancel*; *Factory reset* does not begin and asks to wait. (The first update to 0.4.0-beta.8 shows this already: the new system draws the page.)
4. Update channel: on a **new** box, or after *Factory reset*, the step *Updates* of the first-time setup has *Beta* selected, and *Stable* says that it brings no updates until the next finished version. On *System → Firmware* choose *Stable (releases)*: the page says that there is no finished version yet and names the channel *Beta*; *Check now* says the same and not "up to date". Back on *Beta (also pre-releases)* the versions are listed again. A box that is set up keeps its channel.

## 14zzl. DNS filter in the background (0.4.0-beta.8)

1. *DNS FILTER*: switch it on and save. The page says *applying the change …*, then that AdGuard Home is starting. Meanwhile open *Overview*, *Storage* and *Shares*: they answer as usual (on a DNS-323 a little slower; there the start takes about four minutes).
2. When it runs: pause it for 30 seconds, add a local entry and remove it, *Update lists*. Each says *applying the change …* and shows the result.
3. An AdGuard Home that hangs: `kill -STOP $(cat /tmp/shareos-dnsfilter/pid)` in the terminal. The web interface stays quick, also on *DNS FILTER*, and the filter can be switched off there (that takes up to 15 seconds). Then switch it on again.
4. On a box with 128 MB or less the page says before switching on that the start takes longer, or, without swap space, that it may not start.

## 15. Buttons

- **Reset button** (pin hole at the back or underneath, depending on the model), hold and let go:
  - shorter than 5 s: nothing;
  - **5–10 s** (orange USB LED blinks slowly): **access reset** – network back to DHCP (fallback `192.168.0.32`), root password `shareos`, web interface over http again with a new self-signed certificate; users, shares, apps and data stay; the box restarts;
  - 10–15 s (LED off): cancelled;
  - **15 s or longer** (LED blinks fast): **factory reset** – all settings and installed packages are removed, the data on the disks stays.
- **USB button** (front): safely removes all USB drives.
- What happened is in the system log (`shareos-buttons`).

## Back to Alt-F

1. Have the Alt-F `.bin` for the DNS-320L ready (e.g. `Alt-F-1.0-DNS-320L-rev-A.bin`).
2. In ShareOS, upload it under **System → Firmware → Install firmware file**.
   ShareOS checks it (D-Link format, checksums, device, size) and shows what
   is inside.
3. **Install** – kernel and boot system are written and read back. Then
   **Reboot**: Alt-F starts.
4. Alt-F then runs without its extra packages. Flash the same `.bin` once
   more from Alt-F's firmware page to get them back.

Back to ShareOS: flash the ShareOS `.bin` from Alt-F. As long as Alt-F has not
overwritten the `image` partition (step 4 skipped), the ShareOS system and
settings are still there; otherwise ShareOS installs itself again as in way A.
The D-Link firmware is best installed from Alt-F.

## If something goes wrong

| Sign | Meaning / fix |
|---|---|
| The orange USB LED blinks | Rescue mode: the reason and the SSH address are on the console. `shareos-install-ubi` is available there. |
| U-Boot reports a bad image header | U-Boot boots the D-Link rescue system on its own. Flash Alt-F from its web page. |
| The kernel hangs | Boot over TFTP as in step 2 and write the backup back: `flash_erase /dev/mtd1 0 0; nandwrite -p /dev/mtd1 uImage.bin` (mtd2 with `ramdisk.bin`) |
| Back to Alt-F completely | Easiest from the web interface (see [Back to Alt-F](#back-to-alt-f)). Without it: write the backup back (row above), then re-flash Alt-F's extra packages from Alt-F |

ShareOS never touches U-Boot, the MAC address or the D-Link rescue system.

# Supported devices and testers

*Deutsche Fassung: [GERAETE.md](GERAETE.md)*

ShareOS was developed on the **D-Link DNS-320L rev A**. From 0.2.0-beta.3 the
same system is built for the related Kirkwood boxes as well. They share the
processor family, the flash layout and the stock U-Boot; what differs (fan,
temperature sensor, buttons, LEDs, power-off) is described per model in
[`/usr/lib/shareos/board.sh`](../board/dlink/dns320l/rootfs-overlay/usr/lib/shareos/board.sh).

| Model | Release files | RAM | Status |
|---|---|---|---|
| DNS-320L rev A (A1–A4) | `ShareOS-<ver>-DNS-320L-rev-Ax.*` | 256 MB | **tested** (rev A4: one user's box with 0.4.0-beta.6, installed over the serial console – the way over D-Link's web interface is not confirmed there; the update through the web interface works, [#331](https://github.com/UniqueDroid/ShareOS/issues/331)) |
| DNS-320LW rev A (A2) | `ShareOS-<ver>-DNS-320L-rev-Ax.*` | 256 MB | **tested** (0.2.0-beta.20) – the white DNS-320L: same board and flash layout, uses the DNS-320L files |
| DNS-320 rev B | `ShareOS-<ver>-DNS-320-rev-Bx.*` | 128 MB | **partly tested** (0.4.0-beta.5: installed from the D-Link interface, board control, fan, temperature, clock, buttons, LEDs, RAID 1, [#314](https://github.com/UniqueDroid/ShareOS/issues/314)), more testers wanted |
| DNS-325 rev A | `ShareOS-<ver>-DNS-325-rev-Ax.*` | 256 MB | **tested** (rev A1, see below) |
| DNS-320 rev A | `ShareOS-<ver>-DNS-320-rev-Ax.*` | 128 MB | **tested** (rev A1: two users' boxes run it day to day – temperature, fan, LEDs, power button, disks, SMB, a RAID 1 of the D-Link firmware, USB scanner, updates up to 0.4.0-beta.6, [#163](https://github.com/UniqueDroid/ShareOS/issues/163), [#185](https://github.com/UniqueDroid/ShareOS/issues/185), [#325](https://github.com/UniqueDroid/ShareOS/discussions/325)); not reported yet: USB and reset button, start after a power cut, clock without network – up to 0.2.0-beta.16 it restarts in a loop after flashing (initramfs address, [#96](https://github.com/UniqueDroid/ShareOS/issues/96)); use 0.2.0-beta.17 or newer |
| DNR-322L rev A | `ShareOS-<ver>-DNR-322L-rev-Ax-devtest.*` | 256 MB | **devtest image** (root / shareos, device info, see below) from the build of the pull request, **not tried on hardware** ([#180](https://github.com/UniqueDroid/ShareOS/issues/180)) – the board of the DNS-320 rev A as a video recorder; system partition 70 MB, the NUUO partition is left alone. Front (D-Link manual): power button, power and disk LEDs and a USB port for a UPS – **no USB button** – once it is released, a new box is claimed with a short press (under 5 s) of the reset button on the back; the devtest image needs no claiming. There is no USB LED: the first installation and rescue mode blink the **power LED** (fast while installing, slowly in rescue mode). There is a second version, the DNR-322L **rev B** (case like a DNS-320L, a magnifier button on the front). Its board is not known yet – probably the one of the DNS-320L. This build is for rev A only (the rev is on the label underneath): **do not flash it on a rev B**. A boot log of a rev B (serial console or Alt-F's `dmesg`) would show what it needs. A first test needs a serial console at hand (see below) |
| DNS-1200-05 rev A | `ShareOS-<ver>-DNS-1200-05-rev-Ax.*` | 1 GB | **partly tested** (rev A1 with 0.3.0-beta.20: installation through D-Link's web interface, claiming, settings and SSH across restarts, USB, buttons and power-off, way back to D-Link). The update from ShareOS into the other bank works (0.4.0-beta.5 and the build before 0.4.0-beta.6), the first one removes D-Link's firmware. See [below](#cavium-octeon-d-link-dns-1200-05) |
| DNS-323 rev B1 | `ShareOS-<ver>-DNS-323-Lite.*` (from 0.4.0-beta.1 on) | 64 MB | **ShareOS Lite, tested on one rev B1**: installed through D-Link's web interface and from Alt-F, runs from its disk, updated from ShareOS, goes back by itself after an update that does not start. Rev C1 runs from its disk on two boxes (0.4.0-beta.4, #307), an update that writes the flash is untested there. Rev A1 untested. See [below](#shareos-lite-d-link-dns-323) |
| DNS-327L rev A | `ShareOS-<ver>-DNS-327L-rev-Ax.*` | 512 MB | **partly tested** (one user's box: installed over the serial console, starts from its flash, RAID 1, disks sleep, fan, clock, buttons, LEDs, FTP, SMB, an update from ShareOS to 0.4.0-beta.7, [#61](https://github.com/UniqueDroid/ShareOS/issues/61)). **Not tried yet: installing the `.bin` through the web interface of D-Link or Alt-F** – do that only with a serial console at hand, or wait for a report. See [board/dlink/dns327l](../board/dlink/dns327l/README.md) |

Not supported: DNS-321, DNS-343 (64 MB RAM, 8 MB flash – ShareOS Lite is built for the DNS-323 only).

## DNS-325 rev A1: what has been checked

First test on real hardware with a serial console (0.2.0-beta.7 and a build
of the fix for 0.2.0-beta.9).

- **Works:** boots from flash (from 0.2.0-beta.9; the beta.7 `.bin` restarts
  in a loop, see the [changelog](changelog/0.2.0.md)), model and RAM (256 MB), 1
  Gbit/s Ethernet, temperature sensor, clock, USB, the 6 flash partitions, the
  LEDs, the fan presets (quiet, balanced, cool), the power, reset and USB
  buttons (from 0.2.0-beta.10; before, `shareos-buttons` found no input device
  on this box), power-on after a power cut, an update through System →
  Firmware.
- **Users' boxes:** two DNS-325 rev A1 run ShareOS day to day
  ([discussion #88](https://github.com/UniqueDroid/ShareOS/discussions/88),
  0.3.0-beta and 0.4.0-beta.2): installed coming from Alt-F, updates and
  restarts, SMB, FTP, torrents, a camera recording over ffmpeg, disk
  temperatures as with the original firmware; the device info of one of them
  (Dec 2026) shows fan, sensor, LEDs, buttons and power-on after a power cut
  as expected.
- A DNS-325 that already runs the beta.7 image and restarts in a loop needs a
  serial console to recover (the old initramfs is in its flash).

## How the models differ

| | DNS-320L / 320 rev B | DNS-325 | DNS-320 rev A |
|---|---|---|---|
| Fan, temperature | Weltrend MCU on ttyS1 (`dns320l-daemon`) | `gpio-fan`, `lm75` sensor (kernel) | `gpio-fan`; temperature asked from the MCU on ttyS1 |
| Power button | GPIO 29, polled: hold it for 5–6 s | gpio-keys | gpio-keys |
| Power-off, power-on after a power cut | MCU | `gpio-poweroff`, GPIO 37 | `gpio-poweroff`, GPIO 37 |
| Clock (RTC) | MCU | kernel (`/dev/rtc0`) | kernel |
| LEDs | `dns320l:*` | `dns325:*` | `dns320:*` |
| D-Link signature | `DNS320L` / `DNS320B` | `DNS-325` | `DNS323D1` |

The DNR-322L rev A is the DNS-320 rev A in every row; its signature is
`DNR-322`, and its flash is laid out differently (`image` 70 MB, then
`nuuo package` 30 MB, `mini firmware`, `config`, `my-dlink` where the
DNS-320L has them).

**A model nobody has started yet:** if the kernel starts but cannot find its
initramfs (the address the stock U-Boot copies it to, last column of `MODELS`
in `post-image.sh`), it panics and restarts in a loop – U-Boot only falls
back to the D-Link rescue system when the kernel *image* is damaged, not
when the kernel fails later. Such a loop is ended through a serial console
(start from RAM, flash again). So the first test of a model wants a serial
console at hand; that is how the DNS-325 and the DNS-320 rev A were sorted
out ([#96](https://github.com/UniqueDroid/ShareOS/issues/96)).
What goes wrong there is known by now: the unpacked ShareOS kernel is 9.3 MB
and reaches from 0x8000 past 0x800000, the address Alt-F puts its initramfs
at (its kernel ends at 0x4d9200). U-Boot of the 3.4 series (DNS-325, DNS-320
rev A, DNR-322L) copies the initramfs to the address in its header, so
0x800000 lands inside the kernel; these models get 0x1000000. Starting the
build from RAM over TFTP takes the same path as starting from flash and tests
the address without writing anything.

One kernel serves all of them: post-image appends the model's device tree to the
kernel (the stock U-Boot passes none) and writes a `.bin` with the model's
signature. Initramfs and system are the same; the box finds its model in the
device tree at boot (`shareos-boardinfo`).

## For testers

**You need:** one of the boxes above with Alt-F or the D-Link firmware, a
USB stick (FAT32/exFAT/ext4), a network with DHCP. No soldering, no serial
console.

1. Download from the [latest release](https://github.com/UniqueDroid/ShareOS/releases)
   the two files with **your model's name**:
   `ShareOS-<ver>-<model>.bin` and `ShareOS-<ver>-<model>.sysupgrade.tar`.
2. Copy the `.sysupgrade.tar` to the USB stick and plug it in.
3. Flash the `.bin` on the firmware page of Alt-F or the D-Link interface
   (the box refuses files for another model).
4. The box restarts, installs the system from the stick (USB LED blinks fast,
   a few minutes) and restarts again into ShareOS: `http://<box-IP>/`,
   press the **USB button** on the front (or the reset button
   briefly, under 5 s), then choose the password for
   **root** (before 0.3.0-beta.2: password **shareos**).
5. Please check and report (GitHub issue, title "Test <model>"):
   - System → About: device and firmware name right?
   - Overview: temperature shown? Fan audible at the presets of System →
     Power & reset (quiet / balanced / cool)?
   - Power button: the box shuts down; it switches off completely?
   - Reset button 5–10 s: access reset (USB LED blinks slowly while held)
   - USB button: USB drives are removed safely
   - LEDs: status and disk LEDs (System → Power & reset)
   - After a power cut: does the box start again by itself?
   - System → Time: correct after a restart without network?
   - Storage: create a volume, share, copy files from a computer
   - Free memory after start (System → Terminal: `free`), above all on the
     128 MB boxes
   - The hardware report: System → Terminal → `shareos-check`, attach
     `/tmp/shareos-check.txt`

**The way back** is always there: System → Firmware → *Install firmware
file* with the Alt-F `.bin` (see [SWITCHING.md](SWITCHING.md)). If the box
does not start into ShareOS, U-Boot starts the D-Link rescue system ("mini
firmware"), from which Alt-F can be flashed. The data on the disks is never
touched.

## Adding a model

1. Device tree: in the kernel (`BR2_LINUX_KERNEL_INTREE_DTS_NAME`) or in
   `board/dlink/dns320l/dts/` (`BR2_LINUX_KERNEL_CUSTOM_DTS_PATH`).
2. A line in `MODELS` of `board/dlink/dns320l/post-image.sh` (firmware name,
   device tree, D-Link signature from `legacy/alt-f/mkfw.sh`).
3. A case in `board_detect` of `board.sh` (model text, LEDs, control,
   buttons) and in `tests/test-boards.sh`.

What Alt-F knew about a model – its device tree, kernel patches and board
scripts – is in the branch
[`alt-f-reference`](https://github.com/UniqueDroid/ShareOS/tree/alt-f-reference)
(the Alt-F tree that was in `legacy/alt-f` until 0.4.0-beta.6).

### Devtest image: the first image for a new model

A model that is being added is built as a **devtest image** until it has been
tested: status `devtest` in its `MODELS` line (files
`ShareOS-<version>-<name>-devtest.bin` / `.sysupgrade.tar`) and
`BOARD_DEVTEST=1` in its case of `board.sh`. Its testers get the files from a
build (Actions → artifact `devtest-dns320l`, `devtest-octeon` for the OCTEON
boxes), never from a release: the build keeps them out of the artifact
`shareos-dns320l` the release job takes, and the release job refuses devtest
files as well. Such a model can therefore be merged into `main` before it has
been tested.

On such a box:

- root keeps the password **shareos** – no claiming with a button (the buttons
  of a new model are not known yet). Web interface and SSH: `root` / `shareos`.
  Use it only in your own network.
- The overview and the messages say that it is a test image and link to the
  **device info**: `http://<box>/deviceinfo` (also open for admins on every
  other model). It collects what is needed to add the model – flash partitions,
  CPU, memory, device tree, LEDs, sensors, buttons (input devices), GPIOs,
  serial ports, I2C, USB, network, the U-Boot environment (read from flash,
  never written) and the kernel log – and offers it as a text file. MAC
  addresses and serial numbers are masked unless *Show MAC addresses and serial
  numbers* is ticked: attach the masked file to the issue of the model.
- In the rescue system (SSH after a TFTP or rescue boot) the same report:
  `shareos-deviceinfo > /tmp/info.txt`, then copy it with `scp`
  (`--full`: without masking).

When the model works: status `release`, `BOARD_DEVTEST=0`, and it goes into
the next release with the normal claiming.

## Cavium OCTEON: D-Link DNS-1200-05

A second platform next to the Kirkwood boxes: `make octeon`
(`configs/shareos_octeon_defconfig`, `board/dlink/octeon/`). Installed from
D-Link's own web interface, it runs from the flash like D-Link's firmware:
kernel, four cores, 1 GB, both SATA controllers with all five bays, the first
LAN port, USB, the sensors, the display, the fan, the buttons and all
services; its settings stay over a restart and it updates itself from the
releases. `board/dlink/octeon/patches/linux/` holds what the kernel needs for
this box: its wiring, and a driver for its flash.

> **Read this before the first update from ShareOS.** The box has two banks.
> The installation through D-Link's web interface puts ShareOS into one of
> them and keeps D-Link's firmware in the other: until then
> `shareos-bank switch` (see below) brings D-Link back. **The first update
> from ShareOS writes the other bank – D-Link's firmware is gone from the
> flash afterwards.** The way back is then D-Link's firmware file through
> the console only. ShareOS updates after that switch between two ShareOS
> versions, like D-Link's own updates.

| | |
|---|---|
| CPU | Cavium OCTEON Plus CN5230, 4 cores, MIPS64 big endian, no FPU |
| RAM | 1 GB (one DDR2 DIMM) |
| Disks | 5 bays: 2× SiI3132 on PCIe (`sata_sil24`), one port through a SiI5723 |
| Network | 2× Gigabit (Marvell 88E1112, SGMII) |
| Flash | NAND 256 MiB (ST/Numonyx, 2 KiB pages) with two banks of D-Link's firmware; read with ShareOS's own driver, mainline Linux has none |
| Microcontroller | on ttyS1: OLED display, fan, buttons and power-off driven by ShareOS; its clock and schedule not yet |
| Serial console | header JP3, 115200 8N1, 3.3 V |
| Revision | H/W Ver A1 (P/N ENS120005M…A1G), on the label underneath |
| MAC addresses | two in a row (eth0, eth1) on the small sticker below the label; D-Link keeps them in its settings in the flash |

![Label of the DNS-1200-05 (serial number and MAC addresses made unreadable)](images/hw-dns1200-label.jpg)

**How it starts.** The box's U-Boot 1.1.1 (Cavium SDK) reads the kernel from
the flash (a file in a JFFS2, or a raw partition with `nand read`) and starts
it with `bootoctlinux`; it cannot load from the network, USB or the serial
line. Ctrl+C right after `NAND:  256 MiB` stops it
at the prompt `Octeon ebh5200#`. It passes no device tree: the bootloader
reports the board type EBH5200 (Cavium's reference board), the kernel takes its
built-in device tree for that, and `board.sh` knows the box by this
`system type` in `/proc/cpuinfo`. The kernel patch of this platform corrects
what differs from Cavium's reference board: PHYs (Marvell 88E1112) at MDIO
addresses 8 and 9, no swapped PCIe reset lines and no lane swap on PCIe port 1
(as in D-Link's own kernel; the reference board's behaviour comes back with
`octeon_pcie_swapped_reset` on the command line), and the 24 MHz reference
clock of the USB block (D-Link's SDK for this box; with the reference board's
48 MHz no USB device came up: "device descriptor read/64, error -71").

**The box's own start** (the fixed boot command of its U-Boot, no Ctrl+C)
loads `uImage` from the JFFS2 of the active bank to 0x20000000 and `uRamdisk`
behind it to 0x20e00000, and passes `mem=1024`. Cavium's bootloader means
megabytes there; mainline Linux reads a number without a suffix as bytes.
Kernel patch 0003 takes a plain number below 1 MiB from the bootloader as
megabytes, like the kernels of Cavium's SDK (`tests/test-octeon-mem.sh`). The
ramdisk 14 MiB behind the kernel means a kernel started this way has to stay
below 14 MiB (D-Link's own is 13.1 MiB).

**How ShareOS starts there.** Like D-Link's firmware: the kernel is small and
the system is a squashfs in the raw partition of a bank (`app1` or `app2`,
80 MiB each). A small initramfs inside the kernel
(`board/dlink/octeon/initramfs/init`) looks in both banks for the system of the same build (the file
`/etc/shareos-build-id`, one random id per build in both), mounts it read-only
through the NAND driver (built into the kernel for this), puts the settings
over it and starts its `/sbin/init` – the system at `/rom`, the writable layer
at `/overlay`. A system of another
build, D-Link's included, is never started; without a matching one the box
restarts after ten seconds (`tests/test-octeon-init.sh`). The build stops when
the kernel would not fit D-Link's start.

**The settings** live in `cfg2` – the partition D-Link's firmware leaves
empty – as a JFFS2 file system that both banks share, so an update keeps
them. The flash driver writes that one range at any time (device tree:
`shareos,always-writable`); everything else only while its parameter `writes`
is set – except a bad-block marker: without `writes` the driver never writes
one, because a marker stays for good and every later start, D-Link's too,
would see that block as bad. Before every write the driver issues a write
barrier (`wmb()`, SYNCW): OCTEON keeps stores in its write buffer, and
without it the DMA engine wrote what the buffer held before – on the first
box test that made all 80 blocks of `cfg2` "bad" (`e0` from a status read in
the first spare bytes). The initramfs uses `cfg2` only when no block of
it is marked bad, every erase block is erased or JFFS2 and its JFFS2 is empty
or ShareOS' own (`.shareos-settings`); anything else is never written and the
settings stay in RAM with a warning.
A new settings layer (first start, factory reset) makes the box wait to be
claimed, like the other boxes.
`cfg2` is the upper layer of the overlay, and JFFS2 limits it: it has
extended attributes (`CONFIG_JFFS2_FS_XATTR`), but no `RENAME_EXCHANGE` and
no `RENAME_WHITEOUT`. The overlay can therefore not create a directory where
the system has something that was removed, nor remove a directory of the
system that still holds files – both fail with "Invalid argument". Files are
not affected. `/etc/dropbear` is a directory in the system for this reason
(Buildroot's link to `/var/run` would have to be replaced), and the
initramfs removes the leftover an earlier build left there.

**The files** of a release, named `ShareOS-<version>-DNS-1200-05-rev-Ax.*`:
`.bin` for the first installation through D-Link's web interface and
`.sysupgrade.tar` for updates from ShareOS (both signed). The artifact
`console-octeon` of a build has the files for a test from the console:
`.uImage` (the kernel in the wrapper D-Link's own start uses), `.elf` (the
same without the wrapper), `.squashfs` (the system), `.uRamdisk` (an empty
initramfs in the ramdisk wrapper: `bootoctlinux` insists on one), and
`.app1.img` – the squashfs and the uImage behind it at the next erase block,
written to `app1` in one go – with the values for U-Boot (`nand read`,
`crc32`) in `.app1.txt`.

**The firmware file** (`.bin`, `board/dlink/octeon/mk-fwbin.py`) is for the
box's own web interface (*Management → Firmware Upgrade*) and laid out like
D-Link's firmware files: a header of 0xa4 bytes (the identification
`DNS-357-U`, offset, length and checksum of every part – the XOR of its whole
little-endian 32-bit words – and the version text), then the kernel (uImage),
the ramdisk (uRamdisk) and the system (squashfs). D-Link's updater writes the
two files into the JFFS2 and the squashfs into the raw partition of the bank
that is **not** running and lets that bank start once; without a confirmation
the box goes back to the other bank by itself. ShareOS's file has no boot
loader (length 0 and no version: the updater writes U-Boot only when the
version differs), no microcontroller firmware (length 0, switch at 0x78 off)
and no script. `tests/test-octeon-fwbin.sh` reads it as the updater does; with
`DLINK_BIN=<file>` it checks D-Link's own files with the same reader.

**Installing it from D-Link's web interface** (tried on a box on 5 and 6
December 2026): in D-Link's *ShareCenter Pro* web interface,
*System Management → Firmware Upgrade*, choose the `.bin` under *File Path*
and click *Apply*. D-Link checks and writes it and then shows "Firmware update
successful. Please wait for the ShareCenter Pro 1200 to complete the reboot
process before login." and "The ShareCenter Pro 1200 is restarting" with a
countdown of about 100 seconds: **it restarts by itself**, straight into
ShareOS (trial start of the bank it just wrote). ShareOS is then reachable at
the same address; its SSH host key differs from D-Link's. As long as ShareOS
does not confirm that start, the next restart goes back to D-Link. A new
ShareOS has no password: plug in or remove a USB stick (from 90 seconds after
the start on), or hold the reset button for 6–7 seconds until the display
shows "Reboot System"; then the web interface lets you choose the root
password for 2 minutes.

**Updates from ShareOS** (the firmware page of the web interface, or `shareos-update`) use the
`.sysupgrade.tar`: `kernel.jffs2` – the kernel partition of a bank as D-Link's
boot loader reads it (JFFS2, big endian, `uImage` and `uRamdisk`
uncompressed; `board/dlink/octeon/mk-sysupgrade.sh`) – and `rootfs.squashfs`.
The updater writes the bank that is not running: each partition erased
completely (no node of an earlier kernel left beside the new one), written
and read back, with the driver's `writes` set only for that. Then
`shareos-bank trial` lets that bank start once (its state 3, the running one
1, as D-Link's own update does). The new system confirms itself when it is
up; otherwise the start after that goes back to the bank that ran before. The
firmware page shows the outcome after the restart (`/overlay/upgrade-result`),
and until the start is confirmed that the new system runs and must not be
restarted yet.
The updater refuses while the running start is not confirmed yet – the other
bank is the way back then (`tests/test-update-bank.sh`,
`tests/test-octeon-sysupgrade.sh`).

**Which bank starts** is in the first bytes of `imagecfg`: the state of bank 1
and of bank 2 (0 standby, 1 boot, 2 kernel check, 3 verifying), then the boot
loader's version (`012.0`: bank 2 starts). An update writes the bank that is
not running and sets it to 3; U-Boot starts it once and sets it to 2; unless
the system then confirms its start, the next start goes back to the other bank.
D-Link confirms at once. ShareOS confirms only once its network and web
interface have been up for a minute (`shareos-bank`, start script `S98bank`) –
a ShareOS that does not come up falls back to the system that ran before. It
confirms only the bank the system came from (`/overlay/shareos-bank`, written
by the initramfs) and changes only the two state bytes of the one block; the
flash driver may write just for that moment. It writes only into a block
that reads back erased (`flash_erase` reports success even when the driver
refused); a signal (a reboot) does not interrupt erase, write and read-back,
and only one `shareos-bank` writes at a time (a lock). It counts the network
as up with a global IPv4 address on any port. `shareos-bank switch` lets the
other bank start from the next start on – back
to D-Link, or to the previous ShareOS – but only when that bank has a kernel
in its JFFS2 and a squashfs in its `app` partition (`shareos-bank status`
names what it holds: `dlink` or `shareos`, the image that runs and the one
that starts next). A second `switch` before the restart changes nothing.
`tests/test-octeon-bank.sh` checks it with a file as `imagecfg`, with
busybox' tools when the host has busybox (as on the box). Tried on a box:
the installation through D-Link's web interface, the confirmation
(`212.0` → `102.0`), the restart into ShareOS, `switch` back to D-Link
(`102.0` → `012.0`, a second `switch` changes nothing) and D-Link starting
and confirming bank 2 again.

**D-Link's firmware files** for the box (all versions) are on D-Link's server:
<https://ftp.dlink.ru/pub/NAS/>.

**Bays:** 1 and 2 are `ata1`/`ata2` (first SiI3132), 3 is `ata3` (second
SiI3132), 4 and 5 are `ata4.01`/`ata4.00` behind the SiI5723 port multiplier;
hot-plugging works in all five.

**The microcontroller** (display, clock, fans, buttons, power-off) sits on
`/dev/ttyS1` at 19200 8N1; its frames start with `0xFA` and end with `0xFB`.
`dns1200-mcu` speaks to it: `ready` (ends the "Welcome" screen, as D-Link
does at the end of every start), `version`, `time` (its clock runs in UTC),
`name <text>` and `ip <1|2> <address>` for the display, `fan off|half|full`,
`listen` (everything it sends), `watch` (the buttons, one per line), `off`
and `restart` (switch the box off, or off and on again, 30 seconds later – at
the end of a shutdown, as D-Link does). A button frame that arrives
while another command waits for its answer is kept for `watch`
(`/tmp/dns1200-mcu.events`) instead of being lost.

**Buttons and power** (`shareos-buttons` reads `dns1200-mcu watch`): a short
press and the display button stay with the microcontroller (the display
button switches between its pages). It reports only a button held for about
5 seconds – `fa 21` for the power button, `fa 22` for the reset button, seen
on the box –, shows "Shutdown System" or "Reboot System" and then waits until
the system switches the box off or restarts it through it; a restart of the
CPU alone would leave that text on the display. So the power button held
shuts down and switches off. The reset button held opens the claim window at
once on a new box – no restart before claiming, so it works with the
settings in RAM too –, and the next reboot goes through the microcontroller
(`/tmp/.mcu-restart-pending`, `/sbin/reboot`); on a claimed box it is the
access reset (network, root password, certificate), then a restart through
the microcontroller. Not while firmware is being written. A factory reset is in the web interface. At the end of the
shutdown S05board sends DeviceShutdown or MCUReset with D-Link's 30 seconds.

**Fan control** (*System → Hardware*) like D-Link's own: `shareos-board`
announces the two sensors on I²C bus 1 (a G751 at 0x49 for the air, a W83L771
at 0x4c for the CPU diode) and switches the fan through the microcontroller.
The presets of this box follow the air temperature; *Balanced* is D-Link's
curve – off below 33 °C, half from 35, full from 39, back to half at 36. The
The CPU diode is only an emergency floor: half speed from 92 °C (until below
85 °C), full speed from 97 °C (back to half below 92 °C). Idle with the fan
stopped it settles at about 87–88 °C (40 minutes measured at 26 °C air), and
D-Link's firmware keeps the fan off there too; a lower floor made the fan
start every few minutes. The log names the CPU temperature with each change. From 70 °C the W83L771 raises its alert, and then the
microcontroller runs the fan only in short bursts. No reading means full
speed. At boot S05board tells
the microcontroller that the system is up (that ends its "Welcome" screen);
`shareos-board` keeps the host name and the address of each LAN port on the
display current.

**The flash** sits on the boot bus of the CPU behind a controller that
mainline Linux has no driver for. ShareOS brings its own
(`octeon_ndf`, kernel patch 0002): it turns the kernel's NAND operations into
the programs of that controller, with the command words and timings of Cavium's
SDK (`tests/test-octeon-ndf.sh` compares them). On the box it reads the flash
byte for byte like D-Link's kernel (four partitions compared with a backup, no
ECC errors). **It programs and erases only while its parameter `writes` is
set** (`/sys/module/octeon_ndf/parameters/writes`, off at every start): page
program and block erase follow Cavium's `cvmx_nand_page_write()` and
`cvmx_nand_block_erase()`, page and spare area in one program.
`shareos-bank` sets it to confirm a start, `shareos-update` to write a bank;
`cfg2` (the settings) is written without it. The bootloader (`u-boot`),
D-Link's settings (`cfg1`) and its logs (`other`) are read-only partitions in
any case.

The nine partitions are D-Link's, in D-Link's order (`mtd0` to `mtd8`):
`u-boot`, `imagecfg`, `kernel1-initrd1`, `cfg1`, `app1`, `kernel2-initrd2`,
`cfg2`, `app2`, `other`. ECC is the kernel's software Hamming code, as in
D-Link's kernel. The first four blocks show up as bad, there as here: they hold
the boot code with the CPU's own ECC.

**The MAC addresses** of the two ports are not in the bootloader (it only has
a placeholder that is the same on every box) but in D-Link's settings: two
text files in the JFFS2 file system of `cfg1`. At the start
`shareos-mac-dlink` mounts that partition read-only, reads those two files –
nothing else – and sets the addresses before the network comes up; without
the second file the second port gets the next address.

**Not there yet:** volumes and errors on the display, the fifth bay on the
display (0.3.0-beta.22 shows bays 1–4), the clock as a service, LEDs and disk
power (D-Link's own GPIO driver), the second LAN port (the display shows its
address, ShareOS does not set it up yet). Power-off, writing to the flash,
settings that survive a restart and updates came with 0.3.0-beta.20.

**System apps** (0.3.0-beta.21): the release carries them built for MIPS64
(`<id>-<version>.mips64.sapp`); not there yet are *Printer* (needs cgo),
*autobrr* and *Syncthing* (their SQLite has no MIPS64 big endian) – the store
does not offer them, nor web apps that need them. They always go to the apps
drive, and so do the web apps (`.shareos/www-apps`,
mounted over `/www-apps`): the flash holds only the settings (`cfg2`, 10 MiB).
Without an apps drive the box refuses to install them. Tested on a rev A1:
*Cloud* and system apps such as nano installed and running.

**Rules for this box:** never `saveenv` or `eraseenv` in U-Boot (its
environment has never been saved), the firmware of the microcontroller is never
rewritten, and D-Link's running firmware stays in its bank.

## ShareOS Lite: D-Link DNS-323

The DNS-323 has 64 MB RAM and 8 MB of NOR flash – too little for the system
in the flash. **ShareOS Lite** keeps only the kernel and a small start system
there (1.4 MB and 4.3 MB). The system itself is the one of the DNS-320L build
and lives on an ordinary volume, in the folder `<volume>/.shareos/lite`.

- **No system on a disk yet:** the start system fetches the package into RAM –
  from a USB stick or disk (`ShareOS-<ver>-DNS-323-Lite.sysupgrade.tar`), or
  signed from the GitHub releases – and starts ShareOS from there ("live":
  nothing is kept). Creating an ext4 volume under *Storage* installs the
  system and the settings on it; after a restart the box runs from the disk.
- **Two slots (`a`, `b`):** an update goes into the other slot and is started
  once. If it does not come up and confirm itself, the next start goes back to
  the slot before.
- **Kernel and start system** are in the flash once, without a fallback. An
  update writes them only when they differ, reads them back and compares. A
  box whose flash is damaged needs a serial console (see
  [`board/dlink/dns323`](../board/dlink/dns323/README.md)).
- **Swap** on the disk is part of it (the setup creates 1 GB); with 64 MB RAM
  the system counts on it.
- The disk with the system cannot be erased from the running system, and
  without it the box starts live again – the data volumes are not touched.
- Never `saveenv` in U-Boot: the box runs with the built-in environment.

**For owners:** installing, updates, the USB stick as the way out, what the
disk LEDs say, rescue mode and what to do when a drive fails are in the guide
[ShareOS Lite on the D-Link DNS-323](DNS-323.md).

**Checked on a rev B1** (0.3.0-beta.23 with the Lite branch, 13–15 Dec 2026,
serial console attached): kernel 6.18 from the flash, 1 Gbit/s Ethernet, SATA
(SSDs in both bays), USB, temperature sensor and fan,
clock, LEDs, reset and power button, power-off and power-on by the button;
the package from an exFAT USB stick; setup in the browser from RAM; volume
and swap on the SSD; start from the disk with the settings kept; an update
into slot `b` that confirmed itself (started with `shareos-update` on the
command line); and the whole way of a new box: back on D-Link's firmware 1.07,
its disk formatted there, `ShareOS-<ver>-DNS-323-Lite.bin` uploaded in
D-Link's web interface, ShareOS from the stick, the disk set up again, start
from the drive. With a second disk: the system is found although the drive
got another device name, and both disks set up as a mirror from RAM, with the
start from the mirror afterwards. On 15 Dec, with the mirror as the system's
drive: an update started on the page *System → Firmware* (about eight minutes,
most of it the NOR flash); the hints of the web interface for a box that runs
from memory (banner, restart dialog); the start from the USB stick with the
reset button held, the drives untouched afterwards; an older package on the
stick refused; the mirror with one SSD pulled (the system starts, *Storage*
says that a disk is missing) and the SSD taken back with *Repair mirror* in
seconds; a file system damaged on purpose – the start system names the drive,
the disk LEDs blink in turn, the box starts from the stick, the banner leads
into the storage wizard without the first-time setup in the way, the mirror is
set up anew and the box starts from it; in rescue mode a stick that is plugged
in is noticed and `reboot` works. Later that day: from ShareOS to Alt-F 1.0
with *Install firmware file* (about five minutes of writing) and back with
Alt-F's *Firmware Updater*; Alt-F's ext4 drive taken over for the system
without erasing, its files still there; Alt-F's swap partitions used by
themselves (2 × 512 MB, priority 10); the DNS filter (AdGuard Home) and other
apps from the store running with 39 of 58 MB used and 10 MB in swap; an update
that renews kernel and start system (six to eight minutes, announced on the
page) and one that brings the same revision of them – under a minute, the
flash not written, announced as such; and an update whose system does not
start (a test package whose system waits three minutes and restarts the box):
the start after it went back to the previous system by itself.

**Not checked yet:**

- the package from GitHub (the first release with the Lite files is 0.4.0-beta.1) and the package
  sent with `scp` in rescue mode
- the other signs of the disk LEDs (three flashes for the reset button, both
  fast while the flash is written) – nobody watched for them
- the way back to D-Link's own firmware from ShareOS (with Alt-F's file it
  ran)
- rev A1
- rev C1: an update that writes the flash, the fan at full speed, whether the
  power-off is complete. Two owners run 0.4.0-beta.4 from the disk (#307):
  start from the USB stick, network, web interface, ext4 drives of Alt-F taken
  over with their data on one box, a RAID 1 on the other, fan at half speed
  (35 °C), power button

### The three hardware revisions

Read from the kernel's board file (`arch/arm/mach-orion5x/dns323-setup.c`) and
Alt-F's patches; rev B1 is tested, rev C1 runs on two boxes (#307).

| | rev A1 | rev B1 | rev C1 |
|---|---|---|---|
| SoC | 88F5181 | 88F5182 | 88F5182 |
| SATA | chip on the PCI bus (`sata_sil`) | in the SoC (`sata_mv`) | in the SoC (`sata_mv`) |
| Ethernet PHY | 88E1111 | 88E1111 | 88E1118 |
| Fan | G760A (I²C) | G760A (I²C) | GPIO 18/19: off, slow, fast |
| Temperature, clock | LM75, M41T80 | LM75, M41T80 | LM75, M41T80 |
| Amber disk LEDs | GPIO 1/2 | GPIO 1/2 | GPIO 8/9 |
| Power LED | GPIO 4/5 | GPIO 4/5 | GPIO 17 |
| Reset button | GPIO 10 | GPIO 10 | not known to the kernel |
| Power button | GPIO 9 | GPIO 9 | GPIO 1 |
| Power-off | GPIO 8 | GPIO 8, through a microcontroller | GPIO 2 |

The kernel tells them apart by itself (5181 = A1, otherwise by the PHY's id).

- **rev A1:** every driver it needs is in the start system; nothing in the
  code stands in the way.
- **rev C1:** mainline has no driver for its fan – `linux-patches/0005` adds
  it (Benjamin Herrenschmidt's driver of 2010, carried by Alt-F, on today's
  hwmon interface; `pwm1` 0 = off, 1..127 = slow, 128..255 = fast). Without a
  reset button the start from the USB stick by button and the shutdown by a
  long press are not there. The LEDs at the network socket may light wrongly
  (the PHY's LED setup is only applied when the PHY code is built in).

The power LED of the test box stays dark, also in U-Boot – probably the LED
itself.

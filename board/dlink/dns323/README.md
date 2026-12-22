# ShareOS Lite – D-Link DNS-323 (work in progress)

Marvell Orion 88F5181 (rev A1) / 88F5182 (rev B1, C1), 500 MHz ARMv5TE,
64 MB RAM, 8 MB NOR flash. Also meant for the clones CH3SNAS and DUO-35LR
(same board, other firmware signature) – untested.

The userland is the same as on the Kirkwood boxes (ARMv5, musl). What
differs: the kernel, the initramfs and where the system lives.

## Limits of the stock U-Boot

| Part | Max | Phase-1 build |
|---|---|---|
| uImage (kernel, U-Boot copies 1.5 MB) | 1 572 864 bytes | 1 390 224 (178 KB free) |
| urootfs (initramfs) | 6 488 064 bytes | 3 721 824 (test initramfs) |

The system (squashfs, ~12 MB) does not fit into 8 MB of NOR, so ShareOS Lite
keeps it on a volume of the box (below).

## The system on a volume (phase 2)

Run on a rev B1 on 13/14 Dec 2026: start from the flash, the package from an
exFAT USB stick, ShareOS from RAM, a volume on an SSD, start from the disk
(slot a), an update into slot b that confirmed itself. What is and is not
checked: [docs/DEVICES.md](../../../docs/DEVICES.md#shareos-lite-d-link-dns-323).
The guide for owners (installing, USB stick, LEDs, rescue mode):
[docs/DNS-323.md](../../../docs/DNS-323.md).
The build needs root (the start system is repacked with its device nodes).

    board/dlink/dns323/build.sh <linux-source> ShareOS-<ver>-DNS-320L-rev-Ax.sysupgrade.tar [outdir]

builds `ShareOS-<ver>-DNS-323-Lite.bin` (kernel and start system, for the
flash) and `ShareOS-<ver>-DNS-323-Lite.sysupgrade.tar` (the same plus the
system: updates, USB stick). The system is the DNS-320L one, unchanged; the
start system carries every module of the Orion kernel (`6.18.x-lite`).

The start system (`initramfs/init`) looks for `<volume>/.shareos/lite` on the
ext4 volumes of the disks (also on a mirror) and starts from there:

| In `.shareos/lite` | |
|---|---|
| `current` | the slot that runs: `a` or `b` |
| `slot-a`, `slot-b` | `rootfs.squashfs`, `version` |
| `trying` | a slot started for the first time after an update; the system removes it when it is up (`shareos-lite confirm`), otherwise the next start goes back |
| `upper`, `work`, `upgrade` … | the settings – this folder is `/overlay` of the running system |
| `modules-<id>` | the modules of the kernel in the flash, copied from the start system when the kernel is new |

The volume is an ordinary ShareOS volume (swap partition + data, as
`shareos-storage setup` makes it); it is mounted a second time at
`/mnt/<name>`. `shareos-storage` refuses to erase a disk that carries the
running system.

**No system on a disk** (new box, new disks): the start system fetches the
package into RAM – from a USB stick or disk (`ShareOS-*-DNS-323-Lite.sysupgrade.tar`,
top folder or `shareos/`) or, signed, from GitHub – and starts it from
there ("live"; `shareos-lite-fetch`). A package with another kernel than the
flash is written to the flash first, so kernel, modules and system always
come from one package. Live, nothing is kept: the web interface says so. As
soon as an ext4 volume is created (Storage), `shareos-lite install` puts the
system and the settings made so far on it; after a restart the box runs from
the disk. In live mode only the modules the setup needs are loaded (no SMB
or NFS server yet).

**Updates** (`shareos-update`): the system is staged on the volume and put
into the other slot by the start system; kernel and start system are only
written to the NOR flash when the bundle has other ones (read back). There
is one copy of them only – a failed write needs the serial RAM boot below.

**Rescue**: if the system cannot be fetched the box waits with DHCP and the
serial console; the reset button opens SSH (root / shareos) for 30 minutes,
the right disk LED blinks. A package copied to the box then
(`scp -O ShareOS-…-DNS-323-Lite.sysupgrade.tar root@<ip>:/tmp/pkg/`) is
taken and the start goes on – no USB stick needed.

Host test: `tests/test-lite.sh`.

## Kernel (`linux.fragment`)

On top of `orion5x_defconfig`: only the DNS-323 board file
(`arch/arm/mach-orion5x/dns323-setup.c`, no device tree – the stock U-Boot
boots by machine id; a two-instruction prologue sets mach-id 1542 like
Alt-F did), XZ, `-Os`, no kallsyms/kprobes/BPF/cgroups/netfilter.
Built in is what cannot be a module (core, IPv4, PCI for the SiI3512 of
rev A1, serial). Drivers needed to reach the system on the disk (SATA,
md raid1, ext2, squashfs, overlayfs, Ethernet, I²C sensors, RTC, LEDs,
keys, NOR) are modules in the initramfs; ksmbd, NFS server, ext4, USB,
exFAT/NTFS etc. are modules on the disk.

Measured in QEMU (`versatilepb`, arm926, 64 MB) with the 0.3.0-beta.2
system: ~41 MB free after boot; SMB3 via ksmbd, Transmission and rclone
(with `--buffer-size 0 --transfers 1 --checkers 1 --use-mmap`) work; rclone's
default settings thrash. Swap on the disk is required.

## Phase 1 hardware test

    board/dlink/dns323/build-test.sh <linux-6.18-source> ShareOS-<ver>-DNS-320L-rev-Ax.sysupgrade.tar

builds `ShareOS-Lite-test-DNS-323-rev-AxBxCx.bin`: the kernel plus a test
initramfs (`test-init`) that loads the drivers, prints a hardware report
(flash, disks, Ethernet, sensors, RTC, LEDs, keys, memory), gets an address
by DHCP and starts SSH (root / shareos). It writes nothing to flash or disks.

Boot it without flashing: from the stock U-Boot over the serial console with
`ramboot/` (below). Alt-F's *TryIt* (kexec) does not work on this box
according to Alt-F's release notes.

**Do not use Alt-F's FlashIt for it.** The image carries the real DNS-323
signature, so FlashIt and the D-Link upgrade page accept it; afterwards the
box always boots the test initramfs (no web interface, no way back to the
D-Link firmware without the serial console). For a box that has to stay
usable, boot it from RAM instead.

## Serial RAM boot (`ramboot/`)

D-Link's U-Boot (1.1.1, Marvell 1.7.3.003) is stripped: no tftp, no loadb,
no standalone images; it has `md`, `cp`, `erase`, `bootm`, `printenv`,
`setenv`. The autoboot stops with *Space* then *1*, sent fast and
repeatedly (the script does that). `ramboot/dns323-ramboot.py`:

1. puts the 256-byte loader `sosload` together in RAM with `cp.b`, one
   byte at a time, copied from bytes of the compressed kernel in the flash
   (when the kernel is damaged – U-Boot says *Bad Magic Number* – from the
   start system and U-Boot; only read), and checks it with `md.b`;
2. starts it with `bootm` – packed as a kernel image, which this U-Boot
   calls like a function, so the loader can return;
3. sends the kernel (to 0x2000000) and the initramfs (to 0x2800000; its
   load address 0x2800040, as build-test.sh writes it, means U-Boot does
   not copy it) over the serial line at 115200 baud (about 8 minutes) and
   checks a byte sum per block;
4. runs `bootm 2000000 2800000` and works as a terminal (log in on the
   console; Ctrl+] ends it, the box keeps running).

Nothing is written to the flash. A box whose kernel in the flash was
damaged by a power cut is repaired this way: [docs/DNS-323.md](../../../docs/DNS-323.md#the-kernel-in-the-flash-is-damaged-bad-magic-number)
(done on the rev B1 on 18 Dec 2026). Build the loader with
`ramboot/build-sosload.sh`, check it without hardware with
`ramboot/test-sosload.py` (unicorn).

    sudo python3 board/dlink/dns323/ramboot/dns323-ramboot.py /dev/ttyUSB0 sosload.img uImage urootfs

### Flashing from the test system

Once the test system runs (RAM boot), it can write its own kernel and
initramfs to the flash – only the partitions "Linux Kernel" (`mtd2`,
uImage) and "File System" (`mtd3`, urootfs); never `mtd0`, `mtd1` (D-Link
settings) or `mtd4` (U-Boot):

    flash_erase /dev/mtd2 0 0 && cat /tmp/uImage > /dev/mtd2
    flash_erase /dev/mtd3 0 0 && cat /tmp/urootfs > /dev/mtd3

then compare `head -c <size> /dev/mtdN | sha256sum` with the files. U-Boot
stays untouched, so a failed write is repaired with another RAM boot.

## Bring-up on rev B1 (12.12.2026)

Booted from RAM with the `DEBUG=1` build. Works: kernel, 64 MB, initramfs,
serial console and SSH, Ethernet (1000 Mb/s, DHCP), NOR flash (5
partitions), SATA (2 ports, `sata_mv`), fan (G760A), temperature (LM75),
RTC (M41T80), LEDs, watchdog, reset and power button, power-off. Both bays
work (an SSD in bay 2 reads about 52 MB/s, CPU bound).
The power LED of the test box stays dark even in U-Boot (probably the
LED itself).

Causes found on the way:

| Symptom | Cause | Fix |
|---|---|---|
| no output at all after "Starting kernel" | `LD_DEAD_CODE_DATA_ELIMINATION` drops the ATAG parser table (`.taglist.init`) – mem, cmdline and initrd tags are ignored | `linux-patches/0001-arm-keep-taglist.patch` |
| "XZ decompressor ran out of memory" | `xz -9` means a 64 MiB dictionary, the box has 64 MB | `xz --lzma2=preset=9e,dict=1MiB` (2 MiB to unpack) |
| modprobe: "can't open modules.dep" | depmod missing on the build host, the step was skipped | build-test.sh stops without depmod |
| `mv643xx_eth`: -EBUSY, then a NULL pointer | the orion-mdio resource lies inside the Ethernet one (boards without device tree only) | `linux-patches/0002-mv643xx_eth-shared-ioremap.patch` |
| "Support for command set 0002 not present" | `TRIM_UNUSED_KSYMS` drops `cfi_cmdset_*`, which gen_probe only finds with `symbol_get()` | `CONFIG_UNUSED_KSYMS_WHITELIST` = `ksyms-keep` |
| loading `ehci-orion` oopses (NULL pointer), no USB | the probe takes the DMA mask from OF match data, a board file has none (fixed in Linux 6.18.70) | `linux-patches/0004-ehci-orion-no-match-data.patch` |
| no power button events, power-off ignored | rev B1: system-up flag, power LED and power-off line go to a 5 V Holtek HT48R05A; 3.3 V driven by the SoC is not a reliable "1" on every board | `linux-patches/0003-dns323-b1-release-pins.patch` (release the pins as the vendor firmware does, 1 s pulse) |

Kernel and start system have a revision (`START_REV`): an update writes them
to the flash only when it brings another one than the box has. After a change
to the kernel configuration, a patch or a file of the start system,
`tests/test-lite.sh` asks for the file to be updated – `start-sources.sh` says
when the revision has to be raised.

`build-test.sh` applies `linux-patches/` to the given kernel source (and
skips patches that are already in). `0005` is the fan driver of the rev C1
(GPIO 18/19), which mainline lacks; it has not run on a box. `0006` lets
the rev B1 wait for the power to go after the power-off pulse instead of
returning (the kernel would warn from `kernel/exit.c`).

## Not planned for Lite (so far)

- Netfilter/nftables (kernel size): no firewall rules, no Tailscale subnet
  routing, VPN features that need NAT/firewall are hidden.
- Btrfs, cgroups (per-app RAM limits), kallsyms in oopses.
- rclone only in low-memory mode; heavy store apps carry a warning.

# D-Link DNS-327L (being added)

Marvell Armada 370 (ARMv7, 1.2 GHz), 512 MB RAM, 128 MB NAND, two bays, USB 3.
Request and tester: [#61](https://github.com/UniqueDroid/ShareOS/issues/61).
State: a **test image that runs from memory**. There is nothing to install yet.

First start on a rev Ax on 27 Dec 2026: kernel, flash (read, with D-Link's bad
block table), 1 Gbit/s network with its own MAC address, clock of the
microcontroller, USB 2 and USB 3 controllers, crypto unit, web interface.
`test327` in the image leads through the rest: buttons, fan, LEDs, disks, USB.

Second test the same day, twice, without disks: fan off, half and full (by
ear; the rpm shown are fixed values per step, not measured), temperature of the microcontroller, both amber disk LEDs, USB button,
a USB stick (480 Mbit/s), shutdown by the power button and by `poweroff`.
The box switches off completely. The power button has to be held for about 5
seconds, a short press does nothing (the same under Alt-F).
Open: disks, RAID, USB 3 speed.

Next, before anything is installed: a start with the parts as the flash will
hold them, and `check327` – tests the disks, checks what is in the flash and
copies it to the PC. See [below](#start-it-the-way-the-flash-will).

The idea is the one of the DNS-323: a kernel of its own, and the system of the
DNS-320L. Its programs are built for ARMv5 and run on ARMv7.

| File | |
|---|---|
| `dts/armada-370-dns327l.dts` | the kernel's device tree with D-Link's flash layout and three corrections |
| `linux.fragment` | kernel settings on top of `mvebu_v7_defconfig` and the ones of the DNS-320L |
| `linux-patches/` | only for the test from memory: the flash driver never writes a bad block table |
| `initramfs/init` | start system: puts the system into memory and starts it |
| `test327` | guided hardware test in the image, reads only |
| `check327` | disks, checksums of the flash, copy of the flash to the PC; writes nothing on the box |
| `S19readonly` | write protection of the disks in the image |
| `build-ram.sh` | builds `sos327.img` and `sos327.rd` |
| `qemu.fragment` | the same kernel with QEMU's board, for `tests/run-dns327l-qemu.sh` |

## What the test image cannot do

It cannot write to the flash: every partition is read-only in the device tree
(`build-ram.sh` stops if one is not), the driver has no way to create a bad
block table. The system reads the MAC address from the flash. Settings are in
memory. Disks that are in the box at the start are write-protected
(`S19readonly`), so the web interface cannot format them either. After switching off and on, the box starts its own firmware again.

It does set the clock of the microcontroller, as every firmware of this box does.

## Facts about the box

- Serial console `JP1`, 3.3 V, 115200 8N1, from the triangle: 1 = RX of the box,
  gap, 2 = 3.3 V (never connect), 3 = GND, 4 = TX of the box. As on the DNS-320L.
- U-Boot 2009.08, `bootdelay=1`. It starts with
  `nand read.e 0xa00000 0x500000 0x400000; nand read.e 0xf00000 0xa00000 0x300000; bootm 0xa00000 0xf00000`:
  at most 4 MB of kernel and 3 MB of start system in the flash.
- Flash: u-boot 5 MB, uImage 5 MB, ramdisk 5 MB, image 78 MB, rescue firmware
  15 MB (0x5d00000, begins with the MAC address), config 10 MB, my-dlink 10 MB.
- Microcontroller on `ttyS1`, same protocol as the DNS-320L. Its TXD is MPP61; the
  kernel's device tree puts a LED there, which would cut the connection.
- The power button (MPP65) reads high; `shareos-board` polls it, low = pressed (held for about 5 seconds).
- The connector at `JP1` touches the metal of the housing and covers the left
  bay: insulate the wires, and only the right bay can hold a disk meanwhile.

## Start it (U-Boot, TFTP)

`sos327.img` and `sos327.rd` in the folder of a TFTP server, box and computer on
the same network. Stop U-Boot with a key while it counts (the DNS-320L wants
space, then `1`), then:

```
setenv ipaddr 192.168.1.250
setenv serverip 192.168.1.10
setenv netmask 255.255.255.0
tftpboot 0x2000000 sos327.img
tftpboot 0x3000000 sos327.rd
bootm 0x2000000 0x3000000
```

**Never `saveenv`**, and nothing with `nand erase`, `nand write` or `nand scrub`.
The settings above are gone after a restart. Sign in as `root` / `shareos`.

## Start it the way the flash will

The kernel, the start system of ShareOS (`urootfs327`) and the system
(`rootfs.squashfs`) as three files, as they will be in the flash. The start
system fetches the third one over the network; still nothing is written. The box
needs an address by DHCP for that.

```
setenv ipaddr 192.168.1.250
setenv serverip 192.168.1.10
setenv netmask 255.255.255.0
setenv bootargs shareos.netroot=192.168.1.10
tftpboot 0x2000000 sos327.img
tftpboot 0x3000000 urootfs327
bootm 0x2000000 0x3000000
```

Then `check327`. The TFTP server must take files (Tftpd64: *Settings → TFTP → TFTP
security: Standard*). The copies hold the MAC address and the settings with
passwords of the old firmware: they stay with the owner.

`tests/run-dns327l-check.sh` does the same in QEMU with a made-up flash.

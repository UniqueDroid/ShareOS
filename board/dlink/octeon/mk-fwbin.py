#!/usr/bin/env python3
"""Puts the kernel, the ramdisk and the system of ShareOS into a firmware file
the DNS-1200-05's own web interface takes (Management -> Firmware Upgrade),
in the layout of D-Link's firmware files for this box.

  mk-fwbin.py --kernel K.uImage --ramdisk R.uRamdisk --system S.squashfs \\
              --version TEXT --out ShareOS-…bin

The layout (known from D-Link's files and the box's "fwUpdate", see
docs/DEVICES.md): a header of 0xa4 bytes, then the parts without gaps. All
numbers little-endian 32 bit.

  0x00  offset, length  kernel   (uImage, written into the JFFS2 of the bank)
  0x08  offset, length  ramdisk  (uRamdisk, the same)
  0x10  offset, length  system   (squashfs, written to app1 or app2)
  0x18  offset, length  boot loader
  0x20  offset, length  script   (run as root after the update)
  0x28  checksums of these five parts
  0x3c  55 aa "DNS-357-" 55 aa (55 is "U": "DNS-357-U")   the identification
  0x48  00 00 00 01 00 01 01 01 01 00          as in all of D-Link's files
  0x52  the version text, "\\n" at its end
  0x6c  offset, length, checksum of the microcontroller firmware
  0x78  1: update the microcontroller
  0x79  its version
  0x97  the boot loader's version: written only when it differs

A checksum is the XOR of all whole 32-bit words of a part; one to three bytes
at its end do not count. fwUpdate writes the bank that is not running and
lets it start once (state "verifying" in imagecfg): without a confirmation
the box goes back to the other bank by itself.

What ShareOS leaves out on purpose: no boot loader (length 0 and an empty
version, so fwUpdate never writes U-Boot), no microcontroller firmware (length
0, switch 0, so it never runs mcu_upgrade) and no script.
"""
import argparse
import struct
import sys

HEADER = 0xa4
# 0x55 is the "U" of the name: 55 aa "DNS-357-" 55 aa, 12 bytes
IDENT = b'\x55\xaa' + b'DNS-357-' + b'\x55\xaa'
FLAGS = bytes([0, 0, 0, 1, 0, 1, 1, 1, 1, 0])
VERSION_AT, VERSION_LEN = 0x52, 0x6c - 0x52
UIMAGE_MAGIC = 0x27051956
# D-Link's start loads the uRamdisk 14 MiB behind the kernel
KERNEL_MAX = 0xe00000
# a bank's raw partition (app1/app2)
SYSTEM_MAX = 80 * 1024 * 1024


def checksum(data):
    """XOR of all whole little-endian 32-bit words (rest bytes do not count)"""
    s = 0
    for (w,) in struct.iter_unpack('<I', data[:len(data) & ~3]):
        s ^= w
    return s


def uimage_type(data):
    """type byte of a U-Boot legacy image (2 kernel, 3 ramdisk), else None"""
    if len(data) < 64 or struct.unpack_from('>I', data, 0)[0] != UIMAGE_MAGIC:
        return None
    if struct.unpack_from('>I', data, 12)[0] != len(data) - 64:
        return None
    return data[30]


def build(kernel, ramdisk, system, version):
    if uimage_type(kernel) != 2:
        raise ValueError('the kernel is not a uImage of the type "kernel"')
    if len(kernel) > KERNEL_MAX:
        raise ValueError('the kernel has %d bytes, more than the %d of D-Link\'s start' % (len(kernel), KERNEL_MAX))
    if uimage_type(ramdisk) != 3:
        raise ValueError('the ramdisk is not a uImage of the type "ramdisk"')
    if system[:4] != b'hsqs':
        raise ValueError('the system is not a squashfs')
    if len(system) > SYSTEM_MAX:
        raise ValueError('the system has %d bytes, more than a bank (%d)' % (len(system), SYSTEM_MAX))
    text = version.encode('ascii') + b'\n'
    if len(text) >= VERSION_LEN or b'\x00' in text:
        raise ValueError('the version text has more than %d characters' % (VERSION_LEN - 2))

    h = bytearray(HEADER)
    off = HEADER
    parts = [kernel, ramdisk, system, b'', b'']
    for i, p in enumerate(parts):
        struct.pack_into('<II', h, 8 * i, off, len(p))
        struct.pack_into('<I', h, 0x28 + 4 * i, checksum(p))
        off += len(p)
    assert len(IDENT) == 12
    h[0x3c:0x48] = IDENT
    h[0x48:0x52] = FLAGS
    h[VERSION_AT:VERSION_AT + len(text)] = text
    # no microcontroller firmware: at the end, length 0, checksum 0, switch 0
    struct.pack_into('<III', h, 0x6c, off, 0, 0)
    h[0x78] = 0
    # 0x79 (its version) and 0x97 (the boot loader's version) stay empty
    return bytes(h) + kernel + ramdisk + system


def main():
    a = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    a.add_argument('--kernel', required=True)
    a.add_argument('--ramdisk', required=True)
    a.add_argument('--system', required=True)
    a.add_argument('--version', required=True)
    a.add_argument('--out', required=True)
    o = a.parse_args()
    rd = lambda f: open(f, 'rb').read()
    try:
        data = build(rd(o.kernel), rd(o.ramdisk), rd(o.system), o.version)
    except ValueError as e:
        print('mk-fwbin: %s' % e, file=sys.stderr)
        return 1
    with open(o.out, 'wb') as f:
        f.write(data)
    return 0


if __name__ == '__main__':
    sys.exit(main())

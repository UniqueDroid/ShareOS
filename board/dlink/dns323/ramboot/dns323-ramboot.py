#!/usr/bin/env python3
"""
dns323-ramboot – start a kernel and an initramfs on a D-Link DNS-323 from RAM,
through its stripped U-Boot (no tftp, no loadb): nothing is written to the
flash.

  1. stops the autoboot (" 1" until "Marvell>>"; power the box on while it waits)
  2. reads a piece of the flash with "md.b" and notes where each byte value is
  3. puts the loader (sosload.img) together in RAM
     with "cp.b <flash address> <RAM address> 1" – one command per byte – and
     compares the result with "md.b"
  4. starts it with "bootm" (as a kernel image: this U-Boot refuses
     standalone images); the loader takes the kernel and the initramfs over
     the serial line, checks a byte sum and returns to U-Boot
  5. "bootm" checks the CRCs of both images and starts the kernel; then it
     works as a terminal: the console output is shown and written to
     dns323-ramboot.log, the keyboard goes to the box (log in there).
     Ctrl+] ends the program; the box keeps running.

sosload.img comes from build-sosload.sh. The kernel uImage may be
compressed; the initramfs must be a uImage with the load address
0x02800040 (in place, so U-Boot does not copy it), for example:
  mkimage -A arm -O linux -T ramdisk -C none -a 0x02800040 -e 0x02800040 \
          -n initrd -d initramfs.cpio.xz urootfs

Usage (stop picocom first, it would hold the port):
  sudo python3 dns323-ramboot.py /dev/ttyUSB0 sosload.img uImage urootfs

Needs python-pyserial.
"""
import os
import re
import select
import sys
import termios
import time
import tty

import serial

PROMPT = b'Marvell>> '
STAGE = 0x03B00000      # where the loader image is assembled (U-Boot uses < 20 MB)
KERNEL_AT = 0x02000000  # uImage of the kernel (bootm copies it to 0x8000)
INITRD_AT = 0x02800000  # uImage of the initramfs (load address = here + 64)
FLASH = 0xFF820040      # the kernel in the flash: compressed, every byte value occurs
FLASH_AREAS = (FLASH,   # then the start system and U-Boot, for a damaged kernel
               0xFF9A0040, 0xFFFD0000)

log = open('dns323-ramboot.log', 'ab')


def out(b):
    log.write(b)
    log.flush()
    sys.stdout.write(b.decode('latin-1'))
    sys.stdout.flush()


def say(msg):
    out(('\n### ' + msg + '\n').encode())


class Box:
    def __init__(self, port):
        self.s = serial.Serial(port, 115200, bytesize=8, parity='N', stopbits=1,
                               timeout=0.05, xonxoff=False, rtscts=False, dsrdtr=False)

    def read_until(self, token, timeout, echo=False):
        buf = b''
        end = time.time() + timeout
        while time.time() < end:
            d = self.s.read(4096)
            if d:
                buf += d
                if echo:
                    out(d)
                else:
                    log.write(d)
                if token in buf:
                    return buf
        raise TimeoutError('no %r within %d s (got: %r)' % (token, timeout, buf[-200:]))

    def cmd(self, line, timeout=10, echo=False):
        self.s.reset_input_buffer()
        self.s.write(line.encode() + b'\r')
        return self.read_until(PROMPT, timeout, echo)

    def stop_autoboot(self):
        say('waiting for U-Boot - switch the box off and on now')
        buf = b''
        end = time.time() + 180
        while time.time() < end:
            self.s.write(b' 1')
            time.sleep(0.05)
            d = self.s.read(4096)
            if d:
                buf += d
                out(d)
                if PROMPT in buf:
                    break
        else:
            raise TimeoutError('no Marvell>> prompt')
        time.sleep(0.5)
        self.s.read(65536)
        for _ in range(3):           # clear the " 1 1 1" line
            self.cmd('', 5)
        say('U-Boot stopped')

    def dump(self, addr, n):
        """md.b addr n -> bytes"""
        txt = self.cmd('md.b %x %x' % (addr, n), 60).decode('latin-1')
        data = {}
        for m in re.finditer(r'^([0-9a-f]{8}):((?: [0-9a-f]{2})+)', txt, re.M):
            a = int(m.group(1), 16)
            for i, h in enumerate(m.group(2).split()):
                data[a + i] = int(h, 16)
        return bytes(data[addr + i] for i in range(n))


def main():
    port, img_path, kernel_path, initrd_path = sys.argv[1:5]
    img = open(img_path, 'rb').read()
    kernel = open(kernel_path, 'rb').read()
    initrd = open(initrd_path, 'rb').read()
    assert len(img) <= 1024, 'loader too big'

    box = Box(port)
    box.stop_autoboot()

    # 2. where is which byte value in the flash
    # The kernel comes first; when it is erased or damaged (a write that did
    # not finish, U-Boot says "Bad Magic Number") the start system and then
    # U-Boot itself are read - only read, nothing is written.
    where = {}
    need = set(img)
    read = 0
    for start in FLASH_AREAS:
        a = start
        while not need <= set(where) and a < start + 0x10000:
            chunk = box.dump(a, 0x400)
            for i, b in enumerate(chunk):
                where.setdefault(b, a + i)
            a += 0x400
            read += 0x400
        if need <= set(where):
            break
    missing = sorted(need - set(where))
    if missing:
        raise SystemExit('byte values of the loader not found in the flash: %s' % missing)
    say('byte table from %d bytes of flash' % read)

    # 3. assemble the loader
    for i, b in enumerate(img):
        box.cmd('cp.b %x %x 1' % (where[b], STAGE + i))
        if i % 32 == 31:
            say('loader: %d of %d bytes' % (i + 1, len(img)))
    got = box.dump(STAGE, len(img))
    if got != img:
        bad = [i for i in range(len(img)) if got[i] != img[i]]
        raise SystemExit('loader in RAM differs at offsets %s' % bad[:20])
    say('loader in RAM, %d bytes checked' % len(img))

    # 4. run it, send kernel and initramfs
    box.s.reset_input_buffer()
    box.s.write(b'bootm %x\r' % STAGE)
    box.read_until(b'SOSL\r\n', 20, echo=True)
    for name, dest, data in (('kernel', KERNEL_AT, kernel), ('initramfs', INITRD_AT, initrd)):
        say('sending %s: %d bytes to 0x%08x' % (name, len(data), dest))
        box.s.write(dest.to_bytes(4, 'big') + len(data).to_bytes(4, 'big'))
        t0 = time.time()
        for off in range(0, len(data), 4096):
            box.s.write(data[off:off + 4096])
            if off % (256 * 1024) == 0:
                el = time.time() - t0
                sys.stdout.write('\r  %3d %%  %4d s' % (off * 100 // len(data), el))
                sys.stdout.flush()
        box.s.flush()
        line = box.read_until(b'\r\n', 120)
        m = re.search(rb'S([0-9a-f]{8})', line)
        want = sum(data) & 0xffffffff
        if not m or int(m.group(1), 16) != want:
            raise SystemExit('\n%s: byte sum wrong (box %r, expected %08x)' % (name, line, want))
        say('%s received, byte sum %08x ok, %d s' % (name, want, time.time() - t0))
    box.s.write(b'\0\0\0\0\0\0\0\0')
    box.read_until(PROMPT, 10, echo=True)

    # 5. start
    say('starting the kernel (Ctrl+] ends this program; the box keeps running)')
    box.s.write(b'bootm %x %x\r' % (KERNEL_AT, INITRD_AT))
    terminal(box.s)
    say('end')


def terminal(s):
    """Show the console, send the keyboard; Ctrl+] (0x1d) ends."""
    fd = sys.stdin.fileno()
    keys = sys.stdin.isatty()
    old = termios.tcgetattr(fd) if keys else None
    try:
        if keys:
            tty.setraw(fd)
        while True:
            r, _, _ = select.select([s.fileno()] + ([fd] if keys else []), [], [], 0.2)
            if s.fileno() in r:
                d = s.read(4096)
                if d:
                    out(d)
            if fd in r:
                k = os.read(fd, 64)
                if b'\x1d' in k:
                    break
                s.write(k)
    except KeyboardInterrupt:
        pass
    finally:
        if keys:
            termios.tcsetattr(fd, termios.TCSADRAIN, old)


if __name__ == '__main__':
    main()

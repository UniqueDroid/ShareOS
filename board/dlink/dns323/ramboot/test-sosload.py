#!/usr/bin/env python3
"""Runs sosload.bin in unicorn with a fake 16550 at 0xf1012000 and checks the protocol."""
import os
import sys
from unicorn import Uc, UC_ARCH_ARM, UC_MODE_ARM, UC_HOOK_MEM_READ, UC_HOOK_MEM_WRITE
from unicorn.arm_const import UC_ARM_REG_SP, UC_ARM_REG_LR, UC_ARM_REG_PC, UC_ARM_REG_R0

# usage: test-sosload.py [sosload.bin] (build it with build-sosload.sh)
code = open(sys.argv[1] if len(sys.argv) > 1 else
            os.path.join(os.path.dirname(__file__), 'sosload.bin'), 'rb').read()
BASE, UART, RAM = 0x03c00000, 0xf1012000, 0x02000000
blocks = [(RAM, os.urandom(5000)), (RAM + 0x100000, bytes(range(256)) * 3)]
rx = bytearray()
for dest, data in blocks:
    rx += dest.to_bytes(4, 'big') + len(data).to_bytes(4, 'big') + data
rx += bytes(8)
tx = bytearray()
state = {'pos': 0}

mu = Uc(UC_ARCH_ARM, UC_MODE_ARM)
mu.mem_map(BASE, 0x10000)
mu.mem_map(RAM, 0x200000)
mu.mem_map(0x01000000, 0x10000)          # stack
mu.mem_map(UART, 0x1000)
mu.mem_write(BASE, code)


def on_read(uc, access, addr, size, value, user):
    if addr == UART + 0x14:
        lsr = 0x20 | (1 if state['pos'] < len(rx) else 0)
        uc.mem_write(addr, lsr.to_bytes(4, 'little'))
    elif addr == UART:
        b = rx[state['pos']] if state['pos'] < len(rx) else 0
        state['pos'] += 1
        uc.mem_write(addr, b.to_bytes(4, 'little'))


def on_write(uc, access, addr, size, value, user):
    if addr == UART:
        tx.append(value & 0xff)


mu.hook_add(UC_HOOK_MEM_READ, on_read, begin=UART, end=UART + 0xfff)
mu.hook_add(UC_HOOK_MEM_WRITE, on_write, begin=UART, end=UART + 0xfff)
RET = 0x01100000
mu.mem_map(RET, 0x1000)
mu.reg_write(UC_ARM_REG_SP, 0x01004000)
mu.reg_write(UC_ARM_REG_LR, RET)
mu.emu_start(BASE, RET, count=20_000_000)

ok = True
want = b'SOSL\r\n' + b''.join(b'S%08x\r\n' % (sum(d) & 0xffffffff) for _, d in blocks) + b'BYE\r\n'
print('tx:', bytes(tx))
ok &= bytes(tx) == want
for dest, data in blocks:
    ok &= bytes(mu.mem_read(dest, len(data))) == data
ok &= state['pos'] == len(rx)
ok &= mu.reg_read(UC_ARM_REG_PC) == RET and mu.reg_read(UC_ARM_REG_R0) == 0
ok &= mu.reg_read(UC_ARM_REG_SP) == 0x01004000
print('PASS' if ok else 'FAIL')
sys.exit(0 if ok else 1)

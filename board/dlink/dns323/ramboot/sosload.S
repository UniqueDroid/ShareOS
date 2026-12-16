/*
 * sosload – tiny serial loader for the D-Link DNS-323 (Orion 88F5182).
 *
 * Its U-Boot (1.1.1, Marvell 1.7.3.003, stripped by D-Link) has no tftp,
 * no loadb and no USB, so nothing can be loaded from outside. This program
 * is put together in RAM with "cp.b" (one byte at a time, copied from the
 * flash) and started with "bootm" as a Linux kernel image (this U-Boot
 * refuses standalone images); do_bootm_linux calls it like a function, so
 * it can return. It reads blocks from UART0 into RAM and returns to the
 * U-Boot prompt.
 *
 * Protocol (all numbers big-endian):
 *   loader -> PC : "SOSL\r\n"
 *   PC -> loader : dest (4 bytes), length (4 bytes); length 0 = done
 *                  then <length> bytes of data
 *   loader -> PC : "S" + 8 hex digits (32-bit byte sum) + "\r\n", then
 *                  waits for the next block
 *   after length 0: "BYE\r\n", back to U-Boot
 *
 * UART0 of the Orion5x: 16550 at 0xf1012000, registers 4 bytes apart
 * (RBR/THR at +0x00, LSR at +0x14). The MMU is off in U-Boot, so there is
 * no data cache to flush.
 */
	.arm
	.text
	.global _start
_start:
	push	{r4-r8, lr}
	ldr	r4, =0xf1012000

	adr	r6, hello
	bl	puts

block:
	bl	getw
	mov	r5, r0			/* destination */
	bl	getw
	movs	r6, r0			/* length */
	beq	finish
	mov	r7, #0			/* byte sum */
1:	ldr	r1, [r4, #0x14]		/* LSR */
	tst	r1, #1			/* data ready */
	beq	1b
	ldr	r0, [r4]
	and	r0, r0, #0xff
	strb	r0, [r5], #1
	add	r7, r7, r0
	subs	r6, r6, #1
	bne	1b

	mov	r0, #'S'
	bl	putc
	mov	r8, #28			/* 8 hex digits of r7 */
2:	mov	r0, r7, lsr r8
	and	r0, r0, #0xf
	cmp	r0, #10
	addlt	r0, r0, #'0'
	addge	r0, r0, #('a' - 10)
	bl	putc
	subs	r8, r8, #4
	bpl	2b
	adr	r6, crlf
	bl	puts
	b	block

finish:
	adr	r6, bye
	bl	puts
	mov	r0, #0
	pop	{r4-r8, pc}

/* r0 = next 4 bytes from the UART, big-endian */
getw:
	mov	r0, #0
	mov	r2, #4
3:	ldr	r1, [r4, #0x14]
	tst	r1, #1
	beq	3b
	ldr	r3, [r4]
	and	r3, r3, #0xff
	orr	r0, r3, r0, lsl #8
	subs	r2, r2, #1
	bne	3b
	bx	lr

/* send r0 */
putc:
	ldr	r1, [r4, #0x14]
	tst	r1, #0x20		/* THR empty */
	beq	putc
	str	r0, [r4]
	bx	lr

/* send the string at r6 (keeps lr in r3) */
puts:
	mov	r3, lr
4:	ldrb	r0, [r6], #1
	cmp	r0, #0
	moveq	pc, r3
	bl	putc
	b	4b

hello:	.asciz	"SOSL\r\n"
crlf:	.asciz	"\r\n"
bye:	.asciz	"BYE\r\n"
	.align	2
	.ltorg

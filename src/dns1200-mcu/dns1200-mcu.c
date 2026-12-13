/*
 * dns1200-mcu – talk to the microcontroller of the D-Link DNS-1200-05
 *
 * The microcontroller on /dev/ttyS1 (19200 8N1) drives the OLED display,
 * the clock, the fans, power-off and the buttons. Frames start with 0xFA
 * and end with 0xFB, without a checksum. Every frame the box sends is
 * acknowledged with "FA 30 .. FB"; answers (clock values, version) and
 * button events are 7 bytes long.
 *
 * Besides commands that read something or can be undone right away it only
 * switches the box off or restarts it (at the end of a shutdown, as D-Link's
 * shutdown_cpu.sh does). It does not set alarms or touch its firmware.
 *
 * Buttons (seen on the box): the microcontroller handles a short press and
 * the display button itself and sends a frame only when the power button
 * (0x21) or the reset button (0x22) is held for a few seconds; it then shows
 * "Shutdown System" or "Reboot System" and waits until the system switches
 * the box off or restarts it through it ("off", "restart") – a plain reboot
 * of the CPU leaves that text on the display. Whichever
 * command reads the port at that moment keeps it in an event file
 * (/tmp/dns1200-mcu.events) instead of taking it as an answer; "watch"
 * prints them one per line (shareos-buttons reads that), so no press is
 * lost while another command talks to the microcontroller.
 *
 *   dns1200-mcu ready               tell it the system is up (ends the
 *                                   "Welcome" screen; D-Link sends it at the
 *                                   end of every start)
 *   dns1200-mcu version             version of the microcontroller
 *   dns1200-mcu time                read its clock (UTC)
 *   dns1200-mcu name <text>         host name on the display
 *   dns1200-mcu ip <1|2> <a.b.c.d>  IP address of LAN port 1 or 2 on the display
 *   dns1200-mcu ip <1|2> none       the port has no address
 *   dns1200-mcu disk <1-5> <0|1>    bay 1 (top) … 5 on the display: empty or
 *                                   with a disk (HDDExist; shareos-board)
 *   dns1200-mcu fan <off|half|full> fan speed (shareos-board regulates it)
 *   dns1200-mcu listen [seconds]    print what the microcontroller sends
 *   dns1200-mcu watch               print button events, one per line, until
 *                                   ended (power, reset; D-Link's table also
 *                                   names power-push, reset-push and
 *                                   function-push, never seen on the box)
 *   dns1200-mcu off                 switch the box off in 30 s (DeviceShutdown;
 *                                   only at the end of a shutdown)
 *   dns1200-mcu restart             switch the box off and on again in 30 s
 *                                   (MCUReset; only at the end of a shutdown
 *                                   that halts, never before a reboot)
 *   -v                              print every frame sent and received
 *
 * Copyright (C) 2026 ShareOS contributors
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/time.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

#define PORT      "/dev/ttyS1"
#define LOCKFILE  "/tmp/dns1200-mcu.lock"
#define EVENTS    "/tmp/dns1200-mcu.events"
#define F_START   0xFA
#define F_END     0xFB
#define ACK       0x30
#define RETRIES   10
#define WAIT_MS   300
#define NAME_MAX_LEN 20

static int verbose;
/* listen: frames of buttons are returned like any other; else they are kept */
static int raw_events;

static long now_ms(void)
{
	struct timespec ts;

	clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

static void dump(const char *dir, const unsigned char *b, int n)
{
	int i;

	if (!verbose)
		return;
	fprintf(stderr, "%s", dir);
	for (i = 0; i < n; i++)
		fprintf(stderr, " %02x", b[i]);
	fprintf(stderr, "\n");
}

static int open_port(void)
{
	struct termios t;
	/* DNS1200_MCU_PORT: only for tests/test-dns1200-mcu.sh (a pseudo terminal) */
	const char *port = getenv("DNS1200_MCU_PORT") ? getenv("DNS1200_MCU_PORT") : PORT;
	int fd = open(port, O_RDWR | O_NOCTTY);

	if (fd < 0) {
		perror(port);
		return -1;
	}
	if (tcgetattr(fd, &t) < 0) {
		perror("tcgetattr");
		close(fd);
		return -1;
	}
	cfmakeraw(&t);
	cfsetispeed(&t, B19200);
	cfsetospeed(&t, B19200);
	t.c_cflag &= ~(PARENB | CSTOPB | CSIZE | CRTSCTS);
	t.c_cflag |= CS8 | CLOCAL | CREAD;
	t.c_cc[VMIN] = 0;
	t.c_cc[VTIME] = 1;	/* read() returns after 0.1 s without data */
	if (tcsetattr(fd, TCSANOW, &t) < 0) {
		perror("tcsetattr");
		close(fd);
		return -1;
	}
	/* what is still waiting is read, not thrown away: a button frame in it
	 * is kept for "watch", anything else (a late answer) dropped */
	tcflush(fd, TCOFLUSH);
	return fd;
}

static int read_frame(int fd, unsigned char *f, int size, int ms);

static void drain(int fd)
{
	unsigned char f[32];

	while (read_frame(fd, f, sizeof(f), 50))
		;
}

static const char *event_name(unsigned char t);

/* frames the microcontroller sends on its own: alarm and buttons */
static int is_event(const unsigned char *f, int n)
{
	return n >= 3 && f[1] >= 0x20 && f[1] <= 0x25;
}

static const char *events_file(void)
{
	/* DNS1200_MCU_EVENTS: only for tests/test-dns1200-mcu.sh */
	return getenv("DNS1200_MCU_EVENTS") ? getenv("DNS1200_MCU_EVENTS") : EVENTS;
}

/* keep a button frame for "watch" (called with the port's lock held) */
static void keep_event(const unsigned char *f)
{
	FILE *e = fopen(events_file(), "a");

	if (!e)
		return;
	fprintf(e, "%s\n", event_name(f[1]));
	fclose(e);
}

/* Read one frame (FA .. FB) within ms milliseconds; returns its length or 0. */
static int read_frame(int fd, unsigned char *f, int size, int ms)
{
	long end = now_ms() + ms;
	int n = 0;
	unsigned char c;

	while (now_ms() < end) {
		if (read(fd, &c, 1) != 1)
			continue;
		if (n == 0 && c != F_START)
			continue;	/* wait for the start of a frame */
		if (n < size)
			f[n++] = c;
		if (c == F_END && n >= 2) {
			dump("<", f, n);
			if (!raw_events && is_event(f, n)) {
				keep_event(f);
				n = 0;
				continue;
			}
			return n;
		}
		if (n == size)
			n = 0;	/* too long: not a frame, start again */
	}
	return 0;
}

/*
 * Send a frame and wait for the acknowledgement; frames other than the
 * acknowledgement that arrive meanwhile are kept in answer (the last one).
 */
static int send_frame(int fd, const unsigned char *f, int n, unsigned char *answer, int *alen)
{
	unsigned char r[32];
	int try, len, acked = 0;
	long end;

	if (alen)
		*alen = 0;
	for (try = 0; try < RETRIES && !acked; try++) {
		dump(">", f, n);
		if (write(fd, f, n) != n) {
			perror("write");
			return -1;
		}
		tcdrain(fd);
		end = now_ms() + WAIT_MS;
		while (now_ms() < end) {
			len = read_frame(fd, r, sizeof(r), (int)(end - now_ms()));
			if (len == 0)
				break;
			if (r[1] == ACK)
				acked = 1;
			else if (answer && alen) {
				memcpy(answer, r, len);
				*alen = len;
			}
		}
	}
	/* an answer may follow the acknowledgement */
	if (acked && answer && alen && *alen == 0) {
		len = read_frame(fd, r, sizeof(r), WAIT_MS);
		if (len && r[1] != ACK) {
			memcpy(answer, r, len);
			*alen = len;
		}
	}
	if (!acked) {
		fprintf(stderr, "no acknowledgement from the microcontroller\n");
		return -1;
	}
	return 0;
}

/* seconds until the microcontroller switches off or restarts, as D-Link
 * passes them (its up_send_ctl accepts 0 to 30) */
#define MCU_DELAY 30

static int simple(int fd, unsigned char g, unsigned char c, unsigned char p,
		  unsigned char l, unsigned char x, unsigned char *answer, int *alen)
{
	unsigned char f[7] = { F_START, g, c, p, l, x, F_END };

	return send_frame(fd, f, sizeof(f), answer, alen);
}

static int bcd(unsigned char b)
{
	return (b >> 4) * 10 + (b & 0x0f);
}

static int cmd_version(int fd)
{
	unsigned char a[32];
	int alen;

	if (simple(fd, 0x03, 0x05, 0x00, 0x00, 0x00, a, &alen) < 0)
		return 1;
	if (alen == 7 && a[1] == 0x03 && a[2] == 0x05) {
		/* D-Link prints the high and the low half of byte 5 */
		printf("%d.00b%02d\n", a[5] >> 4, a[5] & 0x0f);
		return 0;
	}
	fprintf(stderr, "no version answer\n");
	return 1;
}

static int cmd_time(int fd)
{
	/* registers: 1 second, 2 minute, 3 hour, 5 day, 6 month, 7 year */
	static const unsigned char reg[] = { 7, 6, 5, 3, 2, 1 };
	int v[6], i, alen;
	unsigned char a[32];

	for (i = 0; i < 6; i++) {
		if (simple(fd, 0x01, reg[i], 0x01, 0x01, 0x00, a, &alen) < 0)
			return 1;
		if (alen != 7 || a[1] != 0x01 || a[2] != reg[i]) {
			fprintf(stderr, "no clock answer for register %d\n", reg[i]);
			return 1;
		}
		v[i] = bcd(a[5]);
	}
	printf("20%02d-%02d-%02d %02d:%02d:%02d UTC\n", v[0], v[1], v[2], v[3], v[4], v[5]);
	return 0;
}

static int cmd_name(int fd, const char *name)
{
	unsigned char f[NAME_MAX_LEN + 6];
	int len = strlen(name), i;

	if (len < 1 || len > NAME_MAX_LEN) {
		fprintf(stderr, "name: 1 to %d characters\n", NAME_MAX_LEN);
		return 1;
	}
	for (i = 0; i < len; i++)
		if (name[i] < 0x20 || name[i] > 0x7e) {
			fprintf(stderr, "name: printable ASCII only\n");
			return 1;
		}
	f[0] = F_START;
	f[1] = 0x04;
	f[2] = 0x01;
	f[3] = 0x00;
	f[4] = len;
	memcpy(f + 5, name, len);
	f[5 + len] = F_END;
	return send_frame(fd, f, len + 6, NULL, NULL) < 0;
}

static int cmd_ip(int fd, const char *port, const char *ip)
{
	unsigned char f[14];
	unsigned int a[4];
	int i;
	char end;

	if (strcmp(port, "1") && strcmp(port, "2")) {
		fprintf(stderr, "ip: port 1 or 2\n");
		return 1;
	}
	if (!strcmp(ip, "none")) {
		/* SysIP1Dis / SysIP2Dis: the port has no address */
		unsigned char d[7] = { F_START, 0x04, 0x02, port[0] == '1' ? 0x04 : 0x08, 0x00, 0x00, F_END };

		return send_frame(fd, d, sizeof(d), NULL, NULL) < 0;
	}
	if (sscanf(ip, "%u.%u.%u.%u%c", &a[0], &a[1], &a[2], &a[3], &end) != 4 ||
	    a[0] > 255 || a[1] > 255 || a[2] > 255 || a[3] > 255) {
		fprintf(stderr, "ip: address a.b.c.d\n");
		return 1;
	}
	f[0] = F_START;
	f[1] = 0x04;
	f[2] = 0x02;
	f[3] = port[0] == '1' ? 0x01 : 0x02;
	f[4] = 0x08;
	for (i = 0; i < 4; i++) {
		/* low half of each byte first: with the high half first the box
		 * showed 10.241.1.125 as 160.31.16.215 */
		f[5 + 2 * i] = a[i] & 0x0f;
		f[6 + 2 * i] = a[i] >> 4;
	}
	f[13] = F_END;
	return send_frame(fd, f, sizeof(f), NULL, NULL) < 0;
}

static int cmd_disk(int fd, const char *bay, const char *on)
{
	/*
	 * HDDExist: FA 04 03 <0|1> 01 <1 << bay> FB – the flag comes first and
	 * the bay is a bit (bay 1 = 0x01 … bay 5 = 0x10), as D-Link's
	 * up_send_ctl builds it from "HDDExist <disk 0-4> <flag>". The first
	 * version had the two the other way round: "bay 2 with a disk" lit bay 1
	 * and nothing else ever changed (seen on the box, 11.12.2026).
	 */
	if (strlen(bay) != 1 || bay[0] < '1' || bay[0] > '5' ||
	    (strcmp(on, "0") && strcmp(on, "1"))) {
		fprintf(stderr, "disk: bay 1-5, 0 or 1\n");
		return 1;
	}
	return simple(fd, 0x04, 0x03, on[0] - '0', 0x01, 1 << (bay[0] - '1'), NULL, NULL) < 0;
}

static int cmd_fan(int fd, const char *speed)
{
	unsigned char p;

	/* "off" is for shareos-board, which watches the temperature and
	 * switches back on (and to full speed when a reading is missing) */
	if (!strcmp(speed, "off"))
		p = 0x00;
	else if (!strcmp(speed, "half"))
		p = 0x01;
	else if (!strcmp(speed, "full"))
		p = 0x02;
	else {
		fprintf(stderr, "fan: off, half or full\n");
		return 1;
	}
	return simple(fd, 0x02, 0x00, p, 0x00, 0x00, NULL, NULL) < 0;
}

static const char *event_name(unsigned char t)
{
	switch (t) {
	case 0x20: return "alarm";
	case 0x21: return "power";
	case 0x22: return "reset";
	case 0x23: return "power-push";
	case 0x24: return "reset-push";
	case 0x25: return "function-push";
	case ACK: return "ack";
	default: return "unknown";
	}
}

static int cmd_listen(int fd, int seconds)
{
	unsigned char f[32];
	long end = now_ms() + seconds * 1000L;
	int n, i;

	while (now_ms() < end) {
		n = read_frame(fd, f, sizeof(f), 1000);
		if (!n)
			continue;
		printf("%s:", event_name(f[1]));
		for (i = 0; i < n; i++)
			printf(" %02x", f[i]);
		printf("\n");
		fflush(stdout);
	}
	return 0;
}

/*
 * Print the kept button events, one per line, until killed. The port is read
 * a short moment at a time under the lock, so the other commands (fan,
 * display) still get their turn; what they read meanwhile is kept too.
 */
static int cmd_watch(int lock)
{
	unsigned char f[32];
	char line[64];
	FILE *e;
	int fd;

	fd = open_port();
	if (fd < 0)
		return 1;
	/* a reader that is gone is noticed by the write, not by a signal */
	signal(SIGPIPE, SIG_IGN);
	for (;;) {
		if (lock >= 0 && flock(lock, LOCK_EX) < 0)
			return 1;
		read_frame(fd, f, sizeof(f), 300);
		e = fopen(events_file(), "r");
		if (e) {
			while (fgets(line, sizeof(line), e))
				fputs(line, stdout);
			fclose(e);
			/* the events are removed only once they were handed on:
			 * without a reader they stay for the next watcher */
			if (fflush(stdout) == EOF || ferror(stdout)) {
				if (lock >= 0)
					flock(lock, LOCK_UN);
				return 1;
			}
			unlink(events_file());
		}
		if (lock >= 0)
			flock(lock, LOCK_UN);
		/* shareos-buttons (the reader) has ended, e.g. S05board restart */
		if (getppid() == 1)
			return 1;
		usleep(150000);
	}
	return 0;
}

static void usage(void)
{
	fprintf(stderr,
		"usage: dns1200-mcu [-v] ready | version | time | name <text> | ip <1|2> <a.b.c.d|none>\n"
		"                        | disk <1-5> <0|1> | fan <off|half|full> | listen [seconds] | watch\n"
		"                        | off | restart\n");
	exit(2);
}

int main(int argc, char **argv)
{
	int fd, lock, rc;

	if (argc > 1 && !strcmp(argv[1], "-v")) {
		verbose = 1;
		argv++;
		argc--;
	}
	if (argc < 2)
		usage();

	/* one user of the serial port at a time; without a writable /tmp (the
	 * last moments of a shutdown) the command goes out unlocked */
	lock = open(LOCKFILE, O_RDWR | O_CREAT, 0600);
	if (lock >= 0 && flock(lock, LOCK_EX) < 0) {
		perror(LOCKFILE);
		return 1;
	}
	if (!strcmp(argv[1], "watch") && argc == 2)
		return cmd_watch(lock);
	if (!strcmp(argv[1], "listen"))
		raw_events = 1;
	fd = open_port();
	if (fd < 0)
		return 1;
	if (!raw_events)
		drain(fd);

	if (!strcmp(argv[1], "ready") && argc == 2)
		rc = simple(fd, 0x03, 0x01, 0x00, 0x00, 0x00, NULL, NULL) < 0;
	else if (!strcmp(argv[1], "version") && argc == 2)
		rc = cmd_version(fd);
	else if (!strcmp(argv[1], "time") && argc == 2)
		rc = cmd_time(fd);
	else if (!strcmp(argv[1], "name") && argc == 3)
		rc = cmd_name(fd, argv[2]);
	else if (!strcmp(argv[1], "ip") && argc == 4)
		rc = cmd_ip(fd, argv[2], argv[3]);
	else if (!strcmp(argv[1], "disk") && argc == 4)
		rc = cmd_disk(fd, argv[2], argv[3]);
	else if (!strcmp(argv[1], "fan") && argc == 3)
		rc = cmd_fan(fd, argv[2]);
	else if (!strcmp(argv[1], "off") && argc == 2)
		/* DeviceShutdown 30 (D-Link: shutdown_cpu.sh at the end of its
		 * shutdown, then poweroff); the last byte is a delay, at most 30 */
		rc = simple(fd, 0x03, 0x03, 0x01, 0x01, MCU_DELAY, NULL, NULL) < 0;
	else if (!strcmp(argv[1], "restart") && argc == 2)
		/* MCUReset 30 (D-Link: "shutdown_cpu.sh reboot", then poweroff) */
		rc = simple(fd, 0x03, 0x03, 0x02, 0x01, MCU_DELAY, NULL, NULL) < 0;
	else if (!strcmp(argv[1], "listen") && argc <= 3)
		rc = cmd_listen(fd, argc == 3 ? atoi(argv[2]) : 30);
	else
		usage();

	close(fd);
	return rc;
}

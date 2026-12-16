# Signs of the ShareOS Lite start system on the two disk LEDs (sourced by
# /init and shareos-lite-fetch; needs board_detect). The power LED is left
# alone: it cannot blink on every board.
#
#   signal fetch    right fast               the system is fetched into RAM
#   signal flash    both fast, together      kernel/start system are written –
#                                            do not switch off
#   signal broken   left and right in turn   the drive with the system cannot
#                                            be used: start from a USB stick
#   signal rescue   right slow               rescue mode, waits
#   signal ssh      right very fast          rescue mode, SSH is open
#   signal ack      both three times, short  the reset button was seen
#   signal off
#
SIG_L=${BOARD_LED_DISK1:-}
SIG_R=${BOARD_LED_DISK2:-}
SIG_DIR=${SHAREOS_LEDS:-/sys/class/leds}
SIG_PID=${SHAREOS_INIT_RUN:-/run}/lite-signal.pid

sig_set() {   # left right (0/1)
	[ -n "$SIG_L" ] && [ -e "$SIG_DIR/$SIG_L/brightness" ] && echo "$1" > "$SIG_DIR/$SIG_L/brightness"
	[ -n "$SIG_R" ] && [ -e "$SIG_DIR/$SIG_R/brightness" ] && echo "$2" > "$SIG_DIR/$SIG_R/brightness"
	return 0
}
sig_loop() {   # left right, then left right, seconds per half
	while :; do sig_set "$1" "$2"; sleep "$5"; sig_set "$3" "$4"; sleep "$5"; done
}
sig_stop() {
	p=$(cat "$SIG_PID" 2>/dev/null)
	[ -n "$p" ] && kill "$p" 2>/dev/null
	rm -f "$SIG_PID"
	for l in "$SIG_L" "$SIG_R"; do
		[ -n "$l" ] && [ -e "$SIG_DIR/$l/trigger" ] && echo none > "$SIG_DIR/$l/trigger"
	done
	sig_set 0 0
}
signal() {
	sig_stop
	echo "$1" > "${SIG_PID%.pid}.state"
	case "$1" in
	fetch)  sig_loop 0 1 0 0 0.15 & ;;
	flash)  sig_loop 1 1 0 0 0.15 & ;;
	broken) sig_loop 1 0 0 1 0.4 & ;;
	rescue) sig_loop 0 1 0 0 0.5 & ;;
	ssh)    sig_loop 0 1 0 0 0.1 & ;;
	ack)    for _ in 1 2 3; do sig_set 1 1; sleep 0.15; sig_set 0 0; sleep 0.15; done; return 0 ;;
	*)      return 0 ;;
	esac
	echo $! > "$SIG_PID"
}

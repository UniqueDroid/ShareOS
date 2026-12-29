# ShareOS: how a shell tool reports an error – as its kind and its values,
# never as a sentence of its own:
#
#     fail disk-held "disk=$disk" "by=$h"
#
# The kinds and their sentences in every language are the section "errors" of
# tools/i18n/catalog.json (docs/TRANSLATING.md); /usr/share/shareos/texts.uc
# makes the sentence in the language of the box. Sourced by the tool:
#
#     . "${SHAREOS_ERR_SH:-$(dirname "$0")/../lib/shareos/err.sh}"
#
# err_line <kind> [name=value …]   the line of the error: kind and values apart
#                                  by tabs – what the rpcd plugin, a job file
#                                  and shareos-notify (error=…) take
# err_plain <line>                 the same with spaces, for the log
# err_say <line>                   to the error output: the sentence in the
#                                  language of the box for a person at the
#                                  terminal, "error: <line>" for a program
# fail <kind> [name=value …]       err_say of that error (the tool decides how
#                                  it ends: return or exit)

err_line() {
	_err=$1; shift
	for _err_a in "$@"; do
		_err="$_err$(printf '\t')$(printf '%s' "$_err_a" | tr '\t\n' '  ')"
	done
	printf '%s' "$_err"
}

err_plain() { printf '%s' "$1" | tr '\t' ' '; }

err_say() {
	_err_t=${SHAREOS_TEXT:-/usr/sbin/shareos-text}
	if [ -t 2 ] && [ -x "$_err_t" ] && _err_s=$("$_err_t" line "$1" 2>/dev/null) && [ -n "$_err_s" ]; then
		echo "error: $_err_s" >&2
	else
		echo "error: $1" >&2
	fi
}

fail() { err_say "$(err_line "$@")"; }

/* ---------- the log of a cloud or snapshot job ---------- */

// The page asks for it every few seconds while the job runs, and a run with
// many files writes many megabytes: only the end is read. All of it comes
// through files_ticket() (files.uc).
const JOBLOG_SHOW = 65536;

// -> { log, cut }; cut: there is more in front of it
function joblog_end(f) {
	let size = stat(f)?.size ?? 0, h = size ? fopen(f, 'r') : null;
	if (!h) return { log: '', cut: false };
	let cut = size > JOBLOG_SHOW;
	if (cut) h.seek(size - JOBLOG_SHOW);
	let t = h.read(JOBLOG_SHOW) ?? '';
	h.close();
	// not from the middle of a line
	if (cut) t = substr(t, index(t, '\n') + 1);
	return { log: t, cut };
}

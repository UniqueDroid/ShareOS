/* ---------- the log of a cloud or snapshot job ------------------------------------ */

// `log` is { name, text, cut }; the box hands out the end of the log, the
// download has all of it. While the job runs the page asks again (loadCloud,
// loadSnapshots), so the lines appear as they are written.
function jobLogPanel(log, act, scope = '') {
	return html`<section class="sec"><div class="panel"><div class="ph"><span class="pt">LOG · ${nm(log.name)}</span>
		<div class="acts ml"><button class="btn sm" type="button" data-act="${act}-logget" data-scope="${scope}" data-name="${log.name}">Download</button>
		<button class="btn sm ghost" type="button" data-act="${act}-logclose" data-scope="${scope}">Close</button></div></div>
		${log.cut ? html`<p class="mut" style="margin:0 0 8px;font-size:12px">Only the end of the log is shown – the download has all of it.</p>` : ''}
		<pre class="logbox joblog" tabindex="0">${log.text || '(empty)'}</pre></div></section>`;
}

// the open log once more; not when it was closed while the box answered
async function jobLogAgain(st, read) {
	const name = st.log?.name;
	if (!name) return;
	try { const log = await read(name); if (st.log?.name === name) st.log = log; } catch { /* the page shows what it has */ }
}

// draws the page and keeps the end of the log in view – unless someone has
// scrolled up to read (renderMain keeps that place)
function drawWithLog(draw) {
	const old = $('pre.joblog'), end = !old || old.scrollHeight - old.scrollTop - old.clientHeight < 24;
	draw();
	const box = $('pre.joblog');
	if (box && end) box.scrollTop = box.scrollHeight;
}

async function jobLogDownload(ask) {
	try {
		const a = document.createElement('a');
		a.href = (await ask()).url; a.download = '';
		document.body.append(a); a.click(); a.remove();
	} catch (e) { toast('Download: ' + e.message, true); }
}

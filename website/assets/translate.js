/* ShareOS: read a translation and confirm or correct it.
 *
 * The page loads po/<code>.po (copied into the site by build.py) and shows a
 * language text by text: the English text and its translation. A native
 * speaker confirms a text or corrects it. What was read is kept in this
 * browser and handed on as a GitHub issue (or a file); the maintainers take
 * it into the .po file with tools/i18n/apply-review.py, where a confirmed
 * text loses its mark "fuzzy" – not read by a native speaker yet.
 *
 * A text is named as that tool names it: the first 12 hex digits of the SHA-1
 * of its context and English text (msgctxt, U+0004, msgid), followed by the
 * first 8 of the SHA-1 of the translation that was read.
 *
 * The first part has no page in it and is also used by tests/test-review.py.
 */
(function (root) {
  'use strict';

  var HEAD = 'ShareOS translation review v1';
  var REPO = 'UniqueDroid/ShareOS';

  /* ---------- the .po file ---------- */

  function unquote(s) {
    return s.replace(/\\(.)/g, function (m, c) { return c === 'n' ? '\n' : c === 't' ? '\t' : c === 'r' ? '\r' : c; });
  }

  // -> [{ msgctxt, msgid, msgstr, fuzzy, comment, group }], without the header
  function parsePo(text) {
    var out = [], e = null, field = null;
    function flush() {
      if (e && e.msgid) {
        e.group = /^message:/.test(e.msgctxt || '') ? 'messages' : /^error:/.test(e.msgctxt || '') ? 'errors' : /^folder:/.test(e.msgctxt || '') ? 'folders' : 'interface';
        out.push(e);
      }
      e = null; field = null;
    }
    text.replace(/\r\n/g, '\n').split('\n').forEach(function (line) {
      if (!line.trim()) { flush(); return; }
      if (line.charAt(0) === '#') {
        if (line.slice(0, 2) === '#~') return;
        if (!e) e = { msgctxt: null, msgid: '', msgstr: '', fuzzy: false, comment: '' };
        if (line.slice(0, 2) === '#,') e.fuzzy = e.fuzzy || /(^|,)\s*fuzzy\s*(,|$)/.test(line.slice(2));
        else if (line.slice(0, 2) === '#.') e.comment += (e.comment ? ' ' : '') + line.slice(2).trim();
        return;
      }
      var m = /^(msgctxt|msgid|msgstr)\s+"(.*)"\s*$/.exec(line);
      if (m) {
        if (!e) e = { msgctxt: null, msgid: '', msgstr: '', fuzzy: false, comment: '' };
        field = m[1];
        e[field] = unquote(m[2]);
        return;
      }
      m = /^"(.*)"\s*$/.exec(line);
      if (m && e && field) e[field] = (e[field] || '') + unquote(m[1]);
    });
    flush();
    return out;
  }

  /* ---------- names ---------- */

  function sha1hex(s) {
    var bytes = new TextEncoder().encode(s);
    var subtle = (root.crypto && root.crypto.subtle) || require('crypto').webcrypto.subtle;
    return subtle.digest('SHA-1', bytes).then(function (buf) {
      return Array.prototype.map.call(new Uint8Array(buf), function (b) { return ('0' + b.toString(16)).slice(-2); }).join('');
    });
  }

  // gives every text its name (id) and the mark of its translation (seen)
  function identify(entries) {
    return Promise.all(entries.map(function (e) {
      return Promise.all([sha1hex((e.msgctxt || '') + '\u0004' + e.msgid), sha1hex(e.msgstr)]).then(function (h) {
        e.id = h[0].slice(0, 12);
        e.seen = h[1].slice(0, 8);
      });
    })).then(function () { return entries; });
  }

  /* ---------- a review ---------- */

  var VALUES = /\{@?[a-z_]+\}/g;
  function valuesKept(english, translation) {
    var a = (english.match(VALUES) || []).slice().sort().join(' '), b = (translation.match(VALUES) || []).slice().sort().join(' ');
    return a === b;
  }

  // work: { id: { ok: true, seen } | { text, seen } }  ->  the block of lines
  function buildReview(lang, reviewer, work) {
    var lines = [HEAD, 'lang: ' + lang];
    reviewer = String(reviewer || '').replace(/[\r\n]+/g, ' ').trim().slice(0, 80);
    if (reviewer) lines.push('reviewer: ' + reviewer);
    Object.keys(work).sort().forEach(function (id) {
      var w = work[id];
      if (w.text != null) lines.push('fix ' + id + ' ' + w.seen + ' ' + JSON.stringify(w.text));
      else if (w.ok) lines.push('ok ' + id + ' ' + w.seen);
    });
    return lines.join('\n') + '\n';
  }

  function counts(work) {
    var ok = 0, fix = 0;
    Object.keys(work).forEach(function (id) { if (work[id].text != null) fix++; else if (work[id].ok) ok++; });
    return { ok: ok, fix: fix };
  }

  // the issue of a review: { title, body, url (null when the body is too long for an address) }
  function issueOf(lang, name, reviewer, work) {
    var c = counts(work), review = buildReview(lang, reviewer, work);
    var title = 'Translation review: ' + name + ' (' + lang + ') – ' + c.ok + ' confirmed, ' + c.fix + ' corrected';
    var body = 'I read the ' + name + ' translation on the ShareOS website: ' + c.ok + ' texts are right, ' + c.fix + ' are corrected.\n\n```\n' + review + '```\n';
    var url = 'https://github.com/' + REPO + '/issues/new?title=' + encodeURIComponent(title) + '&body=' + encodeURIComponent(body);
    return { title: title, body: body, review: review, url: url.length <= 6000 ? url : null,
      blank: 'https://github.com/' + REPO + '/issues/new?title=' + encodeURIComponent(title) };
  }

  var api = { parsePo: parsePo, identify: identify, buildReview: buildReview, valuesKept: valuesKept, counts: counts, issueOf: issueOf, HEAD: HEAD };
  if (typeof module !== 'undefined' && module.exports) { module.exports = api; return; }
  root.ShareOSReview = api;

  /* ================= the page ================= */

  var S = root.ShareOSSite, esc = S.esc;
  var RAW = 'https://raw.githubusercontent.com/' + REPO + '/main/';
  var PER_PAGE = 20;
  var GROUPS = [['all', 'All'], ['interface', 'Interface'], ['messages', 'Messages of the box'], ['errors', 'Errors'], ['folders', 'Folder names']];
  var SHOW = [['todo', 'To read'], ['mine', 'Read by me'], ['done', 'Read before'], ['all', 'All']];
  var $ = function (s, r) { return (r || document).querySelector(s); };

  var state = { langs: [], lang: null, entries: [], group: 'all', show: 'todo', q: '', page: 0, work: {}, sent: {} };

  function load(path) {
    // the copy of the site first; when the page is opened from a checkout, the repository
    return fetch(path, { cache: 'no-cache' }).then(function (r) { if (!r.ok) throw new Error(r.status); return r.text(); })
      .catch(function () { return fetch(RAW + path).then(function (r) { if (!r.ok) throw new Error('cannot load ' + path); return r.text(); }); });
  }
  function store(key, val) { try { if (val === undefined) return JSON.parse(localStorage.getItem(key) || 'null'); localStorage.setItem(key, JSON.stringify(val)); } catch (e) { /* private mode: the work lasts as long as the page */ } return null; }
  function keyOf(what) { return 'sos-review-' + what + '-' + state.lang.code; }
  function save() { store(keyOf('work'), state.work); store(keyOf('sent'), state.sent); }

  function statusOf(e) {
    var w = state.work[e.id];
    if (w && w.seen === e.seen) return w.text != null ? 'fix' : 'ok';
    if (state.sent[e.id] === e.seen) return 'sent';
    return e.fuzzy ? 'todo' : 'done';
  }
  function visible() {
    var q = state.q.toLowerCase();
    return state.entries.filter(function (e) {
      if (state.group !== 'all' && e.group !== state.group) return false;
      var st = statusOf(e);
      if (state.show === 'todo' && st !== 'todo') return false;
      if (state.show === 'mine' && st !== 'ok' && st !== 'fix' && st !== 'sent') return false;
      if (state.show === 'done' && st !== 'done') return false;
      return !q || e.msgid.toLowerCase().indexOf(q) >= 0 || e.msgstr.toLowerCase().indexOf(q) >= 0;
    });
  }

  var LABEL = { todo: ['want', 'not read yet'], done: ['ok', 'read'], ok: ['ok', 'confirmed by you'], fix: ['part', 'corrected by you'], sent: ['plan', 'sent, waiting'] };

  function card(e) {
    var st = statusOf(e), w = state.work[e.id], text = w && w.text != null ? w.text : e.msgstr, l = LABEL[st];
    var kept = valuesKept(e.msgid, text);
    return '<li class="tr-card" data-id="' + e.id + '" data-status="' + st + '">' +
      '<div class="tr-src"><span class="tr-k">English</span><p lang="en">' + esc(e.msgid) + '</p>' +
      (e.comment ? '<p class="tr-note">' + esc(e.comment) + '</p>' : '') + '</div>' +
      '<div class="tr-dst"><label class="tr-k" for="t-' + e.id + '">' + esc(state.lang.name) + '</label>' +
      '<textarea id="t-' + e.id + '" lang="' + state.lang.code + '" dir="' + (state.lang.dir || 'ltr') + '" rows="' + Math.min(8, Math.max(2, Math.ceil(text.length / 60))) + '"' + (st === 'sent' ? ' disabled' : '') + '>' + esc(text) + '</textarea>' +
      '<p class="tr-warn"' + (kept ? ' hidden' : '') + '>Keep the values of the English text as they are: ' + esc((e.msgid.match(/\{@?[a-z_]+\}/g) || []).join(' ')) + '</p>' +
      '<div class="tr-acts"><span class="tag ' + l[0] + '">' + l[1] + '</span>' +
      (st === 'sent' ? '' : '<button class="btn sm" type="button" data-ok' + (st === 'ok' ? ' aria-pressed="true"' : '') + '>✓ Correct as it is</button>' +
        '<button class="btn sm" type="button" data-fix>Save my correction</button>' +
        (st === 'ok' || st === 'fix' ? '<button class="btn sm ghost" type="button" data-undo>Undo</button>' : '')) +
      '</div></div></li>';
  }

  function render() {
    var list = visible(), pages = Math.max(1, Math.ceil(list.length / PER_PAGE));
    if (state.page >= pages) state.page = pages - 1;
    var part = list.slice(state.page * PER_PAGE, (state.page + 1) * PER_PAGE);
    var total = state.entries.length, unread = state.entries.filter(function (e) { return e.fuzzy; }).length;
    var c = counts(state.work);
    $('[data-progress]').innerHTML = '<b>' + (total - unread).toLocaleString('en') + '</b> of ' + total.toLocaleString('en') + ' texts read by a native speaker' +
      '<span class="tr-bar"><i style="width:' + (total ? (100 * (total - unread) / total).toFixed(1) : 0) + '%"></i></span>';
    $('[data-list]').innerHTML = part.length ? part.map(card).join('')
      : '<li class="tr-empty muted">' + (state.show === 'todo' && !state.q && state.group === 'all' ? 'Every text of this language has been read. Corrections are still welcome: choose “All”.' : 'Nothing here.') + '</li>';
    $('[data-pager]').innerHTML = pages > 1 ? '<button class="btn sm" type="button" data-prev' + (state.page ? '' : ' disabled') + '>← Back</button><span class="muted">' +
      (state.page * PER_PAGE + 1) + '–' + (state.page * PER_PAGE + part.length) + ' of ' + list.length.toLocaleString('en') + '</span><button class="btn sm" type="button" data-next' + (state.page < pages - 1 ? '' : ' disabled') + '>Next →</button>' : '';
    $('[data-count]').textContent = c.ok + ' confirmed, ' + c.fix + ' corrected';
    $('[data-send]').disabled = $('[data-download]').disabled = !(c.ok + c.fix);
    $('[data-sendbar]').hidden = !(c.ok + c.fix) && !Object.keys(state.sent).length;
  }

  function chips(el, items, cur) {
    el.innerHTML = items.map(function (g) { return '<button type="button" data-v="' + g[0] + '" aria-pressed="' + (g[0] === cur) + '">' + g[1] + '</button>'; }).join('');
  }

  function choose(code) {
    state.lang = state.langs.filter(function (l) { return l.code === code; })[0];
    $('[data-list]').innerHTML = '<li class="tr-empty muted">Loading …</li>';
    return load('po/' + code + '.po').then(function (text) { return identify(parsePo(text)); }).then(function (entries) {
      state.entries = entries;
      state.work = store(keyOf('work')) || {};
      state.sent = store(keyOf('sent')) || {};
      state.page = 0;
      try { history.replaceState(null, '', '#' + code); } catch (e) { /* file:// */ }
      render();
    }).catch(function (e) { $('[data-list]').innerHTML = '<li class="tr-empty">The translation could not be loaded (' + esc(e.message) + ').</li>'; });
  }

  function byId(id) { return state.entries.filter(function (e) { return e.id === id; })[0]; }

  function init() {
    load('po/languages.json').then(function (t) {
      state.langs = JSON.parse(t).filter(function (l) { return l.code !== 'en'; });
      var sel = $('[data-language]');
      sel.innerHTML = state.langs.map(function (l) { return '<option value="' + l.code + '">' + esc(l.name) + ' (' + l.code + ')</option>'; }).join('');
      var want = location.hash.slice(1), nav = (navigator.language || '').slice(0, 2);
      var first = state.langs.filter(function (l) { return l.code === want; })[0] || state.langs.filter(function (l) { return l.code === nav; })[0] || state.langs[0];
      sel.value = first.code;
      sel.addEventListener('change', function () { choose(sel.value); });
      return choose(first.code);
    }).catch(function (e) { $('[data-list]').innerHTML = '<li class="tr-empty">The list of languages could not be loaded (' + esc(e.message) + ').</li>'; });

    var g = $('[data-groups]'), s = $('[data-show]');
    chips(g, GROUPS, state.group); chips(s, SHOW, state.show);
    g.addEventListener('click', function (ev) { var b = ev.target.closest('button'); if (!b) return; state.group = b.dataset.v; state.page = 0; chips(g, GROUPS, state.group); render(); });
    s.addEventListener('click', function (ev) { var b = ev.target.closest('button'); if (!b) return; state.show = b.dataset.v; state.page = 0; chips(s, SHOW, state.show); render(); });
    $('[data-q]').addEventListener('input', function (ev) { state.q = ev.target.value.trim(); state.page = 0; render(); });
    $('[data-name]').value = store('sos-review-name') || '';
    $('[data-name]').addEventListener('change', function (ev) { store('sos-review-name', ev.target.value.trim()); });

    $('[data-list]').addEventListener('click', function (ev) {
      var b = ev.target.closest('button'), li = ev.target.closest('.tr-card');
      if (!b || !li) return;
      var e = byId(li.dataset.id), text = $('textarea', li).value;
      if (b.hasAttribute('data-undo')) delete state.work[e.id];
      else if (b.hasAttribute('data-ok')) {
        // "correct as it is" means the translation that is shown – a text typed over it is a correction
        if (text !== e.msgstr) { $('textarea', li).value = e.msgstr; }
        state.work[e.id] = { ok: true, seen: e.seen };
      } else if (b.hasAttribute('data-fix')) {
        if (!text.trim() || text === e.msgstr) { state.work[e.id] = { ok: true, seen: e.seen }; }
        else if (!valuesKept(e.msgid, text)) { $('.tr-warn', li).hidden = false; $('textarea', li).focus(); return; }
        else state.work[e.id] = { text: text, seen: e.seen };
      } else return;
      save(); render();
    });
    $('[data-list]').addEventListener('input', function (ev) {
      var li = ev.target.closest('.tr-card');
      if (li && ev.target.tagName === 'TEXTAREA') $('.tr-warn', li).hidden = valuesKept(byId(li.dataset.id).msgid, ev.target.value);
    });
    $('[data-pager]').addEventListener('click', function (ev) {
      var b = ev.target.closest('button'); if (!b) return;
      state.page += b.hasAttribute('data-next') ? 1 : -1;
      render(); $('[data-top]').scrollIntoView();
    });

    function sentNow() {
      Object.keys(state.work).forEach(function (id) { state.sent[id] = state.work[id].seen; });
      state.work = {}; save(); render();
    }
    $('[data-send]').addEventListener('click', function () {
      var i = issueOf(state.lang.code, state.lang.name, $('[data-name]').value, state.work), out = $('[data-sent]');
      out.hidden = false;
      if (i.url) {
        root.open(i.url, '_blank', 'noopener');
        out.innerHTML = 'An issue with your review opens on GitHub – press <b>Submit new issue</b> there. <button class="btn sm" type="button" data-done>I sent it</button>';
      } else {
        var copied = navigator.clipboard ? navigator.clipboard.writeText(i.body).then(function () { return true; }, function () { return false; }) : Promise.resolve(false);
        copied.then(function (ok) {
          root.open(i.blank, '_blank', 'noopener');
          out.innerHTML = 'Your review is too long for a link. ' + (ok ? 'It is in the clipboard: paste it' : 'Copy the text below') + ' into the issue that opens on GitHub and press <b>Submit new issue</b>. <button class="btn sm" type="button" data-done>I sent it</button>' +
            (ok ? '' : '<textarea class="tr-copy" rows="6" readonly>' + esc(i.body) + '</textarea>');
        });
      }
    });
    $('[data-download]').addEventListener('click', function () {
      var i = issueOf(state.lang.code, state.lang.name, $('[data-name]').value, state.work);
      var a = document.createElement('a');
      a.href = URL.createObjectURL(new Blob([i.review], { type: 'text/plain' }));
      a.download = 'shareos-review-' + state.lang.code + '.txt';
      a.click();
      $('[data-sent]').hidden = false;
      $('[data-sent]').innerHTML = 'Send the file to the maintainers (a GitHub discussion or issue). <button class="btn sm" type="button" data-done>I sent it</button>';
    });
    $('[data-sent]').addEventListener('click', function (ev) { if (ev.target.closest('[data-done]')) { sentNow(); $('[data-sent]').hidden = true; } });
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init); else init();
})(typeof window !== 'undefined' ? window : globalThis);

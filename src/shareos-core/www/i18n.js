/*
 * ShareOS web interface – translations.
 *
 * The interface is written in English (the source language). For any other
 * language, i18n/<code>.json is loaded and every text node plus the
 * attributes placeholder/aria-label/title/alt are translated after rendering:
 *
 *   exact     "English text": "translation"
 *   patterns  [ "regular expression on the whole text", "replacement with $1" ]
 *             for texts that contain values (sizes, names, versions). A value
 *             in quotation marks – “(.+)” – is a name: it is set in as it is
 *   words     [ "regular expression", "replacement", "flags" ] applied to what
 *             is left (and to pattern results)
 *
 * Available languages are listed in i18n/languages.json. How to add one:
 * docs/TRANSLATING.md.
 */
'use strict';

let I18N = null;

async function i18nLoad(code) {
	if (!code || code === 'en') return false;
	try {
		const r = await fetch('i18n/' + code + '.json', { cache: 'no-cache' });
		if (!r.ok) return false;
		const j = await r.json();
		I18N = {
			exact: j.exact || {},
			patterns: (j.patterns || []).map(([re, rep]) => [new RegExp(re), rep, i18nQuoted(re)]),
			words: (j.words || []).map(([re, rep, fl]) => [new RegExp(re, fl || ''), rep])
		};
		return true;
	} catch (e) {
		console.warn('i18n: cannot load ' + code, e);
		return false;
	}
}

async function i18nLanguages() {
	try {
		const r = await fetch('i18n/languages.json', { cache: 'no-cache' });
		return r.ok ? await r.json() : [];
	} catch (e) { return []; }
}

// The values of a pattern that are names: the groups that stand in quotation
// marks in the English text (“(.+)”, "(.+)", '(.+)'). A name – of a file, a
// share, a job – is shown as it is, also when it is made of words of the
// interface ("Backup and Recovery"). Read from the regular expression, so it
// holds for every language, whatever marks its translation uses.
function i18nQuoted(src) {
	const q = {};
	let n = 0;
	for (let i = 0; i < src.length; i++) {
		if (src[i] === '\\') { i++; continue; }
		if (src[i] !== '(' || src[i + 1] === '?') continue;
		n++;
		if (/[“"'‘]/.test(src[i - 1] || '')) q[n] = true;
	}
	return q;
}
// the translated text of a pattern with its values set in: names are kept
// aside (in keep) until the words are done, see i18nNames
const I18N_NAME = /\u0001(\d+)\u0001/g;
function i18nFill(m, rep, quoted, keep, depth) {
	return rep.replace(/\$(\d)/g, (x, n) => {
		const v = m[+n] ?? '';
		if (!quoted[+n]) return i18nValue(v, keep, depth);
		keep.push(v);
		return '\u0001' + (keep.length - 1) + '\u0001';
	});
}
const i18nNames = (t, keep) => (keep.length ? t.replace(I18N_NAME, (x, i) => keep[+i]) : t);

function i18nWords(t) {
	let r = t;
	for (const [re, rep] of I18N.words) r = r.replace(re, rep);
	return r;
}

// A value inside a composed text ("Download: <message of the box>"): translated
// when it is a text of its own – several words, known as a whole or as a
// pattern. Names and numbers stay as they are.
function i18nValue(v, keep, depth = 0) {
	if (!/\S\s+\S/.test(v)) return v;
	if (I18N.exact[v] != null) return I18N.exact[v];
	if (depth < 2) for (const [re, rep, quoted] of I18N.patterns) {
		const m = re.exec(v);
		if (m) return i18nFill(m, rep, quoted, keep, depth + 1);
	}
	return v;
}

// A sentence the box made in its own language – the error of a tool, see
// rpc() – is not English and must not be translated again: i18nKeep() puts it
// between two U+2063 (invisible), and i18nText() sets what stands between
// them in as it is. Without a language nothing is translated and nothing is
// marked.
const I18N_KEPT = /\u2063([^\u2063]*)\u2063/g;
function i18nKeep(s) { return I18N ? '\u2063' + s + '\u2063' : s; }

function i18nText(s) {
	if (!I18N) return s;
	if (s.includes('\u2063')) {
		const kept = [];
		const r = i18nText(s.replace(I18N_KEPT, (x, v) => { kept.push(v); return '\u0002' + (kept.length - 1) + '\u0002'; }));
		return r.replace(/\u0002(\d+)\u0002/g, (x, i) => kept[+i]).replace(/\u2063/g, '');
	}
	const t = s.trim();
	if (!t) return s;
	const at = s.indexOf(t), pre = s.slice(0, at), post = s.slice(at + t.length);
	if (I18N.exact[t] != null) return pre + I18N.exact[t] + post;
	for (const [re, rep, quoted] of I18N.patterns) {
		const m = re.exec(t);
		if (!m) continue;
		const keep = [];
		return pre + i18nNames(i18nWords(i18nFill(m, rep, quoted, keep, 0)), keep) + post;
	}
	const r = i18nWords(t);
	return r === t ? s : pre + r + post;
}

// node -> text we wrote; keeps already translated text from being translated twice
const I18N_DONE = new WeakMap();
const I18N_ATTRS = ['placeholder', 'aria-label', 'title', 'alt', 'label'];

function i18nNode(n) {
	if (I18N_DONE.get(n) === n.nodeValue) return;
	if (n.parentElement && n.parentElement.closest('pre.logbox, pre.notes, code, [data-i18n-skip]')) return;
	const v = i18nText(n.nodeValue);
	if (v !== n.nodeValue) n.nodeValue = v;
	I18N_DONE.set(n, v);
}

function i18nAttrs(e) {
	for (const a of I18N_ATTRS) {
		const v = e.getAttribute(a), key = 'i18n' + a.replace('-', '');
		if (v && e.dataset[key] !== v) {
			const t = i18nText(v);
			e.dataset[key] = t;
			if (t !== v) e.setAttribute(a, t);
		}
	}
}

function i18nApply(root) {
	if (!root || !I18N) return;
	if (root.nodeType === 3) { i18nNode(root); return; }
	if (root.nodeType !== 1) return;
	const w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
	let n;
	while ((n = w.nextNode())) i18nNode(n);
	i18nAttrs(root);
	root.querySelectorAll('[placeholder],[aria-label],[title],[alt],[label]').forEach(i18nAttrs);
}

function i18nStart(target) {
	if (!I18N) return;
	i18nApply(target);
	new MutationObserver((muts) => {
		for (const m of muts) {
			if (m.type === 'characterData') i18nApply(m.target);
			// a title or label set later (e.g. el.title = '…'): translate it too
			else if (m.type === 'attributes') i18nAttrs(m.target);
			else m.addedNodes.forEach(i18nApply);
		}
	}).observe(target, { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: I18N_ATTRS });
}

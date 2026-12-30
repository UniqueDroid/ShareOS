// ShareOS: the texts of the box.
//
// What the box says – a message (shareos-notify) or an error of a tool – is a
// kind with values, never a sentence written in a tool:
//
//     vol-full  name=data used=91
//     disk-held disk=sda by=md0
//
// The sentence is made here, when it is shown or sent, in the language of the
// box (UCI shareos.ui.lang) and in English when the language has no text for
// the kind. The texts are in texts.json next to this file, built from
// tools/i18n/catalog.json ("notify", "errors") and po/<code>.po:
//
//     { "en": { "vol-full": [ title, text ], "disk-held": [ sentence ] }, "de": { … } }
//
// In a text {name} is a value, set in as it is. {@name} is a value that is a
// text of its own: a kind, with its values behind it when it has some – the
// line a tool writes for an error, kind and values apart by tabs:
//
//     disk-held<TAB>disk=sda<TAB>by=md0
//
// A value of {@name} that is no known kind is shown as it is (what mdadm or
// rclone said). A tool written in ucode keeps and prints an error as
//
//     failure('disk-held', { disk, by })
//       -> { error: <the sentence>, error_kind: 'disk-held', error_args: { disk: 'sda', by: 'md0' } }
//
// – what the rpcd plugin hands the page as it is; such an error can itself be
// the value of {@name}. Used by shareos-notify, shareos-text, the tools and
// the rpcd plugin:
//
//     import { … } from '../share/shareos/texts.uc';     (a tool in /usr/sbin)
//
// SHAREOS_ROOT: fake root for tests; SHAREOS_TEXTS: another file of texts;
// SHAREOS_LANG: the language instead of the one of the box (en for the log).
'use strict';

import { readfile } from 'fs';
import { cursor } from 'uci';

const ROOT = getenv('SHAREOS_ROOT') ?? '';
const FILE = getenv('SHAREOS_TEXTS') ?? (sourcepath(0, true) + '/texts.json');
// A kind by its shape: a word of small letters and dashes; a value: name=…
const KIND_RE = /^[a-z][a-z0-9-]{1,40}$/, ARG_RE = /^([a-z_]{1,16})=(.*)$/s;

let TEXTS = null;
function all() {
	if (!TEXTS) {
		try { TEXTS = json(readfile(FILE) ?? 'null'); } catch (e) { TEXTS = null; }
		if (type(TEXTS) != 'object') TEXTS = {};
	}
	return TEXTS;
}

// the language of the box (the one of the web interface)
function lang() {
	let l = getenv('SHAREOS_LANG');
	if (!l) {
		let c = ROOT ? cursor(ROOT + '/etc/config') : cursor();
		l = c.get('shareos', 'ui', 'lang');
	}
	return match(l ?? '', /^[a-z]{2,3}$/) ? l : 'en';
}

function known(kind) { return type(all().en?.[kind]) == 'array'; }
// the texts of a kind in a language: [ title, text ] of a message, [ sentence ] of an error
function template(kind, l) { return all()[l]?.[kind] ?? all().en?.[kind] ?? [ kind, '' ]; }

// Is this a kind with its values – [ kind, 'name=value', … ]? Also when there
// is no text for it here (the texts cannot be read, a tool is newer than they
// are): it is kept as a kind and gets its text as soon as there is one.
function is_kind(words) {
	if (known(words[0])) return true;
	if (!match(words[0] ?? '', KIND_RE)) return false;
	for (let a in slice(words, 1)) if (!match(a, ARG_RE)) return false;
	return true;
}

// [ kind, 'name=value', … ] -> { msg, args }; null when a value has no name
function from_words(words) {
	let args = {};
	for (let a in slice(words, 1)) {
		let m = match(a, ARG_RE);
		if (!m) return null;
		// a tab stays: a value can be the line of an error, with its own values
		args[m[1]] = substr(replace(m[2], /\n+/g, ' '), 0, 1000);
	}
	return { msg: words[0], args };
}

// The line of a tool – "kind<TAB>name=value<TAB>…" – as { msg, args }; null
// when it is something else (a sentence, the answer of another program) or a
// kind there is no text for. "@kind" is the way 0.4.0-beta.7 marked a
// reference in a value; it is read as "kind".
function parse(line) {
	let words = split(replace(trim('' + (line ?? '')), /^@/, ''), '\t');
	if (!known(words[0])) return null;
	return from_words(words);
}

function fill(tpl, args, l) {
	let s = replace(tpl ?? '', /\{(@?)([a-z_]+)\}/g, (m, ref, k) => {
		let v = args?.[k];
		if (type(v) == 'array') {
			// a list of texts: "a; b. " – the sentence of the message follows it
			let parts = map(filter(v, (x) => type(x) == 'object'), (x) => fill(template(x.msg, l)[0], x.args, l));
			return length(parts) ? join('; ', parts) + '. ' : '';
		}
		// an error of a ucode tool (failure()): its sentence, in this language
		if (type(v) == 'object')
			return v.error_kind && known(v.error_kind) ? fill(template(v.error_kind, l)[0], v.error_args, l) : '' + (v.error ?? '');
		v = '' + (v ?? '');
		let p = ref ? parse(v) : null;
		return p ? fill(template(p.msg, l)[0], p.args, l) : replace(v, /\t+/g, ' ');
	});
	// a value at the end that is empty leaves no space behind ("… failed. {detail}")
	return replace(s, /[ \t]+$/, '');
}

// no text for a kind: its name and its values, so that what is shown says something
function plain(m) {
	let vals = [];
	for (let k in sort(keys(m.args ?? {}))) {
		let v = m.args[k];
		if (type(v) != 'array') push(vals, k + '=' + (type(v) == 'object' ? (v.error ?? '') : v));
	}
	return { title: m.msg, text: join(' ', vals) };
}

// the sentence of { msg, args } – the first text of its kind
function sentence(m, l) {
	if (known(m.msg)) return fill(template(m.msg, l)[0], m.args, l);
	let p = plain(m);
	return p.title + (length(p.text) ? ' ' + p.text : '');
}

// What a tool wrote as its error, for whoever shows it: the sentence in the
// language of the box with the kind and the values ({ text, kind, args }), or
// the text as it is ({ text }) when it is no kind.
function error_of(line, l) {
	let p = parse(line);
	if (!p) return { text: replace(trim('' + (line ?? '')), /\t+/g, ' ') };
	return { text: sentence(p, l ?? lang()), kind: p.msg, args: p.args };
}

// An error as a ucode tool reports it: what it prints as JSON and keeps in its
// files. A value is a text, a number, such an error (shown with {@name}) or
// what another program said.
function failure(kind, args, l) {
	return { error: sentence({ msg: kind, args: args ?? {} }, l ?? lang()), error_kind: kind, error_args: args ?? {} };
}

// The line of such an error – kind and values apart by tabs, the values by
// name – for shareos-notify (error=…) and whatever takes the line of a shell
// tool. An error inside it goes as its sentence: a line has one level.
function line_of(e) {
	if (type(e) != 'object' || !e.error_kind) return replace('' + (e?.error ?? e ?? ''), /[\t\n]+/g, ' ');
	let words = [ e.error_kind ];
	for (let k in sort(keys(e.error_args ?? {}))) {
		let v = e.error_args[k];
		push(words, k + '=' + replace('' + (type(v) == 'object' ? (v.error ?? '') : (v ?? '')), /[\t\n]+/g, ' '));
	}
	return join('\t', words);
}

// What was kept in a file ({ state: 'error', error, error_kind, error_args })
// for whoever reads it now: the sentence in the language of today. Anything
// without a kind stays as it is.
function shown(o, l) {
	if (type(o) != 'object' || !o.error_kind || !known(o.error_kind)) return o;
	return { ...o, error: sentence({ msg: o.error_kind, args: o.error_args ?? {} }, l ?? lang()) };
}

export { lang, known, template, is_kind, from_words, parse, fill, plain, sentence, error_of, failure, line_of, shown };

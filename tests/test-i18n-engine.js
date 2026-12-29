#!/usr/bin/env node
// The translation of the web interface (src/shareos-core/www/i18n.js) with the
// German texts, without a browser: what it must translate and what it must
// leave alone.
//
//   node tests/test-i18n-engine.js        exit 1 when a check fails
'use strict';
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const WWW = path.join(__dirname, '..', 'src/shareos-core/www');
// the language files are built from po/, not kept in the repository
require('child_process').execFileSync(path.join(__dirname, '..', 'src/shareos-core/build-parts.sh'), { stdio: 'inherit' });
let pass = 0, fail = 0;
function check(name, got, want) {
	const ok = got === want;
	console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (ok ? '' : `\n        got:  ${got}\n        want: ${want}`));
	ok ? pass++ : fail++;
}

// i18n.js is a classic script of the page: run it with the few names of a
// browser it touches while loading, then hand it the language file
const page = { console, WeakMap, document: {}, NodeFilter: {}, MutationObserver: function () {}, fetch: async (f) => ({ ok: true, json: async () => JSON.parse(fs.readFileSync(path.join(WWW, f), 'utf8')) }) };
vm.createContext(page);
vm.runInContext(fs.readFileSync(path.join(WWW, 'i18n.js'), 'utf8') + '\nthis.load = i18nLoad; this.text = i18nText; this.keep = typeof i18nKeep === "function" ? i18nKeep : (x) => x;', page);

(async () => {
	if (!await page.load('de')) { console.log('FAIL  i18n/de.json loads'); process.exit(1); }
	const t = page.text;

	// whole texts, texts with values, words left over
	check('a whole text', t('Log out'), 'Abmelden');
	check('a text with a value that is a text of its own', t('Download: the signature does not match this file'), 'Herunterladen: die Signatur passt nicht zu dieser Datei');
	check('a state behind a name', t('crond · stopped'), 'crond · gestoppt');
	check('a state behind a prefix', t('Storage: stopped'), 'Speicher: gestoppt');

	// A name in quotation marks is a name: of a file, a share, a vault. It is
	// shown as it is, also when its words are words of the interface.
	check('a quoted name with a word of the interface', t('Delete “running shoes”?'), '„running shoes“ löschen?');
	check('a quoted name made of words of the interface', t('Delete “Backup and Recovery”?'), '„Backup and Recovery“ löschen?');
	check('a quoted name that is a whole text of the interface', t('Vault “Check” locked.'), 'Tresor „Check“ gesperrt.');
	check('a quoted name in a message of the box', t('Share “Films and music” saved.'), 'Freigabe „Films and music“ gespeichert.');

	// A sentence the box made in its own language – the error of a tool – is
	// set in as it is: it is not English, and what looks like a word of the
	// interface in it ("Check", "and", "running") is not one.
	const k = page.keep;
	check('a sentence of the box behind a prefix: the prefix is translated, the sentence is not', t('Storage: ' + k('sda wird noch von md0 benutzt – Check and Recovery running')), 'Speicher: sda wird noch von md0 benutzt – Check and Recovery running');
	check('a sentence of the box alone', t(k('Free space and Check')), 'Free space and Check');
	check('a sentence of the box that is a whole text of the interface', t(k('Log out')), 'Log out');
	check('nothing of the mark is left in the text', /[\u2063\u0002]/.test(t('Storage: ' + k('stopped'))), false);
	check('… the sentence itself is not translated either', t('Storage: ' + k('stopped')), 'Speicher: stopped');

	// one page, one name: the tab (HEALTH) and the entry in the menu of the desktop view (Health)
	check('Storage → Health has the same German name in every view', t('Health').toUpperCase(), t('HEALTH'));

	console.log(`\n${pass} passed, ${fail} failed`);
	process.exit(fail ? 1 : 0);
})();

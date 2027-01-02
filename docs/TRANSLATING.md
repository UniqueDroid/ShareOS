# Translating ShareOS

*Kurz auf Deutsch: Die Übersetzungen sind gettext-Dateien – `po/<code>.po` je
Sprache, `po/shareos.pot` als Vorlage mit den englischen Texten. Eine `.po`
lässt sich mit jedem Editor, mit Poedit oder über Weblate bearbeiten. Was die
Box lädt, wird daraus gebaut und liegt nicht im Repository. Neun Sprachen hat
eine Maschine übersetzt: Ihre Texte tragen das Kennzeichen `fuzzy`, bis ein
Muttersprachler sie gelesen hat. Details unten.*

ShareOS is written in English, the source language. Every other language –
German included – is a translation. No code changes are needed to add or
correct one.

## How it fits together

| File | What it is |
|---|---|
| `po/shareos.pot` | The template: every English text of the interface and of the messages of the box. Written by `build-lang.py`, never edited |
| `po/<code>.po` | The translation of one language – a standard gettext file (`msgid` the English text, `msgstr` the translation) |
| `po/languages.json` | The languages offered under System → Appearance → Language: code, name, `"dir": "rtl"` where the language is written right to left |
| `tools/i18n/catalog.json` | Where the English texts are kept until the pages name them in the code: `exact` (whole texts), `folders` (names of folders the box creates), `notify` (messages of the box), and `patterns`/`words` for the recognition in the browser (see below) |

What the box loads is **built** from these and is not in the repository:
`src/shareos-core/www/i18n/<code>.json` and `languages.json` (the browser),
`src/shareos-core/usr/share/shareos/texts.json` (the messages of the box).
So a change of a translation is a change of one `.po` – whoever makes it.

```sh
python3 tools/i18n/build-lang.py --build     # only build, from the files as they are
python3 tools/i18n/build-lang.py --all       # after a change of the catalog
```

`--build` runs by itself: in the package build, in `build-parts.sh` and so
before every test, and it does nothing when nothing changed. `--all` also
writes the template from the catalog and brings every `po/<code>.po` in line
with it (new texts are added untranslated, texts that are gone are removed,
translations and translators' comments are kept). An untranslated text
(`msgstr ""`) stays English, which never breaks the page.

## Read by a native speaker – or not yet

English and German are written and read by people. The other nine languages
– Chinese, Hindi, Spanish, French, Arabic, Bengali, Portuguese, Russian,
Greek – were translated by an AI (Claude) from the English texts. Every one
of their translations carries the gettext flag `fuzzy`:

```
#, fuzzy
msgid "Log out"
msgstr "Se déconnecter"
```

- It means: *no native speaker has read this yet.* The box shows the text all
  the same (`build-lang.py` builds fuzzy texts like any other – other gettext
  tools leave them out).
- When you, as a native speaker, have read a text and it is right or you have
  corrected it, remove the line `#, fuzzy`. In Weblate that is what saving a
  text does (it leaves the state *needs editing*).
- A language that still has such texts is shown with a `*` in the list of
  languages (System → Appearance, first-time setup), with a note below. When
  its last `fuzzy` is gone, so is the mark – nothing else has to be changed.
- A translation made by a machine later (a new text, translated by an AI in a
  pull request) gets `#, fuzzy` again, in every language but German.

## Correct or complete a translation

**With Weblate** (once the project is set up there, see below): open the
language, read, correct, save. Weblate sends the changes to the repository.

**With an editor:** open `po/<code>.po` – in a text editor, in
[Poedit](https://poedit.net) or any other gettext tool –, change the `msgstr`,
remove `#, fuzzy` from what you have read, and send a pull request with the
`.po`. Nothing has to be built for the pull request; CI builds and checks.

- Keep values as they are: `{name}`, `{used}` in the messages of the box.
- `msgctxt` says what a text is when the English alone does not:
  `folder:shared` is the name of a folder the box creates (no `/`, not
  starting with a dot), `message:vol-full:title` the title of a message.
- A line starting with `#.` is a note for translators; your own notes go in
  lines starting with `# ` and are kept.
- Name pages and buttons as the interface of your language does (*Storage →
  Health* is *Speicher → Zustand* in German).
- Do not wrap long lines: the files are kept in the form
  `msgcat --no-wrap` writes. Most editors keep the form of a file they open;
  `python3 tests/test-i18n-po.py` tells you when a file is not in it.

You can try a translation without building the firmware:
```sh
python3 tests/mock-ubus.py        # http://127.0.0.1:8200/  (root / shareos)
```
To test directly on a box, build (`build-lang.py --build`), copy
`src/shareos-core/www/i18n/<code>.json` to `/www/i18n/` and add the language
to `/www/i18n/languages.json` there. Both files live in the overlay, so they
survive a reboot.

## Read a translation on the website

No account on a translation platform, no Git: the page
[**Translate**](https://uniquedroid.github.io/ShareOS/translate.html) of the
website shows a language text by text – the English text and its translation.
A native speaker presses *Correct as it is* or writes the text the way it
should be, for as many texts as they like; the work is kept in their browser.
*Send as a GitHub issue* opens an issue with what they read (a long review is
pasted from the clipboard; without a GitHub account there is *Download as a
file*).

What arrives is a block of lines. A text is named by the first 12 hex digits
of the SHA-1 of its context and English text, followed by the first 8 of the
SHA-1 of the translation that was read:

```
ShareOS translation review v1
lang: ru
reviewer: Olga
ok 3f2a9c81d07b 5e1c44a0
fix 9a0c1d2e3f4b 77aa01bc "the corrected translation"
```

**What happens to the issue** (workflow `translation-review`):

1. A comment says what the review would change – so many confirmed, so many
   corrected, and the lines that cannot be taken with the reason. Nothing is
   changed yet.
2. A maintainer reads the issue and sets the label **`apply-review`**. That is
   the go-ahead: the review is taken into `po/<code>.po` on the branch
   `review/issue-<n>`, the checks of the translations run, and a pull request
   is opened that closes the issue. The label is taken off again; set it once
   more to make the pull request anew from the current `main` (after another
   review of the same language was merged, say) – that starts over: commits
   pushed onto the branch by hand are lost.
3. The maintainer looks at the corrected texts under *Files changed* and
   merges. Then the texts count as read.

Only someone who may write to the repository starts step 2; the label of
anyone else gets a comment and nothing more. When the checks fail, no pull
request is opened and the issue says what failed. The other workflows do not
run on a pull request opened by an action – they run on `main` after the merge.
For the pull request the repository needs *Settings → Actions → General →
Allow GitHub Actions to create and approve pull requests*.

By hand, for a review that came as a file or when the action is not at hand:

```sh
tools/i18n/apply-review.py --check --issue 123   # what would happen
tools/i18n/apply-review.py --issue 123           # or: apply-review.py review.txt
python3 tools/i18n/build-lang.py --all
```

A confirmed text loses its `fuzzy`, a corrected one gets the new translation
and loses it too; who read it is noted at the text (`# read by @name, issue
#123, 2026-12-30`). Nothing is taken over blindly: a text whose translation
changed since it was read is skipped and reported, and so is a correction that
does not keep the `{values}` of the English text or brings `<`, `>`, a line
break or a control character the English text does not have. This is the one
case in which a `fuzzy` is removed for a language none of the maintainers
reads – by the tool, on the word of a native speaker, never by hand.

The text of an issue is written by anyone, so it is never part of a command:
the workflow hands over the number of the issue, `apply-review.py` fetches the
text itself and reads it line by line, and what is said back is a block of
text (`tools/i18n/review-action.sh`, `tests/test-review-action.sh`).

The page shows what is in the `.po` files: the whole texts, the names of the
folders, the messages of the box and the errors of its tools. The patterns and
words of the recognition are not in them yet (see below).

## Weblate

[Weblate](https://weblate.org) lets native speakers read and correct the
texts in the browser. It works on the `.po` files of this repository and
commits what was changed. Hosted Weblate is free for public libre projects on
request. Settings that matter when the component is created (maintainer;
the names are those of Weblate 5 – look again when you set it up):

| Setting | Value |
|---|---|
| File format | gettext PO file |
| File mask | `po/*.po` |
| Template for new translations | `po/shareos.pot` |
| Translation license | GPL-2.0-or-later |
| Adding a new translation | *Contact maintainers* – a language also needs its line in `po/languages.json` |
| Add-on *Customize gettext output* | *Only wrap lines at newlines* – the form the files are kept in |
| Add-on *Update PO files to match POT (msgmerge)* | **off** – `build-lang.py --all` does that |
| Component setting *Set "Language-Team" header* | either way – the name of a language comes from `po/languages.json` |
| Push | pull requests to `main`; CI builds and checks them |

Weblate adds the header fields `PO-Revision-Date`, `Last-Translator` and
`X-Generator`; they are kept. Texts with the flag `fuzzy` appear as *needs
editing*, so the share of a language that has been read is on its page.
Before `build-lang.py --all` changes the `.po` files in the repository (a new
text), let Weblate commit what it holds – otherwise the two changes have to
be merged.

Not in Weblate yet: the patterns and words of the recognition in the browser
(next section but one). They come when the pages name their texts in the
code.

## A new language, through the website

A language ShareOS does not have yet starts on the same page: *Add a
language …* at the end of its list of languages asks for the name of the
language as its speakers write it, its ISO 639 code and whether it is written
from right to left. Then the page shows the English texts one by one; the
translator writes each and presses *Save my translation*. The work is kept in
the browser, so it can be done in many sittings, and it can be sent as often
as they like: an issue of GitHub takes 65,536 characters, so a long work goes
in parts – *Send as a GitHub issue* sends the first texts that fit and says
how many wait for the next issue. *Download as a file* writes all of it.

The block of such an issue names the language (`name: Nederlands`, and
`dir: rtl`), and its lines are corrections of an empty translation.
`apply-review.py` – by hand or through the label `apply-review`, as above –
keeps them in **`po/draft/<code>.po`**, a *language in the making*: made from
`po/shareos.pot`, brought up to the template with every part that arrives,
with the name in its header (`Language-Team`). What a person translated is
not `fuzzy`, and who did it is noted at the text.

A language in the making is not a language of the box: `po/languages.json`
does not list it, nothing builds it, no check reads it. The website does – it
offers it as *… – in the making*, with what is translated so far, for whoever
continues. Parts of one new language are merged one after the other: two open
pull requests that both start the file do not merge.

When it is complete enough to ship, a maintainer makes it a language of the
box: move `po/draft/<code>.po` to `po/<code>.po`, add the `Plural-Forms` of
the language to its header, add it to `po/languages.json`, translate what is
left by machine and mark that `fuzzy`, write its patterns and words into
`tools/i18n/<code>.tsv` (they are not on the page), and go on with step 4
below.

## Add a language

1. `cp po/shareos.pot po/<code>.po` with an ISO 639-1 code (`nl.po`). In its
   header add `"Language: nl\n"`, `"Language-Team: Nederlands\n"` and the
   `Plural-Forms` of the language.
2. Add the language to `po/languages.json` – this name is the one in the list
   of languages:
   ```json
   { "code": "nl", "name": "Nederlands" }
   ```
3. Translate. A translation made by a machine gets `#, fuzzy` (see above).
4. `python3 tools/i18n/build-lang.py --all`, then choose the language under
   **System → Appearance → Language**. The setting applies to the whole box,
   including the login page, the messages, e-mail and push.

## New texts in the interface

Every visible text in `app.js` (its parts are in `src/shareos-core/parts/web`),
`desktop.js` and `sidebar.js` is English. A new text needs an entry in
`tools/i18n/catalog.json` – a whole text at the end of `exact`, a text with a
value at the end of `patterns`. Then `build-lang.py --all`: a whole text
appears in every `po/<code>.po` with an empty `msgstr`, to be translated
there (German at least – `tests/check-i18n-coverage.js` asks for it).

## The recognition in the browser, and why part of it is not in the .po files

Today the page is drawn in English and translated afterwards: `i18n.js`
looks every text up as a whole (`exact`), then tries the `patterns` –
regular expressions on the English text for texts with values, `$1`, `$2` …
insert the captured parts – and at last replaces single `words` in what is
left. Patterns are sorted so that the most specific one comes first. A value
in quotation marks in a pattern (`Share “(.+)” saved.`) is a name and is set
in as it is.

Patterns and words exist only for this recognition. They are being replaced:
the pages will name their texts in the code and insert values themselves
(as the messages of the box already do), and each such text then becomes an
ordinary entry of the `.po` files with named values. Until a page is
converted, the translations of its patterns and words are the lines `P<n>` and
`W<n>` of `tools/i18n/<code>.tsv`: a number as printed by
`build-lang.py --list`, a tab, the translation with the same `$1` … as the
English. They are not offered for translation in the `.po` files, so that
nobody translates what is about to go.

A value inside a pattern (`$1` in `Download: $1`) is translated too when it is
a text of its own – several words that are in `exact` or match a pattern.
Error messages of the rpc plugin (`error: '…'` in `src/shareos-core/parts/rpc`)
are shown as they come, so each needs an entry of its own: a whole message in
`exact`, a message with a value (`'not found: ' + name`) as a pattern.

**Names are not texts.** A name the box holds (a file, a share, an account)
must not be translated: mark its element with `data-i18n-skip` or use
`nm(name)`; in messages put it in quotation marks.

## Checks (also in CI)

- `python3 tests/check-i18n.py` – template and `.po` files match the catalog,
  every language is built from them, values are kept, regular expressions are
  valid, no pattern is hidden by an earlier one, the messages of the box and
  the errors of its tools are complete in every language, no text of a
  language in a tool, a tool reports only errors of the catalog and with the
  values of their sentence;
- `tests/test-texts.sh` – the texts of the box: the sentence of a kind in the
  language of the box, a message that carries an error, the errors of
  `shareos-storage` and `shareos-usb` from the tool to the plugin;
- `tests/test-cloud-errors.sh` – `shareos-cloud` reports its errors as kinds
  with their values (the ones that need no rclone; the others run in the
  emulator, `tests/test-cloud-paperless.sh`);
- `python3 tests/test-i18n-po.py` – the `.po` files are well-formed gettext
  (also checked with `msgfmt -c` where gettext is installed; CI installs it
  and runs the test with `--msgfmt`, which fails without it);
- `python3 tests/test-i18n-build.py` – the build: fuzzy texts are built, a
  language with fuzzy texts is marked, a correction reaches the built file,
  nothing built is in the repository, the files are in the form
  `msgcat --no-wrap` writes;
- `node tests/check-i18n-coverage.js --list` – no German text in the sources,
  and every English text – the rpc plugin's error messages included – has a
  translation (pieces that only exist inside a longer text at runtime, and
  names that are the same in every language, are listed in
  `tests/i18n-pieces.json`);
- `node tests/test-i18n-engine.js` – the recognition itself;
- `python3 tests/test-review.py` – a review from the website is taken into a
  `.po` file, and the page names every text as the tool does (with node);
  `node tests/ui-translate.js` – the page itself in a browser.

## Messages of the box

What the box reports by itself – a degraded RAID, a full volume, a failed
cloud sync – is not translated in the browser: the same text also goes out by
e-mail and push, where there is no browser. A message is kept as its *kind* and
its values, and `shareos-notify` makes the text in the language of the box
when it is shown or sent.

```sh
shareos-notify send warn storage vol-full-data vol-full name=data used=91
```

- The kinds are the `notify` section of `tools/i18n/catalog.json`: `[kind,
  title, text]` in English, values as `{name}`. A text may be empty.
- In a `.po` a message is two entries with `msgctxt "message:<kind>:title"`
  and `"message:<kind>:text"`; the translation keeps the same `{values}`.
- `build-lang.py --all` writes `usr/share/shareos/texts.json`. A language
  without a text for a kind gets the English one.
- A kind is known by its shape: a word of small letters and dashes with
  nothing but `name=value` behind it. A kind the box has no text for (the file
  cannot be read, a tool is newer than the texts) is kept as a kind, shows its
  name and values until then, and gets its text as soon as there is one.
- A value that is a text of its own stands as `{@name}` in the text of the
  message – `{name}` is always set in as it is. Such a value is a kind
  (`reason=fsck-reason-errors`) or the line of an error with its own values
  (see *Errors of the tools*); when it is neither, it is shown as it is. The
  reasons of a SMART rating are a list of such texts.
- A new message: add its kind at the end of `notify`, build (it appears in
  every `.po`), translate, build again, and call `shareos-notify send … <kind> name=value …` in the
  tool. **No text of any language in a tool** – `tests/check-i18n.py` refuses
  German there, a kind no tool uses, a translation with other values and a
  language whose messages are still English.
- Messages of apps come as text (`shareos-app-notify`, the SDK) and are shown
  as the app wrote them.
- Not translated: what another program said that is part of a message (the
  error of rclone in *Cloud sync “x” failed*, of mkfs in a storage job).

## Errors of the tools

A tool of the box does not write a sentence when something goes wrong either.
It reports the *kind* of the error and its values, and the box makes the
sentence in its language – for the page, for a message that carries the error
(*Storage job failed*), and for a person at the terminal:

```sh
die disk-held "disk=$disk" "by=$h"        # a shell tool: usr/lib/shareos/err.sh
shareos-text say disk-held disk=sda by=md0
```

```js
import { failure } from '../share/shareos/texts.uc';      // a tool written in ucode
out(failure('snapshot-idle', { job }));
// { "error": "The snapshot “photos” is not running.", "error_kind": "snapshot-idle", "error_args": { "job": "photos" } }
```

- The kinds are the `errors` section of `tools/i18n/catalog.json`: `[kind,
  sentence]` in English, values as `{name}`. In a `.po` an error is one entry
  with `msgctxt "error:<kind>"`. Messages and errors share their names – a
  name is used once – and the file of the box, `usr/share/shareos/texts.json`.
- What a tool hands on is one line, kind and values apart by tabs
  (`disk-held<TAB>disk=sda<TAB>by=md0`): to the rpcd plugin (`error: <line>`
  on the error output), into a job file (`error=<line>`) and to
  `shareos-notify` (`error=<line>`, shown where the message says `{@error}`).
  The log gets the same with spaces.
- The plugin answers `{ error: "<sentence in the language of the box>",
  error_kind, error_args }`. The page shows the sentence as it is
  (`boxText()`) and tells errors apart by `error_kind`, never by the sentence.
- A tool written in ucode prints its answer as JSON, so it prints the error
  the way the plugin answers: `failure('<kind>', { name: value })` gives
  `{ error, error_kind, error_args }` with the sentence in the language of the
  box, and the plugin hands it on as it is. A value can be such an error
  itself (`{@error}` in the sentence). What a tool keeps in a file – the state
  of a snapshot job, of the last DynDNS update – keeps kind and values, and
  `shown()` says it in the language the box has when it is read;
  `line_of()` is the line for `shareos-notify` (`error=<line>`).
- The rules are in one place, `usr/share/shareos/texts.uc`, used by
  `shareos-notify`, `shareos-text`, the tools written in ucode and the plugin.
- A new error: add its kind at the end of `errors`, build, translate (German;
  the other languages with `#, fuzzy`), build again, and call `die` or `fail`
  with it (ucode: `failure`). `tests/check-i18n.py` refuses a kind that is not
  in the catalog, a call that gives other values than the sentence sets in –
  in a shell tool, a ucode tool and `kind_error()` of the plugin – and an
  error no tool reports.
- What another program said is no kind: it goes along as a value, as it is
  (`die cloud-test-failed "detail=$(… | last_line)"` – *The connection does
  not work. 401 Unauthorized*). A value never names a secret: an option of a
  cloud connection that is not valid is reported without its text.
- Converted so far: `shareos-storage`, `shareos-usb`, `shareos-cloud` (its
  kinds start with `cloud-`), `shareos-snapshot`, `shareos-ddns`,
  `shareos-power`, `shareos-smart`, what `shareos-notify` says when a
  message cannot be sent, `shareos-apps` and `shareos-update` (its kinds
  start with `update-`; the error kept in its state is said anew in the
  language the box has when it is asked), and of the shell tools `shareos-users`,
  `shareos-shares`, `shareos-ftp`, `shareos-paperless` (the connection test),
  `shareos-terminal`, `shareos-altf`, `shareos-ca`, `shareos-cert`,
  `shareos-flash-bin`, `shareos-migrate` (the line of an error is in
  `error` and `problem` of its JSON and in its state) and `shareos-acme` (it keeps the line of its last error in
  `/tmp/shareos-acme.error`, and the plugin says it in the language of the
  box). A wrong call of a tool (`usage: …`,
  an unknown option) stays an English line: only a person at the terminal
  sees it. The tools of the VPN – `shareos-wireguard`, `shareos-vpn`,
  `shareos-tailscale` – are converted, too; their English sentences are word
  for word the ones they were, because the app NetTunnel recognizes them to
  say them in German (an app is updated apart from the firmware). Of the
  system apps `shareos-dnsfilter`, `shareos-zabbix`, `shareos-mqtt`,
  `shareos-sensors` and `shareos-camera` are converted. (A sentence never ends
  in a colon: when a program gives no reason, the tool reports another kind –
  `cam-not-started` with `{detail}`, `cam-not-started-silent` without.) The other tools still write English sentences, which
  the browser translates where it knows them.
- What a check of an app package finds (`app.json` is not valid JSON,
  `service.delay is 0 … 60 seconds`) is for whoever built the package: it
  stays English, with the names of `app.json` in it, and is the value
  `detail` of the kind `app-package-invalid` (*This is not a valid ShareOS
  app: …*). What the owner of a box can act on – built for another box,
  needs a newer ShareOS, not in the store – is a kind of its own.
- A test that checks an error compares `error_kind` (or the line of a shell
  tool), never the sentence: the sentence is in the language the box has at
  that moment, and it may be reworded.

## Languages shipped

English (source), German, Chinese (simplified), Hindi, Spanish, French,
Arabic (right to left), Bengali, Portuguese (Brazil) and Russian – the most
spoken languages. The translations other than German were made by an AI
(Claude) from the English texts; corrections by native speakers are very
welcome.

How the interface marks the nine and how the mark goes: *Read by a native
speaker – or not yet*, above.

## Right-to-left languages

A language with `"dir": "rtl"` in `languages.json` and its code in `RTL` in
`app.js` (ar, he, fa, ur) switches the page to right-to-left.

## Numbers and dates

They follow the language automatically (`LOCALES` in `app.js`). For a
language that is not listed there, the language code itself is used as the
locale, which works for most languages.

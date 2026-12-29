# Translating ShareOS

*Kurz auf Deutsch: Die Übersetzungen sind gettext-Dateien – `po/<code>.po` je
Sprache, `po/shareos.pot` als Vorlage mit den englischen Texten. Eine `.po`
lässt sich mit jedem Editor, mit Poedit oder über Weblate bearbeiten; danach
`python3 tools/i18n/build-lang.py --all`. Details unten.*

ShareOS is written in English, the source language. Every other language –
German included – is a translation. No code changes are needed to add or
correct one.

## How it fits together

| File | What it is |
|---|---|
| `po/shareos.pot` | The template: every English text of the interface and of the messages of the box. Written by `build-lang.py`, never edited |
| `po/<code>.po` | The translation of one language – a standard gettext file (`msgid` the English text, `msgstr` the translation) |
| `tools/i18n/catalog.json` | Where the English texts are kept until the pages name them in the code: `exact` (whole texts), `folders` (names of folders the box creates), `notify` (messages of the box), and `patterns`/`words` for the recognition in the browser (see below) |
| `src/shareos-core/www/i18n/<code>.json` | Built from them – this is what the browser loads |
| `src/shareos-core/usr/share/shareos/notify.json` | Built from them – the messages of the box in all languages |
| `src/shareos-core/www/i18n/languages.json` | The languages offered under System → Appearance → Language |

The `.json` files are generated: change a `.po` and build again, never edit a
`.json` by hand.

```sh
python3 tools/i18n/build-lang.py --all
```

writes the template from the catalog, brings every `po/<code>.po` in line
with it (new texts are added untranslated, texts that are gone are removed,
translations and translators' comments are kept) and builds the `.json`
files. An untranslated text (`msgstr ""`) stays English, which never breaks
the page.

## Correct or complete a translation

Open `po/<code>.po` – in a text editor, in [Poedit](https://poedit.net) or any
other gettext tool – change the `msgstr`, run `build-lang.py --all` and send a
pull request with the `.po` and the rebuilt `.json` files.

- Keep values as they are: `{name}`, `{used}` in the messages of the box.
- `msgctxt` says what a text is when the English alone does not:
  `folder:shared` is the name of a folder the box creates (no `/`, not
  starting with a dot), `message:vol-full:title` the title of a message.
- A line starting with `#.` is a note for translators; your own notes go in
  lines starting with `# ` and are kept.
- Name pages and buttons as the interface of your language does (*Storage →
  Health* is *Speicher → Zustand* in German).

You can try a translation without building the firmware:
```sh
python3 tests/mock-ubus.py        # http://127.0.0.1:8200/  (root / shareos)
```
To test directly on a box, copy the `.json` to `/www/i18n/` and add it to
`/www/i18n/languages.json` there. Both files live in the overlay, so they
survive a reboot.

## Add a language

1. `cp po/shareos.pot po/<code>.po` with an ISO 639-1 code (`nl.po`). In its
   header add `"Language: nl\n"`, `"Language-Team: Nederlands\n"` (the name
   shown in the list of languages) and the `Plural-Forms` of the language.
   If a machine translates it and no native speaker reads it, also add
   `"X-ShareOS-Translation: machine\n"` (see *Languages shipped*).
2. Translate, then `python3 tools/i18n/build-lang.py --all`.
3. Add the language to `i18n/languages.json`:
   ```json
   { "code": "nl", "name": "Nederlands" }
   ```
4. Choose it under **System → Appearance → Language**. The setting applies to
   the whole box, including the login page, the messages, e-mail and push.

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
  valid, no pattern is hidden by an earlier one, the messages of the box are
  complete in every language, no text of a language in a tool;
- `python3 tests/test-i18n-po.py` – the `.po` files are well-formed gettext
  (also checked with `msgfmt -c` where gettext is installed; CI installs it
  and runs the test with `--msgfmt`, which fails without it);
- `node tests/check-i18n-coverage.js --list` – no German text in the sources,
  and every English text – the rpc plugin's error messages included – has a
  translation (pieces that only exist inside a longer text at runtime, and
  names that are the same in every language, are listed in
  `tests/i18n-pieces.json`);
- `node tests/test-i18n-engine.js` – the recognition itself.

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
- `build-lang.py --all` writes `usr/share/shareos/notify.json`. A language
  without a text for a kind gets the English one.
- A kind is known by its shape: a word of small letters and dashes with
  nothing but `name=value` behind it. A kind the box has no text for (the file
  cannot be read, a tool is newer than the texts) is kept as a kind, shows its
  name and values until then, and gets its text as soon as there is one.
- A value that is a text of its own is given as `@kind`
  (`reason=@fsck-reason-errors`); the reasons of a SMART rating are a list of
  such texts.
- A new message: add its kind at the end of `notify`, build (it appears in
  every `.po`), translate, build again, and call `shareos-notify send … <kind> name=value …` in the
  tool. **No text of any language in a tool** – `tests/check-i18n.py` refuses
  German there, a kind no tool uses, a translation with other values and a
  language whose messages are still English.
- Messages of apps come as text (`shareos-app-notify`, the SDK) and are shown
  as the app wrote them.
- Not translated: what a program said that is part of a message (the error of
  rclone in *Cloud sync “x” failed*, of a snapshot or a storage job).

## Languages shipped

English (source), German, Chinese (simplified), Hindi, Spanish, French,
Arabic (right to left), Bengali, Portuguese (Brazil) and Russian – the most
spoken languages. The translations other than German were made by an AI
(Claude) from the English texts; corrections by native speakers are very
welcome.

**The interface says so.** Each of these eight files has the line
`"X-ShareOS-Translation: machine\n"` in its header. `build-lang.py --all`
writes `"machine": true` for it into `i18n/languages.json`, and the list of
the languages (System → Appearance, first-time setup) shows the language with
a `*` and a note below: *Translated by a machine and not yet read by a native
speaker.* When you have read a language through as a native speaker and
corrected it, remove that line (and the comment at the top of the file) in
your pull request and build – the mark goes. `tests/check-i18n.py` refuses a
list that says something else than the files; `node tests/ui-language.js`
checks the marks.

## Right-to-left languages

A language with `"dir": "rtl"` in `languages.json` and its code in `RTL` in
`app.js` (ar, he, fa, ur) switches the page to right-to-left.

## Numbers and dates

They follow the language automatically (`LOCALES` in `app.js`). For a
language that is not listed there, the language code itself is used as the
locale, which works for most languages.

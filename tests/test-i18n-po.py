#!/usr/bin/env python3
"""The translations are gettext files: po/shareos.pot (the English texts) and
po/<code>.po per language. tools/i18n/po.py reads and writes them without
anything that is not in Python itself. Checks that

  - what it writes it reads back the same, also with quotation marks,
    backslashes, line breaks, tabs and texts in other scripts,
  - it reads what other gettext tools write (wrapped lines, comments, flags,
    obsolete entries),
  - every file of the repository is one it would write itself (so a change
    made by hand or by Weblate shows up as a small diff, not as a rewrite),
    has the header of its language and no text twice,
  - msgfmt accepts every file, when gettext is installed.

  tests/test-i18n-po.py [--msgfmt]      --msgfmt: msgfmt must be there (CI) –
                                        without it the check fails instead of
                                        being left out
"""
import glob
import os
import shutil
import subprocess
import sys
import tempfile

TOP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(TOP, 'tools', 'i18n'))
passed = failed = 0


def check(name, ok, info=''):
    global passed, failed
    print(('PASS  ' if ok else 'FAIL  ') + name + ('' if ok or not info else '\n      ' + str(info)))
    if ok:
        passed += 1
    else:
        failed += 1


try:
    import po
except ImportError as e:
    check('tools/i18n/po.py is there', False, e)
    print(f'\n{passed} passed, {failed} failed')
    sys.exit(1)

# written and read back
tricky = [
    po.Entry(msgid='Log out', msgstr='Abmelden'),
    po.Entry(msgid='Share “{name}” saved.', msgstr='Freigabe „{name}“ gespeichert.'),
    po.Entry(msgid='say "hello" \\ and a tab\there', msgstr='sag "hallo" \\ und ein Tab\thier'),
    po.Entry(msgid='two\nlines', msgstr='zwei\nZeilen\n'),
    po.Entry(msgctxt='message:vol-full:title', msgid='Volume “{name}” {used} % full', msgstr='卷“{name}”已用 {used} %',
             comments=['Message of the box: title. Values: {name}, {used}']),
    po.Entry(msgid='not translated yet', msgstr=''),
    po.Entry(msgid='needs a look', msgstr='ungefähr', flags=['fuzzy']),
    po.Entry(msgid='مرحبا', msgstr='नमस्ते'),
]
with tempfile.TemporaryDirectory() as d:
    f = os.path.join(d, 'x.po')
    po.write(f, po.header('de', 'Deutsch'), tricky)
    head, back = po.read(f)
    check('what is written is read back the same', [vars(e) for e in back] == [vars(e) for e in tricky],
          [(vars(a), vars(b)) for a, b in zip(back, tricky) if vars(a) != vars(b)][:1])
    check('the header names language and character set', head.get('Language') == 'de' and 'charset=UTF-8' in head.get('Content-Type', ''), head)
    first = open(f, encoding='utf-8').read()
    po.write(f, head, back)
    check('written again: the same file', open(f, encoding='utf-8').read() == first)

    # as other tools write it: wrapped, with references, flags and an obsolete entry
    g = os.path.join(d, 'y.po')
    open(g, 'w', encoding='utf-8').write('''# Some header comment
msgid ""
msgstr ""
"Language: fr\\n"
"Content-Type: text/plain; charset=UTF-8\\n"

#. extracted comment
#: src/a.js:12 src/b.js:7
#, fuzzy, c-format
msgctxt "tab"
msgid ""
"a long text "
"over two lines"
msgstr ""
"un texte long "
"sur deux lignes"

msgid "plain"
msgstr "simple"

#~ msgid "gone"
#~ msgstr "parti"
''')
    head, es = po.read(g)
    check('reads wrapped texts, comments and flags of other tools',
          len(es) == 2 and es[0].msgid == 'a long text over two lines' and es[0].msgstr == 'un texte long sur deux lignes'
          and es[0].msgctxt == 'tab' and es[0].comments == ['extracted comment'] and 'fuzzy' in es[0].flags and es[1].msgstr == 'simple',
          [vars(e) for e in es])
    check('and their header', head.get('Language') == 'fr')

    # an empty English text is the header of the file – as an entry it makes the
    # file unreadable for gettext tools (the catalog had one until 0.4.0-beta.6)
    h = os.path.join(d, 'z.po')
    open(h, 'w', encoding='utf-8').write('msgid ""\nmsgstr ""\n"Language: de\\n"\n\nmsgid "a"\nmsgstr "b"\n\nmsgid ""\nmsgstr "gefunden"\n')
    try:
        po.read(h)
        refused = False
    except ValueError:
        refused = True
    check('an entry with an empty English text is refused', refused)
    try:
        po.write(h, po.header('de', 'Deutsch'), [po.Entry('', 'x')])
        refused = False
    except ValueError:
        refused = True
    check('and never written', refused)

# the files of the repository
files = sorted(glob.glob(os.path.join(TOP, 'po', '*.po')))
check('po/ has the languages', len(files) >= 9, files)
pot = os.path.join(TOP, 'po', 'shareos.pot')
check('po/shareos.pot is there', os.path.exists(pot))
for f in files + ([pot] if os.path.exists(pot) else []):
    name = os.path.basename(f)
    try:
        head, es = po.read(f)
    except Exception as e:  # noqa: BLE001
        check(f'{name} can be read', False, e)
        continue
    with tempfile.TemporaryDirectory() as d:
        out = os.path.join(d, name)
        po.write(out, head, es, comment=po.leading_comment(f))
        same = open(out, encoding='utf-8').read() == open(f, encoding='utf-8').read()
    check(f'{name}: written as tools/i18n/po.py writes it', same)
    keys = [(e.msgctxt, e.msgid) for e in es]
    check(f'{name}: no text twice', len(keys) == len(set(keys)), [k for k in keys if keys.count(k) > 1][:3])
    if name.endswith('.po'):
        check(f'{name}: header of its language', head.get('Language') == name[:-3] and 'charset=UTF-8' in head.get('Content-Type', ''), head)
    if shutil.which('msgfmt'):
        r = subprocess.run(['msgfmt', '-c', '-o', os.devnull, f], capture_output=True, text=True)
        check(f'{name}: msgfmt accepts it', r.returncode == 0, r.stderr.strip()[:300])
if not shutil.which('msgfmt'):
    if '--msgfmt' in sys.argv[1:]:
        check('msgfmt (gettext) is installed', False, 'the files were not checked with it')
    else:
        print('note  msgfmt (gettext) is not installed: the files were not checked with it')

print(f'\n{passed} passed, {failed} failed')
sys.exit(1 if failed else 0)

#!/usr/bin/env python3
"""Tests tools/i18n/apply-review.py: what a native speaker read on the website
(website/translate.html) is taken into po/<code>.po – a confirmed text loses
its "fuzzy", a corrected one gets the new translation – and nothing is taken
over blindly. Works on a copy of po/ru.po.

With node: the page (website/assets/translate.js) reads the same file, names
every text as the tool does and writes a review the tool takes.

    python3 tests/test-review.py
"""
import hashlib
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile

TOP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(TOP, 'tools', 'i18n'))
import po  # noqa: E402

TOOL = os.path.join(TOP, 'tools', 'i18n', 'apply-review.py')
spec = importlib.util.spec_from_file_location('apply_review', TOOL)
rev = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rev)

passed = failed = 0


def check(name, ok, info=''):
    global passed, failed
    print(('PASS  ' if ok else 'FAIL  ') + name + ('' if ok or not info else f'\n        {info}'))
    if ok:
        passed += 1
    else:
        failed += 1


T = tempfile.mkdtemp()
ENV = dict(os.environ, SHAREOS_PO=T)


def run(text, *args):
    f = os.path.join(T, 'review.txt')
    open(f, 'w', encoding='utf-8').write(text)
    r = subprocess.run([sys.executable, TOOL, *args, f], capture_output=True, text=True, env=ENV)
    return r.returncode, r.stdout + r.stderr


def entries():
    return {(e.msgctxt, e.msgid): e for e in po.read(os.path.join(T, 'ru.po'))[1] if e.msgid}


def line(what, e, new=None):
    s = f'{what} {rev.entry_id(e.msgctxt, e.msgid)} {rev.text_hash(e.msgstr)}'
    return s + (' ' + json.dumps(new, ensure_ascii=False) if new is not None else '')


KEYS = [(None, 'Log out'), ('message:vol-full:title', 'Volume “{name}” {used} % full'), ('error:not-usb', '{disk} is not a USB drive.'), (None, 'OVERVIEW'),
        (None, 'makes the box reachable as <name>.local')]


def unread_copy():
    """the copy of ru.po, with the texts of the test not read yet – whatever
    native speakers have confirmed in the file of the repository since"""
    head, es = po.read(os.path.join(TOP, 'po', 'ru.po'))
    for e in es:
        if e.key in KEYS and 'fuzzy' not in e.flags:
            e.flags.append('fuzzy')
    po.write(os.path.join(T, 'ru.po'), head, es, comment=po.leading_comment(os.path.join(TOP, 'po', 'ru.po')))


unread_copy()
E = entries()
a, b, c, d, g = (E[k] for k in KEYS)
check('the texts of the test are there and not read yet', all('fuzzy' in x.flags and x.msgstr for x in (a, b, c, d, g)))
check('a text is named by the SHA-1 of context and English text, 12 digits',
      rev.entry_id('message:vol-full:title', 'Volume “{name}” {used} % full') == hashlib.sha1('message:vol-full:title\x04Volume “{name}” {used} % full'.encode()).hexdigest()[:12]
      and rev.entry_id(None, 'Log out') == hashlib.sha1('\x04Log out'.encode()).hexdigest()[:12])
unread = sum(1 for x in E.values() if 'fuzzy' in x.flags)

# --- a review as an issue carries it: text around the block, a code fence ---
body = f"""Thanks for ShareOS!

```
ShareOS translation review v1
lang: ru
reviewer: Ivan
{line('ok', a)}
{line('fix', b, 'Диск «{name}» занят на {used} %')}
```

(sent from the website)
"""
rc, out = run(body, '--check')
check('--check says what would happen and changes nothing', rc == 0 and '1 confirmed, 1 corrected' in out and 'fuzzy' in entries()[(None, 'Log out')].flags, out)
rc, out = run(body)
E2 = entries()
check('a confirmed text loses its fuzzy, the translation stays', rc == 0 and 'fuzzy' not in E2[(None, 'Log out')].flags and E2[(None, 'Log out')].msgstr == a.msgstr, out)
check('a corrected text gets the new translation and loses its fuzzy', E2[(b.msgctxt, b.msgid)].msgstr == 'Диск «{name}» занят на {used} %' and 'fuzzy' not in E2[(b.msgctxt, b.msgid)].flags)
check('who read it is noted at the text', any(t.startswith('read by Ivan') for t in E2[(None, 'Log out')].tcomments), str(E2[(None, 'Log out')].tcomments))
check('the other texts are untouched', sum(1 for x in E2.values() if 'fuzzy' in x.flags) == unread - 2 and E2[(c.msgctxt, c.msgid)].msgstr == c.msgstr)
check('the tool says how many are left', f'{unread - 2} of {len(E2)} texts not read yet' in out, out)
src = open(os.path.join(T, 'ru.po'), encoding='utf-8').read()
h, es = po.read(os.path.join(T, 'ru.po'))
po.write(os.path.join(T, 'again.po'), h, es, comment=po.leading_comment(os.path.join(T, 'ru.po')))
check('the file is still in the form of the repository (written again, it is the same)', open(os.path.join(T, 'again.po'), encoding='utf-8').read() == src)
rc, out = run(body)
check('the same review again: nothing to do for the correction, the confirmation counts once more', rc == 0 and '1 confirmed, 0 corrected' in out, out)

# --- nothing is taken over blindly ---
rc, out = run(f"ShareOS translation review v1\nlang: ru\nok {rev.entry_id(c.msgctxt, c.msgid)} 00000000\n")
check('a text that changed since it was read is skipped and reported (exit 1)', rc == 1 and 'changed since it was read' in out and 'fuzzy' in entries()[(c.msgctxt, c.msgid)].flags, out)
rc, out = run(f"ShareOS translation review v1\nlang: ru\n{line('fix', c, 'Это не USB-накопитель.')}\n")
check('a correction that drops a value ({disk}) is refused', rc == 1 and 'does not keep the values' in out and entries()[(c.msgctxt, c.msgid)].msgstr == c.msgstr, out)
rc, out = run("ShareOS translation review v1\nlang: ru\nok 000000000000 00000000\n")
check('a line that names no text of the file is reported', rc == 1 and 'no such text' in out, out)
rc, out = run(f"ShareOS translation review v1\nlang: ru\n{line('ok', d)}\nrm -rf /\n")
check('a block with a line that is none of a review is refused as a whole (exit 2), nothing written', rc == 2 and 'not a line of a review' in out and 'fuzzy' in entries()[(None, 'OVERVIEW')].flags, out)
rc, out = run("Hello, the Russian translation is fine.\n")
check('a text without a review: exit 2', rc == 2 and 'no review found' in out, out)
rc, out = run(f"ShareOS translation review v1\nlang: xx\n{line('ok', d)}\n")
check('a language there is no file for: exit 2', rc == 2 and 'no po/xx.po' in out, out)
rc, out = run(f"ShareOS translation review v1\n{line('ok', d)}\n")
check('a review without a language: exit 2', rc == 2 and 'names no language' in out, out)
rc, out = run(f'ShareOS translation review v1\nlang: ru\nfix {rev.entry_id(d.msgctxt, d.msgid)} {rev.text_hash(d.msgstr)} "  "\n')
check('an empty correction: exit 2', rc == 2 and 'empty' in out, out)

# --- what could do harm where the text is shown or sent ---
rc, out = run(f"ShareOS translation review v1\nlang: ru\n{line('fix', d, 'ОБЗОР <img src=x>')}\n")
check('a correction with "<" or ">" the English text does not have is refused', rc == 1 and 'angle brackets' in out and entries()[(None, 'OVERVIEW')].msgstr == d.msgstr, out)
rc, out = run(f"ShareOS translation review v1\nlang: ru\n{line('fix', g, 'устройство доступно в сети как <name>.local')}\n")
check('… and taken where the English text has them (<name>.local)', rc == 0 and '0 confirmed, 1 corrected' in out, out)
rc, out = run(f"ShareOS translation review v1\nlang: ru\n{line('fix', d, 'ОБЗОР' + chr(10) + 'вторая строка')}\n")
check('a correction with a line break the English text does not have is refused', rc == 1 and 'line break' in out and entries()[(None, 'OVERVIEW')].msgstr == d.msgstr, out)
rc, out = run(f"ShareOS translation review v1\nlang: ru\n{line('fix', d, 'ОБЗОР' + chr(27) + '[31m')}\n")
check('… and one with a control character', rc == 1 and 'control character' in out, out)

# --- --report: what is said in a comment of the issue (the action) ---
unread_copy()
R = os.path.join(T, 'report.md')
rc, out = run(f"ShareOS translation review v1\nlang: ru\n{line('ok', a)}\nok 000000000000 00000000\n", '--check', '--report', R)
rep = open(R, encoding='utf-8').read() if os.path.exists(R) else ''
check('--report writes what the tool says as a block of text for a comment', rc == 1 and rep.count('```') == 2 and 'po/ru.po: 1 confirmed, 0 corrected' in rep and 'no such text' in rep, rep or out)
rc, out = run("ShareOS translation review v1\nlang: ru\nplease run ``` @everyone $(id) and | this\n", '--check', '--report', R)
rep = open(R, encoding='utf-8').read() if os.path.exists(R) else ''
check('a line that is none of a review cannot leave the block: no ` of it reaches the comment', rc == 2 and rep.count('`') == 6 and 'not a line of a review' in rep, rep or out)
many = ''.join(f'ok {i:012x} 00000000\n' for i in range(400))
rc, out = run("ShareOS translation review v1\nlang: ru\n" + many, '--check', '--report', R)
rep = open(R, encoding='utf-8').read() if os.path.exists(R) else ''
check('a long list is cut for the comment and says how many lines are left out', rc == 1 and len(rep.split(chr(10))) < 80 and 'more lines' in rep and out.count('no such text') == 400, rep[-300:] or out[-300:])
if os.path.exists(R):
    os.remove(R)

# --- the page: the same names, and a review the tool takes ---
node = shutil.which('node')
if not node:
    print('SKIP  the page of the website (node is not installed)')
    if '--node' in sys.argv:
        failed += 1
else:
    unread_copy()
    js = r"""
const R = require(process.argv[2]);
const fs = require('fs');
(async () => {
  const entries = R.parsePo(fs.readFileSync(process.argv[3], 'utf8'));
  await R.identify(entries);
  const by = (ctx, id) => entries.find((e) => (e.msgctxt || null) === ctx && e.msgid === id);
  const a = by(null, 'Log out'), b = by('error:not-usb', '{disk} is not a USB drive.');
  const review = R.buildReview('ru', 'Olga', { [a.id]: { ok: true, seen: a.seen }, [b.id]: { text: '{disk} — это не USB-накопитель.', seen: b.seen } });
  console.log(JSON.stringify({ n: entries.length, fuzzy: entries.filter((e) => e.fuzzy).length, ids: entries.map((e) => [e.id, e.seen]),
    multi: entries.filter((e) => e.msgid.includes('\n')).length, review, group: [a.group, b.group, by('message:vol-full:title', 'Volume “{name}” {used} % full').group],
    values: [R.valuesKept('{disk} is not a USB drive.', 'нет'), R.valuesKept('{disk} is not a USB drive.', '{disk} нет')] }));
})();
"""
    open(os.path.join(T, 'page.js'), 'w').write(js)
    r = subprocess.run([node, os.path.join(T, 'page.js'), os.path.join(TOP, 'website', 'assets', 'translate.js'), os.path.join(T, 'ru.po')], capture_output=True, text=True)
    try:
        j = json.loads(r.stdout)
    except ValueError:
        j = None
    check('the page reads the .po file', j is not None, (r.stdout + r.stderr)[:400])
    if j:
        E = entries()
        want = [[rev.entry_id(e.msgctxt, e.msgid), rev.text_hash(e.msgstr)] for e in po.read(os.path.join(T, 'ru.po'))[1] if e.msgid]
        check('… every text of it, with the same name and the same mark of what was read as the tool', j['n'] == len(want) and j['ids'] == want, f"{j['n']} texts, the tool has {len(want)}")
        check('… and knows which are not read yet', j['fuzzy'] == sum(1 for e in E.values() if 'fuzzy' in e.flags))
        check('… and what kind of text each is', j['group'] == ['interface', 'errors', 'messages'], str(j['group']))
        check('… and whether a correction keeps the values', j['values'] == [False, True])
        rc, out = run(j['review'])
        E2 = entries()
        check('the review the page writes is taken by the tool: one confirmed, one corrected',
              rc == 0 and '1 confirmed, 1 corrected' in out and E2[('error:not-usb', '{disk} is not a USB drive.')].msgstr == '{disk} — это не USB-накопитель.'
              and 'fuzzy' not in E2[(None, 'Log out')].flags and any('read by Olga' in t for t in E2[(None, 'Log out')].tcomments), out + j['review'])

# --- a language that is not there yet ----------------------------------------
# The page also takes a whole new language: the reader translates the English
# texts, the block names the language ("name:") and its lines are corrections
# of an empty translation. The tool keeps it in po/draft/<code>.po – a language
# in the making, which the firmware does not build – from the template.
shutil.copy(os.path.join(TOP, 'po', 'shareos.pot'), os.path.join(T, 'shareos.pot'))
TEMPLATE = [e for e in po.read(os.path.join(T, 'shareos.pot'))[1] if e.msgid]
EMPTY = rev.text_hash('')
DRAFT = os.path.join(T, 'draft', 'nl.po')


def new_line(key, text, what='fix'):
    return f'{what} {rev.entry_id(*key)} {EMPTY}' + (' ' + json.dumps(text, ensure_ascii=False) if text is not None else '')


def draft(code='nl'):
    head, es = po.read(os.path.join(T, 'draft', code + '.po'))
    return head, {(e.msgctxt, e.msgid): e for e in es if e.msgid}


NEW = f'{rev.HEAD}\nlang: nl\nname: Nederlands\nreviewer: Sanne\n'
rc, out = run(f'{rev.HEAD}\nlang: nl\n' + new_line((None, 'Log out'), 'Afmelden') + '\n')
check('a language without a file and without its name is not made up', rc == 2 and 'name:' in out and not os.path.exists(DRAFT), out)
rc, out = run(NEW + new_line((None, 'Log out'), 'Afmelden') + '\n', '--check')
check('--check of a new language writes nothing', rc == 0 and 'Nederlands' in out and not os.path.exists(DRAFT), out)
rc, out = run(NEW + new_line((None, 'Log out'), 'Afmelden') + '\n' + new_line(('message:vol-full:title', 'Volume “{name}” {used} % full'), 'Volume “{name}” voor {used} % vol') + '\n')
head, D = draft() if os.path.exists(DRAFT) else ({}, {})
check('a new language: kept as a language in the making, not among the languages of the box',
      rc == 0 and os.path.exists(DRAFT) and not os.path.exists(os.path.join(T, 'nl.po')) and 'new language' in out and '2 translated' in out, out)
check('… with its code and name in the header', head.get('Language') == 'nl' and head.get('Language-Team') == 'Nederlands', str(dict(head)))
check('… every text of the template in it, the two translated ones not fuzzy',
      len(D) == len(TEMPLATE) and D.get((None, 'Log out')) is not None and D[(None, 'Log out')].msgstr == 'Afmelden' and 'fuzzy' not in D[(None, 'Log out')].flags
      and sum(1 for e in D.values() if e.msgstr) == 2, f'{len(D)} of {len(TEMPLATE)}')
check('… and who translated them', any('Sanne' in t for t in D[(None, 'Log out')].tcomments), str(D[(None, 'Log out')].tcomments) if D else '')
rc, out = run(NEW + new_line((None, 'OVERVIEW'), 'OVERZICHT') + '\n')
head, D = draft()
check('the next part goes into the same file and keeps the first', rc == 0 and D[(None, 'OVERVIEW')].msgstr == 'OVERZICHT' and D[(None, 'Log out')].msgstr == 'Afmelden' and '1 translated' in out, out)
rc, out = run(NEW + new_line(('error:not-usb', '{disk} is not a USB drive.'), 'Dat is geen USB-schijf.') + '\n')
check('a translation that loses a value is not taken', rc == 1 and 'values' in out and not draft()[1][('error:not-usb', '{disk} is not a USB drive.')].msgstr, out)
rc, out = run(NEW + new_line((None, 'SHARES'), None, 'ok') + '\n')
check('nothing to confirm where nothing is translated', rc == 1 and 'no translation to confirm' in out, out)
rc, out = run(f'{rev.HEAD}\nlang: fy\nname: <b>Frysk</b>\n' + new_line((None, 'Log out'), 'Ofmelde') + '\n')
check('a name with angle brackets is refused', rc == 2 and not os.path.exists(os.path.join(T, 'draft', 'fy.po')), out)
rc, out = run(f'{rev.HEAD}\nlang: en\nname: English\n' + new_line((None, 'Log out'), 'Log off') + '\n')
check('English is the source, not a language to add', rc == 2 and not os.path.exists(os.path.join(T, 'draft', 'en.po')), out)
rc, out = run(f'{rev.HEAD}\nlang: fa\nname: فارسی\ndir: rtl\n' + new_line((None, 'Log out'), 'خروج') + '\n')
check('a language written from right to left says so in its header', rc == 0 and draft('fa')[0].get('X-ShareOS-Direction') == 'rtl', out)
unread_copy()
E = entries()
rc, out = run(f'{rev.HEAD}\nlang: ru\nname: Something else\n' + line('ok', E[(None, 'Log out')]) + '\n')
check('a name in the review of a language that exists changes nothing about it',
      rc == 0 and '1 confirmed' in out and not os.path.exists(os.path.join(T, 'draft', 'ru.po')) and po.read(os.path.join(T, 'ru.po'))[0].get('Language-Team') != 'Something else', out)
# the template moves on: the file of the language in the making follows at the next part
head, es = po.read(os.path.join(T, 'shareos.pot'))
es = [e for e in es if e.key != (None, 'SHARES')] + [po.Entry('A text that is new in the template')]
po.write(os.path.join(T, 'shareos.pot'), head, es, comment=po.leading_comment(os.path.join(TOP, 'po', 'shareos.pot')))
rc, out = run(NEW + f'fix {rev.entry_id(None, "A text that is new in the template")} {EMPTY} "Een nieuwe tekst"\n')
D = draft()[1]
check('the template changed: a new text is there, a removed one gone, the translations stay',
      rc == 0 and D.get((None, 'A text that is new in the template')) is not None and D[(None, 'A text that is new in the template')].msgstr == 'Een nieuwe tekst'
      and (None, 'SHARES') not in D and D[(None, 'Log out')].msgstr == 'Afmelden' and len(D) == len(TEMPLATE), out)

shutil.rmtree(T)
print(f'\n{passed} passed, {failed} failed')
sys.exit(1 if failed else 0)

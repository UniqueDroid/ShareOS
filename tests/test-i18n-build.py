#!/usr/bin/env python3
"""What the box loads is built from the translations: tools/i18n/build-lang.py
--build makes www/i18n/<code>.json, www/i18n/languages.json and
usr/share/shareos/texts.json from po/<code>.po, po/languages.json, the
catalog and the patterns. The built files are not in the repository – the
package build, the tests and build-parts.sh build them –, so a change of a
translation (by hand, or by Weblate, which only touches po/) is one changed
file. Checks that

  - --build writes the files of the box into the directory it is given and
    changes nothing in the sources,
  - a translation no native speaker has read yet (gettext: "fuzzy", Weblate:
    "needs editing") is built like any other – the eight languages a machine
    translated would be English otherwise –, and a language that has such
    texts is marked in languages.json ("machine"), which is what the list of
    languages in the interface shows,
  - a correction in a .po reaches the built file, and a text confirmed there
    (fuzzy gone) takes the mark off once the last one is confirmed,
  - a second build without a change writes nothing,
  - the names of the languages come from po/languages.json, not from a header
    field of the .po (Weblate rewrites Language-Team),
  - the built files are not kept in the repository,
  - the .po files are in the form gettext writes without wrapping lines
    (msgcat --no-wrap, where gettext is installed): the form Weblate is set to
    write, so its commits and ours do not rewrite each other's lines.

  tests/test-i18n-build.py
"""
import glob
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time

TOP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(TOP, 'tools', 'i18n'))
import po  # noqa: E402

BUILD = os.path.join(TOP, 'tools', 'i18n', 'build-lang.py')
passed = failed = 0


def check(name, ok, info=''):
    global passed, failed
    print(('PASS  ' if ok else 'FAIL  ') + name + ('' if ok or not info else '\n      ' + str(info)[:600]))
    if ok:
        passed += 1
    else:
        failed += 1


def digest(*dirs):
    """the content of the source files, to see that a build does not touch them"""
    h = hashlib.sha256()
    for d in dirs:
        for f in sorted(glob.glob(os.path.join(d, '*'))):
            if os.path.isfile(f):
                h.update(f.encode() + open(f, 'rb').read())
    return h.hexdigest()


def build(out, podir=None):
    cmd = [sys.executable, BUILD, '--build', '--out', out] + (['--po', podir] if podir else [])
    return subprocess.run(cmd, capture_output=True, text=True)


def fuzzy(path):
    return [e for e in po.read(path)[1] if 'fuzzy' in e.flags and e.msgstr]


def load(path):
    return json.load(open(path, encoding='utf-8'))


SRC = (os.path.join(TOP, 'po'), os.path.join(TOP, 'tools', 'i18n'))
langs = load(os.path.join(TOP, 'po', 'languages.json')) if os.path.exists(os.path.join(TOP, 'po', 'languages.json')) else []
check('po/languages.json lists the languages (code, name)', len(langs) >= 10 and all(l.get('code') and l.get('name') for l in langs) and not any('machine' in l for l in langs), langs[:3])
codes = [l['code'] for l in langs if l['code'] != 'en']

with tempfile.TemporaryDirectory() as tmp:
    out = os.path.join(tmp, 'core')
    before = digest(*SRC)
    r = build(out)
    check('--build succeeds', r.returncode == 0, r.stdout[-300:] + r.stderr[-300:])
    check('--build changes nothing in po/ and tools/i18n/', digest(*SRC) == before)
    want = sorted([f'{c}.json' for c in codes] + ['languages.json'])
    got = sorted(os.listdir(os.path.join(out, 'www', 'i18n'))) if os.path.isdir(os.path.join(out, 'www', 'i18n')) else []
    check('--build writes www/i18n/<code>.json for every language and languages.json', got == want, got)
    check('--build writes usr/share/shareos/texts.json', os.path.exists(os.path.join(out, 'usr/share/shareos/texts.json')))
    if r.returncode or got != want:
        print(f'\n{passed} passed, {failed} failed')
        sys.exit(1)

    # read by a person or not: a translation is marked (fuzzy) until a native
    # speaker has read it. The marked ones get fewer as people read on the
    # website, so these checks take what the .po files say – not today's numbers.
    n_de = len(fuzzy(os.path.join(TOP, 'po', 'de.po')))
    check('de.po: German is written by people – no text is marked as not read yet (fuzzy)', n_de == 0, f'de {n_de}')
    unread = {c: fuzzy(os.path.join(TOP, 'po', c + '.po')) for c in codes}
    some = next(((c, e) for c in codes for e in unread[c] if e.msgctxt is None and e.msgstr != e.msgid), None)
    if some:
        c, e = some
        j = load(os.path.join(out, f'www/i18n/{c}.json'))
        check('a text marked fuzzy is built like any other', j['exact'].get(e.msgid) == e.msgstr and len(j['exact']) > 2000, f'{c}: {e.msgid!r} -> {j["exact"].get(e.msgid)!r}')
    else:
        print('SKIP  a text marked fuzzy is built like any other (native speakers have read every text)')
    built = {l['code']: l for l in load(os.path.join(out, 'www/i18n/languages.json'))}
    machine = sorted(c for c, l in built.items() if l.get('machine'))
    check('languages.json: the languages with such texts are marked, the others – English, German – are not',
          machine == sorted(c for c in codes if unread[c]) and 'de' not in machine and 'en' not in machine, machine)
    check('languages.json: order, names and direction as in po/languages.json', [(l['code'], l['name'], l.get('dir')) for l in built.values()] == [(l['code'], l['name'], l.get('dir')) for l in langs])
    check('no header of a .po says how it was translated any more', not any(po.read(os.path.join(TOP, 'po', c + '.po'))[0].get('X-ShareOS-Translation') for c in codes))
    n = load(os.path.join(out, 'usr/share/shareos/texts.json'))
    check('texts.json: the messages in every language, fuzzy ones too', sorted(n) == sorted(codes + ['en']) and n['fr']['vol-full'][0] != n['en']['vol-full'][0] and '{name}' in n['fr']['vol-full'][0], list(n)[:4])

    # a second build writes nothing
    stamp = {f: os.stat(f).st_mtime_ns for f in glob.glob(os.path.join(out, 'www/i18n/*.json')) + [os.path.join(out, 'usr/share/shareos/texts.json')]}
    time.sleep(0.05)
    r = build(out)
    check('a second build without a change writes nothing', r.returncode == 0 and all(os.stat(f).st_mtime_ns == t for f, t in stamp.items()), r.stdout[-200:])

    # a correction made by a person, as Weblate writes it: the text changed, "fuzzy" gone,
    # the header fields Weblate sets
    pod = os.path.join(tmp, 'po')
    shutil.copytree(os.path.join(TOP, 'po'), pod)
    head, es = po.read(os.path.join(pod, 'fr.po'))
    for e in es:        # in this copy nobody has read French yet, whatever is read in the repository
        if e.msgstr and 'fuzzy' not in e.flags:
            e.flags.append('fuzzy')
    for e in es:
        if e.msgid == 'Log out' and e.msgctxt is None:
            e.msgstr, e.flags = 'Déconnexion', [f for f in e.flags if f != 'fuzzy']
    head['Language-Team'] = 'French <https://hosted.weblate.org/projects/shareos/shareos/fr/>'
    head['Last-Translator'] = 'Someone <someone@example.org>'
    head['PO-Revision-Date'] = '2027-01-02 10:00+0000'
    head['X-Generator'] = 'Weblate 5.9'
    po.write(os.path.join(pod, 'fr.po'), head, es, comment=po.leading_comment(os.path.join(pod, 'fr.po')))
    time.sleep(0.05)
    r = build(out, pod)
    j = load(os.path.join(out, 'www/i18n/fr.json'))
    check('a correction in a .po reaches the built file', r.returncode == 0 and j['exact'].get('Log out') == 'Déconnexion', r.stdout[-200:] + r.stderr[-200:])
    check('the name of the language is the one of po/languages.json, not the header field Weblate rewrites', j.get('name') == 'Français', j.get('name'))
    built = {l['code']: l for l in load(os.path.join(out, 'www/i18n/languages.json'))}
    check('one text confirmed: the language is still marked', built['fr'].get('machine') is True)
    check('only the file of that language was written again', os.stat(os.path.join(out, 'www/i18n/es.json')).st_mtime_ns == stamp[os.path.join(out, 'www/i18n/es.json')])
    # every text confirmed
    head, es = po.read(os.path.join(pod, 'fr.po'))
    for e in es:
        e.flags = [f for f in e.flags if f != 'fuzzy']
    po.write(os.path.join(pod, 'fr.po'), head, es, comment=po.leading_comment(os.path.join(pod, 'fr.po')))
    time.sleep(0.05)
    build(out, pod)
    built = {l['code']: l for l in load(os.path.join(out, 'www/i18n/languages.json'))}
    check('every text confirmed: the mark of the language is gone, the others keep theirs', 'machine' not in built['fr'] and built['es'].get('machine') is True, built['fr'])
    # a language without a name
    shutil.copy(os.path.join(pod, 'fr.po'), os.path.join(pod, 'nl.po'))
    r = build(out, pod)
    check('a .po whose language po/languages.json does not name stops the build and says so', r.returncode != 0 and 'nl' in (r.stdout + r.stderr) and 'languages.json' in (r.stdout + r.stderr), r.stdout[-200:] + r.stderr[-200:])

# not in the repository
tracked = subprocess.run(['git', '-C', TOP, 'ls-files', 'src/shareos-core/www/i18n', 'src/shareos-core/usr/share/shareos/texts.json'], capture_output=True, text=True).stdout.split()
check('the built files are not kept in the repository', tracked == [], tracked)
built = ['src/shareos-core/www/i18n/fr.json', 'src/shareos-core/www/i18n/languages.json', 'src/shareos-core/usr/share/shareos/texts.json', 'src/shareos-core/.i18n-built']
ign = subprocess.run(['git', '-C', TOP, 'check-ignore'] + built, capture_output=True, text=True).stdout.split()
check('and git leaves them alone when they are built there (.gitignore)', ign == built, ign)

# the form gettext writes without wrapping: what Weblate is set to write
if shutil.which('msgcat'):
    for f in sorted(glob.glob(os.path.join(TOP, 'po', '*.po'))) + [os.path.join(TOP, 'po', 'shareos.pot')]:
        r = subprocess.run(['msgcat', '--no-wrap', f], capture_output=True)
        check(f'{os.path.basename(f)}: as msgcat --no-wrap writes it', r.returncode == 0 and r.stdout == open(f, 'rb').read(), r.stderr.decode()[:200])
elif '--msgfmt' in sys.argv[1:]:
    check('msgcat (gettext) is installed', False, 'the form of the files was not checked')
else:
    print('note  msgcat (gettext) is not installed: the form of the files was not checked with it')

print(f'\n{passed} passed, {failed} failed')
sys.exit(1 if failed else 0)

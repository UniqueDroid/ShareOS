#!/usr/bin/env python3
"""Builds what the box loads from the texts and their translations.

  tools/i18n/build-lang.py --all          after a change of the catalog: template and
                                          every po/<code>.po brought in line, then --build
  tools/i18n/build-lang.py --build [--out DIR] [--po DIR]
                                          only build, from the files as they are (the
                                          package build, build-parts.sh, the tests);
                                          DIR: the tree of shareos-core to build into
  tools/i18n/build-lang.py --list         the patterns and words with their numbers

The interface is written in English. tools/i18n/catalog.json lists its texts:
"exact" (whole texts), "folders" (names of folders the box creates), "notify"
(the messages of the box: [kind, title, text] with named values {name}) – and,
for the translation in the browser that recognises texts after the page is
drawn, "patterns" ([regular expression on the whole English text, the English
text with $1 …]) and "words" ([regular expression, English, flags]).

The translations are gettext files: po/shareos.pot is the template with the
English texts, po/<code>.po one language. --all writes the template from the
catalog, brings every po/<code>.po in line with it (new texts are added
untranslated, texts that are gone are removed, translations are kept) and
builds. What is built – www/i18n/<code>.json, www/i18n/languages.json and
usr/share/shareos/texts.json below src/shareos-core – is not in the
repository: a change of a translation is a change of one .po, whoever makes
it (a person with an editor, Weblate). Untranslated texts stay English.

po/languages.json lists the languages the interface offers: code, name, the
direction of writing where it is not left to right. A translation that no
native speaker has read yet carries the gettext flag "fuzzy" (Weblate: "needs
editing"); it is built like any other, and a language that has such texts is
marked in the built languages.json ("machine": true), which the list of
languages in the interface shows.

Patterns and words are not in the .po files: they exist only for the
recognition in the browser and go when the pages name their texts themselves
(docs/TRANSLATING.md). Until then
their translations are the lines "P<n>\\ttext" (with the same $1 … as the
English) and "W<n>\\ttext" of tools/i18n/<code>.tsv.
"""
import glob
import hashlib
import json
import os
import re
import sys
from collections import OrderedDict

D = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, D)
import po  # noqa: E402

PO = os.path.join(D, '..', '..', 'po')
POT = os.path.join(PO, 'shareos.pot')
CORE = os.path.normpath(os.path.join(D, '..', '..', 'src', 'shareos-core'))
# what --build was made from the last time (next to the tree it built into)
STAMP = '.i18n-built'


def load_cat():
    return json.load(open(os.path.join(D, 'catalog.json'), encoding='utf-8'), object_pairs_hook=OrderedDict)


ph = re.compile(r'\$\d')
named = re.compile(r'\{@?[a-z_]+\}')


def read_tsv(tsv):
    tr = {}
    for line in open(tsv, encoding='utf-8'):
        line = line.rstrip('\n')
        if not line or line.startswith('#'):
            continue
        k, _, v = line.partition('\t')
        tr[k] = v.split('\t')[0]       # a third column (the pattern, as --list prints it) is ignored
    return tr


# what a text is in the .po files: (context, English text, comments for translators)
def folder_key(fid):
    return 'folder:' + fid


def notify_key(kind, part):
    return f'message:{kind}:{part}'


def error_key(kind):
    return 'error:' + kind


def template_entries(cat):
    """the entries of po/shareos.pot, in the order of the catalog"""
    out, seen = [], set()
    for e in cat['exact']:
        if e not in seen:           # a text that is in the catalog twice is one text to translate
            seen.add(e)
            out.append(po.Entry(e))
    for fid, en in cat.get('folders', []):
        out.append(po.Entry(en, msgctxt=folder_key(fid), comments=['Name of a folder the box creates on the disks (no "/", not starting with ".")']))
    for kind, title, text in cat.get('notify', []):
        for part, en in (('title', title), ('text', text)):
            if en:
                values = sorted(set(named.findall(en)))
                out.append(po.Entry(en, msgctxt=notify_key(kind, part), comments=[
                    f'Message of the box ({kind}), its {part}.' + (' Keep the values: ' + ', '.join(values) if values else '')]))
    for kind, en in cat.get('errors', []):
        values = sorted(set(named.findall(en)))
        out.append(po.Entry(en, msgctxt=error_key(kind), comments=[
            f'Error a tool of the box reports ({kind}).' + (' Keep the values: ' + ', '.join(values) if values else '')]))
    return out


def write_template(cat):
    os.makedirs(PO, exist_ok=True)
    po.write(POT, po.header(None, None), template_entries(cat), comment=[
        'ShareOS – the English texts of the web interface and of the messages of the box.',
        'Written by tools/i18n/build-lang.py --all from tools/i18n/catalog.json; do not edit.',
        'How to translate: docs/TRANSLATING.md'])


def sync(code, cat):
    """po/<code>.po with the texts of the template: translations kept, new texts untranslated"""
    path = os.path.join(PO, code + '.po')
    head, old = po.read(path)
    have = {e.key: e for e in old}
    entries = []
    for t in template_entries(cat):
        o = have.get(t.key)
        entries.append(po.Entry(t.msgid, o.msgstr if o else '', t.msgctxt, t.comments, o.tcomments if o else [], [], o.flags if o else []))
    po.write(path, head, entries, comment=po.leading_comment(path))
    return head, entries


def translations(code, cat, entries):
    """E<n>/F<n>/NT<n>/NB<n> from po/<code>.po, P<n>/W<n> from tools/i18n/<code>.tsv"""
    got = {e.key: e.msgstr for e in entries if e.msgstr}
    tr = {}
    for i, e in enumerate(cat['exact']):
        if (None, e) in got:
            tr[f'E{i}'] = got[(None, e)]
    for i, (fid, en) in enumerate(cat.get('folders', [])):
        if (folder_key(fid), en) in got:
            tr[f'F{i}'] = got[(folder_key(fid), en)]
    for i, (kind, title, text) in enumerate(cat.get('notify', [])):
        for key, part, en in ((f'NT{i}', 'title', title), (f'NB{i}', 'text', text)):
            if (notify_key(kind, part), en) in got:
                tr[key] = got[(notify_key(kind, part), en)]
    for i, (kind, en) in enumerate(cat.get('errors', [])):
        if (error_key(kind), en) in got:
            tr[f'X{i}'] = got[(error_key(kind), en)]
    tsv = os.path.join(D, code + '.tsv')
    if os.path.exists(tsv):
        tr.update(read_tsv(tsv))
    return tr


def languages(podir):
    return sorted(os.path.basename(f)[:-3] for f in glob.glob(os.path.join(podir, '*.po')))


def write_if_changed(path, text):
    """an unchanged result keeps its time stamp; -> whether it was written"""
    try:
        if open(path, encoding='utf-8').read() == text:
            return False
    except OSError:
        pass
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text)
    return True


def unread(entries):
    """translations no native speaker has read yet (gettext: fuzzy)"""
    return sum(1 for e in entries if e.msgstr and 'fuzzy' in e.flags)


def languages_text(langs, machine):
    """www/i18n/languages.json: the list of po/languages.json, with "machine" for
    a language that has translations no native speaker has read yet"""
    rows = []
    for l in langs:
        l = OrderedDict((k, v) for k, v in l.items() if k != 'machine')
        if machine.get(l['code']):
            l['machine'] = True
        rows.append('\t{ ' + ', '.join(f'{json.dumps(k)}: {json.dumps(v, ensure_ascii=False)}' for k, v in l.items()) + ' }')
    return '[\n' + ',\n'.join(rows) + '\n]\n'


def notify_text(cat, trs):
    """usr/share/shareos/texts.json: the messages of the box and the errors of its
    tools in every language – a message is [title, text], an error [sentence]"""
    out, errors = OrderedDict(), []
    out['en'] = OrderedDict((kind, [title, text]) for kind, title, text in cat.get('notify', []))
    for kind, en in cat.get('errors', []):
        if kind in out['en']:
            errors.append(f'{kind}: a message and an error have the same name')
        out['en'][kind] = [en]
    for code, tr in trs.items():
        texts = OrderedDict()
        for i, (kind, title, text) in enumerate(cat.get('notify', [])):
            got = []
            for key, english in ((f'NT{i}', title), (f'NB{i}', text)):
                v = tr.get(key, english) if english else ''
                if sorted(named.findall(v)) != sorted(named.findall(english)):
                    errors.append(f'{code} {key}: values differ: {english!r} -> {v!r}')
                got.append(v)
            texts[kind] = got
        for i, (kind, english) in enumerate(cat.get('errors', [])):
            v = tr.get(f'X{i}', english)
            if sorted(named.findall(v)) != sorted(named.findall(english)):
                errors.append(f'{code} X{i} ({kind}): values differ: {english!r} -> {v!r}')
            texts[kind] = [v]
        out[code] = texts
    if errors:
        print('\n'.join(errors))
        return None
    # one line per message: a change of one text is one line in a diff
    return '{\n' + ',\n'.join('\t' + json.dumps(code) + ': {\n' + ',\n'.join(
        '\t\t' + json.dumps(kind) + ': ' + json.dumps(v, ensure_ascii=False) for kind, v in texts.items()) + '\n\t}' for code, texts in out.items()) + '\n}\n'


def literal_len(rx):
    """how much fixed text a pattern has: the more, the more specific"""
    return len(re.sub(r'\\.', 'x', re.sub(r'\((?:[^()\\]|\\.)*\)', '', rx)))


def generality(rx):
    """with the same fixed text: groups that take anything ((.*), (.+)) after narrower ones"""
    return sum({'(.*)': 3, '(.+)': 2, r'(\S+)': 1}.get(g, 0) for g in re.findall(r'\((?:[^()\\]|\\.)*\)', rx))


def language_text(cat, code, name, tr):
    """www/i18n/<code>.json; None when a translation cannot be used"""
    errors = []

    def pick(key, english):
        v = tr.get(key)
        if v is not None and sorted(ph.findall(v)) != sorted(ph.findall(english)):
            errors.append(f'{code} {key}: placeholders differ: {english!r} -> {v!r}')
            return None
        return v

    out = OrderedDict(language=code, name=name, source='en')
    exact = OrderedDict()
    for i, e in enumerate(cat['exact']):
        v = pick(f'E{i}', e)
        if v is not None and e not in exact:
            exact[e] = v
    out['exact'] = exact
    pats = []
    for i, (rx, en) in enumerate(cat['patterns']):
        v = pick(f'P{i}', en)
        if v is not None:
            pats.append([rx, v])
    # the most specific pattern first: the first one that matches is used
    pats.sort(key=lambda p: (-literal_len(p[0]), generality(p[0])))
    out['patterns'] = pats
    words = []
    for i, w in enumerate(cat['words']):
        v = pick(f'W{i}', w[1])
        if v is not None:
            words.append([w[0], v] + ([w[2]] if len(w) > 2 and w[2] else []))
    out['words'] = words
    # names of folders the box creates on the disks (only when it creates them:
    # an existing folder keeps its name)
    folders = OrderedDict()
    for i, (fid, en) in enumerate(cat.get('folders', [])):
        v = tr.get(f'F{i}')
        if v is not None:
            if not v.strip() or '/' in v or v.startswith('.'):
                errors.append(f'{code} F{i}: not a folder name: {v!r}')
            folders[fid] = v
    out['folders'] = folders
    if errors:
        print('\n'.join(errors))
        return None
    return json.dumps(out, ensure_ascii=False, indent='\t') + '\n'


def build_all(cat, podir, out, verbose):
    """the files of the box below out, from the .po files as they are; -> ok"""
    try:
        langs = json.load(open(os.path.join(podir, 'languages.json'), encoding='utf-8'), object_pairs_hook=OrderedDict)
    except (OSError, ValueError) as e:
        print(f'{os.path.join(podir, "languages.json")}: {e}')
        return False
    names = {l['code']: l.get('name') or l['code'] for l in langs}
    codes = languages(podir)
    ok = True
    for c in codes:
        if c not in names:
            print(f'po/{c}.po: the language is not in po/languages.json (add its code and name there)')
            ok = False
    for c in names:
        if c != 'en' and c not in codes:
            print(f'po/languages.json names {c}, but there is no po/{c}.po')
            ok = False
    if not ok:
        return False
    www = os.path.join(out, 'www', 'i18n')
    trs, machine, written = OrderedDict(), {}, []
    for code in codes:
        try:
            entries = po.read(os.path.join(podir, code + '.po'))[1]
        except (OSError, ValueError) as e:
            print(f'po/{code}.po: {e}')
            ok = False
            continue
        trs[code] = translations(code, cat, entries)
        machine[code] = unread(entries) > 0
        text = language_text(cat, code, names[code], trs[code])
        if text is None:
            ok = False
            continue
        if write_if_changed(os.path.join(www, code + '.json'), text):
            written.append(code)
        if verbose:
            missing = sum(1 for i in range(len(cat['exact'])) if f'E{i}' not in trs[code])
            print(f'{code}: {len(trs[code])} entries, {missing} texts stay English, {unread(entries)} not read by a native speaker yet')
    if not ok:
        return False
    if write_if_changed(os.path.join(www, 'languages.json'), languages_text(langs, machine)):
        written.append('languages')
    text = notify_text(cat, trs)
    if text is None:
        return False
    if write_if_changed(os.path.join(out, 'usr', 'share', 'shareos', 'texts.json'), text):
        written.append('notify')
    # --build says nothing when it worked: build-parts.sh runs it inside other tools
    if verbose:
        print(f'texts of the box: {len(cat.get("notify", []))} messages and {len(cat.get("errors", []))} errors in {len(trs) + 1} languages' + (', written: ' + ' '.join(written) if written else ''))
    return True


if sys.argv[1:2] == ['--list']:
    cat = load_cat()
    for i, p in enumerate(cat['patterns']):
        print(f'P{i}\t{p[1]}\t[{p[0]}]')
    for i, w in enumerate(cat['words']):
        print(f'W{i}\t{w[1]}\t[{w[0]}]')
    sys.exit(0)
def signature(podir):
    """what the build is made from: names, sizes and times of the files"""
    files = [os.path.join(D, 'catalog.json'), os.path.join(D, 'po.py'), os.path.abspath(__file__), os.path.join(podir, 'languages.json')]
    files += glob.glob(os.path.join(D, '*.tsv')) + glob.glob(os.path.join(podir, '*.po'))
    h = hashlib.sha256()
    for f in sorted(os.path.abspath(f) for f in files):
        try:
            st = os.stat(f)
            h.update(f'{f}\0{st.st_size}\0{st.st_mtime_ns}\n'.encode())
        except OSError:
            h.update(f'{f}\0missing\n'.encode())
    return h.hexdigest()


def up_to_date(podir, out, sig):
    """built from exactly these files before, and what was built is still there"""
    try:
        if open(os.path.join(out, STAMP), encoding='utf-8').read().strip() != sig:
            return False
    except OSError:
        return False
    need = [os.path.join(out, 'www', 'i18n', c + '.json') for c in languages(podir) + ['languages']]
    return all(os.path.exists(f) for f in need + [os.path.join(out, 'usr', 'share', 'shareos', 'texts.json')])


def build_only(podir, out):
    # build-parts.sh runs this before every test: nothing to do most of the time
    sig = signature(podir)
    if up_to_date(podir, out, sig):
        return True
    if not build_all(load_cat(), podir, out, False):
        return False
    with open(os.path.join(out, STAMP), 'w', encoding='utf-8') as f:
        f.write(sig + '\n')
    return True


def option(name, default):
    return sys.argv[sys.argv.index(name) + 1] if name in sys.argv[2:-1] else default


if sys.argv[1:2] == ['--all']:
    cat = load_cat()
    write_template(cat)
    for code in languages(PO):
        sync(code, cat)
    sys.exit(0 if build_all(cat, PO, CORE, True) else 1)
if sys.argv[1:2] == ['--build']:
    sys.exit(0 if build_only(option('--po', PO), option('--out', CORE)) else 1)
print(__doc__)
sys.exit(2)

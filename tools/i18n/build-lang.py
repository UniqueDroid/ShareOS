#!/usr/bin/env python3
"""Builds what the box loads from the texts and their translations.

  tools/i18n/build-lang.py --all          after every change of a text or a translation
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
builds src/shareos-core/www/i18n/<code>.json and
src/shareos-core/usr/share/shareos/notify.json. Untranslated texts stay
English.

Patterns and words are not in the .po files: they exist only for the
recognition in the browser and go when the pages name their texts themselves
(docs/TRANSLATING.md). Until then
their translations are the lines "P<n>\\ttext" (with the same $1 … as the
English) and "W<n>\\ttext" of tools/i18n/<code>.tsv.
"""
import glob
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
WWW = os.path.join(D, '..', '..', 'src/shareos-core/www/i18n/')
NOTIFY = os.path.join(D, '..', '..', 'src/shareos-core/usr/share/shareos/notify.json')


def load_cat():
    return json.load(open(os.path.join(D, 'catalog.json'), encoding='utf-8'), object_pairs_hook=OrderedDict)


ph = re.compile(r'\$\d')
named = re.compile(r'\{[a-z_]+\}')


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
    tsv = os.path.join(D, code + '.tsv')
    if os.path.exists(tsv):
        tr.update(read_tsv(tsv))
    return tr


def languages():
    return sorted(os.path.basename(f)[:-3] for f in glob.glob(os.path.join(PO, '*.po')))


def write_languages(heads):
    """i18n/languages.json (the languages the interface offers): "machine" for a
    language whose file says that a machine translated it and no native
    speaker has read it (X-ShareOS-Translation: machine) – the interface marks
    these. Everything else in the list is kept as it is."""
    path = os.path.join(WWW, 'languages.json')
    langs = json.load(open(path, encoding='utf-8'), object_pairs_hook=OrderedDict)
    for l in langs:
        if l['code'] in heads:
            l.pop('machine', None)
            if heads[l['code']].get('X-ShareOS-Translation') == 'machine':
                l['machine'] = True
    rows = ['\t{ ' + ', '.join(f'{json.dumps(k)}: {json.dumps(v, ensure_ascii=False)}' for k, v in l.items()) + ' }' for l in langs]
    with open(path, 'w', encoding='utf-8') as f:
        f.write('[\n' + ',\n'.join(rows) + '\n]\n')


def build_notify(trs):
    """usr/share/shareos/notify.json: the messages of the box in every language"""
    cat = load_cat()
    out, errors = OrderedDict(), []
    out['en'] = OrderedDict((kind, [title, text]) for kind, title, text in cat.get('notify', []))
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
        out[code] = texts
    if errors:
        print('\n'.join(errors))
        return False
    # one line per message: a change of one text is one line in a diff
    body = ',\n'.join('\t' + json.dumps(code) + ': {\n' + ',\n'.join(
        '\t\t' + json.dumps(kind) + ': ' + json.dumps(v, ensure_ascii=False) for kind, v in texts.items()) + '\n\t}' for code, texts in out.items())
    open(NOTIFY, 'w', encoding='utf-8').write('{\n' + body + '\n}\n')
    print(f'notify: {len(out["en"])} messages in {len(out)} languages')
    return True


def literal_len(rx):
    """how much fixed text a pattern has: the more, the more specific"""
    return len(re.sub(r'\\.', 'x', re.sub(r'\((?:[^()\\]|\\.)*\)', '', rx)))


def generality(rx):
    """with the same fixed text: groups that take anything ((.*), (.+)) after narrower ones"""
    return sum({'(.*)': 3, '(.+)': 2, r'(\S+)': 1}.get(g, 0) for g in re.findall(r'\((?:[^()\\]|\\.)*\)', rx))


def build(code, name, tr):
    cat = load_cat()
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
        return False
    open(os.path.join(WWW, code + '.json'), 'w', encoding='utf-8').write(json.dumps(out, ensure_ascii=False, indent='\t') + '\n')
    missing = sum(1 for i in range(len(cat['exact'])) if f'E{i}' not in tr)
    print(f'{code}: {len(tr)} entries, {missing} texts stay English')
    return True


if sys.argv[1:2] == ['--list']:
    cat = load_cat()
    for i, p in enumerate(cat['patterns']):
        print(f'P{i}\t{p[1]}\t[{p[0]}]')
    for i, w in enumerate(cat['words']):
        print(f'W{i}\t{w[1]}\t[{w[0]}]')
    sys.exit(0)
if sys.argv[1:2] == ['--all']:
    cat = load_cat()
    write_template(cat)
    ok, trs, heads = True, OrderedDict(), {}
    for code in languages():
        head, entries = sync(code, cat)
        heads[code] = head
        trs[code] = translations(code, cat, entries)
        ok = build(code, head.get('Language-Team') or code, trs[code]) and ok
    write_languages(heads)
    ok = build_notify(trs) and ok
    sys.exit(0 if ok else 1)
print(__doc__)
sys.exit(2)

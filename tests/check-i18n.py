#!/usr/bin/env python3
"""Language files: the interface is written in English; tools/i18n/catalog.json
lists its texts, po/shareos.pot is the gettext template made from it and
po/<code>.po the translation of a language; what the box loads is built from
them (tools/i18n/build-lang.py --build, not in the repository – this check
builds it first). Checks that

  - po/shareos.pot has the texts of the catalog and every po/<code>.po the
    texts of the template, in its order (run build-lang.py --all after a
    change); no text of the catalog is empty,
  - tools/i18n/<code>.tsv holds nothing but the patterns and words (P<n>,
    W<n>) of the recognition in the browser,
  - every language in po/languages.json (except the source "en") has a
    file, built from the current catalog (no stale or foreign keys),
  - placeholders ($1 …) are kept and every regular expression compiles,
  - no pattern is hidden: an earlier pattern in the file that matches every
    example text of a later one would take all its texts,
  - the catalog has no regular expression twice,
  - the messages of the box (catalog "notify", built into
    usr/share/shareos/texts.json) are there in every language, built from
    the current catalog, with the same values ({name} …) as the English text;
    a value that names a text of its own (@kind) names one that exists.

  tests/check-i18n.py
"""
import glob
import json
import os
import re
import subprocess
import sys

sys.path.insert(0, 'tools/i18n')
import po  # noqa: E402

D = 'src/shareos-core/www/i18n/'
ph = re.compile(r'\$\d')
errors = []
cat = json.load(open('tools/i18n/catalog.json', encoding='utf-8'))
langs = json.load(open('po/languages.json', encoding='utf-8'))
# what the box loads, from the files as they are
built = subprocess.run([sys.executable, 'tools/i18n/build-lang.py', '--build'], capture_output=True, text=True)
if built.returncode:
    errors.append('tools/i18n/build-lang.py --build failed: ' + (built.stdout + built.stderr).strip()[-400:])

exact = set(cat['exact'])

# the gettext files: template = catalog, every language = template
if '' in exact:
    errors.append('catalog: an empty text in "exact" (gettext keeps the header of a file under the empty text)')
want, seen = [], set()
for e in cat['exact']:
    if e not in seen:
        seen.add(e)
        want.append((None, e))
want += [('folder:' + fid, en) for fid, en in cat.get('folders', [])]
for kind, title, text in cat.get('notify', []):
    want += [(f'message:{kind}:{part}', en) for part, en in (('title', title), ('text', text)) if en]
want += [('error:' + kind, en) for kind, en in cat.get('errors', [])]
try:
    pot = [e.key for e in po.read('po/shareos.pot')[1]]
except (OSError, ValueError) as e:
    pot = None
    errors.append(f'po/shareos.pot: {e}')
if pot is not None and pot != want:
    errors.append(f'po/shareos.pot is not the catalog ({len(pot)} texts, the catalog has {len(want)}): run tools/i18n/build-lang.py --all')
for l in langs:
    code = l['code']
    if code == 'en':
        continue
    try:
        head, entries = po.read(f'po/{code}.po')
    except (OSError, ValueError) as e:
        errors.append(f'po/{code}.po: {e}')
        continue
    if [e.key for e in entries] != want:
        errors.append(f'po/{code}.po does not have the texts of the template: run tools/i18n/build-lang.py --all')
    if head.get('Language') != code:
        errors.append(f'po/{code}.po: "Language" is {head.get("Language")!r}')
for f in sorted(glob.glob('po/*.po')):
    if os.path.basename(f)[:-3] not in [l['code'] for l in langs]:
        errors.append(f'{f}: the language is not in po/languages.json')
# The list the interface loads is the one of po/languages.json; a language is
# marked there ("machine") exactly when it has translations no native speaker
# has read yet (gettext: fuzzy).
try:
    shown = {l['code']: l for l in json.load(open(D + 'languages.json', encoding='utf-8'))}
except (OSError, ValueError) as e:
    shown = None
    errors.append(f'{D}languages.json: {e}')
if shown is not None:
    if list(shown) != [l['code'] for l in langs]:
        errors.append(f'{D}languages.json does not list the languages of po/languages.json')
    for l in langs:
        if any('machine' in x for x in (l,)):
            errors.append(f'po/languages.json: "machine" of {l["code"]} is not written here – it follows from the fuzzy entries of its .po')
        if l['code'] == 'en' or l['code'] not in shown or not os.path.exists(f'po/{l["code"]}.po'):
            continue
        unread = sum(1 for e in po.read(f'po/{l["code"]}.po')[1] if e.msgstr and 'fuzzy' in e.flags)
        if bool(shown[l['code']].get('machine')) != (unread > 0):
            errors.append(f'{D}languages.json: "machine" of {l["code"]} does not fit its {unread} fuzzy entries')
for f in sorted(glob.glob('tools/i18n/*.tsv')):
    for i, line in enumerate(open(f, encoding='utf-8'), 1):
        if line.strip() and not line.startswith('#') and not re.match(r'[PW]\d+\t', line):
            errors.append(f'{f}:{i}: only patterns (P<n>) and words (W<n>) belong here – whole texts are in po/')
            break
pat_en = {}
for rx, en in cat['patterns']:
    if rx in pat_en:
        errors.append(f'catalog: pattern twice: {rx!r}')
    pat_en[rx] = en
    try:
        n = re.compile(rx).groups
    except re.error as e:
        errors.append(f'catalog: bad pattern {rx!r}: {e}')
        continue
    used = {int(x[1:]) for x in ph.findall(en)}
    if used and max(used) > n:
        errors.append(f'catalog: {en!r} uses a group that {rx!r} does not have')
for w in cat['words']:
    try:
        re.compile(w[0])
    except re.error as e:
        errors.append(f'catalog: bad word pattern {w[0]!r}: {e}')


def examples(rx, en):
    """the English text of a pattern with sample values filled in (those it matches)"""
    out = []
    for v in ['7', '12:30', '0.1 0.2 0.3', 'abc', 'a b', '3 MB', '']:
        t = re.sub(r'\$(\d)', lambda m: v, en)
        if re.search(rx, t):
            out.append(t)
    return out


for l in langs:
    code = l['code']
    if code == 'en':
        continue
    try:
        j = json.load(open(D + code + '.json', encoding='utf-8'))
    except Exception as e:  # noqa: BLE001
        errors.append(f'{code}: {e}')
        continue
    if j.get('language') != code or j.get('source') != 'en':
        errors.append(f'{code}: "language" is {j.get("language")!r}, "source" {j.get("source")!r}')
    foreign = set(j['exact']) - exact
    if foreign:
        errors.append(f'{code}: {len(foreign)} texts not in the catalog (rebuild with tools/i18n/build-lang.py --all), e.g. {sorted(foreign)[:3]}')
    for (rx, rep) in j['patterns']:
        if rx not in pat_en:
            errors.append(f'{code}: pattern not in the catalog: {rx!r}')
            continue
        if sorted(ph.findall(rep)) != sorted(ph.findall(pat_en[rx])):
            errors.append(f'{code}: placeholders differ in pattern {rx!r}')
    pats = [(re.compile(rx), rx) for rx, _ in j['patterns'] if rx in pat_en]
    for i, (r, rx) in enumerate(pats):
        ex = [t for t in examples(rx, pat_en[rx]) if t not in j['exact']]
        if not ex:
            continue
        for r2, rx2 in pats[:i]:
            if all(r2.search(t) for t in ex):     # never reached: an earlier pattern takes all its texts
                errors.append(f'{code}: pattern {rx2!r} hides {rx!r} (e.g. {ex[0]!r})')
                break
    for w in j['words']:
        try:
            re.compile(w[0])
        except re.error as e:
            errors.append(f'{code}: bad word pattern {w[0]!r}: {e}')
# the texts of the box: its messages ([title, text]) and the errors of its tools ([sentence])
NOTIFY = 'src/shareos-core/usr/share/shareos/texts.json'
named = re.compile(r'\{@?[a-z_]+\}')
kinds = [n[0] for n in cat.get('notify', [])]
ekinds = [n[0] for n in cat.get('errors', [])]
for k in kinds + ekinds:
    if not re.fullmatch(r'[a-z][a-z0-9-]{1,31}', k):
        errors.append(f'catalog: not a kind of message or error: {k!r}')
    if (kinds + ekinds).count(k) > 1:
        errors.append(f'catalog: message or error twice: {k!r}')
for k, e in cat.get('errors', []):
    if not e.strip() or '\n' in e:
        errors.append(f'catalog: error {k}: one sentence on one line')
try:
    texts = json.load(open(NOTIFY, encoding='utf-8'))
except Exception as e:  # noqa: BLE001
    texts = {}
    errors.append(f'{NOTIFY}: {e}')
if texts:
    en = {k: [t, x] for k, t, x in cat.get('notify', [])}
    en.update({k: [e] for k, e in cat.get('errors', [])})
    if texts.get('en') != en:
        errors.append(f'{NOTIFY}: "en" is not the catalog (rebuild with tools/i18n/build-lang.py --all)')
    for l in langs:
        code = l['code']
        if code not in texts:
            errors.append(f'{NOTIFY}: language {code} missing')
            continue
        if list(texts[code]) != kinds + ekinds:
            errors.append(f'{NOTIFY}: {code} does not have the messages and errors of the catalog (rebuild)')
            continue
        same = 0
        for k in kinds + ekinds:
            for i, what in enumerate(('title', 'text') if k in kinds else ('sentence',)):
                v, e = texts[code][k][i], en[k][i]
                if sorted(named.findall(v)) != sorted(named.findall(e)):
                    errors.append(f'{code}: message {k}, {what}: values differ from {e!r}')
                if bool(v) != bool(e):
                    errors.append(f'{code}: message {k}: {what} {"missing" if e else "not in English"}')
                same += code != 'en' and v == e and bool(re.search(r'[a-z]{4} [a-z]{4}', e))
        if same > 3:
            errors.append(f'{code}: {same} messages are still English (po/{code}.po)')
# The tools of the box: no text of a language in them (German was written
# there next to the English until 0.4.0-beta.6) – a message is a kind of the
# catalog with its values. Every kind is used by a tool, and what a tool names
# as "@kind" (a value that is a text of its own) exists.
import glob  # noqa: E402
TOOLS = sorted(glob.glob('src/shareos-core/usr/sbin/*') + glob.glob('board/dlink/*/rootfs-overlay/usr/sbin/*') + glob.glob('board/dlink/*/rootfs-overlay/etc/init.d/*'))
used = set()
for f in TOOLS:
    try:
        src = open(f, encoding='utf-8').read()
    except (UnicodeDecodeError, IsADirectoryError):
        continue
    for i, line in enumerate(src.split('\n'), 1):
        if re.search(r'[äöüÄÖÜß„]', line):
            errors.append(f'{f}:{i}: German text in a tool: {line.strip()[:70]}')
    for m in re.finditer(r'@([a-z][a-z0-9-]+)', src):
        if m.group(1).startswith(('fsck-', 'smart-')) and m.group(1) not in kinds:
            errors.append(f'{f}: @{m.group(1)} is not a message of the catalog')
    used |= {k for k in kinds if re.search(r'(?<![a-z0-9-])' + re.escape(k) + r'(?![a-z0-9-])', src)}
for k in kinds:
    if k not in used and not k.startswith('smart-'):      # the reasons of SMART are put together from the rating
        errors.append(f'catalog: message {k} is used by no tool')
# an error of the catalog is reported by a tool or by the rpcd plugin
SOURCES = '\n'.join(open(f, encoding='utf-8', errors='replace').read() for f in TOOLS + sorted(glob.glob('src/shareos-core/parts/rpc/*.uc')) if os.path.isfile(f))
for k in ekinds:
    if not re.search(r'(?<![a-z0-9-])' + re.escape(k) + r'(?![a-z0-9-])', SOURCES):
        errors.append(f'catalog: error {k} is reported by no tool')

# A shell tool reports an error as "die <kind> name=value …" (also adie, fail,
# fail_run, fail_install;
# usr/lib/shareos/err.sh): the kind is in the catalog and gets exactly the
# values its sentence sets in – a forgotten one would leave a gap in the
# sentence, a misspelt one too.
# (a sentence may set a value in more than once: <{option}>…</{option}>)
evalues = {k: sorted({v.strip('{@}') for v in named.findall(e)}) for k, e in cat.get('errors', [])}
for f in TOOLS:
    try:
        lines = open(f, encoding='utf-8').read().split('\n')
    except (UnicodeDecodeError, IsADirectoryError):
        continue
    if not any('err.sh' in l for l in lines):
        continue
    for i, line in enumerate(lines, 1):
        if line.lstrip().startswith('#'):
            continue
        for m in re.finditer(r'(?<![\w-])(?:die|adie|fail_run|fail_install|fail) +([a-z][a-z0-9-]*)(?![\w(])(.*)', line):
            kind, rest = m.group(1), m.group(2)
            # the statement ends at the first ";" that is not inside quotes
            end = next((j for j, c in enumerate(rest) if c == ';' and rest[:j].count('"') % 2 == 0), len(rest))
            got = sorted(set(re.findall(r'(?:^|[\s"])([a-z_]+)=', rest[:end])))
            if kind not in evalues:
                errors.append(f'{f}:{i}: {kind} is not an error of the catalog')
            elif got != evalues[kind]:
                errors.append(f'{f}:{i}: {kind} gets {got}, its sentence sets in {evalues[kind]}')

# A tool written in ucode reports an error as failure('<kind>', { name: value, … })
# (usr/share/shareos/texts.uc; also through its own die() and fail()), the rpcd
# plugin as kind_error('<kind>', 'name=' + value, …): the same rule – the kind
# is in the catalog and gets exactly the values of its sentence.
def object_keys(body):
    keys, depth, quote, part = [], 0, None, ''
    for c in body + ',':
        if quote:
            quote = None if c == quote else quote
        elif c in '\'"`':
            quote = c
        elif c in '([{':
            depth += 1
        elif c in ')]}':
            depth -= 1
        elif c == ',' and depth == 0:
            name = part.split(':', 1)[0].strip()
            if name:
                keys.append(name)
            part = ''
            continue
        part += c
    return sorted(set(keys))
# what follows in a call up to the bracket that closes it: call_rest("f('a', g(b)) + c", 6) -> ", g(b)"
def call_rest(line, start):
    depth, quote = 0, None
    for j in range(start, len(line)):
        c = line[j]
        if quote:
            quote = None if c == quote else quote
        elif c in '\'"`':
            quote = c
        elif c in '([{':
            depth += 1
        elif c in ')]}':
            if depth == 0:
                return line[start:j]
            depth -= 1
    return line[start:]
for f in TOOLS + sorted(glob.glob('src/shareos-core/parts/rpc/*.uc')):
    try:
        src = open(f, encoding='utf-8').read()
    except (UnicodeDecodeError, IsADirectoryError):
        continue
    plugin = '/parts/rpc/' in f
    if not plugin and 'texts.uc' not in src:
        continue
    for i, line in enumerate(src.split('\n'), 1):
        if line.lstrip().startswith('//'):
            continue
        if plugin:
            for m in re.finditer(r"kind_error\('([a-z][a-z0-9-]*)'", line):
                kind, got = m.group(1), sorted(set(re.findall(r"'([a-z_]+)='", call_rest(line, m.end()))))
                if kind not in evalues:
                    errors.append(f'{f}:{i}: {kind} is not an error of the catalog')
                elif got != evalues[kind]:
                    errors.append(f'{f}:{i}: {kind} gets {got}, its sentence sets in {evalues[kind]}')
            continue
        for m in re.finditer(r"(?<![\w.])(?:failure|die|fail)\(\s*(?:[a-z_]+\s*,\s*)?'([a-z][a-z0-9]*-[a-z0-9-]*)'\s*(?:,\s*\{(.*?)\}\s*)?\)", line):
            kind, got = m.group(1), object_keys(m.group(2) or '')
            if kind not in evalues:
                errors.append(f'{f}:{i}: {kind} is not an error of the catalog')
            elif got != evalues[kind]:
                errors.append(f'{f}:{i}: {kind} gets {got}, its sentence sets in {evalues[kind]}')

print('\n'.join(errors) if errors else f'{len(langs) - 1} languages OK (catalog: {len(cat["exact"])} texts, {len(cat["patterns"])} patterns, {len(cat["words"])} words, {len(kinds)} messages, {len(ekinds)} errors)')
sys.exit(1 if errors else 0)

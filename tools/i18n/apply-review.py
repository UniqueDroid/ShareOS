#!/usr/bin/env python3
"""Takes what a native speaker read on the website into po/<code>.po.

The page website/translate.html shows the translation of a language text by
text. The reader confirms a text or corrects it; the page hands the result on
as a block of lines – in a GitHub issue, or as a file:

    ShareOS translation review v1
    lang: ru
    reviewer: Ivan (optional)
    ok 3f2a9c81d07b 5e1c44a0
    fix 9a0c1d2e3f4b 77aa01bc "the corrected translation"

"ok" and "fix" name a text by the first 12 hex digits of the SHA-1 of its
English text (with its context: msgctxt, U+0004, msgid – the key gettext
uses), followed by the first 8 hex digits of the SHA-1 of the translation
the reader saw. The correction is a JSON string.

A confirmed text loses its "fuzzy" (not read by a native speaker yet), a
corrected one gets the new translation and loses it too. Nothing is taken
over blindly:

- the translation the reader saw must still be the one in the file – when it
  changed in between, the line is skipped and reported;
- a correction must keep the values of the English text ({name}, {@error});
- a correction brings no "<" or ">", no line break and no control character
  the English text does not have – it is shown in pages and sent in e-mails;
- a line that names no text of the file is reported.

A language that is not there yet comes the same way: the block names it
("name: Nederlands", for a language written from right to left "dir: rtl")
and its lines are corrections of an empty translation. It is kept in
po/draft/<code>.po – a language in the making, made from the template
po/shareos.pot and brought up to it with every part that arrives. The
firmware does not build it; a maintainer moves it to po/ when it is complete
(docs/TRANSLATING.md, "A new language").

    tools/i18n/apply-review.py review.txt           the block in a file ("-": standard input)
    tools/i18n/apply-review.py --issue 123          the body of a GitHub issue (needs gh)
    tools/i18n/apply-review.py --check review.txt   say what would happen, change nothing
    … --report FILE     also write what is said as a comment for the issue
                        (Markdown; tools/i18n/review-action.sh posts it)

Afterwards: python3 tools/i18n/build-lang.py --all, the tests of
docs/TRANSLATING.md, and a pull request. Exit 1 when a line could not be
taken over, 2 when the block cannot be read.
"""
import datetime
import hashlib
import json
import os
import re
import subprocess
import sys

D = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, D)
import po  # noqa: E402

PO = os.path.join(os.path.dirname(os.path.dirname(D)), 'po')
REPO = os.environ.get('GITHUB_REPOSITORY') or 'UniqueDroid/ShareOS'
REPORT_LINES = 60      # of a comment: a review can name thousands of texts
HEAD = 'ShareOS translation review v1'
named = re.compile(r'\{@?[a-z_]+\}')


def entry_id(msgctxt, msgid):
    """the name of a text in a review: 12 hex digits"""
    return hashlib.sha1(((msgctxt or '') + '\x04' + msgid).encode('utf-8')).hexdigest()[:12]


def text_hash(s):
    """the translation a reader saw: 8 hex digits"""
    return hashlib.sha1(s.encode('utf-8')).hexdigest()[:8]


def parse(text):
    """the block of a review out of a text around it (an issue body) -> (lang, reviewer, [(what, id, seen, new)])"""
    return parse_all(text)[:3]


def parse_all(text):
    """… and what a new language says about itself -> (lang, reviewer, items, { name, dir })"""
    lines = text.replace('\r\n', '\n').split('\n')
    try:
        start = next(i for i, l in enumerate(lines) if l.strip() == HEAD)
    except StopIteration:
        raise ValueError(f'no review found (the line "{HEAD}" is missing)')
    lang, reviewer, items, about = None, '', [], {}
    for n, line in enumerate(lines[start + 1:], start + 2):
        line = line.strip()
        if line.startswith('```'):      # the end of the block in an issue
            break
        if not line:
            continue
        m = re.fullmatch(r'lang: ([a-z]{2,3})', line)
        if m:
            lang = m.group(1)
            continue
        m = re.fullmatch(r'reviewer: (.{0,80})', line)
        if m:
            reviewer = m.group(1).strip()
            continue
        m = re.fullmatch(r'name: (.{1,40})', line)
        if m:
            about['name'] = m.group(1).strip()
            continue
        m = re.fullmatch(r'dir: (ltr|rtl)', line)
        if m:
            about['dir'] = m.group(1)
            continue
        m = re.fullmatch(r'ok ([0-9a-f]{12}) ([0-9a-f]{8})', line)
        if m:
            items.append(('ok', m.group(1), m.group(2), None))
            continue
        m = re.fullmatch(r'fix ([0-9a-f]{12}) ([0-9a-f]{8}) (".*")', line)
        if m:
            try:
                new = json.loads(m.group(3))
            except ValueError:
                raise ValueError(f'line {n}: the correction is not a JSON string')
            if not isinstance(new, str) or not new.strip():
                raise ValueError(f'line {n}: the correction is empty')
            items.append(('fix', m.group(1), m.group(2), new))
            continue
        raise ValueError(f'line {n}: not a line of a review: {line[:60]!r}')
    if not lang:
        raise ValueError('the review names no language ("lang: xx")')
    return lang, reviewer, items, about


def start_language(folder, lang, about):
    """the entries of a language in the making, up to the template -> (head, entries, is new);
    raises ValueError when the language cannot be started"""
    path = os.path.join(folder, 'draft', lang + '.po')
    have, head, fresh = {}, None, not os.path.exists(path)
    if fresh:
        name = about.get('name', '')
        if lang == 'en':
            raise ValueError('English is the language the texts are written in – it cannot be added')
        if not name:
            raise ValueError(f'there is no po/{lang}.po; a new language needs its name ("name: …")')
        if harmful(name, '') or '"' in name or '\\' in name:
            raise ValueError('the name of the language has characters a name does not need')
        head = po.header(lang, name)
        if about.get('dir') == 'rtl':
            head['X-ShareOS-Direction'] = 'rtl'
    else:
        head, old = po.read(path)
        have = {e.key: e for e in old if e.msgid}
    _, template = po.read(os.path.join(folder, 'shareos.pot'))
    entries = []
    for t in template:
        if not t.msgid:
            continue
        e = have.get(t.key) or po.Entry(t.msgid, '', t.msgctxt)
        e.comments = list(t.comments)       # what the source says about the text is the template's
        entries.append(e)
    return head, entries, fresh


DRAFT_NOTE = ['ShareOS – {name}',
              'A language in the making: translated by people on the website of ShareOS, part by part.',
              'The firmware does not build it yet – docs/TRANSLATING.md, "A new language".']


def harmful(new, english):
    """what a correction must not bring along: a translation is shown in pages
    and sent in e-mails and push messages"""
    if ('<' in new or '>' in new) and '<' not in english and '>' not in english:
        return 'angle brackets'
    if '\n' in new and '\n' not in english:
        return 'a line break'
    if any((ord(ch) < 32 and ch != '\n') or ord(ch) == 127 for ch in new):
        return 'a control character'
    return ''


def report(lines):
    """what the tool said, as a comment for the issue: a block of text. Part of
    it can be a line of the issue (anyone writes one), so no ` of it stays –
    nothing leaves the block and is read as Markdown"""
    lines = [l.replace('`', "'") for l in lines]
    if len(lines) > REPORT_LINES:
        lines = lines[:REPORT_LINES] + [f'… and {len(lines) - REPORT_LINES} more lines']
    return '```text\n' + '\n'.join(lines) + '\n```\n'


def apply(entries, items, note=''):
    """-> (confirmed, corrected, [problems]); changes the entries"""
    by = {entry_id(e.msgctxt, e.msgid): e for e in entries if e.msgid}
    ok = fixed = 0
    problems = []
    for what, eid, seen, new in items:
        e = by.get(eid)
        if e is None:
            problems.append(f'{eid}: no such text in the file (the English text changed or was removed)')
            continue
        short = (e.msgid[:50] + '…') if len(e.msgid) > 50 else e.msgid
        if text_hash(e.msgstr) != seen:
            # the same correction again is not a problem: it is there already
            if what == 'fix' and e.msgstr == new and 'fuzzy' not in e.flags:
                continue
            problems.append(f'{eid}: the translation changed since it was read – skipped ({short!r})')
            continue
        if what == 'fix':
            if sorted(named.findall(new)) != sorted(named.findall(e.msgid)):
                problems.append(f'{eid}: the correction does not keep the values {sorted(set(named.findall(e.msgid)))} – skipped ({short!r})')
                continue
            harm = harmful(new, e.msgid)
            if harm:
                problems.append(f'{eid}: the correction has {harm} the English text does not have – skipped ({short!r})')
                continue
            if new != e.msgstr:
                e.msgstr = new
                fixed += 1
            else:               # "corrected" to what is there: a confirmation
                ok += 1
        else:
            if not e.msgstr:
                problems.append(f'{eid}: there is no translation to confirm ({short!r})')
                continue
            ok += 1
        e.flags = [f for f in e.flags if f != 'fuzzy']
        if note and note not in e.tcomments:
            e.tcomments = [c for c in e.tcomments if not c.startswith('read by ')] + [note]
    return ok, fixed, problems


def main(argv):
    said = []

    def say(line):
        print(line)
        said.append(line)

    check = '--check' in argv
    argv = [a for a in argv if a != '--check']
    target = None
    if '--report' in argv[:-1]:
        i = argv.index('--report')
        target = argv[i + 1]
        argv = argv[:i] + argv[i + 2:]
    rc = run(argv, check, say)
    if target:
        with open(target, 'w', encoding='utf-8') as f:
            f.write(report(said))
    return rc


def run(argv, check, say):
    issue = None
    if len(argv) == 2 and argv[0] == '--issue' and argv[1].isdigit():
        issue = argv[1]
        r = subprocess.run(['gh', 'api', f'repos/{REPO}/issues/{issue}'], capture_output=True, text=True)
        if r.returncode != 0:
            say(f'issue {issue}: {r.stderr.strip() or "gh failed"}')
            return 2
        data = json.loads(r.stdout)
        text, who = data.get('body') or '', (data.get('user') or {}).get('login', '')
    elif len(argv) == 1:
        text, who = (sys.stdin.read() if argv[0] == '-' else open(argv[0], encoding='utf-8').read()), ''
    else:
        print(__doc__)
        return 2
    try:
        lang, reviewer, items, about = parse_all(text)
    except ValueError as e:
        say(f'review: {e}')
        return 2
    folder = os.environ.get('SHAREOS_PO', PO)
    path = os.path.join(folder, lang + '.po')
    if not os.path.exists(path):
        return run_draft(folder, lang, about, items, ('@' + who) if who else reviewer, issue, check, say)
    head, entries = po.read(path)
    name = ('@' + who) if who else reviewer
    note = 'read by ' + ', '.join(x for x in (name, ('issue #' + issue) if issue else '', datetime.date.today().isoformat()) if x)
    ok, fixed, problems = apply(entries, items, note if (name or issue) else '')
    left = sum(1 for e in entries if e.msgid and 'fuzzy' in e.flags)
    if not check:
        po.write(path, head, entries, comment=po.leading_comment(path))
    say(f'po/{lang}.po: {ok} confirmed, {fixed} corrected{" (not written: --check)" if check else ""}; {left} of {sum(1 for e in entries if e.msgid)} texts not read yet')
    for p in problems:
        say('  ' + p)
    return 1 if problems else 0


def run_draft(folder, lang, about, items, name, issue, check, say):
    """a part of a language that is not among the languages of the box yet"""
    try:
        head, entries, fresh = start_language(folder, lang, about)
    except (ValueError, OSError) as e:
        say(f'review: {e}')
        return 2
    note = 'translated by ' + ', '.join(x for x in (name, ('issue #' + issue) if issue else '', datetime.date.today().isoformat()) if x)
    ok, fixed, problems = apply(entries, items, note if (name or issue) else '')
    left = sum(1 for e in entries if not e.msgstr)
    path = os.path.join(folder, 'draft', lang + '.po')
    if not check and (fixed or ok or not fresh):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        comment = po.leading_comment(path) if not fresh else [c.format(name=head.get('Language-Team', lang)) for c in DRAFT_NOTE]
        po.write(path, head, entries, comment=comment)
    say(f'po/draft/{lang}.po ({"new language" if fresh else "language in the making"} “{head.get("Language-Team", lang)}”): {fixed} translated'
        f'{", " + str(ok) + " confirmed" if ok else ""}{" (not written: --check)" if check else ""}; {left} of {len(entries)} texts not translated yet')
    for p in problems:
        say('  ' + p)
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))

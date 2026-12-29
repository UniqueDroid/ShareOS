"""Reads and writes gettext files (.po, .pot) – the part of the format ShareOS
uses, with nothing but Python itself.

    head, entries = po.read('po/de.po')       head: the fields of the header
    po.write('po/de.po', head, entries, comment=po.leading_comment('po/de.po'))

An entry has msgctxt (or None), msgid, msgstr, the comments for translators
that come from the source ("#. …"), comments translators wrote ("# …"),
references ("#: …") and flags ("#, fuzzy"). Plural forms are not used yet and
are refused; obsolete entries ("#~ …") are dropped.

What is written is always the same for the same content: one text per line
(no wrapping at a width), a line break inside a text starts a new line of the
file, entries in the order given. So a change shows as a small diff.
"""
import re
from collections import OrderedDict

# the plural rule of a language (gettext needs it in the header; the texts
# have no plural forms yet)
PLURALS = {
    'ar': 'nplurals=6; plural=n==0 ? 0 : n==1 ? 1 : n==2 ? 2 : n%100>=3 && n%100<=10 ? 3 : n%100>=11 ? 4 : 5;',
    'fr': 'nplurals=2; plural=(n > 1);',
    'pt': 'nplurals=2; plural=(n > 1);',
    'ru': 'nplurals=3; plural=(n%10==1 && n%100!=11 ? 0 : n%10>=2 && n%10<=4 && (n%100<10 || n%100>=20) ? 1 : 2);',
    'zh': 'nplurals=1; plural=0;',
}
PLURAL_DEFAULT = 'nplurals=2; plural=(n != 1);'


class Entry:
    def __init__(self, msgid, msgstr='', msgctxt=None, comments=None, tcomments=None, refs=None, flags=None):
        self.msgctxt = msgctxt
        self.msgid = msgid
        self.msgstr = msgstr
        self.comments = list(comments or [])      # "#. " from the source, for translators
        self.tcomments = list(tcomments or [])    # "# " written by translators
        self.refs = list(refs or [])              # "#: " where the text is used
        self.flags = list(flags or [])            # "#, " e.g. fuzzy

    @property
    def key(self):
        return (self.msgctxt, self.msgid)


def header(code, name):
    """the header of a language file (code None: the template)"""
    h = OrderedDict()
    h['Project-Id-Version'] = 'ShareOS'
    h['Report-Msgid-Bugs-To'] = 'https://github.com/UniqueDroid/ShareOS/issues'
    if code:
        h['Language'] = code
        h['Language-Team'] = name
    h['MIME-Version'] = '1.0'
    h['Content-Type'] = 'text/plain; charset=UTF-8'
    h['Content-Transfer-Encoding'] = '8bit'
    if code:
        h['Plural-Forms'] = PLURALS.get(code, PLURAL_DEFAULT)
    return h


_ESC = {'\\': '\\\\', '"': '\\"', '\n': '\\n', '\t': '\\t', '\r': '\\r'}
_UNESC = {'\\': '\\', '"': '"', 'n': '\n', 't': '\t', 'r': '\r'}


def _quote(s):
    return '"' + ''.join(_ESC.get(c, c) for c in s) + '"'


def _unquote(s, where):
    s = s.strip()
    if len(s) < 2 or s[0] != '"' or s[-1] != '"':
        raise ValueError(f'{where}: not a text in quotation marks: {s!r}')
    out, i, body = [], 0, s[1:-1]
    while i < len(body):
        c = body[i]
        if c == '\\':
            i += 1
            if i >= len(body) or body[i] not in _UNESC:
                raise ValueError(f'{where}: unknown escape in {s!r}')
            out.append(_UNESC[body[i]])
        elif c == '"':
            raise ValueError(f'{where}: quotation mark inside {s!r}')
        else:
            out.append(c)
        i += 1
    return ''.join(out)


def _field(name, s):
    """msgid "…" – a text with line breaks as  msgid ""  and one line of the file per line of the text"""
    parts = re.findall(r'[^\n]*\n|[^\n]+$', s)
    if len(parts) <= 1:
        return [name + ' ' + _quote(s)]
    return [name + ' ""'] + [_quote(p) for p in parts]


def read(path):
    """-> (header fields, entries)"""
    entries, head = [], OrderedDict()
    cur, field, seen_header = None, None, False

    def new():
        return {'msgctxt': None, 'msgid': None, 'msgstr': None, 'comments': [], 'tcomments': [], 'refs': [], 'flags': []}

    def flush():
        nonlocal cur, seen_header
        if cur is None or cur['msgid'] is None:
            cur = None
            return
        if cur['msgid'] == '' and cur['msgctxt'] is None and not seen_header:
            seen_header = True
            for line in (cur['msgstr'] or '').split('\n'):
                k, sep, v = line.partition(':')
                if sep:
                    head[k.strip()] = v.strip()
        elif cur['msgid'] == '':
            raise ValueError(f'{path}: an entry with an empty text (the empty text is the header of the file)')
        else:
            entries.append(Entry(cur['msgid'], cur['msgstr'] or '', cur['msgctxt'], cur['comments'], cur['tcomments'], cur['refs'], cur['flags']))
        cur = None

    with open(path, encoding='utf-8') as f:
        for no, raw in enumerate(f, 1):
            line, where = raw.rstrip('\n'), f'{path}:{no}'
            if not line.strip():
                flush()
                field = None
                continue
            if line.startswith('#~'):
                continue
            if line.startswith('#'):
                if cur is not None and cur['msgid'] is not None:
                    flush()
                cur = cur or new()
                if line.startswith('#.'):
                    cur['comments'].append(line[2:].strip())
                elif line.startswith('#:'):
                    cur['refs'].extend(line[2:].split())
                elif line.startswith('#,'):
                    cur['flags'].extend(x.strip() for x in line[2:].split(',') if x.strip())
                elif line.startswith('#|'):
                    pass                                  # the previous English text of a fuzzy entry
                else:
                    cur['tcomments'].append(line[1:].strip())
                continue
            m = re.match(r'(msgctxt|msgid|msgstr|msgid_plural|msgstr\[\d+\])\s+(".*")\s*$', line)
            if m:
                if m.group(1) not in ('msgctxt', 'msgid', 'msgstr'):
                    raise ValueError(f'{where}: plural forms are not supported yet')
                if cur is not None and m.group(1) in ('msgctxt', 'msgid') and cur['msgstr'] is not None:
                    flush()
                if cur is not None and m.group(1) == 'msgctxt' and cur['msgid'] is not None:
                    flush()
                cur = cur or new()
                field = m.group(1)
                cur[field] = _unquote(m.group(2), where)
            elif line.lstrip().startswith('"') and cur is not None and field:
                cur[field] += _unquote(line, where)
            else:
                raise ValueError(f'{where}: cannot read {line!r}')
    flush()
    return head, entries


def leading_comment(path):
    """the comment lines at the top of a file (before its header), without the "# " """
    out = []
    with open(path, encoding='utf-8') as f:
        for line in f:
            if not line.startswith('#') or line.startswith(('#.', '#:', '#,', '#|', '#~')):
                break
            out.append(line[1:].strip())
    return out


def write(path, head, entries, comment=None):
    lines = ['# ' + c if c else '#' for c in (comment or [])]
    lines += ['msgid ""', 'msgstr ""'] + [_quote(f'{k}: {v}\n') for k, v in head.items()] + ['']
    for e in entries:
        if e.msgid == '':
            raise ValueError(f'{path}: an entry with an empty text (the empty text is the header of the file)')
        lines += ['# ' + c if c else '#' for c in e.tcomments]
        lines += ['#. ' + c for c in e.comments]
        if e.refs:
            lines.append('#: ' + ' '.join(e.refs))
        if e.flags:
            lines.append('#, ' + ', '.join(e.flags))
        if e.msgctxt is not None:
            lines += _field('msgctxt', e.msgctxt)
        lines += _field('msgid', e.msgid) + _field('msgstr', e.msgstr) + ['']
    with open(path, 'w', encoding='utf-8') as f:
        f.write('\n'.join(lines))

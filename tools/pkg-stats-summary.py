#!/usr/bin/env python3
"""Short Markdown summary of buildroot pkg-stats reports (for the monthly audit
and the summary page of the cve-check workflow).

    tools/pkg-stats-summary.py <title>=<pkg-stats.json> [...]

Lists per report the packages with open CVEs (the ones buildroot does not mark
as fixed or ignored) and the packages with a newer upstream version. Host
packages (host-*) are left out: they do not reach the box. Only reads the
files; NVD matches by version range, so every CVE still needs a look (a fix
can be backported).
"""
import json
import sys


def latest(p):
    lv = p.get('latest_version')
    if isinstance(lv, dict):
        return lv.get('version')
    return lv


def summary(title, path):
    with open(path) as f:
        pk = json.load(f).get('packages', {})
    out = [f'## {title}', '']
    cve = [(n, p) for n, p in sorted(pk.items()) if p.get('cves') and not n.startswith('host-')]
    if cve:
        out += ['| package | version | open CVEs |', '|---|---|---|']
        for n, p in cve:
            ids = sorted(p['cves'])
            shown = ', '.join(ids[:8]) + (f' … (+{len(ids) - 8})' if len(ids) > 8 else '')
            out.append(f"| {n} | {p.get('current_version') or ''} | {len(ids)}: {shown} |")
    else:
        out.append('No open CVEs.')
    old = [(n, p) for n, p in sorted(pk.items())
           if not n.startswith('host-') and latest(p) and p.get('current_version')
           and latest(p) != p.get('current_version')]
    if old:
        out += ['', f'Newer upstream versions ({len(old)}): '
                + ', '.join(f"{n} {p['current_version']} → {latest(p)}" for n, p in old)]
    return '\n'.join(out) + '\n'


def main(args):
    if not args:
        print(__doc__.strip())
        return 2
    for a in args:
        title, _, path = a.partition('=')
        try:
            print(summary(title, path))
        except (OSError, ValueError) as e:
            print(f'## {title}\n\nno report ({e})\n')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))

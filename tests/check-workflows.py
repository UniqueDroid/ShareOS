#!/usr/bin/env python3
"""The rights of the GitHub workflows (.github/workflows/*.yml), and what
they run.

A job gets a token for the repository. What it may do with it is set by
"permissions" – for the whole workflow and, more narrowly, for a job. A pull
request runs the code it brings along (build scripts, tests), so a workflow
must not hand every job the right to write to the repository:

- every workflow says what its token may do (without "permissions" the
  default of the repository applies, and that can be "write everything");
- for the whole workflow nothing is written to the repository
  ("contents: write" is not allowed there);
- a job that writes (a release) is named in WRITERS, with the reason.

A workflow can also be started by what anyone writes – an issue, its title,
the name of a branch. Set into a script with "${{ … }}", such a text is part
of the script and runs as a command. So:

- a "run:" script has no "${{ github.event.… }}" and no "${{ github.head_ref }}"
  in it. What a step needs of the event it gets through "env:" – a variable
  is a value, not a piece of the script – and best only a number.

No YAML library: the files are read by their indentation, which is all that
is needed for "permissions" at the top and in a job and for the lines of a
"run:".

  python3 tests/check-workflows.py
"""
import glob
import os
import re
import sys

TOP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# jobs that write to the repository, and why
WRITERS = {
    ('build.yml', 'release'): 'creates the release of a tag and uploads its files',
    ('translation-review.yml', 'apply'): 'pushes the branch review/issue-<n> with the review of a native speaker',
}
# what the starter of a workflow can write, set into a script
FROM_OUTSIDE = re.compile(r'\$\{\{[^}]*\bgithub\.(event\.|head_ref\b)')


def blocks(lines, key, indent):
    """The lines below "<indent><key>:" that are indented deeper, as {name: value}."""
    out, inside = {}, False
    for line in lines:
        if not line.strip() or line.lstrip().startswith('#'):
            continue
        depth = len(line) - len(line.lstrip())
        if depth == indent and line.strip() == key + ':':
            inside = True
            continue
        if inside:
            if depth <= indent:
                break
            m = re.match(r'\s*([a-z-]+):\s*([a-z-]+)\s*(#.*)?$', line)
            if m:
                out[m.group(1)] = m.group(2)
    return out if inside else None


def jobs(lines):
    """{job: its lines} – the names two spaces deep below "jobs:"."""
    out, name, inside = {}, None, False
    for line in lines:
        if re.match(r'jobs:\s*$', line):
            inside = True
            continue
        if not inside:
            continue
        if line.strip() and not line.startswith(' ') and not line.lstrip().startswith('#'):
            break
        m = re.match(r'  ([A-Za-z0-9_-]+):\s*$', line)
        if m:
            name = m.group(1)
            out[name] = []
        elif name:
            out[name].append(line)
    return out


def scripts(lines):
    """[(line number, text)] of every line of a "run:" – the one behind the key
    and the ones of a block below it."""
    out, depth = [], None
    for n, line in enumerate(lines, 1):
        if depth is not None:
            if not line.strip():
                continue
            if len(line) - len(line.lstrip()) > depth:
                out.append((n, line))
                continue
            depth = None
        m = re.match(r'(\s*)(?:- )?run:\s*(.*)$', line)
        if m:
            depth = len(m.group(1)) + (2 if line.lstrip().startswith('- ') else 0)
            rest = m.group(2).strip()
            if rest and not re.fullmatch(r'[|>][-+]?', rest):
                out.append((n, rest))
    return out


def check(path):
    name, bad = os.path.basename(path), []
    lines = open(path, encoding='utf-8').read().split('\n')
    top = blocks(lines, 'permissions', 0)
    if top is None:
        bad.append('no "permissions" for the workflow – the default of the repository would apply')
    elif top.get('contents') == 'write':
        bad.append('"contents: write" for the whole workflow – give it to the job that needs it')
    for job, body in jobs(lines).items():
        p = blocks(body, 'permissions', 4)
        if p and p.get('contents') == 'write' and (name, job) not in WRITERS:
            bad.append('job "%s" writes to the repository and is not named in WRITERS' % job)
    for n, text in scripts(lines):
        if FROM_OUTSIDE.search(text):
            bad.append('line %d: a text of the event is set into a script (${{ github.event… }}) – hand it over with "env:"' % n)
    for (wf, job) in WRITERS:
        if wf == name:
            body = jobs(lines).get(job)
            if body is None:
                bad.append('WRITERS names the job "%s", which is not there' % job)
            elif (blocks(body, 'permissions', 4) or {}).get('contents') != 'write':
                bad.append('job "%s" needs "contents: write" (%s)' % (job, WRITERS[(wf, job)]))
    return bad


def main():
    files = sorted(glob.glob(os.path.join(TOP, '.github', 'workflows', '*.yml')))
    failed = 0
    for f in files:
        for b in check(f):
            print('%s: %s' % (os.path.relpath(f, TOP), b))
            failed += 1
    if not files:
        print('no workflows found')
        failed += 1
    if not failed:
        print('%d workflows: rights and scripts OK' % len(files))
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())

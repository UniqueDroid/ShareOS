#!/usr/bin/env python3
"""
Pack the system apps (sysapps/<id>/) as .sapp from a buildroot target.

    tools/sysapps/pack.py <target-dir> <out-dir> [id ...]

<target-dir>  output/sysapps/target (make sysapps)
<out-dir>     gets <id>-<version>.sapp, .sapp.sha256 and .sapp.arch (the
              processor of its programs, "any" without programs)
SAPP_PLATFORM=octeon: for the OCTEON boxes (FIRMWARE_TARGET output/octeon/
target): <id>-<version>.mips64.sapp, only packages with programs, a system
app in PLATFORM_SKIP (programs Buildroot cannot build there) is left out.

Package layout (tar.gz, reproducible: sorted, owner 0, fixed time):
    app.json  icon.svg  bin/<program>  lib/<library>  share/<folder>/…
Libraries: every DT_NEEDED of the programs (and of those libraries) that the
firmware does not have (FIRMWARE_TARGET, default output/dns320l/target) is
taken from <target-dir>. Links are resolved – a package has regular files only.
"""
import glob, gzip, hashlib, io, json, os, re, struct, sys, tarfile

TOP = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
RECIPES = os.path.join(TOP, 'sysapps')
CMD_RE = re.compile(r'^[a-z0-9][a-z0-9._+-]{0,31}$')
LIB_DIRS = ('lib', 'usr/lib')


def needed(path):
    """DT_NEEDED entries of an ELF file: 32-bit little endian (ARM) or 64-bit
    big endian (MIPS64); other kinds are read the same way"""
    with open(path, 'rb') as f:
        d = f.read()
    if d[:4] != b'\x7fELF' or d[4] not in (1, 2) or d[5] not in (1, 2):
        raise SystemExit('%s: not an ELF file' % path)
    e = '<' if d[5] == 1 else '>'
    if d[4] == 1:                                  # ELF32
        shoff, = struct.unpack_from(e + 'I', d, 0x20)
        shentsize, shnum = struct.unpack_from(e + 'HH', d, 0x2e)
        sec, dyn_ent = e + 'IIIIIIIIII', e + 'iI'
    else:                                          # ELF64
        shoff, = struct.unpack_from(e + 'Q', d, 0x28)
        shentsize, shnum = struct.unpack_from(e + 'HH', d, 0x3a)
        sec, dyn_ent = e + 'IIQQQQIIQQ', e + 'qQ'
    typ, off_i, size_i, link_i = 1, 4, 5, 6        # sh_type, sh_offset, sh_size, sh_link
    secs = [struct.unpack_from(sec, d, shoff + i * shentsize) for i in range(shnum)]
    dyn = [s for s in secs if s[typ] == 6]         # SHT_DYNAMIC
    if not dyn:
        return []
    off, size, link = dyn[0][off_i], dyn[0][size_i], dyn[0][link_i]
    stroff = secs[link][off_i]
    step = struct.calcsize(dyn_ent)
    out = []
    for i in range(0, size, step):
        tag, val = struct.unpack_from(dyn_ent, d, off + i)
        if tag == 0: break
        if tag == 1:                               # DT_NEEDED
            end = d.index(b'\0', stroff + val)
            out.append(d[stroff + val:end].decode())
    return out


def find_lib(root, name):
    for ld in LIB_DIRS:
        p = os.path.join(root, ld, name)
        if os.path.exists(p):
            return p
    return None


def libs_for(progs, target, firmware):
    todo, have = list(progs), {}
    while todo:
        for n in needed(todo.pop()):
            if n in have or find_lib(firmware, n):
                continue
            p = find_lib(target, n)
            if not p:
                raise SystemExit('library %s is neither in the firmware nor in %s' % (n, target))
            have[n] = os.path.realpath(p)
            todo.append(have[n])
    return have


# SAPP_PLATFORM: another platform than the Kirkwood boxes (octeon); its
# packages are named <id>-<version>.<arch>.sapp
PLATFORM = os.environ.get('SAPP_PLATFORM', '')
PLATFORM_ARCH = {'octeon': 'mips64'}
# system apps whose programs Buildroot cannot build for a platform (see
# sysapps/README.md): left out; any other missing program stops the build
PLATFORM_SKIP = {'octeon': {'printer', 'autobrr', 'syncthing'}}
if PLATFORM and PLATFORM not in PLATFORM_ARCH:
    raise SystemExit('SAPP_PLATFORM: unknown platform %s' % PLATFORM)


def elf_arch(path):
    """the processor a program or library is built for (as shareos-apps names
    it), None when the file is no ELF file"""
    with open(path, 'rb') as f:
        h = f.read(20)
    if len(h) < 20 or h[:4] != b'\x7fELF':
        return None
    cls, le = h[4], h[5] == 1
    m = int.from_bytes(h[18:20], 'little' if le else 'big')
    if m == 40 and cls == 1 and le:
        return 'armv5'
    if m == 8 and cls == 2 and not le:
        return 'mips64'
    return 'elf-%d-%d-%d' % (cls, 1 if le else 2, m)


def build(rid, target, firmware, out):
    rdir = os.path.join(RECIPES, rid)
    a = json.load(open(os.path.join(rdir, 'app.json'), encoding='utf-8'))
    spec = json.load(open(os.path.join(rdir, 'pack.json'), encoding='utf-8'))
    if a.get('id') != rid or a.get('type') != 'system':
        raise SystemExit('%s: id must match the folder, type must be "system"' % rid)
    files = {}                                     # name in package -> source
    progs = []
    for b in spec.get('bin', []):
        p = os.path.join(target, b)
        if not os.path.isfile(p):
            if PLATFORM and rid in PLATFORM_SKIP[PLATFORM]:
                print('%s: %s not built for %s – left out' % (rid, b, PLATFORM))
                return
            raise SystemExit('%s: %s missing – is its package enabled in the configuration?' % (rid, b))
        files['bin/' + os.path.basename(b)] = os.path.realpath(p)
        progs.append(os.path.realpath(p))
    # libraries a program loads by itself while it runs (dlopen), as patterns:
    # not in its ELF header, so they are named; they go to lib/ like the others
    for pat in spec.get('libs', []):
        found = sorted(glob.glob(os.path.join(target, pat)))
        if not found:
            raise SystemExit('%s: no library %s' % (rid, pat))
        for p in found:
            files['lib/' + os.path.basename(p)] = os.path.realpath(p)
            progs.append(os.path.realpath(p))
    for c in a.get('commands', []):
        if not CMD_RE.match(c) or 'bin/' + c not in files:
            raise SystemExit('%s: command %s is not a program of the package' % (rid, c))
    for n, p in sorted(libs_for(progs, target, firmware).items()):
        files['lib/' + n] = p
    for s in spec.get('share', []):
        base = os.path.join(target, s)
        if not os.path.isdir(base):
            raise SystemExit('%s: folder %s missing' % (rid, s))
        for root, dirs, names in os.walk(base, followlinks=True):
            for n in names:
                p = os.path.join(root, n)
                files['share/%s/%s' % (os.path.basename(s), os.path.relpath(p, base))] = os.path.realpath(p)
    if a.get('icon'):
        files[a['icon']] = os.path.join(rdir, a['icon'])
    # the processor of its programs: the box refuses a package for another one,
    # the catalog offers it only to boxes with that processor ("any": none)
    archs = {elf_arch(p) for n, p in files.items() if n.startswith(('bin/', 'lib/'))} - {None}
    if len(archs) > 1:
        raise SystemExit('%s: programs for several processors: %s' % (rid, ', '.join(sorted(archs))))
    arch = archs.pop() if archs else 'any'
    if PLATFORM and arch == 'any':
        # the same for every box: the Kirkwood build packs it
        print('%s: no programs – packed by the Kirkwood build' % rid)
        return
    if PLATFORM and arch != PLATFORM_ARCH[PLATFORM]:
        raise SystemExit('%s: programs for %s, %s needs %s' % (rid, arch, PLATFORM, PLATFORM_ARCH[PLATFORM]))
    if arch != 'any':
        a['arch'] = arch

    buf = io.BytesIO()
    dirs = sorted({os.path.dirname(n) for n in files if '/' in n} |
                  {'/'.join(n.split('/')[:i]) for n in files for i in range(1, n.count('/'))})

    def ti(name, size, mode, kind=tarfile.REGTYPE):
        t = tarfile.TarInfo(name)
        t.size, t.mode, t.type, t.mtime = size, mode, kind, 0
        t.uid = t.gid = 0; t.uname = t.gname = 'root'
        return t

    with tarfile.open(fileobj=buf, mode='w', format=tarfile.GNU_FORMAT) as tar:
        aj = (json.dumps(a, ensure_ascii=False, indent='\t') + '\n').encode()
        tar.addfile(ti('app.json', len(aj), 0o644), io.BytesIO(aj))
        for d in dirs:
            tar.addfile(ti(d, 0, 0o755, tarfile.DIRTYPE))
        for n in sorted(files):
            data = open(files[n], 'rb').read()
            exe = n.startswith('bin/') or n.startswith('lib/')
            tar.addfile(ti(n, len(data), 0o755 if exe else 0o644), io.BytesIO(data))
    data = gzip.compress(buf.getvalue(), compresslevel=9, mtime=0)
    # the Kirkwood boxes' packages keep the name boxes before 0.3.0-beta.21 know
    name = '%s-%s.sapp' % (rid, a['version']) if arch in ('armv5', 'any') else '%s-%s.%s.sapp' % (rid, a['version'], arch)
    os.makedirs(out, exist_ok=True)
    open(os.path.join(out, name), 'wb').write(data)
    sha = hashlib.sha256(data).hexdigest()
    open(os.path.join(out, name + '.sha256'), 'w').write('%s  %s\n' % (sha, name))
    open(os.path.join(out, name + '.arch'), 'w').write(arch + '\n')
    print('%s  %s  %d bytes  (%s)' % (name, sha, len(data), ', '.join(sorted(n for n in files if not n.startswith('share/')))))


def main():
    if len(sys.argv) < 3:
        raise SystemExit(__doc__)
    target, out = sys.argv[1], sys.argv[2]
    firmware = os.environ.get('FIRMWARE_TARGET', os.path.join(TOP, 'output', 'dns320l', 'target'))
    if not os.path.isdir(os.path.join(firmware, 'lib')):
        raise SystemExit('firmware target %s missing – run make dns320l first' % firmware)
    ids = sys.argv[3:] or sorted(d for d in os.listdir(RECIPES) if os.path.isfile(os.path.join(RECIPES, d, 'pack.json')))
    for i in ids:
        build(i, target, firmware, out)


if __name__ == '__main__':
    main()

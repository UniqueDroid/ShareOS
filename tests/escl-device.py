#!/usr/bin/env python3
"""A scanner that is in the network by itself (eSCL) and its mDNS answers, for
tests/test-escl.sh:  escl-device.py <http port> <mdns port> <log>

The folder of the log can hold a file "mode": ok (default), busy (503 twice,
then ok), always-busy, slow (the page takes 30 s), refuse (409), nopage (404),
evil (the address of the job leads elsewhere), feeder (no glass)."""
import http.server, os, socket, struct, sys, threading, time

PORT, MDNS, LOG = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
NS = 'xmlns:scan="http://schemas.hp.com/imaging/escl/2011/05/03" xmlns:pwg="http://www.pwg.org/schemas/2010/12/sm"'
busy = [0]


def mode():
    try:
        return open(os.path.join(os.path.dirname(LOG), 'mode')).read().strip()
    except OSError:
        return 'ok'


def log(s):
    with open(LOG, 'a') as f:
        f.write(s + '\n')


def caps():
    res = ''.join(f'<scan:DiscreteResolution><scan:XResolution>{r}</scan:XResolution><scan:YResolution>{r}</scan:YResolution></scan:DiscreteResolution>' for r in (75, 100, 150, 200, 300, 400, 600, 1200))
    body = f'''<scan:MinWidth>8</scan:MinWidth><scan:MaxWidth>2550</scan:MaxWidth><scan:MaxHeight>3508</scan:MaxHeight>
<scan:SettingProfiles><scan:SettingProfile><scan:ColorModes><scan:ColorMode>BlackAndWhite1</scan:ColorMode>
<scan:ColorMode>Grayscale8</scan:ColorMode><scan:ColorMode>RGB24</scan:ColorMode></scan:ColorModes>
<scan:DocumentFormats><pwg:DocumentFormat>application/octet-stream</pwg:DocumentFormat><pwg:DocumentFormat>image/jpeg</pwg:DocumentFormat>
<scan:DocumentFormatExt>application/pdf</scan:DocumentFormatExt></scan:DocumentFormats>
<scan:SupportedResolutions><scan:DiscreteResolutions>{res}</scan:DiscreteResolutions></scan:SupportedResolutions>
</scan:SettingProfile></scan:SettingProfiles>'''
    part = 'Adf' if mode() == 'feeder' else 'Platen'
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<scan:ScannerCapabilities {NS}><pwg:Version>2.63</pwg:Version>
<pwg:MakeAndModel>ACME Tank | 5100 "x" series</pwg:MakeAndModel><pwg:SerialNumber>SECRET123</pwg:SerialNumber>
<scan:Manufacturer>ACME</scan:Manufacturer><scan:UUID>A4323811-0000-4B6C-AA5E-000000000001</scan:UUID>
<scan:{part}><scan:{part}InputCaps>{body}</scan:{part}InputCaps></scan:{part}></scan:ScannerCapabilities>'''


class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def send(self, code, body=b'', head=()):
        self.send_response(code)
        for k, v in head:
            self.send_header(k, v)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        log('GET ' + self.path)
        if self.path == '/eSCL/ScannerCapabilities':
            return self.send(200, caps().encode())
        if self.path == '/eSCL/ScanJobs/job1/NextDocument':
            m = mode()
            if m == 'nopage':
                return self.send(404)
            if m == 'slow':
                time.sleep(30)
            pdf = 'application/pdf' in open(LOG + '.xml').read()
            return self.send(200, (b'%PDF-1.7\n' if pdf else b'\xff\xd8\xff\xe0') + b'x' * 5000)
        self.send(404)

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get('Content-Length', 0))).decode()
        m = mode()
        log('POST ' + self.path + ' ' + m)
        with open(LOG + '.xml', 'w') as f:
            f.write(body)
        if m == 'refuse':
            return self.send(409)
        if m == 'always-busy' or (m == 'busy' and busy[0] < 2):
            busy[0] += 1
            return self.send(503)
        where = '/eSCL/../../etc/$(id)' if m == 'evil' else '/eSCL/ScanJobs/job1'
        self.send(201, head=[('Location', f'http://printer.example:80{where}')])

    def do_DELETE(self):
        log('DELETE ' + self.path)
        self.send(200)


def name(*labels):
    return b''.join(bytes([len(x)]) + x for x in (s.encode() for s in labels)) + b'\0'


def rr(n, t, data):
    return n + struct.pack('>HHIH', t, 1, 10, len(data)) + data


def mdns():
    """Two packets as a careful responder sends them: the first answer without
    the address (asked for separately), with a compressed name."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(('127.0.0.1', MDNS))
    inst = ('ACME Tank 5100 [AB]', '_uscan', '_tcp', 'local')
    while True:
        q, who = s.recvfrom(9000)
        if b'\x07printer' in q:
            s.sendto(struct.pack('>6H', 0, 0x8400, 0, 1, 0, 0) + rr(name('printer', 'local'), 1, bytes([127, 0, 0, 1])), who)
            continue
        s.sendto(b'\0\1\2broken', who)
        s.sendto(struct.pack('>6H', 0, 0x8400, 0, 1, 0, 0) + b'\xc0\x0c' * 3, who)   # a name that points to itself
        typ = name('_uscan', '_tcp', 'local')
        ptr = rr(typ, 12, bytes([len(inst[0])]) + inst[0].encode() + b'\xc0\x0c')
        srv = rr(name(*inst), 33, struct.pack('>3H', 0, 0, PORT) + name('printer', 'local'))
        txt = rr(name(*inst), 16, b''.join(bytes([len(x)]) + x for x in (b'rs=eSCL', b'ty=ACME Tank 5100', b'vers=2.63')))
        s.sendto(struct.pack('>6H', 0, 0x8400, 0, 3, 0, 0) + ptr + srv + txt, who)


threading.Thread(target=mdns, daemon=True).start()
http.server.ThreadingHTTPServer(('127.0.0.1', PORT), H).serve_forever()

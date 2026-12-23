"""ვირტუალური CAN ქსელი დამოუკიდებელ ბიბლიოთეკებზე.

python-can: სალტე; can-isotp: ბლოკების მრავალკადრიანი გადაცემა; udsoncan: საკონტროლო კლიენტი.
ELM327-ის წინა ნაწილი TCP პორტია, რომელსაც Swift ძრავა ისევე ელაპარაკება, როგორც Wi-Fi ადაპტერს.
ეს სიმულაციაა და არა რეალური ავტომობილი.
"""
import argparse, json, os, random, socket, sqlite3, subprocess, sys, threading, time
import can, isotp, udsoncan
from udsoncan.connections import PythonIsoTpConnection
from udsoncan.client import Client

HERE = os.path.dirname(os.path.abspath(__file__)); LAB = os.path.dirname(HERE)
BIN = os.path.join(LAB, '.build/release/alek-lab'); DB = os.path.join(LAB, '../../App/Resources/Database/AlekCore.sqlite')


def dtc_bytes(c): v = 'PCBU'.index(c[0]) << 14 | int(c[1:], 16); return bytes([v >> 8, v & 255])


class ECU:
    """ბლოკი can-isotp-ზე: UDS + (თუ obd) SAE J1979"""
    def __init__(self, ch, req, resp, obd, vin, rng, codes, ext29):
        self.req, self.resp, self.obd, self.rng = req, resp, obd, rng
        mode = isotp.AddressingMode.Normal_29bits if ext29 else isotp.AddressingMode.Normal_11bits
        self.bus = can.Bus(ch, interface='virtual'); self.fbus = can.Bus(ch, interface='virtual') if obd else None
        self.bus.set_filters([{'can_id': req, 'can_mask': 0x1FFFFFFF, 'extended': ext29}])
        self.func = 0x18DB33F1 if ext29 else 0x7DF
        if obd: self.fbus.set_filters([{'can_id': self.func, 'can_mask': 0x1FFFFFFF, 'extended': ext29}])
        self.stack = isotp.CanStack(self.bus, address=isotp.Address(mode, txid=resp, rxid=req), params={'tx_padding': 0x55, 'stmin': 0, 'blocksize': 8, 'blocking_send': False})
        self.dtc = [(c, rng.choice([0, 0x11, 0x13, 0x29, 0x87]), rng.choice([0x09, 0x2F, 0x0B])) for c in rng.sample(codes, rng.randint(0, 7))]
        self.pend = [c for c in rng.sample(codes, rng.randint(0, 2)) if c not in [d[0] for d in self.dtc]] if obd else []
        self.did = {0xF190: vin.encode(), 0xF187: b'ALEK%06d' % rng.randint(0, 999999), 0xF189: b'V%03d' % rng.randint(0, 999)}
        self.pids = {0x04: 1, 0x05: 1, 0x06: 1, 0x0B: 1, 0x0C: 2, 0x0D: 1, 0x0E: 1, 0x0F: 1, 0x10: 2, 0x11: 1, 0x1F: 2, 0x21: 2, 0x2F: 1, 0x33: 1, 0x42: 2, 0x46: 1, 0x5C: 1}
        self.pids = {p: bytes(rng.randrange(256) for _ in range(n)) for p, n in self.pids.items()}
        self.pids[0x01] = bytes([len(self.dtc), 0x07, 0x65, rng.choice([0, 4, 0x21])]); self.vin = vin; self.session = 1
        self.need = rng.random() < 0.4; self.stop = False; self.lock = threading.Lock()
        self.stack.start(); self.t = [threading.Thread(target=self.loop, daemon=True)]
        if obd: self.t.append(threading.Thread(target=self.floop, daemon=True))
        [x.start() for x in self.t]

    def truth(self):
        s = {c + (f'-{f:02X}' if f else '') for c, f, _ in self.dtc}
        return s | set(self.pend)

    def bitmap(self, base): v = sum(1 << (32 - (p - base)) for p in list(self.pids) + [0x20, 0x40] if base < p <= base + 32 and any(q > p or p in self.pids for q in self.pids)); return v.to_bytes(4, 'big')

    def handle(self, q, func=False):
        s = q[0]; neg = lambda c: None if func else bytes([0x7F, s, c])
        if s == 1 and self.obd:
            o = b'\x41'
            for p in q[1:]:
                if p % 32 == 0: o += bytes([p]) + self.bitmap(p)
                elif p in self.pids: o += bytes([p]) + self.pids[p]
            return o if len(o) > 1 else neg(0x12)
        if s in (3, 7, 10) and self.obd:
            l = [d[0] for d in self.dtc] if s == 3 else self.pend if s == 7 else []
            return bytes([s + 64, len(l)]) + b''.join(map(dtc_bytes, l))
        if s == 9 and self.obd: return b'\x49\x00' + (0x40000000).to_bytes(4, 'big') if q[1] == 0 else b'\x49\x02\x01' + self.vin.encode() if q[1] == 2 else neg(0x12)
        if s <= 10: return neg(0x11)
        if s == 0x3E: return b'\x7e\x00' if q[1:] == b'\0' else neg(0x13)
        if s == 0x10: self.session = q[1]; return bytes([0x50, q[1], 0, 0x32, 1, 0xF4])
        if s == 0x19 and q[1:2] == b'\x02':
            if self.need and self.session != 3: return neg(0x7F)
            return bytes([0x59, 2, 0xFF]) + b''.join(dtc_bytes(c) + bytes([f, st]) for c, f, st in self.dtc if st & q[2])
        if s == 0x22: d = q[1] << 8 | q[2]; return bytes([0x62]) + q[1:3] + self.did[d] if d in self.did else neg(0x31)
        return neg(0x11)

    def loop(self):
        while not self.stop:
            d = self.stack.recv(block=True, timeout=0.05)
            if d and (r := self.handle(bytes(d))): self.stack.send(r)

    def floop(self):
        while not self.stop:
            m = self.fbus.recv(0.05)
            if m and m.data[0] >> 4 == 0 and (r := self.handle(bytes(m.data[1:1 + m.data[0]]), True)): self.stack.send(r)

    def close(self):
        self.stop = True; [x.join() for x in self.t]; self.stack.stop(); self.bus.shutdown(); self.fbus and self.fbus.shutdown()


class ELM:
    """ELM327-ის ბრძანებები → CAN კადრები. ISO-TP-ს არ აწყობს: უბრალოდ კადრებს ბეჭდავს, როგორც ნამდვილი ადაპტერი."""
    def __init__(self, ch, ext29, drop=0):
        self.ch, self.ext = ch, ext29; self.bus = can.Bus(ch, interface='virtual'); self.srv = socket.create_server(('127.0.0.1', 0)); self.port = self.srv.getsockname()[1]
        self.reset(); self.n = 0; threading.Thread(target=self.serve, daemon=True).start()

    def reset(self): self.e = self.s = self.h = True; self.h = False; self.e = True; self.l = False; self.tx = None; self.rx = None; self.p = 0; self.fc = 0; self.fch = None; self.fcd = b'\x30\0\0'; self.st = 0.05; self.caf = True

    def serve(self):
        while True:
            c, _ = self.srv.accept(); c.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1); buf = b''; self.reset()
            while d := c.recv(4096):
                buf += d
                while b'\r' in buf:
                    q, buf = buf.split(b'\r', 1); q = q.decode().replace(' ', '').upper(); self.n += 1
                    o = self.at(q[2:]) if q.startswith('AT') else ['?'] if q[:2] == 'ST' else self.data(q) if q else []
                    c.sendall(((q + '\r' if self.e else '') + '\r'.join(o) + '\r\r>').encode())

    def at(self, a):
        if a == 'Z': self.reset(); return ['', 'ELM327 v1.5']
        if a in ('I',): return ['ELM327 v1.5']
        if a[:2] == 'SP' or a[:2] == 'TP': self.p = int(a[-1], 16); self.tx = self.rx = None; return ['OK']
        if a == 'DPN': return ['A7' if self.ext else 'A6']
        if a == 'RV': return ['13.9V']
        for k in 'ELSH':
            if a in (k + '0', k + '1'): setattr(self, k.lower(), a[1] == '1'); return ['OK']
        if a[:4] == 'FCSH': self.fch = int(a[4:], 16); return ['OK']
        if a[:4] == 'FCSD': self.fcd = bytes.fromhex(a[4:]); return ['OK']
        if a[:4] == 'FCSM': self.fc = int(a[4:]); return ['OK']
        if a[:2] == 'SH': self.tx = int(a[2:], 16) if len(a) != 8 else (0x18000000 if not getattr(self, 'cp', None) else self.cp << 24) | int(a[2:], 16); return ['OK']
        if a[:3] == 'CRA': self.rx = int(a[3:], 16) if a[3:] else None; return ['OK']
        if a[:2] == 'CP': self.cp = int(a[2:], 16); return ['OK']
        if a[:3] == 'CAF': self.caf = a[3] == '1'; return ['OK']
        if a[:2] == 'ST': self.st = max(0.03, int(a[2:], 16) * 0.004 * 0.25); return ['OK']
        if a[:2] in ('AT', 'AL', 'AR', 'NL', 'CM', 'CF'): return ['OK']
        return ['?']

    def data(self, q):
        try: b = bytes.fromhex(q if len(q) % 2 == 0 else q[:-1])
        except ValueError: return ['?']
        ext = self.p in (7, 9) or (self.p == 0 and self.ext)
        if self.p not in (0, 6, 7, 8, 9): return ['BUS INIT: ...ERROR'] if self.p in (3, 4, 5) else ['UNABLE TO CONNECT']
        if (self.p in (8, 9)) or (ext != self.ext): return ['CAN ERROR']
        tx = self.tx if self.tx is not None else (0x18DB33F1 if ext else 0x7DF)
        while self.bus.recv(0): pass
        self.bus.send(can.Message(arbitration_id=tx, is_extended_id=ext, data=(bytes([len(b)]) + b).ljust(8, b'\0') if self.caf else b.ljust(8, b'\0')))
        out = []; end = time.time() + self.st
        while (m := self.bus.recv(max(0, end - time.time()))):
            i = m.arbitration_id
            if i in (tx, 0x7DF, 0x18DB33F1) or m.is_extended_id != ext: continue
            if self.rx is not None and i != self.rx: continue
            if self.rx is None and not (0x7E8 <= i <= 0x7EF or i >> 8 == 0x18DAF1): continue
            out.append((f'{i:08X}' if ext else f'{i:03X}') + m.data.hex().upper() if self.h else m.data.hex().upper())
            if m.data[0] >> 4 == 1:
                f = self.fch if self.fc == 1 and self.fch else (i - 8 if not ext else 0x18DA00F1 | (i & 255) << 8)
                self.bus.send(can.Message(arbitration_id=f, is_extended_id=ext, data=self.fcd.ljust(8, b'\0')))
            elif m.data[0] >> 4 == 2 and m.data[0] & 7 == 0: pass
            end = time.time() + self.st
        return out or ['NO DATA']


def wmi_vin(rng, w):
    b = w + ''.join(rng.choice('ABCDEFGHJKLMNPRSTUVWXYZ0123456789') for _ in range(14)); return b[:17]


def reference(ch, e, ext):
    """udsoncan კლიენტი იმავე ბლოკს დამოუკიდებლად კითხულობს"""
    mode = isotp.AddressingMode.Normal_29bits if ext else isotp.AddressingMode.Normal_11bits
    bus = can.Bus(ch, interface='virtual'); bus.set_filters([{'can_id': e.resp, 'can_mask': 0x1FFFFFFF, 'extended': ext}])
    st = isotp.CanStack(bus, address=isotp.Address(mode, txid=e.req, rxid=e.resp), params={'tx_padding': 0})
    cfg = dict(udsoncan.configs.default_client_config); cfg['data_identifiers'] = {0xF187: udsoncan.AsciiCodec(10)}
    try:
        with Client(PythonIsoTpConnection(st), config=cfg) as c:
            c.change_session(3); r = c.get_dtc_by_status_mask(0xFF).service_data.dtcs; p = c.read_data_by_identifier(0xF187).service_data.values[0xF187]; c.change_session(1)
    finally: bus.shutdown()
    f = lambda i: 'PCBU'[i >> 22] + f'{i >> 8 & 0x3FFF:04X}' + (f'-{i & 255:02X}' if i & 255 else '')
    return {f(d.id) for d in r}, p


def run(seed):
    rng = random.Random(seed); db = sqlite3.connect(DB); codes = [r[0] for r in db.execute('select code from dtc order by code')]
    cars = [('Alfa Romeo', 'Giulia', 2018, 'ZAR'), ('smart', 'ForTwo', 2016, 'WME'), ('Peugeot', '308', 2015, 'VF3'), ('Citroën', 'C4', 2012, 'VF7'), ('DS', 'DS3', 2017, 'VR1'), ('Opel', 'Corsa', 2021, 'W0V'), ('Volkswagen', 'Golf', 2017, 'WVW'), ('Ford', 'Focus', 2015, 'WF0'), ('Renault', 'Clio', 2018, 'VF1'), ('Hyundai', 'Tucson', 2019, 'KMH')]
    mk, md, y, w = cars[seed % len(cars)]; ext = seed % 3 == 2; ch = f'alek{seed}'; vin = wmi_vin(rng, w)
    addr = [(0x18DA10F1, 0x18DAF110, True), (0x18DA18F1, 0x18DAF118, True), (0x18DA28F1, 0x18DAF128, False)] if ext else [(0x7E0, 0x7E8, True), (0x7E1, 0x7E9, True), (0x7E2, 0x7EA, False)]
    es = [ECU(ch, a, b, o, vin, rng, codes, ext) for a, b, o in addr[:rng.randint(1, 3)]]; elm = ELM(ch, ext); bad = []
    try:
        p = subprocess.run([BIN, 'tcp', '--port', str(elm.port), '--make', mk, '--model', md, '--year', str(y), '--scale', '0.6'], cwd=LAB, capture_output=True, text=True, timeout=55)
        if p.returncode: return {'seed': seed, 'car': f'{mk} {md}', 'problems': [p.stderr[-300:]], 'checks': 0}
        o = json.loads(p.stdout); n = 2
        if o['vin'] != vin: bad.append(f"VIN {o['vin']} ≠ {vin}")
        if o['proto'] != (7 if ext else 6): bad.append(f"პროტოკოლი {o['proto']}")
        got = {int(m['resp'], 16): m for m in o['modules']}
        if set(got) != {e.resp for e in es}: bad.append(f'ბლოკები {[hex(x) for x in got]}')
        for e in es:
            m = got.get(e.resp); ref, part = reference(ch, e, ext)
            if not m: continue
            n += 3
            if ref != {c + (f'-{f:02X}' if f else '') for c, f, _ in e.dtc}: bad.append(f'udsoncan-ის შედეგი სიმართლეს არ ემთხვევა {ref}')
            if set(m['dtcs']) != e.truth(): bad.append(f"{m['req']}: {sorted(m['dtcs'])} ≠ {sorted(e.truth())}")
            if not any(part.strip() in x for x in m['ident']): bad.append(f"{m['req']}: ნომერი {part} არ არის {m['ident']}")
        live = o['live']; e = es[0]; f = {0x05: lambda d: d[0] - 40, 0x0C: lambda d: (d[0] * 256 + d[1]) / 4, 0x0D: lambda d: d[0], 0x0F: lambda d: d[0] - 40, 0x42: lambda d: (d[0] * 256 + d[1]) / 1000, 0x10: lambda d: (d[0] * 256 + d[1]) / 100, 0x0B: lambda d: d[0], 0x33: lambda d: d[0], 0x11: lambda d: d[0] * 100 / 255}
        vals = [v['v'] for k, v in live.items() if isinstance(v['v'], (int, float))]
        for pid, fn in f.items():
            n += 1; w_ = fn(e.pids[pid])
            if not any(abs(x - w_) < 0.02 for x in vals): bad.append(f'PID {pid:02X}: {w_} ვერ მოიძებნა')
        return {'seed': seed, 'car': f'{mk} {md}', 'ext29': ext, 'ecus': len(es), 'commands': elm.n, 'checks': n, 'problems': bad}
    finally: [e.close() for e in es]


if __name__ == '__main__':
    a = argparse.ArgumentParser(); a.add_argument('--n', type=int, default=40); a.add_argument('--start', type=int, default=0); a.add_argument('--step', type=int, default=1); a.add_argument('--out'); a = a.parse_args(); r = []
    for s in range(a.start, a.n, a.step):
        try: r.append(run(s))
        except Exception as x: r.append({'seed': s, 'problems': [repr(x)[:300]], 'checks': 0})
    for x in r:
        if x['problems']: print('✗', x['seed'], x.get('car'), x['problems'][:4])
    print(f"python-can/can-isotp/udsoncan: {sum(not x['problems'] for x in r)}/{len(r)}, შემოწმება {sum(x['checks'] for x in r)}")
    if a.out: json.dump(r, open(a.out, 'w'), ensure_ascii=False, indent=1)

"""დამატებითი ბაზების შემოწმება საწყის ფაილებთან, ჩვენი გადამყვანის გარეშე: აქ ფორმულები თავიდან, სხვა გზით ითვლება.
crosscheck_extra.py <რეპოზიტორიების საქაღალდე> <ბაზების საქაღალდე> [შედეგი.json]"""
import collections, glob, json, math, os, random, re, sqlite3, subprocess, sys
R, DB = sys.argv[1:3]
LAB = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); BIN = os.path.join(LAB, '.build/release/alek-lab')
rng = random.Random(77); report = {}; failed = False


def ours(rows):
    p = subprocess.run([BIN, 'extra', '--db', DB], cwd=LAB, input='\n'.join(json.dumps(r) for r in rows) + '\n', capture_output=True, text=True, timeout=100)
    o = [json.loads(l) for l in p.stdout.splitlines()]; assert len(o) == len(rows), (len(o), len(rows), p.stderr[-300:]); return o


def done(name, n, bad, note=''):
    global failed; failed |= bool(bad) or n == 0
    print(f"{'✓' if not bad and n else '✗'} {name}: {n - len(bad)}/{n} {note}"); [print('   ', b) for b in bad[:8]]; report[name] = {'checks': n, 'failed': len(bad), 'examples': [str(b) for b in bad[:50]], 'note': note}


close = lambda a, b: abs(a - b) <= max(1e-6, abs(b) * 1e-6)
sgn = lambda v, n: v - (1 << n) if v >> (n - 1) & 1 else v

# 1. Esco: რეალური მანქანებიდან ჩაწერილი პასუხები (samples) და მათივე ფორმულა
rows, want = [], []
for f, mk, md in (('stellantis-ecmp', 'Opel', 'Mokka-e (e-CMP)'), ('kia-eniro', 'Kia', 'e-Niro'), ('kia-niro-ev-2022', 'Kia', 'Niro EV (SG2)'), ('volvo-v70-2008', 'Volvo', 'V70 (P3)')):
    j = json.load(open(f'{R}/EsaHub_EscoEvObdScanner/EscoEvObdScanner/cars/{f}.json'))
    for e in j['ecus']:
        for d in e['dids']:
            for h in d.get('samples') or []:
                if not d.get('expression') or d.get('confidence') not in ('confirmed', 'reported'): continue
                b = bytes.fromhex(h['hex'])
                x = re.sub(r'S\[B(\d+):B(\d+)\]', lambda m: 'sgn(I(b[%d:%d]),%d)' % (int(m[1]) - 4, int(m[2]) - 3, 8 * (int(m[2]) - int(m[1]) + 1)), d['expression'])
                x = re.sub(r'\[B(\d+):B(\d+)\]', lambda m: 'I(b[%d:%d])' % (int(m[1]) - 4, int(m[2]) - 3), x)
                x = re.sub(r'\bSB(\d+)\b', lambda m: 'sgn(b[%d],8)' % (int(m[1]) - 4), x); x = re.sub(r'\bB(\d+)\b', lambda m: 'b[%d]' % (int(m[1]) - 4), x)
                rows.append({'src': 'esco', 'make': mk, 'model': md, 'req': e['request'][2:], 'q': '22' + d['did'][2:], 'hex': h['hex']})
                want.append((d['did'][2:], eval(x, {'__builtins__': {}, 'b': b, 'I': lambda s: int.from_bytes(s, 'big'), 'sgn': sgn})))
bad = []; nn = 0
for r, (k, w), x in zip(rows, want, ours(rows)):
    if '_n' not in x: continue      # ბრძანება განზრახ არ შევიდა (რამდენიმე მნიშვნელობა ერთ DID-ში)
    nn += 1
    if not any(k2 != '_n' and isinstance(v[0], (int, float)) and close(v[0], w) for k2, v in x.items()): bad.append((r, w, x))
done('Esco: რეალური პასუხები', nn, bad, f'სულ ჩანაწერი {len(rows)}')

# 2. CanZE: CSV-ის ბიტები მთელ პასუხზე (62 DID …), value = (raw − offset) · resolution
g = sqlite3.connect(f'file:{DB}/AlekGPL.sqlite?mode=ro', uri=True)
rows, want = [], []; twice = 0
for d, md in (('ZOE', 'Zoe (2012–2019)'), ('ZOE_Ph2', 'Zoe (2019+)'), ('Twingo_3_Ph2', 'Twingo III (2019+)')):
    base = f'{R}/fesch_CanZE/app/src/main/assets/{d}/'; E = {}; F = {}
    for l in open(base + '_Ecus.csv', encoding='utf-8'):
        t = [x.strip() for x in l.split(',')]
        if not l.startswith('#') and len(t) > 8: E[t[3].upper()] = t[4].upper()
    for f in sorted(glob.glob(base + '*_Fields.csv')):
        for l in open(f, encoding='utf-8', errors='replace'):
            t = l.rstrip('\r\n').split(',')
            if l.startswith('#') or len(t) < 12 or t[1].strip().upper() not in E: continue
            try: F.setdefault((E[t[1].strip().upper()], t[8].strip().upper(), int(t[2])), []).append((int(t[3]), float(t[4]), float(t[5]), int(t[10], 16) & 0x700))
            except ValueError: pass
    vid, = g.execute('select id from vehicle where model=?', (md,)).fetchone()
    Q = collections.defaultdict(list)
    for h, q, k in g.execute('select c.hdr,c.svc||c.pid,s.key from cmd c join sig s on s.cmd=c.id where c.vehicle=?', (vid,)): Q[h if len(h) <= 3 else '18' + h + 'F1', q].append(k)
    for (h, q), ks in Q.items():
        e = 4 * len(q); a = {}
        for k in ks:
            a[k] = F.get((h, q, int(k.rsplit('_', 1)[1]) + e)) or next((v for (h2, q2, p), v in F.items() if h2[-6:-2] == h[-6:-2] and q2 == q and p == int(k.rsplit('_', 1)[1]) + e), None)
        n = max([z[0] for v in a.values() for z in v or []] + [e]) // 8 + 1 - e // 8
        for t in range(2):
            b = bytes(rng.randrange(256) for _ in range(n)); full = int.from_bytes(bytes([int(q[:2], 16) + 0x40]) + bytes.fromhex(q[2:]) + b, 'big'); tot = e + 8 * n; w = {}
            for k in ks:
                w[k] = []       # წყაროში ერთი ველი ზოგჯერ ორჯერაა აღწერილი სხვადასხვა მასშტაბით
                for z, res, off, ty in a[k] or []:
                    p = int(k.rsplit('_', 1)[1]) + e; ln = z - p + 1; raw = full >> (tot - 1 - z) & ((1 << ln) - 1)
                    if ty == 0x100: raw = sgn(raw, ln)
                    w[k].append((raw, (raw - off) * res))
                twice += len({y for _, y in w[k]}) > 1
            rows.append({'src': 'canze', 'make': 'Renault', 'model': md, 'req': h if len(h) == 3 else h, 'q': q, 'hex': b.hex()}); want.append(w)
bad = []; nn = 0
for r, w, x in zip(rows, want, ours(rows)):
    for k, v in w.items():
        nn += 1; o = x.get(k)
        if not v or not o or not any(close(o[0], y) or len(o) > 1 and o[0] == x0 for x0, y in v): bad.append((r['model'], r['req'], r['q'], k, v, o))
done('CanZE: საწყისი CSV', nn, bad, f'წყაროში ორნაირად აღწერილი ველი {twice}')

# 3. WiCAN: პასუხს ვყოფთ ნამდვილ CAN კადრებად PCI ბაიტებით და გამოსახულებას უცვლელად ვითვლით
rows, want = [], []; skip = collections.Counter()
veh = collections.defaultdict(list)
for i, mk, md in g.execute("select id,make,model from vehicle where src='wican'"): veh[md].append((i, mk))
J = {}
for f in glob.glob(f'{R}/meatpiHQ_wican-fw/vehicle_profiles/*/*.json'):
    for p in json.load(open(f)).get('pids', []):
        ps = p.get('parameters', {}); ps = ps if isinstance(ps, dict) else {x.get('name'): x.get('expression') for x in ps}
        J.setdefault((p.get('pid') or '').upper().replace(' ', ''), []).append(({k: str(v) for k, v in ps.items() if v}, f))
def frames(b):
    if len(b) <= 7: return bytes([len(b)]) + b
    o = bytes([0x10 | len(b) >> 8, len(b) & 255]) + b[:6]; b = b[6:]; n = 1
    while b: o += bytes([0x20 | n & 15]) + b[:7]; b = b[7:]; n += 1
    return o
def wic(e, c):
    e = e.replace(' ', '')
    e = re.sub(r'\[(S?)B?(\d+):[SB](\d+)\]', lambda m: '%s(%s,%s)' % ('SG' if m[1] else 'UN', m[2], m[3]), e)
    e = re.sub(r'\b([BS])0+(\d)', r'\1\2', e)
    e = re.sub(r'\bB(\d+):(\d)\b', r'(c[\1]>>\2&1)', e); e = re.sub(r'\bS(\d+)\b', r'sgn(c[\1],8)', e); e = re.sub(r'\bB(\d+)\b', r'c[\1]', e)
    val = lambda a, b: bytes(c[i] for i in range(a, b + 1) if len(c) <= 8 or i < 8 or i % 8)
    return eval(e, {'__builtins__': {}, 'c': c, 'sgn': sgn, 'UN': lambda a, b: int.from_bytes(val(a, b), 'big'), 'SG': lambda a, b: int.from_bytes(val(a, b), 'big', signed=True)})
for md, L in veh.items():
    for vid, mk in L:
        for cid, h, q, pri, tst in g.execute('select id,hdr,svc||pid,pri,tst from cmd where vehicle=?', (vid,)).fetchall():
            ks = [k for k, in g.execute('select key from sig where cmd=?', (cid,))]
            for ps, f in [x for pid, v in J.items() if pid[:len(q)] == q and len(pid) <= len(q) + 1 for x in v]:
                if not all(k[3:] in ps for k in ks): continue
                ix = [int(x) for e in ps.values() for x in re.findall(r'[BS](\d+)', e)]; multi = max(ix) > 7; el = len(q) // 2
                n = (max(ix) // 8 + 1) * 7 if multi else 7 - el
                b = bytes(rng.randrange(256) for _ in range(n)); fr = frames(bytes([int(q[:2], 16) + 0x40]) + bytes.fromhex(q[2:]) + b)
                try: w = {k: wic(ps[k[3:]], fr) for k in ks}
                except Exception as x: skip[f'{md} {h} {q}: {next((ps[k[3:]] for k in ks), None)}'] += 1; continue
                rows.append({'src': 'wican', 'id': vid, 'make': mk, 'model': md, 'req': h if len(h) == 3 else (pri or '18') + h + (tst or 'F1'), 'q': q, 'hex': b.hex()}); want.append((f, w))
O = collections.defaultdict(list)
for r, (f, w), x in zip(rows, want, ours(rows)):
    ok = all(k in x and close(x[k][0], v) for k, v in w.items()); O[r['id'], r['req'], r['q']].append((ok, len(w), f.split('profiles/')[1], {k: (x.get(k), v) for k, v in w.items() if k not in x or not close(x[k][0], v)}))
# ერთ ბრძანებას რამდენიმე პროფილი აღწერს: ჩვენი მანქანის პროფილი ერთ-ერთი მათგანია
nn = sum(v[0][1] for v in O.values()); bad = [(k, v[0][2:]) for k, v in O.items() if not any(x[0] for x in v)]
tot = g.execute("select count(*) from cmd join vehicle v on v.id=cmd.vehicle where v.src='wican'").fetchone()[0]
done('WiCAN: გამოსახულებები ნამდვილ კადრებზე', nn, bad, f'შემოწმდა {len(O)} ბრძანება {tot}-დან; ვერ დაითვალა {dict(skip)}')
# 4. ED_BMSdiag: ადგილები პირდაპირ C++ კოდიდან; data[] = კადრების ბაიტები პირველის (PCI) გარეშე
cpp = open(f'{R}/MyLab-odyssey_ED_BMSdiag/ED_BMSdiag/canDiag.cpp', encoding='utf-8', errors='replace').read()
at = lambda pat: int(re.search(pat, cpp)[1]); cells = at(r'ReadCellCapacity\(data,(\d+),CELLCOUNT\)')
three = [int(x) for x in re.search(r'HV_lowcurrent = \(unsigned long\) data\[(\d+)\].*?data\[(\d+)\].*?data\[(\d+)\]', cpp).groups()]
ocv = [int(x) for x in re.search(r'OCVtimer = \(uint16_t\) data\[(\d+)\] \* 256 \+ data\[(\d+)\]', cpp).groups()]
days = at(r'LastMeas_days,data,(\d+),1'); mq = at(r'value,data,(\d+),1\); \s*myBMS->Cap_meas_quality'); cq = at(r'value,data,(\d+),1\); \s*myBMS->Cap_combined_quality')
rows, want = [], []
for t in range(60):
    b = bytes(rng.randrange(256) for _ in range(230)); fr = frames(bytes([0x62, 3, 0x10]) + b)
    dt = bytes(x for i, x in enumerate(fr) if i % 8); w16 = lambda i: dt[i] * 256 + dt[i + 1]
    w = {f'ED_CELL_CAP_{i + 1}': w16(cells + 2 * i) / 360 for i in range(93)}
    w |= {'ED_LOW_CURRENT': dt[three[0]] * 65536 + dt[three[1]] * 256 + dt[three[2]], 'ED_OCV_TIMER': dt[ocv[0]] * 256 + dt[ocv[1]], 'ED_CAP_DAYS': w16(days), 'ED_CAP_MEAS_QUALITY': w16(mq) / 655.35, 'ED_CAP_QUALITY': w16(cq) / 655.35}
    rows.append({'src': 'edbms', 'make': 'smart', 'model': 'Fortwo Electric Drive (451)', 'req': '7E7', 'q': '220310', 'hex': b.hex()}); want.append(w)
    for q, k, m in (('220305', 'ED_CAP_INIT', 1 / 360), ('220309', 'ED_CAP_LOSS', .001)):
        b = bytes(rng.randrange(256) for _ in range(2)); dt = frames(bytes([0x62, 3, int(q[4:], 16)]) + b)[1:]
        rows.append({'src': 'edbms', 'make': 'smart', 'model': 'Fortwo Electric Drive (451)', 'req': '7E7', 'q': q, 'hex': b.hex()}); want.append({k: (dt[3] * 256 + dt[4]) * m})
bad = [(r['q'], k, v, x.get(k)) for r, w, x in zip(rows, want, ours(rows)) for k, v in w.items() if k not in x or not close(x[k][0], v)]
done('ED_BMSdiag: ადგილები C++ კოდიდან', sum(map(len, want)), bad)
# 5. evDash (BMW i3): იგივე ხერხი, რასაც მისი კოდი იყენებს — პასუხი შებრუნებულია და C-ის სტრუქტურად იკითხება
import struct
I3 = {'402B': ('<26xHHh', lambda t: {'EVD_12V_T': t[2] / 10.0, 'EVD_12V_V': t[1] / 4000.0 + 6, 'EVD_12V_A': -(t[0] / 12.5 - 200)}), 'D107': ('<H', lambda t: {'EVD_SPEED': t[0] / 10.0}), 'D85C': ('<b', lambda t: {'EVD_CABIN_T': t[0]}),
      'D96B': ('<H', lambda t: {'EVD_AMBIENT_T': t[0] / 2.0 - 40}), 'DD6C': ('<h', lambda t: {'EVD_COOLANT_T': t[0] / 10.0}), 'DD7B': ('<B', lambda t: {'EVD_SOH': t[0]}), 'DDB4': ('<H', lambda t: {'EVD_HV_V': t[0] / 100.0})}
rows, want = [], []
for q, (fmt, f) in I3.items():
    for t in range(100):
        b = bytes(rng.randrange(256) for _ in range(struct.calcsize(fmt)))
        rows.append({'src': 'evdash', 'make': 'BMW', 'model': 'i3', 'req': '6F1', 'q': '22' + q, 'hex': b.hex()}); want.append(f(struct.unpack(fmt, b[::-1])))
bad = [(r['q'], k, v, x.get(k)) for r, w, x in zip(rows, want, ours(rows)) for k, v in w.items() if k not in x or not close(x[k][0], v)]
done('evDash: BMW i3', sum(map(len, want)), bad)
json.dump(report, open(sys.argv[3], 'w'), ensure_ascii=False, indent=1) if len(sys.argv) > 3 else None
sys.exit(failed)

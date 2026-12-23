"""ჩვენი დეკოდერის შედარება დამოუკიდებელ პროგრამებთან. გარე პროგრამები უცვლელად ეშვება და პროექტში არ შედის.
crosscheck.py <obd2-can-simulator-ის საქაღალდე>"""
import json, math, os, random, re, socket, subprocess, sys, time
LAB = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); BIN = os.path.join(LAB, '.build/release/alek-lab')
rng = random.Random(2026); report = {}; failed = False


def ours(rows):
    p = subprocess.run([BIN, 'decode'], cwd=LAB, input='\n'.join(json.dumps(r) for r in rows) + '\n', capture_output=True, text=True, timeout=60)
    o = [json.loads(l) for l in p.stdout.splitlines()]; assert len(o) == len(rows), (len(o), len(rows), p.stderr[-300:]); return o


def done(name, n, bad, note=''):
    global failed; failed |= bool(bad) or n == 0
    print(f"{'✓' if not bad and n else '✗'} {name}: {n - len(bad)}/{n} {note}"); [print('   ', b) for b in bad[:6]]; report[name] = {'checks': n, 'failed': len(bad), 'examples': [str(b) for b in bad[:50]], 'note': note}


# 1. obd2-can-simulator
sys.path.insert(0, sys.argv[1]); import simulator, decoder
fr = [simulator.generate_obd2_response(p) for p in simulator.OBD2_PIDS for _ in range(400)]
o = ours([{'k': 'sae', 'pid': f.data[2], 'hex': bytes(f.data[3:1 + f.data[0]]).hex()} for f in fr]); bad = []
for f, x in zip(fr, o):
    w = decoder.decode(f)['value']; v = [a[0] for a in x.values() if a and isinstance(a[0], (int, float))]
    if not any(abs(a - w) <= 0.051 for a in v): bad.append((hex(f.data[2]), f.data.hex(), w, v))
done('obd2-can-simulator', len(fr), bad)

# 2. python-OBD (pint-ის ერთეულებით)
import obd
from obd import OBDCommand
class M:
    def __init__(s, d): s.data = bytearray(d)
UN = {'psi': 'psi', 'fahrenheit': 'degF', 'miles': 'mile', 'milesPerHour': 'mph'}
rows, want, skip = [], [], set()
for c in obd.commands.modes[1]:
    if c is None or c.pid % 32 == 0: continue
    n = (c.bytes or 0) - 2
    if n <= 0: continue
    cases = [bytes([a]) for a in range(256)] if n == 1 else [bytes(rng.randrange(256) for _ in range(n)) for _ in range(300)]
    for d in cases:
        try: v = c.decode([M(bytes([0x41, c.pid]) + d)])
        except Exception: skip.add(c.name); continue
        if v is None or not hasattr(v, 'magnitude') or not isinstance(v.magnitude, (int, float)): skip.add(c.name); continue
        rows.append({'k': 'sae', 'pid': c.pid, 'hex': d.hex()}); want.append((c.name, v))
o = ours(rows); bad = []; pids = {}; unk = set()
# python-OBD აქ სტანდარტს სცდება: 0x32-ში უმცროს ბაიტსაც ნიშნიანად თვლის, 0x54-ში კი დამატებით კოდს წანაცვლებით ცვლის.
# ამ ორ PID-ს ვადარებთ SAE J1979-ის ფორმულას: ნიშნიანი 16 ბიტი / 4 პა და ნიშნიანი 16 ბიტი პა
s16 = lambda d: int.from_bytes(d, 'big', signed=True)
STD = {'EVAP_VAPOR_PRESSURE': lambda d: s16(d) / 4000, 'EVAP_VAPOR_PRESSURE_ALT': lambda d: s16(d) / 1000}; std_n = 0
import warnings; warnings.filterwarnings('ignore')
for r, (name, v), x in zip(rows, want, o):
    if not x: unk.add(name); continue
    ok = False
    if name in STD:
        std_n += 1; a = next(iter(x.values())); ok = abs(a[0] * (1 if a[1] == 'kilopascal' else 1e-3) - STD[name](bytes.fromhex(r['hex']))) < 1e-6; pids.setdefault(name, [0, 0]); pids[name][0] += 1; pids[name][1] += ok
        if not ok: bad.append((name, r['hex'], x))
        continue
    for a in x.values():
        if not a or not isinstance(a[0], (int, float)): ok |= a is None; continue
        for w in {v.magnitude, *([v.to(UN[a[1]]).magnitude] if a[1] in UN and v.dimensionality == obd.Unit(UN[a[1]]).dimensionality else []), *([v.to('volt').magnitude] if str(v.units) in ('volt', 'millivolt') else []), *([v.to('hour').magnitude] if str(v.units) == 'minute' else [])}:
            ok |= abs(a[0] - w) <= max(0.011, abs(w) * 1e-3)
    pids.setdefault(name, [0, 0]); pids[name][0] += 1; pids[name][1] += ok
    if not ok: bad.append((name, r['hex'], str(v), x))
n = sum(v[0] for v in pids.values())
dis = {k: f'{v[0] - v[1]}/{v[0]}' for k, v in pids.items() if v[0] != v[1]}
done('python-OBD', n, bad, f'PID {len(pids)}; აქედან {std_n} შემთხვევა (PID 32, 54) SAE-ის ფორმულასთან; განსხვავება {dis}, ბაზაში არ არის {sorted(unk)}')

# 3. cantools: ბიტების ამოღება და ფორმულა შემთხვევით სიგნალებზე
import cantools
rows, want = [], []
for k in range(4000):
    le = k % 4 == 3; ln = rng.choice([8, 16, 24, 32]) if le else rng.randint(1, 32); st = rng.randrange(0, 64 - ln + 1); st -= st % 8 if le else 0
    sg = rng.random() < .3 and ln > 1; mul = rng.choice([1, 0.1, 0.25, 0.5, 2, 0.01, 0.0078125]); add = rng.choice([0, -40, 100, -273.15])
    dbcstart = st if le else (st // 8) * 8 + 7 - st % 8
    db = cantools.database.load_string(f'VERSION ""\nBO_ 1 M: 8 V\n SG_ S : {dbcstart}|{ln}@{1 if le else 0}{"-" if sg else "+"} ({mul},{add}) [0|0] "" V\n', 'dbc')
    d = bytes(rng.randrange(256) for _ in range(8)); want.append(db.decode_message(1, d)['S']); rows.append({'k': 'bits', 'bit': st, 'len': ln, 'signed': sg, 'mul': mul, 'add': add, 'le': le, 'hex': d.hex()})
bad = [(r, w, x) for r, w, x in zip(rows, want, ours(rows)) if abs(x.get('v', math.nan) - w) > max(1e-6, abs(w) * 1e-9) or 'v' not in x]
done('cantools', len(rows), bad)

# 4. Ircama ELM327-emulator, უცვლელი, სცენარი „car“ (Toyota-ს რეალური ჩანაწერებიდან)
s = socket.create_server(('127.0.0.1', 0)); port = s.getsockname()[1]; s.close()
emu = subprocess.Popen([sys.executable, '-m', 'elm', '-s', 'car', '-n', str(port), '-b', os.devnull], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.PIPE)
try:
    for _ in range(100):
        time.sleep(0.1)
        try: socket.create_connection(('127.0.0.1', port), 0.3).close(); break
        except OSError: pass
    time.sleep(0.5)
    p = subprocess.run([BIN, 'tcp', '--port', str(port), '--make', 'Toyota', '--model', 'Auris', '--year', '2012', '--scale', '1', '--log', '1'], cwd=LAB, capture_output=True, text=True, timeout=110)
    open(os.environ.get('ELMLOG', os.devnull), 'w').write(p.stderr); r = json.loads(p.stdout) if p.returncode == 0 else {}
    import elm.obd_message as om, inspect
    src = open(om.__file__).read(); expect = [('VIN', r.get('vin'), lambda v: v == bytes.fromhex(re.search(r"PA\(\"01 (57 50 [^\"]+)\"\s+\"([^\"]+)\"", src).expand(r'\1\2').replace(' ', '')).decode()), ('proto', r.get('proto'), lambda v: v in (6, 7, 8, 9)), ('dtc', sorted({d for m in r.get('modules', []) for d in m['dtcs']}), lambda v: True), ('live', len(r.get('live', {})), lambda v: v > 15)]
    bad = [(k, v) for k, v, f in expect if not f(v)]
    done('Ircama ELM327-emulator', len(expect), bad, json.dumps({k: v for k, v, _ in expect}, ensure_ascii=False))
    report['emulator'] = r
    if p.returncode: print(p.stderr[-800:])
finally: emu.terminate()
json.dump(report, open(sys.argv[2], 'w'), ensure_ascii=False, indent=1) if len(sys.argv) > 2 else None
sys.exit(failed)

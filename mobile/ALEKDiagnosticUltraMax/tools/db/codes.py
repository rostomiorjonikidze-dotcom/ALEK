#!/usr/bin/env python3
"""მარკების ქარხნული კოდები autodiag2-დან (ODbL-1.0 / DbCL-1.0) → AlekVehicles.sqlite: mfr(make, code, name), txt. codes.py <autodiag2 data-src> <AlekVehicles.sqlite> <AlekCore.sqlite>"""
import collections, csv, glob, os, re, sqlite3, sys
from multiprocessing import Pool
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ka_translate as K

# წყაროს საქაღალდე → აპის მარკები. ერთი ჯგუფის მარკა მხოლოდ მაშინ, როცა ძრავა და ბლოკები საერთოა.
MAKES = {'acura': 'Acura', 'audi': 'Audi', 'bmw': 'BMW|Alpina', 'cadillac': 'Cadillac', 'chevrolet': 'Chevrolet', 'chrysler': 'Chrysler', 'dodge': 'Dodge', 'fiat': 'Fiat|Alfa Romeo|Abarth|Lancia', 'ford': 'Ford', 'gmc': 'GMC',
         'honda': 'Honda', 'hyundai': 'Hyundai|Genesis', 'infiniti': 'Infiniti', 'isuzu': 'Isuzu', 'jaguar': 'Jaguar', 'jeep': 'Jeep', 'kia': 'Kia', 'landrover': 'Land Rover', 'lexus': 'Lexus', 'mazda': 'Mazda',
         'mercedes-benz': 'Mercedes-Benz', 'mini': 'MINI', 'mitsubishi': 'Mitsubishi', 'nissan': 'Nissan', 'ram': 'RAM', 'saab': 'Saab', 'subaru': 'Subaru', 'toyota': 'Toyota|Scion', 'volkswagen': 'Volkswagen|SEAT|Škoda|Cupra'}
ABBR = [(re.compile(a), b) for a, b in [
    (r'â€[œ\x9d˜™“”]*\x9d?', '"'), (r"['‘’\"“”]([A-Z])['‘’\"“”]", r'\1'), (r'Accelera\.', 'Accelerator '), (r'\bContr\.', 'Control '), (r'\bTemp\.', 'Temperature '), (r'\bCirc\b\.?', 'Circuit '), (r'\bInj\.', 'Injection '),
    (r'\bSys\.', 'System '), (r'\bPos\.', 'Position '), (r'\bSec\.', 'Secondary '), (r'\bAbs\.(?=Pr)', 'Absolute '), (r'\bTransm\.', 'Transmission '), (r'\bAdd\.', 'Additive '), (r'\bmult\.', 'Multiplicative '),
    (r'\bDifferent\.', 'Differential '), (r'\bVent\.', 'Vent '), (r'\bCompens\.', 'Compensation '), (r'\bCyl\.', 'Cylinder '), (r'(?<=[a-z]),(?=Bank)', ', '), (r'\bBank(?=\d)', 'Bank '), (r'\((?:1998 Rodeo|Includes ?[Hh]ybrid(?: [Mm]odels)?|Hybridodels|Includesybrid Models)\)', ''),
    (r'(?<=[a-z]) - (?=(?:In|Plant)\b)', '-'), (r' {2,}', ' ')]]
TYPO = {'Additve': 'Additive', 'lntake': 'Intake', 'Intermittant': 'Intermittent', 'Meassage': 'Message', 'Electrial': 'Electrical', 'Monitoriing': 'Monitoring', 'Steerin ': 'Steering ', 'Trasmission': 'Transmission', 'circuitmalfunction': 'circuit malfunction', 'btwn': 'between',
        'Inturruption': 'Interruption', 'Malfunctino': 'Malfunction', 'Malfunc-tion': 'Malfunction', 'Malfunctional': 'Malfunction', 'Performace': 'Performance', 'Rsistance': 'Resistance', 'Positon': 'Position', 'Igniction': 'Ignition', 'Contol': 'Control', 'Ouput': 'Output', 'Contorl': 'Control',
        'Elctronic': 'Electronic', 'Occured': 'Occurred', 'Auxillary': 'Auxiliary', 'Camshft': 'Camshaft', 'Compressore': 'Compressor', 'SolenoidLow': 'Solenoid Low', 'CircuitHigh': 'Circuit High', 'CircuitOpen': 'Circuit Open', 'circuithigh': 'circuit high', 'communcation': 'communication', 'Boostere': 'Booster'}


def norm(s):
    for a, b in ABBR:
        s = a.sub(b, s)
    for a, b in TYPO.items():
        s = s.replace(a, b)
    return re.sub(r'\s+([,;.)])', r'\1', re.sub(r'\s+', ' ', s)).strip(' .')


def one(f):
    t = open(f, encoding='utf-8').read()
    c, d = re.search(r"^code: *'?([PCBU][0-9A-F]{4})", t, re.M), re.search(r'^definition: *(.*(?:\n  .*)*)', t, re.M)
    s = re.sub(r'\n +', ' ', d[1]).strip() if d else ''
    s = s[1:-1].replace("''", "'") if s[:1] == "'" == s[-1:] else s[1:-1].replace('\\"', '"') if s[:1] == '"' == s[-1:] and len(s) > 1 else s
    return (f.split('/')[-3], c[1], norm(s)) if c and s else None


def tr(s):
    t, u = K.translate(s)
    return s, '' if u else t, 0 if u else 1


def read(src, pool):
    files = sorted(f for m in MAKES for f in glob.glob(f'{src}/ecu/generic/{m}/codes/*.yml'))
    return [x for x in pool.map(one, files, chunksize=300) if x and 'reserved' not in x[2].lower() and len(x[2]) > 3]


def build(src, vehicles, core):
    with Pool(8) as p:
        rows = read(src, p)
        names = sorted({r[2] for r in rows})
        ka = p.map(tr, names, chunksize=100)
    ids = {e: i for i, e in enumerate(names, 1)}
    c = sqlite3.connect(f'file:{core}?mode=ro', uri=True)
    sae = {k for (k,) in c.execute('select code from dtc')}
    known = {m for (m,) in sqlite3.connect(f'file:{vehicles}?mode=ro', uri=True).execute('select name from make')}
    db = sqlite3.connect(vehicles)
    db.executescript('drop table if exists mfr; drop table if exists txt; create table txt(id integer primary key, en text not null, ka text not null, q int not null); create table mfr(make text, code text, name int, primary key(make, code)) without rowid;')
    db.executemany('insert into txt values(?,?,?,?)', [(ids[e], e, k, q) for e, k, q in ka])
    n, bad = collections.Counter(), set()
    for m, code, s in rows:
        for mk in MAKES[m].split('|'):
            if mk not in known:
                bad.add(mk)
            if code not in sae:
                db.execute('insert or ignore into mfr values(?,?,?)', (mk, code, ids[s])); n[mk] += 1
    # GM-ისა და Toyota-ს C0 კოდები სტანდარტულისგან განსხვავდება (C0035: SAE — მარჯვენა წინა, GM — მარცხენა წინა). GM-ის სია autodiag2-იდანაა (saej2012.2002, „Subfault“-ის გარეშე)
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'data', 'chassis.csv'), encoding='utf-8') as f:
        for r in csv.DictReader(f):
            if r['en'] not in ids:
                ids[r['en']] = len(ids) + 1; db.execute('insert into txt values(?,?,?,1)', (ids[r['en']], r['en'], r['ka']))
            db.execute('update txt set ka=?, q=1 where id=?', (r['ka'], ids[r['en']]))
            for mk in r['make'].split('|'):
                db.execute('insert or replace into mfr values(?,?,?)', (mk, r['code'], ids[r['en']])); n[mk] += 1
    db.execute("insert or replace into meta values('mfr_codes',?)", (str(sum(n.values())),))
    db.commit(); db.execute('analyze'); db.commit(); db.execute('vacuum'); db.close()
    return {'codes': sum(n.values()), 'txt': len(names), 'txt_ka': sum(q for _, _, q in ka), 'makes': dict(n.most_common()), 'unknown_makes': sorted(bad)}


if __name__ == '__main__':
    print(build(*sys.argv[1:4]))

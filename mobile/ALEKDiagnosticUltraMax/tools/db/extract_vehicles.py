"""autodiag2 (ODbL) → stage/vehicles.json: [make, model, version, y1, y2, engine_code, engine_name, fuel, kw, ecm]"""
import sys, os, glob, json, re
from multiprocessing import Pool
import yaml
L = yaml.CSafeLoader
R = sys.argv[1] + '/repos/autodiag2_database/data-src'
FIX = {'Alfa_Romeo': 'Alfa Romeo', 'citroen': 'Citroën', 'Citroen': 'Citroën', 'FIAT': 'Fiat', 'Mercedes': 'Mercedes-Benz', 'Mercedes-Be': 'Mercedes-Benz', 'Volkswagen__VW_': 'Volkswagen',
       'Mini': 'MINI', 'Mg': 'MG', 'Seat': 'SEAT', 'Skoda': 'Škoda', 'Smart': 'smart', 'Ssangyong': 'SsangYong', 'Man': 'MAN', 'Harley': 'Harley-Davidson', 'Harley_Davidso': 'Harley-Davidson',
       'Harley_Davidson': 'Harley-Davidson', 'Rolls_Royce': 'Rolls-Royce', 'International_Tr': 'International', 'Genesis_Motors': 'Genesis', 'Yanmar_BMW': 'Yanmar', 'Massey_Fergus': 'Massey Ferguson',
       'Massey_Ferguson': 'Massey Ferguson', 'Massey': 'Massey Ferguson', 'Chang_An': 'Changan', 'Great_Wall': 'Great Wall', 'Can-Am': 'Can-Am'}
SKIP = {'BMC'}
def eng(f):
    try: d = yaml.load(open(f, encoding='utf-8'), Loader=L) or {}
    except Exception: return None
    n = d.get('name'); n = n[0] if isinstance(n, list) and n else n
    k = os.path.relpath(os.path.dirname(f), R + '/engine')
    return k, [str(d.get('code') or '') , str(n or ''), str(d.get('fuel') or '')]
def veh(f):
    try: d = yaml.load(open(f, encoding='utf-8'), Loader=L) or {}
    except Exception: return []
    p = os.path.relpath(f, R + '/vehicle').split('/')
    if 'versions' not in p: return []
    i = p.index('versions'); mk = p[0]; md = ' '.join(p[1:i]).replace('_', ' ')
    y = str(d.get('year') or ''); ys = [int(q) for q in re.findall(r'(?:19|20)\d\d', y)]
    out = []
    for c in d.get('config') or []:
        c = next(iter(c.values())) if isinstance(c, dict) and len(c) == 1 and isinstance(next(iter(c.values())), dict) else c
        if not isinstance(c, dict): continue
        ecu = c.get('ecu') or {}
        ecm = ''
        if isinstance(ecu, dict):
            for t in ecu.values():
                m = (t or {}).get('model') if isinstance(t, dict) else t
                if m: ecm = str(m).replace('_', ' '); break
        kw = c.get('power_kw')
        out.append([FIX.get(mk, mk.replace('_', ' ')), md, str(d.get('version') or p[i + 1]).replace('_', ' '), min(ys) if ys else None, max(ys) if ys else None, str(c.get('engine') or ''), kw if isinstance(kw, (int, float)) else None, ecm])
    return out
if __name__ == '__main__':
    with Pool(4) as p:
        E = dict(x for x in p.map(eng, glob.glob(R + '/engine/**/def.yml', recursive=True), chunksize=64) if x)
        V = [r for l in p.map(veh, glob.glob(R + '/vehicle/**/*.yml', recursive=True), chunksize=64) for r in l]
    out = []
    for mk, md, ver, a, b, e, kw, ecm in V:
        c, n, fu = E.get(e, ['', '', '']) if e else ['', '', '']
        if not c and e: c = e.split('/')[-1].replace('_', ' ').strip()
        out.append([mk, md, ver, a, b, c, n, fu, kw, ecm])
    u = sorted({tuple(x) for x in out}, key=lambda r: tuple(str(z) for z in r))
    json.dump(u, open(sys.argv[1] + '/stage/vehicles.json', 'w'), ensure_ascii=False)
    print(len(E), len(V), len(u), len({x[0] for x in u}), len({(x[0], x[1]) for x in u}))
    for mk in ('Alfa Romeo', 'smart', 'Peugeot', 'Citroën', 'DS', 'Opel', 'Vauxhall'): 
        z = [x for x in u if x[0] == mk]; print(mk, len(z), len({x[1] for x in z}), z[:2])

"""OBDb signalsets, obdex, Wal33D, autodiag2 -> stage/*.json (მხოლოდ სტრუქტურირება, არაფერი ემატება)"""
import sys, os, glob, json, re, sqlite3, subprocess
from multiprocessing import Pool
import yaml
L = yaml.CSafeLoader
S = sys.argv[1]
MK = {'mercedes-benz': 'Mercedes-Benz', 'land-rover': 'Land Rover', 'alfa-romeo': 'Alfa Romeo', 'aston-martin': 'Aston Martin', 'citroen': 'Citroën', 'skoda': 'Škoda',
      'ds': 'DS', 'mini': 'MINI', 'seat': 'SEAT', 'ram': 'RAM', 'cupra': 'Cupra', 'smart': 'smart', 'vauxhall': 'Vauxhall'}
def split(n):
    for p in sorted(MK, key=len, reverse=True):
        if n.lower().startswith(p + '-'): return MK[p], n[len(p) + 1:]
    a, _, b = n.partition('-'); return a, b
def repo(d):
    n = os.path.basename(d); mk, md = split(n)
    r = {'repo': n, 'make': mk, 'model': md.replace('-', ' '), 'commit': subprocess.run(['git', '-C', d, 'rev-parse', '--short', 'HEAD'], capture_output=True, text=True).stdout.strip(), 'gens': [], 'cmds': [], 'ecu': []}
    g = d + '/generations.yaml'
    if os.path.exists(g):
        try:
            for x in (yaml.load(open(g, encoding='utf-8'), Loader=L) or {}).get('generations') or []:
                r['gens'].append([str(x.get('name')), x.get('start_year'), x.get('end_year')])
        except Exception as e: r['gerr'] = str(e)[:80]
    for f in sorted(glob.glob(d + '/signalsets/v3/*.json')):
        j = json.load(open(f, encoding='utf-8')); b = os.path.basename(f)[:-5]
        for c in j.get('commands') or []: c['_set'] = b; r['cmds'].append(c)
        r['ecu'] += j.get('ecu') or []
    r['tests'] = len(glob.glob(d + '/tests/test_cases/*/commands/*.yaml')); r['years'] = sorted(os.path.basename(x) for x in glob.glob(d + '/tests/test_cases/*') if os.path.isdir(x))
    return r
def obdex(f):
    o = []
    for x in yaml.load(open(f, encoding='utf-8'), Loader=L) or []:
        o.append(x)
    return o
if __name__ == '__main__':
    seen = {}; dirs = []
    for d in sorted(glob.glob(S + '/obdb/*')):
        k = os.path.basename(d).lower()
        if k not in seen: seen[k] = 1; dirs.append(d)
    with Pool(4) as p:
        R = p.map(repo, dirs, chunksize=8)
        X = [e for l in p.map(obdex, sorted(glob.glob(S + '/repos/foerbsnavi_obdex/data/generic/*.yaml')), chunksize=1) for e in l]
    json.dump(R, open(S + '/stage/obdb.json', 'w'), ensure_ascii=False); json.dump(X, open(S + '/stage/obdex.json', 'w'), ensure_ascii=False, default=str)
    c = sqlite3.connect(S + '/repos/Wal33D_dtc-database/data/dtc_codes.db')
    json.dump(c.execute("select code,manufacturer,description,is_generic from dtc_definitions where locale='en'").fetchall(), open(S + '/stage/wal.json', 'w'))
    print(len(R), 'repos', sum(len(r['cmds']) for r in R), 'cmds', len(X), 'obdex', X[0].keys())
    print({k: (v if len(str(v)) < 300 else str(v)[:300]) for k, v in X[len(X)//2].items()})

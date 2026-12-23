"""PSA-RE (Apache-2.0) diag/ + cars/ + nodes/ -> stage/psa.json
მხოლოდ წაკითხვის მონაცემები: security keys, routines და ioctls განზრახ არ იღება."""
import sys, os, glob, json, re
from multiprocessing import Pool
import yaml
L = yaml.CSafeLoader
SRC = sys.argv[1]; OUT = sys.argv[2]
def en(d):
    if isinstance(d, dict): return (d.get('en') or d.get('fr') or '').strip()
    return (str(d) if d is not None else '').strip()
def pos(b):
    # '1.7-2.0' -> (bit offset from first data byte, length)
    m = re.match(r'^(\d+)\.(\d)(?:-(\d+)\.(\d))?$', str(b).strip())
    if not m: return None
    a = (int(m[1]) - 1) * 8 + (7 - int(m[2]))
    if m[3] is None: return a, 1
    e = (int(m[3]) - 1) * 8 + (7 - int(m[4]))
    return (a, e - a + 1) if e >= a else None
def ident(path):
    y = yaml.load(open(path, encoding='utf-8'), Loader=L)
    is_did = 'did' in y
    out = {'svc': 0x22 if is_did else 0x21, 'id': y.get('did', y.get('lid')), 'name': en(y.get('display_name')), 'kind': y.get('kind'),
           'access': y.get('access'), 'len': y.get('length'), 'sig': [], 'skip': 0}
    for n, p in (y.get('params') or {}).items():
        if not isinstance(p, dict): continue
        ps = pos(p.get('bits', ''))
        if ps is None: out['skip'] += 1; continue
        vals = p.get('values')
        out['sig'].append({'n': en(p.get('comment')) or en(p.get('display_name')) or n.replace('_', ' ').capitalize(), 'k': n, 'o': ps[0], 'l': ps[1],
            't': p.get('type'), 'f': p.get('factor'), 'a': p.get('offset'), 'u': p.get('units'), 'min': p.get('min'), 'max': p.get('max'),
            'inv': p.get('invalid'), 'le': p.get('byte_order') == 'little_endian',
            'v': {str(k): en(v) for k, v in vals.items()} if isinstance(vals, dict) else None})
    return out
def ecu(d):
    a, node, model = d.split('/')[-3:]
    y = yaml.load(open(d + '/ecu.yml', encoding='utf-8'), Loader=L)
    o = {'arch': a, 'node': node, 'model': model, 'name': en(y.get('display_name')), 'protocols': y.get('protocols'), 'services': y.get('services'),
         'addr': [{k: v for k, v in x.items() if k not in ('comment', 'security_access')} for x in y.get('addressing') or []],
         'ident': {k: v for k, v in (y.get('identification') or {}).items() if k != 'comment'}, 'cars': y.get('cars') or [],
         'parts': sorted({str(p) for v in (y.get('variants') or {}).values() for p in (v or {}).get('parts', [])}),
         'part_cars': {str(p): (v or {}).get('cars', []) for v in (y.get('variants') or {}).values() for p in (v or {}).get('parts', []) if (v or {}).get('cars')}}
    o['ids'] = [ident(f) for f in sorted(glob.glob(d + '/dids/*.yml') + glob.glob(d + '/lids/*.yml'))]
    o['dtc'] = []; o['ft'] = {}
    if os.path.exists(d + '/dtcs.yml'):
        z = yaml.load(open(d + '/dtcs.yml', encoding='utf-8'), Loader=L) or {}
        o['ft'] = {str(k): en(v) for k, v in (z.pop('failure_types', None) or {}).items()}
        for c, v in z.items():
            if not isinstance(v, dict): continue
            o['dtc'].append({'c': c, 'raw': str(v.get('raw', '')), 'n': en(v.get('display_name')), 'ft': {str(k): en(x) for k, x in (v.get('failure_types') or {}).items()}})
    return o
def car(f):
    y = yaml.load(open(f, encoding='utf-8'), Loader=L)
    names = {c: (v if isinstance(v, list) else [v]) for c, v in y['codes'].items()}
    return {'code': os.path.basename(f)[:-4], 'names': names, 'brand': y.get('brand', []), 'years': y.get('years'), 'platform': y.get('platform'),
            'versions': {k: {'arch': v.get('architecture'), 'years': v.get('years'), 'nodes': v.get('nodes'), 'opt': v.get('optional') or v.get('optional_nodes')} for k, v in (y.get('versions') or {}).items()}}
if __name__ == '__main__':
    with Pool(4) as p:
        ecus = p.map(ecu, [os.path.dirname(x) for x in sorted(glob.glob(SRC + '/diag/*/*/*/ecu.yml'))], chunksize=4)
        cars = p.map(car, sorted(glob.glob(SRC + '/cars/*.yml')))
    nodes = {}
    for f in sorted(glob.glob(SRC + '/nodes/*.yml')):
        y = yaml.load(open(f, encoding='utf-8'), Loader=L)
        nodes[os.path.basename(f)[:-4]] = {k: {'name': en(v.get('name')), 'comment': en(v.get('comment')), 'alt': v.get('alt'), 'diag': v.get('diag')} for k, v in y.items() if isinstance(v, dict)}
    arch = {f"{a}.{v}": {'parent': x.get('parent'), 'years': x.get('years')} for a, vs in yaml.load(open(SRC + '/architectures.yml', encoding='utf-8'), Loader=L).items() for v, x in vs.items()}
    json.dump({'ecus': ecus, 'cars': cars, 'nodes': nodes, 'arch': arch}, open(OUT, 'w'), ensure_ascii=False)
    print(len(ecus), 'ecu', len(cars), 'cars', sum(len(e['ids']) for e in ecus), 'ids', sum(len(i['sig']) for e in ecus for i in e['ids']), 'signals', sum(i['skip'] for e in ecus for i in e['ids']), 'skipped', sum(len(e['dtc']) for e in ecus), 'dtc')

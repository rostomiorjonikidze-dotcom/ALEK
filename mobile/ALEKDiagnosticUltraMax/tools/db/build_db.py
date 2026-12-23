#!/usr/bin/env python3
"""stage/*.json → AlekCore.sqlite (CC0/MIT/Apache-2.0), AlekSignals.sqlite (CC BY-SA 4.0, OBDb), AlekVehicles.sqlite (ODbL, autodiag2)"""
import collections, glob, json, os, re, sqlite3, sys
from multiprocessing import Pool
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ka_translate as K
import tables_ka as T
import units

S, OUT = sys.argv[1], sys.argv[2]
G = lambda n: json.load(open(f'{S}/stage/{n}.json'))
RX = [(re.compile(a, re.I), b) for a, b in [
    (r'^O2S Output Voltage Bank (\d), Sensor (\d)$', r'ჟანგბადის სენსორის ძაბვა (ბანკი \1, სენსორი \2)'),
    (r'^SHRTFT associated with O2S(\d)(\d)$', r'მოკლევადიანი კორექცია სენსორით (ბანკი \1, სენსორი \2)'),
    (r'^Lambda value, Equivalence Ratio Bank (\d), Sensor (\d)$', r'ლამბდა (ბანკი \1, სენსორი \2)'),
    (r'^Wide Range O2S Voltage, O2 Sensor Bank (\d), Sensor (\d)$', r'ფართოზოლოვანი სენსორის ძაბვა (ბანკი \1, სენსორი \2)'),
    (r'^Wide Range O2S Current, O2 Sensor Bank (\d), Sensor (\d)$', r'ფართოზოლოვანი სენსორის დენი (ბანკი \1, სენსორი \2)'),
    (r'^[0O]2S Bank (\d), Sensor (\d) present$', r'ჟანგბადის სენსორი აყენია (ბანკი \1, სენსორი \2)'),
    (r'^(.+?) monitoring ready$', '{0} — მონიტორი მზადაა'), (r'^(.+?) monitoring completed$', '{0} — მონიტორი დასრულებულია'),
    (r'^(.+?) monitoring (?:enabled|supported)$', '{0} — მონიტორი აქტიურია'), (r'^(.+?) supported\??$', '{0} — მხარდაჭერილია'),
]]


def tr(s):
    for rx, r in RX:
        m = rx.match(s)
        if m:
            if '{0}' in r:
                t, u = K.translate(m.group(1))
                return s, r.replace('{0}', t), 0 if u else 1
            return s, m.expand(r), 1
    t, u = K.translate(s)
    return s, ('' if u else t), 0 if u else 1


class Txt:
    def __init__(self):
        self.ids = {}

    def __call__(self, s):
        s = (s or '').strip()
        return self.ids.setdefault(s, len(self.ids) + 1)

    def dump(self, db, pool):
        rows = pool.map(tr, list(self.ids), chunksize=200)
        db.execute('create table txt(id integer primary key, en text not null, ka text not null, q int not null)')
        db.executemany('insert into txt values(?,?,?,?)', [(self.ids[e], e, k, q) for e, k, q in rows])
        return sum(r[2] for r in rows), len(rows)


def fresh(name):
    p = f'{OUT}/{name}'
    if os.path.exists(p):
        os.remove(p)
    db = sqlite3.connect(p)
    db.executescript('pragma page_size=4096; pragma journal_mode=off; pragma synchronous=off; create table meta(k text primary key, v text) without rowid;')
    return db


def finish(db, meta):
    db.executemany('insert into meta values(?,?)', [(k, str(v)) for k, v in meta.items()])
    db.commit()
    db.execute('analyze')
    db.commit()
    db.execute('vacuum')
    db.close()


MAKES = {'ACURA': 'Acura', 'BMW': 'BMW', 'GM': 'GM', 'GMC': 'GMC', 'CHEVY': 'Chevrolet', 'MERCEDES': 'Mercedes-Benz', 'VW': 'Volkswagen', 'MINI': 'MINI', 'KIA': 'Kia'}


def core(pool):
    db = fresh('AlekCore.sqlite')
    db.executescript('''
    create table dtc(code text primary key, en text, ka text, sev int, mil int, limp int, comp text, causes text, sym text, rel text, diff int) without rowid;
    create table cause(id integer primary key, ka text, act text); create table symptom(id integer primary key, ka text);
    create table dtc_mfr(code text, make text, en text, ka text, primary key(code, make)) without rowid;
    create table ftb(id integer primary key, ka text);
    create table make_ecu(make text, req int, resp int, ext int, type text, name text, zone text, src text);
    create table ecu_type(id text primary key, ka text, zone text) without rowid;
    create table psa_ecu(id integer primary key, node text, model text, arch text, en text, ka text, zone text, ident int, pos0 int, pos1 int);
    create table psa_addr(ecu int, req int, resp int, proto text, bus text, primary key(ecu, req, resp, proto)) without rowid;
    create table psa_part(part text, ecu int, primary key(part, ecu)) without rowid;
    create table psa_cmd(id integer primary key, ecu int, svc int, did int, len int, name int, kind text);
    create table psa_sig(id integer primary key, cmd int, key text, name int, o int, l int, t text, f real, a real, unit text, mn real, mx real, inv text, le int, map int);
    create table psa_map(id integer primary key, v text);
    create table psa_dtc(ecu int, code text, raw text, name int, ft int, primary key(ecu, raw)) without rowid;
    create table psa_ft(id integer primary key, v text);
    create table psa_car(id integer primary key, code text, brand text, name text, platform text, y0 int, y1 int, arch text);
    create table psa_node(car int, node text, net text, opt int, primary key(car, node)) without rowid;
    create table psa_ecu_car(ecu int, code text, primary key(ecu, code)) without rowid;
    ''')
    X = G('obdex')
    CR = [(re.compile(a, re.I), i) for i, (a, _, _) in enumerate(T.CAUSES)]
    YR = [(re.compile(a, re.I), i) for i, (a, _) in enumerate(T.SYMPTOMS)]
    other = len(T.CAUSES)
    db.executemany('insert into cause values(?,?,?)', [(i, b, c) for i, (_, b, c) in enumerate(T.CAUSES)] + [(other, *T.CAUSE_OTHER)])
    db.executemany('insert into symptom values(?,?)', [(i, b) for i, (_, b) in enumerate(T.SYMPTOMS) if b] + [(len(T.SYMPTOMS), T.MIL_SYMPTOM)])
    titles = dict((e, (k, q)) for e, k, q in pool.map(tr, sorted({x['title']['en'] for x in X}), chunksize=200))
    comps = dict((e, (k, q)) for e, k, q in pool.map(tr, sorted({c for x in X for c in x.get('affected_components') or []}), chunksize=200))
    LK = {'high': 3, 'medium': 2, 'low': 1}
    rows, qfull = [], 0
    for x in X:
        en = x['title']['en']
        ka, q = titles[en]
        qfull += q
        cs = {}
        for c in x.get('common_causes') or []:
            t = c['label']['en']
            i = next((i for r, i in CR if r.search(t)), other)
            cs[i] = max(cs.get(i, 0), LK.get(c.get('likelihood'), 1))
        sy = []
        f = x.get('flags') or {}
        if f.get('mil'):
            sy.append(len(T.SYMPTOMS))
        for s in x.get('symptoms') or []:
            i = next((i for r, i in YR if r.search(s['en'])), None)
            if i is not None and T.SYMPTOMS[i][1] and i not in sy:
                sy.append(i)
        low = en.lower()
        crit = re.search(r'misfire|overheat|over temperature|oil pressure|brake|abs |stability|steer|airbag|frontal|deploy|pretension|squib|restraint|isolation|insulation|interlock|contactor|crankshaft position|crash', low)
        strong = re.search(r'throttle|pedal|fuel rail|fuel pressure|injector|injection|turbo|boost|crank|camshaft|ignition coil|transmission|gear|clutch|torque|control module|ecm|pcm|lost communication|motor|inverter|battery|converter|coolant|pump|voltage|starter|fuel cut', low)
        cont = re.search(r'intermittent|heater|catalyst|evap|lamp|emission|ambient|reductant quality|air quality|humidity|cabin|a/c|fan speed|too many|calibration memory', low)
        sev = 3 if (crit and not (cont and not strong)) or (f.get('limp_mode_possible') and strong and not cont) else 2
        if not f.get('mil') and not crit and not f.get('limp_mode_possible'):
            sev = 1 if x['category'] in ('body',) and not crit else 2
        cp = [comps[c][0] for c in x.get('affected_components') or [] if comps[c][1]]
        cp = list(dict.fromkeys(cp))[:5]
        d = {'easy': 1, 'moderate': 2, 'medium': 2, 'hard': 3, 'difficult': 3, 'expert': 3}.get((x.get('repair') or {}).get('difficulty'), 2)
        rows.append((x['code'], en, T.DTC_KA.get(x['code']) or ka or generic_title(x['code']), sev, int(bool(f.get('mil'))), int(bool(f.get('limp_mode_possible'))), '|'.join(cp),
                     ','.join('%d:%d' % z for z in sorted(cs.items(), key=lambda z: -z[1])), ','.join(map(str, sy)), ','.join(x.get('related_codes') or []), d))
    db.executemany('insert into dtc values(?,?,?,?,?,?,?,?,?,?,?)', rows)
    W = G('wal')
    wt = dict((e, (k, q)) for e, k, q in pool.map(tr, sorted({w[2] for w in W}), chunksize=200))
    m = {}
    for c, mk, d, g in W:
        if g or mk.upper() == 'GENERIC':
            continue
        m[(c, MAKES.get(mk.upper(), mk.title()))] = (d, wt[d][0])
    db.executemany('insert into dtc_mfr values(?,?,?,?)', [(c, mk, d, k) for (c, mk), (d, k) in m.items()])
    db.executemany('insert into ftb values(?,?)', T.FTB.items())
    db.executemany('insert into ecu_type values(?,?,?)', [(k, *v) for k, v in T.ECU_TYPES.items()])
    # opendbc (MIT) – ბლოკების მისამართები
    ME = {}
    OD = {'chrysler': ['Chrysler', 'Dodge', 'Jeep', 'RAM', 'Fiat'], 'toyota': ['Toyota', 'Lexus'], 'honda': ['Honda', 'Acura'], 'hyundai': ['Hyundai', 'Kia', 'Genesis'], 'volkswagen': ['Volkswagen', 'Audi', 'SEAT', 'Škoda', 'Cupra'],
          'ford': ['Ford', 'Lincoln'], 'mazda': ['Mazda'], 'nissan': ['Nissan', 'Infiniti'], 'subaru': ['Subaru']}
    for d, mks in OD.items():
        for f in glob.glob(f'{S}/repos/commaai_opendbc/opendbc/car/{d}/*.py'):
            for ty, a, ext in re.findall(r'\(Ecu\.([a-zA-Z]+), (0x[0-9a-f]+), (None|0x[0-9a-f]+)\)', open(f).read()):
                a = int(a, 16)
                if a in (0x7d0, 0x7e4) and ty in ('debug',):
                    continue
                if a > 0x7ff:
                    r = 0x18DAF100 | ((a >> 8) & 0xff)
                elif d == 'volkswagen' and a < 0x7e0:
                    r = a + 0x6a
                elif d == 'nissan' and a < 0x7e0:
                    r = a + 0x20
                elif d == 'chrysler' and a < 0x7e0:
                    r = a - 0x280       # CHRYSLER_RX_OFFSET
                else:
                    r = a + 8
                for mk in mks:
                    ME.setdefault((mk, a, None if ext == 'None' else int(ext, 16)), (r, ty, 'opendbc'))
    # smart ED/EQ მისამართები (OVMS3, MIT)
    for a, r, ty in [(0x7E0, 0x7E8, 'engine'), (0x7E7, 0x7EF, 'battery'), (0x79B, 0x7BB, 'battery'), (0x745, 0x765, 'bodyControl'), (0x743, 0x763, 'cluster'), (0x74D, 0x76D, 'gateway'), (0x7E4, 0x7EC, 'motor'), (0x792, 0x793, 'charger')]:
        ME.setdefault(('smart', a, None), (r, ty, 'ovms3'))
    db.executemany('insert into make_ecu values(?,?,?,?,?,?,?,?)', [(mk, a, r, e, ty, *(T.ECU_TYPES.get(ty) or T.ECU_TYPES['other']), src) for (mk, a, e), (r, ty, src) in ME.items()])
    # PSA-RE
    P = G('psa')
    zone = {n: z for z, ns in T.PSA_ZONE.items() for n in ns.split()}
    X = Txt()
    maps, fts = {}, {}
    vals = sorted({v for e in P['ecus'] for d in e['ids'] for g in d['sig'] if g['v'] for v in g['v'].values() if isinstance(v, str)} | {v for e in P['ecus'] for d in e['dtc'] for v in (d.get('ft') or {}).values()} | {v for e in P['ecus'] for v in e['ft'].values()})
    vt = dict((e, k or '') for e, k, q in pool.map(tr, vals, chunksize=200))
    names = sorted({re.sub(r'\s*\([A-Z0-9_]+\)$', '', e['name']) for e in P['ecus']})
    nt = dict((e, k or e) for e, k, q in pool.map(tr, names))
    cid = sid = 0
    st = collections.Counter()

    def jid(d, table):
        j = json.dumps(d, ensure_ascii=False, separators=(',', ':'), sort_keys=True)
        return table.setdefault(j, len(table) + 1)
    for i, e in enumerate(P['ecus'], 1):
        base = re.sub(r'\s*\([A-Z0-9_]+\)$', '', e['name'])
        rq = (e['ident'] or {}).get('request') or ''
        pos = str((e['ident'] or {}).get('part_number') or '')
        a, _, b = pos.partition('-')
        p0 = int(float(a.split('.')[0])) if a else None
        p1 = int(float(b.split('.')[0])) if b else None
        ident = int(rq.replace(' ', ''), 16) if re.fullmatch(r'[0-9A-Fa-f ]+', rq) else None
        db.execute('insert into psa_ecu values(?,?,?,?,?,?,?,?,?,?)', (i, e['node'], e['model'], e['arch'], base, nt[base], zone.get(e['node'], 'other'), ident, p0, p1))
        for ad in e['addr']:
            db.execute('insert or ignore into psa_addr values(?,?,?,?,?)', (i, ad.get('request_id'), ad.get('response_id'), 'UDS' if ad.get('protocol') == 'UDS' else 'KWP', ad.get('bus')))
        db.executemany('insert or ignore into psa_part values(?,?)', [(p, i) for p in e['parts']])
        db.executemany('insert or ignore into psa_ecu_car values(?,?)', [(i, c) for c in e['cars']])
        for d in e['ids']:
            if 'read' not in d['access']:
                st['write_only_skipped'] += 1
                continue
            sg = [g for g in d['sig'] if g['t'] and not re.match(r'(?i)repeated block|spare|unused|reserved$', g['n'] or '')]
            if not sg:
                st['empty_skipped'] += 1
                continue
            cid += 1
            db.execute('insert into psa_cmd values(?,?,?,?,?,?,?)', (cid, i, d['svc'], d['id'], d['len'], X(d['name']), d['kind']))
            for g in sg:
                sid += 1
                mp = None
                if g['v']:
                    mp = jid({str(k): (vt.get(v) or v) for k, v in g['v'].items() if isinstance(v, str)}, maps)
                un = g['u']
                if un and un not in T.PSA_UNITS:
                    st['unit_unknown'] += 1
                db.execute('insert into psa_sig values(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)', (sid, cid, g['k'], X(g['n']), g['o'], g['l'], g['t'], g['f'], g['a'], T.PSA_UNITS.get(un, '') if un else '', num(g['min']), num(g['max']),
                                                                                    (g['inv'] if isinstance(g['inv'], str) else json.dumps(g['inv'])) if g['inv'] else None, int(bool(g['le'])), mp))
        for d in e['dtc']:
            ft = dict(e['ft'])
            ft.update(d.get('ft') or {})
            f = jid({k: vt.get(v) or '' for k, v in ft.items() if vt.get(v)}, fts) if ft else None
            db.execute('insert or ignore into psa_dtc values(?,?,?,?,?)', (i, d['c'], d['raw'], X(d['n']), f))
    db.executemany('insert into psa_map values(?,?)', [(i, j) for j, i in maps.items()])
    db.executemany('insert into psa_ft values(?,?)', [(i, j) for j, i in fts.items()])
    car = 0
    BR = {'citroen': 'Citroën', 'peugeot': 'Peugeot', 'ds': 'DS', 'opel': 'Opel', 'vauxhall': 'Vauxhall', 'fiat': 'Fiat', 'toyota': 'Toyota', 'mitsubishi': 'Mitsubishi'}
    yr = lambda s: ([int(q) for q in re.findall(r'(?:19|20)\d\d', str(s or ''))] + [None, None])[:2]
    for c in P['cars']:
        nm = []
        for v in c['names'].values():
            nm += v
        byb = collections.OrderedDict()
        for n in nm:
            n = re.sub(r'\s*\((?:VAN|CAN|NEW)\)$', '', n).strip()
            b, _, r = n.partition(' ')
            byb.setdefault((BR.get(b.lower(), b.title()), r.strip()), 1)
        for (b, r) in byb:
            for vk, v in c['versions'].items():
                car += 1
                y = yr(v.get('years') or c['years'])
                if y[1] is None and '-' in str(v.get('years') or c['years'] or ''):
                    y[1] = None
                db.execute('insert into psa_car values(?,?,?,?,?,?,?,?)', (car, c['code'], b, r, c.get('platform'), y[0], y[1], v.get('arch')))
                opt = set(v.get('opt') or [])
                for net, ns in (v.get('nodes') or {}).items():
                    db.executemany('insert or ignore into psa_node values(?,?,?,?)', [(car, n, net, int(n in opt)) for n in ns])
    full, tot = X.dump(db, pool)
    db.executescript('create index psa_cmd_ecu on psa_cmd(ecu); create index psa_sig_cmd on psa_sig(cmd); create index psa_addr_req on psa_addr(req, resp); create index make_ecu_m on make_ecu(make); create index psa_car_b on psa_car(brand);')
    q = lambda s: db.execute(s).fetchone()[0]
    meta = {'schema': 1, 'dtc': len(rows), 'dtc_ka': qfull, 'dtc_mfr': len(m), 'psa_ecu': len(P['ecus']), 'psa_dtc': q('select count(*) from psa_dtc'), 'psa_cmd': cid, 'psa_sig': sid, 'psa_part': q('select count(*) from psa_part'),
            'psa_txt': tot, 'psa_txt_ka': full, 'psa_car': car, 'license': 'obdex CC0-1.0 | Wal33D/dtc-database MIT | prototux/PSA-RE Apache-2.0 | commaai/opendbc MIT | OVMS3 MIT', **{k: v for k, v in st.items()}}
    finish(db, meta)
    return meta


def num(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None


def generic_title(code):
    return {'P': 'ძალოვანი აგრეგატის შეცდომა', 'C': 'სავალი ნაწილის შეცდომა', 'B': 'კუზოვის სისტემის შეცდომა', 'U': 'საკომუნიკაციო ქსელის შეცდომა'}[code[0]]


PATHKA = {}


def signals(pool):
    db = fresh('AlekSignals.sqlite')
    db.executescript('''
    create table vehicle(id integer primary key, make text, model text, repo text, rev text, ncmd int, nsig int, ntest int, y0 int, y1 int);
    create table gen(vehicle int, name text, y0 int, y1 int);
    create table ecu_addr(vehicle int, hdr text, rax text, eax text, pri text, type text, n int, svc int);
    create table cmd(id integer primary key, vehicle int, hdr text, rax text, eax text, svc text, pid text, pri text, tst text, tmo text, din text, dout text, fcm1 int, proto text, f0 int, f1 int, fy text, freq real, setname text);
    create table sig(id integer primary key, cmd int, key text, name int, path int, bix int, len int, mul real, div real, ad real, mn real, mx real, nmin real, nmax real, sign int, blsb int, unit int, map int, metric int);
    create table map(id integer primary key, v text); create table unit(id integer primary key, key text, ka text, dec int); create table path(id integer primary key, en text, ka text); create table metric(id integer primary key, key text);
    ''')
    R = G('obdb')
    sae = json.load(open(f'{S}/repos/OBDb_SAEJ1979/signalsets/v3/default.json'))
    for c in sae['commands']:
        c['_set'] = 'default'
    R = [{'repo': 'SAEJ1979', 'make': '*', 'model': 'SAE J1979', 'commit': '8d89d2f', 'gens': [], 'cmds': sae['commands'], 'ecu': [], 'tests': 0, 'years': []}] + R
    X = Txt()
    maps, units, paths, mets = {}, {}, {}, {}
    en = sorted({m.get('description') or m.get('value') or '' for r in R for c in r['cmds'] for g in c['signals'] for m in (g['fmt'].get('map') or {}).values()})
    vt = dict((e, T.SAE_ENUM.get(e) or k or '') for e, k, q in pool.map(tr, en, chunksize=100))
    ci = si = 0
    fixes = []
    override = {}
    for vi, r in enumerate(R):
        yi = lambda y: int(re.search(r'\d{4}', str(y)).group()) if re.search(r'\d{4}', str(y or '')) else None
        r['gens'] = [[g[0], yi(g[1]), yi(g[2])] for g in r['gens']]
        ys = [y for g in r['gens'] for y in (g[1], g[2]) if y] + [int(y) for y in r.get('years') or [] if y.isdigit()]
        ns = sum(len(c['signals']) for c in r['cmds'])
        db.execute('insert into vehicle values(?,?,?,?,?,?,?,?,?,?)', (vi, r['make'], r['model'], r['repo'], r['commit'], len(r['cmds']), ns, r['tests'], min(ys) if ys else None, max(ys) if ys else None))
        db.executemany('insert into gen values(?,?,?,?)', [(vi, *g) for g in r['gens']])
        et = {}
        for e in r.get('ecu') or []:
            et[((e.get('hdr') or '').upper(), (e.get('eax') or '').upper())] = e.get('type')
        used = collections.OrderedDict()
        for c in r['cmds']:
            (svc, pid), = list(c['cmd'].items())[:1]
            fl = c.get('filter') or {}
            ci += 1
            h, rx, ex = (c.get('hdr') or '').upper(), (c.get('rax') or '').upper(), (c.get('eax') or '').upper()
            k = (h, rx, ex, c.get('pri'))
            u = used.setdefault(k, [0, collections.Counter()])
            u[0] += 1
            u[1][svc] += 1
            fy = ','.join(map(str, fl.get('years') or [])) or None
            st = c.get('_set')
            f0, f1 = fl.get('from'), fl.get('to')
            if st and st != 'default' and f0 is None and f1 is None:
                m = re.match(r'(\d{4})-(\d{4})', st)
                if m:
                    f0, f1 = int(m.group(1)), int(m.group(2))
            db.execute('insert into cmd values(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)', (ci, vi, h, rx or None, ex or None, svc, pid.upper(), c.get('pri'), c.get('tst'), c.get('tmo'), c.get('din'), c.get('dout'), int(bool(c.get('fcm1'))), c.get('proto'), f0, f1, fy, c.get('freq'), st if st != 'default' else None))
            for gi, g in enumerate(c['signals']):
                f = g['fmt']
                si += 1
                ad = f.get('add')
                if vi == 0 and pid.upper() == '5D' and ad != -210:
                    fixes.append(('SAE 5D add', ad, -210))
                    ad = -210
                    f = dict(f, min=-210, max=301.992)
                # smart ED: ნედლი მნიშვნელობა 10 As-ია. ED_BMSdiag და OVMS3 ერთნაირად 360-ზე ყოფს (52 Ah ბატარეა), OBDb — 3600-ზე
                if g['id'].startswith('FORTWO_ED_CAP_AS_') and f.get('div') == 3600:
                    fixes.append((g['id'], 3600, 360))
                    f = dict(f, div=360, max=65535 / 360)      # ზღვარიც 10-ჯერ მცირე იყო
                nid = X(g['name'])
                if vi == 0:
                    t = T.SAE.get('%s:%d' % (pid.upper(), gi)) or T.SAE.get(g['id'])
                    if t:
                        nm = g['name'] + '\u200b'
                        nid = X(nm)
                        override[nid] = (g['name'], t)
                mp = None
                if f.get('map'):
                    j = json.dumps({k: (vt.get(m.get('description') or m.get('value') or '') or m.get('description') or m.get('value') or '') for k, m in f['map'].items()}, ensure_ascii=False, separators=(',', ':'), sort_keys=True)
                    mp = maps.setdefault(j, len(maps) + 1)
                un = f.get('unit') or 'unknown'
                ui = units.setdefault(un, len(units) + 1)
                pt = g.get('path') or ''
                pi = paths.setdefault(pt, len(paths) + 1)
                me = g.get('suggestedMetric')
                mi = mets.setdefault(me, len(mets) + 1) if me else None
                db.execute('insert into sig values(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)', (si, ci, g['id'], nid, pi, f.get('bix') or 0, f['len'], f.get('mul'), f.get('div'), ad, f.get('min'), f.get('max'), f.get('nullmin'), f.get('nullmax'), int(bool(f.get('sign'))), int(bool(f.get('blsb'))), ui, mp, mi))
        for (h, rx, ex, pri), (n, sv) in used.items():
            db.execute('insert into ecu_addr values(?,?,?,?,?,?,?,?)', (vi, h, rx or None, ex or None, pri, et.get((h, ex)) or et.get((h, '')), n, int(sv.most_common(1)[0][0], 16)))
    # SAE სახელების პირდაპირი ქართული
    full, tot = X.dump(db, pool)
    db.executemany('update txt set en=?, ka=?, q=1 where id=?', [(a, b, i) for i, (a, b) in override.items()])
    db.executemany('insert into map values(?,?)', [(i, j) for j, i in maps.items()])
    db.executemany('insert into unit values(?,?,?,?)', [(i, u, *(T.UNITS.get(u) or ('', 2))) for u, i in units.items()])
    pk = lambda p: '.'.join(PATH_KA.get(q, tr(q)[1] or q) for q in p.split('.')) if p else 'სხვა'
    db.executemany('insert into path values(?,?,?)', [(i, p, pk(p)) for p, i in paths.items()])
    db.executemany('insert into metric values(?,?)', [(i, p) for p, i in mets.items()])
    db.executescript('create index cmd_v on cmd(vehicle); create index sig_c on sig(cmd); create index gen_v on gen(vehicle); create index ecu_addr_v on ecu_addr(vehicle); create index vehicle_m on vehicle(make, model);')
    meta = {'schema': 1, 'vehicles': len(R) - 1, 'cmd': ci, 'sig': si, 'txt': tot, 'txt_ka': full, 'fixes': json.dumps(fixes), 'unknown_units': [u for u in units if u not in T.UNITS], 'license': 'OBDb (github.com/OBDb) CC BY-SA 4.0'}
    finish(db, meta)
    return meta


PATH_KA = {'Engine': 'ძრავა', 'Battery': 'ბატარეა', 'Transmission': 'გადაცემათა კოლოფი', 'Movement': 'მოძრაობა', 'Fuel': 'საწვავი', 'Tires': 'საბურავები', 'Trips': 'მგზავრობა', 'Control': 'მართვა', 'Climate': 'კლიმატი', 'ECU': 'ბლოკი', 'DTCs': 'შეცდომები',
           'Doors': 'კარები', 'Lights': 'განათება', 'Orientation': 'მდებარეობა', 'Drivetrain': 'ტრანსმისია', 'Seatbelts': 'ღვედები', 'Electrical': 'ელექტრობა', 'Cruise control': 'კრუიზი', 'Stats': 'სტატისტიკა', 'Fluids': 'სითხეები', 'Clocks': 'საათი',
           'Emissions': 'ემისია', 'GPS': 'GPS', 'Brakes': 'მუხრუჭები', 'Suspension': 'საკიდარი', 'Windows': 'მინები', 'Details': 'დეტალები', 'Keys': 'გასაღებები'}


def vehicles():
    db = fresh('AlekVehicles.sqlite')
    db.executescript('create table make(id integer primary key, name text unique); create table model(id integer primary key, make int, name text, y0 int, y1 int, n int); create table config(model int, ver text, y0 int, y1 int, code text, name text, fuel text, kw real, ecm text);')
    FU = {'diesel': 'დიზელი', 'petrol': 'ბენზინი', 'gasoline': 'ბენზინი', 'hybrid': 'ჰიბრიდი', 'electric': 'ელექტრო', 'lpg': 'გაზი', 'cng': 'მეთანი', 'gas': 'გაზი', 'ethanol': 'ეთანოლი'}
    mk, md = {}, {}
    n = 0
    for a, b, ver, y0, y1, code, name, fuel, kw, ecm in G('vehicles'):
        b = re.sub(r'\s+', ' ', b).strip()
        mi = mk.setdefault(a, len(mk) + 1)
        k = md.setdefault((mi, b), [len(md) + 1, None, None, 0])
        for y in (y0, y1):
            if y:
                k[1] = min(k[1] or y, y)
                k[2] = max(k[2] or y, y)
        k[3] += 1
        n += 1
        fk = next((v for q, v in FU.items() if q in (fuel or '').lower()), fuel or '')
        db.execute('insert into config values(?,?,?,?,?,?,?,?,?)', (k[0], '' if ver == 'generic' else ver, y0, y1, code, name, fk, kw or None, ecm))
    db.executemany('insert into make values(?,?)', [(i, a) for a, i in mk.items()])
    db.executemany('insert into model values(?,?,?,?,?,?)', [(v[0], mi, b, v[1], v[2], v[3]) for (mi, b), v in md.items()])
    db.executescript('create index model_m on model(make); create index config_m on config(model);')
    meta = {'schema': 1, 'makes': len(mk), 'models': len(md), 'configs': n, 'license': 'autodiag2/database ODbL-1.0 / DbCL-1.0'}
    finish(db, meta)
    return meta


if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    with Pool(4) as p:
        for f in (lambda: core(p), lambda: signals(p), vehicles):
            print(json.dumps(f(), ensure_ascii=False))
    print('units', units.apply(OUT + '/AlekCore.sqlite'))
    for f in sorted(glob.glob(OUT + '/*.sqlite')):
        print(os.path.basename(f), round(os.path.getsize(f) / 1e6, 1), 'MB')

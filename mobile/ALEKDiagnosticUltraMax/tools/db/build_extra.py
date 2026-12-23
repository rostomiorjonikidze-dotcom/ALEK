#!/usr/bin/env python3
"""stage/extra.json → AlekOpen.sqlite (CC BY 4.0/MIT/Apache-2.0/BSD-2) და AlekGPL.sqlite (GPL-3.0)

აპი ორივეს გარეშეც მუშაობს: ფაილის წაშლა მხოლოდ ამ წყაროს მონაცემებს აკლებს.
გამოყენება: build_extra.py <სამუშაო საქაღალდე> <ბაზების საქაღალდე>
"""
import collections, json, os, re, sys, unicodedata
from multiprocessing import Pool
import build_db as B
import tables_ka as T

S = sys.argv[1]
GE = re.compile('[ა-ჰ]')
UNITS = {'degreesPerSecond': ('°/წმ', 1), 'newtons': ('ნ', 0), 'millibars': ('მბარი', 0), 'days': ('დღე', 0), 'wattHours': ('ვტ·სთ', 0), 'wattsPerSquareMeter': ('ვტ/მ²', 0), 'week': ('კვირა', 0), 'year': ('წელი', 0), 'kN': ('კნ', 1), 'lux': ('ლუქსი', 0), 'J': ('ჯ', 0),
         'V/s': ('ვ/წმ', 2), 'kWh/km': ('კვტ·სთ/კმ', 2), 'mBar/min': ('მბარი/წთ', 1), 'W/s': ('ვტ/წმ', 1), 'g': ('გ', 1), '1/m': ('1/მ', 4), 'Kg*m²': ('კგ·მ²', 2), "'": ("'", 1)}


# ერთი სახელი — ბენზინიც, ჰიბრიდიც და ელექტროც: მონაცემი მხოლოდ „მონათესავედ“ ითვლება
MIXED = {('Hyundai', 'kona'), ('Hyundai', 'ioniq'), ('Kia', 'niro'), ('Kia', 'soul'), ('Volvo', 'xc40'), ('Volvo', 'xc60'), ('Genesis', 'g80'), ('Genesis', 'gv70'), ('GMC', 'sierra'),
         ('Mitsubishi', 'outlander'), ('Fiat', '600'), ('Fiat', 'ulysse'), ('Fiat', 'ulysseiii'), ('KGM', 'torres'), ('Maxus', 't90')}
# ზუსტი პლატფორმაა, მაგრამ ელექტრობლოკები მხოლოდ ელექტრო ვერსიას აქვს
MIXED_ECU = {'EQ (453)', 'Twingo III (2019+)', 'e-Niro', 'Niro EV (SG2)'}


def norm(s):
    return ''.join(c for c in unicodedata.normalize('NFD', s).lower() if c.isalnum())


def agree(J):
    """WiCAN საზოგადოების შევსებულია: იმავე მისამართსა და მოთხოვნაზე ვადარებთ OBDb/Esco/CanZE-ს. რაც ეწინააღმდეგება ან ბაიტის ადგილი ორაზროვანია — არ შემოდის."""
    import sqlite3
    ref = collections.defaultdict(list)
    db = sqlite3.connect(f'file:{B.OUT}/AlekSignals.sqlite?mode=ro', uri=True)
    for h, q, b, l, m, v, a in db.execute('select c.hdr,c.svc||c.pid,s.bix,s.len,s.mul,s.div,s.ad from cmd c join sig s on s.cmd=c.id'):
        ref[h, q].append((b or 0, l, (1 if m is None else m) / (v or 1), a or 0))
    for c in J['open']['cars'] + J['gpl']['cars']:
        if c['src'] in ('esco', 'canze'):
            for x in c['cmds']:
                (sv, p), = x['cmd'].items()
                ref[x['hdr'], sv + p] += [(g['fmt']['bix'], g['fmt']['len'], g['fmt']['mul'], g['fmt']['add']) for g in x['signals']]
    st = collections.Counter()
    for c in J['gpl']['cars']:
        if c['src'] != 'wican':
            continue
        for x in c['cmds']:
            (sv, p), = x['cmd'].items()
            R = ref.get((x['hdr'], sv + p), [])
            F = [g['fmt'] for g in x['signals']]
            vague = min(f['bix'] for f in F) >= 8 and max(f['bix'] + f['len'] for f in F) <= (40 if sv == '22' else 48)
            keep = []
            for g in x['signals']:
                f = g['fmt']
                same = any(r[0] == f['bix'] and r[1] == f['len'] and abs(r[2] - f['mul']) <= 1e-3 * abs(f['mul']) and abs(r[3] - f['add']) <= 0.5 for r in R)
                k = 'confirmed' if same else 'conflict' if R else 'ambiguous' if vague else 'only_source'
                st[k] += 1
                if k in ('confirmed', 'only_source'):
                    keep.append(g)
            x['signals'] = keep
        c['cmds'] = [x for x in c['cmds'] if x['signals']]
    J['gpl']['cars'] = [c for c in J['gpl']['cars'] if c['cmds'] or c['src'] != 'wican']
    return dict(st)


def build(name, d, lic, pool):
    db = B.fresh(name)
    db.executescript('''
    create table vehicle(id integer primary key, make text, model text, repo text, rev text, src text, ncmd int, nsig int);
    create table link(make text, model text, y0 int, y1 int, exact int, vehicle int, primary key(make, model, vehicle, y0)) without rowid;
    create table module(vehicle int, req int, resp int, ka text, zone text, y0 int, opt int);
    create table cmd(id integer primary key, vehicle int, hdr text, rax text, eax text, svc text, pid text, pri text, tst text, din text, freq real);
    create table sig(id integer primary key, cmd int, key text, name int, path int, bix int, len int, mul real, ad real, mn real, mx real, sign int, blsb int, unit int, map int);
    create table map(id integer primary key, v text); create table unit(id integer primary key, key text, ka text, dec int); create table path(id integer primary key, en text, ka text);
    create table dtc(vehicle int, req int, raw text, name int, primary key(vehicle, req, raw)) without rowid;
    create table mfr(make text, code text, name int, primary key(make, code)) without rowid;
    create table psa(model text, req int, code text, name int, primary key(model, code)) without rowid;
    ''')
    names = sorted({g['name'] for c in d['cars'] for x in c['cmds'] for g in x['signals']} | {m['value'] for c in d['cars'] for x in c['cmds'] for g in x['signals'] for m in (g['fmt'].get('map') or {}).values()})
    ka = {e: k for e, k, q in pool.map(B.tr, names, chunksize=200)}
    X = B.Txt()
    maps, units, paths = {}, {}, {}
    st = collections.Counter()
    ci = si = 0
    for vi, c in enumerate(d['cars'], 1):
        rank = []
        for x in c['cmds']:
            sg = []
            for g in x['signals']:
                good = bool(GE.search(ka[g['name']]))
                # უთარგმნელი და ერთეულის გარეშე — შიდა ტექნიკური ნიშანი, მომხმარებელს არაფერს ეუბნება
                if not good and not g['fmt'].get('unit'):
                    st['dropped'] += 1
                    continue
                sg.append((not good, g))
            if sg:
                sg.sort(key=lambda z: z[0])
                w = sum((not a) * (3 if g['fmt'].get('unit') else 1) for a, g in sg)
                rank.append((-min(w, 12), x, [g for _, g in sg]))
        if c['src'] == 'canze':
            rank.sort(key=lambda z: z[0])
        ns = sum(len(r[2]) for r in rank)
        db.execute('insert into vehicle values(?,?,?,?,?,?,?,?)', (vi, c['make'], c['model'], c['repo'], c['commit'], c['src'], len(rank), ns))
        db.executemany('insert or ignore into link values(?,?,?,?,?,?)', [(mk, md if md == '*' else norm(md), y0 or 0, y1 or 9999, 0 if (mk, norm(md)) in MIXED else ex, vi) for mk, md, y0, y1, ex in c['links']])
        db.executemany('insert into module values(?,?,?,?,?,?,?)', [(vi, int(e['req'], 16), int(e['resp'], 16), e['ka'], e['zone'], e['y0'], int(e['zone'] == 'battery' and c['model'] in MIXED_ECU)) for e in c['ecu']])
        for _, x, sg in rank:
            (svc, pid), = x['cmd'].items()
            assert svc in ('21', '22'), svc
            ci += 1
            db.execute('insert into cmd values(?,?,?,?,?,?,?,?,?,?,?)', (ci, vi, x['hdr'], x['rax'] or None, x.get('eax'), svc, pid, x.get('pri'), x.get('tst'), x.get('din'), x['freq']))
            for g in sg:
                f = g['fmt']
                si += 1
                mp = None
                if f.get('map'):
                    m = {k: (ka[v['value']] or v['value']) for k, v in f['map'].items()}
                    mp = maps.setdefault(json.dumps(m, ensure_ascii=False, separators=(',', ':'), sort_keys=True), len(maps) + 1)
                u = f.get('unit') or 'unknown'
                db.execute('insert into sig values(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)', (si, ci, g['id'], X(g['name']), paths.setdefault(g.get('path') or '', len(paths) + 1), f['bix'], f['len'], f['mul'], f['add'], f.get('min'), f.get('max'), int(f['sign']), int(f['blsb']), units.setdefault(u, len(units) + 1), mp))
        for q, k, n in c['dtc']:
            db.execute('insert or ignore into dtc values(?,?,?,?)', (vi, int(q, 16), k, X(n)))
    db.executemany('insert or ignore into mfr values(?,?,?)', [(m, c, X(n)) for m, c, n in d['mfr']])
    db.executemany('insert or ignore into psa values(?,?,?,?)', [(e, q, c, X(n)) for e, q, c, n in d['psa']])
    full, tot = X.dump(db, pool)
    db.executemany('insert into map values(?,?)', [(i, j) for j, i in maps.items()])
    miss = [u for u in units if u not in T.UNITS and u not in UNITS and u not in T.PSA_UNITS]
    db.executemany('insert into unit values(?,?,?,?)', [(i, u, *(T.UNITS.get(u) or UNITS.get(u) or (T.PSA_UNITS.get(u, u), 2))) for u, i in units.items()])
    db.executemany('insert into path values(?,?,?)', [(i, p, B.PATH_KA.get(p, 'დამატებითი')) for p, i in paths.items()])
    db.executescript('create index cmd_v on cmd(vehicle); create index sig_c on sig(cmd); create index module_v on module(vehicle); create index dtc_r on dtc(vehicle, raw); create index psa_q on psa(req, code);')
    q = lambda s: db.execute(s).fetchone()[0]
    meta = {'schema': 1, 'vehicles': len(d['cars']), 'cmd': ci, 'sig': si, 'txt': tot, 'txt_ka': full, 'links': q('select count(*) from link'), 'modules': q('select count(*) from module'), 'dtc': q('select count(*) from dtc') + q('select count(*) from mfr') + q('select count(*) from psa'), 'dropped': st['dropped'], 'units_raw': miss, 'license': lic}
    B.finish(db, meta)
    return meta


if __name__ == '__main__':
    J = json.load(open(f'{S}/stage/extra.json'))
    print('WiCAN შემოწმება', agree(J))
    with Pool(4) as p:
        for n, k, lic in (('AlekOpen.sqlite', 'open', 'Esco EV OBD Scanner car files by Esa Pelttari CC BY 4.0 | OVMS3 MIT | MyLab-odyssey/ED_BMSdiag MIT | nickn17/evDash MIT | iternio/ev-obd-pids Apache-2.0 | bri3d/VW_Flash BSD-2-Clause'), ('AlekGPL.sqlite', 'gpl', 'GPL-3.0: fesch/CanZE, meatpiHQ/wican-fw, cedricp/ddt4all, ludwig-v/arduino-psa-diag')):
            print(n, json.dumps(build(n, J[k], lic, p), ensure_ascii=False), round(os.path.getsize(f'{B.OUT}/{n}') / 1e6, 1), 'MB')

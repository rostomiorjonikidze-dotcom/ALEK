#!/usr/bin/env python3
"""დამატებითი რეპოზიტორიები → stage/extra.json

open: Esco EV OBD Scanner (CC BY 4.0), OVMS3 (MIT), ED_BMSdiag (MIT), evDash (MIT), iternio/ev-obd-pids (Apache-2.0), bri3d/VW_Flash (BSD-2)
gpl:  CanZE, WiCAN, ddt4all, arduino-psa-diag (GPL-3.0) — ცალკე ფაილში, რომ ამოღება შეიძლებოდეს

გამოყენება: extract_extra.py <სამუშაო საქაღალდე>
"""
import ast, collections, csv, glob, json, os, re, subprocess, sys

S = sys.argv[1]
R = f'{S}/repos'
STAT = collections.Counter()


def rev(d):
    return subprocess.run(['git', '-C', f'{R}/{d}', 'rev-parse', '--short', 'HEAD'], capture_output=True, text=True).stdout.strip()


# MARK: წრფივი ფორმულები → (ბიტი, სიგრძე, mul, add, ნიშანი, le)

class Lin:
    """კოეფიციენტები ბაიტებზე. გასაღები: (ბაიტი, ნიშნიანი, წანაცვლება, სიგანე)"""
    def __init__(self, c=None, k=0.0):
        self.c, self.k = dict(c or {}), float(k)

    def scale(self, f):
        return Lin({a: b * f for a, b in self.c.items()}, self.k * f)

    def __add__(self, o):
        r = Lin(self.c, self.k + o.k)
        for a, b in o.c.items():
            r.c[a] = r.c.get(a, 0) + b
        return r

    def const(self):
        return not self.c


def rng(a, b, signed=False):
    n = b - a
    return Lin({(a + i, signed and i == 0, 0, 8): 256.0 ** (n - i) for i in range(n + 1)})


def ev(n):
    if isinstance(n, ast.Expression):
        return ev(n.body)
    if isinstance(n, ast.Constant) and isinstance(n.value, (int, float)):
        return Lin(k=n.value)
    if isinstance(n, ast.UnaryOp) and isinstance(n.op, (ast.USub, ast.UAdd)):
        return ev(n.operand).scale(-1 if isinstance(n.op, ast.USub) else 1)
    if isinstance(n, ast.Call):
        a = [int(x.value) for x in n.args]
        if n.func.id == 'U':
            return rng(*a)
        if n.func.id == 'G':
            return rng(*a, signed=True)
        if n.func.id == 'BIT':
            return Lin({(a[0], False, a[1], 1): 1.0})
    if isinstance(n, ast.BinOp):
        a, b = ev(n.left), ev(n.right)
        if isinstance(n.op, ast.Add):
            return a + b
        if isinstance(n.op, ast.Sub):
            return a + b.scale(-1)
        if isinstance(n.op, ast.Mult):
            if b.const():
                return a.scale(b.k)
            if a.const():
                return b.scale(a.k)
        if isinstance(n.op, ast.Div) and b.const() and b.k:
            return a.scale(1 / b.k)
        if isinstance(n.op, ast.LShift) and b.const():
            return a.scale(2 ** b.k)
        if isinstance(n.op, ast.BitAnd) and b.const() and a.k == 0 and len(a.c) == 1:
            (by, sg, sh, w), co = next(iter(a.c.items()))
            m = int(b.k)
            if co == 1 and w == 8 and not sg and m > 0:
                lo = (m & -m).bit_length() - 1
                hi = m.bit_length()
                if m == ((1 << hi) - 1) ^ ((1 << lo) - 1):
                    return Lin({(by, False, lo, hi - lo): float(1 << lo)})
    raise ValueError('არაწრფივი')


def field(l):
    if not l.c:
        raise ValueError('მუდმივი')
    k = sorted(l.c)
    co = [l.c[x] for x in k]
    if len(k) == 1:
        (b, sg, sh, w), m = k[0], co[0]
        return dict(bix=b * 8 + 8 - sh - w, len=w, mul=m, add=l.k, sign=sg, le=False)
    if any(w != 8 for _, _, _, w in k) or any(k[i + 1][0] != k[i][0] + 1 for i in range(len(k) - 1)):
        raise ValueError('ცალკეული ბაიტები')
    close = lambda a, b: abs(a - b) <= 1e-6 * max(abs(a), abs(b))
    if all(close(co[i], co[i + 1] * 256) for i in range(len(k) - 1)):
        if any(x[1] for x in k[1:]):
            raise ValueError('ნიშანი')
        return dict(bix=k[0][0] * 8, len=8 * len(k), mul=co[-1], add=l.k, sign=k[0][1], le=False)
    if all(close(co[i + 1], co[i] * 256) for i in range(len(k) - 1)) and not any(x[1] for x in k[:-1]):
        return dict(bix=k[0][0] * 8, len=8 * len(k), mul=co[0], add=l.k, sign=k[-1][1], le=True)
    raise ValueError('კოეფიციენტები')


def linear(src):
    return field(ev(ast.parse(src.strip(), mode='eval')))


def esco(e):
    """[B4:B5], S[B4:B5], SB4, B4 — B4 არის პირველი ბაიტი 62+DID-ის შემდეგ, უწყვეტი ნუმერაცია"""
    e = re.sub(r'S\[B(\d+):B(\d+)\]', lambda m: 'G(%d,%d)' % (int(m[1]) - 4, int(m[2]) - 4), e)
    e = re.sub(r'\[B(\d+):B(\d+)\]', lambda m: 'U(%d,%d)' % (int(m[1]) - 4, int(m[2]) - 4), e)
    e = re.sub(r'\bSB(\d+)\b', lambda m: 'G(%d,%d)' % ((int(m[1]) - 4,) * 2), e)
    return linear(re.sub(r'\bB(\d+)\b', lambda m: 'U(%d,%d)' % ((int(m[1]) - 4,) * 2), e))


def wican(e, multi, echo):
    """WiCAN-ის B0 კადრის პირველი ბაიტია (PCI შედის)"""
    def p(i):
        i = int(i)
        if not multi:
            r = i - 1
        elif i < 8:
            r = i - 2
        else:
            if i % 8 == 0:
                raise ValueError('PCI ბაიტი')
            r = 6 + 7 * (i // 8 - 1) + i % 8 - 1
        r -= echo
        if r < 0:
            raise ValueError('ექოს ბაიტი')
        return r

    def span(f, a, b):
        ix = [i for i in range(int(a), int(b) + 1) if not (multi and i >= 8 and i % 8 == 0)]
        q = [p(i) for i in ix]
        if q != list(range(q[0], q[0] + len(q))):
            raise ValueError('დიაპაზონი')
        return '%s(%d,%d)' % (f, q[0], q[-1])
    e = re.sub(r'\[S(\d+):S(\d+)\]', lambda m: span('G', m[1], m[2]), e)
    e = re.sub(r'\[B(\d+):B(\d+)\]', lambda m: span('U', m[1], m[2]), e)
    e = re.sub(r'\bB(\d+):(\d)\b', lambda m: 'BIT(%d,%s)' % (p(m[1]), m[2]), e)
    e = re.sub(r'\bS(\d+)\b', lambda m: 'G(%d,%d)' % ((p(m[1]),) * 2), e)
    return linear(re.sub(r'\bB(\d+)\b', lambda m: 'U(%d,%d)' % ((p(m[1]),) * 2), e))


def torque(e):
    """iternio/Torque: A, B … AA, AB — ბაიტები ექოს შემდეგ"""
    if re.search(r'==|\|\||&&|<=|>=|!', e):
        raise ValueError('პირობა')

    def ix(s):
        n = 0
        for ch in s.upper():
            n = n * 26 + ord(ch) - 64
        return n - 1
    e = re.sub(r'(?i)int16\((\w+):(\w+)\)', lambda m: 'U(%d,%d)' % (ix(m[1]), ix(m[2])), e)
    e = re.sub(r'\{(\w+):(\d)\}', lambda m: 'BIT(%d,%s)' % (ix(m[1]), m[2]), e)
    e = re.sub(r'(?i)signed\(([a-z]{1,3})\)', lambda m: 'G(%d,%d)' % ((ix(m[1]),) * 2), e)
    e = re.sub(r'(?<![\w.(])([A-Za-z]{1,2})(?![\w(])|(?<=\()([A-Za-z]{1,2})(?![\w(])', lambda m: 'U(%d,%d)' % ((ix(m[1] or m[2]),) * 2), e)
    return linear(e)


UNIT = {'V': 'volts', 'mV': 'millivolts', 'A': 'amps', 'mA': 'milliamps', '°C': 'celsius', 'degC': 'celsius', '%': 'percent', 'pct': 'percent', 'km': 'kilometers', 'km/h': 'kilometersPerHour', 'rpm': 'rpm', 'Rpm': 'rpm', 'RPM': 'rpm',
        'kWh': 'kilowattHours', 'KWh': 'kilowattHours', 'Wh': 'wattHours', 'W/h': 'wattHours', 'W.h': 'wattHours', 'kW': 'kilowatts', 'W': 'watts', 'kOhm': 'kiloohms', 'kohm': 'kiloohms', 'Ohm': 'ohms', 'ohms': 'ohms', 'ohm': 'ohms', 'Nm': 'newtonMeters', 'N.m': 'newtonMeters', 'N·m': 'newtonMeters',
        's': 'seconds', 'sec': 'seconds', 'ms': 'milliseconds', 'min': 'minutes', 'Minutes': 'minutes', 'Mn': 'minutes', 'h': 'hours', 'hour': 'hours', 'hours': 'hours', 'bar': 'bars', 'mBar': 'millibars', 'mbar': 'millibars', 'cm': 'centimeters', 'm': 'meters', 'mm': 'millimeters', 'Ah': 'ampereHours', 'Hz': 'hertz', 'l': 'liters', 'L': 'liters',
        '°': 'degrees', 'deg': 'degrees', '°/s': 'degreesPerSecond', 'm/s': 'metersPerSecond', 'mps': 'metersPerSecond', 'm/s2': 'metersPerSecondSquared', 'mps2': 'metersPerSecondSquared', 'psi': 'psi', 'kPa': 'kilopascal', 'KPa': 'kilopascal', 'g/s': 'gramsPerSecond', 'mi': 'miles', 'Volt': 'volts', 'MOhm': 'megaohms', 'kWh/100km': 'kilowattHoursPer100Kilometers',
        '% of total range [min - max]': 'percent', 'd': 'days', 'lux': 'lux', 'W/m²': 'wattsPerSquareMeter', 'N': 'newtons', 'L/h': 'litersPerHour',
        'Kw': 'kilowatts', 'KW': 'kilowatts', 'kwh': 'kilowattHours', 'kWh/100': 'kilowattHoursPer100Kilometers', 'Tr/mn': 'rpm', 'tr/min': 'rpm', 'Jours': 'days', 'Km': 'kilometers', 'Bar': 'bars', 'mn': 'minutes', 'Watts': 'watts', 'watts': 'watts', 'ºC': 'celsius', 'm/s²': 'metersPerSecondSquared', 'G': 'gravity',
        'kph': 'kilometersPerHour', 'Km/h': 'kilometersPerHour', 'kmh': 'kilometersPerHour', 'mOhm': 'milliohms', 'seconds': 'seconds', 'minutes': 'minutes', 'mins': 'minutes', 'mph': 'milesPerHour', 'kg/h': 'kilogramsPerHour', 'mVolt': 'millivolts', 'rad': 'radians', 'Deg': 'degrees', 'hPa': 'millibars',
        'V/s': 'V/s', 'dB': 'DB', 'mg': 'Mg', 'kg': 'kg', 'mL': 'mL', 'us': 'µs', 'µs': 'µs', 'ppm': 'ppm', 'kN': 'kN', 'mBar/min': 'mBar/min', 'wk': 'week', 'Month': 'month', 'Year': 'year', 'kWh/km': 'kWh/km', 'W/s': 'W/s'}
NOUNIT = {'N/A', 'nu', 'unit', 'Steps', 'tic', 'wipes', 'pixel', 'pixels', 'bytes'}


def unit(u):
    u = (u or '').strip()
    if u in ('', '-', 'none', 'None', 'time', 'x'):
        return None
    if u not in UNIT and u not in NOUNIT:      # უცნობი ერთეული: ნიშანი ისევე რჩება, როგორც წყაროშია
        STAT['unit:' + u] += 1
        return u
    return UNIT.get(u)


def sig(key, name, f, u=None, mp=None, mn=None, mx=None, path='', kind=0, nullmin=None, nullmax=None):
    fmt = {'bix': f['bix'], 'len': f['len'], 'mul': f.get('mul', 1), 'add': f.get('add', 0), 'sign': bool(f.get('sign')), 'blsb': bool(f.get('le')), 'kind': kind}
    if u:
        fmt['unit'] = u
    if mp:
        fmt['map'] = {str(k): {'value': v} for k, v in mp.items()}
    if mn is not None:
        fmt['min'] = mn
    if mx is not None:
        fmt['max'] = mx
    if nullmin is not None:
        fmt['nullmin'] = nullmin
    if nullmax is not None:
        fmt['nullmax'] = nullmax
    return {'id': key, 'name': name, 'path': path, 'fmt': fmt}


class Car:
    """ერთი წყაროს ერთი ავტომობილი: ბრძანებები, ბლოკები, შეცდომები და მოდელების ბმულები"""
    def __init__(self, repo, src, make, model, links):
        self.d = {'repo': repo, 'src': src, 'make': make, 'model': model, 'commit': rev(repo), 'gens': [], 'cmds': [], 'ecu': [], 'tests': 0, 'years': [], 'links': links, 'dtc': []}
        self.by = {}

    def add(self, req, resp, svc, pid, s, din=None, eax=None):
        """req/resp: ტექსტი 16-ობითში; 29-ბიტიანი 18DAxxF1 იყოფა pri + hdr"""
        k = (req.upper(), (resp or '').upper(), svc, pid.upper(), eax)
        c = self.by.get(k)
        if c is None:
            c = {'hdr': k[0], 'rax': k[1], 'cmd': {svc: k[3]}, 'signals': [], 'freq': 1, 'din': din, 'eax': eax}
            if len(k[0]) == 8:
                c['hdr'], c['pri'], c['tst'], c['rax'] = k[0][2:6], k[0][:2], k[0][6:], k[1][2:] if k[1] else ''
            self.by[k] = c
            self.d['cmds'].append(c)
        if not any(x['id'] == s['id'] for x in c['signals']):
            c['signals'].append(s)

    def ecu(self, req, resp, ka, zone, y0=None, svc=0x22):
        self.d['ecu'].append({'req': req.upper(), 'resp': resp.upper(), 'ka': ka, 'zone': zone, 'y0': y0, 'svc': svc})


ZONES = {'bms': ('წევის ბატარეის ბლოკი (BMS)', 'battery'), 'vcu': ('ელექტრომობილის მთავარი ბლოკი (VCU)', 'battery'), 'mcu': ('წევის ელექტროძრავის ბლოკი (MCU)', 'battery'), 'obc': ('ბორტის დამტენი და DC/DC (OBC)', 'battery'),
         'ecu6ad': ('ABS/ESP მუხრუჭის ბლოკი', 'brakes'), 'abs': ('ABS/ESP მუხრუჭის ბლოკი', 'brakes'), 'ecu6b5': ('საჭის გამაძლიერებლის ბლოკი', 'steering'), 'mdps': ('საჭის გამაძლიერებლის ბლოკი', 'steering'), 'ecu74a': ('წინა კამერა (CVM)', 'adas'),
         'bsi': ('კუზოვის მართვის ბლოკი (BSI)', 'body'), 'combine': ('ხელსაწყოთა პანელი', 'cluster'), 'cluster': ('ხელსაწყოთა პანელი', 'cluster'), 'vth': ('კლიმატ-კონტროლის ბლოკი', 'climate'), 'aircon': ('კლიმატ-კონტროლის ბლოკი', 'climate'),
         'avas': ('ფეხით მოსიარულეთა ხმოვანი გაფრთხილება (AVAS)', 'body'), 'tpms': ('საბურავის წნევის ბლოკი', 'tires'), 'igpm': ('კუზოვის მართვის ბლოკი (IGPM)', 'body'), 'vcms': ('დატენვის მართვის ბლოკი (VCMS)', 'battery'),
         'ecu7e6': ('ელექტრონული ბლოკი 7E6', 'other'), 'ecm': ('ძრავის მართვის ბლოკი', 'engine'), 'cem': ('კუზოვის მართვის ბლოკი (CEM)', 'body'), 'epb': ('ელექტრო სადგომი მუხრუჭის ბლოკი', 'brakes')}

EV = 2019
# (მარკა, მოდელი, წლიდან, წლამდე, ზუსტია თუ მხოლოდ იგივე პლატფორმაა)
ECMP = [('Opel', 'Mokka-e', None, None, 1), ('Opel', 'Corsa-e', None, None, 1), ('Vauxhall', 'Mokka-e', None, None, 1), ('Vauxhall', 'Corsa-e', None, None, 1), ('Peugeot', 'e-208', None, None, 1), ('Peugeot', 'e-2008', None, None, 1),
        ('Citroën', 'e-C4', None, None, 1), ('Citroën', 'e-C4 X', None, None, 1), ('DS', 'DS 3 Crossback E-Tense', None, None, 1), ('DS', 'DS 3 E-Tense', None, None, 1)] + [
    (mk, m, EV, None, 0) for mk, ms in {
        'Opel': ['Corsa F', 'Corsa', 'Mokka B', 'Mokka', 'Combo', 'Combo Life', 'Combo Cargo', 'Vivaro', 'Vivaro C', 'Zafira Life', 'Astra L', 'Astra L Sports Tourer', 'Frontera'], 'Vauxhall': ['Corsa', 'Mokka', 'Combo', 'Vivaro', 'Astra'],
        'Peugeot': ['208', '208 II', '208 (2019+)', '2008', '2008 II', '2008 (2019+)', 'e-308', 'e-308 SW', 'e-408', 'Partner III', 'Partner', 'Rifter', 'Expert III', 'Expert', 'Traveller'],
        'Citroën': ['C4 III', 'C4', 'C4 X', 'Berlingo III', 'Berlingo', 'Jumpy III', 'Jumpy', 'SpaceTourer', 'e-C3', 'e-C3 Aircross'], 'DS': ['DS 3', 'DS 3 Crossback', 'DS 4', 'DS 4 II'],
        'Fiat': ['600', '600e', 'Ulysse', 'Ulysse III', 'Scudo', 'Scudo III', 'Doblo', 'Doblo III'], 'Jeep': ['Avenger'], 'Alfa Romeo': ['Junior'], 'Toyota': ['Proace', 'Proace City']}.items() for m in ms]


def x_esco():
    out, refs = [], []
    links = {'stellantis-ecmp': ('Opel', 'Mokka-e (e-CMP)', ECMP), 'kia-eniro': ('Kia', 'e-Niro', [('Kia', 'Niro', 2018, 2022, 1), ('Hyundai', 'Kona Electric', 2018, 2023, 0), ('Hyundai', 'Kona', 2018, 2023, 0), ('Kia', 'Soul', 2019, None, 0)]),
             'kia-niro-ev-2022': ('Kia', 'Niro EV (SG2)', [('Kia', 'Niro', 2022, None, 1)]), 'volvo-v70-2008': ('Volvo', 'V70 (P3)', [('Volvo', 'V70', 2007, 2016, 1), ('Volvo', 'XC70', 2007, 2016, 0), ('Volvo', 'S80', 2006, 2016, 0), ('Volvo', 'S60', 2010, 2018, 0), ('Volvo', 'V60', 2010, 2018, 0), ('Volvo', 'XC60', 2008, 2017, 0)])}
    for f, (mk, md, ln) in links.items():
        j = json.load(open(f'{R}/EsaHub_EscoEvObdScanner/EscoEvObdScanner/cars/{f}.json'))
        c = Car('EsaHub_EscoEvObdScanner', 'esco', mk, md, ln)
        E = {e['id']: e for e in j['ecus']}
        ad = lambda e: (e['request'][2:], e['response'][2:])
        maps = {}
        for k, v in j['live'].items():
            if isinstance(v, dict) and v.get('map') and v.get('did'):
                maps[(v['ecu'], v['did'])] = v['map']
        for i, e in E.items():
            q, p = ad(e)
            c.ecu(q, p, *ZONES[i])
            for d in e['dids']:
                nm = d['name']['en']
                for h in d.get('samples') or []:
                    if d.get('expression') and d.get('confidence') in ('confirmed', 'reported'):
                        refs.append([q, p, d['did'][2:], h['hex'], d['expression'], f])
                if not d.get('expression'):
                    STAT['esco_no_formula'] += 1
                    continue
                if d.get('confidence') not in ('confirmed', 'reported'):
                    STAT['esco_unverified'] += 1
                    continue
                if re.search(r'several values|1-32|33-64|65-96', nm) or d.get('unit') == 's' and 'lock' in nm:
                    STAT['esco_multi'] += 1
                    if 'several' in nm or '-' in nm:
                        continue
                g = esco(d['expression'])
                c.add(q, p, '22', d['did'][2:], sig('ESCO_' + d['did'][2:], re.sub(r'\s*\(.*?\)$', '', nm) if len(nm) > 60 else nm, g, unit(d.get('unit')), maps.get((i, d['did']))))
        NM = {'current': 'Traction battery current', 'voltage': 'Traction battery voltage', 'soc': 'State of charge', 'soc_raw': 'State of charge (BMS)', 'soh': 'State of health', 'motor_rpm': 'Motor speed', 'speed': 'Vehicle speed', 'max_charge_power': 'Maximum charge power', 'max_discharge_power': 'Maximum discharge power',
              'temp_max': 'Maximum battery temperature', 'temp_min': 'Minimum battery temperature', 'cell_max': 'Maximum cell voltage', 'cell_min': 'Minimum cell voltage', 'lowest_cell': 'Lowest cell number', 'aux_voltage': '12 V battery voltage', 'isolation_pos': 'Insulation resistance', 'odometer': 'Odometer', 'ambient': 'Ambient temperature',
              'gear': 'Gear', 'energy': 'Battery energy', 'motor_temp': 'Motor temperature', 'inverter_temp': 'Inverter temperature'}
        UN = {'current': 'amps', 'voltage': 'volts', 'soc': 'percent', 'soc_raw': 'percent', 'soh': 'percent', 'motor_rpm': 'rpm', 'speed': 'kilometersPerHour', 'max_charge_power': 'kilowatts', 'max_discharge_power': 'kilowatts', 'temp_max': 'celsius', 'temp_min': 'celsius', 'cell_max': 'volts', 'cell_min': 'volts', 'aux_voltage': 'volts',
              'isolation_pos': 'kiloohms', 'odometer': 'kilometers', 'ambient': 'celsius', 'energy': 'kilowattHours', 'motor_temp': 'celsius', 'inverter_temp': 'celsius'}
        for k, v in j['live'].items():
            if not isinstance(v, dict) or v.get('ecu') not in E:
                continue
            q, p = ad(E[v['ecu']])
            if k in ('cells', 'probes', 'cell_soh'):
                nm, u = {'cells': ('Cell voltage #%d', 'volts'), 'probes': ('Battery temperature #%d', 'celsius'), 'cell_soh': ('Cell state of health #%d', 'percent')}[k]
                n = 0
                parts = v.get('parts') or [{'did': v['did'], 'skip': 0, 'count': {'cells': 108, 'probes': 18, 'cell_soh': 108}[k]}]
                w = 8 * v.get('bytes', 1)
                for pt in parts:
                    for i in range(pt['count']):
                        n += 1
                        c.add(q, p, '22', pt['did'][2:], sig('ESCO_%s_%d' % (k.upper(), n), nm % n, dict(bix=pt.get('skip', 0) * 8 + i * w, len=w, mul=v.get('scale', 1), add=v.get('offset', 0), sign=k == 'probes' and not v.get('offset')), u, path='Battery'))
            elif v.get('expression') and k in NM and v.get('did') and f != 'stellantis-ecmp' or (k in ('max_charge_power', 'max_discharge_power') and f == 'stellantis-ecmp'):
                c.add(q, p, '22', v['did'][2:], sig('ESCO_' + k.upper(), NM[k], esco(v['expression']), UN.get(k), v.get('map')))
        if f == 'stellantis-ecmp':
            q, p = ad(E['bms'])
            c.add(q, p, '22', 'D42E', sig('ESCO_ENERGY_IN', 'Lifetime energy charged', dict(bix=0, len=32, mul=1 / 16), 'kilowattHours'))
            c.add(q, p, '22', 'D42E', sig('ESCO_ENERGY_OUT', 'Lifetime energy discharged', dict(bix=32, len=32, mul=1 / 16), 'kilowattHours'))
        out.append(c.d)
    return out, refs


def x_ovms():
    """smart EQ/ED: მხოლოდ ის, რაც OBDb-ში არ არის (OVMS3-ის დეკოდერებიდან)"""
    ln = [('smart', 'fortwo', 2014, None, 1), ('smart', 'forfour', 2014, None, 1), ('Renault', 'Twingo', 2019, None, 0)]
    c = Car('openvehicles_Open-Vehicle-Monitoring-System-3', 'ovms', 'smart', 'EQ (453)', ln)
    b = lambda i, n, **k: dict(bix=i * 8, len=n * 8, **k)
    for pid, o in (('10', 0), ('11', 48)):
        for i in range(48):
            c.add('79B', '7BB', '21', pid, sig('EQ_CELL_R%d' % (o + i + 1), 'Cell resistance #%d' % (o + i + 1), b(2 * i, 2, mul=1 / 8192), None, path='Battery'))
    c.add('7E4', '7EC', '22', '2005', sig('EQ_12V', '12 V battery voltage', b(0, 2, mul=.01), 'volts'))
    c.add('792', '793', '22', '2001', sig('EQ_AC_L1', 'Mains current phase 1', b(0, 2, mul=.0625, add=-200), 'amps', path='Battery'))
    for a, r, k, z in [('79B', '7BB', 'წევის ბატარეის ბლოკი', 'battery'), ('7E4', '7EC', 'წევის ელექტროძრავის ბლოკი', 'battery'), ('792', '793', 'ბორტის დამტენი', 'battery'), ('745', '765', 'კუზოვის მართვის ბლოკი', 'body'), ('743', '763', 'ხელსაწყოთა პანელი', 'cluster')]:
        c.ecu(a, r, k, z)
    return [c.d]


def x_edbms():
    """smart ED (451): უჯრედების ტევადობა და დაბერება, რასაც OBDb არ შლის. data[n] მრავალკადრიანში = პასუხის ბაიტი n-4, ერთკადრიანში n-3"""
    c = Car('MyLab-odyssey_ED_BMSdiag', 'edbms', 'smart', 'Fortwo Electric Drive (451)', [('smart', 'fortwo', 2012, 2015, 1)])
    b = lambda i, n, **k: dict(bix=(i - 4) * 8, len=n * 8, **k)
    add = lambda pid, k, nm, f, u: c.add('7E7', '7EF', '22', pid, sig('ED_' + k, nm, f, u, path='Battery'))
    add('0310', 'LOW_CURRENT', 'Time without battery current', b(9, 3), 'seconds')
    add('0310', 'OCV_TIMER', 'Open circuit voltage timer', b(12, 2), 'seconds')
    for i in range(93):
        add('0310', 'CELL_CAP_%d' % (i + 1), 'Cell capacity #%d' % (i + 1), b(25 + 2 * i, 2, mul=1 / 360), 'ampereHours')
    add('0310', 'CAP_QUALITY', 'Capacity estimation quality', b(222, 2, mul=100 / 65535), 'percent')
    add('0310', 'CAP_DAYS', 'Days since last capacity measurement', b(224, 2), 'days')
    add('0310', 'CAP_MEAS_QUALITY', 'Capacity measurement quality', b(226, 2, mul=100 / 65535), 'percent')
    add('0305', 'CAP_INIT', 'Initial battery capacity', b(4, 2, mul=1 / 360), 'ampereHours')
    add('0309', 'CAP_LOSS', 'Battery capacity loss', b(4, 2, mul=.001), 'percent')
    return [c.d]


def x_evdash():
    """BMW i3: მხოლოდ ის, რაც OBDb-ში არ არის. evDash პასუხს აბრუნებს (reverse) და little-endian-ად კითხულობს: ველი [o, o+k) → საწყისი ბაიტი N-o-k"""
    c = Car('nickn17_evDash', 'evdash', 'BMW', 'i3', [('BMW', 'i3', 2013, 2022, 1)])
    for ea, pid, n, o, k, key, nm, u, f in [
        ('12', '402B', 32, 30, 2, '12V_T', '12 V battery temperature', 'celsius', dict(mul=.1, sign=True)), ('12', '402B', 32, 28, 2, '12V_V', '12 V battery voltage', 'volts', dict(mul=1 / 4000, add=6)),
        ('12', '402B', 32, 26, 2, '12V_A', '12 V battery current', 'amps', dict(mul=-.08, add=200)), ('60', 'D107', 2, 0, 2, 'SPEED', 'Vehicle speed', 'kilometersPerHour', dict(mul=.1)),
        ('78', 'D85C', 1, 0, 1, 'CABIN_T', 'Interior temperature', 'celsius', dict(sign=True)), ('78', 'D96B', 2, 0, 2, 'AMBIENT_T', 'Ambient temperature', 'celsius', dict(mul=.5, add=-40)),
        ('07', 'DD6C', 2, 0, 2, 'COOLANT_T', 'Battery coolant temperature', 'celsius', dict(mul=.1, sign=True)), ('07', 'DD7B', 1, 0, 1, 'SOH', 'State of health', 'percent', {}), ('07', 'DDB4', 2, 0, 2, 'HV_V', 'Traction battery voltage', 'volts', dict(mul=.01))]:
        c.add('6F1', '6' + ea, '22', pid, sig('EVD_' + key, nm, dict(bix=(n - o - k) * 8, len=k * 8, **f), u), eax=ea)
    return [c.d]


def x_iternio():
    """მხოლოდ ის მოდელები, რომლებიც სხვა წყაროებში არ არის"""
    NM = {'soc': ('State of charge', 'percent'), 'voltage': ('Traction battery voltage', 'volts'), 'current': ('Traction battery current', 'amps'), 'batt_temp': ('Battery temperature', 'celsius'), 'ext_temp': ('Ambient temperature', 'celsius'), 'soh': ('State of health', 'percent'), 'odometer': ('Odometer', 'kilometers'),
          'vehicle_reported_speed': ('Vehicle speed', 'kilometersPerHour'), 'speed': ('Vehicle speed', 'kilometersPerHour'), 'kwh_charged': ('Charged energy', 'kilowattHours'), 'capacity': ('Battery capacity', 'kilowattHours')}
    out = []
    for f, mk, md, ln, dq, dp in [('aiways/u5', 'Aiways', 'U5', [('Aiways', 'U5', None, None, 1)], '703', None), ('mazda/mazda6e', 'Mazda', '6e', [('Mazda', '6e', None, None, 1), ('Mazda', 'EZ-6', None, None, 0)], None, None), ('renault/twingo_ze', 'Renault', 'Twingo Z.E.', [('Renault', 'Twingo', 2020, None, 1)], None, None)]:
        j = json.load(open(f'{R}/iternio_ev-obd-pids/{f}.json'))
        c = Car('iternio_ev-obd-pids', 'iternio', mk, md, ln)
        for k, v in j.items():
            if k not in NM or not isinstance(v, dict) or 'equation' not in v:
                continue
            q = (v.get('ecu') or dq or '').upper()
            q = '18' + q if len(q) == 6 else q
            p = '18DAF1' + q[4:6] if len(q) == 8 else dp
            if f == 'mazda/mazda6e':     # ველში პასუხის მისამართია: 7EA → 7E2, 7A9 → 7A1
                p, q = q, '%X' % (int(q, 16) - 8)
            cm = v['command'].upper()
            try:
                c.add(q, p, cm[:2], cm[2:], sig('ITERNIO_' + k.upper(), NM[k][0], torque(v['equation']), NM[k][1]))
            except (ValueError, SyntaxError) as e:
                STAT['iternio_skipped'] += 1
        out.append(c.d)
    return out


def x_vwflash():
    r = {}
    for x in csv.DictReader(open(f'{R}/bri3d_VW_Flash/data/dtcs.csv', encoding='utf-8')):
        m = re.fullmatch(r'([PCBU][0-9A-F]{4})\w*', (x['pcode'] or '').strip())
        if m and x['name'].strip():
            r.setdefault(m[1], x['name'].strip())
    return [[mk, c, n] for mk in ('Volkswagen', 'Audi', 'SEAT', 'Škoda', 'Cupra') for c, n in sorted(r.items())]


# MARK: GPL-3.0

DROP = re.compile(r'_CF\b|_CF\.|SECURITY_LOG|^[CE]\d*D_|^[CE]\d+d_|P_tng|Dev map|N-USD|V-TDD|S-TDD|V-SSD|Digest|DTC_LIST|SNAPSHOT|MONITOR_TABLE|LAST_RKE|DIDs? supported|Supported Lid|SFD Vector|BSE storage|traceab|PartNumber|HardwareNumber|ApprovalNumber|SoftwareNumber|EditionNumber|CalibrationNumber|'
                  r'IdentificationCode|Part Number|systemSupplier|diagnosticVersion|^diagVersion|^Supplier|^Soft$|^Version$|_TP[.(\[]|_TP\b|MSN_HIS|Buffer \d|SSREH|FALREH|historic|PTC_\d|HysCTP|HysPTC|INTENSITY_COLOR|NETWORK_CONF|ABSOLUTETIME|SES_|VEH_STAT|_EVO_|CdDist|INTERESM|JAUGEVT|COEFFSOC|VMINIALERT|dummy|SSPP reg|SOF test|APN|HMI config|'
                  r'DiagAddOn|CHARGECAL|PRESOAKCAL|WAKE[_ ]UP[_ ]SOURCE|LAST[_ ]DOOR[_ ]LOCK|^X_|^E_B_|^C_[A-Z]{1,2}_|Param[_ ]Pin|^Conf[_ ]|FOTA|^DA[_ ]AEB|Strong[_ ]Braking[_ ]application|Braking[_ ]Gain[_ ]application|IMMO[_ ]FLAG|drv[_ ]c[ds]|prk[_ ]mtrx|^Histo|configuration\.CF|\.CF[_ ]|\.CNF|Information\.C|^cfg\.|DTC[_ ]Activation|Provisionning|gearbox\.P|\.byte\d|byte\d\.|^Config|Infringement|\bKH[_ ]|PHONE|IMEI|ICCID|VIN\b|Password|CRC|CheckSum|Reserved|unused|not used|spare|History Data|AD_value|defauts mission|RENDSOC|CALIB|Threshold|_MAX_|_MIN_|Conti_|SOFDIAG|Secret|KEY_ID', re.I)
CZ_ECU = {'EVC': ('ელექტრომობილის მთავარი ბლოკი (EVC)', 'battery'), 'EVC-HCM-VCM': ('ელექტრომობილის მთავარი ბლოკი (EVC)', 'battery'), 'LBC': ('წევის ბატარეის ბლოკი (LBC)', 'battery'), 'LBC2': ('წევის ბატარეის მეორე ბლოკი (LBC2)', 'battery'), 'LBC-(EV)': ('წევის ბატარეის ბლოკი (LBC)', 'battery'),
          'PEB': ('ძალოვანი ელექტრონიკის ბლოკი (PEB)', 'battery'), 'INV-ME': ('წევის ელექტროძრავის ინვერტორი', 'battery'), 'BCB': ('ბორტის დამტენი (BCB)', 'battery'), 'BCB-OBC': ('ბორტის დამტენი (BCB)', 'battery'), 'UCH': ('კუზოვის მართვის ბლოკი (UCH)', 'body'), 'TDB': ('ხელსაწყოთა პანელი', 'cluster'), 'USM': ('დაცვისა და კომუტაციის ბლოკი (USM)', 'body')}

DDT = {  # ddt4all-ის ბლოკის ნომერი: (ქართული სახელი, ზონა)
    '01': ('ABS/ESP მუხრუჭის ბლოკი', 'brakes'), '02': ('საკიდრის მართვის ბლოკი', 'suspension'), '03': ('მუხრუჭის ელექტროგამაძლიერებელი', 'brakes'), '04': ('საჭის გამაძლიერებლის ბლოკი', 'steering'), '06': ('ენერგიის მართვის ბლოკი', 'battery'), '07': ('ფარების მართვის ბლოკი', 'lights'), '08': ('საბურავის წნევის ბლოკი', 'tires'),
    '09': ('ჰიბრიდის ელექტროძრავის ბლოკი', 'battery'), '0B': ('12 ვ ლითიუმის ბატარეის ბლოკი', 'battery'), '0D': ('ელექტრო სადგომი მუხრუჭის ბლოკი', 'brakes'), '0E': ('პარკინგის სენსორების ბლოკი', 'adas'), '0F': ('ხელუფალი კავშირის ბლოკი', 'media'), '10': ('ძრავის მართვის ბლოკი', 'engine'), '11': ('მძღოლის დახმარების დამატებითი ბლოკი', 'adas'),
    '12': ('ძრავის ცვლადი ფაზების ბლოკი', 'engine'), '13': ('აუდიოსისტემა', 'media'), '14': ('სტარტერ-გენერატორის ბლოკი', 'engine'), '15': ('ძრავის მართვის ბლოკი', 'engine'), '16': ('ადაპტური ფარების ბლოკი', 'lights'), '17': ('ძრავის შეკუმშვის მართვის ბლოკი', 'engine'), '18': ('გადაცემათა კოლოფის ბლოკი', 'transmission'),
    '1A': ('დამატებითი გამათბობლის ბლოკი', 'climate'), '1B': ('დიფერენციალის ბლოკირების ბლოკი', 'transmission'), '1C': ('სახურავის მართვის ბლოკი', 'doors'), '1D': ('საწვავის ელემენტის ბლოკი', 'battery'), '1E': ('სრული წამყვანი თვლების ბლოკი', 'transmission'), '20': ('საჭის მართვის ბლოკი 1', 'steering'), '21': ('ავტომატური პარკინგის ბლოკი', 'adas'),
    '22': ('საჭის მართვის ბლოკი 2', 'steering'), '23': ('უკანა თვლების მობრუნების ბლოკი', 'steering'), '24': ('ადაპტური კრუიზის ბლოკი', 'adas'), '25': ('შასის დინამიკის ბლოკი', 'suspension'), '26': ('კუზოვის მართვის ბლოკი (UCH)', 'body'), '27': ('დაცვისა და კომუტაციის ბლოკი (USM)', 'body'), '28': ('უსაფრთხოების ბალიშების დამატებითი ბლოკი', 'airbag'),
    '29': ('კლიმატ-კონტროლის ბლოკი', 'climate'), '2A': ('სავარძლის პოზიციის ბლოკი', 'doors'), '2B': ('წინა რადარი', 'adas'), '2C': ('უსაფრთხოების ბალიშების ბლოკი', 'airbag'), '2D': ('ABS/ESP მუხრუჭის ბლოკი', 'brakes'), '2E': ('მუხრუჭის ელექტრონული პედალი', 'brakes'), '2F': ('უგასაღებო წვდომის ბლოკი', 'body'), '30': ('გვერდითი ხედვის ბლოკი', 'adas'),
    '32': ('DC/DC გარდამქმნელის ბლოკი', 'battery'), '33': ('ძრავის აქტიური საყრდენის ბლოკი', 'engine'), '35': ('DC/DC გარდამქმნელის ბლოკი', 'battery'), '39': ('ბამპერის სენსორების ბლოკი', 'adas'), '3A': ('CAN ადაპტერის ბლოკი', 'body'), '3B': ('გადაცემის ელექტრონული სელექტორი', 'transmission'), '3C': ('ელექტროგამათბობლის ბლოკი', 'climate'),
    '3D': ('საჭის გამაძლიერებლის ბლოკი', 'steering'), '3E': ('კოლოფის ამძრავის ბლოკი', 'transmission'), '40': ('ზოლის შენარჩუნების ბლოკი', 'adas'), '41': ('ქსელური კარიბჭე', 'body'), '42': ('დაცვისა და კომუტაციის ბლოკი (USM)', 'body'), '43': ('მარცხენა ელექტროკარის ბლოკი', 'doors'), '45': ('მარჯვენა ელექტროკარის ბლოკი', 'doors'),
    '47': ('ვიდეორეგისტრატორი', 'media'), '48': ('საქარე მინის ბლოკი', 'body'), '49': ('ელექტრონული საჭის ბლოკი', 'steering'), '4A': ('დამატებითი ადაპტაციის ბლოკი', 'body'), '4C': ('დისტანციური გაშვების ბლოკი', 'body'), '4D': ('გადაცემის ელექტრონული სელექტორი', 'transmission'), '4F': ('საჭის დამატებითი ბლოკი', 'steering'), '50': ('ტაქოგრაფი', 'cluster'),
    '51': ('ხელსაწყოთა პანელი', 'cluster'), '55': ('48 ვ სტარტერ-გენერატორი', 'engine'), '56': ('გადაცემის ამძრავი', 'transmission'), '57': ('საგანგებო მუხრუჭის სიგნალის ბლოკი', 'lights'), '58': ('ნავიგაცია და მულტიმედია', 'media'), '59': ('მულტიმედიის ბლოკი', 'media'), '5B': ('ქსელური კარიბჭე CAN1–CAN2', 'body'),
    '5C': ('მძღოლის ღვედის დამჭიმი', 'airbag'), '5D': ('ბატარეის CAN ინტერფეისი', 'battery'), '5E': ('მგზავრის ღვედის დამჭიმი', 'airbag'), '5F': ('სიჩქარის დიაპაზონის ბლოკი', 'transmission'), '60': ('საპროექციო ეკრანი', 'cluster'), '61': ('წრიული ხედვის კამერა', 'adas'), '62': ('წინა კამერა', 'adas'), '63': ('უკანა მარცხენა რადარი', 'adas'), '64': ('უკანა მარჯვენა რადარი', 'adas'),
    '65': ('ფეხით მოსიარულეთა დაცვის ბლოკი', 'airbag'), '66': ('დატენვის მართვის ბლოკი', 'battery'), '67': ('ბორტის დამტენი (BCB)', 'battery'), '68': ('ძალოვანი ელექტრონიკის ბლოკი (PEB)', 'battery'), '69': ('მძღოლის კონტროლის კამერა', 'adas'), '6B': ('ბრმა ზონის ბლოკი', 'adas'), '6C': ('უკანა ხედვის ჭკვიანი სარკე', 'adas'), '6D': ('ზუსტი რუკის ბლოკი', 'adas'),
    '6E': ('გადაცემათა კოლოფის ბლოკი', 'transmission'), '6F': ('ხელსაწყოთა დამატებითი ბლოკი', 'cluster'), '73': ('ადაპტური მარჯვენა ფარი', 'lights'), '74': ('სალონის განათების ბლოკი', 'lights'), '75': ('ჭკვიანი შორი განათების ბლოკი', 'lights'), '76': ('დაცული ინტერფეისის ბლოკი', 'body'), '77': ('ტელემატიკის ბლოკი', 'media'), '78': ('ტელემატიკის ბლოკი', 'media'),
    '7A': ('ძრავის მართვის ბლოკი', 'engine'), '7B': ('ადაპტური მარცხენა ფარი', 'lights'), '7C': ('ადაპტური ფარების ბლოკი', 'lights'), '80': ('ხმაურის აქტიური ჩახშობის ბლოკი', 'media'), '81': ('ფეხით მოსიარულეთა ხმოვანი გაფრთხილება', 'body'), '82': ('ტელეფონის უსადენო დამტენი', 'media'), '83': ('უსადენო დატენვის ბლოკი', 'battery'), '84': ('ტელემატიკის დამატებითი ბლოკი', 'media'),
    '85': ('საინფორმაციო ეკრანი', 'cluster'), '86': ('აუდიოგამაძლიერებელი', 'media'), '89': ('საპროექციო ეკრანი', 'cluster'), '8B': ('მესამე რიგის სავარძლების ბლოკი', 'doors'), '8D': ('წინა მართვის პანელი', 'media'), '8E': ('უკანა მართვის პანელი', 'media'), '91': ('ჰიბრიდის ბატარეის ბლოკი', 'battery'), '92': ('ბატარეის მართვის ბლოკი (BMS)', 'battery'),
    '93': ('წევის ბატარეის ბლოკი (LBC)', 'battery'), '94': ('12 ვ ბატარეის ბლოკი', 'battery'), '95': ('ელექტრომობილის მთავარი ბლოკი (EVC)', 'battery'), '96': ('ავტომობილის მთავარი ბლოკი (VCM)', 'body'), '97': ('დამტენ სადგურთან კავშირის ბლოკი', 'battery'), '98': ('კლიმატის მეორე ბლოკი', 'climate'), '99': ('კონდიციონერის კომპრესორი', 'climate'), 'A0': ('დისტანციური პარკინგის ბლოკი', 'adas'),
    'A1': ('კუზოვის დამატებითი ბლოკი', 'body'), 'A2': ('საჭის კოლონის ბლოკი', 'steering'), 'A3': ('მარჯვენა ელექტროკარის ბლოკი', 'doors'), 'A4': ('მარცხენა ელექტროკარის ბლოკი', 'doors'), 'A5': ('მძღოლის კარის ბლოკი', 'doors'), 'A6': ('მგზავრის კარის ბლოკი', 'doors'), 'A7': ('საბარგულის ელექტროკარი', 'doors'), 'A8': ('წევის ბატარეის მეორე ბლოკი (LBC2)', 'battery'), 'A9': ('საბარგულის ავტომატური ბლოკი', 'doors'),
    'AA': ('მართვის რეჟიმების ბლოკი', 'body'), 'AB': ('ციფრული გასაღების ბლოკი', 'body'), 'AC': ('უკანა სავარძლების ბლოკი', 'doors'), 'AF': ('საჭის გადამრთველების ბლოკი', 'steering'), 'B0': ('ელექტროკარის შიდა ბლოკი', 'doors'), 'B1': ('ციფრული გასაღების ბლოკი (UWB)', 'body'), 'C0': ('უგასაღებო წვდომის ბლოკი (HFM)', 'body'), 'C3': ('ტრანსაქსის ბლოკი', 'transmission'),
    'CD': ('სალონის რადარი', 'airbag'), 'CE': ('წინა მარცხენა რადარი', 'adas'), 'CF': ('წინა მარჯვენა რადარი', 'adas'), 'D0': ('ქსელური კარიბჭე 2', 'body'), 'D1': ('უსაფრთხოების კარიბჭე (S-GW)', 'body'), 'D2': ('უსაფრთხოების კარიბჭე 3', 'body'), 'D3': ('AdBlue დოზირების ბლოკი', 'engine'), 'D4': ('უსაფრთხოების კარიბჭე 4', 'body'), 'D5': ('გადაუდებელი გამოძახების ბლოკი (eCall)', 'media'),
    'D7': ('სწრაფი დატენვის ბლოკი (CHAdeMO)', 'battery'), 'D8': ('ლიდარი', 'adas'), 'D9': ('ჰაერის ჟალუზის ბლოკი', 'engine'), 'DA': ('ელექტრომობილის მთავარი ბლოკი (EVC)', 'battery'), 'DB': ('წევის ბატარეის ბლოკი (LBC)', 'battery'), 'DC': ('წევის ბატარეის მეორე ბლოკი (LBC2)', 'battery'), 'DD': ('DC/DC გარდამქმნელის ბლოკი', 'battery'), 'DE': ('ბორტის დამტენი (BCB)', 'battery'),
    'DF': ('წევის ელექტროძრავის ინვერტორი', 'battery'), 'E0': ('საწვავის ორთქლის სისტემის ბლოკი', 'engine'), 'E1': ('AdBlue დოზირების ბლოკი', 'engine'), 'E2': ('მუხრუჭის ელექტროამძრავი', 'brakes'), 'E3': ('მაღალი ძაბვის სტარტერ-გენერატორი', 'engine'), 'E5': ('უკანა ინვერტორი', 'battery'), 'E9': ('უკანა მარცხენა ინვერტორი', 'battery'), 'EA': ('უკანა მარჯვენა ინვერტორი', 'battery'),
    'EB': ('უსაფრთხოების კარიბჭე 2', 'body'), 'EC': ('გადაცემათა კოლოფის ბლოკი', 'transmission'), 'F7': ('მარცხენა კარის ბლოკი', 'doors'), 'F8': ('მარჯვენა კარის ბლოკი', 'doors')}


def x_canze():
    out = []
    cars = {'ZOE': ('Zoe (2012–2019)', [('Renault', 'Zoe', 2012, 2019, 1)]), 'ZOE_Ph2': ('Zoe (2019+)', [('Renault', 'Zoe', 2019, None, 1)]),
            'Twingo_3_Ph2': ('Twingo III (2019+)', [('Renault', 'Twingo', 2019, None, 1), ('Renault', 'Twingo', 2014, 2018, 0), ('smart', 'fortwo', 2014, None, 0), ('smart', 'forfour', 2014, None, 0)])}
    for d, (md, ln) in cars.items():
        base = f'{R}/fesch_CanZE/app/src/main/assets/{d}/'
        c = Car('fesch_CanZE', 'canze', 'Renault', md, ln)
        E = {}
        for l in open(base + '_Ecus.csv', encoding='utf-8'):
            t = [x.strip() for x in l.rstrip('\n').split(',')]
            if l.startswith('#') or len(t) < 9 or not re.fullmatch(r'[0-9a-fA-F]{3,8}', t[3]) or not re.fullmatch(r'[0-9a-fA-F]{3,8}', t[4]) or t[3].lower() == t[4].lower():
                continue
            ses = next((x[2:].upper() for x in t[8:] if re.fullmatch(r'(?i)50[0-9a-f]{2}', x)), None)
            E[t[3].upper()] = (t[4].upper(), t[5], ses if ses in ('C0', '03') else None, t[0])
        for r, (q, m, ses, nm) in E.items():
            i = next((k for k, v in PLAN.items() if q in v), None)
            ka, z = CZ_ECU.get(m) or DDT.get(i) or ('ელექტრონული ბლოკი ' + m, 'other')
            c.ecu(q, r, ka, z)
            f = base + m + '_Dtcs.csv'
            if os.path.exists(f):
                for l in open(f, encoding='utf-8', errors='replace'):
                    k, _, n = l.rstrip('\n').partition(',')
                    k = k.strip().upper()
                    if re.fullmatch(r'[0-9A-F]{4}|[0-9A-F]{2}', k) and n.strip():
                        c.d['dtc'].append([q, k, n.strip()])
        seen = set()
        # ერთი ველი ზოგჯერ ორ ფაილშია და ნიშანი მხოლოდ ერთში წერია (ZOE 223018: ტემპერატურა)
        SG = {(t[1].strip().upper(), t[8].strip().upper(), t[2].strip(), t[3].strip(), float(t[4])) for f in glob.glob(base + '*_Fields.csv') for t in (l.split(',') for l in open(f, encoding='utf-8', errors='replace') if not l.startswith('#')) if len(t) > 11 and re.fullmatch(r'(?i)1[0-9a-f]{2}', t[10].strip()) and re.fullmatch(r'-?[\d.]+', t[4].strip())}
        for f in sorted(glob.glob(base + '*_Fields.csv')):
            for l in open(f, encoding='utf-8', errors='replace'):
                t = l.rstrip('\r\n').split(',')
                if l.startswith('#') or len(t) < 12:
                    continue
                rq, r = t[8].strip().upper(), t[1].strip().upper()
                if rq[:2] not in ('21', '22') or len(rq) != (4 if rq[:2] == '21' else 6) or r not in E:
                    continue
                try:
                    a, b, res, off, op = int(t[2]), int(t[3]), float(t[4]), float(t[5]), int(t[10], 16)
                except ValueError:
                    STAT['canze_bad_number'] += 1
                    continue
                e = 24 if rq[:2] == '22' else 16
                nm = re.sub(r'^\(?[$]?\d+[A-Z]?\)?_[\d#]+_\d+_', '', t[11].strip())
                nm = re.sub(r'\((?:[A-Z][a-z]{1,2}_|W|S|B|E|N)[\w\[\]. ]+\)|\b[NZVTIB][a-z]{2}_\w+(?:\[\d+\])?$', '', nm)
                nm = re.sub(r'^\(\$[0-9A-F]+\)\s*|^[0-9A-F]{2,4} (?=\D)', '', re.sub(r'^\d+[_ ]\d+[_ ]', '', nm))
                nm = re.sub(r'^(?:IH|VL|OLB|OLW|LCM\d*)[_ ]', '', re.sub(r'[.\[](\d+)\]?$', r' #\1', nm))
                nm = re.sub(r'(?<=[a-z])(?=[A-Z][a-z])|(?<=[A-Za-z])\.(?=[A-Za-z])', ' ', nm.replace('_', ' '))
                nm = re.sub(r'(?<=[A-Z]{3}) S(?= #|$)', '', re.sub(r'\s+', ' ', nm)).strip()
                lst = {k.strip(): v.strip() for k, _, v in (x.partition(':') for x in ','.join(t[12:]).split(';')) if k.strip().lstrip('-').isdigit() and v.strip()} if len(t) > 12 else {}
                u, ty = unit(t[7]), op & 0x700
                n = b - a + 1
                if a < e or n < 1 or n > 64 or ty in (0x200, 0x400) or not nm or DROP.search(t[11]) or not (u or lst):
                    STAT['canze_config_skipped'] += 1
                    continue
                k = (r, rq, a, b)
                if k in seen:
                    continue
                seen.add(k)
                q, m, ses, _ = E[r]
                c.add(q, r, rq[:2], rq[2:], sig('CZ_%s_%d' % (rq, a - e), nm, dict(bix=a - e, len=n, mul=res, add=-off * res, sign=ty == 0x100 or (r, rq, t[2].strip(), t[3].strip(), res) in SG), u, lst or None), ses)
        out.append(c.d)
    return out


def x_wican():
    P = json.load(open(f'{R}/meatpiHQ_wican-fw/.vehicle_profiles/params.json'))
    MK = {'vw': 'Volkswagen', 'bmw': 'BMW', 'mg': 'MG', 'gmc': 'GMC', 'byd': 'BYD', 'kmg': 'KGM', 'ram': 'RAM', 'gwm': 'GWM', 'gac': 'GAC', 'citroen': 'Citroën', 'smart': 'smart', 'mini_cooper': 'MINI', 'Skoda': 'Škoda', 'bt1': 'Chevrolet'}
    MD = {'citroen/c-zero': ['C-Zero'], 'peugeot/ion': ['iOn'], 'mitsubishi/imiev': ['i-MiEV'], 'opel/ampere-e': ['Ampera-e'], 'opel/ampere-e-2019': ['Ampera-e'], 'fiat/eUlysse': ['Ulysse', 'Ulysse III'], 'fiat/600e': ['600', '600e'], 'peugeot/e-208': ['e-208'], 'opel/mokka-e': ['Mokka-e', 'Corsa-e'], 'opel/astra': ['Astra L', 'Astra'],
          'opel/opel': ['*'], 'smart/#1': ['1', '3'], 'smart/eq': ['fortwo', 'forfour'], 'renault/kangoo-ze': ['Kangoo'], 'renault/megane': ['Megane E-Tech', 'Megane'], 'dacia/spring': ['Spring'], 'dacia/spring-2025-lfp': ['Spring'], 'renault/twizy': ['Twizy'], 'renault/Renault Zoe Ph2 (2020)': ['Zoe'], 'renault/Renault Zoe R110': ['Zoe'],
          'porsche/987': ['Boxster', 'Cayman'], 'porsche/taycan': ['Taycan'], 'ford/focus_rs_mk3': ['Focus RS'], 'ford/transit': ['Transit'], 'chrysler/pacifica': ['Pacifica'], 'jaguar/i-pace': ['I-Pace'], 'mg/mg5-marvel-zs': ['MG5', 'Marvel R', 'ZS EV'], 'mazda/ez6': ['EZ-6', '6e'], 'maxus/t90': ['T90'], 'xpeng/xpeng_g6': ['G6'],
          'zeekr/zeekr-001': ['001'], 'gac/aion-v': ['Aion V'], 'geely/ex5': ['EX5'], 'geely/geometry': ['Geometry C'], 'byd/seal': ['Seal'], 'byd/dolphin': ['Dolphin'], 'byd/atto3': ['Atto 3'], 'subaru/outback_gen6': ['Outback'], 'toyota/hilux': ['Hilux'], 'toyota/sienna': ['Sienna'], 'toyota/rav4': ['RAV4'], 'toyota/corolla': ['Corolla'],
          'toyota/bz4x': ['bZ4X'], 'volvo/xc40': ['XC40'], 'volvo/xc40_bev': ['XC40'], 'volvo/xc60': ['XC60'], 'audi/a3': ['A3'], 'honda/clarity-2018': ['Clarity'], 'honda/prologue': ['Prologue'], 'mitsubishi/outlander': ['Outlander'], 'mitsubishi/outlander-2025': ['Outlander'], 'nissan/ariya': ['Ariya'], 'nissan/leaf-aze0': ['Leaf'],
          'nissan/leaf-ze1': ['Leaf'], 'nissan/leaf-ze1-2018-': ['Leaf'], 'vw/e-golf': ['e-Golf'], 'vw/e-up': ['e-Up'], 'vw/id': ['ID.3', 'ID.4', 'ID.5'], 'vw/ev_meb': ['ID.3', 'ID.4', 'ID.5', 'ID.7'], 'Skoda/elroq': ['Elroq'], 'Skoda/skoda_karoq': ['Karoq'], 'Cupra/seat_leon': ['Leon'], 'kia/ev6': ['EV6'], 'kia/ev6_77kWh': ['EV6'],
          'kia/niro-ev': ['Niro'], 'kia/niro-phev': ['Niro'], 'kia/nirosoulkona-ev': ['Niro', 'Soul'], 'hyundai/kona': ['Kona', 'Kona Electric'], 'hyundai/ioniq5-6': ['Ioniq 5', 'Ioniq 6'], 'hyundai/ioniq5-6_77kWh': ['Ioniq 5', 'Ioniq 6'], 'hyundai/ioniq5_72kWh': ['Ioniq 5'], 'hyundai/ioniq9': ['Ioniq 9'], 'hyundai/ioniq-2017': ['Ioniq'],
          'hyundai/ioniq_hev': ['Ioniq'], 'hyundai/hyundai_ioniq_electric_38kwh_2021': ['Ioniq'], 'chevrolet/bolt': ['Bolt EV', 'Bolt'], 'chevrolet/volt': ['Volt'], 'gmc/sierra': ['Sierra'], 'gmc/sierra-ev': ['Sierra EV', 'Sierra'], 'genesis/genesis': ['GV60', 'G80', 'GV70'], 'ram/Promaster-3500-2019': ['ProMaster'], 'kmg/torres': ['Torres'], 'bt1/bt1': ['Blazer EV', 'Equinox EV', 'Silverado EV']}
    out = []
    for f in sorted(glob.glob(f'{R}/meatpiHQ_wican-fw/vehicle_profiles/*/*.json')):
        k = f.split('vehicle_profiles/')[1][:-5]
        d, _, n = k.partition('/')
        ms = MD.get(k) or MD.get(k[0].lower() + k[1:])
        if not ms:
            STAT['wican_no_model:' + k] += 1
            continue
        mk = MK.get(d, d.title())
        j = json.load(open(f))
        c = Car('meatpiHQ_wican-fw', 'wican', mk, ms[0], [(mk, m, None, None, 0 if m == '*' else 1) for m in ms])
        for p in j.get('pids', []):
            at = {'SH': None, 'CRA': None, 'CP': '18', 'CEA': None}
            for x in (j.get('init') or '').upper().split(';') + (p.get('pid_init') or '').upper().split(';'):
                m = re.fullmatch(r'\s*(?:AT)\s*(SH|CRA|CP|CEA)\s*([0-9A-F]*)\s*', x)
                if m:
                    at[m[1]] = m[2] or None
                    if m[1] == 'SH':
                        at['CRA'] = None
            cm = (p.get('pid') or '').upper().replace(' ', '')
            if cm[:2] not in ('21', '22') or at['CEA'] or not at['SH']:
                STAT['wican_other_service'] += 1
                continue
            L = 4 if cm[:2] == '21' else 6
            if len(cm) not in (L, L + 1):
                STAT['wican_batched'] += 1
                continue
            cm = cm[:L]
            q = at['SH'] if len(at['SH']) == 3 else at['CP'].zfill(2) + at['SH'][-6:]
            r = at['CRA'] or ''
            if len(q) == 8 and len(r) not in (0, 8) or len(q) == 3 and len(r) not in (0, 3):
                STAT['wican_address'] += 1
                continue
            if not r:
                if len(q) == 3 and (q.startswith('7E') or mk in ('Hyundai', 'Kia', 'Genesis')):
                    r = '%X' % (int(q, 16) + 8)
                elif len(q) == 8 and q[2:4] == 'DA' and q[6:] == 'F1':
                    r = q[:4] + 'F1' + q[4:6]
                else:
                    STAT['wican_no_response_id'] += 1
                    continue
            ps = p.get('parameters', {})
            ps = ps if isinstance(ps, dict) else {x.get('name'): x.get('expression') for x in ps}
            multi = any(int(x) > 7 for e in ps.values() for x in re.findall(r'[BS](\d+)', str(e or '')))
            for nm, e in ps.items():
                if not e:
                    continue
                try:
                    g = wican(str(e).replace(' ', ''), multi, L // 2)
                except (ValueError, SyntaxError) as x:
                    STAT['wican_formula_skipped'] += 1
                    continue
                pr = P.get(nm, {})
                c.add(q, r, cm[:2], cm[2:], sig('WC_' + nm, pr.get('description') or nm.replace('_', ' '), g, unit((pr.get('settings') or {}).get('unit'))))
        if c.d['cmds']:
            out.append(c.d)
    return out


PJ = json.load(open(f'{R}/cedricp_ddt4all/src/ddt4all/resources/projects.json'))['projects']
PLAN = {}
for _v in PJ.values():
    for _i in _v['addressing']:
        for _t in ('dnat', 'dnat_ext'):
            _a = (_v.get(_t) or {}).get(_i)
            if _a:
                PLAN.setdefault(_i, set()).add(_a.upper())


def x_ddt():
    MM = {'Alpine': 'Alpine', 'Renault': 'Renault', 'Dacia': 'Dacia', 'Nissan': 'Nissan', 'Lada': 'Lada', 'Infiniti': 'Infiniti', 'Mitsubishi': 'Mitsubishi'}
    g = collections.OrderedDict()

    def put(mk, md, y0, v):
        s = g.setdefault((mk, md, y0), collections.OrderedDict())
        for i in v['addressing']:
            if i not in DDT:
                continue
            for dn, sn in (('dnat', 'snat'), ('dnat_ext', 'snat_ext')):
                q, r = (v.get(dn) or {}).get(i), (v.get(sn) or {}).get(i)
                if q and r and q != r and re.fullmatch(r'[0-9A-Fa-f]{3}|[0-9A-Fa-f]{8}', q) and len(q) == len(r):
                    s.setdefault((q.upper(), r.upper()), i)
    for k, v in PJ.items():
        m = re.match(r'\[(.+?)\] - (\w+) ?(.*)', k)
        if not m:
            continue
        mk = MM.get(m[2])
        if k.startswith('[EDISON]'):
            put('smart', 'fortwo', 2014, v)
            put('smart', 'forfour', 2014, v)
        elif 'Citan' in k:
            put('Mercedes-Benz', 'Citan', 2012, v)
        if mk:
            put(mk, '*', None, v)
    out = {}
    for (mk, md, y0), s in g.items():
        if mk == 'Alpine':      # სხვა ბაზებში ეს მარკა საერთოდ არ არის: მოდელი ცალკე ჩანს, თორემ მარკის სია ცარიელი გაიხსნებოდა
            alpine = s
            continue
        out.setdefault(json.dumps(sorted((q, r, i) for (q, r), i in s.items())), []).append((mk, md, y0, None, 0))
    res = []
    for js, ln in out.items():
        c = Car('cedricp_ddt4all', 'ddt4all', ln[0][0], 'ბლოკების მისამართები', ln)
        for q, r, i in json.loads(js):
            c.ecu(q, r, *DDT[i], 2018 if len(q) == 8 else None)
        res.append(c.d)
    c = Car('cedricp_ddt4all', 'ddt4all', 'Alpine', 'A110', [('Alpine', 'A110', 2017, None, 1), ('Alpine', '*', None, None, 0)])
    for (q, r), i in alpine.items():
        c.ecu(q, r, *DDT[i], 2018 if len(q) == 8 else None)
    return res + [c.d]


def x_psadtc():
    """arduino-psa-diag: ბლოკის მოდელი → კოდები; მისამართი ECU_LIST.md-დან"""
    D = f'{R}/ludwig-v_arduino-psa-diag/'
    ids = {}
    for l in open(D + 'ECU_LIST.md', encoding='utf-8'):
        t = [x.strip() for x in l.strip().strip('|').split('|')]
        m = re.fullmatch(r'>([0-9A-F]{3}):([0-9A-F]{3})', t[2]) if len(t) > 2 else None
        if m:
            for e in t[1].split(','):
                ids.setdefault(e.strip().upper(), int(m[1], 16))
    rows = []
    for f in sorted(glob.glob(D + 'dtc/*.md')):
        e = os.path.basename(f)[:-3].upper()
        for k, n in re.findall(r'^\| *([PCBU][0-9A-F]{4}|[0-9A-F]{4}) *\| *(.*?) *\|\s*$', open(f, encoding='utf-8').read(), re.M):
            if n:
                rows.append([e, ids.get(e), k if k[0] in 'PCBU' and len(k) == 5 else 'x' + k, n])
    return rows


if __name__ == '__main__':
    es, refs = x_esco()
    d = {'open': {'cars': es + x_ovms() + x_edbms() + x_evdash() + x_iternio(), 'mfr': x_vwflash(), 'psa': []}, 'gpl': {'cars': x_canze() + x_wican() + x_ddt(), 'mfr': [], 'psa': x_psadtc()}}
    json.dump(d, open(f'{S}/stage/extra.json', 'w'), ensure_ascii=False)
    json.dump(refs, open(f'{S}/stage/extra_refs.json', 'w'), ensure_ascii=False)
    for k, v in d.items():
        print(k, 'მანქანა', len(v['cars']), 'ბრძანება', sum(len(c['cmds']) for c in v['cars']), 'სიგნალი', sum(len(x['signals']) for c in v['cars'] for x in c['cmds']), 'ბლოკი', sum(len(c['ecu']) for c in v['cars']), 'კოდი', sum(len(c['dtc']) for c in v['cars']) + len(v['mfr']) + len(v['psa']))
        for c in v['cars']:
            print('  ', c['src'], c['make'], c['model'], len(c['cmds']), sum(len(x['signals']) for x in c['cmds']), len(c['ecu']), len(c['dtc']))
    print(len(refs), dict(STAT))

#!/usr/bin/env python3
"""ინგლისური ტექნიკური სათაურების ქართულ შედგენილ სათაურებად გარდაქმნა (ოფლაინ, დეტერმინისტული).

ლექსიკონი: lexicon_nouns.txt, lexicon_adj.txt, lexicon_phrases.txt, lexicon_more.txt, lexicon_extra.txt
შედეგი: (ტექსტი, უცნობი_სიტყვების_სია). უცნობი სიტყვის შემთხვევაში თარგმანი სრულად არ ითვლება.
"""
import html
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
VOW = 'აეიოუ'


class N:  # არსებითი
    __slots__ = ('nom', 'gen')

    def __init__(self, nom, gen=None):
        self.nom, self.gen = nom, gen


def _split_paren(w):
    m = re.match(r'^(.*?)(\s*\([^()]*\))$', w)
    return (m.group(1), m.group(2)) if m else (w, '')


def genitive(n):
    if n.gen:
        return n.gen
    w, p = _split_paren(n.nom)
    c = w[-1]
    if not ('ა' <= c <= 'ჰ'):
        return w + '-ის' + p
    if w.endswith('ებელი'):      # მომხმარებელი → მომხმარებლის
        return w[:-3] + 'ლის' + p
    if c == 'ი':
        return w[:-1] + 'ის' + p
    if c in 'აე':
        return w[:-1] + 'ის' + p
    return w + 'ს' + p


def _dropi(words):
    # მსაზღვრელი მიცემითში კარგავს -ი-ს: მაღალი წნევა → მაღალ წნევას
    out = []
    for w in words:
        if w in ADJ_KA and w.endswith('ი') and len(w) > 4:
            w = w[:-1]
        out.append(w)
    return out


def case(n, kind):
    """kind: nom gen dat in on from with inst for by during after before without due until"""
    if kind == 'nom':
        return n.nom
    g = genitive(n)
    if kind == 'gen':
        return g
    if kind == 'for':
        a, p = _split_paren(g)
        return a + 'თვის' + p
    post = {'by': 'მიერ', 'during': 'დროს', 'after': 'შემდეგ', 'before': 'წინ', 'without': 'გარეშე',
            'due': 'გამო', 'about': 'შესახებ', 'towards': 'მიმართ', 'under': 'ქვეშ', 'above': 'ზემოთ',
            'near': 'გვერდით', 'behind': 'უკან', 'inplace': 'ნაცვლად', 'accord': 'მიხედვით', 'via': 'მეშვეობით'}
    if kind in post:
        return g + ' ' + post[kind]
    w, p = _split_paren(n.nom)
    c = w[-1]
    lat = not ('ა' <= c <= 'ჰ')
    if kind == 'from':
        a, p2 = _split_paren(g)
        if lat:
            return w + '-დან' + p
        if a.endswith('ის'):
            return a[:-1] + 'დან' + p2
        return w + 'დან' + p
    if kind == 'inst':
        a, p2 = _split_paren(g)
        if lat:
            return w + '-ით' + p
        if a.endswith('ის'):
            return a[:-1] + 'თ' + p2
        return w + 'თი' + p
    ws = w.split(' ')
    w = ' '.join(_dropi(ws[:-1]) + ws[-1:])
    base = w[:-1] if (c == 'ი' and not lat) else w
    if lat:
        base += '-'
    suf = {'dat': 'ს', 'in': 'ში', 'on': 'ზე', 'with': 'თან' if (c == 'ი' or lat) else 'სთან', 'until': 'მდე'}[kind]
    if kind == 'until' and c == 'ი' and not lat:
        base = w
    return base + suf + p


NOUN, ADJ, PH_N, PH_T, PH_A, VERB = {}, {}, {}, {}, {}, {}
ADJ_KA = set()
PLAIN = {}


def _load():
    def rows(f):
        p = os.path.join(HERE, f)
        if not os.path.exists(p):
            return
        for ln in open(p, encoding='utf-8'):
            ln = ln.rstrip('\n')
            if not ln.strip() or ln.startswith('#') or '=' not in ln:
                continue
            yield ln.split('=', 1)

    def noun(ka):
        a, _, b = ka.partition('~')
        return N(a.strip(), b.strip() or None)

    def adj(en, ka):
        a, _, b = ka.partition('|')
        for e in en.split(','):
            ADJ[e.strip()] = (a.strip(), b.strip())
        for w in a.split():
            ADJ_KA.add(w)

    for en, ka in rows('lexicon_nouns.txt'):
        for e in en.split(','):
            e = e.strip()
            if ' ' in e:
                PH_N[e] = noun(ka)
            else:
                NOUN[e] = noun(ka)
    for en, ka in rows('lexicon_adj.txt'):
        adj(en, ka)
    for f in ('lexicon_phrases.txt', 'lexicon_codes.txt', 'lexicon_extra.txt', 'lexicon_more.txt'):
        for en, ka in rows(f):
            t, _, e = en.partition(' ')
            e = e.strip()
            if t == 'N':
                for x in e.split(';'):
                    x = x.strip()
                    if ' ' in x or '/' in x or '&' in x:
                        PH_N[x] = noun(ka)
                    else:
                        NOUN[x] = noun(ka)
            elif t == 'T':
                for x in e.split(';'):
                    PH_T[x.strip()] = ka.strip()
            elif t == 'A':
                a, _, b = ka.partition('|')
                for x in e.split(';'):
                    x = x.strip()
                    if ' ' in x or '-' in x or '/' in x:
                        PH_A[x] = (a.strip(), b.strip())
                    else:
                        ADJ[x] = (a.strip(), b.strip())
                for w in a.split():
                    ADJ_KA.add(w)
            elif t == 'V':
                for x in e.split(';'):
                    VERB[x.strip()] = noun(ka)
            elif t == 'P':
                PLAIN[e.lower()] = ka.strip()


_load()
PHMAX = max((len(k.split()) for d in (PH_N, PH_T, PH_A) for k in d), default=1)
SKIP = {'the', 'a', 'an', 'its', 'this', 'that', 'these', 'their', 'which', 'his', 'your'}
BE = {'is', 'are', 'was', 'were', 'be', 'been', 'being', 'has', 'have', 'had', 'having'}
PREP = {'of': 'gen', 'for': 'for', 'from': 'from', 'in': 'in', 'into': 'in', 'within': 'in', 'inside': 'in', 'on': 'on',
        'onto': 'on', 'at': 'on', 'with': 'inst', 'by': 'by', 'during': 'during', 'after': 'after', 'following': 'after',
        'before': 'before', 'without': 'without', 'to': 'to', 'until': 'until', 'since': 'from', 'via': 'via',
        'through': 'via', 'under': 'under', 'above': 'above', 'below': 'under', 'near': 'near', 'behind': 'behind',
        'towards': 'towards', 'per': 'on', 'between': 'between', 'when': 'when', 'if': 'when', 'while': 'when',
        'against': 'on', 'over': 'on', 'as': 'as', 'than': 'than', 'where': 'when', 'once': 'when', 'upon': 'on'}
ROMAN = {'i', 'ii', 'iii', 'iv', 'v', 'vi'}
CODEISH = re.compile(r'^(?=.*\d)[a-z0-9_.+\-#&*/%°:<>=]+$', re.I)
NUM = re.compile(r'^[#№]?\d+([.,]\d+)?$')
UNIT_KA = {'km/h': 'კმ/სთ', 'km': 'კმ', 'mph': 'მილი/სთ', 'rpm': 'ბრ/წთ', '°c': '°C', 'bar': 'ბარი', 'kpa': 'კპა', 'mbar': 'მბარი',
           'v': 'ვ', 'volts': 'ვ', 'mv': 'მვ', 'ma': 'მა', 'kw': 'კვტ', 'kwh': 'კვტ·სთ', 'nm': 'ნმ', 'ms': 'მწმ', 's': 'წმ', 'ohm': 'ომი',
           'ohms': 'ომი', 'hz': 'ჰც', 'khz': 'კჰც', 'mm': 'მმ', 'cm': 'სმ', 'kg': 'კგ', 'min': 'წთ', '%': '%', '°': '°', 'mm3': 'მმ³',
           'litres': 'ლ', 'l': 'ლ', 'g': 'გ', 'w': 'ვტ', 'amps': 'ა', 'mhz': 'მჰც', 'm': 'მ', 'deg': '°', 'psi': 'psi', 'degc': '°C'}
KEEP = {'b+', 'pcv', 'utc', 'url', 'obc', 'bmu', 'hdc', 'rke', 'asr+', 'dcdc', 'db', 'jtd', 'cac', 'lka', 'rf', 'hydractive', 'picasso', 'aircross', 'brio', 'emf', 'niro', 'abs', 'esp', 'can', 'lin', 'egr', 'dpf', 'fap', 'scr', 'nox', 'usb', 'gps', 'led', 'bsi', 'bsm', 'vvt', 'vin', 'asr', 'tpms', 'ebs',
        'uds', 'kwp', 'obd', 'ev', 'hv', 'dc', 'ac', 'ptc', 'ntc', 'pwm', 'eco', 'soc', 'soh', 'hev', 'phev', 'bms', 'epb', 'eps', 'acc',
        'srs', 'dab', 'fm', 'am', 'cd', 'dvd', 'mp3', 'bluetooth', 'wifi', 'wi-fi', 'nfc', 'rfid', 'sms', 'hd', 'gsm', '3g', '4g', '5g', 'lte',
        'umts', 'aux', 'hdmi', 'lvds', 'ethernet', 'flexray', 'iso', 'xenon', 'halogen', 'amvar', 'afil', 'eobd', 'id', 'ok', 'pid', 'did',
        'dtc', 'ecu', 'cvt', 'dsg', 'awd', '4wd', '2wd', 'rwd', 'fwd', 'lpg', 'cng', 'e85', 'ffv', 'nvram', 'eeprom', 'most', 'uwb', 'ble',
        'android', 'carplay', 'apple', 'google', 'siri', 'alexa', 'bosch', 'delphi', 'siemens', 'valeo', 'continental', 'magneti', 'marelli',
        'sagem', 'aisin', 'peugeot', 'citroen', 'citroën', 'opel', 'fiat', 'vauxhall', 'toyota', 'mitsubishi', 'ds', 'renault', 'nissan',
        'bmw', 'ford', 'gm', 'tesla', 'hyundai', 'kia', 'visteon', 'denso', 'trw', 'hella', 'lear', 'johnson', 'nxp', 'ate', 'jtekt'}


MULTIPREP = [(re.compile(r'\b' + a + r'\b', re.I), b) for a, b in [
    ('due to', 'becauseof'), ('because of', 'becauseof'), ('caused by', 'becauseof'), ('according to', 'accordingto'),
    ('instead of', 'insteadof'), ('in front of', 'before'), ('received by', 'by'), ('as well as', 'and'),
    ('in order to', 'to'), ('out of', 'from'), ('prior to', 'before'), ('in relation to', 'accordingto'),
    ('depending on', 'accordingto'), ('by means of', 'via'), ('in case of', 'during'), ('in the event of', 'during'), ('at the time of', 'during')]]
PREP.update({'becauseof': 'due', 'accordingto': 'accord', 'insteadof': 'inplace', 'across': 'on', 'about': 'about', 'around': 'on', 'because': 'when',
             'except': 'without', 'but': 'when', 'then': 'after', 'whether': 'when', 'past': 'after', 'inside': 'in', 'along': 'on'})


def ordinal(num, noun):
    n = num.lstrip('#№')
    if n == '1':
        return '1-ლი ' + noun
    if n.isdigit() and int(n) <= 20:
        return 'მე-%d ' % int(n) + noun
    if n.isdigit():
        return '%d-ე ' % int(n) + noun
    return n + ' ' + noun


def tokenize(s):
    for a, b in MULTIPREP:
        s = a.sub(b, s)
    s = re.sub(r'\bno\.\s*(?=\d)', '№', s, flags=re.I)
    s = re.sub(r'\bn°\s*(?=\d)', '№', s, flags=re.I)
    s = s.replace('’', "'").replace('‑', '-').replace('–', '-')
    s = re.sub(r'(?<=\d)\s*°\s*C\b', ' °C', s)
    return re.findall(r"[A-Za-zÀ-ÿ0-9µ°#%№][A-Za-zÀ-ÿ0-9µ°#%'._+&*/\-]*|[&/+=<>≤≥]+", s)


class Item:
    __slots__ = ('k', 'v', 'pred', 'raw')

    def __init__(self, k, v, pred='', raw=''):
        self.k, self.v, self.pred, self.raw = k, v, pred, raw


def lookup_word(w, orig):
    """→ Item ან None"""
    if w in NOUN:
        # ზოგი სიტყვა ორივეა; ზედსართავს ენიჭება უპირატესობა კონტექსტში (იხ. items)
        return Item('n', NOUN[w], raw=w)
    if w in ADJ:
        return Item('a', ADJ[w][0], ADJ[w][1], raw=w)
    if NUM.match(w):
        return Item('d', w.lstrip('#'), raw=w)
    if w in UNIT_KA and orig != orig.upper():
        return Item('u', UNIT_KA[w], raw=w)
    if len(orig) == 1 and orig.isalpha():
        return Item('d', orig.upper(), raw=w)
    if w in KEEP:
        return Item('n', N(orig.upper() if len(orig) <= 4 and w not in ('ble',) else orig), raw=w)
    if CODEISH.match(orig):
        return Item('d', orig, raw=w)
    if orig.isupper() and 2 <= len(orig) <= 6 and orig.isalpha() and w not in VERB:
        return Item('n', N(orig), raw=w)
    # სიტყვა დეფისით ან წილადით
    for sep in ('/', '-', '&'):
        if sep in w:
            parts = [p for p in w.split(sep) if p]
            op = [p for p in orig.split(sep) if p]
            its = [lookup_word(p, o) for p, o in zip(parts, op)]
            if len(parts) >= 1 and all(its):
                if len(its) == 1:
                    return its[0]
                if sep == '-' and its[-1].k == 'n':
                    out = [_txt(i, 'gen' if i.k == 'n' else 'nom') for i in its[:-1]]
                    pre = ' '.join(out)
                    v = its[-1].v
                    return Item('n', N(pre + ' ' + v.nom, pre + ' ' + genitive(v)), raw=w)
                if sep == '-':
                    return Item('a', ' '.join(_txt(i, 'gen' if (i.k == 'n' and j < len(its) - 1) else 'nom') for j, i in enumerate(its)),
                                ' '.join(_txt(i, 'nom') if j < len(its) - 1 else (i.pred or _txt(i, 'nom')) for j, i in enumerate(its)), raw=w)
                if all(i.k == 'n' for i in its):
                    return Item('n', N('/'.join(i.v.nom for i in its), '/'.join(genitive(i.v) for i in its)), raw=w)
                if all(i.k in 'ad' for i in its):
                    return Item('a', '/'.join(_txt(i, 'nom') for i in its), '/'.join(i.pred or _txt(i, 'nom') for i in its), raw=w)
                return Item('n', N('/'.join(_txt(i, 'nom') for i in its), '/'.join(_txt(i, 'gen') for i in its)), raw=w)
    # მრავლობითი და კუთვნილებითი
    for suf in ("'s", "s'", 'es', 's'):
        if w.endswith(suf) and len(w) > len(suf) + 2:
            r = lookup_word_simple(w[:-len(suf)])
            if r:
                return r
    return None


def lookup_word_simple(w):
    if w in NOUN:
        return Item('n', NOUN[w], raw=w)
    if w in ADJ:
        return Item('a', ADJ[w][0], ADJ[w][1], raw=w)
    return None


def _txt(it, c):
    if it.k == 'n':
        return case(it.v, c)
    if it.k in 'adu':
        t = it.v
        if c in ('dat', 'in', 'on', 'with', 'until'):
            t = ' '.join(_dropi(t.split(' ')))
        return t
    return it.v


CUR_ADJ = {'gear', 'mode', 'state', 'status', 'time', 'trip', 'cycle', 'speed', 'value', 'vehicle', 'position', 'date', 'software', 'configuration', 'language', 'key', 'level', 'session',
           'driving', 'engine', 'fuel', 'odometer', 'mileage', 'temperature', 'pressure', 'day', 'hour', 'month', 'year', 'week', 'fault', 'dtc', 'phase', 'target', 'torque', 'power', 'capacity', 'energy', 'charge'}


def items(tok, unknown):
    """ტოკენები → Item-ების სია (ფრაზები უპირატესია)."""
    out = []
    i = 0
    low = [t.lower().strip(".'") for t in tok]
    while i < len(tok):
        hit = None
        for n in range(min(PHMAX, len(tok) - i), 1, -1):
            key = ' '.join(low[i:i + n])
            if key in PH_N:
                hit = (n, Item('n', PH_N[key], raw=key))
                break
            if key in PH_A:
                hit = (n, Item('a', PH_A[key][0], PH_A[key][1], raw=key))
                break
        if hit:
            out.append(hit[1])
            i += hit[0]
            continue
        w, o = low[i], tok[i]
        if w in SKIP or w in BE:
            i += 1
            continue
        if w in PH_N:
            out.append(Item('n', PH_N[w], raw=w))
            i += 1
            continue
        if w in PH_A:
            out.append(Item('a', PH_A[w][0], PH_A[w][1], raw=w))
            i += 1
            continue
        if w == 'not' or w == 'non' or w == 'never':
            # not + ზედსართავი
            if i + 1 < len(tok):
                j = i + 1
                while j < len(tok) and (low[j] in SKIP or low[j] in BE):
                    j += 1
                nx = lookup_word(low[j], tok[j]) if j < len(tok) else None
                if nx and nx.k == 'a':
                    p = nx.pred or nx.v
                    neg = ('არ ' + p) if not p.endswith('ია') and not p.endswith('აა') else p[:-1] + ' არ არის'
                    if p.endswith('ია') and not p[:-1].endswith('ი'):
                        neg = p[:-1] + ' არ არის'
                    out.append(Item('a', 'არა-' + nx.v, neg, raw=w))
                    i = j + 1
                    continue
                if nx and nx.k == 'n':
                    out.append(Item('a', 'არა', '', raw=w))
                    i += 1
                    continue
            out.append(Item('a', 'არა', 'არა', raw=w))
            i += 1
            continue
        both = w in NOUN and w in ADJ
        if both:
            # ზედსართავი, თუ მომდევნო სიტყვა არსებითია; სხვა შემთხვევაში არსებითი
            nxt = low[i + 1] if i + 1 < len(tok) else ''
            isn = nxt in NOUN or nxt in ADJ or any(' '.join(low[i + 1:i + 1 + n]) in PH_N for n in range(2, PHMAX + 1))
            if w == 'current':
                isn = isn and i == 0 and nxt in CUR_ADJ
            if isn:
                out.append(Item('a', ADJ[w][0], ADJ[w][1], raw=w))
            else:
                out.append(Item('n', NOUN[w], raw=w))
            i += 1
            continue
        it = lookup_word(w, o)
        if it is None and w in VERB:
            it = Item('n', VERB[w], raw=w)
        if it is None and re.match(r'^[&/+=<>≤≥]+$', o):
            it = Item('c', o, raw=w)
        if it is None:
            unknown.append(o)
            it = Item('n', N(o), raw=w)
        out.append(it)
        i += 1
    return out


SIDE_AFTER = {'bank', 'stage', 'channel', 'row', 'group', 'phase', 'zone', 'level', 'position', 'type', 'version', 'gear', 'cell', 'module', 'no', 'number'}


def modgen(n):
    if re.fullmatch(r'[A-Za-z0-9/&.+\- ]+', n.nom):
        return n.nom
    return genitive(n)


def render_np(its, c='nom', attr=False):
    """თავბოლო არსებითი სახელი; წინა არსებითები ნათესაობითში; ბოლო ზედსართავები → შემასმენელი."""
    if not its:
        return ''
    # ბოლო პრედიკატები
    end = len(its)
    lastn = max((i for i, x in enumerate(its) if x.k == 'n'), default=-1)
    pred = []
    if lastn >= 0:
        j = end
        while j - 1 > lastn and its[j - 1].k == 'a':
            j -= 1
        pred = its[j:end]
        end = j
        if pred and not pred[-1].pred:
            # მდებარეობის აღმნიშვნელი (front left …) წინ გადადის
            its = its[:0] + pred + its[:end]
            end = len(its)
            pred = []
    core = its[:end]
    # ბანკი/სენსორი ნომრით
    out = []
    i = 0
    tail = []
    n = len(core)
    while i < n:
        x = core[i]
        nums = []
        j = i + 1
        while x.k == 'n' and j < n and core[j].k in 'du':
            nums.append(core[j].v)
            j += 1
        rest = any(y.k == 'n' for y in core[j:])
        num = ' '.join(nums)
        if x.k == 'n':
            if nums:
                if x.raw == 'bank' and len(nums) == 1:
                    tail.append('ბანკი ' + num)
                elif x.raw in ('cylinder', 'cyl', 'gear', 'phase', 'row', 'stage') and len(nums) == 1 and nums[0].isdigit():
                    out.append(ordinal(num, modgen(x.v) if rest else case(x.v, c)))
                elif rest:
                    out.append(num + ' ' + modgen(x.v))
                else:
                    out.append(case(x.v, c) + ' ' + num)
            else:
                restn = any(y.k == 'n' for y in core[j:])
                nextc = core[j].k if j < n else ''
                if x.raw == 'bank' and not restn:
                    out.append(case(x.v, c))
                elif restn and nextc != 'c':
                    out.append(modgen(x.v))
                else:
                    # და/ან წინ ბრუნვა იგივე, რაც ბოლოს
                    out.append(case(x.v, c if not restn else c))
        elif x.k == 'c':
            out.append({'&': 'და', '/': '/', '+': '+'}.get(x.v, x.v))
        elif x.k == 'a':
            nx_noun = any(y.k == 'n' for y in core[j:])
            t = x.v if nx_noun or c != 'nom' else (x.v)
            if c in ('dat', 'in', 'on', 'with', 'until') and not any(y.k == 'n' for y in core[j:-1]):
                t = ' '.join(_dropi(t.split(' ')))
            out.append(t)
        else:
            out.append(x.v)
        i = j if x.k == 'n' else i + 1
    s = ' '.join(o for o in out if o)
    if tail:
        s = (s + ', ' if s else '') + ', '.join(tail)
    if pred:
        p = ', '.join((x.pred or x.v) if k == len(pred) - 1 else (x.v) for k, x in enumerate(pred)) if len(pred) == 1 else \
            ' '.join(x.v for x in pred[:-1]) + ' ' + (pred[-1].pred or pred[-1].v)
        s = s + ' — ' + p if s else p
    elif not attr and lastn < 0 and len(its) and c == 'nom' and its[-1].k == 'a' and its[-1].pred:
        # მხოლოდ ზედსართავი(ები): სტატუსი
        s = ' '.join([x.v for x in its[:-1]] + [its[-1].pred])
    return s


CONJ = {'and': 'და', 'or': 'ან', 'and/or': 'და/ან'}


def np(tok, c, unknown, attr=False):
    """NP და/ან კავშირებით"""
    parts, conj, cur = [], [], []
    for t in tok:
        if t.lower() in CONJ:
            parts.append(cur)
            conj.append(CONJ[t.lower()])
            cur = []
        else:
            cur.append(t)
    parts.append(cur)
    its = [items(p, unknown) for p in parts]
    if len(its) == 1:
        return render_np(its[0], c, attr)
    # „front and rear door“ – პირველი ნაწილი მხოლოდ ზედსართავი
    later = any(x.k == 'n' for p in its[1:] for x in p)
    out = render_np(its[0], c, attr or later)
    # „voltage and current sensor“ → ორივე ნათესაობითში, თუ ბოლოს არსებითი მოსდევს და პირველი ერთსიტყვიანია
    for k, cj in enumerate(conj):
        r = render_np(its[k + 1], c, attr or any(x.k == 'n' for p in its[k + 2:] for x in p))
        if out and r:
            out = out + ' ' + cj + ' ' + r
        else:
            out = out or r
    return out


def clause(tok, unknown, c='nom', attr=False):
    """წინდებულებიანი ფრაზა"""
    # პირველი წინდებულის პოვნა ფრაზების მიღმა
    low = [t.lower().strip(".'") for t in tok]
    covered = [False] * len(tok)
    i = 0
    while i < len(tok):
        for n in range(min(PHMAX, len(tok) - i), 1, -1):
            key = ' '.join(low[i:i + n])
            if key in PH_N or key in PH_A:
                for k in range(i, i + n):
                    covered[k] = True
                i += n
                break
        else:
            i += 1
    segs = [[None, []]]
    for k, t in enumerate(tok):
        if low[k] in PREP and not covered[k]:
            if k + 1 < len(tok) or segs[-1][1]:
                if k == len(tok) - 1:
                    # „power on“ ტიპი – ბოლო on/in
                    segs[-1][1].append(t)
                    continue
                segs.append([low[k], []])
                continue
        segs[-1][1].append(t)
    head = np(segs[0][1], c, unknown, attr) if segs[0][1] else ''
    pre, post = [], []
    k = 1
    res = head
    while k < len(segs):
        p, tk = segs[k]
        kind = PREP[p]
        if not tk:
            # ორი წინდებულის მიმდევრობა: მეორე ითვლება
            k += 1
            continue
        if kind == 'gen':
            g = np(tk, 'gen', unknown)
            # „X of Y“ → Y-ის X (მიბმულია უახლოეს წინა ჯგუფზე)
            if post:
                g_txt = g
                post[-1] = (post[-1][0], g_txt + ' ' + post[-1][1])
            else:
                res = (g + ' ' + res).strip()
        elif kind == 'to':
            vb = tk[0].lower()
            if vb in VERB:
                obj = np(tk[1:], 'gen', unknown) if tk[1:] else ''
                g = (obj + ' ' + genitive(VERB[vb])).strip()
                res = g + (' ' + res if res else '')
            else:
                post.append(('to', np(tk, 'towards' if False else 'on', unknown)))
        elif kind == 'between':
            # A and B
            jn = [x.lower() for x in tk]
            if 'and' in jn:
                a = jn.index('and')
                t = np(tk[:a], 'dat', unknown)
                b = np(tk[a + 1:], 'dat', unknown)
                post.append(('between', t + 'ა და ' + b + ' შორის'))
            else:
                post.append(('between', np(tk, 'dat', unknown) + ' შორის'))
        elif kind == 'when':
            post.append(('when', '— როცა ' + np(tk, 'nom', unknown).replace(' — ', ' ')))
        elif kind == 'as':
            post.append(('as', '— როგორც ' + np(tk, 'nom', unknown)))
        elif kind == 'inst' and k == 1 and segs[0][1] and segs[0][1][-1].lower() in ('communication', 'dialogue', 'connection', 'link', 'comms'):
            post.append((p, np(tk, 'with', unknown)))
        elif kind == 'than':
            post.append(('than', ', ვიდრე ' + np(tk, 'nom', unknown)))
        else:
            post.append((p, np(tk, kind, unknown)))
        k += 1
    m = re.match(r'^(.*?) — (.*)$', res)
    ptxt = ' '.join(t for _, t in post)
    if m and ptxt:
        return m.group(1) + ' ' + ptxt + ' — ' + m.group(2)
    return (res + ' ' + ptxt).strip().replace(' ,', ',')


PATTERNS = [
    # DTC-ს გავრცელებული აგებულება
    (r'^(?:lost|loss of) (?:communications?|comm\.?)(?: with| from| to)? (.+)$', 'კავშირი დაკარგულია: {0}'),
    (r'^no (?:communications?)(?: with| from| to)? (.+)$', 'კავშირი არ არის: {0}'),
    (r'^absence of (?:communications?|dialogue)(?: with| from| to)? (.+)$', 'კავშირი არ არის: {0}'),
    (r'^(?:invalid|implausible|incorrect) (?:data|signal|serial data) (?:received )?from (.+)$', 'არასწორი მონაცემები მოდის: {0}'),
    (r'^(?:missing|no) (?:message|data|messages|signal|frame)(?: received)? from (.+)$', 'მონაცემები არ მოდის: {0}'),
    (r'^software incompatibility with (.+)$', 'პროგრამული შეუთავსებლობა: {0}'),
    (r'^control module communication bus (.+)$', 'ბლოკების საკომუნიკაციო სალტე {0}'),
    (r'^(.+?) (?:correlation|correlation error|correlation fault)$', '{0} — ჩვენებები ერთმანეთს არ ემთხვევა'),
    (r'^(.+?) correlation (.+)$', '{0} — ჩვენებები ერთმანეთს არ ემთხვევა ({1})'),
    (r'^no fault$', 'ხარვეზი არ არის'),
    (r'^no (.+)$', '{0} — არ არის'),
    (r'^absence of (?:the )?(.+)$', '{0} — არ არის'),
    (r'^presence of (?:the |an? )?(.+)$', '{0} — არსებობს'),
    (r'^(.+?) presence$', '{0} — არსებობს'),
    (r'^too many (.+)$', '{0} — ძალიან ბევრია'),
    (r'^too much (.+)$', '{0} — ძალიან ბევრია'),
    (r'^unable to (.+)$', 'ვერ სრულდება: {0}'),
    (r'^reserved(?: .*)?$', 'დარეზერვებულია'),
    (r'^time since (.+)$', 'დრო მოვლენიდან: {0}'),
    (r'^distance since (.+)$', 'მანძილი მოვლენიდან: {0}'),
]
PATTERNS = [(re.compile(a, re.I), b) for a, b in PATTERNS]


def suffix_status(tok):
    """ყველაზე გრძელი სტატუსური დაბოლოება"""
    low = [t.lower() for t in tok]
    for n in range(min(PHMAX, len(tok)), 0, -1):
        key = ' '.join(low[-n:])
        if key in PH_T:
            return n, PH_T[key]
    return 0, ''


BANKSENS = re.compile(r'[\s,(\-]*\b(?:(bank)\s*(\d))?[\s,]*(?:\b(sensor)\s*(\d))?[)\s]*$', re.I)
MID_BS = re.compile(r'\s*\(?\bbank\s*(\d)\s*[,/-]?\s*sensor\s*(\d|[A-D])\b\)?', re.I)
MID_B = re.compile(r'\s*\(?\bbank\s*(\d)\b\)?', re.I)


def seg(s, unknown, attr=False):
    s = s.strip(' .;:-*')
    if not s:
        return ''
    low = s.lower()
    if low in PLAIN and not attr:
        return PLAIN[low]
    # ბანკი N სენსორი M → ბოლოში
    tail = ''
    m = MID_BS.search(s)
    if m:
        tail = 'ბანკი %s, სენსორი %s' % (m.group(1), m.group(2))
        s = (s[:m.start()] + ' ' + s[m.end():]).strip()
    else:
        m = MID_B.search(s)
        if m and 'banks' not in low:
            tail = 'ბანკი ' + m.group(1)
            s = (s[:m.start()] + ' ' + s[m.end():]).strip()
    if tail:
        body = seg(s, unknown, attr) if s.strip(' .;:-*') else ''
        return body + ' (' + tail + ')' if body else tail
    for rx, tpl in PATTERNS:
        m = rx.match(s)
        if m:
            return tpl.format(*[seg(g, unknown) for g in m.groups()])
    tok = tokenize(s)
    if not tok:
        return s
    n, ka = suffix_status(tok)
    if n and n < len(tok):
        head = clause(tok[:-n], unknown)
        if ka.startswith('— '):
            return head + ' ' + ka if ' — ' not in head else head + ', ' + ka[2:]
        # „წრედი — …“: თავი ნათესაობითში
        u2 = []
        h = clause(tok[:-n], u2, 'gen') if not any(t.lower() in PREP for t in tok[:-n]) else head
        return h + ' ' + ka
    if n and n == len(tok):
        ka = ka[2:] if ka.startswith('— ') else ka
        return ka
    return clause(tok, unknown, attr=attr)


PAREN = re.compile(r'\(([^()]*)\)|\[([^\[\]]*)\]')


def translate(s):
    """→ (ქართული, უცნობები)"""
    if not s:
        return '', []
    s = html.unescape(html.unescape(str(s))).replace('"', ' ').replace('_', ' ')
    s = re.sub(r'\bn[o°]\.?\s*(?=\d)', '№', s, flags=re.I)
    s = re.sub(r'\s+', ' ', s).strip()
    low = s.lower().strip(' .')
    if low in PLAIN:
        return PLAIN[low], []
    if re.fullmatch(r'[A-Za-z]|[A-Z0-9][A-Z0-9./ &+-]{0,3}', s):
        return s, []
    s = re.sub(r'(?i)\bnumber of\b', 'count of', s)
    s = re.sub(r'(?i)\bcount of of\b', 'count of', s)
    m = re.match(r'(?i)^(.+?)[ ,]+(?:cyl|cylinder)\.? ?(\d{1,2})$', s)
    if m and not re.search(r'(?i)cylinder|misfire', m.group(1)):
        s = 'cylinder %s %s' % (m.group(2), m.group(1))
    unknown = []
    # ფრჩხილები
    parens = []

    def rep(m):
        parens.append(m.group(1) if m.group(1) is not None else m.group(2))
        return ' \x00%d\x00 ' % (len(parens) - 1)
    m = re.match(r'^(.+?)\s+-\s+(.+?) correlation( .*)?$', s, re.I) or re.match(r'^(.+?)/(.+?) correlation( .*)?$', s, re.I)
    if m and ' - ' not in m.group(2):
        a, u1 = translate(m.group(1))
        b, u2 = translate(m.group(2))
        t = a + ' და ' + b + ' — ჩვენებები ერთმანეთს არ ემთხვევა'
        if m.group(3) and m.group(3).strip():
            c, u3 = translate(m.group(3).strip(' ()'))
            t += ' (' + c + ')'
            u1 += u3
        return t, u1 + u2
    body = PAREN.sub(rep, s)
    # დელიმიტერები
    chunks = re.split(r'(\s+-\s+|\s*:\s+|\s*;\s*|,\s+|\s+=\s+|\. +)', body)
    out = []
    n_head = bool(chunks and len(chunks[0].split()) > 1)
    for i, ch in enumerate(chunks):
        if i % 2:
            d = ch.strip()
            out.append({'-': ' — ', ':': ': ', ';': '; ', ',': ', ', '=': ' = ', '.': '. '}.get(d, ' '))
            continue
        ps = re.split(r'\s*\x00(\d+)\x00\s*', ch)
        buf = ''
        # ტექსტი ფრჩხილის გარშემო ერთიანად ითარგმნება, ფრჩხილები ბოლოში გადადის
        txt = ' '.join(p for j, p in enumerate(ps) if j % 2 == 0 and p.strip())
        after_comma = i >= 2 and chunks[i - 1].strip() == ',' and n_head
        buf = seg(txt, unknown, attr=after_comma) if txt.strip() else ''
        for j, p in enumerate(ps):
            if j % 2:
                inner = parens[int(p)].strip()
                if not inner:
                    continue
                if re.fullmatch(r'[A-Z0-9_./+\-& ]{1,18}', inner) and not MID_B.search(inner):
                    t = inner
                else:
                    t, u = translate(inner)
                    unknown += u
                buf = (buf + ' (' + t + ')').strip()
        out.append(buf)
    r = ''.join(out)
    r = re.sub(r'\s+', ' ', r)
    r = re.sub(r'\(\s*\)', '', r)
    r = re.sub(r'\s+([,;.)])', r'\1', r)
    r = re.sub(r'(— )+', '— ', r)
    r = re.sub(r'\)\s*\((ბანკი)', r') (\1', r)
    r = r.strip(' —,;:')
    # ქართულს მთავრული არ სჭირდება; ლათინური ასო დიდდება
    return (r[:1].upper() if r[:1].isascii() else r[:1]) + r[1:], unknown


if __name__ == '__main__':
    import collections
    import json
    import random
    import sys
    d = json.load(open(sys.argv[1]))
    only = sys.argv[2].split(',') if len(sys.argv) > 2 and sys.argv[2] else list(d)
    nshow = int(sys.argv[3]) if len(sys.argv) > 3 else 6
    seed = int(sys.argv[4]) if len(sys.argv) > 4 else 1
    unk = collections.Counter()
    random.seed(seed)
    for k in only:
        full = 0
        ok = []
        for s in d[k]:
            t, u = translate(s.replace('_', ' ') if k == 'ox_comp' else s)
            if not u:
                full += 1
                ok.append((s, t))
            unk.update(x.lower() for x in u)
        print('%s: %d/%d = %.1f%%' % (k, full, len(d[k]), 100 * full / max(1, len(d[k]))))
        for s, t in random.sample(ok, min(nshow, len(ok))):
            print('   ', s, '\n      →', t)
    print(len(unk), sum(unk.values()))
    print(' '.join('%s:%d' % x for x in unk.most_common(int(sys.argv[5]) if len(sys.argv) > 5 else 300)))

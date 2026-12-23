#!/usr/bin/env python3
"""რეალური ავტომობილების ღია ჩანაწერები → ერთიანი JSONL (პარამეტრის სტანდარტული სახელებით).
real_drives.py <საქაღალდე ჩანაწერებით> <გამოსავალი.jsonl>
წყაროები: cephasax/OBDdatasets, eron93br/carOBD, lyna-ismil/obd-II-collect-dataset. ჩანაწერები აპში და ZIP-ში არ შედის."""
import csv, glob, json, os, re, sys

R, OUT = sys.argv[1], open(sys.argv[2], "w", encoding="utf-8")
WINDOW = 40


def num(x):
    x = (x or "").strip().replace("%", "")
    m = re.match(r"^-?\d+(?:[.,]\d+)?", x)
    return float(m.group(0).replace(",", ".")) if m else None


def emit(source, car, rows, codes, diesel, name, year, garbled=False):
    """ზედიზედ სტრიქონების ფანჯრები: აპის მოკლე ჩანაწერის მსგავსი"""
    for i in range(0, len(rows), WINDOW):
        w = rows[i:i + WINDOW]
        if sum(1 for r in w if "RPM" in r) < 8:
            continue
        c = sorted({x for r in codes[i:i + WINDOW] for x in r})
        OUT.write(json.dumps({"source": source, "car": car, "make": name[0], "model": name[1], "year": year, "diesel": diesel, "codes": [] if garbled else c, "garbled": garbled, "rows": w, "at": i}, ensure_ascii=False) + "\n")


def clean(v):
    """მხოლოდ ცარიელი უჯრები იხსნება; უცნაური მნიშვნელობა რჩება — მასთან გამკლავება ძრავის საქმეა"""
    return {k: x for k, x in v.items() if x is not None}


CEPH = {"BAROMETRIC_PRESSURE": "BARO", "ENGINE_COOLANT_TEMP": "ECT", "FUEL_LEVEL": "FLI", "ENGINE_LOAD": "LOAD_PCT", "AMBIENT_AIR_TEMP": "AAT", "ENGINE_RPM": "RPM", "INTAKE_MANIFOLD_PRESSURE": "MAP",
        "MAF": "MAF", "AIR_INTAKE_TEMP": "IAT", "SPEED": "VSS", "SHORT TERM FUEL TRIM BANK 1": "SHRTFT1", "TERM FUEL TRIM BANK 1": "LONGFT1", "LONG TERM FUEL TRIM BANK 2": "LONGFT2", "SHORT TERM FUEL TRIM BANK 2": "SHRTFT2", "THROTTLE_POS": "TP"}


def cephasax():
    for f in glob.glob(R + "/cephasax_OBDdatasets/masterDegreeResearch/*.csv"):
        cars = {}
        with open(f, encoding="utf-8", errors="replace") as h:
            for r in csv.DictReader(h, delimiter=";"):
                v = {}
                for k, x in r.items():
                    t = CEPH.get((k or "").upper().split("(")[0].strip())
                    if t:
                        v[t] = num(x)
                rt = re.match(r"(\d+):(\d+):(\d+)", r.get("ENGINE_RUNTIME") or "")
                if rt:
                    v["RUNTM"] = int(rt[1]) * 3600 + int(rt[2]) * 60 + int(rt[3])
                c = [x for x in re.findall(r"[PCBU][0-3][0-9A-F]{3}", r.get("TROUBLE_CODES") or "")]
                cars.setdefault((r["VEHICLE_ID"], r.get("MARK") or "", r.get("MODEL") or "", r.get("CAR_YEAR") or ""), []).append((clean(v), c))
        for (i, m, n, y), l in cars.items():
            # ჩამწერმა პროგრამამ ზოგ მანქანაზე კოდად პასუხის სათაური წაიკითხა: C0300 = „43 00“ (შეცდომა არ არის), P007E/P18xx = „7E8“, „18DA“.
            # ასეთ მანქანაზე კოდების სია არ ვიცით: არც ხარვეზიანად ითვლება და არც გამართულად.
            garbled = any(re.match(r"C0300|P007[EF]|P18[DEF]0", c) for _, b in l for c in b)
            emit("cephasax/" + os.path.basename(f)[:-4], f"{m} {n} {i}".strip(), [a for a, _ in l], [b for _, b in l], False, (m.title(), n.title()), int(y) if y.isdigit() else None, garbled)


CAROBD = {"ENGINE_RUN_TINE": "RUNTM", "ENGINE_RPM": "RPM", "VEHICLE_SPEED": "VSS", "THROTTLE": "TP", "ENGINE_LOAD": "LOAD_PCT", "COOLANT_TEMPERATURE": "ECT", "LONG_TERM_FUEL_TRIM_BANK_1": "LONGFT1", "SHORT_TERM_FUEL_TRIM_BANK_1": "SHRTFT1",
          "INTAKE_MANIFOLD_PRESSURE": "MAP", "FUEL_TANK": "FLI", "ABSOLUTE_BAROMETRIC_PRESSURE": "BARO", "INTAKE_AIR_TEMP": "IAT", "CONTROL_MODULE_VOLTAGE": "VPWR", "COMMANDED_EVAPORATIVE_PURGE": "EVAP_PCT", "CATALYST_TEMPERATURE_BANK1_SENSOR1": "CATEMP11"}


def carobd():
    for f in sorted(glob.glob(R + "/eron93br_carOBD/obdiidata/*.csv")):
        rows = []
        with open(f, encoding="utf-8", errors="replace") as h:
            rd = csv.reader(h)
            head = [CAROBD.get(x.split("(")[0].strip()) for x in next(rd)]
            for n, r in enumerate(rd):
                if n % 5 == 0:      # ჩანაწერი წამში ერთხელაა; აპი წრეებს შორის 0.25–2 წამს იცდის
                    rows.append(clean({k: num(x) for k, x in zip(head, r) if k}))
        emit("carOBD", "Toyota Etios", rows, [[] for _ in rows], False, ("Toyota", "Etios"), 2014)


LYNA = {"ENGINE_LOAD": "LOAD_PCT", "COOLANT_TEMP": "ECT", "RPM": "RPM", "SPEED": "VSS", "INTAKE_TEMP": "IAT", "MAF": "MAF", "THROTTLE_POS": "TP", "INTAKE_PRESSURE": "MAP", "RUN_TIME": "RUNTM", "STFT_B1": "SHRTFT1", "LTFT_B1": "LONGFT1", "FUEL_LEVEL": "FLI",
        "BARO_PRESSURE": "BARO", "FUEL_RAIL_PRESS_D": "FRP", "FUEL_RAIL_PRESS_ABS": "FRP_ABS", "O2_B1S1_V": "O2S11", "O2_B1S2_V": "O2S12", "AMBIENT_TEMP": "AAT", "OIL_TEMP": "EOT", "CTRL_MOD_VOLTAGE": "VPWR", "COMMANDED_EGR": "EGR_PCT", "EGR_ERROR": "EGR_ERR"}


def lyna():
    for f in sorted(glob.glob(R + "/lyna-ismil_obd-II-collect-dataset/trip_logs/**/*.csv", recursive=True)):
        rows, codes = [], []
        with open(f, encoding="utf-8", errors="replace") as h:
            for r in csv.DictReader(h):
                rows.append(clean({t: num(r.get(k)) for k, t in LYNA.items()}))
                codes.append([x for k, x in r.items() if k and x and "DTC" in k.upper() for x in re.findall(r"\b[PCBU][0-3][0-9A-F]{3}\b", str(x))])
        p = "peugeot" in f
        emit("lyna-ismil", os.path.relpath(f, R).split("trip_logs/")[1], rows, codes, p, ("Peugeot", "Partner") if p else ("Volkswagen", "Polo") if "polo" in f else ("", ""), None)


cephasax(); carobd(); lyna()
OUT.close()

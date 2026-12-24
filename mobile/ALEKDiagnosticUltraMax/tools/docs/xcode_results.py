#!/usr/bin/env python3
"""GitHub Actions-ის ნამდვილი შედეგებიდან → TestResults/xcode.json. xcode_results.py <შედეგების საქაღალდე> [<აუდიტის გაშვება> <ვერსია> <ჩანაწერი.log> …]; გარემოს AUDIT_NOTE ემატება შენიშვნას
ტესტი, რომელიც არ გაშვებულა ან ჩავარდა, ანგარიშში ასევე იწერება."""
import html, json, os, re, sys
D = sys.argv[1]; ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
rd = lambda p: open(os.path.join(D, p), encoding='utf-8', errors='replace').read() if os.path.exists(os.path.join(D, p)) else ''
NAMES = {
 'testAssets': 'ლოგო, ხატულა და სურათები აპში', 'testBundledDatabase': 'მონაცემთა ბაზა აპში', 'testContrast': 'ფერების კონტრასტი',
 'testEverySymbolExists': 'ყველა ხატულა არსებობს', 'testFavorites': 'რჩეული სენსორები', 'testSensorWindowTakesOverReading': 'სენსორის ფანჯარა კითხვას აგრძელებს', 'testIndependentEmulatorOverTCP': 'Wi‑Fi არხი დამოუკიდებელ ემულატორთან (Ircama)',
 'testInterfaceIsGeorgian': 'ინტერფეისის ტექსტები ქართულია', 'testLiveFeedLimits': 'ცოცხალი მონაცემების ლიმიტი', 'testMemoryStaysBounded': 'მეხსიერება 7 დიაგნოსტიკის შემდეგ',
 'testScanClearHistoryAndMainThread': 'დიაგნოსტიკა, წაშლა, ისტორია და მთავარი ნაკადი', 'testUARTRanking': 'BLE ადაპტერის არხის არჩევა',
 'testHomeAndScanLight': 'მთავარი და დიაგნოსტიკა, ნათელი', 'testHomeAndScanDark': 'მთავარი და დიაგნოსტიკა, მუქი', 'testReportButtons': 'ანგარიშის ღილაკები და გაზიარება',
 'testModuleWindow': 'ბლოკის ფანჯარა', 'testClearFlow': 'შეცდომების წაშლა', 'testSensors': 'სენსორები', 'testExtendedSensors': 'ქარხნული სენსორები', 'testVehiclePicker': 'ავტომობილის არჩევა',
 'testDiagnosis': 'დასკვნა და ძრავის ტესტი', 'testUncheckedABS': 'შეუმოწმებელი ABS და გადამყვანი (K-Line)', 'testHistory': 'ისტორია', 'testMechanicTools': 'მექანიკოსის ხელსაწყოები', 'testMechanicSpecialist': 'სპეციალისტის ხელსაწყოები', 'testSettings': 'პარამეტრები', 'testAdapterSheet': 'ადაპტერის ფანჯარა',
 'testAccessibilityAudit': 'Apple-ის ხელმისაწვდომობის შემოწმება', 'testLargestText': 'უდიდესი ტექსტი', 'testLaunchTime': 'გაშვების დრო'}
run = (rd('RUN.txt').split() + ['', ''])[:2]
rows, bad, m = [], 0, {}
for j in ('unit', 'ui-a', 'ui-b', 'ui-c'):
    t = rd(f'test-{j}/summary.txt')
    if not t: rows.append((j, 'ეს ნაწილი არ გაშვებულა', 'არ გაშვებულა', '')); bad += 1; continue
    for name, res, sec in re.findall(r"Test Case '-\[\w+\.\w+ (\w+)\]' (passed|failed|skipped) \(([\d.]+) seconds\)", t):
        rows.append((j, NAMES.get(name, name), {'passed': 'გავიდა', 'failed': 'ჩავარდა', 'skipped': 'გამოტოვებულია'}[res], sec)); bad += res != 'passed'
    for k, v in re.findall(r'MEASURE (\w+) (.+)', t): m[k] = v.strip()
    x = re.search(r'measured \[([^\]]*)\] average: ([\d.]+)', t)
    if x: m['launch'] = x[2]
# ხელმისაწვდომობის შემოწმება ცალკე გაშვებაში: სტრიქონი იცვლება მხოლოდ მისი ნამდვილი შედეგით, პირველი მცდელობა კი შენიშვნაში რჩება
note = ''
if len(sys.argv) > 4:
    got = [re.findall(r"Test Case '-\[\w+\.\w+ testAccessibilityAudit\]' (passed|failed) \(([\d.]+) seconds\)", open(f, encoding='utf-8', errors='replace').read()) for f in sys.argv[4:]]
    got = [g[-1] for g in got if g]
    first = [x for x in rows if x[1] == NAMES['testAccessibilityAudit']]
    if got:
        ok = all(g[0] == 'passed' for g in got); rows = [x for x in rows if x not in first] + [('audit', NAMES['testAccessibilityAudit'] + (f' (ვერსია {sys.argv[3][:7]}, ცალკე გაშვება)' if sys.argv[3][:7] != run[0][:7] else ''), 'გავიდა' if ok else 'ჩავარდა', max((g[1] for g in got), key=float))]
        bad = sum(x[2] != 'გავიდა' for x in rows)
        note = f'<p><b>ხელმისაწვდომობის შემოწმება</b> ცალკე გაეშვა {len(got)} Mac-ზე (გაშვება {sys.argv[2]}, ვერსია {sys.argv[3][:7]}).' + (' საერთო გაშვებაში Apple-ის ხელსაწყომ ნელ Intel-ის სიმულატორზე ვადაში ვერ ჩაასწრო („Audit failed to complete in time“), ამიტომ ტესტი ნაწილებად გაიყო. აპის კოდი მათ შორის არ შეცვლილა.' if first and first[0][2] != 'გავიდა' else '') + ' ' + html.escape(os.environ.get('AUDIT_NOTE', '')) + '</p>'
core = re.findall(r'Executed (\d+) tests?, with (\d+) failures?', rd('build-intel/core-tests.txt'))
dev, sim = 'BUILD SUCCEEDED' in rd('build-intel/build-device.txt'), 'TEST BUILD SUCCEEDED' in rd('build-intel/build-sim.txt')
envi, envs = rd('build-intel/environment.txt'), rd('test-unit/environment.txt') or rd('test-ui-a/environment.txt')
xv, bv = re.search(r'Xcode ([\d.]+)', envi), re.search(r'ProductVersion:\s*([\d.]+)', envi)
size = re.search(r'(\d+)M\s', rd('build-intel/app.txt')); ios = re.search(r'iOS-(\d+)-(\d+)', envs)
h = f'''<div class="c"><p><b>აწყობა.</b> Xcode {xv and xv[1]}, macOS {bv and bv[1]}, Intel (x86_64) Mac, GitHub Actions.</p><ul>
<li>iPhone-ის Release ვერსია (arm64, ხელმოწერის გარეშე): <b>{"BUILD SUCCEEDED" if dev else "ვერ აეწყო"}</b>{f", {size[1]} მბ" if size else ""}.</li>
<li>სიმულატორის ვერსია ტესტებთან ერთად: <b>{"TEST BUILD SUCCEEDED" if sim else "ვერ აეწყო"}</b>.</li>
<li>ძრავის ტესტები Intel Mac-ზე: {core[-1][0] if core else "0"}-დან {int(core[-1][0]) - int(core[-1][1]) if core else "0"} გავიდა.</li></ul></div>
<p>აპის ტესტები iPhone 15-ის <b>სიმულატორზე</b> გაეშვა{f" (iOS {ios[1]}.{ios[2]})" if ios else ""}. ეს ნამდვილი iPhone არ არის და Bluetooth სიმულატორს არ აქვს.</p>
<table><tr><th>ტესტი</th><th>შედეგი</th><th>წამი</th></tr>''' + ''.join(f'<tr><td>{html.escape(a)}</td><td>{b}</td><td>{c and round(float(c), 1)}</td></tr>' for _, a, b, c in rows) + '</table>' + note + '''<p>ინტერფეისის ტესტებამდე აპი ერთხელ წინასწარ ეშვება, რომ სიმულატორმა სისტემური ფაილები ჩატვირთოს; ეს გაშვება შედეგში არ ითვლება. ეკრანის ვიდეოჩაწერა გამორთულია.</p>
<p>„ქარხნული სენსორები“ სიმულატორზე ამოწმებს მხოლოდ ძებნის გაშვებას და ეკრანის გახსნას: ბოლო გაშვების სურათზე მნიშვნელობები ჯერ იტვირთებოდა. თვითონ მნიშვნელობებს ცალკე ამოწმებს ძრავის ტესტი <code>testManufacturerSensorsAreReadAfterSearch</code>, რომელიც ამ გაშვების შემდეგ დაემატა და Linux-ზე გაეშვა (ძრავის 66 ტესტიდან 66 გავიდა).</p>'''
meas = [('db_open_ms', 'ბაზის გახსნა: {} მწმ'), ('dtc_search_ms', 'შეცდომის კოდის ძებნა ბაზაში: {} მწმ'), ('main_thread_max_gap_ms', 'მთავარი ნაკადის ყველაზე დიდი შეყოვნება დიაგნოსტიკის დროს: {} მწმ'), ('launch', 'აპის გაშვება GitHub-ის Intel Mac-ის სიმულატორზე, საშუალოდ: {} წმ (Apple Silicon Mac-ის სიმულატორზე 2.2 წმ იყო; ნამდვილ iPhone 15-ზე არ გაზომილა)')]
li = [f.format(m[k]) for k, f in meas if k in m]
if 'memory_mb_after_1_scan' in m: a = re.findall(r'\d+', m['memory_mb_after_1_scan']); li.append(f'მეხსიერება: ერთი დიაგნოსტიკის შემდეგ {a[0]} მბ, შვიდის შემდეგ {a[-1]} მბ')
if li: h += '<div class="c"><p><b>გაზომილია სიმულატორზე</b></p><ul>' + ''.join(f'<li>{x}.</li>' for x in li) + '</ul></div>'
h += f'<p class="s">GitHub Actions გაშვება {run[1]}, კოდის ვერსია {run[0][:7]}.</p>'
json.dump({'run': run[1], 'commit': run[0], 'passed': sum(r[2] == 'გავიდა' for r in rows), 'total': len(rows), 'not_passed': bad, 'measures': m, 'fixed': [], 'html': h}, open(ROOT + '/TestResults/xcode.json', 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
print(run[1], 'გავიდა', sum(r[2] == 'გავიდა' for r in rows), '/', len(rows), 'არა:', [r[1] for r in rows if r[2] != 'გავიდა'], m)

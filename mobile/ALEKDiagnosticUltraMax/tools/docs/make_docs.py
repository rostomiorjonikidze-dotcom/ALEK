#!/usr/bin/env python3
"""Docs/*.html და Catalog/*.csv — ყველა რიცხვი იკითხება TestResults-იდან და ბაზიდან, ხელით არაფერი იწერება.
გამოყენება: make_docs.py <კატალოგის საქაღალდე: alek-lab catalog-ის შედეგი>"""
import sys, os, json, gzip, html, collections, shutil, sqlite3
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..')); CAT = sys.argv[1]
T = lambda f: json.load(open(f'{ROOT}/TestResults/{f}.json', encoding='utf-8'))
sc, rec, cross, lab, cx = T('scenarios_summary'), T('recordings'), T('crosscheck'), T('canlab'), T('crosscheck_extra')
xc = T('xcode') if os.path.exists(f'{ROOT}/TestResults/xcode.json') else None
db = lambda f: sqlite3.connect(f'file:{ROOT}/App/Resources/Database/{f}.sqlite?mode=ro&immutable=1', uri=True)
meta = lambda f: dict(db(f).execute('select * from meta'))
mc, ms, mv, mo, mg = meta('AlekCore'), meta('AlekSignals'), meta('AlekVehicles'), meta('AlekOpen'), meta('AlekGPL')
nkod = int(mc['dtc_mfr']) + int(mc['psa_dtc']) + int(mo['dtc']) + int(mg['dtc']); nsig = int(ms['sig']) + int(mc['psa_sig']) + int(mo['sig']) + int(mg['sig'])
noka = 100 - 100 * int(mc['psa_txt_ka']) / int(mc['psa_txt'])
models = json.load(open(CAT + '/models.json', encoding='utf-8'))
os.makedirs(ROOT + '/Docs', exist_ok=True); os.makedirs(ROOT + '/Catalog', exist_ok=True)
for f in ('catalog_models.csv', 'catalog_ecus.csv'): shutil.copy(f'{CAT}/{f}', f'{ROOT}/Catalog/{f}')
e = html.escape
n = lambda x: f'{x:,}'.replace(',', ' ')
CSS = '''body{font:17px/1.55 -apple-system,"Helvetica Neue","Noto Sans Georgian",sans-serif;color:#14181d;background:#f2f4f7;margin:0}main{max-width:860px;margin:0 auto;padding:36px 20px 80px}h1{font-size:30px;margin:0 0 6px}h2{font-size:22px;margin:38px 0 10px}
p{margin:10px 0}.c{background:#fff;border-radius:18px;padding:18px 22px;margin:14px 0}table{width:100%;border-collapse:collapse;background:#fff;border-radius:14px;overflow:hidden}th,td{text-align:left;padding:10px 14px;border-bottom:1px solid #e6eaef;vertical-align:top}th{background:#e8edf3;font-weight:600}td.n,th.n{text-align:right;white-space:nowrap}
code{font:15px ui-monospace,Menlo,monospace;background:#e8edf3;padding:2px 6px;border-radius:6px}li{margin:8px 0}.w{border-left:5px solid #c98700}.s{color:#5b6672}input{font:inherit;width:100%;box-sizing:border-box;padding:12px 16px;border-radius:14px;border:1px solid #cfd6de;background:#fff}.t{overflow-x:auto}
@media(prefers-color-scheme:dark){body{color:#eef1f4;background:#0e1114}.c,table,input{background:#1a1f24;color:inherit}th,code{background:#262c33}th,td{border-color:#2b323a}.s{color:#9aa6b2}input{border-color:#38414b}a{color:#4db2ff}}'''
def page(f, title, body): open(f'{ROOT}/Docs/{f}', 'w', encoding='utf-8').write(f'<!doctype html><html lang="ka"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>{e(title)}</title><style>{CSS}</style><main><h1>{e(title)}</h1>{body}</main></html>')
def table(head, rows, num=()):
    c = lambda i: ' class="n"' if i in num else ''
    return '<div class="t"><table><tr>' + ''.join(f'<th{c(i)}>{h}</th>' for i, h in enumerate(head)) + '</tr>' + ''.join('<tr>' + ''.join(f'<td{c(i)}>{v}</td>' for i, v in enumerate(r)) + '</tr>' for r in rows) + '</table></div>'
ol = lambda l: '<ol>' + ''.join(f'<li>{x}</li>' for x in l) + '</ol>'
ul = lambda l: '<ul>' + ''.join(f'<li>{x}</li>' for x in l) + '</ul>'

# 1. ინსტალაცია
page('1_INSTALL.html', 'ინსტალაცია iPhone 15-ზე', '''
<p class="s">საჭიროა: Intel Mac, Xcode 16.4, iPhone 15 (iOS 17 ან უფრო ახალი), კაბელი და ჩვეულებრივი Apple ID. ფასიანი ანგარიში არ არის საჭირო.</p>
<h2>1. პროექტის გახსნა</h2>''' + ol(['გახსენი ZIP ორჯერ დაჭერით და საქაღალდე გადაიტანე, მაგალითად, Documents-ში.', 'გახსენი <code>ALEKDiagnostic.xcodeproj</code>.', 'დაელოდე, სანამ ზედა ზოლში ინდექსირება დასრულდება. ინტერნეტიდან არაფერი იტვირთება.']) + '''
<h2>2. ხელმოწერა</h2>''' + ol(['Xcode → Settings → Accounts → + → Apple ID.', 'მარცხნივ აირჩიე ლურჯი <b>ALEKDiagnostic</b>, შემდეგ TARGETS → ALEKDiagnostic → Signing &amp; Capabilities.', 'Team: აირჩიე შენი სახელი (Personal Team).', 'თუ Xcode წერს, რომ Bundle Identifier დაკავებულია, ბოლოს რამე მიუწერე, მაგალითად <code>best.alek.diagnosticmobile.my</code>.']) + '''
<h2>3. ტელეფონი</h2>''' + ol(['შეაერთე iPhone კაბელით და დააჭირე „ენდობი ამ კომპიუტერს“ (Trust).', 'iPhone: Settings → Privacy &amp; Security → Developer Mode → ჩართე და გადატვირთე ტელეფონი.', 'Xcode-ის ზედა ზოლში აირჩიე შენი iPhone და დააჭირე ▶︎ (⌘R).', 'პირველ გაშვებაზე iPhone აპს დაბლოკავს: Settings → General → VPN &amp; Device Management → შენი Apple ID → Trust. შემდეგ ხელახლა ⌘R.']) + '''
<div class="c w"><b>უფასო Apple ID-ით აპი 7 დღე მუშაობს.</b> შემდეგ ტელეფონი ისევ შეაერთე და დააჭირე ⌘R. ავტომობილები და ისტორია რჩება. ეს Apple-ის წესია; წლიანი ვადა მხოლოდ ფასიან ანგარიშს აქვს.</div>
<p>წინა ვერსიის (V8) თავზე დაყენებისას, თუ Bundle Identifier იგივეა, ავტომობილები და ისტორია თავად გადმოვა.</p>
<h2>4. ავტომობილთან დაკავშირება</h2>''' + ol(['ადაპტერი ჩასვი OBD კონექტორში და ჩართე ანთება.', 'აპში: მთავარი → ადაპტერი → აირჩიე შენი ადაპტერი. iPhone-ის Bluetooth პარამეტრებში დაწყვილება არ არის საჭირო.', 'აირჩიე ავტომობილი და დააჭირე „სრული დიაგნოსტიკა“.']) + '''
<div class="c w"><b>ადაპტერი უნდა იყოს Bluetooth LE (4.0 ან ახალი) ან Wi‑Fi.</b> იაფ „Bluetooth 2.0 / Android“ ადაპტერს iPhone საერთოდ ვერ ხედავს და ამას ვერც ერთი აპი ვერ შეცვლის.</div>
<h2>ავტომობილის გარეშე</h2><p>მთავარი → ადაპტერი → დემო რეჟიმი. ეს სიმულაციაა და ყველა ეკრანზე ყვითლად წერია.</p>
<h2>თუ არ გამოდის</h2>''' + table(['შეტყობინება', 'რა ვქნა'], [['Signing requires a development team', 'აირჩიე Team (ნაბიჯი 2).'], ['Developer Mode disabled', 'ჩართე Developer Mode (ნაბიჯი 3).'], ['Untrusted Developer', 'დაადასტურე VPN &amp; Device Management-ში.'], ['iPhone is not available / iOS version not supported', 'iPhone-ის iOS უფრო ახალია, ვიდრე Xcode 16.4 იცნობს. გადატვირთე ორივე; თუ არ უშველა, საჭიროა უფრო ახალი Xcode.'], ['ადაპტერი სიაში არ ჩანს', 'შეამოწმე, რომ ის BLE ან Wi‑Fi ტიპისაა, და დახურე სხვა OBD აპები.']]))

# 2. ტესტები
FIXED = [
 '<b>წინა ვერსიიდან (V8):</b> CAN მანქანებზე კოდების რაოდენობის ბაიტი თვითონ კოდის ნაწილად იკითხებოდა და შეცდომის კოდი არასწორი გამოდიოდა.',
 'V8: დიზელის გამონაბოლქვის მზადყოფნის შემოწმებები არასწორი თანმიმდევრობით იყო ამოშიფრული.',
 'V8: რამდენიმე ბლოკის ერთდროული მრავალკადრიანი პასუხი ერთმანეთში ირეოდა.', 'V8: Mode 06-ის (ბორტის ტესტები) ჩანაწერი 9-ის ნაცვლად 8 ბაიტად იკითხებოდა.',
 'V8: არ იყო პროტოკოლის სათადარიგო მოძებნა და კავშირის ავტომატური აღდგენა.',
 'ახალი ძრავა: აღდგენის შემდეგ „NO DATA“ კავშირის დაკარგვად ითვლებოდა; ძველი კავშირის დაგვიანებული დახურვა ახალს წყვეტდა.',
 'ახალი ძრავა: ერთი დაზიანებული სიმბოლო არარსებულ კოდს აჩენდა. ახლა სია მხოლოდ ორი ერთნაირი წაკითხვის შემდეგ მიიღება.',
 'ინტერფეისი: მოდელის წელი მხოლოდ ღია წყაროს მიახლოებით დიაპაზონში აირჩეოდა (მაგ. Alfa Romeo 4C მხოლოდ 2010–2013). ახლა ყველა წელი ასარჩევია.',
 'ინტერფეისი: უკან დაბრუნების ღილაკზე ინგლისური „Back“ ჩნდებოდა; სენსორის გრძელი სახელი იჭრებოდა; მეოთხე ფილტრი ეკრანს სცდებოდა.',
 'ინტერფეისი: პატარა ავტომობილის სურათზე ბლოკების ნიშნულები კუზოვს სცდებოდა; ზოგ DS, Opel, Peugeot და Citroën მოდელს სხვა კუზოვი ჰქონდა.',
 'ახალი ძრავა: თუ ბლოკი პირად მისამართზე დუმს და მხოლოდ საერთო OBD მოთხოვნას პასუხობს, მისი სენსორები არ იკითხებოდა. ფილტრის გარეშე მომუშავე კლონზე არასტანდარტული მისამართის ბლოკი და მისი შეცდომები ანგარიშში საერთოდ არ ხვდებოდა. ახლა აპი საერთო მოთხოვნაზე გადადის.',
 'ინტერფეისი: დემო რეჟიმში წარწერა „სიმულაცია“ მექანიკოსის რამდენიმე ფანჯარაში არ ჩანდა.',
 '<b>9.2, ნამდვილ Alfa Romeo GT-ზე ნაპოვნი:</b> აპმა ძრავის P0340 წაიკითხა, ანთებული ABS-ის ნათურის მიუხედავად კი ABS არც ეძება და არც თქვა, რომ არ შემოწმებულა; საერთო შედეგი მწვანე იყო. K-Line მანქანებში აპი ახლა ბლოკებს საკუთარი მისამართით ეძებს (ABS, ბალიშები, საჭე, კოლოფი, კუზოვი, პანელი, კლიმატი). ვერ წაკითხული ABS და ბალიშები ნაცრისფრად და მიზეზით ჩანს და საერთო შედეგი მწვანე აღარ არის.',
 '9.2: K-Line მანქანაზე „ბლოკების ძებნა“ CAN მისამართებს ამოწმებდა და ვერაფერს იპოვიდა. ახლა K-Line-ის მისამართებს ამოწმებს.',
 '9.2: K-Line ძრავიდან მხოლოდ OBD კოდები იკითხებოდა. ახლა ქარხნული სიაც ემატება, თუ ბლოკი მას იძლევა.',
 '9.1: OBDb smart ED-ის უჯრედის ტევადობას 10-ჯერ ამცირებდა (5 Ah 52 Ah-ის ნაცვლად). ორი სხვა პროექტის ფორმულით გასწორდა.',
 '9.1: WiCAN-ის პროფილებიდან ამოღებულია სიგნალები, რომლებიც სხვა დამოუკიდებელ წყაროს ეწინააღმდეგება ან რომელთა ბაიტის ადგილი ორაზროვანია.',
 '9.1: ბლოკის გვერდიდან გახსნილ სენსორში მონაცემი ჩერდებოდა და უკან დაბრუნებისას სია თავიდან იძებნებოდა; დიდი ბლოკის მხოლოდ პირველი 60 ბრძანება ჩანდა.',
 '9.1: ნელ მოწყობილობაზე ბლოკის გვერდიდან გახსნილ სენსორში მონაცემი მაინც ჩერდებოდა, რადგან ახალი გვერდი ამოწმებდა, კითხულობს თუ არა ვინმე, მანამდე, სანამ ძველი კითხვას შეწყვეტდა. დაიჭირა iPhone 15-ის სიმულატორის ტესტმა; გასწორდა და ცალკე ტესტი დაემატა.',
 '9.1: სენსორის გრაფიკის ქვეშ დროის წარწერები ერთმანეთს ედებოდა. ახლა ჩანს მხოლოდ დასაწყისი და ბოლო.',
 '9.1: Alpine მარკების სიაში ჩანდა, მოდელების სია კი ცარიელი იხსნებოდა. დაემატა A110; ტესტი ახლა ყველა მარკას ამოწმებს.',
 '9.1: ახალ smart #1, #3 და #5-ს აპი ძველი ForTwo-ს სიგნალებს სთავაზობდა, თუმცა პლატფორმა სხვაა.',
 'ახალი ძრავა: ერთდროულ მოთხოვნებს შეეძლოთ ერთმანეთის მისამართი გამოეყენებინათ. ახლა ისინი რიგში დგებიან.'] + (xc['fixed'] if xc else [])
D2 = {'Esco': 'ნამდვილი მანქანებიდან ჩაწერილი პასუხები', 'CanZE': 'საწყისი ცხრილები, ფორმულა თავიდან დათვლილი', 'WiCAN': 'საწყისი გამოსახულებები ნამდვილ CAN კადრებზე', 'ED_BMSdiag': 'ბაიტების ადგილები პირდაპირ C++ კოდიდან', 'evDash': 'პასუხი იმავე ხერხით წაკითხული, რასაც მისი C++ კოდი იყენებს'}
g = sc['groups']; tot = sum(v['total'] for v in g.values()); ok = sum(v['passed'] for v in g.values()); t = rec['total']
body = f'''<div class="c w"><b>ეს ყველაფერი სიმულატორზე, ჩანაწერებზე და iOS სიმულატორზე ჩატარდა.</b> ჩვენ არცერთი ტესტი არ ჩაგვიტარებია რეალურ ავტომობილზე, რეალურ ELM327 ადაპტერზე ან ფიზიკურ iPhone-ზე.</div>
<div class="c">მომხმარებელმა 9.1 ვერსია ერთ ნამდვილ Alfa Romeo GT-ზე გაუშვა: ადაპტერთან კავშირი და ძრავის შეცდომის წაკითხვა (P0340) იმუშავა, ABS კი ვერ გამოჩნდა. 9.2-ის ABS-ის ძებნა ნამდვილ ავტომობილზე ჯერ არ შემოწმებულა.</div>
<h2>შეჯამება</h2>''' + table(['შემოწმება', 'რასთან შედარდა', 'შედეგი'], [
    ['ვირტუალური ავტომობილები', 'სცენარში წინასწარ ჩადებული პასუხი', f'<b>{n(ok)} / {n(tot)}</b>'],
    ['რეალური ავტომობილების ჩანაწერები', 'OBDb-ის საზოგადოების დადასტურებული მნიშვნელობები', f'<b>{n(t["passed"])} / {n(t["values"])}</b> ({100 * t["passed"] / t["values"]:.4f}%)'],
    ['python-can + can-isotp + udsoncan', 'დამოუკიდებელი Python ბლოკები და კლიენტი', f'<b>{lab["passed"]} / {lab["vehicles"]}</b> ავტომობილი, {n(lab["checks"])} შემოწმება'],
    ['python-OBD', 'სხვა პროგრამის დეკოდირება', f'<b>{n(cross["python-OBD"]["checks"] - cross["python-OBD"]["failed"])} / {n(cross["python-OBD"]["checks"])}</b>'],
    ['obd2-can-simulator', 'სიმულატორის პასუხები', f'<b>{n(cross["obd2-can-simulator"]["checks"] - cross["obd2-can-simulator"]["failed"])} / {n(cross["obd2-can-simulator"]["checks"])}</b>'],
    ['cantools', 'CAN სიგნალის დეკოდირება', f'<b>{n(cross["cantools"]["checks"] - cross["cantools"]["failed"])} / {n(cross["cantools"]["checks"])}</b>'],
    ['Ircama ELM327-emulator', 'შეუცვლელი ემულატორი TCP-ზე', f'<b>{cross["Ircama ELM327-emulator"]["checks"] - cross["Ircama ELM327-emulator"]["failed"]} / {cross["Ircama ELM327-emulator"]["checks"]}</b>']] + [[e(k.split(':')[0]) + ' (აპის დამატებითი ბაზა)', D2[k.split(':')[0]], f'<b>{n(v["checks"] - v["failed"])} / {n(v["checks"])}</b>'] for k, v in cx.items()])
body += f'''<h2>ვირტუალური სცენარები</h2><p>{sc["makes"]} მარკა, {n(sc["models"])} მოდელი, {n(sc["commands"])} ELM ბრძანება, {n(sc["injectedFaults"])} განზრახ ჩანერგილი ხარვეზი. კიდევ {n(sc["skipped"])} სცენარს შესამოწმებელი არაფერი აღმოაჩნდა; ისინი გავლილად არ ითვლება და ზედა რიცხვში არ შედის.</p>''' + table(['ჯგუფი', 'გავიდა', 'სულ'], [[e(k), n(v['passed']), n(v['total'])] for k, v in sorted(g.items(), key=lambda x: -x[1]['total'])], (1, 2))
body += '''<p>„უარყოფითი კონტროლი“ ამოწმებს თვითონ ტესტს: ანგარიშს განზრახ ვაფუჭებთ (ვაკლებთ კოდს, ვუცვლით VIN-ს, ვამატებთ არარსებულ ბლოკს) და ტესტი ამას ყოველ ჯერზე უნდა იჭერდეს.</p>
<h2>რეალური ჩანაწერები: რა არ დაემთხვა</h2>''' + ul([f'{n(t["failed"])} მნიშვნელობა განსხვავდება: ' + ', '.join(f'{e(k)} ({v["failed"]})' for k, v in sorted(rec['vehicles'].items(), key=lambda x: -x[1]['failed']) if v['failed']) + '. ძირითადად ეს არის ერთ მოთხოვნაზე რამდენიმე ბლოკის პასუხი, დაზიანებული სტრიქონი და გადაცემის ნომრის განსხვავებული აღნიშვნა.',
    f'{n(t["corruptRecordings"])} ჩანაწერში ბაიტები აკლია. ისინი ცალკეა დათვლილი: აპი ასეთ პასუხს არ ენდობა და ხელახლა კითხულობს.', f'{n(t["noCommand"])} ჩანაწერის ბრძანება OBDb-ის ახლანდელ ბაზაში აღარ არის.', f'{n(t["corrected"])} შემთხვევაში (საწვავის შეფრქვევის კუთხე, PID 5D) გამოყენებულია SAE J1979-ის ფორმულა, რადგან OBDb-ის ფორმულა შეუძლებელ მნიშვნელობას იძლევა.'])
if xc: body += '<h2>Xcode</h2>' + xc['html']
body += '''<h2>ნაპოვნი და გასწორებული ხარვეზები</h2>''' + ul(FIXED) + '''
<h2>რა დარჩა რეალურ მოწყობილობაზე შესამოწმებელი</h2>''' + ul(['Bluetooth LE კავშირი ნამდვილ ადაპტერთან: პოვნა, დაკავშირება, გათიშვა მოძრაობისას, ავტომატური აღდგენა. iOS სიმულატორს Bluetooth არ აქვს, ამიტომ ეს კოდი აწყობილია, მაგრამ ნამდვილი რადიოთი არ გაშვებულა.', 'სრული დიაგნოსტიკა ნამდვილ ავტომობილზე, განსაკუთრებით Alfa Romeo, smart, Peugeot, Citroën, DS და Opel.', 'K-Line-ის ცალკეული ბლოკები (ABS, ბალიშები) ძველ მანქანებზე, მათ შორის Alfa Romeo 147, 156 და GT გადამყვანი კაბელით.', 'შეცდომების წაშლა ნამდვილ ბლოკებზე.', 'სიჩქარე, ბატარეის ხარჯი და გათბობა ფიზიკურ iPhone 15-ზე.', 'ხელმოწერა შენი Apple ID-ით და პირდაპირი დაყენება Xcode-იდან.'])
page('2_TEST_RESULTS.html', 'ტესტების შედეგები', body)

# 3. კატალოგი
by = collections.OrderedDict()
for m in models: by.setdefault(m['make'], []).append(m)
P = ['Alfa Romeo', 'smart', 'Peugeot', 'Citroën', 'DS', 'Opel']
yr = lambda m: (str(m['y0']) if m.get('y0') else '') + ('–' + (str(m['y1']) if m.get('y1') else '') if m.get('y0') else '')
rows = lambda l: table(['მოდელი', 'წლები', 'ბლოკი', 'სიგნალი', 'ძრავა'], [[e(m['model']), yr(m), m['ecus'] or '', n(m['signals']) if m['signals'] else ('≈ ' + e(m['related']) if m['related'] else ''), m['engines'] or ''] for m in l], (2, 4))
body = f'''<p>{len(by)} მარკა, {n(len(models))} მოდელი, {n(int(mv['configs']))} ძრავის კონფიგურაცია, {n(int(mc['dtc']))} საერთო და {n(nkod)} ქარხნული შეცდომის კოდი, {n(nsig)} სიგნალი (ერთი და იგივე კოდი ან სიგნალი ზოგჯერ რამდენიმე წყაროშია). სრული ცხრილები: <code>Catalog/catalog_models.csv</code> და <code>Catalog/catalog_ecus.csv</code> (იხსნება Numbers-ში და Excel-ში).</p>
<div class="c"><b>როგორ წავიკითხო.</b> „ბლოკი“ არის ამ მოდელისთვის ბაზაში ცნობილი ელექტრონული ბლოკების ტიპები; კონკრეტულ მანქანაზე ნაწილი შეიძლება არ იყოს. „სიგნალი“ არის ქარხნული ცოცხალი მონაცემი სტანდარტულის გარდა; ≈ ნიშნავს, რომ აპი მონათესავე მოდელის მონაცემს სთავაზობს და ამას ეკრანზეც წერს. ცარიელი უჯრა: მხოლოდ სტანდარტული OBD-II და საერთო მისამართების ძებნა.</div>
<input id="q" placeholder="მოძებნე მარკა ან მოდელი" oninput="f(this.value)">'''
for k in P + [x for x in by if x not in P]:
    l = by.get(k, [])
    body += f'<section data-k="{e((k + " " + " ".join(m["model"] for m in l)).lower())}"><h2>{e(k)} <span class="s">{len(l)}</span></h2>{rows(l)}</section>'
body += '<script>function f(q){q=q.trim().toLowerCase();document.querySelectorAll("section").forEach(s=>{const m=s.dataset.k.includes(q),h=s.querySelector("h2").textContent.toLowerCase().includes(q);s.style.display=m?"":"none";s.querySelectorAll("tr").forEach((r,i)=>{r.style.display=!q||h||i==0||r.cells[0].textContent.toLowerCase().includes(q)?"":"none"})})}</script>'
page('3_CATALOG.html', 'მხარდაჭერილი ავტომობილები და ბლოკები', body)

# 4. ELM327
ad = collections.defaultdict(lambda: [0, 0, 0, 0])
for l in gzip.open(f'{ROOT}/TestResults/scenarios.jsonl.gz', 'rt', encoding='utf-8'):
    r = json.loads(l)
    if r['group'] == 'ადაპტერები': a = ad[r['adapter']]; a[0] += r['passed']; a[1] += 1; a[2] += r['modules']; a[3] += r['commands']
full = max(a[2] for a in ad.values())
D = {'ELM327 v1.5': 'ნამდვილი ELM327 1.5', 'ELM327 v2.2': 'ნამდვილი ELM327 2.2', 'OBDLink (STN)': 'OBDLink და STN ჩიპი', 'კლონი v2.1': 'გავრცელებული იაფი ასლი: არ აქვს ATCRA, ATCEA, ATCP, ATFCS, ATAL', 'სუსტი კლონი': 'ექოს და ცარიელ ადგილებს ვერ თიშავს, ურევს 0x00 ბაიტებს', 'ნელი კლონი': 'ყოველ ბრძანებაზე 0.4 წმ დაყოვნება, 8-ბაიტიანი პაკეტები', 'კლონი სათაურების გარეშე': 'არ აქვს ATH და ATSH: მისამართებს ვერ არჩევს'}
page('4_ELM327_COMPATIBILITY.html', 'ELM327 თავსებადობა', f'''
<div class="c w">ცხრილი <b>სიმულირებულ</b> ადაპტერებს ეხება: თითოეული ქცევა პროგრამულადაა აღწერილი და {next(iter(ad.values()))[1]} მარკაზე გაშვებული. ნამდვილ ადაპტერებზე ეს შედარება არ ჩატარებულა.</div>
<h2>ადაპტერის ტიპები</h2>''' + table(['ადაპტერი', 'თავისებურება', 'სცენარი', 'ნაპოვნი ბლოკი'], [[e(k), D.get(k, ''), f'{a[0]} / {a[1]}', f'{100 * a[2] / full:.0f}%'] for k, a in sorted(ad.items(), key=lambda x: -x[1][2])], (2, 3)) + '''
<p>„სცენარი გავლილია“ ნიშნავს: აპმა წაიკითხა ყველაფერი, რაც ამ ადაპტერით ტექნიკურად მიუწვდომელი არ არის, და არაფერი მოიგონა. სუსტ ასლზე მიუწვდომელი ბლოკი ნაცრისფერია, არა მწვანე.</p>
<h2>კავშირის ტიპი</h2>''' + table(['ტიპი', 'iPhone-ზე'], [['Bluetooth LE (4.0+)', 'მუშაობს. იცნობს FFF0, FFE0, 18F0, Nordic UART, ISSC და OBDLink/LELink არხებს; უცნობ ადაპტერზე ყველა შესაფერის არხს თავად ამოწმებს.'], ['Wi‑Fi', 'მუშაობს (ჩვეულებრივ 192.168.0.10:35000).'], ['Bluetooth 2.0 / 3.0 (SPP)', 'არ მუშაობს. iOS ამ ტიპს აპებს არ აძლევს.'], ['USB', 'არ მუშაობს.']]) + '''
<h2>პროტოკოლები</h2>''' + ul(['CAN 11/29 ბიტი, 500 და 250 კბიტ/წმ', 'KWP2000 (სწრაფი და 5 ბოდი), ISO 9141-2', 'SAE J1850 PWM და VPW', 'დიაგნოსტიკის ენა: OBD-II, UDS, KWP2000, GMLAN']) + '''
<h2>როგორ ერგება აპი სუსტ ადაპტერს</h2>''' + ul(['ყოველ ბრძანებას, რომელსაც ადაპტერი არ იცნობს, იმახსოვრებს და შემცვლელს იყენებს (მაგ. ATCRA-ს ნაცვლად ATCF და ATCM).', 'რამდენიმე ბლოკის ერთდროულ პასუხს მისამართით ახარისხებს.', 'დაკარგულ ან დაზიანებულ კადრს არ ენდობა და ხელახლა კითხულობს. შეცდომების სიას მიიღებს მხოლოდ მაშინ, როცა ორი წაკითხვა ემთხვევა.', 'კავშირის გაწყვეტისას ოთხჯერ ცდის აღდგენას და იმავე ნაბიჯიდან აგრძელებს.', 'ხარისხის შეფასება აპშია: მექანიკოსი → ადაპტერი.']) + '''
<h2>Alfa Romeo 147, 156 და GT: ABS და ბალიშები</h2>''' + ul(['ამ მოდელებში ABS დიაგნოსტიკური კონექტორის 1-ლ კონტაქტზეა, ბალიშები კი მე-3-ზე. ჩვეულებრივი ELM327 K-Line-ზე მხოლოდ მე-7 კონტაქტს კითხულობს.', 'ABS-ისთვის საჭიროა გადამყვანი 1 → 7 (MultiECUScan-ის „Adapter 1“, მწვანე), ბალიშებისთვის 3 → 7 („Adapter 2“). იყიდე მზა კაბელი და გამოიყენე მხოლოდ ამ მოდელებზე.', 'აპში: არ შემოწმებულა → გადამყვანით შემოწმება.', 'გარანტია არ არის: ABS-ის ნაწილს ELM327 გადამყვანითაც ვერ უკავშირდება, რადგან სხვა სიჩქარეს ან ძველ ISO 9141 ენას იყენებს.', 'ადაპტერი უნდა იცნობდეს ATFI და ATSI ბრძანებებს (ნამდვილი ELM327 1.5+ ან STN ჩიპი). სუსტ ასლზე აპი ამას თავად წერს.']) + '''
<h2>რომელი ადაპტერი ვიყიდო</h2><p>საჭიროა Bluetooth LE ან Wi‑Fi, ნამდვილი ELM327 ან STN ჩიპით. Peugeot, Citroën, DS და Stellantis-ის Opel-ისთვის დამატებით იხილე შემდეგი დოკუმენტი: მე-3 და მე-8 კონტაქტის შეზღუდვა.</p>''')

# 5. წყაროები
R = [
 ('აპში ჩაშენებული მონაცემები', [
  ('OBDb (647 რეპოზიტორია)', 'https://github.com/OBDb', 'CC BY-SA 4.0', 'მოდელების ბრძანებები და სიგნალები; ჩანაწერები ტესტებისთვის'), ('OBDb/SAEJ1979', 'https://github.com/OBDb/SAEJ1979', 'CC BY-SA 4.0', 'სტანდარტული PID-ები'),
  ('prototux/PSA-RE', 'https://github.com/prototux/PSA-RE', 'Apache 2.0', 'Peugeot, Citroën, DS, Opel: ბლოკები, კოდები, პარამეტრები'), ('AutoDiag2/database', 'https://github.com/autodiag2/database', 'ODbL 1.0 / DbCL 1.0', 'ავტომობილები და ძრავები'),
  ('foerbsnavi/obdex', 'https://github.com/foerbsnavi/obdex', 'CC0 1.0', 'შეცდომის კოდები, მიზეზები'), ('Wal33D/dtc-database', 'https://github.com/Wal33D/dtc-database', 'MIT', 'შეცდომის კოდები'), ('commaai/opendbc', 'https://github.com/commaai/opendbc', 'MIT', 'ბლოკების მისამართები'), ('Open-Vehicle-Monitoring-System-3', 'https://github.com/openvehicles/Open-Vehicle-Monitoring-System-3', 'MIT', 'smart და ელექტრომობილების მისამართები და სიგნალები'), 
  ('fesch/CanZE', 'https://github.com/fesch/CanZE', 'GPL 3', 'Renault, Dacia, smart: ბლოკების მონაცემები და შეცდომები'), ('cedricp/ddt4all', 'https://github.com/cedricp/ddt4all', 'GPL 3', 'Renault, Dacia, Nissan, smart: ბლოკების მისამართები'), ('meatpiHQ/wican-fw', 'https://github.com/meatpiHQ/wican-fw', 'GPL 3', 'მოდელების პროფილები: სიგნალები'), ('ludwig-v/arduino-psa-diag', 'https://github.com/ludwig-v/arduino-psa-diag', 'GPL 3', 'Peugeot, Citroën, DS, Opel: შეცდომის კოდები. კოდირება და ჩაწერა არ გადმოგვიღია'),
  ('EsaHub/EscoEvObdScanner', 'https://github.com/EsaHub/EscoEvObdScanner', 'მონაცემები CC BY 4.0, კოდი MIT', 'e-CMP (Opel, Peugeot, Citroën, DS, Fiat, Jeep, Alfa Romeo), Kia, Volvo; შეცდომის დეტალების ფორმატი. ავტორი: Esa Pelttari'), ('MyLab-odyssey/ED_BMSdiag', 'https://github.com/MyLab-odyssey/ED_BMSdiag', 'MIT', 'smart Electric Drive (451): ბატარეის უჯრედები'), ('nickn17/evDash', 'https://github.com/nickn17/evDash', 'MIT', 'BMW i3: ბატარეა და ტემპერატურა. დანარჩენი ბრძანებები აპს სხვა წყაროებიდან უკვე აქვს'), ('iternio/ev-obd-pids', 'https://github.com/iternio/ev-obd-pids', 'Apache 2.0', 'ელექტრომობილების სიგნალები'), ('bri3d/VW_Flash', 'https://github.com/bri3d/VW_Flash', 'BSD 2-Clause', 'Volkswagen-ის ჯგუფის შეცდომის კოდები. ჩაწერის ნაწილი არ გადმოგვიღია'),
  ('Inter', 'https://github.com/rsms/inter', 'SIL OFL 1.1', 'ლოგოს წარწერა, კონტურებად')]),
 ('მხოლოდ ტესტირებისთვის (აპში არ შედის)', [
  ('erik-smit/oohhh-what-does-this-automotive_diagnostic_plug-doooo-no-deedee-nooooo','https://github.com/erik-smit/oohhh-what-does-this-automotive_diagnostic_plug-doooo-no-deedee-nooooo','ლიცენზია მითითებული არ არის','ნამდვილი Opel Combo 2007-ის K-Line ჩანაწერი (Bosch ABS 8.0): ფაილები აპში არ არის, მხოლოდ რამდენიმე პასუხის ბაიტი ვირტუალურ ABS-ში'), ('Ircama/ELM327-emulator', 'https://github.com/Ircama/ELM327-emulator', 'CC BY-NC-SA 4.0', 'დამოუკიდებელი ადაპტერი'), ('pylessard/python-udsoncan', 'https://github.com/pylessard/python-udsoncan', 'MIT', 'UDS კლიენტი'), ('pylessard/python-can-isotp', 'https://github.com/pylessard/python-can-isotp', 'MIT', 'მრავალკადრიანი გაცვლა'), ('hardbyte/python-can', 'https://github.com/hardbyte/python-can', 'LGPL 3', 'ვირტუალური CAN'), ('cantools/cantools', 'https://github.com/cantools/cantools', 'MIT', 'სიგნალების შედარება'),
  ('erakankshasingh/obd2-can-simulator', 'https://github.com/erakankshasingh/obd2-can-simulator', 'ლიცენზია მითითებული არ არის', 'შედარება; კოდი არ გადმოგვიღია'), ('brendan-w/python-OBD', 'https://github.com/brendan-w/python-OBD', 'GPL 2', 'დეკოდირების შედარება')]),
 ('შესწავლილი, მაგრამ არ გამოყენებული (კოდი და მონაცემი არ შედის)', [
  ('ludwig-v/psa-seedkey-algorithm', 'https://github.com/ludwig-v/psa-seedkey-algorithm', 'GPL 3', 'დაცვის გასაღებები — განზრახ არ ვიყენებთ'), ('barracuda-fsh/pyobd', 'https://github.com/barracuda-fsh/pyobd', 'GPL 2', 'შევამოწმეთ: მისი 2 066-ვე კოდი აპში უკვე არის'), ('rnd-ash/OpenVehicleDiag', 'https://github.com/rnd-ash/OpenVehicleDiag', 'GPL 3', 'ძრავა J2534 ადაპტერისთვის; ELM327-ის მონაცემი არ აქვს'), ('JejuSoul/OBD-PIDs-for-HKMC-EVs', 'https://github.com/JejuSoul/OBD-PIDs-for-HKMC-EVs', 'ლიცენზია მითითებული არ არის', 'ლიცენზიის გარეშე მონაცემს ვერ ჩავსვამდით. მისი ბრძანებები, ოთხის გარდა, აპს სხვა წყაროებიდან აქვს'), ('mytrile/obd-trouble-codes', 'https://github.com/mytrile/obd-trouble-codes', 'MIT', 'შევამოწმეთ: 3 071 კოდიდან აპში მხოლოდ ერთი ცარიელი ჩანაწერი არ არის'), ('driveforgelabs/vehicle-db', 'https://github.com/driveforgelabs/vehicle-db', 'MIT', 'კოდები Wal33D/dtc-database-იდანაა; ის აპში უკვე არის'), ('tbohne/obd_ontology', 'https://github.com/tbohne/obd_ontology', 'MIT', 'სამეცნიერო მოდელი, ახალი დიაგნოსტიკური მონაცემის გარეშე')])]
page('5_SOURCES_LICENSES.html', 'რეპოზიტორიები და ლიცენზიები', '<p>ლიცენზიების ტექსტები: <code>LICENSES/</code>. OBDb-ის ყველა რეპოზიტორია და ზუსტი ვერსია: <code>LICENSES/OBDb_repositories.csv</code>.</p>' + ''.join(f'<h2>{h}</h2>' + table(['რეპოზიტორია', 'ლიცენზია', 'დანიშნულება'], [[f'<a href="{u}">{e(a)}</a>', e(l), e(w)] for a, u, l, w in x]) for h, x in R) + '''
<h2>თუ აპს სხვას მისცემ ან App Store-ში განათავსებ</h2>''' + ul(['OBDb თავის გვერდზე ითხოვს, რომ მის მონაცემებზე აგებული პროდუქტის გამოშვებამდე დაუკავშირდე: <code>obdb@clutch.engineering</code>. მე მათთვის არ მიმიწერია.', '<code>AlekSignals.sqlite</code> (OBDb) ვრცელდება CC BY-SA 4.0-ით და <code>AlekVehicles.sqlite</code> ODbL 1.0-ით: ავტორის მითითება და იგივე ლიცენზია ამ ფაილებზე აუცილებელია. ბაზები ამიტომ ცალკე ფაილებადაა.', '<b><code>AlekGPL.sqlite</code></b> GPL 3 წყაროებიდანაა. შენთვის, შენს ტელეფონზე შეზღუდვა არ არის. თუ აპს სხვას აძლევ, GPL-ის პირობები უნდა დაიცვა და საწყისი კოდიც შესთავაზო. App Store-ის წესებს GPL 3 ჩვეულებრივ არ ეთავსება: იქ გამოქვეყნებამდე ეს ერთი ფაილი პროექტიდან წაშალე. აპი მის გარეშეც მუშაობს.', '<code>AlekOpen.sqlite</code>: ავტორების მითითება აუცილებელია (აპში უკვე არის: პარამეტრები → წყაროები და ლიცენზიები).', 'PSA-RE ქარხნული სისტემების შესწავლით შეგროვებული მონაცემია. ავტორი მას Apache 2.0-ით ავრცელებს; მონაცემების პირველწყაროს უფლებები მე ვერ დავადასტურე. კომერციულ გამოყენებამდე იურისტს ჰკითხე.', 'მწარმოებლების სახელები მხოლოდ თავსებადობის აღსანიშნავადაა.']))

# 6. შეზღუდვები
page('6_LIMITATIONS.html', 'დარჩენილი ტექნიკური შეზღუდვები', '''
<h2>ადაპტერი და ტელეფონი</h2>''' + ul(['iPhone ვერ უკავშირდება Bluetooth 2.0/3.0 (SPP) ადაპტერს. საჭიროა Bluetooth LE ან Wi‑Fi.', '<b>Peugeot, Citroën, DS და Stellantis-ის Opel:</b> ბლოკების დიდი ნაწილი OBD კონექტორის მე-3 და მე-8 კონტაქტზეა. ჩვეულებრივი ELM327 მხოლოდ მე-6 და მე-14 კონტაქტს კითხულობს, ამიტომ ნახავ ძრავას და ნაწილს დანარჩენიდან. ყველა ბლოკისთვის საჭიროა გადამყვანი კაბელი ან ადაპტერი, რომელიც ამ კონტაქტებს რთავს. აპი ასეთ შემთხვევაში თავად გაფრთხილებს.', '<b>ძველი მანქანები K-Line-ით (დაახლოებით 2008 წლამდე):</b> ABS, ბალიშები და სხვა ბლოკები ხშირად სხვა კონტაქტზეა, ვიდრე ELM327 კითხულობს, ან ისეთ სიჩქარეს იყენებს, რომელიც მას არ აქვს. აპი ეძებს, რასაც წვდება, დანარჩენს ნაცრისფრად აჩვენებს. ბლოკების მისამართები SAE J2178-ის დიაპაზონებიდანაა და ყველა მარკას შეიძლება არ დაემთხვეს.', '2018 წლიდან ბევრ მანქანაზე (Alfa Romeo-ს და Stellantis-ის SGW, Renault, Mercedes-Benz და სხვა) დაცვის შლუზი კეტავს წაშლას და ზოგჯერ წაკითხვასაც. აპი ამ დაცვას არ უვლის გვერდს.', 'ELM327 არ კითხულობს CAN FD-ს და Ethernet-ით დიაგნოსტიკას (DoIP), რომლებსაც ყველაზე ახალი მოდელები იყენებს.']) + '''
<h2>რას არ აკეთებს აპი განზრახ</h2>''' + ul(['კოდირება, პროგრამირება, გასაღებების მიბმა, აქტუატორების ტესტი და უსაფრთხოების კოდების გვერდის ავლა. ELM327-ით ეს საიმედო არ არის და შეცდომამ ბლოკი შეიძლება დააზიანოს.', 'ერთადერთი ცვლილება, რაც აპს შეუძლია, შეცდომების წაშლაა: მხოლოდ დადასტურებით და გამორთული ძრავით.']) + '''
<h2>მონაცემთა ბაზა</h2>''' + ul(['ბლოკების სია ღია წყაროებიდანაა და ყველა კომპლექტაციას ვერ ფარავს. Alfa Romeo-ზე ღია მონაცემი გაცილებით ნაკლებია, ვიდრე Peugeot/Citroën/DS/Opel-ზე; ახალი smart #1, #3 და #5-ისთვის ქარხნული სიგნალები საერთოდ არ მოიძებნა.', 'გარბენი, დრო და რაოდენობა შეცდომის დეტალებში ჩანს მხოლოდ იქ, სადაც ჩანაწერის ფორმატი ცნობილია: Renault, Dacia, smart (2014+) და e-CMP ელექტრომობილები. სხვაგან აპი არაფერს ვარაუდობს.', 'რეპოზიტორიებიდან აღებულია მონაცემები და წაკითხვის წესები. თვითონ პროგრამები Python-ის, C++-ის, Java-ს და C#-ისაა და iPhone-ზე არ ეშვება; იგივე პროტოკოლები აპს Swift-ზე აქვს დაწერილი.', 'მოდელების წლები ღია წყაროდანაა და ზოგან უზუსტოა. აპში ნებისმიერი წლის არჩევა შეიძლება.', 'ნაწილ მოდელზე ქარხნული სიგნალი საერთოდ არ არის: მუშაობს სტანდარტული OBD-II და საერთო მისამართების ძებნა.', f'PSA-ს ქარხნული ტექსტების {noka:.0f}%-ს ქართული თარგმანი არ აქვს; აპში ჩანს „დამატებითი პარამეტრი“, ინგლისური სახელი კი დეტალებში. ნაწილი მდგომარეობებისა ჩანს როგორც „მდგომარეობა N“.', 'ქართული თარგმანი ლექსიკონითაა შექმნილი და ავტომექანიკოსს არ გადაუმოწმებია.']) + '''
<h2>ინტერფეისი</h2>''' + ul(['iOS-ს ქართული ენა არ აქვს, ამიტომ სისტემური ფანჯრები (გაზიარება, ფაილის არჩევა, Bluetooth-ის ნებართვის ღილაკები) ტელეფონის ენაზეა.', 'ავტომობილის გამოსახულება კუზოვის ტიპის ილუსტრაციაა და არა კონკრეტული მოდელის ფოტო: ქარხნულ ფოტოებს უფასო ლიცენზია არ აქვს.', 'აპი დიაგნოსტიკისას გახსნილი უნდა იყოს; ფონურ რეჟიმში iOS კავშირს აჩერებს.']) + '''
<h2>შემოწმება</h2><p>9.1 ვერსია მომხმარებელმა ერთ Alfa Romeo GT-ზე გაუშვა და ძრავის შეცდომა წაიკითხა. დანარჩენი ნამდვილ ავტომობილზე შემოწმებული არ არის. დეტალები: <code>2_TEST_RESULTS.html</code>.</p>''')
print('ok', os.listdir(ROOT + '/Docs'))

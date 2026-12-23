"""მარკების ბლოკების მისამართები და VAG-ის ნომრიანი შეცდომები AlekCore.sqlite-ში.

წყაროები: Caruspex (MIT), data/ecus და vag_faults.rs; იქ თითოეულ მისამართს opendbc, OVMS, evDash ან OBDb ადასტურებს.
Renault-Nissan-ისა და Mercedes-ის დამატებითი მისამართები ddt4all-ის projects.json-იდანაა: მხოლოდ ნომრები, სახელები ჩვენია.
build_db.py ბოლოს იძახებს; ცალკეც ეშვება: python3 units.py <AlekCore.sqlite>. ხელახლა გაშვება არაფერს აორმაგებს.
"""
import csv, os, re, sqlite3, sys
import tables_ka as T

HERE = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'data')
SRC = 'Caruspex'

MAKES = {
    'bmw': ['BMW', 'MINI', 'Rolls-Royce', 'Alpina'], 'byd': ['BYD'], 'chrysler': ['Chrysler', 'Dodge', 'Jeep', 'RAM'], 'fiat': ['Fiat'],
    'ford': ['Ford', 'Lincoln', 'Mercury', 'Troller', 'Shelby'], 'gm': ['Chevrolet', 'Buick', 'Cadillac', 'GMC', 'Holden', 'Pontiac', 'Saturn', 'Hummer', 'Daewoo'], 'honda': ['Honda', 'Acura'],
    'hyundai': ['Hyundai', 'Kia', 'Genesis'], 'jlr': ['Jaguar', 'Land Rover'], 'maxus': ['Maxus'], 'mazda': ['Mazda'], 'mercedes': ['Mercedes-Benz', 'smart'], 'mg': ['MG', 'Saic'],
    'mitsubishi': ['Mitsubishi'], 'nissan': ['Nissan', 'Infiniti'], 'opel': ['Opel', 'Vauxhall'], 'porsche': ['Porsche'], 'psa': ['Peugeot', 'Citroën', 'DS'], 'renault': ['Renault', 'Dacia', 'Alpine'],
    'saab': ['Saab'], 'subaru': ['Subaru'], 'suzuki': ['Suzuki'], 'toyota': ['Toyota', 'Lexus', 'Scion', 'Daihatsu'], 'vag': ['Volkswagen', 'Audi', 'SEAT', 'Škoda', 'Cupra', 'Bentley', 'Lamborghini', 'Bugatti'], 'volvo': ['Volvo'],
}
# პირველი დამთხვევა იმარჯვებს: (სახელი, ქართული, ზონა)
RULES = [
    (r'Occupant classification|^OCS', 'მგზავრის ამოცნობის ბლოკი', 'airbag'), (r'^Airbag', 'უსაფრთხოების ბალიშების ბლოკი', 'airbag'),
    (r'^12 V battery', '12 ვ აკუმულატორის ბლოკი', 'battery'), (r'Headlamps, second', 'ფარების მეორე ბლოკი', 'lights'),
    (r'second module|cells', 'წევის ბატარეის უჯრედების ბლოკი', 'battery'), (r'[Bb]attery', 'წევის ბატარეის ბლოკი', 'battery'),
    (r'Body computer', 'კუზოვის მთავარი ბლოკი (BSI)', 'body'), (r'Power distribution', 'კვების განაწილების ბლოკი', 'body'), (r'Keyless|Remote function', 'უგასაღებო წვდომის ბლოკი', 'doors'),
    (r'Roof function', 'სახურავის ბლოკი', 'body'), (r'Tailgate|^HKFM2$', 'საბარგულის კარის ბლოკი', 'doors'), (r'^Body|^Central electronics|^BCMC$', 'კუზოვის მართვის ბლოკი', 'body'),
    (r'^Parking brake', 'ელექტრო სადგომი მუხრუჭის ბლოკი', 'brakes'), (r'[Bb]rake booster', 'მუხრუჭის ელექტროგამაძლიერებელი', 'brakes'), (r'^Brakes|^Stability|DSC_VIP', 'ABS/ESP მუხრუჭის ბლოკი', 'brakes'),
    (r'Wireless phone', 'ტელეფონის უსადენო დამტენი', 'media'), (r'DC/DC', 'DC/DC გარდამქმნელი', 'battery'), (r'[Cc]harg', 'დატენვის ბლოკი', 'battery'),
    (r'compressor|Heat pump', 'კონდიციონერის კომპრესორის ბლოკი', 'climate'), (r'Parking heater', 'დამატებითი გამათბობელი', 'climate'), (r'Thermal', 'თერმომართვის ბლოკი', 'climate'), (r'[Cc]limate', 'კლიმატ-კონტროლის ბლოკი', 'climate'),
    (r'[Dd]oor.*(rear|side)|Rear door', 'უკანა კარის ბლოკი', 'doors'), (r'Driver door|^DDM', 'მძღოლის კარის ბლოკი', 'doors'), (r'Passenger door|^PDM', 'მგზავრის კარის ბლოკი', 'doors'),
    (r'Second engine|Engine control 2', 'ძრავის მართვის მეორე ბლოკი', 'engine'), (r'AdBlue', 'AdBlue-ს მართვის ბლოკი', 'engine'), (r'^Engine|Powertrain', 'ძრავის მართვის ბლოკი', 'engine'), (r'^Second OBD', 'მეორე OBD ბლოკი', 'transmission'),
    (r'^Gateway|BDC_GW', 'ქსელური კარიბჭე', 'body'), (r'All-wheel|differential', 'სრული წამყვანი თვლების ბლოკი', 'transmission'), (r'shift module|Gear selector|GWS4', 'გადაცემის ელექტრონული სელექტორი', 'transmission'),
    (r'gearbox|Gearbox|Transmission|^TCU', 'გადაცემათა კოლოფის ბლოკი', 'transmission'),
    (r'inverter|Inverter|power electronics|DCM[EGH]', 'წევის ინვერტორი', 'battery'), (r'[Dd]rive motor|Drive control', 'წევის ელექტროძრავის ბლოკი', 'battery'), (r'Vehicle control|[Hh]ybrid|HPCM', 'ელექტრო/ჰიბრიდული სისტემის ბლოკი', 'battery'),
    (r'amplifier|DSP', 'აუდიოგამაძლიერებელი', 'media'), (r'[Tt]elematics|WACM|TEE2', 'ტელემატიკის ბლოკი', 'media'), (r'Head up', 'საპროექციო ეკრანი', 'cluster'), (r'Instrument', 'ხელსაწყოთა პანელი', 'cluster'),
    (r'Headl|^HCM|FLM2', 'ფარების ბლოკი', 'lights'), (r'Tyre', 'საბურავის წნევის ბლოკი', 'tires'),
    (r'Level|Chassis|VDP', 'საკიდრის ბლოკი', 'suspension'), (r'Drive mode', 'მოძრაობის რეჟიმის ამომრჩევი', 'other'),
    (r'[Pp]ark', 'პარკინგის დახმარების ბლოკი', 'adas'), (r'[Rr]adar|Blind|cruise|MRR|SRR|SOD|USS|CMR', 'რადარის ბლოკი', 'adas'), (r'[Cc]amera|KAFAS|ICAM|Lane|SCMF', 'კამერის ბლოკი', 'adas'), (r'Driver (assist|support)', 'მძღოლის დახმარების ბლოკი', 'adas'),
    (r'[Ss]eat|DSM', 'სავარძლის ბლოკი', 'body'), (r'Steering angle', 'საჭის კუთხის სენსორი', 'steering'), (r'Steering column|SCCM', 'საჭის სვეტის ბლოკი', 'steering'), (r'steering', 'საჭის გამაძლიერებლის ბლოკი', 'steering'),
    (r'sound', 'ხმის გენერატორის ბლოკი', 'other'), (r'^(GFM|CCU2)$', 'დამატებითი მართვის ბლოკი', 'other'), (r'RGTM', 'საბარგულის კარის ბლოკი', 'doors'), (r'RFA', 'უგასაღებო წვდომის ბლოკი', 'doors'),
    (r'[Ii]nfotain|[Ee]ntertainment|[Nn]avigation|CD player|Display|Head unit|SYNC|antenna|WAVE|RAM|ACM|ZBE', 'მულტიმედიის ბლოკი', 'media'),
]
RULES = [(re.compile(a), k, z) for a, k, z in RULES]

ABS, SRS, EPS, BCM, CLU, HVAC = ('ABS/ESP მუხრუჭის ბლოკი', 'brakes'), ('უსაფრთხოების ბალიშების ბლოკი', 'airbag'), ('საჭის გამაძლიერებლის ბლოკი', 'steering'), ('კუზოვის მართვის ბლოკი', 'body'), ('ხელსაწყოთა პანელი', 'cluster'), ('კლიმატ-კონტროლის ბლოკი', 'climate')
RADAR, CAM, PARK, MEDIA, DOOR, LAMP, TPMS = ('რადარის ბლოკი', 'adas'), ('კამერის ბლოკი', 'adas'), ('პარკინგის დახმარების ბლოკი', 'adas'), ('მულტიმედიის ბლოკი', 'media'), ('კარის ბლოკი', 'doors'), ('ფარების ბლოკი', 'lights'), ('საბურავის წნევის ბლოკი', 'tires')
ENG, AT, BAT, CHG, AWD, SUSP, KEY = ('ძრავის მართვის ბლოკი', 'engine'), ('გადაცემათა კოლოფის ბლოკი', 'transmission'), ('წევის ბატარეის ბლოკი', 'battery'), ('დატენვის ბლოკი', 'battery'), ('სრული წამყვანი თვლების ბლოკი', 'transmission'), ('საკიდრის ბლოკი', 'suspension'), ('უგასაღებო წვდომის ბლოკი', 'doors')
ALLIANCE = [
    (0x740, 0x760, *ABS), (0x70E, 0x70F, 'მუხრუჭის ელექტროგამაძლიერებელი', 'brakes'), (0x755, 0x775, 'ელექტრო სადგომი მუხრუჭის ბლოკი', 'brakes'), (0x742, 0x762, *EPS), (0x7A1, 0x7A9, *EPS), (0x753, 0x773, 'უკანა საჭის ბლოკი', 'steering'),
    (0x752, 0x772, *SRS), (0x754, 0x774, 'ღვედის დამჭიმის ბლოკი', 'airbag'), (0x745, 0x765, *BCM), (0x74D, 0x76D, 'კვების განაწილების ბლოკი', 'body'), (0x710, 0x730, 'ქსელური კარიბჭე', 'body'), (0x743, 0x763, *CLU), (0x744, 0x764, *HVAC), (0x711, 0x731, 'დამატებითი გამათბობელი', 'climate'),
    (0x758, 0x778, *TPMS), (0x751, 0x771, *LAMP), (0x75C, 0x77C, *LAMP), (0x704, 0x724, *SUSP), (0x748, 0x768, *AWD), (0x7A4, 0x7AC, *AWD), (0x7E1, 0x7E9, *AT), (0x79D, 0x7BD, 'გადაცემის ელექტრონული სელექტორი', 'transmission'), (0x7E0, 0x7E8, *ENG),
    (0x74E, 0x76E, *PARK), (0x73F, 0x761, *PARK), (0x7B7, 0x7BA, *CAM), (0x707, 0x727, *CAM), (0x75D, 0x77D, *RADAR), (0x723, 0x735, *RADAR), (0x795, 0x7B5, *RADAR), (0x73D, 0x73E, *RADAR), (0x7D4, 0x7D5, *RADAR),
    (0x712, 0x732, *MEDIA), (0x747, 0x767, *MEDIA), (0x714, 0x734, *MEDIA), (0x750, 0x770, *MEDIA), (0x782, 0x7A2, 'აუდიოგამაძლიერებელი', 'media'), (0x7CA, 0x7DA, 'ტელემატიკის ბლოკი', 'media'), (0x74B, 0x76B, 'სახურავის ბლოკი', 'body'), (0x74C, 0x76C, *KEY), (0x799, 0x7B9, *KEY),
    (0x705, 0x725, 'მძღოლის კარის ბლოკი', 'doors'), (0x706, 0x726, 'მგზავრის კარის ბლოკი', 'doors'), (0x759, 0x779, *DOOR), (0x709, 0x729, *DOOR), (0x713, 0x733, 'საბარგულის კარის ბლოკი', 'doors'), (0x74F, 0x76F, 'სავარძლის ბლოკი', 'body'),
    (0x7E3, 0x7EB, 'წევის ელექტროძრავის ბლოკი', 'battery'), (0x7E4, 0x7EC, 'ელექტრო/ჰიბრიდული სისტემის ბლოკი', 'battery'), (0x79B, 0x7BB, *BAT), (0x7E5, 0x7ED, *BAT), (0x792, 0x793, *CHG), (0x719, 0x739, *CHG), (0x756, 0x776, 'DC/DC გარდამქმნელი', 'battery'), (0x75A, 0x77E, 'წევის ინვერტორი', 'battery'), (0x797, 0x79A, 'ელექტრო/ჰიბრიდული სისტემის ბლოკი', 'battery'),
]
MERCEDES = [
    (0x641, 0x5C1, *CLU), (0x622, 0x484, 'საჭის სვეტის ბლოკი', 'steering'), (0x79A, 0x4B3, *AWD), (0x607, 0x587, 'ქსელური კარიბჭე', 'body'), (0x63A, 0x5BA, *BCM), (0x650, 0x5D0, *LAMP), (0x656, 0x5D6, *LAMP), (0x644, 0x5C4, *CAM), (0x638, 0x5B8, *MEDIA), (0x63B, 0x5BB, *MEDIA), (0x60B, 0x58B, 'ტელემატიკის ბლოკი', 'media'),
]
# smart 453 Renault Twingo-ს პლატფორმაა
DDT = [(m, ALLIANCE) for m in ('Renault', 'Dacia', 'Alpine', 'Nissan', 'Infiniti', 'smart')] + [('Mercedes-Benz', MERCEDES)]

# VAG-ის ნომრიანი კოდები (KWP2000: K-Line და TP 2.0): (კოდი, ზონა) → ქართული. ერთი ნომერი სხვადასხვა ბლოკში სხვადასხვას ნიშნავს.
VAG = {
    'shared': {532: 'კვების ძაბვა (კლემა 30)', 668: 'ბორტის ძაბვა დაბალია (კლემა 30)', 1044: 'ბლოკი არასწორადაა კოდირებული', 1312: 'ძრავის CAN სალტე: ხარვეზი', 1314: 'ძრავის ბლოკთან კავშირი არ არის', 1316: 'მუხრუჭის ბლოკთან (ABS) კავშირი არ არის',
               1317: 'ხელსაწყოთა პანელთან კავშირი არ არის', 1321: 'ბალიშების ბლოკთან კავშირი არ არის', 1304: 'რადიოსთან კავშირი არ არის', 4096: 'მართვის ბლოკი დაზიანებულია', 8213: 'ბლოკი არასწორადაა კოდირებული', 65535: 'მართვის ბლოკის შიდა ხარვეზი'},
    'engine': {281: 'სიჩქარის სენსორი G22', 513: 'ძრავის ბრუნების სენსორი G28', 514: 'გამანაწილებელი ლილვის სენსორი G40', 515: 'ჰოლის სენსორი G40', 516: 'უქმი სვლის გამომრთველი F60', 517: 'სრული დატვირთვის გამომრთველი F81', 518: 'დროსელის მდგომარეობის სენსორი G69',
               519: 'შემშვები კოლექტორის წნევის სენსორი', 522: 'გამაგრილებელი სითხის ტემპერატურის სენსორი G62', 523: 'შემავალი ჰაერის ტემპერატურის სენსორი G72', 524: 'დეტონაციის სენსორი 1 G61', 525: 'ჟანგბადის სენსორი G39', 526: 'მუხრუჭის შუქის გამომრთველი F',
               527: 'შემავალი ჰაერის ტემპერატურის სენსორი G42', 528: 'სიმაღლის სენსორი F96', 530: 'დროსელის მდგომარეობის სენსორი G88', 531: 'კოლექტორის წნევა: ბლოკი დაზიანებულია', 533: 'უქმი სვლის რეგულირება ზღვარზეა', 535: 'დეტონაციის სენსორი 2 G66', 537: 'ლამბდა-რეგულირება ზღვარზეა',
               539: 'საწვავის წნევის სენსორი', 540: 'კონდიციონერის კომპრესორი გამორთულია', 543: 'ძრავის დასაშვები ბრუნი გადაჭარბებულია', 545: 'გადაბმულობის გამომრთველი', 546: 'ძრავის CAN სალტე: შეტყობინება არ მოდის', 549: 'საწვავის ხარჯის სიგნალი', 550: 'ძრავის დატვირთვის სიგნალი',
               552: 'ჰაერის ხარჯმზომი G70: სიგნალი დაბალია', 553: 'ჰაერის ხარჯმზომი G70', 555: 'ლამბდა-რეგულირება ქვედა ზღვარს სცდება', 558: 'ინჟექტორები: რეგულირების გადახრა', 560: 'ჟანგბადის სენსორის მართვა', 561: 'ნარევის ადაპტაცია ზღვარს სცდება', 575: 'კოლექტორის წნევა ზღვარზეა',
               577: 'დეტონაციის კონტროლი, ცილინდრი 1', 578: 'დეტონაციის კონტროლი, ცილინდრი 2', 579: 'დეტონაციის კონტროლი, ცილინდრი 3', 580: 'დეტონაციის კონტროლი, ცილინდრი 4', 585: 'EGR-ის ტემპერატურის სენსორი', 586: 'გამონაბოლქვის რეცირკულაცია (EGR)', 587: 'EGR-ის სარქველი N18',
               609: 'ანთების სიგნალი: გამოსავალი საფეხური', 624: 'კონდიციონერის სიგნალი', 625: 'სიჩქარის სიგნალი', 635: 'ჟანგბადის სენსორის გამათბობელი Z19', 640: 'დროსელის სენსორი: დაუჯერებელი სიგნალი', 652: 'ჟანგბადის სენსორი კატალიზატორის შემდეგ G130', 660: 'გამანაწილებელი ლილვის რეგულირების სარქველი N205',
               670: 'უქმი სვლის მექანიზმი ზღვარზეა', 750: 'ძრავის გამაფრთხილებელი ნათურა K83', 1165: 'დროსელის მართვის დიაპაზონი', 1177: 'ბლოკის ადაპტაცია', 1247: 'ადსორბერის სარქველი N80', 1249: 'ინჟექტორი, ცილინდრი 1 N30', 1250: 'ინჟექტორი, ცილინდრი 2 N31', 1251: 'ინჟექტორი, ცილინდრი 3 N32',
               1252: 'ინჟექტორი, ცილინდრი 4 N33', 1253: 'ინჟექტორი, ცილინდრი 5 N83', 1254: 'ინჟექტორი, ცილინდრი 6 N84', 1262: 'ტურბოს წნევის მართვის სარქველი N75', 1265: 'EGR-ის სარქველი N18', 1266: 'შემშვები კოლექტორის გადართვის სარქველი N156', 1268: 'საწვავის რაოდენობის რეგულატორი',
               1271: 'დროსელის ბლოკი J338', 1276: 'მუხრუჭის შუქის გამომრთველი F', 1289: 'იმობილაიზერმა ძრავის ჩართვა არ დაუშვა', 1393: 'ბლოკის გამოსავალი საფეხური დაზიანებულია', 1500: 'საწვავის ტუმბოს რელე J17', 2142: 'ხელსაწყოთა პანელი: CAN სალტე', 2564: 'კლიმატის ბლოკთან კავშირი არ არის'},
    'brakes': {283: 'წინა მარცხენა ბორბლის სიჩქარის სენსორი G47', 285: 'წინა მარჯვენა ბორბლის სიჩქარის სენსორი G45', 287: 'უკანა მარჯვენა ბორბლის სიჩქარის სენსორი G44', 290: 'უკანა მარცხენა ბორბლის სიჩქარის სენსორი G46', 778: 'საჭის კუთხის სენსორი G85',
               1130: 'ABS: რეგულირება მუდმივად ჩართულია', 1201: 'ABS-ის ჰიდრავლიკური ტუმბო V64', 1202: 'ABS-ის ელექტრომაგნიტური სარქველები', 1203: 'შემშვები სარქველი, წინა მარცხენა N101', 1204: 'გამშვები სარქველი, წინა მარცხენა N102', 1205: 'შემშვები სარქველი, წინა მარჯვენა N99',
               1206: 'გამშვები სარქველი, წინა მარჯვენა N100', 1276: 'ABS-ის ჰიდრავლიკური ტუმბო V64: წრედი', 1279: 'გრძივი აჩქარების სენსორი G251', 1423: 'განივი აჩქარების სენსორი G200', 1435: 'მუხრუჭის წნევის სენსორი 1 G201'},
    'airbag': {588: 'მძღოლის ბალიშის პიროპატრონი N95', 589: 'მგზავრის ბალიშის პიროპატრონი N131', 591: 'მძღოლის ღვედის დამჭიმი N153', 592: 'მგზავრის ღვედის დამჭიმი N154', 595: 'მძღოლის გვერდითი ბალიში N199', 596: 'მგზავრის გვერდითი ბალიში N200', 1217: 'მძღოლის გვერდითი ბალიში: წინაღობა',
               1218: 'მგზავრის გვერდითი ბალიში: წინაღობა', 1219: 'მგზავრის ბალიშის გამომრთველი', 1221: 'დაჯახების სენსორი, მძღოლის მხარე G179', 1222: 'დაჯახების სენსორი, მგზავრის მხარე G180', 1223: 'მგზავრის სავარძლის დაკავების სენსორი', 1225: 'მძღოლის თავის ბალიში', 1226: 'მგზავრის თავის ბალიში'},
    'cluster': {771: 'საწვავის დონის სენსორი G', 281: 'სიჩქარის სენსორი G22'},
    'comfort': {928: 'ცენტრალური საკეტი, მძღოლის კარი', 929: 'ცენტრალური საკეტი, მგზავრის კარი', 1331: 'მძღოლის კარის ბლოკთან კავშირი არ არის', 1332: 'მგზავრის კარის ბლოკთან კავშირი არ არის', 1333: 'უკანა მარცხენა კარის ბლოკთან კავშირი არ არის', 1334: 'უკანა მარჯვენა კარის ბლოკთან კავშირი არ არის'},
    'immobilizer': {1176: 'გასაღები: სიგნალი არ არის ან გასაღები დარეგისტრირებული არ არის', 1177: 'ძრავის ბლოკი: ადაპტაცია აკლია ან არასწორია', 1179: 'გასაღების რეგისტრაცია დაუსრულებელია'},
    'steering': {778: 'საჭის კუთხის სენსორი G85'},
    'transmission': {281: 'სიჩქარის სენსორი G22', 525: 'გადაცემათა კოლოფის ზეთის ტემპერატურა'},
}
ZONE = {'shared': '', 'comfort': 'doors', 'immobilizer': 'body'}


def title(name):
    for r, ka, z in RULES:
        if r.search(name):
            return ka, z
    return None


def apply(path):
    db = sqlite3.connect(path)
    db.execute("delete from make_ecu where src in (?,'ddt4all')", (SRC,))
    # 9.1-ის ბაზაში Chrysler-ის პასუხის მისამართი არასწორად ითვლებოდა (+8 ნაცვლად -0x280)
    db.execute("update make_ecu set resp=req-640 where src='opendbc' and make in ('Chrysler','Dodge','Jeep','RAM','Fiat') and req<2016 and resp=req+8")
    # PSA: გამათბობლები ბალიშებში და წევის ბატარეა მუხრუჭებში იყო ჩაწერილი; ზონა და სახელი კვანძის აღწერიდან
    zone = {n: z for z, ns in T.PSA_ZONE.items() for n in ns.split()}
    miss = {n for (n,) in db.execute('select distinct node from psa_ecu')} - set(zone) - {'OLVI'}      # OLVI: დანიშნულება წყაროშიც უცნობია
    assert not miss, miss
    db.executemany('update psa_ecu set zone=? where node=?', [(z, n) for n, z in {**zone, 'OLVI': 'other'}.items()])
    db.executemany('update psa_ecu set ka=? where en=?', [(k, e) for e, k in T.PSA_NAME.items()])
    # კვანძის სტანდარტული მისამართი: მუშაობს მაშინაც, როცა კონკრეტული ბლოკის აღწერა ამ მოდელისთვის არ არსებობს
    db.executescript('drop table if exists psa_diag; create table psa_diag(arch text, node text, req int, resp int, ka text, zone text, primary key(arch, node)) without rowid;'
                     'drop table if exists psa_arch; create table psa_arch(arch text, anc text, primary key(arch, anc)) without rowid;')
    ka = {n: k for n, k, _ in db.execute('select node,ka,count(*) c from psa_ecu group by 1,2 order by c')} | T.PSA_NODE
    db.executemany('insert into psa_diag values(?,?,?,?,?,?)', [(r['arch'], r['node'], int(r['req'], 16), int(r['resp'], 16), ka[r['node']], zone[r['node']]) for r in csv.DictReader(open(f'{HERE}/psa_diag.csv', encoding='utf-8'))])
    db.executemany('insert into psa_arch values(?,?)', [(r['arch'], r['ancestor']) for r in csv.DictReader(open(f'{HERE}/psa_arch.csv', encoding='utf-8'))])
    have = {(m, q, e) for m, q, e in db.execute('select make,req,ext from make_ecu')}
    rows, bad = [], []
    for r in csv.DictReader(open(f'{HERE}/units.csv', encoding='utf-8')):
        t = title(r['name'])
        if not t:
            bad.append(r['name'])
            continue
        q, p, e = int(r['req'], 16), int(r['resp'], 16), int(r['ext'], 16) if r['ext'] else None
        for mk in MAKES[r['family']]:
            if (mk, q, e) not in have:
                have.add((mk, q, e))
                rows.append((mk, q, p, e, r['kind'], *t, SRC))
    assert not bad, bad
    for mk, l in DDT:
        for q, p, ka, z in l:
            if (mk, q, None) not in have:
                have.add((mk, q, None))
                rows.append((mk, q, p, None, z, ka, z, 'ddt4all'))
    db.executemany('insert into make_ecu values(?,?,?,?,?,?,?,?)', rows)
    db.executescript('drop table if exists vag_dtc; create table vag_dtc(code int, zone text, en text, ka text, primary key(code, zone)) without rowid;')
    n = 0
    for r in csv.DictReader(open(f'{HERE}/vag_faults.csv', encoding='utf-8')):
        db.execute('insert into vag_dtc values(?,?,?,?)', (int(r['code']), ZONE.get(r['area'], r['area']), r['en'], VAG[r['area']][int(r['code'])]))
        n += 1
    db.commit()
    db.execute('analyze')
    db.commit()
    db.execute('vacuum')
    db.close()
    return len(rows), n


if __name__ == '__main__':
    print(apply(sys.argv[1]))

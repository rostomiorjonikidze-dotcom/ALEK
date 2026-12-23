import Foundation

/// ხარვეზის სახე: კოდის ტექსტიდან ან ხარვეზის ტიპის ბაიტიდან (SAE J2012-DA)
enum FaultType: Sendable {
    case open, shortGround, shortPower, low, high, intermittent, implausible, stuck, lostComm, config, inside, leak, overheat, performance, unknown

    static func of(ftb: UInt8?) -> FaultType? {
        guard let b = ftb, b != 0 else { return nil }
        switch b {
        case 0x11, 0x14: return .shortGround
        case 0x12, 0x15: return .shortPower
        case 0x13, 0x18: return .open
        case 0x16, 0x1A, 0x21, 0x23, 0x84: return .low
        case 0x17, 0x19, 0x1B, 0x22, 0x24, 0x85: return .high
        case 0x1F, 0x2F: return .intermittent
        case 0x26...0x29, 0x31...0x3F, 0x61...0x66, 0x86: return .implausible
        case 0x71...0x7C: return .stuck
        case 0x7D...0x7F: return .leak
        case 0x81...0x83, 0x87, 0x88: return .lostComm
        case 0x04, 0x41...0x49, 0x96: return .inside
        case 0x4A...0x4F, 0x51...0x5F: return .config
        case 0x4B, 0x98: return .overheat
        case 0x91...0x95, 0x97: return .performance
        default: return nil
        }
    }

    static func of(text en: String) -> FaultType {
        let l = " " + en.lowercased() + " "
        func h(_ p: String) -> Bool { l.range(of: p, options: .regularExpression) != nil }
        if h("lost communication|no communication|missing message|not received|invalid data received|bus off|no signal from|no can ") { return .lostComm }
        if h("short(ed)?( circuit)? to (ground|gnd|minus|mass)|ground short") { return .shortGround }
        if h("short(ed)?( circuit)? to (battery|power|plus|b\\+|voltage|supply)") { return .shortPower }
        if h("not (programmed|configured|learned|calibrated|coded|initiali)|configuration|calibration|incompatib|mismatch|variant|coding") { return .config }
        if h("intermittent|erratic") { return .intermittent }
        if h("circuit[ /]*open|open[ -]circuit|circuit is open|interrupt|disconnected| open load") { return .open }
        if h("stuck|jammed|blocked|seized|mechanical") { return .stuck }
        if h("leak") { return .leak }
        if h("over ?temp|overheat|too hot") { return .overheat }
        if h("circuit low|low (voltage|input|signal)|voltage (too )?low|signal low|too low|\\blow\\b *$|low \\(") { return .low }
        if h("circuit high|high (voltage|input|signal)|voltage (too )?high|signal high|too high|\\bhigh\\b *$|high \\(") { return .high }
        if h("range|performance|rationality|plausib|correlation|invalid|incorrect|slow response") { return .implausible }
        if h("internal|eeprom|\\brom\\b|\\bram\\b|memory|checksum|processor") { return .inside }
        return .unknown
    }

    var titleKA: String {
        switch self {
        case .open: return "წრედი გაწყვეტილია"
        case .shortGround: return "მოკლე ჩართვა მასაზე"
        case .shortPower: return "მოკლე ჩართვა კვებაზე"
        case .low: return "სიგნალი დაბალია"
        case .high: return "სიგნალი მაღალია"
        case .intermittent: return "კონტაქტი წყვეტილია"
        case .implausible: return "ჩვენება არალოგიკურია"
        case .stuck: return "მექანიკურად გაჭედილია"
        case .lostComm: return "კავშირი დაიკარგა"
        case .config: return "დაპროგრამება ან კალიბრაცია სჭირდება"
        case .inside: return "შიდა ხარვეზი"
        case .leak: return "გაჟონვა"
        case .overheat: return "გადახურება"
        case .performance: return "ნორმალურად ვერ მუშაობს"
        case .unknown: return "ხარვეზი"
        }
    }
    var electrical: Bool { [.open, .shortGround, .shortPower, .low, .high, .intermittent].contains(self) }
}

/// დეტალის ტიპი განსაზღვრავს, როგორ მოწმდება ის რეალურად
enum PartKind: Sendable { case ntc, sensor5v, hall, wheel, oxygen, heater, smart, piezo, solenoid, motor, coil, injector, glow, squib, lamp, relay, switchPart, module, power, ground, ref5, battery, tyre, leakPart, other }

struct Component: Sendable {
    let ka: String, kind: PartKind
    /// ცოცხალი პარამეტრი, რომელიც ამ დეტალს ეხება
    var live: String? = nil

    /// რიგი მნიშვნელოვანია: ზუსტი ნიმუში ზოგადზე წინ დგას
    private static let rules: [(NSRegularExpression, Component)] = [
        ("oil supply solenoid|multi-?air", "სარქვლების მართვის მოდული (MultiAir)", .solenoid, nil),
        ("(o2|oxygen|lambda|air/?-?fuel( ratio)?|ho2s|exhaust gas) ?(sensor)?.*heater|heater.*(o2|oxygen|lambda|ho2s)", "ჟანგბადის სენსორის გამათბობელი", .heater, nil),
        ("\\bnox\\b", "NOx სენსორი", .smart, nil),
        ("\\bo2\\b|oxygen|lambda|ho2s|air/?-?fuel (ratio )?sensor|a/f sensor", "ჟანგბადის სენსორი", .oxygen, nil),
        ("mass (or volume )?air ?flow|air mass|air ?flow (sensor|meter)|\\bmaf\\b", "ჰაერის ხარჯმზომი (MAF)", .sensor5v, "MAF"),
        ("(coolant|engine) temperature|\\bect\\b", "ძრავის ტემპერატურის სენსორი", .ntc, "ECT"),
        ("(intake|charge|manifold|inlet) air temp|\\biat\\b", "შემავალი ჰაერის ტემპერატურის სენსორი", .ntc, "IAT"),
        ("(ambient|outside|exterior)( air)? temp", "გარე ტემპერატურის სენსორი", .ntc, "AAT"),
        ("exhaust (gas )?temp|\\begt\\b", "გამონაბოლქვის ტემპერატურის სენსორი", .ntc, nil),
        ("oil temp", "ზეთის ტემპერატურის სენსორი", .ntc, "EOT"),
        ("fuel temp", "საწვავის ტემპერატურის სენსორი", .ntc, nil),
        ("fluid temp", "კოლოფის სითხის ტემპერატურის სენსორი", .ntc, nil),
        ("evaporator|cabin temp|in-?car temp|interior temp|sunload|solar", "კლიმატის სენსორი", .ntc, nil),
        ("differential pressure|particulate.*pressure|dpf.*pressure", "ჭვარტლის ფილტრის წნევის სენსორი", .sensor5v, "DPF1_DP"),
        ("fuel tank pressure", "საწვავის ავზის წნევის სენსორი", .sensor5v, nil),
        ("rail pressure sensor|fuel (rail )?pressure sensor", "საწვავის წნევის სენსორი", .sensor5v, "FRP"),
        ("oil pressure (sensor|switch)", "ზეთის წნევის სენსორი", .sensor5v, nil),
        ("(boost|charge|turbo\\w*).*pressure.*sensor|(boost|charge) pressure sensor", "დაბერვის წნევის სენსორი", .sensor5v, "MAP"),
        ("manifold (absolute )?pressure|\\bmap\\b", "კოლექტორის წნევის სენსორი (MAP)", .sensor5v, "MAP"),
        ("baro", "ატმოსფერული წნევის სენსორი", .sensor5v, "BARO"),
        ("refrigerant|a/c.*pressure|air condition.*pressure", "კონდიციონერის წნევის სენსორი", .sensor5v, nil),
        ("t[iy]re|tpms|wheel electronic", "საბურავის წნევის სენსორი", .tyre, nil),
        ("brake.*pressure|master cylinder pressure", "მუხრუჭის წნევის სენსორი", .sensor5v, nil),
        ("wheel.*speed|speed.*wheel|\\bwss\\b", "ბორბლის სიჩქარის სენსორი", .wheel, nil),
        ("vehicle speed|\\bvss\\b", "სიჩქარის სენსორი", .hall, "VSS"),
        ("steering (wheel )?(angle|position)", "საჭის მობრუნების სენსორი", .smart, nil),
        ("yaw|lateral accel|longitudinal accel|acceleration sensor", "მობრუნების სენსორი (ESP)", .smart, nil),
        ("throttle actuator|electronic throttle|throttle.*(motor|control)|\\betc\\b", "დროსელის კვანძი", .motor, nil),
        ("throttle.*(position|sensor|switch)|\\btps\\b", "დროსელის მდებარეობის სენსორი", .sensor5v, "TP"),
        ("(accelerator )?pedal.*(position|sensor|switch)|accelerator|\\bapps?\\b", "გაზის პედლის სენსორი", .sensor5v, "APP_D"),
        ("crank(shaft)? (position|sensor)|\\bckp\\b|engine speed (sensor|input)", "მუხლა ლილვის სენსორი", .hall, "RPM"),
        ("cam(shaft)?.*(actuator|solenoid|control|timing)|\\bvvt\\b|\\bvct\\b|variable valve", "ფაზარეგულატორი", .solenoid, nil),
        ("cam(shaft)? (position|sensor)|\\bcmp\\b", "გამანაწილებელი ლილვის სენსორი", .hall, nil),
        ("knock", "დეტონაციის სენსორი", .piezo, nil),
        ("(input|turbine|output|intermediate).*speed", "კოლოფის სიჩქარის სენსორი", .hall, nil),
        ("fuel level|fuel gauge", "საწვავის დონის სენსორი", .sensor5v, "FLI"),
        ("glow", "სანთელი დიზელისთვის", .glow, nil),
        ("injector|injection valve", "ინჟექტორი", .injector, nil),
        ("ignition coil|coil.*(primary|secondary|driver|circuit)", "ანთების კოჭა", .coil, nil),
        ("fuel pump", "საწვავის ტუმბო", .motor, nil),
        ("cooling fan|radiator fan|fan (control|motor|relay|speed)|engine fan", "გაგრილების ვენტილატორი", .motor, nil),
        ("coolant pump|water pump", "გაგრილების ტუმბო", .motor, nil),
        ("\\begr\\b|exhaust gas recirc", "EGR სარქველი", .motor, "EGR_ERR"),
        ("wastegate|\\bvgt\\b|\\bvnt\\b|vane|boost (control|pressure control)|supercharger|turbocharger|turbine.*(actuator|control)", "ტურბოს მართვა", .solenoid, nil),
        ("purge", "საწვავის ორთქლის სარქველი", .solenoid, nil),
        ("vent (valve|solenoid|control)", "ავზის ვენტილაციის სარქველი", .solenoid, nil),
        ("rail pressure|fuel pressure regulator|metering|fuel (volume|quantity) (regulator|control)", "საწვავის წნევის რეგულატორი", .solenoid, nil),
        ("reductant|adblue|\\bdef\\b|\\bscr\\b|urea", "AdBlue სისტემა", .smart, nil),
        ("torque converter|\\btcc\\b", "ჰიდროტრანსფორმატორის გადაბმულობა", .solenoid, nil),
        ("(shift|pressure control|gear|clutch|transmission).*(solenoid|valve)|solenoid.*(shift|gear)", "კოლოფის ელექტრომაგნიტური სარქველი", .solenoid, nil),
        ("transmission range|gear ?(shift|select|lever)|\\bprndl?\\b|neutral.*switch", "სელექტორის მდებარეობის სენსორი", .switchPart, nil),
        ("squib|air ?bag|deploy|inflator|curtain|pretension|seat ?belt|restraint|occupant|crash|impact sensor|satellite", "უსაფრთხოების ბალიშების წრედი", .squib, nil),
        ("(abs|return|brake|hydraulic|recirculation).*pump", "ABS-ის ტუმბო", .motor, nil),
        ("(abs|inlet|outlet|isolation|brake).*(valve|solenoid)", "ABS-ის სარქველი", .solenoid, nil),
        ("brake (light|lamp|pedal|switch)|stop ?(light|lamp)", "მუხრუჭის პედლის ჩამრთველი", .switchPart, nil),
        ("park(ing)? brake", "სადგომი მუხრუჭი", .motor, nil),
        ("blend|mode door|recirc|air (door|flap)|temperature door|temp.*door|flap", "კლიმატის ფარდის ძრავა", .motor, nil),
        ("blower|interior fan|ventilation fan", "სალონის ვენტილატორი", .motor, nil),
        ("window", "შუშის ამწე", .motor, nil), ("mirror", "სარკე", .motor, nil), ("wiper|washer", "მინის საწმენდი", .motor, nil),
        ("door|latch|lock actuator|liftgate|decklid|trunk|tailgate|hood ajar", "კარის საკეტი", .switchPart, nil),
        ("seat.*heat|heated", "გათბობის ელემენტი", .heater, nil), ("seat", "სავარძლის მექანიზმი", .motor, nil),
        ("lamp|light|bulb|\\bled\\b|turn signal|indicator|beam", "განათების წრედი", .lamp, nil),
        ("immobili|transponder|key (not|fob|less)|ignition key|\\bskim\\b|theft|security", "იმობილაიზერი ან გასაღები", .module, nil),
        ("starter", "სტარტერი", .relay, nil), ("generator|alternator", "გენერატორი", .power, "VPWR"),
        ("(cell|hybrid|traction|high voltage).*(battery|voltage)|battery (pack|energy|module)", "მაღალი ძაბვის ბატარეა", .battery, nil),
        ("inverter|drive motor|traction motor", "ელექტროძრავის მართვა", .module, nil),
        ("camera|radar|lidar|blind spot|park(ing)? (assist|aid)|ultrasonic", "დახმარების სისტემის სენსორი", .smart, nil),
        ("antenna|speaker|radio|amplifier|audio|display|microphone", "მულტიმედიის წრედი", .other, nil),
        ("sensor (reference|supply)|reference voltage|5 ?-?v(olt)?\\b", "სენსორების 5-ვოლტიანი კვება", .ref5, nil),
        ("battery|system voltage|supply voltage|power supply|ignition voltage|\\bkl\\.? ?(15|30)", "ბლოკის კვება", .power, "VPWR"),
        ("relay", "რელე", .relay, nil), ("ground", "მასის შეერთება", .ground, nil),
        ("clutch", "გადაბმულობა", .solenoid, nil),
        ("horn", "საყვირი", .relay, nil),
        ("switch|button", "ჩამრთველი", .switchPart, nil),
        ("solenoid|valve", "ელექტრომაგნიტური სარქველი", .solenoid, nil),
        ("control (module|unit)|\\b(ecu|ecm|pcm|tcm|bcm|ebcm)\\b|processor|eeprom|memory|checksum|\\bram\\b|\\brom\\b|internal", "მართვის ბლოკი", .module, nil),
        ("motor|actuator|pump", "ელექტროძრავა", .motor, nil),
        ("temperature", "ტემპერატურის სენსორი", .ntc, nil), ("pressure", "წნევის სენსორი", .sensor5v, nil), ("sensor", "სენსორი", .sensor5v, nil)
    ].map { p, k, t, l in (try! NSRegularExpression(pattern: p, options: .caseInsensitive), Component(ka: k, kind: t, live: l)) }

    static func of(_ en: String) -> Component? {
        guard !en.isEmpty else { return nil }
        let r = NSRange(en.startIndex..., in: en)
        return rules.first { $0.0.firstMatch(in: en, range: r) != nil }?.1
    }

    /// შემოწმების ნაბიჯები: რა გავზომოთ და რას ნიშნავს პასუხი
    func steps(_ t: FaultType) -> [String] {
        if t == .config { return ["შეამოწმე, ბლოკი ან ბატარეა ხომ არ შეცვლილა.", "სჭირდება ქარხნული პროგრამირება ან კალიბრაცია. ამ აპით ეს ვერ გაკეთდება."] }
        switch kind {
        case .ntc:
            switch t {
            case .open, .high, .shortPower: return ["გათიშე სენსორის კონექტორი და მისი ორი კონტაქტი მავთულით შეაერთე.", "ნახე ცოცხალი ჩვენება. თუ ტემპერატურა მაქსიმუმზე ავიდა, სადენი კარგია და შესაცვლელია სენსორი. თუ არ შეიცვალა, გაწყვეტილია სადენი."]
            case .low, .shortGround: return ["გათიშე სენსორის კონექტორი და ნახე ცოცხალი ჩვენება.", "თუ ჩვენება −40 °C-ზე ჩამოვიდა, შესაცვლელია სენსორი. თუ არ შეიცვალა, სადენი მასას ეხება."]
            default: return ["ცივ ძრავაზე, ღამის დგომის შემდეგ, ჩვენება გარე ტემპერატურას შეადარე. სხვაობა 5 °C-მდე ნორმაა.", "კონექტორი შეარხიე და უყურე ცოცხალ ჩვენებას. თუ ხტუნავს, ხარვეზი კონტაქტშია."]
            }
        case .sensor5v: return ["გათიშულ კონექტორზე, ჩართული ანთებით, გაზომე კვება (დაახლოებით 5 ვ, ზოგ სენსორზე 12 ვ) და მასა.", "თუ კვება ან მასა არ არის, ხარვეზი სადენშია. თუ ორივე სწორია, სავარაუდოდ სენსორია გაფუჭებული."]
        case .hall: return ["შეამოწმე კონექტორი: ზეთი, ჟანგი ან მოშვებული კონტაქტი.", "გაზომე კვება და მასა. თუ სწორია, შეამოწმე სიგნალი ტრიალის დროს ოსცილოსკოპით ან ცოცხალ მონაცემში.", "თუ ახალი სენსორით შეცდომა მეორდება, შეამოწმე დაკბილული რგოლი."]
        case .wheel: return ["შეამოწმე სენსორის სადენი ბორბალთან: აქ ის ყველაზე ხშირად წყდება.", "გაწმინდე სენსორი და დაკბილული ან მაგნიტური რგოლი. შეამოწმე საკისრის ღრეჩო.", "ნელა იარე და შეადარე ოთხი ბორბლის სიჩქარე ცოცხალ მონაცემში: გაუმართავი ნულს აჩვენებს ან ხტუნავს."]
        case .oxygen: return ["ჯერ შეამოწმე გამონაბოლქვის გაჟონვა სენსორის წინ.", "გამთბარ ძრავაზე უყურე ძაბვას: პირველი სენსორი სწრაფად უნდა იცვლებოდეს. თუ ერთ ადგილზე დგას, შესაცვლელია.", "შეამოწმე კონექტორი და სადენი: ხშირად გამონაბოლქვზე დნება."]
        case .heater: return ["შეამოწმე გათბობის დამცველი: ხშირად ის რამდენიმე სენსორს ერთად კვებავს.", "გაზომე გამათბობლის წინაღობა. უსასრულო წინაღობა ნიშნავს, რომ გადამწვარია და შესაცვლელია."]
        case .smart: return ["შეამოწმე სენსორის კვება, მასა და კონექტორი.", "თუ სწორია, შესაცვლელია თვითონ სენსორი. ახალს ხშირად კალიბრაცია სჭირდება."]
        case .piezo: return ["შეამოწმე კონექტორი და სენსორის ჭანჭიკის მოჭერა: მომენტი ქარხნული უნდა იყოს.", "თუ წრედი მთელია, შეცვალე სენსორი."]
        case .solenoid: return ["გაზომე კვება კონექტორზე: ჩართული ანთებით დაახლოებით 12 ვ.", "გაზომე კოჭის წინაღობა. უსასრულო ნიშნავს გაწყვეტილ კოჭას, თითქმის ნული — მოკლე ჩართვას: დეტალი შესაცვლელია.", "თუ ორივე სწორია, შეამოწმე მართვის სადენი ბლოკამდე."]
        case .motor: return ["შეამოწმე დამცველი, რელე და კონექტორი.", "დეტალს პირდაპირ მიაწოდე კვება, თუ სქემა ამის საშუალებას იძლევა. თუ არ ტრიალებს, გაფუჭებულია.", "შეამოწმე, მექანიკურად ხომ არ არის გაჭედილი."]
        case .coil: return ["კოჭა მეზობელ ცილინდრზე გადაიტანე და შეცდომა თავიდან წაიკითხე. თუ კოდიც გადავიდა, შესაცვლელია კოჭა.", "თუ არ გადავიდა, შეამოწმე კონექტორის კვება (12 ვ) და მართვის სადენი."]
        case .injector: return ["ინჟექტორის კონექტორი შეამოწმე და გაზომე კოჭის წინაღობა: ყველა ცილინდრზე ერთნაირი უნდა იყოს.", "თუ წინაღობა სწორია, შეამოწმე სადენი ბლოკამდე. მაღალი ძაბვის გამო მომუშავე ძრავაზე კონექტორს ნუ გათიშავ."]
        case .glow: return ["გაზომე თითოეული სანთლის წინაღობა: გამართული დაახლოებით 0.5–2 ომს აჩვენებს, გადამწვარი — უსასრულოს.", "თუ სანთლები კარგია, შეამოწმე მათი რელე და დამცველი."]
        case .squib: return ["ჯერ მოხსენი ბატარეის მინუსი და დაიცადე 10 წუთი.", "შეამოწმე სავარძლის ქვეშ ყვითელი კონექტორები, მძღოლის ბალიშზე კი — საჭის ქვეშ სპირალური კაბელი.", "ბალიშის წრედი ჩვეულებრივი ომმეტრით არ გაზომო: შეიძლება ამოქმედდეს."]
        case .lamp: return ["შეამოწმე ნათურა და მისი ბუდე.", "შეამოწმე დამცველი და ამ ფარის მასის სადენი."]
        case .relay: return ["რელე იმავე ტიპის მეზობელი რელეთი შეცვალე და სცადე.", "შეამოწმე დამცველი და რელეს მართვის სადენი."]
        case .switchPart: return ["ჩამრთველს დააჭირე და უყურე ცოცხალ მონაცემს: მდგომარეობა უნდა იცვლებოდეს.", "თუ არ იცვლება, შეამოწმე კონექტორი, შემდეგ თვითონ ჩამრთველი."]
        case .module: return ["შეამოწმე ბლოკის დამცველები, კვება და მასა დატვირთვით.", "შეცდომა წაშალე. თუ გამართული კვებით მაშინვე დაბრუნდა, ბლოკი სპეციალისტმა უნდა შეამოწმოს."]
        case .power: return ["შეამოწმე ბატარეის კლემები და მასის სადენი: მოჭერილი და სუფთა უნდა იყოს.", "გაზომე ბატარეა: ძრავა გამორთული — 12.4 ვ ან მეტი, ჩართული — დაახლოებით 13.5–14.8 ვ."]
        case .ground: return ["მასის კონტაქტი მოხსენი, გაწმინდე და მოუჭირე.", "დატვირთვით გაზომე ძაბვის ვარდნა მასაზე: 0.1 ვ-ზე ნაკლები უნდა იყოს."]
        case .ref5: return ["სენსორები სათითაოდ გათიშე და უყურე 5-ვოლტიან ხაზს. რომლის გათიშვითაც კვება აღდგება, ის სენსორია დაზიანებული.", "თუ ყველა გათიშულია და კვება მაინც არ არის, შეამოწმე სადენი და ბლოკი."]
        case .battery: return ["მაღალი ძაბვის ნაწილებს ნუ შეეხები.", "ბატარეის უჯრედების ძაბვა და ტემპერატურა სერტიფიცირებულმა ხელოსანმა უნდა შეამოწმოს."]
        case .tyre: return ["შეამოწმე წნევა ყველა საბურავში.", "თუ წნევა სწორია, სენსორის ბატარეა დამჯდარია: სენსორი იცვლება და მანქანაში ირეგისტრირება."]
        case .leakPart, .other: return ["შეამოწმე კონექტორი, სადენი და დამცველი.", "შეცდომა წაშალე და ნახე, რა პირობებში ბრუნდება."]
        }
    }
}

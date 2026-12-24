import Foundation

/// ხარვეზების ცოდნა. ზღვრები საყოველთაო სასერვისო ნორმებია. რეალურმა ჩანაწერებმა (tools/lab: drives) დაამატა მხოლოდ სიფრთხილის წესები: რამდენი ჩვენებაა საჭირო და რომელი ჩვენებაა არალოგიკური.
public enum Faults {
    static let all: [(Facts) -> [Draft]] = [power, network, reference, overheat, thermostat, oil, mixture, misfire, timing, shafts, variableTiming, catalyst, oxygen, evap, egr, boost, soot, rail, glow, throttle, pedal, idle, adblue, gearbox, wheels, hybrid, immobilizer]

    public static func nth(_ n: Int) -> String { n == 1 ? "1-ლი" : "მე-\(n)" }

    // MARK: კვება და ქსელი

    static func power(_ f: Facts) -> [Draft] {
        var out: [Draft] = []
        // ბლოკის საკუთარი ვოლტმეტრი; ძველ მანქანას ის არ აქვს და მაშინ ადაპტერი ზომავს
        let own = f.s.any("VPWR") != nil, key = own ? "VPWR" : "VBAT", by = own ? "" : " (ადაპტერის გაზომვით)"
        // სტარტერის ბრუნვისას ძაბვა წამით ეცემა: ბატარეას საუკეთესო ჩვენება აფასებს, ჩაქრობა-დაქოქვის ერთი წამი კი არ ითვლება
        let off = f.s[key, .off].flatMap { f.running && $0.n < 3 ? nil : $0.max } ?? (f.running ? nil : f.r.voltage)
        let idle = f.s[key, .idle], high = f.s[key, .high] ?? f.s[key, .drive]
        // ჩართვიდან პირველ წამებში გენერატორი დამუხტვას თანდათან იწყებს
        let settled = f.s.any("RUNTM", [.high, .drive, .idle]).map { $0.max >= 60 } ?? true
        let low = f.find("P0560", "P0562", "P2503", "P2504") + f.text("(battery|system|supply|ignition).{0,20}(voltage).{0,12}low|low (battery|system|supply) voltage|under ?voltage").filter { $0.code != "P0562" }
        let gen = f.find("P0620-P0626", "P0A8D") + f.text("generator|alternator").filter { !($0.code >= "P0620" && $0.code <= "P0626") && !$0.en.lowercased().contains("starter") }

        // დამუხტვა: მხოლოდ მომუშავე ძრავაზე ჩანს. „ჭკვიანი“ გენერატორი ზოგჯერ 12.5 ვოლტამდე ეშვება და ეს ნორმაა
        var g = Draft("charging", "გენერატორი ბატარეას არ მუხტავს", drive: .stop, steps: ["მომუშავე ძრავაზე გაზომე ბატარეის ძაბვა ტესტერით: უნდა იყოს დაახლოებით 13.5–14.8 ვ.", "შეამოწმე გენერატორის ღვედი და მისი დამჭიმი.", "თუ ღვედი კარგია, შეამოწმე გენერატორის სქელი სადენი და დამცველი, შემდეგ თვითონ გენერატორი."], fix: "შეაკეთე ან შეცვალე გენერატორი. სანამ არ მუხტავს, მანქანა მალე გაჩერდება.", others: ["გენერატორის ღვედი", "გენერატორის სქელი სადენი ან დამცველი", "ძაბვის რეგულატორი"], root: 2)
        g.codes(gen)
        let vs = [idle, high].compactMap { $0 }.filter { $0.n >= 2 }
        if let best = vs.map(\.max).max(), settled || best > 13.3 {
            let t = "ძრავა მუშაობს, ძაბვა კი მხოლოდ \(num(best, 1)) ვ-ია\(by) (ნორმა 13.5–14.8 ვ)"
            if best < 12.35, vs.reduce(0, { $0 + $1.n }) >= 4 { if own { g.prove(.sensor, t) } else { g.add(.sensor, 4, t) } }
            else if best < 13.0 { if !gen.isEmpty || !low.isEmpty { g.add(.sensor, 2, t) } }
            else if best > 13.3 { g.add(.sensor, -3, "ახლა დამუხტვა ნორმაშია: \(num(best, 1)) ვ") }
            if best < 13.0, !low.isEmpty { g.codes(low) }
        }
        if settled, let i = idle, let h = high, i.n >= 2, h.n >= 2, i.max < 12.4, h.mean > 13.4 { g.c.title = "გენერატორი დაბალ ბრუნზე არ მუხტავს"; g.c.drive = .careful; g.add(.sensor, 4, "უქმ სვლაზე \(num(i.mean, 1)) ვ, აწეულ ბრუნზე \(num(h.mean, 1)) ვ") }
        if g.decisive || g.c.level > .check || !g.c.codes.isEmpty || g.score >= 4 { g.effects(low); g.effects(f.text("lost communication")); out.append(g) }

        var b = Draft("battery", "ბატარეა დამჯდარია ან ცუდად არის შეერთებული", steps: ["შეამოწმე კლემები: მოჭერილი და სუფთა უნდა იყოს.", "დამუხტე ბატარეა, წაშალე შეცდომები და თავიდან შეამოწმე.", "თუ დამუხტული ბატარეა მალე ჯდება, შეამოწმე მისი ტევადობა და დენის გაჟონვა დგომისას."], fix: "დამუხტე ან შეცვალე ბატარეა. სხვა ნაწილს მანამდე ნუ შეცვლი: დაბალი ძაბვა ყალბ შეცდომებს იწვევს.", others: ["მოშვებული ან დაჟანგული კლემა", "გენერატორი სუსტად მუხტავს", "დენის გაჟონვა დგომისას"], root: 2)
        if !out.contains(where: { $0.decisive }) {
            b.codes(low, 2)
            if let v = off {
                if v < 11.8 { b.prove(.sensor, "ძრავა გამორთულია, ძაბვა \(num(v, 1)) ვ-ია (ნორმა 12.4 ვ ან მეტი)") }
                else if v < 12.1 { b.add(.sensor, low.isEmpty ? 1 : 2, "ძრავა გამორთულია, ძაბვა \(num(v, 1)) ვ-ია: ბატარეა ნახევრად დამჯდარია") }
                else if v >= 12.4 { b.add(.sensor, -2, "ახლა ბატარეის ძაბვა ნორმაშია: \(num(v, 1)) ვ") }
            }
            if vs.map(\.mean).max() ?? 0 > 13.3 { b.add(.sensor, -1, "ახლა დამუხტვა ნორმაშია") }
            if b.score > 0 { if b.decisive || b.score >= 3 { b.effects(f.text("lost communication")) } else { b.root = 0 }; out.append(b) }
        }
        var h = Draft("overcharge", "დამუხტვის ძაბვა ზედმეტად მაღალია", drive: .stop, steps: ["მომუშავე ძრავაზე გაზომე ბატარეის ძაბვა ტესტერით.", "თუ 15.5 ვ-ს სცდება, შესაცვლელია გენერატორის ძაბვის რეგულატორი."], fix: "შეცვალე ძაბვის რეგულატორი, სანამ ბლოკები დაზიანდება.", others: ["ძაბვის რეგულატორი", "გენერატორის მასის ცუდი კონტაქტი"], root: 2)
        h.codes(f.find("P0563") + f.text("(battery|system|supply).{0,20}voltage.{0,12}high|over ?voltage").filter { $0.code != "P0563" && !["battery", "transmission"].contains($0.zone) }, 2)
        if let m = vs.map(\.mean).max() { if own { h.prove(.sensor, "ძრავა მუშაობს, ძაბვა \(num(m, 1)) ვ-ია (ნორმა 13.5–14.8 ვ)", when: m > 15.5) } else { h.add(.sensor, 4, "ძრავა მუშაობს, ძაბვა \(num(m, 1)) ვ-ია\(by) (ნორმა 13.5–14.8 ვ)", when: m > 15.5) }; h.add(.sensor, -2, "ახლა ძაბვა ნორმაშია: \(num(m, 1)) ვ", when: m < 14.9) }
        if h.score > 0 { if !h.decisive { h.root = 0; h.c.drive = .careful }; out.append(h) }
        return out
    }

    private static let targets: [(String, String, String)] = [
        ("anti-?lock|\\babs\\b|brake|vehicle dynamics|stability", "brakes", "ABS"), ("\\btcm\\b|transmission", "transmission", "კოლოფის"), ("ecm|pcm|engine control", "engine", "ძრავის"),
        ("restraint|air ?bag|occupant", "airbag", "ბალიშების"), ("instrument|cluster", "cluster", "პანელის"), ("steering", "steering", "საჭის"), ("body control|\\bbcm\\b|\\bbsi\\b|gateway", "body", "კუზოვის"),
        ("hvac|climate|air condition", "climate", "კლიმატის")
    ]

    static func network(_ f: Facts) -> [Draft] {
        let lost = f.codes.filter { $0.code.hasPrefix("U01") || $0.code.hasPrefix("U02") || $0.type == .lostComm }
        guard !lost.isEmpty else { return [] }
        var by: [String: (name: String, codes: [Facts.Code])] = [:], other: [Facts.Code] = []
        for c in lost {
            if let t = targets.first(where: { c.en.range(of: $0.0, options: [.regularExpression, .caseInsensitive]) != nil }), t.1 != c.zone { by[t.1, default: (t.2, [])].codes.append(c) } else { other.append(c) }
        }
        var out: [Draft] = []
        let names = Set(lost.map { $0.en.lowercased() }), live = lost.filter(\.live)
        let gone = by.filter { z, _ in !f.r.modules.contains { $0.zone == z && $0.reachable && !$0.isSecondary } }
        // ერთი და იმავე ბლოკის დაკარგვას სხვები აფიქსირებენ და ის ახლაც დუმს
        for (z, v) in by.sorted(by: { $0.key < $1.key }) {
            var d = Draft("lost-" + z, "\(v.name) ბლოკი ქსელში არ ჩანს ან კავშირს კარგავს", steps: ["შეამოწმე \(v.name) ბლოკის დამცველები.", "ბლოკის კონექტორზე გაზომე კვება და მასა. მოძებნე ჟანგი და წყალი.", "თუ კვება სწორია, შეამოწმე CAN-ის ორი სადენი ამ ბლოკამდე."], fix: "აღადგინე კვება, მასა ან სადენი. ბლოკს მხოლოდ ამის შემდეგ შეცვლი.", others: ["დამცველი ან კვება", "დაჟანგული კონექტორი", "CAN-ის სადენი", "თვითონ ბლოკი"])
            d.codes(v.codes, 2)
            let who = Set(v.codes.map(\.module))
            d.add(.network, 2, "კავშირის დაკარგვას \(who.count) სხვადასხვა ბლოკი აფიქსირებს", when: who.count > 1)
            if gone[z] != nil { d.add(.network, 3, "ეს ბლოკი ახლა ჩვენს მოთხოვნასაც არ პასუხობს") } else { d.add(.network, -1, "ახლა ბლოკი პასუხობს: კავშირი დროებით წყდებოდა"); d.c.title = "\(v.name) ბლოკთან კავშირი წყდებოდა" }
            out.append(d)
        }
        if names.count >= 3, live.count >= 3, by.count + (other.isEmpty ? 0 : 1) >= 2 {
            var d = Draft("bus", "ბლოკებს შორის კავშირი ირღვევა (CAN ქსელი ან კვება)", steps: ["ჯერ შეამოწმე ბატარეა, კლემები და მასის სადენები.", "გათიშული ბატარეით გაზომე წინაღობა კონექტორის მე-6 და მე-14 კონტაქტებს შორის: დაახლოებით 60 ომი უნდა იყოს.", "120 ომი ნიშნავს გაწყვეტილ ქსელს, თითქმის ნული — მოკლე ჩართვას. მაშინ ბლოკები სათითაოდ გათიშე."], fix: "მოძებნე საერთო მიზეზი. ბლოკებს სათითაოდ ნუ შეცვლი.", others: ["ბატარეა ან კლემა", "მასის სადენი", "CAN-ის სადენი", "ერთი ბლოკი, რომელიც ქსელს აფერხებს"], root: 1)
            d.codes(live, 2)
            d.add(.network, 3, "კავშირის \(names.count) სხვადასხვა შეცდომა ერთდროულად")
            d.add(.network, 1, "ახლა \(gone.count) ბლოკი არ პასუხობს", when: gone.count > 1)
            out.append(d)
        }
        return out
    }

    static func reference(_ f: Facts) -> [Draft] {
        let ref = f.find("P0641-P0643", "P0651-P0653", "P0697-P0699", "P06A3-P06A5")
        let low = f.codes.filter { c in c.live && !ref.contains { $0.full == c.full } && Component.of(c.en)?.kind == .sensor5v && [.low, .open, .shortGround].contains(c.type) && ["engine", "transmission"].contains(c.zone) }
        let parts = Set(low.compactMap { Component.of($0.en)?.ka })
        guard !ref.isEmpty || parts.count >= 3 else { return [] }
        var d = Draft("ref5", "სენსორების საერთო 5-ვოლტიანი კვება დარღვეულია", steps: ["სენსორის გათიშულ კონექტორზე, ჩართული ანთებით, გაზომე კვება: უნდა იყოს დაახლოებით 5 ვ.", "სენსორები სათითაოდ გათიშე. რომლის გათიშვითაც კვება აღდგება, ის არის დაზიანებული.", "თუ ყველა გათიშულია და კვება მაინც არ არის, შეამოწმე სადენი ბლოკამდე."], fix: "შეცვალე ის სენსორი ან სადენი, რომელიც კვებას ამოკლებს.", others: ["ერთი მოკლედ ჩართული სენსორი", "გადახეხილი სადენი", "ძრავის მართვის ბლოკი"], root: 1)
        d.codes(ref, 4)
        d.add(.code, 3, "ერთდროულად დაბალ სიგნალს \(parts.count) სხვადასხვა სენსორი აჩვენებს: \(parts.sorted().joined(separator: ", "))", when: parts.count >= 2)
        d.effects(low)
        return [d]
    }

    // MARK: ტემპერატურა და ზეთი

    static func overheat(_ f: Facts) -> [Draft] {
        var d = Draft("overheat", "ძრავა ხურდება", drive: .stop, steps: ["გამორთე ძრავა და დაელოდე გაგრილებას. ცხელ სისტემას თავსახურს ნუ მოხსნი.", "შეამოწმე ანტიფრიზის დონე და გაჟონვა.", "შეამოწმე, ირთვება თუ არა ვენტილატორი, შემდეგ თერმოსტატი და წყლის ტუმბო."], fix: "იპოვე გადახურების მიზეზი, სანამ ძრავას კვლავ ჩართავ: შეიძლება ცილინდრების თავი დაზიანდეს.", others: ["ანტიფრიზის დაბალი დონე", "ვენტილატორი", "თერმოსტატი", "წყლის ტუმბო"])
        d.codes(f.find("P0217", "P1217", "P00B7", "P2560") + f.text("(engine|coolant).{0,20}(over ?heat|over ?temp|too hot|too high)").filter { !$0.code.hasPrefix("P0217") && !$0.en.lowercased().contains("sensor") && !$0.en.lowercased().contains("circuit") })
        let short = !f.find("P0117", "P0115").isEmpty
        if let t = f.s.any("ECT"), !short, t.last < 138 {
            if t.last >= 118 { d.prove(.sensor, "გამაგრილებელი სითხე ახლა \(num(t.last)) °C-ია") } else if t.last >= 112 { d.add(.sensor, 3, "გამაგრილებელი სითხე ახლა \(num(t.last)) °C-ია: მაღალია") }
            else if t.last < 105 { d.add(.sensor, -1, "ახლა ტემპერატურა ნორმაშია: \(num(t.last)) °C") }
        }
        if let z = f.frozen["ECT"], !short, (116..<138).contains(z) { d.add(.freeze, 3, "შეცდომის მომენტში სითხე \(num(z)) °C იყო") }
        guard d.score > 0 else { return [] }
        let fan = f.find("P0480-P0485", "P0691-P0696") + f.text("(cooling|radiator|engine) fan").filter { !$0.code.hasPrefix("P048") && !$0.code.hasPrefix("P069") }
        if !fan.isEmpty { d.c.title = "ძრავა ხურდება: ვენტილატორი არ მუშაობს სწორად"; d.codes(fan, 3); d.c.fix = "შეამოწმე ვენტილატორის დამცველი, რელე და ძრავა." }
        return [d]
    }

    static func thermostat(_ f: Facts) -> [Draft] {
        let c = f.find("P0128", "P0125", "P0126")
        var d = Draft("thermostat", "თერმოსტატი ღიად არის გაჭედილი", health: .warning, drive: .ok, steps: ["შეამოწმე ანტიფრიზის დონე: დაბალი დონე იგივე შეცდომას იძლევა.", "ცივი ძრავა ჩართე და ხელით შეამოწმე რადიატორის ზედა მილი. თუ მაშინვე თბება, თერმოსტატი ღიაა."], fix: "შეცვალე თერმოსტატი.", others: ["ანტიფრიზის დაბალი დონე", "ტემპერატურის სენსორი", "ვენტილატორი მუდმივად ჩართულია"])
        d.codes(c)
        let t = f.s.any("ECT", [.idle, .high, .drive])?.last, run = f.s.any("RUNTM", [.idle, .high, .drive])?.last ?? 0
        if let t, t > -30 {
            if run > 900, t < 70 { if c.isEmpty { d.add(.sensor, f.s.has(.drive) && run > 1200 && t < 65 ? 3 : 0, "ძრავა \(Int(run / 60)) წუთია მუშაობს და მხოლოდ \(num(t)) °C-ია") } else { d.prove(.sensor, "ძრავა \(Int(run / 60)) წუთია მუშაობს და მხოლოდ \(num(t)) °C-ია (ნორმა 80–105 °C)") } }
            else if t >= 82, !c.isEmpty { d.add(.sensor, -1, "ახლა ძრავა ნორმალურად გამთბარია: \(num(t)) °C") }
        }
        return d.score > 0 ? [d] : []
    }

    static func oil(_ f: Facts) -> [Draft] {
        let c = f.find("P0524", "P0522", "P0521", "P0523", "P0520", "P06DD", "P06DE")
        guard !c.isEmpty else { return [] }
        let real = c.contains { $0.code == "P0524" }
        var d = Draft("oil", real ? "ზეთის წნევა დაბალია" : "ზეთის წნევის ხარვეზი: წნევა ან მისი სენსორი", drive: .stop, steps: ["გამორთე ძრავა და შეამოწმე ზეთის დონე.", "წნევა გაზომე მექანიკური მანომეტრით. თუ ნორმაა, შესაცვლელია სენსორი.", "თუ წნევა მართლა დაბალია, ძრავას ნუ ჩართავ: შეამოწმე ზეთის ტუმბო, ფილტრი და ბადე."], fix: "სანამ წნევა არ გაიზომება, ძრავას ნუ ამუშავებ.", others: ["ზეთის დაბალი დონე", "ზეთის წნევის სენსორი", "ზეთის ტუმბო ან გაჭედილი ბადე"])
        d.codes(c)
        return [d]
    }

    // MARK: ნარევი

    static func mixture(_ f: Facts) -> [Draft] {
        guard f.diesel != true else { return [] }
        var out: [Draft] = []
        let lean = f.find("P0171", "P0174", "P2187", "P2189", "P2177", "P2179", "P2191", "P2193") + f.text("(system|mixture|fuel trim|fuel control|adaptation).{0,30}lean").filter { !["P0171", "P0174"].contains($0.code) && !$0.code.hasPrefix("P21") }
        let rich = f.find("P0172", "P0175", "P2188", "P2190", "P2178", "P2180", "P2192", "P2194") + f.text("(system|mixture|fuel trim|fuel control|adaptation).{0,30}rich").filter { !["P0172", "P0175"].contains($0.code) && !$0.code.hasPrefix("P21") }
        let banks = [1, 2].filter { f.trim($0, .idle) != nil || f.loadedTrim($0) != nil || f.frozenTrim($0) != nil }
        func pick(_ g: (Int) -> Double?, _ up: Bool) -> Double? { let l = banks.compactMap(g); return up ? l.max() : l.min() }
        let maf = f.s.any("MAF") != nil
        let mis = f.find("P0300-P0312"), cat = f.find("P0420-P0424", "P0430-P0434"), stuckLean = f.find("P2195", "P2197", "P2A00", "P2A03"), stuckRich = f.find("P2196", "P2198")

        let i = pick({ f.trim($0, .idle) }, true), h = pick({ f.loadedTrim($0) }, true), z = pick({ f.frozenTrim($0) }, true)
        if !lean.isEmpty || max(i ?? 0, h ?? 0) >= 15 {
            let both = !lean.filter { ["P0171"].contains($0.code) }.isEmpty && !lean.filter { ["P0174"].contains($0.code) }.isEmpty
            let idleOnly = !f.find("P2187", "P2189").isEmpty
            var d: Draft
            let loadedOnly = !f.find("P2177", "P2179", "P2191", "P2193").isEmpty
            if let i, i >= 10, let h, h <= i - 6 {
                d = Draft("air-leak", "ძრავა ზედმეტ ჰაერს იწოვს: შემშვებ სისტემაში გაჟონვაა", steps: ["მომუშავე ძრავაზე მოუსმინე შიპინს და შეამოწმე შემშვები მილები, კოლექტორის შუასადები და ვაკუუმის შლანგები.", "საუკეთესო გზაა ბოლის ტესტი სერვისში: ბოლი გაჟონვის ადგილს აჩვენებს.", "შეამოწმე კარტერის ვენტილაციის (PCV) სარქველი."], fix: "აღმოფხვერი გაჟონვა: შლანგი, შუასადები ან PCV სარქველი.", others: ["გახეთქილი შლანგი ან მილი", "კოლექტორის შუასადები", "კარტერის ვენტილაციის სარქველი"])
                let t = "უქმ სვლაზე ბლოკი საწვავს \(signed(i)) უმატებს, აწეულ ბრუნზე კი \(signed(h)): ასე ჰაერის გაჟონვა იქცევა"
                if maf, !lean.isEmpty || i >= 15 { d.prove(.sensor, t) } else { d.add(.sensor, 3, t) }
            } else if let h, h >= 10, h >= (i ?? 0) + 5 {
                d = Draft("fuel-starve", maf ? "დატვირთვისას საწვავი არ ყოფნის ან ხარჯმზომი (MAF) ცუდად ზომავს" : "დატვირთვისას ძრავას საწვავი არ ყოფნის", steps: ["გაზომე საწვავის წნევა მანომეტრით უქმ სვლაზე და დატვირთვისას.", maf ? "გაწმინდე ხარჯმზომი MAF-ის სპეციალური სპრეით და კორექცია თავიდან ნახე." : "შეცვალე საწვავის ფილტრი, თუ ცალკეა, და კორექცია თავიდან ნახე.", "თუ წნევა დაბალია, შეამოწმე ფილტრი, ტუმბო და რეგულატორი."], fix: "წნევის გაზომვის შემდეგ შეცვალე ის, რაც ნორმას არ აჩვენებს.", others: (maf ? ["დაბინძურებული ხარჯმზომი (MAF)"] : []) + ["საწვავის ფილტრი", "საწვავის ტუმბო", "დაბინძურებული ინჟექტორები"])
                d.add(.sensor, lean.isEmpty ? 3 : 4, "ბრუნის აწევისას ბლოკი საწვავს \(signed(h)) უმატებს, უქმ სვლაზე კი \(signed(i ?? 0))")
            } else {
                d = Draft("lean", "ძრავაში ჰაერი მეტია, ვიდრე საწვავი (ღარიბი ნარევი)", steps: ["გაუშვი „ძრავის ტესტი“: ის ჰაერის გაჟონვასა და საწვავის ნაკლებობას ერთმანეთისგან არჩევს.", "შეამოწმე შემშვები მილები და ვაკუუმის შლანგები.", "გაზომე საწვავის წნევა."], fix: "", others: idleOnly ? ["ჰაერის გაჟონვა", "კარტერის ვენტილაციის სარქველი"] : loadedOnly ? ["საწვავის წნევა", "დაბინძურებული ხარჯმზომი (MAF)"] : both ? ["დაბინძურებული ხარჯმზომი (MAF)", "ჰაერის გაჟონვა", "საწვავის წნევა"] : ["ჰაერის გაჟონვა", "დაბინძურებული ხარჯმზომი (MAF)", "საწვავის წნევა", "ინჟექტორი"])
                if let i, let h, min(i, h) >= 10 { d.add(.sensor, 3, "ბლოკი საწვავს ყველა რეჟიმში უმატებს: უქმ სვლაზე \(signed(i)), აწეულ ბრუნზე \(signed(h))"); d.c.others = (maf ? ["დაბინძურებული ხარჯმზომი (MAF)"] : []) + ["საწვავის წნევა", "დიდი გაჟონვა შემშვებში", "გამონაბოლქვის გაჟონვა სენსორის წინ"] }
                else if let i, i >= 10 { d.add(.sensor, 2, "უქმ სვლაზე ბლოკი საწვავს \(signed(i)) უმატებს (ნორმა ±10%)") }
                else if let z, z >= 10 { d.add(.freeze, 2, "შეცდომის მომენტში ბლოკი საწვავს \(signed(z)) უმატებდა") }
                else if let x = h ?? i, abs(x) < 8, f.warm { d.add(.sensor, -2, "ახლა საწვავის კორექცია ნორმაშია: \(signed(x))") }
            }
            d.codes(lean); d.effects(mis + cat + stuckLean + f.find("P0507"))
            if lean.isEmpty { d.c.health = .warning; d.c.drive = .ok }
            if both { d.add(.code, 1, "ორივე მხარე ერთნაირად ღარიბია: მიზეზი საერთოა") }
            if let q = f.s["FRP_REL", .high] ?? f.s["FP", .high], q.n >= 2, q.mean < 200 { d.c.title = "საწვავის წნევა დაბალია"; d.prove(.sensor, "საწვავის წნევა მხოლოდ \(num(q.mean / 100, 1)) ბარია") }
            out.append(d)
        }
        let i2 = pick({ f.trim($0, .idle) }, false), h2 = pick({ f.loadedTrim($0) }, false), z2 = pick({ f.frozenTrim($0) }, false)
        if !rich.isEmpty || min(i2 ?? 0, h2 ?? 0) <= -17 {
            var d = Draft("rich", "ძრავაში საწვავი ზედმეტია (მდიდარი ნარევი)", steps: ["გათიშე საწვავის ორთქლის სარქვლის მილი და ნახე კორექცია: თუ გასწორდა, სარქველი ღიად არის გაჭედილი.", "გაზომე საწვავის წნევა: მაღალი წნევა რეგულატორზე მიუთითებს.", "შეამოწმე ჰაერის ფილტრი და ინჟექტორების გაჟონვა."], fix: "", others: ["ინჟექტორი ჟონავს", "საწვავის ორთქლის სარქველი", "მაღალი საწვავის წნევა", "ხარჯმზომი (MAF)"])
            if let i2, i2 <= -10, let h2, h2 >= i2 + 6 { d.c.title = "უქმ სვლაზე ძრავაში ზედმეტი საწვავი ხვდება"; d.add(.sensor, 4, "უქმ სვლაზე ბლოკი საწვავს \(signed(i2)) აკლებს, აწეულ ბრუნზე კი \(signed(h2)): ინჟექტორი ჟონავს ან ორთქლის სარქველი ღიაა"); d.c.others = ["ინჟექტორი ჟონავს", "საწვავის ორთქლის სარქველი ღიად არის გაჭედილი", "ზეთში ბევრი საწვავია"] }
            else if let i2, let h2, max(i2, h2) <= -10 { d.add(.sensor, 3, "ბლოკი საწვავს ყველა რეჟიმში აკლებს: \(signed(i2)) და \(signed(h2))"); d.c.others = ["მაღალი საწვავის წნევა", "ხარჯმზომი (MAF) ზედმეტს აჩვენებს", "ინჟექტორები ჟონავს"] }
            else if let x = [i2, h2].compactMap({ $0 }).min(), x <= -10 { d.add(.sensor, 2, "ბლოკი საწვავს \(signed(x)) აკლებს (ნორმა ±10%)") }
            else if let z2, z2 <= -10 { d.add(.freeze, 2, "შეცდომის მომენტში ბლოკი საწვავს \(signed(z2)) აკლებდა") }
            else if let x = h2 ?? i2, abs(x) < 8, f.warm { d.add(.sensor, -2, "ახლა საწვავის კორექცია ნორმაშია: \(signed(x))") }
            d.codes(rich); d.effects(cat + stuckRich)
            if rich.isEmpty { d.c.health = .warning }
            out.append(d)
        }
        return out
    }

    // MARK: ანთების გამოტოვება

    static func cylinder(_ c: Facts.Code) -> Int? {
        if let r = c.code.range(of: "^P03(0[1-9]|1[0-2])$", options: .regularExpression), !r.isEmpty { return Int(c.code.suffix(2)) }
        for p in ["cyl(inder)?\\.? ?(n[°ºo]\\.? ?|number |#)?([1-9][0-2]?)\\b"] { if let r = c.en.range(of: p, options: [.regularExpression, .caseInsensitive]) { return Int(c.en[r].reversed().prefix { $0.isNumber }.reversed().map(String.init).joined()) } }
        return nil
    }

    static func misfire(_ f: Facts) -> [Draft] {
        let m = f.find("P0300-P0312", "P0314", "P0316") + f.text("misfir|combustion (fault|of cylinder)").filter { !$0.code.hasPrefix("P03") }
        let bad = f.failed(0xA2...0xAD)
        guard !m.isEmpty else { return [] }
        let cyl = Set(m.compactMap(cylinder)).sorted(), diesel = f.diesel == true
        let coils = f.find("P0350-P0362", "P2300-P2335") + f.text("ignition (coil|circuit)").filter { !$0.code.hasPrefix("P035") && !$0.code.hasPrefix("P23") }
        let inj = f.find("P0200-P0212", "P0261-P0296") + f.text("injector").filter { !$0.code.hasPrefix("P02") }
        func same(_ l: [Facts.Code], _ c: Int) -> [Facts.Code] { l.filter { cylinder($0) == c || $0.code == String(format: "P02%02d", c) || $0.code == String(format: "P035%d", c) } }
        var d: Draft
        let flash = "თუ Check Engine ციმციმებს, გაჩერდი: შეუწვავი საწვავი კატალიზატორს წვავს."
        if cyl.count == 1 {
            let c = cyl[0], n = nth(c), k = same(coils, c), j = same(inj, c)
            if !k.isEmpty {
                d = Draft("misfire", "\(n) ცილინდრის ანთების კოჭა ან მისი სადენი", steps: Component(ka: "", kind: .coil).steps(.open), fix: "შეცვალე კოჭა ან შეაკეთე მისი სადენი.", others: ["\(n) ცილინდრის კოჭა", "კოჭის კონექტორი", "სანთელი"]); d.codes(k, 4)
            } else if !j.isEmpty {
                d = Draft("misfire", "\(n) ცილინდრის ინჟექტორი ან მისი სადენი", steps: Component(ka: "", kind: .injector).steps(.open), fix: "შეცვალე ინჟექტორი ან შეაკეთე მისი სადენი.", others: ["\(n) ცილინდრის ინჟექტორი", "ინჟექტორის კონექტორი"]); d.codes(j, 4)
            } else if diesel {
                d = Draft("misfire", "\(n) ცილინდრი სუსტად მუშაობს: ინჟექტორი ან კომპრესია", steps: ["შეადარე ინჟექტორების კორექცია ცილინდრებს შორის ან გააკეთე უკუდინების ტესტი.", "თუ \(n) ინჟექტორი გამოირჩევა, ის არის მიზეზი.", "თუ ინჟექტორები ერთნაირია, გაზომე კომპრესია."], fix: "", others: ["\(n) ცილინდრის ინჟექტორი", "კომპრესია", "სანთელი დიზელისთვის"])
            } else {
                d = Draft("misfire", "\(n) ცილინდრი ანთებას გამოტოვებს: სანთელი ან კოჭა", steps: ["\(n) ცილინდრის კოჭა მეზობელ ცილინდრზე გადაიტანე და შეცდომა თავიდან წაიკითხე. თუ კოდიც გადავიდა, შესაცვლელია კოჭა.", "თუ არ გადავიდა, იგივე გაიმეორე სანთელით.", "თუ არც მაშინ გადავიდა, შეამოწმე ინჟექტორი და კომპრესია."], fix: flash, others: ["სანთელი", "ანთების კოჭა", "ინჟექტორი", "კომპრესია"])
            }
        } else if cyl.count == 2, !diesel, f.find("P0300").isEmpty, cyl == [1, 4] || cyl == [2, 3] {
            d = Draft("misfire", "\(cyl[0]) და \(cyl[1]) ცილინდრები გამოტოვებს: საერთო კოჭა", steps: ["თუ კოჭა წყვილ ცილინდრებს ერთად ემსახურება, შეცვალე ან გადაუნაცვლე კოჭას.", "თუ კოჭები ცალ-ცალკეა, გაზომე კომპრესია ორივე ცილინდრში."] , fix: flash, others: ["წყვილი კოჭა ან მისი სადენი", "სანთლები"] + (cyl == [2, 3] ? ["ცილინდრების თავის შუასადები მათ შორის"] : []))
        } else {
            d = Draft("misfire", "რამდენიმე ცილინდრი ანთებას გამოტოვებს: მიზეზი საერთოა", steps: diesel ? ["შეამოწმე საწვავის წნევა და ფილტრი.", "შეადარე ინჟექტორების კორექცია.", "გაზომე კომპრესია."] : ["შეამოწმე სანთლების ასაკი და მდგომარეობა.", "გაზომე საწვავის წნევა.", "ეძებე ჰაერის გაჟონვა შემშვებში.", "გაზომე კომპრესია ყველა ცილინდრში."], fix: flash, others: diesel ? ["საწვავის წნევა", "ინჟექტორები", "კომპრესია"] : ["ძველი სანთლები", "საწვავის დაბალი წნევა", "ჰაერის გაჟონვა", "კომპრესია ან ფაზები"])
            if f.find("P0300").count == m.count { d.c.title = "ანთების გამოტოვება: ცილინდრი დადგენილი არ არის" }
        }
        d.codes(m)
        for t in bad.prefix(3) { d.add(.test, 2, "ბლოკის ტესტი ვერ გავიდა: \(t.titleKA)") }
        if let q = f.s["RPM", .idle], q.n >= 4, q.span > 180, f.warm { d.add(.sensor, 1, "უქმი სვლა არათანაბარია: \(num(q.min))–\(num(q.max)) ბრ/წთ") }
        if let l = f.s.any("FLI")?.last, l < 8 { d.add(.sensor, 1, "ავზში საწვავი თითქმის არ არის (\(num(l))%)"); d.c.others.insert("საწვავი თავდება", at: 0) }
        if let rpm = f.frozen["RPM"], let load = f.frozen["LOAD_PCT"], f.r.freeze?.code.hasPrefix("P03") == true { d.add(.freeze, 1, "შეცდომა მოხდა \(num(rpm)) ბრ/წთ-ზე, დატვირთვა \(num(load))%") }
        d.effects(f.find("P0420-P0424", "P0430-P0434"))
        return [d]
    }

    // MARK: ლილვები

    static func timing(_ f: Facts) -> [Draft] {
        let c = f.find("P0016-P0019", "P0008", "P0009") + f.text("(crank|ckp).{0,30}(cam|cmp).{0,20}(correlat|synchron)|timing (chain|belt)").filter { !$0.code.hasPrefix("P00") }
        guard !c.isEmpty else { return [] }
        var d = Draft("timing", "ძრავის ფაზები აცდენილია: ჯაჭვი, ღვედი ან ფაზარეგულატორი", drive: .stop, steps: ["მოუსმინე ძრავას ცივ გაშვებაზე: ჯაჭვის ხმაური ცვეთას ნიშნავს.", "შეამოწმე ზეთის დონე, შემდეგ ღვედის ან ჯაჭვის ნიშნულები.", "თუ ნიშნულები სწორია, შეამოწმე ფაზარეგულატორი და ლილვების სენსორები."], fix: "სანამ ნიშნულები არ შემოწმდება, ძრავას ნუ ამუშავებ: სარქველი დგუშს შეიძლება დაეჯახოს.", others: ["გაწელილი ჯაჭვი ან გადამხტარი ღვედი", "ფაზარეგულატორი", "ლილვის სენსორი"])
        d.codes(c, 4)
        d.effects(f.find("P0340-P0349", "P0365-P0369", "P0390-P0394", "P0010-P0015", "P0020-P0025", "P0300-P0312"))
        return [d]
    }

    static func shafts(_ f: Facts) -> [Draft] {
        let k = f.find("P0335-P0339", "P0385-P0389") + f.text("crank(shaft)? position|engine speed sensor").filter { !["P033", "P038", "P001"].contains(String($0.code.prefix(4))) }
        let c = f.find("P0340-P0349", "P0365-P0369", "P0390-P0394") + f.text("cam(shaft)? position (sensor|circuit)").filter { !["P034", "P036", "P039", "P001"].contains(String($0.code.prefix(4))) }
        guard !k.isEmpty || !c.isEmpty else { return [] }
        let st = Component(ka: "", kind: .hall).steps(.open)
        var d: Draft
        if !k.isEmpty, !c.isEmpty {
            d = Draft("shafts", "მუხლა და გამანაწილებელი ლილვის სენსორები: საერთო კვება ან სადენი", steps: ["ორივე სენსორს ხშირად საერთო კვება აქვს: გაზომე ის ჯერ.", "შეამოწმე კონექტორები და სადენი ძრავასთან.", "თუ სადენები სწორია, შეამოწმე ფაზები (ჯაჭვი ან ღვედი)."], fix: "", others: ["საერთო კვება ან მასა", "მუხლა ლილვის სენსორი", "გამანაწილებელი ლილვის სენსორი", "აცდენილი ფაზები"])
        } else if !k.isEmpty {
            d = Draft("shafts", "მუხლა ლილვის სენსორი ან მისი სადენი", steps: st, fix: "შეცვალე სენსორი ან შეაკეთე სადენი. ძრავა შეიძლება უეცრად გამოირთოს ან აღარ დაიქოქოს.", others: ["მუხლა ლილვის სენსორი", "კონექტორი ან სადენი", "დაკბილული რგოლი"])
        } else {
            d = Draft("shafts", "გამანაწილებელი ლილვის სენსორი ან მისი სადენი", steps: st + ["თუ ახალი სენსორიც იმავე კოდს იძლევა, შეამოწმე ფაზები."], fix: "შეცვალე სენსორი ან შეაკეთე სადენი.", others: ["გამანაწილებელი ლილვის სენსორი", "კონექტორი ან სადენი", "აცდენილი ფაზები"])
        }
        d.codes(k + c)
        d.add(.sensor, -1, "ახლა ძრავა მუშაობს და ბრუნი იკითხება: ხარვეზი წყვეტილია", when: f.running && !k.isEmpty)
        return [d]
    }

    static func variableTiming(_ f: Facts) -> [Draft] {
        let c = f.find("P0010-P0015", "P0020-P0025", "P000A-P000D") + f.text("dephaser|\\bvvt\\b|cam(shaft)?.{0,20}(actuator|adjust|phas)").filter { !$0.code.hasPrefix("P001") && !$0.code.hasPrefix("P002") && !$0.code.hasPrefix("P000") }
        guard !c.isEmpty else { return [] }
        let el = c.contains { $0.type.electrical || ["P0010", "P0013", "P0020", "P0023"].contains($0.code) }
        var d = Draft("vvt", el ? "ფაზარეგულატორის სარქველი ან მისი სადენი" : "ფაზარეგულატორი ბრძანებას ვერ ასრულებს: ზეთი ან სარქველი", steps: ["შეამოწმე ზეთის დონე, ასაკი და სიბლანტე: ეს ყველაზე ხშირი მიზეზია.", "ამოიღე ფაზარეგულატორის სარქველი, გაწმინდე ბადე და შეამოწმე კოჭის წინაღობა.", "თუ სარქველი კარგია, შეამოწმე ფაზარეგულატორი და ჯაჭვი."], fix: "ჯერ შეცვალე ზეთი და ფილტრი, შემდეგ სარქველი.", others: ["ძველი ან შეუფერებელი ზეთი", "ფაზარეგულატორის სარქველი", "ფაზარეგულატორი ან ჯაჭვი"])
        d.codes(c)
        return [d]
    }

    // MARK: გამონაბოლქვი

    static func catalyst(_ f: Facts) -> [Draft] {
        let c = f.find("P0420-P0424", "P0430-P0434") + f.text("cataly.{0,30}(efficien|below|deteriorat|ageing)").filter { !$0.code.hasPrefix("P042") && !$0.code.hasPrefix("P043") }
        guard !c.isEmpty else { return [] }
        var d = Draft("catalyst", "კატალიზატორი სუსტად წმენდს გამონაბოლქვს", health: .warning, drive: .ok, steps: ["ჯერ შეამოწმე გამონაბოლქვის გაჟონვა კატალიზატორთან და მეორე ჟანგბადის სენსორი.", "გამთბარ ძრავაზე, 2500 ბრუნზე, უყურე მეორე სენსორს: თუ პირველივით სწრაფად იცვლება, კატალიზატორი აღარ მუშაობს."], fix: "შეცვალე კატალიზატორი, თუ გაჟონვა არ არის და მეორე სენსორი კარგია.", others: ["კატალიზატორი", "გამონაბოლქვის გაჟონვა", "მეორე ჟანგბადის სენსორი"])
        d.codes(c)
        for t in f.failed(0x21...0x24).prefix(2) { d.prove(.test, "ბლოკის საკუთარი ტესტი ვერ გავიდა: \(t.titleKA)") }
        if f.warm, let q = f.s["O2S12", .high] ?? f.s["O2S12", .drive], q.n >= 4 {
            if q.span > 0.45, q.min < 0.35, q.max > 0.6 { d.add(.sensor, 3, "მეორე ჟანგბადის სენსორი სწრაფად იცვლება (\(num(q.min, 2))–\(num(q.max, 2)) ვ): კატალიზატორი ჟანგბადს ვეღარ ინახავს") }
            else if q.span < 0.2, q.mean > 0.45 { d.add(.sensor, -1, "ახლა მეორე სენსორი მშვიდია (\(num(q.mean, 2)) ვ): კატალიზატორი შეიძლება ჯერ კარგი იყოს") }
        }
        return [d]
    }

    static func place(_ en: String) -> String {
        var s = ""
        if let r = en.range(of: "bank ?([12])", options: [.regularExpression, .caseInsensitive]), let b = en[r].last { s = "ბანკი \(b)" }
        if let r = en.range(of: "sensor ?([1-4])\\b", options: [.regularExpression, .caseInsensitive]), let b = en[r].last { s += (s.isEmpty ? "" : ", ") + "სენსორი \(b)" }
        return s.isEmpty ? "" : " (\(s))"
    }

    static func oxygen(_ f: Facts) -> [Draft] {
        func heater(_ x: Facts.Code) -> Bool { let p = Component.of(x.en); return p?.kind == .heater && p?.ka == "ჟანგბადის სენსორის გამათბობელი" }
        let c = f.codes.filter { x in x.zone == "engine" && (Component.of(x.en)?.kind == .oxygen || heater(x)) }
        guard !c.isEmpty else { return [] }
        return Dictionary(grouping: c) { place($0.en) + (heater($0) ? "h" : "") }.sorted { $0.key < $1.key }.map { k, l in
            let heat = k.hasSuffix("h"), p = heat ? String(k.dropLast()) : k
            var d = Draft("o2" + k, heat ? "ჟანგბადის სენსორის გამათბობელი\(p)" : "ჟანგბადის სენსორი\(p) ან მისი სადენი", health: .warning, drive: .ok, steps: Component(ka: "", kind: heat ? .heater : .oxygen).steps(.unknown), fix: heat ? "თუ დამცველი მთელია და გამათბობელი გადამწვარია, შეცვალე სენსორი." : "შეცვალე სენსორი, თუ გაჟონვა არ არის და სადენი მთელია.", others: heat ? ["გადამწვარი გამათბობელი", "დამცველი", "სადენი"] : ["ძველი სენსორი", "გამონაბოლქვის გაჟონვა", "სადენი ან კონექტორი"])
            d.codes(l)
            let up = p.contains("სენსორი 1") && !p.contains("ბანკი 2"), down = p.contains("სენსორი 2") && !p.contains("ბანკი 2")
            if !heat, f.warm, up || down, let q = f.s[up ? "O2S11" : "O2S12", .idle] ?? f.s[up ? "O2S11" : "O2S12", .high], q.n >= 5 {
                if up, q.span < 0.08 { d.prove(.sensor, "სენსორის ძაბვა ადგილიდან არ იძვრის: \(num(q.mean, 2)) ვ") }
                else if up, q.span > 0.4 { d.add(.sensor, -1, "ახლა სენსორი იცვლება (\(num(q.min, 2))–\(num(q.max, 2)) ვ): ხარვეზი წყვეტილია ან რეაქციაა ნელი") }
                else if down, q.max < 0.05 { d.prove(.sensor, "სენსორი თითქმის ნულს აჩვენებს: \(num(q.max, 2)) ვ") }
            }
            for t in f.failed(up ? 0x01...0x01 : 0x02...0x02).prefix(1) where up || down { d.add(.test, 3, "ბლოკის ტესტი ვერ გავიდა: \(t.titleKA)") }
            return d
        }
    }

    static func evap(_ f: Facts) -> [Draft] {
        let c = f.find("P0440-P0459", "P0496-P0499", "P2418-P2422", "P2450", "P2451") + f.text("evaporative|\\bevap\\b|purge").filter { !$0.code.hasPrefix("P04") && !$0.code.hasPrefix("P24") }
        guard !c.isEmpty else { return [] }
        let valve = c.contains { ["P0443", "P0444", "P0445", "P0458", "P0459", "P0496", "P0497", "P0441"].contains($0.code) }, vent = c.contains { ["P0446", "P0447", "P0448", "P0449", "P0498", "P0499"].contains($0.code) }
        var d = Draft("evap", valve ? "საწვავის ორთქლის სარქველი (purge) ან მისი სადენი" : vent ? "ავზის ვენტილაციის სარქველი ან მისი სადენი" : "საწვავის ორთქლი ჟონავს: ავზის თავსახური ან მილი", health: .warning, drive: .ok, steps: valve || vent ? Component(ka: "", kind: .solenoid).steps(.open) : ["მოუჭირე ან შეცვალე ავზის თავსახური, წაშალე შეცდომა და გაიარე რამდენიმე დღე.", "თუ დაბრუნდა, სერვისში ბოლის ტესტი გაჟონვის ადგილს აჩვენებს."], fix: valve ? "შეცვალე საწვავის ორთქლის სარქველი." : "", others: valve ? ["ორთქლის სარქველი", "სადენი", "მილი"] : ["ავზის თავსახური", "გახეთქილი მილი", "ორთქლის სარქველი"])
        d.codes(c)
        return [d]
    }

    static func egr(_ f: Facts) -> [Draft] {
        let c = f.find("P0400-P0409", "P0486-P0490", "P2413", "P2425", "P2426", "P2457", "P042E", "P040A-P040F") + f.text("\\begr\\b|exhaust gas recirc").filter { !$0.code.hasPrefix("P04") && !$0.code.hasPrefix("P24") }
        guard !c.isEmpty else { return [] }
        let low = !f.find("P0401").isEmpty, high = !f.find("P0402").isEmpty
        var d = Draft("egr", high ? "EGR სარქველი ბოლომდე არ იკეტება" : low ? "EGR სარქველი ან მისი არხი ჭვარტლით არის გაჭედილი" : "EGR სარქველი ან მისი სადენი", steps: ["მოხსენი EGR სარქველი და შეამოწმე ჭვარტლი: გაწმინდე სარქველიც და არხიც.", "ჩართული ანთებით შეამოწმე, მოძრაობს თუ არა სარქველი.", "თუ სუფთაა და არ მოძრაობს, გაზომე კვება და შეცვალე სარქველი."], fix: "გაწმინდე. თუ არ უშველა, შეცვალე EGR სარქველი.", others: ["ჭვარტლი სარქველში", "EGR-ის ელექტროძრავა", "ვაკუუმის შლანგი", "სადენი"])
        d.codes(c)
        if let cmd = f.s.any("EGR_PCT", [.idle, .high, .drive]), let e = f.s.any("EGR_ERR", [.idle, .high, .drive]), cmd.mean > 5, abs(e.mean) > 20 { d.add(.sensor, 3, "სარქველი ბრძანებას არ ასრულებს: გადახრა \(signed(e.mean))") }
        if let cmd = f.s.any("EGR_A_CMD", [.idle, .high, .drive]), let a = f.s.any("EGR_A_ACT", [.idle, .high, .drive]), abs(cmd.mean - a.mean) > 15 { d.add(.sensor, 4, "მოთხოვნილია \(num(cmd.mean))%, სარქველი კი \(num(a.mean))%-ზე დგას") }
        return [d]
    }

    // MARK: ტურბო, ფილტრი, დიზელის საწვავი

    static func boost(_ f: Facts) -> [Draft] {
        let low = f.find("P0299", "P2263", "P22CF", "P226B") + f.text("under ?boost|(boost|charge|turbo\\w*).{0,30}(too low|not reached|insufficient|deficien|negative deviation|below)").filter { $0.code != "P0299" && $0.code != "P2263" }
        let over = f.find("P0234", "P2262") + f.text("over ?boost|(boost|charge) pressure.{0,20}(too high|positive deviation|exceed)").filter { $0.code != "P0234" }
        var out: [Draft] = []
        let cmd = f.s["BP_A_CMD", .high] ?? f.s["BP_A_CMD", .drive], act = f.s["BP_A_ACT", .high] ?? f.s["BP_A_ACT", .drive]
        let gap = cmd.flatMap { c in act.map { c.mean - $0.mean } }
        if !low.isEmpty {
            var d = Draft("underboost", "ტურბო საჭირო წნევას ვერ ქმნის", steps: ["შეამოწმე ტურბოდან კოლექტორამდე მილები: გახეთქილი ან მოშვებული მილი ყველაზე ხშირია. ზეთის კვალი გაჟონვის ადგილს აჩვენებს.", "შეამოწმე ვაკუუმის შლანგები და ტურბოს მართვის სარქველი.", "ხელით შეამოწმე, მოძრაობს თუ არა ტურბოს ბერკეტი. თუ გაჭედილია, ტურბო გასაწმენდია ან შესაცვლელი."], fix: "ჯერ აღმოფხვერი გაჟონვა. ტურბოს ბოლოს შეცვლი.", others: ["გახეთქილი დაბერვის მილი", "ტურბოს მართვის სარქველი ან ვაკუუმი", "ტურბოს გაჭედილი გეომეტრია", "დახშული ფილტრი (DPF)"])
            d.codes(low, 4)
            if let g = gap, let c = cmd, let a = act { if g > 25 { d.prove(.sensor, "მოთხოვნილია \(num(c.mean)) კპა, მიიღება მხოლოდ \(num(a.mean)) კპა") } else if g < 10, c.mean > 130 { d.add(.sensor, -2, "ახლა დაბერვის წნევა მოთხოვნას ემთხვევა") } }
            d.effects(f.find("P2002", "P2463", "P0401"))
            out.append(d)
        }
        if !over.isEmpty {
            var d = Draft("overboost", "ტურბო ზედმეტ წნევას ქმნის", steps: ["შეამოწმე ტურბოს ბერკეტი და გეომეტრია: ხშირად ჭვარტლით იჭედება.", "შეამოწმე მართვის სარქველი და ვაკუუმის შლანგები.", "შეამოწმე დაბერვის წნევის სენსორი: გამორთულ ძრავაზე ატმოსფერული წნევა უნდა აჩვენოს."], fix: "დიდ ბრუნსა და დატვირთვას ერიდე, სანამ შეკეთდება.", others: ["ტურბოს გაჭედილი გეომეტრია", "ტურბოს მართვის სარქველი", "დაბერვის წნევის სენსორი"])
            d.codes(over, 4)
            if let g = gap, g < -25 { d.prove(.sensor, "წნევა მოთხოვნილზე \(num(-g)) კპა-ით მეტია") }
            out.append(d)
        }
        return out
    }

    static func soot(_ f: Facts) -> [Draft] {
        let sensor = f.find("P2452-P2455") + f.text("(particulate|particle|dpf).{0,30}pressure.{0,20}(sensor|circuit)").filter { !$0.code.hasPrefix("P245") }
        let c = f.find("P2002", "P2003", "P2463", "P2458", "P2459", "P244A-P244D", "P242F", "P246C") + f.text("(particulate|particle) (matter )?(trap|filter)|\\bdpf\\b|\\bfap\\b").filter { x in !["P20", "P24"].contains(String(x.code.prefix(3))) && !sensor.contains { $0.full == x.full } }
        var out: [Draft] = []
        let idle = f.s["DPF1_DP", .idle], high = f.s["DPF1_DP", .high] ?? f.s["DPF1_DP", .drive], off = f.s["DPF1_DP", .off]
        if !sensor.isEmpty || !c.isEmpty && abs(off?.mean ?? 0) > 1.5 {
            var d = Draft("dpf-sensor", "ჭვარტლის ფილტრის წნევის სენსორი ან მისი შლანგები", steps: ["შეამოწმე სენსორის ორი შლანგი: გახეთქილი, გადაბრუნებული ან ჭვარტლით გაჭედილი ხომ არ არის.", "გამორთულ ძრავაზე სენსორი ნულს უნდა აჩვენებდეს.", "გაზომე კვება (5 ვ) და მასა."], fix: "შეცვალე სენსორი ან შლანგი, სანამ ფილტრს შეეხები.", others: ["სენსორი", "გახეთქილი შლანგი", "სადენი"])
            d.codes(sensor)
            if let o = off, abs(o.mean) > 1.5 { d.prove(.sensor, "ძრავა გამორთულია, სენსორი კი \(num(o.mean, 1)) კპა-ს აჩვენებს (უნდა იყოს 0)") }
            d.effects(c)
            out.append(d)
        }
        if !c.isEmpty || (idle?.mean ?? 0) > 5 && (idle?.n ?? 0) >= 3 {
            var d = Draft("dpf", "ჭვარტლის ფილტრი (DPF) გაჭედილია", steps: ["ჯერ გაასწორე სხვა შეცდომები (ტურბო, EGR, ინჟექტორი): მათ გამო ფილტრი თავს ვერ იწმენდს.", "გაიარე 20–30 წუთი გზატკეცილზე 2500 ბრუნზე მაღლა, რომ ფილტრი გაიწმინდოს.", "თუ შეცდომა დაბრუნდა, საჭიროა სერვისული გაწმენდა."], fix: "გაწმენდა სერვისში. ახალი ფილტრი მხოლოდ მაშინ, თუ გაწმენდა არ შველის.", others: ["ბევრი მოკლე მგზავრობა", "ტურბოს ან EGR-ის ხარვეზი", "წნევის სენსორი"])
            d.codes(c)
            if let i = idle, i.n >= 2 { if i.mean > 4 { d.prove(.sensor, "უქმ სვლაზე წნევათა სხვაობა \(num(i.mean, 1)) კპა-ია (ნორმა 1–2 კპა-მდე)") } else if i.mean > 2.5 { d.add(.sensor, 2, "უქმ სვლაზე წნევათა სხვაობა \(num(i.mean, 1)) კპა-ია: მომატებულია") } }
            if let h = high, h.n >= 2 { if h.mean > 15 { d.prove(.sensor, "აწეულ ბრუნზე წნევათა სხვაობა \(num(h.mean, 1)) კპა-ია: ფილტრი დახშულია") } else if h.mean < 6, (idle?.mean ?? 0) < 1.5, !c.isEmpty { d.add(.sensor, -2, "ახლა წნევა ნორმაშია: ფილტრი ალბათ უკვე გაიწმინდა") } }
            out.append(d)
        }
        return out
    }

    static func rail(_ f: Facts) -> [Draft] {
        let low = f.find("P0087", "P0093", "P0094", "P1093") + f.text("(rail|fuel)( rail| system)? pressure.{0,20}(too low|low|below|not reached|negative|insufficient)|(low|insufficient) (fuel|rail) pressure").filter { !["P0087"].contains($0.code) && !$0.en.lowercased().contains("circuit") && !$0.en.lowercased().contains("sensor") }
        let high = f.find("P0088") + f.text("(rail|fuel)( rail)? pressure.{0,20}(too high|above|positive|exceed)").filter { $0.code != "P0088" && !$0.en.lowercased().contains("circuit") }
        var out: [Draft] = []
        let run: [Snapshot.Phase] = [.idle, .high, .drive]
        let pairs = run.compactMap { p in f.s["FRP_A_CMD", p].flatMap { c in f.s["FRP_A", p].map { (c.mean, $0.mean, min(c.n, $0.n)) } } }.filter { $0.0 > 3000 && $0.2 >= 2 }
        let worst = pairs.min { $0.1 / $0.0 < $1.1 / $1.0 }
        let idle = f.s["FRP", .idle] ?? f.s["FRP_ABS", .idle]
        let short = worst.map { $0.1 < $0.0 * 0.85 } ?? false
        if !low.isEmpty || short {
            var d = Draft("rail-low", "საწვავის წნევა მოთხოვნილზე დაბალია", steps: ["შეცვალე საწვავის ფილტრი, თუ ძველია, და შეამოწმე, ჰაერს ხომ არ იწოვს მილი.", "გააკეთე ინჟექტორების უკუდინების ტესტი: ერთი გაცვეთილი ინჟექტორი წნევას აგდებს.", "შეამოწმე წნევის რეგულატორი, შემდეგ დაბალი და მაღალი წნევის ტუმბო."], fix: "ძრავა შეიძლება უეცრად ჩაქრეს. ტუმბო ბოლოს შეცვალე.", others: ["საწვავის ფილტრი", "ინჟექტორი დიდ უკუდინებას იძლევა", "წნევის რეგულატორი", "მაღალი წნევის ტუმბო"])
            d.codes(low, 4)
            if let w = worst { if short { d.prove(.sensor, "მოთხოვნილია \(num(w.0 / 100)) ბარი, მიიღება \(num(w.1 / 100)) ბარი") } else { d.add(.sensor, -1, "ახლა წნევა მოთხოვნას ემთხვევა: \(num(w.1 / 100)) ბარი") } }
            else if f.diesel == true, let i = idle, i.n >= 2, i.mean > 1000, i.mean < 15000 { d.add(.sensor, 3, "უქმ სვლაზე რეილის წნევა მხოლოდ \(num(i.mean / 100)) ბარია (ჩვეულებრივ 230–400)") }
            d.effects(f.find("P0300-P0312"))
            out.append(d)
        }
        if !high.isEmpty {
            var d = Draft("rail-high", "საწვავის წნევა ზედმეტად მაღალია", steps: ["შეამოწმე წნევის რეგულატორი და მისი კონექტორი.", "შეამოწმე საწვავის უკან დასაბრუნებელი მილი: გაჭედილი ხომ არ არის.", "გამორთულ ძრავაზე წნევის სენსორი თითქმის ნულს უნდა აჩვენებდეს."], fix: "", others: ["წნევის რეგულატორი", "წნევის სენსორი", "უკან დასაბრუნებელი მილი"])
            d.codes(high, 4)
            if let w = pairs.max(by: { $0.1 / $0.0 < $1.1 / $1.0 }), w.1 > w.0 * 1.15 { d.prove(.sensor, "მოთხოვნილია \(num(w.0 / 100)) ბარი, მიიღება \(num(w.1 / 100)) ბარი") }
            out.append(d)
        }
        return out
    }

    static func glow(_ f: Facts) -> [Draft] {
        let c = f.find("P0380-P0384", "P0670-P0684") + f.text("glow").filter { !$0.code.hasPrefix("P038") && !$0.code.hasPrefix("P067") && !$0.code.hasPrefix("P068") }
        guard !c.isEmpty else { return [] }
        let cyl = Set(c.compactMap(cylinder)).sorted()
        var d = Draft("glow", cyl.isEmpty ? "დიზელის გამახურებელი სანთლები ან მათი რელე" : "\(cyl.map(nth).joined(separator: " და ")) ცილინდრის გამახურებელი სანთელი", health: .warning, drive: .ok, steps: Component(ka: "", kind: .glow).steps(.open), fix: "შეცვალე გადამწვარი სანთელი. ცივ ამინდში დაქოქვა გაჭირდება.", others: ["გადამწვარი სანთელი", "სანთლების რელე ან ბლოკი", "დამცველი"])
        d.codes(c)
        return [d]
    }

    static func adblue(_ f: Facts) -> [Draft] {
        let c = f.find("P2000", "P20EE", "P20E8", "P20E9", "P203F", "P203A-P203E", "P204F", "P204A-P204E", "P207F", "P202D-P202F", "P208A-P208E", "P20A0-P20A9", "P20B0-P20BF", "P20C0-P20C9", "P2BA7-P2BAF", "P205A-P205F", "P206A-P206F") + f.text("reductant|adblue|\\bscr\\b|urea|diesel exhaust fluid").filter { !$0.code.hasPrefix("P20") && !$0.code.hasPrefix("P2BA") }
        guard !c.isEmpty else { return [] }
        let l = f.s.any("REAG_LVL")?.last
        func has(_ p: String...) -> Bool { c.contains { x in p.contains { x.code.hasPrefix($0) } } }
        let t = has("P207F") ? "AdBlue უხარისხო ან განზავებულია" : has("P203F") || (l ?? 100) < 8 ? "AdBlue თავდება" : has("P20E8", "P20E9", "P208A", "P208B") ? "AdBlue-ს წნევა არასწორია: ტუმბო ან ავზის მოდული" : has("P20EE", "P2000") ? "AdBlue სისტემა გამონაბოლქვს საკმარისად ვერ წმენდს" : "AdBlue სისტემის ხარვეზი"
        var d = Draft("adblue", t, steps: ["შეავსე AdBlue და დარწმუნდი, რომ სითხე ახალი და ნამდვილია (32.5%).", "შეამოწმე ფრქვევანა: თეთრი კრისტალები გასაწმენდია.", "თუ წნევის შეცდომა დაბრუნდა, შეამოწმე ავზის მოდული და ტუმბო."], fix: "ნუ გადადებ: ბევრ მანქანაზე კილომეტრების ათვლა იწყება და ძრავა შემდეგ აღარ დაიქოქება.", others: ["ძველი ან უხარისხო AdBlue", "კრისტალები ფრქვევანაში", "ავზის ტუმბო", "NOx სენსორი"])
        d.codes(c)
        if let l { d.prove(.sensor, "AdBlue-ს ავზში \(num(l))%-ია", when: l < 8) }
        return [d]
    }

    // MARK: დროსელი და პედალი

    static func throttle(_ f: Facts) -> [Draft] {
        let c = f.find("P0120-P0124", "P0220-P0229", "P0638", "P0639", "P2100-P2119", "P2135", "P2172-P2176", "P0068") + f.text("throttle").filter { x in !["P01", "P02", "P06", "P21"].contains(String(x.code.prefix(3))) && !x.en.lowercased().contains("pedal") }
        guard !c.isEmpty else { return [] }
        var d = Draft("throttle", "დროსელის კვანძი: ჭუჭყი, ძრავა ან მდებარეობის სენსორი", steps: ["გაწმინდე დროსელი სპეციალური სპრეით და გააკეთე ადაპტაცია: ჩართე ანთება 30 წამით, გამორთე და დაქოქე.", "შეამოწმე კონექტორი: ზეთი ან მოშვებული კონტაქტი.", "თუ კოდი დაბრუნდა, გაზომე კვება (5 ვ) და სიგნალები; თუ სწორია, შეცვალე კვანძი."], fix: "ჯერ გაწმინდე. შემდეგ შეცვალე კვანძი მთლიანად.", others: ["დაბინძურებული დროსელი", "დროსელის კვანძი", "კონექტორი ან სადენი"])
        d.codes(c)
        if c.contains(where: { $0.type.electrical }) { d.c.title = "დროსელის მდებარეობის სენსორი ან მისი სადენი"; if c.count > 1 { d.c.title = "დროსელის კვანძის ელექტრული ხარვეზი" } }
        return [d]
    }

    static func pedal(_ f: Facts) -> [Draft] {
        let c = f.find("P2120-P2134", "P2138-P2140", "P0225-P0229") + f.text("(accelerator|gas) pedal").filter { !$0.code.hasPrefix("P21") }
        guard !c.isEmpty else { return [] }
        var d = Draft("pedal", "გაზის პედლის სენსორი ან მისი სადენი", steps: ["ჩართული ანთებით პედალს ნელა დააჭირე და უყურე ცოცხალ მონაცემს: ჩვენება უწყვეტად უნდა იზრდებოდეს.", "შეამოწმე პედლის კონექტორი და კვება (5 ვ).", "თუ ჩვენება ხტუნავს და სადენი მთელია, შეცვალე პედლის კვანძი."], fix: "შეცვალე პედლის კვანძი. ძრავა ავარიულ რეჟიმში შეიძლება დარჩეს.", others: ["პედლის სენსორი", "კონექტორი", "სადენი"])
        d.codes(c)
        return [d]
    }

    static func idle(_ f: Facts) -> [Draft] {
        let c = f.find("P0505-P0511")
        guard !c.isEmpty else { return [] }
        let high = !f.find("P0507").isEmpty, low = !f.find("P0506").isEmpty
        var d = Draft("idle", high ? "უქმი სვლა მაღალია: ჰაერის გაჟონვა ან დაბინძურებული დროსელი" : low ? "უქმი სვლა დაბალია: დაბინძურებული დროსელი" : "უქმი სვლის მართვის ხარვეზი", health: .warning, drive: .ok, steps: ["გაწმინდე დროსელი და გააკეთე ადაპტაცია.", "შეამოწმე ვაკუუმის შლანგები და კარტერის ვენტილაციის სარქველი.", "ძველ მანქანაზე შეამოწმე უქმი სვლის რეგულატორი."], fix: "", others: ["დაბინძურებული დროსელი", "ჰაერის გაჟონვა", "უქმი სვლის რეგულატორი"])
        d.codes(c)
        if f.warm, let q = f.s["RPM", .idle], q.n >= 3 {
            if high, q.mean > 1000 { d.prove(.sensor, "გამთბარი ძრავა უქმ სვლაზე \(num(q.mean)) ბრ/წთ-ს აჩვენებს") } else if low, q.mean < 600 { d.prove(.sensor, "გამთბარი ძრავა უქმ სვლაზე \(num(q.mean)) ბრ/წთ-ს აჩვენებს") }
            else if (650...950).contains(q.mean), high || low { d.add(.sensor, -1, "ახლა უქმი სვლა ნორმაშია: \(num(q.mean)) ბრ/წთ") }
        }
        return [d]
    }

    // MARK: კოლოფი, მუხრუჭები, ჰიბრიდი

    static func gearbox(_ f: Facts) -> [Draft] {
        var out: [Draft] = []
        let slip = f.find("P0729-P0736", "P0894", "P0741", "P0730") + f.text("incorrect (gear )?ratio|gear ratio|clutch.{0,20}slip").filter { !$0.code.hasPrefix("P07") && !$0.code.hasPrefix("P08") }
        if !slip.isEmpty {
            var d = Draft("gearbox-slip", "კოლოფი სრიალებს ან გადაცემას სწორად არ რთავს", steps: ["შეამოწმე კოლოფის სითხის დონე და ფერი: შავი ან დამწვარი სუნი ცვეთას ნიშნავს.", "შეცვალე სითხე და ფილტრი ქარხნული ტიპით, შემდეგ გააკეთე ადაპტაცია.", "თუ არ უშველა, ხელოსანმა ჰიდრობლოკი და გადაბმულობები უნდა შეამოწმოს."], fix: "მძიმე დატვირთვას ერიდე, სანამ მიზეზი დადგინდება.", others: ["დაბალი ან ძველი სითხე", "ჰიდრობლოკის სარქველი", "გაცვეთილი გადაბმულობა"])
            d.codes(slip); out.append(d)
        }
        let info = f.find("P0700")
        let tcm = f.r.modules.filter { $0.zone == "transmission" }, own = tcm.contains { !$0.dtcs.isEmpty }
        if !info.isEmpty, slip.isEmpty, !own {
            var d = Draft("gearbox-info", "კოლოფის ბლოკს თავისი შეცდომა აქვს", steps: ["ძრავის ბლოკი მხოლოდ გვატყობინებს, რომ კოლოფში შეცდომაა. ზუსტი კოდი კოლოფის ბლოკში წერია.", tcm.contains(where: \.reachable) ? "კოლოფის ბლოკი პასუხობს, მაგრამ შენახული კოდი აღარ ჰქონდა: გაიარე და თავიდან შეამოწმე." : "კოლოფის ბლოკი ვერ წავიკითხეთ: სჭირდება სხვა ადაპტერი ან ქარხნული სკანერი."], others: ["კოლოფის სენსორი ან სარქველი", "კოლოფის სითხე"])
            d.codes(info, 2); out.append(d)
        }
        let hot = f.find("P0218")
        if !hot.isEmpty { var d = Draft("gearbox-hot", "კოლოფი ხურდება", drive: .stop, steps: ["გაჩერდი და დააცადე გაგრილება.", "შეამოწმე კოლოფის სითხის დონე და გამაგრილებელი."], others: ["დაბალი სითხე", "კოლოფის გამაგრილებელი", "სრიალი"]); d.codes(hot); out.append(d) }
        return out
    }

    static func wheel(_ s: String) -> String? {
        func h(_ p: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
        let front = h("front|\\b[lr]f\\b|\\bf[lr]\\b|წინა"), rear = h("rear|\\b[lr]r\\b|\\br[lr]\\b|უკანა"), left = h("left|\\blf\\b|\\blr\\b|\\bfl\\b|\\brl\\b|მარცხენა"), right = h("right|\\brf\\b|\\brr\\b|\\bfr\\b|მარჯვენა")
        guard front != rear, left != right else { return nil }
        return (front ? "წინა " : "უკანა ") + (left ? "მარცხენა" : "მარჯვენა")
    }

    static func wheels(_ f: Facts) -> [Draft] {
        let c = f.codes.filter { x in x.info.unsure != true && !["tires"].contains(x.zone) && !x.code.hasPrefix("P") && !x.code.hasPrefix("U") && (Component.of(x.en)?.kind == .wheel || x.title.contains("ბორბ") && x.title.contains("სიჩქარ")) }
        guard !c.isEmpty else { return [] }
        let g = Dictionary(grouping: c) { wheel($0.en.isEmpty ? $0.title : $0.en) ?? "" }
        let speed = f.find("P0500-P0503")
        return g.sorted { $0.key < $1.key }.map { k, l in
            var d = Draft("wheel-" + k, k.isEmpty ? "ბორბლის სიჩქარის სენსორი ან მისი რგოლი" : "\(k) ბორბლის სიჩქარის სენსორი ან მისი სადენი", steps: Component(ka: "", kind: .wheel).steps(.open), fix: "შეცვალე სენსორი ან შეაკეთე სადენი. მანამდე ABS და ESP შეიძლება არ იმუშაოს: დისტანცია გაზარდე.", others: ["სენსორის სადენი ბორბალთან", "სენსორი", "დაზიანებული ან ჭუჭყიანი რგოლი", "საკისარი"])
            d.codes(l, l.allSatisfy(\.loose) ? 2 : 4); d.effects(speed)
            return d
        }
    }

    static func hybrid(_ f: Facts) -> [Draft] {
        var out: [Draft] = []
        func one(_ id: String, _ t: String, _ c: [Facts.Code], _ drive: Conclusion.Drive, _ s: [String], _ o: [String]) { if !c.isEmpty { var d = Draft(id, t, drive: drive, steps: s, others: o); d.codes(c, 4); out.append(d) } }
        let safe = "მაღალი ძაბვის ნაწილებს (ნარინჯისფერი სადენები) ნუ შეეხები."
        one("hv-isolation", "მაღალი ძაბვის იზოლაცია დარღვეულია", f.find("P0AA6", "P0AA7", "P1AA6", "P0DA8"), .stop, [safe, "იზოლაცია სერტიფიცირებულმა ხელოსანმა უნდა გაზომოს: კომპრესორი, ბატარეა და სადენები სათითაოდ."], ["კონდიციონერის ელექტროკომპრესორი", "მაღალი ძაბვის ბატარეა", "სადენი ან კონექტორი"])
        one("hv-battery", "მაღალი ძაბვის ბატარეა გაცვეთილია", f.find("P0A80", "P0A7F", "P0A7D"), .careful, [safe, "ცოცხალ მონაცემში შეადარე უჯრედების ძაბვა: ერთი სუსტი ბლოკი დანარჩენებს ჩამორჩება.", "შეამოწმე ბატარეის ვენტილატორი და მისი ფილტრი."], ["სუსტი უჯრედი", "ბატარეის ვენტილატორი", "დაჟანგული შემაერთებლები"])
        one("hv-interlock", "მაღალი ძაბვის დამცავი წრედი გაწყვეტილია", f.find("P0A0A-P0A0F"), .stop, [safe, "შეამოწმე, ყველა ნარინჯისფერი კონექტორი და სერვისის ამომრთველი ბოლომდე ჩასმულია თუ არა."], ["ჩაუსმელი კონექტორი", "სერვისის ამომრთველი", "სადენი"])
        one("inverter-cooling", "ინვერტორის გაგრილება არ მუშაობს", f.find("P0A93", "P0A3C"), .stop, [safe, "შეამოწმე ინვერტორის ანტიფრიზის დონე და ელექტროტუმბო: ჩართულ მდგომარეობაში სითხე უნდა მოძრაობდეს."], ["ინვერტორის ელექტროტუმბო", "ანტიფრიზის დაბალი დონე", "ვენტილატორი"])
        return out
    }

    static func immobilizer(_ f: Facts) -> [Draft] {
        let c = f.find("P0513", "P0633", "U0167") + f.text("immobili|start(ing)? (is )?(block|inhibit|prevent)|key (not|in)\\s?(recogni|valid)").filter { !["P0513", "P0633"].contains($0.code) && $0.code != "U0167" }
        guard !c.isEmpty else { return [] }
        var d = Draft("immobilizer", "იმობილაიზერი გასაღებს ვერ ცნობს", steps: ["სცადე მეორე გასაღები. თუ ის მუშაობს, პირველის ჩიპია გაფუჭებული.", "შეამოწმე ბატარეის ძაბვა და გასაღების ანტენა ანთების საკეტთან."], fix: "გასაღების ან ბლოკის მიბმა მხოლოდ ოფიციალურ სერვისს ან სანდო ხელოსანს შეუძლია.", others: ["გასაღების ჩიპი", "გასაღების ანტენა", "ბლოკებს შორის კავშირი"])
        d.codes(c)
        return [d]
    }
}

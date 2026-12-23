import Foundation
import AlekCore

/// დასკვნის გამოცდა: ვირტუალურ ძრავაში ფიზიკურ ხარვეზს ვაჩენთ და ვამოწმებთ, პირველ დასკვნად სწორედ ის დასახელდა თუ არა.
/// აპი სიმართლეს მხოლოდ ELM327-ის ტექსტიდან იგებს: სრული დიაგნოსტიკა, შემდეგ ძრავის ტესტი 2500 ბრუნზე.
struct FaultCase: Sendable {
    let name: String, want: Set<String>, diesel: Bool?, level: Conclusion.Level, title: String?
    let setup: @Sendable (EngineModel, SimVehicle, inout SeededRNG) -> String?
    init(_ n: String, _ w: Set<String>, diesel: Bool? = nil, level: Conclusion.Level = .likely, title: String? = nil, _ s: @escaping @Sendable (EngineModel, SimVehicle, inout SeededRNG) -> String?) { name = n; want = w; self.diesel = diesel; self.level = level; self.title = title; setup = s }
}

enum DiagnosisScenarios {
    static func put(_ v: SimVehicle, _ c: String...) { v.ecus[0].stored += c.map { SimDTC($0, status: 0x2F) } }

    static let cases: [FaultCase] = [
        FaultCase("ჰაერის გაჟონვა", ["air-leak"], diesel: false, level: .confirmed) { m, v, r in
            m.leakArea = m.litres * Double.random(in: 1.5...2.6, using: &r); put(v, "P0171"); if Bool.random(using: &r) { put(v, "P0300") }; return m.hasMAF ? nil : "skip" },
        FaultCase("სუსტი საწვავის ტუმბო", ["fuel-starve"], diesel: false) { m, v, r in
            m.pumpLimit = 0.9 * m.litres / 14.7 * Double.random(in: 1.9...2.6, using: &r); put(v, "P0171"); return nil },
        FaultCase("ხარჯმზომი 20–28%-ით ნაკლებს ზომავს", ["lean", "fuel-starve"], diesel: false) { m, v, r in
            m.mafGain = Double.random(in: 0.72...0.80, using: &r); put(v, "P0171", "P0174"); return m.hasMAF ? nil : "skip" },
        FaultCase("ორთქლის სარქველი ღიაა ან ინჟექტორი ჟონავს", ["rich"], diesel: false) { m, v, r in
            m.drip = 0.9 * m.litres / 14.7 * Double.random(in: 0.22...0.35, using: &r); put(v, "P0172"); return nil },
        FaultCase("მაღალი საწვავის წნევა", ["rich"], diesel: false) { m, v, r in m.fuelGain = Double.random(in: 1.24...1.32, using: &r); put(v, "P0172", "P0175"); return nil },
        FaultCase("ერთი ცილინდრი: სანთელი/კოჭა", ["misfire"], diesel: false) { m, v, r in
            let c = Int.random(in: 1...4, using: &r); m.rough = 130; put(v, "P030\(c)"); return Faults.nth(c) },
        FaultCase("კოჭის წრედი", ["misfire"], diesel: false) { m, v, r in let c = Int.random(in: 1...4, using: &r); m.rough = 130; put(v, "P030\(c)", "P035\(c)"); return "კოჭა" },
        FaultCase("ინჟექტორის წრედი", ["misfire"], diesel: false) { m, v, r in let c = Int.random(in: 1...4, using: &r); m.rough = 130; put(v, "P030\(c)", "P020\(c)"); return "ინჟექტორი" },
        FaultCase("წყვილი კოჭა", ["misfire"], diesel: false) { m, v, r in m.rough = 150; put(v, "P0301", "P0304"); return "1 და 4" },
        FaultCase("გენერატორი არ მუხტავს", ["charging"], level: .confirmed) { m, v, r in m.alternator = Double.random(in: 11.2...12.2, using: &r); if Bool.random(using: &r) { put(v, "P0562") }; return nil },
        FaultCase("ბატარეა დამჯდარია (ძრავა გამორთული)", ["battery"], level: .confirmed) { m, v, r in m.running = false; m.battery = Double.random(in: 10.4...11.6, using: &r); put(v, "P0562"); return nil },
        FaultCase("გენერატორი არ მუხტავს, ძაბვას ადაპტერი ზომავს", ["charging"], level: .likely) { m, v, r in m.alternator = Double.random(in: 11.2...12.2, using: &r); m.voltmeter = false; return nil },
        FaultCase("ახლახან დაქოქილი: გენერატორი ჯერ იწყებს", []) { m, v, r in m.alternator = Double.random(in: 11.9...12.9, using: &r); m.runtime = Double.random(in: 3...18, using: &r); return nil },
        FaultCase("კორექცია ნიშნიან ბაიტად იწერება", []) { m, v, r in m.signedTrim = true; return m.diesel ? "skip" : nil },
        FaultCase("მაღალი დამუხტვა", ["overcharge"], level: .confirmed) { m, v, r in m.alternator = Double.random(in: 15.8...16.6, using: &r); put(v, "P0563"); return nil },
        FaultCase("ძრავა ხურდება", ["overheat"], level: .confirmed) { m, v, r in m.warm = Double.random(in: 119...130, using: &r); put(v, "P0217"); return nil },
        FaultCase("ვენტილატორი და გადახურება", ["overheat"], level: .confirmed) { m, v, r in m.warm = Double.random(in: 119...128, using: &r); put(v, "P0480"); return "ვენტილატორი" },
        FaultCase("თერმოსტატი ღიაა", ["thermostat"], level: .confirmed) { m, v, r in m.warm = Double.random(in: 48...66, using: &r); m.runtime = 1700; put(v, "P0128"); return nil },
        FaultCase("ტემპერატურის სენსორი გაწყვეტილია", ["code-P0118"], level: .confirmed) { m, v, r in m.override[0x05] = [0]; put(v, "P0118"); return "ტემპერატურის სენსორი" },
        FaultCase("ტემპერატურის სენსორი მოკლედ ჩართული", ["code-P0117"], level: .confirmed) { m, v, r in m.override[0x05] = [255]; put(v, "P0117"); return "ტემპერატურის სენსორი" },
        FaultCase("ჰაერის ტემპერატურის სენსორი გაწყვეტილია", ["code-P0113"], level: .confirmed) { m, v, r in m.override[0x0F] = [0]; put(v, "P0113"); return "ჰაერის ტემპერატურის" },
        FaultCase("ხარჯმზომი მკვდარია", ["code-P0102"], level: .confirmed) { m, v, r in m.override[0x10] = [0, 0]; m.override[0x06] = [128]; m.override[0x07] = [128]; put(v, "P0102"); return m.hasMAF ? "ხარჯმზომი" : "skip" },
        FaultCase("კატალიზატორი", ["catalyst"], diesel: false) { m, v, r in m.catalystDead = true; put(v, "P0420"); return nil },
        FaultCase("ჟანგბადის პირველი სენსორი გაჩერდა", ["o2"], diesel: false, level: .confirmed) { m, v, r in m.upstreamDead = true; m.override[0x06] = [128]; m.override[0x07] = [128]; put(v, "P0134"); return "ბანკი 1, სენსორი 1" },
        FaultCase("სენსორის გამათბობელი", ["o2"], diesel: false) { m, v, r in put(v, "P0135"); return "გამათბობელი" },
        FaultCase("მუხლა ლილვის სენსორი", ["shafts"]) { m, v, r in m.running = false; put(v, "P0335"); return "მუხლა" },
        FaultCase("გამანაწილებელი ლილვის სენსორი", ["shafts"]) { m, v, r in put(v, "P0340"); return "გამანაწილებელი" },
        FaultCase("ჯაჭვი გაწელილია", ["timing"]) { m, v, r in put(v, "P0016", "P0341"); return nil },
        FaultCase("ფაზარეგულატორი", ["vvt"], diesel: false) { m, v, r in put(v, "P0011"); return nil },
        FaultCase("5-ვოლტიანი კვება", ["ref5"]) { m, v, r in put(v, "P0642", "P0107", "P0122", "P0192"); return nil },
        FaultCase("დროსელის კვანძი", ["throttle"]) { m, v, r in put(v, "P2135", "P0121", "P0221"); return nil },
        FaultCase("გაზის პედალი", ["pedal"]) { m, v, r in put(v, "P2138"); return nil },
        FaultCase("საწვავის ორთქლი", ["evap"], diesel: false) { m, v, r in put(v, "P0456"); return nil },
        FaultCase("ტურბოს მილი გახეთქილია", ["underboost"], diesel: true, level: .confirmed) { m, v, r in m.boostLeak = Double.random(in: 0...0.2, using: &r); put(v, "P0299"); return nil },
        FaultCase("DPF გაჭედილია", ["dpf"], diesel: true, level: .confirmed) { m, v, r in m.soot = Double.random(in: 14...22, using: &r); put(v, "P2463"); return nil },
        FaultCase("DPF-ის სენსორი", ["dpf-sensor"], diesel: true, level: .confirmed) { m, v, r in m.running = false; m.dpfOffset = Double.random(in: 2.5...6, using: &r); put(v, "P2002"); return nil },
        FaultCase("რეილის დაბალი წნევა", ["rail-low"], diesel: true, level: .confirmed) { m, v, r in m.railGain = Double.random(in: 0.5...0.78, using: &r); put(v, "P0087"); return nil },
        FaultCase("EGR გაჭედილია", ["egr"], diesel: true) { m, v, r in m.egrStuck = Double.random(in: 0...6, using: &r); put(v, "P0401"); return nil },
        FaultCase("გამახურებელი სანთელი", ["glow"], diesel: true) { m, v, r in put(v, "P0673"); return "მე-3" },
        FaultCase("AdBlue თავდება", ["adblue"], diesel: true, level: .confirmed) { m, v, r in m.adblue = Double.random(in: 1...6, using: &r); put(v, "P203F"); return nil },
        FaultCase("კოლოფი სრიალებს", ["gearbox-slip"]) { m, v, r in put(v, "P0700", "P0731"); return nil },
        FaultCase("მაღალი ძაბვის იზოლაცია", ["hv-isolation"]) { m, v, r in put(v, "P0AA6"); return nil },
        FaultCase("ABS-ის ბლოკი ქსელიდან გაქრა", ["lost-brakes"]) { m, v, r in
            guard let b = v.ecus.dropFirst().first(where: { m.zones[$0.address] == "brakes" }), v.ecus.count > 2 else { return "skip" }
            v.ecus.removeAll { $0 === b || m.zones[$0.address] == "brakes" }; put(v, "U0121"); for e in v.ecus.dropFirst() { e.stored = [SimDTC("U0121", status: e.style == .uds ? 0x2F : 0x61)] }; return "ABS" },
        FaultCase("ბორბლის სენსორი", ["wheel"]) { m, v, r in
            guard let b = v.ecus.dropFirst().first(where: { m.zones[$0.address] == "brakes" }) else { return "skip" }
            b.stored = [SimDTC("C0034", status: b.style == .uds ? 0x2F : 0x61)]; put(v, "P0500"); return "წინა მარჯვენა" },
        FaultCase("ბალიშის წრედი", ["code-B"]) { m, v, r in
            guard let b = v.ecus.dropFirst().first(where: { m.zones[$0.address] == "airbag" }) else { return "skip" }
            b.stored = [SimDTC("B0020", status: b.style == .uds ? 0x2F : 0x61)]; return nil },
        // კოდი ჯერ არ არის, ხარვეზი კი უკვე იზომება
        FaultCase("გაჟონვა შეცდომის კოდამდე", ["air-leak"], diesel: false, level: .likely) { m, v, r in m.leakArea = m.litres * Double.random(in: 1.4...1.9, using: &r); return m.hasMAF ? nil : "skip" },
        // მცდარი განგაში: გამართული ძრავა სხვადასხვა ზომით, ამინდით, სიმაღლითა და ცდომილებით
        FaultCase("გამართული ავტომობილი", [], level: .check) { m, v, r in
            m.mafGain = Double.random(in: 0.94...1.06, using: &r); m.fuelGain = Double.random(in: 0.96...1.04, using: &r); m.soot = Double.random(in: 0.5...1.6, using: &r); m.railGain = Double.random(in: 0.97...1.03, using: &r); return nil },
        FaultCase("გამართული, ძრავა გამორთული", [], level: .check) { m, v, r in m.running = false; return nil },
        FaultCase("გამართული, ცივი ძრავა", [], level: .check) { m, v, r in m.warm = Double.random(in: 15...45, using: &r); m.runtime = 90; return nil }
    ]

    static let makes: [(String, String, Int)] = [("Alfa Romeo", "Giulia", 2018), ("Peugeot", "308", 2016), ("Citroën", "C4", 2015), ("DS", "DS 7", 2019), ("Opel", "Astra", 2014), ("smart", "Fortwo", 2016), ("Volkswagen", "Golf", 2014), ("Toyota", "Corolla", 2015), ("Ford", "Focus", 2014), ("Hyundai", "Tucson", 2017), ("BMW", "3 Series", 2015), ("Renault", "Megane", 2016)]

    static func jobs(per n: Int = 24) -> [Job] {
        cases.enumerated().flatMap { k, c in (0..<(c.want.isEmpty ? n * 4 : n)).map { i in job(k, c, i) } } + controls()
    }

    static func job(_ k: Int, _ c: FaultCase, _ i: Int) -> Job {
        let (make, model, year) = makes[(i + k) % makes.count], id = "diagnosis/\(k)/\(i)"
        return Job(id: id, group: "დასკვნა") { cat in
            var o = Outcome(id: id, group: "დასკვნა", make: make, model: model, year: year, adapter: "ELM327 v1.5", proto: "", faults: c.name, passed: false, problems: [], modules: 0, dtcs: 0, commands: 0, injected: 0)
            do {
                let (rep, want) = try await scan(cat, c, make, model, year, seed: Scenarios.seed(id), noise: i % 3 == 1)
                guard let rep else { o.group += " (გამოტოვებული)"; o.passed = true; return o }
                o.modules = rep.reachable.count; o.dtcs = rep.dtcCount; o.proto = rep.proto.titleKA
                o.problems = judge(Diagnosis(rep), c, want)
            } catch { o.problems = ["გამონაკლისი: \(error)"] }
            o.passed = o.problems.isEmpty
            return o
        }
    }

    static func scan(_ cat: Catalog, _ c: FaultCase, _ make: String, _ model: String, _ year: Int, seed s: UInt64, noise: Bool) async throws -> (ScanReport?, String?) {
        var r = SeededRNG(s)
        let (v, _, cand) = try Scenarios.build(cat, make: make, model: model, year: year, codes: ["P0001", "C0001", "B0001", "U0001"], rng: &r)
        for e in v.ecus { e.stored = []; e.pending = []; e.permanent = [] }
        let m = EngineModel(diesel: c.diesel ?? Bool.random(using: &r), rng: &r)
        for e in v.ecus { m.zones[e.address] = cand.first { $0.address == e.address }?.zone ?? "engine" }
        let want = c.setup(m, v, &r)
        if want == "skip" { return (nil, nil) }
        let e0 = v.ecus[0]
        v.voltage = m.running ? m.alternator : m.battery
        e0.pids = m.table(); e0.dynamic = { m.value($0) }; e0.monitors = [:]
        for e in v.ecus where e.style == .gmlan { e.stored = e.stored.map { var q = $0; q.status = 0x12; return q } }
        // ძველი, საქმესთან დაუკავშირებელი კოდი პასუხს არ უნდა ცვლიდეს
        if noise, !c.want.isEmpty, e0.style == .uds { e0.stored.append(SimDTC(["P1000", "U1213", "P0463"].randomElement(using: &r)!, status: 0x20)) }
        let e = DiagnosticEngine(link: SimELM(vehicle: v, seed: s ^ 77), catalog: cat, timeScale: Scenarios.scale)
        var rep = try await e.fullScan(vehicle: VehicleProfile(make: make, model: model, year: year)) { _ in }
        if m.running { m.rpm = 2500; rep.live = try await e.sample(into: rep.live ?? Snapshot(), rounds: 6) }
        await e.disconnect()
        return (rep, want)
    }

    static func judge(_ d: Diagnosis, _ c: FaultCase, _ want: String?) -> [String] {
        func hit(_ x: Conclusion) -> Bool { c.want.contains { x.id == $0 || ($0.hasSuffix("B") || $0 == "o2" || $0 == "wheel" || $0.hasPrefix("code-")) && x.id.hasPrefix($0) } }
        var p: [String] = []
        if c.want.isEmpty { return d.conclusions.map { "ცრუ განგაში: \($0.title) [\($0.level)] \($0.evidence.map(\.text))" } }
        guard let m = d.main else { return ["დასკვნა ცარიელია"] }
        if !hit(m) { p.append("პირველი დასკვნა სხვაა: \(m.id) „\(m.title)“; სულ: \(d.conclusions.map(\.id))") } else {
            if m.level < c.level { p.append("სანდოობა დაბალია: \(m.level) \(m.evidence.map { "\($0.weight) \($0.text)" })") }
            if let w = want, !m.title.contains(w) { p.append("სათაურში არ არის „\(w)“: \(m.title)") }
            if m.steps.isEmpty { p.append("შემოწმების ნაბიჯები არ არის") }
        }
        for x in d.conclusions where x.level == .confirmed && !hit(x) { p.append("მცდარად დადასტურებული: \(x.title) \(x.evidence.map(\.text))") }
        return p
    }

    /// უარყოფითი კონტროლი: სხვა ხარვეზის პასუხი მსაჯულმა უნდა უარყოს
    static func controls() -> [Job] {
        let real = cases.indices.filter { !cases[$0].want.isEmpty }
        return real.enumerated().map { n, k in
            let wrong = cases[real[(n + 7) % real.count]], c = cases[k], id = "diagnosis/control/\(k)"
            return Job(id: id, group: "დასკვნის უარყოფითი კონტროლი") { cat in
                var o = Outcome(id: id, group: "დასკვნის უარყოფითი კონტროლი", make: "Peugeot", model: "308", year: 2016, adapter: "ELM327 v1.5", proto: "", faults: c.name, passed: false, problems: [], modules: 0, dtcs: 0, commands: 0, injected: 0)
                do {
                    let (rep, _) = try await scan(cat, c, "Peugeot", "308", 2016, seed: Scenarios.seed(id), noise: false)
                    guard let rep, wrong.want.isDisjoint(with: c.want) else { o.group += " (გამოტოვებული)"; o.passed = true; return o }
                    if judge(Diagnosis(rep), wrong, nil).isEmpty { o.problems = ["მსაჯულმა სხვა ხარვეზი („\(wrong.name)“) სწორად ჩათვალა"] }
                } catch { o.problems = ["გამონაკლისი: \(error)"] }
                o.passed = o.problems.isEmpty
                return o
            }
        }
    }

    static func debug(_ cat: Catalog, _ k: Int, _ i: Int) async throws {
        let c = cases[k], (make, model, year) = makes[(i + k) % makes.count]
        let (rep, want) = try await scan(cat, c, make, model, year, seed: Scenarios.seed("diagnosis/\(k)/\(i)"), noise: i % 3 == 1)
        guard let rep else { print("skip"); return }
        show(rep); print(c.name, judge(Diagnosis(rep), c, want))
    }
    static func show(_ rep: ScanReport) {
        for p in Snapshot.Phase.allCases { if let l = rep.live?.phases[p.rawValue] { print(p.rawValue, l.sorted { $0.key < $1.key }.map { "\($0.key)=\(String(format: "%.1f", $0.value.mean))×\($0.value.n)" }.joined(separator: " ")) } }
        let d = Diagnosis(rep)
        for x in d.conclusions {
            print("\n■ \(x.title)\n  \(x.level.titleKA) · \(x.drive.titleKA) · \(x.health) · [\(x.id)]")
            for e in x.evidence { print("  \(e.supports ? "+" : "−") \(e.text) (\(e.weight))") }
            for s in x.steps { print("  → \(s)") }
            if !x.fix.isEmpty { print("  ✓ \(x.fix)") }
            print("  სხვა: \(x.others.joined(separator: "; ")) | შედეგი: \(x.effects)")
        }
        print("აკლია:", d.missing, "ტესტი:", d.suggestTest)
    }
}

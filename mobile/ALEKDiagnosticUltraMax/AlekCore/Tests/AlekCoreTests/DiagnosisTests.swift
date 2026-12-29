import XCTest
@testable import AlekCore

/// დასკვნის ძრავა: ერთი კოდი სხვადასხვა ჩვენებით სხვადასხვა პასუხს იძლევა, ჩვენება კოდის გარეშე კი ცრუ განგაშს არ იწვევს.
final class DiagnosisTests: XCTestCase {
    static let catalog = try! Catalog(directory: CoreTests.db)

    func report(_ codes: [String] = [], make: String = "Volkswagen", diesel: Bool = false, live: [[String: Double]] = []) throws -> ScanReport {
        var r = ScanReport(simulation: false, vehicle: VehicleProfile(make: make, model: "Golf", year: 2012), adapter: AdapterInfo(), proto: .can11_500, obdResponds: true)
        r.readiness = Readiness.decode([0x41, 0x01, 0, diesel ? 0x0F : 0x07, 0xFF, 0])
        var m = ModuleReport(id: "7E0", address: ECUAddress(req: 0x7E0, resp: 0x7E8), titleKA: "ძრავის მართვის ბლოკი", zone: "engine", proto: .obd, reachable: true, dtcRead: true)
        m.dtcs = try codes.map { let d = RawDTC(code: $0, raw: $0, states: [.confirmed]); return FoundDTC(raw: d, info: try Self.catalog.dtc(d, make: make)) }
        r.modules = [m]; r.complete = true
        if !live.isEmpty { var s = Snapshot(); live.forEach { s.add($0) }; r.live = s }
        return r
    }
    let idle: [String: Double] = ["RPM": 760, "VSS": 0, "LOAD_PCT": 20, "ECT": 90, "IAT": 30, "VPWR": 14.1, "MAF": 3, "RUNTM": 900, "FUELSYS1": 2, "LONGFT1": 1, "SHRTFT1": 0]
    func at(_ d: [String: Double], _ n: Int = 6) -> [[String: Double]] { Array(repeating: idle.merging(d) { $1 }, count: n) }

    func testSameCodeDifferentCause() throws {
        let leak = Diagnosis(try report(["P0171"], live: at(["LONGFT1": 24]) + at(["RPM": 2500, "LONGFT1": 3])))
        XCTAssertEqual(leak.main?.id, "air-leak"); XCTAssertEqual(leak.main?.level, .confirmed)
        let fuel = Diagnosis(try report(["P0171"], live: at(["LONGFT1": 2]) + at(["RPM": 2500, "LONGFT1": 22])))
        XCTAssertEqual(fuel.main?.id, "fuel-starve"); XCTAssertNotEqual(fuel.main?.level, .confirmed)
        // მხოლოდ კოდით მიზეზი არ „დასტურდება“ და აპი ტესტს სთავაზობს
        let bare = Diagnosis(try report(["P0171"]))
        XCTAssertEqual(bare.main?.id, "lean"); XCTAssertNotEqual(bare.main?.level, .confirmed); XCTAssertTrue(bare.suggestTest)
    }

    /// ქარხნული სათაური ბუნდოვანია („ნარევის მართვა“): დასკვნა სტანდარტულ აღწერას აჩვენებს
    func testStandardTextWins() throws {
        let d = RawDTC(code: "P0171", raw: "0171", states: [.confirmed])
        let ecu = try XCTUnwrap(try Self.catalog.core.query("select ecu from psa_dtc where raw='0171' limit 1", []) { $0.int(0)! }.first)
        let i = try Self.catalog.dtc(d, make: "Peugeot", psaECU: [ecu])
        XCTAssertEqual(i.source, "PSA-RE"); XCTAssertTrue(try XCTUnwrap(i.standardKA).contains("ღარიბ"))
        var r = try report(["P0171"], make: "Peugeot"); r.modules[0].dtcs = [FoundDTC(raw: d, info: i)]
        XCTAssertTrue(try XCTUnwrap(Diagnosis(r).main).evidence.contains { $0.text.contains("ღარიბ") })
    }

    func testSensorCodeAgainstLiveValue() throws {
        let cut = Diagnosis(try report(["P0113"], live: at(["IAT": -40]))), fine = Diagnosis(try report(["P0113"], live: at(["IAT": 33])))
        let a = try XCTUnwrap(cut.main), b = try XCTUnwrap(fine.main)
        XCTAssertGreaterThan(a.level, b.level, "გაწყვეტილი სენსორი და ახლა გამართული სენსორი ერთნაირად შეფასდა")
        XCTAssertTrue(b.evidence.contains { !$0.supports }, "ნორმალური ჩვენება დასკვნაში არ ჩანს")
    }

    /// რეალურ ჩანაწერებში ნანახი ქცევა
    func testRealWorldFalseAlarms() throws {
        // დაქოქვა: სტარტერის დროს 9.9 ვ, შემდეგ დამუხტვა თანდათან იწყება (Toyota Etios)
        let start: [[String: Double]] = [["RPM": 0, "VSS": 0, "VPWR": 12.5, "RUNTM": 0], ["RPM": 0, "VSS": 0, "VPWR": 9.9, "RUNTM": 0], ["RPM": 920, "VSS": 0, "VPWR": 12.0, "RUNTM": 3], ["RPM": 582, "VSS": 0, "VPWR": 12.4, "RUNTM": 5], ["RPM": 571, "VSS": 0, "VPWR": 12.4, "RUNTM": 6]]
        XCTAssertEqual(Diagnosis(try report(live: start)).conclusions, [])
        // სვლისას ჩაქრა და მაშინვე დაიქოქა (Etios); გაზის აშვებისას მოკლე კორექცია სამი წამით −20 %-ია (Corolla)
        XCTAssertEqual(Diagnosis(try report(live: at([:]) + [["RPM": 114, "VPWR": 10.6]] + at([:]))).conclusions, [])
        var c = at(["SHRTFT1": -3]) + at(["RPM": 1800, "SHRTFT1": -20], 3); for i in c.indices { c[i]["LONGFT1"] = nil }
        XCTAssertEqual(Diagnosis(try report(live: c)).conclusions, [])
        // Fiat Palio: კორექცია ნიშნიან ბაიტად; Ford EcoSport: მეორე ბანკი არ არსებობს და −88 % ჩანს
        let palio = Diagnosis(try report(live: at(["LONGFT1": nil, "SHRTFT1": -97].compactMapValues { $0 }) + at(["SHRTFT1": 97])))
        XCTAssertEqual(palio.conclusions, []); XCTAssertTrue(palio.missing.contains { $0.contains("კორექცი") })
        XCTAssertEqual(Diagnosis(try report(live: at(["LONGFT2": -87.5, "SHRTFT2": -88]))).conclusions, [])
        XCTAssertEqual(Diagnosis(try report(live: at([:]) + at(["RPM": 2500]))).conclusions, [])
    }

    func testChargingAndRoots() throws {
        let d = Diagnosis(try report(["P0562", "U0121"], live: at(["VPWR": 11.8]) + at(["RPM": 2500, "VPWR": 11.7])))
        XCTAssertEqual(d.main?.id, "charging"); XCTAssertEqual(d.main?.level, .confirmed); XCTAssertEqual(d.main?.drive, .stop)
        // ადაპტერის ვოლტმეტრი ნაკლებად ზუსტია: „დადასტურდა“ არ იწერება
        var l = at(["VBAT": 11.8]) + at(["RPM": 2500, "VBAT": 11.7]); for i in l.indices { l[i]["VPWR"] = nil }
        let a = Diagnosis(try report(live: l)); XCTAssertEqual(a.main?.id, "charging"); XCTAssertEqual(a.main?.level, .likely)
    }

    /// დემოს სრული გზა: შემოწმება → ძრავის ტესტი → დასკვნა გაზომვით დადასტურდა
    func testGuidedEngineTest() async throws {
        let (car, prof) = try SimBuilder.demo(catalog: Self.catalog)
        let e = DiagnosticEngine(link: SimELM(vehicle: car, seed: 5), catalog: Self.catalog, timeScale: 0.02)
        var r = try await e.fullScan(vehicle: prof) { _ in }
        XCTAssertEqual(Diagnosis(r).main?.id, "underboost")
        car.standing = Date(); var s = Snapshot(); let t = Date()
        while !s.guided(8), Date().timeIntervalSince(t) < 25 { s = try await e.sample(into: s, rounds: 2, seconds: 4) }
        await e.disconnect()
        XCTAssertTrue(s.guided(8), "ტესტი არ დასრულდა: უქმი \(s.count(.idle)), აწეული \(s.count(.high))")
        r.live = s; let d = Diagnosis(r)
        XCTAssertEqual(d.main?.id, "underboost"); XCTAssertEqual(d.main?.level, .confirmed, "\(d.main?.evidence ?? [])"); XCTAssertFalse(d.suggestTest)
    }

    func testEveryCodeIsExplained() throws {
        let codes = ["P0301", "P0420", "P0299", "P1345", "P3FFF", "C0035", "B0001", "U0100", "P0016"]
        for make in ["Alfa Romeo", "Smart", "Peugeot", "Citroën", "DS", "Opel", "Toyota", "BMW", ""] {
            let d = Diagnosis(try report(codes, make: make)), said = Set(d.conclusions.flatMap { $0.codes + $0.effects })
            for c in codes { XCTAssertTrue(said.contains(c), "\(make): \(c) დასკვნაში არ მოხვდა") }
            for c in d.conclusions { XCTAssertFalse(c.title.isEmpty); XCTAssertFalse(c.evidence.isEmpty, c.title); XCTAssertFalse(c.steps.isEmpty, c.title); XCTAssertNotEqual(c.level, .confirmed, "გაზომვის გარეშე დადასტურდა: \(c.title)") }
            XCTAssertEqual(Set(d.conclusions.map(\.id)).count, d.conclusions.count, "id მეორდება: \(d.conclusions.map(\.id))")
        }
    }

    /// მუხრუჭების ბლოკი არ შემოწმებულა: „შეგიძლია იარო“ არსად წერია
    /// C0 კოდების მხარე: GM-ის და Toyota-ს ქარხნული სახელმძღვანელოების მიხედვით (Saab WIS: DTC C0035/C0040/C0045/C0050; Toyota RM: C0200/31, C0205/32, C0210/33, C0215/34)
    /// ნამდვილი შემთხვევა (Alfa Romeo GT): OBD მხოლოდ P0340-ს იძლევა, P0560 ძრავის ქარხნულ სიაშია. აპმა ის ყველა შესაძლო გზით უნდა მოძებნოს, თუ ვერ ნახა — თქვას.
    func testFactoryOnlyCodeIsFoundOrDeclaredMissing() async throws {
        for home in [OBDProtocol.kwpFast, .kwpSlow, .iso9141] {
            for ways in [[ECUAddress.Line.home], [.fast], [.slow], []] as [Set<ECUAddress.Line>] where !(home == .iso9141 && ways == [.home]) {
                let (v, p) = SimBuilder.line(home: home); v.ecus[0].factory = [SimDTC("P0560", status: 0x22)]; v.ecus[0].ways = ways
                let e = DiagnosticEngine(link: SimELM(vehicle: v, profile: .genuine15, seed: 1), catalog: Self.catalog, timeScale: 0.02)
                let r = try await e.fullScan(vehicle: p) { _ in }, d = Diagnosis(r), t = "\(home) \(ways)"
                let codes = Set(r.modules.first { $0.zone == "engine" }?.dtcs.map(\.raw.code) ?? []), said = d.missing.contains { $0.contains("ქარხნული") }
                XCTAssertEqual(codes, ways.isEmpty ? ["P0340"] : ["P0340", "P0560"], t); XCTAssertEqual(said, ways.isEmpty, t)
                if !ways.isEmpty {
                    XCTAssertTrue(d.conclusions.contains { $0.codes.contains("P0560") }, t)
                    XCTAssertTrue(d.conclusions.first { $0.codes.contains("P0340") }?.steps.first?.contains("P0560") == true, t)
                }
                let live = try await e.poll(try await e.saeCommands()); XCTAssertGreaterThan(live.count, 7, t)
                await e.disconnect()
            }
        }
    }
    /// J1850: ქარხნულ სიას აპი საერთოდ ვერ კითხულობს და ეს ანგარიშში უნდა ეწეროს; UDS-ზე კი — არა
    func testUnreadFactoryListIsDeclaredOnlyWhenTrue() async throws {
        for (home, style, unread) in [(OBDProtocol.j1850pwm, SimECU.Style.obdOnly, true), (.can11_500, .uds, false), (.can11_500, .obdOnly, true)] {
            let a = home.isCAN ? ECUAddress(req: 0x7E0, resp: 0x7E8) : ECUAddress(req: 0x10, resp: 0x10), x = SimECU(name: "ძრავა", address: a, style: style, obd: true)
            x.pids = [0x0C: [0, 0], 0x05: [120]]
            let e = DiagnosticEngine(link: SimELM(vehicle: SimVehicle(proto: home, ecus: [x]), profile: .genuine22, seed: 1), catalog: Self.catalog, timeScale: 0.02)
            let r = try await e.fullScan(vehicle: VehicleProfile(make: "Ford", model: "Focus", year: 2004)) { _ in }
            XCTAssertEqual(r.modules.first { $0.zone == "engine" }?.factoryUnread == true, unread, "\(home) \(style)")
            XCTAssertEqual(Diagnosis(r).missing.contains { $0.contains("ქარხნული კოდების სია") }, unread, "\(home) \(style)")
            await e.disconnect()
        }
    }
    func testChassisCodesNameTheRightWheel() throws {
        func one(_ code: String, _ make: String?, _ model: String = "", _ year: Int? = nil, ftb: UInt8? = nil) throws -> (DTCInfo, Conclusion) {
            let raw = RawDTC(code: code, raw: code, ftb: ftb, states: [.confirmed, .active]), car = VehicleProfile(make: make ?? "", model: model, year: year)
            let i = try Self.catalog.dtc(raw, make: make, vehicle: car)
            var r = ScanReport(simulation: true, vehicle: car, adapter: AdapterInfo(), proto: .auto, obdResponds: true)
            var m = ModuleReport(id: "abs", address: ECUAddress(req: 0x243, resp: 0x643), titleKA: "ABS", zone: "brakes", proto: .uds, reachable: true, dtcRead: true)
            m.dtcs = [FoundDTC(raw: raw, info: i)]; r.modules = [m]
            return (i, try XCTUnwrap(Diagnosis(r).conclusions.first { $0.codes.contains(raw.full) }, "\(code) \(make ?? "—")"))
        }
        for (make, model, year) in [("Opel", "Astra H", 2006), ("Opel", "Corsa D", 2008), ("Opel", "Insignia", 2015), ("Chevrolet", "Cruze", 2011), ("Saab", "9-3", 2005), ("Cadillac", "CTS", nil), ("Chevrolet", "Silverado", 2017)] as [(String, String, Int?)] {
            for (code, side) in [("C0035", "წინა მარცხენა"), ("C0040", "წინა მარჯვენა"), ("C0045", "უკანა მარცხენა"), ("C0050", "უკანა მარჯვენა")] {
                let (i, c) = try one(code, make, model, year)
                XCTAssertTrue(c.title.hasPrefix(side + " ბორბლის სიჩქარის სენსორი"), "\(make) \(model) \(code): \(c.title)"); XCTAssertEqual(i.source, "GM"); XCTAssertFalse(i.causes.isEmpty)
            }
        }
        for make in ["Toyota", "Lexus"] { for (code, side) in [("C0200", "წინა მარჯვენა"), ("C0205", "წინა მარცხენა"), ("C0210", "უკანა მარჯვენა"), ("C0215", "უკანა მარცხენა")] {
            XCTAssertTrue(try one(code, make, "Corolla", 2008).1.title.hasPrefix(side), "\(make) \(code)")
        } }
        // თანამედროვე სტანდარტი (UDS): Mazda-ს და PSA-ს პლატფორმის Opel-ის C0040 მუხრუჭის ჩამრთველია, C0035 — მარჯვენა წინა
        for (make, model, year) in [("Mazda", "CX-90", 2024), ("Opel", "Grandland X", 2019), ("Ford", "F-250", 2021)] {
            XCTAssertEqual(try one("C0040", make, model, year, ftb: 0x24).0.titleEN, "Brake Pedal Switch A", make)
            XCTAssertTrue(try one("C0035", make, model, year, ftb: 0x11).1.title.hasPrefix("წინა მარჯვენა"), make)
        }
        // Peugeot, Citroën და DS სტანდარტს ორბაიტიან კოდზეც მიჰყვება: მათივე ბლოკების ცხრილში C0034 „Front right wheel speed sensor“ და C0040 „Brake pedal sensor“ წერია
        for (make, model, year) in [("Citroën", "C4", 2015), ("Peugeot", "307", 2005), ("Opel", "Grandland X", 2019)] {
            let r = try one("C0034", make, model, year); XCTAssertTrue(r.1.title.hasPrefix("წინა მარჯვენა"), make); XCTAssertEqual(r.1.level, .likely, make)
            XCTAssertEqual(try one("C0040", make, model, year).0.titleEN, "Brake Pedal Switch A", make)
        }
        // უცნობი ან ძველი სხვა მანქანა: აპი მხარეს არ იგონებს და ორივე მნიშვნელობას წერს
        for (make, model, year) in [("Subaru", "Outback", 2003), (nil, "", nil), ("Honda", "", nil)] as [(String?, String, Int?)] {
            let (i, c) = try one("C0040", make, model, year)
            XCTAssertEqual(i.unsure, true); XCTAssertTrue(i.titleKA.contains(" ან "), i.titleKA); XCTAssertEqual(c.level, .check); XCTAssertEqual(i.titleEN, "")
            let w = try one("C0035", make, model, year)
            XCTAssertTrue(w.1.title.hasPrefix("ბორბლის სიჩქარის სენსორი"), w.1.title); XCTAssertNil(w.0.unsure)
        }
        // მნიშვნელობა ყველგან ერთია: არაფერი იცვლება
        let old = try one("C0034", "Subaru", "Outback", 2003); XCTAssertNil(old.0.unsure); XCTAssertEqual(old.1.level, .check)
        XCTAssertEqual(try one("C0034", "Ford", "Focus", 2016, ftb: 0x11).1.level, .likely); XCTAssertEqual(try one("C0035", "Opel", "Astra H", 2006).1.level, .likely)
        XCTAssertNil(try one("C0110", "Kia", "Rio", 2004).0.unsure)
        // ბალიშები: GM-ის B0012 ერთ თაობაზე მგზავრისაა, მეორეზე მძღოლის; Toyota-ს B0100 მძღოლის ბალიშია და არა დარტყმის სენსორი. აპი ნაწილს არ იგონებს
        for (code, make, model, year, ftb) in [("B0012", "Opel", "Astra H", 2006, nil), ("B0012", "Chevrolet", "Cruze", 2012, 0x0D), ("B0100", "Toyota", "Corolla", 2005, nil), ("B0001", nil, "", nil, nil)] as [(String, String?, String, Int?, UInt8?)] {
            let (i, c) = try one(code, make, model, year, ftb: ftb)
            XCTAssertEqual(i.unsure, true); XCTAssertEqual(c.level, .check, code); XCTAssertEqual(i.severity, 3)
            for s in ["მძღოლ", "მგზავრ", "მარცხ", "მარჯვ", "დარტყმის"] { XCTAssertFalse(c.title.contains(s) || i.titleKA.contains(s), c.title) }
        }
        XCTAssertEqual(try one("B0001", "Ford", "Focus", 2016, ftb: 0x1B).0.titleEN, "Driver Frontal Stage 1 Deployment Control")
        XCTAssertNil(try one("B0010", "Opel", "Grandland X", 2019, ftb: 0x13).0.unsure)
        // PSA-ს ბალიშების ცხრილიც სტანდარტულია („Level 1 passenger's airbag line“)
        XCTAssertEqual(try one("B0010", "Peugeot", "407", 2006).0.titleEN, "Passenger Frontal Stage 1 Deployment Control")
        // GM-ის 2014 წლიდან C0500-ის რიგი სტანდარტულია, მანამდე C0503 საჭის გამაძლიერებელი იყო
        XCTAssertTrue(try one("C0503", "Chevrolet", "Malibu", 2016).0.titleEN.contains("Left Front Wheel Speed Sensor"))
        XCTAssertTrue(try one("C0503", "Chevrolet", "Tahoe", 2005).0.titleEN.contains("Steering Assist"))
        XCTAssertEqual(try one("C0503", "Chevrolet").0.unsure, true)
    }

    func testNoSafePromiseWithoutBrakes() throws {
        var r = try report(["P0420"])
        XCTAssertEqual(Diagnosis(r).main?.drive, .ok)
        r.modules.append(ModuleReport(id: "abs", address: .line(0x28, .fast), titleKA: "ABS", zone: "brakes", proto: .kwp, reachable: false, dtcRead: false))
        XCTAssertFalse(r.unchecked.isEmpty); XCTAssertEqual(Diagnosis(r).main?.drive, .careful)
    }

    func testSpeed() throws {
        let codes = ["P0171", "P0174", "P0300", "P0301", "P0420", "P0299", "P0340", "P0335", "P0016", "P0113", "P0118", "P0128", "P0562", "U0100", "U0121", "U0140", "C0035", "C0040", "B0001", "B1000", "P1345", "P2463", "P0401", "P0087", "P0191", "P0505", "P2135", "P0700", "P0741", "P0606"]
        let r = try report(codes, live: at([:]) + at(["RPM": 2500])), t = Date()
        for _ in 0..<5 { _ = Diagnosis(r) }
        let ms = Date().timeIntervalSince(t) * 200
        print("SPEED \(codes.count) კოდი: \(ms) მწმ"); XCTAssertLessThan(ms, 1500)
    }

    func testOldHistoryAndGarbage() throws {
        // 9.2-ში შენახულ ანგარიშს ახალი ველები არ აქვს
        let r = try report(["P0420"]), data = try JSONEncoder().encode(r)
        var o = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any]); o["live"] = nil; o["tests"] = nil
        let old = try JSONDecoder().decode(ScanReport.self, from: JSONSerialization.data(withJSONObject: o))
        XCTAssertEqual(Diagnosis(old).main?.id, "catalyst")
        XCTAssertEqual(Diagnosis(ScanReport(simulation: false, vehicle: VehicleProfile(), adapter: AdapterInfo(), proto: .can11_500, obdResponds: false)).conclusions, [])
        var g = SeededRNG(9)
        for _ in 0..<300 {
            let keys = ["RPM", "VSS", "ECT", "IAT", "VPWR", "MAF", "LONGFT1", "SHRTFT1", "MAP", "O2S11", "FRP", "DPF1_DP", "RUNTM", "FUELSYS1"]
            let rows = (0..<8).map { _ in Dictionary(uniqueKeysWithValues: keys.filter { _ in Bool.random(using: &g) }.map { ($0, [Double.nan, .infinity, -1e9, 0, 1e9, Double.random(in: -300...9000, using: &g)].randomElement(using: &g)!) }) }
            for c in Diagnosis(try report(["P0171"], live: rows)).conclusions { XCTAssertFalse(c.title.contains("nan") || c.evidence.contains { $0.text.contains("nan") || $0.text.contains("inf") }) }
        }
    }
}

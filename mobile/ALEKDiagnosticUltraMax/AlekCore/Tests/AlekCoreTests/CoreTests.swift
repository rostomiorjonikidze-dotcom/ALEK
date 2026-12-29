import XCTest
@testable import AlekCore

/// სწრაფი ტესტები მუდმივი საცნობარო პასუხებით. მასობრივი სცენარები: tools/lab
final class CoreTests: XCTestCase {
    static let db = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../App/Resources/Database").standardized
    static let cat = try! Catalog(directory: db)
    var cat: Catalog { Self.cat }
    func b(_ s: String) -> [UInt8] { ResponseParser.bytes(Substring(s.filter { $0 != " " }))! }
    func pid(_ p: UInt8, _ s: String, _ i: Int = 0) throws -> Double { guard case .number(let n)? = try cat.sae()[p]!.signals[i].decode(b(s)) else { throw XCTSkip("არ არის რიცხვი") }; return n }

    // MARK: დეკოდირება — SAE J1979-ის ცნობილი მაგალითები
    func testSAEFormulas() throws {
        XCTAssertEqual(try pid(0x0C, "1AF8"), 1726, accuracy: 1e-9)
        XCTAssertEqual(try pid(0x05, "7B"), 83, accuracy: 1e-9)
        XCTAssertEqual(try pid(0x0D, "64"), 100, accuracy: 1e-9)
        XCTAssertEqual(try pid(0x10, "07D0"), 20, accuracy: 1e-9)
        XCTAssertEqual(try pid(0x0F, "28"), 0, accuracy: 1e-9)
        XCTAssertEqual(try pid(0x42, "3A98"), 15, accuracy: 1e-9)
        XCTAssertEqual(try pid(0x04, "FF"), 100, accuracy: 1e-9)
        XCTAssertEqual(try pid(0x06, "80"), 0, accuracy: 1e-9)
    }

    func testDTCCodes() {
        XCTAssertEqual(DTCCodec.code(0x01, 0x71), "P0171")
        XCTAssertEqual(DTCCodec.code(0xC1, 0x00), "U0100")
        XCTAssertEqual(DTCCodec.code(0x41, 0x23), "C0123")
        XCTAssertEqual(DTCCodec.code(0x90, 0x1A), "B101A")
        // CAN: მესამე ბაიტი რაოდენობაა და კოდის ნაწილი არ არის (V8-ის ხარვეზი)
        XCTAssertEqual(DTCCodec.j1979(b("43 02 01 71 04 20"), can: true, state: .confirmed).map(\.code), ["P0171", "P0420"])
        XCTAssertEqual(DTCCodec.j1979(b("43 01 71 04 20 00 00"), can: false, state: .confirmed).map(\.code), ["P0171", "P0420"])
        XCTAssertEqual(DTCCodec.uds(b("59 02 FF 02 99 00 2F C1 00 87 08")).map(\.full), ["P0299", "U0100-87"])
        XCTAssertTrue(DTCCodec.uds(b("59 02 FF")).isEmpty)
    }

    // MARK: კადრები
    func testISOTPInterleaved() {
        let t = "7E8 10 0B 59 02 FF 01 71 00\r7E9 10 09 49 04 01 41 42 43\r7E8 21 2F 04 20 00\r7E9 21 44 45 46"
        let r = ResponseParser.parse(t, proto: .can11_500)
        XCTAssertEqual(r.messages.count, 2)
        // გამოცხადებულია 11 ბაიტი, მოვიდა 10 — სია სრული არ არის
        XCTAssertEqual(r.messages.first { $0.source == 0x7E8 }?.complete, false)
        let ok = ResponseParser.parse("7E8 10 0A 59 02 FF 01 71 00\r7E9 10 09 49 04 01 41 42 43\r7E8 21 2F 04 20 00 09 55 55\r7E9 21 44 45 46 55 55 55 55", proto: .can11_500)
        XCTAssertEqual(ok.messages.first { $0.source == 0x7E8 }?.payload, b("59 02 FF 01 71 00 2F 04 20 00"))
        XCTAssertEqual(ok.messages.first { $0.source == 0x7E9 }?.payload, b("49 04 01 41 42 43 44 45 46"))
    }
    func testLostFrameIsIncomplete() {
        let r = ResponseParser.parse("7E8101490201574155\r7E8225A5A5A314B5A41", proto: .can11_500)
        XCTAssertFalse(r.messages.contains(where: \.complete))
    }
    func testLegacyChecksum() {
        XCTAssertEqual(ResponseParser.parse("48 6B 10 41 05 7B 84", proto: .iso9141).messages.first?.complete, true)
        XCTAssertEqual(ResponseParser.parse("48 6B 10 41 05 7C 84", proto: .iso9141).messages.first?.complete, false)
    }
    func testFaultTokens() {
        XCTAssertEqual(ResponseParser.parse("NO DATA", proto: .can11_500).fault, .noData)
        XCTAssertEqual(ResponseParser.parse("BUS INIT: ...ERROR", proto: .kwpFast).fault, .busInit)
        XCTAssertEqual(ResponseParser.parse("CAN ERROR", proto: .can11_500).fault, .canError)
    }

    // MARK: VIN, მონიტორები
    func testVIN() {
        let v = VIN("1M8GDM9AXKP042788")
        XCTAssertEqual(v?.checkDigitOK, true)
        XCTAssertNil(VIN("1M8GDM9AXKP04278"))
        XCTAssertNil(VIN("IOQGDM9AXKP042788"))
        XCTAssertEqual(VIN("ZAREAEBN0J7512345")?.make, "Alfa Romeo")
        XCTAssertEqual(VIN("VF3LBBHZHES123456")?.make, "Peugeot")
        XCTAssertEqual(VIN("VF7NCBHZHES123456")?.make, "Citroën")
    }
    func testDieselReadiness() throws {
        let r = try XCTUnwrap(Readiness.decode(b("41 01 82 0F EB 40")))
        XCTAssertTrue(r.mil); XCTAssertTrue(r.diesel); XCTAssertEqual(r.dtcCount, 2)
        XCTAssertEqual(r.monitors.first { $0.id == "dpf" }?.complete, false)
        XCTAssertEqual(r.monitors.first { $0.id == "nmhc" }?.available, true)
    }
    func testMode06() {
        let t = MonitorTest.decode(b("46 21 80 24 00 5A 00 14 00 FF"))
        XCTAssertEqual(t.count, 1); XCTAssertEqual(t[0].value, 90); XCTAssertTrue(t[0].passed)
    }

    // MARK: ბაზა
    func testCatalog() throws {
        let makes = try cat.makes()
        XCTAssertGreaterThanOrEqual(makes.count, 148)
        for m in ["Alfa Romeo", "smart", "Peugeot", "Citroën", "DS", "Opel", "BMW", "Toyota", "Mercedes-Benz", "Volkswagen", "Ford", "Hyundai", "Renault", "Fiat"] { XCTAssertTrue(makes.contains(m), m); XCTAssertFalse(try cat.models(make: m).isEmpty, m) }
        for m in makes { XCTAssertFalse(try cat.models(make: m).isEmpty, "მარკა მოდელების გარეშე: \(m)") }      // მარკის არჩევისას ცარიელი სია არ უნდა გაიხსნას
        XCTAssertEqual(BodyType.of(make: "Alpine", model: "A110"), .coupe)
        XCTAssertGreaterThan(try cat.dtcCodesCount(), 9500)
        XCTAssertFalse(try cat.psaCandidates(cars: cat.psaCars(make: "Opel", model: "Corsa", year: 2021)).isEmpty)
    }
    /// ყოველი PSA მანქანა, რომელსაც წყაროში ABS-ის კვანძი აქვს: აპმა მისი მისამართი უნდა იცოდეს
    func testEveryPSACarKnowsItsABS() throws {
        var n = 0, bags = 0
        for (car, brand) in try cat.allPSACars() where car.arch.hasPrefix("AEE2004") || car.arch.hasPrefix("AEE2010") {
            let nodes = Set(try cat.core.query("select node from psa_node where car=?", [.int(car.id)]) { $0.str(0) }), c = try cat.psaCandidates(cars: [car])
            XCTAssertEqual(Set(c.map(\.id)).count, c.count, car.name)
            if nodes.contains("ABS") { n += 1; XCTAssertTrue(c.contains { $0.zone == "brakes" && $0.titleKA.contains("ABS") }, "\(brand) \(car.name) \(car.arch)") }
            if nodes.contains("RBG") { bags += 1; XCTAssertTrue(c.contains { $0.zone == "airbag" && $0.titleKA.contains("ბალიშ") }, "\(brand) \(car.name) \(car.arch)") }
        }
        XCTAssertGreaterThan(n, 300); XCTAssertGreaterThan(bags, 300)
    }
    func testPSAGenerationFollowsYear() throws {
        func names(_ mk: String, _ m: String, _ y: Int?) throws -> Set<String> { Set(try cat.psaCars(make: mk, model: m, year: y).map(\.name)) }
        XCTAssertEqual(try names("Peugeot", "3008", 2018), ["3008 II"])
        XCTAssertEqual(try names("Peugeot", "3008", 2012).filter { !$0.contains("China") }, ["3008"])
        XCTAssertEqual(try names("Peugeot", "3008", 2025), ["3008 III"])
        XCTAssertTrue(try names("Peugeot", "3008", nil).isSuperset(of: ["3008", "3008 II", "3008 III"]))
        XCTAssertTrue(try names("Citroën", "C4", 2022).contains("C4 III")); XCTAssertFalse(try names("Citroën", "C4", 2022).contains("C4 Cactus"))
        XCTAssertTrue(try names("Opel", "Corsa", 2021).contains("Corsa F"))
        XCTAssertTrue(try names("Opel", "Corsa", 2010).isEmpty)        // GM-ის Corsa D: PSA-ს მისამართები არ ეკითხება
        XCTAssertFalse(try names("Peugeot", "3008", 2008).isEmpty)
        XCTAssertTrue(try cat.candidates(make: "Peugeot", model: "3008", year: 2018, is29: false).contains { $0.address.req == 0x6AD && $0.zone == "brakes" })
        XCTAssertTrue(try cat.candidates(make: "Peugeot", model: "3008", year: 2018, is29: false).contains { $0.address.req == 0x744 && $0.zone == "airbag" })
    }
    func testEveryDTCIsGeorgian() throws {
        let rows = try cat.core.query("select code from dtc") { $0.text(0) }
        for c in rows {
            let i = try cat.dtc(RawDTC(code: c, raw: "", states: [.confirmed]), make: nil)
            XCTAssertTrue(i.titleKA.unicodeScalars.contains { (0x10D0...0x10FF).contains($0.value) }, c)
            XCTAssertFalse(i.titleKA.unicodeScalars.contains { (0x1C90...0x1CBF).contains($0.value) }, "მთავრული: \(c)")
        }
    }
    /// ქარხნული კოდი მარკის მიხედვით: მნიშვნელობები ცნობილია ღია წყაროებიდან, ბაზისგან დამოუკიდებლად
    func testMakeSpecificCodes() throws {
        func t(_ c: String, _ m: String) throws -> DTCInfo { try cat.dtc(RawDTC(code: c, raw: c, states: [.confirmed]), make: m) }
        for (c, m, w) in [("P1135", "Toyota", "heater"), ("P1259", "Honda", "VTEC"), ("P1684", "Dodge", "battery"), ("P1188", "BMW", "fuel"), ("P1345", "Chevrolet", "CMP")] {
            let i = try t(c, m)
            XCTAssertTrue(i.titleEN.lowercased().contains(w.lowercased()), "\(m) \(c): \(i.titleEN)")
            XCTAssertNotNil(i.titleKA.rangeOfCharacter(from: CharacterSet(charactersIn: "ა"..."ჰ")))
        }
        // ჯგუფის მარკა იმავე კოდს იყენებს; უცნობი კოდი კი ზუსტ აღწერას არ იგონებს
        XCTAssertFalse(try t("P1345", "Buick").titleEN.isEmpty)
        let u = try t("P13FE", "Opel")
        XCTAssertTrue(u.source.isEmpty && u.titleEN.isEmpty); XCTAssertTrue(u.titleKA.contains("ანთების"))
        XCTAssertTrue(try cat.makes().contains("RAM") && cat.makes().contains("Cupra"))
        XCTAssertTrue(try cat.searchDTC("P1259", make: "Honda").contains { $0.code == "P1259" }); XCTAssertFalse(try cat.searchDTC("P1259").contains { $0.code == "P1259" && $0.titleKA.isEmpty })
        XCTAssertFalse(try cat.searchDTC("VTEC", make: "Honda").isEmpty)
    }

    func testBodyTypes() {
        XCTAssertEqual(BodyType.of(make: "smart", model: "ForTwo"), .city)
        XCTAssertEqual(BodyType.of(make: "Citroën", model: "C4 Cactus"), .suv)
        XCTAssertEqual(BodyType.of(make: "Peugeot", model: "308"), .hatch)
        XCTAssertEqual(BodyType.of(make: "Peugeot", model: "308 SW"), .wagon)
        XCTAssertEqual(BodyType.of(make: "Alfa Romeo", model: "Giulia"), .sedan)
        XCTAssertEqual(BodyType.of(make: "Citroën", model: "Jumper"), .van)
    }

    // MARK: სრული დიაგნოსტიკა სიმულატორზე
    func demo(_ a: AdapterProfile = .genuine15, plan: FaultPlan = FaultPlan()) throws -> (SimVehicle, VehicleProfile, SimELM, DiagnosticEngine) {
        let (v, p) = try SimBuilder.demo(catalog: cat)
        var x = a; x.latency = 0
        let sim = SimELM(vehicle: v, profile: x, plan: plan, seed: 1)
        return (v, p, sim, DiagnosticEngine(link: sim, catalog: cat, timeScale: 0.02))
    }
    /// „ქარხნული“ სენსორები აპის თანმიმდევრობით: ძებნა და პირველივე წრეზე ყველა ნაპოვნის მნიშვნელობა
    func testManufacturerSensorsAreReadAfterSearch() async throws {
        let (v, p, _, e) = try demo(.genuine22)
        _ = try await e.connect(); _ = try await e.detect(); _ = try await e.saeCommands()
        let all = try e.extendedCommands(vehicle: p).commands, ok = try await e.probe(all)
        XCTAssertGreaterThan(ok.count, 10); XCTAssertLessThan(ok.count, all.count)
        for c in ok { XCTAssertTrue(v.ecus.contains { $0.address.req == c.address.req && $0.data[c.payload] != nil }, c.id) }
        for try await r in e.live(ok) { XCTAssertEqual(Set(r.map { String($0.id.prefix { $0 != "." }) }), Set(ok.map(\.id))); break }
        await e.disconnect()
    }
    func testDemoScan() async throws {
        let (v, p, _, e) = try demo()
        let r = try await e.fullScan(vehicle: p) { _ in }
        XCTAssertTrue(r.simulation); XCTAssertTrue(r.complete)
        XCTAssertEqual(r.vin?.text, "VF3MCYHZRJS123456")
        XCTAssertEqual(r.dtcCount, v.ecus.reduce(0) { $0 + $1.stored.count + $1.pending.count })
        XCTAssertEqual(r.reachable.count, v.ecus.count)
        XCTAssertTrue(v.ecus.allSatisfy { $0.cleared == 0 })
        XCTAssertFalse(r.modules.filter { !$0.reachable }.contains { $0.health != .unknown })
        let h = ReportBuilder.html(r); XCTAssertTrue(h.contains("სიმულაცია")); XCTAssertTrue(h.contains("P0299"))
        XCTAssertTrue(ReportBuilder.csv(r).contains("P2463")); XCTAssertEqual(Diagnosis(r).main?.id, "underboost"); XCTAssertTrue(ReportBuilder.html(r).contains("ტურბო საჭირო წნევას ვერ ქმნის"))
    }
    func testParallelTasksDoNotMixAddresses() async throws {
        let (v, p, _, e) = try demo()
        _ = try await e.connect(); _ = try await e.detect()
        let cmds = try await e.saeCommands()
        async let live: Int = { var n = 0; for _ in 0..<25 { n += try await e.poll(cmds).count }; return n }()
        async let scan = e.fullScan(vehicle: p) { _ in }
        let (n, r) = try await (live, scan)
        XCTAssertGreaterThan(n, 200); XCTAssertEqual(r.dtcCount, v.ecus.reduce(0) { $0 + $1.stored.count + $1.pending.count })
        let again = try await e.fullScan(vehicle: p) { _ in }
        XCTAssertEqual(r.modules.map { [$0.id] + $0.dtcs.map(\.raw.full) }, again.modules.map { [$0.id] + $0.dtcs.map(\.raw.full) })
    }
    /// ბლოკი მხოლოდ საერთო მოთხოვნას პასუხობს; მეორე ვარიანტში მისი მისამართიც არასტანდარტულია.
    /// ასე იქცევა Ircama ELM327-emulator 3.0.4: სენსორები არ იკითხებოდა, შეცდომები კი ანგარიშში არ ხვდებოდა.
    func testBlocksThatAnswerOnlySharedRequests() async throws {
        for odd in [false, true] {
            var a = AdapterProfile.genuine15; a.openFilter = odd      // ნამდვილი ELM327 7E7-ს არ აჩვენებს, ზოგი კლონი კი აჩვენებს
            let (v, p, _, e) = try demo(a)
            let eng = v.ecus.first { $0.obd }!
            eng.functionalOnly = true
            if odd { eng.address = ECUAddress(req: 0x7DF, resp: 0x7E7) }
            let r = try await e.fullScan(vehicle: p) { _ in }
            let m = try XCTUnwrap(r.modules.first { $0.address.resp == eng.address.resp && $0.reachable })
            XCTAssertEqual(Set(m.dtcs.map(\.raw.code)), Set((eng.stored + eng.pending).map(\.code)), "\(odd)")
            XCTAssertFalse(m.dtcs.isEmpty); XCTAssertEqual(m.zone, "engine")
            XCTAssertFalse(try XCTUnwrap(r.freeze).items.isEmpty)
            let c = try await e.saeCommands(), n = try await e.poll(c).map(\.id), again = try await e.poll(c).map(\.id)
            XCTAssertGreaterThan(c.count, 10); XCTAssertEqual(Set(n), Set(again))
            XCTAssertGreaterThanOrEqual(n.count, c.count)
            let mt = try await e.monitorTests(); XCTAssertEqual(mt.isEmpty, odd, "\(odd)")   // მრავალკადრიან პასუხს ადაპტერი უცნობი მისამართიდან ვერ აგრძელებინებს
        }
    }
    // MARK: K-Line-ის ცალკეული ბლოკები

    /// Alfa Romeo GT: ძრავა მე-7 კონტაქტზე, ABS 1-ლზე, ბალიშები მე-3-ზე.
    /// ABS-ის პასუხები ნამდვილია: Bosch ABS 8.0, ჩაწერილი ELM327-ით Opel Combo 2007-ზე (18 00 FF 00 → 58 01 E1 05 E4).
    func alfa(_ a: AdapterProfile = .genuine15, pins: Set<Int> = [7], home: OBDProtocol = .kwpFast, abs: ECUAddress.Line = .fast, plan: FaultPlan = FaultPlan()) -> (SimVehicle, VehicleProfile, SimELM, DiagnosticEngine) {
        let (v, p) = SimBuilder.line(home: home, abs: abs)
        var x = a; x.latency = 0; x.pins = pins
        let sim = SimELM(vehicle: v, profile: x, plan: plan, seed: 9)
        return (v, p, sim, DiagnosticEngine(link: sim, catalog: cat, timeScale: 0.02))
    }
    func testUnreachedABSIsGreyNotHidden() async throws {
        let (v, p, _, e) = alfa(); v.ecus[0].stored = []
        let r = try await e.fullScan(vehicle: p) { _ in }
        XCTAssertEqual(r.reachable.map(\.zone), ["engine"]); XCTAssertEqual(r.health, .ok); XCTAssertEqual(r.overall, .unknown)
        let b = try XCTUnwrap(r.modules.first { $0.zone == "brakes" }); XCTAssertEqual(b.health, .unknown); XCTAssertTrue(b.noteKA.contains("Adapter 1")); XCTAssertTrue(b.noteKA.contains("გარანტია არ არის"))
        XCTAssertTrue(try XCTUnwrap(r.modules.first { $0.zone == "airbag" }).noteKA.contains("Adapter 2"))
        XCTAssertEqual(r.uncheckedKA, "ABS და ბალიშები არ შემოწმებულა")
        // ძრავა უკვე CAN-ზეა, ABS კი ისევ K-Line-ზე: მიზეზი აქაც უნდა ჩანდეს
        let (w, _, _, x) = alfa(home: .can11_500); w.ecus[0].address = ECUAddress(req: 0x7E0, resp: 0x7E8)
        let c = try await x.fullScan(vehicle: p) { _ in }
        XCTAssertEqual(c.modules.filter { $0.zone == "brakes" }.map(\.id), ["none-brakes"]); XCTAssertTrue(c.unchecked.allSatisfy { $0.noteKA.contains("Adapter") }); XCTAssertEqual(c.unchecked.count, 2)
        XCTAssertTrue(ReportBuilder.html(r).contains("ABS და ბალიშები არ შემოწმებულა")); XCTAssertTrue(ReportBuilder.text(r).contains("არ შემოწმებულა"))
    }
    func testABSOverAdapterCable() async throws {
        for (home, kind) in [(OBDProtocol.kwpFast, ECUAddress.Line.fast), (.kwpSlow, .slow), (.iso9141, .fast), (.iso9141, .slow), (.can11_500, .fast)] {
            let (v, p, _, e) = alfa(pins: [7, 1], home: home, abs: kind); let n = "\(home) \(kind)"
            if home.isCAN { v.ecus[0].address = ECUAddress(req: 0x7E0, resp: 0x7E8) }
            let r = try await e.fullScan(vehicle: p) { _ in }
            let b = try XCTUnwrap(r.modules.first { $0.zone == "brakes" && $0.reachable }, n)
            XCTAssertEqual(b.dtcs.map(\.raw.code), ["U2105"], n); XCTAssertEqual(b.dtcs[0].raw.states, [.active, .confirmed]); XCTAssertEqual(b.address, .line(0x28, kind))
            XCTAssertTrue(b.ident.contains { $0.value.contains("ABS8.0") }, "\(b.ident)")
            XCTAssertEqual(r.modules.first { $0.zone == "engine" }?.dtcs.map(\.raw.code), ["P0340"], n)
            XCTAssertEqual(r.unchecked.map(\.zone), ["airbag"], n)
            // ცალკეული ბლოკის შემდეგ ძრავის სენსორები ისევ უნდა იკითხებოდეს
            let c = try await e.saeCommands(), live = try await e.poll(c); XCTAssertGreaterThan(live.count, 8, n)
            XCTAssertTrue(v.ecus.allSatisfy { $0.cleared == 0 })
            let left = try await e.clear(b, make: "Alfa Romeo", confirmed: true); XCTAssertTrue(left.dtcs.isEmpty, n)
            XCTAssertEqual(v.ecus.map(\.cleared), [0, 1, 0], n)
            let again = try await e.poll(c); XCTAssertGreaterThan(again.count, 8, n)
        }
    }
    /// გადამყვანი მხოლოდ 1-ლ კონტაქტს აერთებს: ძრავა არ ჩანს, ABS კი უნდა წაიკითხოს
    func testLineOnlyScan() async throws {
        for scope in [ScanScope.line, .all] {
            let (v, p, _, e) = alfa(pins: [1])
            let r = try await e.fullScan(vehicle: p, scope: scope) { _ in }
            if scope == .line { XCTAssertEqual(r.reachable.map(\.zone), ["brakes"]); XCTAssertTrue(try XCTUnwrap(r.modules.first { $0.zone == "engine" }).noteKA.contains("გადამყვანი")); XCTAssertEqual(r.dtcCount, 1); XCTAssertTrue(r.notes.isEmpty, "\(r.notes)"); XCTAssertTrue(r.canScanLine) }
            else { XCTAssertEqual(r.reachable.map(\.zone), ["brakes"]); XCTAssertTrue(r.modules.contains { $0.zone == "brakes" && $0.dtcs.map(\.raw.code) == ["U2105"] }) }
            let b = try XCTUnwrap(r.modules.first { $0.zone == "brakes" }), left = try await e.clear(b, make: "Alfa Romeo", confirmed: true)
            XCTAssertTrue(left.dtcs.isEmpty); XCTAssertEqual(v.ecus.map(\.cleared), [0, 1, 0])
            let f = try await e.sweepAll(); XCTAssertEqual(f, [.line(0x28, .fast)])
        }
    }
    func testCloneWithoutLineCommands() async throws {
        let (_, p, _, e) = alfa(.cloneWeak, pins: [7, 1])
        let r = try await e.fullScan(vehicle: p) { _ in }
        XCTAssertEqual(r.reachable.map(\.zone), ["engine"]); XCTAssertEqual(r.dtcCount, 1)
        XCTAssertTrue(try XCTUnwrap(r.modules.first { $0.zone == "brakes" }).noteKA.contains("STN"))
    }
    /// ბლოკის ძებნისას პასუხი ერთხელ დაიკარგა: ბლოკი მაინც უნდა მოიძებნოს („პასუხი დაიკარგა“ და „ბლოკი დუმს“ სხვადასხვაა)
    func testLostProbeReply() async throws {
        let (v, p, s0, e0) = try demo(); _ = try await e0.fullScan(vehicle: p) { _ in }
        let h = s0.history; XCTAssertEqual(h.count, s0.commands)
        var header = "", at: [Int] = []
        let reqs = Set(v.ecus.map { String($0.address.req, radix: 16, uppercase: true) })
        for (i, c) in h.enumerated() {
            if c.hasPrefix("ATSH") { header = String(c.dropFirst(4)) }
            if c.hasPrefix("3E"), reqs.contains(header) { at.append(i + 1) }
        }
        XCTAssertGreaterThanOrEqual(at.count, 4)
        for i in at {
            var plan = FaultPlan(); plan.silentAtCommands = [i]
            let (_, _, s, x) = try demo(plan: plan); let r = try await x.fullScan(vehicle: p) { _ in }
            XCTAssertEqual(s.injected, 1); XCTAssertEqual(r.reachable.count, v.ecus.count, "ბრძანება \(i)")
        }
    }
    /// ნელი ადაპტერი: პასუხი ლოდინის დროზე გვიან მოდის. ის სხვა მოთხოვნის პასუხად არ უნდა ჩაითვალოს და კოდი არ უნდა დაიკარგოს.
    func testLateReplyIsNotTakenForTheNextOne() async throws {
        let (v, p, s0, e0) = try demo(); let r0 = try await e0.fullScan(vehicle: p) { _ in }, n = s0.commands
        func codes(_ r: ScanReport) -> [String: [String]] { Dictionary(r.modules.filter(\.reachable).map { ($0.address.label, $0.dtcs.map(\.raw.code).sorted()) }, uniquingKeysWith: { a, _ in a }) }
        let want = codes(r0); XCTAssertEqual(want.count, v.ecus.count)
        let bad = await withTaskGroup(of: String?.self) { g in
            for (k, at) in stride(from: 6, to: n, by: max(1, n / 60)).enumerated() {
                g.addTask {
                    var plan = FaultPlan(); plan.lateAtCommands = [at]; plan.lateBy = [0.05, 0.13, 0.18][k % 3]
                    guard let (_, _, s, x) = try? self.demo(plan: plan), let r = try? await x.fullScan(vehicle: p, progress: { _ in }) else { return "\(at): დიაგნოსტიკა ჩავარდა" }
                    let live = (try? await x.poll(try await x.saeCommands()).count) ?? 0
                    await x.disconnect()
                    let got = codes(r)
                    return s.injected == 1 && got == want && live > 7 ? nil : "\(at) \(plan.lateBy): \(s.history[max(0, at - 1)]) \(want.filter { got[$0.key] != $0.value }) → \(got.filter { want[$0.key] != $0.value }) სენსორი \(live)"
                }
            }
            var l: [String] = []; for await x in g { if let x { l.append(x) } }; return l
        }
        XCTAssertEqual(bad, [])
    }
    /// დაგვიანების შემდეგ პასუხები ერთი ბრძანებით ირეოდა: სენსორის ნაცვლად წინა ბრძანების „OK“ იკითხებოდა. თითო ბრძანება და სხვადასხვა დაგვიანება.
    func testLateReplyDoesNotShiftSensors() async throws {
        let units: [(UInt32, UInt32)] = [(0x763, 0x4E3), (0x7E0, 0x7E8), (0x750, 0x758)], cat = self.cat
        @Sendable func run(_ plan: FaultPlan) async throws -> (from: Int, to: Int, bad: [String]) {
            let ecus = units.map { u -> SimECU in
                let e = SimECU(name: "ბლოკი", address: ECUAddress(req: u.0, resp: u.1), style: .uds, obd: u.0 == 0x7E0); e.pids = [0x0C: [0, 0]]
                for d in UInt8(1)...8 { e.data[[0x22, 0x20, d]] = [d, UInt8(u.0 & 0xFF)] }
                return e
            }
            let s = SimELM(vehicle: SimVehicle(proto: .can11_500, ecus: ecus), plan: plan, seed: 1), e = DiagnosticEngine(link: s, catalog: cat, timeScale: 0.02)
            try await e.connect(); try await e.detect()
            let from = s.commands; var bad: [String] = []
            for u in units { for d in UInt8(1)...8 {
                do { let x = try await e.ask([0x22, 0x20, d], ECUAddress(req: u.0, resp: u.1)); if x != [0x62, 0x20, d, d, UInt8(u.0 & 0xFF)] { bad.append("\(u.0) \(d): \(x)") } } catch { bad.append("\(u.0) \(d): \(error)") }
            } }
            await e.disconnect(); return (from, s.commands, bad)
        }
        let r0 = try await run(FaultPlan()); XCTAssertEqual(r0.bad, []); XCTAssertGreaterThan(r0.to - r0.from, 30)
        for by in [0.06, 0.12, 0.18, 0.24] {
            let bad = await withTaskGroup(of: [String].self) { g in
                for at in stride(from: r0.from + 1, through: r0.to - 2, by: 2) { g.addTask { var p = FaultPlan(); p.lateAtCommands = [at, at + 1]; p.lateBy = by; return ((try? await run(p).bad) ?? ["ჩავარდა"]).map { "\(at): \($0)" } } }
                var l: [String] = []; for await x in g { l += x }; return l
            }
            XCTAssertEqual(bad, [], "\(by)")
        }
    }
    /// ადაპტერი გაიჭედა: კავშირი ღიაა, პასუხი კი აღარ მოდის. აპი თავიდან უნდა დაუკავშირდეს და დიაგნოსტიკა სრულად დაასრულოს.
    func testHungAdapterIsReconnected() async throws {
        let (v, p, s0, e0) = try demo(); let r0 = try await e0.fullScan(vehicle: p) { _ in }
        func codes(_ r: ScanReport) -> Set<String> { Set(r.modules.flatMap { m in m.dtcs.map { m.address.label + $0.raw.code } }) }
        for at in stride(from: 20, to: s0.commands, by: max(1, s0.commands / 8)) {
            var plan = FaultPlan(); plan.hangAtCommands = [at]
            let (_, _, s, x) = try demo(plan: plan); let r = try await x.fullScan(vehicle: p) { _ in }
            XCTAssertEqual(s.injected, 1); XCTAssertEqual(r.reconnects, 1, "\(at)"); XCTAssertEqual(r.reachable.count, v.ecus.count, "\(at)"); XCTAssertEqual(codes(r), codes(r0), "\(at)")
            await x.disconnect()
        }
    }
    func testLineSweepAndLostLink() async throws {
        let (_, _, _, e) = alfa(pins: [7, 1, 3]); _ = try await e.connect(); _ = try await e.detect()
        let f = try await e.sweepLine(); XCTAssertEqual(f, [.line(0x10, .fast), .line(0x28, .fast), .line(0x58, .fast)])
        let (_, p, s0, e0) = alfa(pins: [7, 1]); _ = try await e0.fullScan(vehicle: p) { _ in }
        for at in stride(from: 12, to: s0.commands, by: 5) {        // კავშირი წყდება ნებისმიერ ადგილას, მათ შორის ABS-თან მუშაობისას
            var plan = FaultPlan(); plan.dropLinkAtCommands = [at]
            let (_, _, _, x) = alfa(pins: [7, 1], plan: plan); let r = try await x.fullScan(vehicle: p) { _ in }
            XCTAssertEqual(Set(r.modules.flatMap { $0.dtcs.map(\.raw.code) }), ["U2105", "P0340"], "\(at)"); XCTAssertEqual(r.reconnects, 1, "\(at)")
        }
    }
    // MARK: ბლოკების ძებნა და VW TP 2.0

    /// ნამდვილი Audi A4 B8 (2009), ABS ბლოკი, vLinker ადაპტერი: Caruspex-ის ღია ჩანაწერი (issue #93). პასუხები სიტყვასიტყვითაა.
    final class TraceLink: ByteLink, @unchecked Sendable {
        let name = "ჩანაწერი", isSimulation = true
        private let q = DispatchQueue(label: "trace"); private var out: AsyncStream<LinkEvent>.Continuation?, buf: [UInt8] = [], header = ""
        private(set) var sent: [String] = []
        static let replies: [String: [String]] = [
            "7DF 0100": ["7E8 06 41 00 98 3B 80 13"], "200 03C00010000301": ["203 00 D0 00 03 A3 04 01"], "4A3 A00F8AFF32FF": ["300 A1 0F 8A FF 4A FF"],
            "4A3 1000021089": ["300 B1", "300 10 00 02 50 89"], "4A3 1100041802FF00": ["300 B2", "300 21 00 08 58 02 02 14 22", "300 12 05 24 ED"], "4A3 12000314FF00": ["300 B3", "300 13 00 03 54 FF 00"], "4A3 A8": ["300 A8"]
        ]
        func open() async throws -> AsyncStream<LinkEvent> { let (s, c) = AsyncStream<LinkEvent>.makeStream(); q.sync { out = c }; return s }
        func close() async { q.sync { out?.finish(); out = nil } }
        func write(_ b: [UInt8]) async throws { q.sync { for x in b { if x == 13 { answer(String(decoding: buf, as: UTF8.self)); buf = [] } else { buf.append(x) } } } }
        private func answer(_ c: String) {
            sent.append(c)
            var r = ["OK"]
            if c == "ATZ" || c == "ATI" || c == "ATWS" { r = ["ELM327 v1.5"] } else if c == "ATDPN" { r = ["6"] } else if c == "ATRV" { r = ["12.4V"] } else if c.hasPrefix("ATSH") { header = String(c.dropFirst(4)) }
            else if !c.hasPrefix("AT") { r = Self.replies[(header.isEmpty ? "7DF" : header) + " " + c]?.map { $0.replacingOccurrences(of: " ", with: "") } ?? ["NO DATA"] }
            out?.yield(.data(Array((r.joined(separator: "\r") + "\r\r>").utf8)))
        }
    }
    func testTP20RealTrace() async throws {
        let l = TraceLink(), e = DiagnosticEngine(link: l, catalog: cat, timeScale: 0.02), abs = ECUAddress.line(0x03, .tp20)
        try await e.connect(); let d = try await e.detect(preferred: .can11_500); XCTAssertEqual(d.proto, .can11_500)
        let o = try await e.opens(abs); XCTAssertEqual(o, true)
        // ჩანაწერში სია ერთხელ არის წაკითხული, ამიტომ აქ ცალკეული მოთხოვნები მოწმდება და არა ორმაგი წაკითხვა
        let ses = try await e.session.request([0x10, 0x89], to: abs, retries: 0); XCTAssertEqual(ses, [0x50, 0x89])
        let r = DTCCodec.vag(try await e.session.request([0x18, 0x02, 0xFF, 0x00], to: abs, retries: 0))
        XCTAssertEqual(r.map(\.code), ["00532", "01316"]); XCTAssertEqual(r.map(\.status), [0x22, 0xED])
        let w = try cat.dtc(r[0], make: "Audi", vehicle: VehicleProfile(make: "Audi", model: "A4", year: 2009), address: abs, zone: "brakes")
        XCTAssertTrue(w.titleKA.contains("ძაბვა"), w.titleKA)       // 00532 — კვების ძაბვა
        let c = try await e.session.request([0x14, 0xFF, 0x00], to: abs, retries: 0); XCTAssertEqual(c, [0x54, 0xFF, 0x00])
        try await e.session.leaveUnits()
        XCTAssertTrue(l.sent.contains("A8")); XCTAssertEqual(l.sent.suffix(3), ["ATCAF1", "ATCFC1", "ATSP6"])
    }
    func testVAGAndClass2Codes() {
        // VCDS-ის ცნობილი წყვილები: 17704 — P1296, 16684 — P0300
        XCTAssertEqual(DTCCodec.vag(b("58 02 45 28 22 41 2C 22")).map(\.code), ["P1296", "P0300"])
        XCTAssertEqual(DTCCodec.vag(b("58 03 05 24 ED 41 54 22 02 14 22")).map(\.code), ["01316", "P0340", "00532"])
        XCTAssertEqual(DTCCodec.class2([b("59 40 35 12"), b("59 C1 00 02"), b("59 00 00 FF")]).map(\.code), ["C0035", "U0100"])
        XCTAssertTrue(DTCCodec.class2([b("59 00 00 FF")]).isEmpty)
    }
    func testChryslerReplyAddresses() throws {      // opendbc: CHRYSLER_RX_OFFSET = -0x280
        for m in ["Jeep", "Dodge", "Chrysler", "RAM"] {
            let u = try cat.units(make: m)
            XCTAssertEqual(u.filter { $0.address.req == 0x747 }.map(\.address.resp), [0x4C7], m); XCTAssertEqual(u.filter { $0.address.req == 0x744 }.map(\.address.resp), [0x4C4], m)
        }
        XCTAssertEqual(try cat.units(make: "Volkswagen").first { $0.address.req == 0x713 }?.address.resp, 0x77D)
    }
    func testSearchFindsUnknownBlockAndAvoidsAlarm() async throws {
        func car(_ make: String) -> (SimVehicle, DiagnosticEngine) {
            let eng = SimECU(name: "ძრავა", address: ECUAddress(req: 0x7E0, resp: 0x7E8), style: .uds, obd: true); var r = SeededRNG(4); eng.pids = SimBuilder.enginePIDs(diesel: false, &r)
            let abs = SimECU(name: "ABS", address: ECUAddress(req: 0x70B, resp: 0x48B), style: .uds); abs.stored = [SimDTC("C0035", ftb: 0x11)]; abs.data[[0x22, 0xF1, 0x97]] = Array("ESP MK100".utf8)
            let bcm = SimECU(name: "სიგნალიზაცია", address: ECUAddress(req: 0x740, resp: 0x748), style: .uds)
            let v = SimVehicle(proto: .can11_500, ecus: [eng, abs, bcm]); return (v, DiagnosticEngine(link: SimELM(vehicle: v, seed: 3), catalog: cat, timeScale: 0.02))
        }
        let (v, e) = car("MG"), r = try await e.fullScan(vehicle: VehicleProfile(make: "MG", model: "ZS", year: 2021)) { _ in }
        let m = try XCTUnwrap(r.modules.first { $0.zone == "brakes" && $0.reachable }); XCTAssertEqual(m.address, ECUAddress(req: 0x70B, resp: 0x48B)); XCTAssertEqual(m.dtcs.map(\.raw.full), ["C0035-11"])
        XCTAssertTrue(v.ecus[2].received.isEmpty); XCTAssertEqual(r.unchecked.map(\.zone), ["airbag"]); XCTAssertNotEqual(r.overall, .ok)
        let f = try await e.sweepAll(make: "MG"); XCTAssertEqual(Set(f.map(\.req)), [0x7E0, 0x70B]); XCTAssertTrue(v.ecus[2].received.isEmpty)
        let (_, h) = car("Honda"); _ = try await h.connect(); _ = try await h.detect(); let g = try await h.sweepAll(make: "Honda"); XCTAssertEqual(Set(g.map(\.req)), [0x7E0, 0x70B, 0x740])
    }
    func testClassifyNeedsRealWords() {
        func c(_ t: String, _ v: String) -> String? { Coverage.classify([IdentItem(title: t, value: v)])?.zone }
        XCTAssertEqual(c("სისტემა", "J104  C1 440_ESP MK60EC1"), "brakes"); XCTAssertEqual(c("სისტემა", "AirbagVW20SMEAU"), "airbag"); XCTAssertEqual(c("სისტემა", "EPS_ZFLS Kl. 74"), "steering")
        XCTAssertNil(c("ნაწილის ნომერი", "ABS1234")); XCTAssertNil(c("სისტემა", "XABSORBER")); XCTAssertNil(c("სისტემა", "1K0907"))
    }
    func testParkingBrakeDoesNotHideABS() async throws {        // მხოლოდ სადგომი მუხრუჭის ბლოკი პასუხობს: მუხრუჭები მწვანე არ უნდა იყოს
        let eng = SimECU(name: "ძრავა", address: ECUAddress(req: 0x7E0, resp: 0x7E8), style: .uds, obd: true); eng.pids = [0x0C: [0, 0], 0x0D: [0]]
        let e = DiagnosticEngine(link: SimELM(vehicle: SimVehicle(proto: .can11_500, ecus: [eng, SimECU(name: "EPB", address: .line(0x19, .tp20), style: .kwp)]), seed: 2), catalog: cat, timeScale: 0.02)
        let r = try await e.fullScan(vehicle: VehicleProfile(make: "Volkswagen", model: "Passat", year: 2007)) { _ in }
        XCTAssertTrue(r.modules.contains { $0.address == .line(0x19, .tp20) && $0.health == .ok })
        XCTAssertEqual(r.health(zone: "brakes"), .unknown); XCTAssertEqual(r.unchecked.map(\.zone), ["brakes", "airbag"]); XCTAssertEqual(r.overall, .unknown)
    }
    func testRenaultClimateIsNotABS() { XCTAssertEqual(LineUnits.list("Renault").filter { $0.id == 0x29 }.map(\.zone), ["climate"]); XCTAssertEqual(LineUnits.list("Opel").filter { $0.id == 0x29 }.map(\.zone), ["brakes"]) }
    func testCoreBlocksAlwaysListed() async throws {
        let eng = SimECU(name: "ძრავა", address: ECUAddress(req: 0x7E0, resp: 0x7E8), style: .uds, obd: true); eng.pids = [0x0C: [0, 0], 0x0D: [0]]
        for (make, model, word) in [("Peugeot", "308", "3/8"), ("Ford", "Focus", "MS-CAN"), ("Toyota", "Corolla", "")] {
            let e = DiagnosticEngine(link: SimELM(vehicle: SimVehicle(proto: .can11_500, ecus: [eng]), seed: 2), catalog: cat, timeScale: 0.02)
            let r = try await e.fullScan(vehicle: VehicleProfile(make: make, model: model, year: 2012)) { _ in }
            for (z, _) in Coverage.core where z != "engine" { XCTAssertTrue(r.modules.contains { $0.zone == z && $0.health == .unknown && $0.noteKA.count > 20 }, "\(make) \(z)") }
            XCTAssertEqual(r.overall, .unknown); if !word.isEmpty { XCTAssertTrue(r.modules.contains { $0.noteKA.contains(word) }, make) }
        }
    }

    func testOldReportsStillOpen() throws {      // 9.1-ის შენახულ ანგარიშებში K-Line-ის ველი არ არის
        let a = try JSONDecoder().decode(ECUAddress.self, from: Data(#"{"req":2016,"resp":2024,"is29":false}"#.utf8)); XCTAssertEqual(a, ECUAddress(req: 0x7E0, resp: 0x7E8))
        let l = try JSONDecoder().decode(ECUAddress.self, from: JSONEncoder().encode(ECUAddress.line(0x28, .slow))); XCTAssertEqual(l, .line(0x28, .slow))
    }

    func testReconnectKeepsResult() async throws {
        let (_, p, _, e0) = try demo(); let a = try await e0.fullScan(vehicle: p) { _ in }
        var plan = FaultPlan(); plan.dropLinkAtCommands = [40, 90]; plan.failOpens = 1
        let (_, _, _, e) = try demo(plan: plan); let r = try await e.fullScan(vehicle: p) { _ in }
        XCTAssertGreaterThanOrEqual(r.reconnects, 1)
        XCTAssertEqual(r.modules.map { $0.dtcs.map(\.raw.full) }, a.modules.map { $0.dtcs.map(\.raw.full) })
    }
    func testPermanentLossThrows() async throws {
        var plan = FaultPlan(); plan.dropLinkAtCommands = [30]; plan.failOpens = 99
        let (_, p, _, e) = try demo(plan: plan)
        do { _ = try await e.fullScan(vehicle: p) { _ in }; XCTFail("უნდა ჩავარდეს") } catch { XCTAssertEqual(error as? ELMFault, .linkClosed) }
    }
    func testClearNeedsConfirmation() async throws {
        let (v, p, _, e) = try demo(); v.ecus[0].dynamic = nil; v.ecus[0].pids[0x0C] = [0, 0]
        let r = try await e.fullScan(vehicle: p) { _ in }; let m = try XCTUnwrap(r.modules.first { $0.address.req == 0x7E0 })
        do { _ = try await e.clear(m, make: "Peugeot", confirmed: false); XCTFail("დადასტურების გარეშე") } catch { XCTAssertEqual(error as? DiagnosticEngine.ClearError, .notConfirmed) }
        XCTAssertEqual(v.ecus[0].cleared, 0)
        let c = try await e.clear(m, make: "Peugeot", confirmed: true); XCTAssertTrue(c.dtcs.isEmpty); XCTAssertGreaterThan(v.ecus[0].cleared, 0)
    }
    func testTerminalBlocksWrites() {
        for c in ["010C", "22F190", "ATRV", "1902FF", "0902"] { XCTAssertTrue(DiagnosticEngine.terminalAllowed(c), c) }
        for c in ["04", "14FFFFFF", "2EF19001", "2701", "3101FF00", "2F1234", "1101", "3401", "ATPP2C", "3B90", "10 02"] { XCTAssertFalse(DiagnosticEngine.terminalAllowed(c), c) }
    }
    func testMemoryOfLongLog() async throws {
        let (_, _, _, e) = try demo(); _ = try await e.connect()
        for _ in 0..<6000 { _ = try await e.channel.send("ATRV", timeout: 10) }
        let n = await e.channel.log.count; XCTAssertLessThanOrEqual(n, ELMChannel.logLimit)
    }

    // MARK: ისტორია, იმპორტი
    func testStoreRoundTripAndCorruption() async throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); defer { try? FileManager.default.removeItem(at: d) }
        let (_, p, _, e) = try demo(); let r = try await e.fullScan(vehicle: p) { _ in }
        let s = try Store(directory: d); try await s.save(r); try Data("{".utf8).write(to: d.appendingPathComponent("scans/x.json"))
        let a = try await s.all(); XCTAssertEqual(a.count, 1); XCTAssertEqual(a[0].modules, r.modules); XCTAssertEqual(a[0].vin, r.vin)
        try await s.delete(r.id); let z = try await s.all(); XCTAssertTrue(z.isEmpty)
    }
    func testV8Migration() throws {
        let j = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","date":700000000,"vin":"VF3LBBHZHES123456","codes":[{"code":"P0299","category":"დადასტურებული"},{"code":"P0420","category":"მოსალოდნელი"}],"vehicleName":"Peugeot 308"}]"#
        let r = Store.migrateHistory(Data(j.utf8), catalog: cat); XCTAssertEqual(r.first?.dtcCount, 2); XCTAssertEqual(r.first?.modules[0].dtcs[1].raw.states, [.pending])
        let v = Store.migrateVehicles(Data(#"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","make":"Opel","model":"Astra","year":"2012","engine":"1.7 CDTI","manualVIN":""}]"#.utf8)); XCTAssertEqual(v.first?.year, 2012)
    }
    func testOEMPackage() throws {
        let j = #"{"datasetName":"T","version":"1","license":"CC0","entries":[{"make":"Opel","model":"Astra","ecuResponseID":"7E8","rawDTC":"029900","titleKA":"დაბერვა დაბალია","explanationKA":"შეამოწმე მილები","sourceReference":"x"}],"modules":[{"make":"Opel","model":"Astra","name":"BCM","requestID":"241","responseID":"641","sourceReference":"x"}]}"#
        let p = try OEMPackage.decode(Data(j.utf8)); let v = VehicleProfile(make: "opel", model: "Astra", year: 2012)
        XCTAssertEqual(p.candidates(v).first?.address, ECUAddress(req: 0x241, resp: 0x641))
        XCTAssertNotNil(p.entry(RawDTC(code: "P0299", raw: "029900", states: []), address: ECUAddress(req: 0x7E0, resp: 0x7E8), vehicle: v))
        XCTAssertThrowsError(try OEMPackage.decode(Data(j.replacingOccurrences(of: "029900", with: "ZZ").utf8)))
        XCTAssertThrowsError(try OEMPackage.decode(Data(count: 5_000_001)))
    }
    // MARK: დამატებითი ბაზები და შეცდომის დეტალები

    /// რეალური e-CMP ავტომობილიდან ჩაწერილი გაყინული კადრები (EsaHub/EscoEvObdScanner, MIT)
    func testRealFreezeFrames() throws {
        let vcu = b("59 04108309280111D49C00CD10D4CA1E5B7A93D8CF0000D4660000D4020000D8CD0000D80B0000D80F0000D82204E2D82A00D8DE007DD8DF0000D8E001D8E800D8E900D8EA01D8EE02")
        func n(_ v: [DTCDetails.Value], _ d: Int) -> Int? { v.first { $0.did == d }.map { $0.data.reduce(0) { $0 << 8 | Int($1) } } }
        let a = DTCDetails.snapshot(vcu, dtc: b("108309"), known: [0xD49C: 3, 0xD4CA: 4])
        XCTAssertEqual(n(a, 0xD49C), 52496); XCTAssertEqual(n(a, 0xD4CA), 0x1E5B7A93)
        let c = DTCDetails.snapshot(b("59 041C021628010AD49C0000E5BFD4CA22351A0CD40700D80501EBD82500D8240000D8EB0192D82702D82204E1D83B00"), dtc: b("1C0216"), known: [0xD49C: 4, 0xD4CA: 4])
        XCTAssertEqual(n(c, 0xD49C), 58815); XCTAssertEqual(n(c, 0xD4CA), 0x22351A0C)
        let st = DTCDetails.snapshot(b("59 04D31383280111D40100E667D4030000D4046CD40535D40701D40801D40900D40B018A00D40C03D40D0097D40FFFD41000D41200D41400D41500D4180000D41BFF"), dtc: b("D31383"), known: [:])
        XCTAssertEqual(n(st, 0xD401), 58983)
        // სხვა შეცდომის პასუხი, მოჭრილი პასუხი და ცარიელი კადრი — არაფერი
        XCTAssertTrue(DTCDetails.snapshot(vcu, dtc: b("108310"), known: [:]).isEmpty)
        XCTAssertTrue(DTCDetails.snapshot(Array(vcu.dropLast()), dtc: b("108309"), known: [0xD49C: 3, 0xD4CA: 4, 0xD8EE: 1]).isEmpty)
        XCTAssertTrue(DTCDetails.snapshot(b("59 04520E00200111"), dtc: b("520E00"), known: [:]).isEmpty)
        // იგივე წყარო: კადრის საათი და 2026-09-27 16:57:00 UTC-ზე წაკითხული საათი → 05:20:56 UTC
        let t = try XCTUnwrap(DTCDetails.when(0x22577754, now: 0x225DD6B7, at: Date(timeIntervalSince1970: 1_790_528_220)))
        XCTAssertEqual(t.timeIntervalSince1970, 1_790_528_220 - 41_764, accuracy: 1)
        XCTAssertNil(DTCDetails.when(10, now: 5, at: Date()))
    }

    func testRenaultExtendedData() {
        let r = DTCDetails.extended(b("59 06 0A8011 2F 80 01E240 82 05 85 01E2A4 86 FFFFFF"), dtc: b("0A8011"))
        XCTAssertEqual(r, [IdentItem(title: "გარბენი შეცდომის დროს", value: "123 456 კმ"), IdentItem(title: "რამდენჯერ მოხდა", value: "5"), IdentItem(title: "გარბენი ბოლო გაქრობისას", value: "123 556 კმ")])
        for bad in ["59 06 0A8011 2F 01 05", "59 06 0A8011 2F 80 01E2", "59 06 0A8011 2F 82 05 33 01", "59 06 0A8012 2F 82 05", "59 06 0A8011 2F", "7F 19 31"] { XCTAssertTrue(DTCDetails.extended(b(bad), dtc: b("0A8011")).isEmpty, bad) }
    }

    func testExtraSources() throws {
        XCTAssertTrue(try cat.extraIntegrity())
        // ზუსტი მოდელი, მონათესავე და წლის საზღვარი
        let zoe = try cat.extraVehicles(make: "Renault", model: "Zoe", year: 2021)
        XCTAssertEqual(zoe.first?.model, "Zoe (2019+)"); XCTAssertEqual(zoe.first?.exact, true)
        XCTAssertFalse(try cat.extraVehicles(make: "Renault", model: "Zoe", year: 2015).contains { $0.model == "Zoe (2019+)" })
        XCTAssertEqual(try cat.extraVehicles(make: "Opel", model: "Corsa-e", year: 2020).first?.source, "esco")
        XCTAssertEqual(try cat.extraVehicles(make: "Opel", model: "Corsa F", year: 2021).first { $0.source == "esco" }?.exact, false)
        XCTAssertTrue(try cat.extraVehicles(make: "Peugeot", model: "208", year: 2014).isEmpty)
        XCTAssertTrue(try cat.extraVehicles(make: "Peugeot", model: "2008", year: 2021).allSatisfy { !$0.exact })
        // CanZE: ბლოკის საკუთარი აღწერა მხოლოდ თავის მისამართზე
        let bms = try cat.candidates(make: "Renault", model: "Zoe", year: 2016, is29: false)
        XCTAssertTrue(bms.contains { $0.address.req == 0x79B && !$0.quiet })
        XCTAssertTrue(try cat.models(make: "Dacia").contains { $0.name == "Spring" })
        XCTAssertFalse(try cat.models(make: "Kia").contains { $0.name.hasPrefix("-") })
        // ერთი მისამართი სიაში ერთხელ
        for (m, x, y) in [("smart", "ForTwo", 2016), ("Renault", "Zoe", 2021), ("Opel", "Corsa-e", 2021), ("Nissan", "Leaf", 2019), ("Alfa Romeo", "Giulia", 2018)] {
            let c = try cat.candidates(make: m, model: x, year: y, is29: true).filter { $0.source != "PSA-RE" }
            XCTAssertEqual(Set(c.map { "\($0.address.req)/\($0.address.ext ?? 0)" }).count, c.count, m)
        }
    }

    /// ორი წყაროს ერთი და იგივე მოთხოვნა: ერთხელ იგზავნება, სიგნალები ემატება და არ მეორდება
    func testSourcesUnited() async throws {
        let e = DiagnosticEngine(link: SimELM(vehicle: SimVehicle(proto: .can11_500, ecus: [])), catalog: cat)
        let l = try e.extendedCommands(vehicle: VehicleProfile(make: "smart", model: "ForTwo", year: 2013)).commands.filter { $0.payload == [0x22, 0x03, 0x10] }
        XCTAssertEqual(l.count, 1); let c = try XCTUnwrap(l.first)
        XCTAssertTrue(c.signals.contains { $0.key == "FORTWO_ED_CAP_AS_MIN" }); XCTAssertEqual(c.signals.filter { $0.key.hasPrefix("ED_CELL_CAP_") }.count, 93)
        XCTAssertEqual(Set(c.signals.map(\.key)).count, c.signals.count)
        for (i, a) in c.signals.enumerated() { for b in c.signals[(i + 1)...] { XCTAssertTrue(a.bit + a.length <= b.bit || b.bit + b.length <= a.bit, "\(a.key) \(b.key)") } }
        // 18545 · 10 As = 51.5 Ah: OBDb-ის საწყისი ფორმულა 5.15-ს აჩვენებდა
        var d = [UInt8](repeating: 0, count: 230); d[17] = 0x48; d[18] = 0x71
        let v = c.decode([0x62, 0x03, 0x10] + d).first { $0.0.key == "FORTWO_ED_CAP_AS_MIN" }
        guard case .number(let n)? = v?.1 else { return XCTFail() }
        XCTAssertEqual(n, 51.51, accuracy: 0.01)
        // იგივე წესი ყველა დამატებით წყაროზე: განმეორებული გასაღები ერთ ბრძანებაში ეკრანს ააფეთქებდა
        for v in try cat.allExtraVehicles() where v.commands > 0 { for c in try e.extendedCommands(vehicle: VehicleProfile(make: v.make, model: v.model, year: 2021), limit: .max).commands { XCTAssertEqual(Set(c.signals.map(\.key)).count, c.signals.count, c.id) } }
    }

    /// დიდი ბლოკი ნაწილებად: ყოველი მომუშავე ბრძანება ზუსტად ერთხელ, არარსებული — არასდროს
    func testProbePages() async throws {
        let v = try XCTUnwrap(try cat.allExtraVehicles().first { $0.source == "canze" && $0.model == "Zoe (2012–2019)" })
        let by = Dictionary(grouping: try cat.extraCommands(v).filter { $0.payload[0] == 0x22 && !$0.address.is29 }, by: \.address)
        let (a, all) = try XCTUnwrap(by.max { $0.value.count < $1.value.count }), cmds = Array(all.prefix(130))
        XCTAssertEqual(cmds.count, 130)
        let e = SimECU(name: "x", address: a, style: .uds)
        for (i, c) in cmds.enumerated() where i % 3 != 0 { e.data[c.payload] = [UInt8](repeating: UInt8(i), count: c.signals.map(\.needsBytes).max() ?? 1) }
        let g = DiagnosticEngine(link: SimELM(vehicle: SimVehicle(proto: .can11_500, ecus: [e])), catalog: cat, timeScale: 0.01)
        try await g.connect(); _ = try await g.detect(preferred: .can11_500)
        let want = cmds.enumerated().filter { $0.offset % 3 != 0 }.map(\.element.id)
        var rest = cmds, got: [String] = [], sizes: [Int] = []
        while !rest.isEmpty { let p = try await g.probePage(rest, limit: 40); got += p.found.map(\.id); sizes.append(p.found.count); rest = p.rest }
        XCTAssertEqual(got, want); XCTAssertEqual(sizes, [40, 40, 6])
        await g.disconnect()
    }
    func testNewSmartHasNoOldSignals() throws { XCTAssertTrue(try cat.signalSources(make: "smart", model: "#1").related.isEmpty); XCTAssertNil(try cat.coverage(make: "smart", model: "#1").related) }
    func testCoverageCountsOnce() throws {
        // Zoe რამდენიმე წყაროშია: საერთო მოთხოვნა ორჯერ არ ითვლება, მაგრამ არც ერთ წყაროზე ნაკლები არ არის
        let x = try cat.extraVehicles(make: "Renault", model: "Zoe", year: nil, anyYear: true).filter { $0.exact && $0.commands > 0 }, n = try cat.coverage(make: "Renault", model: "Zoe").signals
        XCTAssertGreaterThan(x.count, 1); XCTAssertGreaterThanOrEqual(n, x.map(\.signals).max()!); XCTAssertLessThanOrEqual(n, x.map(\.signals).reduce(0, +) + (try cat.signalSources(make: "Renault", model: "Zoe").exact?.signals ?? 0))
    }

    /// აპი GPL და CC-BY ფაილების გარეშეც უნდა მუშაობდეს
    func testWorksWithoutExtraFiles() throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: d) }
        for f in ["AlekCore", "AlekSignals", "AlekVehicles"] { try FileManager.default.createSymbolicLink(at: d.appendingPathComponent(f + ".sqlite"), withDestinationURL: Self.db.appendingPathComponent(f + ".sqlite")) }
        let c = try Catalog(directory: d)
        XCTAssertTrue(try c.extraVehicles(make: "Renault", model: "Zoe", year: 2021).isEmpty)
        XCTAssertFalse(try c.candidates(make: "smart", model: "ForTwo", year: 2016, is29: false).isEmpty)
        XCTAssertFalse(try c.dtc(RawDTC(code: "P1083", raw: "108309", states: []), make: "Opel").titleKA.isEmpty)
    }
    func testOldReportStillOpens() throws {
        let f = FoundDTC(raw: RawDTC(code: "P0171", raw: "0171", states: [.confirmed]), info: try cat.dtc(RawDTC(code: "P0171", raw: "0171", states: []), make: nil))
        var o = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(f)) as? [String: Any]); o["detail"] = nil
        XCTAssertNil(try JSONDecoder().decode(FoundDTC.self, from: JSONSerialization.data(withJSONObject: o)).detail)
    }

    func testYears() throws {
        let c = try XCTUnwrap(try Self.cat.models(make: "Alfa Romeo").first { $0.name == "4C" }), y = c.years(now: 2026)
        XCTAssertEqual(y.known.first, 2013); XCTAssertTrue(y.other.contains(2016)); XCTAssertEqual(Set(y.known + y.other), Set(1980...2027)); XCTAssertEqual(y.known.count + y.other.count, 48)
        let n = Catalog.Model(name: "X", y0: nil, y1: nil).years(now: 2026); XCTAssertEqual(n.known, Array((1990...2027).reversed())); XCTAssertEqual(n.other.first, 1989)
        XCTAssertEqual(Catalog.Model(name: "X", y0: 2030, y1: 2031).years(now: 2026).known.count, 48)
    }
    func testBodyTypesOfPriorityMakes() {
        let e: [(String, String, BodyType)] = [
            ("Alfa Romeo", "Giulia", .sedan), ("Alfa Romeo", "159", .sedan), ("Alfa Romeo", "Stelvio", .suv), ("Alfa Romeo", "Tonale", .suv), ("Alfa Romeo", "4C", .coupe), ("Alfa Romeo", "GT", .coupe), ("Alfa Romeo", "MiTo", .hatch), ("Alfa Romeo", "Giulietta", .hatch),
            ("smart", "fortwo", .city), ("smart", "forfour", .hatch), ("smart", "#1", .suv), ("DS", "7", .suv), ("DS", "4", .hatch), ("DS", "5", .hatch), ("DS", "DS 7 Crossback", .suv), ("DS", "DS3 Cabrio", .hatch), ("DS", "DS 9 E-Tense", .sedan), ("DS", "N4", .hatch), ("DS", "N8", .suv), ("DS", "No8", .suv), ("DS", "DS 6", .suv),
            ("Peugeot", "e 208", .hatch), ("Peugeot", "e-2008", .suv), ("Peugeot", "308 SW", .wagon), ("Peugeot", "407 coupe", .coupe), ("Peugeot", "406 break", .wagon), ("Peugeot", "508 RXH", .wagon), ("Peugeot", "Rifter", .van), ("Peugeot", "Partner Tepee", .van), ("Peugeot", "301", .sedan), ("Peugeot", "307 Sedan (Mercosur/China)", .sedan), ("Peugeot", "RCZ-R", .coupe), ("Peugeot", "6008", .suv), ("Peugeot", "e-3008", .suv), ("Peugeot", "Bipper", .van), ("Peugeot", "1007", .city), ("Peugeot", "3008 HYbrid4", .suv),
            ("Citroën", "C4 Sedan", .sedan), ("Citroën", "C5 Tourer", .wagon), ("Citroën", "C5 Aircross II", .suv), ("Citroën", "Berlingo", .van), ("Citroën", "SpaceTourer", .van), ("Citroën", "Grand C4 SpaceTourer", .hatch), ("Citroën", "C3 Picasso", .hatch), ("Citroën", "e-C3", .hatch), ("Citroën", "C-Elysee", .sedan), ("Citroën", "C-Zero", .city), ("Citroën", "Nemo", .van), ("Citroën", "Ami", .city), ("Citroën", "C4 Coupe", .coupe), ("Citroën", "C8", .van),
            ("Opel", "Corsa-e", .hatch), ("Opel", "Astra L Sports Tourer", .wagon), ("Opel", "Mokka-e", .suv), ("Opel", "Grandland X", .suv), ("Opel", "Combo Life", .van), ("Opel", "Zafira", .hatch), ("Opel", "Zafira Life", .van), ("Opel", "Insignia", .sedan), ("Opel", "Vectra", .sedan), ("Opel", "Trax", .suv), ("Opel", "Rocks-e", .city), ("Opel", "Adam", .city), ("Opel", "Vivaro C", .van), ("Opel", "Cascada", .coupe)]
        for (m, n, b) in e { XCTAssertEqual(BodyType.of(make: m, model: n), b, "\(m) \(n)") }
    }
    func testCarSpots() {
        for b in BodyType.allCases {
            let s = BodyType.spots[b] ?? [:]
            XCTAssertEqual(Set(s.keys), Set(Zone.all.map(\.id)), b.rawValue)
            for (z, p) in s { XCTAssertTrue((0.04...0.96).contains(p.x) && (0.05...0.9).contains(p.y), "\(b) \(z)") }
        }
    }
    func testCSVInjection() { XCTAssertEqual(ReportBuilder.csvField("=1+1"), "\"'=1+1\""); XCTAssertEqual(ReportBuilder.csvField("-5.5"), "\"-5.5\"") }
}

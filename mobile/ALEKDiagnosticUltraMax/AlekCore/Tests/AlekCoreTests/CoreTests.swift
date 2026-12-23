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
        XCTAssertGreaterThan(try cat.dtcCodesCount(), 9500)
        XCTAssertFalse(try cat.psaCandidates(cars: cat.psaCars(make: "Opel", model: "Corsa", year: 2021)).isEmpty)
    }
    func testEveryDTCIsGeorgian() throws {
        let rows = try cat.core.query("select code from dtc") { $0.text(0) }
        for c in rows {
            let i = try cat.dtc(RawDTC(code: c, raw: "", states: [.confirmed]), make: nil)
            XCTAssertTrue(i.titleKA.unicodeScalars.contains { (0x10D0...0x10FF).contains($0.value) }, c)
            XCTAssertFalse(i.titleKA.unicodeScalars.contains { (0x1C90...0x1CBF).contains($0.value) }, "მთავრული: \(c)")
        }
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
        XCTAssertTrue(ReportBuilder.csv(r).contains("P2463")); XCTAssertFalse(Advisor.plan(r).isEmpty)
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
        for _ in 0..<6000 { _ = try await e.channel.send("ATRV", timeout: 1) }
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

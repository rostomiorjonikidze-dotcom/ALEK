import XCTest
import PDFKit
import AlekCore
@testable import ALEKDiagnostic

/// აპის ტესტები სიმულატორში: რესურსები, მდგომარეობა, PDF, მეხსიერება, მთავარი ნაკადი.
/// რეალური Bluetooth აქ არ მოწმდება — iOS სიმულატორს Bluetooth არ აქვს.
@MainActor
final class AppTests: XCTestCase {
    nonisolated static let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../Sources").standardized

    private func code() throws -> [(String, String)] {
        let l = try FileManager.default.contentsOfDirectory(at: Self.sources, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(l.count, 8)
        return try l.map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
    }
    private func matches(_ re: String, _ s: String) -> [String] {
        let r = try! NSRegularExpression(pattern: re)
        return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range(at: 1), in: s).map { String(s[$0]) } }
    }

    // MARK: რესურსები

    func testEverySymbolExists() throws {
        var names = Set(Zone.all.map(\.icon) + Health.allCases.map(\.icon))
        for (_, s) in try code() {
            for lit in matches(#""([a-z0-9]+(?:\.[a-z0-9]+)+)""#, s) where !["alek.bluetooth", "alek.wifi"].contains(lit) && lit.contains(where: \.isLetter) { names.insert(lit) }
            names.formUnion(matches(#"(?:systemImage|systemName|icon): "([a-z0-9.]+)""#, s))
            names.formUnion(matches(#"tool\("([a-z0-9.]+)""#, s))
        }
        XCTAssertGreaterThan(names.count, 60)
        for n in names.sorted() { XCTAssertNotNil(UIImage(systemName: n), "ხატულა არ არსებობს: \(n)") }
    }

    func testAssets() {
        for b in BodyType.allCases { XCTAssertNotNil(UIImage(named: b.image), b.image) }
        for n in ["Mark", "LaunchLogo"] { XCTAssertNotNil(UIImage(named: n), n) }
        for c in ["Page", "Card", "CardRaised", "HealthOK", "HealthWarning", "HealthFault", "HealthUnknown", "AccentColor", "LaunchBackground"] { XCTAssertNotNil(UIColor(named: c), c) }
        let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any]
        XCTAssertNotNil(icons?["CFBundlePrimaryIcon"]); XCTAssertNotNil((icons?["CFBundleAlternateIcons"] as? [String: Any])?["AppIconLight"])
        XCTAssertNotNil((Bundle.main.infoDictionary?["UILaunchScreen"] as? [String: Any])?["UIImageName"])
    }

    func contrast(_ a: UIColor, _ b: UIColor, _ s: UIUserInterfaceStyle) -> Double {
        func l(_ c: UIColor) -> Double {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, o: CGFloat = 0
            c.resolvedColor(with: UITraitCollection(userInterfaceStyle: s)).getRed(&r, green: &g, blue: &b, alpha: &o)
            let f = { (x: CGFloat) -> Double in let v = Double(x); return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
        }
        let x = l(a), y = l(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
    /// WCAG: დიდი ტექსტი და ხატულა ≥ 3:1
    func testContrast() {
        for s in [UIUserInterfaceStyle.light, .dark] {
            for c in ["HealthOK", "HealthWarning", "HealthFault", "HealthUnknown", "AccentColor"] { XCTAssertGreaterThanOrEqual(contrast(UIColor(named: c)!, UIColor(named: "Card")!, s), 3, "\(c) \(s == .light ? "ნათელი" : "მუქი")") }
            XCTAssertGreaterThanOrEqual(contrast(.white, UIColor(.buttonTop), s), 4.5)
        }
    }

    /// ინტერფეისის ტექსტი ქართულია; მთავრული (დიდი) ასოები არსად არის
    func testInterfaceIsGeorgian() throws {
        let ok: Set<String> = ["ALEK", "DIAGNOSTIC", "ALEK DIAGNOSTIC", "VIN", "ELM327", "OBD-II", "UDS", "KWP2000", "GMLAN"]
        var n = 0
        for (f, s) in try code() {
            XCTAssertFalse(s.unicodeScalars.contains { (0x1C90...0x1CBF).contains($0.value) }, f)
            XCTAssertFalse(s.contains(".uppercased()") && s.contains("Text(") && s.contains("titleKA.uppercased"), f)
            for t in matches(#"(?:Text|Button|Label|title:|text:|ProgressView|\.screen)\(? ?"([^"\\]{2,})""#, s) where t.contains(where: \.isLetter) {
                n += 1
                if !t.unicodeScalars.contains(where: { (0x10D0...0x10FF).contains($0.value) }) { XCTAssertTrue(ok.contains(t), "\(f): „\(t)“ ქართული არ არის") }
            }
        }
        XCTAssertGreaterThan(n, 120)
    }

    // MARK: Bluetooth არხის არჩევა (წესი; თვით კავშირი მხოლოდ რეალურ მოწყობილობაზე მოწმდება)

    func testUARTRanking() {
        XCTAssertEqual(UART.rank(service: "FFF0", tx: "FFF2"), 0)
        XCTAssertLessThan(UART.rank(service: "FFF0", tx: "FFF2")!, UART.rank(service: "FFF0", tx: "FFF1")!)
        XCTAssertLessThan(UART.rank(service: "6e400001-b5a3-f393-e0a9-e50e24dcca9e", tx: "6e400002-b5a3-f393-e0a9-e50e24dcca9e")!, 50)
        XCTAssertNil(UART.rank(service: "180A", tx: "2A29"))
        XCTAssertEqual(UART.rank(service: "ABCD", tx: "1234"), 100)
        XCTAssertTrue(BLEDevice(id: UUID(), name: "V-LINK", rssi: -50).likely); XCTAssertTrue(BLEDevice(id: UUID(), name: "OBDII", rssi: -50).likely); XCTAssertFalse(BLEDevice(id: UUID(), name: "AirPods", rssi: -50).likely)
    }

    // MARK: მთლიანი გზა აპის მოდელით (სიმულატორი)

    private func wait(_ s: Double, _ what: String, _ f: () -> Bool) async throws {
        let end = Date().addingTimeInterval(s)
        while !f() { if Date() > end { XCTFail("დრო ამოიწურა: \(what)"); throw CancellationError() }; try await Task.sleep(for: .milliseconds(20)) }
    }
    private func memory() -> Double {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return Double(i.phys_footprint) / 1_048_576
    }

    func testScanClearHistoryAndMainThread() async throws {
        let a = AppModel()
        await a.start()
        XCTAssertNil(a.loadError); XCTAssertNotNil(a.catalog)
        await a.connectDemo()
        XCTAssertTrue(a.connected); XCTAssertTrue(a.simulation)

        // მთავარი ნაკადის ყველაზე დიდი შეფერხება მთელი დიაგნოსტიკის განმავლობაში
        var last = CACurrentMediaTime(), gap = 0.0
        let timer = Timer(timeInterval: 0.008, repeats: true) { _ in let t = CACurrentMediaTime(); gap = max(gap, t - last); last = t }
        RunLoop.main.add(timer, forMode: .common)
        a.scan()
        try await wait(120, "დიაგნოსტიკა") { a.report != nil }
        timer.invalidate()
        print("MEASURE main_thread_max_gap_ms \(Int(gap * 1000))")
        XCTAssertLessThan(gap, 0.4, "მთავარი ნაკადი დაიბლოკა")

        let r = try XCTUnwrap(a.report)
        XCTAssertTrue(r.simulation); XCTAssertTrue(r.complete); XCTAssertGreaterThanOrEqual(r.dtcCount, 2); XCTAssertEqual(a.history.first?.id, r.id)
        XCTAssertEqual(a.latest?.id, r.id)

        let pdf = try XCTUnwrap(PDFDocument(data: ReportPDF.make(r)))
        XCTAssertGreaterThanOrEqual(pdf.pageCount, 1)
        XCTAssertTrue(pdf.string?.contains("P0299") ?? false); XCTAssertTrue(pdf.string?.contains("სიმულაცია") ?? false)

        // დაუდასტურებელი წაშლა არ სრულდება
        let bad = r.modules.filter { !$0.dtcs.isEmpty }
        let refused = await a.clear(bad, confirmed: false)
        XCTAssertNotNil(refused); XCTAssertEqual(a.report?.dtcCount, r.dtcCount)
        await a.disconnect()
        XCTAssertFalse(a.connected)
    }

    func testMemoryStaysBounded() async throws {
        let a = AppModel(); await a.start(); await a.connectDemo()
        a.scan(); try await wait(120, "1") { a.report != nil }
        let base = memory()
        for i in 0..<6 { a.scan(); try await wait(120, "\(i)") { a.report != nil } }
        let end = memory()
        print("MEASURE memory_mb_after_1_scan \(Int(base)) after_7_scans \(Int(end))")
        XCTAssertLessThan(end, 350); XCTAssertLessThan(end - base, 60, "მეხსიერება იზრდება")
        await a.disconnect()
    }

    func testLiveFeedLimits() {
        let f = LiveFeed(); f.startRecording()
        for i in 0..<1000 { f.apply((0..<70).map { Reading(id: "a\($0).x", titleKA: "ტესტი", titleEN: "", groupKA: "", text: "\(i)", number: Double(i), unit: "", metric: nil, time: Date()) }) }
        XCTAssertEqual(f.readings.count, 70); XCTAssertEqual(f.samples["a0.x"]?.count, LiveFeed.keep)
        XCTAssertFalse(f.recording); XCTAssertLessThanOrEqual(f.recorded, LiveFeed.logLimit + 70)
        XCTAssertEqual(f.readings.first?.text, "999")
    }

    /// ბლოკის გვერდი კითხვას დაგვიანებით წყვეტს (ნელი გადასვლა): სენსორის ფანჯარამ კითხვა მაინც უნდა გააგრძელოს
    func testSensorWindowTakesOverReading() async throws {
        let a = AppModel(); await a.start(); await a.connectDemo()
        let std = try await a.use { try await $0.saeCommands() }, f = LiveFeed()
        let page = Task { await f.run(a, DiagnosticEngine.key(std)) }
        try await wait(20, "პირველი მონაცემი") { !f.readings.isEmpty }
        let detail = Task { await f.resume(a) }
        try await Task.sleep(for: .seconds(2)); XCTAssertEqual(f.running, 1, "ორი კითხვა ერთდროულად")
        page.cancel(); await page.value
        let t = Date()
        try await wait(10, "სენსორის ფანჯარა გაჩერდა") { f.readings.contains { $0.time > t.addingTimeInterval(1) } }
        detail.cancel(); await detail.value; XCTAssertEqual(f.running, 0)
    }

    func testFavorites() {
        var s = ""; s = Favorites.toggle(s, "a.1"); s = Favorites.toggle(s, "b.2"); XCTAssertEqual(Favorites.list(s), ["a.1", "b.2"])
        s = Favorites.toggle(s, "a.1"); XCTAssertFalse(Favorites.has(s, "a.1")); XCTAssertTrue(Favorites.has(s, "b.2"))
    }

    // MARK: ბაზა ბანდლში

    func testBundledDatabase() throws {
        let t = CACurrentMediaTime()
        let c = try Catalog(directory: XCTUnwrap(Bundle.main.resourceURL))
        let open = CACurrentMediaTime() - t
        print("MEASURE db_open_ms \(Int(open * 1000))")
        XCTAssertLessThan(open, 0.5)
        XCTAssertTrue(try c.core.integrity()); XCTAssertTrue(try c.signals.integrity()); XCTAssertTrue(try c.vehicles.integrity()); XCTAssertTrue(try c.extraIntegrity())
        XCTAssertGreaterThan(try c.allExtraVehicles().count, 50)     // დამატებითი წყაროები აპში ნამდვილად ჩადებულია
        XCTAssertGreaterThanOrEqual(try c.makes().count, 148)
        let q = CACurrentMediaTime(); _ = try c.searchDTC("ტურბო"); let s = CACurrentMediaTime() - q
        print("MEASURE dtc_search_ms \(Int(s * 1000))"); XCTAssertLessThan(s, 0.5)
    }

    /// Wi‑Fi არხი და ძრავა დამოუკიდებელ ემულატორზე (Ircama ELM327-emulator). ირთვება მხოლოდ მაშინ, როცა ემულატორი გაშვებულია.
    func testIndependentEmulatorOverTCP() async throws {
        guard let p = ProcessInfo.processInfo.environment["ELM_TCP_PORT"].flatMap({ UInt16($0) }) else { throw XCTSkip("ემულატორი არ არის გაშვებული") }
        let a = AppModel(); await a.start()
        await a.connect(.wifi("127.0.0.1", p))
        XCTAssertTrue(a.connected, a.message?.text ?? ""); XCTAssertFalse(a.simulation)
        let r = try await a.use { e -> (String?, Int, Int, [String]) in
            let v = try await e.readVIN()?.text, c = try await e.saeCommands(), n = try await e.poll(DiagnosticEngine.key(c)).count
            return (v, n, c.count, await e.channel.log.map { ($0.out ? "> " : "< ") + $0.text.replacingOccurrences(of: "\r", with: " / ") })
        }
        if r.1 <= 3 { print("ELMLOG ბრძანება \(r.2)"); r.3.forEach { print("ELMLOG", $0) } }
        XCTAssertEqual(r.0, "WP0ZZZ99ZTS390000"); XCTAssertGreaterThan(r.1, 3)
        await a.disconnect()
        AppModel.lastAdapter = nil
    }
}

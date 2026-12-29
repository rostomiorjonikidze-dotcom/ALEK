import SwiftUI
import Observation
import AlekCore

/// აპის მდგომარეობა. დიაგნოსტიკას თვითონ არ ასრულებს: მხოლოდ იძახებს AlekCore-ის actor-ებს და აჩვენებს შედეგს.
@MainActor @Observable
final class AppModel {
    enum Tab: Hashable { case home, scan, sensors, history, mechanic }
    enum LinkState: Equatable { case off, connecting, on, restoring }
    struct Message: Identifiable { let id = UUID(); let title: String; let text: String }
    struct SharedFile: Identifiable { let id = UUID(); let url: URL }
    enum Adapter: Codable, Equatable { case ble(UUID, String), wifi(String, UInt16) }

    var tab = Tab.home
    var showConnect = false
    var showVehicles = false
    var message: Message?
    var shared: SharedFile?

    private(set) var catalog: Catalog?
    private(set) var loadError: String?
    private(set) var vehicles: [VehicleProfile] = []
    private(set) var vehicle = VehicleProfile()
    private(set) var history: [ScanReport] = []
    private(set) var oem: OEMPackage?

    private(set) var link = LinkState.off
    private(set) var linkName = ""
    private(set) var engine: DiagnosticEngine?
    private(set) var adapter: AdapterInfo?
    private(set) var simulation = false
    private var demoCar: VehicleProfile?
    @ObservationIgnored private var demoSim: SimVehicle?
    /// დემო ავტომობილი ძრავის ტესტს მძღოლის ნაცვლად თვითონ ასრულებს
    func demoStands(_ on: Bool) { if simulation { demoSim?.standing = on ? Date() : nil } }
    /// ადაპტერთან ახლა მუშაობს ცოცხალი ნაკადი ან ინსტრუმენტი — კავშირის დარაჯი არ ერევა
    var busy = 0

    private(set) var progress: ScanProgress?
    private(set) var report: ScanReport?
    /// ბოლო დიაგნოსტიკის მიმოწერა ადაპტერთან: კავშირის გაწყვეტის შემდეგაც რჩება
    private(set) var scanLog: [ELMChannel.LogLine] = []
    private(set) var scanLogDemo = false
    private var scanTask: Task<Void, Never>?
    private var scanID = 0
    private var scanAfterConnect = false
    private var pendingScope = ScanScope.all
    private var guardTask: Task<Void, Never>?
    private var store: Store?

    nonisolated static let testing = ProcessInfo.processInfo.arguments.contains("-uitest")

    /// რომელ ავტომობილზე ვმუშაობთ ახლა (დემო რეჟიმში — ვირტუალურზე)
    var car: VehicleProfile { simulation ? demoCar ?? vehicle : vehicle }
    var scanning: Bool { progress != nil }
    var connected: Bool { engine != nil && (link == .on || link == .restoring) }

    // MARK: გაშვება

    private struct Loaded: Sendable { let catalog: Catalog; let store: Store; let vehicles: [VehicleProfile]; let history: [ScanReport]; let oem: OEMPackage? }

    nonisolated static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return testing ? FileManager.default.temporaryDirectory.appendingPathComponent("uitest") : base.appendingPathComponent("ALEK")
    }
    nonisolated static var oemURL: URL { testing ? folder.appendingPathComponent("ALEK_OEM_Catalog.json") : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ALEK_OEM_Catalog.json") }

    func start() async {
        guard catalog == nil else { return }
        do {
            let l = try await Task.detached(priority: .userInitiated) { () throws -> Loaded in
                guard let res = Bundle.main.resourceURL else { throw CocoaError(.fileNoSuchFile) }
                let c = try Catalog(directory: res)
                if AppModel.testing, !ProcessInfo.processInfo.arguments.contains("-keep") { try? FileManager.default.removeItem(at: AppModel.folder) }
                let s = try Store(directory: AppModel.folder)
                try await AppModel.migrate(s, c)
                let o = try? OEMPackage.decode(Data(contentsOf: AppModel.oemURL))
                return Loaded(catalog: c, store: s, vehicles: await s.vehicles(), history: try await s.all(), oem: o)
            }.value
            store = l.store; vehicles = l.vehicles; history = l.history; oem = l.oem
            let id = UserDefaults.standard.string(forKey: "alek_vehicle").flatMap { UUID(uuidString: $0) }
            vehicle = vehicles.first { $0.id == id } ?? vehicles.first ?? VehicleProfile()
            catalog = l.catalog
            reconnectLast()
        } catch { loadError = error.localizedDescription }
    }

    /// წინა ვერსიის (V8) ავტომობილები და ისტორია ერთხელ გადმოდის; ძველი მონაცემი არ იშლება
    nonisolated private static func migrate(_ s: Store, _ c: Catalog) async throws {
        let d = UserDefaults.standard
        guard !testing, !d.bool(forKey: "alek_v8_migrated") else { return }
        if let x = d.data(forKey: "alek_diagnostic_vehicle_profiles_v1") {
            let old = Store.migrateVehicles(x), have = await s.vehicles()
            try await s.save(vehicles: have + old.filter { o in !have.contains { $0.id == o.id } })
        }
        if let x = d.data(forKey: "alek_diagnostic_history_v1") { for r in Store.migrateHistory(x, catalog: c) { try await s.save(r) } }
        if let v = d.string(forKey: "alek_diagnostic_vehicle_selected_v1") { d.set(v, forKey: "alek_vehicle") }
        d.set(true, forKey: "alek_v8_migrated")
    }

    func show(_ title: String, _ e: Error) { message = Message(title: title, text: e.localizedDescription) }

    // MARK: კავშირი

    static var lastAdapter: Adapter? {
        get { UserDefaults.standard.data(forKey: "alek_adapter").flatMap { try? JSONDecoder().decode(Adapter.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "alek_adapter") }
    }

    /// ბოლო Bluetooth ადაპტერთან ჩუმად დაკავშირება აპის გახსნისას
    private func reconnectLast() {
        guard !Self.testing, BLECentral.allowed, case .ble(let id, let name)? = Self.lastAdapter else { return }
        Task { await connect(BLELink(id: id, name: name), quiet: true) }
    }

    func connect(_ a: Adapter) async {
        switch a {
        case .ble(let id, let n): await connect(BLELink(id: id, name: n))
        case .wifi(let h, let p): await connect(WiFiLink(host: h, port: p))
        }
        if connected { Self.lastAdapter = a }
    }

    func connectDemo() async {
        guard let c = catalog, link != .connecting else { return }
        await disconnect()
        link = .connecting; linkName = "დემო ადაპტერი"     // შეხებას პასუხი მაშინვე აქვს
        do {
            let (v, p) = try await Task.detached(priority: .userInitiated) { try SimBuilder.demo(catalog: c) }.value
            guard link == .connecting else { return }     // მომხმარებელმა გააუქმა
            var a = AdapterProfile.genuine22, car = v, prof = p
            // ტესტისთვის: ძველი მანქანა K-Line-ით, გადამყვანის გარეშე ან ABS-ის გადამყვანით
            let args = ProcessInfo.processInfo.arguments
            if Self.testing, args.contains("-kline") || args.contains("-klineABS") { (car, prof) = SimBuilder.line(); if args.contains("-klineABS") { a.pins = [1] } }
            a.latency = 0.012
            demoCar = prof; demoSim = car
            await connect(SimELM(vehicle: car, profile: a))
        } catch { link = .off; show("დემო რეჟიმი ვერ ჩაირთო", error) }
    }

    private func connect(_ l: any ByteLink, quiet: Bool = false) async {
        await disconnect()
        guard let c = catalog else { return }
        let e = DiagnosticEngine(link: l, catalog: c)
        link = .connecting; linkName = l.name
        await e.setReconnectHandler { [weak self] on in Task { @MainActor [weak self] in self?.restoring(e, on) } }
        do {
            let i = try await e.connect()
            guard link == .connecting else { await e.disconnect(); return }     // მომხმარებელმა გააუქმა
            engine = e; adapter = i; simulation = l.isSimulation; link = .on
            linkName = l.isSimulation ? "დემო ადაპტერი" : l.name
            showConnect = false
            watch(e)
            if scanAfterConnect { scanAfterConnect = false; scan(pendingScope) }
        } catch {
            await e.disconnect()
            guard link == .connecting else { return }
            link = .off
            if !quiet { show("დაკავშირება ვერ მოხერხდა", error) }
        }
    }

    private func restoring(_ e: DiagnosticEngine, _ on: Bool) {
        guard engine === e else { return }
        if on { link = .restoring; return }
        Task {
            let ok = await e.isLinked
            guard engine === e else { return }
            if ok { link = .on } else { lost(e) }
        }
    }

    private func lost(_ e: DiagnosticEngine) {
        guard engine === e else { return }
        Task { await e.disconnect() }
        guardTask?.cancel(); engine = nil; adapter = nil; simulation = false; link = .off
        message = Message(title: "კავშირი გაწყდა", text: "შეამოწმე, რომ ადაპტერი კონექტორში კარგად ზის და ანთება ჩართულია.")
    }

    /// უსაქმოდ მყოფი კავშირის დარაჯი: თუ ადაპტერი გაითიშა, თავად აღადგენს
    private func watch(_ e: DiagnosticEngine) {
        guardTask?.cancel()
        guardTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard let self, self.engine === e else { return }
                if self.busy == 0, !self.scanning, self.link == .on, await !e.isLinked { _ = try? await e.voltage() }
            }
        }
    }

    func disconnect() async {
        scanTask?.cancel()
        guardTask?.cancel()
        let e = engine
        engine = nil; adapter = nil; simulation = false; link = .off
        await e?.disconnect()
    }

    /// ინსტრუმენტის გაშვება ადაპტერთან; კავშირის დარაჯი ამ დროს ჩერდება
    /// bus: false — ძრავის პასუხი საჭირო არ არის (K-Line-ის ცალკეული ბლოკი გადამყვანით)
    func use<T: Sendable>(bus: Bool = true, _ f: @Sendable (DiagnosticEngine) async throws -> T) async throws -> T {
        guard let e = engine else { throw LinkError.notOpen }
        busy += 1
        defer { busy -= 1 }
        if bus, await e.proto == .auto { try await e.detect(preferred: preferred) }
        return try await f(e)
    }

    private var protoKey: String { "alek_proto_" + car.id.uuidString }
    var preferred: OBDProtocol? { simulation ? nil : OBDProtocol(rawValue: UserDefaults.standard.integer(forKey: protoKey)).flatMap { $0 == .auto ? nil : $0 } }

    // MARK: სრული დიაგნოსტიკა

    func scan(_ scope: ScanScope = .all) {
        guard !scanning else { tab = .scan; return }
        guard let e = engine else { scanAfterConnect = true; pendingScope = scope; showConnect = true; return }
        tab = .scan
        report = nil
        scanID += 1
        let id = scanID, v = car, pkg = oem, pref = preferred
        progress = ScanProgress(phase: .adapter, fraction: 0, detail: "", found: 0, dtcs: 0)
        scanTask = Task {
            do {
                var r = try await e.fullScan(vehicle: v, scope: scope, preferred: pref, extra: pkg?.candidates(v) ?? []) { p in
                    Task { @MainActor [weak self] in if let self, self.scanID == id, self.progress != nil, p.fraction >= (self.progress?.fraction ?? 0) { self.progress = p } }
                }
                if let pkg { r = pkg.apply(to: r) }
                await keepLog(e, demo: r.simulation)
                finish(r)
            } catch is CancellationError { progress = nil } catch {
                await keepLog(e, demo: simulation)
                progress = nil
                if !Task.isCancelled { show("დიაგნოსტიკა ვერ დასრულდა", error) }
            }
        }
    }

    private func keepLog(_ e: DiagnosticEngine, demo: Bool) async { let l = await e.channel.log; if !l.isEmpty { scanLog = l; scanLogDemo = demo } }
    func shareLog(_ l: [ELMChannel.LogLine], demo: Bool) { share(name: "ALEK_ჟურნალი.txt") { Data(ELMChannel.text(l, simulation: demo).utf8) } }

    func cancelScan() { scanTask?.cancel(); progress = nil; scanID += 1 }
    func dropPendingScan() { if link != .connecting { scanAfterConnect = false } }

    private func finish(_ r: ScanReport) {
        progress = nil
        report = r
        if !r.simulation {
            // მხოლოდ ცალკეული K-Line ბლოკი ვნახეთ: მანქანის ძირითადი პროტოკოლი უცნობია
            if r.reachable.contains(where: { $0.address.line == nil }) { UserDefaults.standard.set(r.proto.rawValue, forKey: protoKey) }
            // VIN-იდან გაგებული მარკა და წელი პროფილში ჯდება; მომხმარებლის არჩეული არ იცვლება
            if vehicle.make.isEmpty, !r.vehicle.make.isEmpty { save(r.vehicle) } else if vehicle.vin != r.vehicle.vin, !vehicle.make.isEmpty { var v = vehicle; v.vin = r.vehicle.vin; save(v) }
        }
        remember(r)
    }

    /// ძრავის ტესტის ჩვენებები მიმდინარე ანგარიშს ემატება
    func merge(_ s: Snapshot) {
        guard var r = report, r.complete else { return }
        r.live = s; report = r
        remember(r)
    }

    private func remember(_ r: ScanReport) {
        history.removeAll { $0.id == r.id }
        history.insert(r, at: 0)
        Task { do { try await store?.save(r) } catch { show("ისტორიაში შენახვა ვერ მოხერხდა", error) } }
    }

    /// წაშლა ერთ ან რამდენიმე ბლოკში. წაშლამდელი ანგარიში ისტორიაში რჩება.
    func clear(_ modules: [ModuleReport], confirmed: Bool) async -> String? {
        guard var r = report else { return "ჯერ ჩაატარე სრული დიაგნოსტიკა" }
        let make = r.vehicle.make
        var bad: [String] = []
        for m in modules {
            do {
                let x = try await use(bus: m.address.line == nil) { try await $0.clear(m, make: make, confirmed: confirmed) }
                if let i = r.modules.firstIndex(where: { $0.id == m.id }) { r.modules[i] = x }
            } catch let e as DiagnosticEngine.ClearError { return e.localizedDescription } catch { bad.append(m.titleKA + ": " + error.localizedDescription) }
        }
        r.id = UUID(); r.date = Date(); r.freeze = nil
        report = r
        remember(r)
        return bad.isEmpty ? nil : bad.joined(separator: "\n")
    }

    // MARK: ავტომობილები და ისტორია

    func save(_ v: VehicleProfile) {
        if let i = vehicles.firstIndex(where: { $0.id == v.id }) { vehicles[i] = v } else { vehicles.append(v) }
        select(v)
        persist()
    }
    func select(_ v: VehicleProfile) {
        if v.id != vehicle.id, !simulation { report = nil }
        vehicle = v
        UserDefaults.standard.set(v.id.uuidString, forKey: "alek_vehicle")
    }
    func delete(_ v: VehicleProfile) {
        vehicles.removeAll { $0.id == v.id }
        if vehicle.id == v.id { select(vehicles.first ?? VehicleProfile()) }
        persist()
    }
    private func persist() {
        let v = vehicles
        Task { do { try await store?.save(vehicles: v) } catch { show("შენახვა ვერ მოხერხდა", error) } }
    }

    func delete(_ r: ScanReport) {
        history.removeAll { $0.id == r.id }
        if report?.id == r.id { report = nil }
        Task { do { try await store?.delete(r.id) } catch { show("წაშლა ვერ მოხერხდა", error) } }
    }

    /// მთავარი გვერდის რიცხვი: ამ ავტომობილის ბოლო შემოწმება
    var latest: ScanReport? { report ?? history.first { $0.simulation == simulation && $0.vehicle.id == car.id } }

    // MARK: იმპორტი და გაზიარება

    func importOEM(_ url: URL) async {
        do {
            let p = try await Task.detached { () throws -> OEMPackage in
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 5_000_000 else { throw OEMPackage.Failure.tooLarge }
                let d = try Data(contentsOf: url), p = try OEMPackage.decode(d)
                try FileManager.default.createDirectory(at: AppModel.oemURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try d.write(to: AppModel.oemURL, options: .atomic)
                return p
            }.value
            oem = p
        } catch { show("იმპორტი ვერ მოხერხდა", error) }
    }
    func removeOEM() { try? FileManager.default.removeItem(at: Self.oemURL); oem = nil }

    func share(name: String, _ make: @escaping @MainActor () throws -> Data) {
        do {
            let u = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try make().write(to: u, options: .atomic)
            shared = SharedFile(url: u)
        } catch { show("ფაილი ვერ შეიქმნა", error) }
    }
}

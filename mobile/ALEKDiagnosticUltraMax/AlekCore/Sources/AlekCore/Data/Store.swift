import Foundation

/// ისტორია და ავტომობილები — მხოლოდ ტელეფონში, ცალკეულ JSON ფაილებად
public actor Store {
    public static let historyLimit = 200
    let dir: URL
    public init(directory: URL) throws {
        dir = directory
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("scans"), withIntermediateDirectories: true)
    }
    static let enc: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
    static let dec: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

    private func url(_ id: UUID) -> URL { dir.appendingPathComponent("scans/\(id.uuidString).json") }
    public func save(_ r: ScanReport) throws {
        try Self.enc.encode(r).write(to: url(r.id), options: .atomic)
        let a = try all()
        for x in a.dropFirst(Self.historyLimit) { try? FileManager.default.removeItem(at: url(x.id)) }
    }
    /// ახლიდან ძველისკენ; დაზიანებული ფაილი ისტორიას არ აფუჭებს
    public func all() throws -> [ScanReport] {
        try FileManager.default.contentsOfDirectory(at: dir.appendingPathComponent("scans"), includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
            .compactMap { try? Self.dec.decode(ScanReport.self, from: Data(contentsOf: $0)) }.sorted { ($0.date, $0.id.uuidString) > ($1.date, $1.id.uuidString) }
    }
    public func delete(_ id: UUID) throws { try FileManager.default.removeItem(at: url(id)) }

    public func vehicles() -> [VehicleProfile] { (try? Self.dec.decode([VehicleProfile].self, from: Data(contentsOf: dir.appendingPathComponent("vehicles.json")))) ?? [] }
    public func save(vehicles: [VehicleProfile]) throws { try Self.enc.encode(vehicles).write(to: dir.appendingPathComponent("vehicles.json"), options: .atomic) }

    // MARK: ALEK Diagnostic-ის ძველი ვერსიის (V8) მონაცემები

    struct OldCode: Codable { let code: String; let category: String? }
    struct OldScan: Codable { let id: UUID?; let date: Date; let vin: String?; let codes: [OldCode]; let vehicleName: String? }
    struct OldVehicle: Codable { let id: UUID?; let make: String; let model: String; let year: String?; let engine: String?; let manualVIN: String? }

    public static func migrateVehicles(_ d: Data) -> [VehicleProfile] {
        ((try? JSONDecoder().decode([OldVehicle].self, from: d)) ?? []).map { VehicleProfile(id: $0.id ?? UUID(), make: $0.make, model: $0.model, year: $0.year.flatMap { Int($0) }, engine: $0.engine ?? "", vin: $0.manualVIN ?? "") }
    }
    public static func migrateHistory(_ d: Data, catalog: Catalog) -> [ScanReport] {
        ((try? JSONDecoder().decode([OldScan].self, from: d)) ?? []).map { o in
            var r = ScanReport(simulation: false, vehicle: VehicleProfile(make: o.vehicleName ?? "", vin: o.vin ?? ""), adapter: AdapterInfo(), proto: .auto, obdResponds: true)
            r.id = o.id ?? UUID(); r.date = o.date; r.vin = o.vin.flatMap { VIN($0) }; r.complete = true
            var m = ModuleReport(id: "7E0/7e8", address: ECUAddress(req: 0x7E0, resp: 0x7E8), titleKA: "ძრავის მართვის ბლოკი", zone: "engine", proto: .obd, reachable: true, dtcRead: true)
            m.dtcs = o.codes.compactMap { c in
                let st: DTCState = (c.category ?? "").contains("მოსალოდნელი") || (c.category ?? "").lowercased().contains("pending") ? .pending : (c.category ?? "").contains("მუდმივი") || (c.category ?? "").lowercased().contains("perm") ? .permanent : .confirmed
                let raw = RawDTC(code: c.code, raw: c.code, states: [st])
                return (try? catalog.dtc(raw, make: nil)).map { FoundDTC(raw: raw, info: $0) }
            }
            r.modules = [m]
            return r
        }
    }
}

/// მომხმარებლის მიერ დამატებული OEM კატალოგი (V8-ის ფორმატი)
public struct OEMPackage: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable { public let make, model: String; public let year, engine: String?; public let ecuResponseID, rawDTC, titleKA, explanationKA, sourceReference: String }
    public struct Module: Codable, Sendable, Equatable { public let make, model: String; public let year, engine: String?; public let name, requestID, responseID, sourceReference: String }
    public let datasetName, version, license: String
    public let entries: [Entry]
    public let modules: [Module]?

    public enum Failure: Error, LocalizedError, Equatable { case tooLarge, invalid(String)
        public var errorDescription: String? { switch self { case .tooLarge: return "ფაილი 5 მბ-ზე დიდია"; case .invalid(let s): return "ფაილის შეცდომა: \(s)" } }
    }
    static func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    public static func decode(_ d: Data) throws -> OEMPackage {
        guard d.count <= 5_000_000 else { throw Failure.tooLarge }
        let p: OEMPackage
        do { p = try JSONDecoder().decode(OEMPackage.self, from: d) } catch { throw Failure.invalid("JSON-ის ფორმატი არასწორია") }
        guard !clean(p.datasetName).isEmpty, !clean(p.license).isEmpty else { throw Failure.invalid("საჭიროა datasetName და license") }
        guard !p.entries.isEmpty, p.entries.count <= 50_000 else { throw Failure.invalid("ჩანაწერების რაოდენობა (\(p.entries.count)) არასწორია") }
        for m in p.modules ?? [] {
            guard (p.modules ?? []).count <= 200, let q = UInt32(m.requestID, radix: 16), let r = UInt32(m.responseID, radix: 16), q != r, q > 0x1FF, r > 0x1FF, q <= 0x1FFFFFFF, r <= 0x1FFFFFFF, !clean(m.name).isEmpty, !clean(m.sourceReference).isEmpty else { throw Failure.invalid("ბლოკის მისამართი ან წყარო არასწორია") }
        }
        for e in p.entries {
            guard e.rawDTC.count == 4 || e.rawDTC.count == 6, UInt32(e.rawDTC, radix: 16) != nil, UInt32(e.ecuResponseID, radix: 16) != nil, !clean(e.make).isEmpty, !clean(e.titleKA).isEmpty, !clean(e.sourceReference).isEmpty else { throw Failure.invalid("კოდი, ბლოკი ან წყარო არასწორია (\(e.rawDTC))") }
        }
        return p
    }
    static func fits(_ make: String, _ model: String, _ year: String?, _ engine: String?, _ v: VehicleProfile) -> Bool {
        clean(make) == clean(v.make) && clean(model) == clean(v.model) && (year.map { clean($0) == v.year.map(String.init) } ?? true) && (engine.map { clean($0) == clean(v.engine) } ?? true)
    }
    public func entry(_ d: RawDTC, address: ECUAddress, vehicle v: VehicleProfile) -> Entry? {
        entries.first { Self.fits($0.make, $0.model, $0.year, $0.engine, v) && UInt32($0.ecuResponseID, radix: 16) == address.resp && $0.rawDTC.uppercased() == d.raw }
    }
    public func candidates(_ v: VehicleProfile) -> [ECUCandidate] {
        (modules ?? []).filter { Self.fits($0.make, $0.model, $0.year, $0.engine, v) }.compactMap { m in
            guard let q = UInt32(m.requestID, radix: 16), let r = UInt32(m.responseID, radix: 16) else { return nil }
            return ECUCandidate(address: ECUAddress(req: q, resp: r), titleKA: m.name, zone: "other", protos: [.uds, .kwp], source: datasetName)
        }
    }
    /// ანგარიშში ზოგად აღწერებს ცვლის ზუსტით
    public func apply(to r: ScanReport) -> ScanReport {
        var o = r
        for i in o.modules.indices { for j in o.modules[i].dtcs.indices {
            if let e = entry(o.modules[i].dtcs[j].raw, address: o.modules[i].address, vehicle: r.vehicle) { o.modules[i].dtcs[j].info.titleKA = e.titleKA; if !e.explanationKA.isEmpty { o.modules[i].dtcs[j].info.typeKA = e.explanationKA }; o.modules[i].dtcs[j].info.source = datasetName }
        } }
        return o
    }
}

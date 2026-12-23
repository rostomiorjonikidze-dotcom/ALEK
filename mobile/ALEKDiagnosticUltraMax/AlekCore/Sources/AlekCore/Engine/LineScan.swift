import Foundation

/// რისი შემოწმება ხდება: მთელი ავტომობილი თუ მხოლოდ K-Line-ის ცალკეული ბლოკები (ABS-ის ან ბალიშების გადამყვანით ძრავა შეიძლება არ ჩანდეს)
public enum ScanScope: Sendable { case all, line }

/// K-Line-ის ბლოკები: ძველ მანქანებში ABS, ბალიშები და საჭე OBD მოთხოვნას არ პასუხობს, მათ საკუთარი მისამართით უნდა მიმართო.
/// მისამართები SAE J2178-ის დიაპაზონებიდანაა; 28 (Bosch ABS 8.0) და 31 (საჭე) ნამდვილ Opel Combo 2007-ის ჩანაწერებში პასუხობს.
/// იმავე Opel-ის ერთ ჩანაწერში, ყველა მისამართის გადარჩევისას, 28 დუმს: ABS ყოველ შეერთებაზე ხელმისაწვდომი არ არის.
public enum LineUnits {
    public struct Unit: Sendable { public let id: UInt8; public let titleKA: String; public let zone: String; public let slow: Bool }
    static let abs = "ABS/ESP მუხრუჭის ბლოკი", srs = "უსაფრთხოების ბალიშების ბლოკი", eps = "საჭის გამაძლიერებლის ბლოკი"
    /// ერთ ზონაში პირველი მოპასუხე მისამართი საკმარისია
    public static let common: [Unit] = [
        Unit(id: 0x28, titleKA: abs, zone: "brakes", slow: true), Unit(id: 0x29, titleKA: abs, zone: "brakes", slow: false),
        Unit(id: 0x58, titleKA: srs, zone: "airbag", slow: true), Unit(id: 0x31, titleKA: eps, zone: "steering", slow: false), Unit(id: 0x30, titleKA: eps, zone: "steering", slow: false),
        Unit(id: 0x18, titleKA: "გადაცემათა კოლოფის ბლოკი", zone: "transmission", slow: false), Unit(id: 0x40, titleKA: "კუზოვის მართვის ბლოკი", zone: "body", slow: false),
        Unit(id: 0x60, titleKA: "ხელსაწყოთა პანელი", zone: "cluster", slow: false), Unit(id: 0x98, titleKA: "კლიმატის ბლოკი", zone: "climate", slow: false)
    ]
    /// უცნობი მისამართის სავარაუდო დანიშნულება SAE J2178-ის დიაპაზონით
    public static func title(_ id: UInt8) -> String {
        if let u = common.first(where: { $0.id == id }) { return u.titleKA }
        switch id {
        case 0x10...0x17: return "ძრავის მართვის ბლოკი"
        case 0x18...0x1F: return "ტრანსმისიის ბლოკი"
        case 0x20...0x27, 0x38...0x3F: return "სავალი ნაწილის ბლოკი"
        case 0x28...0x2F: return abs
        case 0x30...0x37: return eps
        case 0x40...0x57: return "კუზოვის ბლოკი"
        case 0x58...0x5F: return srs
        case 0x60...0x6F: return "ხელსაწყოთა პანელი"
        case 0x98...0x9F: return "კლიმატის ბლოკი"
        default: return "უცნობი ბლოკი"
        }
    }

    /// Alfa Romeo 147, 156 და GT: ABS კონექტორის 1-ლ კონტაქტზეა, ბალიშები მე-3-ზე; ELM327 მხოლოდ მე-7-ს კითხულობს
    public static func separatePins(_ v: VehicleProfile) -> Bool {
        guard v.make == "Alfa Romeo" else { return false }
        let m = v.model.uppercased()
        return ["147", "156", "GT"].contains { m == $0 || m.hasPrefix($0 + " ") }
    }
    static func family(_ make: String) -> Bool { make == "Fiat" || Catalog.ecuFamily[make] == "Fiat" }
}

extension ScanReport {
    /// ამ მანქანაში ABS და ბალიშები შეიძლება K-Line-ის სხვა კონტაქტზე იყოს: გადამყვანით ცალკე შემოწმებას აზრი აქვს
    public var canScanLine: Bool { [.iso9141, .kwpSlow, .kwpFast].contains(proto) || (vehicle.year ?? 2005) <= 2011 && LineUnits.family(vehicle.make) }
}

extension DiagnosticEngine {
    /// ქსელის სრული ძებნა მანქანის ენაზე: CAN-ზე — ყველა ID, K-Line-ზე — ყველა მისამართი
    public func sweepAll(preferred: OBDProtocol? = nil, progress: (@Sendable (Double, Int) -> Void)? = nil) async throws -> [ECUAddress] {
        var p = await proto
        if p == .auto { do { p = try await detect(preferred: preferred).proto } catch ELMFault.unableToConnect { p = .kwpFast } }      // მხოლოდ ABS-ის გადამყვანი დგას
        return p.isCAN ? try await sweep(progress: progress) : try await sweepLine(progress: progress)
    }

    /// true — ბლოკმა კავშირი გახსნა; nil — ადაპტერს ეს ბრძანებები არ აქვს
    private func opens(_ a: ECUAddress) async throws -> Bool? {
        do { try await guarded { try await self.session.open(unit: a) }; return true }
        catch ELMFault.unknownCommand { return nil }
        catch let f as ELMFault { if f == .linkClosed { throw f }; return false }
    }

    /// ყველა ცნობილი K-Line ბლოკი. ok = false — ადაპტერი ცალკეულ ბლოკს ვერ მიმართავს.
    func lineScan(car: VehicleProfile, skip: Set<String>, tick: (Double, String, [ModuleReport]) -> Void) async throws -> (modules: [ModuleReport], ok: Bool) {
        var out: [ModuleReport] = [], fast: Bool? = true, slow: Bool? = true
        let list = LineUnits.common.filter { !skip.contains($0.zone) }
        for (n, u) in list.enumerated() where !out.contains(where: { $0.zone == u.zone }) {
            try Task.checkCancellation()
            tick(Double(n) / Double(max(list.count, 1)), u.titleKA, out)
            var hit: ECUAddress?
            for l in u.slow ? [ECUAddress.Line.fast, .slow, .fast] : [.fast] where hit == nil && (l == .fast ? fast : slow) != nil {
                let a = ECUAddress.line(u.id, l)
                switch try await opens(a) {
                case true?: hit = a
                case nil: if l == .fast { fast = nil } else { slow = nil }
                default: break
                }
            }
            if let a = hit { out.append(try await lineModule(a, title: u.titleKA, zone: u.zone, car: car)) }
        }
        return (out, fast != nil || slow != nil)
    }

    private func lineModule(_ a: ECUAddress, title: String, zone: String, car: VehicleProfile) async throws -> ModuleReport {
        var m = ModuleReport(id: a.label, address: a, titleKA: title, zone: zone, proto: .kwp, reachable: true, dtcRead: false)
        if let r = try await readDTC(a, .kwp) {
            m.dtcRead = true
            m.dtcs = try r.dtcs.map { FoundDTC(raw: $0, info: try catalog.dtc($0, make: car.make, vehicle: car, address: a)) }.sorted { ($0.health.rank, $1.raw.code) > ($1.health.rank, $0.raw.code) }
        } else { m.noteKA = "ბლოკი ქსელშია, მაგრამ შეცდომების სია არ გასცა" }
        m.ident = try await identify(a, .kwp, psa: []).items
        return m
    }

    /// ძრავის ქარხნული სია: OBD მხოლოდ გამონაბოლქვთან დაკავშირებულ კოდებს იძლევა
    func lineEngine(_ m: inout ModuleReport, car: VehicleProfile) async throws {
        guard m.address.req <= 0xFF, let u = UInt8(exactly: m.address.req) else { return }
        let a = ECUAddress.line(u, .fast)
        guard try await opens(a) == true, let r = try await readDTC(a, .kwp) else { return }
        for d in r.dtcs {
            if let i = m.dtcs.firstIndex(where: { $0.raw.code == d.code }) { let o = m.dtcs[i].raw; m.dtcs[i].raw = RawDTC(code: o.code, raw: o.raw, ftb: o.ftb, status: d.status, states: o.states.union(d.states), symptom: d.symptom) } else { m.dtcs.append(FoundDTC(raw: d, info: try catalog.dtc(d, make: car.make, vehicle: car, address: a))) }
        }
        m.dtcRead = true
        m.dtcs.sort { ($0.health.rank, $1.raw.code) > ($1.health.rank, $0.raw.code) }
    }

    /// K-Line-ის ყველა მისამართის გადარჩევა. კავშირი მხოლოდ იხსნება და იხურება.
    public func sweepLine(progress: (@Sendable (Double, Int) -> Void)? = nil) async throws -> [ECUAddress] {
        var found: [ECUAddress] = []
        for u in UInt8(0x01)...0xFE where u != 0x33 && u != 0xF1 {
            try Task.checkCancellation()
            progress?(Double(u) / 254, found.count)
            let a = ECUAddress.line(u, .fast)
            guard let x = try await opens(a) else { throw ELMFault.unknownCommand }
            if x { found.append(a) }
        }
        _ = try await attempt { try await self.session.leaveUnits() }
        progress?(1, found.count)
        return found
    }

    /// ABS და ბალიშები ყოველთვის ჩანს: თუ ვერ შემოწმდა, ნაცრისფრად და მიზეზით
    static func explainUnchecked(_ r: inout ScanReport, line: Bool, lineOK: Bool, scope: ScanScope) {
        var need = [("brakes", LineUnits.abs), ("airbag", LineUnits.srs)]
        if scope == .line { need.insert(("engine", "ძრავის მართვის ბლოკი"), at: 0) }
        for (z, t) in need {
            let own = r.modules.filter { $0.zone == z }
            // CAN-ის ბლოკი, რომელმაც არ უპასუხა, სიაში უკვე არის; K-Line მანქანაში მას მიზეზიც სჭირდება
            guard !own.contains(where: \.reachable), own.isEmpty || line else { continue }
            var m = ModuleReport(id: ModuleReport.missing + z, address: ECUAddress(req: 0), titleKA: t, zone: z, proto: .kwp, reachable: false, dtcRead: false)
            if z == "engine" { m.noteKA = "ახლა მხოლოდ K-Line-ის ცალკეული ბლოკები შემოწმდა. ძრავისთვის გადამყვანი მოხსენი და გაუშვი სრული დიაგნოსტიკა." }
            else if line, LineUnits.separatePins(r.vehicle) {
                m.noteKA = z == "brakes"
                    ? "ამ მოდელში ABS დიაგნოსტიკური კონექტორის 1-ლ კონტაქტზეა, ჩვეულებრივი ELM327 კი მე-7-ს კითხულობს. საჭიროა ABS-ის გადამყვანი კაბელი (1 → 7), MultiECUScan-ის „Adapter 1“."
                    : "ამ მოდელში ბალიშების ბლოკი დიაგნოსტიკური კონექტორის მე-3 კონტაქტზეა, ჩვეულებრივი ELM327 კი მე-7-ს კითხულობს. საჭიროა ბალიშების გადამყვანი კაბელი (3 → 7), MultiECUScan-ის „Adapter 2“."
            } else if line {
                m.noteKA = "ბლოკმა K-Line-ზე არ უპასუხა. ამ თაობის მანქანებში ის ხშირად სხვა კონტაქტზეა ან სხვა ენაზე ლაპარაკობს, რომელსაც ELM327 ვერ წვდება."
            } else { m.noteKA = "ამ მოდელისთვის ბლოკის მისამართი ბაზაში არ არის, საერთო მისამართებზე კი არავინ უპასუხა." }
            if m.noteKA.contains("Adapter") { m.noteKA += " გარანტია არ არის: ზოგ ბლოკს ELM327 გადამყვანითაც ვერ უკავშირდება." }
            if line, !lineOK { m.noteKA += " ეს ადაპტერი ცალკეულ K-Line ბლოკს საერთოდ ვერ მიმართავს: საჭიროა ELM327 v1.5 ან STN ჩიპი." }
            if own.isEmpty || LineUnits.separatePins(r.vehicle) { r.modules.removeAll { $0.zone == z }; r.modules.append(m) }
            else { for i in r.modules.indices where r.modules[i].zone == z && r.modules[i].noteKA.isEmpty { r.modules[i].noteKA = m.noteKA } }
        }
    }
}

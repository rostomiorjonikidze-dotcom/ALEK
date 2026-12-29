import Foundation

/// რისი შემოწმება ხდება: მთელი ავტომობილი თუ მხოლოდ K-Line-ის ცალკეული ბლოკები (ABS-ის ან ბალიშების გადამყვანით ძრავა შეიძლება არ ჩანდეს)
public enum ScanScope: Sendable { case all, line }

/// K-Line-ის ბლოკები: ძველ მანქანებში ABS, ბალიშები და საჭე OBD მოთხოვნას არ პასუხობს, მათ საკუთარი მისამართით უნდა მიმართო.
/// მისამართები SAE J2178-ის დიაპაზონებიდანაა; 28 (Bosch ABS 8.0) და 31 (საჭე) ნამდვილ Opel Combo 2007-ის ჩანაწერებში პასუხობს.
/// იმავე Opel-ის ერთ ჩანაწერში, ყველა მისამართის გადარჩევისას, 28 დუმს: ABS ყოველ შეერთებაზე ხელმისაწვდომი არ არის.
public enum LineUnits {
    public struct Unit: Sendable {
        public let id: UInt8; public let titleKA: String; public let zone: String; public let slow: Bool
        /// VAG-ის ბლოკის ნომერი (03 — ABS): K-Line-ზე კავშირი მისით იხსნება
        public var number: UInt8?
        /// იგივე ბლოკი ჩვეულებრივ CAN მოთხოვნაზე: თუ იქ უკვე უპასუხა, აქ აღარ ვეძებთ
        public var iso: UInt32?
        var tries: [ECUAddress] { number.map { [.vagLine($0, unit: id)] } ?? (slow ? [.line(id, .fast), .line(id, .slow), .line(id, .fast)] : [.line(id, .fast)]) }
    }
    static let abs = "ABS/ESP მუხრუჭის ბლოკი", srs = "უსაფრთხოების ბალიშების ბლოკი", eps = "საჭის გამაძლიერებლის ბლოკი", gear = "გადაცემათა კოლოფის ბლოკი", bcm = "კუზოვის მართვის ბლოკი", clu = "ხელსაწყოთა პანელი", ac = "კლიმატის ბლოკი"
    /// ერთ ზონაში პირველი მოპასუხე მისამართი საკმარისია
    public static let common: [Unit] = [
        Unit(id: 0x28, titleKA: abs, zone: "brakes", slow: true), Unit(id: 0x29, titleKA: abs, zone: "brakes", slow: false),
        Unit(id: 0x58, titleKA: srs, zone: "airbag", slow: true), Unit(id: 0x31, titleKA: eps, zone: "steering", slow: false), Unit(id: 0x30, titleKA: eps, zone: "steering", slow: false),
        Unit(id: 0x18, titleKA: "გადაცემათა კოლოფის ბლოკი", zone: "transmission", slow: false), Unit(id: 0x40, titleKA: "კუზოვის მართვის ბლოკი", zone: "body", slow: false),
        Unit(id: 0x60, titleKA: "ხელსაწყოთა პანელი", zone: "cluster", slow: false), Unit(id: 0x98, titleKA: "კლიმატის ბლოკი", zone: "climate", slow: false)
    ]
    /// Renault და Dacia (2000-იანები): საკუთარი მისამართები, ddt4all-ის სიიდან; ის მათ ELM327-ით იმავე წესით ხსნის
    public static let renault: [Unit] = [
        Unit(id: 0x01, titleKA: abs, zone: "brakes", slow: true), Unit(id: 0x2C, titleKA: srs, zone: "airbag", slow: true), Unit(id: 0x04, titleKA: eps, zone: "steering", slow: false), Unit(id: 0x6E, titleKA: gear, zone: "transmission", slow: false),
        Unit(id: 0x26, titleKA: bcm, zone: "body", slow: false), Unit(id: 0x51, titleKA: clu, zone: "cluster", slow: false), Unit(id: 0x29, titleKA: ac, zone: "climate", slow: false)
    ]
    /// VAG K-Line: კავშირი ბლოკის ნომრით იხსნება (03, 15, 17…), მოთხოვნა კი KWP მისამართზე მიდის (ediabaslib-ის ცხრილი).
    /// KWP1281-ზე მოლაპარაკე ძველ ბლოკებს ELM327 ვერ კითხულობს.
    public static let vagLine: [Unit] = [
        Unit(id: 0x28, titleKA: abs, zone: "brakes", slow: true, number: 0x03), Unit(id: 0x58, titleKA: srs, zone: "airbag", slow: true, number: 0x15), Unit(id: 0x31, titleKA: eps, zone: "steering", slow: true, number: 0x44), Unit(id: 0x1A, titleKA: gear, zone: "transmission", slow: true, number: 0x02),
        Unit(id: 0xA4, titleKA: bcm, zone: "body", slow: true, number: 0x09), Unit(id: 0xA2, titleKA: "კომფორტის ბლოკი", zone: "body", slow: true, number: 0x46), Unit(id: 0x61, titleKA: clu, zone: "cluster", slow: true, number: 0x17), Unit(id: 0x98, titleKA: ac, zone: "climate", slow: true, number: 0x08)
    ]
    /// VW-ის ჯგუფი, CAN, TP 2.0: id — არხის მისამართი (ediabaslib-ის ცხრილი)
    public static let vagCAN: [Unit] = [
        Unit(id: 0x03, titleKA: abs, zone: "brakes", slow: false, iso: 0x713), Unit(id: 0x05, titleKA: srs, zone: "airbag", slow: false, iso: 0x715), Unit(id: 0x09, titleKA: eps, zone: "steering", slow: false, iso: 0x712), Unit(id: 0x02, titleKA: gear, zone: "transmission", slow: false, iso: 0x7E1),
        Unit(id: 0x01, titleKA: "ძრავის მართვის ბლოკი", zone: "engine", slow: false, iso: 0x7E0), Unit(id: 0x07, titleKA: clu, zone: "cluster", slow: false, iso: 0x714), Unit(id: 0x20, titleKA: bcm, zone: "body", slow: false, iso: 0x70E), Unit(id: 0x21, titleKA: "კომფორტის ბლოკი", zone: "body", slow: false),
        Unit(id: 0x2C, titleKA: ac, zone: "climate", slow: false, iso: 0x746), Unit(id: 0x1F, titleKA: "ქსელური კარიბჭე", zone: "body", slow: false, iso: 0x710), Unit(id: 0x19, titleKA: "ელექტრო სადგომი მუხრუჭის ბლოკი", zone: "brakes", slow: false, iso: 0x752), Unit(id: 0x2A, titleKA: "საჭის სვეტის ბლოკი", zone: "steering", slow: false, iso: 0x70C),
        Unit(id: 0x0A, titleKA: "სრული წამყვანი თვლების ბლოკი", zone: "transmission", slow: false, iso: 0x71D), Unit(id: 0x1D, titleKA: "პარკინგის დახმარების ბლოკი", zone: "adas", slow: false, iso: 0x70A), Unit(id: 0x0B, titleKA: "რადარის ბლოკი", zone: "adas", slow: false, iso: 0x757), Unit(id: 0x29, titleKA: "საბურავის წნევის ბლოკი", zone: "tires", slow: false, iso: 0x70B),
        Unit(id: 0x22, titleKA: "მძღოლის კარის ბლოკი", zone: "doors", slow: false, iso: 0x74A), Unit(id: 0x23, titleKA: "მგზავრის კარის ბლოკი", zone: "doors", slow: false, iso: 0x74B), Unit(id: 0x14, titleKA: "იმობილაიზერი", zone: "body", slow: false, iso: 0x711), Unit(id: 0x04, titleKA: "საკიდრის ბლოკი", zone: "suspension", slow: false, iso: 0x755),
        Unit(id: 0x06, titleKA: "ფარების ბლოკი", zone: "lights", slow: false, iso: 0x754), Unit(id: 0x26, titleKA: "სავარძლის ბლოკი", zone: "body", slow: false, iso: 0x74C), Unit(id: 0x43, titleKA: "მისაბმელის ბლოკი", zone: "body", slow: false, iso: 0x747), Unit(id: 0x34, titleKA: "საბარგულის კარის ბლოკი", zone: "doors", slow: false, iso: 0x723), Unit(id: 0x52, titleKA: "რადიო", zone: "media", slow: false), Unit(id: 0x4D, titleKA: "მულტიმედიის ბლოკი", zone: "media", slow: false, iso: 0x773)
    ]
    /// GM, J1850 VPW (აშშ-ის ბაზრის 1996–2007 წლები): ბლოკების მისამართები UniversalPatcher-ის სიიდან
    public static let gmVPW: [Unit] = [
        Unit(id: 0x28, titleKA: abs, zone: "brakes", slow: false), Unit(id: 0x29, titleKA: abs, zone: "brakes", slow: false), Unit(id: 0x58, titleKA: srs, zone: "airbag", slow: false), Unit(id: 0x18, titleKA: gear, zone: "transmission", slow: false), Unit(id: 0x1A, titleKA: "სრული წამყვანი თვლების ბლოკი", zone: "transmission", slow: false),
        Unit(id: 0x30, titleKA: eps, zone: "steering", slow: false), Unit(id: 0x31, titleKA: eps, zone: "steering", slow: false), Unit(id: 0x38, titleKA: "საკიდრის ბლოკი", zone: "suspension", slow: false), Unit(id: 0x40, titleKA: bcm, zone: "body", slow: false), Unit(id: 0x60, titleKA: clu, zone: "cluster", slow: false),
        Unit(id: 0x98, titleKA: ac, zone: "climate", slow: false), Unit(id: 0x99, titleKA: ac, zone: "climate", slow: false), Unit(id: 0x68, titleKA: ac, zone: "climate", slow: false), Unit(id: 0x80, titleKA: "რადიო", zone: "media", slow: false), Unit(id: 0x97, titleKA: "ტელემატიკის ბლოკი", zone: "media", slow: false), Unit(id: 0xA0, titleKA: "მძღოლის კარის ბლოკი", zone: "doors", slow: false)
    ]
    /// მარკის საკუთარი სია უპირატესია: Renault-ის 29 კლიმატია და არა ABS
    public static func list(_ make: String) -> [Unit] {
        let own = ["Renault", "Dacia"].contains(make) ? renault : Catalog.vagOwn.contains(make) ? vagLine : []
        return own + common.filter { c in !own.contains { $0.id == c.id && $0.zone != c.zone } }
    }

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
    public func sweepAll(make: String = "", preferred: OBDProtocol? = nil, progress: (@Sendable (Double, Int) -> Void)? = nil) async throws -> [ECUAddress] {
        var p = proto
        if p == .auto { do { p = try await detect(preferred: preferred).proto } catch ELMFault.unableToConnect { p = .kwpFast } }      // მხოლოდ ABS-ის გადამყვანი დგას
        guard p.isCAN else { return try await sweepLine(progress: progress) }
        let tp = Catalog.vagOwn.contains(make) && p == .can11_500, k = tp ? 0.85 : 1.0
        var found = try await sweep(make: make) { f, n in progress?(f * k, n) }
        if tp {
            for (i, u) in LineUnits.vagCAN.enumerated() where !found.contains(where: { $0.req == u.iso }) {
                try Task.checkCancellation()
                progress?(k + (1 - k) * Double(i) / Double(LineUnits.vagCAN.count), found.count)
                let a = ECUAddress.line(u.id, .tp20)
                guard let ok = try await opens(a) else { break }
                if ok { found.append(a) }
            }
            _ = try await attempt { try await self.session.leaveUnits() }
        }
        progress?(1, found.count)
        return found
    }

    /// true — ბლოკმა კავშირი გახსნა; nil — ადაპტერს ეს ბრძანებები არ აქვს
    func opens(_ a: ECUAddress) async throws -> Bool? {
        do { try await guarded { try await self.session.open(unit: a) }; return true }
        catch ELMFault.unknownCommand { return nil }
        catch let f as ELMFault { if f == .linkClosed { throw f }; return false }
    }

    /// ყველა ცნობილი K-Line ბლოკი. ok = false — ადაპტერი ცალკეულ ბლოკს ვერ მიმართავს.
    func lineScan(car: VehicleProfile, skip: Set<String>, tick: (Double, String, [ModuleReport]) -> Void) async throws -> (modules: [ModuleReport], ok: Bool) {
        var out: [ModuleReport] = [], fast: Bool? = true, slow: Bool? = true
        let list = LineUnits.list(car.make).filter { !skip.contains($0.zone) }
        for (n, u) in list.enumerated() where !out.contains(where: { $0.zone == u.zone }) {
            try Task.checkCancellation()
            tick(Double(n) / Double(max(list.count, 1)), u.titleKA, out)
            var hit: ECUAddress?
            for a in u.tries where hit == nil && (a.line == .fast ? fast : slow) != nil {
                switch try await opens(a) {
                case true?: hit = a
                case nil: if a.line == .fast { fast = nil } else { slow = nil }
                default: break
                }
            }
            if let a = hit { out.append(try await lineModule(a, title: u.titleKA, zone: u.zone, car: car)) }
        }
        return (out, fast != nil || slow != nil)
    }

    func lineModule(_ a: ECUAddress, title: String, zone: String, car: VehicleProfile) async throws -> ModuleReport {
        var m = ModuleReport(id: a.label, address: a, titleKA: title, zone: zone, proto: .kwp, reachable: true, dtcRead: false)
        if let r = try await readDTC(a, .kwp) {
            m.dtcRead = true
            m.dtcs = try r.dtcs.map { FoundDTC(raw: $0, info: try catalog.dtc($0, make: car.make, vehicle: car, address: a, zone: zone)) }.sorted { ($0.health.rank, $1.raw.code) > ($1.health.rank, $0.raw.code) }
        } else { m.noteKA = "ბლოკი ქსელშია, მაგრამ შეცდომების სია არ გასცა" }
        if a.line != .vpw { m.ident = try await identify(a, .kwp, psa: []).items }
        forget(a)
        return m
    }

    /// ძრავის ქარხნული სია: OBD მხოლოდ გამონაბოლქვთან დაკავშირებულ კოდებს იძლევა.
    /// ბლოკი მას ან უკვე გახსნილ OBD კავშირში იძლევა, ან საკუთარ მისამართზე ხელახლა გახსნის შემდეგ (სწრაფი ან 5-ბოდიანი). წინასწარ უცნობია, რომელი გზა იმუშავებს.
    func lineEngine(_ m: inout ModuleReport, car: VehicleProfile) async throws {
        guard m.address.req <= 0xFF, let u = UInt8(exactly: m.address.req) else { return }
        let own = Catalog.vagOwn.contains(car.make), obd = Set(m.dtcs.map(\.raw.code))
        func sae(_ d: RawDTC) -> String { let v = UInt16(d.raw, radix: 16) ?? 0; return DTCCodec.code(UInt8(v >> 8), UInt8(v & 255)) }
        var list: [RawDTC] = [], read = false
        for k in [ECUAddress.Line.home, .fast, .slow] {
            var a = own && k == .slow ? ECUAddress.vagLine(0x01, unit: u) : .line(u, k)
            if own { a.vag = true }
            guard try await opens(a) == true else { continue }
            let r = try await readDTC(a, .kwp)
            forget(a)
            guard let r else { continue }
            read = true
            for d in r.dtcs where !list.contains(where: { $0.raw == d.raw }) { list.append(d) }
            // OBD-ს კოდი ამ სიაშიც უნდა იყოს; თუ არ არის, სია შეიძლება სრული არ იყოს და შემდეგ გზასაც ვცდით
            if !list.isEmpty, obd.isSubset(of: Set(list.flatMap { [$0.code, sae($0)] })) { break }
        }
        m.factoryUnread = read ? nil : true
        guard read else { if m.noteKA.isEmpty { m.noteKA = Self.factoryNote }; return }
        if m.noteKA == Self.factoryNote { m.noteKA = "" }
        // VAG: ზოგი ძრავის ბლოკი სიას SAE-ს კოდებით იძლევა. თუ OBD-მ სწორედ ეს კოდი უკვე აჩვენა, ნომრად აღარ ვკითხულობთ
        let plain = own && list.contains { obd.contains(sae($0)) } && !list.contains { obd.contains($0.code) }
        for x in list {
            let d = plain ? RawDTC(code: sae(x), raw: x.raw, status: x.status, states: x.states, symptom: x.symptom) : x
            if let i = m.dtcs.firstIndex(where: { $0.raw.code == d.code }) { let o = m.dtcs[i].raw; m.dtcs[i].raw = RawDTC(code: o.code, raw: o.raw, ftb: o.ftb, status: d.status, states: o.states.union(d.states), symptom: d.symptom) } else { m.dtcs.append(FoundDTC(raw: d, info: try catalog.dtc(d, make: car.make, vehicle: car, address: m.address, zone: m.zone))) }
        }
        m.dtcRead = true
        m.dtcs.sort { ($0.health.rank, $1.raw.code) > ($1.health.rank, $0.raw.code) }
    }
    static let factoryNote = "ბლოკმა მხოლოდ სტანდარტული OBD კოდები გასცა, ქარხნული სია კი ვერ წაიკითხა. მასში სხვა შეცდომაც შეიძლება იყოს."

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
}

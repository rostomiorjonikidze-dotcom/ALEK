import Foundation

public enum DTCState: String, Sendable, Codable, CaseIterable {
    case confirmed, pending, permanent, active, history
    public var titleKA: String {
        switch self {
        case .confirmed: return "დადასტურებული"
        case .pending: return "მოსალოდნელი"
        case .permanent: return "მუდმივი"
        case .active: return "ახლა აქტიური"
        case .history: return "ძველი"
        }
    }
}

public struct RawDTC: Hashable, Sendable, Codable {
    public let code: String        // P0301
    public let raw: String         // 030100
    public let ftb: UInt8?         // SAE J2012 ხარვეზის ტიპი
    public let status: UInt8?
    public let states: Set<DTCState>
    /// KWP: სიმპტომი/ხარვეზის ტიპი
    public let symptom: UInt8?
    public init(code: String, raw: String, ftb: UInt8? = nil, status: UInt8? = nil, states: Set<DTCState>, symptom: UInt8? = nil) {
        self.code = code; self.raw = raw; self.ftb = ftb; self.status = status; self.states = states; self.symptom = symptom
    }
    public var full: String { ftb.map { $0 == 0 ? code : code + String(format: "-%02X", Int($0)) } ?? code }
}

public enum DTCCodec {
    public static func code(_ hi: UInt8, _ lo: UInt8) -> String {
        let l = ["P", "C", "B", "U"][Int(hi >> 6)]
        return l + String(format: "%X%X%02X", Int(hi >> 4 & 3), Int(hi & 15), Int(lo))
    }

    /// J1979 03/07/0A. CAN-ზე SID-ის შემდეგ დგას შეცდომების რაოდენობა, K‑Line/J1850-ზე — არა.
    public static func j1979(_ p: [UInt8], can: Bool, state: DTCState) -> [RawDTC] {
        guard p.count > 1 else { return [] }
        var body = Array(p.dropFirst())
        if can {
            let n = Int(body.removeFirst())
            body = Array(body.prefix(n * 2))
        }
        return stride(from: 0, to: body.count - 1, by: 2).compactMap { i in
            body[i] == 0 && body[i + 1] == 0 ? nil : RawDTC(code: code(body[i], body[i + 1]), raw: String(format: "%02X%02X", Int(body[i]), Int(body[i + 1])), states: [state])
        }
    }

    public static func udsStates(_ s: UInt8) -> Set<DTCState> {
        var r: Set<DTCState> = []
        if s & 0x01 != 0 { r.insert(.active) }
        if s & 0x08 != 0 { r.insert(.confirmed) }
        if s & 0x04 != 0 { r.insert(.pending) }
        if r.isEmpty { r.insert(.history) }
        return r
    }

    /// UDS 59 02 mask [DTC(3) status]…
    public static func uds(_ p: [UInt8]) -> [RawDTC] {
        guard p.count >= 3, p[0] == 0x59 else { return [] }
        let b = Array(p.dropFirst(3))
        return stride(from: 0, to: b.count - 3, by: 4).compactMap { i in
            if b[i] == 0 && b[i + 1] == 0 && b[i + 2] == 0 { return nil }
            // ბაიტი 0x50/0x10 — „მას შემდეგ, რაც წაიშალა, ტესტი არ ჩატარებულა“: ეს შეცდომა არ არის
            if b[i + 3] & 0x2F == 0 { return nil }
            return RawDTC(code: code(b[i], b[i + 1]), raw: ELMSession.hex(Array(b[i...i + 2])), ftb: b[i + 2], status: b[i + 3], states: udsStates(b[i + 3]))
        }
    }

    /// KWP2000 57/58 count [DTC(2) status]…
    public static func kwp(_ p: [UInt8]) -> [RawDTC] {
        guard p.count >= 2, p[0] == 0x57 || p[0] == 0x58 else { return [] }
        let b = Array(p.dropFirst(2)), n = Int(p[1])
        return (0..<min(n, b.count / 3)).compactMap { k in
            let i = k * 3
            if b[i] == 0 && b[i + 1] == 0 { return nil }
            let s = b[i + 2]
            // ISO 14230‑3: ბიტები 5–6 — შენახვის მდგომარეობა
            let st: Set<DTCState>
            switch s >> 5 & 3 {
            case 3: st = [.active, .confirmed]
            case 2: st = [.pending]
            case 1: st = [.history]
            default: st = [.confirmed]
            }
            return RawDTC(code: code(b[i], b[i + 1]), raw: ELMSession.hex([b[i], b[i + 1]]), status: s, states: st, symptom: s & 0x0F)
        }
    }

    /// VAG-ის KWP2000: იგივე 58-ის ფორმატი, მაგრამ ორი ბაიტი ათობითი ნომერია (0x0524 → 01316). 16384-დან — SAE-ს P კოდი.
    public static func vag(_ p: [UInt8]) -> [RawDTC] {
        kwp(p).map { d in
            let v = Int(d.raw, radix: 16) ?? 0, k = v - 16384
            let c = (0..<4096).contains(k) && k % 1024 <= 999 ? String(format: "P%d%03d", k / 1024, k % 1024) : String(format: "%05d", v)
            return RawDTC(code: c, raw: d.raw, status: d.status, states: d.states, symptom: d.symptom)
        }
    }

    /// GM Class 2 (J1850 VPW): ერთი შეტყობინება ერთ კოდზე — 59 [DTC(2) status]; სიის ბოლოა 59 00 00
    public static func class2(_ m: [[UInt8]]) -> [RawDTC] {
        var out: [RawDTC] = []
        for f in m where f.count >= 4 && f[0] == 0x59 && !(f[1] == 0 && f[2] == 0) {
            let s = f[3], c = code(f[1], f[2])
            var st: Set<DTCState> = []
            if s & 0x02 != 0 { st.insert(.active) }
            if s & 0x10 != 0 { st.insert(.confirmed) }
            if st.isEmpty { st = [s & 0x01 != 0 ? .pending : .history] }
            if !out.contains(where: { $0.code == c }) { out.append(RawDTC(code: c, raw: ELMSession.hex([f[1], f[2]]), status: s, states: st)) }
        }
        return out
    }

    /// GMLAN 81 [DTC(2) FTB status]
    public static func gmlan(_ frames: [[UInt8]]) -> [RawDTC] {
        frames.compactMap { f in
            guard f.count >= 5, !(f[1] == 0 && f[2] == 0) else { return nil }
            let s = f[4]
            var st: Set<DTCState> = []
            if s & 0x02 != 0 { st.insert(.active) }
            if s & 0x10 != 0 { st.insert(.confirmed) }
            if st.isEmpty { st = [.history] }
            return RawDTC(code: code(f[1], f[2]), raw: ELMSession.hex(Array(f[1...3])), ftb: f[3], status: s, states: st)
        }
    }
}

// MARK: მზადყოფნის მონიტორები (01 01)

public struct Readiness: Sendable, Equatable, Codable {
    public struct Monitor: Sendable, Equatable, Codable, Identifiable { public let id: String; public let titleKA: String; public let available: Bool; public let complete: Bool }
    public let mil: Bool
    public let dtcCount: Int
    public let diesel: Bool
    public let monitors: [Monitor]
    public var allComplete: Bool { monitors.allSatisfy { !$0.available || $0.complete } }

    public static func decode(_ p: [UInt8]) -> Readiness? {
        guard p.count >= 6, p[0] == 0x41, p[1] == 0x01 || p[1] == 0x41 else { return nil }
        let a = p[2], b = p[3], c = p[4], d = p[5]
        let diesel = b & 0x08 != 0
        var m = [("misfire", "ანთების გამოტოვება", b & 1 != 0, b & 0x10 == 0), ("fuel", "საწვავის სისტემა", b & 2 != 0, b & 0x20 == 0), ("comp", "კომპონენტები", b & 4 != 0, b & 0x40 == 0)]
        let names: [(Int, String, String)] = diesel
            ? [(0, "nmhc", "NMHC კატალიზატორი"), (1, "nox", "NOx/SCR სისტემა"), (3, "boost", "დაბერვის სისტემა"), (5, "egs", "გამონაბოლქვის სენსორები"), (6, "dpf", "ჭვარტლის ფილტრი (DPF)"), (7, "egr", "EGR და ფაზების მართვა")]
            : [(0, "cat", "კატალიზატორი"), (1, "hcat", "გამათბობელი კატალიზატორი"), (2, "evap", "საწვავის ორთქლი (EVAP)"), (3, "air", "დამატებითი ჰაერი"), (4, "gpf", "ნაწილაკების ფილტრი (GPF)"), (5, "o2", "ჟანგბადის სენსორები"), (6, "o2h", "სენსორების გათბობა"), (7, "egr", "EGR და ფაზების მართვა")]
        for (bit, id, t) in names { m.append((id, t, c >> bit & 1 != 0, d >> bit & 1 == 0)) }
        return Readiness(mil: a & 0x80 != 0, dtcCount: Int(a & 0x7F), diesel: diesel, monitors: m.map { Monitor(id: $0.0, titleKA: $0.1, available: $0.2, complete: $0.3) })
    }
}

public enum OBD2 {
    /// 4x PID b1 b2 b3 b4 → მხარდაჭერილი PID-ები
    public static func supported(_ p: [UInt8], base: UInt8) -> Set<UInt8> {
        guard let i = p.indices.first(where: { $0 >= 1 && p[$0] == base }), p.count >= i + 5 else { return [] }
        var s: Set<UInt8> = []
        for n in 0..<32 where p[i + 1 + n / 8] >> (7 - n % 8) & 1 == 1 { s.insert(base &+ UInt8(n + 1)) }
        return s
    }

    /// Mode 09 ტექსტი. K‑Line/J1850-ზე ნაწილები ცალ-ცალკე შეტყობინებაა: 49 02 NN xx xx xx xx
    public static func infoText(_ msgs: [[UInt8]], pid: UInt8, itemLength: Int) -> [String] {
        let m = msgs.filter { $0.count > 2 && $0[0] == 0x49 && $0[1] == pid }
        guard let f = m.first else { return [] }
        let data: [UInt8]
        if m.count > 1 || f.count == 7 { data = m.sorted { $0[2] < $1[2] }.flatMap { $0.dropFirst(3) } } else { data = Array(f.dropFirst(3)) }
        let body = m.count > 1 && data.count % itemLength != 0 ? Array(data.drop { $0 == 0 }) : data
        return stride(from: 0, to: max(body.count, 1), by: itemLength).compactMap { i in
            guard i < body.count else { return nil }
            let s = String(decoding: body[i..<min(i + itemLength, body.count)].filter { $0 >= 0x20 && $0 < 0x7F }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
            return s.isEmpty ? nil : s
        }
    }

    public static func cvn(_ p: [UInt8]) -> [String] {
        guard p.count >= 7, p[0] == 0x49, p[1] == 0x06 else { return [] }
        let b = Array(p.dropFirst(3))
        return stride(from: 0, to: b.count - 3, by: 4).map { ELMSession.hex(Array(b[$0..<$0 + 4])) }
    }
}

// MARK: Mode 06

public struct MonitorTest: Sendable, Equatable, Codable, Identifiable {
    public let mid: UInt8, tid: UInt8, uas: UInt8
    public let value: Double, min: Double, max: Double
    public let unit: String
    public let known: Bool
    public var passed: Bool { value >= min && value <= max }
    public var id: String { String(format: "%02X%02X%02X", Int(mid), Int(tid), Int(uas)) }

    /// 46 [MID TID UAS val(2) min(2) max(2)]…  (ISO 15765‑4)
    public static func decode(_ p: [UInt8]) -> [MonitorTest] {
        guard p.first == 0x46 else { return [] }
        let b = Array(p.dropFirst())
        return stride(from: 0, to: b.count - 8, by: 9).map { i in
            let u = b[i + 2]
            let s = UAS.table[u]
            func v(_ k: Int) -> Double {
                let r = Int(b[i + k]) << 8 | Int(b[i + k + 1])
                let x = u >= 0x80 && r > 0x7FFF ? r - 0x10000 : r
                return Double(x) * (s?.0 ?? 1) + (s?.1 ?? 0)
            }
            return MonitorTest(mid: b[i], tid: b[i + 1], uas: u, value: v(3), min: v(5), max: v(7), unit: s?.2 ?? "", known: s != nil)
        }
    }
    public var titleKA: String { UAS.monitor(mid) }
}

/// SAE J1979 დანართი E: მასშტაბი და ერთეული
enum UAS {
    static let table: [UInt8: (Double, Double, String)] = [
        0x01: (1, 0, ""), 0x02: (0.1, 0, ""), 0x03: (0.01, 0, ""), 0x04: (0.001, 0, ""), 0x05: (0.0000305, 0, ""), 0x06: (0.000305, 0, ""),
        0x07: (0.25, 0, "ბრ/წთ"), 0x08: (0.01, 0, "კმ/სთ"), 0x09: (1, 0, "კმ/სთ"), 0x0A: (0.122, 0, "მვ"), 0x0B: (0.001, 0, "ვ"), 0x0C: (0.01, 0, "ვ"),
        0x0D: (0.00390625, 0, "მა"), 0x0E: (0.001, 0, "ა"), 0x0F: (0.01, 0, "ა"), 0x10: (1, 0, "მწმ"), 0x11: (100, 0, "მწმ"), 0x12: (1, 0, "წმ"),
        0x13: (1, 0, "მომი"), 0x14: (1, 0, "ომი"), 0x15: (1, 0, "კომი"), 0x16: (0.1, -40, "°C"), 0x17: (0.01, 0, "კპა"), 0x18: (0.0117, 0, "კპა"),
        0x19: (0.079, 0, "კპა"), 0x1A: (1, 0, "კპა"), 0x1B: (10, 0, "კპა"), 0x1C: (0.01, 0, "°"), 0x1D: (0.5, 0, "°"), 0x1E: (0.0000305, 0, "λ"),
        0x1F: (0.05, 0, "A/F"), 0x20: (0.0039062, 0, ""), 0x21: (1, 0, "მჰც"), 0x22: (1, 0, "ჰც"), 0x23: (1, 0, "კჰც"), 0x24: (1, 0, ""), 0x25: (1, 0, "კმ"),
        0x26: (0.1, 0, "მვ/მწმ"), 0x27: (0.01, 0, "გ/წმ"), 0x28: (1, 0, "გ/წმ"), 0x29: (0.25, 0, "პა/წმ"), 0x2A: (0.001, 0, "კგ/სთ"), 0x2B: (1, 0, ""),
        0x2C: (0.01, 0, "გ/ცილ."), 0x2D: (0.01, 0, "მგ/ტაქტი"), 0x2E: (1, 0, ""), 0x2F: (0.01, 0, "%"), 0x30: (0.001526, 0, "%"), 0x31: (0.001, 0, "ლ"),
        0x32: (0.0000305, 0, "დიუმი"), 0x33: (0.00024414, 0, "λ"), 0x34: (1, 0, "წთ"), 0x35: (10, 0, "მწმ"), 0x36: (0.01, 0, "გ"), 0x37: (0.1, 0, "გ"),
        0x38: (1, 0, "გ"), 0x39: (0.01, -327.68, "%"),
        0x81: (1, 0, ""), 0x82: (0.1, 0, ""), 0x83: (0.01, 0, ""), 0x84: (0.001, 0, ""), 0x85: (0.0000305, 0, ""), 0x86: (0.000305, 0, ""),
        0x8A: (0.122, 0, "მვ"), 0x8B: (0.001, 0, "ვ"), 0x8C: (0.01, 0, "ვ"), 0x8D: (0.00390625, 0, "მა"), 0x8E: (0.001, 0, "ა"), 0x90: (1, 0, "მწმ"),
        0x96: (0.1, 0, "°C"), 0x9C: (0.01, 0, "°"), 0x9D: (0.5, 0, "°"), 0xA8: (1, 0, "გ/წმ"), 0xA9: (0.25, 0, "პა/წმ"), 0xAF: (0.01, 0, "%"),
        0xB0: (0.003052, 0, "%"), 0xB1: (2, 0, "მვ/წმ"), 0xFC: (0.01, 0, "კპა"), 0xFD: (0.001, 0, "კპა"), 0xFE: (0.25, 0, "პა")
    ]
    static func monitor(_ m: UInt8) -> String {
        switch m {
        case 0x01...0x10: return "ჟანგბადის სენსორი (ბანკი \((Int(m) - 1) / 4 + 1), სენსორი \((Int(m) - 1) % 4 + 1))"
        case 0x21...0x24: return "კატალიზატორი (ბანკი \(m - 0x20))"
        case 0x31...0x34: return "გამონაბოლქვის რეცირკულაცია EGR (ბანკი \(m - 0x30))"
        case 0x35...0x38: return "ფაზარეგულატორი VVT (ბანკი \(m - 0x34))"
        case 0x39...0x3D: return "საწვავის ორთქლის სისტემა (EVAP)"
        case 0x41...0x50: return "სენსორის გათბობა (ბანკი \((Int(m) - 0x41) / 4 + 1), სენსორი \((Int(m) - 0x41) % 4 + 1))"
        case 0x61...0x64: return "გამათბობელი კატალიზატორი (ბანკი \(m - 0x60))"
        case 0x71...0x74: return "დამატებითი ჰაერი (ბანკი \(m - 0x70))"
        case 0x81...0x84: return "საწვავის სისტემა (ბანკი \(m - 0x80))"
        case 0x85, 0x86: return "დაბერვის წნევა (ბანკი \(m - 0x84))"
        case 0x90, 0x91: return "NOx აბსორბერი (ბანკი \(m - 0x8F))"
        case 0x98, 0x99: return "NOx კატალიზატორი SCR (ბანკი \(m - 0x97))"
        case 0xA1: return "ანთების გამოტოვება (საერთო)"
        case 0xA2...0xAD: return "ანთების გამოტოვება (ცილინდრი \(m - 0xA1))"
        case 0xB0, 0xB1: return "ჭვარტლის ფილტრი DPF (ბანკი \(m - 0xAF))"
        default: return String(format: "მონიტორი %02X", Int(m))
        }
    }
}

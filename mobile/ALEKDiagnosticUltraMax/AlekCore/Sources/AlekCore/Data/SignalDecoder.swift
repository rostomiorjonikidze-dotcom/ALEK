import Foundation

public enum SignalValue: Sendable, Equatable {
    case number(Double)
    case label(String, raw: Int)
    case text(String)
}

public struct SignalDef: Sendable, Identifiable, Equatable {
    public enum Kind: Sendable, Equatable { case number, bcd, text, bytes, float }
    public var id: Int
    public var key: String
    public var titleKA: String
    public var titleEN: String
    public var groupKA: String = ""
    public var metric: String?
    public var bit: Int
    public var length: Int
    public var mul = 1.0, div = 1.0, add = 0.0
    public var min: Double?, max: Double?
    public var nullMin: Double?, nullMax: Double?
    /// true — მნიშვნელობა [min,max]-ში იკვეცება (OBDb-ის წესი)
    public var clamp = true
    public var signed = false
    public var littleEndian = false
    public var kind = Kind.number
    public var unit = ""          // ქართული ერთეული
    public var unitKey = ""       // onoff / offon / yesno / noyes და სხვ.
    public var decimals = 0
    public var labels: [String: String]?
    public var invalidRaw: [Int] = []
    public init(id: Int, key: String, titleKA: String, titleEN: String, bit: Int, length: Int) {
        self.id = id; self.key = key; self.titleKA = titleKA; self.titleEN = titleEN; self.bit = bit; self.length = length
    }

    public var needsBytes: Int { (bit + length + 7) / 8 }

    /// ნედლი მნიშვნელობა MSB-first; nil — მონაცემი არ ჰყოფნის
    public func raw(_ d: [UInt8]) -> Int? {
        guard length > 0, length <= 64, bit >= 0, bit + length <= d.count * 8 else { return nil }
        var v: UInt64 = 0
        if littleEndian, length > 8, bit % 8 == 0, length % 8 == 0 {
            for k in stride(from: length / 8 - 1, through: 0, by: -1) { v = v << 8 | UInt64(d[bit / 8 + k]) }
        } else {
            for i in bit..<(bit + length) { v = v << 1 | UInt64(d[i >> 3] >> (7 - UInt8(i & 7)) & 1) }
        }
        if signed, length < 64, v >> UInt64(length - 1) & 1 == 1 { return Int(Int64(bitPattern: v | (~0 << UInt64(length)))) }
        return Int(truncatingIfNeeded: v)
    }

    /// data — ბაიტები სერვისისა და იდენტიფიკატორის ექოს შემდეგ
    public func decode(_ d: [UInt8]) -> SignalValue? {
        switch kind {
        case .bcd, .bytes, .text:
            guard bit % 8 == 0, bit / 8 < d.count else {
                guard let r = raw(d) else { return nil }
                return .text(String(r, radix: 16, uppercase: true))
            }
            if length % 8 != 0 { return raw(d).map { .text(String($0, radix: 16, uppercase: true)) } }
            let b = Array(d[(bit / 8)..<Swift.min(d.count, (bit + length) / 8)])
            if b.isEmpty || (kind != .text && b.count * 8 < length) { return nil }
            if kind == .text {
                let s = String(decoding: b.filter { $0 >= 0x20 && $0 < 0x7F }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
                return s.isEmpty ? nil : .text(s)
            }
            if b.allSatisfy({ $0 == 0xFF }) { return nil }
            return .text(ELMSession.hex(b))
        case .float:
            guard length == 32, let r = raw(d) else { return nil }
            let f = Float(bitPattern: UInt32(truncatingIfNeeded: r))
            return f.isFinite ? .number(Double(f) * mul / div + add) : nil
        case .number: break
        }
        guard let r = raw(d) else { return nil }
        if invalidRaw.contains(r) { return nil }
        if let l = labels {
            if let t = l[String(r)] { return .label(t.isEmpty ? String(r) : t, raw: r) }
            if mul == 1, div == 1, add == 0 { return .label(String(r), raw: r) }
        }
        var v = Double(r) * mul / div + add
        let eps = 1e-9
        if let n = nullMin, v <= n + eps { return nil }
        if let n = nullMax, v >= n - eps { return nil }
        if clamp, let b = max, b > (min ?? 0) { v = Swift.min(Swift.max(v, min ?? 0), b) }
        switch unitKey {
        case "offon": return .label(v != 0 ? "ჩართულია" : "გამორთულია", raw: v == 0 ? 0 : Swift.max(1, Int(v)))
        case "onoff": return .label(v != 0 ? "გამორთულია" : "ჩართულია", raw: v == 0 ? 0 : Swift.max(1, Int(v)))
        case "noyes": return .label(v != 0 ? "კი" : "არა", raw: v == 0 ? 0 : Swift.max(1, Int(v)))
        case "yesno": return .label(v != 0 ? "არა" : "კი", raw: v == 0 ? 0 : Swift.max(1, Int(v)))
        default: return .number(v)
        }
    }

    /// ერთეულების ერთიანი ჩვენება: ბარი, °C, კმ. დეკოდირებული რიცხვი უცვლელი რჩება.
    public static func display(_ v: Double, unitKey: String, unit: String, decimals: Int) -> (Double, String, Int) {
        switch unitKey {
        case "psi": return (v * 0.0689476, "ბარი", 2)
        case "fahrenheit": return ((v - 32) / 1.8, "°C", 0)
        case "miles": return (v * 1.609344, "კმ", 0)
        case "milesPerHour": return (v * 1.609344, "კმ/სთ", 0)
        case "gallons": return (v * 3.785412, "ლ", 1)
        case "kilowattHoursPer100Miles": return (v / 1.609344, "კვტ·სთ/100კმ", 1)
        default: return (v, unit, decimals)
        }
    }

    public func format(_ v: SignalValue) -> String {
        switch v {
        case .label(let s, _), .text(let s): return s
        case .number(let n):
            let (x, u, d) = Self.display(n, unitKey: unitKey, unit: unit, decimals: decimals)
            let s = Self.number(x, d)
            return u.isEmpty ? s : u == "%" || u == "°" || u == "°C" ? s + u : s + " " + u
        }
    }

    public static func number(_ x: Double, _ d: Int) -> String {
        guard x.isFinite else { return "—" }
        var s = String(format: "%.\(Swift.max(0, d))f", x)
        if s.contains(".") { while s.hasSuffix("0") { s.removeLast() }; if s.hasSuffix(".") { s.removeLast() } }
        return s == "-0" ? "0" : s
    }
}

/// ერთი წაკითხვა: მისამართი, მოთხოვნა და მასში არსებული პარამეტრები
public struct LiveCommand: Sendable, Identifiable, Equatable {
    public enum Source: String, Sendable, Codable { case sae, obdb, psa, extra }
    public var id: String
    public var source: Source
    public var address: ECUAddress
    public var payload: [UInt8]
    public var signals: [SignalDef]
    /// სადიაგნოსტიკო სესია, თუ ბლოკი მის გარეშე არ პასუხობს (03, C0, 92)
    public var session: UInt8?
    public var sessionEnd: UInt8?
    public var titleKA = ""
    public var kind = "live"
    public var echo: Int { payload.first == 0x22 ? 3 : 2 }

    /// რამდენიმე წყაროს ერთი და იგივე მოთხოვნა ერთხელ იგზავნება. პირველი წყაროს სიგნალები რჩება;
    /// მომდევნოდან ემატება მხოლოდ ის, რაც პასუხის ჯერ აუღწერელ ბიტებს კითხულობს.
    public static func union(_ list: [LiveCommand]) -> [LiveCommand] {
        struct Key: Hashable { let req: UInt32; let ext: UInt8?; let p: [UInt8] }
        var out: [LiveCommand] = [], at: [Key: Int] = [:]
        for c in list {
            let k = Key(req: c.address.req, ext: c.address.ext, p: c.payload)
            guard let i = at[k] else { at[k] = out.count; out.append(c); continue }
            let have = out[i].signals
            out[i].signals += c.signals.filter { s in !have.contains { $0.key == s.key || (s.bit < $0.bit + $0.length && $0.bit < s.bit + s.length) } }
        }
        return out
    }

    public init(id: String, source: Source, address: ECUAddress, payload: [UInt8], signals: [SignalDef], session: UInt8? = nil, sessionEnd: UInt8? = nil) {
        self.id = id; self.source = source; self.address = address; self.payload = payload; self.signals = signals; self.session = session; self.sessionEnd = sessionEnd
    }

    /// response: სრული დადებითი პასუხი (62 F1 90 …)
    public func decode(_ response: [UInt8]) -> [(SignalDef, SignalValue)] {
        guard response.count > echo - 1 else { return [] }
        let d = Array(response.dropFirst(echo))
        return signals.compactMap { s in s.decode(d).map { (s, $0) } }
    }
}

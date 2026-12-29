import Foundation

/// განმეორებადი შემთხვევითობა: ერთი და იგივე seed ყოველთვის ერთსა და იმავე სცენარს იძლევა
public struct SeededRNG: RandomNumberGenerator, Sendable {
    var s: UInt64
    public init(_ seed: UInt64) { s = seed &+ 0x9E3779B97F4A7C15 }
    public mutating func next() -> UInt64 {
        s &+= 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    public mutating func bytes(_ n: Int) -> [UInt8] { (0..<n).map { _ in UInt8.random(in: 0...255, using: &self) } }
}

public struct SimDTC: Sendable, Equatable {
    public var code: String, ftb: UInt8, status: UInt8
    public init(_ code: String, ftb: UInt8 = 0, status: UInt8 = 0x09) { self.code = code; self.ftb = ftb; self.status = status }
    public var bytes: [UInt8] {
        if let n = Int(code) { return [UInt8(n >> 8 & 255), UInt8(n & 255)] }      // VAG-ის ათობითი ნომერი
        let c = Array(code)
        let hi = UInt8("PCBU".firstIndex(of: c[0])!.utf16Offset(in: "PCBU")) << 6 | UInt8(String(c[1]), radix: 16)! << 4 | UInt8(String(c[2]), radix: 16)!
        return [hi, UInt8(String(c[3...4]), radix: 16)!]
    }
}

extension SimDTC {
    /// VAG-ის KWP სია: P1296 → 16384 + 1·1024 + 296 = 17704
    var vag: [UInt8] {
        guard code.hasPrefix("P"), let k = Int(code.dropFirst(2)), let g = Int(code.dropFirst().prefix(1)) else { return bytes }
        let v = 16384 + g * 1024 + k
        return [UInt8(v >> 8), UInt8(v & 255)]
    }
}

public final class SimECU: @unchecked Sendable {
    public enum Style: Sendable { case uds, kwp, gmlan, obdOnly }
    public var name: String
    public var address: ECUAddress
    public var style: Style
    public var obd: Bool
    public var pids: [UInt8: [UInt8]] = [:]
    public var dynamic: (@Sendable (UInt8) -> [UInt8]?)?
    public var stored: [SimDTC] = [], pending: [SimDTC] = [], permanent: [SimDTC] = []
    public var freeze: (SimDTC, [UInt8: [UInt8]])?
    public var data: [[UInt8]: [UInt8]] = [:]             // 22/21/1A მოთხოვნა → მონაცემი
    public var info: [UInt8: [UInt8]] = [:]                // Mode 09 (NODI-ს ჩათვლით)
    public var monitors: [UInt8: [UInt8]] = [:]
    public var needsSession: UInt8?                        // DTC მხოლოდ ამ სესიაში
    public var pendingFirst = false                        // ჯერ 7F xx 78, შემდეგ პასუხი
    public var clearable = true
    public var vagNumbers = false                          // 17/18 სია VAG-ის ნომრებითაა, OBD კი — SAE კოდებით
    public var functionalOnly = false                      // პირად მისამართზე დუმს
    /// კოდები, რომლებსაც ბლოკი მხოლოდ ქარხნულ სიაში (17/18) იძლევა და OBD-ზე (03/07) არა
    public var factory: [SimDTC] = []
    /// K-Line ძრავის ბლოკი: რომელი გზით იძლევა ქარხნულ სიას
    public var ways: Set<ECUAddress.Line> = [.home, .fast, .slow]
    /// 5-ბოდიანი გახსნის მისამართი, თუ ის სხვაა (VAG-ის ძრავა: 01)
    public var slowID: UInt32?
    public var pin = 7                                     // K-Line: დიაგნოსტიკური კონექტორის კონტაქტი
    public private(set) var session: UInt8 = 0x01
    public private(set) var cleared = 0
    public var received: [[UInt8]] = []

    public init(name: String, address: ECUAddress, style: Style, obd: Bool = false) { self.name = name; self.address = address; self.style = style; self.obd = obd }

    static func bitmap(_ base: UInt8, _ s: Set<UInt8>) -> [UInt8] {
        var b: [UInt8] = [0, 0, 0, 0]
        for p in s where p > base && Int(p) <= Int(base) + 32 { let n = Int(p - base) - 1; b[n / 8] |= 0x80 >> UInt8(n % 8) }
        if s.contains(where: { Int($0) > Int(base) + 32 }) { b[3] |= 1 }
        return b
    }

    func note(_ q: [UInt8]) { received.append(q) }
    func value(_ p: UInt8) -> [UInt8]? { dynamic?(p) ?? pids[p] }

    /// ერთი მოთხოვნის პასუხები რიგით (უმეტესად ერთი)
    func handle(_ q: [UInt8], functional: Bool, can: Bool) -> [[UInt8]] {
        guard let s = q.first else { return [] }
        received.append(q)
        func neg(_ c: UInt8) -> [[UInt8]] { functional ? [] : [[0x7F, s, c]] }
        func ok(_ r: [UInt8]) -> [[UInt8]] { pendingFirst && !functional && s != 0x3E ? [[0x7F, s, 0x78], r] : [r] }
        if s <= 0x0A, s != 0x04 || obd {
            guard obd else { return neg(0x11) }
            switch s {
            case 0x01:
                var r: [UInt8] = [0x41]
                for p in q.dropFirst().prefix(can ? 6 : 1) {
                    if p % 0x20 == 0 {
                        let b = Self.bitmap(p, Set(pids.keys))
                        if p == 0 || b != [0, 0, 0, 0] { r += [p] + b }
                    } else if let v = value(p) { r += [p] + v }
                }
                return r.count > 1 ? ok(r) : neg(0x12)
            case 0x02:
                guard q.count >= 3, let f = freeze else { return q.count >= 2 && q[1] == 2 ? ok([0x42, 2, 0, 0, 0]) : neg(0x12) }
                if q[1] == 2 { return ok([0x42, 2, 0] + f.0.bytes) }
                if q[1] % 0x20 == 0 { return ok([0x42, q[1], 0] + Self.bitmap(q[1], Set(f.1.keys).union([2]))) }
                return f.1[q[1]].map { ok([0x42, q[1], 0] + $0) } ?? neg(0x12)
            case 0x03, 0x07, 0x0A:
                let l = s == 3 ? stored.filter { $0.status & 0x08 != 0 } : s == 7 ? pending : permanent
                if can { return ok([s + 0x40, UInt8(l.count)] + l.flatMap(\.bytes)) }
                if l.isEmpty { return ok([s + 0x40, 0, 0, 0, 0, 0, 0]) }
                return stride(from: 0, to: l.count, by: 3).map { i in
                    var b = l[i..<min(i + 3, l.count)].flatMap(\.bytes); while b.count < 6 { b.append(0) }
                    return [s + 0x40] + b
                }
            case 0x04: wipe(); return ok([0x44])
            case 0x06:
                guard q.count > 1 else { return neg(0x12) }
                if q[1] % 0x20 == 0 { return ok([0x46, q[1]] + Self.bitmap(q[1], Set(monitors.keys))) }
                return monitors[q[1]].map { ok([0x46] + $0) } ?? neg(0x31)
            case 0x09:
                guard q.count > 1 else { return neg(0x12) }
                if q[1] == 0 {
                    var r: [UInt8] = [0x49, 0]
                    if !can { r.append(1) }
                    return ok(r + Self.bitmap(0, Set(info.keys)))
                }
                guard let v = info[q[1]] else { return neg(0x12) }
                if can { return ok([0x49, q[1]] + v) }
                var d = Array(v.dropFirst()); while d.count % 4 != 0 { d.insert(0, at: 0) }
                var parts: [[UInt8]] = []
                for i in stride(from: 0, to: d.count, by: 4) {
                    let head: [UInt8] = [0x49, q[1], UInt8(i / 4 + 1)]
                    parts.append(head + Array(d[i..<i + 4]))
                }
                return parts
            default: return neg(0x11)
            }
        }
        if style == .obdOnly { return neg(0x11) }
        switch s {
        case 0x3E:
            if style == .uds { return q.count == 2 ? ok([0x7E, q[1]]) : neg(0x13) }
            return q.count == 1 ? ok([0x7E]) : neg(0x12)
        case 0x10:
            guard q.count == 2 else { return neg(0x13) }
            let known: Set<UInt8> = style == .uds ? [1, 2, 3] : [0x81, 0xC0, 0x89, 0x92]
            guard known.contains(q[1]) else { return neg(0x12) }
            session = q[1]
            let timing: [UInt8] = style == .uds ? [0, 0x32, 1, 0xF4] : []
            return ok([0x50, q[1]] + timing)
        case 0x19 where q.count == 6 && (q[1] == 0x04 || q[1] == 0x06):     // დეტალები: პასუხი მზა ბაიტებია
            guard style == .uds else { return neg(0x11) }
            guard let d = data[q] else { return neg(data.keys.contains { $0.count == 6 && $0[0] == 0x19 && $0[1] == q[1] } ? 0x31 : 0x12) }
            return ok([0x59, q[1]] + d)
        case 0x19:
            guard style == .uds else { return neg(0x11) }
            guard q.count == 3, q[1] == 2 else { return neg(0x12) }
            if let n = needsSession, session != n { return neg(0x7F) }
            var r: [UInt8] = [0x59, 2, 0xFF]
            for d in stored + pending where d.status & q[2] != 0 { r += d.bytes; r += [d.ftb, d.status] }
            return ok(r)
        case 0x17, 0x18:
            guard style == .kwp else { return neg(0x11) }
            guard s == 0x17 ? q.count == 3 : q.count == 4 else { return neg(0x12) }
            if let n = needsSession, session != n { return neg(0x80) }
            let l = stored + pending + factory
            var r: [UInt8] = [s + 0x40, UInt8(l.count)]
            for d in l { r += vagNumbers ? d.vag : d.bytes; r.append(d.status) }
            return ok(r)
        case 0x14:
            guard style != .gmlan, q.count == (style == .uds ? 4 : 3) else { return neg(0x13) }
            if let n = needsSession, session != n { return neg(style == .uds ? 0x7F : 0x80) }
            wipe(); return ok(style == .uds ? [0x54] : [0x54, 0xFF, 0x00])
        case 0x04: wipe(); return ok([0x44])
        case 0x21, 0x22, 0x1A:
            // ზოგი PSA ბლოკი UDS-ზე ლაპარაკობს, იდენტიფიკაციას კი 21/1A სერვისით იძლევა (PSA-RE)
            guard let v = data[q] else { return neg(style == .uds && s != 0x22 || style == .kwp && s == 0x22 ? 0x11 : 0x31) }
            return ok([s + 0x40] + q.dropFirst() + v)
        default: return neg(0x11)
        }
    }

    /// GMLAN $A9 81: ცალკეული კადრები, ბოლოს ცარიელი
    func gmlanFrames(_ q: [UInt8]) -> [[UInt8]] {
        guard style == .gmlan, q.count == 3, q[0] == 0xA9, q[1] == 0x81 else { return [] }
        var r: [[UInt8]] = []
        for d in stored + pending where d.status & q[2] != 0 { var f: [UInt8] = [0x81]; f += d.bytes; f += [d.ftb, d.status, 0, 0, 0]; r.append(f) }
        r.append([0x81, 0, 0, 0, 0, 0, 0, 0])
        return r
    }

    private func wipe() { cleared += 1; if clearable { stored = []; pending = []; factory = []; freeze = nil } }
}

public final class SimVehicle: @unchecked Sendable {
    public var proto: OBDProtocol
    public var ecus: [SimECU]
    public var voltage = 14.1
    public var ignition = true
    /// დემო: მანქანა დგას და ძრავის ტესტს ასრულებს — ჯერ უქმი სვლა, შემდეგ 2500 ბრუნი
    public var standing: Date?
    /// OBD-ს არ პასუხობს, მაგრამ სალტე ცოცხალია
    public init(proto: OBDProtocol, ecus: [SimECU]) { self.proto = proto; self.ecus = ecus }

    /// K-Line-ის ბლოკი, რომელიც მხოლოდ საკუთარი მისამართით იხსნება
    func unit(_ id: UInt32, _ l: ECUAddress.Line, pins: Set<Int>) -> SimECU? { ecus.first { $0.address.line == l && ($0.address.ext.map(UInt32.init) ?? $0.address.req) == id && pins.contains($0.pin) } }

    func reply(req: UInt32, ext: UInt8?, payload: [UInt8]) -> [(SimECU, [[UInt8]])] {
        let functional = req == 0x7DF || req == 0x18DB33F1 || !proto.isCAN
        return ecus.compactMap { e in
            if e.address.line != nil { return nil }
            if functional { guard e.obd || e.address.req == req else { return nil } } else { guard !e.functionalOnly, e.address.req == req, e.address.ext == ext else { return nil } }
            let r = e.handle(payload, functional: functional, can: proto.isCAN)
            return r.isEmpty ? nil : (e, r)
        }
    }
}

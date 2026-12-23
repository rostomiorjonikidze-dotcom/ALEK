import Foundation

/// UDS 19 04 (მდგომარეობა შეცდომის მომენტში) და 19 06 (გაფართოებული მონაცემები). მხოლოდ კითხვა.
public enum DTCDetails {
    struct Record: Sendable { let bytes: Int; let title: String; let unit: String }
    /// Renault-ის ჩანაწერები (CanZE): ნომერი → სიგრძე და შინაარსი
    static let renault: [UInt8: Record] = [
        0x80: Record(bytes: 3, title: "გარბენი შეცდომის დროს", unit: "კმ"), 0x81: Record(bytes: 1, title: "გაქრობის შემდეგ გასული ციკლი", unit: ""),
        0x82: Record(bytes: 1, title: "რამდენჯერ მოხდა", unit: ""), 0x84: Record(bytes: 1, title: "რამდენჯერ მოხდა (მე-2 მთვლელი)", unit: ""),
        0x85: Record(bytes: 3, title: "გარბენი ბოლო გაქრობისას", unit: "კმ"), 0x86: Record(bytes: 3, title: "გავლილი მანძილი შეცდომით", unit: "კმ"),
        0x87: Record(bytes: 3, title: "გარბენი პირველი გამოჩენისას", unit: "კმ")
    ]
    static let renaultMakes: Set<String> = ["Renault", "Dacia", "Alpine", "smart"]

    static func km(_ n: Int) -> String {
        let s = String(n), k = s.count % 3
        var o = String(s.prefix(k))
        for (i, c) in s.dropFirst(k).enumerated() { if i % 3 == 0, !o.isEmpty { o += " " }; o.append(c) }
        return o
    }

    /// 59 06 DTC(3) სტატუსი [ნომერი მონაცემი]… სიგრძეები პასუხში არ წერია, ამიტომ მთელი პასუხი ზუსტად უნდა დაიშალოს; სხვა ფორმატს არ ვიღებთ.
    public static func extended(_ p: [UInt8], dtc: [UInt8]) -> [IdentItem] {
        guard p.count > 6, p[0] == 0x59, p[1] == 0x06, Array(p[2..<5]) == dtc else { return [] }
        var i = 6, out: [IdentItem] = [], seen = Set<UInt8>()
        while i < p.count {
            guard let r = renault[p[i]], seen.insert(p[i]).inserted, i + r.bytes < p.count else { return [] }
            let v = p[(i + 1)...(i + r.bytes)].reduce(0) { $0 << 8 | Int($1) }
            i += 1 + r.bytes
            if v == 1 << (8 * r.bytes) - 1 { continue }     // FF… — მნიშვნელობა არ ინახება
            out.append(IdentItem(title: r.title, value: r.unit.isEmpty ? String(v) : km(v) + " " + r.unit))
        }
        return out
    }

    public struct Value: Sendable, Hashable { public let did: Int; public let data: [UInt8] }

    /// 59 04 DTC(3) სტატუსი [ნომერი რაოდენობა [DID მონაცემი]…]… DID-ის სიგრძე პასუხში არ წერია: ვეძებთ დაყოფას, რომელიც რაოდენობას ზუსტად ემთხვევა.
    /// თუ დაყოფა ცალსახა არ არის, რჩება მხოლოდ ის მნიშვნელობები, რომლებიც ორივე ვარიანტშია.
    public static func snapshot(_ p: [UInt8], dtc: [UInt8], known: [Int: Int]) -> [Value] {
        guard p.count > 8, p[0] == 0x59, p[1] == 0x04, Array(p[2..<5]) == dtc, p[7] > 0 else { return [] }
        var found: [[Value]] = [], cur: [Value] = [], steps = 0
        struct State: Hashable { let pos: Int; let left: Int }
        var dead = Set<State>()
        func looks(_ d: Int) -> Bool { known[d] != nil || d >> 12 == 0xD || d >> 12 == 0xF || d >> 8 == 0x01 }
        func split(_ pos: Int, _ left: Int) -> Bool {      // true — ამ ადგილიდან ამოხსნა არსებობს
            steps += 1
            if left == 0 {
                if pos == p.count { found.append(cur); return true }
                return pos + 2 <= p.count && p[pos + 1] > 0 && split(pos + 2, Int(p[pos + 1]))
            }
            guard steps < 20_000, pos + 3 <= p.count, !dead.contains(State(pos: pos, left: left)) else { return false }
            let did = Int(p[pos]) << 8 | Int(p[pos + 1])
            guard looks(did) else { return false }
            var any = false
            for n in known[did].map({ [$0] }) ?? Array(1...8) where pos + 2 + n <= p.count {
                cur.append(Value(did: did, data: Array(p[(pos + 2)..<(pos + 2 + n)])))
                if split(pos + 2 + n, left - 1) { any = true }
                cur.removeLast()
                if found.count >= 2 { return true }
            }
            if !any { dead.insert(State(pos: pos, left: left)) }
            return any
        }
        _ = split(8, Int(p[7]))
        guard let a = found.first else { return [] }
        guard found.count > 1 else { return a }
        let b = Set(found[1])
        return a.filter(b.contains)
    }

    /// Stellantis e-CMP (Esco): გარბენი და საათი (0.1 წმ) ყველა ბლოკის გაყინულ კადრში
    static let clockDID = 0xD4CA, odometerDIDs: Set<Int> = [0xD49C, 0xD401]

    /// როდის ჩაიწერა საათი `then`, თუ ახლა `now`-ს უჩვენებს
    public static func when(_ then: Int, now: Int, at date: Date) -> Date? {
        guard then > 0, then <= now, Double(now - then) / 10 < 50 * 365.25 * 86400 else { return nil }
        return date.addingTimeInterval(-Double(now - then) / 10)
    }
    static func stamp(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "dd.MM.yyyy HH:mm"
        return f.string(from: d)
    }
}

extension DiagnosticEngine {
    /// ცნობილი DID-ები ბლოკზე: ბრძანება და მონაცემის სიგრძე
    func knownDIDs(_ m: ModuleReport, vehicle v: VehicleProfile) async throws -> [Int: LiveCommand] {
        var d: [Int: LiveCommand] = [:]
        for c in try await moduleCommands(m, vehicle: v).extended where c.payload.count == 3 && c.payload[0] == 0x22 {
            let k = Int(c.payload[1]) << 8 | Int(c.payload[2]); if d[k] == nil { d[k] = c }
        }
        return d
    }

    /// რა ინახება შეცდომებთან ერთად. რასაც ბლოკი არ იძლევა ან ბაზა არ იცნობს, უბრალოდ არ ჩანს.
    func addDetails(_ m: inout ModuleReport, vehicle v: VehicleProfile, limit: Int = 12) async throws {
        guard m.proto == .uds, m.dtcs.contains(where: { $0.raw.raw.count == 6 }) else { return }
        let a = m.address
        let kin = try catalog.extraVehicles(make: v.make, model: v.model, year: v.year)
        let ecmp = kin.contains { $0.source == "esco" && $0.model.contains("e-CMP") }
        let renault = DTCDetails.renaultMakes.contains(v.make) && (v.make != "smart" || (v.year ?? 2014) >= 2014) || kin.contains { $0.source == "canze" }
        let known = try await knownDIDs(m, vehicle: v)
        guard ecmp || renault || !known.isEmpty else { return }
        var bad04 = 0, bad06 = renault ? 0 : 9, clock: (value: Int, at: Date)?? = .none
        let order = m.dtcs.indices.sorted { (m.dtcs[$1].health.rank, $0) < (m.dtcs[$0].health.rank, $1) }
        for i in order.prefix(limit) {
            guard let raw = ResponseParser.bytes(Substring(m.dtcs[i].raw.raw)), raw.count == 3 else { continue }
            var items: [IdentItem] = []
            /// nil — ბლოკს ეს მოთხოვნა არ აქვს
            func read(_ f: UInt8) async throws -> [UInt8]? {
                let q = [0x19, f] + raw + [0xFF]
                do {
                    do { return try await ask(q, a, ms: 400, retries: 0) } catch ELMFault.negative(_, let c) where [0x22, 0x7E, 0x7F].contains(c) {
                        guard await startSession(a, 0x03) else { return nil }
                        return try await ask(q, a, ms: 400, retries: 0)
                    }
                } catch ELMFault.linkClosed { throw ELMFault.linkClosed } catch is CancellationError { throw CancellationError() } catch { return nil }
            }
            if bad06 < 2 { if let r = try await read(0x06) { items += DTCDetails.extended(r, dtc: raw); bad06 = 0 } else { bad06 += 1 } }
            if bad04 < 2, ecmp || !known.isEmpty {
                if let r = try await read(0x04) {
                    bad04 = 0
                    for x in DTCDetails.snapshot(r, dtc: raw, known: known.mapValues { $0.signals.map(\.needsBytes).max() ?? 1 }) {
                        if ecmp, x.did == DTCDetails.clockDID, x.data.count == 4 {
                            if case .none = clock {
                                let now = try await attempt { try await self.ask([0x22, 0xD4, 0xCA], a, retries: 0) }
                                clock = .some(now.flatMap { $0.count == 7 ? ($0[3...].reduce(0) { $0 << 8 | Int($1) }, Date()) : nil })
                            }
                            if let c = clock ?? nil, let d = DTCDetails.when(x.data.reduce(0) { $0 << 8 | Int($1) }, now: c.value, at: c.at) { items.insert(IdentItem(title: "როდის მოხდა", value: DTCDetails.stamp(d)), at: 0) }
                        } else if ecmp, DTCDetails.odometerDIDs.contains(x.did) {
                            let n = x.data.reduce(0) { $0 << 8 | Int($1) }
                            // ბატარეის ბლოკი გარბენს სხვა მასშტაბით ინახავს — ფორმულა ბაზაშია
                            let v = known[x.did]?.signals.first.flatMap { s -> Int? in if case .number(let d)? = s.decode(x.data) { return Int(d) }; return nil } ?? n
                            if v > 0, v < 2_000_000 { items.append(IdentItem(title: "გარბენი შეცდომის დროს", value: DTCDetails.km(v) + " კმ")) }
                        } else if let c = known[x.did] {
                            for (s, val) in c.decode([0x62, UInt8(x.did >> 8), UInt8(x.did & 255)] + x.data) where !s.titleKA.isEmpty { items.append(IdentItem(title: s.titleKA, value: s.format(val))) }
                        }
                    }
                } else { bad04 += 1 }
            }
            var seen = Set<String>()
            items = Array(items.filter { seen.insert($0.title).inserted }.prefix(16))
            if !items.isEmpty { m.dtcs[i].detail = items }
            if bad04 >= 2, bad06 >= 2 { break }
        }
    }
}

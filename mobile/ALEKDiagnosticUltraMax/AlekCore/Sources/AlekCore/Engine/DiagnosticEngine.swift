import Foundation

/// დიაგნოსტიკის ძრავა. UI-ს არ იცნობს: იღებს კავშირს და ბაზას, აბრუნებს ანგარიშს და პროგრესს.
/// ყველა მოთხოვნა მხოლოდ კითხულობს; ერთადერთი ცვლილება — შეცდომების წაშლა — ცალკე მეთოდია და დადასტურებას ითხოვს.
public actor DiagnosticEngine {
    public let catalog: Catalog
    public let channel: ELMChannel
    public let session: ELMSession
    public nonisolated let simulation: Bool
    public private(set) var reconnects = 0
    public private(set) var adapter = AdapterInfo()
    public private(set) var proto: OBDProtocol = .auto
    public private(set) var supported: [UInt32: Set<UInt8>] = [:]     // პასუხის მისამართი → PID-ები
    private var batchOK = true
    /// ბლოკები, რომლებიც პირად მისამართზე პასუხობენ / მხოლოდ საერთოზე პასუხობენ / ჯერ არცერთზე
    private var direct: Set<ECUAddress> = [], broadcast: Set<ECUAddress> = [], silent: [ECUAddress: Int] = [:]
    private var openSession: [ECUAddress: UInt8] = [:]
    private var onReconnect: (@Sendable (Bool) -> Void)?
    public var maxReconnects = 4

    public init(link: ByteLink, catalog: Catalog, timeScale: Double = 1) {
        self.catalog = catalog
        channel = ELMChannel(link: link, timeScale: timeScale)
        session = ELMSession(channel: channel)
        simulation = link.isSimulation
    }

    public func setReconnectHandler(_ f: @escaping @Sendable (Bool) -> Void) { onReconnect = f }

    // MARK: კავშირი

    /// გახსნა და ადაპტერის მომზადება
    @discardableResult
    public func connect() async throws -> AdapterInfo {
        try await channel.open()
        adapter = try await guarded { try await self.session.initialize() }
        return adapter
    }

    @discardableResult
    public func detect(preferred: OBDProtocol? = nil) async throws -> ELMSession.Detection {
        let d = try await guarded { try await self.session.detectProtocol(preferred: preferred) }
        proto = d.proto
        return d
    }

    public func disconnect() async { await channel.close(); openSession = [:]; supported = [:] }

    private func pause(_ s: Double) async throws { try await Task.sleep(nanoseconds: UInt64(max(0.001, s * channel.timeScale) * 1e9)) }

    /// კავშირის გაწყვეტისას: აღდგენა მზარდი პაუზით და იმავე ნაბიჯის გამეორება
    func guarded<T: Sendable>(_ f: @Sendable () async throws -> T) async throws -> T {
        do { return try await f() } catch ELMFault.linkClosed {
            onReconnect?(true)
            defer { onReconnect?(false) }
            var wait = 0.5
            for _ in 0..<maxReconnects {
                try Task.checkCancellation()
                try await pause(wait)
                wait *= 2
                do { try await session.reconnect() } catch is CancellationError { throw CancellationError() } catch { continue }
                reconnects += 1; openSession = [:]
                // მხოლოდ კავშირის ახალი დაკარგვა იწვევს კიდევ ერთ ცდას; „NO DATA“ ჩვეულებრივი პასუხია
                do { return try await f() } catch ELMFault.linkClosed { continue }
            }
            throw ELMFault.linkClosed
        }
    }

    /// შეცდომა — nil; კავშირის საბოლოო დაკარგვა და გაუქმება ზემოთ გადის
    func attempt<T: Sendable>(_ f: @Sendable () async throws -> T) async throws -> T? {
        do { return try await guarded(f) } catch is CancellationError { throw CancellationError() } catch ELMFault.linkClosed { throw ELMFault.linkClosed } catch { return nil }
    }

    func ask(_ p: [UInt8], _ a: ECUAddress, ms: Int = 200, retries: Int = 1) async throws -> [UInt8] {
        try await guarded { try await self.session.request(p, to: a, responseMs: ms, retries: retries) }
    }

    /// OBD მოთხოვნა ერთ ბლოკზე. თუ ბლოკი პირად მისამართზე დუმს, ვეკითხებით საერთო მისამართით.
    /// own: პასუხი მხოლოდ ამ ბლოკისგან მიიღება (ცოცხალი SAE სენსორისთვის ნებისმიერი ბლოკის პასუხი ვარგა).
    func askOBD(_ q: [UInt8], _ a: ECUAddress, retries: Int = 1, own: Bool = false) async throws -> [UInt8] {
        if !a.isFunctional, !broadcast.contains(a) {
            do { let r = try await ask(q, a, retries: retries); direct.insert(a); return r }
            catch let f as ELMFault {
                if case .negative = f { direct.insert(a) }
                guard f == .noData, !direct.contains(a), silent[a, default: 0] < 3 else { throw f }
            }
        }
        let m: [ECUMessage]
        do { m = try await guarded { try await self.session.obd(q) }.filter { ELMSession.matches($0.payload, q) } } catch ELMFault.noData { m = [] }
        guard let x = m.first(where: { $0.source == a.resp }) ?? (own ? nil : m.first) else {
            if !a.isFunctional, !broadcast.contains(a) { silent[a, default: 0] += 1 }
            throw ELMFault.noData
        }
        if !a.isFunctional { broadcast.insert(a) }
        return x.payload
    }

    // MARK: OBD-II

    /// VIN ყველა ხელმისაწვდომი გზით: Mode 09, UDS F190, KWP
    public func readVIN(candidates: [ECUAddress] = []) async throws -> VIN? {
        if let m = try await attempt({ try await self.session.obd([0x09, 0x02], timeout: 8) }) {
            for (_, g) in Dictionary(grouping: m, by: \.source).sorted(by: { $0.key < $1.key }) {
                for t in OBD2.infoText(g.map(\.payload), pid: 2, itemLength: 17) { if let v = VIN(t) { return v } }
            }
        }
        let is29 = await session.proto.is29bit
        guard await session.proto.isCAN else { return nil }
        let base = is29 ? [ECUAddress(req: 0x18DA10F1, resp: 0x18DAF110), ECUAddress(req: 0x18DA40F1, resp: 0x18DAF140)] : [ECUAddress(req: 0x7E0, resp: 0x7E8)]
        for a in base + candidates.prefix(6) {
            for q: [UInt8] in [[0x22, 0xF1, 0x90], [0x1A, 0x90]] {
                if let r = try await attempt({ try await self.session.request(q, to: a, retries: 0) }) {
                    let t = String(decoding: r.dropFirst(q.count).filter { $0 >= 0x20 && $0 < 0x7F }, as: UTF8.self)
                    if let v = VIN(String(t.prefix(17))) ?? VIN(String(t.suffix(17))) { return v }
                }
            }
        }
        return nil
    }

    /// ბლოკების მიერ მხარდაჭერილი PID-ები
    @discardableResult
    public func discoverPIDs() async throws -> [UInt32: Set<UInt8>] {
        var all: [UInt32: Set<UInt8>] = [:]
        var base: UInt8 = 0
        direct = []; broadcast = []; silent = [:]
        while true {
            guard let m = try await attempt({ [base] in try await self.session.obd([0x01, base]) }) else { break }
            var more = false
            for x in m {
                let s = OBD2.supported(x.payload, base: base)
                all[x.source, default: []].formUnion(s)
                if s.contains(base &+ 0x20) { more = true }
            }
            if !more || base >= 0xC0 { break }
            base += 0x20
        }
        supported = all
        return all
    }

    public func readiness() async throws -> Readiness? {
        guard let m = try await attempt({ try await self.session.obd([0x01, 0x01]) }) else { return nil }
        let r = m.sorted { $0.source < $1.source }.compactMap { Readiness.decode($0.payload) }
        return r.max { $0.monitors.filter(\.available).count < $1.monitors.filter(\.available).count }
    }

    /// ერთსა და იმავე სიას ვკითხულობთ, სანამ ორი წაკითხვა ერთმანეთს არ დაემთხვევა.
    /// ELM327-ის სერიულ ხაზს საკონტროლო ჯამი არ აქვს, ამიტომ ერთი დაზიანებული სიმბოლო სხვა კოდს „ქმნის“.
    /// ცარიელი სია („სუფთაა“) მიიღება მხოლოდ მაშინ, თუ არცერთ წაკითხვაში კოდი არ გამოჩნდა.
    func agreed<T: Sendable, K: Collection & Equatable>(_ limit: Int = 5, empties: (T) -> Int = { _ in 2 }, key: (T) -> K, _ read: () async throws -> T?) async throws -> T? {
        var seen: [K] = []
        for _ in 0..<limit {
            guard let v = try await read() else { if seen.isEmpty { return nil } else { continue } }
            let k = key(v)
            seen.append(k)
            let n = seen.filter { $0 == k }.count
            if k.isEmpty ? n >= empties(v) && n == seen.count : n >= 2 { return v }
        }
        return nil
    }

    /// 03 + 07 + 0A, დაჯგუფებული ბლოკების მიხედვით
    public func obdDTCs() async throws -> [UInt32: [RawDTC]] {
        var out: [UInt32: [String: RawDTC]] = [:]
        let can = await session.proto.isCAN
        var answered = Set<UInt32>()
        for (svc, st) in [(UInt8(0x03), DTCState.confirmed), (0x07, .pending), (0x0A, .permanent)] {
            let m = try await agreed(key: { (l: [ECUMessage]) in l.map { "\($0.source):\(ELMSession.hex($0.payload))" }.sorted() }) {
                var m = try await self.attempt({ try await self.session.obd([svc]) }) ?? []
                // თუ ცნობილი ბლოკის პასუხი დაიკარგა, მას ცალკე ვეკითხებით — დაკარგული პასუხი „სისუფთავედ“ არ ითვლება
                if can, svc != 0x0A {
                    for id in self.supported.keys.sorted() where !m.contains(where: { $0.source == id }) {
                        guard let a = ECUAddress.physical(forResponse: id) else { continue }
                        if let r = try await self.attempt({ try await self.session.request([svc], to: a, retries: 1) }) { m.append(ECUMessage(source: id, payload: r)) }
                    }
                }
                return m.isEmpty ? nil : m
            } ?? []
            for x in m {
                if svc == 0x03 { answered.insert(x.source) }
                for d in DTCCodec.j1979(x.payload, can: can, state: st) {
                    if let o = out[x.source]?[d.code] { out[x.source]![d.code] = RawDTC(code: d.code, raw: d.raw, states: o.states.union(d.states)) } else { out[x.source, default: [:]][d.code] = d }
                }
            }
        }
        var r = out.mapValues { $0.values.sorted { $0.code < $1.code } }
        for a in answered where r[a] == nil { r[a] = [] }
        return r
    }

    public func freezeFrame() async throws -> FreezeFrame? {
        guard let m = try await attempt({ try await self.session.obd([0x02, 0x02, 0x00]) }), let f = m.first(where: { $0.payload.count >= 5 && ($0.payload[3] != 0 || $0.payload[4] != 0) }) else { return nil }
        let code = DTCCodec.code(f.payload[3], f.payload[4])
        let a = ECUAddress.source(f.source)
        let sae = try catalog.sae()
        var pids: Set<UInt8> = []
        for b: UInt8 in [0x00, 0x20, 0x40] {
            guard let r = try? await askOBD([0x02, b, 0x00], a, own: true), r.count >= 7 else { break }
            let s = OBD2.supported([r[0], r[1]] + r[3...], base: b)
            pids.formUnion(s)
            if !s.contains(b + 0x20) { break }
        }
        var items: [IdentItem] = [], values: [String: Double] = [:]
        for p in pids.sorted() where p != 0x02 && p % 0x20 != 0 {
            guard let c = sae[p], let r = try? await askOBD([0x02, p, 0x00], a, own: true), r.count > 3 else { continue }
            for s in c.signals.prefix(4) {
                guard let v = s.decode(Array(r.dropFirst(3))) else { continue }
                items.append(IdentItem(title: s.titleKA, value: s.format(v)))
                if case .number(let n) = v { values[s.key] = n }
            }
        }
        return FreezeFrame(code: code, items: items, values: values)
    }

    /// სენსორების მოკლე ჩანაწერი დასკვნისთვის. ნელი პარამეტრები ერთხელ იკითხება, სწრაფი — ყოველ წრეზე.
    public func sample(into start: Snapshot = Snapshot(), rounds: Int = 6, seconds: Double = 10, tick: (@Sendable (Snapshot) -> Void)? = nil) async throws -> Snapshot {
        let all = try await saeCommands().filter { $0.payload.count == 2 }
        let quick = all.filter { Snapshot.fast.contains($0.payload[1]) }, slow = all.filter { Snapshot.slow.contains($0.payload[1]) }
        var s = start
        guard !quick.isEmpty else { return s }
        let t0 = ContinuousClock.now
        for i in 0..<max(rounds, 1) {
            try Task.checkCancellation()
            s.add(try await poll(i == 0 ? quick + slow : quick))
            // ძველი ბლოკი ძაბვას არ გადმოსცემს: ადაპტერი კონექტორზე ზომავს
            if !all.contains(where: { $0.payload[1] == 0x42 }), let v = try await attempt({ try await self.session.readVoltage() }) ?? nil { s.add(["VBAT": v]) }
            tick?(s)
            if ContinuousClock.now - t0 > .seconds(seconds) { break }
            if i + 1 < rounds { try await pause(0.25) }
        }
        return s
    }

    public func calibration() async throws -> [IdentItem] {
        var r: [IdentItem] = []
        if let m = try await attempt({ try await self.session.obd([0x09, 0x04], timeout: 8) }) {
            for (_, g) in Dictionary(grouping: m, by: \.source).sorted(by: { $0.key < $1.key }) { for t in OBD2.infoText(g.map(\.payload), pid: 4, itemLength: 16) { r.append(IdentItem(title: "კალიბრაცია", value: t)) } }
        }
        if let m = try await attempt({ try await self.session.obd([0x09, 0x06], timeout: 8) }) { for x in m { for t in OBD2.cvn(x.payload) { r.append(IdentItem(title: "საკონტროლო ჯამი (CVN)", value: t)) } } }
        if let m = try await attempt({ try await self.session.obd([0x09, 0x0A], timeout: 8) }) { for x in m { for t in OBD2.infoText([x.payload], pid: 0x0A, itemLength: 20) { r.append(IdentItem(title: "ბლოკის სახელი", value: t.replacingOccurrences(of: "\u{0}", with: ""))) } } }
        return r
    }

    /// Mode 06: მონიტორების შედეგები (მხოლოდ CAN)
    public func monitorTests() async throws -> [MonitorTest] {
        guard await session.proto.isCAN else { return [] }
        var mids: [ECUAddress: Set<UInt8>] = [:]
        var base: UInt8 = 0
        while true {
            guard let m = try await attempt({ [base] in try await self.session.obd([0x06, base]) }) else { break }
            var more = false
            for x in m { let s = OBD2.supported(x.payload, base: base); mids[ECUAddress.source(x.source), default: []].formUnion(s); more = more || s.contains(base &+ 0x20) }
            if !more || base >= 0xE0 { break }
            base += 0x20
        }
        var out: [MonitorTest] = []
        for (a, s) in mids.sorted(by: { $0.key.req < $1.key.req }) {
            for p in s.sorted() where p % 0x20 != 0 { if let r = try await attempt({ try await self.askOBD([0x06, p], a, own: true) }) { out += MonitorTest.decode(r) } }
        }
        return out
    }

    // MARK: ბლოკები

    /// ბლოკი ქსელშია? პასუხი (თუნდაც უარყოფითი) ნიშნავს, რომ არის.
    func present(_ c: ECUCandidate) async throws -> ECUCandidate.Proto? {
        for p in c.protos {
            let q: [UInt8]
            switch p { case .uds: q = [0x3E, 0x00]; case .kwp: q = [0x3E]; case .gmlan: q = [0x3E]; case .obd: q = [0x01, 0x00] }
            // „NO DATA“ ბლოკის დუმილია; დაკარგული ან დაზიანებული პასუხი კი კავშირის ხარვეზია და კითხვა მეორდება
            ask: for last in [false, false, true] {
                do {
                    _ = try await guarded { try await self.session.request(q, to: c.address, timeout: 3, responseMs: 120, retries: 0) }
                    return p
                } catch ELMFault.negative(_, let code) {
                    // 0x11/0x12/0x13: ბლოკი ცოცხალია, მაგრამ ეს ფორმატი არ აქვს — ვცდით შემდეგ პროტოკოლს
                    if c.protos.count > 1, p != c.protos.last, code == 0x11 || code == 0x12 || code == 0x13 { break ask }
                    return p
                } catch ELMFault.noData { break ask } catch let f as ELMFault { if f == .linkClosed { throw f }; if last { break ask } }
            }
        }
        return nil
    }

    func startSession(_ a: ECUAddress, _ s: UInt8) async -> Bool {
        if openSession[a] == s { return true }
        if (try? await ask([0x10, s], a)) != nil { openSession[a] = s; return true }
        return false
    }
    func forget(_ a: ECUAddress) { openSession[a] = nil }
    func endSession(_ a: ECUAddress, kwp: Bool) async {
        guard openSession[a] != nil else { return }
        openSession[a] = nil
        _ = try? await ask([0x10, kwp ? 0x81 : 0x01], a, retries: 0)
    }

    /// შეცდომების წაკითხვა ბლოკის პროტოკოლით; nil — ბლოკმა სია არ მოგვცა
    func readDTC(_ a: ECUAddress, _ p: ECUCandidate.Proto) async throws -> (dtcs: [RawDTC], proto: ECUCandidate.Proto)? {
        var known = p
        // GMLAN-ის კადრებს რიგითი ნომერი არ აქვს და დაკარგული კადრი არ ჩანს, ამიტომ „სუფთა“ პასუხს სამჯერ ვამოწმებთ
        return try await agreed(empties: { $0.proto == .gmlan ? 3 : 2 }, key: { (r: (dtcs: [RawDTC], proto: ECUCandidate.Proto)) in r.dtcs.map(\.full).sorted() }) {
            let r = try await self.readOnce(a, known)
            if let r { known = r.proto }
            return r
        }
    }

    private func readOnce(_ a: ECUAddress, _ p: ECUCandidate.Proto) async throws -> (dtcs: [RawDTC], proto: ECUCandidate.Proto)? {
        let uds: [[UInt8]] = [[0x19, 0x02, 0xFF], [0x19, 0x02, 0x09], [0x19, 0x02, 0x08]]
        let kwp: [[UInt8]] = [[0x17, 0xFF, 0x00], [0x18, 0x00, 0xFF, 0x00], [0x18, 0x02, 0xFF, 0x00]]
        func run(_ list: [[UInt8]], session: UInt8) async throws -> [RawDTC]? {
            for round in 0..<2 {
                var denied = false
                for q in list {
                    do {
                        let r = try await ask(q, a, ms: 400)
                        return q[0] == 0x19 ? DTCCodec.uds(r) : a.vag == true ? DTCCodec.vag(r) : DTCCodec.kwp(r)
                    } catch ELMFault.negative(_, let c) {
                        if [0x22, 0x7E, 0x7F, 0x80, 0x33].contains(c) { denied = true; break }
                        if c == 0x11, a.line == nil { break }
                    } catch ELMFault.linkClosed { throw ELMFault.linkClosed } catch is CancellationError { throw CancellationError() } catch { continue }
                }
                if denied, a.line != nil { openSession[a] = nil }        // არხი თავიდან გაიხსნა და სესია დაიკარგა
                guard round == 0, denied || session != 0x03, await startSession(a, session) else { return nil }
            }
            return nil
        }
        // K-Line-ზე სტანდარტული სია 18-ია; სესია — მხოლოდ ჩვეულებრივი დიაგნოსტიკური (81)
        if a.line == .vpw { return try await vpwDTC(a).map { ($0, .kwp) } }
        if a.line == .tp20 { _ = await startSession(a, 0x89); return try await run([kwp[2], kwp[1]], session: 0x89).map { ($0, .kwp) } }
        if a.line != nil { return try await run([kwp[1], kwp[2], kwp[0]], session: 0x81).map { ($0, .kwp) } }
        let order: [ECUCandidate.Proto] = p == .kwp ? [.kwp, .uds] : p == .gmlan ? [.gmlan, .uds] : [.uds, .kwp]
        for o in order {
            switch o {
            case .gmlan:
                let u: UInt32 = (0x7E0...0x7E7).contains(a.req) ? a.req - 0x1F8 : a.req + 0x300
                if let f = try await attempt({ try await self.session.gmlanDTC(a, uudt: u) }) { return (DTCCodec.gmlan(f), .gmlan) }
            case .kwp: if let d = try await run(kwp, session: 0xC0) { return (d, .kwp) }
            default: if let d = try await run(uds, session: 0x03) { return (d, .uds) }
            }
        }
        return nil
    }

    static func text(_ b: [UInt8]) -> String? {
        let t = b.filter { $0 != 0 && $0 != 0xFF }
        guard !t.isEmpty else { return nil }
        if t.allSatisfy({ $0 >= 0x20 && $0 < 0x7F }) {
            let s = String(decoding: t, as: UTF8.self).trimmingCharacters(in: .whitespaces)
            return s.isEmpty ? nil : s
        }
        return b.count <= 12 ? ELMSession.hex(b) : nil
    }

    /// K-Line-ის იდენტიფიკატორში ტექსტი და ორობითი ბაიტები ერთმანეთშია არეული: რჩება ტექსტის ნაჭრები
    static func runs(_ b: [UInt8]) -> String? {
        let t = b.split { $0 < 0x20 || $0 > 0x7E }.map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespaces) }.filter { $0.count >= 4 }
        return t.isEmpty ? nil : t.joined(separator: " · ")
    }

    func identify(_ a: ECUAddress, _ p: ECUCandidate.Proto, psa: [Int]) async throws -> (items: [IdentItem], ecu: Catalog.PSAIdent?) {
        var items: [IdentItem] = []
        var hit: Catalog.PSAIdent?
        if !psa.isEmpty {
            let ids = try catalog.psaIdents(psa)
            var replies: [[UInt8]: [UInt8]] = [:]
            var dead = Set<[UInt8]>()
            for i in ids where !dead.contains(i.ident) {
                if replies[i.ident] == nil {
                    if let r = try await attempt({ try await self.session.request(i.ident, to: a, responseMs: 400, retries: 1) }) { replies[i.ident] = r } else { dead.insert(i.ident); continue }
                }
                let d = Array(replies[i.ident]!.dropFirst(i.ident.count))
                guard i.pos.upperBound <= d.count else { continue }
                let part = ELMSession.hex(Array(d[i.pos]))
                if let e = try catalog.psaECU(part: part, among: [i.id]) ?? catalog.psaECU(part: String(part.prefix(10)), among: [i.id]) {
                    hit = i; _ = e
                    items.append(IdentItem(title: "ბლოკის მოდელი", value: i.model)); items.append(IdentItem(title: "ნომერი", value: part))
                    break
                }
            }
        }
        let q: [(String, [UInt8])] = p == .uds
            ? [("სისტემა", [0x22, 0xF1, 0x97]), ("ნაწილის ნომერი", [0x22, 0xF1, 0x87]), ("პროგრამის ვერსია", [0x22, 0xF1, 0x89]), ("აპარატურა", [0x22, 0xF1, 0x91]), ("მწარმოებელი", [0x22, 0xF1, 0x8A])]
            : a.vag == true ? [("იდენტიფიკატორი", [0x1A, 0x9B])] : [("იდენტიფიკატორი", [0x1A, 0x80]), ("ნაწილის ნომერი", [0x1A, 0x87])]
        var miss = 0
        for (t, r) in q where miss < 3 {
            if let x = try await attempt({ try await self.session.request(r, to: a, retries: 0) }), let s = Self.text(Array(x.dropFirst(r.count))) ?? (a.line == nil ? nil : Self.runs(Array(x.dropFirst(r.count)))) { items.append(IdentItem(title: t, value: String(s.prefix(48)))) } else { miss += 1 }
        }
        return (items, hit)
    }

    /// ერთი კანდიდატის სრული შემოწმება: არის თუ არა, შეცდომები, ვინაობა, დეტალები. nil — ანგარიშში არ ჩანს.
    func examine(_ c: ECUCandidate, car: VehicleProfile, own: [RawDTC]?) async throws -> ModuleReport? {
        let inOBD = c.address.resp.map { supported[$0] != nil } ?? false || own != nil
        let pr = c.address.isFunctional ? nil : try await present(c)      // საერთო მისამართზე მხოლოდ OBD მოთხოვნები იგზავნება
        if pr == nil && !inOBD {
            // მხოლოდ მოდელისთვის ცნობილი ბლოკები ჩანს ნაცრისფრად; ზოგადი დიაპაზონის ცარიელი მისამართები — არა
            return c.source != "ზოგადი" && !c.quiet ? ModuleReport(id: c.id, address: c.address, titleKA: c.titleKA, zone: c.zone, proto: c.protos.first ?? .uds, reachable: false, dtcRead: false) : nil
        }
        var m = ModuleReport(id: c.id, address: c.address, titleKA: c.titleKA, zone: c.zone, proto: pr ?? .obd, reachable: true, dtcRead: own != nil)
        var raw = own ?? []
        if let pr {
            if let r = try await readDTC(c.address, pr) {
                m.dtcRead = true; m.proto = r.proto
                for d in r.dtcs {
                    if let i = raw.firstIndex(where: { $0.code == d.code && $0.ftb == nil }) { raw[i] = RawDTC(code: d.code, raw: d.raw, ftb: d.ftb, status: d.status, states: raw[i].states.union(d.states), symptom: d.symptom) } else { raw.append(d) }
                }
            } else if !m.dtcRead { m.noteKA = "ბლოკი ქსელშია, მაგრამ შეცდომების სია არ გასცა" } else { m.factoryUnread = true; m.noteKA = Self.factoryNote }
            let idn = try await identify(c.address, m.proto == .obd ? .uds : m.proto, psa: c.psaIDs + c.psaGuess)
            m.ident = idn.items
            if let h = idn.ecu { m.psaECU = h.id; m.titleKA = h.titleKA; m.zone = h.zone } else if m.zone == "other", let k = Coverage.classify(idn.items) { m.titleKA = k.titleKA; m.zone = k.zone }
            await endSession(c.address, kwp: m.proto == .kwp)
        }
        let psa = m.psaECU.map { [$0] } ?? c.psaIDs
        m.dtcs = try raw.map { FoundDTC(raw: $0, info: try catalog.dtc($0, make: car.make, psaECU: psa, vehicle: car, address: c.address)) }.sorted { ($0.health.rank, $1.raw.code) > ($1.health.rank, $0.raw.code) }
        if pr != nil, !m.dtcs.isEmpty {
            try await addDetails(&m, vehicle: car)
            await endSession(c.address, kwp: false)
        }
        return m
    }

    // MARK: სრული დიაგნოსტიკა

    public func fullScan(vehicle: VehicleProfile, scope: ScanScope = .all, preferred: OBDProtocol? = nil, extra: [ECUCandidate] = [], progress: @escaping @Sendable (ScanProgress) -> Void) async throws -> ScanReport {
        let start = Date(), startReconnects = reconnects
        var p = ScanProgress(phase: .adapter, fraction: 0.02, detail: "", found: 0, dtcs: 0)
        func tell(_ ph: ScanProgress.Phase, _ f: Double, _ d: String = "") { p.phase = ph; p.fraction = f; p.detail = d; progress(p) }
        tell(.adapter, 0.02)
        if !(await channel.isOpen) { try await connect() }
        tell(.network, 0.05)
        var car = vehicle
        // ძველი მანქანა: ძრავის გარდა ბლოკები K-Line-ზეა. Fiat-ის ჯგუფში ასეა მაშინაც, როცა ძრავა უკვე CAN-ზეა.
        let old = (car.year ?? 2005) <= 2011
        var det = ELMSession.Detection(proto: .auto, obdResponds: false), units: (modules: [ModuleReport], ok: Bool)?
        func scanUnits(_ from: Double, _ to: Double, skip: Set<String>, _ known: [ModuleReport]) async throws -> (modules: [ModuleReport], ok: Bool) {
            try await lineScan(car: car, skip: skip) { f, t, l in
                p.found = (known + l).filter(\.reachable).count; p.dtcs = (known + l).reduce(0) { $0 + $1.dtcs.count }
                tell(.modules, from + (to - from) * f, t)
            }
        }
        if scope == .all {
            do { det = try await detect(preferred: preferred) } catch ELMFault.unableToConnect where old {
                // ძრავა არ პასუხობს (მაგ. ABS-ის გადამყვანი დგას): ცალკეულ ბლოკებს მაინც ვცდით
                let l = try await scanUnits(0.22, 0.94, skip: [], [])
                guard !l.modules.isEmpty else { throw ELMFault.unableToConnect }
                units = l
            }
        } else { units = try await scanUnits(0.10, 0.94, skip: [], []) }
        if units != nil { det = ELMSession.Detection(proto: .kwpFast, obdResponds: false) }
        if !det.obdResponds { supported = [:] }
        var rep = ScanReport(simulation: simulation, vehicle: car, adapter: await session.info, proto: det.proto, obdResponds: det.obdResponds)
        rep.voltage = try await attempt { try await self.session.readVoltage() } ?? nil

        tell(.vin, max(p.fraction, 0.10))
        rep.vin = units == nil ? try await readVIN() : nil
        if let v = rep.vin {
            if car.make.isEmpty, let m = v.make { car.make = m }
            if car.year == nil { car.year = v.year }
            car.vin = v.text
        }
        rep.vehicle = car

        tell(.engine, max(p.fraction, 0.14))
        var obd: [UInt32: [RawDTC]] = [:]
        if det.obdResponds {
            try await discoverPIDs()
            rep.readiness = try await readiness()
            tell(.engine, 0.18)
            obd = try await obdDTCs()
            rep.freeze = try await freezeFrame()
            tell(.engine, 0.19, "სენსორების ჩვენებები")
            if let s = try await attempt({ try await self.sample() }), !s.isEmpty { rep.live = s }
            tell(.engine, 0.21, "ბლოკის საკუთარი ტესტები")
            if let t = try await attempt({ try await self.monitorTests() }), !t.isEmpty { rep.tests = t }
            rep.calibration = try await calibration()
        }

        // OBD-ზე მოპასუხე ბლოკები ყოველთვის შედის სიაში
        var mods: [ModuleReport] = []
        let isCAN = det.proto.isCAN
        var cand = isCAN ? extra + (try catalog.candidates(make: car.make, model: car.model, year: car.year, is29: det.proto.is29bit)).filter { c in !extra.contains { $0.address.req == c.address.req && $0.address.ext == c.address.ext } } : []
        if isCAN {
            for id in Set(supported.keys).union(obd.keys).sorted() {
                let a = ECUAddress.source(id)
                if cand.contains(where: { a.isFunctional ? $0.address.resp == id : $0.address.req == a.req }) { continue }
                // არასტანდარტული მისამართი: ძრავის ბლოკს ბრუნების სენსორით ვცნობთ
                let t = a.isFunctional && supported[id]?.contains(0x0C) == true ? ("ძრავის მართვის ბლოკი", "engine") : Catalog.defaultTitle(a)
                cand.insert(ECUCandidate(address: a, titleKA: t.0, zone: t.1, protos: [.uds, .kwp], source: "OBD"), at: 0)
            }
            // იგივე ბიტის სიგანის მისამართები ჯერ — პროტოკოლის გადართვა ერთხელ
            cand = cand.filter { $0.address.is29 == det.proto.is29bit } + cand.filter { $0.address.is29 != det.proto.is29bit && $0.source != "ზოგადი" && (!$0.quiet || (car.year ?? 0) >= 2018) }
        } else {
            for id in Set(supported.keys).union(obd.keys).sorted() {
                let t = id == 0x18 || id == 0x1A ? ("გადაცემათა კოლოფის ბლოკი", "transmission") : ("ძრავის მართვის ბლოკი", "engine")
                var m = ModuleReport(id: String(format: "%02X", Int(id)), address: ECUAddress(req: id, resp: id), titleKA: t.0, zone: t.1, proto: .obd, reachable: true, dtcRead: obd[id] != nil)
                m.dtcs = try (obd[id] ?? []).map { FoundDTC(raw: $0, info: try catalog.dtc($0, make: car.make, vehicle: car, address: m.address)) }
                mods.append(m)
            }
        }

        // წილები პროგრესის ზოლზე: ცნობილი ბლოკები, ქსელის ძებნა, ცალკე ენაზე მოლაპარაკე ბლოკები
        let vag = det.proto == .can11_500 && Catalog.vagOwn.contains(car.make) && (2002...2016).contains(car.year ?? 2008)
        let apart = isCAN && (vag || old && LineUnits.family(car.make)), c1 = 0.60, c2 = apart ? 0.78 : 0.94
        for (n, c) in cand.enumerated() {
            try Task.checkCancellation()
            p.found = mods.filter(\.reachable).count; p.dtcs = mods.reduce(0) { $0 + $1.dtcs.count }
            tell(.modules, 0.22 + (c1 - 0.22) * Double(n) / Double(max(cand.count, 1)), c.titleKA)
            // იმავე მოთხოვნაზე ბლოკმა უკვე უპასუხა — სხვა პასუხის მისამართი აღარ მოწმდება
            if !c.address.isFunctional, mods.contains(where: { $0.reachable && $0.address.req == c.address.req && $0.address.ext == c.address.ext }) { continue }
            if let m = try await examine(c, car: car, own: c.address.resp.flatMap { obd[$0] }) { mods.append(m) }
        }

        // ბაზა ყველა მოდელს ვერ იცნობს: ქსელს თვითონ ვარჩევთ და ნაპოვნ ბლოკს მისივე ტექსტით ვცნობთ
        if isCAN {
            let names = try catalog.units(make: car.make)
            func hunt(_ is29: Bool, _ from: Double, _ to: Double) async throws {
                let known = Set(mods.filter(\.reachable).compactMap(\.address.resp))
                let r = try await search(make: car.make, is29: is29, known: known, limit: Self.searchLimit) { f, n in tell(.modules, from + (to - from) * f, n > 0 ? "ქსელში ბლოკების ძებნა · ახალი: \(n)" : "ქსელში ბლოკების ძებნა") }
                if !r.complete { rep.partialSearch = true }
                for a in r.found {
                    try Task.checkCancellation()
                    let t = names.first { $0.address.req == a.req && $0.address.ext == a.ext }.map { ($0.titleKA, $0.zone) } ?? Catalog.defaultTitle(a)
                    p.found = mods.filter(\.reachable).count; p.dtcs = mods.reduce(0) { $0 + $1.dtcs.count }
                    tell(.modules, to, t.0)
                    guard let m = try await examine(ECUCandidate(address: a, titleKA: t.0, zone: t.1, protos: [.uds, .kwp], source: "ძებნა", quiet: true), car: car, own: nil) else { continue }
                    mods.removeAll { !$0.reachable && $0.address.req == a.req && $0.address.ext == a.ext }      // ბაზაში სხვა პასუხის მისამართი ეწერა
                    mods.append(m)
                }
            }
            let mid = (c1 + c2) / 2, home29 = det.proto.is29bit
            try await hunt(home29, c1, mid)
            // ABS ან ბალიშები ჯერ კიდევ არ ჩანს: შეიძლება მისამართების მეორე სიგანეზეა
            if !["brakes", "airbag"].allSatisfy({ z in mods.contains { $0.zone == z && $0.reachable && !$0.isSecondary } }), !Catalog.vag.contains(car.make), !Catalog.bmw.contains(car.make), (car.year ?? 2010) >= 2004 { try await hunt(!home29, mid, c2) }
        }

        let isLine = [.iso9141, .kwpSlow, .kwpFast].contains(det.proto)
        func replace(_ l: [ModuleReport]) {
            // ნაპოვნი ბლოკი იმავე ზონის „არ პასუხობს“ ჩანაწერს ცვლის
            mods.removeAll { m in !m.reachable && l.contains { $0.zone == m.zone } }
            mods += l
        }
        func counted(_ from: Double, _ to: Double) -> (Double, String, [ModuleReport]) -> Void {
            { f, t, l in p.found = (mods + l).filter(\.reachable).count; p.dtcs = (mods + l).reduce(0) { $0 + $1.dtcs.count }; tell(.modules, from + (to - from) * f, t) }
        }
        if let u = units { mods += u.modules } else if isLine || isCAN && old && LineUnits.family(car.make) {
            let u = try await scanUnits(isCAN ? c2 : 0.22, isCAN ? 0.94 : 0.90, skip: Set(mods.filter { $0.reachable && !$0.isSecondary }.map(\.zone)), mods)
            units = u
            replace(u.modules)
            if isLine { for i in mods.indices where mods[i].proto == .obd { tell(.modules, 0.92, mods[i].titleKA); try await lineEngine(&mods[i], car: car) } }
        } else if vag {
            let up = mods.filter(\.reachable)
            let u = try await tpScan(car: car, skip: Set(up.map(\.address.req)), zones: Set(up.map(\.zone)), tick: counted(c2, 0.94))
            _ = try await attempt { try await self.session.leaveUnits() }
            replace(u.modules)
        } else if det.proto == .j1850vpw, Catalog.gm.contains(car.make) || car.make.isEmpty || car.make == "Isuzu" {
            replace(try await vpwScan(car: car, skip: Set(mods.filter { $0.reachable && !$0.isSecondary }.map(\.zone)), tick: counted(0.22, 0.94)).modules)
        }
        if units != nil { _ = try await attempt { try await self.session.leaveUnits() } }       // ვერ მოხერხდა — შემდეგი მოთხოვნა თავიდან სცდის

        // ძველ J1850 ქსელზე ძრავა მხოლოდ სტანდარტულ OBD კოდებს იძლევა; ანგარიში ამას არ მალავს
        for i in mods.indices where mods[i].proto == .obd && mods[i].reachable && mods[i].dtcRead && mods[i].factoryUnread == nil && !isLine {
            mods[i].factoryUnread = true; if mods[i].noteKA.isEmpty { mods[i].noteKA = Self.factoryNote }
        }

        tell(.analysis, 0.96)
        var shown = Set(mods.filter(\.reachable).map(\.address.label))
        rep.modules = mods.filter { $0.reachable || shown.insert($0.address.label).inserted }
        rep.adapter = await session.info
        Coverage.explain(&rep, line: units != nil, lineOK: units?.ok ?? true, scope: scope)
        rep.notes = Self.notes(rep, car: car, psaExpected: cand.contains { $0.source == "PSA-RE" })
        rep.reconnects = reconnects - startReconnects
        rep.seconds = Date().timeIntervalSince(start)
        rep.complete = true
        p.found = rep.reachable.count; p.dtcs = rep.dtcCount
        tell(.done, 1)
        return rep
    }

    static let pinNote = "ამ ავტომობილში ბლოკების ნაწილი დიაგნოსტიკურ კონექტორში მე-3 და მე-8 კონტაქტზეა. ჩვეულებრივი ELM327 მხოლოდ მე-6 და მე-14 კონტაქტს კითხულობს, ამიტომ მათთვის საჭიროა 3/8 → 6/14 გადამყვანი."

    static func notes(_ r: ScanReport, car: VehicleProfile, psaExpected: Bool) -> [String] {
        var n: [String] = []
        if psaExpected {
            let psa = r.modules.filter { $0.address.req < 0x7E0 || $0.address.req > 0x7EF }
            if !psa.isEmpty, psa.filter(\.reachable).count <= psa.count / 5 { n.append(pinNote) }
        }
        if r.partialSearch == true { n.append("ადაპტერი ნელია ან შეზღუდულია: ქსელის სრული გადარჩევა ვერ დასრულდა, ამიტომ ზოგი ბლოკი შეიძლება არ ჩანდეს.") }
        if r.adapter.score < 65 { n.append("ადაპტერი შეზღუდულია: ზოგ ბლოკთან დაკავშირება ვერ მოხერხდება. სრული დიაგნოსტიკისთვის უმჯობესია ELM327 v1.5 ან STN ჩიპი.") }
        if !r.obdResponds, !r.modules.contains(where: { $0.reachable && $0.address.line != nil }) { n.append("ძრავის ბლოკი სტანდარტულ OBD მოთხოვნას არ პასუხობს. შეამოწმე, ჩართულია თუ არა ანთება.") }
        if let v = r.voltage, v < 11.8 { n.append(String(format: "ბატარეის ძაბვა დაბალია (%.1f ვ). დაბალი ძაბვა ყალბ შეცდომებს იწვევს.", v)) }
        if r.modules.contains(where: { $0.dtcs.contains { $0.raw.states.contains(.permanent) } }) { n.append("მუდმივი შეცდომა წაშლით არ ქრება: ის თავად გაქრება, როცა ბლოკი დარწმუნდება, რომ ხარვეზი გამოსწორდა.") }
        return n
    }

    // MARK: წაშლა

    public enum ClearError: Error, LocalizedError, Equatable { case notConfirmed, engineRunning
        public var errorDescription: String? { self == .notConfirmed ? "წაშლას დადასტურება სჭირდება" : "ძრავა მუშაობს. გამორთე ძრავა, ანთება დატოვე ჩართული და სცადე ხელახლა." }
    }

    /// წაშლა და ხელახალი წაკითხვა. აბრუნებს განახლებულ ბლოკს.
    public func clear(_ m: ModuleReport, make: String, confirmed: Bool) async throws -> ModuleReport {
        guard confirmed else { throw ClearError.notConfirmed }
        if let r = try await attempt({ try await self.session.obd([0x01, 0x0C]) }), r.contains(where: { $0.payload.count >= 4 && (Int($0.payload[2]) << 8 | Int($0.payload[3])) / 4 > 300 }) { throw ClearError.engineRunning }
        var out = m
        var err: Error?
        if m.proto != .obd {
            let q: [[UInt8]] = m.address.line == .vpw ? [[0x14]] : m.proto == .kwp ? [[0x14, 0xFF, 0x00]] : m.proto == .gmlan ? [[0x04]] : [[0x14, 0xFF, 0xFF, 0xFF]]
            for x in q {
                do { _ = try await ask(x, m.address, ms: 1000); err = nil; break } catch ELMFault.negative(_, let c) where [0x22, 0x7E, 0x7F, 0x80].contains(c) {
                    if await startSession(m.address, m.proto == .kwp ? (m.address.line == nil ? 0xC0 : m.address.line == .tp20 ? 0x89 : 0x81) : 0x03) { do { _ = try await ask(x, m.address, ms: 1000); err = nil; break } catch { err = error } } else { err = ELMFault.negative(service: x[0], code: c) }
                } catch { err = error }
            }
        }
        // ძრავის/კოლოფის ბლოკი OBD-II სერვისითაც იშლება
        let emission = m.address.resp.map { (0x7E8...0x7EF).contains($0) || supported[$0] != nil } ?? false
        if emission || m.proto == .obd {
            do { _ = try await guarded { try await self.session.obd([0x04], timeout: 8) }; err = nil } catch { if m.proto == .obd || err != nil { err = error } }
        }
        if let e = err { throw e }
        try await pause(1)
        var raw: [RawDTC] = []
        if emission || m.proto == .obd, let r = m.address.resp { raw = try await obdDTCs()[r] ?? [] }
        if m.proto != .obd, let r = try await readDTC(m.address, m.proto) { for d in r.dtcs where !raw.contains(where: { $0.code == d.code }) { raw.append(d) } }
        await endSession(m.address, kwp: m.proto == .kwp)
        out.dtcs = try raw.map { d in FoundDTC(raw: d, info: try m.dtcs.first { $0.raw.raw == d.raw && $0.raw.code == d.code }?.info ?? catalog.dtc(d, make: make, psaECU: m.psaECU.map { [$0] } ?? [], address: m.address, zone: m.zone)) }
        // K-Line ძრავის ქარხნული სია ცალკე იკითხება: დარჩენილი კოდი ანგარიშიდან არ უნდა გაქრეს
        if m.proto == .obd, [.iso9141, .kwpSlow, .kwpFast].contains(proto) { try await lineEngine(&out, car: VehicleProfile(make: make)) }
        return out
    }

    // MARK: ცოცხალი მონაცემები

    /// სტანდარტული PID-ების სია, რომელსაც ავტომობილი ნამდვილად უჭერს მხარს
    public func saeCommands() async throws -> [LiveCommand] {
        if supported.isEmpty { try await discoverPIDs() }
        let sae = try catalog.sae()
        var out: [LiveCommand] = []
        for (id, pids) in supported.sorted(by: { $0.key < $1.key }) {
            let a = proto.isCAN ? ECUAddress.source(id) : ECUAddress(req: id, resp: id)
            for p in pids.sorted() where p % 0x20 != 0 && p != 0x01 && p != 0x02 {
                guard var c = sae[p], !out.contains(where: { $0.payload == c.payload }) else { continue }
                c.address = a; out.append(c)
            }
        }
        return out
    }

    /// ამოწმებს, რომელ გაფართოებულ ბრძანებას პასუხობს ბლოკი. ამოწმებს მხოლოდ 21/22 სერვისს (წაკითხვა).
    public func probe(_ cmds: [LiveCommand], limit: Int = .max, progress: (@Sendable (Double) -> Void)? = nil) async throws -> [LiveCommand] {
        var ok: [LiveCommand] = []
        var dead: [ECUAddress: Int] = [:]
        for (i, c) in cmds.enumerated() where ok.count < limit {
            try Task.checkCancellation()
            progress?(Double(i) / Double(max(cmds.count, 1)))
            if (dead[c.address] ?? 0) >= 3 { continue }
            do { let r = try await run(c, retries: 0); dead[c.address] = 0; if !c.decode(r).isEmpty { ok.append(c) } } catch ELMFault.negative { dead[c.address] = 0 } catch ELMFault.noData { dead[c.address, default: 0] += 1 } catch ELMFault.linkClosed { throw ELMFault.linkClosed } catch is CancellationError { throw CancellationError() } catch { continue }
        }
        progress?(1)
        return ok
    }

    /// დიდი სია ნაწილებად: პირველი `limit` მომუშავე ბრძანება და ის, რაც ჯერ არ შემოწმებულა
    public func probePage(_ cmds: [LiveCommand], limit: Int, progress: (@Sendable (Double) -> Void)? = nil) async throws -> (found: [LiveCommand], rest: [LiveCommand]) {
        let ok = try await probe(cmds, limit: limit, progress: progress)
        guard ok.count >= limit, let l = ok.last, let i = cmds.firstIndex(where: { $0.id == l.id }) else { return (ok, []) }
        return (ok, Array(cmds[(i + 1)...]))
    }

    func run(_ c: LiveCommand, retries: Int = 1) async throws -> [UInt8] {
        if !proto.isCAN {
            let m = try await guarded { try await self.session.obd(c.payload) }
            guard let x = m.first(where: { $0.source == c.address.resp && $0.payload.count > 1 && $0.payload[1] == c.payload.last }) ?? m.first else { throw ELMFault.noData }
            return x.payload
        }
        if c.source == .sae { return try await askOBD(c.payload, c.address, retries: retries) }
        do { return try await ask(c.payload, c.address, retries: retries) } catch ELMFault.negative(let s, let code) where [0x7E, 0x7F, 0x22, 0x80].contains(code) && c.session != nil {
            guard await startSession(c.address, c.session!) else { throw ELMFault.negative(service: s, code: code) }
            return try await ask(c.payload, c.address, retries: retries)
        }
    }

    static let pidLength: [UInt8: Int] = {
        var d: [UInt8: Int] = [:]
        for p: UInt8 in [0x04, 0x05, 0x06, 0x07, 0x0A, 0x0B, 0x0D, 0x0E, 0x0F, 0x11, 0x2C, 0x2D, 0x2E, 0x2F, 0x30, 0x33, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4A, 0x4B, 0x4C, 0x52, 0x5A, 0x5B, 0x5C] { d[p] = 1 }
        for p: UInt8 in [0x0C, 0x10, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B, 0x1F, 0x21, 0x22, 0x23, 0x31, 0x3C, 0x3D, 0x3E, 0x3F, 0x42, 0x43, 0x44, 0x4D, 0x4E, 0x59, 0x5D, 0x5E, 0x63] { d[p] = 2 }
        for p: UInt8 in [0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2A, 0x2B, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3A, 0x3B] { d[p] = 4 }
        return d
    }()

    /// 41 p1 d… p2 d… → თითო PID-ის პასუხი; nil, თუ ფორმატი არ ემთხვევა
    static func splitBatch(_ r: [UInt8], _ pids: [UInt8]) -> [UInt8: [UInt8]]? {
        var i = 1; var d: [UInt8: [UInt8]] = [:]
        while i < r.count {
            guard pids.contains(r[i]), d[r[i]] == nil, let n = pidLength[r[i]], i + 1 + n <= r.count else { return nil }
            d[r[i]] = [0x41, r[i]] + r[(i + 1)...(i + n)]
            i += 1 + n
        }
        return d.isEmpty ? nil : d
    }

    /// ერთი სრული წრე არჩეულ ბრძანებებზე. CAN-ზე PID-ები 6-6 ერთად იკითხება (რამდენჯერმე სწრაფი).
    public func poll(_ cmds: [LiveCommand]) async throws -> [Reading] {
        var got: [String: [UInt8]] = [:]
        var single: [LiveCommand] = []
        func inBatch(_ c: LiveCommand) -> Bool { c.source == .sae && Self.pidLength[c.payload[1]] != nil && !c.address.isFunctional && !broadcast.contains(c.address) }
        if proto.isCAN, batchOK {
            for (a, g) in Dictionary(grouping: cmds.filter { inBatch($0) }, by: \.address) {
                for i in stride(from: 0, to: g.count, by: 6) {
                    let part = Array(g[i..<min(i + 6, g.count)])
                    if part.count == 1 { single += part; continue }
                    let pids = part.map { $0.payload[1] }
                    do {
                        let r = try await ask([0x01] + pids, a); direct.insert(a)
                        guard let d = Self.splitBatch(r, pids), d.count == pids.count else { batchOK = false; single += part; continue }
                        for c in part { got[c.id] = d[c.payload[1]] }
                    } catch ELMFault.linkClosed { throw ELMFault.linkClosed } catch is CancellationError { throw CancellationError() } catch { batchOK = false; single += part }
                }
            }
            single += cmds.filter { !inBatch($0) }
        } else { single = cmds }
        for c in single {
            try Task.checkCancellation()
            do { got[c.id] = try await run(c) } catch ELMFault.linkClosed { throw ELMFault.linkClosed } catch is CancellationError { throw CancellationError() } catch { continue }
        }
        let now = Date()
        var out: [Reading] = []
        for c in cmds { guard let r = got[c.id] else { continue }; for (s, v) in c.decode(r) { out.append(Self.reading(c, s, v, now)) } }
        return out
    }

    public static func reading(_ c: LiveCommand, _ s: SignalDef, _ v: SignalValue, _ t: Date) -> Reading {
        var num: Double?, raw: Double?, unit = ""
        if case .label(_, let k) = v { raw = Double(k) }
        if case .number(let n) = v { raw = n; let d = SignalDef.display(n, unitKey: s.unitKey, unit: s.unit, decimals: s.decimals); num = d.0; unit = d.1 }
        return Reading(id: c.id + "." + s.key, titleKA: s.titleKA.isEmpty ? "დამატებითი პარამეტრი" : s.titleKA, titleEN: s.titleEN, groupKA: s.groupKA, text: s.format(v), number: num, unit: unit, metric: s.metric, time: t, raw: raw)
    }

    /// უწყვეტი ნაკადი; თვითონ აღადგენს კავშირს
    /// `cycle`: ერთი წრის უმცირესი დრო. სწრაფ ადაპტერზე წამში 7-ზე მეტი განახლება თვალს არაფერს აძლევს, ტელეფონს კი ტვირთავს
    public nonisolated func live(_ cmds: [LiveCommand], interval: Double = 0.05, cycle: Double = 0.15) -> AsyncThrowingStream<[Reading], Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(2)) { k in
            let t = Task {
                do {
                    while !Task.isCancelled {
                        let t0 = ContinuousClock.now
                        let r = try await self.poll(cmds)
                        k.yield(r)
                        let d = (ContinuousClock.now - t0).components
                        try await self.pause(r.isEmpty ? 0.5 : max(interval, cycle - Double(d.seconds) - Double(d.attoseconds) / 1e18))
                    }
                    k.finish()
                } catch is CancellationError { k.finish() } catch { k.finish(throwing: error) }
            }
            k.onTermination = { _ in t.cancel() }
        }
    }

    // MARK: მექანიკოსი

    /// ტერმინალი: მხოლოდ წამკითხველი სერვისები. ჩაწერა, კოდირება, აქტუატორები და გასაღებები დაბლოკილია.
    public static let readServices: Set<UInt8> = [0x01, 0x02, 0x03, 0x05, 0x06, 0x07, 0x09, 0x0A, 0x12, 0x17, 0x18, 0x19, 0x1A, 0x21, 0x22, 0x3E, 0xA9, 0xAA]
    static let safeAT = ["ATI", "AT@1", "ATRV", "ATDP", "ATDPN", "ATDESC", "STI", "STDI", "ATKW", "ATCS", "ATIGN", "ATPPS"]

    public static func terminalAllowed(_ s: String) -> Bool {
        let c = s.uppercased().filter { $0 != " " }
        if safeAT.contains(c) { return true }
        guard c.count % 2 == 0, c.count >= 2, c.count <= 14, let b = ResponseParser.bytes(Substring(c)), let f = b.first else { return false }
        return readServices.contains(f)
    }
    public func terminal(_ s: String, to a: ECUAddress? = nil) async throws -> String {
        guard Self.terminalAllowed(s) else { throw ELMFault.adapterError("ბრძანება დაბლოკილია") }
        let c = s.uppercased().filter { $0 != " " }
        if Self.safeAT.contains(c) { return try await guarded { try await self.session.raw(c) } }
        let b = ResponseParser.bytes(Substring(c))!
        if let a { return ELMSession.hex(try await ask(b, a)) }
        return try await guarded { try await self.session.obd(b) }.map { String(format: "%X: ", Int($0.source)) + ELMSession.hex($0.payload) }.joined(separator: "\n")
    }
}

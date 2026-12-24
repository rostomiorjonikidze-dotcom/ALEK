import Foundation

public struct DTCInfo: Sendable, Equatable, Codable {
    public var titleKA: String
    public var titleEN: String
    public var severity: Int            // 1 ინფორმაცია, 2 გაფრთხილება, 3 მნიშვნელოვანი
    public var limp = false
    public var components: [String] = []
    public var causes: [Cause] = []
    public var symptoms: [String] = []
    public var related: [String] = []
    public var difficulty = 0
    public var typeKA: String?          // ხარვეზის ტიპი (FTB ან მწარმოებლის)
    public var source: String
    /// სტანდარტული (SAE) აღწერა, თუ სათაური მწარმოებლისაა
    public var standardEN: String?, standardKA: String?
    /// კოდს ორი მნიშვნელობა აქვს და მარკა ან წელი არჩევანს არ გვაძლევს
    public var unsure: Bool?
    /// მთავარი ტექსტი: P0, P2, U0… კოდის მნიშვნელობას სტანდარტი განსაზღვრავს; ქარხნული სათაური („ნარევის მართვა“) დამატებითია
    public var mainKA: String { standardKA ?? titleKA }
    public var factoryKA: String? { standardKA == nil || standardKA == titleKA ? nil : titleKA }
    public struct Cause: Sendable, Equatable, Codable { public let ka: String; public let action: String; public let likelihood: Int }
}

public struct EngineConfig: Sendable, Equatable, Codable, Identifiable {
    public var id: String { [code, name, version, kw.map { String($0) } ?? "", ecm].joined(separator: "|") }
    public let version: String, y0: Int?, y1: Int?, code: String, name: String, fuel: String, kw: Double?, ecm: String
}

public struct ECUCandidate: Sendable, Equatable, Identifiable {
    public enum Proto: String, Sendable, Codable { case obd, uds, kwp, gmlan }
    public var id: String { address.label + "/" + (address.resp.map { String($0, radix: 16) } ?? "") }
    public var address: ECUAddress
    public var titleKA: String
    public var zone: String
    public var protos: [Proto]
    public var source: String
    public var psaIDs: [Int] = []
    /// იმავე კვანძის ბლოკები სხვა მოდელებიდან: მხოლოდ ნაწილის ნომრით ამოსაცნობად. შეცდომის ტექსტი მათგან არ აიღება, სანამ ნომერი არ დაემთხვა
    public var psaGuess: [Int] = []
    /// მონათესავე მოდელის ან კომპლექტაციაზე დამოკიდებული ბლოკი: მოწმდება, მაგრამ თუ არ პასუხობს, სიაში არ ჩანს
    public var quiet = false
}

/// ოფლაინ მონაცემთა ბაზა. ყველა მეთოდი უსაფრთხოა ფონური ნაკადიდან.
public final class Catalog: @unchecked Sendable {
    public let core: SQLiteDB, signals: SQLiteDB, vehicles: SQLiteDB
    /// დამატებითი წყაროები (Esco, CanZE, WiCAN და სხვ.). ყოველი ლიცენზია ცალკე ფაილია; ფაილის გარეშე აპი ჩვეულებრივ მუშაობს.
    struct Extra: Sendable { let tag: String; let base: Int; let db: SQLiteDB }
    let extras: [Extra]
    private var extraCache: [String: [ExtraVehicle]] = [:]
    private let lock = NSLock()
    private var maps: [String: [String: String]] = [:]

    public init(directory: URL) throws {
        core = try SQLiteDB(path: directory.appendingPathComponent("AlekCore.sqlite").path)
        signals = try SQLiteDB(path: directory.appendingPathComponent("AlekSignals.sqlite").path)
        vehicles = try SQLiteDB(path: directory.appendingPathComponent("AlekVehicles.sqlite").path)
        extras = [("e", 10_000_000, "AlekOpen.sqlite"), ("g", 20_000_000, "AlekGPL.sqlite")].compactMap { t, b, f in
            let p = directory.appendingPathComponent(f).path
            guard FileManager.default.fileExists(atPath: p), let db = try? SQLiteDB(path: p) else { return nil }
            return Extra(tag: t, base: b, db: db)
        }
    }

    // MARK: ავტომობილები

    public static let priorityMakes = ["Alfa Romeo", "smart", "Peugeot", "Citroën", "DS", "Opel"]

    public func makes() throws -> [String] {
        var s = Set(try vehicles.query("select name from make") { $0.text(0) })
        s.formUnion(try signals.query("select distinct make from vehicle where make<>'*'") { $0.text(0) })
        s.formUnion(try core.query("select distinct make from make_ecu union select distinct brand from psa_car") { $0.text(0) })
        for x in extras { s.formUnion(try x.db.query("select distinct make from link") { $0.text(0) }) }
        return s.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public struct Model: Sendable, Equatable, Identifiable, Hashable { public var id: String { name }; public let name: String; public let y0: Int?; public let y1: Int?
        public init(name: String, y0: Int?, y1: Int?) { self.name = name; self.y0 = y0; self.y1 = y1 }

        /// ღია წყაროს წლები მიახლოებითია (მაგ. Alfa Romeo 4C: 2010–2013), ამიტომ დანარჩენი წლებიც ასარჩევია და მხოლოდ მეორე რიგში დგას
        public func years(now: Int) -> (known: [Int], other: [Int]) {
            let all = Array((1980...(now + 1)).reversed())
            guard let a = y0 else { return (all.filter { $0 >= 1990 }, all.filter { $0 < 1990 }) }
            let b = y1 ?? now + 1, known = all.filter { $0 >= a && $0 <= b }
            return known.isEmpty ? (all, []) : (known, all.filter { !known.contains($0) })
        }
    }

    public static func norm(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// წყაროში „-all models“: ძრავები, რომლებიც მარკის ბევრ მოდელზეა
    public static let common = "სხვა მოდელი"

    public func models(make: String) throws -> [Model] {
        var by: [String: Model] = [:]
        func put(_ n: String, _ a: Int?, _ b: Int?) {
            let k = Self.norm(n)
            guard !k.isEmpty else { return }
            if let o = by[k] {
                by[k] = Model(name: o.name, y0: [o.y0, a].compactMap { $0 }.min(), y1: [o.y1, b].compactMap { $0 }.max())
            } else { by[k] = Model(name: n, y0: a, y1: b) }
        }
        for (n, a, b) in try vehicles.query("select m.name,m.y0,m.y1 from model m join make k on k.id=m.make where k.name=?", [.text(make)], { r in (r.str(0), r.int(1), r.int(2)) }) { put(n.hasPrefix("-all") ? Self.common : n, a, b) }
        for (n, a, b) in try signals.query("select model,y0,y1 from vehicle where make=?", [.text(make)], { r in (r.str(0), r.int(1), r.int(2)) }) { put(make == "smart" && Int(n) != nil ? "#" + n : n, a, b) }
        for (n, a, b) in try core.query("select name,min(y0),max(coalesce(y1,2026)) from psa_car where brand=? group by name", [.text(make)], { r in (r.str(0), r.int(1), r.int(2)) }) { put(n, a, b) }
        for x in extras {   // მხოლოდ მოდელები, რომლებსაც ზუსტი მონაცემი აქვს
            for (n, l, a, b) in try x.db.query("select v.model,l.model,l.y0,l.y1 from link l join vehicle v on v.id=l.vehicle where l.make=? and v.make=l.make and l.exact=1", [.text(make)], { r in (r.str(0), r.str(1), r.int(2) ?? 0, r.int(3) ?? 9999) }) where Self.norm(n) == l && by[l] == nil {
                put(n, a == 0 ? nil : a, b == 9999 ? nil : b)
            }
        }
        return by.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func engines(make: String, model: String, year: Int?) throws -> [EngineConfig] {
        let k = Self.norm(model)
        let ids = try vehicles.query("select m.id,m.name from model m join make k on k.id=m.make where k.name=?", [.text(make)]) { r in Self.norm(r.str(1)) == k || (model == Self.common && r.str(1).hasPrefix("-all")) ? r.int(0) : nil }
        var out: [EngineConfig] = []
        for i in ids {
            out += try vehicles.query("select ver,y0,y1,code,name,fuel,kw,ecm from config where model=?", [.int(i)]) { r in
                EngineConfig(version: r.str(0), y0: r.int(1), y1: r.int(2), code: r.str(3), name: r.str(4), fuel: r.str(5), kw: r.double(6), ecm: r.str(7))
            }
        }
        if let y = year {
            let f = out.filter { ($0.y0 ?? 0) <= y && y <= ($0.y1 ?? 9999) }
            if !f.isEmpty { out = f }
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0.id).inserted }
    }

    // MARK: სიგნალები (OBDb)

    public struct SignalVehicle: Sendable, Equatable, Identifiable { public let id: Int; public let make: String; public let model: String; public let commands: Int; public let signals: Int; public let tests: Int; public let y0: Int?; public let y1: Int?; public let repo: String }

    public func signalVehicles(make: String? = nil) throws -> [SignalVehicle] {
        let m: (SQLiteDB.Row) -> SignalVehicle? = { r in SignalVehicle(id: r.int(0) ?? 0, make: r.str(1), model: r.str(2), commands: r.int(3) ?? 0, signals: r.int(4) ?? 0, tests: r.int(5) ?? 0, y0: r.int(6), y1: r.int(7), repo: r.str(8)) }
        let c = "select id,make,model,ncmd,nsig,ntest,y0,y1,repo from vehicle"
        return try make.map { try signals.query(c + " where make=? order by id", [.text($0)], m) } ?? signals.query(c + " order by id", [], m)
    }

    /// ერთი პლატფორმის მოდელები: თუ მოდელს საკუთარი სიგნალები არ აქვს, მოწმდება მონათესავეც
    static let siblings: [String: [String]] = [
        "Opel": ["Vauxhall", "Peugeot", "Citroën", "DS"], "Vauxhall": ["Opel", "Peugeot"], "Citroën": ["Peugeot", "DS", "Opel"], "DS": ["Peugeot", "Citroën", "Opel"], "Peugeot": ["Citroën", "DS", "Opel"],
        "Alfa Romeo": ["Fiat", "Jeep", "Lancia"], "Lancia": ["Fiat", "Alfa Romeo"], "Fiat": ["Alfa Romeo", "Jeep"], "smart": ["Renault", "Mercedes-Benz"], "Cupra": ["SEAT", "Volkswagen"], "SEAT": ["Volkswagen", "Cupra"], "Škoda": ["Volkswagen"], "Dacia": ["Renault"]
    ]

    /// ზუსტი მოდელი და, თუ მას მონაცემი არ აქვს, უახლოესი მონათესავე
    public func signalSources(make: String, model: String) throws -> (exact: SignalVehicle?, related: [SignalVehicle]) {
        let own = try signalVehicles(make: make)
        let k = Self.norm(model.replacingOccurrences(of: "#", with: ""))
        var exact = own.first { Self.norm($0.model) == k && $0.commands > 0 }
        if exact == nil {   // „308 SW“ → „308“, „C-Class Coupe“ → „C Class“
            exact = own.filter { $0.commands > 0 && Self.norm($0.model).count >= 2 && k.hasPrefix(Self.norm($0.model)) && !(Self.norm($0.model).last!.isNumber && k.dropFirst(Self.norm($0.model).count).first?.isNumber == true) }.max { $0.model.count < $1.model.count }
        }
        if exact != nil { return (exact, []) }
        if make.lowercased() == "smart", model.hasPrefix("#") { return (nil, []) }      // #1, #3, #5 Geely-ის პლატფორმაა: ForTwo-ს სიგნალები მას არ ერგება
        var rel = own.filter { $0.commands > 0 }.sorted { $0.commands > $1.commands }
        if rel.isEmpty { for s in Self.siblings[make] ?? [] { rel += try signalVehicles(make: s).filter { $0.commands > 0 }.sorted { $0.commands > $1.commands }.prefix(1) } }
        return (nil, Array(rel.prefix(2)))
    }

    private func json(_ db: SQLiteDB, _ table: String, _ id: Int?) -> [String: String]? {
        guard let id else { return nil }
        let k = table + String(id) + (extras.first { $0.db === db }?.tag ?? "")
        lock.lock(); let c = maps[k]; lock.unlock()
        if let c { return c }
        guard let s = try? db.query("select v from \(table) where id=?", [.int(id)], { $0.text(0) }).first, let d = s.data(using: .utf8), let m = try? JSONDecoder().decode([String: String].self, from: d) else { return nil }
        lock.lock(); if maps.count > 600 { maps.removeAll() }; maps[k] = m; lock.unlock()
        return m
    }

    public static func address(hdr: String, rax: String?, eax: String?, pri: String?, tst: String?) -> ECUAddress? {
        guard let h = UInt32(hdr, radix: 16) else { return nil }
        let ext = eax.flatMap { UInt8($0, radix: 16) }
        if hdr.count <= 3 {
            let rx = rax.flatMap { UInt32($0, radix: 16) } ?? (h == 0x7DF ? nil : h + 8)
            return ECUAddress(req: h, resp: rx, is29: false, ext: ext, respExt: ext == nil ? nil : (h == 0x6F1 ? 0xF1 : ext))
        }
        let p = pri.flatMap { UInt32($0, radix: 16) } ?? 0x18
        let t = tst.flatMap { UInt32($0, radix: 16) } ?? 0xF1
        var rx: UInt32?
        if let r = rax, let v = UInt32(r, radix: 16) { rx = r.count <= 2 ? (p << 24 | 0xDA0000 | t << 8 | v) : r.count == 6 ? (p << 24 | v) : v } else if h >> 8 == 0xDA { rx = p << 24 | 0xDA0000 | t << 8 | (h & 0xFF) }
        return ECUAddress(req: p << 24 | h << 8 | t, resp: rx, is29: true, ext: ext, respExt: ext)
    }

    static func yearOK(_ y: Int?, _ f0: Int?, _ f1: Int?, _ list: String?) -> Bool {
        guard let y else { return true }
        if let l = list, l.split(separator: ",").contains(where: { Int($0) == y }) { return true }
        if f0 == nil && f1 == nil { return list == nil }
        if let a = f0, let b = f1, a > b { return y >= a || y <= b }
        return (f0 ?? 0) <= y && y <= (f1 ?? 9999)
    }

    /// ავტომობილის ყველა ბრძანება; year == nil — ფილტრის გარეშე
    public func commands(vehicle: Int, year: Int?, liveOnly: Bool = false) throws -> [LiveCommand] {
        struct C { let id: Int; let a: ECUAddress; let p: [UInt8]; let din: UInt8?; let dout: UInt8? }
        let cs: [C] = try signals.query("select id,hdr,rax,eax,svc,pid,pri,tst,din,dout,f0,f1,fy,freq from cmd where vehicle=? order by id", [.int(vehicle)]) { r in
            guard Self.yearOK(year, r.int(10), r.int(11), r.text(12)), let a = Self.address(hdr: r.str(1), rax: r.text(2), eax: r.text(3), pri: r.text(6), tst: r.text(7)),
                  let p = ResponseParser.bytes(Substring(r.str(4) + r.str(5))) else { return nil }
            if liveOnly, (r.double(13) ?? 1) > 600 { return nil }
            return C(id: r.int(0)!, a: a, p: p, din: r.text(8).flatMap { UInt8($0, radix: 16) }, dout: r.text(9).flatMap { UInt8($0, radix: 16) })
        }
        guard !cs.isEmpty else { return [] }
        var sg: [Int: [SignalDef]] = [:]
        let rows = try signals.query("""
            select s.cmd,s.id,s.key,t.ka,t.en,p.ka,s.bix,s.len,s.mul,s.div,s.ad,s.mn,s.mx,s.nmin,s.nmax,s.sign,s.blsb,u.key,u.ka,u.dec,s.map,m.key
            from cmd c join sig s on s.cmd=c.id left join txt t on t.id=s.name left join path p on p.id=s.path left join unit u on u.id=s.unit left join metric m on m.id=s.metric where c.vehicle=? order by s.id
            """, [.int(vehicle)]) { r -> (Int, SignalDef, Int?)? in
            var d = SignalDef(id: r.int(1)!, key: r.str(2), titleKA: r.str(3), titleEN: r.str(4), bit: r.int(6) ?? 0, length: r.int(7) ?? 0)
            d.groupKA = r.str(5)
            d.mul = r.double(8) ?? 1; d.div = r.double(9) ?? 1; d.add = r.double(10) ?? 0
            d.min = r.double(11); d.max = r.double(12); d.nullMin = r.double(13); d.nullMax = r.double(14)
            d.signed = r.int(15) == 1; d.littleEndian = r.int(16) == 1
            d.unitKey = r.str(17); d.unit = ["offon", "onoff", "noyes", "yesno"].contains(d.unitKey) ? "" : r.str(18); d.decimals = r.int(19) ?? 0
            d.metric = r.text(21)
            return (r.int(0)!, d, r.int(20))
        }
        for (c, d0, m) in rows { var d = d0; d.labels = json(signals, "map", m); if d.labels != nil { d.unitKey = ""; d.unit = "" }; sg[c, default: []].append(d) }
        return cs.compactMap { c in
            guard let s = sg[c.id], !s.isEmpty else { return nil }
            return LiveCommand(id: "o\(c.id)", source: vehicle == 0 ? .sae : .obdb, address: c.a, payload: c.p, signals: s, session: c.din, sessionEnd: c.dout)
        }
    }

    // MARK: დამატებითი წყაროები

    public struct ExtraVehicle: Sendable, Equatable { public let tag: String; public let id: Int; public let make: String; public let model: String; public let source: String; public let commands: Int; public let signals: Int; public let exact: Bool
        public var title: String { make + " " + model }
    }
    public static let sourceNames = ["esco": "Esco", "ovms": "OVMS3", "edbms": "ED_BMSdiag", "evdash": "evDash", "canze": "CanZE", "iternio": "ev-obd-pids", "wican": "WiCAN", "ddt4all": "ddt4all"]
    private static let sourceRank = ["esco": 0, "ovms": 1, "edbms": 2, "canze": 3, "iternio": 4, "wican": 5, "ddt4all": 6, "evdash": 2]

    /// ზუსტი მოდელი ჯერ, შემდეგ იმავე პლატფორმის მონათესავე. წელი უცნობია — თაობაზე დამოკიდებული ბმა ზუსტად არ ითვლება.
    public func extraVehicles(make: String, model: String, year: Int?, anyYear: Bool = false) throws -> [ExtraVehicle] {
        guard !make.isEmpty, !extras.isEmpty else { return [] }
        let k = Self.norm(model), key = "\(make)|\(k)|\(anyYear ? -1 : year ?? 0)"
        lock.lock(); let c = extraCache[key]; lock.unlock()
        if let c { return c }
        var out: [ExtraVehicle] = []
        for x in extras {
            var by: [Int: Bool] = [:]
            for (l, a, b, e, v) in try x.db.query("select model,y0,y1,exact,vehicle from link where make=?", [.text(make)], { r in (r.str(0), r.int(1) ?? 0, r.int(2) ?? 9999, r.int(3) == 1, r.int(4) ?? 0) }) {
                let longer = e && l.count >= 2 && k.hasPrefix(l) && !(l.last!.isNumber && k.dropFirst(l.count).first?.isNumber == true)    // „Zoe R135“ → „Zoe“
                guard l == "*" || l == k || longer else { continue }
                if let y = year, y < a || y > b { continue }
                by[v] = by[v] == true || (e && (anyYear || year != nil || (a == 0 && b >= 9999)))
            }
            for (v, e) in by { out += try x.db.query("select make,model,src,ncmd,nsig from vehicle where id=?", [.int(v)]) { r in ExtraVehicle(tag: x.tag, id: v, make: r.str(0), model: r.str(1), source: r.str(2), commands: r.int(3) ?? 0, signals: r.int(4) ?? 0, exact: e) } }
        }
        out.sort { ($0.exact ? 0 : 1, Self.sourceRank[$0.source] ?? 9, $0.id) < ($1.exact ? 0 : 1, Self.sourceRank[$1.source] ?? 9, $1.id) }
        lock.lock(); if extraCache.count > 40 { extraCache.removeAll() }; extraCache[key] = out; lock.unlock()
        return out
    }

    /// ბაზის მოცულობა მოდელზე: ერთი და იგივე მოთხოვნა რამდენიმე წყაროში ერთხელ ითვლება
    public func coverage(make: String, model: String) throws -> (signals: Int, related: String?) {
        let s = try signalSources(make: make, model: model), x = try extraVehicles(make: make, model: model, year: nil, anyYear: true).filter { $0.commands > 0 }
        var all = try s.exact.map { try commands(vehicle: $0.id, year: nil) } ?? []
        for v in x where v.exact { all += try extraCommands(v) }
        let n = LiveCommand.union(all).reduce(0) { $0 + $1.signals.count }
        return (n, n > 0 ? nil : x.first?.title ?? s.related.first.map { $0.make + " " + $0.model })
    }

    public func allExtraVehicles() throws -> [ExtraVehicle] {
        try extras.flatMap { x in try x.db.query("select id,make,model,src,ncmd,nsig from vehicle order by id") { r in ExtraVehicle(tag: x.tag, id: r.int(0) ?? 0, make: r.str(1), model: r.str(2), source: r.str(3), commands: r.int(4) ?? 0, signals: r.int(5) ?? 0, exact: true) } }
    }
    public func extraMeta(_ key: String) -> [String] { extras.flatMap { (try? $0.db.query("select v from meta where k=?", [.text(key)]) { $0.text(0) }) ?? [] } }
    public func extraIntegrity() throws -> Bool { try extras.allSatisfy { try $0.db.integrity() } }

    public func extraCommands(_ v: ExtraVehicle) throws -> [LiveCommand] {
        guard let x = extras.first(where: { $0.tag == v.tag }) else { return [] }
        var sg: [Int: [SignalDef]] = [:]
        for (c, d0, m) in try x.db.query("""
            select s.cmd,s.id,s.key,t.ka,t.en,p.ka,s.bix,s.len,s.mul,s.ad,s.mn,s.mx,s.sign,s.blsb,u.key,u.ka,u.dec,s.map
            from cmd c join sig s on s.cmd=c.id left join txt t on t.id=s.name left join path p on p.id=s.path left join unit u on u.id=s.unit where c.vehicle=? order by s.id
            """, [.int(v.id)], { r -> (Int, SignalDef, Int?)? in
            var d = SignalDef(id: x.base + r.int(1)!, key: r.str(2), titleKA: r.str(3), titleEN: r.str(4), bit: r.int(6) ?? 0, length: r.int(7) ?? 0)
            d.groupKA = v.exact ? r.str(5) : "მონათესავე მოდელი: " + v.title
            d.mul = r.double(8) ?? 1; d.add = r.double(9) ?? 0
            d.min = r.double(10); d.max = r.double(11); d.clamp = false
            d.signed = r.int(12) == 1; d.littleEndian = r.int(13) == 1
            d.unitKey = r.str(14); d.unit = ["offon", "onoff", "noyes", "yesno"].contains(d.unitKey) ? "" : r.str(15); d.decimals = r.int(16) ?? 0
            return (r.int(0)!, d, r.int(17))
        }) {
            var d = d0
            // წყაროს შიდა აღნიშვნა („S1 T“) თარგმანი არ არის
            if !d.titleKA.isEmpty, !d.titleKA.unicodeScalars.contains(where: { (0x10D0...0x10FF).contains($0.value) }) { d.titleKA = "პარამეტრი " + d.titleKA }
            d.labels = json(x.db, "map", m); if d.labels != nil { d.unitKey = ""; d.unit = "" }
            sg[c, default: []].append(d)
        }
        return try x.db.query("select id,hdr,rax,eax,svc,pid,pri,tst,din from cmd where vehicle=? order by id", [.int(v.id)]) { r in
            guard let i = r.int(0), let s = sg[i], let a = Self.address(hdr: r.str(1), rax: r.text(2), eax: r.text(3), pri: r.text(6), tst: r.text(7)), let p = ResponseParser.bytes(Substring(r.str(4) + r.str(5))) else { return nil }
            let din = r.text(8).flatMap { UInt8($0, radix: 16) } ?? (p[0] == 0x22 ? 0x03 : 0xC0)      // სესია იხსნება მხოლოდ მაშინ, თუ ბლოკი მის გარეშე უარს ამბობს
            return LiveCommand(id: "\(x.tag)\(i)", source: .extra, address: a, payload: p, signals: s, session: din, sessionEnd: p[0] == 0x22 ? nil : 0x81)
        }
    }

    private func extraCandidates(make: String, model: String, year: Int?, is29: Bool) throws -> [ECUCandidate] {
        try extraVehicles(make: make, model: model, year: year).flatMap { v -> [ECUCandidate] in
            guard let x = extras.first(where: { $0.tag == v.tag }) else { return [] }
            return try x.db.query("select req,resp,ka,zone,y0,opt from module where vehicle=?", [.int(v.id)]) { r in
                guard let q = r.int(0), let p = r.int(1) else { return nil }
                let a = ECUAddress(req: UInt32(q), resp: UInt32(p), is29: q > 0x7FF)
                let broad = v.source == "ddt4all"
                // მარკის საერთო სიის 29-ბიტიანი მისამართები მხოლოდ ახალ ქსელს აქვს
                if broad, a.is29, !is29, (year ?? 0) < (r.int(4) ?? 2018) { return nil }
                return ECUCandidate(address: a, titleKA: r.str(2), zone: r.str(3), protos: [.uds, .kwp], source: Self.sourceNames[v.source] ?? v.source, quiet: broad || !v.exact || r.int(5) == 1)
            }
        }
    }

    /// ბლოკისა და მოდელის ზუსტი აღწერა. `type` — ხარვეზის ტიპი იმავე წყაროდან.
    private func extraDTC(_ d: RawDTC, vehicles: [ExtraVehicle], address a: ECUAddress) throws -> (ka: String, en: String, source: String)? {
        let raw = String(d.raw.prefix(4))
        for v in vehicles {
            guard let x = extras.first(where: { $0.tag == v.tag }), let r = try x.db.query("select t.ka,t.en from dtc d join txt t on t.id=d.name where d.vehicle=? and d.req=? and d.raw=?", [.int(v.id), .int(Int(a.req)), .text(raw)], { r in (r.str(0), r.str(1)) }).first, !(r.0.isEmpty && r.1.isEmpty) else { continue }
            return (r.0, r.1, Self.sourceNames[v.source] ?? v.source)
        }
        return nil
    }

    /// arduino-psa-diag: ჯერ ბლოკის მოდელით, შემდეგ მისამართით — მხოლოდ თუ ყველა ვარიანტი ერთსა და იმავეს ამბობს
    private func psaExtraDTC(_ d: RawDTC, psaECU: [Int], address: ECUAddress?) throws -> (ka: String, en: String, source: String)? {
        let codes: [SQLiteDB.Value] = [.text(d.code), .text("x" + d.raw.prefix(4))]
        for x in extras {
            for e in psaECU {
                guard let m = try core.query("select model from psa_ecu where id=?", [.int(e)], { $0.text(0) }).first else { continue }
                if let r = try x.db.query("select t.ka,t.en from psa p join txt t on t.id=p.name where p.model=? and p.code in (?,?)", [.text(m)] + codes, { r in (r.str(0), r.str(1)) }).first { return (r.0, r.1, "arduino-psa-diag") }
            }
            guard let a = address, !a.is29 else { continue }
            let all = try x.db.query("select distinct t.ka,t.en from psa p join txt t on t.id=p.name where p.req=? and p.code in (?,?) limit 2", [.int(Int(a.req))] + codes) { r in (r.str(0), r.str(1)) }
            if all.count == 1 { return (all[0].0, all[0].1, "arduino-psa-diag") }
        }
        return nil
    }

    private var saeCache: [UInt8: LiveCommand]?
    /// SAE J1979 PID-ები (01 სერვისი)
    public func sae() throws -> [UInt8: LiveCommand] {
        lock.lock(); let c = saeCache; lock.unlock()
        if let c { return c }
        var d: [UInt8: LiveCommand] = [:]
        for x in try commands(vehicle: 0, year: nil) where x.payload.count == 2 && x.payload[0] == 1 { d[x.payload[1]] = x }
        lock.lock(); saeCache = d; lock.unlock()
        return d
    }

    // MARK: ბლოკები

    public struct PSACar: Sendable, Equatable { public let id: Int; public let code: String; public let name: String; public let y0: Int?; public let y1: Int?; public let arch: String }

    public func allPSACars() throws -> [(car: PSACar, brand: String)] {
        try core.query("select id,code,brand,name,y0,y1,arch from psa_car order by id") { r in (PSACar(id: r.int(0)!, code: r.str(1), name: r.str(3), y0: r.int(4), y1: r.int(5), arch: r.str(6)), r.str(2)) }
    }

    public func psaCars(make: String, model: String, year: Int?) throws -> [PSACar] {
        let k = Self.norm(model), g = Self.generation(model)
        let all = try core.query("select id,code,name,y0,y1,arch from psa_car where brand=?", [.text(make)]) { r in PSACar(id: r.int(0)!, code: r.str(1), name: r.str(2), y0: r.int(3), y1: r.int(4), arch: r.str(5)) }
        // „3008“ არჩეულია, წყაროში კი „3008“, „3008 II“ და „3008 III“ ცალკეა: თაობას წელი ირჩევს
        var c = all.filter { Self.norm($0.name) == k || Self.generation($0.name) == g }
        if c.isEmpty { c = all.filter { let n = Self.norm($0.name); return n.count >= 2 && (k.hasPrefix(n) || n.hasPrefix(k)) } }
        guard let y = year else { return c }
        func far(_ x: PSACar) -> Int { max((x.y0 ?? 0) - y, y - (x.y1 ?? 9999), 0) }
        let m = c.map(far).min() ?? 0
        // 2017 წლამდე Opel, ასევე Fiat და Toyota მხოლოდ ზოგ მოდელს იზიარებს: სხვა წლის მანქანას PSA-ს მისამართებს არ ვეკითხებით
        if m > 1, !["Peugeot", "Citroën", "DS"].contains(make) { return [] }
        return c.filter { far($0) == m }
    }

    /// მოდელის სახელი თაობის, რესტაილინგისა და ბაზრის გარეშე: „3008 II“ → 3008, „C4 ph2“ → c4, „308S (China)“ → 308s
    static func generation(_ s: String) -> String {
        let t = s.replacingOccurrences(of: "\\([^)]*\\)", with: " ", options: .regularExpression).split(separator: " ").map(String.init)
        let r = t.enumerated().filter { i, w in i == 0 || w.range(of: "^(I{1,3}|IV|V|VI|ph[0-9])$", options: .regularExpression) == nil }.map(\.element)
        return norm(r.joined())
    }

    public func psaCandidates(cars: [PSACar]) throws -> [ECUCandidate] {
        struct Key: Hashable { let req: Int; let resp: Int }
        var by: [Key: ECUCandidate] = [:]
        var order: [Key] = []
        for car in cars {
            let rows = try core.query("""
                select a.req,a.resp,a.proto,e.id,e.ka,e.zone from psa_node n join psa_ecu e on e.node=n.node join psa_addr a on a.ecu=e.id
                where n.car=? and a.req is not null and a.resp is not null
                and (exists(select 1 from psa_ecu_car x where x.ecu=e.id and x.code=?)
                  or not exists(select 1 from psa_ecu_car x where x.ecu=e.id) and exists(select 1 from psa_arch p where p.arch=? and p.anc=e.arch))
                """, [.int(car.id), .text(car.code), .text(car.arch)]) { r in (r.int(0)!, r.int(1)!, r.str(2), r.int(3)!, r.str(4), r.str(5)) }
            for (q, p, pr, id, ka, z) in rows {
                let k = Key(req: q, resp: p)
                let proto: ECUCandidate.Proto = pr == "UDS" ? .uds : .kwp
                if by[k] == nil {
                    by[k] = ECUCandidate(address: ECUAddress(req: UInt32(q), resp: UInt32(p)), titleKA: ka, zone: z, protos: [proto], source: "PSA-RE", psaIDs: [id]); order.append(k)
                } else {
                    if !by[k]!.protos.contains(proto) { by[k]!.protos.append(proto) }
                    if !by[k]!.psaIDs.contains(id) { by[k]!.psaIDs.append(id) }
                }
            }
        }
        // ბლოკის აღწერა ამ მოდელისთვის არ არის, მაგრამ მისი კვანძის სტანდარტული მისამართი ცნობილია
        for car in cars {
            for (q, p, ka, z, node) in try core.query("select d.req,d.resp,d.ka,d.zone,d.node from psa_node n join psa_diag d on d.node=n.node and d.arch=? where n.car=?", [.text(car.arch), .int(car.id)], { r in (r.int(0)!, r.int(1)!, r.str(2), r.str(3), r.str(4)) }) {
                let k = Key(req: q, resp: p)
                let same = try core.query("select e.id from psa_ecu e join psa_addr a on a.ecu=e.id where e.node=? and a.req=? and a.resp=? group by e.id", [.text(node), .int(q), .int(p)]) { $0.int(0)! }
                if let known = by[k] { by[k]!.psaGuess += same.filter { !known.psaIDs.contains($0) && !known.psaGuess.contains($0) }; continue }
                var c = ECUCandidate(address: ECUAddress(req: UInt32(q), resp: UInt32(p)), titleKA: ka, zone: z, protos: car.arch.hasPrefix("AEE2004") ? [.kwp, .uds] : [.uds, .kwp], source: "PSA-RE")
                c.psaGuess = same
                c.quiet = true
                by[k] = c; order.append(k)
            }
        }
        return order.map { by[$0]! }
    }

    public struct PSAIdent: Sendable, Equatable { public let id: Int; public let node: String; public let model: String; public let titleKA: String; public let zone: String; public let ident: [UInt8]; public let pos: Range<Int> }

    public func psaIdents(_ ids: [Int]) throws -> [PSAIdent] {
        try ids.flatMap { i in
            try core.query("select id,node,model,ka,zone,ident,pos0,pos1 from psa_ecu where id=?", [.int(i)]) { r -> PSAIdent? in
                guard let n = r.int(5), let a = r.int(6), let b = r.int(7), a >= 1, b >= a else { return nil }
                let q: [UInt8] = n > 0xFFFF ? [UInt8(n >> 16 & 255), UInt8(n >> 8 & 255), UInt8(n & 255)] : [UInt8(n >> 8 & 255), UInt8(n & 255)]
                return PSAIdent(id: r.int(0)!, node: r.str(1), model: r.str(2), titleKA: r.str(3), zone: r.str(4), ident: q, pos: (a - 1)..<b)
            }
        }
    }
    /// ნომრით ვადგენთ ბლოკის ზუსტ ვარიანტს
    public func psaECU(part: String, among ids: [Int]) throws -> Int? {
        let hit = try core.query("select ecu from psa_part where part=?", [.text(part)]) { $0.int(0) }
        return hit.first { ids.contains($0) }
    }

    public func psaCommands(ecu: Int, address: ECUAddress, kinds: Set<String> = ["live"]) throws -> [LiveCommand] {
        struct R { let id: Int; let svc: Int; let did: Int; let title: String; let kind: String }
        let cs = try core.query("select c.id,c.svc,c.did,t.ka,c.kind from psa_cmd c left join txt t on t.id=c.name where c.ecu=? order by c.id", [.int(ecu)]) { r in R(id: r.int(0)!, svc: r.int(1)!, did: r.int(2)!, title: r.str(3), kind: r.str(4)) }
        var sg: [Int: [SignalDef]] = [:]
        let rows = try core.query("""
            select s.cmd,s.id,s.key,t.ka,t.en,s.o,s.l,s.t,s.f,s.a,s.unit,s.mn,s.mx,s.inv,s.le,s.map from psa_cmd c join psa_sig s on s.cmd=c.id left join txt t on t.id=s.name where c.ecu=? order by s.id
            """, [.int(ecu)]) { r -> (Int, SignalDef, Int?)? in
            var d = SignalDef(id: r.int(1)!, key: r.str(2), titleKA: r.str(3), titleEN: r.str(4), bit: r.int(5) ?? 0, length: r.int(6) ?? 0)
            let t = r.str(7)
            d.kind = t == "bcd" ? .bcd : t == "str" ? .text : t == "bytes" || (t == "uint" && d.length > 64) ? .bytes : .number
            d.signed = t == "sint"
            d.mul = r.double(8) ?? 1; d.add = r.double(9) ?? 0
            d.unit = r.str(10); d.min = r.double(11); d.max = r.double(12); d.clamp = false
            d.littleEndian = r.int(14) == 1
            d.invalidRaw = (r.text(13) ?? "").split { !$0.isNumber && $0 != "-" }.compactMap { Int($0) }
            d.decimals = d.mul == 1 && d.add == floor(d.add) ? 0 : d.mul >= 0.05 ? 1 : 2
            return (r.int(0)!, d, r.int(15))
        }
        for (c, d0, m) in rows { var d = d0; d.labels = json(core, "psa_map", m)?.reduce(into: [:]) { o, e in o[e.key] = Self.readable(e.value, e.key) }; sg[c, default: []].append(d) }
        return cs.compactMap { c in
            guard kinds.contains(c.kind), let s = sg[c.id] else { return nil }
            let p: [UInt8] = c.svc == 0x22 ? [0x22, UInt8(c.did >> 8 & 255), UInt8(c.did & 255)] : [UInt8(c.svc), UInt8(c.did & 255)]
            var l = LiveCommand(id: "p\(c.id)", source: .psa, address: address, payload: p, signals: s, session: c.svc == 0x22 ? 0x03 : 0xC0, sessionEnd: c.svc == 0x22 ? nil : 0x81)
            l.titleKA = c.title; l.kind = c.kind
            return l
        }
    }

    /// შესამოწმებელი ბლოკების სია მარკის, მოდელისა და წლის მიხედვით. წესრიგი: ზუსტი წყაროები, შემდეგ ზოგადი.
    public func candidates(make: String, model: String, year: Int?, is29: Bool) throws -> [ECUCandidate] {
        var out: [ECUCandidate] = []
        var seen = Set<String>()
        func add(_ c: ECUCandidate) {
            let k = "\(c.address.req)/\(c.address.ext ?? 0)"
            if seen.insert(k).inserted { out.append(c) }
        }
        // PSA-ში ერთ მოთხოვნას სხვადასხვა მოდელზე სხვადასხვა პასუხის მისამართი აქვს — ვინახავთ ყველას
        let types = Dictionary(uniqueKeysWithValues: try core.query("select id,ka,zone from ecu_type") { r in (r.str(0), (r.str(1), r.str(2))) })
        if !make.isEmpty { for var c in try psaCandidates(cars: psaCars(make: make, model: model, year: year)) { if year == nil { c.quiet = true }; seen.insert("\(c.address.req)/0"); out.append(c) } }
        let more = try extraCandidates(make: make, model: model, year: year, is29: is29)
        let known = try units(make: make)
        func title(_ a: ECUAddress) -> (String, String) { known.first { $0.address.req == a.req && $0.address.ext == a.ext }.map { ($0.titleKA, $0.zone) } ?? Self.defaultTitle(a) }
        if !make.isEmpty {
            let src = try signalSources(make: make, model: model)
            for v in [src.exact].compactMap({ $0 }) + src.related {
                for (a, t, svc) in try signals.query("select hdr,rax,eax,pri,type,svc,n from ecu_addr where vehicle=? order by n desc", [.int(v.id)], { r in (Self.address(hdr: r.str(0), rax: r.text(1), eax: r.text(2), pri: r.text(3), tst: nil), r.text(4), r.int(5)) }) {
                    guard let a, a.resp != nil, a.req != 0x7DF, a.req & 0xFF == 0xF1 || !a.is29 else { continue }
                    let n = t.flatMap { types[$0] }
                    add(ECUCandidate(address: a, titleKA: n?.0 ?? title(a).0, zone: n?.1 ?? title(a).1, protos: svc == 0x21 ? [.kwp, .uds] : [.uds, .kwp], source: "OBDb"))
                }
            }
            more.filter { !$0.quiet }.forEach(add)
            known.forEach(add)
        }
        more.filter(\.quiet).forEach(add)
        Self.generic(make: make, year: year, is29: is29).map { c in var c = c; (c.titleKA, c.zone) = title(c.address); return c }.forEach(add)
        let no = Self.avoid(make)
        return no.isEmpty ? out : out.filter { !no.contains($0.address.req) }
    }

    /// მარკის ცნობილი ბლოკები. რაც მხოლოდ მარკის საერთო სიაშია, მოწმდება, მაგრამ თუ არ პასუხობს, ანგარიშში არ ჩანს.
    public func units(make: String) throws -> [ECUCandidate] {
        guard !make.isEmpty else { return [] }
        return try core.query("select req,resp,ext,name,zone,src from make_ecu where make=?", [.text(Self.ecuFamily[make] ?? make)]) { r -> ECUCandidate? in
            guard let p = r.int(1) else { return nil }
            let e = r.int(2).map { UInt8($0) }, q = UInt32(r.int(0)!)
            var c = ECUCandidate(address: ECUAddress(req: q, resp: UInt32(p), ext: e, respExt: e == nil ? nil : q == 0x6F1 ? 0xF1 : e), titleKA: r.str(3), zone: r.str(4), protos: [.uds, .kwp], source: r.str(5))
            c.quiet = ["Caruspex", "ddt4all"].contains(c.source)
            return c
        }.compactMap { $0 }
    }

    /// ქსელის ძებნის რიგი: ჯერ მისამართები, რომლებსაც ყველაზე მეტი მარკა იყენებს
    public func commonRequests() throws -> [UInt32: Int] {
        Dictionary(uniqueKeysWithValues: try core.query("select req,count(*) from make_ecu where ext is null group by req") { r in (UInt32(r.int(0)!), r.int(1)!) })
    }

    /// მისამართები, რომლებსაც ავტომატურად არ ვეკითხებით. MG-ის კუზოვის ბლოკის (740) გამოკითხვამ შეიძლება სიგნალიზაცია ჩართოს,
    /// Subaru-ს 740–742 და 745 მისამართებზე თვითონ ბლოკები გზავნიან (Caruspex). უცნობ მარკაზე ორივე გამოტოვებულია.
    public static func avoid(_ make: String) -> Set<UInt32> {
        switch make {
        case "MG", "Saic", "Maxus": return [0x740]
        case "Subaru": return [0x740, 0x741, 0x742, 0x745]
        case "": return [0x740, 0x741, 0x742, 0x745]
        default: return []
        }
    }

    /// ძებნით ნაპოვნი ბლოკის სახელი; nil — მისამართი უცნობია
    public func unitTitle(_ a: ECUAddress, make: String) throws -> String? {
        let u = UInt8(truncatingIfNeeded: a.req)
        switch a.line {
        case .tp20?: return LineUnits.vagCAN.first { $0.id == u }?.titleKA
        case .vpw?: return LineUnits.gmVPW.first { $0.id == u }?.titleKA
        case .some: return LineUnits.list(make).first { $0.id == u }?.titleKA ?? LineUnits.title(u)
        case nil:
            if let k = try units(make: make).first(where: { $0.address.req == a.req && $0.address.ext == a.ext }) { return k.titleKA }
            let t = Self.defaultTitle(a); return t.1 == "other" ? nil : t.0
        }
    }

    static func defaultTitle(_ a: ECUAddress) -> (String, String) {
        let engine = ("ძრავის მართვის ბლოკი", "engine"), gear = ("გადაცემათა კოლოფის ბლოკი", "transmission")
        if a.req == 0x7E0 { return engine }
        if a.req == 0x7E1 { return gear }
        if a.is29 {
            switch a.req >> 8 & 0xFFFF {
            case 0xDA10: return engine
            case 0xDA18: return gear
            case 0xDA28: return ("ABS/ESP მუხრუჭის ბლოკი", "brakes")
            case 0xDA40: return ("კუზოვის მართვის ბლოკი", "body")
            case 0xDA60: return ("ხელსაწყოთა პანელი", "cluster")
            default: break
            }
        }
        return ("ელექტრონული ბლოკი \(a.label)", "other")
    }

    /// ერთი ჯგუფის საერთო ბლოკების მისამართები
    public static let ecuFamily = ["Alfa Romeo": "Fiat", "Lancia": "Fiat", "Abarth": "Fiat", "Maserati": "Fiat"]
    public static let gm: Set<String> = ["Opel", "Vauxhall", "Chevrolet", "Buick", "Cadillac", "GMC", "Holden", "Pontiac", "Saturn", "Hummer", "Daewoo", "Saab"]
    public static let vag: Set<String> = ["Volkswagen", "Audi", "SEAT", "Škoda", "Cupra", "Bentley", "Lamborghini", "Porsche"]
    /// VW-ის საკუთარი ნომრები და TP 2.0: Porsche-ს სპორტული მოდელები მათ არ იყენებს
    public static let vagOwn = vag.subtracting(["Porsche"])
    public static let psa: Set<String> = ["Peugeot", "Citroën", "DS", "Opel", "Vauxhall"]
    public static let bmw: Set<String> = ["BMW", "MINI", "Rolls-Royce", "Alpina"]

    /// ზოგადი მისამართები: OBD‑II (7E0–7E7), 29-ბიტიანი და მწარმოებლის სტანდარტული დიაპაზონები
    static func generic(make: String, year: Int?, is29: Bool) -> [ECUCandidate] {
        var r: [ECUCandidate] = []
        func c(_ q: UInt32, _ p: UInt32, ext: UInt8? = nil, _ protos: [ECUCandidate.Proto] = [.uds, .kwp]) {
            let a = ECUAddress(req: q, resp: p, ext: ext, respExt: ext == nil ? nil : 0xF1)
            let t = defaultTitle(a)
            r.append(ECUCandidate(address: a, titleKA: t.0, zone: t.1, protos: protos, source: "ზოგადი"))
        }
        if is29 { for t: UInt32 in [0x10, 0x18, 0x28, 0x30, 0x40, 0x60, 0x98, 0xC0, 0xC7, 0x1D, 0x2A, 0x58, 0x87, 0xD6] { c(0x18DA00F1 | t << 8, 0x18DAF100 | t) } }
        for i: UInt32 in 0..<8 { c(0x7E0 + i, 0x7E8 + i) }
        if gm.contains(make), (year ?? 2010) < 2020 {
            for q: UInt32 in [0x241, 0x242, 0x243, 0x244, 0x245, 0x247, 0x248, 0x249, 0x24B, 0x24C, 0x24D, 0x251, 0x253, 0x257, 0x258] { c(q, q + 0x400, [.gmlan, .uds]) }
        }
        if vag.contains(make) {
            for q: UInt32 in [0x70A, 0x70C, 0x70E, 0x710, 0x711, 0x712, 0x713, 0x714, 0x715, 0x716, 0x717, 0x71D, 0x71E, 0x72E, 0x732, 0x733, 0x746, 0x747, 0x74A, 0x74B, 0x74C, 0x74F, 0x751, 0x752, 0x754, 0x757, 0x767, 0x769, 0x773] { c(q, q + 0x6A) }
        }
        if bmw.contains(make) {
            for e: UInt8 in [0x01, 0x10, 0x12, 0x13, 0x14, 0x18, 0x19, 0x1A, 0x22, 0x26, 0x29, 0x2A, 0x30, 0x31, 0x40, 0x43, 0x44, 0x56, 0x5D, 0x5E, 0x60, 0x61, 0x63, 0x64, 0x67, 0x72, 0x73, 0x78] { c(0x6F1, 0x600 + UInt32(e), ext: e) }
        }
        return r
    }

    // MARK: შეცდომები

    private var causes: [Int: (String, String)]?
    private var symptoms: [Int: String]?

    public func dtcCodesCount() throws -> Int { try core.query("select count(*) from dtc") { $0.int(0) }.first ?? 0 }

    /// VAG-ის ხუთნიშნა კოდი. ერთი ნომერი სხვადასხვა ბლოკში სხვადასხვას ნიშნავს, ამიტომ ზონა აუცილებელია.
    func vagDTC(_ d: RawDTC, zone: String) throws -> DTCInfo {
        let r = try core.query("select ka,en from vag_dtc where code=? and zone in (?,'') order by zone desc", [.int(Int(d.code) ?? -1), .text(zone)]) { r in (r.str(0), r.str(1)) }.first
        var i = DTCInfo(titleKA: r?.0 ?? "VAG-ის ქარხნული კოდი \(d.code)", titleEN: r?.1 ?? "", severity: ["brakes", "airbag", "steering", "engine"].contains(zone) ? 3 : 2, source: "VAG")
        i.typeKA = d.symptom.flatMap { Self.vagSymptom[$0] }
        return i
    }
    static let vagSymptom: [UInt8: String] = [1: "ზედა ზღვარი გადაცილებულია", 2: "ქვედა ზღვარს ქვემოთაა", 3: "მექანიკური ხარვეზი", 4: "სიგნალი ან კავშირი არ არის", 5: "საბაზისო რეგულირება არ არის ან არასწორია", 6: "მოკლე ჩართვა პლუსზე", 7: "მოკლე ჩართვა მასაზე", 8: "დაუჯერებელი სიგნალი",
                                              9: "წყვეტა ან მოკლე ჩართვა მასაზე", 10: "წყვეტა ან მოკლე ჩართვა პლუსზე", 11: "წრედის წყვეტა", 12: "ელექტრული ხარვეზი წრედში", 13: "შეამოწმე მეორე ბლოკის შეცდომები", 14: "დაზიანებულია"]

    public func dtc(_ d: RawDTC, make: String?, psaECU: [Int] = [], vehicle: VehicleProfile? = nil, address: ECUAddress? = nil, zone: String = "") throws -> DTCInfo {
        if d.code.first?.isNumber == true { return try vagDTC(d, zone: zone) }
        lock.lock(); var cs = causes, sy = symptoms; lock.unlock()
        if cs == nil {
            cs = Dictionary(uniqueKeysWithValues: try core.query("select id,ka,act from cause") { r in (r.int(0)!, (r.str(1), r.str(2))) })
            sy = Dictionary(uniqueKeysWithValues: try core.query("select id,ka from symptom") { r in (r.int(0)!, r.str(1)) })
            lock.lock(); causes = cs; symptoms = sy; lock.unlock()
        }
        var info: DTCInfo?
        info = try core.query("select en,ka,sev,limp,comp,causes,sym,rel,diff from dtc where code=?", [.text(d.code)]) { r in
            var i = DTCInfo(titleKA: r.str(1), titleEN: r.str(0), severity: r.int(2) ?? 2, source: "SAE J2012")
            i.limp = r.int(3) == 1
            i.components = r.str(4).split(separator: "|").map(String.init)
            i.causes = r.str(5).split(separator: ",").compactMap { p in
                let x = p.split(separator: ":").compactMap { Int($0) }
                guard x.count == 2, let c = cs?[x[0]] else { return nil }
                return DTCInfo.Cause(ka: c.0, action: c.1, likelihood: x[1])
            }
            i.symptoms = r.str(6).split(separator: ",").compactMap { Int($0).flatMap { sy?[$0] } }
            i.related = r.str(7).split(separator: ",").map(String.init)
            i.difficulty = r.int(8) ?? 0
            return i
        }.first
        // მწარმოებლის ზუსტი აღწერა უფრო სანდოა, ვიდრე ზოგადი
        var own: (String, String, String)?
        var ft: Int?
        for e in psaECU {
            let raw = d.raw
            if let r = try core.query("select t.ka,t.en,d.ft from psa_dtc d left join txt t on t.id=d.name where d.ecu=? and d.raw=?", [.int(e), .text(raw)], { r in (r.str(0), r.str(1), r.int(2)) }).first {
                if !(r.0.isEmpty && r.1.isEmpty) { own = (r.0, r.1, "PSA-RE") }
                ft = r.2; break
            }
        }
        if own == nil { own = try psaECU.isEmpty ? nil : psaExtraDTC(d, psaECU: psaECU, address: nil) }
        let kin = try vehicle.map { try extraVehicles(make: $0.make, model: $0.model, year: $0.year) } ?? []
        if own == nil, let a = address { own = try extraDTC(d, vehicles: kin.filter(\.exact), address: a) }
        if own == nil, let m = make {
            for k in [m] + (Self.gm.contains(m) ? ["GM"] : []) {
                if let r = try core.query("select ka,en from dtc_mfr where code=? and make=?", [.text(d.code), .text(k)], { r in (r.str(0), r.str(1)) }).first { own = (r.0, r.1, k); break }
            }
            for x in extras where own == nil { own = try x.db.query("select t.ka,t.en from mfr f join txt t on t.id=f.name where f.make=? and f.code=?", [.text(m), .text(d.code)]) { r in (r.str(0), r.str(1), m) }.first }
            for k in Self.family(m) where own == nil { own = try vehicles.query("select t.ka,t.en from mfr f join txt t on t.id=f.name where f.make=? and f.code=?", [.text(k), .text(d.code)]) { r in (r.str(0), r.str(1), k) }.first }
        }
        if own == nil, let a = address { own = try extraDTC(d, vehicles: kin.filter { !$0.exact }, address: a) }
        if own == nil, let a = address, let m = make, Self.psa.contains(m) { own = try psaExtraDTC(d, psaECU: [], address: a) }
        let specific = d.code.dropFirst().first.map { "13".contains($0) } ?? false
        if let o = own, info == nil || o.2 == "PSA-RE" || o.2 == "arduino-psa-diag" || specific {
            var i = info ?? DTCInfo(titleKA: "", titleEN: "", severity: Self.severity(o.1), source: o.2)
            if info != nil && specific && info!.titleEN != o.1 { i.causes = []; i.components = []; i.symptoms = []; i.related = []; i.severity = Self.severity(o.1) }
            if !specific, !i.titleEN.isEmpty { i.standardEN = i.titleEN; i.standardKA = i.titleKA.isEmpty ? nil : i.titleKA }
            // „CAN“ ან „ECU“ მარტო არაფერს ამბობს: ვუმატებთ ქართულ განმარტებას
            let words = o.0.unicodeScalars.contains { (0x10D0...0x10FF).contains($0.value) }
            if !o.0.isEmpty { i.titleKA = words ? o.0 : "\(i.titleKA.isEmpty ? Self.genericTitle(d.code) : i.titleKA): \(o.0.replacingOccurrences(of: "_", with: " "))" }
            i.titleEN = o.1; i.source = o.2
            info = i
        }
        let general = own.map { $0.2 == make } ?? true     // ბლოკის საკუთარი აღწერა არ გვაქვს
        if general, psaECU.isEmpty, Self.squibUnknown(d, make: make, vehicle: vehicle), try !isPSA(make, vehicle) {
            info = DTCInfo(titleKA: "უსაფრთხოების ბალიშის ან ღვედის დამჭიმის წრედი", titleEN: "Airbag or Seat Belt Pretensioner Circuit", severity: 3, source: "SAE J2012")
            info!.unsure = true
        } else if d.code.hasPrefix("C0"), info?.source == "SAE J2012", try isPSA(make, vehicle) {
            // PSA-ს საკუთარი ცხრილები სტანდარტს ემთხვევა: მნიშვნელობა ორბაიტიან კოდზეც სანდოა
            info!.source = "SAE J2012, PSA"
        } else if general, let c = try chassisDTC(d, make: make, vehicle: vehicle, psa: !psaECU.isEmpty) {
            func wheel(_ s: String) -> Bool { s.range(of: "wheel speed (sensor|signal|circuit)", options: [.regularExpression, .caseInsensitive]) != nil }
            func fill(_ ka: String, _ en: String, _ source: String) throws -> DTCInfo {
                // მიზეზები და ნიშნები იგივეა, რაც სტანდარტულ სენსორის კოდზე
                var i = try wheel(en) && d.code != "C0031" ? dtc(RawDTC(code: "C0031", raw: "", states: []), make: nil) : DTCInfo(titleKA: ka, titleEN: en, severity: Self.severity(en), source: source)
                i.titleKA = ka; i.titleEN = en; i.source = source; i.components = []; i.related = []; i.standardEN = nil; i.standardKA = nil
                return i
            }
            if c.sure { info = try fill(c.ka, c.en, c.source) } else if let s = info {
                if wheel(c.en), wheel(s.titleEN) { info = try fill("ბორბლის სიჩქარის სენსორის წრედი", "Wheel Speed Sensor Circuit", s.source) } else {
                    info = DTCInfo(titleKA: "\(s.titleKA) ან \(c.ka)", titleEN: "", severity: max(s.severity, Self.severity(c.en)), source: s.source)
                    info!.unsure = true
                }
            }
        }
        var i = info ?? DTCInfo(titleKA: Self.genericTitle(d.code), titleEN: "", severity: 2, source: "")
        if i.titleKA.isEmpty { i.titleKA = Self.genericTitle(d.code) }
        if let f = ft, let m = json(core, "psa_ft", f) {
            let k = d.ftb.map(Int.init) ?? d.symptom.map(Int.init)
            if let k, let t = m[String(k)], !t.isEmpty { i.typeKA = t }
        }
        if i.typeKA == nil, let b = d.ftb, b != 0 { i.typeKA = try core.query("select ka from ftb where id=?", [.int(Int(b))]) { $0.text(0) }.first }
        return i
    }

    /// C0 კოდები (მუხრუჭები, სავალი ნაწილი): GM-სა და Toyota-ს საკუთარი ცხრილი აქვს. C0035 სტანდარტში მარჯვენა წინა ბორბალია, GM-ზე კი მარცხენა წინა.
    /// sure = false: მანქანა უცნობია ან ძველია, ამიტომ ორივე მნიშვნელობა შესაძლებელია
    private func chassisDTC(_ d: RawDTC, make: String?, vehicle: VehicleProfile?, psa: Bool) throws -> (ka: String, en: String, source: String, sure: Bool)? {
        guard d.code.hasPrefix("C0"), !psa else { return nil }
        func row(_ m: String) throws -> (String, String)? { try vehicles.query("select t.ka,t.en from mfr f join txt t on t.id=f.name where f.make=? and f.code=?", [.text(m), .text(d.code)]) { r in (r.str(0), r.str(1)) }.first }
        let y = vehicle?.year, model = vehicle?.model ?? ""
        if let m = make, !m.isEmpty {
            if let r = try row(m) { return (r.0, r.1, m, true) }
            if Self.isGM(m, model, y, d) {
                guard let r = try row("GM") else { return nil }
                // საჭის, საკიდრისა და მუხრუჭის ახალი კოდები GM-მა დაახლოებით 2014 წლიდან სტანდარტს გაუტოლა
                guard d.code >= "C0498", Self.chassisConflict(d.code) else { return (r.0, r.1, "GM", true) }
                guard let y else { return (r.0, r.1, "GM", false) }
                return y < 2014 ? (r.0, r.1, "GM", true) : nil
            }
        }
        // სამბაიტიანი (UDS) კოდი თანამედროვე სტანდარტს მიჰყვება; ძველ ორბაიტიანზე გარანტია არ არის
        guard d.ftb == nil, (y ?? 0) < 2008, Self.chassisConflict(d.code), let r = try row("GM") else { return nil }
        return (r.0, r.1, "GM", false)
    }
    private func isPSA(_ make: String?, _ v: VehicleProfile?) throws -> Bool {
        guard let m = make, Self.psa.contains(m) else { return false }
        if !Self.gm.contains(m) { return true }
        guard let v, let y = v.year, y >= 2017 else { return false }
        return try !psaCars(make: m, model: v.model, year: y).isEmpty
    }
    /// Opel-ის ნაწილი GM-ის მანქანა არ არის: PSA-ს, Renault-ის ან Fiat-ის პლატფორმაა
    private static func isGM(_ m: String, _ model: String, _ y: Int?, _ d: RawDTC) -> Bool {
        gm.contains(m) && !(psa.contains(m) && (d.ftb != nil && y == nil || model.hasPrefix("Vivaro") || model.hasPrefix("Movano") || model.hasPrefix("Combo") && (y ?? 0) > 2011))
    }
    /// ბალიშების B0 კოდი, რომლის ზუსტ ნაწილს ვერ ვასახელებთ. სტანდარტული აღწერა მხოლოდ სამბაიტიან კოდებს ეხება; GM-ს 2020 წლამდე ორი საკუთარი სქემა ჰქონდა (B0012: მგზავრის ან მძღოლის ბალიში)
    private static func squibUnknown(_ d: RawDTC, make: String?, vehicle: VehicleProfile?) -> Bool {
        let toyota = ["Toyota", "Lexus", "Scion", "Daihatsu"].contains(make ?? "")
        guard d.code.hasPrefix("B00") || toyota && d.code.hasPrefix("B01") else { return false }
        guard d.ftb != nil else { return true }
        let y = vehicle?.year
        return isGM(make ?? "", vehicle?.model ?? "", y, d) && (y ?? 0) < (psa.contains(make ?? "") ? 2018 : 2020)
    }
    /// კოდები, რომლებსაც GM და SAE J2012 სხვადასხვა მნიშვნელობას აძლევს
    static func chassisConflict(_ c: String) -> Bool {
        ["C0035", "C0040", "C0041", "C0045", "C0046", "C0051", "C0060", "C0065", "C0070", "C0075", "C0080", "C0085", "C0090", "C0095", "C0225", "C0235", "C0237", "C0241", "C0266", "C0268", "C0269", "C0273", "C0279", "C0287", "C0288", "C0290", "C0291",
         "C0300", "C0305", "C0309", "C0374", "C0376"].contains(c) || c >= "C0498" && c <= "C0665"
    }

    static func severity(_ en: String) -> Int {
        let l = en.lowercased()
        return ["misfire", "throttle", "pedal", "injector", "fuel pressure", "rail", "turbo", "boost", "crank", "camshaft", "airbag", "squib", "steering", "brake", "abs", "torque", "overheat", "oil pressure", "transmission", "gear", "clutch"].contains { l.contains($0) } ? 3 : 2
    }
    /// უთარგმნელი ინგლისური ფრაზის ნაცვლად ნეიტრალური ქართული წარწერა; ბრენდი და აბრევიატურა უცვლელია
    static func readable(_ s: String, _ raw: String) -> String {
        let ka = s.unicodeScalars.contains { (0x10D0...0x10FF).contains($0.value) }
        let phrase = s.range(of: "[a-z]{3,}", options: .regularExpression) != nil && s.contains(" ")
        return ka || !phrase ? s : "მდგომარეობა \(raw)"
    }

    /// მარკა და მისი ჯგუფის წამყვანი მარკა: ქარხნული კოდები ჯგუფში საერთოა
    static func family(_ m: String) -> [String] {
        let g: String? = switch m {
        case "Buick", "Pontiac", "Saturn", "Oldsmobile", "Hummer", "Geo", "Holden": "Chevrolet"
        case "Lincoln", "Mercury": "Ford"
        case "Plymouth": "Chrysler"
        default: nil
        }
        return [m] + (g.map { [$0] } ?? [])
    }

    /// ზუსტი აღწერა ბაზაში არ არის: კოდის აგებულებით (SAE J2012) მხოლოდ სისტემას ვასახელებთ
    static func genericTitle(_ c: String) -> String {
        let k = Array(c)
        guard k.count >= 5 else { return "ბლოკის ქარხნული შეცდომა" }
        switch k[0] {
        case "P":
            guard k[1] == "1" else { return k[1] == "3" ? "ძრავის ქარხნული შეცდომა" : "ძრავის ან კოლოფის სისტემის შეცდომა" }
            switch k[2] {
            case "1": return "საწვავისა და ჰაერის მიწოდების ქარხნული შეცდომა"
            case "2": return "საწვავის გაფრქვევის ქარხნული შეცდომა"
            case "3": return "ანთების სისტემის ქარხნული შეცდომა"
            case "4": return "გამონაბოლქვის გაწმენდის ქარხნული შეცდომა"
            case "5": return "უქმი სვლის ან სიჩქარის მართვის ქარხნული შეცდომა"
            case "6": return "მართვის ბლოკის ან მისი წრედის ქარხნული შეცდომა"
            case "7", "8", "9": return "გადაცემათა კოლოფის ქარხნული შეცდომა"
            default: return "ძრავის ან კოლოფის ქარხნული შეცდომა"
            }
        case "C": return "სავალი ნაწილის სისტემის შეცდომა"
        case "B": return "კუზოვის სისტემის შეცდომა"
        default: return "ბლოკებს შორის კავშირის შეცდომა"
        }
    }

    public struct DTCHit: Sendable, Equatable, Identifiable { public var id: String { code }; public let code: String; public let titleKA: String; public let severity: Int }
    /// ძებნა კოდით ან ქართული/ინგლისური სიტყვით
    public func searchDTC(_ q: String, make: String? = nil, limit: Int = 100) throws -> [DTCHit] {
        let base = try searchSAE(q, limit: limit)
        guard let make, !make.isEmpty else { return base }
        // არჩეული მარკის ქარხნული კოდებიც
        let t = q.trimmingCharacters(in: .whitespaces), code = t.range(of: Self.codePattern, options: .regularExpression) != nil
        let like = code ? t.uppercased() + "%" : "%" + Self.escaped(t) + "%"
        guard !t.isEmpty else { return base }
        let cond = code ? "f.code like ?1" : "(t.ka like ?1 escape '\\' or t.en like ?1 escape '\\')"
        let m: (SQLiteDB.Row) -> DTCHit? = { r in DTCHit(code: r.str(0), titleKA: r.str(1).isEmpty ? r.str(2) : r.str(1), severity: Self.severity(r.str(2))) }
        var own: [DTCHit] = [], seen = Set(base.map(\.code))
        for k in Self.family(make) {
            own += try core.query("select code,ka,en from dtc_mfr f where make=?2 and \(cond.replacingOccurrences(of: "t.", with: "f.")) order by code limit ?3", [.text(like), .text(k), .int(limit)], m)
            for x in extras { own += try x.db.query("select f.code,t.ka,t.en from mfr f join txt t on t.id=f.name where f.make=?2 and \(cond) order by f.code limit ?3", [.text(like), .text(k), .int(limit)], m) }
            own += try vehicles.query("select f.code,t.ka,t.en from mfr f join txt t on t.id=f.name where f.make=?2 and \(cond) order by f.code limit ?3", [.text(like), .text(k), .int(limit)], m)
        }
        return Array((base + own.filter { seen.insert($0.code).inserted }).sorted { $0.code < $1.code }.prefix(limit))
    }
    static let codePattern = "^[PBCUpbcu][0-9A-Fa-f]{0,4}$"
    static func escaped(_ t: String) -> String { t.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_") }

    private func searchSAE(_ q: String, limit: Int) throws -> [DTCHit] {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return [] }
        let m: (SQLiteDB.Row) -> DTCHit? = { r in DTCHit(code: r.str(0), titleKA: r.str(1).isEmpty ? r.str(2) : r.str(1), severity: r.int(3) ?? 2) }
        let esc = Self.escaped(t)
        if t.range(of: Self.codePattern, options: .regularExpression) != nil {
            return try core.query("select code,ka,en,sev from dtc where code like ? order by code limit ?", [.text(t.uppercased() + "%"), .int(limit)], m)
        }
        return try core.query("select code,ka,en,sev from dtc where ka like ? escape '\\' or en like ? escape '\\' order by code limit ?", [.text("%" + esc + "%"), .text("%" + esc + "%"), .int(limit)], m)
    }
}

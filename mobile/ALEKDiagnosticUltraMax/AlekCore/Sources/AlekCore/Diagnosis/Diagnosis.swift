import Foundation

/// დასკვნა: რა გაფუჭდა, რატომ ვფიქრობთ ასე და როგორ დავადასტუროთ
public struct Conclusion: Codable, Sendable, Equatable, Identifiable {
    public enum Level: String, Codable, Sendable, Comparable { case check, likely, confirmed
        var rank: Int { switch self { case .check: return 0; case .likely: return 1; case .confirmed: return 2 } }
        public static func < (a: Level, b: Level) -> Bool { a.rank < b.rank }
        public var titleKA: String { switch self { case .confirmed: return "გაზომვით დადასტურდა"; case .likely: return "სავარაუდო"; case .check: return "შესამოწმებელი" } }
    }
    public enum Drive: String, Codable, Sendable, Comparable { case ok, careful, stop
        var rank: Int { switch self { case .ok: return 0; case .careful: return 1; case .stop: return 2 } }
        public static func < (a: Drive, b: Drive) -> Bool { a.rank < b.rank }
        public var titleKA: String { switch self { case .ok: return "შეგიძლია იარო"; case .careful: return "მალე შეაკეთე"; case .stop: return "შეკეთებამდე ნუ ივლი" } }
    }
    public struct Evidence: Codable, Sendable, Equatable, Identifiable {
        public enum Kind: String, Codable, Sendable { case code, sensor, freeze, test, network }
        public var id: String { text }
        public let text: String, kind: Kind, weight: Int
        public var supports: Bool { weight > 0 }
    }
    public var id: String
    public var title: String
    public var level: Level
    public var health: Health
    public var drive: Drive
    public var evidence: [Evidence]
    public var steps: [String]
    public var fix: String
    /// სხვა შესაძლო მიზეზები, რიგით
    public var others: [String]
    /// შეცდომები, რომლებსაც ეს პრობლემა ხსნის
    public var codes: [String]
    /// შეცდომები, რომლებიც ამ პრობლემის შედეგია
    public var effects: [String]
    var score: Int { evidence.reduce(0) { $0 + $1.weight } }
}

public struct Diagnosis: Sendable, Equatable {
    public var conclusions: [Conclusion]
    /// რა აკლია უფრო ზუსტ პასუხს
    public var missing: [String]
    /// ძრავის მოკლე ტესტი პასუხს დააზუსტებს
    public var suggestTest: Bool
    public var main: Conclusion? { conclusions.first }

    public init(_ r: ScanReport) {
        let f = Facts(r)
        var drafts = Faults.all.flatMap { $0(f) }.filter { $0.score > 0 }
        for i in drafts.indices { drafts[i].grade() }
        // ჯერ კვება და კავშირი: მათი ხარვეზი დანარჩენ შეცდომებს თვითონ იწვევს
        drafts.sort { a, b in a.root != b.root ? a.root > b.root : a.c.level != b.c.level ? a.c.level > b.c.level : a.c.health != b.c.health ? a.c.health > b.c.health : a.score != b.score ? a.score > b.score : a.c.id < b.c.id }
        var taken: Set<String> = [], out: [Conclusion] = []
        for d in drafts {
            let own = Set(d.c.codes)
            // სხვა დასკვნამ უკვე ახსნა და საკუთარი გაზომვა არ აქვს
            if !own.isEmpty, own.isSubset(of: taken), !d.measured { continue }
            taken.formUnion(own); taken.formUnion(d.c.effects)
            out.append(d.c)
        }
        for d in Faults.rest(f, taken: taken) { out.append(d.c) }
        // მძიმე და დადასტურებული — თავში; კვების პრობლემა მაინც პირველია
        let roots = Set(drafts.filter { $0.root > 0 }.map(\.c.id))
        conclusions = out.enumerated().sorted { a, b in
            func k(_ c: Conclusion) -> [Int] { [roots.contains(c.id) && c.level > .check ? 1 : 0, c.drive == .stop ? 1 : 0, c.health.rank, c.level.rank] }
            let x = k(a.element), y = k(b.element)
            return x == y ? a.offset < b.offset : x.lexicographicallyPrecedes(y) == false
        }.map(\.element)
        // მუხრუჭების ბლოკი არ შემოწმებულა ან მას შეცდომა აქვს: „შეგიძლია იარო“ დაუსაბუთებელი დაპირება იქნებოდა
        if r.unchecked.contains(where: { $0.zone == "brakes" }) || f.codes.contains(where: { ["brakes", "steering", "airbag"].contains($0.zone) && $0.live }) {
            for i in conclusions.indices where conclusions[i].drive == .ok { conclusions[i].drive = .careful }
        }
        // კვების ხარვეზი სხვა კოდებსაც იწვევს: ნაწილის ყიდვამდე ჯერ ბატარეა და კლემები მოწმდება
        if let v = f.codes.first(where: { ["P0560", "P0561", "P0562", "P0563"].contains($0.code) }) {
            let power: Set<String> = ["battery", "charging", "overcharge"]
            for i in conclusions.indices where !power.contains(conclusions[i].id) && !conclusions[i].codes.contains(v.full) && conclusions[i].level != .confirmed {
                conclusions[i].steps.insert("ჯერ ბატარეა, კლემები და გენერატორი შეამოწმე: ბლოკს ძაბვის შეცდომაც აქვს (\(v.code)), არასწორი ძაბვა კი სხვა კოდებსაც იწვევს.", at: 0)
            }
        }
        missing = f.missing
        suggestTest = f.wantsTest && r.obdResponds
    }
}

/// ერთი ვარაუდი, სანამ დასკვნად იქცევა
struct Draft {
    var c: Conclusion
    var root = 0
    var decisive = false
    init(_ id: String, _ title: String, health: Health = .fault, drive: Conclusion.Drive = .careful, codes: [String] = [], steps: [String], fix: String = "", others: [String] = [], root: Int = 0) {
        c = Conclusion(id: id, title: title, level: .check, health: health, drive: drive, evidence: [], steps: steps, fix: fix, others: others, codes: codes, effects: [])
        self.root = root
    }
    var score: Int { c.score }
    var measured: Bool { c.evidence.contains { $0.supports && $0.kind != .code } }
    mutating func add(_ k: Conclusion.Evidence.Kind, _ w: Int, _ t: String, when ok: Bool = true) { if ok, !c.evidence.contains(where: { $0.text == t }) { c.evidence.append(.init(text: t, kind: k, weight: w)) } }
    /// პირდაპირი გაზომვა, რომელიც პრობლემას თვითონ აჩვენებს
    mutating func prove(_ k: Conclusion.Evidence.Kind, _ t: String, when ok: Bool = true) { if ok { add(k, 5, t); decisive = true } }
    mutating func codes(_ l: [Facts.Code], _ w: Int = 3) {
        for (n, x) in l.enumerated() where !c.codes.contains(x.full) {
            c.codes.append(x.full)
            add(.code, x.live ? (n == 0 ? w : 1) : 1, "\(x.full): \(x.title)" + (x.live ? "" : " (ძველი)"))
        }
    }
    mutating func effects(_ l: [Facts.Code]) { for x in l where !c.codes.contains(x.full) && !c.effects.contains(x.full) { c.effects.append(x.full) } }
    /// „დადასტურდა“ მხოლოდ პირდაპირი გაზომვით და ძლიერი წინააღმდეგობის გარეშე
    mutating func grade() {
        let against = c.evidence.filter { !$0.supports }.reduce(0) { $0 - $1.weight }
        c.level = decisive && score >= 5 && against < 3 ? .confirmed : score >= 3 ? .likely : .check
        if c.level == .check, c.health == .fault { c.health = .warning }
        c.evidence.sort { abs($0.weight) > abs($1.weight) }
    }
}

/// ანგარიშიდან ამოღებული ფაქტები
struct Facts {
    struct Code {
        let code: String, full: String, title: String, en: String, ftb: UInt8?, live: Bool, permanent: Bool, severity: Int, module: String, zone: String, address: ECUAddress, info: DTCInfo, health: Health
        /// ძველი ორბაიტიანი C0 კოდი სტანდარტული აღწერით: მწარმოებელი მას შეიძლება სხვანაირად იყენებდეს
        var loose: Bool { code.hasPrefix("C0") && ftb == nil && info.source == "SAE J2012" }
        /// ბლოკის ხარვეზის ტიპი, სტანდარტული ტექსტი, ბოლოს მწარმოებლის ტექსტი
        var type: FaultType {
            if let t = FaultType.of(ftb: ftb) { return t }
            let t = FaultType.of(text: en)
            return t == .unknown ? FaultType.of(text: info.titleEN) : t
        }
    }
    let r: ScanReport, codes: [Code], s: Snapshot, frozen: [String: Double]
    let diesel: Bool?
    init(_ r: ScanReport) {
        self.r = r; s = r.live ?? Snapshot(); frozen = r.freeze?.values ?? [:]
        var seen = Set<String>()
        codes = r.modules.flatMap { m in m.dtcs.map { d in
            Code(code: d.raw.code, full: d.raw.full, title: d.info.mainKA, en: d.info.standardEN ?? d.info.titleEN, ftb: d.raw.ftb, live: d.raw.states.isEmpty || !d.raw.states.isDisjoint(with: [.confirmed, .active, .permanent, .pending]),
                 permanent: d.raw.states.contains(.permanent), severity: d.info.severity, module: m.titleKA, zone: m.zone, address: m.address, info: d.info, health: d.health)
        } }.sorted { ($0.live ? 1 : 0, $0.severity, $1.full) > ($1.live ? 1 : 0, $1.severity, $0.full) }.filter { seen.insert($0.full + $0.module).inserted }
        let fuel = s.any("FUEL_TYP")?.last, e = (r.vehicle.engine).lowercased()
        if let d = r.readiness?.diesel, d { diesel = true } else if fuel == 4 { diesel = true } else if e.range(of: "diesel|დიზელ|hdi|tdi|jtd|cdti|cdi|dci|crdi|multijet|bluehdi", options: .regularExpression) != nil { diesel = true } else {
            diesel = r.readiness != nil || fuel == 1 ? false : nil
        }
    }
    var petrol: Bool { diesel == false }

    /// კოდები სიით: "P0171" ან "P0130-P0135"; თექვსმეტობითი რიგი სწორად დარდება
    func find(_ l: String...) -> [Code] {
        codes.filter { c in l.contains { p in
            let q = p.split(separator: "-").map(String.init)
            return q.count == 2 ? c.code.first == q[0].first && c.code >= q[0] && c.code <= q[1] : c.code.hasPrefix(p)
        } }
    }
    func text(_ p: String, zone: Set<String>? = nil) -> [Code] { codes.filter { (zone == nil || zone!.contains($0.zone)) && $0.en.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil } }

    var warm: Bool { (s.any("ECT")?.last ?? 0) >= 70 }
    var running: Bool { s.has(.idle) || s.has(.high) || s.has(.drive) }
    /// საწვავის სრული კორექცია (მოკლე + გრძელი) მითითებულ რეჟიმში
    func trim(_ bank: Int, _ p: Snapshot.Phase) -> Double? {
        guard !absurd(bank) else { return nil }
        let l = s["LONGFT\(bank)", p], q = s["SHRTFT\(bank)", p]
        // მოკლე კორექცია წამიდან წამამდე ხტება: გრძელის გარეშე მას მეტი ჩვენება სჭირდება
        guard (l?.n ?? 0) >= 2 || (q?.n ?? 0) >= (l == nil ? 4 : 2) else { return nil }
        // ღია კონტური: კორექცია ამ დროს არაფერს ნიშნავს
        if let fs = s["FUELSYS1", p]?.last ?? s.any("FUELSYS1")?.last, fs != 2, fs != 16 { return nil }
        return (l?.mean ?? 0) + (q?.mean ?? 0)
    }
    /// ბლოკები კორექციას ±25–50 %-ზე ზღუდავენ. ±60 %-ს გარეთ ჩვენება ნიშნავს, რომ ეს ბლოკი ველს სხვანაირად ავსებს ან ასეთი ბანკი არ აქვს.
    func absurd(_ bank: Int) -> Bool { ["LONGFT", "SHRTFT"].contains { k in Snapshot.Phase.allCases.contains { s["\(k)\(bank)", $0].map { $0.min < -60 || $0.max > 60 } ?? false } } }
    func frozenTrim(_ bank: Int) -> Double? { frozen["LONGFT\(bank)"].flatMap { l in let q = frozen["SHRTFT\(bank)"] ?? 0; return max(abs(l), abs(q)) > 60 ? nil : l + q } }
    /// დატვირთული რეჟიმი: დგომაზე აწეული ბრუნი ან მოძრაობა
    func loadedTrim(_ bank: Int) -> Double? { trim(bank, .high) ?? trim(bank, .drive) }

    /// ბლოკის საკუთარი ტესტი (Mode 06), რომელიც ვერ გავიდა
    func failed(_ m: ClosedRange<UInt8>) -> [MonitorTest] { (r.tests ?? []).filter { m.contains($0.mid) && !$0.passed && !($0.min == 0 && $0.max == 0 && $0.value == 0) } }

    var missing: [String] {
        var m: [String] = []
        if let u = r.uncheckedKA { m.append(u) }
        let half = r.modules.filter { $0.factoryUnread == true }.map(\.titleKA)
        if !half.isEmpty { m.append("ქარხნული კოდების სია ვერ წაიკითხა (" + half.prefix(3).joined(separator: ", ") + "): მასში სხვა შეცდომაც შეიძლება იყოს") }
        if r.obdResponds, s.isEmpty { m.append("სენსორების ჩვენებები არ წაიკითხა") } else if r.obdResponds, !running { m.append("ძრავა გამორთული იყო: დამუხტვა, ნარევი და წნევები ვერ გაიზომა") }
        else if r.obdResponds, !warm { m.append("ძრავა ცივი იყო: ნარევის და თერმოსტატის შემოწმებას გამთბარი ძრავა სჭირდება") }
        if diesel != true, absurd(1) { m.append("ბლოკი საწვავის კორექციას არალოგიკურად აჩვენებს, ამიტომ ნარევი ვერ შეფასდა") }
        let vague = codes.filter { $0.info.source.isEmpty }.map(\.full)
        if !vague.isEmpty { m.append("ამ კოდების ზუსტი ქარხნული აღწერა ბაზაში არ არის: " + Array(Set(vague)).sorted().prefix(6).joined(separator: ", ")) }
        return m
    }
    var wantsTest: Bool { !s.guided() && !s.has(.drive, 3) }
}

func num(_ v: Double, _ d: Int = 0) -> String { String(format: "%.\(d)f", v) }
func signed(_ v: Double) -> String { String(format: "%+.0f%%", v) }

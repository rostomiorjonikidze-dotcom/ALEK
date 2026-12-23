import Foundation

/// რა მოიცვა დიაგნოსტიკამ: ქსელის ძებნა ბაზაში არარსებული ბლოკებისთვის, ნაპოვნი ბლოკის ამოცნობა და იმის ახსნა, რაც ვერ შემოწმდა.
public enum Coverage {
    /// ბლოკები, რომლებიც ანგარიშში ყოველთვის ჩანს: თუ ვერ შემოწმდა — ნაცრისფრად და მიზეზით
    public static let core: [(zone: String, titleKA: String)] = [
        ("brakes", LineUnits.abs), ("airbag", LineUnits.srs), ("engine", "ძრავის მართვის ბლოკი"), ("transmission", LineUnits.gear), ("steering", LineUnits.eps), ("body", LineUnits.bcm), ("cluster", LineUnits.clu), ("climate", "კლიმატ-კონტროლის ბლოკი")
    ]

    // MARK: ამოცნობა

    private static let words: [(String, String, String)] = [
        (#"AIR ?BAG|\bSRS|\bRCM\b|ACSM|\bORC\b|\bSDM\b|RESTRAINT|OCCUPANT"#, LineUnits.srs, "airbag"),
        (#"\bABS|\bESP\b|\bESC\b|\bDSC\b|\bVSC\b|\bVDC\b|BRAKE|BREMS|\bEPB\b|\bIPB\b|\bMK ?(20|25|60|61|70|100)"#, LineUnits.abs, "brakes"),
        (#"\bEPS|\bEPAS|MDPS|PSCM|STEER|LENK"#, LineUnits.eps, "steering"),
        (#"KOMBI|CLUSTER|\bIPC\b|\bCLU\b|INSTRUMENT"#, LineUnits.clu, "cluster"),
        (#"CLIMA|KLIMA|HVAC|FATC|AIRCON|HEATER"#, "კლიმატ-კონტროლის ბლოკი", "climate"),
        (#"\bTCU\b|\bTCM\b|\bEGS\b|GETRIEBE|GEARBOX|TRANSMISSION|\bDSG\b|\bCVT\b"#, LineUnits.gear, "transmission"),
        (#"\bTPMS|\bRDK|TYRE|TIRE"#, "საბურავის წნევის ბლოკი", "tires"),
        (#"RADAR|CAMERA|\bADAS\b|\bPDC\b|PARK"#, "მძღოლის დახმარების ბლოკი", "adas"),
        (#"HEAD ?LAMP|HEAD ?LIGHT|\bAFS\b"#, "ფარების ბლოკი", "lights"),
        (#"RADIO|\bNAVI|AUDIO|\bMMI\b|INFOTAIN|MULTIMEDIA"#, "მულტიმედიის ბლოკი", "media"),
        (#"GATEWAY|\bBCM\b|\bBSI\b|\bBODY|\bUCH\b"#, LineUnits.bcm, "body"),
        (#"\bECM\b|\bPCM\b|\bDME\b|\bDDE\b|MOTRONIC|\bEDC\d|\bMED\d|ENGINE"#, "ძრავის მართვის ბლოკი", "engine")
    ]
    /// ბლოკის დანიშნულება მისივე ტექსტიდან (F197, 1A 80/9B). ნაწილის ნომერი არ გამოიყენება: იქ ასოები შემთხვევითია.
    public static func classify(_ ident: [IdentItem]) -> (titleKA: String, zone: String)? {
        for i in ident where ["სისტემა", "იდენტიფიკატორი"].contains(i.title) {
            let t = i.value.uppercased().replacingOccurrences(of: "_", with: " ")
            for (r, k, z) in words where t.range(of: r, options: .regularExpression) != nil { return (k, z) }
        }
        return nil
    }

    // MARK: რატომ არ შემოწმდა

    static let ford: Set<String> = ["Ford", "Lincoln", "Mercury", "Mazda", "Volvo"]
    static let chrysler: Set<String> = ["Chrysler", "Dodge", "Jeep", "RAM"]
    static let comfort: Set<String> = ["body", "cluster", "climate"]

    static func reason(_ zone: String, _ r: ScanReport, line: Bool, lineOK: Bool, scope: ScanScope) -> String {
        let make = r.vehicle.make, year = r.vehicle.year ?? 2010, can = r.proto.isCAN
        var t: String
        if scope == .line, zone == "engine" { return "ახლა მხოლოდ K-Line-ის ცალკეული ბლოკები შემოწმდა. ძრავისთვის გადამყვანი მოხსენი და გაუშვი სრული დიაგნოსტიკა." }
        if zone == "engine" { return "ძრავის ბლოკმა არ უპასუხა. შეამოწმე, ჩართულია თუ არა ანთება." }
        if line, LineUnits.separatePins(r.vehicle), ["brakes", "airbag"].contains(zone) {
            t = zone == "brakes"
                ? "ამ მოდელში ABS დიაგნოსტიკური კონექტორის 1-ლ კონტაქტზეა, ჩვეულებრივი ELM327 კი მე-7-ს კითხულობს. საჭიროა ABS-ის გადამყვანი კაბელი (1 → 7), MultiECUScan-ის „Adapter 1“."
                : "ამ მოდელში ბალიშების ბლოკი დიაგნოსტიკური კონექტორის მე-3 კონტაქტზეა, ჩვეულებრივი ELM327 კი მე-7-ს კითხულობს. საჭიროა ბალიშების გადამყვანი კაბელი (3 → 7), MultiECUScan-ის „Adapter 2“."
            t += " გარანტია არ არის: ზოგ ბლოკს ELM327 გადამყვანითაც ვერ უკავშირდება."
        } else if can {
            if Catalog.psa.contains(make), !Catalog.gm.contains(make) || year >= 2017 { t = "ამ მანქანებში ბლოკების ნაწილი დიაგნოსტიკური კონექტორის მე-3 და მე-8 კონტაქტზეა. ჩვეულებრივი ELM327 მხოლოდ მე-6 და მე-14-ს კითხულობს: საჭიროა 3/8 → 6/14 გადამყვანი." }
            else if ford.contains(make), comfort.contains(zone) { t = "ამ მარკაში კომფორტის ბლოკები ხშირად ცალკე ქსელზეა (MS-CAN, მე-3 და მე-11 კონტაქტი). საჭიროა ELM327 HS/MS-CAN გადამრთველით." }
            else if Catalog.gm.contains(make), comfort.contains(zone) || zone == "airbag" { t = "ამ მარკაში კომფორტის ბლოკები ხშირად ცალკე ქსელზეა (1-ლი ან მე-3 და მე-11 კონტაქტი), რომელსაც ჩვეულებრივი ELM327 ვერ კითხულობს." }
            else if LineUnits.family(make) || chrysler.contains(make), comfort.contains(zone) { t = "ამ მარკაში კომფორტის ბლოკები ხშირად ცალკე ქსელზეა, კონექტორის სხვა კონტაქტებზე, რომლებსაც ჩვეულებრივი ELM327 ვერ კითხულობს." }
            else if Catalog.vag.contains(make), !r.adapter.supports("ATPB") || !r.adapter.supports("ATCAF") { t = "ამ ბლოკმა ჩვეულებრივ მოთხოვნას არ უპასუხა. VW-ის ჯგუფის ძველი ბლოკები TP 2.0 ენაზე ლაპარაკობს, ეს ადაპტერი კი მას ვერ ასრულებს: საჭიროა ELM327 v1.5 ან STN ჩიპი." }
            else { t = "ბლოკმა ქსელში არ უპასუხა: აპმა ცნობილი მისამართებიც შეამოწმა და ქსელიც გადაარჩია." }
        } else if r.proto == .j1850vpw || r.proto == .j1850pwm {
            t = r.proto == .j1850vpw && (Catalog.gm.contains(make) || make.isEmpty) ? "ბლოკმა J1850 ქსელში არ უპასუხა." : "ამ მანქანის ძველ J1850 ქსელზე აპი მხოლოდ ძრავის სტანდარტულ დიაგნოსტიკას კითხულობს."
        } else if Catalog.vag.contains(make) { t = "ბლოკმა K-Line-ზე არ უპასუხა. VW-ის ჯგუფის ძველი ბლოკების უმეტესობა KWP1281 ენაზე ლაპარაკობს, რომელიც ELM327-ს საერთოდ არ აქვს. მისთვის KKL კაბელი და კომპიუტერია საჭირო." }
        else if Catalog.bmw.contains(make) { t = "ამ თაობის BMW-ს ბლოკები საკუთარ ენაზე ლაპარაკობს (DS2), რომელიც ELM327-ს არ აქვს." }
        else { t = "ბლოკმა K-Line-ზე არ უპასუხა. ამ თაობის მანქანებში ის ხშირად სხვა კონტაქტზეა ან სხვა ენაზე ლაპარაკობს, რომელსაც ELM327 ვერ წვდება." }
        if line, !lineOK, !can || LineUnits.family(make) { t += " ეს ადაპტერი ცალკეულ K-Line ბლოკს საერთოდ ვერ მიმართავს: საჭიროა ELM327 v1.5 ან STN ჩიპი." }
        switch zone {
        case "transmission": t += " მექანიკურ კოლოფს ეს ბლოკი საერთოდ არ აქვს."
        case "steering": t += " ჰიდრავლიკურ საჭეს ეს ბლოკი საერთოდ არ აქვს."
        case "climate": t += " უბრალო კონდიციონერს ეს ბლოკი საერთოდ არ აქვს."
        default: break
        }
        let n = r.modules.filter { $0.zone == "other" && $0.reachable }.count
        if n > 0, ["brakes", "airbag"].contains(zone) { t += " „სხვა ბლოკებში“ ამოუცნობი ბლოკიცაა (\(n)): შეიძლება სწორედ ეს იყოს." }
        return t
    }

    /// მთავარი ბლოკები ყოველთვის ჩანს: შეუმოწმებელი — ნაცრისფრად და მიზეზით
    static func explain(_ r: inout ScanReport, line: Bool, lineOK: Bool, scope: ScanScope) {
        func alive(_ z: String) -> Bool { r.modules.contains { $0.zone == z && $0.reachable && !$0.isSecondary } }
        // ელექტრომობილს ძრავის ბლოკი და გადაცემათა კოლოფი არ აქვს
        let electric = alive("battery") && !alive("engine")
        for (z, t) in core where !alive(z) && !(electric && ["engine", "transmission"].contains(z)) {
            let why = reason(z, r, line: line, lineOK: lineOK, scope: scope), own = r.modules.contains { $0.zone == z && !$0.isSecondary }
            if !own || line && LineUnits.separatePins(r.vehicle) {
                var m = ModuleReport(id: ModuleReport.missing + z, address: ECUAddress(req: 0), titleKA: t, zone: z, proto: .kwp, reachable: false, dtcRead: false)
                m.noteKA = why
                r.modules.removeAll { $0.zone == z && !$0.isSecondary }; r.modules.append(m)
            } else { for i in r.modules.indices where r.modules[i].zone == z && !r.modules[i].reachable && r.modules[i].noteKA.isEmpty { r.modules[i].noteKA = why } }
        }
    }
}

extension DiagnosticEngine {
    /// დრო, რომლის შემდეგაც ავტომატური ძებნა ჩერდება (ნელი ადაპტერი)
    static let searchLimit = 80.0

    /// ქსელის გადარჩევა „აქ ხარ?“ მოთხოვნით. known — პასუხის მისამართები, რომლებიც უკვე ნაპოვნია.
    /// full: 600–6FF დიაპაზონიც. ავტომატურად არ მოწმდება: ძველ მანქანებში იქ ჩვეულებრივი შეტყობინებებიც დადის.
    func search(make: String, is29: Bool, known: Set<UInt32>, skip: Set<UInt32> = [], full: Bool = false, limit: Double = .infinity, progress: (Double, Int) -> Void) async throws -> (found: [ECUAddress], complete: Bool) {
        var out: [ECUAddress] = [], seen = known
        let t0 = ContinuousClock.now, deadline = limit * channel.timeScale
        let ext = Catalog.bmw.contains(make) && !is29
        let no = Catalog.avoid(make).union(skip), often = try catalog.commonRequests()
        struct Spot { let q: UInt32; var e: UInt8? }
        var list: [Spot] = []
        if ext {
            // F1 — თვითონ სკანერი, DF და EF — ჯგუფური მისამართები
            for e in UInt8(0x01)...0xEE where e != 0xDF && !known.contains(0x600 + UInt32(e)) { list.append(Spot(q: 0x6F1, e: e)) }
        } else {
            if is29 { for t in UInt32(0x01)...0xFE where t != 0xF1 && t != 0x33 { list.append(Spot(q: 0x18DA00F1 | t << 8)) } }
            // 700 და 7DF საერთო მისამართებია, 7E8-დან კი ბლოკების პასუხები მოდის
            else { for q in UInt32(full ? 0x600 : 0x701)...0x7E7 where q != 0x700 && q != 0x7DF && q != 0x6F1 { list.append(Spot(q: q)) } }
            list.removeAll { no.contains($0.q) }
            list.sort { x, y in let a = often[x.q] ?? 0, b = often[y.q] ?? 0; return a != b ? a > b : x.q < y.q }
        }
        // Chrysler-ისა და PSA-ს პასუხები 4xx–6xx-შია; თუ იქ სხვა შეტყობინებებიც ბევრია, ვიწროვდება
        var wide = !ext && !is29, noise = 0
        for (i, x) in list.enumerated() {
            try Task.checkCancellation()
            if limit.isFinite, channel.timeScale >= 1 {
                let d = (ContinuousClock.now - t0).components
                if Double(d.seconds) > deadline { return (out, false) }
            }
            if i % 4 == 0 { progress(Double(i) / Double(list.count), out.count) }
            if x.e == nil, seen.contains(x.q) { continue }
            guard let k = try await attempt({ [wide] in try await self.session.knock(x.q, ext: x.e, wide: wide) }) else {
                // ადაპტერს სათაურის შეცვლა საერთოდ არ შეუძლია
                let i = await session.info
                if !i.supports("ATSH") || !i.headers || x.e != nil && !i.supports("ATCEA") { return (out, false) }
                continue
            }
            switch k {
            case .silent: noise = 0
            case .noisy:
                if wide { wide = false } else { noise += 1; if noise > 8 { return (out, false) } }
            case .found(let id):
                noise = 0
                // ერთი ბლოკი ორ მისამართზე: პირველი რჩება
                if seen.insert(id).inserted { out.append(ECUAddress(req: x.q, resp: id, is29: is29, ext: x.e, respExt: x.e == nil ? nil : 0xF1)) }
            }
        }
        progress(1, out.count)
        return (out, true)
    }

    /// ქსელის სრული ძებნა მექანიკოსისთვის: პოულობს ბლოკებს, რომლებიც ბაზაში არ არის
    public func sweep(make: String = "", progress: (@Sendable (Double, Int) -> Void)? = nil) async throws -> [ECUAddress] {
        let home29 = await session.home.is29bit
        // დადგენილ მარკაზე, რომელსაც 29-ბიტიანი ქსელიც აქვს, ორივე სიგანე მოწმდება
        let both = try home29 || catalog.units(make: make).contains { $0.address.is29 && $0.address.req & 0xFF == 0xF1 }
        var l = try await search(make: make, is29: false, known: [], full: true) { f, n in progress?(both ? f * 0.65 : f, n) }.found
        if both { l += try await search(make: make, is29: true, known: []) { [n0 = l.count] f, n in progress?(0.65 + f * 0.35, n0 + n) }.found }
        progress?(1, l.count)
        return l
    }

    /// VW-ის ჯგუფის TP 2.0 ბლოკები. skip — რაც ჩვეულებრივ CAN მოთხოვნას უკვე უპასუხა
    func tpScan(car: VehicleProfile, skip: Set<UInt32>, zones: Set<String>, tick: (Double, String, [ModuleReport]) -> Void) async throws -> (modules: [ModuleReport], ok: Bool) {
        var out: [ModuleReport] = []
        let l = LineUnits.vagCAN.filter { u in u.iso.map { !skip.contains($0) } ?? true }
        for (n, u) in l.enumerated() {
            try Task.checkCancellation()
            tick(Double(n) / Double(max(l.count, 1)), u.titleKA, out)
            let a = ECUAddress.line(u.id, .tp20)
            guard let ok = try await opens(a) else { return (out, false) }
            if ok { out.append(try await lineModule(a, title: u.titleKA, zone: u.zone, car: car)) }
        }
        return (out, true)
    }

    /// GM-ის J1850 VPW ბლოკები: 19 D2 FF 00 — ახლანდელი და შენახული შეცდომები
    func vpwScan(car: VehicleProfile, skip: Set<String>, tick: (Double, String, [ModuleReport]) -> Void) async throws -> (modules: [ModuleReport], ok: Bool) {
        var out: [ModuleReport] = []
        let l = LineUnits.gmVPW.filter { !skip.contains($0.zone) }
        for (n, u) in l.enumerated() where !out.contains(where: { $0.titleKA == u.titleKA }) {
            try Task.checkCancellation()
            tick(Double(n) / Double(max(l.count, 1)), u.titleKA, out)
            let a = ECUAddress.line(u.id, .vpw)
            guard try await opens(a) != nil else { return (out, false) }
            if try await attempt({ try await self.session.exchange(Self.vpwList, to: a, responseMs: 400, retries: 1) }) != nil { out.append(try await lineModule(a, title: u.titleKA, zone: u.zone, car: car)) }
        }
        return (out, true)
    }
    static let vpwList: [UInt8] = [0x19, 0xD2, 0xFF, 0x00]
    func vpwDTC(_ a: ECUAddress) async throws -> [RawDTC]? {
        guard let r = try await attempt({ try await self.session.exchange(Self.vpwList, to: a, responseMs: 400, retries: 1) }) else { return nil }
        let m = r.messages.map(\.payload).filter { $0.count >= 4 && $0[0] == 0x59 }, d = DTCCodec.class2(m)
        // ცარიელი სია მხოლოდ მაშინ ნიშნავს „სუფთაა“-ს, როცა ბლოკმა სიის ბოლო (59 00 00) ნამდვილად გამოაგზავნა
        return d.isEmpty && !m.contains(where: { $0[1] == 0 && $0[2] == 0 }) ? nil : d
    }
}

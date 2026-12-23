import Foundation
import AlekCore

/// ყველა მარკა: ბლოკი, რომლის მისამართი ბაზაში არ არის; ბლოკი, რომელიც საერთოდ დუმს; VW-ის TP 2.0, GM-ის J1850 VPW, VAG-ისა და Renault-ის K-Line.
/// ვირტუალურ მანქანას სიმართლე ცალკე აქვს ჩაწერილი; ძრავა მხოლოდ ELM327-ის ტექსტს ხედავს.
enum NetScenarios {
    static let gFind = "ბაზაში არარსებული ბლოკების ძებნა", gGrey = "დადუმებული ბლოკები ნაცრისფრად", gTP = "VW TP 2.0 ბლოკები", gVPW = "GM J1850 VPW ბლოკები", gVL = "VAG და Renault K-Line ბლოკები"
    static let core = ["engine", "transmission", "brakes", "steering", "airbag", "body", "cluster", "climate"]

    static func jobs(_ cat: Catalog, _ codes: [String]) throws -> [Job] {
        var j: [Job] = []
        let makes = try cat.makes()
        for m in makes {
            guard let x = try cat.models(make: m).last else { continue }
            for s in 0..<3 { j.append(find(m, x.name, s, codes)) }
            for (s, p) in [OBDProtocol.can11_500, .can29_500, .kwpFast, .iso9141, .j1850vpw, .j1850pwm, .can11_250].enumerated() { j.append(grey(m, x.name, p, s)) }
        }
        for m in Catalog.vagOwn.sorted() {
            guard let x = try cat.models(make: m).first else { continue }
            for s in 0..<12 { j.append(units(gTP, m, x.name, 2004 + s % 10, s, codes)) }
            for s in 0..<8 { j.append(units(gVL, m, x.name, 2002 + s % 4, s, codes)) }
        }
        for m in ["Renault", "Dacia"] { guard let x = try cat.models(make: m).first else { continue }; for s in 0..<12 { j.append(units(gVL, m, x.name, 2002 + s % 6, s, codes)) } }
        for m in makes where Catalog.gm.contains(m) { guard let x = try cat.models(make: m).first else { continue }; for s in 0..<6 { j.append(units(gVPW, m, x.name, 1998 + s, s, codes)) } }
        return j
    }

    static func engine(_ home: OBDProtocol, _ r: inout SeededRNG, _ codes: [String], _ n: Int) -> SimECU {
        let a = home.is29bit ? ECUAddress(req: 0x18DA10F1, resp: 0x18DAF110) : home.isCAN ? ECUAddress(req: 0x7E0, resp: 0x7E8) : ECUAddress(req: 0x10, resp: 0x10)
        let e = SimECU(name: "ძრავა", address: a, style: home.isCAN ? .uds : .obdOnly, obd: true)
        e.pids = SimBuilder.enginePIDs(diesel: false, &r); e.pids[0x0C] = [0, 0]
        e.stored = Scenarios.randomDTC(codes.filter { $0.hasPrefix("P0") }, n, uds: home.isCAN, &r).map { var q = $0; q.status |= 0x08; return q }
        return e
    }
    static func prefix(_ z: String) -> String { ["brakes", "steering", "suspension"].contains(z) ? "C" : ["engine", "transmission"].contains(z) ? "P0" : "B" }
    /// ბლოკის საკუთარი ტექსტი და ზონა, რომელიც აპმა მისგან უნდა გაიგოს; nil — ტექსტი არაფერს ამბობს
    static let texts: [(String, String?)] = [("ABS/ESP MK60", "brakes"), ("AIRBAG SRS", "airbag"), ("EPS STEERING", "steering"), ("KOMBI CLUSTER", "cluster"), ("CLIMATE HVAC", "climate"), ("TCU GEARBOX", "transmission"), ("BCM BODY", "body"), ("X1 7731", nil)]

    /// ბლოკები შემთხვევით მისამართებზე, რომლებიც ამ მარკის სიაში არ არის
    static func find(_ make: String, _ model: String, _ s: Int, _ codes: [String]) -> Job {
        let id = "find/\(make)/\(model)/\(s)"
        return Job(id: id, group: gFind) { cat in
            let year = 2012 + s * 4
            var o = Extra.blank(id, gFind, make, model, year), r = SeededRNG(Scenarios.seed(id))
            do {
                let bmw = Catalog.bmw.contains(make), home: OBDProtocol = s == 1 && !bmw ? .can29_500 : .can11_500, is29 = home.is29bit
                let known = try cat.candidates(make: make, model: model, year: year, is29: is29).map(\.address)
                let no = Catalog.avoid(make)
                var ecus = [engine(home, &r, codes, Int.random(in: 0...2, using: &r))], want: [ECUAddress: String?] = [:]
                var ids = Set(known.compactMap(\.resp) + known.map(\.req) + [0x7E8, 0x18DAF110])
                for (t, z) in texts.shuffled(using: &r).prefix(Int.random(in: 2...5, using: &r)) {
                    var a: ECUAddress?
                    while a == nil {
                        if bmw { let e = UInt8.random(in: 0x02...0xEE, using: &r); if e != 0xDF, e != 0x12, !known.contains(where: { $0.ext == e }) { a = ECUAddress(req: 0x6F1, resp: 0x600 + UInt32(e), ext: e, respExt: 0xF1) } }
                        else if is29 { let u = UInt32.random(in: 0x02...0xFE, using: &r); if u != 0xF1, u != 0x33 { a = ECUAddress(req: 0x18DA00F1 | u << 8, resp: 0x18DAF100 | u, is29: true) } }
                        else {
                            let q = UInt32.random(in: 0x701...0x7DE, using: &r)
                            // პასუხის მისამართის სამი გავრცელებული წესი: +8, VAG +6A, Chrysler −280
                            let p = [q + 8, q + 0x6A, q - 0x280].randomElement(using: &r)!
                            if p <= 0x7FF, !no.contains(q) { a = ECUAddress(req: q, resp: p) }
                        }
                        if let x = a, ids.contains(x.resp!) || ids.contains(x.req) && !bmw { a = nil }
                    }
                    ids.insert(a!.resp!); if !bmw { ids.insert(a!.req) }
                    let e = SimECU(name: t, address: a!, style: Bool.random(using: &r) ? .uds : .kwp)
                    e.stored = Scenarios.randomDTC(codes.filter { $0.hasPrefix(prefix(z ?? "body")) }, Int.random(in: 0...3, using: &r), uds: e.style == .uds, &r)
                    e.data[e.style == .uds ? [0x22, 0xF1, 0x97] : [0x1A, 0x80]] = Array(t.utf8)
                    if Int.random(in: 0..<4, using: &r) == 0 { e.pendingFirst = true }
                    ecus.append(e); want[a!] = z
                }
                // საშიში მისამართი: აქ ბლოკი დგას და მას მოთხოვნა არასდროს უნდა მიუვიდეს
                let trap = no.sorted().filter { q in !is29 && !ids.contains(q) && !ids.contains(q + 8) }.map { SimECU(name: "სიგნალიზაცია", address: ECUAddress(req: $0, resp: $0 + 8), style: .uds) }
                var a = AdapterProfile.all[(s + make.utf8.count) % 3]; a.latency = 0
                let sim = SimELM(vehicle: SimVehicle(proto: home, ecus: ecus + trap), profile: a, seed: Scenarios.seed(id) ^ 3)
                let e = DiagnosticEngine(link: sim, catalog: cat, timeScale: Scenarios.scale)
                let rep = try await e.fullScan(vehicle: VehicleProfile(make: make, model: model, year: year)) { _ in }
                for x in ecus {
                    let codes = Set((x.stored + x.pending).map { Scenarios.full($0, x.style) })
                    let l = rep.modules.filter { $0.reachable && $0.address.req == x.address.req && $0.address.ext == x.address.ext }
                    guard l.count == 1, let m = l.first else { o.problems.append("ბლოკი \(x.address.label) (\(x.name)): ნაპოვნია \(l.count)-ჯერ"); continue }
                    if m.address.resp != x.address.resp { o.problems.append("\(x.address.label): პასუხის მისამართი არასწორია") }
                    if Set(m.dtcs.map(\.raw.full)) != codes { o.problems.append("\(x.address.label): \(m.dtcs.map(\.raw.full).sorted()) ≠ \(codes.sorted())") }
                    if let z = want[x.address] { if m.zone != z ?? m.zone { o.problems.append("\(x.name): ზონა \(m.zone)") }; if z == nil, m.zone != "other" { o.problems.append("\(x.name): უცნობი ბლოკი ამოცნობილად გამოცხადდა (\(m.zone))") } }
                }
                o.problems += honest(rep, ecus.map(\.address))
                for t in trap where !t.received.isEmpty { o.problems.append("აკრძალულ მისამართზე \(t.address.label) მოთხოვნა წავიდა") }
                if rep.partialSearch == true { o.problems.append("ძებნა ვერ დასრულდა") }
                o.proto = home.titleKA; o.adapter = a.name; o.modules = rep.reachable.count; o.dtcs = rep.dtcCount; o.commands = sim.commands
                await e.disconnect()
            } catch { o.problems.append("გამონაკლისი: \(error)") }
            o.passed = o.problems.isEmpty
            return o
        }
    }

    /// ანგარიში არაფერს მალავს: მთავარი ბლოკი ან ნაპოვნია, ან ნაცრისფერია და მიზეზი წერია
    static func honest(_ r: ScanReport, _ real: [ECUAddress]) -> [String] {
        var p: [String] = []
        for z in core {
            let l = r.modules.filter { $0.zone == z }
            if l.contains(where: { $0.reachable && !$0.isSecondary }) { continue }
            guard let m = l.first(where: { !$0.isSecondary }) else { p.append("\(z): ანგარიშში საერთოდ არ ჩანს"); continue }
            if m.health != .unknown { p.append("\(z): შეუმოწმებელი, მაგრამ ფერადია") }
            if m.noteKA.count < 20 || m.noteKA.range(of: "[a-z]{12,}", options: .regularExpression) != nil { p.append("\(z): მიზეზი არ წერია: \(m.noteKA)") }
        }
        let safe = ["brakes", "airbag"].allSatisfy { z in r.modules.contains { $0.zone == z && $0.reachable && $0.dtcRead && !$0.isSecondary } }
        if !safe, r.overall == .ok { p.append("ABS ან ბალიშები არ შემოწმდა, საერთო შედეგი კი მწვანეა") }
        for m in r.modules where m.reachable && !real.contains(where: { $0.req == m.address.req && $0.ext == m.address.ext && $0.line == m.address.line || $0.line == nil && m.address.line == nil && !r.proto.isCAN && $0.req == m.address.req }) { p.append("არარსებული ბლოკი \(m.address.label)") }
        return p
    }

    /// მხოლოდ ძრავა პასუხობს, უშეცდომოდ: მწვანე შედეგი აკრძალულია და ყველა მთავარი ბლოკი უნდა ჩანდეს
    static func grey(_ make: String, _ model: String, _ home: OBDProtocol, _ s: Int) -> Job {
        let id = "grey/\(make)/\(model)/\(home)"
        return Job(id: id, group: gGrey) { cat in
            let year = home.isCAN ? 2010 : 2002
            var o = Extra.blank(id, gGrey, make, model, year), r = SeededRNG(Scenarios.seed(id))
            do {
                let eng = engine(home, &r, [], 0); eng.stored = []
                let profiles = AdapterProfile.all; var a = profiles[(s + make.utf8.count) % profiles.count]; a.latency = 0
                let sim = SimELM(vehicle: SimVehicle(proto: home, ecus: [eng]), profile: a, seed: Scenarios.seed(id) ^ 3)
                let e = DiagnosticEngine(link: sim, catalog: cat, timeScale: Scenarios.scale)
                let rep = try await e.fullScan(vehicle: VehicleProfile(make: make, model: model, year: year)) { _ in }
                o.problems += honest(rep, [eng.address])
                if rep.unchecked.count != 2 { o.problems.append("შეუმოწმებელი ABS/ბალიშები: \(rep.unchecked.map(\.zone))") }
                if !ReportBuilder.text(rep).contains("არ შემოწმებულა") { o.problems.append("ანგარიშის ტექსტში არ წერია, რომ არ შემოწმებულა") }
                let live = try await e.poll(try await e.saeCommands())
                if live.count < 8 { o.problems.append("ძებნის შემდეგ ძრავის სენსორები აღარ იკითხება: \(live.count)") }
                o.proto = home.titleKA; o.adapter = a.name; o.modules = rep.reachable.count; o.commands = sim.commands
                await e.disconnect()
            } catch { o.problems.append("გამონაკლისი: \(error)") }
            o.passed = o.problems.isEmpty
            return o
        }
    }

    /// საკუთარ ენაზე მოლაპარაკე ბლოკები: წაკითხვა, კავშირის გაწყვეტა შუა გზაზე, წაშლა მხოლოდ არჩეულ ბლოკში, სენსორები ბოლოს
    static func units(_ group: String, _ make: String, _ model: String, _ year: Int, _ s: Int, _ codes: [String]) -> Job {
        let id = "\(group)/\(make)/\(model)/\(s)"
        return Job(id: id, group: group) { cat in
            var o = Extra.blank(id, group, make, model, year), r = SeededRNG(Scenarios.seed(id))
            do {
                let tp = group == gTP, vpw = group == gVPW, vag = Catalog.vagOwn.contains(make)
                let home: OBDProtocol = tp ? .can11_500 : vpw ? .j1850vpw : [.kwpFast, .kwpSlow, .iso9141].randomElement(using: &r)!
                let eng = engine(home, &r, codes, Int.random(in: 0...2, using: &r))
                var ecus = [eng], zones = Set<String>()
                let list = tp ? LineUnits.vagCAN.filter { $0.zone != "engine" } : vpw ? LineUnits.gmVPW : LineUnits.list(make).filter { u in vag ? u.number != nil : LineUnits.renault.contains { $0.id == u.id } }
                for u in list.shuffled(using: &r) where ecus.count < 8 && (tp || zones.insert(u.zone).inserted) && Int.random(in: 0..<3, using: &r) > 0 {
                    let a: ECUAddress = tp ? .line(u.id, .tp20) : vpw ? .line(u.id, .vpw) : u.number.map { .vagLine($0, unit: u.id) } ?? .line(u.id, u.slow && Bool.random(using: &r) ? .slow : .fast)
                    let e = SimECU(name: u.titleKA, address: a, style: .kwp)
                    let n = Int.random(in: 0...(tp ? 9 : 4), using: &r)
                    // VAG: 5-ნიშნა ნომრები და 16384-დან — P კოდები
                    e.stored = vag ? (0..<n).map { i in SimDTC(String(format: "%05d", i % 3 == 2 ? 16384 + Int.random(in: 0...3, using: &r) * 1024 + Int.random(in: 1...999, using: &r) : Int.random(in: 257...4000, using: &r)), status: [0x22, 0x64, 0xED][i % 3]) }
                        : Scenarios.randomDTC(codes.filter { $0.hasPrefix(prefix(u.zone)) }, n, uds: false, &r).map { var q = $0; if vpw { q.status = [0x02, 0x10, 0x12].randomElement(using: &r)! }; return q }
                    if vag { e.data[[0x1A, 0x9B]] = Array("1K0907379AC 0114 ESP FRONT MK60".utf8) }
                    if tp, s % 3 == 1 { e.needsSession = 0x89 }
                    if !vpw, Int.random(in: 0..<3, using: &r) == 0 { e.pendingFirst = true }
                    ecus.append(e)
                }
                var a = AdapterProfile.all[s % 3]; a.latency = 0
                var plan = FaultPlan()
                switch s % 6 { case 3: plan.dropLinkAtCommands = [60 + s * 23]; case 4: plan.loseFrameRate = 0.04; case 5: plan.corruptRate = 0.04; default: break }
                let strict = s % 6 < 4
                let sim = SimELM(vehicle: SimVehicle(proto: home, ecus: ecus), profile: a, plan: plan, seed: Scenarios.seed(id) ^ 7)
                let e = DiagnosticEngine(link: sim, catalog: cat, timeScale: Scenarios.scale)
                let rep = try await e.fullScan(vehicle: VehicleProfile(make: make, model: model, year: year)) { _ in }
                func text(_ d: SimDTC) -> String { guard let n = Int(d.code) else { return d.code }; let k = n - 16384; return k < 0 ? d.code : "P\(k / 1024)" + String(format: "%03d", k % 1024) }
                for x in ecus.dropFirst() {
                    let want = Set(x.stored.map(text))
                    guard let m = rep.modules.first(where: { $0.address == x.address && $0.reachable }) else { if strict { o.problems.append("ბლოკი \(x.address.label) (\(x.name)) ვერ მოიძებნა") }; continue }
                    let got = Set(m.dtcs.map(\.raw.code))
                    if !got.isSubset(of: want) { o.problems.append("\(x.address.label): ზედმეტი კოდი \(got.subtracting(want))") }
                    if !want.isSubset(of: got), strict || m.health == .ok { o.problems.append("\(x.address.label): დაკარგული კოდი \(want.subtracting(got))") }
                    for d in m.dtcs where !d.info.titleKA.unicodeScalars.contains(where: { (0x10D0...0x10FF).contains($0.value) }) { o.problems.append("\(d.raw.code): სათაური ქართულად არ არის") }
                }
                o.problems += honest(rep, ecus.map(\.address))
                for q in ecus.flatMap(\.received) where ![0x01, 0x02, 0x03, 0x06, 0x07, 0x09, 0x0A, 0x10, 0x17, 0x18, 0x19, 0x1A, 0x21, 0x22, 0x3E].contains(q[0]) { o.problems.append("აკრძალული მოთხოვნა \(q)") }
                if ecus.contains(where: { $0.cleared > 0 }) { o.problems.append("შეცდომები უნებართვოდ წაიშალა") }
                if strict, let x = ecus.dropFirst().first(where: { !$0.stored.isEmpty }), let m = rep.modules.first(where: { $0.address == x.address }) {
                    let left = try await e.clear(m, make: make, confirmed: true)
                    if !left.dtcs.isEmpty || x.cleared == 0 { o.problems.append("\(x.address.label): წაშლა არ შესრულდა") }
                    if ecus.contains(where: { $0 !== x && $0.cleared > 0 }) { o.problems.append("სხვა ბლოკიც წაიშალა") }
                }
                let live = try await e.poll(try await e.saeCommands())
                if strict, live.count < 8 { o.problems.append("ბლოკების შემდეგ ძრავის სენსორები აღარ იკითხება: \(live.count)") }
                o.proto = home.titleKA; o.adapter = a.name; o.modules = rep.reachable.count; o.dtcs = rep.dtcCount; o.commands = sim.commands; o.injected = sim.injected
                await e.disconnect()
            } catch { o.problems.append("გამონაკლისი: \(error)") }
            o.passed = o.problems.isEmpty
            return o
        }
    }
}

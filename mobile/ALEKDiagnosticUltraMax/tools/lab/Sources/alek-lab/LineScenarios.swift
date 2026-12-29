import Foundation
import AlekCore

/// K-Line-ის ცალკეული ბლოკები: ABS, ბალიშები, საჭე და სხვა ძველ მანქანებში. კაბელის კონტაქტები სცენარის ნაწილია.
enum LineScenarios {
    static let group = "K-Line-ის ცალკეული ბლოკები"

    static func jobs(_ cat: Catalog, _ codes: [String]) throws -> [Job] {
        var j: [Job] = []
        for m in try cat.makes() { guard let x = try cat.models(make: m).first else { continue }; for s in 0..<2 { j.append(job(m, x.name, 2005, s, pins: [7, 1, 3], codes)) } }
        for x in ["147", "156", "GT"] {
            for s in 0..<24 { j.append(job("Alfa Romeo", x, 2003 + s % 6, s, pins: [[7], [7, 1], [7, 3], [7, 1, 3]][s % 4], codes)) }
            for s in 0..<24 {
                var q = FaultPlan(); q.lateAtCommands = [10 + s * 6, 60 + s * 5]; q.lateBy = [0.05, 0.1, 0.16, 0.22][s % 4]
                j.append(job("Alfa Romeo", x, 2006, 200 + s, pins: [7, 1, 3], codes, plan: q))
                var p = FaultPlan(); let k = 14 + s * 4
                switch s % 6 { case 0: p.dropLinkAtCommands = [k]; case 1: p.resetAtCommands = [k, k + 30]; case 2: p.silentAtCommands = [k, k + 1]; case 3: p.corruptRate = 0.1; case 4: p.loseFrameRate = 0.1; default: p.busErrorRate = 0.05 }
                j.append(job("Alfa Romeo", x, 2006, 100 + s, pins: [7, 1, 3], codes, plan: p, strict: s % 6 == 0))
            }
        }
        return j
    }

    static func job(_ make: String, _ model: String, _ year: Int, _ s: Int, pins: Set<Int>, _ codes: [String], plan: FaultPlan = FaultPlan(), strict: Bool = true) -> Job {
        let id = "line/\(make)/\(model)/\(s)"
        return Job(id: id, group: group) { cat in
            var o = Extra.blank(id, group, make, model, year), r = SeededRNG(Scenarios.seed(id))
            do {
                let fiat = ["Alfa Romeo", "Fiat", "Lancia", "Abarth", "Maserati"].contains(make)
                var homes: [OBDProtocol] = [.kwpFast, .kwpSlow, .iso9141]; if fiat { homes.append(.can11_500) }
                let home = homes.randomElement(using: &r)!
                let eng = SimECU(name: "ძრავა", address: home.isCAN ? ECUAddress(req: 0x7E0, resp: 0x7E8) : ECUAddress(req: 0x10, resp: 0x10), style: .kwp, obd: true)
                eng.pids = SimBuilder.enginePIDs(diesel: Bool.random(using: &r), &r); eng.pids[0x0C] = [0, 0]
                // VW-ის ჯგუფი: ქარხნული სია ათობითი ნომრებითაა; ერთ მესამედში ბლოკი SAE-ს კოდებს იძლევა
                let vag = Catalog.vagOwn.contains(make)
                eng.vagNumbers = vag && Int.random(in: 0..<3, using: &r) > 0
                eng.stored = Scenarios.randomDTC(codes.filter { $0.hasPrefix("P0") && (!vag || $0.dropFirst(2).allSatisfy(\.isNumber)) }, Int.random(in: 0...3, using: &r), uds: false, &r).map { var q = $0; q.status = 0x6B; return q }
                // ზოგი კოდი მხოლოდ ქარხნულ სიაშია, ბლოკი კი მას ერთი რომელიმე გზით იძლევა ან საერთოდ არ იძლევა
                var ways: Set<ECUAddress.Line> = [.home, .fast, .slow]
                if !home.isCAN {
                    let known = Set(eng.stored.map(\.code))
                    eng.factory = Scenarios.randomDTC(codes.filter { $0.hasPrefix("P") && !known.contains($0) && (!vag || $0.dropFirst(1).allSatisfy(\.isNumber)) }, Int.random(in: 0...2, using: &r), uds: false, &r).map { var q = $0; q.status = [0x22, 0x61, 0xE4].randomElement(using: &r)!; return q }
                    ways = [[.home, .fast, .slow], home == .iso9141 ? [.slow] : [.home], [.fast], [.slow], []].randomElement(using: &r)!
                    eng.ways = ways; if vag { eng.slowID = 1 }
                }
                var ecus = [eng], zones = Set<String>()
                // მარკის საკუთარ სიაში იგივე მისამართი სხვა ბლოკია (Renault-ის 29 კლიმატია): ასეთი ABS იქ არ არსებობს
                let units = LineUnits.list(make)
                for u in LineUnits.common.shuffled(using: &r) where units.contains(where: { $0.id == u.id && $0.zone == u.zone }) && Bool.random(using: &r) && zones.insert(u.zone).inserted {
                    let e = SimECU(name: u.titleKA, address: .line(u.id, u.slow && Bool.random(using: &r) ? .slow : .fast), style: .kwp)
                    e.pin = u.zone == "brakes" ? 1 : u.zone == "airbag" ? 3 : 7
                    let pre = u.zone == "brakes" || u.zone == "steering" ? "C" : u.zone == "transmission" ? "P0" : "B"
                    e.stored = Scenarios.randomDTC(codes.filter { $0.hasPrefix(pre) }, Int.random(in: 0...4, using: &r), uds: false, &r)
                    if Int.random(in: 0..<4, using: &r) == 0 { e.needsSession = 0x81 }
                    if Int.random(in: 0..<4, using: &r) == 0 { e.pendingFirst = true }
                    ecus.append(e)
                }
                var a = AdapterProfile.all[s % 3]; a.latency = 0; a.pins = pins
                let v = SimVehicle(proto: home, ecus: ecus), sim = SimELM(vehicle: v, profile: a, plan: plan, seed: Scenarios.seed(id) ^ 5)
                let e = DiagnosticEngine(link: sim, catalog: cat, timeScale: Scenarios.scale)
                let rep = try await e.fullScan(vehicle: VehicleProfile(make: make, model: model, year: year)) { _ in }
                for x in ecus {
                    let want = Set((x.stored + x.pending + (ways.isEmpty ? [] : x.factory)).map(\.code)), wired = x.address.line == nil || pins.contains(x.pin)
                    let m = rep.modules.first { $0.address == x.address && $0.reachable }
                    if let m {
                        if !wired { o.problems.append("შეუერთებელი ბლოკი \(x.address.label) „პასუხობს“") }
                        let got = Set(m.dtcs.map(\.raw.code))
                        if !got.isSubset(of: want) { o.problems.append("\(x.address.label): ზედმეტი კოდი \(got.subtracting(want))") }
                        if !want.isSubset(of: got), strict || m.health == .ok { o.problems.append("\(x.address.label): დაკარგული კოდი \(want.subtracting(got))") }
                    } else {
                        if strict, wired { o.problems.append("ბლოკი \(x.address.label) ვერ მოიძებნა") }
                        let z = LineUnits.common.first { UInt32($0.id) == x.address.req }?.zone ?? "engine"
                        if ["brakes", "airbag"].contains(z), !rep.unchecked.contains(where: { $0.zone == z && !$0.noteKA.isEmpty }) { o.problems.append("\(x.address.label): შეუმოწმებელი ბლოკი ანგარიშში არ ჩანს") }
                        if rep.overall == .ok { o.problems.append("ABS ან ბალიშები არ შემოწმდა, საერთო შედეგი კი მწვანეა") }
                    }
                }
                if strict, !home.isCAN, let m = rep.modules.first(where: { $0.address == eng.address }) {
                    if (m.factoryUnread == true) != ways.isEmpty { o.problems.append("ქარხნული სია: \(ways.isEmpty ? "ვერ წაიკითხა და ანგარიში ამას არ ამბობს" : "წაიკითხა, ანგარიში კი უარყოფს")") }
                    if ways.isEmpty, !Diagnosis(rep).missing.contains(where: { $0.contains("ქარხნული") }) { o.problems.append("დასკვნა არ ამბობს, რომ ქარხნული სია აკლია") }
                }
                for m in rep.modules where m.reachable && !ecus.contains(where: { $0.address == m.address || $0.address.line == nil && $0.address.req == m.address.req }) { o.problems.append("არარსებული ბლოკი \(m.address.label)") }
                let live = try await e.poll(try await e.saeCommands())
                if strict, live.count < 8 { o.problems.append("ბლოკების შემდეგ ძრავის სენსორები აღარ იკითხება: \(live.count)") }
                for q in ecus.flatMap(\.received) where ![0x01, 0x02, 0x03, 0x06, 0x07, 0x09, 0x0A, 0x10, 0x17, 0x18, 0x19, 0x1A, 0x21, 0x22, 0x3E].contains(q[0]) || q[0] == 0x10 && q != [0x10, 0x81] && !home.isCAN { o.problems.append("აკრძალული მოთხოვნა \(q)") }
                if ecus.contains(where: { $0.cleared > 0 }) { o.problems.append("შეცდომები უნებართვოდ წაიშალა") }
                o.proto = home.titleKA; o.adapter = a.name; o.modules = rep.reachable.count; o.dtcs = rep.dtcCount; o.commands = sim.commands; o.injected = sim.injected
                await e.disconnect()
            } catch { o.problems.append("გამონაკლისი: \(error)") }
            o.passed = o.problems.isEmpty
            return o
        }
    }

    /// ნამდვილი ELM327-ის K-Line ჩანაწერი: „>მოთხოვნა“ და პასუხი საკონტროლო ჯამით
    static func log(_ file: String) throws {
        let l = String(decoding: try Data(contentsOf: URL(fileURLWithPath: file)), as: UTF8.self).split(whereSeparator: { $0.isNewline }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var n = 0, ok = 0
        for (q, a) in zip(l, l.dropFirst()) where q.hasPrefix(">") && !q.contains("AT") && !a.hasPrefix(">") {
            let req = stride(from: 1, to: q.count - 1, by: 2).compactMap { UInt8(String(Array(q)[$0...($0 + 1)]), radix: 16) }
            let b = a.split(separator: " ").compactMap { UInt8($0, radix: 16) }
            guard let s = req.first, b.count > 4 else { continue }
            n += 1
            // მოსალოდნელი მნიშვნელობა ჩანაწერიდან პირდაპირ: სათაური 3 ბაიტი, ბოლოში ჯამი
            let r = ResponseParser.parse(a, proto: .kwpFast).messages
            if r.count == 1, r[0].complete, r[0].source == UInt32(b[2]), r[0].payload == Array(b[3..<(b.count - 1)]), r[0].payload[0] == s + 0x40 { ok += 1 } else { print("✗", q, a) }
        }
        print("K-Line ჩანაწერი \(ok)/\(n)")
    }
}

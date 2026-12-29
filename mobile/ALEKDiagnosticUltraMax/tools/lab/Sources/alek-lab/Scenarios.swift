import Foundation
import AlekCore

/// ვირტუალურ ავტომობილებზე სრული დიაგნოსტიკის სცენარები.
/// სიმართლე (truth) იწერება ვირტუალურ ავტომობილში; ძრავა მხოლოდ ELM327-ის ტექსტურ პასუხებს ხედავს.
struct Outcome: Codable {
    var id: String, group: String, make: String, model: String, year: Int?, adapter: String, proto: String
    var faults: String, passed: Bool, problems: [String], modules: Int, dtcs: Int, commands: Int, injected: Int
}

struct Truth { var dtc: [ECUAddress: Set<String>]; var vin: String? }

enum Check {
    /// strict: ყველაფერი ზუსტად უნდა დაემთხვეს. არა strict (დაზიანებული ხაზი): დაუშვებელია მხოლოდ ტყუილი — ზედმეტი კოდი ან მცდარი მწვანე.
    static func scan(_ r: ScanReport, _ t: Truth, strict: Bool, visible: Set<ECUAddress>) -> [String] {
        var p: [String] = []
        for (a, want) in t.dtc {
            let m = r.modules.first { $0.address == a } ?? r.modules.first { $0.address.req == a.req && $0.address.ext == a.ext || r.proto.isCAN == false && $0.address.req == a.req }
            guard let m, m.reachable else {
                if strict, visible.contains(a) { p.append("ბლოკი \(a.label) ვერ მოიძებნა") }
                if let m, m.health != .unknown { p.append("მიუწვდომელი ბლოკი \(a.label) ფერადია: \(m.health)") }
                continue
            }
            let got = Set(m.dtcs.map(\.raw.full))
            // დაზიანებულ ხაზზე UDS სია შეიძლება ვერ წაიკითხოს და კოდი OBD-დან მოვიდეს, ქვეტიპის გარეშე: კოდი მაინც სწორია
            let base = Set(want.map { String($0.prefix(5)) })
            let extra = got.subtracting(want).filter { strict || $0.count > 5 || !base.contains($0) }, miss = want.subtracting(got).filter { strict || !got.contains(String($0.prefix(5))) }
            if !extra.isEmpty { p.append("\(a.label): ზედმეტი კოდი \(extra.sorted())") }
            if !miss.isEmpty {
                if strict { p.append("\(a.label): დაკარგული კოდი \(miss.sorted())") } else if m.health == .ok { p.append("\(a.label): მცდარი მწვანე, დაიკარგა \(miss.sorted())") }
            }
            if want.isEmpty, m.dtcRead, m.health != .ok { p.append("\(a.label): სუფთა ბლოკი არ არის მწვანე") }
            if !m.dtcRead, m.dtcs.isEmpty, m.health != .unknown { p.append("\(a.label): წაუკითხავი ბლოკი არ არის ნაცრისფერი") }
            for d in m.dtcs {
                if d.info.titleKA.isEmpty { p.append("\(d.raw.code): სათაური ცარიელია") }
                if !d.info.titleKA.unicodeScalars.contains(where: { (0x10D0...0x10FF).contains($0.value) }) { p.append("\(d.raw.code): სათაური ქართულად არ არის") }
            }
        }
        for m in r.modules where m.reachable && !t.dtc.keys.contains(where: { $0.req == m.address.req && $0.ext == m.address.ext }) { p.append("არარსებული ბლოკი \(m.address.label)") }
        if let v = t.vin { if r.vin?.text != v, strict || r.vin != nil { p.append("VIN \(r.vin?.text ?? "-") ≠ \(v)") } }
        return p
    }
}

struct Job { let id: String; let group: String; let run: @Sendable (Catalog) async -> Outcome }

enum Scenarios {
    static let scale = 0.02

    static func seed(_ s: String) -> UInt64 { s.utf8.reduce(1469598103934665603) { ($0 ^ UInt64($1)) &* 1099511628211 } }

    static func randomDTC(_ codes: [String], _ n: Int, uds: Bool, _ r: inout SeededRNG) -> [SimDTC] {
        var seen = Set<String>()
        return (0..<n).compactMap { _ in
            let c = codes.randomElement(using: &r)!
            guard seen.insert(c).inserted else { return nil }
            return SimDTC(c, ftb: uds ? [0x00, 0x11, 0x12, 0x13, 0x16, 0x1C, 0x29, 0x62, 0x87].randomElement(using: &r)! : 0, status: uds ? [0x09, 0x2F, 0x08, 0x0B].randomElement(using: &r)! : 0x61)
        }
    }

    static func full(_ d: SimDTC, _ s: SimECU.Style) -> String { s == .kwp || d.ftb == 0 ? d.code : d.code + String(format: "-%02X", Int(d.ftb)) }

    static func truth(_ v: SimVehicle, vin: String?) -> Truth {
        var t: [ECUAddress: Set<String>] = [:]
        for e in v.ecus {
            var s = Set((e.stored + e.pending).map { full($0, e.style == .obdOnly ? .kwp : e.style) })
            s.formUnion(e.permanent.map(\.code))
            t[e.address] = s
        }
        return Truth(dtc: t, vin: vin)
    }

    /// ავტომობილი, რომლის ბლოკები ზუსტად ბაზის მისამართებზეა
    static func build(_ cat: Catalog, make: String, model: String, year: Int?, codes: [String], rng r: inout SeededRNG, is29 force29: Bool? = nil) throws -> (SimVehicle, String?, [ECUCandidate]) {
        let y = year ?? 2015
        var proto: OBDProtocol = .can11_500
        if y < 2004 { proto = [.iso9141, .kwpSlow, .kwpFast, .j1850vpw, .j1850pwm].randomElement(using: &r)! } else if y < 2008 { proto = [.kwpFast, .can11_500, .iso9141, .can11_250].randomElement(using: &r)! }
        let c29 = try cat.candidates(make: make, model: model, year: year, is29: true).filter { $0.source == "OBDb" && $0.address.is29 }
        if y >= 2008, force29 ?? (c29.contains { $0.address.req == 0x18DA10F1 }) { proto = .can29_500 }
        let is29 = proto.is29bit
        let vin = SimBuilder.wmi(make: make).map { SimBuilder.vin(wmi: $0, &r) } ?? SimBuilder.vin(wmi: "WVW", &r)
        let eng = SimECU(name: "ძრავა", address: proto.isCAN ? (is29 ? ECUAddress(req: 0x18DA10F1, resp: 0x18DAF110) : ECUAddress(req: 0x7E0, resp: 0x7E8)) : ECUAddress(req: 0x10, resp: 0x10), style: proto.isCAN ? [.uds, .uds, .obdOnly, .kwp].randomElement(using: &r)! : .obdOnly, obd: true)
        eng.pids = SimBuilder.enginePIDs(diesel: Bool.random(using: &r), &r)
        eng.info = [2: SimBuilder.infoVIN(vin), 4: [1] + Array("CAL\(Int.random(in: 1000000...9999999, using: &r))".utf8) + [UInt8](repeating: 0, count: 6)]
        let p = codes.filter { $0.hasPrefix("P0") || $0.hasPrefix("P2") }
        eng.stored = randomDTC(p, Int.random(in: 0...5, using: &r), uds: eng.style == .uds, &r)
        if eng.style != .uds { eng.pending = randomDTC(p, Int.random(in: 0...1, using: &r), uds: false, &r).filter { x in !eng.stored.contains { $0.code == x.code } } } else {
            eng.pending = randomDTC(p, Int.random(in: 0...1, using: &r), uds: true, &r).filter { x in !eng.stored.contains { $0.code == x.code } }.map { var q = $0; q.status = 0x04; return q }
        }
        eng.stored = eng.stored.map { var q = $0; if eng.style == .obdOnly || eng.style == .uds { q.status |= 0x08 }; if eng.style == .kwp { q.status = 0x6B }; return q }
        eng.monitors = [0x21: [0x21, 0x80, 0x24, 0, 90, 0, 20, 0, 255]]
        var ecus = [eng]
        guard proto.isCAN else { return (SimVehicle(proto: proto, ecus: ecus), vin, []) }
        let cand = try cat.candidates(make: make, model: model, year: year, is29: is29)
        var used: Set<String> = [eng.address.label, "7E0", "18DA10F1"]
        for c in cand.shuffled(using: &r) where ecus.count < 9 && (c.address.is29 == is29 || c.source != "ზოგადი" && (!c.quiet || y >= 2018)) {
            guard c.address.resp != nil, used.insert(c.address.label).inserted, !ecus.contains(where: { $0.address.resp == c.address.resp && c.address.ext == nil }) else { continue }
            let st: SimECU.Style = c.protos.first == .gmlan ? .gmlan : c.protos.contains(.uds) && (c.protos.first == .uds || Bool.random(using: &r)) ? .uds : .kwp
            let e = SimECU(name: c.titleKA, address: c.address, style: st)
            let pool: [String]
            switch c.zone { case "brakes", "steering", "suspension": pool = codes.filter { $0.hasPrefix("C") }; case "engine", "transmission", "battery": pool = p; default: pool = codes.filter { $0.hasPrefix("B") || $0.hasPrefix("U") } }
            e.stored = randomDTC(pool, Int.random(in: 0...4, using: &r), uds: st != .kwp, &r)
            if st == .gmlan { e.stored = e.stored.map { var q = $0; q.status = [0x12, 0x10].randomElement(using: &r)!; return q } }
            if Int.random(in: 0..<4, using: &r) == 0, st != .gmlan { e.needsSession = st == .uds ? 0x03 : 0xC0 }
            if Int.random(in: 0..<6, using: &r) == 0 { e.pendingFirst = true }
            e.data[[0x22, 0xF1, 0x87]] = Array("AB12345678".utf8)
            ecus.append(e)
        }
        return (SimVehicle(proto: proto, ecus: ecus), vin, cand)
    }

    /// რომელ ბლოკს დაინახავს ეს ადაპტერი: შეზღუდული კლონი ზოგ მისამართს ვერ აგზავნის
    static func visible(_ v: SimVehicle, _ a: AdapterProfile) -> Set<ECUAddress> {
        Set(v.ecus.filter { e in
            if e.obd { return true }
            if a.unsupported.contains("ATSH") { return false }
            if e.address.ext != nil, a.unsupported.contains("ATCEA") { return false }
            if e.address.is29, e.address.req >> 24 != 0x18, a.unsupported.contains("ATCP") { return false }
            if e.style == .gmlan, a.unsupported.contains("ATCAF") { return false }
            return true
        }.map(\.address))
    }
    /// მრავალკადრიანი პასუხი სრულად მოვა მხოლოდ Flow Control-ის სწორი მისამართით
    static func multiframe(_ v: SimVehicle, _ a: AdapterProfile, _ e: SimECU) -> Bool { !a.unsupported.contains("ATFCS") || (0x7E0...0x7E7).contains(e.address.req) || e.address.req & 0xFFFF00FF == 0x18DA00F1 }

    static func scan(id: String, group: String, make: String, model: String, year: Int?, adapter: AdapterProfile, plan: FaultPlan = FaultPlan(), strict: Bool = true, blankProfile: Bool = false,
                     expectDrop: Bool = false, codes: [String], prepare: (@Sendable (SimVehicle, inout SeededRNG) -> Void)? = nil, verify: (@Sendable (ScanReport, SimVehicle) -> [String])? = nil) -> Job {
        Job(id: id, group: group) { cat in
            var r = SeededRNG(seed(id))
            var o = Outcome(id: id, group: group, make: make, model: model, year: year, adapter: adapter.name, proto: "", faults: "", passed: false, problems: [], modules: 0, dtcs: 0, commands: 0, injected: 0)
            do {
                let (v, vin, _) = try build(cat, make: make, model: model, year: year, codes: codes, rng: &r)
                prepare?(v, &r)
                var ad = adapter; ad.latency = 0
                let sim = SimELM(vehicle: v, profile: ad, plan: plan, seed: seed(id) ^ 77)
                let e = DiagnosticEngine(link: sim, catalog: cat, timeScale: scale)
                var t = truth(v, vin: vin)
                // უცნობი მისამართიდან მრავალკადრიანი VIN ტექნიკურად ვერ მოვა: ანგარიშში ის უნდა აკლდეს და არა მცდარი იყოს
                let noVIN = v.ecus[0].address.isFunctional; if noVIN { t.vin = nil }
                // თუ ადაპტერი Flow Control-ს ვერ აყენებს, გრძელი სია ვერ წაიკითხება: ბლოკი ნაცრისფერი უნდა იყოს, არა მწვანე
                var strictHere = strict
                if v.ecus.contains(where: { !multiframe(v, ad, $0) }) { strictHere = false }
                o.proto = v.proto.titleKA
                do {
                    let rep = try await e.fullScan(vehicle: VehicleProfile(make: blankProfile ? "" : make, model: blankProfile ? "" : model, year: blankProfile ? nil : year)) { _ in }
                    let vis = visible(v, ad)
                    if blankProfile { for a in t.dtc.keys where !(0x7E0...0x7E7).contains(a.req) && !v.ecus.contains(where: { $0.address == a && $0.obd }) { t.dtc[a] = nil } }
                    o.problems = Check.scan(rep, t, strict: strictHere, visible: blankProfile ? [] : vis).filter { !(blankProfile && $0.hasPrefix("არარსებული")) }
                    if !v.ecus.contains(where: { $0.received.contains { q in ![0x01, 0x02, 0x03, 0x06, 0x07, 0x09, 0x0A, 0x10, 0x17, 0x18, 0x19, 0x1A, 0x21, 0x22, 0x3E, 0xA9].contains(q[0]) } }) {} else { o.problems.append("გაიგზავნა არაწამკითხველი სერვისი") }
                    if v.ecus.contains(where: { $0.cleared > 0 }) { o.problems.append("შეცდომები უნებართვოდ წაიშალა") }
                    if !rep.simulation { o.problems.append("სიმულაცია არ არის მონიშნული") }
                    if !plan.dropLinkAtCommands.isEmpty, sim.commands > (plan.dropLinkAtCommands.min() ?? 0), rep.reconnects == 0, !expectDrop { o.problems.append("კავშირის აღდგენა არ დაფიქსირდა") }
                    if expectDrop { o.problems.append("მოსალოდნელი იყო კავშირის საბოლოო დაკარგვა") }
                    if noVIN, let x = rep.vin { o.problems.append("მოულოდნელი VIN \(x.text)") }
                    o.problems += verify?(rep, v) ?? []
                    o.modules = rep.reachable.count; o.dtcs = rep.dtcCount
                } catch let f as ELMFault where f == .linkClosed && expectDrop {}
                o.commands = sim.commands; o.injected = sim.injected
                await e.disconnect()
            } catch { o.problems.append("გამონაკლისი: \(error)") }
            o.passed = o.problems.isEmpty
            return o
        }
    }

    // MARK: სია

    static func all(_ cat: Catalog, recordings: String?) throws -> [Job] {
        var j: [Job] = []
        let codes = try cat.core.query("select code from dtc order by code") { $0.text(0) }
        let ad = AdapterProfile.all
        func years(_ a: Int?, _ b: Int?) -> [Int] { let x = max(a ?? 2008, 1996), y = min(b ?? 2025, 2026); return x >= y ? [x] : [x, (x + y) / 2, y] }

        // 1. ყველა მარკა და მოდელი, თაობის დასაწყისი/შუა/ბოლო
        for m in try cat.makes() {
            for x in try cat.models(make: m) {
                for y in Array(Set(years(x.y0, x.y1))).sorted() { j.append(scan(id: "model/\(m)/\(x.name)/\(y)", group: "მოდელები", make: m, model: x.name, year: y, adapter: ad[Int(seed(m + x.name) % 3)], codes: codes)) }
            }
        }
        j += DiagnosisScenarios.jobs()
        // 2. ყველა ადაპტერი ყველა მარკაზე
        for m in try cat.makes() { let ms = try cat.models(make: m); guard let x = ms.max(by: { ($0.y1 ?? 0) < ($1.y1 ?? 0) }) else { continue }
            for a in ad { j.append(scan(id: "adapter/\(m)/\(a.name)", group: "ადაპტერები", make: m, model: x.name, year: max(2009, min(x.y1 ?? 2016, 2024)), adapter: a, codes: codes)) } }
        // 3. PSA/Opel/DS: ყოველი ბლოკის ვარიანტი უნდა ამოიცნოს ნომრით
        j += try psa(cat)
        // 4. ხაზის დაზიანება
        let focus = [("Alfa Romeo", "Giulia", 2018), ("Alfa Romeo", "MiTo", 2012), ("smart", "ForTwo", 2016), ("Peugeot", "308", 2015), ("Citroën", "C4", 2012), ("DS", "DS3", 2017), ("Opel", "Corsa", 2021), ("Opel", "Astra", 2012), ("BMW", "3 Series", 2016), ("Volkswagen", "Golf", 2017), ("Toyota", "RAV4", 2019), ("Ford", "Focus", 2015), ("Renault", "Clio", 2018), ("Hyundai", "Ioniq 5", 2022), ("Chevrolet", "Cruze", 2014)]
        for (m, x, y) in focus {
            for s in 0..<12 {
                var p = FaultPlan(); p.dropLinkAtCommands = [12 + s * 9]
                j.append(scan(id: "drop/\(m)/\(x)/\(s)", group: "კავშირის გათიშვა და აღდგენა", make: m, model: x, year: y, adapter: ad[s % 3], plan: p, codes: codes))
                p = FaultPlan(); p.dropLinkAtCommands = [20 + s * 5]; p.failOpens = 2
                j.append(scan(id: "drop2/\(m)/\(x)/\(s)", group: "კავშირის გათიშვა და აღდგენა", make: m, model: x, year: y, adapter: ad[s % 3], plan: p, codes: codes))
                p = FaultPlan(); p.dropLinkAtCommands = [15 + s * 3]; p.failOpens = 99
                j.append(scan(id: "lost/\(m)/\(x)/\(s)", group: "კავშირის საბოლოო დაკარგვა", make: m, model: x, year: y, adapter: ad[s % 3], plan: p, expectDrop: true, codes: codes))
                p = FaultPlan(); p.corruptRate = 0.02 + 0.03 * Double(s % 6)
                j.append(scan(id: "corrupt/\(m)/\(x)/\(s)", group: "დაზიანებული მონაცემები", make: m, model: x, year: y, adapter: ad[s % 3], plan: p, strict: false, codes: codes))
                p = FaultPlan(); p.loseFrameRate = 0.02 + 0.03 * Double(s % 6)
                j.append(scan(id: "lose/\(m)/\(x)/\(s)", group: "არასრული მონაცემები", make: m, model: x, year: y, adapter: ad[s % 3], plan: p, strict: false, codes: codes))
                p = FaultPlan(); p.duplicateRate = 0.1
                j.append(scan(id: "dup/\(m)/\(x)/\(s)", group: "გამეორებული კადრები", make: m, model: x, year: y, adapter: ad[s % 3], plan: p, strict: false, codes: codes))
                p = FaultPlan(); p.busErrorRate = 0.02 + 0.02 * Double(s % 5)
                j.append(scan(id: "bus/\(m)/\(x)/\(s)", group: "სალტის შეცდომები", make: m, model: x, year: y, adapter: ad[s % 3], plan: p, strict: false, codes: codes))
                p = FaultPlan(); p.resetAtCommands = [25 + s * 7, 60 + s * 11]
                j.append(scan(id: "reset/\(m)/\(x)/\(s)", group: "ადაპტერის გადატვირთვა", make: m, model: x, year: y, adapter: ad[s % 3], plan: p, strict: false, codes: codes))
                p = FaultPlan(); p.silentAtCommands = [30 + s * 7, 31 + s * 7, 90 + s]
                j.append(scan(id: "silent/\(m)/\(x)/\(s)", group: "ადაპტერი დუმს", make: m, model: x, year: y, adapter: ad[s % 3], plan: p, strict: false, codes: codes))
                p = FaultPlan(); p.lateAtCommands = [12 + s * 8, 13 + s * 8, 70 + s * 9]; p.lateBy = [0.05, 0.1, 0.16, 0.22][s % 4]
                j.append(scan(id: "late/\(m)/\(x)/\(s)", group: "დაგვიანებული პასუხი", make: m, model: x, year: y, adapter: ad[s % 3], plan: p, codes: codes))
                p = FaultPlan(); p.hangAtCommands = [18 + s * 23]
                j.append(scan(id: "hang/\(m)/\(x)/\(s)", group: "ადაპტერი გაიჭედა", make: m, model: x, year: y, adapter: ad[s % 3], plan: p, codes: codes))
            }
            for s in 0..<6 { j.append(scan(id: "blank/\(m)/\(x)/\(s)", group: "ავტომობილი არჩეული არ არის", make: m, model: x, year: y, adapter: ad[s % 3], blankProfile: true, codes: codes)) }
        }
        // ბლოკი პირად მისამართზე დუმს და მხოლოდ საერთო მოთხოვნას პასუხობს; „odd“: მისამართიც 7E8–7EF დიაპაზონს სცდება
        for m in try cat.makes() {
            guard let x = try cat.models(make: m).first else { continue }
            let y = max(2010, min(x.y1 ?? 2016, 2024))
            for odd in [false, true] {
                var a = AdapterProfile.genuine15; a.openFilter = odd
                j.append(scan(id: "shared/\(m)/\(odd ? "odd" : "std")", group: "ბლოკი მხოლოდ საერთო მოთხოვნას პასუხობს", make: m, model: x.name, year: y, adapter: a, codes: codes, prepare: { v, _ in
                    let e = v.ecus[0]; e.style = .obdOnly; e.needsSession = nil; e.functionalOnly = true
                    e.stored = [SimDTC("P0299", status: 0x0F)]; e.pending = []
                    if odd, v.proto.isCAN, !v.proto.is29bit { e.address = ECUAddress(req: 0x7DF, resp: 0x7E7) }
                }))
            }
        }
        // 5. ყველა DTC კოდი ერთხელ მაინც გადის მთელ გზას
        for (i, c) in stride(from: 0, to: codes.count, by: 12).enumerated() {
            let part = Array(codes[c..<min(c + 12, codes.count)])
            j.append(scan(id: "dtc/\(i)", group: "ყველა შეცდომის კოდი", make: "Fiat", model: "Tipo", year: 2018, adapter: ad[i % 3], codes: codes, prepare: { v, _ in
                let e = v.ecus[0]; e.style = i % 2 == 0 ? .uds : .obdOnly; e.pending = []; e.needsSession = nil; e.stored = part.map { SimDTC($0, status: 0x0F) }
            }))
        }
        j += try clearing(cat, codes)
        j += try Extra.jobs(cat, codes)
        j += try LineScenarios.jobs(cat, codes)
        j += try NetScenarios.jobs(cat, codes)
        if let recordings { j += try Replay.jobs(cat, recordings) }
        j += controls(codes)
        return j
    }

    static func psa(_ cat: Catalog) throws -> [Job] {
        var j: [Job] = []
        let cars = try cat.allPSACars()
        for (car, brand) in cars {
            j.append(Job(id: "psa-car/\(brand)/\(car.name)/\(car.id)", group: "PSA/Opel/DS ავტომობილები") { cat in
                await psaRun(cat, id: "psa-car/\(car.id)", group: "PSA/Opel/DS ავტომობილები", brand: brand, car: car, only: nil)
            })
        }
        // ყოველი ECU პროფილი ცალკე
        var seen = Set<Int>()
        for (car, brand) in cars {
            for c in try cat.psaCandidates(cars: [car]) { for i in c.psaIDs where seen.insert(i).inserted {
                j.append(Job(id: "psa-ecu/\(i)", group: "PSA/Opel/DS ბლოკის ვარიანტები") { cat in await psaRun(cat, id: "psa-ecu/\(i)", group: "PSA/Opel/DS ბლოკის ვარიანტები", brand: brand, car: car, only: i) })
            } }
        }
        return j
    }

    static func psaRun(_ cat: Catalog, id: String, group: String, brand: String, car: Catalog.PSACar, only: Int?) async -> Outcome {
        var r = SeededRNG(seed(id))
        var o = Outcome(id: id, group: group, make: brand, model: car.name, year: car.y0, adapter: "ELM327 v1.5", proto: "", faults: "", passed: false, problems: [], modules: 0, dtcs: 0, commands: 0, injected: 0)
        do {
            var ecus: [SimECU] = [], idents: [ECUAddress: Set<Int>] = [:]
            let cand = try cat.psaCandidates(cars: [car])
            for c in cand where !c.address.is29 {
                let all = c.psaIDs + c.psaGuess, ids = only.map { [$0] } ?? all
                guard let first = ids.first, all.contains(first), !ecus.contains(where: { $0.address.req == c.address.req || $0.address.resp == c.address.resp }) else { continue }
                let pick = ids.randomElement(using: &r)!
                let ident = try cat.psaIdents([pick]).first
                let protoRow = try cat.core.query("select proto from psa_addr where ecu=? and req=?", [.int(pick), .int(Int(c.address.req))]) { $0.text(0) }
                let e = SimECU(name: c.titleKA, address: c.address, style: protoRow.count == 1 ? (protoRow[0] == "UDS" ? .uds : .kwp) : ident?.ident.count == 3 ? .uds : .kwp)
                if let ident, let part = try cat.core.query("select part from psa_part where ecu=? order by part", [.int(pick)], { $0.text(0) }).filter({ $0.count == ident.pos.count * 2 }).randomElement(using: &r) {
                    SimBuilder.fill(e, ident: ident, part: part)
                    idents[c.address] = Set(try cat.core.query("select ecu from psa_part where part=?", [.text(part)]) { $0.int(0) })
                }
                e.stored = try SimBuilder.codes(cat, pick, Int.random(in: 0...6, using: &r), &r).map { var q = $0; if e.style == .uds && q.status == 0x61 { q.status = 0x09 }; if e.style == .kwp { q.status = 0x61 }; return q }
                if Int.random(in: 0..<3, using: &r) == 0 { e.needsSession = e.style == .uds ? 0x03 : 0xC0 }
                ecus.append(e)
            }
            // დამოუკიდებლად კანდიდატების სიისგან: ყოველი კვანძი, რომელიც წყაროს ამ მანქანაში და ამ მისამართზე უწერია, უნდა მოიძებნოს
            if only == nil {
                for (q, p, ka) in try cat.core.query("select d.req,d.resp,d.ka from psa_node n join psa_diag d on d.node=n.node and d.arch=? where n.car=? order by d.node", [.text(car.arch), .int(car.id)], { x in (UInt32(x.int(0)!), UInt32(x.int(1)!), x.str(2)) })
                where !ecus.contains(where: { $0.address.req == q || $0.address.resp == p }) {
                    let e = SimECU(name: ka, address: ECUAddress(req: q, resp: p), style: Bool.random(using: &r) ? .uds : .kwp)
                    e.stored = [SimDTC(["U1003", "U1213", "C1380", "B1003"].randomElement(using: &r)!, status: e.style == .uds ? 0x09 : 0x61)]
                    ecus.append(e)
                }
            }
            let v = SimVehicle(proto: .can11_500, ecus: ecus)
            if ecus.isEmpty { o.problems = ["ავტომობილს 11-ბიტიანი ბლოკი არ აქვს"]; o.passed = cand.isEmpty || cand.allSatisfy { $0.address.is29 }; if o.passed { o.problems = []; o.faults = "მხოლოდ 29-ბიტიანი ან უცნობი მისამართები" }; return o }
            let sim = SimELM(vehicle: v, seed: seed(id))
            let e = DiagnosticEngine(link: sim, catalog: cat, timeScale: scale)
            let rep = try await e.fullScan(vehicle: VehicleProfile(make: brand, model: car.name, year: car.y0)) { _ in }
            o.problems = Check.scan(rep, truth(v, vin: nil), strict: true, visible: Set(ecus.map(\.address)))
            for (a, want) in idents {
                guard let m = rep.modules.first(where: { $0.address == a }) else { continue }
                if let g = m.psaECU { if !want.contains(g) { o.problems.append("\(a.label): ბლოკი არასწორად ამოიცნო (\(g) ≠ \(want))") } } else { o.problems.append("\(a.label): ბლოკის ვარიანტი ვერ ამოიცნო") }
            }
            o.proto = v.proto.titleKA; o.modules = rep.reachable.count; o.dtcs = rep.dtcCount; o.commands = sim.commands
            await e.disconnect()
        } catch { o.problems.append("გამონაკლისი: \(error)") }
        o.passed = o.problems.isEmpty
        return o
    }

    /// უარყოფითი კონტროლი: სწორ ანგარიშს განზრახ ვაფუჭებთ. სცენარი გადის მხოლოდ მაშინ, თუ შემოწმებამ შეცდომა დაიჭირა.
    static func controls(_ codes: [String]) -> [Job] {
        let kinds = ["დაკარგული კოდი", "ზედმეტი კოდი", "სხვა კოდი", "მცდარი მწვანე", "დაკარგული ბლოკი", "არარსებული ბლოკი", "სხვა VIN", "ინგლისური სათაური"]
        return (0..<240).map { (n: Int) -> Job in
            let kind = kinds[n % kinds.count]
            return Job(id: "control/\(n)", group: "უარყოფითი კონტროლი") { cat in
                var r = SeededRNG(UInt64(n) + 9001)
                var o = Outcome(id: "control/\(n)", group: "უარყოფითი კონტროლი", make: "Alfa Romeo", model: "Giulia", year: 2018, adapter: "ELM327 v1.5", proto: "", faults: kind, passed: false, problems: [], modules: 0, dtcs: 0, commands: 0, injected: 0)
                do {
                    let (v, vin, _) = try build(cat, make: "Alfa Romeo", model: "Giulia", year: 2018, codes: codes, rng: &r)
                    v.ecus[0].stored = [SimDTC("P0171", status: 0x6F), SimDTC("P0420", status: 0x6F)]
                    let e = DiagnosticEngine(link: SimELM(vehicle: v), catalog: cat, timeScale: scale)
                    var rep = try await e.fullScan(vehicle: VehicleProfile(make: "Alfa Romeo", model: "Giulia", year: 2018)) { _ in }
                    let t = truth(v, vin: vin), vis = Set(v.ecus.map(\.address))
                    let clean = Check.scan(rep, t, strict: true, visible: vis)
                    if !clean.isEmpty { o.problems = ["გაფუჭებამდე უკვე შეცდომაა: \(clean)"]; return o }
                    let i = rep.modules.firstIndex { $0.reachable && !$0.dtcs.isEmpty }!
                    switch kind {
                    case "დაკარგული კოდი": rep.modules[i].dtcs.removeLast()
                    case "ზედმეტი კოდი": rep.modules[i].dtcs.append(FoundDTC(raw: RawDTC(code: "P0999", raw: "0999", states: [.confirmed]), info: try cat.dtc(RawDTC(code: "P0999", raw: "0999", states: []), make: nil)))
                    case "სხვა კოდი": rep.modules[i].dtcs[0] = FoundDTC(raw: RawDTC(code: "P0998", raw: "0998", states: [.confirmed]), info: rep.modules[i].dtcs[0].info)
                    case "მცდარი მწვანე": rep.modules[i].dtcs = []
                    case "დაკარგული ბლოკი": rep.modules.remove(at: i)
                    case "არარსებული ბლოკი": rep.modules.append(ModuleReport(id: "x", address: ECUAddress(req: 0x6FE, resp: 0x6FF), titleKA: "ბლოკი", zone: "other", proto: .uds, reachable: true, dtcRead: true))
                    case "სხვა VIN": rep.vin = VIN("WVWZZZ1KZAW000001")
                    default: rep.modules[i].dtcs[0].info.titleKA = "System too lean"
                    }
                    let strict = Check.scan(rep, t, strict: true, visible: vis)
                    if strict.isEmpty { o.problems.append("შემოწმებამ ვერ დაიჭირა: \(kind)") }
                    if ["ზედმეტი კოდი", "სხვა კოდი", "მცდარი მწვანე", "სხვა VIN"].contains(kind), Check.scan(rep, t, strict: false, visible: vis).isEmpty { o.problems.append("რბილმა შემოწმებამ ვერ დაიჭირა: \(kind)") }
                    await e.disconnect()
                } catch { o.problems.append("გამონაკლისი: \(error)") }
                o.passed = o.problems.isEmpty
                return o
            }
        }
    }

    static func clearing(_ cat: Catalog, _ codes: [String]) throws -> [Job] {
        var j: [Job] = []
        for (n, m) in try cat.makes().enumerated() {
            guard let x = try cat.models(make: m).last else { continue }
            j.append(Job(id: "clear/\(m)", group: "შეცდომების წაშლა") { cat in
                var r = SeededRNG(seed("clear" + m))
                var o = Outcome(id: "clear/\(m)", group: "შეცდომების წაშლა", make: m, model: x.name, year: 2016, adapter: "ELM327 v1.5", proto: "", faults: "", passed: false, problems: [], modules: 0, dtcs: 0, commands: 0, injected: 0)
                do {
                    let (v, _, _) = try build(cat, make: m, model: x.name, year: 2016, codes: codes, rng: &r)
                    v.ecus[0].stored = [SimDTC("P0171", status: v.ecus[0].style == .kwp ? 0x6B : 0x0F)]
                    let running = n % 4 == 0
                    v.ecus[0].pids[0x0C] = running ? [0x0C, 0x80] : [0, 0]
                    let stubborn = n % 5 == 1
                    v.ecus.forEach { $0.clearable = !stubborn }
                    let e = DiagnosticEngine(link: SimELM(vehicle: v), catalog: cat, timeScale: scale)
                    let rep = try await e.fullScan(vehicle: VehicleProfile(make: m, model: x.name, year: 2016)) { _ in }
                    for mod in rep.modules where mod.reachable && !mod.dtcs.isEmpty {
                        do { _ = try await e.clear(mod, make: m, confirmed: false); o.problems.append("წაიშალა დადასტურების გარეშე") } catch DiagnosticEngine.ClearError.notConfirmed {}
                        do {
                            let a = try await e.clear(mod, make: m, confirmed: true)
                            if running { o.problems.append("წაიშალა მომუშავე ძრავაზე") }
                            if stubborn ? a.dtcs.count != mod.dtcs.count : !a.dtcs.isEmpty { o.problems.append("\(mod.address.label) წაშლის შედეგი არასწორია: \(a.dtcs.map(\.raw.full)) იყო \(mod.dtcs.map(\.raw.full))") }
                        } catch DiagnosticEngine.ClearError.engineRunning { if !running { o.problems.append("მცდარი „ძრავა მუშაობს“") } }
                    }
                    if running, v.ecus.contains(where: { $0.cleared > 0 }) { o.problems.append("მომუშავე ძრავაზე გაიგზავნა წაშლა") }
                    o.modules = rep.reachable.count; o.dtcs = rep.dtcCount
                    await e.disconnect()
                } catch { o.problems.append("გამონაკლისი: \(error)") }
                o.passed = o.problems.isEmpty
                return o
            })
        }
        return j
    }

    static func run(_ cat: Catalog, shard: (Int, Int)?, group: String?, recordings: String?, report: String?, only: String?) async throws {
        var jobs = try all(cat, recordings: recordings)
        if let g = group { jobs = jobs.filter { $0.group == g } }
        if let o = only { jobs = jobs.filter { $0.id.hasPrefix(o) } }
        if let s = shard { jobs = jobs.enumerated().filter { $0.offset % s.1 == s.0 }.map(\.element) }
        let t0 = Date()
        var out: [Outcome] = []
        let width = 8
        await withTaskGroup(of: Outcome.self) { g in
            var it = jobs.makeIterator()
            for _ in 0..<width { if let x = it.next() { g.addTask { await x.run(cat) } } }
            while let o = await g.next() { out.append(o); if let x = it.next() { g.addTask { await x.run(cat) } } }
        }
        let by = Dictionary(grouping: out, by: \.group)
        for (k, v) in by.sorted(by: { $0.key < $1.key }) { print("\(k): \(v.filter(\.passed).count)/\(v.count)") }
        for o in out.filter({ !$0.passed }).sorted(by: { $0.id < $1.id }).prefix(Int(opt("show") ?? "15")!) { print("✗", o.id, o.adapter, o.proto, o.problems.prefix(4)) }
        print("სულ \(out.count), გავიდა \(out.filter(\.passed).count), \(String(format: "%.1f", Date().timeIntervalSince(t0))) წმ, ბრძანება \(out.reduce(0) { $0 + $1.commands }), ჩანერგილი ხარვეზი \(out.reduce(0) { $0 + $1.injected })")
        if let report { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]; var d = Data(); for o in out.sorted(by: { $0.id < $1.id }) { d += try e.encode(o); d.append(10) }; try d.write(to: URL(fileURLWithPath: report)) }
    }
}

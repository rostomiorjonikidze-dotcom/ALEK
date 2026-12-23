import Foundation
import AlekCore

/// დამატებითი ბაზები (Esco, CanZE, WiCAN და სხვ.) და შეცდომის დეტალები (19 04 / 19 06) მთელი გზით: ბაიტები ვირტუალურ ბლოკში, შემოწმება — ანგარიშში.
enum Extra {
    static func jobs(_ cat: Catalog, _ codes: [String]) throws -> [Job] {
        var j: [Job] = []
        for v in try cat.allExtraVehicles() where v.commands > 0 {
            for s in 0..<4 { j.append(signals(v, s)) }
        }
        let renault: [(String, String, Int)] = [("Renault", "Zoe", 2016), ("Renault", "Zoe", 2021), ("Renault", "Twingo", 2020), ("Renault", "Captur", 2018), ("Dacia", "Duster", 2019), ("smart", "ForTwo", 2017), ("smart", "ForFour", 2016)]
        for (m, x, y) in renault { for s in 0..<16 { j.append(details(m, x, y, s, ecmp: false)) } }
        let ecmp: [(String, String, Int)] = [("Opel", "Mokka-e", 2021), ("Opel", "Corsa-e", 2020), ("Peugeot", "e-208", 2021), ("Peugeot", "e-2008", 2022), ("Citroën", "e-C4", 2022), ("DS", "DS 3 Crossback E-Tense", 2021)]
        for (m, x, y) in ecmp { for s in 0..<16 { j.append(details(m, x, y, s, ecmp: true)) } }
        return j
    }

    static func blank(_ id: String, _ g: String, _ m: String, _ x: String, _ y: Int?) -> Outcome { Outcome(id: id, group: g, make: m, model: x, year: y, adapter: "ELM327 v1.5", proto: "", faults: "", passed: false, problems: [], modules: 0, dtcs: 0, commands: 0, injected: 0) }

    /// წყაროს ყოველი ბრძანება ვირტუალურ ბლოკს ეგზავნება; ეკრანის მნიშვნელობა ბლოკში ჩაწერილ ბაიტებს უნდა ემთხვეოდეს
    static func signals(_ v: Catalog.ExtraVehicle, _ s: Int) -> Job {
        let id = "extra/\(v.source)/\(v.make)/\(v.model)/\(v.id)/\(s)", g = "დამატებითი წყაროების სენსორები"
        return Job(id: id, group: g) { cat in
            var o = blank(id, g, v.make, v.model, nil), r = SeededRNG(Scenarios.seed(id))
            do {
                let all = try cat.extraCommands(v)
                let by = Dictionary(grouping: all, by: \.address)
                let is29 = by.keys.filter(\.is29).count * 2 > by.count
                var ecus: [SimECU] = [], pick: [LiveCommand] = [], bytes: [String: [UInt8]] = [:]
                for (a, cs) in by.sorted(by: { $0.key.req < $1.key.req }) where a.is29 == is29 && !ecus.contains(where: { $0.address.req == a.req && $0.address.ext == a.ext }) {
                    let e = SimECU(name: "x", address: a, style: cs[0].payload[0] == 0x21 ? .kwp : .uds)
                    if s % 2 == 1 { e.pendingFirst = true }
                    for c in cs.filter({ ($0.payload[0] == 0x21) == (e.style == .kwp) }).shuffled(using: &r).prefix(max(4, 60 / by.count)) {
                        let d = r.bytes((c.signals.map(\.needsBytes).max() ?? 1) + Int.random(in: 0...3, using: &r))
                        e.data[c.payload] = d; bytes[c.id] = d; pick.append(c)
                    }
                    ecus.append(e)
                }
                let sim = SimELM(vehicle: SimVehicle(proto: is29 ? .can29_500 : .can11_500, ecus: ecus), seed: Scenarios.seed(id))
                let e = DiagnosticEngine(link: sim, catalog: cat, timeScale: Scenarios.scale)
                try await e.connect(); _ = try await e.detect(preferred: is29 ? .can29_500 : .can11_500)
                let missing = pick[0]; ecus[0].data[missing.payload] = ecus.count == 1 && pick.count == 1 ? ecus[0].data[missing.payload] : nil    // ერთი ბრძანება ბლოკს არ აქვს: სიაში არ უნდა დარჩეს
                let ok = try await e.probe(pick)
                if ecus[0].data[missing.payload] == nil, ok.contains(where: { $0.id == missing.id }) { o.problems.append("არარსებული ბრძანება „მუშაობს“") }
                var shown: [String: Reading] = [:]
                for x in try await e.poll(ok) { shown[x.id] = x }
                for c in pick where ecus.contains(where: { $0.address == c.address && $0.data[c.payload] != nil }) {
                    for (d, val) in c.decode([c.payload[0] + 0x40] + c.payload.dropFirst() + bytes[c.id]!) {
                        guard let x = shown[c.id + "." + d.key] else { o.problems.append("\(c.id).\(d.key): არ ჩანს"); continue }
                        if x.text != d.format(val) { o.problems.append("\(d.key): \(x.text) ≠ \(d.format(val))") }
                        if !(x.titleKA + x.text).unicodeScalars.contains(where: { (0x10D0...0x10FF).contains($0.value) }) { o.problems.append("\(d.key): სახელი ქართულად არ არის") }
                    }
                }
                for q in ecus.flatMap(\.received) where ![0x01, 0x03, 0x09, 0x10, 0x21, 0x22, 0x3E].contains(q[0]) { o.problems.append("აკრძალული მოთხოვნა \(q)") }
                o.commands = sim.commands; o.modules = ecus.count
                await e.disconnect()
            } catch { o.problems.append("გამონაკლისი: \(error)") }
            o.passed = o.problems.isEmpty
            return o
        }
    }

    static func be(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).reversed().map { UInt8(v >> (8 * $0) & 255) } }

    static func details(_ m: String, _ x: String, _ y: Int, _ s: Int, ecmp: Bool) -> Job {
        let id = "detail/\(m)/\(x)/\(y)/\(s)", g = "შეცდომის დეტალები"
        return Job(id: id, group: g) { cat in
            var o = blank(id, g, m, x, y), r = SeededRNG(Scenarios.seed(id))
            do {
                let cand = try cat.candidates(make: m, model: x, year: y, is29: false).filter { !$0.address.is29 && $0.address.resp != nil && $0.address.ext == nil }
                let pool = ecmp ? cand.filter { [0x6B4, 0x6A2, 0x6A6, 0x590].contains($0.address.req) } : Array(cand.shuffled(using: &r))
                var ecus = [SimECU(name: "ძრავა", address: ECUAddress(req: 0x7E0, resp: 0x7E8), style: .uds, obd: true)]
                ecus[0].pids = [0x0C: [0, 0], 0x0D: [0]]
                var want: [String: [String: Int]] = [:], when: [String: Date] = [:], none = Set<String>()
                for c in pool where ecus.count < 5 && !ecus.contains(where: { $0.address.req == c.address.req || $0.address.resp == c.address.resp }) {
                    let e = SimECU(name: c.titleKA, address: c.address, style: .uds)
                    e.stored = (0..<Int.random(in: 1...4, using: &r)).map { SimDTC(["P1083", "C1234", "B1521", "U1313", "P0A80"][$0], ftb: [0x11, 0x28, 0x87][Int.random(in: 0...2, using: &r)], status: 0x09) }
                    if s % 4 == 3 { e.needsSession = 0x03 }
                    let clock = Int.random(in: 400_000_000...600_000_000, using: &r)
                    if ecmp { e.data[[0x22, 0xD4, 0xCA]] = be(clock, 4) }
                    for (n, d) in e.stored.enumerated() {
                        let raw = d.bytes + [d.ftb], key = c.address.label + "/" + Scenarios.full(d, .uds)
                        if n == 3 { none.insert(key); continue }                                   // ბლოკს ამ შეცდომაზე დეტალი არ აქვს
                        let km = Int.random(in: 100...400_000, using: &r)
                        if ecmp {
                            let ago = Int.random(in: 600...30_000_000, using: &r)                  // 0.1 წმ
                            let odo = c.address.req == 0x6B4 ? be(km * 1024, 4) : be(km, c.address.req == 0x6A2 ? 3 : 4)
                            var f: [UInt8] = [0xD4, 0x9C] + odo + [0xD4, 0xCA] + be(clock - ago, 4)
                            f += [0xD8, 0x22, 0x04, 0xE2]
                            e.data[[0x19, 0x04] + raw + [0xFF]] = raw + [d.status, 0x01, 0x03] + f
                            want[key] = ["გარბენი შეცდომის დროს": km]; when[key] = Date().addingTimeInterval(-Double(ago) / 10)
                        } else {
                            let cnt = Int.random(in: 1...200, using: &r), last = km + Int.random(in: 1...9000, using: &r), first = Int.random(in: 1...99, using: &r)
                            var f: [UInt8] = [0x80] + be(km, 3) + [0x82, UInt8(cnt)]
                            var w = ["გარბენი შეცდომის დროს": km, "რამდენჯერ მოხდა": cnt]
                            if s % 2 == 0 { f += [0x85] + be(last, 3) + [0x87] + be(first, 3); w["გარბენი ბოლო გაქრობისას"] = last; w["გარბენი პირველი გამოჩენისას"] = first }
                            if s % 8 == 5 { f += [0x33, 0x01]; w = [:]; none.insert(key) }          // უცნობი ჩანაწერი: სიგრძე არ ვიცით, ამიტომ არაფერი უნდა გამოჩნდეს
                            e.data[[0x19, 0x06] + raw + [0xFF]] = raw + [d.status] + f
                            if !w.isEmpty { want[key] = w }
                        }
                    }
                    ecus.append(e)
                }
                let sim = SimELM(vehicle: SimVehicle(proto: .can11_500, ecus: ecus), seed: Scenarios.seed(id))
                let e = DiagnosticEngine(link: sim, catalog: cat, timeScale: Scenarios.scale)
                let rep = try await e.fullScan(vehicle: VehicleProfile(make: m, model: x, year: y)) { _ in }
                if want.isEmpty && none.isEmpty { o.problems.append("სცენარი ცარიელია") }
                var seen = Set<String>()
                for mod in rep.modules { for d in mod.dtcs {
                    let key = mod.address.label + "/" + d.raw.full; seen.insert(key)
                    let got = Dictionary((d.detail ?? []).map { ($0.title, $0.value) }, uniquingKeysWith: { a, _ in a })
                    if none.contains(key), !got.isEmpty { o.problems.append("\(key): გამოგონილი დეტალი \(got)") }
                    for (t, n) in want[key] ?? [:] {
                        let v = got[t].flatMap { Int($0.filter(\.isNumber)) }
                        if v != n { o.problems.append("\(key) \(t): \(got[t] ?? "-") ≠ \(n)") }
                    }
                    if let w = when[key] {
                        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "dd.MM.yyyy HH:mm"
                        if let q = got["როდის მოხდა"].flatMap(f.date(from:)) { if abs(q.timeIntervalSince(w)) > 90 { o.problems.append("\(key): დრო \(q) ≠ \(w)") } } else { o.problems.append("\(key): დრო არ ჩანს") }
                    }
                } }
                for k in want.keys where !seen.contains(k) { o.problems.append("\(k): შეცდომა არ მოიძებნა") }
                let html = ReportBuilder.html(rep)
                for (_, w) in want { for t in w.keys where !html.contains(t) { o.problems.append("ანგარიშში არ ჩანს: \(t)") } }
                if ecus.contains(where: { $0.received.contains { ![0x01, 0x02, 0x03, 0x06, 0x07, 0x09, 0x0A, 0x10, 0x17, 0x18, 0x19, 0x1A, 0x21, 0x22, 0x3E].contains($0[0]) } }) { o.problems.append("აკრძალული მოთხოვნა") }
                o.modules = rep.reachable.count; o.dtcs = rep.dtcCount; o.commands = sim.commands
                await e.disconnect()
            } catch { o.problems.append("გამონაკლისი: \(error)") }
            o.passed = o.problems.isEmpty
            return o
        }
    }
}

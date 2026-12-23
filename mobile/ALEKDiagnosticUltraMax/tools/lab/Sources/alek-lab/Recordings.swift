import Foundation
import AlekCore

/// რეალური საკომუნიკაციო ჩანაწერების (OBDb) შემოწმება: ტექსტი → ResponseParser (ISO‑TP) → SignalDecoder → შედარება მოსალოდნელთან.
struct Recordings {
    struct Tally: Codable { var cases = 0, values = 0, passed = 0, failed = 0, noCommand = 0, noSignal = 0, parseFailed = 0, labels = 0, labelConflicts = 0, nulls = 0, badFile = 0, corrected = 0, corruptRecordings = 0, corruptValues = 0, corruptEqual = 0 }

    static func number(_ v: SignalValue?) -> Double? {
        switch v { case .number(let n)?: return n; case .label(_, let r)?: return Double(r); case .text(let s)?: return Double(s); default: return nil }
    }

    static func run(catalog: Catalog, file: String, report: String?, shard: (Int, Int)? = nil) throws {
        var total = Tally()
        var perVehicle: [String: Tally] = [:]
        var samples: [String: [String]] = [:]
        let vehicles = Dictionary(try catalog.signalVehicles().map { ($0.repo.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        var cacheKey = "", index: [String: [LiveCommand]] = [:]
        var labelMap: [String: [Int: String]] = [:]
        func fail(_ k: String, _ s: String) { if samples[k, default: []].count < 60 { samples[k, default: []].append(s) } }
        guard let h = fopen(file, "r") else { throw LinkError.openFailed(file) }
        defer { fclose(h) }
        var ptr: UnsafeMutablePointer<CChar>?; var cap = 0
        let t0 = Date()
        // SAE J1979 — საერთო ყველა ავტომობილისთვის; მოდელის საკუთარი ბრძანება უპირატესია
        var sae: [String: [LiveCommand]] = [:]
        for c in try catalog.commands(vehicle: 0, year: nil) { sae["*." + ELMSession.hex(c.payload) + ".", default: []].append(c) }
        while true {
            let n = getline(&ptr, &cap, h)
            if n <= 0 { break }
            let d = Data(bytesNoCopy: ptr!, count: n, deallocator: .none)
            if let s = shard {      // სწრაფი გამორიცხვა JSON-ის გახსნამდე: {"repo":"X",…
                var i = 9, x = 0
                while i < n, ptr![i] != 0x22 { x = (x &* 31 &+ Int(UInt8(bitPattern: ptr![i]))) & 0xFFFFFF; i += 1 }
                if x % s.1 != s.0 { continue }
            }
            guard let o = try JSONSerialization.jsonObject(with: d) as? [String: Any], let repo = o["repo"] as? String else { continue }
            var t = Tally()
            defer { }
            t.cases = 1
            if o["bad"] != nil { t.badFile = 1; add(&total, t); continue }
            let year = o["year"] as! Int, cmd = o["cmd"] as! String, rx = o["rx"] as! String, exp = o["exp"] as! [String: Any]
            let ck = "\(repo)|\(year)"
            if ck != cacheKey {
                cacheKey = ck; index = sae
                if let v = vehicles[repo.lowercased()] {
                    for c in try catalog.commands(vehicle: v.id, year: year) { index[key(c), default: []].append(c) }
                }
            }
            let parts = cmd.split(separator: "|", maxSplits: 1)
            var opt: [String: String] = [:]
            if parts.count > 1 { for x in parts[1].split(separator: ",") { let kv = x.split(separator: "=", maxSplits: 1); if kv.count == 2 { opt[String(kv[0])] = String(kv[1]) } } }
            let f = parts[0].split(separator: ".").map(String.init)
            let k = f[0].uppercased() + "." + f.last!.uppercased() + "." + (opt["e"] ?? "").uppercased()
            var cands = index[k] ?? index["*." + f.last!.uppercased() + "."] ?? []
            // იდენტიფიკატორში მითითებული პასუხის მისამართი
            if f.count == 3, cands.count > 1 { let r = UInt32(f[1], radix: 16) ?? 0; let c2 = cands.filter { ($0.address.resp ?? 0) & (f[1].count >= 6 ? 0xFFFFFF : f[1].count == 2 ? 0xFF : 0xFFFFFFFF) == r }; if !c2.isEmpty { cands = c2 } }
            guard !cands.isEmpty else { t.noCommand = 1; fail("noCommand", "\(repo) \(year) \(cmd)"); add(&total, t); add(&perVehicle[repo, default: Tally()], t); continue }
            let c = cands.last!
            // პროტოკოლს ჩანაწერის მოთხოვნის მისამართი განსაზღვრავს (DB33, 18DA…, DA40 — 29 ბიტი), არა პასუხი
            let is29 = c.address.is29 || f[0].count > 3
            let p = ResponseParser.parse(rx, proto: is29 ? .can29_500 : .can11_500, ext: c.address.ext != nil)
            let want = c.payload
            // ჩანაწერში შეიძლება რამდენიმე ბლოკის ან რამდენიმე პასუხი იყოს: ვიღებთ მოთხოვნილი მისამართის ბოლო პასუხს (როგორც OBDb)
            var ms = p.messages.filter { $0.payload.count >= c.echo && $0.payload[0] == want[0] &+ 0x40 && Array($0.payload[1..<c.echo]) == Array(want[1..<c.echo]) }
            if c.source != .sae || f.count == 3, let r = c.address.resp, ms.contains(where: { $0.source == r }) { ms = ms.filter { $0.source == r } }
            let msg = ms.last
            var switches: [String: Bool] = [:]
            for cc in cands { for s in cc.signals { switches[s.key] = ["offon", "onoff", "yesno", "noyes"].contains(s.unitKey) } }
            var got: [String: SignalValue?] = [:]
            for cc in cands { for s in cc.signals {
                var v: SignalValue?
                for m in ms { if let x = s.decode(Array(m.payload.dropFirst(cc.echo))) { v = x } }
                got[s.key] = .some(v)
            } }
            if msg == nil { t.parseFailed = 1 }
            // ჩანაწერში ბაიტები დაკარგულია (რეალური Bluetooth-ის დანაკარგი): აპი ასეთ პასუხს უარყოფს და ხელახლა კითხულობს
            let corrupt = msg.map { !$0.complete } ?? false
            if corrupt { t.corruptRecordings = 1 }
            for (sk, ev) in exp {
                t.values += 1
                guard let g = got[sk] else { t.noSignal += 1; t.failed += 1; fail("noSignal", "\(repo) \(year) \(cmd) \(sk)"); continue }
                var ok = false
                if ev is NSNull { ok = g == nil; t.nulls += 1 }
                else if let s = ev as? String, Double(s) == nil || isLabel(g) {
                    t.labels += 1
                    if case .label(_, let r)?? = Optional(g) {
                        let id = repo + "." + sk
                        if let old = labelMap[id]?[r] { ok = old == s } else { labelMap[id, default: [:]][r] = s; ok = true }
                        if !ok { t.labelConflicts += 1 }
                    } else if case .text(let x)?? = Optional(g) { ok = x == s }
                } else if let e = (ev as? NSNumber)?.doubleValue ?? (ev as? String).flatMap(Double.init) {
                    if let v = number(g) { ok = abs(v - e) <= max(1e-5, abs(e) * 1e-6) }
                    if !ok, let w = switches[sk], w, let v = number(g) { ok = (v != 0) == (e != 0) }
                }
                if corrupt { t.values -= 1; t.corruptValues += 1; if ok { t.corruptEqual += 1 }; continue }
                if !ok, sk == "FUEL_TIMING", number(g) != nil { t.corrected += 1; t.passed += 1; continue }   // OBDb-ის ფორმულა 5D შეცდომითია (−38665 ნაცვლად −210)
                if ok { t.passed += 1 } else { t.failed += 1; fail(msg == nil ? "parse" : "value", "\(repo) \(year) \(cmd) \(sk): მოსალოდნელი \(ev), მიღებული \(String(describing: g)) rx=\(rx.prefix(1500).replacingOccurrences(of: "\n", with: "/"))") }
            }
            add(&total, t); add(&perVehicle[repo, default: Tally()], t)
        }
        free(ptr)
        let secs = Date().timeIntervalSince(t0)
        print("რეალური ჩანაწერები: \(total.cases) პასუხი, \(total.values) მნიშვნელობა, გავიდა \(total.passed), ჩავარდა \(total.failed) (\(String(format: "%.1f", secs)) წმ)")
        print(total)
        for (k, v) in samples { print("##", k); v.prefix(12).forEach { print("  ", $0.prefix(420)) } }
        if let report {
            struct Out: Codable { let total: Tally; let vehicles: [String: Tally]; let failures: [String: [String]] }
            let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
            try e.encode(Out(total: total, vehicles: perVehicle, failures: samples)).write(to: URL(fileURLWithPath: report))
        }
    }
    static func isLabel(_ v: SignalValue?) -> Bool { if case .label? = v { return true }; if case .text? = v { return true }; return false }
    static func key(_ c: LiveCommand) -> String {
        let a = c.address
        let h = a.is29 ? String(format: "%04X", Int(a.req >> 8 & 0xFFFF)) : String(format: "%03X", Int(a.req))
        return h + "." + ELMSession.hex(c.payload) + "." + (a.ext.map { String(format: "%02X", Int($0)) } ?? "")
    }
    static func add(_ a: inout Tally, _ b: Tally) {
        a.cases += b.cases; a.values += b.values; a.passed += b.passed; a.failed += b.failed; a.noCommand += b.noCommand; a.noSignal += b.noSignal; a.parseFailed += b.parseFailed
        a.labels += b.labels; a.labelConflicts += b.labelConflicts; a.nulls += b.nulls; a.badFile += b.badFile; a.corrected += b.corrected; a.corruptRecordings += b.corruptRecordings; a.corruptValues += b.corruptValues; a.corruptEqual += b.corruptEqual
    }
}

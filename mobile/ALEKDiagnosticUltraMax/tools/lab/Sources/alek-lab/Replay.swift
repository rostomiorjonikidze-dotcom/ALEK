import Foundation
import AlekCore

/// რეალური ავტომობილის ჩაწერილი პასუხი ვირტუალურ ELM327-ზე გადის: მისამართი, Flow Control, კადრები, დეკოდირება
enum Replay {
    struct Item { let year: Int; let cmd: String; let rx: String; let exp: [String: Double] }

    static func jobs(_ cat: Catalog, _ file: String) throws -> [Job] {
        // ყოველი ავტომობილი × წელი — ერთი სცენარი; თითო ბრძანებაზე პირველი ჩანაწერი
        var by: [String: [Item]] = [:]
        guard let h = fopen(file, "r") else { return [] }
        defer { fclose(h) }
        var ptr: UnsafeMutablePointer<CChar>?; var cap = 0
        var last = ""
        while true {
            let n = getline(&ptr, &cap, h); if n <= 0 { break }
            // ერთი ბრძანების ჩანაწერები ზედიზედ დგას — ვიღებთ პირველს (სწრაფი შედარება „rx“-მდე)
            guard let r = memmem(ptr!, n, ",\"rx\":", 6) else { continue }
            let head = String(decoding: UnsafeRawBufferPointer(start: ptr!, count: r - UnsafeMutableRawPointer(ptr!)), as: UTF8.self)
            if head == last { continue }
            last = head
            guard let o = try? JSONSerialization.jsonObject(with: Data(bytes: ptr!, count: n)) as? [String: Any], let repo = o["repo"] as? String, let y = o["year"] as? Int else { continue }
            var e: [String: Double] = [:]
            for (k, v) in o["exp"] as? [String: Any] ?? [:] { if let x = v as? NSNumber { e[k] = x.doubleValue } }
            by["\(repo)|\(y)", default: []].append(Item(year: y, cmd: o["cmd"] as! String, rx: o["rx"] as! String, exp: e))
        }
        free(ptr)
        let vs = Dictionary(try cat.signalVehicles().map { ($0.repo.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        return by.sorted { $0.key < $1.key }.compactMap { k, items in
            guard let v = vs[String(k.split(separator: "|")[0]).lowercased()] else { return nil }
            return Job(id: "replay/\(k)", group: "რეალური ჩანაწერების გაშვება") { cat in await run(cat, k, v, items) }
        }
    }

    static func run(_ cat: Catalog, _ id: String, _ v: Catalog.SignalVehicle, _ items: [Item]) async -> Outcome {
        let year = items[0].year
        var o = Outcome(id: "replay/\(id)", group: "რეალური ჩანაწერების გაშვება", make: v.make, model: v.model, year: year, adapter: "ELM327 v1.5", proto: "", faults: "", passed: false, problems: [], modules: 0, dtcs: 0, commands: 0, injected: 0)
        do {
            var index: [String: LiveCommand] = [:]
            for c in try cat.commands(vehicle: v.id, year: year) { index[Recordings.key(c)] = c }
            var ecus: [ECUAddress: SimECU] = [:], cmds: [LiveCommand] = [], want: [String: Double] = [:]
            for i in items {
                let p = i.cmd.split(separator: "|", maxSplits: 1), f = p[0].split(separator: ".").map(String.init)
                let ext = p.count > 1 ? p[1].split(separator: ",").first { $0.hasPrefix("e=") }.map { String($0.dropFirst(2)) } ?? "" : ""
                guard let c = index[f[0].uppercased() + "." + f.last!.uppercased() + "." + ext.uppercased()], c.payload[0] != 1, !cmds.contains(where: { $0.id == c.id }), cmds.count < 120 else { continue }
                let r = ResponseParser.parse(i.rx, proto: c.address.is29 ? .can29_500 : .can11_500, ext: ext != "")
                let ms = r.messages.filter { $0.complete && $0.source == c.address.resp && $0.payload.count > c.echo && $0.payload[0] == c.payload[0] + 0x40 && Array($0.payload[1..<c.echo]) == Array(c.payload[1...]) }
                guard let m = ms.last, r.messages.allSatisfy(\.complete) else { continue }
                let e = ecus[c.address] ?? SimECU(name: "ECU", address: c.address, style: c.payload[0] == 0x22 ? .uds : .kwp)
                ecus[c.address] = e
                if e.style == .kwp && c.payload[0] == 0x22 { e.style = .uds }
                e.data[c.payload] = Array(m.payload.dropFirst(c.echo)); cmds.append(c)
                for (k, x) in i.exp { want[c.id + "." + k] = x }
            }
            // ერთი მისამართი = ერთი სტილი; 21 და 22 ერთსა და იმავე ბლოკზე იშვიათია და ცალკე გამოვტოვებთ
            cmds = cmds.filter { ecus[$0.address]!.style == ($0.payload[0] == 0x22 ? .uds : .kwp) }
            o.modules = ecus.count
            if cmds.isEmpty { o.faults = "გაფართოებული ბრძანება არ არის"; o.passed = true; return o }
            let is29 = cmds.filter(\.address.is29).count * 2 > cmds.count
            let sim = SimELM(vehicle: SimVehicle(proto: is29 ? .can29_500 : .can11_500, ecus: Array(ecus.values)), seed: Scenarios.seed(id))
            let e = DiagnosticEngine(link: sim, catalog: cat, timeScale: Scenarios.scale)
            try await e.connect(); try await e.detect()
            let got = Dictionary(try await e.poll(cmds).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            var n = 0
            for c in cmds { for s in c.signals {
                guard let x = want[c.id + "." + s.key] else { continue }
                n += 1
                guard let g = got[c.id + "." + s.key] else { o.problems.append("\(s.key): არ წაიკითხა (\(ELMSession.hex(c.payload)) \(c.address.label))"); continue }
                if let y = g.number { let d = SignalDef.display(x, unitKey: s.unitKey, unit: s.unit, decimals: 0).0; if abs(y - d) > max(1e-4, abs(d) * 1e-6) { o.problems.append("\(s.key): \(y) ≠ \(d)") } }
                if g.titleKA.isEmpty { o.problems.append("\(s.key): სახელი ცარიელია") }
            } }
            o.dtcs = n; o.commands = sim.commands
            await e.disconnect()
        } catch { o.problems.append("გამონაკლისი: \(error)") }
        o.passed = o.problems.isEmpty
        return o
    }
}

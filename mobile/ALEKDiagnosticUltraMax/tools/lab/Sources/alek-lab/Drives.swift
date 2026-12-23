import Foundation
import AlekCore

/// რეალური მანქანების ჩანაწერები დასკვნის ძრავაში: რამდენჯერ ასახელებს ხარვეზს იქ, სადაც კოდი არ არის.
enum Drives {
    struct Row: Decodable { let source: String, car: String, make: String, model: String, year: Int?, diesel: Bool, codes: [String], garbled: Bool, rows: [[String: Double]], at: Int }

    static func report(_ x: Row, _ cat: Catalog) throws -> ScanReport {
        var r = ScanReport(simulation: false, vehicle: VehicleProfile(make: x.make, model: x.model, year: x.year), adapter: AdapterInfo(), proto: .can11_500, obdResponds: true)
        var s = Snapshot(); for v in x.rows { s.add(v) }
        r.live = s
        r.readiness = Readiness.decode([0x41, 0x01, 0, x.diesel ? 0x0F : 0x07, 0xFF, 0])
        var m = ModuleReport(id: "7E0", address: ECUAddress(req: 0x7E0, resp: 0x7E8), titleKA: "ძრავის მართვის ბლოკი", zone: "engine", proto: .obd, reachable: true, dtcRead: true)
        m.dtcs = try x.codes.map { let d = RawDTC(code: $0, raw: $0, states: [.confirmed]); return FoundDTC(raw: d, info: try cat.dtc(d, make: x.make)) }
        r.modules = [m]; r.complete = true
        return r
    }

    /// ფანჯარა, რომელშიც კოდი არ არის და ძრავა მაინც ხარვეზს ასახელებს, ცრუ განგაშად ითვლება
    static func run(_ cat: Catalog, _ file: String, out: String?) throws {
        struct Car { var all = 0, coded = 0, garbled = 0, clean = 0, check = 0, likely = 0, confirmed = 0 }
        var n: [String: Car] = [:], why: [String: (Int, String)] = [:]
        for l in try String(contentsOfFile: file, encoding: .utf8).split(separator: "\n") {
            let x = try JSONDecoder().decode(Row.self, from: Data(l.utf8)), k = x.source + " · " + x.car
            var t = n[k] ?? Car(); t.all += 1
            let d = Diagnosis(try report(x, cat)), own = d.conclusions.filter(\.codes.isEmpty)
            if x.garbled { t.garbled += 1 } else if !x.codes.isEmpty { t.coded += 1 } else {
                t.clean += 1
                switch own.map(\.level).max() { case .check: t.check += 1; case .likely: t.likely += 1; case .confirmed: t.confirmed += 1; case nil: break }
            }
            for c in own + (x.codes.isEmpty ? [] : Array(d.conclusions.prefix(2))) {
                let w = k + " | " + x.codes.joined(separator: ",") + " | " + c.title + " | " + c.level.rawValue
                why[w] = ((why[w]?.0 ?? 0) + 1, why[w]?.1 ?? "ფანჯარა \(x.at): " + c.evidence.map(\.text).joined(separator: "; "))
            }
            n[k] = t
        }
        let sum = n.values.reduce(into: Car()) { $0.all += $1.all; $0.coded += $1.coded; $0.garbled += $1.garbled; $0.clean += $1.clean; $0.check += $1.check; $0.likely += $1.likely; $0.confirmed += $1.confirmed }
        print("მანქანა/მძღოლი \(n.count), ფანჯარა \(sum.all): კოდით \(sum.coded), კოდები დაზიანებულია \(sum.garbled), კოდის გარეშე \(sum.clean)")
        print("კოდის გარეშე ხარვეზი დასახელდა: შესამოწმებელი \(sum.check), სავარაუდო \(sum.likely), დადასტურებული \(sum.confirmed)")
        for (k, v) in why.sorted(by: { ($0.value.0, $1.key) > ($1.value.0, $0.key) }).prefix(40) { print(v.0, k, "—", v.1) }
        if let out {
            let o: [String: Any] = ["cars": n.count, "windows": sum.all, "coded": sum.coded, "garbled": sum.garbled, "clean": sum.clean, "check": sum.check, "likely": sum.likely, "confirmed": sum.confirmed,
                "perCar": n.mapValues { ["windows": $0.all, "clean": $0.clean, "coded": $0.coded, "garbled": $0.garbled, "check": $0.check, "likely": $0.likely, "confirmed": $0.confirmed] }, "found": why.map { ["what": $0.key, "windows": $0.value.0, "example": $0.value.1] as [String: Any] }.sorted { ($0["what"] as! String) < ($1["what"] as! String) }]
            try JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]).write(to: URL(fileURLWithPath: out))
        }
        if sum.confirmed > 0 { print("❌ ცრუ „დადასტურდა“"); exit(1) }
    }
}

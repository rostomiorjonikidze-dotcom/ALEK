import Foundation
import AlekCore

/// მხარდაჭერის კატალოგი ზუსტად იმ ფუნქციებით, რომლებსაც აპი იყენებს
enum CatalogExport {
    struct Model: Codable { let make: String, model: String; let y0: Int?, y1: Int?; let ecus: Int, addresses: Int, engines: Int, signals: Int; let related: String }
    static func csv(_ s: [String]) -> String { s.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(separator: ",") + "\r\n" }

    static func run(_ c: Catalog, _ out: String) throws {
        var models: [Model] = []
        var m = "\u{FEFF}" + csv(["მარკა", "მოდელი", "წლიდან", "წლამდე", "ცნობილი ბლოკი", "ბლოკის მისამართი", "ძრავის ვარიანტი", "ცოცხალი სიგნალი", "სიგნალები მონათესავე მოდელიდან"])
        var e = "\u{FEFF}" + csv(["მარკა", "მოდელი", "ბლოკი", "ზონა", "მოთხოვნა", "პასუხი", "პროტოკოლი", "წყარო"])
        for make in try c.makes() {
            for x in try c.models(make: make) {
                var l: [ECUCandidate] = []
                for w in [false, true] { for k in try c.candidates(make: make, model: x.name, year: nil, is29: w) where k.source != "ზოგადი" && !l.contains(where: { $0.id == k.id }) { l.append(k) } }
                let s = try c.signalSources(make: make, model: x.name)
                let r = Model(make: make, model: x.name, y0: x.y0, y1: x.y1, ecus: Set(l.map(\.titleKA)).count, addresses: l.count, engines: try c.engines(make: make, model: x.name, year: nil).count, signals: s.exact?.signals ?? 0, related: s.exact == nil ? s.related.first.map { $0.make + " " + $0.model } ?? "" : "")
                models.append(r)
                m += csv([make, x.name, x.y0.map(String.init) ?? "", x.y1.map(String.init) ?? "", "\(r.ecus)", "\(r.addresses)", "\(r.engines)", "\(r.signals)", r.related])
                for k in l { e += csv([make, x.name, k.titleKA, Zone.title(k.zone), k.address.label, k.address.resp.map { String($0, radix: 16, uppercase: true) } ?? "", k.protos.map { $0.rawValue.uppercased() }.joined(separator: "/"), k.source]) }
            }
        }
        let d = URL(fileURLWithPath: out)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        try m.write(to: d.appendingPathComponent("catalog_models.csv"), atomically: true, encoding: .utf8)
        try e.write(to: d.appendingPathComponent("catalog_ecus.csv"), atomically: true, encoding: .utf8)
        try JSONEncoder().encode(models).write(to: d.appendingPathComponent("models.json"))
        print("მარკა \(Set(models.map(\.make)).count), მოდელი \(models.count)")
    }
}

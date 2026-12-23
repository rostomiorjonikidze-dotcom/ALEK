import Foundation

public enum ReportBuilder {
    static func esc(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;") }
    public static func date(_ d: Date, zone: TimeZone = .current) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = zone; f.dateFormat = "dd.MM.yyyy HH:mm"
        return f.string(from: d)
    }

    /// დამოუკიდებელი HTML (PDF-ად იბეჭდება აპში); გარე რესურსი არ სჭირდება
    public static func html(_ r: ScanReport) -> String {
        var b = "<!doctype html><html lang='ka'><meta charset='utf-8'><title>ALEK DIAGNOSTIC</title><style>@page{size:A4;margin:14mm}body{font:12pt -apple-system,'Helvetica Neue',sans-serif;color:#14181d;margin:0}h1{font-size:20pt;margin:0}h2{font-size:14pt;margin:18pt 0 6pt}p{margin:4pt 0}table{width:100%;border-collapse:collapse}td{padding:5pt 4pt;border-bottom:.5pt solid #d5dade;vertical-align:top}.s{display:inline-block;width:9pt;height:9pt;border-radius:5pt;margin-right:5pt}.ok{background:#22a565}.warning{background:#e0a100}.fault{background:#d93a3a}.unknown{background:#9aa3ab}.c{font-weight:700;white-space:nowrap}.m{color:#59636d}.sim{border:1.5pt solid #d93a3a;color:#d93a3a;padding:7pt;font-weight:700;margin:8pt 0}.d{page-break-inside:avoid}</style>"
        b += "<h1>ALEK DIAGNOSTIC</h1><p class='m'>დიაგნოსტიკის ანგარიში · \(date(r.date))</p>"
        if r.simulation { b += "<div class='sim'>სიმულაცია: ეს მონაცემები რეალური ავტომობილიდან არ არის</div>" }
        if !r.complete { b += "<div class='sim'>შემოწმება შეწყდა და სრული არ არის</div>" }
        b += "<h2>ავტომობილი</h2><table>"
        func row(_ k: String, _ v: String?) { if let v, !v.isEmpty { b += "<tr><td class='m' width='35%'>\(esc(k))</td><td>\(esc(v))</td></tr>" } }
        row("მარკა და მოდელი", r.vehicle.title); row("წელი", r.vehicle.year.map(String.init)); row("ძრავა", r.vehicle.engine); row("VIN", r.vin?.text ?? r.vehicle.vin)
        row("კავშირი", r.proto.titleKA); row("ადაპტერი", r.adapter.id); row("ძაბვა", r.voltage.map { String(format: "%.1f ვ", $0) })
        b += "</table><h2>შედეგი</h2><p>შემოწმდა \(r.reachable.count) ბლოკი, აღმოჩნდა \(r.dtcCount) შეცდომა.</p>"
        let d = Diagnosis(r)
        if !d.conclusions.isEmpty { b += "<h2>დასკვნა</h2>" }
        for c in d.conclusions.prefix(6) {
            b += "<div class='d'><h2><span class='s \(c.health.rawValue)'></span>\(esc(c.title))</h2><p class='m'>\(c.level.titleKA) · \(c.drive.titleKA)</p><p><b>რატომ:</b></p><ul>"
            for e in c.evidence { b += "<li>\(esc(e.text))</li>" }
            b += "</ul><p><b>როგორ დავადასტუროთ:</b></p><ol>"
            for s in c.steps { b += "<li>\(esc(s))</li>" }
            b += "</ol>" + (c.fix.isEmpty ? "" : "<p>\(esc(c.fix))</p>") + "</div>"
        }
        for m in d.missing { b += "<p class='m'>\(esc(m))</p>" }
        b += "<h2>ბლოკები</h2>"
        for m in r.modules.sorted(by: { ($0.health.rank, $1.titleKA) > ($1.health.rank, $0.titleKA) }) where m.reachable {
            b += "<div class='d'><h2><span class='s \(m.health.rawValue)'></span>\(esc(m.titleKA))</h2><p class='m'>\(m.health.titleKA)\(m.noteKA.isEmpty ? "" : " · " + esc(m.noteKA))</p>"
            if !m.dtcs.isEmpty {
                b += "<table>"
                for d in m.dtcs {
                    b += "<tr><td class='c' width='16%'>\(esc(d.raw.full))</td><td>\(esc(d.info.mainKA))" + (d.info.factoryKA.map { "<br><span class='m'>ქარხნული: \(esc($0))</span>" } ?? "")
                    if let t = d.info.typeKA { b += "<br><span class='m'>\(esc(t))</span>" }
                    b += "<br><span class='m'>\(d.raw.states.map(\.titleKA).sorted().joined(separator: ", "))</span>"
                    if let c = d.info.causes.first { b += "<br>სავარაუდო მიზეზი: \(esc(c.ka))" }
                    for i in d.detail ?? [] { b += "<br><span class='m'>\(esc(i.title)): \(esc(i.value))</span>" }
                    b += "</td></tr>"
                }
                b += "</table>"
            }
            b += "</div>"
        }
        if let u = r.uncheckedKA { b += "<div class='d'><h2>\(esc(u))</h2>"; for m in r.unchecked { b += "<p>\(esc(m.titleKA)). \(esc(m.noteKA.isEmpty ? "ბლოკმა არ უპასუხა." : m.noteKA))</p>" }; b += "<p class='m'>ეს არ ნიშნავს, რომ ბლოკი წესრიგშია.</p></div>" }
        let un = r.modules.filter { !$0.reachable && !$0.isMissing }
        if !un.isEmpty { b += "<h2>მიუწვდომელი ბლოკები</h2><p class='m'>\(un.map { esc($0.titleKA) }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ", "))</p>" }
        if let f = r.freeze { b += "<div class='d'><h2>მონაცემები შეცდომის მომენტში (\(esc(f.code)))</h2><table>"; for i in f.items { row(i.title, i.value) }; b += "</table></div>" }
        if let e = r.readiness { b += "<div class='d'><h2>მზადყოფნის მონიტორები</h2><table>"; for m in e.monitors where m.available { row(m.titleKA, m.complete ? "დასრულებულია" : "არ დასრულებულა") }; b += "</table></div>" }
        for n in r.notes { b += "<p class='m'>\(esc(n))</p>" }
        b += "<p class='m'>აპი მხოლოდ კითხულობს ბლოკების მონაცემებს. ნაწილის შეცვლამდე ხარვეზი გაზომვით დაადასტურე.</p></html>"
        return b
    }

    static func csvField(_ s: String) -> String {
        var t = s
        if let f = t.first, "=+-@\t\r".contains(f), Double(t) == nil { t = "'" + t }     // ცხრილის ფორმულის ინექციისგან დაცვა
        return "\"" + t.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
    public static func csv(_ r: ScanReport) -> String {
        var o = "\u{FEFF}" + ["ბლოკი", "მისამართი", "მდგომარეობა", "კოდი", "აღწერა", "ტიპი", "სტატუსი", "სიმულაცია"].map(csvField).joined(separator: ",") + "\r\n"
        for m in r.modules {
            let head = [m.titleKA, m.isMissing ? "" : m.address.label, m.health.titleKA]
            if m.dtcs.isEmpty { o += (head + ["", "", "", "", r.simulation ? "კი" : "არა"]).map(csvField).joined(separator: ",") + "\r\n" }
            for d in m.dtcs { o += (head + [d.raw.full, d.info.mainKA, d.info.typeKA ?? "", d.raw.states.map(\.titleKA).sorted().joined(separator: "; "), r.simulation ? "კი" : "არა"]).map(csvField).joined(separator: ",") + "\r\n" }
        }
        return o
    }
    public static func csv(_ rows: [Reading]) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return "\u{FEFF}" + ["დრო", "პარამეტრი", "მნიშვნელობა", "ერთეული"].map(csvField).joined(separator: ",") + "\r\n" + rows.map { [f.string(from: $0.time), $0.titleKA, $0.number.map { String($0) } ?? $0.text, $0.unit].map(csvField).joined(separator: ",") + "\r\n" }.joined()
    }
    public static func text(_ r: ScanReport) -> String {
        var l = ["ALEK DIAGNOSTIC — \(date(r.date))"]
        if r.simulation { l.append("სიმულაცია: ეს მონაცემები რეალური ავტომობილიდან არ არის") }
        l.append([r.vehicle.title, r.vehicle.year.map(String.init) ?? "", r.vin?.text ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
        l.append("ბლოკი: \(r.reachable.count), შეცდომა: \(r.dtcCount)")
        if let u = r.uncheckedKA { l.append(u) }
        for c in Diagnosis(r).conclusions.prefix(6) { l.append(""); l.append("დასკვნა: \(c.title) (\(c.level.titleKA))"); for e in c.evidence { l.append("  – " + e.text) } }
        for m in r.modules where !m.dtcs.isEmpty { l.append(""); l.append(m.titleKA); for d in m.dtcs { l.append("• \(d.raw.full) — \(d.info.mainKA)") } }
        return l.joined(separator: "\n")
    }
}

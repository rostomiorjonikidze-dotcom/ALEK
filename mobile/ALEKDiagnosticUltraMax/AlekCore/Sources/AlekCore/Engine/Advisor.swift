import Foundation

/// ოფლაინ მრჩეველი: შეცდომების, მათი კომბინაციისა და გაზომილი მონაცემების მიხედვით ადგენს შემოწმების რიგს.
public enum Advisor {
    public struct Step: Sendable, Equatable, Codable, Identifiable { public var id: String { cause }; public let cause: String; public let action: String; public let weight: Int; public let codes: [String] }
    public struct Insight: Sendable, Equatable, Codable, Identifiable { public var id: String { title }; public let title: String; public let text: String; public let health: Health }

    /// ყველა შეცდომის საერთო მიზეზები, ყველაზე სავარაუდოთი დაწყებული
    public static func plan(_ r: ScanReport) -> [Step] {
        var by: [String: (String, Int, [String])] = [:]
        for d in r.modules.flatMap(\.dtcs) {
            for c in d.info.causes {
                var x = by[c.ka] ?? (c.action, 0, [])
                x.1 += c.likelihood * (d.health == .fault ? 2 : 1)
                if !x.2.contains(d.raw.code) { x.2.append(d.raw.code) }
                by[c.ka] = x
            }
        }
        return by.map { Step(cause: $0.key, action: $0.value.0, weight: $0.value.1, codes: $0.value.2.sorted()) }.sorted { ($0.weight, $1.cause) > ($1.weight, $0.cause) }
    }

    public static func insights(_ r: ScanReport, live: [Reading] = []) -> [Insight] {
        var out: [Insight] = []
        let codes = Set(r.modules.flatMap(\.dtcs).map(\.raw.code))
        func has(_ p: String) -> Bool { codes.contains { $0.hasPrefix(p) } }
        func val(_ m: String) -> Double? { live.first { $0.metric == m }?.number }
        let u = codes.filter { $0.hasPrefix("U") }.count
        if let v = r.voltage {
            if v < 11.8 { out.append(Insight(title: "ჯერ შეამოწმე ბატარეა", text: String(format: "ძაბვა %.1f ვოლტია. დაბალი ძაბვა ბევრ ბლოკში ერთდროულად იწვევს ყალბ შეცდომებს. დამუხტე ბატარეა, წაშალე შეცდომები და შეამოწმე თავიდან.", v), health: .fault)) }
            else if v > 15.2 { out.append(Insight(title: "დამუხტვის ძაბვა მაღალია", text: String(format: "ძაბვა %.1f ვოლტია. შეამოწმე გენერატორის ძაბვის რეგულატორი, რომ ბლოკები არ დაზიანდეს.", v), health: .fault)) }
        }
        if u >= 3 { out.append(Insight(title: "ბლოკებს შორის კავშირის პრობლემა", text: "რამდენიმე ბლოკი კავშირის დაკარგვას აფიქსირებს (\(u) კოდი). მიზეზი ხშირად საერთოა: ბატარეის კლემა, მასის შეერთება, დამცველი ან CAN სადენი. ბლოკებს ნუ შეცვლი, სანამ ამას არ შეამოწმებ.", health: .fault)) }
        if codes.contains("P0171") && codes.contains("P0174") { out.append(Insight(title: "ნარევი ღარიბია ორივე ბანკზე", text: "როცა ორივე ბანკი ღარიბია, მიზეზი საერთოა: ჰაერის შეწოვა კოლექტორში, დაბინძურებული ხარჯმზომი (MAF) ან დაბალი საწვავის წნევა.", health: .warning)) }
        else if codes.contains("P0171") || codes.contains("P0174") { out.append(Insight(title: "ნარევი ღარიბია ერთ ბანკზე", text: "შეამოწმე ჰაერის შეწოვა ამ მხარეს, ინჟექტორები და პირველი ჟანგბადის სენსორი.", health: .warning)) }
        let mis = codes.filter { $0.range(of: "^P030[1-9]$", options: .regularExpression) != nil }.sorted()
        if mis.count == 1, let c = mis.first?.last { out.append(Insight(title: "ანთებას გამოტოვებს მხოლოდ მე-\(c) ცილინდრი", text: "გადაუნაცვლე კოჭა და სანთელი მეზობელ ცილინდრს. თუ შეცდომაც გადავიდა, ნაწილი დაზიანებულია. თუ არა, შეამოწმე ინჟექტორი და კომპრესია.", health: .fault)) }
        else if mis.count > 1 || codes.contains("P0300") { out.append(Insight(title: "ანთებას რამდენიმე ცილინდრი გამოტოვებს", text: "ეძებე საერთო მიზეზი: საწვავის წნევა, ჰაერის შეწოვა, მუხლა ლილვის სენსორი ან ღვედის/ჯაჭვის ფაზები.", health: .fault)) }
        if (has("P0420") || has("P0430")) && (!mis.isEmpty || codes.contains("P0300") || has("P017")) { out.append(Insight(title: "კატალიზატორს ჯერ ნუ შეცვლი", text: "კატალიზატორის შეცდომა აქ შეიძლება შედეგი იყოს. ჯერ მოაგვარე ანთების გამოტოვება ან ნარევის პრობლემა.", health: .warning)) }
        if has("P0299") && has("P0401") || has("P2463") && has("P0299") { out.append(Insight(title: "დაბერვა და გამონაბოლქვი დაკავშირებულია", text: "დაბალი დაბერვა ჭვარტლს ზრდის და ფილტრს ავსებს. ჯერ მოძებნე ჰაერის გაჟონვა დაბერვის მილებში და შეამოწმე ტურბოს მართვა.", health: .warning)) }
        if codes.contains("P0016") || codes.contains("P0017") { out.append(Insight(title: "შეამოწმე ფაზები", text: "მუხლა და გამანაწილებელი ლილვები არ ემთხვევა. შესაძლოა ჯაჭვი გაწელილია ან ღვედი გადახტა. შემოწმებამდე ძრავა ნუ იმუშავებს.", health: .fault)) }
        if codes.contains("P0217") || (val("engineCoolantTemperature") ?? 0) > 112 { out.append(Insight(title: "ძრავა გადახურებულია", text: "გამორთე ძრავა. შემდეგ შეამოწმე ანტიფრიზის დონე, ვენტილატორი, თერმოსტატი და ტუმბო. ცხელ სითხეს თავსახური ნუ მოხსნი.", health: .fault)) }
        if codes.contains("P0524") || codes.contains("P0522") { out.append(Insight(title: "შეამოწმე ზეთის წნევა", text: "გამორთე ძრავა და შეამოწმე ზეთის დონე. წნევა გაზომე მექანიკური მანომეტრით, სანამ სენსორს შეცვლი.", health: .fault)) }
        if let s = val("shortTermFuelTrim"), abs(s) > 12 { out.append(Insight(title: s > 0 ? "ბლოკი ნარევს ამდიდრებს" : "ბლოკი ნარევს აღარიბებს", text: String(format: "საწვავის კორექცია %+.0f%%-ია (ნორმა დაახლოებით ±10%%).", s), health: .warning)) }
        if r.modules.contains(where: { $0.zone == "airbag" && !$0.dtcs.isEmpty }) { out.append(Insight(title: "უსაფრთხოების ბალიშები", text: "ამ სისტემაზე მუშაობამდე მოხსენი ბატარეის მინუსი და დაიცადე მინიმუმ 10 წუთი. წრედი ომმეტრით არ გაზომო.", health: .fault)) }
        if codes.contains("P0AA6") { out.append(Insight(title: "მაღალი ძაბვის საფრთხე", text: "იზოლაცია დარღვეულია. მაღალი ძაბვის ნაწილებს ნუ შეეხები; სამუშაო მხოლოდ სერტიფიცირებულმა ხელოსანმა უნდა შეასრულოს.", health: .fault)) }
        if let e = r.readiness, !e.allComplete, r.dtcCount == 0 { out.append(Insight(title: "მონიტორები დასრულებული არ არის", text: "შეცდომები ალბათ ცოტა ხნის წინ წაიშალა. საბოლოო შედეგისთვის გაიარე 50–100 კმ და შეამოწმე თავიდან.", health: .warning)) }
        return out
    }

    public static func difficulty(_ n: Int) -> String { switch n { case 1: return "მარტივი"; case 2: return "საშუალო"; case 3: return "რთული"; case 4...: return "ძალიან რთული"; default: return "" } }

    /// ბატარეის და გენერატორის შეფასება ძაბვით
    public static func battery(_ v: Double, engineRunning: Bool) -> (String, Health) {
        if engineRunning {
            if v < 13.2 { return ("დამუხტვა სუსტია. შეამოწმე გენერატორი და ღვედი.", .fault) }
            if v > 15.0 { return ("დამუხტვის ძაბვა ძალიან მაღალია. შეამოწმე რეგულატორი.", .fault) }
            return ("გენერატორი ნორმალურად მუხტავს.", .ok)
        }
        if v < 11.8 { return ("ბატარეა დაცლილია.", .fault) }
        if v < 12.3 { return ("ბატარეა ნაწილობრივ დაცლილია.", .warning) }
        return ("ბატარეის ძაბვა ნორმაშია.", .ok)
    }
}

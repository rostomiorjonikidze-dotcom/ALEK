import Foundation

/// ყველა დანარჩენი კოდი: კომპონენტი და ხარვეზის სახე ქარხნული აღწერიდან, ცოცხალი ჩვენებით გადამოწმებული.
extension Faults {
    private static let vague: Set<String> = ["სენსორი", "ჩამრთველი", "ელექტრომაგნიტური სარქველი", "ელექტროძრავა", "წნევის სენსორი", "ტემპერატურის სენსორი", "მართვის ბლოკი", "მულტიმედიის წრედი", "უსაფრთხოების ბალიშების წრედი", "ბლოკის კვება", "რელე", "განათების წრედი", "მაღალი ძაბვის ბატარეა", "დახმარების სისტემის სენსორი", "სავარძლის მექანიზმი", "ელექტროძრავის მართვა", "კარის საკეტი"]

    static func rest(_ f: Facts, taken: Set<String>) -> [Draft] {
        let left = f.codes.filter { !taken.contains($0.full) }
        var order: [String] = [], groups: [String: [Facts.Code]] = [:]
        for c in left {
            let p = Component.of(c.en), v = p.map { vague.contains($0.ka) } ?? true
            let k = v ? c.module + c.code : p!.ka + place(c.en) + (wheel(c.en) ?? "") + (cylinder(c).map(String.init) ?? "")
            if groups[k] == nil { order.append(k) }
            groups[k, default: []].append(c)
        }
        return order.map { k in
            let l = groups[k]!, c = l[0], p = Component.of(c.en), v = p.map { vague.contains($0.ka) } ?? true
            let t = c.type
            let what = p ?? Component(ka: "", kind: .other)
            let where_ = (cylinder(c).map { " (\(nth($0)) ცილინდრი)" } ?? "") + place(c.en)
            let title = v || t == .unknown && l.count == 1 ? c.title : "\(what.ka)\(where_): \(t.titleKA)"
            var d = Draft("code-" + c.full + c.module, title, health: l.map(\.health).max() ?? .warning, drive: drive(c, what), steps: c.info.unsure == true ? ["ამ კოდს სხვადასხვა მწარმოებელი სხვადასხვა მნიშვნელობას აძლევს, ამიტომ აპი ზუსტ ნაწილს არ ასახელებს. ხელოსანმა ის ქარხნული პროგრამით უნდა დაადგინოს. მანამდე არაფერი შეცვალო."] + what.steps(t) : c.info.source.isEmpty ? ["ამ კოდის ზუსტი ქარხნული აღწერა ღია წყაროებში ვერ მოიძებნა. კოდი და მანქანის მარკა ხელოსანს აჩვენე."] + what.steps(t) : what.steps(t))
            d.c.others = Array(c.info.causes.prefix(3).map(\.ka))
            // კოდი თვითონ ასახელებს დეტალს; „სავარაუდო“ მხოლოდ მაშინ, როცა აღწერა ზუსტია და შეცდომა მოქმედებს
            d.codes(l, c.info.source.isEmpty || c.info.unsure == true ? 1 : c.loose ? 2 : p == nil ? 2 : 3)
            if let e = check(f, what, t, l) { d.c.evidence.append(e.0); d.decisive = e.1 }
            if what.kind == .squib { d.c.fix = "ავარიისას ბალიში ან ღვედის დამჭიმი შეიძლება არ ამოქმედდეს. სამუშაო ხელოსანს მიანდე." }
            d.grade()
            return d
        }.filter { $0.score > 0 }
    }

    private static func drive(_ c: Facts.Code, _ p: Component) -> Conclusion.Drive {
        if ["brakes", "steering", "airbag"].contains(c.zone) { return .careful }
        return c.severity >= 3 ? .careful : .ok
    }

    /// კოდის შედარება ამ წამის ჩვენებასთან
    private static func check(_ f: Facts, _ p: Component, _ t: FaultType, _ l: [Facts.Code]) -> (Conclusion.Evidence, Bool)? {
        guard let k = p.live, l.contains(where: \.live), l.contains(where: { $0.zone == "engine" || $0.address.isEngine }) else { return nil }
        func say(_ w: Int, _ s: String, _ d: Bool = false) -> (Conclusion.Evidence, Bool) { (.init(text: s, kind: .sensor, weight: w), d) }
        let s = f.s
        switch k {
        case "ECT", "IAT", "AAT", "EOT":
            guard let v = s.any(k)?.last else { return nil }
            let top: Double = k == "ECT" ? 138 : k == "EOT" ? 160 : k == "IAT" ? 125 : 80
            if v <= -38 { return say(5, "სენსორი ახლა \(num(v)) °C-ს აჩვენებს: წრედი გაწყვეტილია", true) }
            if v >= top { return say(5, "სენსორი ახლა \(num(v)) °C-ს აჩვენებს: წრედი მოკლედ არის ჩართული", true) }
            return t.electrical ? say(-1, "ახლა ჩვენება ჩვეულებრივია (\(num(v)) °C): კონტაქტი წყვეტილია ან ხარვეზი უკვე გასწორდა") : nil
        case "MAF":
            guard let v = s["MAF", .idle] ?? s["MAF", .high], v.n >= 2 else { return nil }
            if v.max < 0.3 { return say(5, "ძრავა მუშაობს, ხარჯმზომი კი ნულს აჩვენებს", true) }
            return t.electrical ? say(-1, "ახლა ხარჯმზომი მუშაობს (\(num(v.mean, 1)) გ/წმ): ხარვეზი წყვეტილია") : nil
        case "MAP":
            guard let v = s["MAP", .off] else { return nil }
            let b = s.any("BARO")?.last ?? 100
            guard b > 60 else { return nil }
            if abs(v.mean - b) > 12 { return say(5, "ძრავა გამორთულია, სენსორი \(num(v.mean)) კპა-ს აჩვენებს, ატმოსფერო კი \(num(b)) კპა-ია", true) }
            return t.electrical ? say(-1, "ახლა ჩვენება სწორია (\(num(v.mean)) კპა): ხარვეზი წყვეტილია") : nil
        case "DPF1_DP": return nil
        case "FRP":
            guard let v = s["FRP", .off]?.last, v > 5000 else { return nil }
            return say(3, "ძრავა გამორთულია, წნევა კი \(num(v / 100)) ბარი ჩანს")
        case "FLI":
            guard let v = s.any("FLI")?.last else { return nil }
            return say(0, "ახლა დონე \(num(v))% ჩანს")
        default: return nil
        }
    }
}
extension ECUAddress { var isEngine: Bool { req == 0x7E0 || req == 0x18DA10F1 || req == 0x10 || req == 0x11 } }

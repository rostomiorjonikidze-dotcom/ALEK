import SwiftUI
import AlekCore

/// ერთი ბლოკის ფანჯარა: შეცდომები, ცოცხალი მონაცემები, ბლოკის ინფორმაცია
struct ModuleView: View {
    @Environment(AppModel.self) private var app
    let report: ScanReport, moduleID: String, current: Bool
    @State private var part = 0
    private var live: Bool { current && app.report != nil }
    /// წაშლის შემდეგ ახლანდელი ანგარიში იცვლება — ვაჩვენებთ ახალს
    private var shown: ScanReport { live ? app.report ?? report : report }

    var body: some View {
        if let m = shown.modules.first(where: { $0.id == moduleID }) {
            ScrollView {
                VStack(spacing: 16) {
                    if shown.simulation { SimulationBadge() }
                    HStack(spacing: 14) {
                        Image(systemName: m.health.icon).font(.system(size: 34)).foregroundStyle(m.health.color).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.titleKA).font(.title3.weight(.semibold))
                            Text(m.reachable || m.isMissing ? m.health.titleKA : "ბლოკი არ პასუხობს").font(.body).foregroundStyle(.secondary)
                        }
                    }.card()
                    if m.isMissing { dtcs(m) } else {
                    Picker("", selection: $part) { Text("შეცდომები").tag(0); Text("მონაცემები").tag(1); Text("ბლოკი").tag(2) }.pickerStyle(.segmented).controlSize(.large).accessibilityIdentifier("modulePart")
                    switch part {
                    case 0: dtcs(m)
                    case 1: if m.reachable, m.address.line != nil { EmptyState(icon: "gauge.with.dots.needle.67percent", title: "ცოცხალი მონაცემი არ არის", text: "ამ ბლოკის სენსორების აღწერა ღია წყაროებში არ მოიძებნა. შეცდომების წაკითხვა და წაშლა შესაძლებელია.") } else if live, m.reachable { ModuleLive(module: m, vehicle: shown.vehicle) } else { EmptyState(icon: "gauge.with.dots.needle.67percent", title: "ცოცხალი მონაცემი არ არის", text: m.reachable ? "მონაცემების სანახავად ჩაატარე ახალი დიაგნოსტიკა." : "ბლოკმა შემოწმებისას არ უპასუხა.") }
                    default: info(m)
                    }
                    }
                }.padding(20).animation(.easeInOut(duration: 0.25), value: part)
            }.screen(Zone.title(m.zone))
        }
    }

    @ViewBuilder private func dtcs(_ m: ModuleReport) -> some View {
        if m.dtcs.isEmpty {
            EmptyState(icon: m.health.icon, title: m.health == .ok ? "შეცდომა არ არის" : "არ შემოწმებულა", text: m.health == .ok ? "ბლოკმა უპასუხა და მის მეხსიერებაში შეცდომა არ არის." : m.noteKA.isEmpty ? "ბლოკმა არ უპასუხა. ეს არ ნიშნავს, რომ ის წესრიგშია: შესაძლოა ამ კომპლექტაციაში არ იყოს ან ადაპტერი მის ქსელს ვერ სწვდება." : m.noteKA)
        } else {
            ForEach(m.dtcs) { d in
                NavigationLink { DTCView(info: d.info, code: d.raw.full, health: d.health, states: d.raw.states.map(\.titleKA).sorted(), detail: d.detail ?? [], searchable: false) } label: {
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: d.health.icon).font(.title2).foregroundStyle(d.health.color).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(d.raw.full).font(.title3.weight(.bold).monospaced())
                            Text(d.info.mainKA).font(.body)
                            Text(d.raw.states.map(\.titleKA).sorted().joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary)
                        }.foregroundStyle(.primary).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                    }.card()
                }.buttonStyle(PressStyle()).accessibilityIdentifier("dtc-" + d.raw.code)
            }
            if live { NavigationLink { ClearView(only: m.id) } label: { Label("ამ ბლოკის შეცდომების წაშლა", systemImage: "trash") }.buttonStyle(SoftButton()).accessibilityIdentifier("clearModule") }
        }
    }

    @ViewBuilder private func info(_ m: ModuleReport) -> some View {
        VStack(spacing: 14) {
            InfoRow(title: "მისამართი", value: m.address.label)
            InfoRow(title: "ენა", value: ["obd": "OBD-II", "uds": "UDS", "kwp": "KWP2000", "gmlan": "GMLAN"][m.proto.rawValue] ?? m.proto.rawValue)
            InfoRow(title: "მდგომარეობა", value: m.reachable ? "პასუხობს" : "არ პასუხობს")
            ForEach(m.ident) { InfoRow(title: $0.title, value: $0.value) }
        }.card()
        if !m.noteKA.isEmpty { Text(m.noteKA).font(.body).card() }
    }
}

/// შეცდომის განმარტება
struct DTCView: View {
    let info: DTCInfo, code: String, health: Health, states: [String]
    var detail: [IdentItem] = []
    let searchable: Bool
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Text(code).font(.largeTitle.weight(.bold).monospaced()).textSelection(.enabled); Spacer(); Image(systemName: health.icon).font(.title).foregroundStyle(health.color).accessibilityHidden(true) }
                    Text(info.mainKA).font(.title3.weight(.semibold))
                    if let t = info.factoryKA { Text("ქარხნული: \(t)").font(.body) }
                    if let t = info.typeKA { Text(t).font(.body) }
                    if !states.isEmpty { Text(states.joined(separator: ", ")).font(.body).foregroundStyle(.secondary) }
                }.card()
                if !detail.isEmpty { section("როცა შეცდომა მოხდა") { ForEach(detail) { InfoRow(title: $0.title, value: $0.value) } }.accessibilityIdentifier("dtcDetail") }
                if info.limp { Label("ავტომობილი შესაძლოა ავარიულ რეჟიმში გადავიდეს", systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundStyle(Health.warning.color).card() }
                if !info.causes.isEmpty {
                    section("სავარაუდო მიზეზები") {
                        ForEach(Array(info.causes.enumerated()), id: \.offset) { _, c in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(c.ka).font(.headline)
                                if !c.action.isEmpty { Text(c.action).font(.body).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                if !info.symptoms.isEmpty { section("ნიშნები") { ForEach(info.symptoms, id: \.self) { Text("• " + $0).font(.body) } } }
                if !info.components.isEmpty { section("კომპონენტები") { Text(info.components.joined(separator: ", ")).font(.body) } }
                if !info.related.isEmpty { section("დაკავშირებული კოდები") { Text(info.related.joined(separator: ", ")).font(.body.monospaced()) } }
                VStack(spacing: 12) {
                    if info.difficulty > 0 { InfoRow(title: "შეკეთება", value: Advisor.difficulty(info.difficulty)) }
                    if !info.titleEN.isEmpty { InfoRow(title: "ინგლისურად", value: info.titleEN) }
                    if info.unsure == true { Text("ამ კოდს სხვადასხვა მწარმოებელი სხვადასხვა მნიშვნელობას აძლევს, ამიტომ აპი ზუსტ ნაწილს არ ასახელებს.").font(.body).foregroundStyle(.secondary) }
                    if info.source.isEmpty { Text("ამ კოდის ზუსტი ქარხნული აღწერა ღია წყაროებში ვერ მოიძებნა. განმარტება კოდის ნომრიდან არის გამოყვანილი.").font(.body).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
                    else { InfoRow(title: "წყარო", value: info.source) }
                }.card()
            }.padding(20)
        }.screen(code)
    }
    private func section<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) { Text(t).font(.title3.weight(.semibold)); c() }.card()
    }
}

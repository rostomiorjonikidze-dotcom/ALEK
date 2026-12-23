import SwiftUI
import AlekCore

extension Conclusion.Level {
    var icon: String { switch self { case .confirmed: return "checkmark.seal.fill"; case .likely: return "scope"; case .check: return "magnifyingglass" } }
}
extension Conclusion.Drive {
    var color: Color { switch self { case .ok: return Health.ok.color; case .careful: return Health.warning.color; case .stop: return Health.fault.color } }
    var icon: String { switch self { case .ok: return "car.fill"; case .careful: return "wrench.adjustable.fill"; case .stop: return "hand.raised.fill" } }
}

/// ეკრანი ხშირად იხატება, დასკვნა კი ერთხელ ითვლება
@MainActor enum DiagnosisCache {
    private static var last: (report: ScanReport, result: Diagnosis)?
    static func of(_ r: ScanReport) -> Diagnosis {
        if let l = last, l.report == r { return l.result }
        let d = Diagnosis(r); last = (r, d); return d
    }
}

/// შედეგის თავში: რა გაფუჭდა, ერთი წინადადებით
struct MainConclusion: View {
    let report: ScanReport, current: Bool
    var body: some View {
        let d = DiagnosisCache.of(report)
        if let m = d.main {
            NavigationLink { DiagnosisView(report: report, current: current) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: m.health.icon).font(.title).foregroundStyle(m.health.color).accessibilityHidden(true)
                        Text(m.title).font(.title3.weight(.bold)).foregroundStyle(.primary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 6).accessibilityHidden(true)
                    }
                    ConclusionTags(c: m)
                    if d.conclusions.count > 1 { Text("კიდევ \(d.conclusions.count - 1) დასკვნა").font(.subheadline).foregroundStyle(.secondary) }
                }.card().overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(m.health.color.opacity(0.7), lineWidth: 2))
            }.buttonStyle(PressStyle()).accessibilityIdentifier("conclusionCard")
        } else if d.suggestTest, current {
            NavigationLink { DiagnosisView(report: report, current: current) } label: { RowLabel(icon: "engine.combustion", title: "ძრავის ტესტი", subtitle: "შეამოწმე ნარევი, დამუხტვა და წნევა").card() }.buttonStyle(PressStyle()).accessibilityIdentifier("conclusionCard")
        }
    }
}

struct ConclusionTags: View {
    let c: Conclusion
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { level; drive }
            VStack(alignment: .leading, spacing: 6) { level; drive }
        }.font(.subheadline.weight(.semibold))
    }
    private var level: some View { Label(c.level.titleKA, systemImage: c.level.icon).foregroundStyle(.secondary) }
    private var drive: some View { Label(c.drive.titleKA, systemImage: c.drive.icon).foregroundStyle(c.drive.color) }
}

struct DiagnosisView: View {
    @Environment(AppModel.self) private var app
    let report: ScanReport, current: Bool
    var body: some View {
        // ძრავის ტესტის შემდეგ ანგარიში ახლდება
        let r = current ? app.report ?? report : report, d = DiagnosisCache.of(r)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if r.simulation { SimulationBadge() }
                if d.conclusions.isEmpty { EmptyState(icon: "checkmark.circle", title: "ხარვეზი ვერ ვიპოვეთ", text: "შეცდომის კოდი არ არის და წაკითხული ჩვენებები ნორმაშია.") }
                ForEach(d.conclusions) { c in
                    NavigationLink { ConclusionView(c: c, report: r) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            RowLabel(icon: c.health.icon, tint: c.health.color, title: c.title)
                            ConclusionTags(c: c)
                        }.card()
                    }.buttonStyle(PressStyle()).accessibilityIdentifier("conclusion")
                }
                if current, r.obdResponds, app.connected {
                    NavigationLink { EngineTestView() } label: { RowLabel(icon: "engine.combustion", title: "ძრავის ტესტი", subtitle: d.suggestTest ? "პასუხს დააზუსტებს. 1 წუთი" : "გამეორება").card() }.buttonStyle(PressStyle()).accessibilityIdentifier("engineTest")
                }
                if !d.missing.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("რა ვერ შემოწმდა").font(.headline)
                        ForEach(d.missing, id: \.self) { Label($0, systemImage: "questionmark.circle").font(.body).foregroundStyle(.secondary) }
                    }.card()
                }
            }.padding(20)
        }.screen("დასკვნა")
    }
}

struct ConclusionView: View {
    let c: Conclusion, report: ScanReport
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if report.simulation { SimulationBadge() }
                VStack(alignment: .leading, spacing: 12) {
                    Image(systemName: c.health.icon).font(.largeTitle).foregroundStyle(c.health.color).accessibilityHidden(true)
                    Text(c.title).font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                    ConclusionTags(c: c)
                }.card()
                section("რატომ") {
                    ForEach(c.evidence) { e in
                        Label { Text(e.text).font(.body) } icon: { Image(systemName: e.supports ? "checkmark.circle.fill" : "minus.circle.fill").foregroundStyle(e.supports ? Health.ok.color : Health.unknown.color) }
                    }
                }.accessibilityIdentifier("evidence")
                section("როგორ დავადასტუროთ") {
                    ForEach(Array(c.steps.enumerated()), id: \.offset) { n, s in
                        HStack(alignment: .firstTextBaseline, spacing: 12) { Text("\(n + 1)").font(.headline).foregroundStyle(Color.accentColor).frame(minWidth: 20); Text(s).font(.body) }
                    }
                }
                if !c.fix.isEmpty { section("რა გავაკეთოთ") { Text(c.fix).font(.body) } }
                if !c.others.isEmpty { section("შესაძლო მიზეზები") { ForEach(c.others, id: \.self) { Text("• " + $0).font(.body) } } }
                if !c.effects.isEmpty { section("ამის შედეგია") { Text(c.effects.joined(separator: ", ")).font(.body.monospaced()); Text("ეს შეცდომები შეკეთების შემდეგ, სავარაუდოდ, თვითონ გაქრება.").font(.body).foregroundStyle(.secondary) } }
                Text("ნაწილის შეცვლამდე ხარვეზი გაზომვით დაადასტურე.").font(.body).foregroundStyle(.secondary).padding(.horizontal, 4)
            }.padding(20)
        }.screen("დასკვნა")
    }
    private func section<V: View>(_ t: String, @ViewBuilder _ v: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 12) { Text(t).font(.title3.weight(.semibold)); v() }.card()
    }
}

/// ძრავის ტესტი: უქმი სვლა, შემდეგ დგომაზე 2500 ბრუნი. აპი თვითონ ხვდება, როდის საკმარისია ჩანაწერი.
struct EngineTestView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var live = Snapshot()
    @State private var running = false
    @State private var error: String?
    static let need = 8

    var body: some View {
        let idle = live.count(.idle), high = live.count(.high), rpm = live.rpmNow
        ScrollView {
            VStack(spacing: 18) {
                if app.simulation { SimulationBadge() }
                if live.guided(Self.need) {
                    EmptyState(icon: "checkmark.circle.fill", title: "ტესტი დასრულდა", text: "დასკვნა ახალი ჩვენებებით განახლდა.") { Button("დასკვნის ნახვა") { dismiss() }.buttonStyle(BigButton()).accessibilityIdentifier("testDone") }
                } else if !app.connected { NeedAdapter() } else if let error {
                    EmptyState(icon: "exclamationmark.triangle", title: "ტესტი შეწყდა", text: error) { Button("ხელახლა ცდა") { self.error = nil }.buttonStyle(SoftButton()) }
                } else {
                    Label("დააყენე სადგომი მუხრუჭი და გადაცემა ნეიტრალში (P ან N). ეს დახურულ სივრცეში არ გააკეთო.", systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundStyle(Health.warning.color).card()
                    VStack(spacing: 6) {
                        Text(rpm.map { "\(Int($0))" } ?? "—").font(.system(size: 64, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText()).minimumScaleFactor(0.6).lineLimit(1)
                        Text("ბრუნი წუთში").font(.body).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity).card()
                    step(1, "ძრავა ჩართე და პედალს ნუ შეეხები", idle)
                    step(2, "დააჭირე გაზს და დაიჭირე დაახლოებით 2500 ბრუნზე", high)
                }
            }.padding(20)
        }
        .screen("ძრავის ტესტი")
        .task(id: "\(app.connected)\(error == nil)") { if app.connected, error == nil, !live.guided(Self.need) { await collect() } }
    }

    private func step(_ n: Int, _ t: String, _ k: Int) -> some View {
        let done = k >= Self.need
        return HStack(spacing: 14) {
            ZStack {
                Circle().stroke(Color.raised, lineWidth: 6)
                Circle().trim(from: 0, to: min(1, Double(k) / Double(Self.need))).stroke(done ? Health.ok.color : Color.accentColor, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90)).animation(.easeOut(duration: 0.3), value: k)
                if done { Image(systemName: "checkmark").font(.headline).foregroundStyle(Health.ok.color) } else { Text("\(n)").font(.headline) }
            }.frame(width: 48, height: 48).accessibilityHidden(true)
            Text(t).font(.headline).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.card().accessibilityElement(children: .combine).accessibilityValue(done ? "დასრულდა" : "\(k) / \(Self.need)")
    }

    private func collect() async {
        guard !running else { return }
        running = true; app.demoStands(true)
        defer { running = false; app.demoStands(false) }
        do {
            while !Task.isCancelled, !live.guided(Self.need) {
                let start = live
                live = try await app.use { try await $0.sample(into: start, rounds: 2, seconds: 4) }
            }
            if !Task.isCancelled { app.merge(live) }
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}

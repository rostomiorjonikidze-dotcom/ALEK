import SwiftUI
import Charts
import AlekCore

/// ცოცხალი ნაკადის მიმღები. ადაპტერს AlekCore კითხულობს ფონურად; აქ მხოლოდ მზა მნიშვნელობები მოდის.
@MainActor @Observable
final class LiveFeed {
    struct Sample: Identifiable, Equatable { let id: Int; let t: Date; let v: Double }
    private(set) var readings: [Reading] = []
    private(set) var samples: [String: [Sample]] = [:]
    private(set) var error: String?
    private(set) var recording = false
    private(set) var recorded = 0
    @ObservationIgnored private var log: [Reading] = []
    @ObservationIgnored private var n = 0
    /// ვინ კითხულობს ახლა: ბლოკის გვერდი სენსორის ფანჯრის გახსნისას ჩერდება და კითხვას ფანჯარა აგრძელებს
    @ObservationIgnored private(set) var running = 0
    @ObservationIgnored private var cmds: [LiveCommand] = []
    static let keep = 240, logLimit = 60_000

    func clear() { readings = []; cmds = [] }
    func resume(_ app: AppModel) async {
        // წინა გვერდი კითხვას მხოლოდ გადასვლის ბოლოს წყვეტს და ნელ მოწყობილობაზე ეს წამები გრძელდება: ველოდებით, სანამ მართლა გაჩერდება
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(300))
            if running == 0, !Task.isCancelled { return await run(app, cmds) }
        }
    }

    func run(_ app: AppModel, _ cmds: [LiveCommand]) async {
        guard let e = app.engine, !cmds.isEmpty else { return }
        error = nil; self.cmds = cmds; running += 1
        defer { running -= 1 }
        let ids = Set(cmds.map(\.id))
        readings.removeAll { r in !ids.contains(String(r.id.prefix { $0 != "." })) }
        app.busy += 1
        defer { app.busy -= 1 }
        do { for try await r in e.live(cmds) { apply(r) } } catch { if !(error is CancellationError) { self.error = error.localizedDescription } }
    }

    func apply(_ new: [Reading]) {
        guard !new.isEmpty else { return }
        var at = Dictionary(uniqueKeysWithValues: readings.enumerated().map { ($1.id, $0) })
        var list = readings
        for r in new {
            if let i = at[r.id] { list[i] = r } else { at[r.id] = list.count; list.append(r) }
            if let v = r.number {
                n += 1
                var s = samples[r.id] ?? []
                s.append(Sample(id: n, t: r.time, v: v))
                if s.count > Self.keep { s.removeFirst(s.count - Self.keep) }
                samples[r.id] = s
            }
        }
        readings = list
        if recording {
            log += new; recorded = log.count
            if log.count >= Self.logLimit { recording = false }     // მეხსიერების დაცვა
        }
    }

    func startRecording() { log = []; recorded = 0; recording = true }
    func stopRecording() -> Data { recording = false; let d = Data(ReportBuilder.csv(log).utf8); log = []; return d }
}

/// დიდი რიცხვი და მოკლე გრაფიკი
struct SensorTile: View {
    let r: Reading
    let samples: [LiveFeed.Sample]
    var body: some View {
        let old = Date().timeIntervalSince(r.time) > 8
        VStack(alignment: .leading, spacing: 8) {
            TileTitle(text: r.titleKA, lines: 3).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            Text(r.text).font(.system(.title2, design: .rounded).weight(.bold)).monospacedDigit().foregroundStyle(.primary).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.leading).frame(minHeight: 32, alignment: .leading)
            Sparkline(v: samples.suffix(60).map(\.v)).stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)).frame(height: 26).accessibilityHidden(true)
        }.card(14).opacity(old ? 0.45 : 1)
        .accessibilityElement(children: .ignore).accessibilityLabel(r.titleKA).accessibilityValue(r.text)
    }
}

struct Sparkline: Shape {
    let v: [Double]
    func path(in b: CGRect) -> Path {
        var p = Path()
        guard v.count > 1, let lo = v.min(), let hi = v.max() else { return p }
        let k = hi - lo
        for (i, x) in v.enumerated() {
            let q = CGPoint(x: b.width * CGFloat(i) / CGFloat(v.count - 1), y: k == 0 ? b.midY : b.maxY - b.height * CGFloat((x - lo) / k))
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        return p
    }
}

struct SensorDetail: View {
    @Environment(AppModel.self) private var app
    let feed: LiveFeed
    let id: String
    @AppStorage("alek_favorites") private var favorites = ""
    var body: some View {
        let r = feed.readings.first { $0.id == id }, s = feed.samples[id] ?? []
        ScrollView {
            VStack(spacing: 18) {
                if app.simulation { SimulationBadge() }
                if let r {
                    Text(r.titleKA).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                    Text(r.text).font(.system(size: 56, weight: .bold, design: .rounded)).monospacedDigit().minimumScaleFactor(0.4).lineLimit(2).multilineTextAlignment(.center).accessibilityIdentifier("sensorValue")
                    if s.count > 1, let lo = s.map(\.v).min(), let hi = s.map(\.v).max() {
                        VStack(spacing: 6) {
                            Chart(s) { LineMark(x: .value("დრო", $0.t), y: .value(r.titleKA, $0.v)).interpolationMethod(.monotone).foregroundStyle(Color.accentColor) }
                                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine() } }
                                .chartYScale(domain: lo == hi ? (lo - 1)...(hi + 1) : lo...hi).frame(height: 220)
                            // მხოლოდ დასაწყისი და ბოლო: ღერძის ავტომატური წარწერები ერთმანეთს ედებოდა
                            HStack { Text(Self.clock.string(from: s[0].t)); Spacer(); Text(Self.clock.string(from: s[s.count - 1].t)) }.font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                        }.card()
                        HStack(spacing: 12) { stat("მინიმუმი", lo, r.unit); stat("მაქსიმუმი", hi, r.unit) }
                    }
                    if r.titleKA == "დამატებითი პარამეტრი", !r.titleEN.isEmpty { InfoRow(title: "ქარხნული სახელი", value: r.titleEN).card() }
                    let on = Favorites.has(favorites, id)
                    Button { favorites = Favorites.toggle(favorites, id) } label: { Label(on ? "რჩეულიდან ამოშლა" : "რჩეულში დამატება", systemImage: on ? "star.slash" : "star") }.buttonStyle(SoftButton()).accessibilityIdentifier("favorite")
                } else { ProgressView().controlSize(.large).padding(60) }
            }.padding(20)
        }.screen("სენსორი").task { await feed.resume(app) }
    }
    private static let clock: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm:ss"; return f }()
    private func stat(_ t: String, _ v: Double, _ u: String) -> some View {
        VStack(spacing: 4) {
            Text(t).font(.body).foregroundStyle(.secondary)
            Text(SignalDef.number(v, abs(v) < 10 ? 2 : abs(v) < 100 ? 1 : 0) + (u.isEmpty ? "" : " " + u)).font(.title3.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity).card(14)
    }
}

enum Favorites {
    static func list(_ s: String) -> [String] { s.split(separator: "\n").map(String.init) }
    static func has(_ s: String, _ id: String) -> Bool { list(s).contains(id) }
    static func toggle(_ s: String, _ id: String) -> String { let l = list(s); return (l.contains(id) ? l.filter { $0 != id } : l + [id]).joined(separator: "\n") }
}

struct SensorGrid: View {
    let feed: LiveFeed
    var only: Set<String>?
    var body: some View {
        CardGrid {
            ForEach(feed.readings.filter { only?.contains($0.id) ?? true }) { r in
                NavigationLink { SensorDetail(feed: feed, id: r.id) } label: { SensorTile(r: r, samples: feed.samples[r.id] ?? []) }.buttonStyle(PressStyle()).accessibilityIdentifier("sensor")
            }
        }
    }
}

// MARK: ბლოკის მონაცემები

struct ModuleLive: View {
    @Environment(AppModel.self) private var app
    let module: ModuleReport, vehicle: VehicleProfile
    @State private var feed = LiveFeed()
    @State private var probing: Double? = 0
    @State private var error: String?
    @State private var std: [LiveCommand] = []
    @State private var pages: [[LiveCommand]] = []
    @State private var rest: [LiveCommand]?
    @State private var page = 0
    static let portion = 60      // მეტი ერთდროულად ELM327-ზე ძალიან ნელა განახლდებოდა
    var body: some View {
        VStack(spacing: 14) {
            if let e = error ?? feed.error { Text(e).font(.body).card() }
            if let p = probing {
                VStack(spacing: 10) { ProgressView(value: p); Text("ვამოწმებ, რომელ მონაცემს იძლევა ბლოკი…").font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center) }.card()
            } else {
                if feed.readings.isEmpty, error == nil {
                    EmptyState(icon: "gauge.with.dots.needle.67percent", title: "მონაცემი არ არის", text: page > 0 ? "დანარჩენ მონაცემებს ბლოკი არ გასცემს." : "ამ ბლოკის ცოცხალი მონაცემები ბაზაში არ არის ან ბლოკი მათ არ გასცემს.")
                }
                SensorGrid(feed: feed)
                if page > 0 { Button { page -= 1 } label: { Label("წინა მონაცემები", systemImage: "chevron.left") }.buttonStyle(SoftButton()).accessibilityIdentifier("prevData") }
                if page + 1 < pages.count || rest?.isEmpty == false { Button { page += 1 } label: { Label("შემდეგი მონაცემები", systemImage: "chevron.right") }.buttonStyle(SoftButton()).accessibilityIdentifier("nextData") }
            }
        }
        .task(id: page) { await load() }
    }

    /// სენსორის ფანჯრიდან დაბრუნებისას ხელახლა აღარ ეძებს: ნაპოვნი სია შენახულია
    private func load() async {
        let m = module, v = vehicle
        do {
            if rest == nil {
                let l = try await app.use { e in try await e.moduleCommands(m, vehicle: v) }
                std = l.standard; rest = l.extended
            }
            if pages.count <= page, let r = rest {
                probing = 0
                let x = try await app.use { e in
                    try await e.probePage(r, limit: Self.portion) { p in Task { @MainActor in if probing != nil { probing = p } } }
                }
                pages.append(x.found); rest = x.rest
            }
            probing = nil
            let l = (page == 0 ? std : []) + pages[page]
            if l.isEmpty { feed.clear() } else { await feed.run(app, l) }
        } catch is CancellationError {} catch { probing = nil; self.error = error.localizedDescription }
    }
}

import SwiftUI
import AlekCore

struct SensorsTab: View {
    enum Filter: Hashable { case key, favorites, all, extended }
    private struct Run: Hashable { let on: Bool; let filter: Filter; let fav: Int; let std: Int; let ext: Int; let idle: Bool }

    @Environment(AppModel.self) private var app
    @AppStorage("alek_favorites") private var favorites = ""
    @State private var feed = LiveFeed()
    @State private var filter = Filter.key
    @State private var std: [LiveCommand] = []
    @State private var ext: [LiveCommand] = []
    @State private var related: String?
    @State private var probing: Double?
    @State private var searched = false
    @State private var error: String?
    @State private var session: ObjectIdentifier?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if app.simulation { SimulationBadge() }
                    if !app.connected { NeedAdapter() } else if app.scanning {
                        EmptyState(icon: "waveform.path.ecg", title: "დიაგნოსტიკა მიმდინარეობს", text: "სენსორები დასრულების შემდეგ გაგრძელდება.")
                    } else {
                        chips
                        if let e = error ?? feed.error { EmptyState(icon: "exclamationmark.triangle", title: "წაკითხვა ვერ მოხერხდა", text: e) { Button("ხელახლა ცდა") { error = nil; std = []; session = nil }.buttonStyle(SoftButton()) } } else { content }
                    }
                }.padding(20)
            }
            .screen("სენსორები")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    if app.connected, !feed.readings.isEmpty {
                        Button { if feed.recording { let d = feed.stopRecording(); app.share(name: app.simulation ? "ALEK_DEMO_სენსორები.csv" : "ALEK_სენსორები.csv") { d } } else { feed.startRecording() } } label: {
                            Label(feed.recording ? "შეჩერება" : "ჩაწერა", systemImage: feed.recording ? "stop.circle.fill" : "record.circle").labelStyle(.titleAndIcon).font(.body.weight(.semibold)).foregroundStyle(feed.recording ? Health.fault.color : Color.accentColor)
                        }.accessibilityIdentifier("record")
                    }
                }
            }
        }
        .task(id: Run(on: app.connected, filter: filter, fav: favorites.hashValue, std: std.count, ext: ext.count, idle: !app.scanning && probing == nil)) { await run() }
    }

    private var chips: some View {
        ViewThatFits(in: .horizontal) {
            chipRow(.callout, 7)
            chipRow(.subheadline, 5)
            ScrollView(.horizontal, showsIndicators: false) { chipRow(.callout, 12) }.scrollClipDisabled()   // მხოლოდ დიდ ტექსტზე
        }
    }
    private func chipRow(_ font: Font, _ pad: CGFloat) -> some View {
        HStack(spacing: 6) { chip("მთავარი", .key, font, pad); chip("რჩეული", .favorites, font, pad); chip("ყველა", .all, font, pad); chip("ქარხნული", .extended, font, pad) }
    }
    private func chip(_ t: String, _ f: Filter, _ font: Font, _ pad: CGFloat) -> some View {
        Button { withAnimation(.snappy) { filter = f } } label: {
            Text(t).font(font.weight(.semibold)).lineLimit(1).fixedSize().foregroundStyle(filter == f ? .white : .primary).padding(.horizontal, pad).frame(maxWidth: .infinity, minHeight: 44)
                .background(filter == f ? Color.buttonTop : Color.card, in: Capsule())
        }.buttonStyle(PressStyle()).accessibilityAddTraits(filter == f ? .isSelected : []).accessibilityIdentifier("chip-\(f)")
    }

    @ViewBuilder private var content: some View {
        if filter == .favorites, Favorites.list(favorites).isEmpty {
            EmptyState(icon: "star", title: "რჩეული ცარიელია", text: "გახსენი სენსორი და დაამატე რჩეულში.")
        } else if filter == .extended, ext.isEmpty { extended } else {
            if filter == .extended, let related { Text("სიგნალები მონათესავე მოდელიდანაა (\(related)): მნიშვნელობა შესაძლოა არ ემთხვეოდეს.").font(.body).card() }
            let only = shown
            if only?.isEmpty ?? feed.readings.isEmpty { ProgressView("იკითხება…").controlSize(.large).padding(40) }
            SensorGrid(feed: feed, only: only)
        }
    }

    /// გადართვისას წინა სიის ჩვენებები წამით რჩება: ქარხნულში მხოლოდ ქარხნული უნდა ჩანდეს
    private var shown: Set<String>? {
        switch filter {
        case .favorites: return Set(Favorites.list(favorites)).intersection(feed.readings.map(\.id))
        case .extended: let c = Set(ext.map(\.id)); return Set(feed.readings.map(\.id).filter { c.contains(String($0.prefix { $0 != "." })) })
        case .key, .all: return nil
        }
    }

    @ViewBuilder private var extended: some View {
        if let p = probing {
            VStack(spacing: 14) {
                ProgressView(value: p)
                Text("ვამოწმებ მწარმოებლის სენსორებს: \(Int(p * 100))%").font(.body).multilineTextAlignment(.center)
            }.card()
        } else {
            EmptyState(icon: "sensor.tag.radiowaves.forward", title: searched ? "ვერ მოიძებნა" : "მწარმოებლის სენსორები", text: searched ? "ეს ავტომობილი დამატებით სენსორებს არ გასცემს ან ისინი ბაზაში არ არის." : "აპი შეამოწმებს, რომელ დამატებით მონაცემს იძლევა ეს მოდელი. შეიძლება რამდენიმე წუთი დასჭირდეს.") {
                Button("მოძებნა") { probing = 0; Task { await find() } }.buttonStyle(BigButton()).accessibilityIdentifier("findExtended")
            }
        }
    }

    private func find() async {
        let v = app.car
        do {
            let r = try await app.use { e -> ([LiveCommand], String?) in
                let x = try e.extendedCommands(vehicle: v)
                return (try await e.probe(x.commands) { p in Task { @MainActor in if probing != nil { probing = p } } }, x.related)
            }
            ext = r.0; related = r.1
        } catch { self.error = error.localizedDescription }
        searched = true; probing = nil
    }

    private func run() async {
        guard app.connected, !app.scanning, probing == nil, let e = app.engine else { return }
        if session != ObjectIdentifier(e) { session = ObjectIdentifier(e); std = []; ext = []; searched = false; error = nil }
        if std.isEmpty {
            do { std = try await app.use { try await $0.saeCommands() } } catch is CancellationError {} catch { self.error = error.localizedDescription }
            if std.isEmpty, error == nil, !Task.isCancelled { error = "ძრავის ბლოკი სტანდარტულ მონაცემებს არ გასცემს. შეამოწმე, ჩართულია თუ არა ანთება." }
            return      // std-ის შეცვლა ამ ამოცანას თავიდან უშვებს
        }
        switch filter {
        case .key: await feed.run(app, DiagnosticEngine.key(std))
        case .all: await feed.run(app, std)
        case .extended: await feed.run(app, ext)
        case .favorites:
            let ids = Set(Favorites.list(favorites).map { String($0.prefix { $0 != "." }) })
            await feed.run(app, (std + ext).filter { ids.contains($0.id) })
        }
    }
}

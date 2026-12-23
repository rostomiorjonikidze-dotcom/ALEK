import SwiftUI
import AlekCore

struct RootView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.tab) {
            HomeView().tabItem { Label("მთავარი", systemImage: "house.fill") }.tag(AppModel.Tab.home)
            ScanTab().tabItem { Label("დიაგნოსტიკა", systemImage: "waveform.path.ecg") }.tag(AppModel.Tab.scan)
            SensorsTab().tabItem { Label("სენსორები", systemImage: "gauge.with.dots.needle.67percent") }.tag(AppModel.Tab.sensors)
            HistoryTab().tabItem { Label("ისტორია", systemImage: "clock.arrow.circlepath") }.tag(AppModel.Tab.history)
            MechanicTab().tabItem { Label("მექანიკოსი", systemImage: "wrench.and.screwdriver.fill") }.tag(AppModel.Tab.mechanic)
        }
        .onChange(of: app.scanning || app.busy > 0) { _, on in UIApplication.shared.isIdleTimerDisabled = on }     // ეკრანი არ ქრება მუშაობისას
        .sheet(isPresented: $app.showConnect, onDismiss: { app.dropPendingScan() }) { ConnectView() }
        .sheet(isPresented: $app.showVehicles) { GarageView() }
        .sheet(item: $app.shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
        .alert(app.message?.title ?? "", isPresented: Binding(get: { app.message != nil && !app.showConnect && !app.showVehicles }, set: { if !$0 { app.message = nil } }), presenting: app.message) { _ in
            Button("კარგი") { app.message = nil }
        } message: { Text($0.text) }
        .overlay {
            if let e = app.loadError {
                EmptyState(icon: "externaldrive.badge.xmark", title: "მონაცემთა ბაზა ვერ გაიხსნა", text: e + "\nწაშალე აპი და ხელახლა დააინსტალირე.").frame(maxHeight: .infinity).background(Color.page)
            }
        }
    }
}

// MARK: მთავარი

struct HomeView: View {
    @Environment(AppModel.self) private var app
    @State private var appeared = false

    var body: some View {
        GeometryReader { g in
            ScrollView {
                VStack(spacing: 18) {
                    logo
                    Spacer(minLength: 0)
                    vehicle
                    Spacer(minLength: 0)
                    if app.simulation { SimulationBadge() }
                    VStack(spacing: 12) { bluetooth; errors }
                    Button { app.scan() } label: {
                        Label(app.scanning ? "მიმდინარეობს…" : "სრული დიაგნოსტიკა", systemImage: "waveform.path.ecg")
                    }
                    .buttonStyle(BigButton()).disabled(app.catalog == nil).accessibilityIdentifier("fullScan")
                }
                .padding(20).frame(minHeight: g.size.height).frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.page.ignoresSafeArea())
        .onAppear { withAnimation(.spring(duration: 0.7)) { appeared = true } }
    }

    private var logo: some View {
        HStack(spacing: 12) {
            Image("Mark").resizable().scaledToFit().frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 0) {
                Text("ALEK").font(.title2.weight(.bold)).tracking(2)
                Text("DIAGNOSTIC").font(.subheadline.weight(.medium)).tracking(3).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }.accessibilityElement(children: .ignore).accessibilityLabel("ALEK DIAGNOSTIC").accessibilityIdentifier("logo")
    }

    private var vehicle: some View {
        Button { app.showVehicles = true } label: {
            VStack(spacing: 10) {
                Image(BodyType.of(make: app.car.make, model: app.car.model).image).resizable().scaledToFit().frame(maxHeight: 190)
                    .offset(x: appeared ? 0 : -60).opacity(appeared ? 1 : 0).accessibilityHidden(true)
                Text(app.car.title.isEmpty ? "აირჩიე ავტომობილი" : app.car.title).font(.title.weight(.bold)).foregroundStyle(.primary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                let s = [app.car.year.map(String.init) ?? "", app.car.engine].filter { !$0.isEmpty }.joined(separator: " · ")
                if !s.isEmpty { Text(s).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            }.frame(maxWidth: .infinity)
        }.buttonStyle(PressStyle()).disabled(app.simulation || app.scanning).accessibilityIdentifier("vehicle")
    }

    private var bluetooth: some View {
        Button { app.showConnect = true } label: {
            RowLabel(icon: app.connected ? "dot.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash", tint: statusColor, title: status, subtitle: app.link == .off ? "შეეხე დასაკავშირებლად" : app.linkName).card()
        }.buttonStyle(PressStyle()).accessibilityIdentifier("bluetooth")
    }
    private var status: String {
        switch app.link {
        case .off: return "ადაპტერი არ არის"
        case .connecting: return "უკავშირდება…"
        case .on: return "დაკავშირებულია"
        case .restoring: return "კავშირი აღდგება…"
        }
    }
    private var statusColor: Color {
        switch app.link {
        case .on: return Health.ok.color
        case .connecting, .restoring: return Health.warning.color
        case .off: return Health.unknown.color
        }
    }

    private var errors: some View {
        Button { app.tab = .scan } label: {
            HStack(spacing: 14) {
                let r = app.latest
                Text(r.map { "\($0.dtcCount)" } ?? "—").font(.system(.largeTitle, design: .rounded).weight(.bold)).foregroundStyle(r?.overall.color ?? Health.unknown.color)
                    .contentTransition(.numericText()).frame(minWidth: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(r == nil ? "ჯერ არ შემოწმებულა" : "აღმოჩენილი შეცდომა").font(.headline).foregroundStyle(.primary)
                    if let r { Text(r.uncheckedKA ?? ReportBuilder.date(r.date)).font(.subheadline).foregroundStyle(.secondary) }
                }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)      // ორსტრიქონიანი ტექსტი ვიწრო ეკრანზე არ იჭრება
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
            }.frame(minHeight: 44).card()
        }.buttonStyle(PressStyle()).accessibilityIdentifier("errorCount")
    }
}

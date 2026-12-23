import SwiftUI
import AlekCore

struct ConnectView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var devices: [BLEDevice] = []
    @State private var state = BLEState.unknown
    @State private var others = false
    @State private var round = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if app.link == .connecting { connecting } else if app.connected { connected } else { search }
                }.padding(20).animation(.default, value: devices)
            }
            .screen("ადაპტერი")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("დახურვა") { dismiss() }.accessibilityIdentifier("close") } }
            .alert(app.message?.title ?? "", isPresented: Binding(get: { app.message != nil }, set: { if !$0 { app.message = nil } }), presenting: app.message) { _ in
                Button("კარგი") { app.message = nil; round += 1 }
            } message: { Text($0.text) }
        }
        .task(id: "\(round)\(app.link == .off)") {
            guard app.link == .off, !AppModel.testing else { return }
            devices = []
            for await e in BLECentral.shared.events() {
                switch e {
                case .state(let s): state = s
                case .device(let d):
                    if let i = devices.firstIndex(where: { $0.id == d.id }) { devices[i] = d } else { devices.append(d) }
                }
            }
        }
    }

    private var connecting: some View {
        VStack(spacing: 18) {
            ProgressView().controlSize(.large)
            Text("უკავშირდება: \(app.linkName)").font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            Button("გაუქმება") { Task { await app.disconnect() } }.buttonStyle(SoftButton())
        }.padding(.vertical, 40)
    }

    @ViewBuilder private var connected: some View {
        if app.simulation { SimulationBadge() }
        VStack(spacing: 14) {
            RowLabel(icon: "checkmark.circle.fill", tint: Health.ok.color, title: "დაკავშირებულია", subtitle: app.linkName, chevron: false)
            if let a = app.adapter {
                Divider()
                InfoRow(title: "ადაპტერი", value: a.id.isEmpty ? "ELM327" : a.id)
                if let v = a.voltage { InfoRow(title: "ძაბვა", value: String(format: "%.1f ვ", v)) }
                InfoRow(title: "შესაძლებლობა", value: a.gradeKA)
            }
        }.card()
        Button("დიაგნოსტიკის დაწყება") { dismiss(); app.scan() }.buttonStyle(BigButton()).accessibilityIdentifier("startFromConnect")
        Button("გათიშვა") { Task { await app.disconnect() } }.buttonStyle(SoftButton()).accessibilityIdentifier("disconnect")
    }

    @ViewBuilder private var search: some View {
        switch state {
        case .off: EmptyState(icon: "antenna.radiowaves.left.and.right.slash", title: "Bluetooth გამორთულია", text: "ჩართე Bluetooth და ეს ფანჯარა თავად განახლდება.")
        case .denied:
            EmptyState(icon: "hand.raised.fill", title: "ნებართვა საჭიროა", text: "ადაპტერთან დასაკავშირებლად აპს Bluetooth-ის ნებართვა სჭირდება.") {
                Button("პარამეტრების გახსნა") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }.buttonStyle(BigButton())
            }
        case .unsupported: EmptyState(icon: "iphone.slash", title: "Bluetooth მიუწვდომელია", text: "ამ მოწყობილობას Bluetooth LE არ აქვს. გამოიყენე Wi‑Fi ადაპტერი.")
        default: list
        }
        VStack(spacing: 12) {
            NavigationLink { WiFiView() } label: { RowLabel(icon: "wifi", title: "Wi‑Fi ადაპტერი").card() }.accessibilityIdentifier("wifi")
            Button { Task { await app.connectDemo() } } label: { RowLabel(icon: "testtube.2", tint: .orange, title: "დემო რეჟიმი", subtitle: "სიმულაცია ავტომობილის გარეშე").card() }.accessibilityIdentifier("demo")
        }.buttonStyle(PressStyle())
        NavigationLink { AdapterHelpView() } label: { RowLabel(icon: "questionmark.circle", title: "ადაპტერი არ ჩანს?").card() }.buttonStyle(PressStyle()).accessibilityIdentifier("adapterHelp")
    }

    @ViewBuilder private var list: some View {
        let good = devices.filter(\.likely).sorted { $0.rssi > $1.rssi }, rest = devices.filter { !$0.likely }.sorted { $0.rssi > $1.rssi }
        HStack(spacing: 12) {
            ProgressView()
            Text(good.isEmpty ? "ვეძებ ადაპტერს…" : "აირჩიე ადაპტერი").font(.headline)
            Spacer()
        }.padding(.vertical, 6)
        ForEach(good) { row($0) }
        if !rest.isEmpty {
            Button { withAnimation { others.toggle() } } label: { RowLabel(icon: others ? "chevron.up" : "ellipsis", title: "სხვა მოწყობილობები (\(rest.count))", chevron: false).card() }.buttonStyle(PressStyle())
            if others { ForEach(rest) { row($0) } }
        }
    }

    private func row(_ d: BLEDevice) -> some View {
        Button { Task { await app.connect(.ble(d.id, d.name)) } } label: {
            RowLabel(icon: "dot.radiowaves.left.and.right", title: d.name, subtitle: d.rssi > -65 ? "ძლიერი სიგნალი" : d.rssi > -85 ? "საშუალო სიგნალი" : "სუსტი სიგნალი").card()
        }.buttonStyle(PressStyle())
    }
}

struct WiFiView: View {
    @Environment(AppModel.self) private var app
    @AppStorage("alek_wifi_host") private var host = "192.168.0.10"
    @AppStorage("alek_wifi_port") private var port = "35000"
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("ჯერ iPhone-ის პარამეტრებში შეუერთდი ადაპტერის Wi‑Fi ქსელს.").font(.body)
                field("მისამართი", $host, "wifiHost")
                field("პორტი", $port, "wifiPort")
                Button("დაკავშირება") { if let p { Task { await app.connect(.wifi(host.trimmingCharacters(in: .whitespaces), p)) } } }.buttonStyle(BigButton()).disabled(p == nil || host.isEmpty || app.link == .connecting).accessibilityIdentifier("wifiConnect")
                if app.link == .connecting { ProgressView("უკავშირდება…").frame(maxWidth: .infinity) }
            }.padding(20)
        }.screen("Wi‑Fi ადაპტერი")
    }
    private var p: UInt16? { UInt16(port.trimmingCharacters(in: .whitespaces)).flatMap { $0 == 0 ? nil : $0 } }
    private func field(_ t: String, _ b: Binding<String>, _ id: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(t).font(.headline)
            TextField(t, text: b).font(.title3).keyboardType(.numbersAndPunctuation).autocorrectionDisabled().textInputAutocapitalization(.never).accessibilityIdentifier(id)
                .padding(.horizontal, 14).frame(minHeight: 52).background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

struct AdapterHelpView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                step("1.circle.fill", "ჩართე ანთება", "ადაპტერი კონექტორში ბოლომდე ჩასვი. ნათურა უნდა ენთოს.")
                step("2.circle.fill", "შეამოწმე ტიპი", "iPhone მუშაობს Bluetooth LE (4.0+) ან Wi‑Fi ადაპტერთან. ძველ Bluetooth 2.0 ადაპტერს iOS ვერ ხედავს.")
                step("3.circle.fill", "არ დააწყვილო პარამეტრებიდან", "ადაპტერი მხოლოდ ამ აპში აირჩიე.")
                step("4.circle.fill", "დახურე სხვა აპები", "ადაპტერი ერთდროულად ერთ აპთან მუშაობს.")
            }.padding(20)
        }.screen("დახმარება")
    }
    private func step(_ i: String, _ t: String, _ s: String) -> some View { RowLabel(icon: i, title: t, subtitle: s, chevron: false).card() }
}

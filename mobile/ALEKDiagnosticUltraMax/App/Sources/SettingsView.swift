import SwiftUI
import UniformTypeIdentifiers
import AlekCore

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @AppStorage("alek_theme") private var theme = "system"
    @AppStorage("alek_icon") private var icon = "dark"
    @State private var importing = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("იერსახე").font(.headline)
                    Picker("იერსახე", selection: $theme) { Text("ავტომატური").tag("system"); Text("ნათელი").tag("light"); Text("მუქი").tag("dark") }.pickerStyle(.segmented).controlSize(.large).accessibilityIdentifier("theme")
                }.card()
                VStack(alignment: .leading, spacing: 12) {
                    Text("აპის ხატულა").font(.headline)
                    Picker("ხატულა", selection: $icon) { Text("მუქი").tag("dark"); Text("ნათელი").tag("light") }.pickerStyle(.segmented).controlSize(.large).accessibilityIdentifier("icon")
                        .onChange(of: icon) { _, v in UIApplication.shared.setAlternateIconName(v == "light" ? "AppIconLight" : nil) { e in if let e { Task { @MainActor in app.show("ხატულა ვერ შეიცვალა", e) } } } }
                }.card()
                VStack(alignment: .leading, spacing: 12) {
                    RowLabel(icon: "square.and.arrow.down", title: "მწარმოებლის ბაზა", subtitle: app.oem.map { "\($0.datasetName) · კოდი: \($0.entries.count) · ბლოკი: \($0.modules?.count ?? 0)" } ?? "JSON ფაილის იმპორტი", chevron: false)
                    Button("ფაილის არჩევა") { importing = true }.buttonStyle(SoftButton()).accessibilityIdentifier("importOEM")
                    if app.oem != nil { Button("ბაზის წაშლა", role: .destructive) { app.removeOEM() }.font(.headline).frame(maxWidth: .infinity, minHeight: 44) }
                }.card()
                NavigationLink { LicensesView() } label: { RowLabel(icon: "doc.text.fill", title: "წყაროები და ლიცენზიები").card() }.buttonStyle(PressStyle()).accessibilityIdentifier("licenses")
                VStack(spacing: 12) {
                    InfoRow(title: "ვერსია", value: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") + ")")
                    InfoRow(title: "ინტერნეტი", value: "არ სჭირდება")
                    InfoRow(title: "მონაცემები", value: "მხოლოდ ტელეფონში")
                }.card()
            }.padding(20)
        }
        .screen("პარამეტრები")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { r in
            switch r { case .success(let u): Task { await app.importOEM(u) }; case .failure(let e): app.show("ფაილი ვერ გაიხსნა", e) }
        }
    }
}

struct LicensesView: View {
    private struct Source: Identifiable { var id: String { name }; let name, use, license: String }
    private let list = [
        Source(name: "OBDb", use: "მოდელების სიგნალები. მონაცემები შეცვლილია: გადათარგმნილი და SQLite-ში გადატანილი", license: "CC BY-SA 4.0"),
        Source(name: "PSA-RE", use: "Peugeot, Citroën, DS, Opel ბლოკები", license: "Apache 2.0"),
        Source(name: "autodiag2", use: "ავტომობილები და ძრავები", license: "ODbL 1.0"),
        Source(name: "obdex", use: "შეცდომის კოდები", license: "CC0"),
        Source(name: "Wal33D/dtc-database", use: "შეცდომის კოდები", license: "MIT"),
        Source(name: "opendbc (comma.ai)", use: "ბლოკების მისამართები", license: "MIT"),
        Source(name: "Open Vehicle Monitoring System 3", use: "ელექტრომობილების სიგნალები", license: "MIT"),
        Source(name: "CanZE", use: "Renault, Dacia, smart: ბლოკების მონაცემები და შეცდომები", license: "GPL 3.0"),
        Source(name: "ddt4all", use: "Renault, Dacia, Nissan, smart: ბლოკების მისამართები", license: "GPL 3.0"),
        Source(name: "WiCAN", use: "მოდელების სიგნალები", license: "GPL 3.0"),
        Source(name: "arduino-psa-diag", use: "Peugeot, Citroën, DS, Opel: შეცდომის კოდები", license: "GPL 3.0"),
        Source(name: "Esco EV OBD Scanner (Esa Pelttari)", use: "Opel, Peugeot, Citroën, DS, Fiat, Jeep, Alfa Romeo ელექტრომობილები, Kia, Volvo. მონაცემები შეცვლილია: გადათარგმნილი და SQLite-ში გადატანილი", license: "CC BY 4.0"),
        Source(name: "ED_BMSdiag (MyLab-odyssey)", use: "smart Electric Drive: ბატარეის უჯრედები", license: "MIT"),
        Source(name: "evDash (nickn17)", use: "BMW i3: ბატარეა და ტემპერატურა", license: "MIT"),
        Source(name: "ev-obd-pids (Iternio)", use: "ელექტრომობილების სიგნალები", license: "Apache 2.0"),
        Source(name: "VW_Flash (bri3d)", use: "Volkswagen-ის ჯგუფის შეცდომის კოდები", license: "BSD 2-Clause"),
        Source(name: "Inter (შრიფტი)", use: "ლოგოს წარწერა", license: "SIL OFL 1.1")
    ]
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(list) { s in
                    VStack(alignment: .leading, spacing: 4) { Text(s.name).font(.headline); Text(s.use).font(.body).foregroundStyle(.secondary); Text(s.license).font(.body.weight(.medium)) }.card()
                }
                Text("სრული სია და ლიცენზიების ტექსტები პროექტის LICENSES საქაღალდეშია.").font(.body).foregroundStyle(.secondary)
            }.padding(20)
        }.screen("ლიცენზიები")
    }
}

// MARK: მხარდაჭერა

struct CoverageView: View {
    @Environment(AppModel.self) private var app
    @State private var makes: [String] = []
    @State private var q = ""
    var body: some View {
        let n = Catalog.norm(q)
        List {
            Section { SearchField(prompt: "მარკა", text: $q).listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
            Section { ForEach(n.isEmpty ? makes : makes.filter { Catalog.norm($0).contains(n) }, id: \.self) { m in NavigationLink { CoverageModels(make: m) } label: { Text(m).font(.title3).frame(minHeight: 44) }.listRowBackground(Color.card).accessibilityIdentifier("cover-" + m) } }
        }
        .scrollContentBackground(.hidden).screen(makes.isEmpty ? "მხარდაჭერა" : "მარკა: \(makes.count)")
        .task { if let c = app.catalog, makes.isEmpty { makes = await Task.detached { (try? c.makes()) ?? [] }.value } }
    }
}

struct CoverageModels: View {
    @Environment(AppModel.self) private var app
    let make: String
    @State private var models: [Catalog.Model] = []
    var body: some View {
        List(models) { m in
            NavigationLink { CoverageDetail(make: make, model: m) } label: { Text(m.name).font(.title3).frame(minHeight: 44) }.listRowBackground(Color.card).accessibilityIdentifier("coverModel")
        }
        .scrollContentBackground(.hidden).screen(make)
        .task { if let c = app.catalog { let m = make; models = await Task.detached { (try? c.models(make: m)) ?? [] }.value } }
    }
}

struct CoverageDetail: View {
    private struct Info: Sendable { let ecus: [String]; let signals: Int; let engines: Int; let related: String? }
    @Environment(AppModel.self) private var app
    let make: String
    let model: Catalog.Model
    @State private var info: Info?
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(BodyType.of(make: make, model: model.name).image).resizable().scaledToFit().frame(maxHeight: 170).accessibilityHidden(true)
                if let i = info {
                    VStack(spacing: 14) {
                        InfoRow(title: "ცნობილი ბლოკი", value: "\(i.ecus.count)")
                        InfoRow(title: "დამატებითი სიგნალი", value: "\(i.signals)")
                        InfoRow(title: "ძრავის ვარიანტი", value: "\(i.engines)")
                    }.card()
                    if let r = i.related { Text("ზუსტი სიგნალები არ არის; ხელმისაწვდომია მონათესავე \(r).").font(.body).card() }
                    if !i.ecus.isEmpty { VStack(alignment: .leading, spacing: 10) { ForEach(i.ecus, id: \.self) { Text($0).font(.body) } }.card() }
                    Text("ეს არის ბაზის მოცულობა. კონკრეტულ ავტომობილზე ბლოკების რაოდენობა კომპლექტაციაზეა დამოკიდებული.").font(.body).foregroundStyle(.secondary)
                } else { ProgressView().controlSize(.large).padding(40) }
            }.padding(20)
        }
        .screen(make + " " + model.name)
        .task {
            guard let c = app.catalog else { return }
            let (a, b) = (make, model.name)
            info = await Task.detached {
                let e = ((try? c.candidates(make: a, model: b, year: nil, is29: false)) ?? []).filter { $0.source != "ზოგადი" }
                let s = try? c.coverage(make: a, model: b)
                return Info(ecus: e.map(\.titleKA).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }, signals: s?.signals ?? 0, engines: (try? c.engines(make: a, model: b, year: nil).count) ?? 0, related: s?.related)
            }.value
        }
    }
}

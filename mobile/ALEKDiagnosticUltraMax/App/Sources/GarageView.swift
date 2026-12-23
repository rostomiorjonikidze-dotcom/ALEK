import SwiftUI
import AlekCore

/// შენახული ავტომობილები
struct GarageView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    var body: some View {
        NavigationStack {
            Group {
                if app.vehicles.isEmpty {
                    ScrollView { EmptyState(icon: "car.side.fill", title: "ავტომობილი არ არის", text: "აირჩიე მარკა და მოდელი: ასე აპი უფრო მეტ ბლოკს იპოვის.") { add } }
                } else {
                    List {
                        ForEach(app.vehicles) { v in
                            Button { app.select(v); dismiss() } label: {
                                HStack(spacing: 14) {
                                    Image(BodyType.of(make: v.make, model: v.model).image).resizable().scaledToFit().frame(width: 92).accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(v.title.isEmpty ? "უსახელო" : v.title).font(.headline).foregroundStyle(Color.primary)
                                        Text([v.year.map(String.init) ?? "", v.engine].filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(Color.secondary)
                                    }
                                    Spacer(minLength: 0)
                                    if v.id == app.vehicle.id { Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Health.ok.color).accessibilityLabel("არჩეულია") }
                                }.frame(minHeight: 60)
                            }
                            .listRowBackground(Color.card).accessibilityIdentifier("car-row")
                            .swipeActions { Button("წაშლა", role: .destructive) { app.delete(v) } }
                            .contextMenu { Button("წაშლა", systemImage: "trash", role: .destructive) { app.delete(v) } }
                        }
                        Section { add.listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
                    }.scrollContentBackground(.hidden)
                }
            }
            .screen("ავტომობილი")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("დახურვა") { dismiss() }.accessibilityIdentifier("close") } }
            .navigationDestination(isPresented: $adding) { MakePicker { v in app.save(v); adding = false; dismiss() } }
        }
    }
    private var add: some View { Button { adding = true } label: { Label("ავტომობილის დამატება", systemImage: "plus") }.buttonStyle(BigButton()).accessibilityIdentifier("addVehicle") }
}

/// მარკა → მოდელი → წელი → ძრავა. ბაზის კითხვა ფონურად ხდება.
struct MakePicker: View {
    @Environment(AppModel.self) private var app
    let done: (VehicleProfile) -> Void
    @State private var makes: [String] = []
    @State private var q = ""
    var body: some View {
        let n = Catalog.norm(q), l = n.isEmpty ? makes : makes.filter { Catalog.norm($0).contains(n) }
        List {
            Section { SearchField(prompt: "მარკა", text: $q).listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
            if n.isEmpty {
                Section { ForEach(Catalog.priorityMakes.filter(makes.contains), id: \.self) { row($0, "p-") } }
            }
            Section { ForEach(l, id: \.self) { row($0, "") } }
            if l.isEmpty, !q.isEmpty { Section { row(q.trimmingCharacters(in: .whitespaces), "own-", "გამოიყენე „\(q)“") } }
        }
        .scrollContentBackground(.hidden).screen("მარკა")
        .task { if let c = app.catalog, makes.isEmpty { makes = await Task.detached { (try? c.makes()) ?? [] }.value } }
    }
    private func row(_ m: String, _ p: String, _ t: String? = nil) -> some View {
        NavigationLink { ModelPicker(make: m, done: done) } label: { Text(t ?? m).font(.title3).frame(minHeight: 44) }.listRowBackground(Color.card).accessibilityIdentifier("make-" + p + m)
    }
}

struct ModelPicker: View {
    @Environment(AppModel.self) private var app
    let make: String
    let done: (VehicleProfile) -> Void
    @State private var models: [Catalog.Model] = []
    @State private var q = ""
    var body: some View {
        let n = Catalog.norm(q), l = n.isEmpty ? models : models.filter { Catalog.norm($0.name).contains(n) }
        List {
            Section { SearchField(prompt: "მოდელი", text: $q).listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
            Section {
                ForEach(l) { m in
                    NavigationLink { YearPicker(make: make, model: m, done: done) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.name).font(.title3)
                            if let a = m.y0 { Text(String(a) + " – " + (m.y1.map(String.init) ?? "დღემდე")).font(.subheadline).foregroundStyle(Color.secondary) }
                        }.frame(minHeight: 44)
                    }.listRowBackground(Color.card).accessibilityIdentifier("model-" + m.name)
                }
                if l.isEmpty, !q.isEmpty {
                    NavigationLink { YearPicker(make: make, model: Catalog.Model(name: q.trimmingCharacters(in: .whitespaces), y0: nil, y1: nil), done: done) } label: { Text("გამოიყენე „\(q)“").font(.title3).frame(minHeight: 44) }.listRowBackground(Color.card)
                }
            }
        }
        .scrollContentBackground(.hidden).screen(make)
        .task { if let c = app.catalog, models.isEmpty { let m = make; models = await Task.detached { (try? c.models(make: m)) ?? [] }.value } }
    }
}

struct YearPicker: View {
    let make: String
    let model: Catalog.Model
    let done: (VehicleProfile) -> Void
    @State private var more = false
    var body: some View {
        let y = model.years(now: Calendar(identifier: .gregorian).component(.year, from: .now))
        ScrollView {
            VStack(spacing: 24) {
                grid(y.known)
                if more { grid(y.other).transition(.opacity) } else if !y.other.isEmpty {
                    Button { withAnimation(.smooth) { more = true } } label: { Label("სხვა წელი", systemImage: "calendar") }.buttonStyle(SoftButton()).accessibilityIdentifier("year-more")
                }
            }.padding(20)
        }.screen("წელი")
    }
    private func grid(_ l: [Int]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 12) {
            ForEach(l, id: \.self) { y in
                NavigationLink { EnginePicker(make: make, model: model.name, year: y, done: done) } label: {
                    Text(String(y)).font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 56).background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }.buttonStyle(PressStyle()).accessibilityIdentifier("year-\(y)")
            }
        }
    }
}

struct EnginePicker: View {
    @Environment(AppModel.self) private var app
    let make: String, model: String, year: Int
    let done: (VehicleProfile) -> Void
    @State private var engines: [EngineConfig]?
    var body: some View {
        List {
            Section { Button { save("") } label: { Text("არ ვიცი").font(.title3).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }.listRowBackground(Color.card).accessibilityIdentifier("engine-unknown") }
            Section {
                ForEach(names, id: \.title) { e in
                    Button { save(e.title) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.title).font(.title3).foregroundStyle(Color.primary)
                            if !e.detail.isEmpty { Text(e.detail).font(.subheadline).foregroundStyle(Color.secondary) }
                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }.listRowBackground(Color.card)
                }
            }
        }
        .scrollContentBackground(.hidden).screen("ძრავა")
        .overlay { if engines == nil { ProgressView().controlSize(.large) } }
        .task { if let c = app.catalog, engines == nil { let (a, b, y) = (make, model, year); engines = await Task.detached { (try? c.engines(make: a, model: b, year: y)) ?? [] }.value } }
    }
    private struct Name { let title: String; let detail: String }
    private var names: [Name] {
        var seen = Set<String>()
        return (engines ?? []).compactMap { e in
            let t = [e.name.isEmpty ? e.version : e.name, e.code == e.name ? "" : e.code].filter { !$0.isEmpty }.joined(separator: " · ")
            guard !t.isEmpty, seen.insert(t).inserted else { return nil }
            return Name(title: t, detail: [Self.fuel(e.fuel), e.kw.map { "\(Int($0.rounded())) კვტ (\(Int(($0 * 1.35962).rounded())) ცხ.ძ.)" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
        }
    }
    /// ბაზაში საწვავი ქართულადაა; უცნობი კოდი არ ჩანს
    private static func fuel(_ s: String) -> String { s.unicodeScalars.contains { (0x10D0...0x10FF).contains($0.value) } ? s : "" }
    private func save(_ e: String) { done(VehicleProfile(make: make, model: model, year: year, engine: e)) }
}

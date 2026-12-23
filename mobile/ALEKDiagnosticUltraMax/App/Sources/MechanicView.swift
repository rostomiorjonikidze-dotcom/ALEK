import SwiftUI
import AlekCore

struct MechanicTab: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    group("შეცდომები") {
                        tool("trash.fill", "შეცდომების წაშლა", "clear") { ClearView(only: nil) }
                        tool("magnifyingglass", "კოდის ძებნა", "search") { DTCSearchView() }
                        tool("camera.fill", "შეცდომის მომენტი", "freeze") { FreezeView() }
                    }
                    group("შემოწმება") {
                        tool("checklist", "მზადყოფნა", "readiness") { ReadinessView() }
                        tool("chart.bar.doc.horizontal", "შიდა ტესტები", "monitors") { MonitorsView() }
                        tool("minus.plus.batteryblock.fill", "ბატარეა", "battery") { BatteryView() }
                        tool("number", "VIN და პროგრამა", "ident") { IdentView() }
                    }
                    group("სპეციალისტისთვის") {
                        tool("point.3.connected.trianglepath.dotted", "ბლოკების ძებნა", "sweep") { SweepView() }
                        tool("terminal.fill", "ტერმინალი", "terminal") { TerminalView() }
                        tool("cable.connector", "ადაპტერი", "adapter") { AdapterView() }
                        tool("list.bullet.rectangle", "ჟურნალი", "log") { LogView() }
                    }
                    group("აპლიკაცია") {
                        tool("car.2.fill", "მხარდაჭერა", "coverage") { CoverageView() }
                        tool("gearshape.fill", "პარამეტრები", "settings") { SettingsView() }
                    }
                }.padding(20)
            }.screen("მექანიკოსი")
        }
    }
    private func group<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(t).font(.title3.weight(.semibold)).padding(.leading, 4).accessibilityAddTraits(.isHeader)
            VStack(spacing: 10) { c() }
        }
    }
    private func tool<D: View>(_ i: String, _ t: String, _ id: String, @ViewBuilder _ d: @escaping () -> D) -> some View {
        NavigationLink { d() } label: { RowLabel(icon: i, title: t).card(12) }.buttonStyle(PressStyle()).accessibilityIdentifier("tool-" + id)
    }
}

// MARK: წაშლა

struct ClearView: View {
    @Environment(AppModel.self) private var app
    let only: String?
    @State private var asking = false
    @State private var working = false
    @State private var done = false
    @State private var error: String?
    private var modules: [ModuleReport] { (app.report?.modules ?? []).filter { !$0.dtcs.isEmpty && (only == nil || $0.id == only) } }
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if app.simulation { SimulationBadge() }
                if working { ProgressView("იშლება…").controlSize(.large).padding(40) } else if !app.connected { NeedAdapter() } else if app.report == nil {
                    EmptyState(icon: "waveform.path.ecg", title: "ჯერ შეამოწმე", text: "წაშლამდე საჭიროა სრული დიაგნოსტიკა.") { Button("სრული დიაგნოსტიკა") { app.scan() }.buttonStyle(BigButton()) }
                } else if modules.isEmpty {
                    EmptyState(icon: "checkmark.circle.fill", title: done ? "წაშლილია" : "წასაშლელი არაფერია", text: done ? "ხელახალმა წაკითხვამ შეცდომა აღარ აჩვენა. თუ მიზეზი დარჩა, კოდი დაბრუნდება." : "ბოლო შემოწმებაში შეცდომა არ არის.")
                } else {
                    if done { Text("ნაწილი დარჩა: მიზეზი ჯერ არ არის აღმოფხვრილი ან ბლოკმა წაშლა არ დაუშვა.").font(.body).card() }
                    ForEach(modules) { m in RowLabel(icon: m.health.icon, tint: m.health.color, title: m.titleKA, subtitle: m.dtcs.map(\.raw.full).joined(separator: ", "), chevron: false).card() }
                    VStack(alignment: .leading, spacing: 10) {
                        Label("ძრავა გამორთე, ანთება დატოვე ჩართული", systemImage: "key.fill")
                        Label("წაშლა მიზეზს არ აგვარებს", systemImage: "wrench.fill")
                        Label("ახლანდელი ანგარიში ისტორიაში დარჩება", systemImage: "clock.arrow.circlepath")
                    }.font(.body).card()
                    Button { asking = true } label: { Label("შეცდომების წაშლა", systemImage: "trash.fill") }.buttonStyle(BigButton(tint: Color(red: 0.78, green: 0.16, blue: 0.16))).accessibilityIdentifier("clearNow")
                }
                if let error { Text(error).font(.body).foregroundStyle(Health.fault.color).card() }
            }.padding(20)
        }
        .screen("შეცდომების წაშლა")
        .confirmationDialog("ნამდვილად წავშალო?", isPresented: $asking, titleVisibility: .visible) {
            Button("დიახ, წაშალე", role: .destructive) { Task { await go() } }
            Button("გაუქმება", role: .cancel) {}
        } message: { Text("ძრავა გამორთული უნდა იყოს.") }
    }
    private func go() async { working = true; error = await app.clear(modules, confirmed: true); done = error == nil; working = false }
}

// MARK: ძებნა

struct DTCSearchView: View {
    @Environment(AppModel.self) private var app
    @State private var q = ""
    @State private var hits: [Catalog.DTCHit] = []
    var body: some View {
        List {
            Section { SearchField(prompt: "კოდი ან სიტყვა, მაგ. P0299", text: $q).listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
            Section {
                ForEach(hits) { h in
                    NavigationLink { DTCLookup(code: h.code) } label: {
                        VStack(alignment: .leading, spacing: 3) { Text(h.code).font(.headline.monospaced()); Text(h.titleKA).font(.body) }.frame(minHeight: 48)
                    }.listRowBackground(Color.card).accessibilityIdentifier("hit-" + h.code)
                }
            }
        }
        .scrollContentBackground(.hidden).screen("კოდის ძებნა")
        .overlay { if hits.isEmpty { EmptyState(icon: "text.magnifyingglass", title: q.isEmpty ? "ჩაწერე კოდი" : "ვერ მოიძებნა", text: q.isEmpty ? "მუშაობს ინტერნეტის გარეშე." : "სცადე კოდის დასაწყისი ან სხვა სიტყვა.").allowsHitTesting(false) } }
        .task(id: q) {
            guard let c = app.catalog else { return }
            try? await Task.sleep(for: .milliseconds(200))
            if Task.isCancelled { return }
            let s = q, m = app.car.make
            let r = await Task.detached { (try? c.searchDTC(s, make: m)) ?? [] }.value
            if !Task.isCancelled { hits = r }
        }
    }
}

struct DTCLookup: View {
    @Environment(AppModel.self) private var app
    let code: String
    @State private var info: DTCInfo?
    var body: some View {
        Group {
            if let info { DTCView(info: info, code: code, health: info.severity >= 3 ? .fault : .warning, states: [], searchable: true) } else { ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity).screen(code) }
        }.task { if let c = app.catalog { let (k, m) = (code, app.car.make); info = await Task.detached { try? c.dtc(RawDTC(code: k, raw: k, states: []), make: m.isEmpty ? nil : m) }.value } }
    }
}

// MARK: ერთჯერადი წაკითხვები

struct FreezeView: View {
    var body: some View {
        ScrollView {
            ToolTask(load: { try await $0.freezeFrame() }) { f in
                if let f, !f.items.isEmpty {
                    VStack(spacing: 14) { InfoRow(title: "შეცდომა", value: f.code); Divider(); ForEach(f.items) { InfoRow(title: $0.title, value: $0.value) } }.card()
                } else { EmptyState(icon: "camera", title: "ჩანაწერი არ არის", text: "ბლოკი ამ მონაცემებს მხოლოდ მაშინ ინახავს, როცა ძრავის შეცდომა დადასტურდება.") }
            }.padding(20)
        }.screen("შეცდომის მომენტი")
    }
}

struct ReadinessView: View {
    var body: some View {
        ScrollView {
            ToolTask(load: { try await $0.readiness() }) { r in
                if let r {
                    VStack(spacing: 14) {
                        RowLabel(icon: "engine.combustion.fill", tint: r.mil ? Health.fault.color : Health.ok.color, title: r.mil ? "ძრავის ნათურა ანთია" : "ძრავის ნათურა ჩამქრალია", subtitle: "დადასტურებული შეცდომა: \(r.dtcCount)", chevron: false).card()
                        VStack(spacing: 12) {
                            ForEach(r.monitors.filter(\.available)) { m in
                                RowLabel(icon: m.complete ? "checkmark.circle.fill" : "clock.fill", tint: m.complete ? Health.ok.color : Health.warning.color, title: m.titleKA, subtitle: m.complete ? "დასრულებულია" : "ჯერ არ დასრულებულა", chevron: false)
                            }
                        }.card()
                        Text(r.allComplete ? "ყველა შემოწმება დასრულებულია." : "დაუსრულებელი შემოწმება ნიშნავს, რომ ბლოკს ჯერ არ აქვს საკმარისი მონაცემი. გაიარე 50–100 კმ სხვადასხვა რეჟიმში.").font(.body).foregroundStyle(.secondary)
                    }
                } else { EmptyState(icon: "checklist", title: "მონაცემი არ არის", text: "ძრავის ბლოკმა ამ მოთხოვნას არ უპასუხა.") }
            }.padding(20)
        }.screen("მზადყოფნა")
    }
}

struct MonitorsView: View {
    var body: some View {
        ScrollView {
            ToolTask(load: { try await $0.monitorTests() }) { l in
                if l.isEmpty { EmptyState(icon: "chart.bar.doc.horizontal", title: "ტესტები არ არის", text: "ძრავის ბლოკი შიდა ტესტების შედეგს არ გასცემს.") } else {
                    LazyVStack(spacing: 12) {
                        ForEach(Array(l.sorted { !$0.passed && $1.passed }.enumerated()), id: \.offset) { _, t in
                            VStack(alignment: .leading, spacing: 8) {
                                RowLabel(icon: t.passed ? "checkmark.circle.fill" : "xmark.octagon.fill", tint: t.passed ? Health.ok.color : Health.fault.color, title: t.titleKA, subtitle: String(format: "ტესტი %02X", Int(t.tid)), chevron: false)
                                InfoRow(title: "შედეგი", value: n(t.value, t.unit))
                                InfoRow(title: "დასაშვები", value: n(t.min, "") + " … " + n(t.max, t.unit))
                            }.card()
                        }
                    }
                }
            }.padding(20)
        }.screen("შიდა ტესტები")
    }
    private func n(_ v: Double, _ u: String) -> String { SignalDef.number(v, v == v.rounded() ? 0 : abs(v) < 1 ? 4 : 2) + (u.isEmpty ? "" : " " + u) }
}

struct IdentView: View {
    private struct Info: Sendable { let vin: VIN?; let items: [IdentItem] }
    var body: some View {
        ScrollView {
            ToolTask(load: { Info(vin: try await $0.readVIN(), items: try await $0.calibration()) }) { i in
                VStack(spacing: 14) {
                    VStack(spacing: 14) {
                        InfoRow(title: "VIN", value: i.vin?.text ?? "არ წაიკითხა")
                        if let m = i.vin?.make { InfoRow(title: "მარკა", value: m) }
                        if let c = i.vin?.country { InfoRow(title: "ქვეყანა", value: c) }
                        if let y = i.vin?.year { InfoRow(title: "წელი", value: String(y)) }
                    }.card()
                    if !i.items.isEmpty { VStack(spacing: 14) { ForEach(i.items) { InfoRow(title: $0.title, value: $0.value) } }.card() }
                }
            }.padding(20)
        }.screen("VIN და პროგრამა")
    }
}

// MARK: ბატარეა

struct BatteryView: View {
    @Environment(AppModel.self) private var app
    @State private var v: Double?
    @State private var low: Double?
    @State private var rpm: Double?
    @State private var error: String?
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if app.simulation { SimulationBadge() }
                if !app.connected { NeedAdapter() } else if let v {
                    let r = Advisor.battery(v, engineRunning: (rpm ?? 0) > 300)
                    Text(String(format: "%.1f ვ", v)).font(.system(size: 64, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText()).foregroundStyle(r.1.color).accessibilityIdentifier("voltage")
                    RowLabel(icon: r.1.icon, tint: r.1.color, title: r.0, subtitle: (rpm ?? 0) > 300 ? "ძრავა მუშაობს" : "ძრავა გამორთულია", chevron: false).card()
                    if let low { InfoRow(title: "ყველაზე დაბალი", value: String(format: "%.1f ვ", low)).card() }
                    Text("გამორთული ძრავით ნორმაა 12.4–12.8 ვ, ჩართულით 13.5–14.8 ვ. დაქოქვისას 9.6 ვ-ზე დაბლა ჩავარდნა სუსტ ბატარეაზე მიუთითებს.").font(.body).foregroundStyle(.secondary)
                } else if let error { EmptyState(icon: "exclamationmark.triangle", title: "ძაბვა ვერ წაიკითხა", text: error) } else { ProgressView().controlSize(.large).padding(40) }
            }.padding(20)
        }
        .screen("ბატარეა")
        .task(id: app.connected) {
            guard app.connected else { return }
            do {
                let c = try await app.use { try await $0.saeCommands().first { $0.payload == [0x01, 0x0C] } }
                while !Task.isCancelled {
                    let r = try await app.use { e -> (Double?, Double?) in
                        let volts = try await e.voltage()
                        guard let c else { return (volts, nil) }
                        return (volts, try await e.poll([c]).first?.number)
                    }
                    guard let x = r.0 else { error = "ადაპტერი ძაბვას არ ზომავს"; return }
                    withAnimation { v = x }
                    low = min(low ?? x, x); rpm = r.1
                    try await Task.sleep(for: .milliseconds(500))
                }
            } catch is CancellationError {} catch { self.error = error.localizedDescription; v = nil }
        }
    }
}

// MARK: სპეციალისტი

struct SweepView: View {
    @Environment(AppModel.self) private var app
    @State private var p: Double?
    @State private var found: [ECUAddress]?
    @State private var error: String?
    @State private var task: Task<Void, Never>?
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if app.simulation { SimulationBadge() }
                if !app.connected { NeedAdapter() } else if let p {
                    VStack(spacing: 14) { ProgressView(value: p); Text("მისამართების შემოწმება: \(Int(p * 100))%").font(.body) }.card()
                    Button("შეჩერება") { task?.cancel() }.buttonStyle(SoftButton()).accessibilityIdentifier("sweepStop")
                } else {
                    if let found {
                        Text(found.isEmpty ? "დამატებითი ბლოკი არ აღმოჩნდა" : "ნაპოვნია: \(found.count)").font(.title3.weight(.semibold))
                        if !found.isEmpty { VStack(spacing: 12) { ForEach(found, id: \.self) { a in InfoRow(title: name(a), value: a.label) } }.card() }
                    } else { EmptyState(icon: "point.3.connected.trianglepath.dotted", title: "ქსელის სრული ძებნა", text: "აპი მოძებნის ბლოკებს, რომლებიც ბაზაში არ არის. გრძელდება რამდენიმე წუთი; ავტომობილში არაფერი იცვლება.") }
                    if let error { Text(error).font(.body).card() }
                    Button(found == nil ? "დაწყება" : "ხელახლა") { go() }.buttonStyle(BigButton()).accessibilityIdentifier("sweepStart")
                }
            }.padding(20)
        }.screen("ბლოკების ძებნა").onDisappear { task?.cancel() }
    }
    private func name(_ a: ECUAddress) -> String {
        if let m = app.report?.modules.first(where: { $0.reachable && $0.address.req == a.req && $0.address.ext == a.ext && $0.address.line == a.line }) { return m.titleKA }
        return (try? app.catalog?.unitTitle(a, make: app.vehicle.make)) ?? "უცნობი ბლოკი"
    }
    private func go() {
        p = 0; error = nil
        task = Task {
            do { found = try await app.use(bus: false) { [pref = app.preferred, make = app.vehicle.make] e in try await e.sweepAll(make: make, preferred: pref) { x, _ in Task { @MainActor in if p != nil { p = x } } } } } catch is CancellationError {} catch { self.error = error.localizedDescription }
            p = nil
        }
    }
}

struct TerminalView: View {
    @Environment(AppModel.self) private var app
    private struct Line: Identifiable { let id = UUID(); let out: Bool; let text: String }
    @State private var cmd = ""
    @State private var lines: [Line] = []
    @State private var working = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if app.simulation { SimulationBadge() }
                if !app.connected { NeedAdapter() } else {
                    HStack(spacing: 10) {
                        TextField("მაგ. 010C", text: $cmd).font(.title3.monospaced()).textInputAutocapitalization(.characters).autocorrectionDisabled().submitLabel(.send).onSubmit { send(cmd) }.accessibilityIdentifier("terminalInput")
                            .padding(.horizontal, 14).frame(minHeight: 52).background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        Button { send(cmd) } label: { Image(systemName: "paperplane.fill").font(.title2).foregroundStyle(.white).frame(width: 56, height: 52).background(Color.buttonTop, in: RoundedRectangle(cornerRadius: 16, style: .continuous)) }.disabled(cmd.isEmpty || working).accessibilityLabel("გაგზავნა").accessibilityIdentifier("terminalSend")
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) { ForEach(["ATRV", "ATDP", "0100", "010C", "0902", "03"], id: \.self) { c in Button(c) { send(c) }.font(.headline.monospaced()).padding(.horizontal, 14).frame(minHeight: 44).background(Color.raised, in: Capsule()).disabled(working) } }
                    }
                    Text("დაშვებულია მხოლოდ წამკითხველი ბრძანებები. ჩაწერა და კოდირება დაბლოკილია.").font(.body).foregroundStyle(.secondary)
                    ForEach(lines.reversed()) { l in Text((l.out ? "› " : "") + l.text).font(.body.monospaced()).foregroundStyle(l.out ? Color.accentColor : .primary).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                }
            }.padding(20)
        }.screen("ტერმინალი")
    }
    private func send(_ s: String) {
        let c = s.uppercased().trimmingCharacters(in: .whitespaces)
        guard !c.isEmpty, !working else { return }
        cmd = ""; working = true
        lines.append(Line(out: true, text: c))
        Task {
            var t: String
            if DiagnosticEngine.terminalAllowed(c) { do { t = try await app.use { try await $0.terminal(c) } } catch { t = error.localizedDescription } } else { t = "ეს ბრძანება დაბლოკილია" }
            if t.isEmpty { t = "პასუხი არ არის" }
            lines.append(Line(out: false, text: t.replacingOccurrences(of: "\r", with: "\n")))
            if lines.count > 200 { lines.removeFirst(lines.count - 200) }
            working = false
        }
    }
}

struct AdapterView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let a = app.adapter, app.connected {
                    if app.simulation { SimulationBadge() }
                    VStack(spacing: 6) {
                        Text("\(a.score)").font(.system(size: 64, weight: .bold, design: .rounded)).foregroundStyle(a.score >= 90 ? Health.ok.color : a.score >= 65 ? Health.warning.color : Health.fault.color)
                        Text("შესაძლებლობა 100-დან: \(a.gradeKA)").font(.headline).multilineTextAlignment(.center)
                    }.frame(maxWidth: .infinity).card()
                    VStack(spacing: 14) {
                        InfoRow(title: "სახელი", value: app.linkName)
                        InfoRow(title: "ვერსია", value: a.id.isEmpty ? "უცნობი" : a.id)
                        if let s = a.stn { InfoRow(title: "ჩიპი", value: s) }
                        if let v = a.voltage { InfoRow(title: "ძაბვა", value: String(format: "%.1f ვ", v)) }
                        InfoRow(title: "დაყოვნება", value: "\(Int(a.latencyMs.rounded())) მწმ")
                        InfoRow(title: "არ უჭერს მხარს", value: a.unsupported.isEmpty ? "არაფერი აკლია" : a.unsupported.sorted().joined(separator: ", "))
                    }.card()
                    Text(a.score >= 90 ? "ადაპტერი ყველა ფუნქციას უჭერს მხარს." : a.score >= 65 ? "ბლოკების უმეტესობა წაიკითხება. ზოგი მისამართი შეიძლება მიუწვდომელი იყოს." : "ეს გამარტივებული ასლია: ძრავის მონაცემები წაიკითხება, სხვა ბლოკების ნაწილი — ვერა.").font(.body).foregroundStyle(.secondary)
                } else { NeedAdapter() }
            }.padding(20)
        }.screen("ადაპტერი")
    }
}

struct LogView: View {
    @Environment(AppModel.self) private var app
    @State private var lines: [ELMChannel.LogLine] = []
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                if !app.connected { NeedAdapter() } else if lines.isEmpty { EmptyState(icon: "list.bullet.rectangle", title: "ჩანაწერი არ არის", text: "აქ ჩანს ადაპტერთან გაცვლილი ბრძანებები.") } else {
                    ForEach(Array(lines.suffix(400).reversed().enumerated()), id: \.offset) { _, l in
                        Text((l.out ? "› " : "‹ ") + l.text.replacingOccurrences(of: "\r", with: " ⏎ ")).font(.callout.monospaced()).foregroundStyle(l.out ? Color.accentColor : .primary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }.padding(20)
        }
        .screen("ჟურნალი")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if !lines.isEmpty {
                    Button {
                        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                        let t = (app.simulation ? "სიმულაცია\n" : "") + lines.map { f.string(from: $0.time) + ($0.out ? " > " : " < ") + $0.text.replacingOccurrences(of: "\r", with: "\\r") }.joined(separator: "\n")
                        app.share(name: "ALEK_ჟურნალი.txt") { Data(t.utf8) }
                    } label: { Image(systemName: "square.and.arrow.up").frame(minWidth: 44, minHeight: 44) }.accessibilityLabel("გაზიარება").accessibilityIdentifier("shareLog")
                }
            }
        }
        .task(id: app.connected) { while !Task.isCancelled, let e = app.engine { lines = await e.channel.log; try? await Task.sleep(for: .seconds(2)) } }
    }
}

import SwiftUI
import AlekCore

struct ScanTab: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        NavigationStack {
            Group {
                if let p = app.progress { ScanProgressView(p: p) } else if let r = app.report { ReportView(report: r, current: true) } else { start }
            }
            .animation(.easeInOut(duration: 0.35), value: app.scanning)
            .screen("დიაგნოსტიკა")
        }
    }
    private var start: some View {
        ScrollView {
            VStack(spacing: 20) {
                EmptyState(icon: "waveform.path.ecg", title: "სრული დიაგნოსტიკა", text: "აპი ამოიცნობს ავტომობილს, იპოვის ბლოკებს და წაიკითხავს შეცდომებს. ამას რამდენიმე წუთი სჭირდება. მანქანა გაჩერებული უნდა იყოს, ანთება კი ჩართული. არაფერი იცვლება და არ იშლება.") {
                    Button("დაწყება") { app.scan() }.buttonStyle(BigButton()).disabled(app.catalog == nil).accessibilityIdentifier("startScan")
                }
                if let r = app.latest {
                    NavigationLink { ReportView(report: r, current: false) } label: { RowLabel(icon: r.overall.icon, tint: r.overall.color, title: "ბოლო შედეგი", subtitle: "\(ReportBuilder.date(r.date)) · შეცდომა: \(r.dtcCount)").card() }.buttonStyle(PressStyle()).accessibilityIdentifier("lastResult")
                }
            }.padding(20)
        }
    }
}

struct ScanProgressView: View {
    @Environment(AppModel.self) private var app
    let p: ScanProgress
    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                if app.simulation { SimulationBadge() }
                ZStack {
                    Circle().stroke(Color.raised, lineWidth: 14)
                    Circle().trim(from: 0, to: max(0.01, p.fraction)).stroke(LinearGradient(colors: [Color.accentColor, Health.ok.color], startPoint: .top, endPoint: .bottom), style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        .rotationEffect(.degrees(-90)).animation(.easeOut(duration: 0.4), value: p.fraction)
                    Text("\(Int(p.fraction * 100))%").font(.system(size: 48, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                }.frame(width: 200, height: 200).padding(.top, 10).accessibilityElement(children: .ignore).accessibilityLabel("შესრულდა \(Int(p.fraction * 100)) პროცენტი")
                VStack(spacing: 6) {
                    Text(app.link == .restoring ? "კავშირი აღდგება…" : p.phase.titleKA).font(.title2.weight(.semibold))
                    Text(p.detail.isEmpty ? " " : p.detail).font(.body).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
                }.multilineTextAlignment(.center)
                HStack(spacing: 12) { count("ბლოკი", p.found, Health.ok.color); count("შეცდომა", p.dtcs, p.dtcs > 0 ? Health.fault.color : .primary) }
                Button("შეჩერება") { app.cancelScan() }.buttonStyle(SoftButton()).accessibilityIdentifier("cancelScan")
            }.padding(20)
        }
    }
    private func count(_ t: String, _ n: Int, _ c: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(n)").font(.system(.largeTitle, design: .rounded).weight(.bold)).foregroundStyle(c).contentTransition(.numericText())
            Text(t).font(.body).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).card()
    }
}

// MARK: შედეგი

struct ReportView: View {
    @Environment(AppModel.self) private var app
    let report: ScanReport
    /// ახლანდელი შემოწმება: ბლოკთან ცოცხალი კავშირი შესაძლებელია
    let current: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if report.simulation { SimulationBadge() }
                CarMap(report: report)
                summary
                if report.dtcCount > 0 {
                    NavigationLink { PlanView(report: report) } label: { RowLabel(icon: "lightbulb.fill", tint: Health.warning.color, title: "რა ვქნა?", subtitle: "შესამოწმებელი ნაბიჯები რიგის მიხედვით").card() }.buttonStyle(PressStyle()).accessibilityIdentifier("plan")
                }
                if let u = report.uncheckedKA {
                    NavigationLink { UncheckedView(report: report) } label: { RowLabel(icon: Health.unknown.icon, tint: Health.unknown.color, title: u, subtitle: "რატომ და რა არის საჭირო").card() }.buttonStyle(PressStyle()).accessibilityIdentifier("unchecked")
                }
                zones
                NavigationLink { DetailsView(report: report) } label: { RowLabel(icon: "info.circle", title: "დეტალები", subtitle: report.notes.isEmpty ? nil : "შენიშვნა: \(report.notes.count)").card() }.buttonStyle(PressStyle()).accessibilityIdentifier("details")
                if let old = Comparison.previous(of: report, in: app.history) {
                    NavigationLink { CompareView(old: old, new: report) } label: { RowLabel(icon: "arrow.left.arrow.right", title: "წინასთან შედარება", subtitle: ReportBuilder.date(old.date)).card() }.buttonStyle(PressStyle()).accessibilityIdentifier("compare")
                }
                if current { Button("ხელახლა შემოწმება") { app.scan() }.buttonStyle(SoftButton()).accessibilityIdentifier("rescan") }
            }.padding(20)
        }
        .screen(report.vehicle.title.isEmpty ? "შედეგი" : report.vehicle.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { app.share(name: file("pdf")) { ReportPDF.make(report) } } label: { Label("PDF ანგარიში", systemImage: "doc.richtext") }
                    Button { app.share(name: file("csv")) { Data(ReportBuilder.csv(report).utf8) } } label: { Label("ცხრილი (CSV)", systemImage: "tablecells") }
                    Button { app.share(name: file("txt")) { Data(ReportBuilder.text(report).utf8) } } label: { Label("ტექსტი", systemImage: "text.alignleft") }
                } label: { Image(systemName: "square.and.arrow.up").frame(minWidth: 44, minHeight: 44) }.accessibilityLabel("გაზიარება").accessibilityIdentifier("share")
            }
        }
    }

    private func file(_ e: String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd_HH-mm"
        return "ALEK_\(report.simulation ? "DEMO_" : "")\(f.string(from: report.date)).\(e)"
    }

    private var summary: some View {
        let g = Dictionary(grouping: report.modules, by: \.health).mapValues(\.count)
        return HStack(spacing: 8) {
            ForEach([Health.fault, .warning, .ok, .unknown], id: \.self) { h in
                VStack(spacing: 4) {
                    Image(systemName: h.icon).font(.title3).foregroundStyle(h.color)
                    Text("\(g[h] ?? 0)").font(.system(.title2, design: .rounded).weight(.bold))
                }.frame(maxWidth: .infinity).accessibilityElement(children: .ignore).accessibilityLabel("\(h.titleKA): \(g[h] ?? 0)")
            }
        }.card(12)
    }

    private var zones: some View {
        let l = Zone.all.enumerated().compactMap { i, z -> (id: String, title: String, icon: String, h: Health, n: Int, i: Int)? in
            let m = report.modules.filter { $0.zone == z.id }
            return m.isEmpty ? nil : (z.id, z.titleKA, z.icon, report.health(zone: z.id), m.reduce(0) { $0 + $1.dtcs.count }, i)
        }.sorted { ($0.h, $1.i) > ($1.h, $0.i) }
        return CardGrid {
            ForEach(l, id: \.id) { z in
                NavigationLink { ZoneView(report: report, zone: z.id, current: current) } label: { ZoneTile(title: z.title, icon: z.icon, health: z.h, count: z.n) }.buttonStyle(PressStyle()).accessibilityIdentifier("zone-" + z.id)
            }
        }
    }
}

struct ZoneTile: View {
    let title: String, icon: String, health: Health, count: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Image(systemName: icon).font(.title2).foregroundStyle(health.color).frame(height: 28)
                Spacer()
                Image(systemName: health.icon).font(.title3).foregroundStyle(health.color)
            }
            TileTitle(text: title, lines: 2).font(.headline).foregroundStyle(.primary)
            Text(count > 0 ? "შეცდომა: \(count)" : health == .ok ? "წესრიგშია" : "არ შემოწმებულა").font(.subheadline.weight(.medium)).foregroundStyle(count > 0 ? .primary : .secondary)
        }
        .card(14)
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(health.color.opacity(health == .unknown ? 0.25 : 0.7), lineWidth: 2))
        .accessibilityElement(children: .ignore).accessibilityLabel("\(title), \(health.titleKA)\(count > 0 ? ", შეცდომა \(count)" : "")")
    }
}

/// ავტომობილის გვერდხედი ზონების ფერადი ნიშნულებით (ღილაკები ქვემოთ, ცალკე ბარათებადაა)
struct CarMap: View {
    let report: ScanReport
    @State private var on = false
    var body: some View {
        let b = BodyType.of(make: report.vehicle.make, model: report.vehicle.model), spots = (BodyType.spots[b] ?? [:]).sorted { $0.key < $1.key }
        Image(b.image).resizable().scaledToFit()
            .overlay {
                GeometryReader { g in
                    ForEach(Array(spots.enumerated()), id: \.element.key) { i, s in
                        let m = report.modules.filter { $0.zone == s.key }
                        if !m.isEmpty {
                            Circle().fill(report.health(zone: s.key).color).frame(width: 16, height: 16).overlay(Circle().strokeBorder(.white, lineWidth: 2.5)).shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                                .scaleEffect(on ? 1 : 0.01).animation(.spring(duration: 0.5, bounce: 0.4).delay(Double(i) * 0.04), value: on)
                                .position(x: g.size.width * s.value.x, y: g.size.height * s.value.y)
                        }
                    }
                }
            }
            .frame(maxHeight: 220).frame(maxWidth: .infinity).accessibilityHidden(true).onAppear { on = true }
    }
}

struct ZoneView: View {
    let report: ScanReport, zone: String, current: Bool
    var body: some View {
        let l = report.modules.filter { $0.zone == zone }.sorted { ($0.health, $1.titleKA) > ($1.health, $0.titleKA) }
        if l.count == 1 { ModuleView(report: report, moduleID: l[0].id, current: current) } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    if report.simulation { SimulationBadge() }
                    ForEach(l) { m in
                        NavigationLink { ModuleView(report: report, moduleID: m.id, current: current) } label: {
                            RowLabel(icon: m.health.icon, tint: m.health.color, title: m.titleKA, subtitle: m.dtcs.isEmpty ? m.health.titleKA : "შეცდომა: \(m.dtcs.count)").card()
                        }.buttonStyle(PressStyle()).accessibilityIdentifier("module")
                    }
                }.padding(20)
            }.screen(Zone.title(zone))
        }
    }
}

// MARK: რა არ შემოწმდა

struct UncheckedView: View {
    @Environment(AppModel.self) private var app
    let report: ScanReport
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if report.simulation { SimulationBadge() }
                Label("თუ მუხრუჭის, ABS-ის ან ბალიშის ნათურა ანთია, ხარვეზი არსებობს, თუმცა აპმა ის ვერ წაიკითხა.", systemImage: "exclamationmark.triangle.fill").font(.body.weight(.medium)).card()
                ForEach(report.unchecked) { m in
                    VStack(alignment: .leading, spacing: 8) {
                        Label(m.titleKA, systemImage: Zone.all.first { $0.id == m.zone }?.icon ?? "questionmark.circle").font(.headline)
                        Text(m.noteKA.isEmpty ? "ბლოკმა არ უპასუხა. შესაძლოა ამ კომპლექტაციაში არ იყოს ან ადაპტერი მის ქსელს ვერ სწვდება." : m.noteKA).font(.body)
                    }.card()
                }
                if report.canScanLine {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("გადამყვანი გაქვს?").font(.headline)
                        Text("ჩასვი გადამყვანი მანქანასა და ადაპტერს შორის, ჩართე ანთება და შეამოწმე მხოლოდ ეს ბლოკები. ძრავა ამ დროს შეიძლება არ გამოჩნდეს.").font(.body)
                        Button("გადამყვანით შემოწმება") { app.scan(.line) }.buttonStyle(BigButton()).disabled(app.catalog == nil || app.scanning).accessibilityIdentifier("lineScan")
                    }.card()
                }
            }.padding(20)
        }.screen("არ შემოწმებულა")
    }
}

// MARK: რა ვქნა

struct PlanView: View {
    let report: ScanReport
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if report.simulation { SimulationBadge() }
                ForEach(Advisor.insights(report)) { i in
                    VStack(alignment: .leading, spacing: 6) {
                        Label(i.title, systemImage: i.health.icon).font(.headline).foregroundStyle(i.health.color)
                        Text(i.text).font(.body)
                    }.card()
                }
                ForEach(Array(Advisor.plan(report).prefix(8).enumerated()), id: \.element.id) { n, s in
                    HStack(alignment: .top, spacing: 14) {
                        Text("\(n + 1)").font(.title3.weight(.bold)).foregroundStyle(.white).frame(width: 36, height: 36).background(Color.buttonTop, in: Circle())
                        VStack(alignment: .leading, spacing: 6) {
                            Text(s.action).font(.headline)
                            Text("მიზეზი: " + s.cause).font(.body).foregroundStyle(.secondary)
                            Text(s.codes.joined(separator: ", ")).font(.subheadline.monospaced())
                        }
                    }.card()
                }
                Text("ნაწილის შეცვლამდე ხარვეზი გაზომვით დაადასტურე.").font(.body).foregroundStyle(.secondary).padding(.horizontal, 4)
            }.padding(20)
        }.screen("რა ვქნა?")
    }
}

struct DetailsView: View {
    let report: ScanReport
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if report.simulation { SimulationBadge() }
                VStack(spacing: 14) {
                    InfoRow(title: "თარიღი", value: ReportBuilder.date(report.date))
                    if let y = report.vehicle.year { InfoRow(title: "წელი", value: String(y)) }
                    if !report.vehicle.engine.isEmpty { InfoRow(title: "ძრავა", value: report.vehicle.engine) }
                    InfoRow(title: "VIN", value: report.vin?.text ?? "არ წაიკითხა")
                    if let c = report.vin?.country { InfoRow(title: "დამზადების ქვეყანა", value: c) }
                    if let v = report.voltage { InfoRow(title: "ძაბვა", value: String(format: "%.1f ვ", v)) }
                    InfoRow(title: "კავშირი", value: report.proto.titleKA)
                    InfoRow(title: "ადაპტერი", value: report.adapter.id.isEmpty ? "უცნობი" : report.adapter.id)
                    if report.seconds > 0 { InfoRow(title: "ხანგრძლივობა", value: "\(Int(report.seconds.rounded())) წმ") }
                    if report.reconnects > 0 { InfoRow(title: "კავშირი აღდგა", value: "\(report.reconnects)-ჯერ") }
                }.card()
                ForEach(report.notes, id: \.self) { n in
                    HStack(alignment: .top, spacing: 12) { Image(systemName: "info.circle.fill").foregroundStyle(Color.accentColor).accessibilityHidden(true); Text(n).font(.body) }.card()
                }
            }.padding(20)
        }.screen("დეტალები")
    }
}

struct CompareView: View {
    let old: ScanReport, new: ScanReport
    var body: some View {
        let c = Comparison(old: old, new: new)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if new.simulation { SimulationBadge() }
                Text(ReportBuilder.date(old.date) + " → " + ReportBuilder.date(new.date)).font(.body).foregroundStyle(.secondary)
                part("ახალი", "plus.circle.fill", Health.fault.color, c.added)
                part("გამქრალი", "checkmark.circle.fill", Health.ok.color, c.gone)
                part("დარჩენილი", "equal.circle.fill", Health.warning.color, c.same)
                part("ახლა ვერ შემოწმდა", "questionmark.circle.fill", Health.unknown.color, c.unknown)
                if c.added.isEmpty, c.gone.isEmpty, c.same.isEmpty, c.unknown.isEmpty { EmptyState(icon: "checkmark.circle", title: "ორივეჯერ სუფთაა", text: "შეცდომა არცერთ შემოწმებაში არ არის.") }
            }.padding(20)
        }.screen("შედარება")
    }
    @ViewBuilder private func part(_ t: String, _ i: String, _ c: Color, _ l: [Comparison.Item]) -> some View {
        if !l.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Label("\(t): \(l.count)", systemImage: i).font(.headline).foregroundStyle(c)
                ForEach(l) { x in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(x.dtc.raw.full).font(.headline.monospaced())
                        Text(x.dtc.info.titleKA).font(.body)
                        Text(x.module).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }.card()
        }
    }
}

/// ანგარიში PDF-ად, ინტერნეტის გარეშე
enum ReportPDF {
    @MainActor static func make(_ r: ScanReport) -> Data {
        let page = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        let p = UIPrintPageRenderer()
        p.addPrintFormatter(UIMarkupTextPrintFormatter(markupText: ReportBuilder.html(r)), startingAtPageAt: 0)
        p.setValue(page, forKey: "paperRect")
        p.setValue(page.insetBy(dx: 36, dy: 40), forKey: "printableRect")
        let d = NSMutableData()
        UIGraphicsBeginPDFContextToData(d, page, [kCGPDFContextTitle as String: "ALEK DIAGNOSTIC"])
        p.prepare(forDrawingPages: NSRange(location: 0, length: p.numberOfPages))
        for i in 0..<max(1, p.numberOfPages) { UIGraphicsBeginPDFPage(); p.drawPage(at: i, in: page) }
        UIGraphicsEndPDFContext()
        return d as Data
    }
}

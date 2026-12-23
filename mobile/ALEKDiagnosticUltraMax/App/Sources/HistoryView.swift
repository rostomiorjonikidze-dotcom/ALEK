import SwiftUI
import AlekCore

struct HistoryTab: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        NavigationStack {
            Group {
                if app.history.isEmpty {
                    ScrollView { EmptyState(icon: "clock.arrow.circlepath", title: "ისტორია ცარიელია", text: "დასრულებული დიაგნოსტიკა აქ თავად შეინახება, მხოლოდ შენს ტელეფონში.") }
                } else {
                    List(app.history) { r in
                        NavigationLink { ReportView(report: r, current: false) } label: {
                            HStack(spacing: 14) {
                                Image(systemName: r.overall.icon).font(.title).foregroundStyle(r.overall.color).accessibilityLabel(r.uncheckedKA ?? r.overall.titleKA)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(r.vehicle.title.isEmpty ? "ავტომობილი" : r.vehicle.title).font(.headline)
                                    Text(ReportBuilder.date(r.date)).font(.subheadline).foregroundStyle(.secondary)
                                    Text((r.simulation ? "სიმულაცია · " : "") + "შეცდომა: \(r.dtcCount)").font(.subheadline)
                                }
                            }.frame(minHeight: 64)
                        }
                        .listRowBackground(Color.card).accessibilityIdentifier("scanRow")
                        .swipeActions { Button("წაშლა", role: .destructive) { app.delete(r) } }
                    }.scrollContentBackground(.hidden)
                }
            }.screen("ისტორია")
        }
    }
}

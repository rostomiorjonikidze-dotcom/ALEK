import SwiftUI
import AlekCore

extension Color {
    static let page = Color("Page")
    static let card = Color("Card")
    static let raised = Color("CardRaised")
    static let buttonTop = Color(red: 0.05, green: 0.45, blue: 0.86)
    static let buttonBottom = Color(red: 0.03, green: 0.35, blue: 0.72)
}

extension Health {
    var color: Color {
        switch self {
        case .ok: return Color("HealthOK")
        case .warning: return Color("HealthWarning")
        case .fault: return Color("HealthFault")
        case .unknown: return Color("HealthUnknown")
        }
    }
    /// ფერს ყოველთვის ახლავს ფორმა — ფერის აღქმის გარეშეც გასაგებია
    var icon: String {
        switch self {
        case .ok: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .fault: return "xmark.octagon.fill"
        case .unknown: return "questionmark.circle.fill"
        }
    }
}

struct CardStyle: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
extension View {
    func card(_ padding: CGFloat = 16) -> some View { modifier(CardStyle(padding: padding)) }
    /// ეკრანის საერთო ფონი და სათაური
    func screen(_ title: String) -> some View {
        navigationTitle(title).navigationBarTitleDisplayMode(.inline).toolbarRole(.editor)   // უკან დაბრუნება მხოლოდ ისრით: iOS თავისით ინგლისურ „Back“-ს წერდა
            .background(Color.page.ignoresSafeArea())
    }
}

/// ბარათების ბადე: ძალიან დიდ ტექსტზე ერთ სვეტად, რომ სიტყვა არ დაიჭრას
struct CardGrid<C: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    @ViewBuilder let content: C
    var body: some View {
        LazyVGrid(columns: [size.isAccessibilitySize ? GridItem(.flexible(), alignment: .top) : GridItem(.adaptive(minimum: 150), spacing: 12, alignment: .top)], spacing: 12) { content }
    }
}

/// ბადის სათაური: ყველა ბარათი ერთი სიმაღლისაა, დიდ ტექსტზე კი სტრიქონები არ იზღუდება
struct TileTitle: View {
    @Environment(\.dynamicTypeSize) private var size
    let text: String, lines: Int
    var body: some View {
        if size.isAccessibilitySize { Text(text).multilineTextAlignment(.leading) } else { Text(text).lineLimit(lines, reservesSpace: true).multilineTextAlignment(.leading) }
    }
}

struct BigButton: ButtonStyle {
    var tint: Color?
    @Environment(\.isEnabled) private var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.title3.weight(.semibold)).multilineTextAlignment(.center).foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 60).padding(.horizontal, 16)
            .background(LinearGradient(colors: tint.map { [$0, $0] } ?? [.buttonTop, .buttonBottom], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .opacity(on ? 1 : 0.45)
            .scaleEffect(c.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25), value: c.isPressed)
            .contentShape(Rectangle())
    }
}

struct SoftButton: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.headline).multilineTextAlignment(.center).foregroundStyle(Color.accentColor)
            .frame(maxWidth: .infinity, minHeight: 52).padding(.horizontal, 12)
            .background(Color.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .scaleEffect(c.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25), value: c.isPressed)
            .contentShape(Rectangle())
    }
}

/// ბარათი-ღილაკი: დაჭერისას ოდნავ პატარავდება
struct PressStyle: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.contentShape(Rectangle()).scaleEffect(c.isPressed ? 0.98 : 1).opacity(c.isPressed ? 0.85 : 1).animation(.spring(duration: 0.25), value: c.isPressed)
    }
}

/// ხატულა, სათაური, მეორე სტრიქონი
struct RowLabel: View {
    let icon: String
    var tint = Color.accentColor
    let title: String
    var subtitle: String?
    var chevron = true
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title2).foregroundStyle(tint).frame(width: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
            }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if chevron { Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true) }
        }.frame(minHeight: 44)
    }
}

struct InfoRow: View {
    let title: String, value: String
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) { t; Spacer(minLength: 16); v.lineLimit(1) }
            VStack(alignment: .leading, spacing: 2) { t; v.fixedSize(horizontal: false, vertical: true) }.frame(maxWidth: .infinity, alignment: .leading)
        }.accessibilityElement(children: .combine)
    }
    private var t: some View { Text(title).font(.body).foregroundStyle(.secondary) }
    private var v: some View { Text(value).font(.body.weight(.medium)).textSelection(.enabled) }
}

struct EmptyState<Action: View>: View {
    let icon: String, title: String, text: String
    @ViewBuilder var action: Action
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 52)).foregroundStyle(Color.accentColor).accessibilityHidden(true)
            Text(title).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
            Text(text).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
            action.padding(.top, 8)
        }.padding(24).frame(maxWidth: .infinity)
    }
}
extension EmptyState where Action == EmptyView {
    init(icon: String, title: String, text: String) { self.init(icon: icon, title: title, text: text) { EmptyView() } }
}

/// სიმულაცია ყველგან ცხადად ჩანს
struct SimulationBadge: View {
    var body: some View {
        Label("სიმულაცია — ეს რეალური ავტომობილი არ არის", systemImage: "testtube.2")
            .font(.subheadline.weight(.semibold)).foregroundStyle(.black)
            .padding(.horizontal, 14).padding(.vertical, 8).frame(maxWidth: .infinity)
            .background(Color(red: 1, green: 0.78, blue: 0.25), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityIdentifier("simulation")
    }
}

struct SearchField: View {
    let prompt: String
    @Binding var text: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(prompt, text: $text).font(.body).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.done).accessibilityIdentifier("search")
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 44, height: 44) }.accessibilityLabel("გასუფთავება")
            }
        }.padding(.leading, 14).frame(minHeight: 50).background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

/// ერთი ამოცანის ფანჯარა ადაპტერთან: ჩატვირთვა, შეცდომა, შედეგი
struct ToolTask<T: Sendable, Content: View>: View {
    @Environment(AppModel.self) private var app
    let load: @Sendable (DiagnosticEngine) async throws -> T
    @ViewBuilder let content: (T) -> Content
    @State private var value: T?
    @State private var error: String?
    @State private var round = 0
    var body: some View {
        VStack(spacing: 14) {
            if app.simulation { SimulationBadge() }
            if let value { content(value) } else if !app.connected {
                NeedAdapter()
            } else if let error {
                EmptyState(icon: "exclamationmark.triangle", title: "წაკითხვა ვერ მოხერხდა", text: error) {
                    Button("ხელახლა ცდა") { self.error = nil; round += 1 }.buttonStyle(SoftButton())
                }
            } else { ProgressView("იკითხება…").font(.body).controlSize(.large).padding(40).frame(maxWidth: .infinity) }
        }
        .task(id: "\(round)\(app.connected)") {
            guard app.connected, value == nil else { return }
            do { value = try await app.use(load) } catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }
}

struct NeedAdapter: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        EmptyState(icon: "antenna.radiowaves.left.and.right.slash", title: "ადაპტერი არ არის", text: "ამ ფუნქციას ავტომობილთან კავშირი სჭირდება.") {
            Button("დაკავშირება") { app.showConnect = true }.buttonStyle(BigButton()).accessibilityIdentifier("needAdapter")
        }
    }
}

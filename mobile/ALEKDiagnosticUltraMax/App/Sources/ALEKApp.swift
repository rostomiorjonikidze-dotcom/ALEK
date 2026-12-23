import SwiftUI
import AlekCore

@main
struct ALEKApp: App {
    @State private var app = AppModel()
    @AppStorage("alek_theme") private var theme = "system"

    init() {
        let a = UITabBarItem.appearance()
        a.setTitleTextAttributes([.font: UIFont.systemFont(ofSize: 11, weight: .medium)], for: .normal)
        a.setTitleTextAttributes([.font: UIFont.systemFont(ofSize: 11, weight: .semibold)], for: .selected)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(\.locale, Locale(identifier: "ka"))
                .preferredColorScheme(theme == "light" ? .light : theme == "dark" ? .dark : nil)
                .task { await app.start() }
        }
    }
}

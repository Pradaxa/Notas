import SwiftUI
import UIKit

@main
struct NotasApp: App {
    @StateObject private var store: Store
    @StateObject private var ai: AIController
    @AppStorage("appearance") private var appearance = "system"

    init() {
        let s = Store()
        s.load()
        _store = StateObject(wrappedValue: s)
        _ai = StateObject(wrappedValue: AIController(store: s))
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .animation(.easeInOut(duration: 0.55), value: appearance)
                .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
                .environmentObject(store)
                .environmentObject(ai)
                .onChange(of: appearance) { _ in
                    // Fundido suave de toda la app al cambiar claro/oscuro.
                    if let w = UIApplication.shared.connectedScenes
                        .compactMap({ $0 as? UIWindowScene }).first?.windows.first {
                        UIView.transition(with: w, duration: 0.55,
                                          options: [.transitionCrossDissolve, .allowAnimatedContent]) {}
                    }
                }
                .onAppear { ai.processSharedInbox() }
                .onOpenURL { ai.handleShareURL($0) }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { ai.handleWebActivity($0) }
                .overlay(alignment: .top) { simulatorShareControl }
                .onReceive(NotificationCenter.default.publisher(
                    for: UIApplication.didBecomeActiveNotification)) { _ in
                    ai.processSharedInbox()
                }
        }
    }

    @ViewBuilder private var simulatorShareControl: some View {
        #if targetEnvironment(simulator)
        if let raw = ProcessInfo.processInfo.environment["NOTAS_UI_TEST_WEB_ACTIVITY"], let page = URL(string: raw) {
            Button("Simular enlace entrante") {
                let activity = NSUserActivity(activityType: NSUserActivityTypeBrowsingWeb)
                activity.webpageURL = page
                ai.handleWebActivity(activity)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("uitest-web-activity")
        }
        #endif
    }
}

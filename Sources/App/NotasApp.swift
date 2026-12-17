import SwiftUI
import UIKit

@main
struct NotasApp: App {
    @StateObject private var store: Store
    @StateObject private var ai: AIController

    init() {
        let s = Store()
        s.load()
        _store = StateObject(wrappedValue: s)
        _ai = StateObject(wrappedValue: AIController(store: s))
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(store)
                .environmentObject(ai)
                .onAppear { ai.processSharedInbox() }
                .onReceive(NotificationCenter.default.publisher(
                    for: UIApplication.didBecomeActiveNotification)) { _ in
                    ai.processSharedInbox()
                }
        }
    }
}

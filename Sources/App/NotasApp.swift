import SwiftUI

@main
struct NotasApp: App {
    @StateObject private var store: Store
    @StateObject private var ai: AIController
    @StateObject private var settings = AppSettings()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let s = Store()
        _store = StateObject(wrappedValue: s)
        _ai = StateObject(wrappedValue: AIController(store: s))
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(store)
                .environmentObject(ai)
                .environmentObject(settings)
                .onAppear {
                    store.load()
                    ai.processInbox()
                }
                .onChange(of: scenePhase) { phase in
                    if phase == .active {
                        store.resetRecurring()
                        ai.processInbox()
                    }
                }
        }
    }
}

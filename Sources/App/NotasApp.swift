import SwiftUI
import UIKit

@main
struct NotasApp: App {
    @StateObject private var store: Store
    @StateObject private var ai: AIController
    @Environment(\.scenePhase) private var phase
    @AppStorage("appearance") private var appearance = "system"

    init() {
        let s = Store()
        s.load()
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["NOTAS_UI_TEST_LONG_HOME"] != nil,
           ProcessInfo.processInfo.environment["NOTAS_UI_TEST_STORE"] != nil, s.cards.count == 3 {
            for index in 1...14 {
                s.makeCard(title: "Prueba \(index)", icon: nil, color: nil, size: "wide", kind: "note")
            }
        }
        if ProcessInfo.processInfo.environment["NOTAS_UI_TEST_REORDER"] != nil,
           ProcessInfo.processInfo.environment["NOTAS_UI_TEST_STORE"] != nil,
           !s.cards.contains(where: { $0.title == "Lista para ordenar" }) {
            var oranges = Item(text: "Naranjas")
            oranges.sub = [SubItem(text: "Para hacer zumo")]
            var done = Item(text: "Ya comprado")
            done.done = true
            s.cards.append(Card(title: "Lista para ordenar", icon: "cart.fill", color: "mint", size: "wide", kind: "list",
                                items: [oranges, done, Item(text: "Aguacates"), Item(text: "Manzanas"), Item(text: "Arándanos")]))
            s.cards.append(Card(title: "Lista larga", icon: "list.bullet", color: "lilac", size: "wide", kind: "list",
                                items: (1...28).map { Item(text: "Fila de prueba \($0)") }))
            s.save()
        }
        if ProcessInfo.processInfo.environment["NOTAS_UI_TEST_CARD_PREVIEW"] != nil,
           ProcessInfo.processInfo.environment["NOTAS_UI_TEST_STORE"] != nil {
            s.cards = [
                Card(title: "Casa de prueba", icon: "house.fill", color: "peach", size: "wide", kind: "list",
                     items: [Item(text: "Revisar ventana"), Item(text: "Regar plantas"), Item(text: "Abrir cortinas")]),
                Card(title: "Lista de prueba", icon: "list.bullet", color: "lilac", size: "sq", kind: "list",
                     items: (1...6).map { Item(text: "Entrada de prueba \($0)") }),
                Card(title: "Nota de prueba", icon: "note.text", color: "mint", size: "sq", kind: "note",
                     blocks: [Block(type: "text", text: String(repeating: "Texto ficticio. ", count: 40))]),
                Card(title: "Tarjeta siguiente", icon: "sun.max.fill", color: "peach", size: "wide", kind: "list")
            ]
            UserDefaults.standard.set("dark", forKey: "appearance")
        } else if ProcessInfo.processInfo.environment["NOTAS_UI_TEST_APPEARANCE"] == "light" {
            UserDefaults.standard.set("light", forKey: "appearance")
        }
        #endif
        _store = StateObject(wrappedValue: s)
        _ai = StateObject(wrappedValue: AIController(store: s))
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
                .environmentObject(store)
                .environmentObject(ai)
                .onChange(of: phase) { _, state in
                    if state != .active { dismissKeyboard() }
                }
                .onReceive(NotificationCenter.default.publisher(
                    for: UIScene.willDeactivateNotification)) { notice in
                    (notice.object as? UIWindowScene)?.windows.forEach { $0.endEditing(true) }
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

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                        to: nil, from: nil, for: nil)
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
        if ProcessInfo.processInfo.environment["NOTAS_UI_TEST_AI"] != nil,
           ProcessInfo.processInfo.environment["NOTAS_UI_TEST_STORE"] != nil, ai.shareRevision == 0 {
            Button("Simular texto compartido") {
                guard let url = URL(string: "pradaxanotas://share?text=Borra%20Ideas") else { return }
                ai.handleShareURL(url)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("uitest-shared-command")
        }
        #endif
    }
}

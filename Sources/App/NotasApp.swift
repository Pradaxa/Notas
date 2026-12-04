import SwiftUI

@main
struct NotasApp: App {
    var body: some Scene {
        WindowGroup {
            ZStack {
                LinearGradient(colors: [Color(red: 0.973, green: 0.949, blue: 0.914), Color(red: 0.949, green: 0.812, blue: 0.690)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                Text("Notas")
                    .font(.system(size: 36, weight: .bold).italic())
            }
        }
    }
}

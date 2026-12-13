import SwiftUI

@main
struct PersonalFinanceAppApp: App {
    var body: some Scene {
        WindowGroup {
            AuthGateView()
                .preferredColorScheme(.dark)
        }
    }
}

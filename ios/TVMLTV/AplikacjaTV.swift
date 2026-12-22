// TVML 2.15 na Apple TV (tvOS 18): ta sama aplikacja w App Store co na iPhone'a (com.LiveProduction.TVML),
// osobny cel TVMLTV w project.yml. Kod tylko dla telewizora: pilot Siri Remote, bez dotyku, bez WebKit.
import SwiftUI

@main
struct AplikacjaTV: App {
    @StateObject private var dane = DaneTV()

    var body: some Scene {
        WindowGroup {
            GlownyTV()
                .environmentObject(dane)
                .preferredColorScheme(.dark)
                .tint(BarwyTV.zloto)
        }
    }
}

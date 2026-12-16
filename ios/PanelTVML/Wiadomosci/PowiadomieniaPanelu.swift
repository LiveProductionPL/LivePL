// Powiadomienia Panelu TVML (Karol 16.12.2026): nowa wiadomość od kogoś z ekipy, od Łukasza, do całej redakcji i uwagi.
// Serwer tvml.pl wysyła je prosto przez APNs. Token telefonu idzie do serwera dopiero po zalogowaniu i zgodzie w iOS,
// a po wylogowaniu telefon przestaje odbierać. Dotknięcie otwiera rozmowę (po odblokowaniu Face ID).
import SwiftUI
import UIKit
import UserNotifications

enum RodzajPowiadomien: String, CaseIterable, Identifiable {
    case osobiste, asystent, redakcja, uwagi
    var id: String { rawValue }
    var nazwa: String {
        switch self {
        case .osobiste: return "Wiadomości do mnie"
        case .asystent: return "Od Łukasza i Kasi (AI)"
        case .redakcja: return "Wiadomości do całej redakcji"
        case .uwagi: return "Uwagi dla redakcji"
        }
    }
}

@MainActor
final class PowiadomieniaPanelu: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let wspolne = PowiadomieniaPanelu()

    @Published private(set) var zgoda: UNAuthorizationStatus = .notDetermined
    @Published private(set) var rodzaje: Set<RodzajPowiadomien>
    @Published private(set) var blad = ""
    /// Otwiera „Uwagi dla redakcji” w panelu (ustawia PanelWidok).
    var otworzUwagi: (() -> Void)?
    private var sesja: Sesja?
    private var token = ""
    private var czeka: [AnyHashable: Any]?
    private let klucz = "powiadomienia_rodzaje"

    override private init() {
        let z = UserDefaults.standard.stringArray(forKey: "powiadomienia_rodzaje")
        rodzaje = z.map { Set($0.compactMap(RodzajPowiadomien.init)) } ?? Set(RodzajPowiadomien.allCases)
        super.init()
    }

    /// Po zalogowaniu, po powrocie do aplikacji i po wylogowaniu (nil).
    func ustaw(_ s: Sesja?) async {
        guard let s else {
            if let stara = sesja {
                UIApplication.shared.unregisterForRemoteNotifications()
                if !token.isEmpty { _ = try? await PanelApi.zapytaj("tvml-db.php?action=wiadomosci", stara, ["op": "telefon-usun", "token": token]) }
                try? await UNUserNotificationCenter.current().setBadgeCount(0)
                UNUserNotificationCenter.current().removeAllDeliveredNotifications()
            }
            sesja = nil
            token = ""
            return
        }
        sesja = s
        let c = UNUserNotificationCenter.current()
        zgoda = await c.notificationSettings().authorizationStatus
        if zgoda == .notDetermined {
            _ = try? await c.requestAuthorization(options: [.alert, .sound, .badge])
            zgoda = await c.notificationSettings().authorizationStatus
        }
        if zgoda == .authorized || zgoda == .provisional { UIApplication.shared.registerForRemoteNotifications() }
        otworzCzekajace()
    }

    func przelacz(_ r: RodzajPowiadomien) {
        if rodzaje.contains(r) { rodzaje.remove(r) } else { rodzaje.insert(r) }
        UserDefaults.standard.set(rodzaje.map(\.rawValue), forKey: klucz)
        Task { await zglos() }
    }

    func otrzymano(_ dane: Data) {
        token = dane.map { String(format: "%02x", $0) }.joined()
        Task { await zglos() }
    }

    func nieUdaloSie() { blad = "Telefon nie połączył się z powiadomieniami Apple. Sprawdź internet i otwórz aplikację jeszcze raz." }

    private func zglos() async {
        guard let s = sesja, !token.isEmpty else { return }
        do {
            _ = try await PanelApi.zapytaj("tvml-db.php?action=wiadomosci", s,
                                           ["op": "telefon", "platforma": "ios", "token": token, "rodzaje": rodzaje.map(\.rawValue)])
            blad = ""
        } catch { blad = "Nie udało się zapisać ustawień powiadomień. " + PanelApi.opis(error) }
    }

    // MARK: - odbiór

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let r = notification.request.content.userInfo["rozmowa"] as? String
        return await MainActor.run { () -> UNNotificationPresentationOptions in
            Task { await WiadomosciModel.wspolny.odswiez() }
            // Podczas nadawania na żywo nic nie zasłania ekranu i nic nie brzęczy (ekran wtedy nie gaśnie).
            if UIApplication.shared.isIdleTimerDisabled { return [.list] }
            if let r, let z = Int(r), WiadomosciModel.wspolny.otwarta == z { return [] }
            return [.banner, .list, .sound]
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let dane = response.notification.request.content.userInfo
        let widok = dane["widok"] as? String ?? ""
        let rozmowa = dane["rozmowa"] as? String
        await MainActor.run {
            var d: [AnyHashable: Any] = ["widok": widok]
            if let rozmowa { d["rozmowa"] = rozmowa }
            self.czeka = d
            self.otworzCzekajace()
        }
    }

    /// Otwiera to, co wybrano w powiadomieniu. Czeka na zalogowanie, odblokowanie i koniec nadawania na żywo.
    func otworzCzekajace() {
        guard let d = czeka, sesja != nil, !Blokada.zamknieta, !UIApplication.shared.isIdleTimerDisabled else { return }
        czeka = nil
        if (d["widok"] as? String) == "uwagi" { otworzUwagi?(); return }
        WiadomosciModel.wspolny.pokaz((d["rozmowa"] as? String).flatMap { Int($0) })
    }
}

final class PanelDelegat: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = PowiadomieniaPanelu.wspolne
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        PowiadomieniaPanelu.wspolne.otrzymano(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        PowiadomieniaPanelu.wspolne.nieUdaloSie()
    }
}

/// Wybór, o czym telefon ma powiadamiać.
struct EkranUstawienPowiadomien: View {
    @ObservedObject private var p = PowiadomieniaPanelu.wspolne
    @Environment(\.openURL) private var otworzAdres

    var body: some View {
        List {
            if p.zgoda == .denied {
                Section {
                    Text("Powiadomienia są wyłączone w ustawieniach iPhone'a.").foregroundStyle(.white)
                    Button("Otwórz ustawienia") { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { otworzAdres(u) } }
                }
                .listRowBackground(Kolory.karta)
            }
            Section {
                ForEach(RodzajPowiadomien.allCases) { r in
                    Toggle(r.nazwa, isOn: Binding(get: { p.rodzaje.contains(r) }, set: { _ in p.przelacz(r) })).tint(Kolory.zielony)
                }
            } footer: {
                Text(p.blad.isEmpty ? "Ustawienie dotyczy tego telefonu. Gdy nadajesz na żywo, powiadomienia nie zasłaniają ekranu." : p.blad)
            }
            .listRowBackground(Kolory.karta)
            .disabled(p.zgoda == .denied)
        }
        .scrollContentBackground(.hidden)
        .background(Kolory.tlo)
        .navigationTitle("Powiadomienia")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(.dark)
    }
}

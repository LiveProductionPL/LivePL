// Blokada aplikacji: Face ID, Touch ID albo kod telefonu (.deviceOwnerAuthentication).
// Pyta przy starcie (gdy pojawia się ekran blokady) i po powrocie, gdy aplikacja była w tle dłużej niż 3 minuty.
// Gdy aplikacja schodzi w tle, ekran od razu zasłania logo, więc podgląd w przełączniku aplikacji nie pokazuje panelu.
import LocalAuthentication
import SwiftUI

@MainActor
final class Blokada: ObservableObject {
    @Published var zablokowany = true { didSet { Self.zamknieta = zablokowany } }
    /// Dla powiadomień: rozmowa otwiera się dopiero po odblokowaniu.
    private(set) static var zamknieta = true
    @Published var zaslona = false
    @Published var komunikat: String?
    private var wTleOd: Date?
    private var trwa = false
    private let limitWTle: TimeInterval = 180

    func zmianaFazy(_ faza: ScenePhase) {
        switch faza {
        case .background:
            if wTleOd == nil { wTleOd = Date() }
            zaslona = true
        case .inactive:
            zaslona = true
        case .active:
            // tylko po powrocie z tła; samo okienko Face ID też robi „inactive → active”, a po „Anuluj”
            // nie pytamy w kółko (ekran blokady pyta sam, gdy się pojawia, i ma przycisk „Odblokuj”)
            zaslona = false
            if let od = wTleOd, Date().timeIntervalSince(od) > limitWTle { zablokowany = true }
            wTleOd = nil
        @unknown default:
            break
        }
    }

    func odblokuj() async {
        #if DEBUG
        if PrzykladDoZrzutow.wlaczony { zablokowany = false; return }
        #endif
        guard zablokowany, !trwa else { return }
        trwa = true
        defer { trwa = false }
        let kontekst = LAContext()
        kontekst.localizedCancelTitle = "Anuluj"
        var blad: NSError?
        guard kontekst.canEvaluatePolicy(.deviceOwnerAuthentication, error: &blad) else {
            // telefon bez kodu i bez Face ID: nie ma czym zablokować, panel i tak wymaga logowania
            zablokowany = false
            return
        }
        do {
            let ok = try await kontekst.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Odblokuj Panel TVML")
            if ok {
                zablokowany = false
                komunikat = nil
            }
        } catch {
            komunikat = "Panel jest zablokowany. Stuknij „Odblokuj”, żeby spróbować jeszcze raz."
        }
    }
}

/// Blokada i zasłona we własnym oknie, nad natywnymi ekranami (Artykuły, Wiadomości…), które iOS pokazuje nad głównym widokiem.
@MainActor
enum OknoBlokady {
    private static var okno: UIWindow?

    static func ustaw(_ b: Blokada) {
        // W trakcie nadawania na żywo (ekran nie gaśnie) obrazu z kamery nie zasłania zejście paska ani centrum sterowania.
        let pokaz = b.zablokowany || (b.zaslona && !UIApplication.shared.isIdleTimerDisabled)
        guard pokaz else { okno?.isHidden = true; okno = nil; return }
        guard okno == nil, let s = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        s.windows.forEach { $0.endEditing(true) }
        let w = UIWindow(windowScene: s)
        w.rootViewController = UIHostingController(rootView: WarstwaBlokady(blokada: b))
        w.windowLevel = .alert + 1
        w.isHidden = false
        okno = w
    }
}

private struct WarstwaBlokady: View {
    @ObservedObject var blokada: Blokada
    var body: some View {
        if blokada.zablokowany { EkranBlokady(blokada: blokada) } else { Zaslona() }
    }
}

struct EkranBlokady: View {
    @ObservedObject var blokada: Blokada

    var body: some View {
        ZStack {
            Color("TloStartu").ignoresSafeArea()
            VStack(spacing: 28) {
                Image("LogoStartu")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 220)
                Text("Panel redakcji")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                if let k = blokada.komunikat {
                    Text(k)
                        .font(.callout)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 32)
                }
                Button {
                    Task { await blokada.odblokuj() }
                } label: {
                    Label("Odblokuj", systemImage: "faceid")
                        .font(.headline)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 14)
                        .background(Color(red: 0x8B / 255, green: 0x5A / 255, blue: 0x2B / 255), in: Capsule())
                        .foregroundStyle(.white)
                }
                .accessibilityIdentifier("odblokuj")
            }
        }
        .task { await blokada.odblokuj() }
    }
}

/// Zasłona na czas, gdy aplikacja jest w tle albo w przełączniku aplikacji.
struct Zaslona: View {
    var body: some View {
        ZStack {
            Color("TloStartu").ignoresSafeArea()
            Image("LogoStartu")
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 220)
        }
    }
}

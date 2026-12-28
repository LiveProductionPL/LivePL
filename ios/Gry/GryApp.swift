import SwiftUI
import WebKit

/// Pracownia Gier: portal gier tworzonych przez szkolne zespoły (pracowniagier.eu) na cały ekran, bez paska adresu,
/// jak aplikacja na Androidzie (GryActivity.kt). Ten sam silnik co przeglądarka LivePL, Poczta i Connect (folder Wspolne).
///
/// Logowanie przez Microsoft idzie przez login.microsoftonline.com i wraca na games.egzamin.info.pl
/// (tam portal ma dziś adres powrotu), więc oba adresy portalu i strony logowania Microsoftu otwierają się w aplikacji.
/// Całe logowanie musi przejść w tym samym WKWebView. Inne kliknięte linki otwiera przeglądarka.
/// Aparatu, mikrofonu i lokalizacji aplikacja nie używa (jak na Androidzie), więc strony dostają odmowę.
@main
struct GryApp: App {
    @StateObject private var przegladarka: Przegladarka = {
        let p = Przegladarka()
        p.dozwoloneHosty = [
            "pracowniagier.eu",
            "www.pracowniagier.eu",
            "games.egzamin.info.pl",
            "login.microsoftonline.com",
            "login.microsoft.com",
            "login.live.com",
            "account.live.com",
        ]
        p.bezAparatu = true
        return p
    }()
    @StateObject private var most = MostGier()

    var body: some Scene {
        WindowGroup {
            GryGlowny()
                .environmentObject(przegladarka)
                .environmentObject(most)
                .tint(Color("AccentColor"))
                // portal jest jasny (tło #F3F0FF) i nie ma wersji ciemnej, więc ciemne ikony paska stanu
                .preferredColorScheme(.light)
        }
    }
}

struct GryGlowny: View {
    @EnvironmentObject private var p: Przegladarka
    @EnvironmentObject private var most: MostGier
    @Environment(\.scenePhase) private var faza

    /// Pracowni Gier nie ma na liście programów przeglądarki (programy.json), więc ma własny wpis.
    static let program = Program(id: "gry", nazwa: "Pracownia Gier", skrot: nil,
                                 adres: "https://pracowniagier.eu/", ikona: nil, opis: nil,
                                 ukryty: true, szeroki: nil, tylkoZYubiKey: nil)

    var body: some View {
        ZStack {
            Color("TloStartu").ignoresSafeArea()
            if let gry = p.karta(programu: Self.program.id) {
                GryStrona(karta: gry)
            }
        }
        // okna otwierane przez portal (np. gra w nowym oknie) jako arkusz nad portalem
        .sheet(item: oknoStrony) { karta in
            OknoStrony(karta: karta)
        }
        .onAppear(perform: start)
        .onChange(of: faza, initial: true) { _, nowa in
            if nowa == .active {
                // certyfikat „Urządzenie LivePL” zakłada się sam (klucz w Secure Enclave), jak w pozostałych aplikacjach
                Task { await Urzadzenie.wspolny.przyStarcie() }
            }
        }
    }

    private var oknoStrony: Binding<Karta?> {
        Binding(
            get: {
                guard let a = p.aktywna, a.programID != Self.program.id else { return nil }
                return a
            },
            set: { nowa in
                if nowa == nil, let a = p.aktywna, a.programID != Self.program.id { p.zamknij(a) }
            }
        )
    }

    private func start() {
        p.dostosujKonfiguracje = { [most] konfiguracja in most.podlacz(konfiguracja) }
        guard p.karta(programu: Self.program.id) == nil else { return }
        p.otworz(Self.program)
        // zrzuty ekranu (zrzuty.sh, zrzuty-sklep.sh): „-otworz /galeria” albo pełny adres portalu otwiera tę stronę
        if let otworz = UserDefaults.standard.string(forKey: "otworz"),
           let url = URL(string: otworz, relativeTo: URL(string: Self.program.adres))?.absoluteURL,
           url.scheme == "https", MostGier.hostyPortalu.contains(url.host?.lowercased() ?? ""),
           let gry = p.karta(programu: Self.program.id) {
            gry.laduj(url)
        }
    }
}

/// Portal pod paskiem stanu (strona nie dokłada własnego odstępu u góry), a na dole aż do krawędzi ekranu.
struct GryStrona: View {
    @ObservedObject var karta: Karta
    @EnvironmentObject private var most: MostGier

    var body: some View {
        ZStack(alignment: .top) {
            WebWidok(webView: karta.webView)
                .ignoresSafeArea(.container, edges: .bottom)
            if let blad = karta.blad {
                WidokBledu(blad: blad) { karta.sprobujPonownie() }
            }
            if karta.laduje {
                PasekPostepu(postep: karta.postep)
            }
        }
        .onAppear { przygotuj(karta.webView) }
        .onChange(of: karta.laduje) { _, laduje in
            if laduje { most.nowaStrona() }
        }
    }

    /// Gry działają w ramkach strony, więc przeciągnięcie w dół nie odświeża strony, a przytrzymanie
    /// nie otwiera podglądu linku. Gest „wstecz” od lewej krawędzi zostaje, jak przycisk wstecz na Androidzie.
    private func przygotuj(_ w: WKWebView) {
        w.allowsLinkPreview = false
        w.isFindInteractionEnabled = false
        w.scrollView.refreshControl = nil
        w.scrollView.bounces = false
    }
}

// Panel TVML: prywatna aplikacja redakcji (tylko TestFlight, testy wewnętrzne). Panel tvml.pl/app/panel/ na cały ekran,
// z blokadą Face ID / Touch ID / kodem, okienkami panelu (alert, confirm, prompt), pobieraniem plików (np. filmów ze Studia)
// i ekranem „Brak połączenia”. Logowanie, sesje i uprawnienia zostają w panelu na serwerze; aplikacja nie ma haseł ani kluczy
// i niczego nie śledzi. Pliki z galerii i aparatu dodaje się przez zwykłe pola „Wybierz plik” w panelu.
import SwiftUI

@main
struct PanelApp: App {
    @Environment(\.scenePhase) private var faza
    @StateObject private var blokada = Blokada()
    @UIApplicationDelegateAdaptor(PanelDelegat.self) private var delegat

    var body: some Scene {
        WindowGroup {
            ZStack {
                Color("TloStartu").ignoresSafeArea()
                PanelWidok()
                if blokada.zablokowany {
                    EkranBlokady(blokada: blokada)
                        .transition(.opacity)
                } else if blokada.zaslona {
                    Zaslona()
                }
            }
            .animation(.easeInOut(duration: 0.2), value: blokada.zablokowany)
            .onChange(of: faza) { _, nowa in
                blokada.zmianaFazy(nowa)
                OknoBlokady.ustaw(blokada)
            }
            .onChange(of: blokada.zablokowany) { _, z in
                OknoBlokady.ustaw(blokada)
                if !z { PowiadomieniaPanelu.wspolne.otworzCzekajace() }
            }
        }
    }
}

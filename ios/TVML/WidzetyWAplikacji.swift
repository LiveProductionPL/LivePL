import SwiftUI
import WidgetKit
import CoreLocation

/// TVML 2.8: widżety pogody w aplikacji (projekt Figma, ekran 9): karta „Pogoda na ekranie głównym” na zakładce Pogoda
/// (znika po dodaniu widżetu albo po „Nie teraz”), instrukcja „Jak dodać” (iPhone nie pozwala aplikacji dodać widżetu
/// samej) — ta sama w Więcej → Widżety pogody — i przeładowanie widżetów, gdy aplikacja pobierze pogodę.

enum WidzetyPogody {
    static let kluczNieTeraz = "tvml-widzet-nie-teraz"
    @MainActor private static var ostatnio = Date.distantPast

    /// Po pobraniu pogody w aplikacji: widżety biorą te same dane (nie częściej niż co 10 minut).
    @MainActor static func przeladuj() {
        guard Date().timeIntervalSince(ostatnio) > 600 else { return }
        ostatnio = Date()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Czy na telefonie jest widżet TVML (ekran główny, blokady albo StandBy) — zapamiętane, karta czyta przez @AppStorage.
    static let kluczJest = "tvml-widzet-jest"

    /// Sprawdza widżety na telefonie: po powrocie do aplikacji i przy wejściu na zakładkę Pogoda.
    /// Dodany widżet chowa kartę „Pogoda na ekranie głównym”, usunięty — pokazuje ją znowu (chyba że „Nie teraz”).
    @MainActor static func sprawdz() async {
        guard let w = try? await WidgetCenter.shared.currentConfigurations() else { return }
        let jest = !w.isEmpty
        if UserDefaults.standard.bool(forKey: kluczJest) != jest { UserDefaults.standard.set(jest, forKey: kluczJest) }
    }

    static var naIPadzie: Bool { UIDevice.current.userInterfaceIdiom == .pad }
}

extension Magazyn {
    /// Podgląd: prawdziwa pogoda Leszna (gdy aplikacja ją pobrała), inaczej przykład z projektu.
    var stanWidzetu: WzStan {
        let pamiec = WzMagazyn.zPamieci()
        if let p = pamiec[WzMiejsceOpis.leszno] { return p.stan(na: Date(), jezyk: Jezyk.biezacy) }
        return WzPrzyklad.stan(Jezyk.biezacy, ostrzezenie: false)
    }
}

/// Karta na zakładce Pogoda: mały widżet, krótki opis, „Jak dodać” i „Nie teraz”.
struct KartaWidzetu: View {
    @EnvironmentObject private var m: Magazyn
    @AppStorage(WidzetyPogody.kluczNieTeraz) private var nieTeraz = false
    @AppStorage(WidzetyPogody.kluczJest) private var maWidzet = false
    @State private var instrukcja = false

    var body: some View {
        if !nieTeraz && !maWidzet {
            HStack(alignment: .top, spacing: 14) {
                WzPodglad(s: m.stanWidzetu, rodzina: .systemSmall, skala: 0.62)
                    .padding(8)
                    .background(Barwy.granat, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .environment(\.colorScheme, .light)
                VStack(alignment: .leading, spacing: 6) {
                    Text(NapisyPogody.t("app.widget.title", "Pogoda na ekranie głównym", "Weather on your Home Screen", "Погода на головному екрані"))
                        .czcionkaNaglowka(18).foregroundStyle(Barwy.tekst).fixedSize(horizontal: false, vertical: true)
                    Text(NapisyPogody.t("app.widget.text", "Temperatura, kolejne godziny i ostrzeżenia IMGW bez otwierania aplikacji.",
                                        "Temperature, the next hours and IMGW warnings without opening the app.",
                                        "Температура, найближчі години та попередження IMGW без відкриття застосунку."))
                        .czcionka(14).foregroundStyle(Barwy.slaby).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 20) {
                        Button { instrukcja = true } label: {
                            Text(NapisyPogody.t("app.widget.how", "Jak dodać", "How to add", "Як додати")).czcionka(15, .bold).foregroundStyle(Barwy.link)
                        }
                        Button { withAnimation { nieTeraz = true } } label: {
                            Text(NapisyPogody.t("app.widget.notNow", "Nie teraz", "Not now", "Не зараз")).czcionka(15).foregroundStyle(Barwy.slaby)
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
            .sheet(isPresented: $instrukcja) { JakDodacWidzet() }
        }
    }
}

/// „Widżet pogody”: podgląd i 4 kroki dodawania (iPhone albo iPad), do tego ekran blokady.
struct JakDodacWidzet: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.dismiss) private var zamknij

    private var kroki: [String] {
        let ipad = WidzetyPogody.naIPadzie
        return [
            ipad ? NapisyPogody.t("app.widget.step1iPad", "Przytrzymaj palec na pustym miejscu ekranu początkowego.",
                                  "Touch and hold an empty area of the Home Screen.", "Натисніть і утримуйте порожнє місце на початковому екрані.")
                 : NapisyPogody.t("app.widget.step1", "Przytrzymaj palec na pustym miejscu ekranu głównego.",
                                  "Touch and hold an empty area of the Home Screen.", "Натисніть і утримуйте порожнє місце на головному екрані."),
            NapisyPogody.t("app.widget.step2", "Stuknij „Edytuj” w lewym górnym rogu, potem „Dodaj widżet”.",
                           "Tap “Edit” in the top-left corner, then “Add Widget”.", "Торкніться «Редагувати» у лівому верхньому куті, потім «Додати віджет»."),
            NapisyPogody.t("app.widget.step3", "Wpisz „TVML”, wybierz rozmiar i stuknij „Dodaj widżet”.",
                           "Type “TVML”, choose a size and tap “Add Widget”.", "Введіть «TVML», виберіть розмір і торкніться «Додати віджет»."),
            NapisyPogody.t("app.widget.step4b", "Wygląd zmienisz później: przytrzymaj widżet i wybierz „Edytuj widżet”. Są tam miejsce, tło, układ, prognoza na godziny albo dni i ostrzeżenia IMGW.",
                           "To change it later, touch and hold the widget and choose “Edit Widget”: place, background, layout, hourly or daily forecast and IMGW warnings.",
                           "Щоб змінити вигляд, натисніть і утримуйте віджет і виберіть «Редагувати віджет»: місце, тло, макет, прогноз на години або дні та попередження IMGW.")
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text(NapisyPogody.t("app.widget.sheetTitle", "Widżet pogody", "Weather widget", "Віджет погоди"))
                        .czcionkaNaglowka(28).foregroundStyle(Barwy.tekst).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { zamknij() } label: {
                        Text(Napisy.t("app.done", "Gotowe")).czcionka(17, .bold).foregroundStyle(Barwy.link)
                    }
                    .buttonStyle(.plain)
                }
                Text(NapisyPogody.t("app.widget.sheetText", "Widżet pokazuje pogodę dla wybranego miejsca i ostrzeżenia IMGW. Stuknięcie w widżet otwiera TVML.",
                                    "The widget shows the weather for the place you choose and IMGW warnings. Tapping it opens TVML.",
                                    "Віджет показує погоду для вибраного місця та попередження IMGW. Натискання відкриває TVML."))
                    .czcionka(15).foregroundStyle(Barwy.slaby).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    WzPodglad(s: m.stanWidzetu, rodzina: .systemSmall, skala: 0.62)
                    WzPodglad(s: m.stanWidzetu, rodzina: .systemMedium, skala: 0.62)
                }
                .environment(\.colorScheme, .light)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Barwy.granat, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                Text(WidzetyPogody.naIPadzie ? NapisyPogody.t("app.widget.onIpad", "NA IPADZIE", "ON IPAD", "НА IPAD")
                                             : NapisyPogody.t("app.widget.onIphone", "NA IPHONIE", "ON IPHONE", "НА IPHONE"))
                    .czcionka(13, .semibold).foregroundStyle(Barwy.slaby).padding(.top, 4)
                VStack(spacing: 0) {
                    ForEach(0..<kroki.count, id: \.self) { i in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(i + 1)").czcionka(14, .bold).foregroundStyle(Barwy.tekst)
                                .frame(width: 26, height: 26).background(Barwy.tlo, in: Circle())
                                .accessibilityHidden(true)
                            Text(kroki[i]).czcionka(16).foregroundStyle(Barwy.tekst).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 14).padding(.horizontal, 16)
                        if i < kroki.count - 1 { Rectangle().fill(Barwy.ramka).frame(height: 1).padding(.leading, 54) }
                    }
                }
                .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
                if !WidzetyPogody.naIPadzie {
                    Text(NapisyPogody.t("app.widget.lockScreen2", "Ekran blokady: przytrzymaj go, stuknij „Dostosuj”, potem pole nad godziną albo pod nią i wybierz TVML.",
                                        "Lock Screen: touch and hold it, tap “Customize”, then the area above or below the time and choose TVML.",
                                        "Екран блокування: натисніть і утримуйте його, торкніться «Налаштувати», потім поле над часом або під ним і виберіть TVML."))
                        .czcionka(13).foregroundStyle(Barwy.slaby).fixedSize(horizontal: false, vertical: true)
                    Text(NapisyPogody.t("app.widget.standBy", "Ładowarka nocą: połóż iPhone’a poziomo na ładowarce (StandBy). Mały widżet TVML z dużą temperaturą stanie obok zegara.",
                                        "Charging at night: put the iPhone on its side on the charger (StandBy). A small TVML widget with a large temperature sits next to the clock.",
                                        "Заряджання вночі: покладіть iPhone горизонтально на зарядку (StandBy). Малий віджет TVML з великою температурою стане поруч із годинником."))
                        .czcionka(13).foregroundStyle(Barwy.slaby).fixedSize(horizontal: false, vertical: true)
                }
                Text(NapisyPogody.t("app.widget.clear", "Przezroczysty wygląd ustawia iPhone: przytrzymaj ekran główny, stuknij „Edytuj”, potem „Dostosuj” i wybierz styl przezroczysty albo zabarwiony.",
                                    "The clear look is set by the iPhone: touch and hold the Home Screen, tap “Edit”, then “Customize” and choose the clear or tinted style.",
                                    "Прозорий вигляд налаштовує iPhone: натисніть і утримуйте початковий екран, торкніться «Редагувати», потім «Налаштувати» і виберіть прозорий або тонований стиль."))
                    .czcionka(13).foregroundStyle(Barwy.slaby).fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background(Barwy.tlo)
        .presentationDragIndicator(.visible)
    }
}

/// Zrzuty w CI (-ekran widzety): rozmiary widżetu z prawdziwą pogodą Leszna, na tle jak ekran główny.
/// TVML 2.13: -widzet-wariant tla | uklady | duzy | przezroczysty | blokada — warianty z „Edytuj widżet” do pokazania Karolowi.
struct GaleriaWidzetow: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.colorScheme) private var schemat
    private let wariant = UserDefaults.standard.string(forKey: "widzet-wariant") ?? ""

    private func t(_ pl: String, _ en: String, _ uk: String) -> String { WzJezyk.t(Jezyk.biezacy, pl, en, uk) }

    private func podpis(_ tekst: String) -> some View {
        Text(tekst).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func opcje(_ tlo: WzTlo = .automatyczne, _ uklad: WzUklad = .standardowy, _ prognoza: WzPrognoza = .godziny,
                       przezroczysty: Bool = false, bezTla: Bool = false) -> WzOpcje {
        WzOpcje(tlo: tlo, uklad: uklad, prognoza: prognoza, przezroczysty: przezroczysty, bezTla: bezTla)
    }

    var body: some View {
        let s = m.stanWidzetu
        ScrollView {
            VStack(spacing: 10) {
                switch wariant {
                case "tla": tla(s)
                case "uklady": uklady(s)
                case "duzy": duzy(s)
                case "przezroczysty": przezroczyste(s)
                case "blokada": blokada(s)
                case "polozenie": polozenie(s)
                default: wszystkie(s)
                }
            }
            .padding(.vertical, wariant == "blokada" ? 20 : 54)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
        }
        .scrollDisabled(true)
        .background(tloEkranu.ignoresSafeArea())
    }

    /// tapeta: granat jak dotąd; przy wyborze tła szara (żeby granat i biel były widoczne), przy przezroczystym morska
    private var tloEkranu: Color {
        switch wariant {
        case "tla", "uklady", "duzy", "polozenie": return .wz(0x5d6f86)
        case "przezroczysty": return .wz(0x2f5f6b)
        case "blokada": return .wz(0x1b2a40)
        default: return Barwy.granat
        }
    }

    @ViewBuilder private func wszystkie(_ s: WzStan) -> some View {
        HStack(spacing: 16) {
            WzPodglad(s: s, rodzina: .systemSmall)
            WzPodglad(s: WzPrzyklad.stan(Jezyk.biezacy), rodzina: .systemSmall)
        }
        WzPodglad(s: s, rodzina: .systemMedium)
        WzPodglad(s: s, rodzina: .systemLarge)
        HStack(spacing: 12) {
            WzOkragly(s: s).foregroundStyle(.white).frame(width: 72, height: 72)
                .background(Color.white.opacity(0.18), in: Circle())
            WzProstokatny(s: s, teraz: Date()).foregroundStyle(.white).padding(8).frame(width: 172, height: 72)
                .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
        }
        WzWidzet(s: s, rodzina: .accessoryInline, teraz: Date()).foregroundStyle(.white).font(.system(size: 15, weight: .semibold))
    }

    @ViewBuilder private func tla(_ s: WzStan) -> some View {
        let lista: [(WzTlo, String)] = [
            (.automatyczne, t("Tło: jak w telefonie", "Background: like the phone", "Тло: як у телефоні")),
            (.jasne, t("Tło: jasne", "Background: light", "Тло: світле")),
            (.ciemne, t("Tło: ciemne", "Background: dark", "Тло: темне")),
            (.granat, t("Tło: granat TVML", "Background: TVML navy", "Тло: темно-синє TVML")),
            (.pogoda, t("Tło: kolor pogody", "Background: weather colour", "Тло: колір погоди"))
        ]
        ForEach(lista.indices, id: \.self) { i in
            podpis(lista[i].1)
            WzPodglad(s: s, rodzina: .systemMedium, skala: 0.74, opcje: opcje(lista[i].0))
        }
    }

    @ViewBuilder private func uklady(_ s: WzStan) -> some View {
        podpis(t("Układ: standardowy", "Layout: standard", "Макет: стандартний"))
        WzPodglad(s: s, rodzina: .systemMedium, skala: 0.9, opcje: opcje())
        podpis(t("Układ: ze szczegółami, prognoza na dni", "Layout: with details, daily forecast", "Макет: з деталями, прогноз на дні"))
        WzPodglad(s: s, rodzina: .systemMedium, skala: 0.9, opcje: opcje(.automatyczne, .szczegoly, .dni))
        podpis(t("Układ: duża temperatura, tło kolor pogody", "Layout: large temperature, weather colour", "Макет: велика температура, колір погоди"))
        WzPodglad(s: s, rodzina: .systemMedium, skala: 0.9, opcje: opcje(.pogoda, .duzaTemperatura))
        podpis(t("Mały: ze szczegółami i z ostrzeżeniem IMGW (przykład)", "Small: details and an IMGW warning (example)", "Малий: деталі та попередження IMGW (приклад)"))
        HStack(spacing: 14) {
            WzPodglad(s: s, rodzina: .systemSmall, skala: 0.9, opcje: opcje(.automatyczne, .szczegoly))
            WzPodglad(s: WzPrzyklad.stan(Jezyk.biezacy), rodzina: .systemSmall, skala: 0.9, opcje: opcje(.granat, .duzaTemperatura))
        }
    }

    @ViewBuilder private func duzy(_ s: WzStan) -> some View {
        podpis(t("Duży: ze szczegółami, tło granat TVML", "Large: with details, TVML navy", "Великий: з деталями, темно-синє TVML"))
        WzPodglad(s: s, rodzina: .systemLarge, skala: 0.95, opcje: opcje(.granat, .szczegoly))
        podpis(t("Duży: prognoza na 7 dni, z ostrzeżeniem (przykład)", "Large: 7-day forecast, with a warning (example)", "Великий: прогноз на 7 днів, з попередженням (приклад)"))
        WzPodglad(s: WzPrzyklad.stan(Jezyk.biezacy), rodzina: .systemLarge, skala: 0.95, opcje: opcje(.automatyczne, .standardowy, .dni))
    }

    @ViewBuilder private func przezroczyste(_ s: WzStan) -> some View {
        podpis(t("Przezroczysty (iPhone: Edytuj → Dostosuj)", "Clear (iPhone: Edit → Customize)", "Прозорий (iPhone: Редагувати → Налаштувати)"))
        HStack(spacing: 16) {
            WzPodglad(s: s, rodzina: .systemSmall, opcje: opcje(przezroczysty: true))
            WzPodglad(s: s, rodzina: .systemSmall, opcje: opcje(.automatyczne, .duzaTemperatura, przezroczysty: true))
        }
        WzPodglad(s: s, rodzina: .systemMedium, opcje: opcje(przezroczysty: true))
        WzPodglad(s: s, rodzina: .systemLarge, skala: 0.85, opcje: opcje(.automatyczne, .szczegoly, przezroczysty: true))
    }

    /// TVML 2.14: „Moje położenie” — z położeniem (przykład: Wrocław) i bez zgody (Leszno, „Włącz lokalizację”)
    @ViewBuilder private func polozenie(_ s: WzStan) -> some View {
        let tu: WzStan = {
            var x = s
            x.nazwa = "Wrocław"
            x.skad = .polozenie
            return x
        }()
        let bez: WzStan = {
            var x = s
            x.skad = .wylaczone
            x.opis = WzPolozenie.wlacz(s.jezyk)
            return x
        }()
        podpis(t("Moje położenie (przykład: Wrocław)", "My location (example: Wrocław)", "Моє місцезнаходження (приклад: Вроцлав)"))
        HStack(spacing: 14) {
            WzPodglad(s: tu, rodzina: .systemSmall, skala: 0.9)
            WzPodglad(s: tu, rodzina: .systemSmall, skala: 0.9, opcje: opcje(.pogoda, .duzaTemperatura))
        }
        WzPodglad(s: tu, rodzina: .systemMedium, skala: 0.9)
        HStack(spacing: 10) {
            WzOkragly(s: tu).frame(width: 64, height: 64)
            WzProstokatny(s: tu, teraz: Date()).frame(width: 190, height: 64)
        }
        .foregroundStyle(.white)
        podpis(t("Bez zgody na lokalizację: Leszno, stuknięcie otwiera zgodę", "Without location permission: Leszno, tapping opens the permission",
                 "Без дозволу на геолокацію: Лешно, натискання відкриває дозвіл")).padding(.top, 8)
        HStack(spacing: 14) {
            WzPodglad(s: bez, rodzina: .systemSmall, skala: 0.9)
            WzPodglad(s: bez, rodzina: .systemSmall, skala: 0.9, opcje: opcje(.granat, .szczegoly))
        }
    }

    /// ekran blokady (zegar, widżet w linii i pod godziną) oraz StandBy przy ładowaniu (zegar i widżet obok)
    @ViewBuilder private func blokada(_ s: WzStan) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 8) {
                Text(WzCzas.dzienTygodnia(WzCzas.dzien(Date()), indeks: 1, jezyk: s.jezyk))
                WzWLinii(s: s)
            }
            .font(.system(size: 17, weight: .semibold))
            Text("9:41").font(.system(size: 96, weight: .bold, design: .rounded)).monospacedDigit()
            HStack(spacing: 10) {
                WzOkragly(s: s).frame(width: 64, height: 64)
                WzOkragly(s: s).environment(\.wzOpcje, opcje(.automatyczne, .szczegoly)).frame(width: 64, height: 64)
                WzProstokatny(s: s, teraz: Date()).frame(width: 158, height: 64)
            }
        }
        .foregroundStyle(.white)
        .padding(.top, 30)
        podpis(t("Inne układy pod godziną", "Other layouts below the time", "Інші макети під часом")).padding(.top, 14)
        HStack(spacing: 10) {
            WzProstokatny(s: s, teraz: Date()).environment(\.wzOpcje, opcje(.automatyczne, .duzaTemperatura))
                .frame(width: 168, height: 64)
            WzProstokatny(s: s, teraz: Date()).environment(\.wzOpcje, opcje(.automatyczne, .szczegoly))
                .frame(width: 168, height: 64)
        }
        .foregroundStyle(.white)
        podpis(t("StandBy: iPhone poziomo na ładowarce", "StandBy: iPhone on its side while charging", "StandBy: iPhone горизонтально на зарядці")).padding(.top, 18)
        HStack(spacing: 0) {
            Text("9:41").font(.system(size: 64, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
                .frame(maxWidth: .infinity)
            WzPodglad(s: s, rodzina: .systemSmall, opcje: opcje(.automatyczne, .duzaTemperatura, bezTla: true))
                .frame(maxWidth: .infinity)
        }
        .frame(height: 166)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

// MARK: - TVML 2.14: zgoda na lokalizację dla widżetu „Moje położenie”

/// Stan zgody na lokalizację (Karol 18.12.2026: „jak ktos jedzie np. do wroclawia to pokazuje mu wroclawksa temp”).
/// Tylko „Podczas używania aplikacji” — iPhone daje wtedy położenie także widżetom (NSWidgetWantsLocation), bez „Zawsze”.
@MainActor
final class ZgodaPolozenia: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var status: CLAuthorizationStatus = .notDetermined
    private let menedzer = CLLocationManager()

    override init() {
        super.init()
        menedzer.delegate = self
        status = menedzer.authorizationStatus
    }

    var dozwolone: Bool { status == .authorizedWhenInUse || status == .authorizedAlways }
    var odmowa: Bool { status == .denied || status == .restricted }

    func popros() { menedzer.requestWhenInUseAuthorization() }

    // CLLocationManager utworzony na wątku głównym wywołuje tę metodę też na nim
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            status = menedzer.authorizationStatus
            if dozwolone { WidgetCenter.shared.reloadAllTimelines() }
        }
    }
}

/// Okno po stuknięciu w widżet „Moje położenie” bez zgody (tvml://polozenie): po co, przykład i jeden przycisk.
/// Aplikacja nigdy nie pyta o lokalizację przy starcie — tylko tu i przy „Dodaj moje położenie” w zgłoszeniu.
struct ZgodaPolozeniaWidok: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.dismiss) private var zamknij
    @StateObject private var zgoda = ZgodaPolozenia()

    /// podgląd: prawdziwa pogoda z podpisem „Wrocław”, jak w prośbie Karola
    private var przyklad: WzStan {
        var s = m.stanWidzetu
        s.nazwa = "Wrocław"
        s.skad = .polozenie
        return s
    }

    private func przycisk(_ tekst: String, _ akcja: @escaping () -> Void) -> some View {
        Button(action: akcja) {
            Text(tekst).czcionka(17, .bold).foregroundStyle(.white)
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(Barwy.link, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text(NapisyPogody.t("app.widget.loc.title2", "Moje położenie", "My location", "Моє місцезнаходження"))
                        .czcionkaNaglowka(28).foregroundStyle(Barwy.tekst).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { zamknij() } label: {
                        Text(Napisy.t("app.done", "Gotowe")).czcionka(17, .bold).foregroundStyle(Barwy.link)
                    }
                    .buttonStyle(.plain)
                }
                Text(NapisyPogody.t("app.widget.loc.text2", "Wybierz w widżecie miejsce „Moje położenie”. Gdy pojedziesz np. do Wrocławia, widżet pokaże temperaturę i ostrzeżenia IMGW dla Wrocławia.",
                                    "Choose “My location” as the widget’s place. When you travel to e.g. Wrocław, the widget will show the temperature and IMGW warnings for Wrocław.",
                                    "Виберіть у віджеті місце «Моє місцезнаходження». Коли ви поїдете, напр., до Вроцлава, віджет покаже температуру й попередження IMGW для Вроцлава."))
                    .czcionka(15).foregroundStyle(Barwy.slaby).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    WzPodglad(s: przyklad, rodzina: .systemSmall, skala: 0.62)
                    WzPodglad(s: przyklad, rodzina: .systemMedium, skala: 0.62)
                }
                .environment(\.colorScheme, .light)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Barwy.granat, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityHidden(true)
                if zgoda.dozwolone {
                    Label {
                        Text(NapisyPogody.t("app.widget.loc.on", "Lokalizacja jest włączona. Widżet za chwilę pokaże pogodę dla Twojego położenia.",
                                            "Location is on. The widget will show the weather for your location in a moment.",
                                            "Геолокацію увімкнено. Віджет незабаром покаже погоду для вашого місцезнаходження."))
                            .czcionka(16).foregroundStyle(Barwy.tekst).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                    przycisk(Napisy.t("app.done", "Gotowe")) { zamknij() }
                } else if zgoda.odmowa {
                    Text(NapisyPogody.t("app.widget.loc.off", "Lokalizacja jest wyłączona dla TVML. Stuknij poniżej, potem „Lokalizacja” i wybierz „Podczas używania aplikacji”.",
                                        "Location is off for TVML. Tap below, then “Location” and choose “While Using the App”.",
                                        "Геолокацію для TVML вимкнено. Торкніться нижче, потім «Геолокація» і виберіть «Коли використовується програма»."))
                        .czcionka(16).foregroundStyle(Barwy.tekst).fixedSize(horizontal: false, vertical: true)
                    przycisk(NapisyPogody.t("app.widget.loc.settings", "Otwórz Ustawienia", "Open Settings", "Відкрити Параметри")) {
                        if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                    }
                } else {
                    Text(NapisyPogody.t("app.widget.loc.ask", "Na następnym ekranie wybierz „Podczas używania aplikacji”. Wtedy widżet też będzie znał położenie.",
                                        "On the next screen choose “While Using the App”. The widget will then know the location too.",
                                        "На наступному екрані виберіть «Коли використовується програма». Тоді віджет теж знатиме місцезнаходження."))
                        .czcionka(16).foregroundStyle(Barwy.tekst).fixedSize(horizontal: false, vertical: true)
                    przycisk(NapisyPogody.t("app.widget.loc.allow", "Zezwól na lokalizację", "Allow location", "Дозволити геолокацію")) { zgoda.popros() }
                }
                Text(NapisyPogody.t("app.widget.loc.privacy", "Na tvml.pl trafia tylko przybliżone położenie, zaokrąglone do ok. 5 km, i serwer go nie zapisuje. Nazwę miejsca ustala telefon. Bez zgody widżet pokazuje Leszno.",
                                    "Only an approximate location, rounded to about 5 km, is sent to tvml.pl, and the server does not store it. The phone finds the place name. Without permission the widget shows Leszno.",
                                    "На tvml.pl надходить лише приблизне місцезнаходження, округлене до близько 5 км, і сервер його не зберігає. Назву місця визначає телефон. Без дозволу віджет показує Лешно."))
                    .czcionka(13).foregroundStyle(Barwy.slaby).fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background(Barwy.tlo)
        .presentationDragIndicator(.visible)
    }
}

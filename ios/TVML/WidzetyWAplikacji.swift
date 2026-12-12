import SwiftUI
import WidgetKit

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
                        .font(Czcionka.naglowek(18)).foregroundStyle(Barwy.tekst).fixedSize(horizontal: false, vertical: true)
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
            NapisyPogody.t("app.widget.step4", "Miejsce zmienisz później: przytrzymaj widżet i wybierz „Edytuj widżet”.",
                           "To change the place later, touch and hold the widget and choose “Edit Widget”.",
                           "Щоб змінити місце, натисніть і утримуйте віджет і виберіть «Редагувати віджет».")
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text(NapisyPogody.t("app.widget.sheetTitle", "Widżet pogody", "Weather widget", "Віджет погоди"))
                        .font(Czcionka.naglowek(28)).foregroundStyle(Barwy.tekst).accessibilityAddTraits(.isHeader)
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
                    Text(NapisyPogody.t("app.widget.lockScreen", "Ekran blokady: przytrzymaj go, stuknij „Dostosuj”, potem pole pod godziną i wybierz TVML.",
                                        "Lock Screen: touch and hold it, tap “Customize”, then the area below the time and choose TVML.",
                                        "Екран блокування: натисніть і утримуйте його, торкніться «Налаштувати», потім поле під часом і виберіть TVML."))
                        .czcionka(13).foregroundStyle(Barwy.slaby).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background(Barwy.tlo)
        .presentationDragIndicator(.visible)
    }
}

/// Zrzuty w CI (-ekran widzety): wszystkie rozmiary widżetu z prawdziwą pogodą Leszna, na tle jak ekran główny.
struct GaleriaWidzetow: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.colorScheme) private var schemat

    var body: some View {
        let s = m.stanWidzetu
        ScrollView {
            VStack(spacing: 16) {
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
            .padding(.vertical, 60)
            .frame(maxWidth: .infinity)
        }
        .background(Barwy.granat.ignoresSafeArea())
    }
}

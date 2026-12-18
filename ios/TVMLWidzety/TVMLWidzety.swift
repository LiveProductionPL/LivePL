import WidgetKit
import SwiftUI
import AppIntents

/// TVML 2.8: rozszerzenie z widżetami pogody (com.LiveProduction.TVML.Widzety). Treść i wygląd: ios/WidzetPogody.
/// Każdy widżet ma własne miejsce (Leszno albo gmina powiatu), zmieniane przez „Edytuj widżet”.
/// TVML 2.13: w „Edytuj widżet” także tło, układ, prognoza (godziny albo dni), ostrzeżenia IMGW i logo (WidzetUstawienia.swift).
/// Odświeżanie: wpisy na kolejne godziny z prognozy (godziny przesuwają się same), nowe dane co ok. 30 minut;
/// aplikacja przeładowuje widżety, gdy sama pobierze pogodę.

enum MiejsceWidzetu: String, AppEnum {
    /// TVML 2.14: miejsce według lokalizacji telefonu (WidzetPolozenie.swift); na liście pierwsze
    case mojePolozenie = "polozenie"
    case leszno = "3063011"
    case krzemieniewo = "3013012"
    case lipno = "3013022"
    case osieczna = "3013033"
    case rydzyna = "3013043"
    case swieciechowa = "3013052"
    case wijewo = "3013062"
    case wloszakowice = "3013072"

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Miejsce"
    static var caseDisplayRepresentations: [MiejsceWidzetu: DisplayRepresentation] = [
        .mojePolozenie: DisplayRepresentation(title: "Moje położenie", subtitle: "według lokalizacji telefonu"),
        .leszno: DisplayRepresentation(title: "Leszno", subtitle: "miasto na prawach powiatu"),
        .krzemieniewo: DisplayRepresentation(title: "Krzemieniewo", subtitle: "gmina wiejska"),
        .lipno: DisplayRepresentation(title: "Lipno", subtitle: "gmina wiejska"),
        .osieczna: DisplayRepresentation(title: "Osieczna", subtitle: "gmina miejsko-wiejska"),
        .rydzyna: DisplayRepresentation(title: "Rydzyna", subtitle: "gmina miejsko-wiejska"),
        .swieciechowa: DisplayRepresentation(title: "Święciechowa", subtitle: "gmina wiejska"),
        .wijewo: DisplayRepresentation(title: "Wijewo", subtitle: "gmina wiejska"),
        .wloszakowice: DisplayRepresentation(title: "Włoszakowice", subtitle: "gmina wiejska")
    ]
}

enum TloWidzetu: String, AppEnum {
    case automatyczne, jasne, ciemne, granat, pogoda

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Tło"
    static var caseDisplayRepresentations: [TloWidzetu: DisplayRepresentation] = [
        .automatyczne: DisplayRepresentation(title: "Jak w telefonie", subtitle: "jasne w dzień, ciemne w nocy"),
        .jasne: "Jasne",
        .ciemne: "Ciemne",
        .granat: "Granat TVML",
        .pogoda: DisplayRepresentation(title: "Kolor pogody", subtitle: "niebo według pogody i pory dnia")
    ]
    var wz: WzTlo { WzTlo(rawValue: rawValue) ?? .automatyczne }
}

enum UkladWidzetu: String, AppEnum {
    case standardowy, szczegoly, duzaTemperatura

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Układ"
    static var caseDisplayRepresentations: [UkladWidzetu: DisplayRepresentation] = [
        .standardowy: "Standardowy",
        .szczegoly: DisplayRepresentation(title: "Ze szczegółami", subtitle: "odczuwalna, wiatr, wilgotność, ciśnienie"),
        .duzaTemperatura: "Duża temperatura"
    ]
    var wz: WzUklad { WzUklad(rawValue: rawValue) ?? .standardowy }
}

enum PrognozaWidzetu: String, AppEnum {
    case godziny, dni

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Prognoza"
    static var caseDisplayRepresentations: [PrognozaWidzetu: DisplayRepresentation] = [
        .godziny: "Na kolejne godziny",
        .dni: "Na kolejne dni"
    ]
    var wz: WzPrognoza { WzPrognoza(rawValue: rawValue) ?? .godziny }
}

/// Nazwa typu zostaje (WybierzMiejsce), żeby dodane już widżety zachowały swoje miejsce.
struct WybierzMiejsce: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Miejsce"
    static var description = IntentDescription("Każdy widżet może mieć inne miejsce i wygląd, np. dom i praca.")

    @Parameter(title: "Miejsce", default: .leszno)
    var miejsce: MiejsceWidzetu

    @Parameter(title: "Tło", default: .automatyczne)
    var tlo: TloWidzetu

    @Parameter(title: "Układ", default: .standardowy)
    var uklad: UkladWidzetu

    @Parameter(title: "Prognoza", default: .godziny)
    var prognoza: PrognozaWidzetu

    @Parameter(title: "Ostrzeżenia IMGW", default: true)
    var ostrzezenia: Bool

    @Parameter(title: "Logo TVML", default: true)
    var logo: Bool

    var opcje: WzOpcje {
        WzOpcje(tlo: tlo.wz, uklad: uklad.wz, prognoza: prognoza.wz, ostrzezenia: ostrzezenia, logo: logo)
    }
}

struct WpisPogody: TimelineEntry {
    let date: Date
    let stan: WzStan?
    var opcje = WzOpcje()
}

struct DostawcaPogody: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WpisPogody {
        WpisPogody(date: Date(), stan: WzPrzyklad.stan())
    }

    /// Pogoda wybranego miejsca i skąd ono jest. „Moje położenie” (TVML 2.14): bez zgody Leszno z dopiskiem
    /// „Włącz lokalizację”; bez położenia albo bez danych dla niego — zwykłe Leszno.
    private func dane(_ konfiguracja: WybierzMiejsce) async -> (WzPogoda?, WzSkad) {
        guard konfiguracja.miejsce == .mojePolozenie else { return (await WzMagazyn.pogoda(konfiguracja.miejsce.rawValue), .miejsce) }
        switch await WzPolozenie.ustal(jezyk: WzJezyk.telefonu) {
        case .brakZgody:
            return (await WzMagazyn.pogoda(WzMiejsceOpis.leszno), .wylaczone)
        case .brakPolozenia:
            return (await WzMagazyn.pogoda(WzMiejsceOpis.leszno), .miejsce)
        case .punkt(let p):
            if let w = await WzMagazyn.pogoda(punkt: p) { return (w, .polozenie) }
            return (await WzMagazyn.pogoda(WzMiejsceOpis.leszno), .miejsce)
        }
    }

    private func stan(_ p: WzPogoda, _ skad: WzSkad, na chwila: Date, jezyk: String) -> WzStan {
        var s = p.stan(na: chwila, jezyk: jezyk)
        s.skad = skad
        if skad == .wylaczone { s.opis = WzPolozenie.wlacz(jezyk) }
        return s
    }

    func snapshot(for konfiguracja: WybierzMiejsce, in context: Context) async -> WpisPogody {
        // galeria widżetów: od razu przykład, bez czekania na sieć
        if context.isPreview, WzMagazyn.zPamieci().isEmpty { return WpisPogody(date: Date(), stan: WzPrzyklad.stan(), opcje: konfiguracja.opcje) }
        let teraz = Date()
        let (p, skad) = await dane(konfiguracja)
        return WpisPogody(date: teraz, stan: p.map { stan($0, skad, na: teraz, jezyk: WzJezyk.telefonu) } ?? (context.isPreview ? WzPrzyklad.stan() : nil),
                          opcje: konfiguracja.opcje)
    }

    func timeline(for konfiguracja: WybierzMiejsce, in context: Context) async -> Timeline<WpisPogody> {
        let teraz = Date()
        let jezyk = WzJezyk.telefonu
        let opcje = konfiguracja.opcje
        let (pogoda, skad) = await dane(konfiguracja)
        guard let p = pogoda else {
            return Timeline(entries: [WpisPogody(date: teraz, stan: nil, opcje: opcje)], policy: .after(teraz.addingTimeInterval(15 * 60)))
        }
        // teraz i kolejne pełne godziny (do 6): godziny i „teraz” z prognozy przesuwają się bez sieci
        var wpisy = [WpisPogody(date: teraz, stan: stan(p, skad, na: teraz, jezyk: jezyk), opcje: opcje)]
        let k = WzCzas.kalendarz
        if let pelna = k.date(bySetting: .minute, value: 0, of: teraz.addingTimeInterval(3600)) {
            for i in 0..<6 {
                let d = pelna.addingTimeInterval(Double(i) * 3600)
                wpisy.append(WpisPogody(date: d, stan: stan(p, skad, na: d, jezyk: jezyk), opcje: opcje))
            }
        }
        return Timeline(entries: wpisy, policy: .after(teraz.addingTimeInterval(30 * 60)))
    }
}

struct WidokWpisu: View {
    @Environment(\.widgetFamily) private var rodzina
    @Environment(\.colorScheme) private var schemat
    let wpis: WpisPogody

    var body: some View {
        WzWidzet(s: wpis.stan, rodzina: rodzina, teraz: wpis.date)
            .environment(\.wzOpcje, wpis.opcje)
            .widgetURL(wpis.stan?.skad == .wylaczone ? WzAdres.polozenie : WzAdres.pogoda)
            .containerBackground(for: .widget) {
                if rodzina == .accessoryCircular || rodzina == .accessoryRectangular || rodzina == .accessoryInline {
                    Color.clear
                } else {
                    // w trybie Przezroczysty i Zabarwiony iOS to tło znika samo
                    WzBarwy.dla(wpis.opcje, schemat, stan: wpis.stan?.stan ?? "", noc: wpis.stan?.noc ?? false, akcent: false).tlo
                }
            }
    }
}

struct PogodaTVML: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "PogodaTVML", intent: WybierzMiejsce.self, provider: DostawcaPogody()) { wpis in
            WidokWpisu(wpis: wpis)
        }
        .configurationDisplayName("Pogoda TVML")
        .description("Temperatura, prognoza i ostrzeżenia IMGW dla Leszna, gmin powiatu albo Twojego położenia. Wygląd zmienisz w „Edytuj widżet”.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge,
                            .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct TVMLWidzety: WidgetBundle {
    var body: some Widget {
        PogodaTVML()
    }
}

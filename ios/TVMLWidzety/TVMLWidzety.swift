import WidgetKit
import SwiftUI
import AppIntents

/// TVML 2.8: rozszerzenie z widżetami pogody (com.LiveProduction.TVML.Widzety). Treść i wygląd: ios/WidzetPogody.
/// Każdy widżet ma własne miejsce (Leszno albo gmina powiatu), zmieniane przez „Edytuj widżet”.
/// Odświeżanie: wpisy na kolejne godziny z prognozy (godziny przesuwają się same), nowe dane co ok. 30 minut;
/// aplikacja przeładowuje widżety, gdy sama pobierze pogodę.

enum MiejsceWidzetu: String, AppEnum {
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

struct WybierzMiejsce: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Miejsce"
    static var description = IntentDescription("Każdy widżet może mieć inne miejsce, np. dom i praca.")

    @Parameter(title: "Miejsce", default: .leszno)
    var miejsce: MiejsceWidzetu
}

struct WpisPogody: TimelineEntry {
    let date: Date
    let stan: WzStan?
}

struct DostawcaPogody: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WpisPogody {
        WpisPogody(date: Date(), stan: WzPrzyklad.stan())
    }

    func snapshot(for konfiguracja: WybierzMiejsce, in context: Context) async -> WpisPogody {
        // galeria widżetów: od razu przykład, bez czekania na sieć
        if context.isPreview, WzMagazyn.zPamieci().isEmpty { return placeholder(in: context) }
        let teraz = Date()
        let p = await WzMagazyn.pogoda(konfiguracja.miejsce.rawValue)
        return WpisPogody(date: teraz, stan: p?.stan(na: teraz, jezyk: WzJezyk.telefonu) ?? (context.isPreview ? WzPrzyklad.stan() : nil))
    }

    func timeline(for konfiguracja: WybierzMiejsce, in context: Context) async -> Timeline<WpisPogody> {
        let teraz = Date()
        let jezyk = WzJezyk.telefonu
        guard let p = await WzMagazyn.pogoda(konfiguracja.miejsce.rawValue) else {
            return Timeline(entries: [WpisPogody(date: teraz, stan: nil)], policy: .after(teraz.addingTimeInterval(15 * 60)))
        }
        // teraz i kolejne pełne godziny (do 6): godziny i „teraz” z prognozy przesuwają się bez sieci
        var wpisy = [WpisPogody(date: teraz, stan: p.stan(na: teraz, jezyk: jezyk))]
        let k = WzCzas.kalendarz
        if let pelna = k.date(bySetting: .minute, value: 0, of: teraz.addingTimeInterval(3600)) {
            for i in 0..<6 {
                let d = pelna.addingTimeInterval(Double(i) * 3600)
                wpisy.append(WpisPogody(date: d, stan: p.stan(na: d, jezyk: jezyk)))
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
            .widgetURL(WzAdres.pogoda)
            .containerBackground(for: .widget) {
                if rodzina == .accessoryCircular || rodzina == .accessoryRectangular || rodzina == .accessoryInline {
                    Color.clear
                } else {
                    WzBarwy.dla(schemat).tlo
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
        .description("Temperatura, kolejne godziny i ostrzeżenia IMGW dla Leszna i gmin powiatu.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct TVMLWidzety: WidgetBundle {
    var body: some Widget {
        PogodaTVML()
    }
}

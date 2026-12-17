import SwiftUI
import WidgetKit

/// TVML 2.13: ustawienia widżetu pogody (Karol 17.12.2026: „Popracuj nad tym widgetem, więcej opcji i funkcji, użytkownik
/// może dowolnie sobie go skonfigurować wyglądem i wielkością. Powinna być opcja też tła przezroczystego”).
/// Każdy widżet ma własne ustawienia w „Edytuj widżet” (TVMLWidzety.swift), a aplikacja pokazuje te same widoki w podglądzie.
/// Przezroczystość daje iOS (Edytuj → Dostosuj → Przezroczysty albo Zabarwiony): widżet ma wtedy tło usuwane przez system,
/// tekst w jednym kolorze i ikony bez kolorów — iPhone nie pozwala aplikacji na przezroczyste tło w zwykłym trybie.

enum WzTlo: String, CaseIterable, Codable {
    /// białe w dzień telefonu, granatowe w nocy (jak dotąd)
    case automatyczne
    case jasne
    case ciemne
    /// granat TVML z jasnym tekstem
    case granat
    /// kolor nieba według pogody i pory dnia (jednolity, bez gradientu)
    case pogoda
}

enum WzUklad: String, CaseIterable, Codable {
    case standardowy
    /// odczuwalna, wiatr, wilgotność, ciśnienie (duży: też opad dziś, wschód i zachód)
    case szczegoly
    case duzaTemperatura
}

enum WzPrognoza: String, CaseIterable, Codable {
    case godziny
    case dni
}

struct WzOpcje: Hashable {
    var tlo: WzTlo = .automatyczne
    var uklad: WzUklad = .standardowy
    var prognoza: WzPrognoza = .godziny
    var ostrzezenia = true
    var logo = true
    /// tylko podgląd w aplikacji: wygląd jak w trybie „Przezroczysty” iOS (w widżecie decyduje system)
    var przezroczysty = false
    /// tylko podgląd w aplikacji: StandBy, gdzie system zdejmuje tło (jasny tekst, kolorowe ikony)
    var bezTla = false
}

private struct KluczOpcjiWidzetu: EnvironmentKey { static let defaultValue = WzOpcje() }

extension EnvironmentValues {
    var wzOpcje: WzOpcje {
        get { self[KluczOpcjiWidzetu.self] }
        set { self[KluczOpcjiWidzetu.self] = newValue }
    }
}

extension WzBarwy {
    /// Barwy według wybranego tła; w trybie przezroczystym i zabarwionym iOS liczy się tylko jasność, więc tekst jest biały.
    static func dla(_ o: WzOpcje, _ schemat: ColorScheme, stan: String, noc: Bool, akcent: Bool) -> WzBarwy {
        if akcent || o.przezroczysty || o.bezTla {
            return WzBarwy(tlo: .clear, tekst: .white, slaby: .white.opacity(0.72), niebieski: .white.opacity(0.88), ramka: .white.opacity(0.22))
        }
        switch o.tlo {
        case .automatyczne: return dla(schemat)
        case .jasne: return dla(.light)
        case .ciemne: return dla(.dark)
        case .granat:
            return WzBarwy(tlo: .wz(0x0a1f44), tekst: .white, slaby: .wz(0xb7c3dc), niebieski: .wz(0x8fc6ff), ramka: .white.opacity(0.16))
        case .pogoda:
            return WzBarwy(tlo: kolorNieba(stan, noc: noc), tekst: .white, slaby: .white.opacity(0.8), niebieski: .wz(0xc4e2ff), ramka: .white.opacity(0.22))
        }
    }

    /// Jednolity kolor nieba: niebieski przy słońcu, szaroniebieski przy chmurach i opadach, granatowy w nocy.
    /// Wszystkie z białym tekstem mają kontrast co najmniej 4,5:1.
    static func kolorNieba(_ stan: String, noc: Bool) -> Color {
        let z = WzOpis.zestaw(stan)
        if noc {
            switch z {
            case "clear", "mostly-clear": return .wz(0x14224a)
            case "partly-cloudy": return .wz(0x1a2747)
            default: return .wz(0x1e2636)
            }
        }
        switch z {
        case "clear": return .wz(0x2a6cc0)
        case "mostly-clear": return .wz(0x2f6db5)
        case "partly-cloudy": return .wz(0x3d679c)
        case "fog": return .wz(0x5c6676)
        case "storm": return .wz(0x373a57)
        case "snow", "sleet", "hail", "freezing-rain": return .wz(0x4b6584)
        case "drizzle", "rain-light", "rain", "rain-heavy": return .wz(0x3e4f66)
        case "wind": return .wz(0x45617f)
        default: return .wz(0x4d5d75)
        }
    }
}

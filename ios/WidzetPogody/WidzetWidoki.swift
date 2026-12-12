import SwiftUI
import WidgetKit

/// TVML 2.8: wygląd widżetów pogody jak w projekcie (Figma 0ySo08t1v0k4LcHXCXitIe, strona „Projekt”, ekrany 1–3):
/// mały (teraz + opis albo ostrzeżenie), średni (teraz + 5 godzin + ostrzeżenie), duży (to samo + 5 dni + „Najnowsze
/// informacje”), na ekranie blokady okrągły, prostokątny i w linii. Stuknięcie w pogodę otwiera TVML na zakładce Pogoda,
/// logo TVML (średni i duży) i „Najnowsze informacje” — stronę główną TVML. Bez gradientów, pasków bocznych i emoji.

struct WzBarwy {
    let tlo: Color
    let tekst: Color
    let slaby: Color
    let niebieski: Color
    let ramka: Color

    static func dla(_ s: ColorScheme) -> WzBarwy {
        s == .dark
            ? WzBarwy(tlo: .wz(0x131c2e), tekst: .wz(0xe8ecf4), slaby: .wz(0xa8b3c8), niebieski: .wz(0x7fb2ff), ramka: .wz(0x26334d))
            : WzBarwy(tlo: .white, tekst: .wz(0x0b1830), slaby: .wz(0x4f5a6e), niebieski: .wz(0x1f6fd1), ramka: .wz(0xe3e8f0))
    }
}

extension Color {
    static func wz(_ rgb: UInt32) -> Color {
        Color(red: Double((rgb >> 16) & 0xff) / 255, green: Double((rgb >> 8) & 0xff) / 255, blue: Double(rgb & 0xff) / 255)
    }

    /// „#ffd84d” z API ostrzeżeń
    static func wz(hex: String) -> Color {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return .wz(0xffd84d) }
        return .wz(v)
    }
}

enum WzAdres {
    static let pogoda = URL(string: "tvml://pogoda")!
    /// Trasa.swift: tvml://index = Start
    static let start = URL(string: "tvml://index")!
}

struct WzLogo: View {
    var wysokosc: CGFloat = 16
    var body: some View {
        Image("LogoWidzetu").resizable().scaledToFit().frame(height: wysokosc).accessibilityLabel("TVML")
    }
}

struct WzIkona: View {
    let stan: String
    let noc: Bool
    var body: some View {
        // TVML 2.9: widżet nie może się stale ruszać (WidgetKit), ale przy nowej pogodzie ikona płynnie przechodzi w nową
        Image(IkonyPogodyStrony.nazwa(stan, noc: noc)).resizable().scaledToFit().accessibilityHidden(true)
            .id(stan + (noc ? "-noc" : "-dzien"))
            .transition(.asymmetric(insertion: .scale(scale: 0.7).combined(with: .opacity), removal: .scale(scale: 1.15).combined(with: .opacity)))
    }
}

extension View {
    /// TVML 2.9: liczby przy nowej pogodzie przewijają się jak w liczniku (w górę, gdy cieplej)
    func wzLicznik(_ v: Double?) -> some View {
        contentTransition(.numericText(value: v ?? 0))
    }
}

extension WzStan {
    var tempTekst: String { WzLiczba.temp(temp, jezyk) }
    var minMax: String { "\(WzLiczba.temp(min, jezyk)) / \(WzLiczba.temp(max, jezyk))" }

    /// noc o danej godzinie według wschodu i zachodu dzisiejszego dnia (zapas: 7:30 i 16:00)
    func nocGodziny(_ d: Date, _ stanGodziny: String) -> Bool {
        if let w = WzOpis.nocWymuszona(stanGodziny) { return w }
        let m = WzCzas.godzina(d) * 60 + WzCzas.kalendarz.component(.minute, from: d)
        return m < (WzCzas.minuty(dni.first?.wschod ?? "") ?? 450) || m >= (WzCzas.minuty(dni.first?.zachod ?? "") ?? 960)
    }
}

extension WzOstrzezenie {
    func stopienTekst(_ j: String) -> String { WzJezyk.t(j, "\(stopien). st.", "level \(stopien)", "рівень \(stopien)") }
    func doTekst(_ j: String, _ teraz: Date) -> String {
        WzJezyk.t(j, "do", "until", "до") + " " + WzCzas.doKiedy(doKiedy, teraz: teraz)
    }
    var kolorTla: Color { .wz(hex: kolor) }
    var kolorTekstu: Color { stopien >= 3 ? .white : .wz(0x1a1300) }
}

/// Pasek ostrzeżenia IMGW w kolorze stopnia (1 żółty, 2 pomarańczowy, 3 czerwony).
struct WzPasekOstrzezenia: View {
    let o: WzOstrzezenie
    let jezyk: String
    let teraz: Date
    /// mały widżet: „Oblodzenie · 1. st.” i „IMGW, do 8:00”; średni i duży: jeden wiersz
    var dwaWiersze = false

    var body: some View {
        Group {
            if dwaWiersze {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(o.zdarzenie) · \(o.stopienTekst(jezyk))").font(.system(size: 12, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                    Text("IMGW, \(o.doTekst(jezyk, teraz))").font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                }
            } else {
                let zdarzenie = jezyk == "pl" ? o.zdarzenie.prefix(1).lowercased() + o.zdarzenie.dropFirst() : o.zdarzenie
                Text("IMGW · \(zdarzenie) \(o.doTekst(jezyk, teraz))").font(.system(size: 12, weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .foregroundStyle(o.kolorTekstu)
        .padding(.horizontal, 8).padding(.vertical, dwaWiersze ? 5 : 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(o.kolorTla, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct WzNaglowek: View {
    let s: WzStan
    let b: WzBarwy
    /// logo prowadzi do strony głównej TVML (tylko średni i duży widżet obsługują osobne miejsca do stuknięcia)
    var logoDoStartu = false

    var body: some View {
        HStack(alignment: .center, spacing: 5) {
            if logoDoStartu {
                Link(destination: WzAdres.start) { WzLogo() }
            } else {
                WzLogo()
            }
            Text(s.nazwa).font(.system(size: 14, weight: .semibold)).foregroundStyle(b.tekst).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

struct WzMaly: View {
    let s: WzStan
    let teraz: Date
    @Environment(\.colorScheme) private var schemat

    var body: some View {
        let b = WzBarwy.dla(schemat)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 2) {
                WzNaglowek(s: s, b: b)
                Spacer(minLength: 0)
                WzIkona(stan: s.stan, noc: s.noc).frame(width: 30, height: 30).offset(y: -4)
            }
            Text(s.tempTekst).font(.system(size: 34, weight: .bold)).foregroundStyle(b.tekst).wzLicznik(s.temp)
                .lineLimit(1).minimumScaleFactor(0.6).padding(.top, 2)
            Spacer(minLength: 2)
            if let o = s.ostrzezenie {
                WzPasekOstrzezenia(o: o, jezyk: s.jezyk, teraz: teraz, dwaWiersze: true)
            } else {
                Text(s.opis).font(.system(size: 13, weight: .semibold)).foregroundStyle(b.tekst).lineLimit(1).minimumScaleFactor(0.75)
                Text(s.minMax).font(.system(size: 12)).foregroundStyle(b.slaby).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Kolejne godziny: godzina, ikona, temperatura i szansa opadu (od 20%).
struct WzGodziny: View {
    let s: WzStan
    let b: WzBarwy

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(s.godziny, id: \.self) { g in
                VStack(spacing: 3) {
                    Text("\(WzCzas.godzina(g.czas))").font(.system(size: 12, weight: .medium)).foregroundStyle(b.slaby)
                    WzIkona(stan: g.stan, noc: s.nocGodziny(g.czas, g.stan)).frame(width: 24, height: 22)
                    Text(WzLiczba.temp(g.temp, s.jezyk)).font(.system(size: 12, weight: .bold)).foregroundStyle(b.tekst).wzLicznik(g.temp)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text(g.szansa >= 20 ? "\(g.szansa)%" : " ").font(.system(size: 10, weight: .semibold)).foregroundStyle(b.niebieski)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct WzSredni: View {
    let s: WzStan
    let teraz: Date
    @Environment(\.colorScheme) private var schemat

    var body: some View {
        let b = WzBarwy.dla(schemat)
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                WzNaglowek(s: s, b: b, logoDoStartu: true)
                Text(s.tempTekst).font(.system(size: 34, weight: .bold)).foregroundStyle(b.tekst).wzLicznik(s.temp)
                    .lineLimit(1).minimumScaleFactor(0.6).padding(.top, 2)
                Spacer(minLength: 2)
                Text(s.opis).font(.system(size: 13, weight: .semibold)).foregroundStyle(b.tekst).lineLimit(1).minimumScaleFactor(0.75)
                Text(s.minMax).font(.system(size: 12)).foregroundStyle(b.slaby).lineLimit(1)
            }
            .frame(width: 118, alignment: .leading)
            VStack(spacing: 6) {
                WzGodziny(s: s, b: b)
                Spacer(minLength: 0)
                if let o = s.ostrzezenie { WzPasekOstrzezenia(o: o, jezyk: s.jezyk, teraz: teraz) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct WzDuzy: View {
    let s: WzStan
    let teraz: Date
    @Environment(\.colorScheme) private var schemat

    var body: some View {
        let b = WzBarwy.dla(schemat)
        VStack(spacing: 0) {
            WzSredni(s: s, teraz: teraz).frame(height: 132)
            Rectangle().fill(b.ramka).frame(height: 1).padding(.top, 8)
            ForEach(0..<min(5, s.dni.count), id: \.self) { i in
                let d = s.dni[i]
                HStack(spacing: 6) {
                    Text(WzCzas.dzienTygodnia(d.data, indeks: i, jezyk: s.jezyk)).font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(b.tekst).lineLimit(1).frame(width: 82, alignment: .leading)
                    WzIkona(stan: d.stan, noc: false).frame(width: 28, height: 24)
                    Spacer(minLength: 0)
                    Text("\(d.szansa)%").font(.system(size: 13, weight: .semibold)).foregroundStyle(b.niebieski).frame(width: 44, alignment: .trailing)
                    Text(WzLiczba.temp(d.min, s.jezyk)).font(.system(size: 14)).foregroundStyle(b.slaby).wzLicznik(d.min).frame(width: 50, alignment: .trailing)
                    Text(WzLiczba.temp(d.max, s.jezyk)).font(.system(size: 14, weight: .bold)).foregroundStyle(b.tekst).wzLicznik(d.max).frame(width: 50, alignment: .trailing)
                }
                .frame(maxHeight: .infinity)
                Rectangle().fill(b.ramka).frame(height: 1)
            }
            HStack {
                Spacer()
                Link(destination: WzAdres.start) {
                    Text(WzJezyk.t(s.jezyk, "Najnowsze informacje", "Latest news", "Останні новини"))
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(b.tekst)
                }
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// Ekran blokady: okrągły (temperatura i min/maks), prostokątny (miejsce, ostrzeżenie albo opis, opad), w linii.
struct WzOkragly: View {
    let s: WzStan
    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Text(s.tempTekst).font(.system(size: 17, weight: .bold)).minimumScaleFactor(0.6).lineLimit(1).widgetAccentable().wzLicznik(s.temp)
                Text("\(WzLiczba.temp(s.min, s.jezyk, stopien: false))  \(WzLiczba.temp(s.max, s.jezyk, stopien: false))")
                    .font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 4)
        }
    }
}

struct WzProstokatny: View {
    let s: WzStan
    let teraz: Date
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(s.nazwa) \(s.tempTekst)").font(.system(size: 15, weight: .bold)).lineLimit(1).widgetAccentable()
            if let o = s.ostrzezenie {
                Text("\(o.zdarzenie) \(o.doTekst(s.jezyk, teraz))").font(.system(size: 13, weight: .medium)).lineLimit(1)
            } else {
                Text(s.opis).font(.system(size: 13, weight: .medium)).lineLimit(1)
            }
            Text(s.opadOd ?? s.minMax).font(.system(size: 13)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Brak danych (pierwsze dodanie bez internetu).
struct WzBrak: View {
    let jezyk: String
    @Environment(\.colorScheme) private var schemat
    var body: some View {
        let b = WzBarwy.dla(schemat)
        VStack(alignment: .leading, spacing: 6) {
            WzLogo()
            Text(WzJezyk.t(jezyk, "Pogoda pojawi się, gdy telefon połączy się z internetem.",
                           "The weather will appear when the phone is online.",
                           "Погода з’явиться, коли телефон під’єднається до інтернету."))
                .font(.system(size: 12, weight: .medium)).foregroundStyle(b.slaby)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Widżet danego rozmiaru (rozszerzenie i podgląd w aplikacji).
struct WzWidzet: View {
    let s: WzStan?
    let rodzina: WidgetFamily
    let teraz: Date
    var jezyk = WzJezyk.telefonu

    var body: some View {
        if let s {
            switch rodzina {
            case .systemSmall: WzMaly(s: s, teraz: teraz)
            case .systemMedium: WzSredni(s: s, teraz: teraz)
            case .systemLarge, .systemExtraLarge: WzDuzy(s: s, teraz: teraz)
            case .accessoryCircular: WzOkragly(s: s)
            case .accessoryRectangular: WzProstokatny(s: s, teraz: teraz)
            case .accessoryInline: Text("\(s.tempTekst) \(s.nazwa)")
            @unknown default: WzMaly(s: s, teraz: teraz)
            }
        } else if rodzina == .accessoryInline {
            Text("TVML")
        } else if rodzina == .accessoryCircular || rodzina == .accessoryRectangular {
            Text("TVML").font(.system(size: 13, weight: .bold))
        } else {
            WzBrak(jezyk: jezyk)
        }
    }
}

/// Podgląd widżetu w aplikacji (karta na zakładce Pogoda, instrukcja „Jak dodać”): ta sama treść w ramce widżetu.
struct WzPodglad: View {
    let s: WzStan
    let rodzina: WidgetFamily
    var skala: CGFloat = 1
    @Environment(\.colorScheme) private var schemat

    private var rozmiar: CGSize {
        switch rodzina {
        case .systemMedium: return CGSize(width: 338, height: 158)
        case .systemLarge: return CGSize(width: 338, height: 354)
        default: return CGSize(width: 158, height: 158)
        }
    }

    var body: some View {
        WzWidzet(s: s, rodzina: rodzina, teraz: Date(), jezyk: s.jezyk)
            .padding(16)
            .frame(width: rozmiar.width, height: rozmiar.height)
            .background(WzBarwy.dla(schemat).tlo, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .scaleEffect(skala)
            .frame(width: rozmiar.width * skala, height: rozmiar.height * skala)
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
    }
}

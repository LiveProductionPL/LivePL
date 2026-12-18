import SwiftUI
import WidgetKit

/// TVML 2.8: wygląd widżetów pogody jak w projekcie (Figma 0ySo08t1v0k4LcHXCXitIe, strona „Projekt”, ekrany 1–3).
/// TVML 2.13 (Karol 17.12.2026: „więcej opcji i funkcji … wyglądem i wielkością … opcja też tła przezroczystego”):
/// każdy widżet ma tło, układ (standardowy, ze szczegółami, duża temperatura), prognozę (godziny albo dni), ostrzeżenia
/// i logo do wyboru (WidzetUstawienia.swift). Rozmiary: mały, średni, duży, bardzo duży (iPad) i trzy na ekranie blokady.
/// W trybie „Przezroczysty” i „Zabarwiony” iOS tło znika, tekst jest jednokolorowy, a ikony szare (nie białe plamy).
/// Stuknięcie w pogodę otwiera TVML na zakładce Pogoda, logo i „Najnowsze informacje” — stronę główną TVML.
/// Bez gradientów, pasków bocznych i emoji.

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
    /// TVML 2.14: „Moje położenie” bez zgody — okno ze zgodą na lokalizację w aplikacji (Trasa.swift: tvml://polozenie)
    static let polozenie = URL(string: "tvml://polozenie")!
}

/// Czy widok jest jednokolorowy: tryb Przezroczysty/Zabarwiony iOS, StandBy nocą, ekran blokady albo podgląd „przezroczysty”.
enum WzCzyAkcent {
    static func tak(_ tryb: WidgetRenderingMode, _ o: WzOpcje) -> Bool { tryb != .fullColor || o.przezroczysty }
    /// jasny tekst także wtedy, gdy system zdjął tło (StandBy przy ładowaniu, ekran blokady iPada): ciemny tekst zniknąłby na czerni
    static func barwy(_ tryb: WidgetRenderingMode, tloWidoczne: Bool) -> Bool { tryb != .fullColor || !tloWidoczne }
}

struct WzLogo: View {
    var wysokosc: CGFloat = 16
    @Environment(\.wzOpcje) private var o

    var body: some View {
        Image("LogoWidzetu").resizable().widgetAccentedRenderingMode(.desaturated).scaledToFit().frame(height: wysokosc)
            .saturation(o.przezroczysty ? 0 : 1)
            .accessibilityLabel("TVML")
    }
}

struct WzIkona: View {
    let stan: String
    let noc: Bool
    @Environment(\.wzOpcje) private var o

    var body: some View {
        // TVML 2.9: widżet nie może się stale ruszać (WidgetKit), ale przy nowej pogodzie ikona płynnie przechodzi w nową
        Image(IkonyPogodyStrony.nazwa(stan, noc: noc)).resizable().widgetAccentedRenderingMode(.desaturated).scaledToFit()
            .saturation(o.przezroczysty ? 0 : 1)
            .accessibilityHidden(true)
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

    /// Szczegóły do układu „Ze szczegółami”, w tej kolejności (tylko te, które serwer podał).
    func szczegoly(_ ile: Int) -> [WzSzczegol] {
        var l: [WzSzczegol] = []
        if odczuwalna != nil {
            l.append(WzSzczegol(ikona: "thermometer.medium", wartosc: WzLiczba.stopnie(odczuwalna),
                                nazwa: WzJezyk.t(jezyk, "Odczuwalna", "Feels like", "Відчувається")))
        }
        if wiatr != nil {
            l.append(WzSzczegol(ikona: "wind", wartosc: WzLiczba.wiatr(wiatr), nazwa: WzJezyk.t(jezyk, "Wiatr", "Wind", "Вітер"),
                                kierunek: kierunek.flatMap(WzKierunek.stopnie)))
        }
        if wilgotnosc != nil {
            l.append(WzSzczegol(ikona: "humidity", wartosc: WzLiczba.procent(wilgotnosc), nazwa: WzJezyk.t(jezyk, "Wilgotność", "Humidity", "Вологість")))
        }
        if cisnienie != nil {
            l.append(WzSzczegol(ikona: "gauge.with.dots.needle.50percent", wartosc: WzLiczba.cisnienie(cisnienie),
                                nazwa: WzJezyk.t(jezyk, "Ciśnienie", "Pressure", "Тиск")))
        }
        if opadDzis != nil {
            l.append(WzSzczegol(ikona: "drop", wartosc: WzLiczba.mm(opadDzis, jezyk), nazwa: WzJezyk.t(jezyk, "Opad dziś", "Rain today", "Опади сьогодні")))
        }
        if !wschod.isEmpty, !zachod.isEmpty {
            l.append(WzSzczegol(ikona: "sunrise", wartosc: "\(wschod)–\(zachod)", nazwa: WzJezyk.t(jezyk, "Wschód i zachód", "Sunrise and sunset", "Схід і захід")))
        }
        return Array(l.prefix(ile))
    }
}

struct WzSzczegol: Hashable {
    let ikona: String
    let wartosc: String
    let nazwa: String
    /// skąd wieje (stopnie), strzałka pokazuje, dokąd
    var kierunek: Double? = nil
}

/// „WNW” z serwera → stopnie (strzałka zamiast liter, bo litery są angielskie).
enum WzKierunek {
    private static let nazwy = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
    static func stopnie(_ tekst: String) -> Double? {
        nazwy.firstIndex(of: tekst.uppercased().trimmingCharacters(in: .whitespaces)).map { Double($0) * 22.5 }
    }
}

extension WzCzas {
    /// „Dziś”, „Pt”, „Sb” (prognoza dzienna w pasku)
    static func dzienKrotki(_ data: String, indeks: Int, jezyk: String) -> String {
        if indeks == 0 { return WzJezyk.t(jezyk, "Dziś", "Today", "Сьогодні") }
        let pelny = dzienTygodnia(data, indeks: indeks, jezyk: jezyk)
        return String(pelny.split(separator: " ").first ?? Substring(pelny))
    }
}

extension WzOstrzezenie {
    func stopienTekst(_ j: String) -> String { WzJezyk.t(j, "\(stopien). st.", "level \(stopien)", "рівень \(stopien)") }
    func doTekst(_ j: String, _ teraz: Date) -> String {
        WzJezyk.t(j, "do", "until", "до") + " " + WzCzas.doKiedy(doKiedy, teraz: teraz)
    }
    var kolorTla: Color { .wz(hex: kolor) }
    var kolorTekstu: Color { stopien >= 3 ? .white : .wz(0x1a1300) }
    func zdarzenieMale(_ j: String) -> String { j == "pl" ? zdarzenie.prefix(1).lowercased() + zdarzenie.dropFirst() : zdarzenie }
}

/// Pasek ostrzeżenia IMGW w kolorze stopnia (1 żółty, 2 pomarańczowy, 3 czerwony); w trybie przezroczystym półprzezroczysty.
struct WzPasekOstrzezenia: View {
    let o: WzOstrzezenie
    let jezyk: String
    let teraz: Date
    /// mały widżet: „Oblodzenie · 1. st.” i „IMGW, do 8:00”; średni i duży: jeden wiersz
    var dwaWiersze = false
    @Environment(\.widgetRenderingMode) private var tryb
    @Environment(\.wzOpcje) private var opcje

    var body: some View {
        let akcent = WzCzyAkcent.tak(tryb, opcje)
        Group {
            if dwaWiersze {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(o.zdarzenie) · \(o.stopienTekst(jezyk))").font(.system(size: 12, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                    Text("IMGW, \(o.doTekst(jezyk, teraz))").font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                }
            } else {
                Text("IMGW · \(o.zdarzenieMale(jezyk)) \(o.doTekst(jezyk, teraz))").font(.system(size: 12, weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .foregroundStyle(akcent ? Color.white : o.kolorTekstu)
        .padding(.horizontal, 8).padding(.vertical, dwaWiersze ? 5 : 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(akcent ? Color.white.opacity(0.2) : o.kolorTla, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .widgetAccentable()
        .accessibilityElement(children: .combine)
    }
}

/// Krótkie ostrzeżenie w rogu („Oblodzenie do 8:00”) — gdy na pełny pasek nie ma miejsca.
struct WzPigulka: View {
    let o: WzOstrzezenie
    let jezyk: String
    let teraz: Date
    @Environment(\.widgetRenderingMode) private var tryb
    @Environment(\.wzOpcje) private var opcje

    var body: some View {
        let akcent = WzCzyAkcent.tak(tryb, opcje)
        Text("\(o.zdarzenie) \(o.doTekst(jezyk, teraz))")
            .font(.system(size: 11, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(akcent ? Color.white : o.kolorTekstu)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(akcent ? Color.white.opacity(0.2) : o.kolorTla, in: Capsule())
            .widgetAccentable()
            .accessibilityLabel("IMGW: \(o.zdarzenie), \(o.stopienTekst(jezyk)), \(o.doTekst(jezyk, teraz))")
    }
}

struct WzNaglowek: View {
    let s: WzStan
    let b: WzBarwy
    /// logo prowadzi do strony głównej TVML (tylko średni i duży widżet obsługują osobne miejsca do stuknięcia)
    var logoDoStartu = false
    @Environment(\.wzOpcje) private var o

    var body: some View {
        if s.skad == .miejsce {
            rzad(zLogo: o.logo)
        } else {
            // TVML 2.14: przy „Moim położeniu” nazwa z telefonu bywa dłuższa niż „Leszno” — gdy się nie mieści
            // (mały widżet: „Wroc…”), ustępuje jej logo
            ViewThatFits(in: .horizontal) {
                rzad(zLogo: o.logo)
                rzad(zLogo: false)
            }
        }
    }

    private func rzad(zLogo: Bool) -> some View {
        HStack(alignment: .center, spacing: 5) {
            if zLogo {
                if logoDoStartu {
                    Link(destination: WzAdres.start) { WzLogo() }
                } else {
                    WzLogo()
                }
            }
            // TVML 2.14: strzałka przy „Moim położeniu”, przekreślona, gdy lokalizacja jest wyłączona
            if s.skad != .miejsce {
                Image(systemName: s.skad == .polozenie ? "location.fill" : "location.slash")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(b.tekst).widgetAccentable()
                    .accessibilityLabel(s.skad == .polozenie ? WzPolozenie.nazwaZapasowa(s.jezyk) : WzPolozenie.wlacz(s.jezyk))
            }
            Text(s.nazwa).font(.system(size: 14, weight: .semibold)).foregroundStyle(b.tekst).lineLimit(1).minimumScaleFactor(0.7)
                .widgetAccentable()
        }
    }
}

struct WzTemperatura: View {
    let s: WzStan
    let b: WzBarwy
    let rozmiar: CGFloat

    var body: some View {
        Text(s.tempTekst).font(.system(size: rozmiar, weight: rozmiar >= 40 ? .semibold : .bold)).foregroundStyle(b.tekst).wzLicznik(s.temp)
            .lineLimit(1).minimumScaleFactor(0.5).widgetAccentable()
    }
}

/// Prognoza w pasku: kolejne godziny (godzina, ikona, temperatura, szansa opadu od 20%) albo kolejne dni (dzień, ikona, maks. i min.).
struct WzPasmo: View {
    let s: WzStan
    let b: WzBarwy
    let prognoza: WzPrognoza
    let ile: Int
    /// bez szansy opadu (godziny) i z min. obok maks. (dni) — do średniego widżetu
    var zwarte = false

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if prognoza == .dni {
                ForEach(Array(s.dni.prefix(ile).enumerated()), id: \.offset) { i, d in
                    VStack(spacing: zwarte ? 2 : 3) {
                        Text(WzCzas.dzienKrotki(d.data, indeks: i, jezyk: s.jezyk)).font(.system(size: 12, weight: .medium)).foregroundStyle(b.slaby)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        WzIkona(stan: d.stan, noc: false).frame(width: 24, height: zwarte ? 20 : 22)
                        if zwarte {
                            HStack(spacing: 3) {
                                Text(WzLiczba.stopnie(d.max)).font(.system(size: 12, weight: .bold)).foregroundStyle(b.tekst)
                                Text(WzLiczba.stopnie(d.min)).font(.system(size: 11)).foregroundStyle(b.slaby)
                            }
                            .lineLimit(1).minimumScaleFactor(0.7)
                        } else {
                            Text(WzLiczba.stopnie(d.max)).font(.system(size: 12, weight: .bold)).foregroundStyle(b.tekst).wzLicznik(d.max)
                            Text(WzLiczba.stopnie(d.min)).font(.system(size: 11)).foregroundStyle(b.slaby).wzLicznik(d.min)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                ForEach(Array(s.godziny.prefix(ile)), id: \.self) { g in
                    VStack(spacing: zwarte ? 2 : 3) {
                        Text("\(WzCzas.godzina(g.czas))").font(.system(size: 12, weight: .medium)).foregroundStyle(b.slaby)
                        WzIkona(stan: g.stan, noc: s.nocGodziny(g.czas, g.stan)).frame(width: 24, height: zwarte ? 20 : 22)
                        Text(WzLiczba.temp(g.temp, s.jezyk)).font(.system(size: 12, weight: .bold)).foregroundStyle(b.tekst).wzLicznik(g.temp)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        if !zwarte {
                            Text(g.szansa >= 20 ? "\(g.szansa)%" : " ").font(.system(size: 10, weight: .semibold)).foregroundStyle(b.niebieski)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

/// Szczegóły w kolumnach: ikona, wartość i podpis („Wiatr 14 km/h” ze strzałką kierunku).
struct WzSiatka: View {
    let lista: [WzSzczegol]
    let b: WzBarwy
    let kolumny: Int
    var podpisy = true

    private var wiersze: [[WzSzczegol]] {
        stride(from: 0, to: lista.count, by: kolumny).map { Array(lista[$0..<min($0 + kolumny, lista.count)]) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(wiersze, id: \.self) { w in
                HStack(alignment: .top, spacing: 8) {
                    ForEach(w, id: \.self) { e in WzKomorka(e: e, b: b, podpis: podpisy) }
                    ForEach(w.count..<kolumny, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
    }
}

struct WzKomorka: View {
    let e: WzSzczegol
    let b: WzBarwy
    var podpis = true

    var body: some View {
        HStack(alignment: .top, spacing: 5) {
            Image(systemName: e.ikona).font(.system(size: 11, weight: .semibold)).foregroundStyle(b.slaby).frame(width: 15).padding(.top, 2)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 3) {
                    Text(e.wartosc).font(.system(size: 13, weight: .bold)).foregroundStyle(b.tekst).lineLimit(1).minimumScaleFactor(0.7)
                    if let k = e.kierunek {
                        Image(systemName: "location.north.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(b.slaby)
                            .rotationEffect(.degrees(k + 180)).accessibilityHidden(true)
                    }
                }
                if podpis {
                    Text(e.nazwa).font(.system(size: 10, weight: .medium)).foregroundStyle(b.slaby).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Szczegół w jednym wierszu: „Odczuwalna −4°” (mały widżet).
struct WzLiniaSzczegolu: View {
    let e: WzSzczegol
    let b: WzBarwy

    var body: some View {
        HStack(spacing: 4) {
            Text(e.nazwa).font(.system(size: 12, weight: .medium)).foregroundStyle(b.slaby)
            Text(e.wartosc).font(.system(size: 12, weight: .bold)).foregroundStyle(b.tekst)
            if let k = e.kierunek {
                Image(systemName: "location.north.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(b.slaby)
                    .rotationEffect(.degrees(k + 180)).accessibilityHidden(true)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
    }
}

/// Dzień w liście: nazwa, ikona, szansa opadu, min. i maks.
struct WzWierszDnia: View {
    let s: WzStan
    let b: WzBarwy
    let i: Int

    var body: some View {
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
        .accessibilityElement(children: .combine)
    }
}

/// Góra średniego i dużego widżetu: miejsce i temperatura po lewej, ikona, opis i min./maks. (albo ostrzeżenie) po prawej.
struct WzGora: View {
    let s: WzStan
    let b: WzBarwy
    let teraz: Date
    /// ostrzeżenie w rogu zamiast min./maks. (średni widżet, gdzie pełny pasek się nie mieści)
    var ostrzezenieWRogu: WzOstrzezenie?
    var rozmiar: CGFloat = 38

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                WzNaglowek(s: s, b: b, logoDoStartu: true)
                WzTemperatura(s: s, b: b, rozmiar: rozmiar)
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                WzIkona(stan: s.stan, noc: s.noc).frame(width: 28, height: 26)
                Text(s.opis).font(.system(size: 13, weight: .semibold)).foregroundStyle(b.tekst).lineLimit(1).minimumScaleFactor(0.75)
                if let o = ostrzezenieWRogu {
                    WzPigulka(o: o, jezyk: s.jezyk, teraz: teraz)
                } else {
                    Text(s.minMax).font(.system(size: 12)).foregroundStyle(b.slaby).lineLimit(1)
                }
            }
        }
    }
}

struct WzStopka: View {
    let s: WzStan
    let b: WzBarwy

    var body: some View {
        HStack {
            Spacer()
            Link(destination: WzAdres.start) {
                Text(WzJezyk.t(s.jezyk, "Najnowsze informacje", "Latest news", "Останні новини"))
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(b.tekst)
            }
        }
    }
}

struct WzMaly: View {
    let s: WzStan
    let teraz: Date
    @Environment(\.colorScheme) private var schemat
    @Environment(\.widgetRenderingMode) private var tryb
    @Environment(\.showsWidgetContainerBackground) private var tloWidoczne
    @Environment(\.wzOpcje) private var o

    var body: some View {
        let b = WzBarwy.dla(o, schemat, stan: s.stan, noc: s.noc, akcent: WzCzyAkcent.barwy(tryb, tloWidoczne: tloWidoczne))
        let ostrz = o.ostrzezenia ? s.ostrzezenie : nil
        Group {
            switch o.uklad {
            case .duzaTemperatura:
                VStack(alignment: .leading, spacing: 0) {
                    WzNaglowek(s: s, b: b)
                    Spacer(minLength: 0)
                    WzTemperatura(s: s, b: b, rozmiar: 54)
                    HStack(spacing: 5) {
                        WzIkona(stan: s.stan, noc: s.noc).frame(width: 22, height: 22)
                        if let ostrz {
                            WzPigulka(o: ostrz, jezyk: s.jezyk, teraz: teraz)
                        } else {
                            Text(s.opis).font(.system(size: 13, weight: .semibold)).foregroundStyle(b.tekst).lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                }
            case .szczegoly:
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 2) {
                        WzNaglowek(s: s, b: b)
                        Spacer(minLength: 0)
                        WzIkona(stan: s.stan, noc: s.noc).frame(width: 26, height: 26).offset(y: -3)
                    }
                    WzTemperatura(s: s, b: b, rozmiar: 30)
                    Spacer(minLength: 2)
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(s.szczegoly(ostrz == nil ? 3 : 1), id: \.self) { e in WzLiniaSzczegolu(e: e, b: b) }
                    }
                    if let ostrz {
                        WzPasekOstrzezenia(o: ostrz, jezyk: s.jezyk, teraz: teraz).padding(.top, 4)
                    }
                }
            case .standardowy:
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 2) {
                        WzNaglowek(s: s, b: b)
                        Spacer(minLength: 0)
                        WzIkona(stan: s.stan, noc: s.noc).frame(width: 30, height: 30).offset(y: -4)
                    }
                    WzTemperatura(s: s, b: b, rozmiar: 36).padding(.top, 2)
                    Spacer(minLength: 2)
                    if let ostrz {
                        WzPasekOstrzezenia(o: ostrz, jezyk: s.jezyk, teraz: teraz, dwaWiersze: true)
                    } else {
                        Text(s.opis).font(.system(size: 13, weight: .semibold)).foregroundStyle(b.tekst).lineLimit(1).minimumScaleFactor(0.75)
                        Text(s.minMax).font(.system(size: 12)).foregroundStyle(b.slaby).lineLimit(1)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct WzSredni: View {
    let s: WzStan
    let teraz: Date
    @Environment(\.colorScheme) private var schemat
    @Environment(\.widgetRenderingMode) private var tryb
    @Environment(\.showsWidgetContainerBackground) private var tloWidoczne
    @Environment(\.wzOpcje) private var o

    var body: some View {
        let b = WzBarwy.dla(o, schemat, stan: s.stan, noc: s.noc, akcent: WzCzyAkcent.barwy(tryb, tloWidoczne: tloWidoczne))
        let ostrz = o.ostrzezenia ? s.ostrzezenie : nil
        Group {
            switch o.uklad {
            case .duzaTemperatura:
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        WzNaglowek(s: s, b: b, logoDoStartu: true)
                        Spacer(minLength: 0)
                        WzTemperatura(s: s, b: b, rozmiar: 66)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 3) {
                        WzIkona(stan: s.stan, noc: s.noc).frame(width: 54, height: 50)
                        Spacer(minLength: 0)
                        Text(s.opis).font(.system(size: 14, weight: .semibold)).foregroundStyle(b.tekst).lineLimit(1).minimumScaleFactor(0.7)
                        if let ostrz {
                            WzPigulka(o: ostrz, jezyk: s.jezyk, teraz: teraz)
                        } else {
                            Text(s.minMax).font(.system(size: 12)).foregroundStyle(b.slaby).lineLimit(1)
                        }
                    }
                }
            case .szczegoly:
                VStack(spacing: 0) {
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 0) {
                            WzNaglowek(s: s, b: b, logoDoStartu: true)
                            HStack(alignment: .center, spacing: 4) {
                                WzTemperatura(s: s, b: b, rozmiar: 34)
                                WzIkona(stan: s.stan, noc: s.noc).frame(width: 28, height: 26)
                            }
                        }
                        .frame(width: 128, alignment: .leading)
                        if let ostrz {
                            VStack(alignment: .leading, spacing: 4) {
                                WzPasekOstrzezenia(o: ostrz, jezyk: s.jezyk, teraz: teraz, dwaWiersze: true)
                                WzSiatka(lista: s.szczegoly(2), b: b, kolumny: 2, podpisy: false)
                            }
                        } else {
                            WzSiatka(lista: s.szczegoly(4), b: b, kolumny: 2)
                        }
                    }
                    Spacer(minLength: 4)
                    WzPasmo(s: s, b: b, prognoza: o.prognoza, ile: 6, zwarte: true)
                }
            case .standardowy:
                VStack(spacing: 0) {
                    WzGora(s: s, b: b, teraz: teraz, ostrzezenieWRogu: ostrz)
                    Spacer(minLength: 4)
                    WzPasmo(s: s, b: b, prognoza: o.prognoza, ile: 6, zwarte: true)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct WzDuzy: View {
    let s: WzStan
    let teraz: Date
    @Environment(\.colorScheme) private var schemat
    @Environment(\.widgetRenderingMode) private var tryb
    @Environment(\.showsWidgetContainerBackground) private var tloWidoczne
    @Environment(\.wzOpcje) private var o

    var body: some View {
        let b = WzBarwy.dla(o, schemat, stan: s.stan, noc: s.noc, akcent: WzCzyAkcent.barwy(tryb, tloWidoczne: tloWidoczne))
        let ostrz = o.ostrzezenia ? s.ostrzezenie : nil
        VStack(spacing: 0) {
            switch o.uklad {
            case .duzaTemperatura:
                HStack(alignment: .top) {
                    WzNaglowek(s: s, b: b, logoDoStartu: true)
                    Spacer(minLength: 0)
                }
                HStack(alignment: .center, spacing: 8) {
                    WzTemperatura(s: s, b: b, rozmiar: 76)
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 2) {
                        WzIkona(stan: s.stan, noc: s.noc).frame(width: 62, height: 56)
                        Text(s.opis).font(.system(size: 15, weight: .semibold)).foregroundStyle(b.tekst).lineLimit(1).minimumScaleFactor(0.7)
                        Text(s.minMax).font(.system(size: 13)).foregroundStyle(b.slaby).lineLimit(1)
                    }
                }
                if let ostrz { WzPasekOstrzezenia(o: ostrz, jezyk: s.jezyk, teraz: teraz).padding(.top, 6) }
                Spacer(minLength: 8)
                WzPasmo(s: s, b: b, prognoza: .godziny, ile: 6)
                Rectangle().fill(b.ramka).frame(height: 1).padding(.top, 6)
                ForEach(0..<min(ostrz == nil ? 3 : 2, s.dni.count), id: \.self) { i in
                    WzWierszDnia(s: s, b: b, i: i)
                    Rectangle().fill(b.ramka).frame(height: 1)
                }
            case .szczegoly:
                WzGora(s: s, b: b, teraz: teraz)
                if let ostrz { WzPasekOstrzezenia(o: ostrz, jezyk: s.jezyk, teraz: teraz).padding(.top, 8) }
                WzSiatka(lista: s.szczegoly(6), b: b, kolumny: 3).padding(.top, 12)
                Rectangle().fill(b.ramka).frame(height: 1).padding(.top, 10)
                if o.prognoza == .godziny {
                    WzPasmo(s: s, b: b, prognoza: .godziny, ile: 6).padding(.top, 8)
                    Rectangle().fill(b.ramka).frame(height: 1).padding(.top, 6)
                }
                // bez pustych pasów: pod godzinami 2 dni (z ostrzeżeniem 1), przy prognozie na dni 4 (z ostrzeżeniem 3)
                let ileDni = o.prognoza == .godziny ? (ostrz == nil ? 2 : 1) : (ostrz == nil ? 4 : 3)
                ForEach(0..<min(ileDni, s.dni.count), id: \.self) { i in
                    WzWierszDnia(s: s, b: b, i: i)
                    Rectangle().fill(b.ramka).frame(height: 1)
                }
            case .standardowy:
                WzGora(s: s, b: b, teraz: teraz)
                if let ostrz { WzPasekOstrzezenia(o: ostrz, jezyk: s.jezyk, teraz: teraz).padding(.top, 8) }
                if o.prognoza == .godziny {
                    WzPasmo(s: s, b: b, prognoza: .godziny, ile: 6).padding(.top, 10)
                }
                Rectangle().fill(b.ramka).frame(height: 1).padding(.top, 8)
                // z ostrzeżeniem o jeden dzień mniej, żeby wiersze się nie ścisnęły
                ForEach(0..<min(o.prognoza == .dni ? (ostrz == nil ? 7 : 6) : (ostrz == nil ? 5 : 4), s.dni.count), id: \.self) { i in
                    WzWierszDnia(s: s, b: b, i: i)
                    Rectangle().fill(b.ramka).frame(height: 1)
                }
            }
            WzStopka(s: s, b: b).padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// iPad: po lewej teraz i szczegóły, po prawej 8 godzin i 5 dni.
struct WzBardzoDuzy: View {
    let s: WzStan
    let teraz: Date
    @Environment(\.colorScheme) private var schemat
    @Environment(\.widgetRenderingMode) private var tryb
    @Environment(\.showsWidgetContainerBackground) private var tloWidoczne
    @Environment(\.wzOpcje) private var o

    var body: some View {
        let b = WzBarwy.dla(o, schemat, stan: s.stan, noc: s.noc, akcent: WzCzyAkcent.barwy(tryb, tloWidoczne: tloWidoczne))
        let ostrz = o.ostrzezenia ? s.ostrzezenie : nil
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 0) {
                WzGora(s: s, b: b, teraz: teraz, rozmiar: o.uklad == .duzaTemperatura ? 64 : 44)
                if let ostrz { WzPasekOstrzezenia(o: ostrz, jezyk: s.jezyk, teraz: teraz).padding(.top, 10) }
                Spacer(minLength: 10)
                if o.uklad != .duzaTemperatura {
                    WzSiatka(lista: s.szczegoly(6), b: b, kolumny: 3)
                    Spacer(minLength: 10)
                }
                WzStopka(s: s, b: b)
            }
            .frame(maxWidth: .infinity)
            Rectangle().fill(b.ramka).frame(width: 1)
            VStack(spacing: 0) {
                WzPasmo(s: s, b: b, prognoza: .godziny, ile: 8)
                Rectangle().fill(b.ramka).frame(height: 1).padding(.top, 8)
                ForEach(0..<min(5, s.dni.count), id: \.self) { i in
                    WzWierszDnia(s: s, b: b, i: i)
                    if i < min(5, s.dni.count) - 1 { Rectangle().fill(b.ramka).frame(height: 1) }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// Symbol pogody z systemu (ekran blokady: widżet w linii pokazuje tylko symbole systemowe, nie własne ikony).
enum WzSymbol {
    static func nazwa(_ stan: String, noc: Bool) -> String {
        switch WzOpis.zestaw(stan) {
        case "clear": return noc ? "moon.stars.fill" : "sun.max.fill"
        case "mostly-clear", "partly-cloudy": return noc ? "cloud.moon.fill" : "cloud.sun.fill"
        case "fog": return "cloud.fog.fill"
        case "drizzle", "rain-light": return "cloud.drizzle.fill"
        case "rain": return "cloud.rain.fill"
        case "rain-heavy": return "cloud.heavyrain.fill"
        case "storm": return "cloud.bolt.rain.fill"
        case "snow": return "cloud.snow.fill"
        case "sleet", "freezing-rain": return "cloud.sleet.fill"
        case "hail": return "cloud.hail.fill"
        case "wind": return "wind"
        default: return "cloud.fill"
        }
    }
}

/// Ekran blokady (Karol 17.12.2026: „na wygaszaczu też fajnie, jakby ta pogoda była widoczna tak jak zegar”):
/// w linii nad zegarem (symbol, temperatura, miejsce), okrągły i prostokątny — według wybranego układu.
struct WzOkragly: View {
    let s: WzStan
    @Environment(\.wzOpcje) private var o

    var body: some View {
        switch o.uklad {
        case .szczegoly:
            // wskaźnik: dzisiejsza temperatura między min. a maks.
            let dol = Swift.min(s.min ?? s.temp ?? 0, s.temp ?? 0)
            let gora = Swift.max(s.max ?? s.temp ?? 0, s.temp ?? 0, dol + 0.1)
            Gauge(value: s.temp ?? dol, in: dol...gora) {
                Image(systemName: WzSymbol.nazwa(s.stan, noc: s.noc))
            } currentValueLabel: {
                Text(WzLiczba.temp(s.temp, s.jezyk, stopien: false)).wzLicznik(s.temp)
            } minimumValueLabel: {
                Text(WzLiczba.stopnie(s.min).replacingOccurrences(of: "°", with: ""))
            } maximumValueLabel: {
                Text(WzLiczba.stopnie(s.max).replacingOccurrences(of: "°", with: ""))
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
        case .duzaTemperatura:
            ZStack {
                AccessoryWidgetBackground()
                Text(s.tempTekst).font(.system(size: 24, weight: .semibold)).minimumScaleFactor(0.5).lineLimit(1)
                    .widgetAccentable().wzLicznik(s.temp).padding(.horizontal, 4)
            }
        case .standardowy:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    Image(systemName: WzSymbol.nazwa(s.stan, noc: s.noc)).font(.system(size: 15, weight: .semibold)).widgetAccentable()
                    Text(s.tempTekst).font(.system(size: 17, weight: .bold)).minimumScaleFactor(0.6).lineLimit(1).wzLicznik(s.temp)
                }
                .padding(.horizontal, 4)
            }
        }
    }
}

struct WzProstokatny: View {
    let s: WzStan
    let teraz: Date
    @Environment(\.wzOpcje) private var o

    private var drugaLinia: String {
        if o.ostrzezenia, let ostrz = s.ostrzezenie { return "\(ostrz.zdarzenie) \(ostrz.doTekst(s.jezyk, teraz))" }
        return s.opis
    }

    var body: some View {
        Group {
            switch o.uklad {
            case .duzaTemperatura:
                HStack(alignment: .center, spacing: 8) {
                    Text(s.tempTekst).font(.system(size: 34, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                        .widgetAccentable().wzLicznik(s.temp)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 4) {
                            Image(systemName: WzSymbol.nazwa(s.stan, noc: s.noc)).font(.system(size: 13, weight: .semibold))
                            Text(s.nazwa).font(.system(size: 14, weight: .bold)).lineLimit(1)
                        }
                        .widgetAccentable()
                        Text(drugaLinia).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                        Text(s.minMax).font(.system(size: 13)).lineLimit(1)
                    }
                }
            case .szczegoly:
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Image(systemName: WzSymbol.nazwa(s.stan, noc: s.noc)).font(.system(size: 13, weight: .semibold))
                        Text("\(s.nazwa) \(s.tempTekst)").font(.system(size: 15, weight: .bold)).lineLimit(1)
                    }
                    .widgetAccentable()
                    let l = s.szczegoly(3)
                    if o.ostrzezenia, s.ostrzezenie != nil {
                        Text(drugaLinia).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    } else if let p = l.first {
                        Text("\(p.nazwa) \(p.wartosc)").font(.system(size: 13, weight: .medium)).lineLimit(1)
                    }
                    Text(l.dropFirst().map(\.wartosc).joined(separator: " · ")).font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.8)
                }
            case .standardowy:
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Image(systemName: WzSymbol.nazwa(s.stan, noc: s.noc)).font(.system(size: 13, weight: .semibold))
                        Text("\(s.nazwa) \(s.tempTekst)").font(.system(size: 15, weight: .bold)).lineLimit(1)
                    }
                    .widgetAccentable()
                    Text(drugaLinia).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text(s.opadOd ?? s.minMax).font(.system(size: 13)).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// W linii nad zegarem: „☁ −1° Leszno” (system pokazuje tylko jeden wiersz tekstu i symbol).
struct WzWLinii: View {
    let s: WzStan
    var body: some View {
        Label {
            Text("\(s.tempTekst) \(s.nazwa)")
        } icon: {
            Image(systemName: WzSymbol.nazwa(s.stan, noc: s.noc))
        }
    }
}

/// Brak danych (pierwsze dodanie bez internetu).
struct WzBrak: View {
    let jezyk: String
    @Environment(\.colorScheme) private var schemat
    @Environment(\.widgetRenderingMode) private var tryb
    @Environment(\.showsWidgetContainerBackground) private var tloWidoczne
    @Environment(\.wzOpcje) private var o

    var body: some View {
        let b = WzBarwy.dla(o, schemat, stan: "", noc: false, akcent: WzCzyAkcent.barwy(tryb, tloWidoczne: tloWidoczne))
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
            case .systemLarge: WzDuzy(s: s, teraz: teraz)
            case .systemExtraLarge: WzBardzoDuzy(s: s, teraz: teraz)
            case .accessoryCircular: WzOkragly(s: s)
            case .accessoryRectangular: WzProstokatny(s: s, teraz: teraz)
            case .accessoryInline: WzWLinii(s: s)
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

/// Podgląd widżetu w aplikacji (karta na zakładce Pogoda, instrukcja „Jak dodać”, galeria do zrzutów): ta sama treść
/// w ramce widżetu, z tłem z ustawień; „przezroczysty” udaje tryb Przezroczysty iOS (szkło na tapecie).
struct WzPodglad: View {
    let s: WzStan
    let rodzina: WidgetFamily
    var skala: CGFloat = 1
    var opcje = WzOpcje()
    @Environment(\.colorScheme) private var schemat

    static func rozmiar(_ rodzina: WidgetFamily) -> CGSize {
        switch rodzina {
        case .systemMedium: return CGSize(width: 338, height: 158)
        case .systemLarge: return CGSize(width: 338, height: 354)
        case .systemExtraLarge: return CGSize(width: 715, height: 330)
        default: return CGSize(width: 158, height: 158)
        }
    }

    var body: some View {
        let r = Self.rozmiar(rodzina)
        let ksztalt = RoundedRectangle(cornerRadius: 22, style: .continuous)
        WzWidzet(s: s, rodzina: rodzina, teraz: Date(), jezyk: s.jezyk)
            .environment(\.wzOpcje, opcje)
            .padding(16)
            .frame(width: r.width, height: r.height)
            .background {
                if opcje.bezTla {
                    Color.clear
                } else if opcje.przezroczysty {
                    ksztalt.fill(Color.white.opacity(0.14)).overlay(ksztalt.stroke(Color.white.opacity(0.35), lineWidth: 0.8))
                } else {
                    ksztalt.fill(WzBarwy.dla(opcje, schemat, stan: s.stan, noc: s.noc, akcent: false).tlo)
                }
            }
            .scaleEffect(skala)
            .frame(width: r.width * skala, height: r.height * skala)
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
    }
}

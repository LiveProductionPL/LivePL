import SwiftUI

// MARK: - TVML 2.9: ekran Pogoda z zakładkami (Karol 12.12.2026: „za dużo na jedno okno”, „Mapa powinna być po Teraz”,
// „zrób tak, by było ładnie i dobrze”). Projekt: Figma 0ySo08t1v0k4LcHXCXitIe („11 · Pogoda z zakładkami (2.9)”),
// podgląd na żywo: artefakt „TVML 2.9: Pogoda z zakładkami”. Android robi to samo 1:1 (notatka tvml-ios-29.md).

enum ZakladkaPogody: String, CaseIterable, Identifiable {
    case teraz, mapa, godziny, dni, wideo

    var id: String { rawValue }

    var nazwa: String {
        switch self {
        case .teraz: return NapisyPogody.t("app.wx29.now", "Teraz", "Now", "Зараз")
        case .mapa: return NapisyPogody.t("app.wx29.map", "Mapa", "Map", "Мапа")
        case .godziny: return NapisyPogody.t("app.wx29.hours", "Godziny", "Hours", "Години")
        case .dni: return NapisyPogody.t("app.wx.tab14", "14 dni", "14 days", "14 днів")
        case .wideo: return NapisyPogody.t("app.wx29.video", "Wideo", "Video", "Відео")
        }
    }

    /// jedna barwa, bez kafelków z ikonkami (zasada „bez wyglądu AI”)
    var ikona: String {
        switch self {
        case .teraz: return "thermometer.medium"
        case .mapa: return "map"
        case .godziny: return "clock"
        case .dni: return "calendar"
        case .wideo: return "play.rectangle"
        }
    }
}

/// Zakładki przyklejone u góry ekranu Pogoda: ikona i mały podpis, wybrana w kolorze akcentu.
struct PasekZakladekPogody: View {
    @EnvironmentObject private var m: Magazyn
    @Binding var wybrana: ZakladkaPogody

    var body: some View {
        HStack(spacing: 6) {
            ForEach(ZakladkaPogody.allCases) { z in
                let jest = z == wybrana
                Button { wybrana = z } label: {
                    VStack(spacing: 3) {
                        Image(systemName: z.ikona).font(.system(size: 18))
                        Text(z.nazwa).czcionka(12, .semibold).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .foregroundStyle(jest ? m.motyw.napisNaAkcencie : Barwy.tekst)
                    .background(jest ? m.motyw.akcent : Barwy.karta, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(jest ? Color.clear : Barwy.ramka))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(jest ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(.vertical, 8)
        .sensoryFeedback(.selection, trigger: wybrana)
    }
}

// MARK: - noc według prawdziwego wschodu i zachodu, płynnie

enum NocPogody {
    static let kal: Calendar = {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = TimeZone(identifier: "Europe/Warsaw") ?? .current
        return k
    }()

    /// „2026-12-12” w Lesznie
    static func klucz(_ d: Date) -> String {
        let c = kal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func minutaDnia(_ d: Date) -> Double {
        let c = kal.dateComponents([.hour, .minute, .second], from: d)
        return Double((c.hour ?? 0) * 60 + (c.minute ?? 0)) + Double(c.second ?? 0) / 60
    }

    /// wschód i zachód (minuty od północy) danego dnia; bez danych z API zapas według miesiąca
    static func slonce(_ d: Date, _ dni: [String: (wschod: String, zachod: String)]) -> (Int, Int) {
        if let s = dni[klucz(d)], let w = NocWedlugGodziny.minuty(s.wschod), let z = NocWedlugGodziny.minuty(s.zachod) { return (w, z) }
        let mies = max(1, min(12, kal.component(.month, from: d)))
        return NocWedlugGodziny.slonceLeszno[mies - 1]
    }

    private static func gladko(_ x: Double) -> Double { x <= 0 ? 0 : x >= 1 ? 1 : x * x * (3 - 2 * x) }

    /// 0 = dzień, 1 = noc. Zmierzch od 20 min przed zachodem do 50 min po nim, świt od 50 min przed wschodem
    /// do 20 min po nim (Karol: „płynnie, tak jak wschodzi słońce, a nie gwałtownie”).
    static func f(_ d: Date, _ dni: [String: (wschod: String, zachod: String)]) -> Double {
        let (w, z) = slonce(d, dni)
        let m = minutaDnia(d)
        if m < Double(w + z) / 2 { return 1 - gladko((m - Double(w - 50)) / 70) }
        return gladko((m - Double(z - 20)) / 70)
    }

    static func hm(_ minuty: Int) -> String { String(format: "%02d:%02d", minuty / 60, minuty % 60) }

    /// „Dziś”, „Jutro”, „Pn 14.12”
    static func dzienKrotko(_ d: Date) -> String {
        let dni = kal.dateComponents([.day], from: kal.startOfDay(for: .now), to: kal.startOfDay(for: d)).day ?? 0
        if dni == 0 { return NapisyPogody.t("app.wx29.today", "Dziś", "Today", "Сьогодні") }
        if dni == 1 { return NapisyPogody.t("app.wx29.tomorrow", "Jutro", "Tomorrow", "Завтра") }
        let f = DateFormatter()
        f.locale = Jezyk.locale()
        f.timeZone = kal.timeZone
        f.dateFormat = "EEE"
        let w = f.string(from: d).replacingOccurrences(of: ".", with: "")
        let c = kal.dateComponents([.day, .month], from: d)
        return w.prefix(1).uppercased() + w.dropFirst() + String(format: " %d.%02d", c.day ?? 0, c.month ?? 0)
    }

    /// Stan godziny bez nocnej końcówki (noc liczymy sami ze wschodu i zachodu): „partly-night” → „partly-cloudy”,
    /// „clear-night” → „clear”, „cloudy-night” → „cloudy”. Samo odcięcie dawało „partly”, którego nie ma w ikonach (był czysty księżyc).
    static func bezNocy(_ s: String) -> String {
        s == "partly-night" ? "partly-cloudy" : s.replacingOccurrences(of: "-night", with: "")
    }

    /// W nocy nie ma „słonecznie” (opisy z serwera po polsku).
    static func opis(_ o: String, noc: Bool) -> String {
        guard noc, Jezyk.biezacy == "pl" else { return o }
        return o.replacingOccurrences(of: "Przeważnie słonecznie", with: "Przeważnie pogodnie").replacingOccurrences(of: "Słonecznie", with: "Bezchmurnie")
    }

    /// „0,7°”, „0°”, „−1,2°” (bez „−0,0°”)
    static func stopnie(_ v: Double?) -> String {
        guard let v else { return "–" }
        var r = (v * 10).rounded() / 10
        if abs(r) < 0.05 { r = 0 }
        return NapisyPogody.liczba(r, r == r.rounded() ? 0 : 1) + "°"
    }
}

// MARK: - Teraz: najbliższe godziny z ruchomymi ikonami

struct NajblizszeGodziny: View {
    let teraz: Pogoda?
    let godziny: [SzczegolyPogody.GodzinaPogody]
    let dni: [String: (wschod: String, zachod: String)]
    let wszystkie: () -> Void

    private struct Kolumna: Identifiable {
        let id: Int
        let etykieta: String
        let stan: String
        let noc: Bool
        let temp: Double?
        let szansa: Int?
    }

    private var kolumny: [Kolumna] {
        guard !godziny.isEmpty else { return [] }
        let g0 = godziny[0]
        let stan0: String = teraz?.ikona ?? NocPogody.bezNocy(g0.stan)
        var noc0: Bool = NocPogody.f(.now, dni) >= 0.5
        if let p = teraz { noc0 = !p.dzien }
        var temp0: Double? = g0.temp
        if let p = teraz { temp0 = p.temperatura }
        var k: [Kolumna] = [Kolumna(id: 0, etykieta: NapisyPogody.t("app.wx29.now", "Teraz", "Now", "Зараз"),
                                    stan: stan0, noc: noc0, temp: temp0, szansa: g0.szansaOpadu)]
        for i in 1..<min(6, godziny.count) {
            let g = godziny[i]
            let d = g.czas ?? .now
            k.append(Kolumna(id: i, etykieta: String(NocPogody.kal.component(.hour, from: d)),
                             stan: NocPogody.bezNocy(g.stan), noc: NocPogody.f(d, dni) >= 0.5,
                             temp: g.temp, szansa: g.szansaOpadu))
        }
        return k
    }

    var body: some View {
        if !kolumny.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(NapisyPogody.t("app.wx29.nextHours", "Najbliższe godziny", "Next hours", "Найближчі години"))
                        .font(Czcionka.naglowek(18)).foregroundStyle(Barwy.tekst).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Button(action: wszystkie) {
                        Text(NapisyPogody.t("app.wx29.hours", "Godziny", "Hours", "Години") + " ›").czcionka(15, .semibold).foregroundStyle(Barwy.link)
                    }
                    .buttonStyle(.plain)
                }
                HStack(alignment: .top, spacing: 0) {
                    ForEach(kolumny) { k in
                        VStack(spacing: 4) {
                            Text(k.etykieta).czcionka(13, .semibold).foregroundStyle(Barwy.slaby)
                            // ikony się ruszają (Karol: „w Teraz … też muszą być animowane ikony”)
                            IkonaRysowana(stan: k.stan, noc: k.noc, ruch: true).frame(width: 40, height: 40).accessibilityHidden(true)
                            Text(NocPogody.stopnie(k.temp)).czcionka(16, .bold).foregroundStyle(Barwy.tekst).lineLimit(1).minimumScaleFactor(0.7)
                            Text(k.szansa.map { "\($0)%" } ?? " ").czcionka(13, .semibold).foregroundStyle(KoloryMapy.niebieski)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(14)
            .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
        }
    }
}

// MARK: - Godziny: 48 godzin w dół, podzielone na dni

struct ListaGodzin: View {
    let godziny: [SzczegolyPogody.GodzinaPogody]
    let dni: [String: (wschod: String, zachod: String)]

    private struct Dzien: Identifiable { let id: String; let naglowek: String; var godziny: [SzczegolyPogody.GodzinaPogody] }

    private var grupy: [Dzien] {
        var wynik: [Dzien] = []
        for g in godziny {
            let d = g.czas ?? .now
            let k = NocPogody.klucz(d)
            if wynik.last?.id == k {
                wynik[wynik.count - 1].godziny.append(g)
            } else {
                let kiedy = NocPogody.dzienKrotko(d)
                let pelna = NapisyPogody.dzien(d, "EEEE d MMMM")
                let n = kiedy.first?.isNumber == false && kiedy.count <= 9 && !kiedy.contains(".") ? kiedy + ", " + pelna : pelna
                wynik.append(Dzien(id: k, naglowek: n, godziny: [g]))
            }
        }
        return wynik
    }

    var body: some View {
        if godziny.isEmpty {
            Text(NapisyPogody.brakDanych).czcionka(14).foregroundStyle(Barwy.slaby)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(grupy) { d in
                    Text(d.naglowek.uppercased(with: Jezyk.locale())).czcionka(12, .bold).foregroundStyle(Barwy.slaby)
                        .padding(.top, 14).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
                    ForEach(d.godziny) { g in
                        wiersz(g, pierwsza: g.id == godziny.first?.id)
                            .overlay(alignment: .bottom) { if g.id != d.godziny.last?.id { Barwy.ramka.frame(height: 1) } }
                    }
                }
            }
            .padding(.horizontal, 14).padding(.bottom, 6)
            .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
            Text(NapisyPogody.t("app.wx29.hoursNote", "Wiatr / porywy w km/h. Lista ma 48 godzin, przewija się w dół.",
                                "Wind / gusts in km/h. The list covers 48 hours, scroll down.",
                                "Вітер / пориви в км/год. Список охоплює 48 годин, гортайте вниз."))
                .czcionka(12).foregroundStyle(Barwy.slaby)
        }
    }

    private func wiersz(_ g: SzczegolyPogody.GodzinaPogody, pierwsza: Bool) -> some View {
        let d = g.czas ?? .now
        let noc = NocPogody.f(d, dni) >= 0.5
        let czas = pierwsza ? NapisyPogody.t("app.wx29.now", "Teraz", "Now", "Зараз") : NapisyPogody.godzina(g.czas)
        return HStack(spacing: 8) {
            Text(czas).czcionka(15, .semibold).foregroundStyle(Barwy.tekst).frame(width: 54, alignment: .leading)
            IkonaRysowana(stan: NocPogody.bezNocy(g.stan), noc: noc).frame(width: 30, height: 30).accessibilityHidden(true)
            Spacer(minLength: 4)
            Text(NocPogody.stopnie(g.temp)).czcionka(17, .bold).foregroundStyle(Barwy.tekst).frame(minWidth: 52, alignment: .trailing)
            VStack(alignment: .trailing, spacing: 0) {
                Text(g.szansaOpadu.map { "\($0)%" } ?? " ").czcionka(14, .semibold).foregroundStyle(KoloryMapy.niebieski)
                if let mm = g.opadMm, mm > 0 { Text(NapisyPogody.liczba(mm, 1) + " mm").czcionka(11).foregroundStyle(Barwy.slaby) }
            }
            .frame(width: 50, alignment: .trailing)
            Text(NapisyPogody.liczba(g.wiatr, 0) + " / " + NapisyPogody.liczba(g.porywy, 0) + " km/h")
                .czcionka(13).foregroundStyle(Barwy.slaby).lineLimit(1).minimumScaleFactor(0.8).frame(width: 92, alignment: .trailing)
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ListaGodzin.opisDostepny(g, czas: czas, noc: noc))
    }

    static func opisDostepny(_ g: SzczegolyPogody.GodzinaPogody, czas: String, noc: Bool) -> String {
        var s = czas + ", " + NocPogody.opis(g.opis, noc: noc)
        s += ", " + NocPogody.stopnie(g.temp)
        if let n = g.szansaOpadu {
            s += ", " + NapisyPogody.t("app.wx29.chance", "szansa opadu {n}%", "chance of precipitation {n}%", "ймовірність опадів {n}%", ["n": String(n)])
        }
        s += ", " + NapisyPogody.t("app.wx.windGusts", "Wiatr / porywy", "Wind / gusts", "Вітер / пориви")
        s += " " + NapisyPogody.liczba(g.wiatr, 0) + " / " + NapisyPogody.liczba(g.porywy, 0) + " km/h"
        return s
    }
}

// MARK: - 14 dni: stuknięcie w dzień pokazuje jego godziny

struct ListaDni14: View {
    let dni: [Pogoda.Dzien]
    let godziny: [SzczegolyPogody.GodzinaPogody]
    let slonce: [String: (wschod: String, zachod: String)]
    @State private var otwarty: Int?

    private func godzinyDnia(_ i: Int) -> [SzczegolyPogody.GodzinaPogody] {
        guard let d = NocPogody.kal.date(byAdding: .day, value: i, to: NocPogody.kal.startOfDay(for: .now)) else { return [] }
        let k = NocPogody.klucz(d)
        return godziny.filter { $0.czas.map(NocPogody.klucz) == k }
    }

    var body: some View {
        if dni.isEmpty {
            Text(NapisyPogody.brakDanych).czcionka(14).foregroundStyle(Barwy.slaby)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(dni.enumerated()), id: \.offset) { i, d in
                    pozycja(i, d)
                }
            }
            .padding(.horizontal, 14)
            .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
            Text(NapisyPogody.t("app.wx29.daysNote", "Stuknięcie w dzień pokazuje jego godziny (najbliższe 48 godzin).",
                                "Tap a day to see its hours (next 48 hours).", "Торкніться дня, щоб побачити його години (найближчі 48 годин)."))
                .czcionka(12).foregroundStyle(Barwy.slaby)
        }
    }

    @ViewBuilder private func pozycja(_ i: Int, _ d: Pogoda.Dzien) -> some View {
        let h: [SzczegolyPogody.GodzinaPogody] = godzinyDnia(i)
        let jest: Bool = otwarty == i
        let podpowiedz: String = h.isEmpty ? "" : NapisyPogody.t("app.wx29.dayHint", "Pokazuje godziny tego dnia", "Shows this day's hours", "Показує години цього дня")
        Button {
            guard !h.isEmpty else { return }
            withAnimation(.easeInOut(duration: 0.25)) { otwarty = jest ? nil : i }
        } label: { wiersz(d, mozna: !h.isEmpty, otwarty: jest) }
        .buttonStyle(.plain)
        .accessibilityHint(podpowiedz)
        if jest { godzinyPoziomo(h) }
        if i < dni.count - 1 { Barwy.ramka.frame(height: 1) }
    }

    private func wiersz(_ d: Pogoda.Dzien, mozna: Bool, otwarty: Bool) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(d.nazwa).czcionka(15, .bold).foregroundStyle(Barwy.tekst).lineLimit(1)
                Text(d.opis).czcionka(12).foregroundStyle(Barwy.slaby).lineLimit(1).minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            IkonaRysowana(stan: d.ikona, noc: false).frame(width: 30, height: 30).accessibilityHidden(true)
            Text(d.opad > 0 ? "\(d.opad)%" : " ").czcionka(13, .semibold).foregroundStyle(KoloryMapy.niebieski).frame(width: 42, alignment: .trailing)
            Text(NocPogody.stopnie(d.min)).czcionka(14).foregroundStyle(Barwy.slaby).frame(width: 48, alignment: .trailing)
            Text(NocPogody.stopnie(d.max)).czcionka(16, .heavy).foregroundStyle(Barwy.tekst).frame(width: 48, alignment: .trailing)
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Barwy.slaby)
                .rotationEffect(.degrees(otwarty ? 180 : 0)).opacity(mozna ? 1 : 0).accessibilityHidden(true)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func godzinyPoziomo(_ h: [SzczegolyPogody.GodzinaPogody]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(h) { g in
                    let noc = NocPogody.f(g.czas ?? .now, slonce) >= 0.5
                    VStack(spacing: 3) {
                        Text(NapisyPogody.godzina(g.czas)).czcionka(12, .semibold).foregroundStyle(Barwy.slaby)
                        IkonaRysowana(stan: NocPogody.bezNocy(g.stan), noc: noc).frame(width: 28, height: 28)
                        Text(NocPogody.stopnie(g.temp)).czcionka(13, .bold).foregroundStyle(Barwy.tekst)
                        Text(g.szansaOpadu.map { "\($0)%" } ?? " ").czcionka(11, .semibold).foregroundStyle(KoloryMapy.niebieski)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.vertical, 8)
        }
        .transition(.opacity)
    }
}

// MARK: - Źródła danych i licencje (wiersz na dole każdej zakładki i arkusz)

struct WierszZrodel: View {
    @State private var arkusz = false

    var body: some View {
        Button { arkusz = true } label: {
            HStack {
                Text(NapisyPogody.t("app.wx29.sourcesRow", "Źródła danych i licencje", "Data sources and licences", "Джерела даних і ліцензії"))
                    .czcionka(15, .semibold).foregroundStyle(Barwy.link)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Barwy.slaby)
            }
            .padding(14)
            .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $arkusz) { ArkuszZrodel().presentationDetents([.medium, .large]) }
    }
}

struct ArkuszZrodel: View {
    @Environment(\.dismiss) private var zamknij
    static let strona = URL(string: "https://pogoda.tvml.pl/zrodla-danych")!

    private var wiersze: [(String, String)] {
        [(NapisyPogody.t("app.wx29.srcMeasure", "Pomiary", "Measurements", "Вимірювання"),
          NapisyPogody.t("app.wx29.srcMeasureV", "stacje TVML w Lesznie i powiecie", "TVML stations in Leszno and the county", "станції TVML у Лешні та повіті")),
         (NapisyPogody.t("app.wx29.srcWarn", "Ostrzeżenia", "Warnings", "Попередження"),
          NapisyPogody.t("app.wx29.srcWarnV", "IMGW-PIB, stacja synoptyczna Leszno", "IMGW-PIB, Leszno synoptic station", "IMGW-PIB, синоптична станція Лешно")),
         (NapisyPogody.t("app.wx29.srcFc", "Prognozy", "Forecasts", "Прогнози"),
          NapisyPogody.t("app.wx29.srcFcV", "Meteo TVML (modele DWD, ECMWF, NOAA) i Kasia, meteorolog TVML",
                         "Meteo TVML (DWD, ECMWF, NOAA models) and Kasia, TVML meteorologist", "Meteo TVML (моделі DWD, ECMWF, NOAA) і Кася, метеоролог TVML")),
         (NapisyPogody.t("app.wx29.srcMap", "Mapa gmin", "Municipality map", "Мапа гмін"), "© OpenStreetMap (ODbL), PRG GUGiK")]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 0) {
                        ForEach(Array(wiersze.enumerated()), id: \.offset) { i, w in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(w.0).czcionka(12).foregroundStyle(Barwy.slaby)
                                Text(w.1).czcionka(15, .semibold).foregroundStyle(Barwy.tekst).fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 10)
                            .overlay(alignment: .bottom) { if i < wiersze.count - 1 { Barwy.ramka.frame(height: 1) } }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.horizontal, 14)
                    .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
                    Link(destination: ArkuszZrodel.strona) {
                        Text(NapisyPogody.t("app.wx29.licences", "Licencje i pełne podpisy źródeł", "Licences and full source credits", "Ліцензії та повні підписи джерел"))
                            .czcionka(15, .semibold).frame(maxWidth: .infinity, minHeight: 46)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Barwy.ramka))
                    }
                    .foregroundStyle(Barwy.link)
                }
                .padding(16)
            }
            .background(Barwy.tlo)
            .navigationTitle(NapisyPogody.t("app.wx.tabSources", "Źródła danych", "Data sources", "Джерела даних"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(NapisyPogody.t("app.wx29.done", "Gotowe", "Done", "Готово")) { zamknij() }
                }
            }
        }
    }
}

/// Krótki link „Źródło: IMGW-PIB” do pełnego podpisu z regulaminu IMGW (pogoda.tvml.pl/zrodla-danych#imgw).
struct LinkIMGW: View {
    static let adres = URL(string: "https://pogoda.tvml.pl/zrodla-danych#imgw")!
    var body: some View {
        Link(destination: LinkIMGW.adres) {
            Text(NapisyPogody.t("app.wx.source", "Źródło: {s}", "Source: {s}", "Джерело: {s}", ["s": "IMGW-PIB"])).underline().czcionka(12, .semibold)
        }
        .foregroundStyle(Barwy.link)
    }
}

// MARK: - Mapa: kolory jak na pogoda.tvml.pl

enum KoloryMapy {
    static let niebieski = Color.tryb(0x2f6fd6, 0x7fb2ff)

    static func rgb(_ h: UInt32) -> (Double, Double, Double) {
        (Double((h >> 16) & 0xff) / 255, Double((h >> 8) & 0xff) / 255, Double(h & 0xff) / 255)
    }

    static func kolor(_ h: UInt32) -> Color {
        let c = rgb(h)
        return Color(red: c.0, green: c.1, blue: c.2)
    }

    static func mieszaj(_ a: UInt32, _ b: UInt32, _ f: Double) -> Color {
        let x = rgb(a), y = rgb(b), t = min(max(f, 0), 1)
        return Color(red: x.0 + (y.0 - x.0) * t, green: x.1 + (y.1 - x.1) * t, blue: x.2 + (y.2 - x.2) * t)
    }

    /// dzień → ciepły zmierzch → noc
    static func trzy(_ dzien: UInt32, _ zmrok: UInt32, _ noc: UInt32, _ f: Double) -> Color {
        f < 0.5 ? mieszaj(dzien, zmrok, f * 2) : mieszaj(zmrok, noc, (f - 0.5) * 2)
    }

    static let szary: UInt32 = 0xc7ccd4
    static let temp: [(Double, UInt32)] = [(-45, 0x180c40), (-30, 0x3a186e), (-20, 0x2634a0), (-12, 0x2f5fc4), (-6, 0x5684de), (-2, 0x96b9f0),
                                           (0, 0xd6e6fb), (5, 0xeef0d6), (12, 0xf6d58a), (20, 0xf09650), (30, 0xc8452f), (40, 0x801830), (45, 0x540c24)]

    static func kTemp(_ v: Double?) -> Color {
        guard let v else { return kolor(szary) }
        var i = 0
        while i < temp.count - 2 && v > temp[i + 1].0 { i += 1 }
        let a = temp[i], b = temp[i + 1]
        return mieszaj(a.1, b.1, (v - a.0) / (b.0 - a.0))
    }

    static let wiatrP: [Double] = [10, 20, 30, 40, 55, 70]
    static let wiatrK: [UInt32] = [0xe3f1e8, 0xbfe3cb, 0x8fcfa6, 0xf6d58a, 0xf3a65a, 0xe8703d, 0xc8452f]
    /// opad w danej godzinie (mm)
    static let opadP: [Double] = [0.1, 0.3, 0.7, 1.5, 3]
    static let opadK: [UInt32] = [0xeef2f7, 0xcfe1f6, 0x9fc3ee, 0x6b9fe3, 0x3d75cf, 0x244f9e]
    static let stopnie: [UInt32] = [0xe6ebf2, 0xffd84d, 0xff9a2e, 0xe5322d]

    static func progi(_ v: Double?, _ p: [Double], _ k: [UInt32]) -> Color {
        guard let v else { return kolor(szary) }
        return kolor(k[min(p.filter { v >= $0 }.count, k.count - 1)])
    }
}

// MARK: - Mapa: oś czasu (Teraz + godziny z serwera)

struct OsCzasuMapy {
    /// liczba pozycji: 1 = tylko „Teraz” (serwer jeszcze bez map.areas[].hourly48)
    let n: Int
    let czasy: [Date]
    let slonce: [String: (wschod: String, zachod: String)]
    /// noc 0…1 dla każdej godziny (pasek pod mapą)
    let noce: [Double]
    /// „Teraz · pomiar 11:00”, „Dziś · 16:00”, „Jutro · 2:00”
    let etykiety: [String]
    /// podpisy pod paskiem: indeks i nazwa dnia
    let dni: [(Int, String)]
    let polnoce: Set<Int>

    init(_ mapa: SzczegolyPogody.Mapa, leszno: SzczegolyPogody.Obszar?) {
        let zDanymi = mapa.obszary.filter { !$0.brakDanych }
        let ile = zDanymi.map(\.godziny.count).min() ?? 0
        let g = leszno?.godziny ?? []
        n = ile >= 2 && g.count >= ile ? ile : 1
        var c: [Date] = [leszno?.pomiar ?? .now]
        if n > 1 {
            for k in 1..<n { c.append(g[k].czas ?? c[k - 1].addingTimeInterval(3600)) }
        }
        czasy = c
        let s = leszno?.slonce ?? [:]
        slonce = s
        noce = c.map { NocPogody.f($0, s) }
        var e: [String] = []
        for (k, d) in c.enumerated() {
            if k == 0 {
                e.append(NapisyPogody.t("app.wx29.nowMeasured", "Teraz · pomiar {t}", "Now · measured {t}", "Зараз · вимір {t}", ["t": NapisyPogody.godzina(d)]))
            } else {
                e.append(NocPogody.dzienKrotko(d) + " · " + NapisyPogody.godzina(d))
            }
        }
        etykiety = e
        var p: Set<Int> = []
        var d: [(Int, String)] = [(0, NapisyPogody.t("app.wx29.now", "Teraz", "Now", "Зараз"))]
        for k in 1..<max(n, 1) where NocPogody.kal.component(.hour, from: c[k]) == 0 {
            p.insert(k)
            if k - (d.last?.0 ?? 0) >= 6 { d.append((k, NocPogody.dzienKrotko(c[k]))) } else { d[d.count - 1] = (k, NocPogody.dzienKrotko(c[k])) }
        }
        polnoce = p
        dni = d
    }

    func czas(_ x: Double) -> Date {
        let a = max(0, min(n - 1, Int(x.rounded(.down)))), b = min(a + 1, n - 1)
        let fr = max(0, x - Double(a))
        return czasy[a].addingTimeInterval(czasy[b].timeIntervalSince(czasy[a]) * fr)
    }

    func noc(_ x: Double) -> Double { NocPogody.f(czas(x), slonce) }

    /// „Dzień · zachód 15:42”, „Zmierzch · zachód 15:42”, „Noc · wschód 07:52”, „Świt · wschód 07:52”
    func pora(_ x: Double) -> String {
        let d = czas(x)
        let f = NocPogody.f(d, slonce)
        let (w, z) = NocPogody.slonce(d, slonce)
        let m = NocPogody.minutaDnia(d)
        let wschod = NapisyPogody.t("app.wx29.sunrise", "wschód", "sunrise", "схід")
        let zachod = NapisyPogody.t("app.wx29.sunset", "zachód", "sunset", "захід")
        if f <= 0.02 { return NapisyPogody.t("app.wx29.day", "Dzień", "Day", "День") + " · " + zachod + " " + NocPogody.hm(z) }
        if f >= 0.98 {
            var nastepny = w
            if m > Double(z), let jutro = NocPogody.kal.date(byAdding: .day, value: 1, to: d) { nastepny = NocPogody.slonce(jutro, slonce).0 }
            return NapisyPogody.t("app.wx29.night", "Noc", "Night", "Ніч") + " · " + wschod + " " + NocPogody.hm(nastepny)
        }
        if m < Double(w + z) / 2 { return NapisyPogody.t("app.wx29.dawn", "Świt", "Dawn", "Світанок") + " · " + wschod + " " + NocPogody.hm(w) }
        return NapisyPogody.t("app.wx29.dusk", "Zmierzch", "Dusk", "Сутінки") + " · " + zachod + " " + NocPogody.hm(z)
    }
}

// MARK: - Mapa: żywa mapa gmin z dymkami, godzina po godzinie

/// Każda gmina ma dymek (nazwa, ruchoma ikona, liczba) z kreską do punktu na mapie: 4 dymki nad mapą i 4 pod nią.
/// „Odtwórz” przechodzi przez 48 godzin (Wolno 3 s, Średnio 2 s, Szybko 1 s na godzinę), liczby i kolory płynnie,
/// o zmierzchu mapa ciemnieje powoli (noc według prawdziwego wschodu i zachodu). Godziny dla gmin z serwera TVML
/// (map.areas[].hourly48); bez nich mapa pokazuje „Teraz”, bez odtwarzania.
struct MapaZywa: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.accessibilityReduceMotion) private var bezRuchu
    @Environment(\.colorScheme) private var schemat
    let mapa: SzczegolyPogody.Mapa
    let wygenerowano: Date?
    var szeroki = false
    private let os: OsCzasuMapy

    init(mapa: SzczegolyPogody.Mapa, wygenerowano: Date?, szeroki: Bool = false) {
        self.mapa = mapa
        self.wygenerowano = wygenerowano
        self.szeroki = szeroki
        os = OsCzasuMapy(mapa, leszno: mapa.obszary.first { $0.terc == mapa.domyslny } ?? mapa.obszary.first)
    }

    @State private var warstwa = "temp"
    @State private var wybrany: String?
    /// zrzuty w CI: -mapa-pozycja 5 (godzina na pasku)
    @State private var p: Double = UserDefaults.standard.double(forKey: "mapa-pozycja")
    @State private var gra = false
    @State private var startGry = Date.now
    @State private var startP: Double = 0
    @State private var koniecGry: Task<Void, Never>?
    @State private var szer: CGFloat = 0
    @AppStorage("tvml-tempo-mapy-godz") private var tempo = "srednio"

    private static let wysDymka: CGFloat = 94
    private static let odstep: CGFloat = 18

    private struct Warstwa { let id: String; let godzinowa: Bool; let nazwa: String }

    private var warstwy: [Warstwa] {
        [Warstwa(id: "temp", godzinowa: true, nazwa: NapisyPogody.t("app.wx29.lTemp", "Temperatura", "Temperature", "Температура")),
         Warstwa(id: "feels", godzinowa: true, nazwa: NapisyPogody.t("app.wx29.lFeels", "Odczuwalna", "Feels like", "Відчувається")),
         Warstwa(id: "wind", godzinowa: true, nazwa: NapisyPogody.t("app.wx29.lWind", "Wiatr", "Wind", "Вітер")),
         Warstwa(id: "precip", godzinowa: true, nazwa: NapisyPogody.t("app.wx29.lPrecip", "Opad", "Precipitation", "Опади")),
         Warstwa(id: "tomorrow", godzinowa: false, nazwa: NapisyPogody.t("app.wx29.tomorrow", "Jutro", "Tomorrow", "Завтра")),
         Warstwa(id: "warnings", godzinowa: false, nazwa: NapisyPogody.t("app.wx29.lWarn", "Ostrzeżenia", "Warnings", "Попередження"))]
    }

    private var godzinowa: Bool { os.n > 1 && warstwy.first { $0.id == warstwa }?.godzinowa == true }

    private func sekundy(_ t: String) -> Double { t == "wolno" ? 3 : t == "szybko" ? 1 : 2 }

    private var tempa: [(String, String)] {
        [("wolno", NapisyPogody.t("app.wx29.slow", "Wolno", "Slow", "Повільно")),
         ("srednio", NapisyPogody.t("app.wx29.medium", "Średnio", "Medium", "Середньо")),
         ("szybko", NapisyPogody.t("app.wx29.fast", "Szybko", "Fast", "Швидко"))]
    }

    private func pozycja(_ d: Date) -> Double {
        guard godzinowa else { return 0 }
        guard gra else { return min(max(p, 0), Double(os.n - 1)) }
        let x = min(Double(os.n - 1), startP + d.timeIntervalSince(startGry) / sekundy(tempo))
        return bezRuchu ? x.rounded(.down) : x
    }

    private var obszarWybrany: SzczegolyPogody.Obszar? {
        let t = wybrany ?? mapa.domyslny
        return mapa.obszary.first { $0.terc == t } ?? mapa.obszary.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Naglowek(tytul: NapisyPogody.t("app.wx.mapTitle", "Pogoda w Lesznie i gminach powiatu", "Weather in Leszno and the county", "Погода в Лешні та гмінах повіту"))
                if let w = wygenerowano {
                    Text(NapisyPogody.t("app.wx.updated", "Aktualizacja: {t}", "Updated: {t}", "Оновлено: {t}", ["t": NapisyPogody.godzina(w)]))
                        .czcionka(12).foregroundStyle(Barwy.slaby)
                }
            }
            chipy
            if let geo = m.geometriaGmin {
                TimelineView(.animation(minimumInterval: nil, paused: !gra)) { tl in
                    zawartosc(pozycja(tl.date), geo)
                }
            } else {
                // bez obrysów gmin: dotychczasowa mapa (lista obszarów)
                MapaGmin(mapa: mapa, wygenerowano: wygenerowano, szeroki: szeroki)
            }
        }
        .mierzSzerokosc($szer)
        .sensoryFeedback(.selection, trigger: wybrany)
        .onChange(of: tempo) { stare, _ in
            guard gra else { return }
            // dalej z tego samego miejsca, w nowym tempie
            let x = min(Double(os.n - 1), startP + Date.now.timeIntervalSince(startGry) / sekundy(stare))
            startP = x
            startGry = .now
            zaplanujKoniec()
        }
        .onChange(of: warstwa) {
            if !godzinowa { stoj(); p = 0 }
        }
        .onDisappear { stoj() }
    }

    private func zawartosc(_ x: Double, _ geo: GeometriaGmin) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            karta(x, geo)
            if godzinowa { sterowanie }
            kiedy(x)
            if godzinowa { pasek(x) }
            legenda
            if let o = obszarWybrany { info(o, Int(x.rounded())) }
        }
    }

    // MARK: sterowanie

    private func graj() {
        if p >= Double(os.n - 1) - 0.01 { p = 0 }
        startP = p.rounded()
        p = startP
        startGry = .now
        gra = true
        zaplanujKoniec()
    }

    private func zaplanujKoniec() {
        koniecGry?.cancel()
        let reszta = max(0, (Double(os.n - 1) - startP) * sekundy(tempo))
        koniecGry = Task { @MainActor in
            try? await Task.sleep(for: .seconds(reszta))
            guard !Task.isCancelled else { return }
            gra = false
            p = Double(os.n - 1)
        }
    }

    private func stoj() {
        guard gra else { return }
        p = pozycja(.now).rounded()
        gra = false
        koniecGry?.cancel()
        koniecGry = nil
    }

    private var chipy: some View {
        KaruzelaPozioma {
            HStack(spacing: 8) {
                ForEach(warstwy, id: \.id) { w in
                    Button { warstwa = w.id } label: {
                        Text(w.nazwa).czcionka(14, .semibold)
                            .padding(.horizontal, 14).frame(minHeight: 38)
                            .foregroundStyle(warstwa == w.id ? Barwy.karta : Barwy.tekst)
                            .background(warstwa == w.id ? Barwy.tekst : Barwy.karta, in: Capsule())
                            .overlay(Capsule().stroke(warstwa == w.id ? Color.clear : Barwy.ramka))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(warstwa == w.id ? [.isSelected, .isButton] : .isButton)
                }
            }
        }
    }

    private var sterowanie: some View {
        HStack(spacing: 10) {
            Button { gra ? stoj() : graj() } label: {
                Image(systemName: gra ? "pause.fill" : "play.fill").font(.system(size: 18, weight: .bold))
                    .foregroundStyle(m.motyw.napisNaAkcencie)
                    .frame(width: 48, height: 48)
                    .background(m.motyw.akcent, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(gra ? NapisyPogody.t("app.wx29.pause", "Zatrzymaj", "Pause", "Пауза")
                                    : NapisyPogody.t("app.wx29.play", "Odtwórz godziny", "Play the hours", "Відтворити години"))
            HStack(spacing: 0) {
                ForEach(tempa, id: \.0) { t in
                    Button { tempo = t.0 } label: {
                        Text(t.1).czcionka(15, .semibold).lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .foregroundStyle(tempo == t.0 ? Barwy.karta : Barwy.tekst)
                            .background(tempo == t.0 ? Barwy.tekst : Color.clear, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tempo == t.0 ? [.isSelected, .isButton] : .isButton)
                }
            }
            .padding(3)
            .background(Barwy.karta, in: Capsule())
            .overlay(Capsule().stroke(Barwy.ramka))
        }
    }

    private func kiedy(_ x: Double) -> some View {
        let k = max(0, min(os.n - 1, Int(x.rounded())))
        let f = os.noc(x)
        return HStack(alignment: .center, spacing: 8) {
            Text(godzinowa || warstwa != "tomorrow" ? os.etykiety[k] : NapisyPogody.t("app.wx29.tomorrow", "Jutro", "Tomorrow", "Завтра"))
                .font(Czcionka.naglowek(18)).foregroundStyle(Barwy.tekst).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            HStack(spacing: 5) {
                Image(systemName: f < 0.5 ? "sun.max.fill" : "moon.fill").font(.system(size: 13))
                Text(os.pora(x)).czcionka(13, .semibold).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(f >= 0.5 ? Color.white : Color(hex: "#3a2600"))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(KoloryMapy.trzy(0xfff1c4, 0xe7b08f, 0x1f2a4b, f), in: Capsule())
            .animation(.easeInOut(duration: 0.4), value: f >= 0.5)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: karta z mapą i dymkami

    private func rzedy(_ geo: GeometriaGmin) -> ([SzczegolyPogody.Obszar], [SzczegolyPogody.Obszar]) {
        let lista = mapa.obszary.filter { geo.ksztalty[$0.terc] != nil }
        func srodek(_ o: SzczegolyPogody.Obszar) -> CGPoint {
            geo.srodki[o.terc] ?? geo.ksztalty[o.terc].map { CGPoint(x: $0.boundingRect.midX, y: $0.boundingRect.midY) } ?? .zero
        }
        let wg = lista.sorted { srodek($0).y < srodek($1).y }
        let pol = (wg.count + 1) / 2
        return (wg.prefix(pol).sorted { srodek($0).x < srodek($1).x }, wg.dropFirst(pol).sorted { srodek($0).x < srodek($1).x })
    }

    private func przeksztalcenie(_ geo: GeometriaGmin, _ size: CGSize, _ wysMapy: CGFloat) -> CGAffineTransform {
        let s = min(size.width / geo.szerokosc, wysMapy / geo.wysokosc)
        let tx = (size.width - geo.szerokosc * s) / 2
        let ty = MapaZywa.wysDymka + MapaZywa.odstep + (wysMapy - geo.wysokosc * s) / 2
        return CGAffineTransform(translationX: tx, y: ty).scaledBy(x: s, y: s)
    }

    private func karta(_ x: Double, _ geo: GeometriaGmin) -> some View {
        let f = os.noc(x)
        let k = max(0, min(os.n - 1, Int(x.rounded())))
        let (gora, dol) = rzedy(geo)
        let w = max(szer - 10, 120)
        let wysMapy = w * geo.wysokosc / geo.szerokosc
        let ciemny = schemat == .dark
        let akcentM = m.motyw.akcent
        let wysKarty: CGFloat = 2 * MapaZywa.wysDymka + 2 * MapaZywa.odstep + wysMapy
        let tloKarty: Color = KoloryMapy.trzy(ciemny ? 0x1b2640 : 0xffffff, 0x6e6487, 0x141d36, f)
        let ramkaKarty: Color = KoloryMapy.trzy(ciemny ? 0x2b3a5c : 0xdde3ed, 0x5d5577, 0x2b3760, f)
        return ZStack(alignment: .top) {
            Canvas { ctx, size in
                rysuj(&ctx, size, geo, gora, dol, x, f, wysMapy, akcentM)
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { e in
                if let tr = trafiony(e.location, geo, w, wysMapy) { wybrany = tr }
            })
            .accessibilityHidden(true)
            VStack(spacing: 0) {
                rzad(gora, x, k, f).frame(height: MapaZywa.wysDymka)
                Spacer(minLength: 0)
                rzad(dol, x, k, f).frame(height: MapaZywa.wysDymka)
            }
        }
        .frame(height: wysKarty)
        .padding(5)
        .background(tloKarty, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(ramkaKarty))
    }

    /// najmniejsza gmina zawierająca punkt (gminy wokół miasta zawierają je w obrysie)
    private func trafiony(_ punkt: CGPoint, _ geo: GeometriaGmin, _ w: CGFloat, _ wysMapy: CGFloat) -> String? {
        let t = przeksztalcenie(geo, CGSize(width: w, height: 0), wysMapy)
        var najlepszy: String?
        var pole = CGFloat.greatestFiniteMagnitude
        for o in mapa.obszary {
            guard let p = geo.ksztalty[o.terc]?.applying(t), p.contains(punkt) else { continue }
            let r = p.boundingRect
            if r.width * r.height < pole { pole = r.width * r.height; najlepszy = o.terc }
        }
        return najlepszy
    }

    private func rzad(_ lista: [SzczegolyPogody.Obszar], _ x: Double, _ k: Int, _ f: Double) -> some View {
        HStack(spacing: 3) {
            ForEach(lista) { o in
                dymek(o, x, k, f)
            }
        }
    }

    /// Stacja w Lesznie podaje pomiar bez stanu nieba: ikona z pogody „teraz” (ta sama co na scenie), inaczej z pierwszej godziny.
    private func stanZapas(_ o: SzczegolyPogody.Obszar) -> String {
        if o.terc == mapa.domyslny, let p = m.pogoda, !p.ikona.isEmpty { return p.ikona }
        if let g = o.godziny.first, !g.stan.isEmpty { return NocPogody.bezNocy(g.stan) }
        return "cloudy"
    }

    private func dymek(_ o: SzczegolyPogody.Obszar, _ x: Double, _ k: Int, _ f: Double) -> some View {
        let t: (String, String) = tekst(o, x)
        let kk: Int = godzinowa ? k : 0
        let v: WartosciGodziny = MapaZywa.wartosci(o, kk)
        let stan: String = v.stan.isEmpty ? stanZapas(o) : v.stan
        let noc: Bool = os.noce[kk] >= 0.5
        let jest: Bool = o.terc == obszarWybrany?.terc
        let ciemny: Bool = schemat == .dark
        var opis: String = o.nazwa + ", " + t.0
        opis += t.1 + ", " + NocPogody.opis(v.opis, noc: noc)
        let cechy: AccessibilityTraits = jest ? [.isSelected, .isButton] : .isButton
        let widok = DymekGminy(nazwa: o.nazwa, wartosc: t.0, jednostka: t.1, stan: stan, noc: noc,
                               wybrany: jest, f: f, ciemnyTryb: ciemny, akcent: m.motyw.akcent)
        return Button { wybrany = o.terc } label: { widok }
            .buttonStyle(.plain)
            .accessibilityLabel(opis)
            .accessibilityAddTraits(cechy)
    }

    private static let gwiazdy: [(CGFloat, CGFloat, CGFloat, Double)] = [
        (0.05, 0.30, 2, 0.9), (0.16, 0.26, 1.5, 0.7), (0.30, 0.31, 2, 0.8), (0.46, 0.27, 1.5, 0.6), (0.61, 0.30, 2, 0.9),
        (0.76, 0.26, 1.5, 0.7), (0.93, 0.31, 2, 0.8), (0.04, 0.55, 1.5, 0.6), (0.95, 0.52, 2, 0.8), (0.09, 0.71, 1.5, 0.7),
        (0.33, 0.73, 2, 0.8), (0.58, 0.72, 1.5, 0.7), (0.81, 0.73, 2, 0.9)]

    private func rysuj(_ ctx: inout GraphicsContext, _ size: CGSize, _ geo: GeometriaGmin, _ gora: [SzczegolyPogody.Obszar],
                       _ dol: [SzczegolyPogody.Obszar], _ x: Double, _ f: Double, _ wysMapy: CGFloat, _ akcentM: Color) {
        let t = przeksztalcenie(geo, size, wysMapy)
        if f > 0.01 {
            for g in MapaZywa.gwiazdy {
                let r = CGRect(x: g.0 * size.width, y: g.1 * size.height, width: g.2, height: g.2)
                ctx.fill(Path(ellipseIn: r), with: .color(Color(hex: "#ffe7a3").opacity(f * g.3)))
            }
        }
        let obrys = KoloryMapy.mieszaj(0xffffff, 0x3a4670, f)
        for o in mapa.obszary {
            guard let p = geo.ksztalty[o.terc]?.applying(t) else { continue }
            ctx.fill(p, with: .color(kolor(o, x)))
            if f > 0.01 { ctx.fill(p, with: .color(.black.opacity(0.22 * f))) }
            ctx.stroke(p, with: .color(obrys), lineWidth: 1)
        }
        if let pow = geo.ksztalty["3013"]?.applying(t) {
            ctx.stroke(pow, with: .color(KoloryMapy.mieszaj(0x4f5a6e, 0xc3cde6, f).opacity(0.6)), lineWidth: 1.5)
        }
        // kreski od dymków do punktów na mapie
        let wybranyT = obszarWybrany?.terc
        let kreska = KoloryMapy.mieszaj(0x0b1830, 0xffffff, f).opacity(0.35)
        let akcent = f >= 0.5 ? Color(hex: "#ff8f9b") : akcentM
        func punkt(_ o: SzczegolyPogody.Obszar) -> CGPoint? {
            if let s = geo.srodki[o.terc] { return s.applying(t) }
            return geo.ksztalty[o.terc].map { let r = $0.applying(t).boundingRect; return CGPoint(x: r.midX, y: r.midY) }
        }
        func kresl(_ lista: [SzczegolyPogody.Obszar], _ y: CGFloat) {
            let kol = size.width / CGFloat(max(lista.count, 1))
            for (i, o) in lista.enumerated() {
                guard let cel = punkt(o) else { continue }
                var l = Path()
                l.move(to: CGPoint(x: (CGFloat(i) + 0.5) * kol, y: y))
                l.addLine(to: cel)
                let jest = o.terc == wybranyT
                ctx.stroke(l, with: .color(jest ? akcent : kreska), lineWidth: jest ? 2 : 1.2)
                ctx.fill(Path(ellipseIn: CGRect(x: cel.x - 3, y: cel.y - 3, width: 6, height: 6)),
                         with: .color(jest ? akcent : KoloryMapy.mieszaj(0x0b1830, 0xffffff, f)))
            }
        }
        kresl(gora, MapaZywa.wysDymka)
        kresl(dol, size.height - MapaZywa.wysDymka)
        if let w = wybranyT, let p = geo.ksztalty[w]?.applying(t) {
            ctx.stroke(p, with: .color(akcent), lineWidth: 2.5)
        }
    }

    // MARK: wartości i kolory

    struct WartosciGodziny {
        let temp: Double?
        let odcz: Double?
        let wiatr: Double?
        let porywy: Double?
        let opad: Double?
        let szansa: Int?
        let stan: String
        let opis: String
    }

    /// pozycja 0 = pomiar teraz, dalej godziny z serwera (hourly48[k])
    static func wartosci(_ o: SzczegolyPogody.Obszar, _ k: Int) -> WartosciGodziny {
        if k > 0, k < o.godziny.count {
            let g = o.godziny[k]
            return WartosciGodziny(temp: g.temp, odcz: g.odczuwalna, wiatr: g.wiatr, porywy: g.porywy, opad: g.opadMm, szansa: g.szansaOpadu,
                                   stan: NocPogody.bezNocy(g.stan), opis: g.opis)
        }
        return WartosciGodziny(temp: o.temp, odcz: o.odczuwalna, wiatr: o.wiatr, porywy: o.porywy, opad: o.natezenie,
                               szansa: o.godziny.first?.szansaOpadu, stan: NocPogody.bezNocy(o.stan), opis: o.opis)
    }

    /// liczba płynnie między godzinami
    private func liczba(_ o: SzczegolyPogody.Obszar, _ x: Double, _ pole: (WartosciGodziny) -> Double?) -> Double? {
        let a = max(0, min(os.n - 1, Int(x.rounded(.down)))), b = min(a + 1, os.n - 1)
        let fr = x - Double(a)
        let va = pole(MapaZywa.wartosci(o, a)), vb = pole(MapaZywa.wartosci(o, b))
        guard let va else { return vb }
        guard let vb, fr > 0.001 else { return va }
        return va + (vb - va) * fr
    }

    private func kolor(_ o: SzczegolyPogody.Obszar, _ x: Double) -> Color {
        if o.brakDanych && warstwa != "warnings" { return Color(hex: "#c9d1dc") }
        switch warstwa {
        case "feels": return KoloryMapy.kTemp(liczba(o, x) { $0.odcz })
        case "wind": return KoloryMapy.progi(liczba(o, x) { $0.porywy }, KoloryMapy.wiatrP, KoloryMapy.wiatrK)
        case "precip": return KoloryMapy.progi(liczba(o, x) { $0.opad }, KoloryMapy.opadP, KoloryMapy.opadK)
        case "tomorrow": return o.kolory["tomorrow"] ?? KoloryMapy.kTemp(o.jutroMax)
        case "warnings": return KoloryMapy.kolor(KoloryMapy.stopnie[max(0, min(3, o.stopienOstrzezenia))])
        default: return KoloryMapy.kTemp(liczba(o, x) { $0.temp })
        }
    }

    private func tekst(_ o: SzczegolyPogody.Obszar, _ x: Double) -> (String, String) {
        if o.brakDanych && warstwa != "warnings" { return ("–", "") }
        switch warstwa {
        case "feels": return (NocPogody.stopnie(liczba(o, x) { $0.odcz }), "")
        case "wind": return (NapisyPogody.liczba(liczba(o, x) { $0.wiatr }, 0), "/" + NapisyPogody.liczba(liczba(o, x) { $0.porywy }, 0))
        case "precip": return (NapisyPogody.liczba(liczba(o, x) { $0.opad }, 1), " mm")
        case "tomorrow": return (NapisyPogody.liczba(o.jutroMin, 0) + "/" + NapisyPogody.liczba(o.jutroMax, 0), "°")
        case "warnings":
            return o.stopienOstrzezenia > 0 ? (String(o.stopienOstrzezenia), " " + NapisyPogody.t("app.wx29.lvl", "st.", "lvl", "рів.")) : ("–", "")
        default: return (NocPogody.stopnie(liczba(o, x) { $0.temp }), "")
        }
    }

    // MARK: pasek godzin

    private func pasek(_ x: Double) -> some View {
        let akcent = m.motyw.akcent
        return VStack(alignment: .leading, spacing: 4) {
            GeometryReader { g in
                let kom = g.size.width / CGFloat(os.n)
                ZStack(alignment: .topLeading) {
                    Canvas { ctx, size in
                        for k in 0..<os.n {
                            let r = CGRect(x: CGFloat(k) * kom, y: 0, width: kom + 0.6, height: size.height)
                            ctx.fill(Path(r), with: .color(k == 0 ? akcent : KoloryMapy.trzy(0xf3d57c, 0xd9826a, 0x27335c, os.noce[k])))
                            if os.polnoce.contains(k) { ctx.fill(Path(CGRect(x: r.minX, y: 0, width: 1.5, height: size.height)), with: .color(.white)) }
                        }
                    }
                    .frame(height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .padding(.top, 4)
                    RoundedRectangle(cornerRadius: 3).fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(hex: "#0b1830"), lineWidth: 2))
                        .frame(width: 8, height: 30)
                        .offset(x: (CGFloat(x) + 0.5) * kom - 4)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { e in
                        stoj()
                        p = min(max(Double(e.location.x / kom) - 0.5, 0), Double(os.n - 1))
                    }
                    .onEnded { _ in p = p.rounded() })
            }
            .frame(height: 30)
            GeometryReader { g in
                ZStack(alignment: .topLeading) {
                    ForEach(os.dni, id: \.0) { d in
                        Text(d.1).czcionka(11, .semibold).foregroundStyle(Barwy.slaby).fixedSize()
                            .offset(x: min(CGFloat(d.0) / CGFloat(os.n) * g.size.width, g.size.width - 60))
                    }
                }
            }
            .frame(height: 15)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(NapisyPogody.t("app.wx29.hourOnMap", "Godzina na mapie", "Hour on the map", "Година на мапі"))
        .accessibilityValue(os.etykiety[max(0, min(os.n - 1, Int(x.rounded())))])
        .accessibilityAdjustableAction { kierunek in
            stoj()
            switch kierunek {
            case .increment: p = min(p.rounded() + 1, Double(os.n - 1))
            case .decrement: p = max(p.rounded() - 1, 0)
            @unknown default: break
            }
        }
    }

    // MARK: legenda i karta wybranej gminy

    private var legenda: some View {
        let poz: [(Color, String)]
        let podpis: String
        switch warstwa {
        case "wind":
            poz = zip([0.0] + KoloryMapy.wiatrP, KoloryMapy.wiatrK).map { (KoloryMapy.kolor($0.1), NapisyPogody.liczba($0.0, 0)) }
            podpis = NapisyPogody.t("app.wx29.legWind", "Wiatr i porywy, km/h. Kolor według porywów.", "Wind and gusts, km/h. Colour by gusts.", "Вітер і пориви, км/год. Колір за поривами.")
        case "precip":
            poz = zip([0.0] + KoloryMapy.opadP, KoloryMapy.opadK).map { (KoloryMapy.kolor($0.1), NapisyPogody.liczba($0.0, $0.0 == $0.0.rounded() ? 0 : 1)) }
            podpis = NapisyPogody.t("app.wx29.legPrecip", "Opad w danej godzinie, mm. Teraz: natężenie, mm/h.", "Precipitation in the hour, mm. Now: rate, mm/h.", "Опади за годину, мм. Зараз: інтенсивність, мм/год.")
        case "warnings":
            poz = KoloryMapy.stopnie.enumerated().map { (KoloryMapy.kolor($0.element), $0.offset == 0 ? NapisyPogody.t("app.wx29.none", "brak", "none", "немає") : String($0.offset)) }
            podpis = NapisyPogody.t("app.wx29.legWarn", "Ostrzeżenia IMGW, stopień.", "IMGW warnings, level.", "Попередження IMGW, рівень.")
        default:
            poz = [-10.0, -5, 0, 5, 10, 15].map { (KoloryMapy.kTemp($0), NapisyPogody.liczba($0, 0) + "°") }
            podpis = warstwa == "feels" ? NapisyPogody.t("app.wx29.legFeels", "Temperatura odczuwalna, °C.", "Feels-like temperature, °C.", "Відчутна температура, °C.")
                : warstwa == "tomorrow" ? NapisyPogody.t("app.wx29.legTomorrow", "Jutro: najniższa i najwyższa temperatura, °C.", "Tomorrow: lowest and highest temperature, °C.", "Завтра: найнижча і найвища температура, °C.")
                : NapisyPogody.t("app.wx29.legTemp", "Temperatura, °C.", "Temperature, °C.", "Температура, °C.")
        }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ForEach(Array(poz.enumerated()), id: \.offset) { _, e in
                    HStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 3).fill(e.0).frame(width: 14, height: 10)
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Barwy.ramka))
                        Text(e.1).czcionka(11).foregroundStyle(Barwy.slaby).lineLimit(1).fixedSize()
                    }
                }
            }
            HStack(spacing: 8) {
                Text(podpis).czcionka(12).foregroundStyle(Barwy.slaby)
                if warstwa == "warnings" { LinkIMGW() }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func zrodlo(_ o: SzczegolyPogody.Obszar, _ k: Int) -> String {
        if k > 0 { return NapisyPogody.t("app.wx.fromModel", "prognoza: Meteo TVML", "forecast: Meteo TVML", "прогноз: Meteo TVML") }
        let godz = o.pomiar.map { " · " + NapisyPogody.godzina($0) } ?? ""
        switch o.zrodlo {
        case "stacja": return NapisyPogody.t("app.wx.fromStation", "pomiar: stacja w Lesznie", "measured: Leszno station", "вимірювання: станція в Лешні") + godz
        case "imgw": return NapisyPogody.t("app.wx.fromImgw", "pomiar: IMGW", "measured: IMGW", "вимірювання: IMGW") + godz
        default: return NapisyPogody.t("app.wx.fromModel", "prognoza: Meteo TVML", "forecast: Meteo TVML", "прогноз: Meteo TVML") + godz
        }
    }

    private func info(_ o: SzczegolyPogody.Obszar, _ kk: Int) -> some View {
        let k = godzinowa ? kk : 0
        let v = MapaZywa.wartosci(o, k)
        let noc = os.noce[max(0, min(os.n - 1, k))] >= 0.5
        let opad = opisOpadu(o, v, k)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(o.nazwa).font(Czcionka.naglowek(20)).foregroundStyle(Barwy.tekst)
                Spacer(minLength: 6)
                Text(os.etykiety[max(0, min(os.n - 1, k))]).czcionka(12).foregroundStyle(Barwy.slaby).lineLimit(1)
            }
            if o.brakDanych {
                Text(NapisyPogody.brakDanych).czcionka(14).foregroundStyle(Barwy.slaby)
            } else {
                Text(zrodlo(o, k)).czcionka(12).foregroundStyle(Barwy.slaby)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(NocPogody.stopnie(v.temp) + "C").czcionka(30, .heavy).foregroundStyle(Barwy.tekst)
                    Text(NocPogody.opis(v.opis, noc: noc)).czcionka(14, .semibold).foregroundStyle(Barwy.tekst)
                }
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow {
                        etykieta(Napisy.t("app.feelsLike", "Odczuwalna"))
                        wartosc(NocPogody.stopnie(v.odcz) + "C")
                    }
                    GridRow {
                        etykieta(NapisyPogody.t("app.wx.windGusts", "Wiatr / porywy", "Wind / gusts", "Вітер / пориви"))
                        wartosc(NapisyPogody.liczba(v.wiatr, 0) + " / " + NapisyPogody.liczba(v.porywy, 0) + " km/h")
                    }
                    GridRow {
                        etykieta(NapisyPogody.t("app.wx29.lPrecip", "Opad", "Precipitation", "Опади"))
                        wartosc(opad)
                    }
                    GridRow {
                        etykieta(NapisyPogody.t("app.wx.tomorrow", "Jutro", "Tomorrow", "Завтра"))
                        wartosc(NapisyPogody.stopnie(o.jutroMin, 0) + " / " + NapisyPogody.stopnie(o.jutroMax, 0))
                    }
                }
                if o.zrodlo == "imgw" && k == 0 { LinkIMGW() }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
    }

    private func opisOpadu(_ o: SzczegolyPogody.Obszar, _ v: WartosciGodziny, _ k: Int) -> String {
        if k == 0 {
            var s = NapisyPogody.t("app.wx.precipToday", "Opad dziś", "Precipitation today", "Опади сьогодні")
            s += " " + NapisyPogody.liczba(o.opadDzis, 1) + " mm"
            if let n = o.natezenie, n > 0 { s += ", " + NapisyPogody.liczba(n, 1) + " mm/h" }
            return s
        }
        var s = NapisyPogody.liczba(v.opad, 1) + " mm"
        if let n = v.szansa {
            s += " · " + NapisyPogody.t("app.wx29.chance", "szansa opadu {n}%", "chance of precipitation {n}%", "ймовірність опадів {n}%", ["n": String(n)])
        }
        return s
    }

    private func etykieta(_ s: String) -> some View { Text(s).czcionka(13).foregroundStyle(Barwy.slaby) }
    private func wartosc(_ s: String) -> some View { Text(s).czcionka(14, .bold).foregroundStyle(Barwy.tekst).fixedSize(horizontal: false, vertical: true) }
}

/// Dymek gminy: nazwa, ruchoma ikona pogody, liczba. Kolory dnia, zmierzchu i nocy płynnie (f).
struct DymekGminy: View {
    let nazwa: String
    let wartosc: String
    let jednostka: String
    let stan: String
    let noc: Bool
    let wybrany: Bool
    let f: Double
    let ciemnyTryb: Bool
    let akcent: Color

    var body: some View {
        let jasnyTekst = f >= 0.5 || ciemnyTryb
        let klucz = stan + (noc ? "-n" : "-d")
        VStack(spacing: 1) {
            Text(nazwa).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(jasnyTekst ? Color(hex: "#c3cde6") : Color(hex: "#3d4758"))
                .lineLimit(1).minimumScaleFactor(0.7)
            ZStack {
                IkonaRysowana(stan: stan, noc: noc, ruch: true)
                    .id(klucz)
                    .transition(.opacity)
            }
            .frame(width: 38, height: 38)
            .animation(.easeInOut(duration: 0.35), value: klucz)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(wartosc).font(.system(size: 18, weight: .bold)).monospacedDigit()
                if !jednostka.isEmpty {
                    Text(jednostka).font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(jasnyTekst ? Color(hex: "#aab6d3") : Color(hex: "#4f5a6e"))
                }
            }
            .foregroundStyle(jasnyTekst ? Color.white : Color(hex: "#0b1830"))
            .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 2).padding(.vertical, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(tlo, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(ramka, lineWidth: wybrany ? 2 : 1))
        .contentShape(RoundedRectangle(cornerRadius: 12))
    }

    private var tlo: Color { KoloryMapy.trzy(ciemnyTryb ? 0x22304a : 0xffffff, 0x7f7396, 0x1f2a4b, f) }

    private var ramka: Color {
        if wybrany { return f >= 0.5 ? Color(hex: "#ff8f9b") : akcent }
        return KoloryMapy.trzy(ciemnyTryb ? 0x34426e : 0xdde3ed, 0x8e84a6, 0x34426e, f)
    }
}

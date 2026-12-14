import SwiftUI
import AVKit

/// TVML 2.6 (API 1.13.0, Panel-TVML#367): zakładki pogody jak na pogoda.tvml.pl, natywnie (Karol 4.12.2026:
/// „w pogodzie brakuje nowych zakładek co są na stronie”, „Natywnie w aplikacji”). Dane z /api/v1/weather/details:
/// 48 godzin, słońce i księżyc, ostrzeżenia IMGW, stacje, mapa Leszna i 7 gmin, prognozy Kasi i źródła.
/// Włącza je config.features.weatherTabs (od 2.6, domyślnie wyłączone); bez niego albo bez danych ekran jak w 2.5.

// MARK: - napisy pl / en / uk

/// Napisy zakładek pogody: wbudowane po polsku, angielsku i ukraińsku (1:1 od pierwszego dnia);
/// gdy serwer doda ten sam klucz w config.i18n, wygrywa serwer.
enum NapisyPogody {
    static func t(_ klucz: String, _ pl: String, _ en: String, _ uk: String) -> String {
        let j = Jezyk.biezacy
        if j == "pl" { return pl }
        let zSerwera = Napisy.t(klucz, pl)
        if zSerwera != pl { return zSerwera }
        return j == "uk" ? uk : en
    }

    static func t(_ klucz: String, _ pl: String, _ en: String, _ uk: String, _ zamiany: [String: String]) -> String {
        var s = t(klucz, pl, en, uk)
        for (k, v) in zamiany { s = s.replacingOccurrences(of: "{\(k)}", with: v) }
        return s
    }

    static var brakDanych: String { t("app.wx.noData", "brak danych", "no data", "немає даних") }
    static var poPolsku: String { t("app.wx.inPolish", "po polsku", "in Polish", "польською") }

    /// Godzina i data w czasie Leszna (telefon może być w innej strefie).
    static func godzina(_ d: Date?) -> String {
        guard let d else { return "–" }
        let f = DateFormatter()
        f.locale = Jezyk.locale()
        f.timeZone = TimeZone(identifier: "Europe/Warsaw")
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }

    static func dzien(_ d: Date?, _ format: String = "EEE d MMM") -> String {
        guard let d else { return "" }
        let f = DateFormatter()
        f.locale = Jezyk.locale()
        f.timeZone = TimeZone(identifier: "Europe/Warsaw")
        f.setLocalizedDateFormatFromTemplate(format)
        return f.string(from: d)
    }

    static func dzienIGodzina(_ d: Date?) -> String {
        guard let d else { return "" }
        return dzien(d, "EEE d MMM") + ", " + godzina(d)
    }

    static let iso: ISO8601DateFormatter = ISO8601DateFormatter()
    static func data(_ s: String) -> Date? { s.isEmpty ? nil : iso.date(from: s) }
    /// „2026-12-04” → data o północy w Lesznie
    static func dataDnia(_ s: String) -> Date? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "Europe/Warsaw")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s)
    }

    /// Liczba z przecinkiem (pl, uk) albo kropką (en); null = „–”.
    static func liczba(_ v: Double?, _ miejsca: Int = 1) -> String {
        guard var v else { return "–" }
        // −0,04 po zaokrągleniu to zero — bez znaku minus („−0°”, Karol 12.12)
        let mnoznik = pow(10.0, Double(miejsca))
        if (v * mnoznik).rounded() == 0 { v = 0 }
        return String(format: "%.\(miejsca)f", v).replacingOccurrences(of: ".", with: Jezyk.przecinek).replacingOccurrences(of: "-", with: "−")
    }

    static func stopnie(_ v: Double?, _ miejsca: Int = 1) -> String {
        v == nil ? "–" : liczba(v, miejsca) + "°"
    }

    /// „1,0°C”, a bez danych samo „–” (nie „–C”).
    static func stopnieC(_ v: Double?, _ miejsca: Int = 1) -> String {
        v == nil ? "–" : stopnie(v, miejsca) + "C"
    }
}

// MARK: - dane

struct SzczegolyPogody {
    struct GodzinaPogody: Identifiable {
        let id: String
        let czas: Date?
        let temp: Double?
        let odczuwalna: Double?
        let opadMm: Double?
        let szansaOpadu: Int?
        let wiatr: Double?
        let porywy: Double?
        let stan: String
        let opis: String
    }

    struct Slonce {
        let wschod: String
        let zachod: String
        let dlugoscMin: Int?
        let zmianaJutroMin: Int?
    }

    struct FazaKsiezyca: Identifiable {
        var id: String { typ + nazwa }
        let typ: String
        let nazwa: String
        let kiedy: Date?
    }

    struct Ksiezyc {
        let faza: Double
        let oswietlenie: Double
        let nazwa: String
        let nastepne: [FazaKsiezyca]
    }

    struct Ostrzezenie: Identifiable {
        let id: String
        let zdarzenie: String
        let stopien: Int
        let kolor: Color
        let prawdopodobienstwo: Int?
        let od: Date?
        let doKiedy: Date?
        let tekst: String
        let zrodlo: String
        let adres: URL?
        let przetlumaczone: Bool
    }

    struct Stacja: Identifiable {
        var id: String { kod }
        let kod: String
        let nazwa: String
        let rodzaj: String
        let miejsce: String
        let podpis: String
        let pomiar: Date?
        let minutTemu: Int?
        let brakDanych: Bool
        let temp: Double?
        let odczuwalna: Double?
        let punktRosy: Double?
        let wilgotnosc: Double?
        let cisnienie: Double?
        let wiatr: Double?
        let porywy: Double?
        let kierunek: Double?
        let opadDzien: Double?
        let natezenie: Double?
        let uv: Double?
    }

    struct Warstwa: Identifiable {
        let id: String
        let nazwa: String
        let jednostka: String
        let progi: [Double]
        let kolory: [Color]
    }

    struct Obszar: Identifiable {
        var id: String { terc }
        let terc: String
        let nazwa: String
        let brakDanych: Bool
        let zrodlo: String
        let pomiar: Date?
        let temp: Double?
        let odczuwalna: Double?
        let wiatr: Double?
        let porywy: Double?
        let opadDzis: Double?
        let opis: String
        let stan: String
        let jutroMin: Double?
        let jutroMax: Double?
        let stopienOstrzezenia: Int
        /// warstwa → kolor wypełnienia z serwera (nil = szary „brak danych”)
        let kolory: [String: Color]
        /// TVML 2.9: natężenie opadu teraz (mm/h), godziny dla gminy (map.areas[].hourly48, te same pola co hourly48;
        /// pusto, dopóki serwer ich nie podaje) i wschód/zachód według dni (days[].date, sunrise, sunset)
        var natezenie: Double? = nil
        var godziny: [GodzinaPogody] = []
        var slonce: [String: (wschod: String, zachod: String)] = [:]
    }

    struct Mapa {
        let geometria: URL?
        let wersjaGeometrii: String
        let domyslny: String
        let warstwy: [Warstwa]
        let obszary: [Obszar]
    }

    struct TekstPrognozy: Identifiable {
        var id: String { rodzaj + data }
        let data: String
        let rodzaj: String
        let nazwaRodzaju: String
        let tytul: String
        let tekst: String
        let autor: String
        let opublikowano: Date?
        let przetlumaczony: Bool
    }

    struct NagraniePrognozy: Identifiable {
        let id: String
        let data: String
        let tytul: String
        let notka: String
        let plik: URL?
        let youtube: String?
        let miniatura: URL?
    }

    struct Zrodlo: Identifiable {
        let id: String
        let nazwa: String
        let adres: URL?
    }

    let wygenerowano: Date?
    let godziny: [GodzinaPogody]
    let slonce: Slonce?
    let ksiezyc: Ksiezyc?
    let ostrzezenia: [Ostrzezenie]
    let stacje: [Stacja]
    let mapa: Mapa?
    let teksty: [TekstPrognozy]
    let nagrania: [NagraniePrognozy]
    let zrodla: [Zrodlo]
    let dostepneMapa: Bool
    let dostepneOstrzezenia: Bool
    let dostepneStacje: Bool

    init?(_ j: Slownik) {
        guard j["hourly48"] != nil || j["map"] != nil else { return nil }
        wygenerowano = NapisyPogody.data(j.s("generatedAt"))
        let dost = j.slownik("available")
        dostepneMapa = dost["map"] == nil || dost.b("map")
        dostepneOstrzezenia = dost["warnings"] == nil || dost.b("warnings")
        dostepneStacje = dost["stations"] == nil || dost.b("stations")
        godziny = SzczegolyPogody.godziny(j.lista("hourly48"))
        let s = j.slownik("sun")
        slonce = s.isEmpty ? nil : Slonce(wschod: s.s("sunrise"), zachod: s.s("sunset"),
                                         dlugoscMin: s.d("dayLengthMin").map { Int($0) }, zmianaJutroMin: s.d("tomorrowChangeMin").map { Int($0) })
        let k = j.slownik("moon")
        ksiezyc = k["phase"] == nil ? nil : Ksiezyc(faza: k.d("phase") ?? 0, oswietlenie: k.d("illumination") ?? 0, nazwa: k.s("name"),
                                                     nastepne: k.lista("next").map { FazaKsiezyca(typ: $0.s("type"), nazwa: $0.s("name"), kiedy: NapisyPogody.data($0.s("at"))) })
        ostrzezenia = j.lista("warnings").enumerated().map { i, w in
            Ostrzezenie(id: "\(i)-" + w.s("event") + w.s("from"), zdarzenie: w.s("event"), stopien: w.i("level"),
                        kolor: Color(hex: w.s("color").isEmpty ? "#ffd84d" : w.s("color")),
                        prawdopodobienstwo: w.d("probability").map { Int($0) }, od: NapisyPogody.data(w.s("from")),
                        doKiedy: NapisyPogody.data(w.s("to")), tekst: w.s("text"), zrodlo: w.s("source").isEmpty ? "IMGW-PIB" : w.s("source"),
                        adres: URL(string: w.s("url")), przetlumaczone: w.b("translated"))
        }
        stacje = j.lista("stations").map { t in
            Stacja(kod: t.s("code"), nazwa: t.s("name"), rodzaj: t.s("kind"), miejsce: t.s("place"), podpis: t.s("credit"),
                   pomiar: NapisyPogody.data(t.s("observedAt")), minutTemu: t.d("ageMin").map { Int($0) }, brakDanych: t.b("noData"),
                   temp: t.d("temperature"), odczuwalna: t.d("feelsLike"), punktRosy: t.d("dewPoint"), wilgotnosc: t.d("humidity"),
                   cisnienie: t.d("pressure"), wiatr: t.d("windKmh"), porywy: t.d("gustKmh"), kierunek: t.d("windDir"),
                   opadDzien: t.d("precipDayMm"), natezenie: t.d("precipRateMmh"), uv: t.d("uv"))
        }
        let m = j.slownik("map")
        if m.isEmpty {
            mapa = nil
        } else {
            let warstwy = m.lista("layers").map { w -> Warstwa in
                let progi = ((w["steps"] as? [Any]) ?? (w["stops"] as? [Any]) ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }
                let kolory = ((w["colors"] as? [Any]) ?? []).compactMap { $0 as? String }.map { Color(hex: $0) }
                return Warstwa(id: w.s("id"), nazwa: w.s("name"), jednostka: w.s("unit"), progi: progi, kolory: kolory)
            }
            let obszary = m.lista("areas").map { a -> Obszar in
                var kolory: [String: Color] = [:]
                for (id, v) in a.slownik("layers") {
                    if let s = v as? Slownik, !s.s("color").isEmpty { kolory[id] = Color(hex: s.s("color")) }
                }
                var slonce: [String: (wschod: String, zachod: String)] = [:]
                for d in a.lista("days") where !d.s("date").isEmpty && !d.s("sunrise").isEmpty && !d.s("sunset").isEmpty {
                    slonce[d.s("date")] = (d.s("sunrise"), d.s("sunset"))
                }
                return Obszar(terc: a.s("terc"), nazwa: a.s("name"), brakDanych: a.b("noData"), zrodlo: a.s("source"),
                              pomiar: NapisyPogody.data(a.s("observedAt")), temp: a.d("temperature"), odczuwalna: a.d("feelsLike"),
                              wiatr: a.d("windKmh"), porywy: a.d("gustKmh"), opadDzis: a.d("precipTodayMm"),
                              opis: a.s("description").replacingOccurrences(of: " - Noc", with: "").replacingOccurrences(of: " - Dzień", with: ""),
                              stan: a.s("state"), jutroMin: a.slownik("tomorrow").d("min"), jutroMax: a.slownik("tomorrow").d("max"),
                              stopienOstrzezenia: a.i("warningLevel"), kolory: kolory,
                              natezenie: a.d("precipRateMmh"), godziny: SzczegolyPogody.godziny(a.lista("hourly48")), slonce: slonce)
            }
            // zrzuty w CI (-mapa-godziny-test YES): godziny gmin z godzin Leszna z małym przesunięciem, dopóki serwer
            // nie podaje map.areas[].hourly48 (tylko do sprawdzenia wyglądu odtwarzania; w aplikacji nigdy)
            var obszaryG = obszary
            if UserDefaults.standard.bool(forKey: "mapa-godziny-test"), obszaryG.allSatisfy({ $0.godziny.isEmpty }) {
                let wzor = SzczegolyPogody.godziny(j.lista("hourly48"))
                for i in obszaryG.indices {
                    let d = Double(i % 5 - 2) * 0.4
                    obszaryG[i].godziny = wzor.map { g in
                        GodzinaPogody(id: g.id, czas: g.czas, temp: g.temp.map { $0 + d }, odczuwalna: g.odczuwalna.map { $0 + d },
                                      opadMm: g.opadMm, szansaOpadu: g.szansaOpadu, wiatr: g.wiatr, porywy: g.porywy, stan: g.stan, opis: g.opis)
                    }
                }
            }
            mapa = Mapa(geometria: URL(string: m.s("geometryUrl")), wersjaGeometrii: m.s("geometryVersion"),
                        domyslny: m.s("defaultArea"), warstwy: warstwy, obszary: obszaryG)
        }
        let f = j.slownik("forecasts")
        let t = f.slownik("texts")
        teksty = ["current", "shortTerm", "longTerm"].compactMap { t[$0] as? Slownik }.map(SzczegolyPogody.tekst)
        nagrania = f.lista("videos").map(SzczegolyPogody.nagranie)
        zrodla = j.lista("sources").map { Zrodlo(id: $0.s("id"), nazwa: $0.s("name"), adres: URL(string: $0.s("url"))) }
    }

    static func godziny(_ lista: [Slownik]) -> [GodzinaPogody] {
        lista.enumerated().map { i, g in
            GodzinaPogody(id: "\(i)-" + g.s("time"), czas: NapisyPogody.data(g.s("time")), temp: g.d("temperature"), odczuwalna: g.d("feelsLike"),
                          opadMm: g.d("precipMm"), szansaOpadu: g.d("precipChance").map { Int($0.rounded()) }, wiatr: g.d("windKmh"),
                          porywy: g.d("gustKmh"), stan: g.s("state"), opis: g.s("description"))
        }
    }

    static func tekst(_ x: Slownik) -> TekstPrognozy {
        TekstPrognozy(data: x.s("date"), rodzaj: x.s("kind"), nazwaRodzaju: x.s("kindName"), tytul: x.s("title"), tekst: x.s("text"),
                      autor: x.s("author"), opublikowano: NapisyPogody.data(x.s("publishedAt")), przetlumaczony: x.b("translated"))
    }

    static func nagranie(_ x: Slownik) -> NagraniePrognozy {
        let yt = x.s("type") == "youtube" && !x.s("youtubeId").isEmpty ? x.s("youtubeId") : nil
        return NagraniePrognozy(id: x.s("id"), data: x.s("date"), tytul: x.s("title"), notka: x.s("note"),
                                plik: x.s("type") == "file" ? URL(string: x.s("url")) : nil, youtube: yt,
                                miniatura: URL(string: x.s("thumbnail")) ?? yt.flatMap { URL(string: "https://i.ytimg.com/vi/\($0)/hqdefault.jpg") })
    }
}

/// Archiwum prognoz Kasi (/api/v1/weather/forecasts): miesiące z danymi i treści jednego miesiąca.
struct ArchiwumPrognoz {
    struct Miesiac: Identifiable, Hashable {
        var id: String { "\(rok)-\(miesiac)" }
        let rok: Int
        let miesiac: Int
    }
    let miesiace: [Miesiac]
    let teksty: [SzczegolyPogody.TekstPrognozy]
    let nagrania: [SzczegolyPogody.NagraniePrognozy]

    init(_ j: Slownik) {
        miesiace = j.lista("months").map { Miesiac(rok: $0.i("year"), miesiac: $0.i("month")) }.filter { $0.rok > 0 && $0.miesiac > 0 }
        teksty = j.lista("texts").map(SzczegolyPogody.tekst)
        nagrania = j.lista("videos").map(SzczegolyPogody.nagranie)
    }
}

/// Obrysy gmin (geometryUrl): ścieżki SVG z poleceniami M, L, Z w układzie w × h. Pobierane raz na wersję.
struct GeometriaGmin {
    let szerokosc: CGFloat
    let wysokosc: CGFloat
    /// terc → kształt; „3013” to obrys całego powiatu (bez wypełnienia)
    let ksztalty: [String: Path]
    /// terc → środek ciężkości kształtu (miejsce na nazwę i wartość; środek prostokąta wypadał przy Lesznie)
    let srodki: [String: CGPoint]

    init?(_ j: Slownik) {
        let w = CGFloat(j.d("w") ?? 600), h = CGFloat(j.d("h") ?? 350)
        guard w > 0, h > 0 else { return nil }
        szerokosc = w
        wysokosc = h
        var k: [String: Path] = [:]
        var sr: [String: CGPoint] = [:]
        for o in j.lista("obszary") {
            k[o.s("terc")] = GeometriaGmin.sciezka(o.s("d"))
            if let c = GeometriaGmin.srodek(o.s("d")) { sr[o.s("terc")] = c }
        }
        guard !k.isEmpty else { return nil }
        ksztalty = k
        srodki = sr
    }

    /// Środek ciężkości wielokąta z punktów ścieżki (wzór Gaussa na pole).
    static func srodek(_ d: String) -> CGPoint? {
        let liczby = d.split(whereSeparator: { $0.isLetter || $0 == "," || $0 == " " }).compactMap { Double($0) }
        guard liczby.count >= 6 else { return nil }
        var pkt: [(Double, Double)] = []
        var i = 0
        while i + 1 < liczby.count { pkt.append((liczby[i], liczby[i + 1])); i += 2 }
        var a = 0.0, cx = 0.0, cy = 0.0
        for n in 0..<pkt.count {
            let (x0, y0) = pkt[n], (x1, y1) = pkt[(n + 1) % pkt.count]
            let c = x0 * y1 - x1 * y0
            a += c; cx += (x0 + x1) * c; cy += (y0 + y1) * c
        }
        guard abs(a) > 0.0001 else { return nil }
        a /= 2
        return CGPoint(x: cx / (6 * a), y: cy / (6 * a))
    }

    static func sciezka(_ d: String) -> Path {
        var p = Path()
        var polecenie: Character = "M"
        var liczby: [CGFloat] = []
        func wykonaj() {
            var i = 0
            while i + 1 < liczby.count {
                let pt = CGPoint(x: liczby[i], y: liczby[i + 1])
                if polecenie == "M" && i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                i += 2
            }
            liczby = []
        }
        var biezaca = ""
        for z in d {
            if z.isLetter {
                if !biezaca.isEmpty { liczby.append(CGFloat(Double(biezaca) ?? 0)); biezaca = "" }
                wykonaj()
                if z == "Z" || z == "z" { p.closeSubpath() }
                polecenie = Character(z.uppercased())
            } else if z == "," || z == " " {
                if !biezaca.isEmpty { liczby.append(CGFloat(Double(biezaca) ?? 0)); biezaca = "" }
            } else if z == "-" && !biezaca.isEmpty {
                liczby.append(CGFloat(Double(biezaca) ?? 0)); biezaca = "-"
            } else {
                biezaca.append(z)
            }
        }
        if !biezaca.isEmpty { liczby.append(CGFloat(Double(biezaca) ?? 0)) }
        wykonaj()
        return p
    }
}

extension Magazyn {
    /// Zakładki pogody: wyłącznik weatherTabs (od 2.6) albo -pogoda-zakladki YES (zrzuty i testy).
    var zakladkiPogody: Bool {
        wlaczonaJawnie("weatherTabs") || UserDefaults.standard.bool(forKey: "pogoda-zakladki")
    }

    /// TVML 2.7: pasek ostrzeżeń IMGW na Starcie (features.homeWarnings, od 2.7) albo -ostrzezenia-start YES (zrzuty).
    var ostrzezeniaNaStarcie: Bool {
        wlaczonaJawnie("homeWarnings") || UserDefaults.standard.bool(forKey: "ostrzezenia-start")
    }

    /// Szczegóły pogody (/api/v1/weather/details) dla zakładek pogody (2.6) i paska ostrzeżeń na Starcie (2.7);
    /// błąd albo oba wyłączniki wyłączone = ekrany jak w 2.5.
    func wczytajSzczegolyPogody() async {
        guard zakladkiPogody || ostrzezeniaNaStarcie else { szczegolyPogody = nil; return }
        if var j = (try? await Siec.v1("weather/details")) as? Slownik {
            // zrzuty (-ostrzezenie-testowe YES): dwa przykładowe ostrzeżenia na górze listy, żeby pokazać pasek i „+1”
            if UserDefaults.standard.bool(forKey: "ostrzezenie-testowe") {
                let f = ISO8601DateFormatter()
                let teraz = Date()
                let przyklad: [Slownik] = [
                    ["event": "Silny wiatr", "level": 2, "color": "#ff9a2e", "probability": 70, "from": f.string(from: teraz.addingTimeInterval(-3600)),
                     "to": f.string(from: teraz.addingTimeInterval(6 * 3600)), "text": "Wiatr o średniej prędkości do 40 km/h, w porywach do 80 km/h, z południowego zachodu.",
                     "source": "IMGW-PIB", "url": "https://meteo.imgw.pl/", "lang": "pl", "translated": false],
                    ["event": "Opady marznące", "level": 1, "color": "#ffd84d", "probability": 80, "from": f.string(from: teraz.addingTimeInterval(-3600)),
                     "to": f.string(from: teraz.addingTimeInterval(26 * 3600)), "text": "Słabe opady marznącej mżawki powodujące gołoledź.",
                     "source": "IMGW-PIB", "url": "https://meteo.imgw.pl/", "lang": "pl", "translated": false]
                ]
                j["warnings"] = przyklad
            }
            guard let s = SzczegolyPogody(j) else { return }
            szczegolyPogody = s
            // TVML 2.8: te same dane do podglądu widżetu w aplikacji; widżety na ekranie pobiorą je od nowa
            let doWidzetu = WzPogoda.wszystkie(j)
            if !doWidzetu.isEmpty {
                WzMagazyn.zapamietaj(doWidzetu)
                WidzetyPogody.przeladuj()
            }
            guard zakladkiPogody else { return }
            if let u = s.mapa?.geometria, GeometriaGmin.wPamieci[s.mapa?.wersjaGeometrii ?? ""] == nil,
               let g = (try? await Siec.json(u.absoluteString)) as? Slownik, let geo = GeometriaGmin(g) {
                GeometriaGmin.wPamieci[s.mapa?.wersjaGeometrii ?? ""] = geo
                geometriaGmin = geo
            } else if let g = GeometriaGmin.wPamieci[s.mapa?.wersjaGeometrii ?? ""] {
                geometriaGmin = g
            }
        }
    }

    func archiwumPrognoz(_ m: ArchiwumPrognoz.Miesiac?) async -> ArchiwumPrognoz? {
        var p: [String: String] = [:]
        if let m { p["year"] = String(m.rok); p["month"] = String(m.miesiac) }
        guard let j = (try? await Siec.v1("weather/forecasts", p)) as? Slownik else { return nil }
        return ArchiwumPrognoz(j)
    }
}

extension GeometriaGmin {
    /// Pobrana geometria według geometryVersion (na czas działania aplikacji).
    @MainActor static var wPamieci: [String: GeometriaGmin] = [:]
}

// MARK: - widoki

/// Ostrzeżenia IMGW dla Leszna i powiatu: stopień, zjawisko, czas, treść (po polsku) i źródło. Bez ozdobników.
struct OstrzezeniaIMGW: View {
    let ostrzezenia: [SzczegolyPogody.Ostrzezenie]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(ostrzezenia) { o in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(o.kolor).frame(width: 12, height: 12).overlay(Circle().stroke(Color.black.opacity(0.15)))
                            .accessibilityHidden(true)
                        Text("IMGW · " + NapisyPogody.t("app.wx.imgwLevel", "{n}. stopień", "level {n}", "{n}-й ступінь", ["n": String(o.stopien)])
                             + " · " + o.zdarzenie)
                            .czcionka(15, .bold).foregroundStyle(Barwy.tekst)
                    }
                    Text(NapisyPogody.t("app.wx.imgwArea", "Leszno i powiat leszczyński", "Leszno and Leszno County", "Лешно і Лешненський повіт")
                         + (o.doKiedy.map { ", " + NapisyPogody.t("app.wx.until", "do {t}", "until {t}", "до {t}", ["t": NapisyPogody.dzienIGodzina($0)]) } ?? ""))
                        .czcionka(13).foregroundStyle(Barwy.slaby)
                    if !o.tekst.isEmpty {
                        Text(o.tekst + (!o.przetlumaczone && !Jezyk.polski ? " (" + NapisyPogody.poPolsku + ")" : ""))
                            .czcionka(14).foregroundStyle(Barwy.tekst)
                            .environment(\.locale, Locale(identifier: "pl_PL"))
                    }
                    HStack {
                        // TVML 2.9: „Źródło: IMGW-PIB” jako link do pełnego podpisu z regulaminu IMGW
                        if o.zrodlo.contains("IMGW") {
                            LinkIMGW()
                        } else {
                            Text(NapisyPogody.t("app.wx.source", "Źródło: {s}", "Source: {s}", "Джерело: {s}", ["s": o.zrodlo]))
                                .czcionka(12).foregroundStyle(Barwy.slaby)
                        }
                        Spacer()
                        if let u = o.adres {
                            Link(NapisyPogody.t("app.wx.details", "Szczegóły", "Details", "Подробиці"), destination: u).czcionka(13, .semibold)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(o.kolor.opacity(0.8), lineWidth: 1.5))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Wschód, długość dnia, zachód i księżyc (tarcza z fazy, jak na stronie).
struct SlonceIKsiezyc: View {
    let slonce: SzczegolyPogody.Slonce?
    let ksiezyc: SzczegolyPogody.Ksiezyc?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let s = slonce, let w = Self.minuty(s.wschod), let z = Self.minuty(s.zachod), z > w {
                // Animowana droga słońca, nocą księżyc w dzisiejszej fazie — jak scena na pogoda.tvml.pl (Karol 10.12)
                DrogaSlonca(wschod: w, zachod: z, fazaKsiezyca: ksiezyc?.faza ?? 0.5)
            }
            if let s = slonce {
                HStack(alignment: .top) {
                    wartosc(NapisyPogody.t("app.wx.sunrise", "Wschód", "Sunrise", "Схід"), s.wschod.isEmpty ? "–" : s.wschod)
                    Spacer()
                    wartosc(NapisyPogody.t("app.wx.dayLength", "Dzień trwa", "Day length", "Тривалість дня"), dlugosc(s.dlugoscMin), srodek: true)
                    Spacer()
                    wartosc(NapisyPogody.t("app.wx.sunset", "Zachód", "Sunset", "Захід"), s.zachod.isEmpty ? "–" : s.zachod, prawo: true)
                }
                if let z = s.zmianaJutroMin, z != 0 {
                    Text(z > 0
                         ? NapisyPogody.t("app.wx.tomorrowLonger", "Jutro dzień dłuższy o {n} min", "Tomorrow the day is {n} min longer", "Завтра день довший на {n} хв", ["n": String(z)])
                         : NapisyPogody.t("app.wx.tomorrowShorter", "Jutro dzień krótszy o {n} min", "Tomorrow the day is {n} min shorter", "Завтра день коротший на {n} хв", ["n": String(-z)]))
                        .czcionka(12).foregroundStyle(Barwy.slaby)
                        .frame(maxWidth: .infinity)
                }
            }
            if let k = ksiezyc {
                if slonce != nil { Barwy.ramka.frame(height: 1) }
                HStack(spacing: 12) {
                    TarczaKsiezyca(faza: k.faza).frame(width: 38, height: 38).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(NapisyPogody.t("app.wx.moon", "Księżyc", "Moon", "Місяць") + ": " + k.nazwa)
                            .czcionka(14, .bold).foregroundStyle(Barwy.tekst)
                        Text(NapisyPogody.t("app.wx.illumination", "oświetlenie {n}%", "{n}% illuminated", "освітлення {n}%", ["n": String(Int((k.oswietlenie * 100).rounded()))]))
                            .czcionka(12).foregroundStyle(Barwy.slaby)
                    }
                    Spacer(minLength: 0)
                }
                if !k.nastepne.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(k.nastepne) { f in
                            VStack(spacing: 4) {
                                TarczaKsiezyca(faza: TarczaKsiezyca.faza(f.typ)).frame(width: 22, height: 22).accessibilityHidden(true)
                                Text(f.nazwa).czcionka(11, .semibold).foregroundStyle(Barwy.tekst).multilineTextAlignment(.center).lineLimit(2)
                                Text(NapisyPogody.dzien(f.kiedy, "d MMM")).czcionka(11).foregroundStyle(Barwy.slaby)
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
    }

    private func wartosc(_ etykieta: String, _ w: String, srodek: Bool = false, prawo: Bool = false) -> some View {
        VStack(alignment: srodek ? .center : (prawo ? .trailing : .leading), spacing: 2) {
            Text(etykieta.uppercased(with: Jezyk.locale())).czcionka(11, .bold).kerning(0.6).foregroundStyle(Barwy.slaby)
            Text(w).czcionka(18, .bold).foregroundStyle(Barwy.tekst)
        }
        .accessibilityElement(children: .combine)
    }

    private func dlugosc(_ min: Int?) -> String {
        guard let min else { return "–" }
        return NapisyPogody.t("app.wx.hm", "{h} h {m} min", "{h} h {m} min", "{h} год {m} хв", ["h": String(min / 60), "m": String(min % 60)])
    }
}

/// Tarcza księżyca z fazy 0–1 (0 nów, 0,5 pełnia): półkula północna, przybywa z prawej.
extension SlonceIKsiezyc {
    /// „07:49” → minuty od północy
    static func minuty(_ t: String) -> Int? {
        let c = t.split(separator: ":").compactMap { Int($0) }
        guard c.count >= 2, (0..<24).contains(c[0]), (0..<60).contains(c[1]) else { return nil }
        return c[0] * 60 + c[1]
    }
}

/// Słońce po łuku od wschodu do zachodu (nocą księżyc wraca łukiem do rana), niebo wg pory, pigułka
/// „Zachód za …” / „Słońce wróci za …”. Odświeżane co 30 s; przy ograniczonym ruchu bez animacji pulsu.
struct DrogaSlonca: View {
    let wschod: Int
    let zachod: Int
    let fazaKsiezyca: Double
    @Environment(\.accessibilityReduceMotion) private var malyRuch

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { kontekst in
            scena(teraz: kontekst.date)
        }
        .frame(height: 118)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func scena(teraz: Date) -> some View {
        let k = Calendar(identifier: .gregorian)
        var kal = k; kal.timeZone = TimeZone(identifier: "Europe/Warsaw") ?? .current
        let c = kal.dateComponents([.hour, .minute], from: teraz)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let dzien = m >= wschod && m < zachod
        let swit = abs(m - wschod) < 40 || abs(m - zachod) < 40
        let t: Double = dzien ? Double(m - wschod) / Double(zachod - wschod)
            : Double(m >= zachod ? m - zachod : m + 1440 - zachod) / Double(1440 - (zachod - wschod))
        let ile = dzien ? zachod - m : (m >= zachod ? 1440 - m + wschod : wschod - m)
        let niebo: [Color] = dzien ? (swit ? [Color(hex: "#f6a15a"), Color(hex: "#ffd6a0")] : [Color(hex: "#3a86d0"), Color(hex: "#a9d4f5")])
            : (swit ? [Color(hex: "#2b2a5e"), Color(hex: "#c06a6a")] : [Color(hex: "#0b1230"), Color(hex: "#2a2f63")])
        return GeometryReader { g in
            let W = g.size.width, H = g.size.height
            // łuk: P0 (lewy dół) → P1 (szczyt) → P2 (prawy dół), krzywa Béziera 2. stopnia jak na stronie
            let p0 = CGPoint(x: W * 0.08, y: H * 0.86), p1 = CGPoint(x: W * 0.5, y: -H * 0.38), p2 = CGPoint(x: W * 0.92, y: H * 0.86)
            let x = (1 - t) * (1 - t) * p0.x + 2 * (1 - t) * t * p1.x + t * t * p2.x
            let y = (1 - t) * (1 - t) * p0.y + 2 * (1 - t) * t * p1.y + t * t * p2.y
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: niebo, startPoint: .top, endPoint: .bottom)
                Path { p in p.move(to: p0); p.addQuadCurve(to: p2, control: p1) }
                    .stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [4, 5]))
                // ziemia
                Path { p in
                    p.move(to: CGPoint(x: 0, y: H)); p.addLine(to: CGPoint(x: 0, y: H * 0.84))
                    p.addQuadCurve(to: CGPoint(x: W * 0.5, y: H * 0.86), control: CGPoint(x: W * 0.25, y: H * 0.78))
                    p.addQuadCurve(to: CGPoint(x: W, y: H * 0.83), control: CGPoint(x: W * 0.75, y: H * 0.93))
                    p.addLine(to: CGPoint(x: W, y: H)); p.closeSubpath()
                }
                .fill(LinearGradient(colors: dzien ? [Color(hex: "#ffffff"), Color(hex: "#dfe8f7")] : [Color(hex: "#8e99b5"), Color(hex: "#5d6886")],
                                     startPoint: .top, endPoint: .bottom))
                Group {
                    if dzien {
                        ZStack {
                            Circle().fill(Color(hex: "#ffcf3a").opacity(0.35)).frame(width: 46, height: 46)
                            Circle().fill(Color(hex: "#ffd34d")).frame(width: 26, height: 26)
                        }
                    } else {
                        ZStack {
                            Circle().fill(Color(hex: "#f4f1d0").opacity(0.18)).frame(width: 40, height: 40)
                            TarczaKsiezyca(faza: fazaKsiezyca).frame(width: 24, height: 24)
                        }
                    }
                }
                .position(x: x, y: y)
                .accessibilityHidden(true)
                Text(dzien ? NapisyPogody.t("app.wx.sunsetIn", "Zachód za {h} h {m} min", "Sunset in {h} h {m} min", "Захід через {h} год {m} хв", ["h": String(ile / 60), "m": String(ile % 60)])
                     : NapisyPogody.t("app.wx.sunBackIn", "Słońce wróci za {h} h {m} min", "Sun returns in {h} h {m} min", "Сонце повернеться через {h} год {m} хв", ["h": String(ile / 60), "m": String(ile % 60)]))
                    .czcionka(12, .bold).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color(red: 6 / 255, green: 12 / 255, blue: 26 / 255).opacity(0.6), in: Capsule())
                    .padding(10)
            }
            .animation(malyRuch ? nil : .easeInOut(duration: 1.2), value: t)
        }
    }
}

struct TarczaKsiezyca: View {
    let faza: Double

    static func faza(_ typ: String) -> Double {
        switch typ {
        case "new": return 0
        case "first": return 0.25
        case "full": return 0.5
        case "last": return 0.75
        default: return 0
        }
    }

    var body: some View {
        Canvas { ctx, s in
            let r = min(s.width, s.height) / 2 - 1
            let c = CGPoint(x: s.width / 2, y: s.height / 2)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(Color(hex: "#3b4559")))
            let p = faza - floor(faza)
            let t = cos(2 * .pi * p)
            let przybywa = p < 0.5
            var lit = Path()
            lit.move(to: CGPoint(x: c.x, y: c.y - r))
            // krawędź oświetlona: półokrąg z prawej (przybywa) albo z lewej (ubywa)
            lit.addArc(center: c, radius: r, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: !przybywa)
            // terminator: półelipsa od dołu do góry
            for i in 0...32 {
                let y = c.y + r - CGFloat(i) * 2 * r / 32
                let dy = (y - c.y) / r
                let szer = r * CGFloat(t) * sqrt(max(0, 1 - dy * dy))
                lit.addLine(to: CGPoint(x: przybywa ? c.x + szer : c.x - szer, y: y))
            }
            lit.closeSubpath()
            ctx.fill(lit, with: .color(Color(hex: "#f1e6bf")))
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(Barwy.ramka), lineWidth: 1)
        }
    }
}

/// Mapa Leszna i 7 gmin z warstwami (kolory liczy serwer) i kartą wybranego obszaru, jak na pogoda.tvml.pl.
struct MapaGmin: View {
    @EnvironmentObject private var m: Magazyn
    let mapa: SzczegolyPogody.Mapa
    let wygenerowano: Date?
    var szeroki = false
    @State private var warstwa = "temp"
    @State private var wybrany: String?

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
            KaruzelaPozioma {
                HStack(spacing: 8) {
                    ForEach(mapa.warstwy) { w in
                        Button { warstwa = w.id } label: {
                            Text(w.nazwa).czcionka(13, .semibold)
                                .padding(.horizontal, 12).frame(minHeight: 34)
                                .foregroundStyle(warstwa == w.id ? m.motyw.napisNaAkcencie : Barwy.tekst)
                                .background(warstwa == w.id ? m.motyw.akcent : Barwy.karta, in: Capsule())
                                .overlay(Capsule().stroke(warstwa == w.id ? Color.clear : Barwy.ramka))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(warstwa == w.id ? .isSelected : [])
                    }
                }
            }
            if szeroki {
                HStack(alignment: .top, spacing: 16) {
                    rysunek.frame(maxWidth: .infinity)
                    if let o = obszarWybrany { KartaObszaru(obszar: o).frame(width: 320) }
                }
            } else {
                rysunek
                if let o = obszarWybrany { KartaObszaru(obszar: o) }
            }
            legenda
        }
    }

    @ViewBuilder private var rysunek: some View {
        if let g = m.geometriaGmin {
            RysunekMapy(geometria: g, obszary: mapa.obszary, warstwa: warstwa, wybrany: obszarWybrany?.terc) { wybrany = $0 }
                .aspectRatio(g.szerokosc / g.wysokosc, contentMode: .fit)
                .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
        } else {
            // bez obrysów: lista obszarów z wartością warstwy
            VStack(spacing: 0) {
                ForEach(mapa.obszary) { o in
                    Button { wybrany = o.terc } label: {
                        HStack {
                            Circle().fill(o.kolory[warstwa] ?? Color(hex: "#c9d1dc")).frame(width: 12, height: 12)
                            Text(o.nazwa).czcionka(14, .semibold).foregroundStyle(Barwy.tekst)
                            Spacer()
                            Text(RysunekMapy.wartosc(o, warstwa)).czcionka(14, .bold).foregroundStyle(Barwy.tekst)
                        }
                        .padding(.vertical, 9)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    /// Legenda dla warstw z progami i kolorami (wiatr, opad, ostrzeżenia); temperatura ma kolory na mapie.
    @ViewBuilder private var legenda: some View {
        if let w = mapa.warstwy.first(where: { $0.id == warstwa }), !w.kolory.isEmpty {
            HStack(spacing: 10) {
                ForEach(Array(w.kolory.enumerated()), id: \.offset) { i, k in
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 3).fill(k).frame(width: 14, height: 14)
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Barwy.ramka))
                        Text(opisProgu(w, i)).czcionka(11).foregroundStyle(Barwy.slaby)
                    }
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func opisProgu(_ w: SzczegolyPogody.Warstwa, _ i: Int) -> String {
        if w.id == "warnings" { return i == 0 ? "0" : String(i) }
        guard !w.progi.isEmpty else { return "" }
        if i == 0 { return "< " + NapisyPogody.liczba(w.progi[0], w.progi[0] < 1 ? 1 : 0) }
        let p = w.progi[min(i - 1, w.progi.count - 1)]
        return "≥ " + NapisyPogody.liczba(p, p < 1 ? 1 : 0)
    }
}

/// Rysunek mapy: obszary wypełnione kolorem warstwy, obrys powiatu, nazwy i wartości; stuknięcie wybiera obszar.
struct RysunekMapy: View {
    let geometria: GeometriaGmin
    let obszary: [SzczegolyPogody.Obszar]
    let warstwa: String
    let wybrany: String?
    let wybierz: (String) -> Void

    static func wartosc(_ o: SzczegolyPogody.Obszar, _ warstwa: String) -> String {
        if o.brakDanych && warstwa != "warnings" { return "–" }
        switch warstwa {
        case "feels": return NapisyPogody.stopnie(o.odczuwalna, 0)
        case "wind": return NapisyPogody.liczba(o.wiatr, 0) + "/" + NapisyPogody.liczba(o.porywy, 0)
        case "precip": return NapisyPogody.liczba(o.opadDzis, 1) + " mm"
        case "tomorrow": return NapisyPogody.stopnie(o.jutroMin, 0) + "/" + NapisyPogody.stopnie(o.jutroMax, 0)
        case "warnings": return o.stopienOstrzezenia > 0 ? String(o.stopienOstrzezenia) : "–"
        default: return NapisyPogody.stopnie(o.temp, 1)
        }
    }

    var body: some View {
        GeometryReader { g in
            let skala = min(g.size.width / geometria.szerokosc, g.size.height / geometria.wysokosc)
            let przes = CGPoint(x: (g.size.width - geometria.szerokosc * skala) / 2, y: (g.size.height - geometria.wysokosc * skala) / 2)
            let t = CGAffineTransform(translationX: przes.x, y: przes.y).scaledBy(x: skala, y: skala)
            Canvas { ctx, _ in
                if let powiat = geometria.ksztalty["3013"] {
                    ctx.stroke(powiat.applying(t), with: .color(Barwy.slaby.opacity(0.6)), lineWidth: 1.5)
                }
                for o in obszary {
                    guard let p = geometria.ksztalty[o.terc]?.applying(t) else { continue }
                    ctx.fill(p, with: .color(o.kolory[warstwa] ?? Color(hex: "#c9d1dc")))
                    ctx.stroke(p, with: .color(.white.opacity(0.9)), lineWidth: 1)
                }
                if let w = wybrany, let p = geometria.ksztalty[w]?.applying(t) {
                    ctx.stroke(p, with: .color(Color(hex: "#0b1830")), lineWidth: 2.5)
                }
                // napis Leszna (najmniejszy obszar w środku) i odsuwanie od niego zbyt bliskich napisów gmin
                let leszno = geometria.srodki["3063011"].map { $0.applying(t) }
                let odstep: CGFloat = 64
                for o in obszary {
                    guard let p = geometria.ksztalty[o.terc]?.applying(t) else { continue }
                    let r = p.boundingRect
                    var srodek = geometria.srodki[o.terc].map { $0.applying(t) } ?? CGPoint(x: r.midX, y: r.midY)
                    if o.terc != "3063011", let l = leszno {
                        let dx = srodek.x - l.x, dy = srodek.y - l.y
                        let dl = max(sqrt(dx * dx + dy * dy), 1)
                        var krok: CGFloat = 0
                        while dl + krok < odstep && krok < odstep {
                            let nowy = CGPoint(x: l.x + dx / dl * (dl + krok + 4), y: l.y + dy / dl * (dl + krok + 4))
                            guard p.contains(nowy) else { break }
                            srodek = nowy
                            krok += 4
                        }
                    }
                    let male = r.width < 70
                    ctx.draw(Text(o.nazwa).font(.system(size: male ? 10 : 11, weight: .semibold)).foregroundStyle(Color(hex: "#0b1830")),
                             at: CGPoint(x: srodek.x, y: srodek.y - 8))
                    ctx.draw(Text(RysunekMapy.wartosc(o, warstwa)).font(.system(size: male ? 12 : 14, weight: .bold)).foregroundStyle(Color(hex: "#0b1830")),
                             at: CGPoint(x: srodek.x, y: srodek.y + 8))
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { e in
                // od najmniejszego obszaru (Leszno leży w środku gmin)
                let trafione = obszary.compactMap { o -> (String, CGFloat)? in
                    guard let p = geometria.ksztalty[o.terc]?.applying(t), p.contains(e.location) else { return nil }
                    return (o.terc, p.boundingRect.width * p.boundingRect.height)
                }.min { $0.1 < $1.1 }
                if let tr = trafione { wybierz(tr.0) }
            })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(obszary.map { $0.nazwa + " " + RysunekMapy.wartosc($0, warstwa) }.joined(separator: ", "))
        }
    }
}

/// Karta wybranego obszaru mapy: skąd pomiar, temperatura, opis, odczuwalna, wiatr i porywy, opad dziś, jutro.
struct KartaObszaru: View {
    let obszar: SzczegolyPogody.Obszar

    private var zrodlo: String {
        let godz = obszar.pomiar.map { " · " + NapisyPogody.godzina($0) } ?? ""
        switch obszar.zrodlo {
        case "stacja": return NapisyPogody.t("app.wx.fromStation", "pomiar: stacja w Lesznie", "measured: Leszno station", "вимірювання: станція в Лешні") + godz
        case "imgw": return NapisyPogody.t("app.wx.fromImgw", "pomiar: IMGW", "measured: IMGW", "вимірювання: IMGW") + godz
        default: return NapisyPogody.t("app.wx.fromModel", "prognoza: Meteo TVML", "forecast: Meteo TVML", "прогноз: Meteo TVML") + godz
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(obszar.nazwa).font(Czcionka.naglowek(20)).foregroundStyle(Barwy.tekst)
            if obszar.brakDanych {
                Text(NapisyPogody.brakDanych).czcionka(14).foregroundStyle(Barwy.slaby)
            } else {
                Text(zrodlo).czcionka(12).foregroundStyle(Barwy.slaby)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(NapisyPogody.stopnieC(obszar.temp)).czcionka(30, .heavy).foregroundStyle(Barwy.tekst)
                    Text(obszar.opis).czcionka(14, .semibold).foregroundStyle(Barwy.tekst)
                }
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow {
                        etykieta(Napisy.t("app.feelsLike", "Odczuwalna"))
                        wartosc(NapisyPogody.stopnieC(obszar.odczuwalna))
                    }
                    GridRow {
                        etykieta(NapisyPogody.t("app.wx.windGusts", "Wiatr / porywy", "Wind / gusts", "Вітер / пориви"))
                        wartosc(NapisyPogody.liczba(obszar.wiatr, 0) + " / " + NapisyPogody.liczba(obszar.porywy, 0) + " km/h")
                    }
                    GridRow {
                        etykieta(NapisyPogody.t("app.wx.precipToday", "Opad dziś", "Precipitation today", "Опади сьогодні"))
                        wartosc(NapisyPogody.liczba(obszar.opadDzis, 1) + " mm")
                    }
                    GridRow {
                        etykieta(NapisyPogody.t("app.wx.tomorrow", "Jutro", "Tomorrow", "Завтра"))
                        wartosc(NapisyPogody.stopnie(obszar.jutroMin, 0) + " / " + NapisyPogody.stopnie(obszar.jutroMax, 0))
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
        .accessibilityElement(children: .combine)
    }

    private func etykieta(_ s: String) -> some View { Text(s).czcionka(13).foregroundStyle(Barwy.slaby) }
    private func wartosc(_ s: String) -> some View { Text(s).czcionka(14, .bold).foregroundStyle(Barwy.tekst) }
}

/// Zakładki pod mapą: Prognoza 48 h, 14 dni, Prognozy, Pomiary na żywo, Źródła danych (kolejność jak na stronie).
struct ZakladkiPogody<CzternascieDni: View>: View {
    @EnvironmentObject private var m: Magazyn
    let szczegoly: SzczegolyPogody
    var szeroki = false
    @ViewBuilder var czternascieDni: CzternascieDni
    @State private var wybrana = UserDefaults.standard.string(forKey: "zakladka-pogody") ?? "48h"

    struct Zakladka: Identifiable { let id: String; let nazwa: String }

    private var zakladki: [Zakladka] {
        [Zakladka(id: "48h", nazwa: NapisyPogody.t("app.wx.tab48", "Prognoza 48 h", "48-hour forecast", "Прогноз на 48 год")),
         Zakladka(id: "14", nazwa: NapisyPogody.t("app.wx.tab14", "14 dni", "14 days", "14 днів")),
         Zakladka(id: "prognozy", nazwa: NapisyPogody.t("app.wx.tabForecasts", "Prognozy", "Forecasts", "Прогнози")),
         Zakladka(id: "pomiary", nazwa: NapisyPogody.t("app.wx.tabStations", "Pomiary na żywo", "Live measurements", "Вимірювання наживо")),
         Zakladka(id: "zrodla", nazwa: NapisyPogody.t("app.wx.tabSources", "Źródła danych", "Data sources", "Джерела даних"))]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            KaruzelaPozioma {
                HStack(spacing: 8) {
                    ForEach(zakladki) { z in
                        let id = z.id
                        Button { wybrana = id } label: {
                            Text(z.nazwa).czcionka(14, .semibold)
                                .padding(.horizontal, 14).frame(minHeight: 38)
                                .foregroundStyle(wybrana == id ? m.motyw.napisNaAkcencie : Barwy.tekst)
                                .background(wybrana == id ? m.motyw.akcent : Barwy.karta, in: Capsule())
                                .overlay(Capsule().stroke(wybrana == id ? Color.clear : Barwy.ramka))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(wybrana == id ? [.isSelected, .isButton] : .isButton)
                    }
                }
            }
            switch wybrana {
            case "14": czternascieDni
            case "prognozy": PrognozyKasi(teksty: szczegoly.teksty, nagrania: szczegoly.nagrania, szeroki: szeroki)
            case "pomiary": PomiaryNaZywo(stacje: szczegoly.stacje, dostepne: szczegoly.dostepneStacje, szeroki: szeroki)
            case "zrodla": ZrodlaDanych(zrodla: szczegoly.zrodla)
            default: Prognoza48h(godziny: szczegoly.godziny)
            }
        }
    }
}

/// 48 godzin od bieżącej: kolumny z godziną, ikoną, temperaturą, opadem i wiatrem z porywami, podzielone na dni.
struct Prognoza48h: View {
    let godziny: [SzczegolyPogody.GodzinaPogody]

    struct DzienGodzin: Identifiable { let id: String; var godziny: [SzczegolyPogody.GodzinaPogody] }

    private var dni: [DzienGodzin] {
        var wynik: [DzienGodzin] = []
        var kal = Calendar(identifier: .gregorian)
        kal.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        for g in godziny {
            let klucz = g.czas.map { kal.startOfDay(for: $0) }.map { NapisyPogody.dzien($0, "EEEE d MMM") } ?? ""
            if wynik.last?.id == klucz { wynik[wynik.count - 1].godziny.append(g) } else { wynik.append(DzienGodzin(id: klucz, godziny: [g])) }
        }
        return wynik
    }

    var body: some View {
        if godziny.isEmpty {
            Text(NapisyPogody.brakDanych).czcionka(14).foregroundStyle(Barwy.slaby)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 18) {
                    ForEach(dni) { d in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(d.id).czcionka(13, .bold).foregroundStyle(Barwy.tekst)
                            HStack(alignment: .top, spacing: 6) {
                                ForEach(d.godziny) { g in kolumna(g) }
                            }
                        }
                    }
                }
                .padding(14)
            }
            .fixedSize(horizontal: false, vertical: true)
            // miękkie wygaszenie przy prawej krawędzi zamiast uciętej kolumny (Karol 12.12) — widać, że da się przewinąć
            .overlay(alignment: .trailing) {
                LinearGradient(colors: [Barwy.karta.opacity(0), Barwy.karta], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 34).allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
            Text(NapisyPogody.t("app.wx.legend48", "temperatura · opad (mm, % szans) · wiatr km/h, porywy „do”",
                                "temperature · precipitation (mm, % chance) · wind km/h, gusts “up to”",
                                "температура · опади (мм, % імовірності) · вітер км/год, пориви «до»"))
                .czcionka(11).foregroundStyle(Barwy.slaby)
        }
    }

    private func kolumna(_ g: SzczegolyPogody.GodzinaPogody) -> some View {
        let noc = g.stan.contains("night")
        return VStack(spacing: 4) {
            Text(NapisyPogody.godzina(g.czas)).czcionka(12, .semibold).foregroundStyle(Barwy.tekst)
            IkonaRysowana(stan: NocPogody.bezNocy(g.stan), noc: noc)
                .frame(width: 28, height: 28).accessibilityHidden(true)
            Text(NapisyPogody.stopnie(g.temp, 0)).czcionka(14, .bold).foregroundStyle(Barwy.tekst)
            Group {
                if let mm = g.opadMm, mm > 0 {
                    Text(NapisyPogody.liczba(mm, 1)).czcionka(11, .semibold).foregroundStyle(Barwy.link)
                } else if let s = g.szansaOpadu, s > 0 {
                    Text("\(s)%").czcionka(11, .semibold).foregroundStyle(Barwy.link)
                } else {
                    Text(" ").czcionka(11)
                }
            }
            Text(NapisyPogody.liczba(g.wiatr, 0)).czcionka(12, .semibold).foregroundStyle(Barwy.tekst)
            Text(g.porywy.map { NapisyPogody.t("app.wx.gustUpTo", "do {n}", "to {n}", "до {n}", ["n": NapisyPogody.liczba($0, 0)]) } ?? " ")
                .czcionka(10).foregroundStyle(Barwy.slaby)
        }
        .frame(width: 46)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(NapisyPogody.godzina(g.czas) + ", " + g.opis + ", " + NapisyPogody.stopnie(g.temp, 0))
    }
}

/// Pomiary na żywo ze stacji (baza pomiarów TVML): stacja TVML, IMGW i prywatne (położenie przybliżone).
struct PomiaryNaZywo: View {
    let stacje: [SzczegolyPogody.Stacja]
    let dostepne: Bool
    var szeroki = false

    var body: some View {
        if stacje.isEmpty {
            Text(NapisyPogody.brakDanych).czcionka(14).foregroundStyle(Barwy.slaby)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: szeroki ? 2 : 1), spacing: 12) {
                ForEach(stacje) { s in KartaStacji(stacja: s) }
            }
        }
    }
}

struct KartaStacji: View {
    let stacja: SzczegolyPogody.Stacja

    private var rodzaj: String {
        switch stacja.rodzaj {
        case "tvml": return NapisyPogody.t("app.wx.kindTvml", "Stacja TVML", "TVML station", "Станція TVML")
        case "imgw": return "IMGW"
        default: return NapisyPogody.t("app.wx.kindPrivate", "Stacja prywatna, położenie przybliżone", "Private station, approximate location", "Приватна станція, приблизне розташування")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(stacja.nazwa).czcionka(16, .bold).foregroundStyle(Barwy.tekst)
                Text(rodzaj + (stacja.miejsce.isEmpty ? "" : " · " + stacja.miejsce)).czcionka(12).foregroundStyle(Barwy.slaby)
                if let min = stacja.minutTemu, !stacja.brakDanych {
                    Text(NapisyPogody.godzina(stacja.pomiar) + " · " + NapisyPogody.t("app.wx.minAgo", "{n} min temu", "{n} min ago", "{n} хв тому", ["n": String(min)]))
                        .czcionka(12).foregroundStyle(Barwy.slaby)
                }
            }
            if stacja.brakDanych {
                Text(NapisyPogody.brakDanych).czcionka(14).foregroundStyle(Barwy.slaby)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    wiersz(NapisyPogody.t("app.wx.temperature", "Temperatura", "Temperature", "Температура"), NapisyPogody.stopnieC(stacja.temp),
                           Napisy.t("app.feelsLike", "Odczuwalna"), NapisyPogody.stopnieC(stacja.odczuwalna))
                    wiersz(Napisy.t("app.humidity", "Wilgotność"), stacja.wilgotnosc.map { "\(Int($0.rounded()))%" } ?? "–",
                           NapisyPogody.t("app.wx.dewPoint", "Punkt rosy", "Dew point", "Точка роси"), NapisyPogody.stopnieC(stacja.punktRosy))
                    wiersz(Napisy.t("app.pressure", "Ciśnienie"), stacja.cisnienie.map { NapisyPogody.liczba($0, 1) + " hPa" } ?? "–",
                           NapisyPogody.t("app.wx.windGusts", "Wiatr / porywy", "Wind / gusts", "Вітер / пориви"),
                           NapisyPogody.liczba(stacja.wiatr, 0) + " / " + NapisyPogody.liczba(stacja.porywy, 0) + " km/h")
                    wiersz(NapisyPogody.t("app.wx.precipToday", "Opad dziś", "Precipitation today", "Опади сьогодні"), stacja.opadDzien.map { NapisyPogody.liczba($0, 1) + " mm" } ?? "–",
                           "UV", NapisyPogody.liczba(stacja.uv, 0))
                }
            }
            if !stacja.podpis.isEmpty {
                Text(NapisyPogody.t("app.wx.source", "Źródło: {s}", "Source: {s}", "Джерело: {s}", ["s": stacja.podpis])).czcionka(11).foregroundStyle(Barwy.slaby)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
        .accessibilityElement(children: .combine)
    }

    private func wiersz(_ a: String, _ wa: String, _ b: String, _ wb: String) -> some View {
        GridRow {
            Text(a).czcionka(12).foregroundStyle(Barwy.slaby)
            Text(wa).czcionka(14, .bold).foregroundStyle(Barwy.tekst)
            Text(b).czcionka(12).foregroundStyle(Barwy.slaby)
            Text(wb).czcionka(14, .bold).foregroundStyle(Barwy.tekst)
        }
    }
}

/// Prognozy Kasi: teksty (tylko gdy są) i nagrania, a na końcu archiwum według roku i miesiąca.
struct PrognozyKasi: View {
    let teksty: [SzczegolyPogody.TekstPrognozy]
    let nagrania: [SzczegolyPogody.NagraniePrognozy]
    var szeroki = false
    @State private var archiwum = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(teksty) { t in KartaTekstuPrognozy(tekst: t) }
            if !nagrania.isEmpty {
                Text(NapisyPogody.t("app.wx.videos", "Nagrania prognoz", "Forecast videos", "Відео прогнозів"))
                    .font(Czcionka.naglowek(18)).foregroundStyle(Barwy.tekst).padding(.top, teksty.isEmpty ? 0 : 6)
                ListaNagran(nagrania: nagrania, szeroki: szeroki)
            }
            if teksty.isEmpty && nagrania.isEmpty {
                Text(NapisyPogody.t("app.wx.noForecasts", "Brak prognoz.", "No forecasts.", "Прогнозів немає.")).czcionka(14).foregroundStyle(Barwy.slaby)
            }
            Button { archiwum = true } label: {
                Label(NapisyPogody.t("app.wx.archive", "Archiwum prognoz", "Forecast archive", "Архів прогнозів"), systemImage: "calendar")
                    .czcionka(15, .semibold)
                    .padding(.horizontal, 16).frame(minHeight: 44)
                    .overlay(Capsule().stroke(Barwy.ramka))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Barwy.link)
        }
        .sheet(isPresented: $archiwum) { ArchiwumPrognozWidok() }
    }
}

struct KartaTekstuPrognozy: View {
    let tekst: SzczegolyPogody.TekstPrognozy

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tekst.nazwaRodzaju.uppercased(with: Jezyk.locale())).czcionka(11, .bold).kerning(0.6).foregroundStyle(Barwy.slaby)
            if !tekst.tytul.isEmpty { Text(tekst.tytul).font(Czcionka.naglowek(18)).foregroundStyle(Barwy.tekst) }
            Text(tekst.tekst + (!tekst.przetlumaczony && !Jezyk.polski ? " (" + NapisyPogody.poPolsku + ")" : ""))
                .czcionka(15).foregroundStyle(Barwy.tekst).lineSpacing(4)
                .environment(\.locale, Locale(identifier: "pl_PL"))
            Text([tekst.autor, NapisyPogody.dzienIGodzina(tekst.opublikowano)].filter { !$0.isEmpty }.joined(separator: " · "))
                .czcionka(12).foregroundStyle(Barwy.slaby)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
    }
}

/// Nagrania prognoz: plik wideo (odtwarzacz systemu) albo YouTube (nasz odtwarzacz).
/// Najnowsze duże z obrazkiem, starsze jako małe podglądy w liście (Karol 10.12: „mogłyby być obrazki i mniejsze jako podgląd”).
/// Pliki mp4 nie mają miniatury z serwera, więc obrazek to klatka z filmu (MiniaturaNagrania).
struct ListaNagran: View {
    let nagrania: [SzczegolyPogody.NagraniePrognozy]
    var szeroki = false
    @State private var plik: URL?
    @State private var youtube: String?

    private func odtworz(_ n: SzczegolyPogody.NagraniePrognozy) {
        if let y = n.youtube { youtube = y } else { plik = n.plik }
    }

    private func etykietaDnia(_ n: SzczegolyPogody.NagraniePrognozy) -> String {
        let d = NapisyPogody.dataDnia(n.data)
        var k = Calendar(identifier: .gregorian); k.timeZone = TimeZone(identifier: "Europe/Warsaw") ?? .current
        if let d, k.isDateInToday(d) { return NapisyPogody.t("app.wx.today", "Dzisiaj", "Today", "Сьогодні") }
        if let d, k.isDateInYesterday(d) { return NapisyPogody.t("app.wx.yesterday", "Wczoraj", "Yesterday", "Вчора") }
        return NapisyPogody.dzien(d, "EEEE d MMMM yyyy")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let n = nagrania.first {
                Button { odtworz(n) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        MiniaturaNagrania(nagranie: n, duzaIkona: true)
                            .aspectRatio(16 / 9, contentMode: .fit).frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        Text(etykietaDnia(n)).czcionka(12, .semibold).foregroundStyle(Barwy.slaby)
                        Text(n.tytul).czcionka(15, .bold).foregroundStyle(Barwy.tekst).multilineTextAlignment(.leading)
                        if !n.notka.isEmpty {
                            Text(n.notka).czcionka(13).foregroundStyle(Barwy.slaby).lineLimit(3).multilineTextAlignment(.leading)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Napisy.t("app.videoItem", "Film") + ": " + n.tytul)
            }
            if nagrania.count > 1 {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: szeroki ? 2 : 1), spacing: 10) {
                    ForEach(nagrania.dropFirst()) { n in
                        Button { odtworz(n) } label: {
                            HStack(alignment: .top, spacing: 12) {
                                MiniaturaNagrania(nagranie: n, duzaIkona: false)
                                    .frame(width: 128, height: 72)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(etykietaDnia(n)).czcionka(12, .semibold).foregroundStyle(Barwy.slaby)
                                    Text(n.tytul).czcionka(14, .bold).foregroundStyle(Barwy.tekst)
                                        .lineLimit(3).multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(8)
                            .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Napisy.t("app.videoItem", "Film") + ": " + n.tytul)
                    }
                }
            }
        }
        .fullScreenCover(item: Binding(get: { plik.map { PlikWideo(adres: $0) } }, set: { plik = $0?.adres })) { p in
            OdtwarzaczPliku(adres: p.adres)
        }
        .fullScreenCover(item: Binding(get: { youtube.map { FilmId(id: $0) } }, set: { youtube = $0?.id })) { f in
            Odtwarzacz(adres: URL(string: "https://www.youtube-nocookie.com/embed/\(f.id)?playsinline=1&rel=0")!)
        }
    }
}

/// Obrazek nagrania: miniatura z serwera (YouTube), a dla pliku mp4 klatka z 3. sekundy filmu, z długością w rogu.
/// Klatki i długości pamiętane w pamięci aplikacji (bez ponownego pobierania przy przewijaniu).
struct MiniaturaNagrania: View {
    let nagranie: SzczegolyPogody.NagraniePrognozy
    let duzaIkona: Bool
    @State private var klatka: UIImage?
    @State private var dlugosc: String?

    private static let pamiec = NSCache<NSURL, UIImage>()
    private static var dlugosci: [URL: String] = [:]

    var body: some View {
        ZStack {
            Color(hex: "#1c2840")
            if let u = nagranie.miniatura {
                Obraz(url: u)
            } else if let klatka {
                Image(uiImage: klatka).resizable().scaledToFill()
            } else {
                Image(systemName: "cloud.sun.fill").font(.system(size: duzaIkona ? 34 : 20)).foregroundStyle(.white.opacity(0.25))
            }
            Image(systemName: "play.fill").font(.system(size: duzaIkona ? 18 : 12)).foregroundStyle(.white)
                .frame(width: duzaIkona ? 44 : 30, height: duzaIkona ? 44 : 30).background(.black.opacity(0.55), in: Circle())
        }
        .overlay(alignment: .bottomTrailing) {
            if let dlugosc {
                Text(dlugosc).czcionka(11, .bold).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 5))
                    .padding(6)
            }
        }
        .clipped()
        .accessibilityHidden(true)
        .task(id: nagranie.id) { await wczytaj() }
    }

    private func wczytaj() async {
        guard nagranie.miniatura == nil, let u = nagranie.plik else { return }
        if let z = Self.pamiec.object(forKey: u as NSURL) { klatka = z }
        if let d = Self.dlugosci[u] { dlugosc = d }
        if klatka != nil && dlugosc != nil { return }
        let a = AVURLAsset(url: u)
        var sekundy = 0.0
        if let t = try? await a.load(.duration), t.isNumeric, t.seconds > 0 { sekundy = t.seconds }
        if dlugosc == nil, sekundy > 0 {
            let s = Int(sekundy.rounded())
            let napis = String(format: "%d:%02d", s / 60, s % 60)
            Self.dlugosci[u] = napis
            dlugosc = napis
        }
        if klatka == nil {
            let g = AVAssetImageGenerator(asset: a)
            g.appliesPreferredTrackTransform = true
            g.maximumSize = CGSize(width: 640, height: 360)
            // klatka ze środka filmu (~40%), gdzie jest już prognoza, a nie wspólne niebo z początku
            let chwila = sekundy > 0 ? sekundy * 0.4 : 3
            if let wynik = try? await g.image(at: CMTime(seconds: chwila, preferredTimescale: 600)) {
                let obraz = UIImage(cgImage: wynik.image)
                Self.pamiec.setObject(obraz, forKey: u as NSURL)
                klatka = obraz
            }
        }
    }
}

struct PlikWideo: Identifiable { let adres: URL; var id: String { adres.absoluteString } }

/// Nagranie prognozy z pliku (mp4 na tvml.pl) w odtwarzaczu systemu, z przyciskiem zamknięcia.
/// TVML 2.10: poziomo = film na iPhonie od razu w poziomie, jak filmy z YouTube („Tydzień w regionie”).
struct OdtwarzaczPliku: View {
    @Environment(\.dismiss) private var zamknij
    let adres: URL
    var poziomo = false
    @State private var gracz: AVPlayer?
    /// kółko, dopóki film się wczytuje (wcześniej był sam czarny ekran), i napis, gdy pliku nie da się odtworzyć
    /// (TVML 2.10.1, razem z Androidem)
    @State private var laduje = true
    @State private var blad = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if let gracz { VideoPlayer(player: gracz).ignoresSafeArea() }
            if blad {
                Text(NapisyPogody.t("app.video.error", "Nie udało się wczytać filmu. Spróbuj ponownie później.",
                                    "The video could not be loaded. Please try again later.",
                                    "Не вдалося завантажити відео. Спробуйте пізніше."))
                    .czcionka(15, .semibold).foregroundStyle(.white).multilineTextAlignment(.center).padding(32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if laduje {
                ProgressView().controlSize(.large).tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
            }
            Button { zamknij() } label: {
                Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44).background(.black.opacity(0.55), in: Circle())
            }
            .padding(16)
            .accessibilityLabel(Napisy.t("app.done", "Gotowe"))
        }
        .onAppear {
            if poziomo { Orientacja.ustaw(.landscape) }
            // dźwięk filmu także przy przełączniku wyciszenia (jak w odtwarzaczu YouTube)
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            let g = AVPlayer(url: adres)
            gracz = g
            g.play()
        }
        .task(id: gracz == nil) {
            // do pierwszej klatki kółko; dalej (pauza, doczytywanie) pokazuje już odtwarzacz systemu
            guard let g = gracz else { return }
            while !Task.isCancelled && laduje && !blad {
                let pozycja = g.currentItem
                if pozycja?.status == .failed {
                    blad = true
                } else if g.timeControlStatus == .playing || (pozycja?.status == .readyToPlay && g.timeControlStatus == .paused) {
                    laduje = false
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
        .onDisappear {
            gracz?.pause()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            if poziomo { Orientacja.ustaw(.portrait) }
        }
    }
}

/// Archiwum prognoz Kasi: filtr miesięcy (tylko z danymi) i treści wybranego miesiąca.
struct ArchiwumPrognozWidok: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.dismiss) private var zamknij
    @State private var archiwum: ArchiwumPrognoz?
    @State private var miesiace: [ArchiwumPrognoz.Miesiac] = []
    @State private var wybrany: ArchiwumPrognoz.Miesiac?
    @State private var laduje = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !miesiace.isEmpty {
                        KaruzelaPozioma {
                            HStack(spacing: 8) {
                                ForEach(miesiace) { mc in
                                    Button { Task { await wczytaj(mc) } } label: {
                                        Text(nazwa(mc)).czcionka(13, .semibold)
                                            .padding(.horizontal, 12).frame(minHeight: 34)
                                            .foregroundStyle(wybrany == mc ? m.motyw.napisNaAkcencie : Barwy.tekst)
                                            .background(wybrany == mc ? m.motyw.akcent : Barwy.karta, in: Capsule())
                                            .overlay(Capsule().stroke(wybrany == mc ? Color.clear : Barwy.ramka))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    if laduje {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                    } else if let a = archiwum, !(a.teksty.isEmpty && a.nagrania.isEmpty) {
                        ForEach(a.teksty) { t in KartaTekstuPrognozy(tekst: t) }
                        ListaNagran(nagrania: a.nagrania)
                    } else {
                        Text(NapisyPogody.t("app.wx.noForecastsMonth", "Brak prognoz w tym miesiącu.", "No forecasts this month.", "Цього місяця прогнозів немає."))
                            .czcionka(14).foregroundStyle(Barwy.slaby)
                    }
                }
                .padding(16)
            }
            .background(Barwy.tlo)
            .navigationTitle(NapisyPogody.t("app.wx.archive", "Archiwum prognoz", "Forecast archive", "Архів прогнозів"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(Napisy.t("app.done", "Gotowe")) { zamknij() } } }
            .task {
                let a = await m.archiwumPrognoz(nil)
                miesiace = a?.miesiace ?? []
                if let pierwszy = miesiace.first { await wczytaj(pierwszy) } else { archiwum = a; laduje = false }
            }
        }
    }

    private func wczytaj(_ mc: ArchiwumPrognoz.Miesiac) async {
        wybrany = mc
        laduje = true
        archiwum = await m.archiwumPrognoz(mc)
        laduje = false
    }

    private func nazwa(_ mc: ArchiwumPrognoz.Miesiac) -> String {
        var c = DateComponents()
        c.year = mc.rok; c.month = mc.miesiac; c.day = 1
        let d = Calendar(identifier: .gregorian).date(from: c)
        return NapisyPogody.dzien(d, "LLLL yyyy")
    }
}

/// Źródła danych (jak na dole pogoda.tvml.pl), z podpisem © OpenStreetMap dla granic gmin.
struct ZrodlaDanych: View {
    let zrodla: [SzczegolyPogody.Zrodlo]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(zrodla.enumerated()), id: \.element.id) { i, z in
                Group {
                    if let u = z.adres {
                        Link(destination: u) { wiersz(z, link: true) }
                    } else {
                        wiersz(z, link: false)
                    }
                }
                .overlay(alignment: .bottom) { if i < zrodla.count - 1 { Barwy.ramka.frame(height: 1) } }
            }
        }
        .padding(.horizontal, 14)
        .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
    }

    private func wiersz(_ z: SzczegolyPogody.Zrodlo, link: Bool) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(z.nazwa).czcionka(14, .semibold).foregroundStyle(Barwy.tekst).multilineTextAlignment(.leading)
                if let h = z.adres?.host { Text(h).czcionka(12).foregroundStyle(Barwy.slaby) }
            }
            Spacer(minLength: 0)
            if link { Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Barwy.slaby) }
        }
        .padding(.vertical, 11)
    }
}

// MARK: - TVML 2.7: pasek ostrzeżeń IMGW na Starcie

/// Pasek nad pogodą na Starcie (API 1.14.0, docs/aplikacje-2-7-api.md; Karol 5.12.2026: „Wdrażaj”): najważniejsze aktywne
/// ostrzeżenie IMGW w kolorze stopnia (tło, bez pasków bocznych), „+n” przy kolejnych; stuknięcie otwiera pogodę na ostrzeżeniach.
/// Bez wyłącznika homeWarnings, bez danych albo po wygaśnięciu (`to` minęło) — nic.
struct PasekOstrzezen: View {
    @EnvironmentObject private var m: Magazyn

    var body: some View {
        if m.ostrzezeniaNaStarcie, let lista = m.szczegolyPogody?.ostrzezenia, !lista.isEmpty {
        // co minutę: pasek znika, gdy ostrzeżenie wygaśnie (np. po powrocie z tła), bez czekania na odświeżenie
        TimelineView(.periodic(from: .now, by: 60)) { kontekst in
            let aktywne = lista.filter { ($0.doKiedy ?? .distantFuture) > kontekst.date }
            if let o = aktywne.first {
                Button {
                    m.przewinPogode = "ostrzezenia"
                    m.pokaz(.pogoda)
                } label: {
                    tresc(o, wiecej: aktywne.count - 1, teraz: kontekst.date)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(opis(o, wiecej: aktywne.count - 1, teraz: kontekst.date))
                .accessibilityAddTraits(.isButton)
            }
        }
        }
    }

    /// Kolor napisów na tle stopnia: ciemny na żółtym i pomarańczowym, biały na czerwonym (3. stopień).
    private func napis(_ o: SzczegolyPogody.Ostrzezenie) -> Color {
        o.stopien >= 3 ? .white : Color(hex: "#1a1300")
    }

    private func tresc(_ o: SzczegolyPogody.Ostrzezenie, wiecej: Int, teraz: Date) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 22, weight: .semibold))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(tytul(wiecej) + " · " + Napisy.t("app.homeWarning.level", "Stopień {level}").replacingOccurrences(of: "{level}", with: String(o.stopien)))
                    .czcionka(12, .heavy).kerning(0.4)
                Text(zdarzenie(o) + " · " + doKiedy(o, teraz: teraz))
                    .czcionka(15, .bold)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            if wiecej > 0 {
                Text(Napisy.t("app.homeWarning.more", "+{n}").replacingOccurrences(of: "{n}", with: String(wiecej)))
                    .czcionka(14, .heavy)
                    .padding(.horizontal, 9).frame(minHeight: 28)
                    .overlay(Capsule().stroke(napis(o).opacity(0.55), lineWidth: 1.5))
            }
            Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).accessibilityHidden(true)
        }
        .foregroundStyle(napis(o))
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(o.kolor, in: RoundedRectangle(cornerRadius: 14))
    }

    private func tytul(_ wiecej: Int) -> String {
        wiecej > 0 ? Napisy.t("app.homeWarning.titleMany", "Ostrzeżenia IMGW") : Napisy.t("app.homeWarning.title", "Ostrzeżenie IMGW")
    }

    /// Zdarzenie jest tylko po polsku (translated false): w en / uk z dopiskiem „po polsku”.
    private func zdarzenie(_ o: SzczegolyPogody.Ostrzezenie) -> String {
        o.zdarzenie + (!o.przetlumaczone && !Jezyk.polski ? " (" + NapisyPogody.poPolsku + ")" : "")
    }

    /// „do 22:00”, a gdy koniec jest innego dnia — „do 5.12, 22:00” (kontrakt 2.7, punkt 2).
    private func doKiedy(_ o: SzczegolyPogody.Ostrzezenie, teraz: Date) -> String {
        guard let d = o.doKiedy else { return "" }
        var kal = Calendar(identifier: .gregorian)
        kal.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        let czas: String
        if kal.isDate(d, inSameDayAs: teraz) {
            czas = NapisyPogody.godzina(d)
        } else {
            let c = kal.dateComponents([.day, .month], from: d)
            czas = "\(c.day ?? 0).\(String(format: "%02d", c.month ?? 0)), " + NapisyPogody.godzina(d)
        }
        return Napisy.t("app.homeWarning.until", "do {time}").replacingOccurrences(of: "{time}", with: czas)
    }

    private func opis(_ o: SzczegolyPogody.Ostrzezenie, wiecej: Int, teraz: Date) -> String {
        var s = tytul(wiecej) + ", " + Napisy.t("app.homeWarning.level", "Stopień {level}").replacingOccurrences(of: "{level}", with: String(o.stopien))
            + ", " + zdarzenie(o) + ", " + doKiedy(o, teraz: teraz)
        if wiecej > 0 { s += ", " + Napisy.t("app.homeWarning.more", "+{n}").replacingOccurrences(of: "{n}", with: String(wiecej)) }
        return s
    }
}

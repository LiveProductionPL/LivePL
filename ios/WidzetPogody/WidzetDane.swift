import Foundation

/// TVML 2.8: widżety pogody na ekranie głównym i ekranie blokady (Karol 12.12.2026: „to ma być bardziej jako widget
/// w Apple a nie aplikacja”, „to tak robimy”, „wydaj produkcyjną wersję”; projekt: Figma 0ySo08t1v0k4LcHXCXitIe).
/// Ten plik i WidzetWidoki.swift są w rozszerzeniu TVMLWidzety i w aplikacji (karta o widżecie na zakładce Pogoda).
/// Dane z /api/v1/weather/details: teraz i 5 dni z map.areas (Leszno: stacja TVML, gminy: Meteo TVML), godziny
/// z areas[].hourly, gdy serwer je poda, inaczej z hourly48; ostrzeżenia IMGW dla powiatu wybranego miejsca.

enum WzJezyk {
    /// Jak w aplikacji (Jezyk): ukraiński i angielski w telefonie, każdy inny język to polski.
    static var telefonu: String {
        let p = (Locale.preferredLanguages.first ?? "pl").lowercased()
        if p.hasPrefix("uk") { return "uk" }
        if p.hasPrefix("en") { return "en" }
        return "pl"
    }

    static func t(_ j: String, _ pl: String, _ en: String, _ uk: String) -> String {
        j == "uk" ? uk : (j == "en" ? en : pl)
    }
}

/// Leszno i 8 gmin z mapy pogody (TERYT jak w map.areas).
struct WzMiejsceOpis: Hashable {
    let terc: String
    let nazwa: String
    /// 0 miasto na prawach powiatu, 1 gmina wiejska, 2 gmina miejsko-wiejska
    let rodzaj: Int

    static let leszno = "3063011"
    static let wszystkie: [WzMiejsceOpis] = [
        WzMiejsceOpis(terc: "3063011", nazwa: "Leszno", rodzaj: 0),
        WzMiejsceOpis(terc: "3013012", nazwa: "Krzemieniewo", rodzaj: 1),
        WzMiejsceOpis(terc: "3013022", nazwa: "Lipno", rodzaj: 1),
        WzMiejsceOpis(terc: "3013033", nazwa: "Osieczna", rodzaj: 2),
        WzMiejsceOpis(terc: "3013043", nazwa: "Rydzyna", rodzaj: 2),
        WzMiejsceOpis(terc: "3013052", nazwa: "Święciechowa", rodzaj: 1),
        WzMiejsceOpis(terc: "3013062", nazwa: "Wijewo", rodzaj: 1),
        WzMiejsceOpis(terc: "3013072", nazwa: "Włoszakowice", rodzaj: 1)
    ]
}

struct WzGodzina: Codable, Hashable {
    let czas: Date
    let temp: Double?
    let stan: String
    let szansa: Int
    /// TVML 2.13: szczegóły godziny (stare zapisy w pamięci ich nie mają)
    var odczuwalna: Double? = nil
    var wiatr: Double? = nil
}

struct WzDzien: Codable, Hashable {
    /// „2026-12-12”
    let data: String
    let stan: String
    let min: Double?
    let max: Double?
    let szansa: Int
    let wschod: String
    let zachod: String
}

struct WzOstrzezenie: Codable, Hashable {
    let zdarzenie: String
    let stopien: Int
    let kolor: String
    let od: Date?
    let doKiedy: Date
    let powiaty: [String]
}

/// Pogoda jednego miejsca, tak jak przyszła z serwera (zapisywana w pamięci widżetu na wypadek braku sieci).
struct WzPogoda: Codable, Hashable {
    let terc: String
    /// TVML 2.14: przy „Moim położeniu” nazwa z telefonu
    var nazwa: String
    let powiat: String
    let temp: Double?
    let stan: String
    let opis: String
    let pomiar: Date?
    let min: Double?
    let max: Double?
    let godziny: [WzGodzina]
    let dni: [WzDzien]
    let ostrzezenia: [WzOstrzezenie]
    let pobrano: Date
    /// TVML 2.13: szczegóły pomiaru do układu „Ze szczegółami” (stare zapisy w pamięci ich nie mają)
    var odczuwalna: Double? = nil
    var wiatr: Double? = nil
    var porywy: Double? = nil
    /// „SW”, „N” — kierunek wiatru z serwera
    var kierunek: String? = nil
    var wilgotnosc: Double? = nil
    var cisnienie: Double? = nil
    var opadDzis: Double? = nil
}

/// To, co widżet pokazuje o danej godzinie (wpis osi czasu): „teraz” z pomiaru, a w kolejnych godzinach z prognozy.
struct WzStan: Hashable {
    let jezyk: String
    /// TVML 2.14: przy „Moim położeniu” nazwa z telefonu (np. „Wrocław”), a bez zgody „Leszno”
    var nazwa: String
    let temp: Double?
    let stan: String
    let noc: Bool
    /// TVML 2.14: bez zgody na lokalizację „Włącz lokalizację” zamiast opisu pogody
    var opis: String
    let min: Double?
    let max: Double?
    let godziny: [WzGodzina]
    let dni: [WzDzien]
    let ostrzezenie: WzOstrzezenie?
    let ileOstrzezen: Int
    /// „Śnieg od ok. 10:00” — pierwszy opad w ciągu 12 godzin, gdy teraz nie pada
    let opadOd: String?
    /// TVML 2.13: szczegóły (odczuwalna, wiatr, wilgotność, ciśnienie, opad dziś, wschód i zachód słońca)
    var odczuwalna: Double? = nil
    var wiatr: Double? = nil
    var porywy: Double? = nil
    var kierunek: String? = nil
    var wilgotnosc: Double? = nil
    var cisnienie: Double? = nil
    var opadDzis: Double? = nil
    var wschod: String = ""
    var zachod: String = ""
    /// godzina pomiaru (albo prognozy), z której jest „teraz”
    var zChwili: Date? = nil
    /// TVML 2.14: skąd miejsce — stałe z listy, „Moje położenie” albo „Moje położenie” bez zgody (wtedy Leszno)
    var skad: WzSkad = .miejsce
}

/// TVML 2.14 (Karol 18.12.2026: „jak ktos jedzie np. do wroclawia to pokazuje mu wroclawksa temp”, plan: „Tak, zaczynaj”).
enum WzSkad: Hashable {
    case miejsce, polozenie, wylaczone
}

enum WzCzas {
    static let strefa = TimeZone(identifier: "Europe/Warsaw") ?? .current
    static var kalendarz: Calendar {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = strefa
        return k
    }

    static func iso(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }

    static func godzina(_ d: Date) -> Int { kalendarz.component(.hour, from: d) }

    /// „2026-12-17” w strefie Warszawy
    static func dzien(_ d: Date) -> String {
        let f = DateFormatter()
        f.timeZone = strefa
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    /// „11:10”
    static func gg(_ d: Date) -> String {
        let k = kalendarz
        return String(format: "%d:%02d", k.component(.hour, from: d), k.component(.minute, from: d))
    }

    /// „8:00”, a gdy nie dziś: „13.12, 8:00”
    static func doKiedy(_ d: Date, teraz: Date) -> String {
        let f = DateFormatter()
        f.timeZone = strefa
        f.dateFormat = kalendarz.isDate(d, inSameDayAs: teraz) ? "H:mm" : "d.MM, H:mm"
        return f.string(from: d)
    }

    /// „7:50” → minuty od północy
    static func minuty(_ s: String) -> Int? {
        let p = s.split(separator: ":")
        guard p.count >= 2, let h = Int(p[0]), let m = Int(p[1].prefix(2)) else { return nil }
        return h * 60 + m
    }

    static func dzienTygodnia(_ data: String, indeks: Int, jezyk: String) -> String {
        if indeks == 0 { return WzJezyk.t(jezyk, "Dziś", "Today", "Сьогодні") }
        let f = DateFormatter()
        f.timeZone = strefa
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: data) else { return data }
        let k = kalendarz
        let dt = k.component(.weekday, from: d) - 1
        let nazwy = jezyk == "uk" ? ["Нд", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб"]
            : jezyk == "en" ? ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
            : ["Nd", "Pn", "Wt", "Śr", "Cz", "Pt", "Sb"]
        return "\(nazwy[max(0, min(6, dt))]) \(k.component(.day, from: d))"
    }
}

enum WzLiczba {
    /// „−0,7°”, „1,2°”, „−1°” (przecinek po polsku i ukraińsku, prawdziwy minus)
    static func temp(_ v: Double?, _ jezyk: String, stopien: Bool = true) -> String {
        guard let v else { return "–" }
        var r = (v * 10).rounded() / 10
        if abs(r) < 0.05 { r = 0 }
        let f = NumberFormatter()
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 1
        f.decimalSeparator = jezyk == "en" ? "." : ","
        f.minusSign = "−"
        f.usesGroupingSeparator = false
        return (f.string(from: NSNumber(value: r)) ?? "\(r)") + (stopien ? "°" : "")
    }

    /// „−4°” — pełne stopnie (odczuwalna)
    static func stopnie(_ v: Double?) -> String {
        guard let v else { return "–" }
        let r = Int(v.rounded())
        return (r < 0 ? "−" : "") + "\(abs(r))°"
    }

    static func wiatr(_ v: Double?) -> String { v.map { "\(Int($0.rounded())) km/h" } ?? "–" }
    static func procent(_ v: Double?) -> String { v.map { "\(Int($0.rounded()))%" } ?? "–" }
    static func cisnienie(_ v: Double?) -> String { v.map { "\(Int($0.rounded())) hPa" } ?? "–" }

    /// „0,4 mm”
    static func mm(_ v: Double?, _ jezyk: String) -> String {
        guard let v else { return "–" }
        return temp(v, jezyk, stopien: false) + " mm"
    }
}

enum WzOpis {
    static let opady: Set<String> = ["drizzle", "rain-light", "rain", "rain-heavy", "freezing-rain", "snow", "sleet", "hail", "storm"]

    /// Stan z API (snowy, cloudy-night…) → stan zestawu ikon (snow, overcast…)
    static func zestaw(_ stan: String) -> String {
        let k = stan.lowercased()
        if let a = IkonyPogodyStrony.aliasy[k] { return a.0 }
        return IkonyPogodyStrony.stany.contains(k) ? k : "overcast"
    }

    static func nocWymuszona(_ stan: String) -> Bool? { IkonyPogodyStrony.aliasy[stan.lowercased()]?.1 }

    static func nazwa(_ stan: String, _ j: String) -> String {
        switch zestaw(stan) {
        case "clear": return WzJezyk.t(j, "Bezchmurnie", "Clear", "Ясно")
        case "mostly-clear": return WzJezyk.t(j, "Przeważnie pogodnie", "Mostly clear", "Переважно ясно")
        case "partly-cloudy": return WzJezyk.t(j, "Częściowe zachmurzenie", "Partly cloudy", "Мінлива хмарність")
        case "fog": return WzJezyk.t(j, "Mgła", "Fog", "Туман")
        case "drizzle": return WzJezyk.t(j, "Mżawka", "Drizzle", "Мряка")
        case "rain-light": return WzJezyk.t(j, "Słaby deszcz", "Light rain", "Невеликий дощ")
        case "rain": return WzJezyk.t(j, "Deszcz", "Rain", "Дощ")
        case "rain-heavy": return WzJezyk.t(j, "Ulewa", "Heavy rain", "Злива")
        case "freezing-rain": return WzJezyk.t(j, "Marznący deszcz", "Freezing rain", "Крижаний дощ")
        case "snow": return WzJezyk.t(j, "Śnieg", "Snow", "Сніг")
        case "sleet": return WzJezyk.t(j, "Deszcz ze śniegiem", "Sleet", "Дощ зі снігом")
        case "hail": return WzJezyk.t(j, "Grad", "Hail", "Град")
        case "storm": return WzJezyk.t(j, "Burza", "Thunderstorm", "Гроза")
        case "wind": return WzJezyk.t(j, "Wietrznie", "Windy", "Вітряно")
        case "heat": return WzJezyk.t(j, "Upał", "Heat", "Спека")
        case "frost": return WzJezyk.t(j, "Mróz", "Frost", "Мороз")
        default: return WzJezyk.t(j, "Pochmurno", "Cloudy", "Хмарно")
        }
    }
}

extension WzPogoda {
    /// Wszystkie miejsca z odpowiedzi /api/v1/weather/details (bez opakowania „data”).
    /// bezFiltraPowiatu: /weather/point przysyła już tylko ostrzeżenia powiatu punktu (poza Polską — żadnych).
    static func wszystkie(_ j: [String: Any], teraz: Date = Date(), bezFiltraPowiatu: Bool = false) -> [String: WzPogoda] {
        let mapa = j["map"] as? [String: Any] ?? [:]
        let obszary = mapa["areas"] as? [[String: Any]] ?? []
        let godzinyPowiatu = godziny(j["hourly48"] as? [[String: Any]] ?? [])
        let ostrzezenia: [WzOstrzezenie] = (j["warnings"] as? [[String: Any]] ?? []).compactMap { w in
            guard let doK = WzCzas.iso(w["to"] as? String ?? "") else { return nil }
            return WzOstrzezenie(zdarzenie: w["event"] as? String ?? "", stopien: w["level"] as? Int ?? 1,
                                 kolor: w["color"] as? String ?? "#ffd84d", od: WzCzas.iso(w["from"] as? String ?? ""),
                                 doKiedy: doK, powiaty: w["counties"] as? [String] ?? [])
        }
        var wynik: [String: WzPogoda] = [:]
        for a in obszary {
            guard let terc = a["terc"] as? String, !terc.isEmpty, (a["noData"] as? Bool) != true else { continue }
            // godziny gminy („hourly48” w obszarze), a gdy ich nie ma — powiatu
            let wlasne = godziny(a["hourly48"] as? [[String: Any]] ?? a["hourly"] as? [[String: Any]] ?? [])
            let g = wlasne.isEmpty ? godzinyPowiatu : wlasne
            let dzis = a["today"] as? [String: Any] ?? [:]
            let dni: [WzDzien] = (a["days"] as? [[String: Any]] ?? []).prefix(7).map { d in
                WzDzien(data: d["date"] as? String ?? "", stan: d["state"] as? String ?? "", min: liczba(d["min"]), max: liczba(d["max"]),
                        szansa: Int(liczba(d["precipChance"]) ?? 0), wschod: d["sunrise"] as? String ?? "", zachod: d["sunset"] as? String ?? "")
            }
            // Leszno: pomiar ze stacji bez stanu nieba — stan i opis z prognozy na bieżącą godzinę
            var stan = a["state"] as? String ?? ""
            var opis = a["description"] as? String ?? ""
            if stan.isEmpty, let biezaca = g.last(where: { $0.czas <= teraz }) ?? g.first {
                stan = biezaca.stan
                opis = ""
            }
            let powiat = a["county"] as? String ?? String(terc.prefix(4))
            wynik[terc] = WzPogoda(terc: terc, nazwa: a["name"] as? String ?? terc, powiat: powiat,
                                   temp: liczba(a["temperature"]), stan: stan, opis: opis,
                                   pomiar: WzCzas.iso(a["observedAt"] as? String ?? ""),
                                   min: liczba(dzis["min"]), max: liczba(dzis["max"]), godziny: g, dni: dni,
                                   ostrzezenia: bezFiltraPowiatu ? ostrzezenia : ostrzezenia.filter { $0.powiaty.isEmpty || $0.powiaty.contains(powiat) },
                                   pobrano: teraz,
                                   odczuwalna: liczba(a["feelsLike"]), wiatr: liczba(a["windKmh"]), porywy: liczba(a["gustKmh"]),
                                   kierunek: (a["windDirText"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                                   wilgotnosc: liczba(a["humidity"]), cisnienie: liczba(a["pressure"]), opadDzis: liczba(a["precipTodayMm"]))
        }
        return wynik
    }

    private static func godziny(_ l: [[String: Any]]) -> [WzGodzina] {
        l.compactMap { h in
            guard let t = WzCzas.iso(h["time"] as? String ?? "") else { return nil }
            return WzGodzina(czas: t, temp: liczba(h["temperature"]), stan: h["state"] as? String ?? "", szansa: Int(liczba(h["precipChance"]) ?? 0),
                             odczuwalna: liczba(h["feelsLike"]), wiatr: liczba(h["windKmh"]))
        }
    }

    private static func liczba(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let n = v as? NSNumber { return n.doubleValue }
        return nil
    }

    /// Stan na daną chwilę: w pierwszych 45 minutach od pobrania pomiar, później prognoza na tę godzinę.
    func stan(na chwila: Date, jezyk: String) -> WzStan {
        let biezacaGodzina = godziny.last(where: { $0.czas <= chwila })
        let zPomiaru = chwila.timeIntervalSince(pobrano) < 45 * 60 || biezacaGodzina == nil
        let stanTeraz = zPomiaru ? stan : (biezacaGodzina?.stan ?? stan)
        let tempTeraz = zPomiaru ? temp : (biezacaGodzina?.temp ?? temp)
        let dzisiaj = dniOd(chwila)
        let wschod = dzisiaj.first?.wschod ?? ""
        let zachod = dzisiaj.first?.zachod ?? ""
        let m = WzCzas.godzina(chwila) * 60 + WzCzas.kalendarz.component(.minute, from: chwila)
        let noc = WzOpis.nocWymuszona(stanTeraz) ?? (m < (WzCzas.minuty(wschod) ?? 450) || m >= (WzCzas.minuty(zachod) ?? 960))
        var opisTeraz = WzOpis.nazwa(stanTeraz, jezyk)
        if jezyk == "pl", zPomiaru, !opis.isEmpty {
            // stacja podaje np. „Mgła - Noc”; serwer czasem podaje opis innej pogody niż stan (17.12.2026: „sunny” i „Pochmurno”),
            // wtedy zostaje opis ze stanu, żeby tekst zgadzał się z ikoną
            let zSerwera = opis.components(separatedBy: " - ").first ?? opis
            let znane = Set(IkonyPogodyStrony.stany.map { WzOpis.nazwa($0, "pl") })
            if !znane.contains(zSerwera) || zSerwera == opisTeraz { opisTeraz = zSerwera }
        }
        let kolejne = Array(godziny.filter { $0.czas > chwila }.prefix(8))
        let aktywne = ostrzezenia.filter { $0.doKiedy > chwila && ($0.od ?? .distantPast) <= chwila.addingTimeInterval(12 * 3600) }
            .sorted { $0.stopien > $1.stopien }
        var opadOd: String?
        if !WzOpis.opady.contains(WzOpis.zestaw(stanTeraz)),
           let o = godziny.first(where: { $0.czas > chwila && $0.czas < chwila.addingTimeInterval(12 * 3600) && WzOpis.opady.contains(WzOpis.zestaw($0.stan)) && $0.szansa >= 40 }) {
            opadOd = WzJezyk.t(jezyk, "\(WzOpis.nazwa(o.stan, jezyk)) od ok. \(WzCzas.godzina(o.czas)):00",
                               "\(WzOpis.nazwa(o.stan, jezyk)) from about \(WzCzas.godzina(o.czas)):00",
                               "\(WzOpis.nazwa(o.stan, jezyk)) приблизно з \(WzCzas.godzina(o.czas)):00")
        }
        let dzis = dzisiaj.first
        // szczegóły: z pomiaru, a później z prognozy na tę godzinę (wilgotność i ciśnienie tylko z pomiaru, przez 3 godziny)
        let swiezy = chwila.timeIntervalSince(pobrano) < 3 * 3600
        return WzStan(jezyk: jezyk, nazwa: nazwa, temp: tempTeraz, stan: stanTeraz, noc: noc, opis: opisTeraz,
                      min: dzis?.min ?? min, max: dzis?.max ?? max, godziny: kolejne, dni: Array(dzisiaj.prefix(7)),
                      ostrzezenie: aktywne.first, ileOstrzezen: aktywne.count, opadOd: opadOd,
                      odczuwalna: zPomiaru ? (odczuwalna ?? biezacaGodzina?.odczuwalna) : (biezacaGodzina?.odczuwalna ?? odczuwalna),
                      wiatr: zPomiaru ? (wiatr ?? biezacaGodzina?.wiatr) : (biezacaGodzina?.wiatr ?? wiatr),
                      porywy: zPomiaru ? porywy : nil, kierunek: zPomiaru ? kierunek : nil,
                      wilgotnosc: swiezy ? wilgotnosc : nil, cisnienie: swiezy ? cisnienie : nil,
                      opadDzis: dzis?.data == WzCzas.dzien(pobrano) ? opadDzis : nil,
                      wschod: wschod, zachod: zachod, zChwili: zPomiaru ? (pomiar ?? pobrano) : biezacaGodzina?.czas)
    }

    /// Dni od dnia podanej chwili (po północy wczorajszy dzień znika z listy).
    private func dniOd(_ chwila: Date) -> [WzDzien] {
        let f = DateFormatter()
        f.timeZone = WzCzas.strefa
        f.dateFormat = "yyyy-MM-dd"
        let dzis = f.string(from: chwila)
        let od = dni.firstIndex(where: { $0.data >= dzis }) ?? 0
        return Array(dni.dropFirst(od))
    }
}

/// Pobieranie i pamięć: jedna odpowiedź serwera ma wszystkie miejsca, więc kolejne widżety biorą ją z pamięci.
enum WzMagazyn {
    static let adres = "https://tvml.pl/api/v1/weather/details?platform=ios"
    private static let kluczPamieci = "tvml-widzet-pogoda"
    /// świeże dane wystarczają na 10 minut (kilka widżetów naraz pyta tylko raz)
    static let waznosc: TimeInterval = 10 * 60

    static func zPamieci() -> [String: WzPogoda] {
        guard let d = UserDefaults.standard.data(forKey: kluczPamieci),
              let w = try? JSONDecoder().decode([String: WzPogoda].self, from: d) else { return [:] }
        return w
    }

    static func zapamietaj(_ w: [String: WzPogoda]) {
        if let d = try? JSONEncoder().encode(w) { UserDefaults.standard.set(d, forKey: kluczPamieci) }
    }

    /// Pogoda miejsca: z pamięci, gdy świeża, inaczej z serwera; bez sieci ostatnia zapamiętana (może być starsza).
    static func pogoda(_ terc: String) async -> WzPogoda? {
        let pamiec = zPamieci()
        if let p = pamiec[terc], Date().timeIntervalSince(p.pobrano) < waznosc { return p }
        if let nowe = await pobierz() {
            zapamietaj(nowe)
            return nowe[terc] ?? nowe[WzMiejsceOpis.leszno]
        }
        return pamiec[terc] ?? pamiec[WzMiejsceOpis.leszno]
    }

    static func pobierz() async -> [String: WzPogoda]? {
        let wersja = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        guard let url = URL(string: adres + "&version=" + wersja) else { return nil }
        var z = URLRequest(url: url, timeoutInterval: 15)
        z.setValue("TVML-Widzet/\(wersja) (iOS)", forHTTPHeaderField: "User-Agent")
        z.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (dane, odp) = try? await URLSession.shared.data(for: z), (odp as? HTTPURLResponse)?.statusCode == 200,
              let j = (try? JSONSerialization.jsonObject(with: dane)) as? [String: Any] else { return nil }
        let tresc = (j["data"] as? [String: Any]) ?? j
        let w = WzPogoda.wszystkie(tresc)
        return w.isEmpty ? nil : w
    }
}

/// Przykład do galerii widżetów (podgląd przed dodaniem), jak na makiecie z Figmy.
enum WzPrzyklad {
    static func stan(_ jezyk: String = WzJezyk.telefonu, ostrzezenie: Bool = true) -> WzStan {
        let teraz = Date()
        let k = WzCzas.kalendarz
        let pelna = k.date(bySetting: .minute, value: 0, of: teraz) ?? teraz
        let stany = ["cloudy", "cloudy", "snowy", "cloudy", "snowy", "snowy", "cloudy", "cloudy"]
        let temps = [-0.7, -0.6, -0.5, -0.1, 0.2, 0.1, -0.4, -0.9]
        let szanse = [0, 0, 0, 25, 75, 60, 20, 0]
        let godziny = (0..<8).map { i in
            WzGodzina(czas: pelna.addingTimeInterval(Double(i + 1) * 3600), temp: temps[i], stan: stany[i], szansa: szanse[i])
        }
        let f = DateFormatter()
        f.timeZone = WzCzas.strefa
        f.dateFormat = "yyyy-MM-dd"
        let dni = [(100, -1.0, 1.2, "snowy"), (100, -2.3, 0.1, "snowy"), (67, -3.3, -0.4, "snowy"), (67, -4.9, 2.1, "freezing-rain"), (33, 1.5, 4.2, "foggy"),
                   (10, 0.8, 3.9, "cloudy"), (0, -1.6, 2.4, "sunny")]
            .enumerated().map { i, d in
                WzDzien(data: f.string(from: teraz.addingTimeInterval(Double(i) * 86400)), stan: d.3, min: d.1, max: d.2, szansa: d.0, wschod: "7:51", zachod: "15:42")
            }
        let o = WzOstrzezenie(zdarzenie: WzJezyk.t(jezyk, "Oblodzenie", "Icing", "Ожеледь"), stopien: 1, kolor: "#ffd84d", od: teraz.addingTimeInterval(-3600),
                              doKiedy: teraz.addingTimeInterval(3 * 3600), powiaty: ["3063", "3013"])
        return WzStan(jezyk: jezyk, nazwa: "Leszno", temp: -0.7, stan: "cloudy", noc: false, opis: WzOpis.nazwa("cloudy", jezyk),
                      min: -1, max: 1.2, godziny: godziny, dni: dni, ostrzezenie: ostrzezenie ? o : nil, ileOstrzezen: ostrzezenie ? 1 : 0,
                      opadOd: WzJezyk.t(jezyk, "Śnieg od ok. 10:00", "Snow from about 10:00", "Сніг приблизно з 10:00"),
                      odczuwalna: -4.2, wiatr: 14, porywy: 27, kierunek: "W", wilgotnosc: 92, cisnienie: 1016, opadDzis: 0.4,
                      wschod: "7:51", zachod: "15:42", zChwili: teraz.addingTimeInterval(-600))
    }
}

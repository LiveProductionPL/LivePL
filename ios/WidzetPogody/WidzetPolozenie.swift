import Foundation
import CoreLocation

/// TVML 2.14: widżet „Moje położenie” (Karol 18.12.2026: „jak ktos jedzie np. do wroclawia to pokazuje mu wroclawksa
/// temp”, plan: „Tak, zaczynaj”). Ten sam sposób co na Androidzie:
///  - na tvml.pl idą tylko współrzędne zaokrąglone do 0,05° (ok. 5 km), w nagłówku X-TVML-Polozenie, serwer ich nie zapisuje (/api/v1/weather/point);
///  - nazwa miejsca z geokodera telefonu, a gdy jej nie ma — „Moje położenie”;
///  - bez zgody na lokalizację: Leszno z dopiskiem „Włącz lokalizację”, stuknięcie otwiera w aplikacji okno ze zgodą.
/// Widżet sam pobiera przybliżone położenie (NSWidgetWantsLocation), gdy aplikacja ma zgodę „Podczas używania”.
enum WzPolozenie {
    static func nazwaZapasowa(_ j: String) -> String { WzJezyk.t(j, "Moje położenie", "My location", "Моє місцезнаходження") }
    static func wlacz(_ j: String) -> String { WzJezyk.t(j, "Włącz lokalizację", "Turn on location", "Увімкніть геолокацію") }

    /// Kratka 0,05°: 51.8406 → 51.85
    static func zaokraglij(_ v: Double) -> Double { (v / 0.05).rounded() * 0.05 }
    static func tekst(_ v: Double) -> String { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), v) }

    enum Wynik {
        case punkt(WzPunkt)
        case brakZgody
        /// zgoda jest, ale telefon nie zna położenia i nie ma zapamiętanego
        case brakPolozenia
    }

    /// Czy widżet może pobrać położenie (zgoda „Podczas używania” dla aplikacji i jej widżetów).
    static var zgodaWidzetu: Bool { CLLocationManager().isAuthorizedForWidgetUpdates }

    private static let kluczPunktu = "tvml-widzet-polozenie"

    static func zapamietany() -> WzPunkt? {
        guard let d = UserDefaults.standard.data(forKey: kluczPunktu) else { return nil }
        return try? JSONDecoder().decode(WzPunkt.self, from: d)
    }

    private static func zapamietaj(_ p: WzPunkt) {
        if let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: kluczPunktu) }
    }

    /// Położenie dla widżetu: świeże z telefonu, a gdy go brak — ostatnie zapamiętane (np. w budynku bez sieci).
    static func ustal(jezyk: String) async -> Wynik {
        guard zgodaWidzetu else { return .brakZgody }
        let ostatni = zapamietany()
        guard let l = await WzLokalizator.jedno() else {
            if let ostatni { return .punkt(ostatni) }
            return .brakPolozenia
        }
        var p = WzPunkt(lat: zaokraglij(l.coordinate.latitude), lon: zaokraglij(l.coordinate.longitude), nazwa: nil, jezyk: jezyk)
        // nazwa z geokodera tylko po zmianie kratki albo języka (geokoder ma limit zapytań)
        if let o = ostatni, o.klucz == p.klucz, o.jezyk == jezyk, o.nazwa != nil {
            p.nazwa = o.nazwa
        } else {
            p.nazwa = await nazwa(l, jezyk: jezyk)
        }
        zapamietaj(p)
        return .punkt(p)
    }

    /// „Wrocław”, „Leszno”, za granicą „Berlin” — w języku aplikacji.
    static func nazwa(_ l: CLLocation, jezyk: String) async -> String? {
        let jezykGeokodera = Locale(identifier: jezyk == "uk" ? "uk_UA" : (jezyk == "en" ? "en_GB" : "pl_PL"))
        guard let m = try? await CLGeocoder().reverseGeocodeLocation(l, preferredLocale: jezykGeokodera).first else { return nil }
        let n = m.locality ?? m.subAdministrativeArea ?? m.name
        return (n?.isEmpty ?? true) ? nil : n
    }
}

/// Zapamiętane położenie widżetu: tylko współrzędne zaokrąglone do 0,05° i nazwa miejsca.
struct WzPunkt: Codable, Hashable {
    let lat: Double
    let lon: Double
    var nazwa: String?
    var jezyk: String
    /// „51.85,16.60” — ta sama kratka, ta sama pogoda
    var klucz: String { "\(WzPolozenie.tekst(lat)),\(WzPolozenie.tekst(lon))" }
}

/// Jedno przybliżone położenie na prośbę widżetu (bez śledzenia w tle); po 8 s ostatnie znane telefonowi.
@MainActor
final class WzLokalizator: NSObject, CLLocationManagerDelegate {
    private let menedzer = CLLocationManager()
    private var czeka: CheckedContinuation<CLLocation?, Never>?

    override init() {
        super.init()
        menedzer.delegate = self
        menedzer.desiredAccuracy = kCLLocationAccuracyReduced
    }

    static func jedno() async -> CLLocation? {
        let l = WzLokalizator()
        return await l.pobierz()
    }

    private func pobierz() async -> CLLocation? {
        if let l = menedzer.location, -l.timestamp.timeIntervalSinceNow < 15 * 60 { return l }
        return await withCheckedContinuation { c in
            czeka = c
            menedzer.requestLocation()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                self.zakoncz(self.menedzer.location)
            }
        }
    }

    private func zakoncz(_ l: CLLocation?) {
        czeka?.resume(returning: l)
        czeka = nil
    }

    // CLLocationManager utworzony na wątku głównym wywołuje te metody też na nim
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated { zakoncz(locations.last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated { zakoncz(menedzer.location) }
    }
}

extension WzMagazyn {
    static let adresPunktu = "https://tvml.pl/api/v1/weather/point?platform=ios"
    private static let kluczPogodyPunktu = "tvml-widzet-pogoda-punkt"

    /// Ostatnia pogoda „Mojego położenia” (z nazwą miejsca do wyświetlenia).
    private static func pogodaPunktuZPamieci() -> (klucz: String, pogoda: WzPogoda)? {
        guard let d = UserDefaults.standard.data(forKey: kluczPogodyPunktu),
              let w = try? JSONDecoder().decode([String: WzPogoda].self, from: d), let e = w.first else { return nil }
        return (e.key, e.value)
    }

    /// Pogoda dla położenia: z pamięci, gdy świeża i z tej samej kratki, inaczej z serwera; bez sieci — ostatnia zapamiętana.
    static func pogoda(punkt p: WzPunkt) async -> WzPogoda? {
        let pamiec = pogodaPunktuZPamieci()
        if let pamiec, pamiec.klucz == p.klucz, Date().timeIntervalSince(pamiec.pogoda.pobrano) < waznosc {
            var w = pamiec.pogoda
            if let n = p.nazwa { w.nazwa = n }
            return w
        }
        if var nowa = await pobierz(punkt: p) {
            nowa.nazwa = p.nazwa ?? WzPolozenie.nazwaZapasowa(p.jezyk)
            if let d = try? JSONEncoder().encode([p.klucz: nowa]) { UserDefaults.standard.set(d, forKey: kluczPogodyPunktu) }
            return nowa
        }
        return pamiec?.pogoda
    }

    /// GET /api/v1/weather/point: {terc|null, area (jak element map.areas), warnings (tylko powiat punktu)}.
    /// Położenie idzie w nagłówku X-TVML-Polozenie („51.10,17.05”), nie w adresie: log dostępu serwera WWW zapisuje
    /// adres z zapytaniem, a nagłówków nie (TVML Connect 18.12, Panel-TVML docs/aplikacje-2-14-pogoda-punkt.md).
    static func pobierz(punkt p: WzPunkt) async -> WzPogoda? {
        let wersja = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        guard let url = URL(string: adresPunktu + "&version=" + wersja) else { return nil }
        var z = URLRequest(url: url, timeoutInterval: 15)
        z.setValue("TVML-Widzet/\(wersja) (iOS)", forHTTPHeaderField: "User-Agent")
        z.setValue("application/json", forHTTPHeaderField: "Accept")
        z.setValue(p.klucz, forHTTPHeaderField: "X-TVML-Polozenie")
        // odpowiedź zależy od nagłówka — bez pamięci podręcznej systemu (własny bufor jest w pogoda(punkt:))
        z.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (dane, odp) = try? await URLSession.shared.data(for: z), (odp as? HTTPURLResponse)?.statusCode == 200,
              let j = (try? JSONSerialization.jsonObject(with: dane)) as? [String: Any] else { return nil }
        let tresc = (j["data"] as? [String: Any]) ?? j
        // „area” jak w specyfikacji; zapasowo płaski obiekt (pola obszaru na górze, jak czyta też Android)
        var obszar = tresc["area"] as? [String: Any] ?? tresc
        guard obszar["temperature"] != nil || obszar["hourly48"] != nil || obszar["days"] != nil else { return nil }
        // w 8 gminach z mapy serwer podaje ich TERC (dane TVML, w Lesznie ze stacji), poza nimi — null
        let terc = ((tresc["terc"] ?? obszar["terc"]) as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "polozenie"
        obszar["terc"] = terc
        if !(obszar["county"] is String) { obszar["county"] = "" }
        let doParsera: [String: Any] = ["map": ["areas": [obszar]], "warnings": (tresc["warnings"] ?? obszar["warnings"]) as? [[String: Any]] ?? [[String: Any]]()]
        return WzPogoda.wszystkie(doParsera, bezFiltraPowiatu: true)[terc]
    }
}

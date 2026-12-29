// TVML 2.15 na Apple TV: dane z tvml.pl (API v1), te same trasy co w telefonie i w wersji na Android TV
// (android/tvml/.../TvDane.kt). Osobny, mały zestaw typów, bo telewizor pokazuje tylko wiadomości, filmy,
// pogodę ze szczegółami (ostrzeżenia IMGW, prognozy Kasi), „Tydzień w regionie” i transmisję na żywo.
// Bez identyfikatorów i analityki (w App Store: „Dane nie są zbierane”).
import Foundation
import SwiftUI
import UIKit

typealias SlownikTV = [String: Any]

extension Dictionary where Key == String, Value == Any {
    func s(_ k: String) -> String {
        if let v = self[k] as? String { return v }
        if let n = self[k] as? NSNumber { return n.stringValue }
        return ""
    }
    func d(_ k: String) -> Double? {
        if let n = self[k] as? NSNumber { return n.doubleValue }
        if let t = self[k] as? String { return Double(t.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }
    func i(_ k: String) -> Int {
        if let n = self[k] as? NSNumber { return n.intValue }
        if let t = self[k] as? String { return Int(t) ?? 0 }
        return 0
    }
    func b(_ k: String) -> Bool {
        if let n = self[k] as? NSNumber { return n.boolValue }
        if let t = self[k] as? String { return t == "1" || t == "true" }
        return false
    }
    func o(_ k: String) -> SlownikTV { (self[k] as? SlownikTV) ?? [:] }
    func l(_ k: String) -> [SlownikTV] { (self[k] as? [SlownikTV]) ?? [] }
}

// MARK: - Sieć

enum SiecTV {
    static let baza = URL(string: "https://tvml.pl/")!

    /// Własny agent, jak w telefonie: tvml.pl liczy odsłony aplikacji osobno.
    static let agent: String = {
        let wersja = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.17"
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "TVMLApp/\(wersja) (tvOS \(v.majorVersion).\(v.minorVersion))"
    }()

    /// Ładny adres /api/v1/, a gdyby nie działał, tvml-app.php?route= (jak w telefonie).
    static let bazyApi = ["api/v1/", "tvml-app.php?route="]

    static func pobierz(_ trasa: String, _ parametry: [String: String] = [:]) async throws -> SlownikTV {
        var p = parametry
        // telewizor ma napisy po polsku, więc treść też po polsku
        p["lang"] = "pl"
        var znaki = CharacterSet.alphanumerics
        znaki.insert(charactersIn: "-._~")
        let zapytanie = p.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: znaki) ?? "")" }
            .joined(separator: "&")
        var ostatni: Error = URLError(.badURL)
        for b in bazyApi {
            let laczenie = b.hasSuffix("route=") ? "&" : "?"
            guard let url = URL(string: b + trasa + laczenie + zapytanie, relativeTo: baza)?.absoluteURL else { continue }
            var z = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 20)
            z.setValue(agent, forHTTPHeaderField: "User-Agent")
            z.setValue("https://tvml.pl/", forHTTPHeaderField: "Referer")
            z.setValue("pl-PL,pl;q=0.9", forHTTPHeaderField: "Accept-Language")
            do {
                let (dane, odp) = try await URLSession.shared.data(for: z)
                guard let http = odp as? HTTPURLResponse, http.statusCode == 200 else { throw URLError(.badServerResponse) }
                guard let j = try JSONSerialization.jsonObject(with: dane) as? SlownikTV else { throw URLError(.cannotParseResponse) }
                return j
            } catch {
                if error is CancellationError || (error as? URLError)?.code == .cancelled { throw error }
                ostatni = error
            }
        }
        throw ostatni
    }

    /// To samo bez błędu: nil, gdy się nie udało.
    static func sprobuj(_ trasa: String, _ parametry: [String: String] = [:]) async -> SlownikTV? {
        try? await pobierz(trasa, parametry)
    }
}

// MARK: - HTML

enum HtmlTV {
    /// Tekst bez znaczników, z rozkodowanymi encjami i pojedynczymi spacjami.
    static func tekst(_ html: String) -> String {
        var t = html.replacingOccurrences(of: #"<script.*?</script>|<style.*?</style>"#, with: "", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        t = encje(t)
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #" ([,.;:!?])"#, with: "$1", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Akapity z dowolnego HTML (zapas, gdy serwer nie przysłał bloków).
    static func akapity(_ html: String) -> [String] {
        var t = html.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: #"</(p|div|li|blockquote|ul|ol|figure|h[1-6])>"#, with: "\n\n", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: #"<li[^>]*>"#, with: "• ", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        t = encje(t)
        return t.components(separatedBy: "\n\n")
            .map { $0.replacingOccurrences(of: #"[ \t\r\n]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func encje(_ wejscie: String) -> String {
        var t = wejscie
        let nazwy = ["&nbsp;": " ", "&amp;": "&", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">",
                     "&bdquo;": "„", "&rdquo;": "”", "&ldquo;": "“", "&ndash;": "–", "&mdash;": "—", "&hellip;": "…", "&oacute;": "ó"]
        for (k, v) in nazwy { t = t.replacingOccurrences(of: k, with: v) }
        guard let wzor = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);") else { return t }
        let ns = t as NSString
        var wynik = ""
        var od = 0
        for m in wzor.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
            wynik += ns.substring(with: NSRange(location: od, length: m.range.location - od))
            let hex = ns.substring(with: m.range(at: 1)) == "x"
            if let kod = UInt32(ns.substring(with: m.range(at: 2)), radix: hex ? 16 : 10), let z = Unicode.Scalar(kod) {
                wynik.append(Character(z))
            }
            od = m.range.location + m.range.length
        }
        wynik += ns.substring(from: od)
        return wynik
    }
}

// MARK: - Daty i liczby

enum DatyTV {
    static let strefa = TimeZone(identifier: "Europe/Warsaw") ?? .current
    static let polski = Locale(identifier: "pl_PL")

    static func iso(_ s: String) -> Date? {
        guard !s.isEmpty else { return nil }
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }

    /// „2026-12-20” → data o północy w Polsce
    static func dzien(_ s: String) -> Date? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = strefa
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: String(s.prefix(10)))
    }

    /// „14–20 grudnia 2026”
    static func przedzial(_ od: String, _ doDnia: String) -> String {
        guard let a = dzien(od), let b = dzien(doDnia), a <= b else { return "" }
        let f = DateIntervalFormatter()
        f.locale = polski
        f.timeZone = strefa
        f.dateTemplate = "dMMMMy"
        return f.string(from: a, to: b)
    }

    /// „20 grudnia”
    static func dzienMiesiaca(_ s: String) -> String {
        guard let d = dzien(s) else { return "" }
        let f = DateFormatter()
        f.locale = polski
        f.timeZone = strefa
        f.dateFormat = "d MMMM"
        return f.string(from: d)
    }

    /// „18 godzin temu”
    static func temu(_ d: Date?) -> String {
        guard let d else { return "" }
        if Date().timeIntervalSince(d) < 60 { return "przed chwilą" }
        let f = RelativeDateTimeFormatter()
        f.locale = polski
        f.unitsStyle = .full
        return f.localizedString(for: d, relativeTo: Date())
    }

    /// „3:09”
    static func godzina(_ d: Date) -> String {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = strefa
        let c = k.dateComponents([.hour, .minute], from: d)
        return String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// „10:00”, „jutra, 10:00” albo „24 grudnia, 10:00”
    static func doKiedy(_ d: Date) -> String {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = strefa
        let g = godzina(d)
        if k.isDateInToday(d) { return g }
        if k.isDateInTomorrow(d) { return "jutra, \(g)" }
        let f = DateFormatter()
        f.locale = polski
        f.timeZone = strefa
        f.dateFormat = "d MMMM"
        return "\(f.string(from: d)), \(g)"
    }

    /// „1,1°” (przecinek, bez „-0,0°”)
    static func stopnie(_ v: Double?) -> String {
        guard var v else { return "–" }
        if (v * 10).rounded() == 0 { v = 0 }
        return String(format: "%.1f°", v).replacingOccurrences(of: ".", with: ",")
    }

    /// „5°” (dni: zaokrąglone, jak na stronie)
    static func stopnieCale(_ v: Double?) -> String {
        guard let v else { return "–" }
        let r = Int(v.rounded())
        return "\(r == 0 ? 0 : r)°"
    }

    /// minuty od północy z „07:59”
    static func minuty(_ hhmm: String) -> Int? {
        let cz = hhmm.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard cz.count >= 2, let h = Int(cz[0]), let m = Int(cz[1].prefix(2)) else { return nil }
        return h * 60 + m
    }
}

// MARK: - Treści

enum BlokTV: Hashable {
    case akapit(String)
    case srodtytul(String)
    case lista([String])
    case cytat(String, String)

    /// Bloki treści z API (blocks): tekst, śródtytuły, listy i cytaty. Zdjęcia, filmy i osadzenia telewizor pomija.
    static func zApi(_ v: Any?) -> [BlokTV] {
        guard let l = v as? [SlownikTV] else { return [] }
        var wynik: [BlokTV] = []
        for j in l {
            switch j.s("type") {
            case "paragraph":
                let t = HtmlTV.tekst(j.s("html"))
                if !t.isEmpty { wynik.append(.akapit(t)) }
            case "heading":
                let t = HtmlTV.tekst(j.s("text").isEmpty ? j.s("html") : j.s("text"))
                if !t.isEmpty { wynik.append(.srodtytul(t)) }
            case "list":
                let p = ((j["items"] as? [Any]) ?? []).compactMap { $0 as? String }.map { HtmlTV.tekst($0) }.filter { !$0.isEmpty }
                if !p.isEmpty { wynik.append(.lista(p)) }
            case "quote":
                let t = HtmlTV.tekst(j.s("text"))
                if !t.isEmpty { wynik.append(.cytat(t, HtmlTV.tekst(j.s("author")))) }
            case "image", "gallery", "video", "embed", "table":
                break
            default:
                for a in HtmlTV.akapity(j.s("html")) { wynik.append(.akapit(a)) }
            }
        }
        return wynik
    }

    var tekst: String {
        switch self {
        case .akapit(let t), .srodtytul(let t): return t
        case .lista(let p): return p.joined(separator: ". ")
        case .cytat(let t, let a): return a.isEmpty ? t : "\(t) \(a)"
        }
    }
}

struct ArtykulTV: Identifiable, Hashable {
    let id: Int
    let tytul: String
    let lead: String
    let obraz: URL?
    let duzyObraz: URL?
    let zrodloZdjecia: String
    let kategoria: String
    let autor: String
    let data: Date?
    let adres: URL?
    let bloki: [BlokTV]
    let sponsorowany: Bool

    init(_ j: SlownikTV) {
        id = j.i("id")
        tytul = HtmlTV.tekst(j.s("title"))
        lead = HtmlTV.tekst(j.s("lead"))
        let o = j.o("image")
        let w = o.o("variants")
        obraz = URL(string: w.s("800").isEmpty ? o.s("url") : w.s("800"))
        duzyObraz = URL(string: w.s("1200").isEmpty ? o.s("url") : w.s("1200"))
        zrodloZdjecia = HtmlTV.tekst(o.s("source"))
        kategoria = HtmlTV.tekst(j.o("category").s("name"))
        autor = HtmlTV.tekst(j.o("author").s("name"))
        data = DatyTV.iso(j.s("publishedAt"))
        adres = URL(string: j.s("shareUrl").isEmpty ? "https://tvml.pl/artykul/\(j.i("id"))" : j.s("shareUrl"))
        var b = BlokTV.zApi(j["blocks"])
        if b.isEmpty { b = HtmlTV.akapity(j.s("contentHtml")).map { BlokTV.akapit($0) } }
        bloki = b
        sponsorowany = j.o("flags").b("sponsored")
    }

    var kiedy: String { DatyTV.temu(data) }
}

/// Film TVML z plikiem na tvml.pl (/api/v1/videos: „file” i „poster” z panelu „Pliki filmów”).
/// Od 2.17 Apple TV pokazuje tylko takie filmy i gra je z tvml.pl w odtwarzaczu Apple TV. Filmu bez pliku
/// telewizor nie pokazuje, więc nie ma tu YouTube (Apple 29.12, wytyczna 5.2.3; Karol: „dajemy swoje”).
struct FilmTV: Identifiable, Hashable {
    let id: String
    let tytul: String
    let miniatura: URL?
    let data: Date?
    let plik: URL

    init?(_ j: SlownikTV) {
        guard !j.s("id").isEmpty, let plik = FilmTV.zTvml(j.s("file")) else { return nil }
        id = j.s("id")
        tytul = HtmlTV.tekst(j.s("title"))
        miniatura = FilmTV.zTvml(j.s("poster"))
        data = DatyTV.iso(j.s("publishedAt"))
        self.plik = plik
    }

    /// Tylko adres https na tvml.pl (pliki filmów leżą w /assets/uploads/filmy/).
    private static func zTvml(_ s: String) -> URL? {
        guard let u = URL(string: s), u.scheme == "https", let h = u.host?.lowercased(),
              h == "tvml.pl" || h.hasSuffix(".tvml.pl") else { return nil }
        return u
    }

    var kiedy: String { DatyTV.temu(data) }
}

/// Odcinek „Tydzień w regionie” (/api/v1/week): plik mp4 z tvml.pl.
struct OdcinekTV: Identifiable, Hashable {
    let id: String
    let tytul: String
    let od: String
    let doDnia: String
    let plik: URL
    let plakat: URL?

    init?(_ j: SlownikTV) {
        guard !j.s("id").isEmpty, let u = URL(string: j.s("url")) else { return nil }
        id = j.s("id")
        tytul = HtmlTV.tekst(j.s("tytul"))
        od = j.s("od")
        doDnia = j.s("do")
        plik = u
        plakat = URL(string: j.s("plakat"))
    }

    var daty: String { DatyTV.przedzial(od, doDnia) }
    var tytulDoPokazania: String { tytul.isEmpty ? "Tydzień w regionie" : tytul }
}

/// Prognoza pogody Kasi jako plik mp4 (weather/details → forecasts.videos). Nagrania z YouTube pomijamy.
struct PrognozaTV: Identifiable, Hashable {
    let id: String
    let tytulPelny: String
    let dzien: String
    let plik: URL
    let miniatura: URL?
    let opis: String

    init?(_ j: SlownikTV) {
        let mp4 = j.s("mime") == "video/mp4" || j.s("url").lowercased().hasSuffix(".mp4")
        guard j.s("type") == "file", mp4, let u = URL(string: j.s("url")) else { return nil }
        id = j.s("id").isEmpty ? j.s("url") : j.s("id")
        tytulPelny = HtmlTV.tekst(j.s("title"))
        dzien = j.s("date")
        plik = u
        miniatura = URL(string: j.s("thumbnail"))
        opis = HtmlTV.tekst(j.s("note"))
    }

    /// „Prognoza na poniedziałek, 21 grudnia 2026” (bez „Pogoda dla Leszna i powiatu leszczyńskiego: ”)
    var tytul: String {
        var t = tytulPelny
        if let r = t.range(of: ": ") { t = String(t[r.upperBound...]).trimmingCharacters(in: .whitespaces) }
        guard let pierwsza = t.first else { return "Prognoza pogody" }
        return pierwsza.uppercased() + t.dropFirst()
    }

    var data: String { DatyTV.dzienMiesiaca(dzien) }
}

struct PogodaTV {
    struct Dzien: Identifiable {
        let id: Int
        let nazwa: String
        let stan: String
        let opis: String
        let max: Double?
        let min: Double?
        let opad: Int
    }

    let temperatura: Double?
    let odczuwalna: Double?
    let wilgotnosc: Double?
    let wiatr: Double?
    let opis: String
    let stan: String
    let noc: Bool
    let wschod: String
    let zachod: String
    let dni: [Dzien]
    /// godzinowa prognoza z /weather (zapas, gdy nie ma weather/details)
    let godziny: [(czas: String, stan: String, temp: Double?, opad: Int)]

    init?(_ j: SlownikTV) {
        guard j["current"] is SlownikTV else { return nil }
        let c = j.o("current")
        temperatura = c.d("temperature")
        odczuwalna = c.d("feelsLike")
        wilgotnosc = c.d("humidity")
        wiatr = c.d("windKmh")
        stan = j.s("state").isEmpty ? j.s("icon") : j.s("state")
        opis = j.s("description").replacingOccurrences(of: " - Noc", with: "").replacingOccurrences(of: " - Dzień", with: "")
        noc = j.b("isNight")
        wschod = j.s("sunrise")
        zachod = j.s("sunset")
        dni = j.l("daily").enumerated().map { i, d in
            Dzien(id: i, nazwa: d.s("label"), stan: d.s("state").isEmpty ? d.s("icon") : d.s("state"), opis: d.s("desc"),
                  max: d.d("temp"), min: d.d("tempMin"), opad: d.i("pop"))
        }
        let lista: [SlownikTV] = (j["hourly"] as? [[SlownikTV]])?.flatMap { $0 } ?? j.l("hourly")
        godziny = lista.map { g in (czas: g.s("time"), stan: g.s("state").isEmpty ? g.s("icon") : g.s("state"), temp: g.d("temp"), opad: g.i("pop")) }
    }

    /// „Odczuwalna 1,1° · wiatr 0 km/h · wilgotność 98%”
    var warunki: String {
        var cz: [String] = []
        if let o = odczuwalna { cz.append("Odczuwalna \(DatyTV.stopnie(o))") }
        if let w = wiatr { cz.append("wiatr \(Int(w.rounded())) km/h") }
        if let h = wilgotnosc { cz.append("wilgotność \(Int(h.rounded()))%") }
        return cz.joined(separator: " · ")
    }
}

/// Godzina z weather/details (hourly48).
struct GodzinaPogodyTV: Identifiable {
    let id: Int
    let etykieta: String
    let stan: String
    let noc: Bool
    let temp: Double?
    let opad: Int
}

struct OstrzezenieTV: Identifiable {
    let id: Int
    let zdarzenie: String
    let stopien: Int
    let kolor: Color
    /// jasne tło (żółte): ciemny napis
    let jasne: Bool
    let doKiedy: Date?

    init(_ i: Int, _ j: SlownikTV) {
        id = i
        zdarzenie = HtmlTV.tekst(j.s("event"))
        stopien = max(1, j.i("level"))
        let hex = UInt32(j.s("color").replacingOccurrences(of: "#", with: ""), radix: 16) ?? 0xFFD84D
        kolor = Color(hex: hex)
        let r = Double((hex >> 16) & 0xFF) / 255, g = Double((hex >> 8) & 0xFF) / 255, b = Double(hex & 0xFF) / 255
        jasne = 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.4
        doKiedy = DatyTV.iso(j.s("to"))
    }
}

/// Transmisja „Stream FB” trwa teraz (/api/v1/live). Telewizor jej nie odtwarza: kod QR prowadzi do Facebooka.
struct NaZywoTV: Hashable {
    let tytul: String
    let adres: String

    init?(_ j: SlownikTV) {
        let a = j.s("url").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: a), let s = u.scheme?.lowercased(), s == "https" || s == "http" else { return nil }
        adres = a
        tytul = j.s("title").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Magazyn

@MainActor
final class DaneTV: ObservableObject {
    @Published var artykuly: [ArtykulTV] = []
    @Published var filmy: [FilmTV] = []
    @Published var pogoda: PogodaTV?
    @Published var ostrzezenia: [OstrzezenieTV] = []
    @Published var godzinySzczegolowe: [(czas: Date, stan: String, temp: Double?, opad: Int)] = []
    @Published var prognozy: [PrognozaTV] = []
    @Published var tydzien: [OdcinekTV] = []
    /// Program „Stream FB” nadawany teraz; nil = karty „Na żywo” nie ma.
    @Published var naZywo: NaZywoTV?
    @Published var laduje = true
    @Published var blad = false
    private var ostatnio = Date.distantPast

    func odswiez(wymus: Bool = false) async {
        if !wymus && Date().timeIntervalSince(ostatnio) < 120 { return }
        async let a = SiecTV.sprobuj("articles", ["limit": "30"])
        async let f = SiecTV.sprobuj("videos", ["limit": "30"])
        async let p = SiecTV.sprobuj("weather")
        async let s = SiecTV.sprobuj("weather/details")
        async let t = SiecTV.sprobuj("week", ["limit": "12"])
        async let l = SiecTV.sprobuj("live")
        let ja = await a, jf = await f, jp = await p, js = await s, jt = await t, jl = await l

        if let ja { artykuly = ja.l("items").map(ArtykulTV.init).filter { $0.id > 0 && !$0.tytul.isEmpty } }
        if let jf { filmy = jf.l("items").compactMap(FilmTV.init) }
        if let jp, let nowa = PogodaTV(jp) { pogoda = nowa }
        if let js {
            ostrzezenia = js.l("warnings").enumerated().map { OstrzezenieTV($0.offset, $0.element) }
            godzinySzczegolowe = js.l("hourly48").compactMap { g in
                guard let c = DatyTV.iso(g.s("time")) else { return nil }
                return (czas: c, stan: g.s("state"), temp: g.d("temperature"), opad: g.i("precipChance"))
            }
            prognozy = js.o("forecasts").l("videos").compactMap(PrognozaTV.init)
        }
        if let jt { tydzien = jt.l("odcinki").compactMap(OdcinekTV.init) }
        if let jl { naZywo = (jl["live"] as? SlownikTV).flatMap(NaZywoTV.init) }
        laduje = false
        blad = artykuly.isEmpty && filmy.isEmpty && pogoda == nil
        if !blad { ostatnio = Date() }
    }

    /// Sama transmisja (co minutę): karta „Na żywo” pojawia się i znika bez odświeżania reszty.
    func sprawdzNaZywo() async {
        guard let j = await SiecTV.sprobuj("live") else { return }
        let nowa = (j["live"] as? SlownikTV).flatMap(NaZywoTV.init)
        if nowa != naZywo { naZywo = nowa }
    }

    func artykul(_ id: Int) async -> ArtykulTV? {
        guard let j = await SiecTV.sprobuj("articles/\(id)"), j.i("id") > 0 else { return nil }
        return ArtykulTV(j)
    }

    /// Najbliższe godziny: z weather/details (48 godzin), a bez niego z godzinowej prognozy /weather.
    func godziny(_ ile: Int) -> [GodzinaPogodyTV] {
        guard let p = pogoda else { return [] }
        let wschod = DatyTV.minuty(p.wschod) ?? (7 * 60 + 30)
        let zachod = DatyTV.minuty(p.zachod) ?? (16 * 60)
        func noc(_ m: Int) -> Bool { m < wschod || m >= zachod }
        var k = Calendar(identifier: .gregorian)
        k.timeZone = DatyTV.strefa
        let teraz = k.dateInterval(of: .hour, for: Date())?.start ?? Date()
        let szcz = godzinySzczegolowe.filter { $0.czas >= teraz }.prefix(ile)
        if !szcz.isEmpty {
            return szcz.enumerated().map { i, g in
                let h = k.component(.hour, from: g.czas)
                return GodzinaPogodyTV(id: i, etykieta: i == 0 ? "Teraz" : "\(h):00", stan: g.stan, noc: noc(h * 60 + 30), temp: g.temp, opad: g.opad)
            }
        }
        return p.godziny.prefix(ile).enumerated().map { i, g in
            let m = DatyTV.minuty(String(g.czas.split(separator: "T").last ?? Substring(g.czas))) ?? 12 * 60
            return GodzinaPogodyTV(id: i, etykieta: i == 0 ? "Teraz" : "\(m / 60):00", stan: g.stan, noc: noc(m + 30), temp: g.temp, opad: g.opad)
        }
    }
}

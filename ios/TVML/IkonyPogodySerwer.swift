import SwiftUI
import UIKit

/// TVML 2.4: ikony pogody z serwera (config.weatherIcons, format 1, Panel-TVML#270), żeby nowe ikony ze strony
/// trafiały do aplikacji bez nowej wersji w sklepie (Karol 29.11: „zrób”). Plik ikony-pogody.json powstaje przy każdym
/// wdrożeniu z weather-icons.js strony: SVG w uzgodnionym podzbiorze (ścieżki M L C Q Z, transform liczbami, kolory #hex,
/// gradienty objectBoundingBox, cień feDropShadow) i animacje jako dane (keyframes, combos, timings).
/// Wbudowane obrazki (IkonyPogodyStrony) zostają zapasem: bez pola, przy innym formacie, błędzie pobrania albo parsera
/// i po wyłączeniu features.weatherIconsRemote. Plik leży w pamięci telefonu i pobiera się tylko przy nowej wersji.
@MainActor
final class IkonyPogodySerwer: ObservableObject {
    static let shared = IkonyPogodySerwer()
    @Published private(set) var zestaw: ZestawIkon?
    private var pobierana: String?

    private static var katalog: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("tvml-ikony", isDirectory: true)
    }

    /// config.weatherIcons {format, version, url} po każdym odświeżeniu; wlaczone = features.weatherIconsRemote.
    func ustaw(_ w: Slownik, wlaczone: Bool) {
        guard wlaczone, w.i("format") == 1, let url = URL(string: w.s("url")), url.scheme == "https", url.host != nil, Linki.tvml(url) else {
            zestaw = nil
            return
        }
        // wersja do nazwy pliku: tylko litery i cyfry
        let wersja = String(w.s("version").filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(40))
        guard !wersja.isEmpty else { zestaw = nil; return }
        if zestaw?.wersja == wersja || pobierana == wersja { return }
        pobierana = wersja
        Task {
            let nowy = await IkonyPogodySerwer.wczytaj(url: url, wersja: wersja)
            if pobierana == wersja { pobierana = nil }
            // błąd: zostaje to, co było (poprzednia wersja albo wbudowane)
            if let nowy { zestaw = nowy }
        }
    }

    /// Zrzuty w CI (-ekran ikony): plik z Documents/ikony-pogody.json (ios/narzedzia/ikony-pogody-test.json).
    func wczytajTestowy() async {
        guard let dok = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("ikony-pogody.json"),
              let dane = try? Data(contentsOf: dok) else { return }
        zestaw = await Task.detached { ZestawIkon.z(dane, wersja: "test") }.value
    }

    private static func wczytaj(url: URL, wersja: String) async -> ZestawIkon? {
        let plik = katalog?.appendingPathComponent("ikony-\(wersja).json")
        if let plik, let dane = try? Data(contentsOf: plik),
           let z = await Task.detached(operation: { ZestawIkon.z(dane, wersja: wersja) }).value {
            return z
        }
        var zadanie = URLRequest(url: url, timeoutInterval: 20)
        zadanie.setValue(Siec.agent, forHTTPHeaderField: "User-Agent")
        guard let (dane, odp) = try? await URLSession.shared.data(for: zadanie), (odp as? HTTPURLResponse)?.statusCode == 200,
              let z = await Task.detached(operation: { ZestawIkon.z(dane, wersja: wersja) }).value else { return nil }
        if let katalog, let plik {
            // w pamięci tylko bieżąca wersja
            try? FileManager.default.createDirectory(at: katalog, withIntermediateDirectories: true)
            for stary in (try? FileManager.default.contentsOfDirectory(at: katalog, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: stary) }
            try? dane.write(to: plik, options: .atomic)
        }
        return z
    }
}

// MARK: - Zestaw ikon (plik format 1)

final class ZestawIkon: @unchecked Sendable {
    let wersja: String
    /// klucz pogody z API (sun, cloud-sun, clear-night…) → stan zestawu i wymuszona noc
    let api: [String: (stan: String, noc: Bool?)]
    let stany: Set<String>
    /// „stan|dzien” albo „stan|noc”
    let rysunki: [String: RysunekIkony]
    /// combos: klasy elementu (tak jak w atrybucie class) → gotowa animacja
    let animacje: [String: AnimacjaIkony]

    private init(wersja: String, api: [String: (stan: String, noc: Bool?)], stany: Set<String>, rysunki: [String: RysunekIkony], animacje: [String: AnimacjaIkony]) {
        self.wersja = wersja; self.api = api; self.stany = stany; self.rysunki = rysunki; self.animacje = animacje
    }

    /// Rysunek jak WeatherIcons.resolve na stronie; nil = ikona wbudowana.
    func rysunek(_ klucz: String, noc: Bool) -> RysunekIkony? {
        let k = klucz.trimmingCharacters(in: .whitespaces).lowercased()
        let a = api[k] ?? (stany.contains(k) ? (k, nil) : ("clear", nil))
        return rysunki[a.stan + ((a.noc ?? noc) ? "|noc" : "|dzien")]
    }

    /// Cały plik albo nic: jeden zły rysunek (spoza podzbioru) odrzuca zestaw, żeby ikony nie były pomieszane.
    static func z(_ dane: Data, wersja: String) -> ZestawIkon? {
        guard let j = (try? JSONSerialization.jsonObject(with: dane)) as? Slownik, j.i("format") == 1,
              let ikony = j["icons"] as? [String: Any] else { return nil }
        var rysunki: [String: RysunekIkony] = [:]
        for (stan, v) in ikony {
            guard let pary = v as? [String: Any] else { return nil }
            for (pora, svg) in pary {
                guard pora == "day" || pora == "night", let svg = svg as? String, let r = ParserIkonySVG.rysunek(svg) else { return nil }
                rysunki[stan + (pora == "night" ? "|noc" : "|dzien")] = r
            }
        }
        guard !rysunki.isEmpty else { return nil }
        var api: [String: (stan: String, noc: Bool?)] = [:]
        for (k, v) in (j["api"] as? [String: Any]) ?? [:] {
            guard let d = v as? Slownik, !d.s("state").isEmpty else { continue }
            api[k.lowercased()] = (d.s("state"), d["night"] as? Bool)
        }
        let krzywe = ((j["timings"] as? [String: Any]) ?? [:]).compactMapValues { v -> [Double]? in
            let l = (v as? [NSNumber])?.map(\.doubleValue)
            return l?.count == 4 ? l : nil
        }
        let klatki = (j["keyframes"] as? [String: Any]) ?? [:]
        var animacje: [String: AnimacjaIkony] = [:]
        for (klasy, v) in (j["combos"] as? [String: Any]) ?? [:] {
            guard let c = v as? Slownik, let lista = klatki[c.s("name")] as? [Slownik],
                  let a = AnimacjaIkony(c, klatki: lista, krzywe: krzywe) else { continue }
            animacje[klasy] = a
        }
        let stany = Set((j["states"] as? [String]) ?? ikony.keys.map { $0 })
        return ZestawIkon(wersja: wersja, api: api, stany: stany, rysunki: rysunki, animacje: animacje)
    }
}

// MARK: - Rysunek (drzewo SVG)

enum FarbaIkony: @unchecked Sendable { case brak, kolor(Color), odnosnik(String) }

struct GradientIkony: @unchecked Sendable {
    let promieniowy: Bool
    /// liniowy: (x1, y1) i (x2, y2); promieniowy: (cx, cy) i (r, 0); liczby 0–1 względem ramki kształtu
    let a: CGPoint
    let b: CGPoint
    let gradient: Gradient
}

struct CienIkony: @unchecked Sendable { let dx: CGFloat; let dy: CGFloat; let sigma: CGFloat; let kolor: Color }

final class WezelIkony: @unchecked Sendable {
    /// nil = grupa (svg, g)
    let ksztalt: Path?
    let dzieci: [WezelIkony]
    let przeksztalcenie: CGAffineTransform
    let krycie: Double
    let wypelnienie: FarbaIkony
    let obrys: FarbaIkony
    let grubosc: CGFloat
    let koniec: CGLineCap
    let laczenie: CGLineJoin
    let cien: String?
    let klasa: String?
    /// ramka kształtu bez obrysu i bez własnego transform (objectBoundingBox, transform-box: fill-box)
    let ramka: CGRect

    init(ksztalt: Path?, dzieci: [WezelIkony], przeksztalcenie: CGAffineTransform, krycie: Double, styl: ParserIkonySVG.Styl,
         cien: String?, klasa: String?) {
        self.ksztalt = ksztalt; self.dzieci = dzieci; self.przeksztalcenie = przeksztalcenie; self.krycie = krycie
        wypelnienie = styl.wypelnienie; obrys = styl.obrys; grubosc = styl.grubosc; koniec = styl.koniec; laczenie = styl.laczenie
        self.cien = cien; self.klasa = klasa
        if let ksztalt {
            ramka = ksztalt.boundingRect
        } else {
            ramka = dzieci.reduce(CGRect.null) { $0.union($1.ramka.applying($1.przeksztalcenie)) }
        }
    }
}

struct RysunekIkony: @unchecked Sendable {
    let korzen: WezelIkony
    let gradienty: [String: GradientIkony]
    let cienie: [String: CienIkony]
}

/// Parser uzgodnionego podzbioru SVG (XMLParser). Element albo wartość spoza podzbioru = błąd całego rysunku.
final class ParserIkonySVG: NSObject, XMLParserDelegate {
    struct Styl {
        // SVG: domyślne wypełnienie czarne, obrys brak; korzeń ikon ma fill="none"
        var wypelnienie: FarbaIkony = .kolor(.black)
        var obrys: FarbaIkony = .brak
        var grubosc: CGFloat = 1
        var koniec: CGLineCap = .butt
        var laczenie: CGLineJoin = .miter
    }

    private struct Poziom {
        let element: String
        let styl: Styl
        let atrybuty: [String: String]
        var dzieci: [WezelIkony] = []
    }

    private var stos: [Poziom] = []
    private var korzen: WezelIkony?
    private var gradienty: [String: GradientIkony] = [:]
    private var cienie: [String: CienIkony] = [:]
    private var stopy: [Gradient.Stop] = []
    private var blad = false

    static func rysunek(_ svg: String) -> RysunekIkony? {
        guard let dane = svg.data(using: .utf8) else { return nil }
        let p = ParserIkonySVG()
        let x = XMLParser(data: dane)
        x.delegate = p
        guard x.parse(), !p.blad, let k = p.korzen else { return nil }
        return RysunekIkony(korzen: k, gradienty: p.gradienty, cienie: p.cienie)
    }

    func parser(_ parser: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?,
                attributes a: [String: String] = [:]) {
        let rodzic = stos.last?.styl ?? Styl()
        var styl = rodzic
        switch e {
        case "svg", "g":
            styl = dziedzicz(rodzic, a)
        case "path", "circle", "ellipse", "rect":
            styl = dziedzicz(rodzic, a)
            guard let p = ParserIkonySVG.ksztalt(e, a), let t = ParserIkonySVG.przeksztalcenie(a["transform"]) else { blad = true; break }
            let w = WezelIkony(ksztalt: p, dzieci: [], przeksztalcenie: t, krycie: ParserIkonySVG.liczba(a["opacity"]).map { Double($0) } ?? 1,
                               styl: styl, cien: ParserIkonySVG.odnosnik(a["filter"]), klasa: a["class"])
            if stos.isEmpty { blad = true } else { stos[stos.count - 1].dzieci.append(w) }
        case "linearGradient", "radialGradient":
            stopy = []
        case "stop":
            let o = ParserIkonySVG.liczba(a["offset"]) ?? 0
            guard let c = ParserIkonySVG.kolor(a["stop-color"] ?? "#000000", krycie: ParserIkonySVG.liczba(a["stop-opacity"]).map { Double($0) } ?? 1) else {
                blad = true; break
            }
            stopy.append(Gradient.Stop(color: c, location: min(max(o, stopy.last?.location ?? 0), 1)))
        case "feDropShadow":
            if let f = stos.last, f.element == "filter", let id = f.atrybuty["id"],
               let c = ParserIkonySVG.kolor(a["flood-color"] ?? "#000000", krycie: ParserIkonySVG.liczba(a["flood-opacity"]).map { Double($0) } ?? 1) {
                cienie[id] = CienIkony(dx: ParserIkonySVG.liczba(a["dx"]) ?? 2, dy: ParserIkonySVG.liczba(a["dy"]) ?? 2,
                                       sigma: ParserIkonySVG.liczba(a["stdDeviation"]) ?? 2, kolor: c)
            } else {
                blad = true
            }
        case "defs", "title", "filter":
            break
        default:
            // element spoza uzgodnionego podzbioru
            blad = true
        }
        stos.append(Poziom(element: e, styl: styl, atrybuty: a))
    }

    func parser(_ parser: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        guard let p = stos.popLast() else { blad = true; return }
        switch e {
        case "svg", "g":
            guard let t = ParserIkonySVG.przeksztalcenie(p.atrybuty["transform"]) else { blad = true; return }
            let w = WezelIkony(ksztalt: nil, dzieci: p.dzieci, przeksztalcenie: t,
                               krycie: ParserIkonySVG.liczba(p.atrybuty["opacity"]).map { Double($0) } ?? 1, styl: p.styl,
                               cien: ParserIkonySVG.odnosnik(p.atrybuty["filter"]), klasa: e == "svg" ? nil : p.atrybuty["class"])
            if stos.isEmpty { korzen = w } else { stos[stos.count - 1].dzieci.append(w) }
        case "linearGradient", "radialGradient":
            guard let id = p.atrybuty["id"], !stopy.isEmpty else { blad = true; return }
            // uzgodnione: zawsze objectBoundingBox (liczby 0–1)
            if let u = p.atrybuty["gradientUnits"], u != "objectBoundingBox" { blad = true; return }
            let l = { (k: String, d: CGFloat) in ParserIkonySVG.liczba(p.atrybuty[k]) ?? d }
            let promieniowy = e == "radialGradient"
            gradienty[id] = GradientIkony(promieniowy: promieniowy,
                                          a: promieniowy ? CGPoint(x: l("cx", 0.5), y: l("cy", 0.5)) : CGPoint(x: l("x1", 0), y: l("y1", 0)),
                                          b: promieniowy ? CGPoint(x: l("r", 0.5), y: 0) : CGPoint(x: l("x2", 1), y: l("y2", 0)),
                                          gradient: Gradient(stops: stopy))
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) { blad = true }

    // MARK: atrybuty

    private func dziedzicz(_ s: Styl, _ a: [String: String]) -> Styl {
        var n = s
        if let f = a["fill"] { if let v = ParserIkonySVG.farba(f) { n.wypelnienie = v } else { blad = true } }
        if let f = a["stroke"] { if let v = ParserIkonySVG.farba(f) { n.obrys = v } else { blad = true } }
        if let g = ParserIkonySVG.liczba(a["stroke-width"]) { n.grubosc = g }
        switch a["stroke-linecap"] { case "round": n.koniec = .round; case "square": n.koniec = .square; case "butt": n.koniec = .butt; default: break }
        switch a["stroke-linejoin"] { case "round": n.laczenie = .round; case "bevel": n.laczenie = .bevel; case "miter": n.laczenie = .miter; default: break }
        return n
    }

    static func liczba(_ s: String?) -> CGFloat? {
        guard var t = s?.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return nil }
        var procent = false
        if t.hasSuffix("%") { t.removeLast(); procent = true }
        guard let v = Double(t) else { return nil }
        return CGFloat(procent ? v / 100 : v)
    }

    static func odnosnik(_ s: String?) -> String? {
        guard let s, s.hasPrefix("url(#"), s.hasSuffix(")") else { return nil }
        return String(s.dropFirst(5).dropLast())
    }

    static func farba(_ s: String) -> FarbaIkony? {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t == "none" { return .brak }
        if let id = odnosnik(t) { return .odnosnik(id) }
        return kolor(t).map { .kolor($0) }
    }

    static func kolor(_ s: String, krycie: Double = 1) -> Color? {
        var h = s.trimmingCharacters(in: .whitespaces).lowercased()
        if h == "white" { h = "#ffffff" } else if h == "black" { h = "#000000" }
        guard h.hasPrefix("#") else { return nil }
        h.removeFirst()
        if h.count == 3 || h.count == 4 { h = h.map { "\($0)\($0)" }.joined() }
        guard h.count == 6 || h.count == 8, let v = UInt64(h, radix: 16) else { return nil }
        let a = h.count == 8 ? Double(v & 0xff) / 255 : 1
        let rgb = h.count == 8 ? v >> 8 : v
        return Color(.sRGB, red: Double((rgb >> 16) & 0xff) / 255, green: Double((rgb >> 8) & 0xff) / 255,
                     blue: Double(rgb & 0xff) / 255, opacity: a * krycie)
    }

    /// translate(x [y]), rotate(a [cx cy]), scale(x [y]), matrix(a b c d e f); same liczby, bez jednostek.
    static func przeksztalcenie(_ s: String?) -> CGAffineTransform? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return .identity }
        var wynik = CGAffineTransform.identity
        var reszta = Substring(s)
        while let otw = reszta.firstIndex(of: "("), let zam = reszta.firstIndex(of: ")") {
            let nazwa = reszta[..<otw].trimmingCharacters(in: CharacterSet(charactersIn: " ,\t\n"))
            let l = reszta[reszta.index(after: otw)..<zam].split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Double($0) }.map { CGFloat($0) }
            var t: CGAffineTransform
            switch (nazwa, l.count) {
            case ("translate", 1): t = CGAffineTransform(translationX: l[0], y: 0)
            case ("translate", 2): t = CGAffineTransform(translationX: l[0], y: l[1])
            case ("scale", 1): t = CGAffineTransform(scaleX: l[0], y: l[0])
            case ("scale", 2): t = CGAffineTransform(scaleX: l[0], y: l[1])
            case ("rotate", 1): t = CGAffineTransform(rotationAngle: l[0] * .pi / 180)
            case ("rotate", 3):
                t = CGAffineTransform(translationX: -l[1], y: -l[2])
                    .concatenating(CGAffineTransform(rotationAngle: l[0] * .pi / 180))
                    .concatenating(CGAffineTransform(translationX: l[1], y: l[2]))
            case ("matrix", 6): t = CGAffineTransform(a: l[0], b: l[1], c: l[2], d: l[3], tx: l[4], ty: l[5])
            default: return nil
            }
            // transform="A B": najpierw B, potem A
            wynik = t.concatenating(wynik)
            reszta = reszta[reszta.index(after: zam)...]
        }
        guard reszta.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return wynik
    }

    static func ksztalt(_ e: String, _ a: [String: String]) -> Path? {
        let l = { (k: String) in liczba(a[k]) ?? 0 }
        switch e {
        case "circle":
            let r = l("r")
            return r > 0 ? Path(ellipseIn: CGRect(x: l("cx") - r, y: l("cy") - r, width: 2 * r, height: 2 * r)) : Path()
        case "ellipse":
            return Path(ellipseIn: CGRect(x: l("cx") - l("rx"), y: l("cy") - l("ry"), width: 2 * l("rx"), height: 2 * l("ry")))
        case "rect":
            let r = CGRect(x: l("x"), y: l("y"), width: l("width"), height: l("height"))
            let rx = liczba(a["rx"]) ?? liczba(a["ry"]) ?? 0, ry = liczba(a["ry"]) ?? rx
            return rx > 0 || ry > 0 ? Path(roundedRect: r, cornerSize: CGSize(width: min(rx, r.width / 2), height: min(ry, r.height / 2))) : Path(r)
        case "path":
            return sciezka(a["d"] ?? "")
        default:
            return nil
        }
    }

    /// d: tylko bezwzględne M L C Q Z (uzgodnione z serwerem); po M kolejne pary to L.
    static func sciezka(_ d: String) -> Path? {
        var p = Path()
        var liczby: [CGFloat] = []
        var komenda: Character?
        var otwarta = false

        func wykonaj() -> Bool {
            guard let k = komenda else { return liczby.isEmpty }
            let n: Int
            switch k {
            case "M", "L": n = 2
            case "C": n = 6
            case "Q": n = 4
            case "Z": return liczby.isEmpty
            default: return false
            }
            guard !liczby.isEmpty, liczby.count % n == 0 else { return false }
            var i = 0
            var biezaca = k
            while i < liczby.count {
                let v = Array(liczby[i..<(i + n)])
                switch biezaca {
                case "M": p.move(to: CGPoint(x: v[0], y: v[1])); otwarta = true; biezaca = "L"
                case "L": guard otwarta else { return false }; p.addLine(to: CGPoint(x: v[0], y: v[1]))
                case "C": guard otwarta else { return false }
                    p.addCurve(to: CGPoint(x: v[4], y: v[5]), control1: CGPoint(x: v[0], y: v[1]), control2: CGPoint(x: v[2], y: v[3]))
                case "Q": guard otwarta else { return false }
                    p.addQuadCurve(to: CGPoint(x: v[2], y: v[3]), control: CGPoint(x: v[0], y: v[1]))
                default: return false
                }
                i += n
            }
            return true
        }

        var bufor = ""
        func zamknijLiczbe() -> Bool {
            guard !bufor.isEmpty else { return true }
            guard let v = Double(bufor) else { return false }
            liczby.append(CGFloat(v))
            bufor = ""
            return true
        }

        for z in d {
            if z == "M" || z == "L" || z == "C" || z == "Q" || z == "Z" {
                guard zamknijLiczbe(), wykonaj() else { return nil }
                liczby = []
                komenda = z
                if z == "Z" { p.closeSubpath(); otwarta = false }
            } else if z == " " || z == "," || z == "\n" || z == "\t" || z == "\r" {
                guard zamknijLiczbe() else { return nil }
            } else if z == "-" || z == "+" {
                // „1-2” to dwie liczby, „1e-2” jedna
                if let o = bufor.last, o != "e" && o != "E" { guard zamknijLiczbe() else { return nil } }
                bufor.append(z)
            } else if z.isNumber || z == "." || z == "e" || z == "E" {
                bufor.append(z)
            } else {
                // inne komendy (A, H, V, S, T, małe litery) są poza uzgodnionym podzbiorem
                return nil
            }
        }
        guard zamknijLiczbe(), wykonaj() else { return nil }
        return p
    }
}

// MARK: - Animacja z danych (combos + keyframes)

struct AnimacjaIkony: @unchecked Sendable {
    private struct Ruch { var tx: Double = 0, ty: Double = 0, obrot: Double = 0, sx: Double = 1, sy: Double = 1 }
    private let krycie: [(Double, Double)]
    private let ruch: [(Double, Ruch)]
    private let czas: Double
    private let opoznienie: Double
    private let kierunek: String
    private let krzywa: [Double]
    private let poczatek: CGPoint
    /// transform-box: view-box (cały obrazek 64×64) zamiast ramki elementu
    private let wPolu: Bool

    init?(_ c: Slownik, klatki: [Slownik], krzywe: [String: [Double]]) {
        czas = c.d("duration") ?? 0
        guard czas > 0 else { return nil }
        opoznienie = c.d("delay") ?? 0
        kierunek = c.s("direction")
        krzywa = krzywe[c.s("timing")] ?? [0, 0, 1, 1]
        let o = (c["originXY"] as? [NSNumber])?.map(\.doubleValue) ?? [0.5, 0.5]
        poczatek = CGPoint(x: o.first ?? 0.5, y: o.count > 1 ? o[1] : 0.5)
        wPolu = c.s("box") == "view-box"
        var k: [(Double, Double)] = []
        var r: [(Double, Ruch)] = []
        for f in klatki {
            guard let off = f.d("offset") else { continue }
            if let v = f.d("opacity") { k.append((off, v)) }
            // transform to jedna właściwość CSS: klatka z którymkolwiek składnikiem ustala wszystkie (brak = bez zmiany)
            if f["rotate"] != nil || f["translate"] != nil || f["scale"] != nil {
                var m = Ruch()
                m.obrot = f.d("rotate") ?? 0
                if let t = (f["translate"] as? [NSNumber])?.map(\.doubleValue), t.count == 2 { m.tx = t[0]; m.ty = t[1] }
                if let s = (f["scale"] as? [NSNumber])?.map(\.doubleValue), s.count == 2 { m.sx = s[0]; m.sy = s[1] }
                r.append((off, m))
            }
        }
        // brak klatki 0 albo 1: wartość wyjściowa elementu
        if !k.isEmpty {
            if k.first?.0 ?? 0 > 0 { k.insert((0, 1), at: 0) }
            if k.last?.0 ?? 1 < 1 { k.append((1, 1)) }
        }
        if !r.isEmpty {
            if r.first?.0 ?? 0 > 0 { r.insert((0, Ruch()), at: 0) }
            if r.last?.0 ?? 1 < 1 { r.append((1, Ruch())) }
        }
        krycie = k.sorted { $0.0 < $1.0 }
        ruch = r.sorted { $0.0 < $1.0 }
    }

    /// Przekształcenie i krycie w chwili t (sekundy) dla elementu o danej ramce.
    func stan(_ t: Double, ramka: CGRect) -> (CGAffineTransform, Double) {
        let lokalny = t - opoznienie
        guard lokalny >= 0 else { return (.identity, 1) }
        let cykl = lokalny / czas
        let nr = Int(cykl.rounded(.down))
        var p = cykl - cykl.rounded(.down)
        switch kierunek {
        case "reverse": p = 1 - p
        case "alternate": if nr % 2 == 1 { p = 1 - p }
        case "alternate-reverse": if nr % 2 == 0 { p = 1 - p }
        default: break
        }
        var o = 1.0
        if let (i, u) = odcinek(krycie.map(\.0), p) { o = krycie[i].1 + (krycie[i + 1].1 - krycie[i].1) * u }
        guard let (i, u) = odcinek(ruch.map(\.0), p) else { return (.identity, o) }
        let a = ruch[i].1, b = ruch[i + 1].1
        func w(_ x: Double, _ y: Double) -> Double { x + (y - x) * u }
        let pole = wPolu ? CGRect(x: 0, y: 0, width: 64, height: 64) : ramka
        let srodek = CGPoint(x: pole.minX + poczatek.x * pole.width, y: pole.minY + poczatek.y * pole.height)
        // CSS: translate(…) rotate(…) scale(…) wokół transform-origin
        let m = CGAffineTransform(translationX: -srodek.x, y: -srodek.y)
            .concatenating(CGAffineTransform(scaleX: w(a.sx, b.sx), y: w(a.sy, b.sy)))
            .concatenating(CGAffineTransform(rotationAngle: w(a.obrot, b.obrot) * .pi / 180))
            .concatenating(CGAffineTransform(translationX: w(a.tx, b.tx), y: w(a.ty, b.ty)))
            .concatenating(CGAffineTransform(translationX: srodek.x, y: srodek.y))
        return (m, o)
    }

    /// Odcinek między klatkami i postęp w nim po krzywej czasu (timing działa na każdy odcinek osobno, jak w CSS).
    private func odcinek(_ off: [Double], _ p: Double) -> (Int, Double)? {
        guard off.count >= 2 else { return nil }
        var i = 0
        while i < off.count - 2 && p > off[i + 1] { i += 1 }
        let d = off[i + 1] - off[i]
        let u = d > 0 ? min(max((p - off[i]) / d, 0), 1) : 1
        return (i, AnimacjaIkony.bezier(u, krzywa))
    }

    /// cubic-bezier(x1, y1, x2, y2): y dla danego x (bisekcja, wystarczy do animacji).
    static func bezier(_ x: Double, _ k: [Double]) -> Double {
        guard k.count == 4, !(k[0] == 0 && k[1] == 0 && k[2] == 1 && k[3] == 1) else { return x }
        func b(_ t: Double, _ p1: Double, _ p2: Double) -> Double {
            let m = 1 - t
            return 3 * m * m * t * p1 + 3 * m * t * t * p2 + t * t * t
        }
        var lo = 0.0, hi = 1.0, t = x
        for _ in 0..<24 {
            t = (lo + hi) / 2
            if b(t, k[0], k[2]) < x { lo = t } else { hi = t }
        }
        return b(t, k[1], k[3])
    }
}

// MARK: - Widok

/// Ikona z zestawu z serwera w Canvas (viewBox 64×64). ruch: animacja jak na stronie (TimelineView); bez ruchu
/// i przy „Ogranicz ruch” stan wyjściowy bez animacji.
struct IkonaZSerwera: View {
    let rysunek: RysunekIkony
    let animacje: [String: AnimacjaIkony]
    var ruch = false
    @Environment(\.accessibilityReduceMotion) private var ograniczRuch

    var body: some View {
        if ruch && !ograniczRuch {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { tl in
                plotno(tl.date.timeIntervalSinceReferenceDate)
            }
        } else {
            plotno(nil)
        }
    }

    private func plotno(_ czas: Double?) -> some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 64
            ctx.translateBy(x: (size.width - 64 * s) / 2, y: (size.height - 64 * s) / 2)
            ctx.scaleBy(x: s, y: s)
            IkonaZSerwera.rysuj(rysunek.korzen, &ctx, rysunek, animacje, czas)
        }
    }

    static func rysuj(_ w: WezelIkony, _ ctx: inout GraphicsContext, _ r: RysunekIkony, _ an: [String: AnimacjaIkony], _ czas: Double?) {
        var c = ctx
        c.concatenate(w.przeksztalcenie)
        var krycie = w.krycie
        if let czas, let k = w.klasa, let a = an[k] {
            let (t, o) = a.stan(czas, ramka: w.ramka)
            c.concatenate(t)
            krycie *= o
        }
        guard krycie > 0.001 else { return }
        let cien = w.cien.flatMap { r.cienie[$0] }
        if krycie < 0.999 || cien != nil {
            if let cien { c.addFilter(.shadow(color: cien.kolor, radius: cien.sigma, x: cien.dx, y: cien.dy)) }
            c.opacity = krycie
            c.drawLayer { warstwa in tresc(w, &warstwa, r, an, czas) }
        } else {
            tresc(w, &c, r, an, czas)
        }
    }

    private static func tresc(_ w: WezelIkony, _ c: inout GraphicsContext, _ r: RysunekIkony, _ an: [String: AnimacjaIkony], _ czas: Double?) {
        guard let p = w.ksztalt else {
            for d in w.dzieci { rysuj(d, &c, r, an, czas) }
            return
        }
        if let s = cieniowanie(w.wypelnienie, w.ramka, r) { c.fill(p, with: s) }
        if w.grubosc > 0, let s = cieniowanie(w.obrys, w.ramka, r) {
            c.stroke(p, with: s, style: StrokeStyle(lineWidth: w.grubosc, lineCap: w.koniec, lineJoin: w.laczenie))
        }
    }

    private static func cieniowanie(_ f: FarbaIkony, _ ramka: CGRect, _ r: RysunekIkony) -> GraphicsContext.Shading? {
        switch f {
        case .brak: return nil
        case .kolor(let k): return .color(k)
        case .odnosnik(let id):
            guard let g = r.gradienty[id], !ramka.isNull else { return nil }
            func punkt(_ p: CGPoint) -> CGPoint { CGPoint(x: ramka.minX + p.x * ramka.width, y: ramka.minY + p.y * ramka.height) }
            if g.promieniowy {
                return .radialGradient(g.gradient, center: punkt(g.a), startRadius: 0, endRadius: max(g.b.x * (ramka.width + ramka.height) / 2, 0.01))
            }
            return .linearGradient(g.gradient, startPoint: punkt(g.a), endPoint: punkt(g.b))
        }
    }
}

/// Zrzut w CI (-ekran ikony): wszystkie stany dzień i noc, z serwera (lewa para) obok wbudowanych (prawa para).
struct GaleriaIkonPogody: View {
    @ObservedObject private var zrodlo = IkonyPogodySerwer.shared
    private let stany = ["clear", "mostly-clear", "partly-cloudy", "overcast", "fog", "drizzle", "rain-light", "rain", "rain-heavy",
                         "freezing-rain", "snow", "sleet", "hail", "storm", "wind", "heat", "frost"]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(zrodlo.zestaw == nil ? "Ikony z serwera: brak (wbudowane)" : "Serwer: dzień, noc · wbudowane: dzień, noc")
                .czcionka(13, .bold).foregroundStyle(Barwy.tekst).padding(.bottom, 4)
            ForEach(stany, id: \.self) { s in
                HStack(spacing: 6) {
                    Text(s).czcionka(11).foregroundStyle(Barwy.slaby).frame(width: 96, alignment: .leading)
                    ForEach([false, true], id: \.self) { noc in
                        if let r = zrodlo.zestaw?.rysunek(s, noc: noc) {
                            IkonaZSerwera(rysunek: r, animacje: zrodlo.zestaw?.animacje ?? [:]).frame(width: 34, height: 34)
                        } else {
                            Color.red.opacity(0.2).frame(width: 34, height: 34)
                        }
                    }
                    Spacer().frame(width: 18)
                    ForEach([false, true], id: \.self) { noc in
                        Image(IkonyPogodyStrony.nazwa(s, noc: noc)).resizable().scaledToFit().frame(width: 34, height: 34)
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Barwy.tlo)
    }
}

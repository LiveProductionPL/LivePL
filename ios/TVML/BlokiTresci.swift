import SwiftUI
import WebKit

/// TVML 2.5 (API 1.12.0): treść artykułu i podstrony w blokach (pole blocks obok contentHtml / html).
/// Każdy blok ma type i html. Nieznany typ i raw rysują się z html w małym oknie bez JavaScriptu, więc nic nie ginie.
/// Włącza je features.articleBlocks (od 2.5); bez wyłącznika albo bez bloków zostaje dotychczasowy contentHtml.
enum BlokTresci: Hashable {
    case akapit(AttributedString)
    case srodtytul(String, poziom: Int)
    case obraz(ObrazTresci)
    case film(String)
    case cytat(String, autor: String)
    case lista(numerowana: Bool, pozycje: [AttributedString])
    case tabela(wiersze: [[String]], naglowek: Bool, html: String)
    case galeria([ObrazTresci])
    case osadzenie(adres: URL, html: String, dostawca: String)
    case html(String)

    /// Bloki z odpowiedzi API; puste akapity pomijane, blok bez wymaganych pól idzie z html.
    static func zApi(_ v: Any?) -> [BlokTresci] {
        guard let l = v as? [Slownik] else { return [] }
        return l.compactMap(BlokTresci.z)
    }

    static func z(_ j: Slownik) -> BlokTresci? {
        let html = j.s("html")
        let zapas: BlokTresci? = html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : .html(html)
        switch j.s("type") {
        case "paragraph":
            let t = TekstHtml.atrybuty(html)
            return t.characters.isEmpty ? nil : .akapit(t)
        case "heading":
            let t = Html.tekst(j.s("text").isEmpty ? html : j.s("text"))
            return t.isEmpty ? nil : .srodtytul(t, poziom: min(max(j.i("level"), 2), 4))
        case "image":
            if let o = ObrazTresci(j) { return .obraz(o) }
            return zapas
        case "video":
            let id = j.s("id")
            if j.s("provider") == "youtube", id.range(of: "^[A-Za-z0-9_-]{6,20}$", options: .regularExpression) != nil { return .film(id) }
            return zapas
        case "quote":
            let t = Html.encje(j.s("text")).trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { return zapas }
            return .cytat(t, autor: Html.encje(j.s("author")).trimmingCharacters(in: .whitespacesAndNewlines))
        case "list":
            let pozycje = ((j["items"] as? [Any]) ?? []).compactMap { $0 as? String }
                .map { TekstHtml.bezZnacznikaListy(TekstHtml.atrybuty($0)) }
                .filter { !$0.characters.isEmpty }
            if pozycje.isEmpty { return zapas }
            return .lista(numerowana: j.b("ordered"), pozycje: pozycje)
        case "table":
            let wiersze = ((j["rows"] as? [Any]) ?? []).compactMap { $0 as? [Any] }.map { w in
                w.map { k in Html.encje((k as? String) ?? (k as? NSNumber)?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
            }.filter { !$0.isEmpty }
            if wiersze.isEmpty { return zapas }
            return .tabela(wiersze: wiersze, naglowek: j.b("header"), html: html)
        case "gallery":
            let obrazy = ((j["images"] as? [Slownik]) ?? []).compactMap(ObrazTresci.init)
            if obrazy.isEmpty { return zapas }
            return .galeria(obrazy)
        case "embed":
            guard let u = URL(string: j.s("url")), let s = u.scheme?.lowercased(), s == "https" || s == "http" else { return zapas }
            return .osadzenie(adres: u, html: html, dostawca: j.s("provider").lowercased())
        default:
            // raw (np. <hr>) i każdy typ, którego ta wersja nie zna
            return zapas
        }
    }
}

/// Obraz w treści: width/height (prawie zawsze z tvml.pl) rezerwują miejsce przed pobraniem.
struct ObrazTresci: Hashable {
    let adres: URL
    let szerokosc: Double?
    let wysokosc: Double?
    let podpis: String
    let alt: String

    init?(_ j: Slownik) {
        guard let u = URL(string: j.s("url"), relativeTo: Siec.baza)?.absoluteURL, let s = u.scheme?.lowercased(), s == "https" || s == "http" else { return nil }
        adres = u
        szerokosc = j.d("width")
        wysokosc = j.d("height")
        podpis = Html.tekst(j.s("caption"))
        alt = Html.tekst(j.s("alt"))
    }

    /// szerokość / wysokość; nil, gdy serwer nie zna wymiarów
    var proporcja: CGFloat? {
        guard let w = szerokosc, let h = wysokosc, w > 0, h > 0 else { return nil }
        return CGFloat(w / h)
    }

    /// Opis dla VoiceOver; nazwa pliku (np. „387542…_n.jpg”) to nie opis.
    var opis: String {
        alt.range(of: #"\.(jpe?g|png|gif|webp|avif)$"#, options: [.regularExpression, .caseInsensitive]) == nil ? alt : ""
    }
}

/// Akapit z kontraktu: tylko <b>, <i>, <a href>, <br> (także <strong>, <em>), tekst z encjami.
enum TekstHtml {
    private static let znacznik = try! NSRegularExpression(pattern: #"<(/?)([a-zA-Z][a-zA-Z0-9]*)\b([^>]*)>"#)
    private static let href = try! NSRegularExpression(pattern: #"href\s*=\s*(?:"([^"]*)"|'([^']*)')"#, options: .caseInsensitive)

    static func atrybuty(_ html: String) -> AttributedString {
        var wynik = AttributedString()
        var grube = 0, pochyle = 0
        var linki: [URL?] = []
        let ns = html as NSString
        var od = 0
        func dodaj(_ surowy: String) {
            var t = Html.encje(surowy.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression))
            if t.hasPrefix(" "), let l = wynik.characters.last, l == " " || l == "\n" { t.removeFirst() }
            guard !t.isEmpty else { return }
            var k = AttributedString(t)
            var styl: InlinePresentationIntent = []
            if grube > 0 { styl.insert(.stronglyEmphasized) }
            if pochyle > 0 { styl.insert(.emphasized) }
            if !styl.isEmpty { k.inlinePresentationIntent = styl }
            if let u = linki.compactMap({ $0 }).last { k.link = u }
            wynik += k
        }
        for m in znacznik.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > od { dodaj(ns.substring(with: NSRange(location: od, length: m.range.location - od))) }
            od = m.range.location + m.range.length
            let zamyka = ns.substring(with: m.range(at: 1)) == "/"
            switch ns.substring(with: m.range(at: 2)).lowercased() {
            case "b", "strong": grube = max(0, grube + (zamyka ? -1 : 1))
            case "i", "em": pochyle = max(0, pochyle + (zamyka ? -1 : 1))
            case "br":
                if !zamyka {
                    while let l = wynik.characters.last, l == " " { wynik.removeSubrange(wynik.characters.index(before: wynik.endIndex)..<wynik.endIndex) }
                    wynik += AttributedString("\n")
                }
            case "a":
                if zamyka { if !linki.isEmpty { linki.removeLast() } } else { linki.append(adres(ns.substring(with: m.range(at: 3)))) }
            default:
                break
            }
        }
        if od < ns.length { dodaj(ns.substring(from: od)) }
        return przytnij(wynik)
    }

    /// Edytor wpisuje czasem „- ” na początku punktu listy; aplikacja rysuje własny punktor.
    static func bezZnacznikaListy(_ a: AttributedString) -> AttributedString {
        var a = a
        for z in ["- ", "– ", "— ", "• "] {
            if String(a.characters.prefix(z.count)) == z {
                a.removeSubrange(a.startIndex..<a.characters.index(a.startIndex, offsetBy: z.count))
                break
            }
        }
        return przytnij(a)
    }

    /// Adres z href: pełne https (serwer zamienia względne), mailto: i tel:; inne pomijane.
    private static func adres(_ atrybuty: String) -> URL? {
        let ns = atrybuty as NSString
        guard let m = href.firstMatch(in: atrybuty, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let r = m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range(at: 2)
        guard r.location != NSNotFound else { return nil }
        let surowy = Html.encje(ns.substring(with: r)).trimmingCharacters(in: .whitespaces)
        guard let u = URL(string: surowy, relativeTo: Siec.baza)?.absoluteURL else { return nil }
        switch u.scheme?.lowercased() {
        case "https", "http", "mailto", "tel": return u
        default: return nil
        }
    }

    private static func przytnij(_ a: AttributedString) -> AttributedString {
        var a = a
        while let c = a.characters.first, c.isWhitespace { a.removeSubrange(a.startIndex..<a.characters.index(after: a.startIndex)) }
        while let c = a.characters.last, c.isWhitespace { a.removeSubrange(a.characters.index(before: a.endIndex)..<a.endIndex) }
        return a
    }
}

/// Bloki treści natywnie: akapity z pogrubieniem, kursywą i linkami (przez Trasę, mailto/tel do systemu),
/// śródtytuły h2–h4, obrazy z podpisem, filmy z YouTube, cytaty, listy, tabele do 4 kolumn, galerie i osadzenia.
struct BlokiTresciWidok: View {
    @EnvironmentObject private var m: Magazyn
    /// przeglądarka zdjęć ekranu (artykuł: wszystkie zdjęcia artykułu); bez niej własna, ze zdjęć tych bloków
    @Environment(\.otworzZdjecie) private var otworzZRodzica
    @Environment(\.podkreslLinki) private var podkresl
    @Environment(\.wiekszeOdstepy) private var odstepy
    let bloki: [BlokTresci]
    var wielkosc: CGFloat = 18
    /// artykuł: pierwszy akapit półgruby, jak w dotychczasowym widoku treści
    var pogrubPierwszy = false
    @State private var film: String?
    @State private var zdjecie: WybraneZdjecie?

    /// odstęp między wierszami; przy „Większych odstępach” (WCAG 1.4.12) wyraźnie większy, do tego odstęp liter
    private func wiersze(_ x: CGFloat) -> CGFloat { wielkosc * (odstepy ? x + 0.4 : x) }
    private var litery: CGFloat { odstepy ? wielkosc * 0.04 : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: odstepy ? wielkosc * 1.4 : 14) {
            ForEach(Array(bloki.enumerated()), id: \.offset) { i, b in
                blok(b, pierwszy: i == 0)
            }
        }
        .environment(\.otworzZdjecie, otworzZRodzica ?? OtworzZdjecie { zdjecie = WybraneZdjecie(id: $0) })
        .background {
            Color.clear.fullScreenCover(item: $zdjecie) { w in
                PrzegladZdjec(zdjecia: BlokTresci.zdjecia(bloki), start: w.id).environmentObject(m)
            }
        }
        .environment(\.openURL, OpenURLAction { u in
            let s = u.scheme?.lowercased()
            if s == "mailto" || s == "tel" { return .systemAction }
            m.otworzAdres(u)
            return .handled
        })
        .fullScreenCover(item: Binding(get: { film.map { FilmId(id: $0) } }, set: { film = $0?.id })) { f in
            Odtwarzacz(adres: URL(string: "https://www.youtube-nocookie.com/embed/\(f.id)?playsinline=1&rel=0")!)
        }
    }

    @ViewBuilder private func blok(_ b: BlokTresci, pierwszy: Bool) -> some View {
        switch b {
        case .akapit(let t):
            Text(t.zPodkreslonymiLinkami(podkresl))
                .czcionka(wielkosc, pierwszy && pogrubPierwszy ? .semibold : .regular)
                .lineSpacing(wiersze(0.4))
                .tracking(litery)
                .foregroundStyle(Barwy.tekst)
                .tint(Barwy.link)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .srodtytul(let t, let poziom):
            // h2 +6, h3 +4, h4 +2 względem tekstu (wcześniej każdy śródtytuł +4)
            Text(t)
                .czcionkaNaglowka(wielkosc + CGFloat(10 - 2 * poziom))
                .foregroundStyle(Barwy.tekst)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 4)
        case .obraz(let o):
            ObrazTresciWidok(obraz: o)
        case .film(let id):
            Button { film = id } label: {
                ZStack {
                    Obraz(url: URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg"))
                    Image(systemName: "play.circle.fill").font(.system(size: 54)).foregroundStyle(.white, Barwy.zloto)
                }
                .frame(maxWidth: .infinity).aspectRatio(16.0 / 9.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .accessibilityLabel(Napisy.t("app.playVideo", "Odtwórz film"))
        case .cytat(let t, let autor):
            VStack(alignment: .leading, spacing: 6) {
                Text(t)
                    .czcionka(wielkosc - 1, .medium)
                    .lineSpacing(wiersze(0.3))
                    .tracking(litery)
                    .foregroundStyle(Barwy.tekst)
                    .textSelection(.enabled)
                if !autor.isEmpty {
                    Text(autor.hasPrefix("—") || autor.hasPrefix("–") ? autor : "— " + autor)
                        .czcionka(wielkosc - 3, .semibold).foregroundStyle(Barwy.slaby)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 14).padding(.vertical, 4)
            .overlay(alignment: .leading) { Barwy.zloto.frame(width: 3) }
        case .lista(let numerowana, let pozycje):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(pozycje.enumerated()), id: \.offset) { n, p in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(numerowana ? "\(n + 1)." : "•").czcionka(wielkosc, .bold).foregroundStyle(Barwy.zloto)
                        Text(p.zPodkreslonymiLinkami(podkresl))
                            .czcionka(wielkosc)
                            .lineSpacing(wiersze(0.3))
                            .tracking(litery)
                            .foregroundStyle(Barwy.tekst)
                            .tint(Barwy.link)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        case .tabela(let wiersze, let naglowek, let html):
            if (wiersze.map(\.count).max() ?? 0) <= 4 {
                TabelaTresci(wiersze: wiersze, naglowek: naglowek, wielkosc: wielkosc)
            } else {
                FragmentHtml(html: html, wielkosc: wielkosc)
            }
        case .galeria(let obrazy):
            GaleriaTresci(obrazy: obrazy)
        case .osadzenie(let adres, let html, let dostawca):
            OsadzenieTresci(adres: adres, html: html, dostawca: dostawca, wielkosc: wielkosc)
        case .html(let h):
            FragmentHtml(html: h, wielkosc: wielkosc)
        }
    }
}

struct ObrazTresciWidok: View {
    let obraz: ObrazTresci

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let p = obraz.proporcja {
                    Color.clear.aspectRatio(p, contentMode: .fit)
                } else {
                    Color.clear.frame(height: 220)
                }
            }
            .frame(maxWidth: .infinity)
            .overlay { Obraz(url: Siec.obraz(obraz.adres.absoluteString, szerokosc: 1200)) }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .accessibilityElement()
            .accessibilityLabel(obraz.opis)
            .accessibilityHidden(obraz.opis.isEmpty)
            .powiekszaZdjecie(obraz.adres.absoluteString, opis: obraz.opis)
            if !obraz.podpis.isEmpty {
                Text(obraz.podpis).czcionka(12).foregroundStyle(Barwy.slaby)
            }
        }
    }
}

/// Tabela natywnie (do 4 kolumn): nagłówek pogrubiony na tle, wiersze w paski na całą wysokość, ramka jak karty.
/// Szerokość kolumny według treści: najdłuższe słowo mieści się w całości, krótka kolumna (np. „1.”) nie zabiera miejsca.
struct TabelaTresci: View {
    let wiersze: [[String]]
    let naglowek: Bool
    let wielkosc: CGFloat
    @State private var dostepna: CGFloat = 0

    private var kolumny: Int { wiersze.map(\.count).max() ?? 0 }
    private var rozmiar: CGFloat { max(wielkosc - 3, 13) }

    /// Szerokości kolumn: cała treść w jednym wierszu, gdy się mieści; inaczej najdłuższe słowo plus część reszty
    /// według tego, ile kolumnie brakuje do jednego wiersza.
    private var szerokosci: [CGFloat] {
        let n = kolumny
        guard n > 0, dostepna > 0 else { return [] }
        let znak = rozmiar * 0.6, odstep: CGFloat = 16
        var najmniej: [CGFloat] = [], naturalnie: [CGFloat] = []
        for c in 0..<n {
            let komorki = wiersze.compactMap { c < $0.count ? $0[c] : nil }
            let slowo = komorki.flatMap { $0.split(whereSeparator: { $0.isWhitespace }) }.map(\.count).max() ?? 1
            let wiersz = komorki.flatMap { $0.split(separator: "\n") }.map(\.count).max() ?? 1
            najmniej.append(CGFloat(slowo) * znak + odstep)
            naturalnie.append(CGFloat(max(wiersz, slowo)) * znak + odstep)
        }
        let sumaN = naturalnie.reduce(0, +), sumaM = najmniej.reduce(0, +)
        if sumaN <= dostepna { return naturalnie.map { $0 * dostepna / sumaN } }
        if sumaM >= dostepna { return najmniej.map { $0 * dostepna / sumaM } }
        let potrzeby = (0..<n).map { naturalnie[$0] - najmniej[$0] }
        let sumaP = max(potrzeby.reduce(0, +), 1)
        return (0..<n).map { najmniej[$0] + (dostepna - sumaM) * potrzeby[$0] / sumaP }
    }

    var body: some View {
        let w = szerokosci
        Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(Array(wiersze.enumerated()), id: \.offset) { r, wiersz in
                GridRow {
                    ForEach(0..<kolumny, id: \.self) { c in
                        Text(c < wiersz.count ? wiersz[c] : "")
                            .czcionka(rozmiar, r == 0 && naglowek ? .bold : .regular)
                            .foregroundStyle(Barwy.tekst)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 8).padding(.vertical, 7)
                            .frame(width: c < w.count ? w[c] : nil, alignment: .leading)
                            .frame(maxWidth: c < w.count ? nil : .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(tlo(r))
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Barwy.ramka))
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { dostepna = $0 }
    }

    private func tlo(_ r: Int) -> Color {
        if r == 0 && naglowek { return Barwy.ramka }
        return r % 2 == 1 ? Color.clear : Barwy.tlo.opacity(0.6)
    }
}

/// Galeria: jeden obraz jak zwykły obraz, kilka w poziomym pasku z numerem „1/5”; stuknięcie otwiera przeglądarkę zdjęć.
struct GaleriaTresci: View {
    let obrazy: [ObrazTresci]

    var body: some View {
        if obrazy.count == 1 {
            ObrazTresciWidok(obraz: obrazy[0])
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(Array(obrazy.enumerated()), id: \.offset) { i, o in
                        Color.clear
                            .frame(width: 240 * min(max(o.proporcja ?? 1.5, 0.6), 1.8), height: 240)
                            .overlay { Obraz(url: Siec.obraz(o.adres.absoluteString, szerokosc: 800)) }
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(alignment: .bottomTrailing) {
                                Text("\(i + 1)/\(obrazy.count)")
                                    .font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(.black.opacity(0.55), in: Capsule())
                                    .padding(8)
                            }
                            .accessibilityElement()
                            .accessibilityLabel(o.opis.isEmpty ? "\(i + 1)/\(obrazy.count)" : o.opis)
                            .powiekszaZdjecie(o.adres.absoluteString, opis: o.opis.isEmpty ? "\(i + 1)/\(obrazy.count)" : o.opis)
                    }
                }
            }
            .frame(height: 240)
        }
    }
}

/// Osadzenie z WordPressa. Gdy html to sam link (tak przychodzi z tvml.pl) albo dostawca „tvml”:
/// karta z „Zobacz na tvml.pl” (przez Trasę, np. artykuł w aplikacji) albo „Otwórz w Safari”.
/// Prawdziwe osadzenie (iframe, blockquote, script) w małym oknie z JavaScriptem, a pod nim ta sama karta.
struct OsadzenieTresci: View {
    @EnvironmentObject private var m: Magazyn
    let adres: URL
    let html: String
    let dostawca: String
    let wielkosc: CGFloat

    private var prawdziwe: Bool {
        dostawca != "tvml" && html.range(of: #"<(iframe|blockquote|script)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if prawdziwe { FragmentHtml(html: html, wielkosc: wielkosc, js: true) }
            Button { m.otworzAdres(adres) } label: { karta }
                .buttonStyle(.plain)
        }
    }

    private var karta: some View {
        HStack(spacing: 12) {
            Image(systemName: ikona)
                .font(.system(size: 18, weight: .semibold)).foregroundStyle(Barwy.zloto)
                .frame(width: 40, height: 40)
                .background(Barwy.zloto.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(nazwa).czcionka(15, .bold).foregroundStyle(Barwy.tekst)
                Text((adres.host ?? "") + adres.path)
                    .czcionka(12).foregroundStyle(Barwy.slaby).lineLimit(1).truncationMode(.middle)
                Text(dostawca == "tvml" ? Napisy.t("app.seeOnWebsite", "Zobacz na tvml.pl") : Napisy.t("app.openInSafari", "Otwórz w Safari"))
                    .czcionka(13, .semibold).foregroundStyle(Barwy.link)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Barwy.slaby)
        }
        .padding(12)
        .background(Barwy.tlo, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
        .accessibilityElement(children: .combine)
    }

    private var nazwa: String {
        switch dostawca {
        case "tvml": return "TVML.PL"
        case "facebook": return "Facebook"
        case "instagram": return "Instagram"
        case "x": return "X"
        case "tiktok": return "TikTok"
        case "spotify": return "Spotify"
        case "vimeo": return "Vimeo"
        default: return adres.host?.replacingOccurrences(of: "www.", with: "") ?? "Link"
        }
    }

    private var ikona: String {
        switch dostawca {
        case "tvml": return "newspaper"
        case "facebook": return "f.circle"
        case "instagram": return "camera"
        case "x": return "x.circle"
        case "tiktok", "spotify": return "music.note"
        case "vimeo": return "play.rectangle"
        default: return "link"
        }
    }
}

/// Fragment HTML (raw, nieznany typ, tabela szersza niż 4 kolumny, osadzenie) w małym oknie o wysokości treści,
/// w kolorach i wielkości tekstu aplikacji. Bez JavaScriptu (osadzenia z nim), bez zapisu ciasteczek na stałe.
struct FragmentHtml: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.colorScheme) private var schemat
    @Environment(\.colorSchemeContrast) private var kontrast
    @Environment(\.dynamicTypeSize) private var rozmiarTekstu
    @Environment(\.podkreslLinki) private var podkresl
    let html: String
    let wielkosc: CGFloat
    var js = false
    @State private var wysokosc: CGFloat = 44

    var body: some View {
        // wielkość jak reszta tekstu (wcześniej stała, bez „Większego tekstu”); kolory i linki jak w Barwy
        FragmentHtmlWidok(html: html, js: js, ciemny: schemat == .dark, wielkosc: Dostepnosc.skaluj(wielkosc, rozmiarTekstu),
                          kontrast: kontrast == .increased || Dostepnosc.kontrast, podkresl: podkresl, wysokosc: $wysokosc) { m.otworzAdres($0) }
            .frame(height: wysokosc)
            .frame(maxWidth: .infinity)
    }
}

struct FragmentHtmlWidok: UIViewRepresentable {
    let html: String
    let js: Bool
    let ciemny: Bool
    let wielkosc: CGFloat
    var kontrast = false
    var podkresl = false
    @Binding var wysokosc: CGFloat
    let link: (URL) -> Void

    func makeCoordinator() -> Koordynator { Koordynator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let k = WKWebViewConfiguration()
        k.defaultWebpagePreferences.allowsContentJavaScript = js
        k.websiteDataStore = .nonPersistent()
        k.applicationNameForUserAgent = Siec.agent
        let w = WKWebView(frame: .zero, configuration: k)
        w.navigationDelegate = context.coordinator
        w.uiDelegate = context.coordinator
        w.isOpaque = false
        w.backgroundColor = .clear
        w.scrollView.backgroundColor = .clear
        w.scrollView.isScrollEnabled = false
        return w
    }

    func updateUIView(_ w: WKWebView, context: Context) {
        context.coordinator.rodzic = self
        let klucz = "\(html.hashValue)|\(ciemny)|\(wielkosc)|\(kontrast)|\(podkresl)"
        guard context.coordinator.zaladowane != klucz else { return }
        context.coordinator.zaladowane = klucz
        w.loadHTMLString(FragmentHtmlWidok.strona(html, ciemny: ciemny, wielkosc: wielkosc, kontrast: kontrast, podkresl: podkresl),
                         baseURL: URL(string: "https://tvml.pl/"))
    }

    static func strona(_ tresc: String, ciemny: Bool, wielkosc: CGFloat, kontrast: Bool = false, podkresl: Bool = false) -> String {
        let (tekst, slaby, link, ramka, linki) = Dostepnosc.css(ciemny: ciemny, kontrast: kontrast, podkresl: podkresl)
        return """
        <!doctype html><html lang="pl"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
        html { -webkit-text-size-adjust: 100%; }
        body { margin: 0; padding: 0; font-family: -apple-system, system-ui, sans-serif; font-size: \(Int(wielkosc.rounded()))px;
               line-height: 1.5; color: \(tekst); background: transparent; overflow-wrap: anywhere; }
        body > :first-child { margin-top: 0; } body > :last-child { margin-bottom: 0; }
        p { margin: 0 0 .8em; }
        a { color: \(link); \(linki) }
        img, iframe, video { max-width: 100%; height: auto; border-radius: 8px; }
        figure { margin: 0; }
        table { display: block; max-width: 100%; overflow-x: auto; border-collapse: collapse; font-size: .85em; }
        td, th { border: 1px solid \(ramka); padding: 6px 8px; text-align: left; vertical-align: top; white-space: nowrap; }
        blockquote { margin: 0; padding-left: 12px; border-left: 3px solid \(ramka); color: \(slaby); }
        hr { border: 0; border-top: 1px solid \(ramka); margin: .6em 0; }
        ul, ol { padding-left: 1.3em; margin: 0; }
        </style></head><body>\(tresc)</body></html>
        """
    }

    final class Koordynator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var rodzic: FragmentHtmlWidok
        var zaladowane = ""
        init(_ rodzic: FragmentHtmlWidok) { self.rodzic = rodzic }

        /// Wysokość treści; kilka razy, bo obrazy i osadzenia dochodzą po wczytaniu.
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            for opoznienie in [0.0, 0.5, 1.5, 3.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + opoznienie) { [weak self, weak webView] in
                    webView?.evaluateJavaScript("Math.ceil(document.body.getBoundingClientRect().height)") { wynik, _ in
                        guard let self, let h = (wynik as? NSNumber).map({ CGFloat($0.doubleValue) }), h > 0 else { return }
                        let nowa = min(max(h, 20), 4000)
                        if abs(nowa - self.rodzic.wysokosc) > 1 { self.rodzic.wysokosc = nowa }
                    }
                }
            }
        }

        /// Stuknięty link (także w ramce osadzenia) idzie do aplikacji, nie do tego okna.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated, let u = navigationAction.request.url {
                decisionHandler(.cancel)
                let link = rodzic.link
                DispatchQueue.main.async { link(u) }
                return
            }
            decisionHandler(.allow)
        }

        /// target="_blank" i window.open: też do aplikacji.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let u = navigationAction.request.url {
                let link = rodzic.link
                DispatchQueue.main.async { link(u) }
            }
            return nil
        }
    }
}

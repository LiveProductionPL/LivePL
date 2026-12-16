// Treść artykułu (HTML) dla natywnego edytora, jak Tresc.kt. Zasada: czego redaktor nie ruszył, wraca co do znaku.
// Akapity, nagłówki i proste listy są do pisania; reszta (zdjęcia, filmy, tabele, osadzone posty, nietypowy HTML)
// zostaje jako stały blok, który można tylko przesunąć albo usunąć.
import Foundation

/// Kawałek tekstu z otwartymi znacznikami, np. ["<a href=…>", "<strong>"], od zewnętrznego.
struct Kawalek: Equatable {
    var t: String
    var g: [String]
}

/// `o` = znaczniki otwierające: "<p>", "<h2>", "<ul><li>", "" (tekst bez akapitu). `raw` = oryginalny zapis.
final class Akapit {
    let o: String
    let k: [Kawalek]
    var raw: String
    init(_ o: String, _ k: [Kawalek], raw: String = "") { self.o = o; self.k = k; self.raw = raw }
    var lista: Bool { Tresc.lista(o) }
}

class BlokTresci {}

final class BlokTekstu: BlokTresci {
    /// Akapity z wczytania, potrzebne do oddania nietkniętych bez zmian.
    fileprivate(set) var stare: [Akapit]
    var nowe: [Akapit]
    init(_ stare: [Akapit], nowe: [Akapit]? = nil) { self.stare = stare; self.nowe = nowe ?? stare }
}

final class BlokStaly: BlokTresci, Identifiable {
    var raw: String
    let widoczny: Bool
    init(_ raw: String, widoczny: Bool) { self.raw = raw; self.widoczny = widoczny }
}

enum Tresc {
    private static let bloki = Set(("p h1 h2 h3 h4 h5 h6 div section article blockquote ul ol li figure figcaption table thead tbody tr td th hr " +
        "iframe pre video audio form header footer aside main nav dl dt dd center").components(separatedBy: " "))
    private static let wTekscie = Set("a b strong i em u s del ins span small sub sup mark code font cite q abbr time".components(separatedBy: " "))
    private static let puste = Set("br img hr input wbr source track col embed area link meta".components(separatedBy: " "))
    private static let encje: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}", "ndash": "–", "mdash": "—", "hellip": "…", "bdquo": "„",
        "rdquo": "”", "ldquo": "“", "lsquo": "‘", "rsquo": "’", "sbquo": "‚", "laquo": "«", "raquo": "»", "oacute": "ó", "Oacute": "Ó", "bull": "•",
        "middot": "·", "deg": "°", "copy": "©", "reg": "®", "trade": "™", "euro": "€", "sect": "§", "times": "×", "shy": "\u{AD}", "eacute": "é",
        "ouml": "ö", "uuml": "ü", "auml": "ä", "szlig": "ß",
    ]
    /// Łamanie wiersza wewnątrz akapitu (<br>); pole tekstu iPhone'a rozumie ten znak tak samo.
    static let br = "\u{2028}"

    private enum Rodzaj { case tekst, otw, zam, pusty, inny }
    private struct Zeton { let r: Rodzaj; let n: String; let a: Int; let b: Int }

    // Liczymy w jednostkach UTF-16, a nie w znakach Swifta: "\r\n" albo litera z osobnym ogonkiem to dla Swifta jeden znak.
    private typealias H = [UInt16]

    private static func litera(_ c: UInt16) -> Bool { (97...122).contains(c) || (65...90).contains(c) }
    private static func cyfra(_ c: UInt16) -> Bool { (48...57).contains(c) }
    private static func bialy(_ c: UInt16) -> Bool { c == 32 || c == 10 || c == 9 || c == 13 }
    private static func napis(_ h: H, _ a: Int, _ b: Int) -> String { String(decoding: h[a..<b], as: UTF16.self) }

    private static func znajdz(_ h: H, _ s: String, od: Int) -> Int? {
        let w = Array(s.utf16)
        guard h.count >= w.count, od <= h.count - w.count else { return nil }
        for i in od...(h.count - w.count) {
            var j = 0
            while j < w.count {
                let c = h[i + j]
                guard c == w[j] || (litera(c) && (c | 32) == w[j]) else { break }
                j += 1
            }
            if j == w.count { return i }
        }
        return nil
    }

    private static func zetony(_ h: H) -> [Zeton]? {
        var o: [Zeton] = []
        let n = h.count
        var i = 0
        var t = 0
        func tekst(_ k: Int) { if k > t { o.append(Zeton(r: .tekst, n: "", a: t, b: k)) } }
        while i < n {
            if h[i] != 60 { i += 1; continue }
            if i + 3 < n, h[i + 1] == 33, h[i + 2] == 45, h[i + 3] == 45 {
                guard let k = znajdz(h, "-->", od: i) else { return nil }
                tekst(i)
                o.append(Zeton(r: .inny, n: "", a: i, b: k + 3))
                i = k + 3
                t = i
                continue
            }
            let zam = i + 1 < n && h[i + 1] == 47
            let j = i + (zam ? 2 : 1)
            if j >= n || !litera(h[j]) { i += 1; continue }
            var m = j
            while m < n, litera(h[m]) || cyfra(h[m]) { m += 1 }
            let nazwa = napis(h, j, m).lowercased()
            var cudz: UInt16 = 0
            while m < n, cudz != 0 || h[m] != 62 {
                if cudz != 0 { if h[m] == cudz { cudz = 0 } } else if h[m] == 34 || h[m] == 39 { cudz = h[m] }
                m += 1
            }
            if m >= n { return nil }
            m += 1
            tekst(i)
            if !zam, nazwa == "script" || nazwa == "style" {
                guard let k = znajdz(h, "</\(nazwa)>", od: m) else { return nil }
                m = k + nazwa.utf16.count + 3
                o.append(Zeton(r: .inny, n: nazwa, a: i, b: m))
            } else {
                o.append(Zeton(r: zam ? .zam : puste.contains(nazwa) ? .pusty : .otw, n: nazwa, a: i, b: m))
            }
            i = m
            t = m
        }
        tekst(n)
        return o
    }

    private static func odkoduj(_ s: String) -> String? {
        guard s.contains("&") else { return s }
        let u = Array(s.unicodeScalars)
        var o = String.UnicodeScalarView()
        var i = 0
        while i < u.count {
            guard u[i] == "&" else { o.append(u[i]); i += 1; continue }
            var k = i + 1
            while k < u.count, k - i <= 10, u[k] != ";" { k += 1 }
            let e = k < u.count && u[k] == ";" && k - i <= 10 ? String(String.UnicodeScalarView(u[(i + 1)..<k])) : ""
            let srodek = e.hasPrefix("#") ? String(e.dropFirst()) : e
            guard !srodek.isEmpty, srodek.utf16.allSatisfy({ litera($0) || cyfra($0) }) else { o.append("&"); i += 1; continue }
            if e.hasPrefix("#") {
                let x = e.lowercased().hasPrefix("#x") ? UInt32(e.dropFirst(2), radix: 16) : UInt32(e.dropFirst())
                guard let x, x >= 32, let z = Unicode.Scalar(x) else { return nil }
                o.append(z)
            } else {
                guard let z = encje[e] else { return nil } // nieznana encja: lepiej nie ruszać całego akapitu
                o.append(contentsOf: z.unicodeScalars)
            }
            i = k + 1
        }
        return String(o)
    }

    private static func zakoduj(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;", options: .literal).replacingOccurrences(of: "<", with: "&lt;", options: .literal)
            .replacingOccurrences(of: ">", with: "&gt;", options: .literal).replacingOccurrences(of: "\u{A0}", with: "&nbsp;", options: .literal)
            .replacingOccurrences(of: br, with: "<br>", options: .literal)
    }

    static func nazwa(_ tag: String) -> String {
        String(decoding: tag.utf16.dropFirst().prefix { litera($0) || cyfra($0) }, as: UTF16.self).lowercased()
    }

    static func lista(_ o: String) -> Bool { let n = nazwa(o); return n == "ul" || n == "ol" }

    private static func dodaj(_ o: inout [Kawalek], _ t: String, _ g: [String]) {
        if let l = o.last, l.g == g { o[o.count - 1].t += t } else { o.append(Kawalek(t: t, g: g)) }
    }

    private static func kawalki(_ h: H, _ z: [Zeton], _ a: Int, _ b: Int) -> [Kawalek]? {
        var o: [Kawalek] = []
        var stos: [String] = []
        var spacja = true
        for t in z[a..<b] {
            switch t.r {
            case .tekst:
                var s: H = []
                for c in h[t.a..<t.b] {
                    if bialy(c) { if !spacja { s.append(32) }; spacja = true } else { s.append(c); spacja = false }
                }
                guard let d = odkoduj(String(decoding: s, as: UTF16.self)) else { return nil }
                if d.utf16.contains(0x2028) || d.utf16.contains(0x2029) { return nil }
                if !d.isEmpty { dodaj(&o, d, stos) }
            case .pusty where t.n == "br":
                dodaj(&o, br, stos)
                spacja = true
            case .otw where wTekscie.contains(t.n): stos.append(napis(h, t.a, t.b))
            case .zam where !stos.isEmpty && nazwa(stos[stos.count - 1]) == t.n: stos.removeLast()
            default: return nil
            }
        }
        if !stos.isEmpty { return nil }
        if let l = o.last, l.t.utf16.last == 32 {
            o.removeLast()
            let t = String(decoding: l.t.utf16.dropLast(), as: UTF16.self)
            if !t.isEmpty { o.append(Kawalek(t: t, g: l.g)) }
        }
        return o
    }

    private static func wnetrze(_ k: [Kawalek]) -> String {
        var s = ""
        var st: [String] = []
        for x in k {
            var w = 0
            while w < st.count, w < x.g.count, st[w] == x.g[w] { w += 1 }
            for q in st[w...].reversed() { s += "</" + nazwa(q) + ">" }
            for q in x.g[w...] { s += q }
            st = x.g
            s += zakoduj(x.t)
        }
        for q in st.reversed() { s += "</" + nazwa(q) + ">" }
        return s
    }

    /// Część przed ostatnim "<li": "<ul class=…>"; dla zwykłego akapitu pusta.
    private static func poczatekListy(_ o: String) -> String {
        guard lista(o), let r = o.range(of: "<li", options: [.caseInsensitive, .backwards]) else { return "" }
        return String(o[..<r.lowerBound])
    }

    private static func kanon(_ a: Akapit) -> String {
        let koniec = a.o.isEmpty ? "" : a.lista ? "</li></" + nazwa(a.o) + ">" : "</" + nazwa(a.o) + ">"
        return a.o + wnetrze(a.k) + koniec
    }

    private static func pasuje(_ s: String, _ wzor: String) -> Bool { s.range(of: wzor, options: [.regularExpression, .caseInsensitive]) != nil }

    static func takieSame(_ a: String, _ b: String) -> Bool { a.utf16.elementsEqual(b.utf16) }

    static func rozloz(_ html: String) -> [BlokTresci] {
        let h = Array(html.utf16)
        if h.allSatisfy(bialy) { return h.isEmpty ? [] : [BlokStaly(html, widoczny: false)] }
        guard let z = zetony(h) else { return [BlokStaly(html, widoczny: true)] }
        var o: [BlokTresci] = []

        func akapit(_ a: Akapit) {
            if let l = o.last as? BlokTekstu { l.stare.append(a); l.nowe.append(a) } else { o.append(BlokTekstu([a])) }
        }
        func doklej(_ s: String) {
            if let l = o.last as? BlokTekstu { l.stare[l.stare.count - 1].raw += s }
            else if let l = o.last as? BlokStaly { l.raw += s }
            else { o.append(BlokStaly(s, widoczny: false)) }
        }
        func para(_ i: Int) -> Int? {
            var g = 0
            for j in i..<z.count where z[j].n == z[i].n {
                if z[j].r == .otw { g += 1 } else if z[j].r == .zam { g -= 1; if g == 0 { return j } }
            }
            return nil
        }
        func elementy(_ i: Int, _ k: Int, _ otw: String) -> [Akapit]? {
            var w: [Akapit] = []
            var j = i + 1
            while j < k {
                let t = z[j]
                if t.r == .tekst, h[t.a..<t.b].allSatisfy(bialy) { j += 1; continue }
                guard t.r == .otw, t.n == "li", let e = para(j), e <= k, let q = kawalki(h, z, j + 1, e) else { return nil }
                w.append(Akapit(otw + napis(h, t.a, t.b), q))
                j = e + 1
            }
            return w.isEmpty ? nil : w
        }
        func luzne(_ i: Int, _ j: Int) {
            let u = Array(h[z[i].a..<z[j - 1].b])
            if u.allSatisfy(bialy) { doklej(String(decoding: u, as: UTF16.self)); return }
            // stare wpisy: pusty wiersz dzieli akapity
            var grupy: [H] = []
            var od = 0
            var p = 0
            while p < u.count {
                guard u[p] == 10 else { p += 1; continue }
                var q = p
                var nowych = 0
                while q < u.count, bialy(u[q]) { if u[q] == 10 { nowych += 1 }; q += 1 }
                if nowych > 1 { grupy.append(Array(u[od..<q])); od = q }
                p = q
            }
            if od < u.count { grupy.append(Array(u[od...])) }
            var w: [[Kawalek]] = []
            for g in grupy {
                guard let zz = zetony(g), let q = kawalki(g, zz, 0, zz.count) else { o.append(BlokStaly(String(decoding: u, as: UTF16.self), widoczny: true)); return }
                w.append(q)
            }
            for (g, q) in zip(grupy, w) {
                let raw = String(decoding: g, as: UTF16.self)
                if q.isEmpty { doklej(raw) } else { akapit(Akapit("", q, raw: raw)) }
            }
        }
        func idz(_ a: Int, _ b: Int) -> Bool {
            var i = a
            while i < b {
                let t = z[i]
                if t.r == .inny { o.append(BlokStaly(napis(h, t.a, t.b), widoczny: t.n == "script")); i += 1; continue }
                if !bloki.contains(t.n) {
                    var j = i
                    while j < b, z[j].r != .inny, !bloki.contains(z[j].n) { j += 1 }
                    luzne(i, j)
                    i = j
                    continue
                }
                if t.r == .zam { return false }
                if t.r == .pusty { o.append(BlokStaly(napis(h, t.a, t.b), widoczny: true)); i += 1; continue }
                guard let k = para(i), k < b else { return false }
                let raw = napis(h, t.a, z[k].b)
                let otw = napis(h, t.a, t.b)
                let osadzony = t.n == "blockquote" && pasuje(otw, "class\\s*=")
                let naglowek = ["h1", "h2", "h3", "h4", "h5", "h6"].contains(t.n)
                if !osadzony, naglowek || ["p", "div", "blockquote"].contains(t.n), let w = kawalki(h, z, i + 1, k) {
                    akapit(Akapit(otw, w, raw: raw))
                    i = k + 1
                    continue
                }
                if t.n == "ul" || t.n == "ol", let l = elementy(i, k, otw) {
                    l[0].raw = raw
                    l.forEach(akapit)
                    i = k + 1
                    continue
                }
                if !osadzony, ["div", "section", "article", "blockquote"].contains(t.n), pasuje(napis(h, t.b, z[k].b), "<(p|h[1-6]|ul|ol|div)\\b"),
                   !pasuje(raw, "<(iframe|script|style|object|embed|video|form)\\b") {
                    o.append(BlokStaly(otw, widoczny: false))
                    if !idz(i + 1, k) { return false }
                    o.append(BlokStaly(napis(h, z[k].a, z[k].b), widoczny: false))
                    i = k + 1
                    continue
                }
                o.append(BlokStaly(raw, widoczny: true))
                i = k + 1
            }
            return true
        }
        // Bezpiecznik: gdyby cokolwiek się nie zgadzało, całość zostaje nietknięta.
        guard idz(0, z.count), takieSame(zloz(o), html) else { return [BlokStaly(html, widoczny: true)] }
        return o
    }

    private struct Jednostka { let lista: String; var k: String; var raw: String; let pusta: Bool }

    private static func jednostki(_ ak: [Akapit]) -> [Jednostka] {
        var o: [Jednostka] = []
        for a in ak {
            let l = poczatekListy(a.o)
            if !l.isEmpty, let ost = o.last, ost.lista == l {
                o[o.count - 1].k = String(ost.k.dropLast(5)) + String(a.o.dropFirst(l.count)) + wnetrze(a.k) + "</li></" + nazwa(l) + ">"
                o[o.count - 1].raw += a.raw
            } else { o.append(Jednostka(lista: l, k: kanon(a), raw: a.raw, pusta: a.k.isEmpty)) }
        }
        return o
    }

    private static func zlozTekst(_ b: BlokTekstu) -> String {
        let s = jednostki(b.stare)
        let n = jednostki(b.nowe)
        if s.map(\.k) == n.map(\.k) { return b.stare.map(\.raw).joined() }
        var zapas: [String: [String]] = [:]
        for x in s { zapas[x.k, default: []].append(x.raw) }
        return n.map { x in
            if let r = zapas[x.k]?.first { zapas[x.k]?.removeFirst(); return r }
            if x.pusta { return "" }
            return pasuje(x.k, "^<(p|h[1-6]|ul|ol|div|blockquote)\\b") ? x.k + "\n" : "<p>" + x.k + "</p>\n"
        }.joined()
    }

    static func zloz(_ b: [BlokTresci]) -> String {
        b.map { x in (x as? BlokTekstu).map(zlozTekst) ?? (x as? BlokStaly)?.raw ?? "" }.joined()
    }

    // MARK: - Stałe bloki: opis, zdjęcie, opis zdjęcia (alt)

    private static let img = "<img\\b(?:\"[^\"]*\"|'[^']*'|[^'\">])*>"

    private static func atrybut(_ tag: String, _ n: String) -> String {
        guard let w = try? NSRegularExpression(pattern: "\\s\(n)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')", options: .caseInsensitive),
              let m = w.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)) else { return "" }
        let r = m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range(at: 2)
        let s = (tag as NSString).substring(with: r)
        return odkoduj(s) ?? s
    }

    static func zdjecia(_ raw: String) -> [String] {
        guard let w = try? NSRegularExpression(pattern: img, options: .caseInsensitive) else { return [] }
        return w.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)).map { atrybut((raw as NSString).substring(with: $0.range), "src") }.filter { !$0.isEmpty }
    }

    static func opisZdjecia(_ raw: String) -> String {
        raw.range(of: img, options: [.regularExpression, .caseInsensitive]).map { atrybut(String(raw[$0]), "alt") } ?? ""
    }

    static func zOpisem(_ raw: String, _ opis: String) -> String {
        guard let r = raw.range(of: img, options: [.regularExpression, .caseInsensitive]) else { return raw }
        let czysty = zakoduj(opis.replacingOccurrences(of: br, with: " ").replacingOccurrences(of: "\n", with: " ")).replacingOccurrences(of: "\"", with: "&quot;")
        let bez = String(raw[r]).replacingOccurrences(of: "\\salt\\s*=\\s*(?:\"[^\"]*\"|'[^']*')", with: "", options: [.regularExpression, .caseInsensitive])
        return raw.replacingCharacters(in: r, with: bez.prefix(4) + " alt=\"" + czysty + "\"" + bez.dropFirst(4))
    }

    static func opisStalego(_ raw: String) -> String {
        let bez = raw.replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression)
        let tekst = (odkoduj(bez) ?? "").replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        let m = raw.lowercased()
        let ile = zdjecia(raw).count
        let typ: String
        if pasuje(raw, "youtu\\.?be|<video|vimeo|dailymotion") { typ = "Film" }
        else if ["twitter", "instagram", "facebook", "tiktok"].contains(where: m.contains) { typ = "Osadzony post" }
        else if m.contains("<iframe") { typ = "Osadzona strona" }
        else if m.contains("<table") { typ = "Tabela" }
        else if m.hasPrefix("<hr") { typ = "Linia" }
        else if m.hasPrefix("<script") { typ = "Kod osadzenia" }
        else if ile > 1 { typ = "Galeria, zdjęć: \(ile)" }
        else if ile == 1 { typ = "Zdjęcie" }
        else { typ = "Fragment do edycji w panelu" }
        return tekst.isEmpty ? typ : typ + ": " + tekst.prefix(160)
    }

    private static func doAtrybutu(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func htmlZdjecia(_ adres: String) -> String { "<figure><img src=\"" + doAtrybutu(adres) + "\" alt=\"\"></figure>\n" }

    /// Znacznik linku z adresu wpisanego przez redaktora; nil = to nie jest adres.
    static func link(_ adres: String) -> String? {
        var a = adres.trimmingCharacters(in: .whitespacesAndNewlines)
        if a.isEmpty || a.contains(where: { $0.isWhitespace || $0 == "<" || $0 == ">" }) { return nil }
        if !pasuje(a, "^(https?://|mailto:|tel:|/)") {
            if a.contains(":") || !a.contains(".") { return nil }
            a = (a.contains("@") ? "mailto:" : "https://") + a
        }
        return "<a href=\"" + doAtrybutu(a) + "\">"
    }

    static func adresLinku(_ tag: String) -> String { atrybut(tag, "href") }
}

#if DEBUG
/// Te same próbki co TrescTest.kt. Sprawdzane przy zrzutach z symulatora (zrzut-panel-studio.sh), bo aplikacja nie ma osobnych testów.
enum TrescProba {
    static let probki = [
        "<p>A <b>b <i>c</i></b> d</p>\n<p>Ala &amp; kot&nbsp;x &lt;tag&gt;</p>", "tekst bez akapitu<br><br>drugi", "pierwszy\n\ndrugi <strong>x</strong>\n\ntrzeci",
        "<ul>\n<li>a</li>\n<li>b <a href=\"x?a=1&amp;b=2\">l</a></li>\n</ul><ul><li>c</li></ul>", "<ul><li>a<ul><li>b</li></ul></li></ul>",
        "<p>a<p>b</p>", "<div>x", "</p>", "<p>5 < 6 & 7 > 3</p>",
        "<div class=\"w\"><p>a</p><h2>b</h2></div><blockquote class=\"twitter-tweet\"><p>t</p></blockquote><script async src=\"x\"></script>",
        "<p><img src=\"a.jpg\"></p><p></p><p><br></p>", "<!-- wp:paragraph -->\n<p>x</p>\n<!-- /wp:paragraph -->", "<p>&foobar; x</p>", "<p title=\"a>b\">x</p>",
        "<P>Duże</P>", "", "  \n", "<p>a</p>\r\n\r\n<p>b</p>\r\n", "<table><tr><td>1</td></tr></table>\n<p>po</p>",
    ]

    private static func popraw(_ h: String, _ i: Int, _ d: String) -> String {
        let b = Tresc.rozloz(h)
        guard let t = b.lazy.compactMap({ $0 as? BlokTekstu }).first else { return "brak tekstu" }
        t.nowe = t.stare.enumerated().map { n, a in
            var k = a.k
            if n == i { k[k.count - 1].t += d }
            return Akapit(a.o, k)
        }
        return Tresc.zloz(b)
    }

    static func bledy() -> [String] {
        var z: [String] = []
        for h in probki {
            let b = Tresc.rozloz(h)
            for t in b.compactMap({ $0 as? BlokTekstu }) { t.nowe = t.stare.map { Akapit($0.o, $0.k) } }
            if !Tresc.takieSame(Tresc.zloz(b), h) { z.append("zmieniona próbka: " + h) }
        }
        func rowne(_ a: String, _ b: String) { if !Tresc.takieSame(a, b) { z.append("jest: \(a) ma być: \(b)") } }
        rowne(popraw("<p class=\"x\">a</p>\n<p>b&nbsp;&amp; <em>c</em></p>", 0, "!"), "<p class=\"x\">a!</p>\n<p>b&nbsp;&amp; <em>c</em></p>")
        rowne(popraw("pierwszy\n\ndrugi\n\ntrzeci", 1, "!"), "pierwszy\n\n<p>drugi!</p>\ntrzeci")
        rowne(popraw("<ul>\n<li>a</li>\n<li>b</li>\n</ul>", 1, "!"), "<ul><li>a</li><li>b!</li></ul>\n")
        rowne(popraw("<p>a</p>", 0, " <b>"), "<p>a &lt;b&gt;</p>\n")
        rowne(Tresc.zOpisem("<figure><img src=\"/u/1.jpg\" alt=\"x\"></figure>", "Rynek \"A\""), "<figure><img alt=\"Rynek &quot;A&quot;\" src=\"/u/1.jpg\"></figure>")
        rowne(Tresc.link(" https://x.pl/?a=1&b=2 ") ?? "", "<a href=\"https://x.pl/?a=1&amp;b=2\">")
        if Tresc.link("javascript:alert(1)") != nil { z.append("link javascript") }
        return z
    }
}
#endif

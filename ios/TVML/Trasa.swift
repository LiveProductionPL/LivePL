import SwiftUI
import UIKit

/// TVML 2.4: jedna trasa dla każdego adresu, który przysyła serwer: push (pole url), belka motywu, baner i kafelki
/// Startu, blok i zakładka „Strona”, komunikat redakcji, linki w podstronach i Universal Links (plan z „Programy LivePL”
/// 28.11, Karol: „Tak, przekaż”). Ścieżki są takie jak na tvml.pl (.htaccess w Panel-TVML), także stare *.html?….
/// Nieznany adres tvml.pl otwiera się w oknie aplikacji (?widok=app), obce domeny w Safari, a mailto: i tel: w systemie.
enum Trasa: Hashable {
    case start
    case artykul(Int)
    /// podstrona redakcji /strona/{slug}
    case strona(String)
    case pogoda
    /// zakładka Wideo (/lista/wideo, /wideo)
    case wideo
    /// jeden film (/wideo/{id}, /film/{id}); id z YouTube albo z API
    case film(String)
    /// lista kategorii (/lista/{kategoria}, /lista/{sekcja}/{kategoria})
    case kategoria(String)
    /// subportal (/{slug}, np. /sport), gdy panel go zna; inaczej strona w oknie aplikacji
    case portal(String)
    case fotorelacje
    case ogloszenia
    /// najczęściej czytane (/lista/czytane)
    case najczytniejsze
    case wydarzenia
    case wydarzenie(Int)
    case sonda(String)
    /// powiat: lista gmin (/okreg, /powiat) albo jedna gmina (/okreg/{tag})
    case powiat(String?)
    /// zakładka dolnego paska po id z panelu (/app/zakladka/{id}, tvml://zakladka/{id})
    case zakladka(String)
    case podglad(String)
    /// formularz „Zgłoś zdarzenie” (tvml.pl/#alert)
    case alert
    /// TVML 2.14: okno ze zgodą na lokalizację dla widżetu „Moje położenie” (tvml://polozenie, stuknięcie w widżet)
    case polozenieWidzetu
    case wAplikacji(URL)
    case naZewnatrz(URL)

    /// nil: adres, którego aplikacja nie otwiera (np. tvml:// z nieznaną nazwą).
    static func z(_ url: URL) -> Trasa? {
        let schemat = url.scheme?.lowercased()
        var czesci: [String]
        if schemat == "tvml" {
            // tvml://preview?t=…, tvml://artykul/123, tvml://zakladka/wideo: nazwa w miejscu hosta
            czesci = [url.host ?? ""] + url.pathComponents.filter { $0 != "/" }
            if czesci.first == "preview" { czesci = ["app", "podglad"] }
        } else if (schemat == nil || schemat == "https" || schemat == "http") && Linki.tvml(url) {
            czesci = url.pathComponents.filter { $0 != "/" }
        } else if let film = Trasa.filmYouTube(url) {
            // youtube.com/watch?v=…, youtu.be/…: odtwarzacz aplikacji (kontrakt serwera 2.4)
            return .film(film)
        } else {
            return .naZewnatrz(url)
        }
        czesci = czesci.map { $0.removingPercentEncoding ?? $0 }.filter { !$0.isEmpty }
        // wersje językowe strony (/uk/…, /en/…) prowadzą do tych samych ekranów
        if let j = czesci.first, j == "uk" || j == "en" { czesci.removeFirst() }
        let q = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: true)?.queryItems ?? []).map { ($0.name, $0.value ?? "") },
                           uniquingKeysWith: { a, _ in a })
        // stare adresy z panelu: artykul.html?id=, strona.html?slug=, lista.html?sekcja=&kategoria=, okreg.html?tag=
        if czesci.count == 1, czesci[0].hasSuffix(".html") {
            let nazwa = String(czesci[0].dropLast(5))
            czesci = [nazwa == "index" ? "" : nazwa]
            for k in ["id", "slug", "sekcja", "kategoria", "tag"] { if let v = q[k], !v.isEmpty { czesci.append(v) } }
            czesci = czesci.filter { !$0.isEmpty }
        }
        let wAplikacji: Trasa? = schemat == "tvml" ? nil : .wAplikacji(Trasa.wWidokuApp(url))

        guard let pierwsza = czesci.first?.lowercased() else {
            if url.fragment == "alert" || url.fragment == "zglos-zdarzenie" { return .alert }
            // /?sonda={pollId}: strona nie ma osobnej strony sondy
            if let s = q["sonda"], !s.isEmpty { return .sonda(s) }
            if let s = q["site"], !s.isEmpty { return .portal(s) }
            return .start
        }
        let druga = czesci.count > 1 ? czesci[1] : nil
        let trzecia = czesci.count > 2 ? czesci[2] : nil
        switch pierwsza {
        case "artykul":
            guard let s = druga, let id = Int(s.prefix(while: { $0.isASCII && $0.isNumber })), id > 0 else { return wAplikacji }
            return .artykul(id)
        case "strona":
            guard let s = druga else { return wAplikacji }
            return .strona(s)
        case "index":
            return .start
        case "pogoda":
            return .pogoda
        case "wideo", "film", "filmy":
            guard let id = druga else { return .wideo }
            return .film(id)
        case "wydarzenia", "wydarzenie":
            // /wydarzenia?id=N (adres ze strony), /wydarzenia/N na zapas
            if let v = q["id"], let id = Int(v), id > 0 { return .wydarzenie(id) }
            guard let s = druga else { return .wydarzenia }
            if let id = Int(s.prefix(while: { $0.isASCII && $0.isNumber })), id > 0 { return .wydarzenie(id) }
            return .wydarzenia
        case "sonda", "sondy":
            guard let id = druga else { return wAplikacji }
            return .sonda(id)
        case "okreg", "powiat", "gmina":
            return .powiat(druga)
        case "lista":
            switch druga?.lowercased() {
            case nil: return wAplikacji
            case "wideo": return .wideo
            case "fotorelacje": return .fotorelacje
            case "ogloszenia": return .ogloszenia
            case "czytane", "najczesciej-czytane": return .najczytniejsze
            case "wydarzenia": return .wydarzenia
            case "powiat", "gmina", "okreg": return .powiat(trzecia)
            default: return .kategoria(trzecia ?? druga ?? "")
            }
        case "kategoria":
            guard let s = druga else { return wAplikacji }
            return .kategoria(s)
        case "ogloszenia":
            return .ogloszenia
        case "fotorelacje":
            return .fotorelacje
        case "alert", "zglos-zdarzenie":
            return .alert
        case "polozenie":
            return .polozenieWidzetu
        case "zakladka", "tab":
            guard let id = druga else { return nil }
            return .zakladka(id)
        case "app":
            if druga == "podglad", let t = q["t"] { return .podglad(t) }
            if druga == "zakladka", let id = trzecia { return .zakladka(id) }
            return wAplikacji
        default:
            // jeden człon, np. /sport: subportal z panelu (Magazyn.kategoriePortali); reszta w oknie aplikacji
            if czesci.count == 1 && schemat != "tvml" { return .portal(czesci[0]) }
            return wAplikacji
        }
    }

    /// Adres tvml.pl w wersji dla aplikacji: ?widok=app (bez banera „Pobierz aplikację”, z JavaScriptem w HtmlWidok).
    static func wWidokuApp(_ url: URL) -> URL { dopisz(url, ["widok": "app"]) }

    /// Parametry dopisane do adresu tvml.pl (te, których jeszcze nie ma); adres względny dostaje https://tvml.pl.
    static func dopisz(_ url: URL, _ parametry: [String: String]) -> URL {
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return url }
        if c.scheme == nil || c.scheme == "http" { c.scheme = "https" }
        if c.host == nil { c.host = "tvml.pl" }
        if !c.path.hasPrefix("/") { c.path = "/" + c.path }
        var q = c.queryItems ?? []
        for (k, v) in parametry.sorted(by: { $0.key > $1.key }) where !q.contains(where: { $0.name == k }) {
            q.append(URLQueryItem(name: k, value: v))
        }
        c.queryItems = q
        return c.url ?? url
    }

    /// Identyfikator filmu z adresu YouTube (watch?v=, youtu.be/, shorts/, embed/); nil dla innych adresów.
    static func filmYouTube(_ url: URL) -> String? {
        guard url.scheme == "https" || url.scheme == "http", let h = url.host?.lowercased() else { return nil }
        let czesci = url.pathComponents.filter { $0 != "/" }
        var id: String?
        if h == "youtu.be" {
            id = czesci.first
        } else if h == "youtube.com" || h.hasSuffix(".youtube.com") || h == "youtube-nocookie.com" || h.hasSuffix(".youtube-nocookie.com") {
            if czesci.first == "watch" {
                id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "v" }?.value
            } else if let p = czesci.first, ["shorts", "embed", "live"].contains(p), czesci.count > 1 {
                id = czesci[1]
            }
        }
        guard let id, (6...20).contains(id.count),
              id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
        return id
    }
}

extension Magazyn {
    /// Adres z serwera albo z linku w aplikacji (Trasa). Każde miejsce w aplikacji woła tylko to.
    func otworzAdres(_ url: URL) {
        guard let t = Trasa.z(url) else { return }
        idz(t, adres: url)
    }

    /// Push z adresem przy starcie aplikacji: trasa czeka na pierwszy config (zakładki, gminy, subportale).
    func otworzAdresPoStarcie(_ url: URL) {
        if konfigGotowa { otworzAdres(url) } else { odlozonyAdres = url }
    }

    func idz(_ t: Trasa, adres: URL) {
        // zakładka „web” z tym adresem (np. tvml.pl/wydarzenia) ma pierwszeństwo przed ekranem aplikacji (kontrakt 2.4)
        if Linki.tvml(adres), adres.host != nil, let z = zakladkaWWW(adres) {
            zakladka = z.id
            return
        }
        switch t {
        case .start:
            naStart()
        case .artykul(let id):
            Task { @MainActor in
                if let a = await artykul(id) { otworz(a) } else { otworz(EkranWiecej.www(Trasa.wWidokuApp(adres))) }
            }
        case .strona(let slug):
            // zakładka z tą podstroną (target „page”), jeśli jest
            if let z = zakladki.first(where: { $0.cel == .strona(slug) }) { zakladka = z.id } else { otworz(EkranWiecej.strona(slug)) }
        case .pogoda:
            pokaz(.pogoda)
        case .wideo:
            if wlaczona("video") { pokaz(.wideo) }
        case .film(let id):
            if !wlaczona("video") {
                if Trasa.filmYouTube(adres) != nil { UIApplication.shared.open(adres) }
            } else if let f = filmy.first(where: { $0.id == id }) {
                filmDoOtwarcia = f
            } else if id.count == 11, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) {
                // film spoza pierwszych 15: identyfikator YouTube wystarczy do odtwarzacza
                filmDoOtwarcia = Film(["youtubeId": id])
            } else {
                pokaz(.wideo)
            }
        case .kategoria(let slug):
            pokazKategorie(slug)
        case .portal(let slug):
            if kategoriePortali[slug] != nil { pokazKategorie(slug) } else { otworz(EkranWiecej.www(Trasa.wWidokuApp(adres))) }
        case .fotorelacje:
            otworz(EkranWiecej.fotorelacje)
        case .ogloszenia:
            otworz(EkranWiecej.ogloszenia)
        case .najczytniejsze:
            otworz(EkranWiecej.najczytniejsze)
        case .wydarzenia:
            otworz(EkranWiecej.wydarzenia)
        case .wydarzenie(let id):
            Task { @MainActor in
                // z listy kalendarza, a gdy go tam nie ma, z /api/v1/events/{id}
                var znalezione = wydarzenia.first { $0.id == id }
                if znalezione == nil { znalezione = await wydarzenie(id) }
                if let w = znalezione {
                    if let a = w.artykulId, let art = await artykul(a) { otworz(art) } else { otworz(EkranWiecej.wydarzenie(w)) }
                } else {
                    otworz(EkranWiecej.wydarzenia)
                }
            }
        case .sonda(let id):
            if wlaczona("polls") { otworz(EkranWiecej.sonda(id)) }
        case .powiat(let tag):
            if let tag, let g = gminy.first(where: { $0.id.caseInsensitiveCompare(tag) == .orderedSame }) {
                sciezki[zakladka, default: NavigationPath()].append(g)
            } else {
                otworz(EkranWiecej.powiat)
            }
        case .zakladka(let id):
            if let z = zakladki.first(where: { $0.id == id }) { zakladka = z.id }
        case .podglad(let token):
            if Podglad.poprawny(token) { Task { await rozpocznijPodglad(token) } }
        case .alert:
            if wlaczona("alerts") { oknoStrony = StronaWWW(sciezka: "#alert") }
        case .polozenieWidzetu:
            arkuszPolozenia = true
        case .wAplikacji(let u):
            otworz(EkranWiecej.www(u))
        case .naZewnatrz(let u):
            UIApplication.shared.open(u)
        }
    }

    /// Zakładka „web” z tą samą ścieżką (bez /uk/, /en/ i końcowego „/”).
    private func zakladkaWWW(_ u: URL) -> ZakladkaApp? {
        func sciezka(_ x: URL) -> String {
            var c = x.pathComponents.filter { $0 != "/" }
            if let j = c.first, j == "uk" || j == "en" { c.removeFirst() }
            return c.joined(separator: "/").lowercased()
        }
        // adres z parametrami (np. /wydarzenia?id=5) albo kotwicą prowadzi do swojego ekranu, a nie do zakładki
        let parametry = (URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? []).filter { !["widok", "motyw"].contains($0.name) }
        let szukana = sciezka(u)
        guard !szukana.isEmpty, parametry.isEmpty, u.fragment == nil else { return nil }
        return zakladki.first { if case .www(let w) = $0.cel { return sciezka(w) == szukana } else { return false } }
    }

    /// Kategoria albo subportal: zakładka z panelu, jeśli jest, a jeśli nie, lista na bieżącej zakładce.
    private func pokazKategorie(_ slug: String) {
        if let z = zakladki.first(where: { $0.cel == .kategoria(slug) }) {
            zakladka = z.id
            return
        }
        let tytul = kategorie.first { $0.slug == slug }?.nazwa ?? nazwyKategorii[slug] ?? slug.replacingOccurrences(of: "-", with: " ").capitalized
        otworz(EkranWiecej.kategoria(slug, tytul))
    }
}

/// Strona tvml.pl w oknie aplikacji (adres spoza ekranów aplikacji), w wersji dla aplikacji (?widok=app) i motywie aplikacji.
struct StronaWAplikacji: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.dismiss) private var wroc
    @Environment(\.colorScheme) private var schemat
    let adres: URL
    /// false: zakładka „web” z panelu (TVML 2.4), bez „Wróć”
    var zPowrotem = true
    @State private var blad = false

    private var zMotywem: URL {
        guard var c = URLComponents(url: adres, resolvingAgainstBaseURL: false) else { return adres }
        var q = c.queryItems ?? []
        if !q.contains(where: { $0.name == "motyw" }) { q.append(URLQueryItem(name: "motyw", value: schemat == .dark ? "ciemny" : "jasny")) }
        c.queryItems = q
        return c.url ?? adres
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if zPowrotem {
                Button { wroc() } label: {
                    HStack(spacing: 2) { Image(systemName: "chevron.left"); Text(Napisy.t("app.back", "Wróć")) }
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(Barwy.tekst).frame(height: 44)
                }
                .padding(.horizontal, 16)
            }
            if blad {
                VStack(spacing: 12) {
                    Text(Napisy.t("app.pageLoadError", "Nie udało się wczytać strony.")).czcionka(15).foregroundStyle(Barwy.slaby)
                    Button(Napisy.t("app.openInSafari", "Otwórz w Safari")) { UIApplication.shared.open(adres) }
                        .czcionka(15, .semibold)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HtmlWidok(zrodlo: .adres(zMotywem), ciemny: schemat == .dark, link: { m.otworzAdres($0) }, blad: { blad = true })
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Barwy.tlo)
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// Wszystkie wydarzenia z kalendarza (/wydarzenia): wydarzenie z artykułem otwiera artykuł, bez niego ekran wydarzenia.
struct ListaWydarzen: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.dismiss) private var wroc
    @State private var laduje = true

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Button { wroc() } label: {
                    HStack(spacing: 2) { Image(systemName: "chevron.left"); Text(Napisy.t("app.back", "Wróć")) }
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(Barwy.tekst).frame(height: 44)
                }
                Text(Napisy.t("app.events", "Kalendarz wydarzeń")).czcionkaNaglowka(26).foregroundStyle(Barwy.tekst)
                if laduje && m.wydarzenia.isEmpty { ProgressView().frame(maxWidth: .infinity, minHeight: 200) }
                else if m.wydarzenia.isEmpty { Text(Napisy.t("app.noEvents", "Brak nadchodzących wydarzeń.")).foregroundStyle(Barwy.slaby) }
                VStack(spacing: 0) {
                    ForEach(Array(m.wydarzenia.enumerated()), id: \.element.id) { i, w in
                        Button { otworz(w) } label: { WierszWydarzenia(wydarzenie: w) }.buttonStyle(.plain)
                        if i < m.wydarzenia.count - 1 { Barwy.ramka.frame(height: 1) }
                    }
                }
                .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
            }
            .padding(16)
        }
        .background(Barwy.tlo)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            if m.wydarzenia.isEmpty { await m.wczytajWydarzenia() }
            laduje = false
        }
    }

    private func otworz(_ w: Wydarzenie) {
        guard let id = w.artykulId else { m.otworz(EkranWiecej.wydarzenie(w)); return }
        Task { @MainActor in
            if let a = await m.artykul(id) { m.otworz(a) } else { m.otworz(EkranWiecej.wydarzenie(w)) }
        }
    }
}

/// Jedna sonda z adresu (/sonda/{id}): ten sam widok co blok poll na Starcie.
struct EkranSondy: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.dismiss) private var wroc
    let blok: BlokStartu
    @State private var laduje = true

    init(id: String) {
        blok = BlokStartu(id: "sonda-" + id, typ: "poll", tytul: "", ukryjTytul: false, limit: 0, kategoria: nil, ankieta: id)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                Button { wroc() } label: {
                    HStack(spacing: 2) { Image(systemName: "chevron.left"); Text(Napisy.t("app.back", "Wróć")) }
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(Barwy.tekst).frame(height: 44)
                }
                if laduje && m.spotlight[blok.id] == nil { ProgressView().frame(maxWidth: .infinity, minHeight: 200) }
                BlokSpotlight(blok: blok, strona: Binding(get: { m.oknoStrony }, set: { m.oknoStrony = $0 }))
            }
            .padding(16)
        }
        .background(Barwy.tlo)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await m.wczytajSpotlight(blok)
            laduje = false
        }
    }
}

/// Najczęściej czytane (/lista/czytane).
struct ListaNajczytniejszych: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.dismiss) private var wroc

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Button { wroc() } label: {
                    HStack(spacing: 2) { Image(systemName: "chevron.left"); Text(Napisy.t("app.back", "Wróć")) }
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(Barwy.tekst).frame(height: 44)
                }
                Text(Napisy.t("app.mostRead", "Najczęściej czytane")).czcionkaNaglowka(26).foregroundStyle(Barwy.tekst)
                if m.najczytniejsze.isEmpty { ProgressView().frame(maxWidth: .infinity, minHeight: 200) }
                ForEach(m.najczytniejsze) { a in
                    NavigationLink(value: a) { WierszArtykulu(artykul: a) }.buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .background(Barwy.tlo)
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// Powiat: wszystkie gminy (/okreg, /powiat); gmina otwiera jej wiadomości.
struct ListaPowiatu: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.dismiss) private var wroc

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                Button { wroc() } label: {
                    HStack(spacing: 2) { Image(systemName: "chevron.left"); Text(Napisy.t("app.back", "Wróć")) }
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(Barwy.tekst).frame(height: 44)
                }
                Text(Napisy.t("app.county", "Powiat")).czcionkaNaglowka(26).foregroundStyle(Barwy.tekst)
                ForEach(m.gminy) { g in
                    NavigationLink(value: g) {
                        HStack(spacing: 10) {
                            AsyncImage(url: g.herb) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
                                .frame(width: 26, height: 30)
                            Text(g.nazwa).czcionka(16, .semibold).foregroundStyle(Barwy.tekst)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Barwy.slaby)
                        }
                        .padding(.horizontal, 14).frame(minHeight: 52)
                        .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .background(Barwy.tlo)
        .toolbar(.hidden, for: .navigationBar)
    }
}

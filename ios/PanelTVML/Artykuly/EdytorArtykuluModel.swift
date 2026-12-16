// Natywny edytor artykułu (Karol 16.12.2026), jak EdytorStan.kt. Zapis tą samą drogą co edytor panelu:
// post-detail (odczyt), editorial-lock (kto edytuje), publish (zapis z base_version). Wymogi, akceptację i role sprawdza serwer.
import SwiftUI

struct WymogArtykulu: Identifiable {
    let id: String
    let nazwa: String
    let opis: String
}

struct WersjaArtykulu: Identifiable {
    let id: Int
    let kto: String
    let kiedy: String
    let rodzaj: String
}

struct PozycjaListy: Identifiable, Hashable {
    let id: String
    let nazwa: String
}

@MainActor
final class EdytorArtykuluModel: ObservableObject, Identifiable {
    private struct Zdjecie {
        let nazwa: String
        let adres: String
        /// Wstawione teraz w treść; jeśli redaktor je potem usunie, nie przypinamy go do artykułu.
        var nowe = false
    }

    var sesja: Sesja
    private(set) var postId: Int

    @Published var tytul = ""
    /// Numer wczytania: widok buduje treść od nowa, gdy się zmieni.
    @Published var wczytanie = 0
    var bloki: [BlokTresci] = []
    /// Daje aktualny HTML z widoku.
    var html: () -> String = { "" }
    @Published var status = "draft"
    @Published private(set) var statusNaSerwerze = "draft"
    @Published var kategoria = ""
    @Published var tagi: [String] = []
    @Published var autor = ""
    @Published var autorNazwa = ""
    @Published var zrodloZdjecia = ""
    @Published var glowne = ""
    @Published var adres = ""
    private var zdjecia: [Zdjecie] = []
    private var seo: Int?

    @Published var kategorie: [PozycjaListy] = []
    @Published var autorzy: [PozycjaListy] = []
    @Published var mozePublikowac = false
    @Published var kierownik = false
    @Published var administrator = false

    @Published var gotowe = false
    @Published var zajety = false
    @Published var zmienione = false
    @Published var blad = ""
    @Published var komunikat = ""

    /// Kto inny edytuje ten tekst; pusty = nikt.
    @Published var edytujeInny = ""
    @Published var przejete = false
    private var moja = false
    private var wersja: Int?

    @Published var konflikt = ""
    @Published var wymogi: [WymogArtykulu] = []
    @Published var moznaPominac = false

    // Pierwsza publikacja: powiadomienie wychodzi domyślnie, jak w edytorze panelu.
    @Published var push = true
    @Published var pilne = false
    @Published var bezSocial = false

    /// Kopia niezapisanej pracy z tego telefonu.
    @Published var kopia: [String: String]?
    private var ostatniaKopia: [String: String] = [:]

    init(id: Int, sesja: Sesja) {
        postId = id
        self.sesja = sesja
    }

    var tylkoPodglad: Bool { !edytujeInny.isEmpty }
    var pierwszaPublikacja: Bool { status == "publish" && statusNaSerwerze != "publish" }
    var moznaZapisac: Bool { gotowe && !zajety && !tylkoPodglad && !tytul.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var przyklad: Bool {
        #if DEBUG
        return PrzykladDoZrzutow.wlaczony
        #else
        return false
        #endif
    }

    func wczytaj() async {
        guard !gotowe else { return }
        blad = ""
        #if DEBUG
        if przyklad { wypelnij(PrzykladDoZrzutow.artykul); gotowe = true; return }
        #endif
        do {
            if postId > 0 {
                // Najpierw numer wersji, potem treść: cudzy zapis w międzyczasie wyjdzie przy zapisie jako konflikt.
                if wersja == nil { try await zajmij("acquire") }
                wypelnij(try await PanelApi.zapytaj("tvml-db.php?action=post-detail&id=\(postId)", sesja))
            } else { ustawTresc("") }
            gotowe = true
            if let d = try? Data(contentsOf: plik), let j = try? JSONDecoder().decode([String: String].self, from: d),
               j["html"] != html() || j["tytul"] != tytul { kopia = j }
        } catch {
            if !PanelApi.przerwane(error) { blad = PanelApi.opis(error) }
            return
        }
        // Listy do wyboru: ich brak nie przeszkadza w pisaniu.
        if let j = try? await PanelApi.zapytaj("tvml-db.php?action=editorial-review-me", sesja) {
            mozePublikowac = j["canPublish"] as? Bool ?? false
            kierownik = j["isManager"] as? Bool ?? false
            administrator = j["isAdmin"] as? Bool ?? false
        }
        if let j = try? await PanelApi.zapytaj("tvml-db.php?action=editor-categories", sesja) { kategorie = Self.drzewo(j["categories"] as? [[String: Any]] ?? []) }
        autorzy = await PanelApi.lista("tvml-db.php?action=authors", sesja).map { PozycjaListy(id: Sprawa.t($0["login"]), nazwa: Sprawa.t($0["displayName"])) }
    }

    private func wypelnij(_ j: [String: Any]) {
        tytul = Sprawa.t(j["title"])
        let st = Sprawa.t(j["status"])
        statusNaSerwerze = st.isEmpty ? "draft" : st == "ready" ? "pending" : st
        status = statusNaSerwerze
        kategoria = (j["categories"] as? [String])?.first ?? ""
        tagi = Sprawa.t(j["tags"]).components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        autor = Sprawa.t(j["author"])
        autorNazwa = Sprawa.t(j["authorDisplayName"])
        zrodloZdjecia = Sprawa.t(j["image_source"])
        seo = (j["seo_score"] as? NSNumber)?.intValue ?? Int(Sprawa.t(j["seo_score"]))
        glowne = Sprawa.t(j["featured_image"])
        adres = Sprawa.t(j["link"])
        zdjecia = (j["content_images"] as? [String] ?? []).enumerated().map { Zdjecie(nazwa: "img-\($0)", adres: $1) }
        ustawTresc(j["content"] as? String ?? "")
    }

    func ustawTresc(_ h: String) {
        bloki = Tresc.rozloz(h)
        html = { [weak self] in Tresc.zloz(self?.bloki ?? []) }
        wczytanie += 1
    }

    private static func drzewo(_ a: [[String: Any]]) -> [PozycjaListy] {
        func id(_ j: [String: Any], _ k: String) -> Int { Int(Sprawa.t(j[k])) ?? 0 }
        let w = a.sorted { Sprawa.t($0["name"]).compare(Sprawa.t($1["name"]), locale: Locale(identifier: "pl_PL")) == .orderedAscending }
        let znane = Set(w.map { id($0, "id") })
        var o: [PozycjaListy] = []
        func idz(_ rodzic: Int, _ g: Int) {
            guard g < 6 else { return }
            for j in w where g == 0 ? (id(j, "parent") == 0 || !znane.contains(id(j, "parent"))) : id(j, "parent") == rodzic {
                let n = Sprawa.t(j["name"])
                if !o.contains(where: { $0.id == n }) { o.append(PozycjaListy(id: n, nazwa: String(repeating: "— ", count: g) + n)) }
                idz(id(j, "id"), g + 1)
            }
        }
        idz(0, 0)
        return o
    }

    // MARK: - Kto edytuje

    private func zajmij(_ tryb: String) async throws {
        let j = try await PanelApi.zapytaj("tvml-db.php?action=editorial-lock", sesja, ["post_id": postId, "mode": tryb])
        guard let l = j["lock"] as? [String: Any] else { return }
        // Numeru wersji nie podbijamy przy odświeżaniu: zapis ma wykryć cudze zmiany.
        if wersja == nil { wersja = (j["version"] as? NSNumber)?.intValue }
        let stan = Sprawa.t(l["state"])
        przejete = stan == "other" && moja
        if stan != "other" || tryb != "heartbeat" { moja = stan == "mine" }
        let kto = Sprawa.t(l["holder"])
        let nowy = stan == "other" ? (kto.isEmpty ? "Inna osoba" : kto) : ""
        if nowy != edytujeInny { edytujeInny = nowy }
    }

    func odswiezBlokade() async {
        guard postId > 0, gotowe, !przyklad else { return }
        try? await zajmij(tylkoPodglad ? "acquire" : "heartbeat")
    }

    func przejmij() async {
        try? await zajmij("takeover")
        if tylkoPodglad { blad = "Nie udało się przejąć edycji." } else { przejete = false }
    }

    func zwolnij() async {
        guard moja else { return }
        moja = false
        _ = try? await PanelApi.zapytaj("tvml-db.php?action=editorial-lock", sesja, ["post_id": postId, "mode": "release"])
    }

    // MARK: - Zapis

    /// true = zapisane na serwerze.
    func zapisz(nadpisz: Bool = false, adnotacja: String = "", rodo: Bool = false) async -> Bool {
        guard moznaZapisac else { return false }
        zajety = true
        defer { zajety = false }
        blad = ""
        komunikat = ""
        let tresc = html()
        let publikacja = pierwszaPublikacja
        let zapisywany = status
        let zapisywanyTytul = tytul
        let wszystkie = (glowne.isEmpty ? [] : [Zdjecie(nazwa: "featured", adres: glowne)])
            + zdjecia.filter { $0.adres != glowne && (!$0.nowe || tresc.contains($0.adres)) }
        var d: [String: Any] = [
            "title": tytul.trimmingCharacters(in: .whitespacesAndNewlines), "content": tresc, "category": kategoria, "tags": tagi.joined(separator: ", "),
            "image_source": zrodloZdjecia, "status": status, "author": autor, "save_kind": "manual",
        ]
        d["post_id"] = postId > 0 ? postId as Any : NSNull()
        d["seo_score"] = seo.map { $0 as Any } ?? NSNull()
        d["images"] = wszystkie.enumerated().map { i, z -> [String: Any] in
            ["id": NSNull(), "name": z.nazwa, "dataUrl": NSNull(), "url": z.adres, "featured": i == 0]
        }
        if let wersja { d["base_version"] = wersja }
        if nadpisz { d["force_overwrite"] = true }
        let a = adnotacja.trimmingCharacters(in: .whitespacesAndNewlines)
        if !a.isEmpty { d["rules_override_note"] = a }
        if rodo { d["rodo_checks"] = ["nazwiska", "tablice", "nieletni", "adresy"] }
        if publikacja {
            d["push_notify"] = push
            d["push_urgent"] = push && pilne
            if bezSocial { d["social_skip"] = true }
        }
        do {
            let j = try await PanelApi.zapytaj("tvml-db.php?action=publish", sesja, d)
            let nowy = postId == 0
            try? FileManager.default.removeItem(at: plik)
            ostatniaKopia = [:]
            postId = Int(Sprawa.t(j["post_id"])) ?? postId
            if let v = (j["version"] as? NSNumber)?.intValue { wersja = v }
            statusNaSerwerze = zapisywany
            adres = Sprawa.t(j["link"])
            // W czasie wysyłania można było pisać dalej.
            zmienione = !Tresc.takieSame(html(), tresc) || tytul != zapisywanyTytul
            let kolejka = (j["push"] as? [String: Any])?["queued"] as? Bool ?? false
            komunikat = !publikacja ? "Zapisano" : kolejka ? "Opublikowano. Powiadomienie wyjdzie za około 2 minuty." : "Opublikowano"
            if nowy, postId > 0 { try? await zajmij("acquire") }
            return true
        } catch {
            let j = (error as? BladPanelu)?.dane
            if let c = j?["conflict"] as? [String: Any] {
                konflikt = Sprawa.t(c["by"]) + ", " + Czas.ladnie(Sprawa.t(c["at"]))
            } else if let w = j?["rules_failed"] as? [[String: Any]], !w.isEmpty {
                wymogi = w.map { WymogArtykulu(id: Sprawa.t($0["id"]), nazwa: Sprawa.t($0["label"]), opis: Sprawa.t($0["detail"])) }
                moznaPominac = j?["can_override"] as? Bool ?? false
            } else { blad = PanelApi.opis(error) }
            return false
        }
    }

    func wgraj(_ z: UIImage) async -> String? {
        blad = ""
        do {
            let dane = "data:image/jpeg;base64," + FormularzWydarzenia.jpeg(z).base64EncodedString()
            let j = try await PanelApi.zapytaj("tvml-db.php?action=media-upload", sesja, ["dataUrl": dane, "name": "artykul.jpg", "folder": "galeria"])
            guard let u = (j["media"] as? [String: Any])?["url"] as? String, !u.isEmpty else { throw BladPanelu(kod: 0, tresc: "Nie udało się wgrać zdjęcia.") }
            return u
        } catch {
            blad = PanelApi.opis(error)
            return nil
        }
    }

    func dodajZdjecie(_ a: String) {
        zdjecia.append(Zdjecie(nazwa: "img-\(zdjecia.count)", adres: a, nowe: true))
        zmienione = true
    }

    func podpowiedzi(_ q: String) async -> [String] {
        let c = q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let a = await PanelApi.lista("tvml-db.php?action=tags-list&q=" + c, sesja).map { Sprawa.t($0["name"]) }
        return Array(a.filter { n in !n.isEmpty && !tagi.contains { $0.caseInsensitiveCompare(n) == .orderedSame } }.prefix(8))
    }

    // MARK: - Historia wersji

    func wersje() async throws -> [WersjaArtykulu] {
        let nazwy = ["manual": "zapis", "publish": "publikacja", "restore": "przywrócenie", "autosave": "autozapis", "import": "import AI"]
        let j = try await PanelApi.zapytaj("tvml-db.php?action=editorial-revisions&post_id=\(postId)", sesja)
        return (j["revisions"] as? [[String: Any]] ?? []).map {
            WersjaArtykulu(id: Int(Sprawa.t($0["id"])) ?? 0, kto: Sprawa.t($0["user"]), kiedy: Czas.ladnie(Sprawa.t($0["at"])), rodzaj: nazwy[Sprawa.t($0["kind"])] ?? "zapis")
        }
    }

    /// Stara wersja trafia do edytora; na stronę dopiero po „Zapisz”.
    func przywroc(_ w: WersjaArtykulu) async {
        do {
            let j = try await PanelApi.zapytaj("tvml-db.php?action=editorial-revision&id=\(w.id)", sesja)
            guard let r = j["revision"] as? [String: Any] else { return }
            tytul = Sprawa.t(r["title"])
            ustawTresc(r["content"] as? String ?? "")
            zmienione = true
            komunikat = "Wczytano wersję: \(w.kiedy). Zapisz, żeby ją przywrócić."
        } catch { blad = PanelApi.opis(error) }
    }

    // MARK: - Kopia na telefonie (telefon rozładowany, aplikacja zamknięta)

    private var plik: URL {
        let f = URL.applicationSupportDirectory.appending(path: "edytor", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        return f.appending(path: sesja.id.filter { $0.isLetter || $0.isNumber } + "-\(postId).json")
    }

    func zapiszKopie() {
        guard gotowe, zmienione, kopia == nil, !przyklad else { return }
        let j = ["tytul": tytul, "html": html()]
        guard j != ostatniaKopia, let d = try? JSONEncoder().encode(j) else { return }
        ostatniaKopia = j
        try? d.write(to: plik, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func uzyjKopii() {
        guard let j = kopia else { return }
        kopia = nil
        tytul = j["tytul"] ?? ""
        ustawTresc(j["html"] ?? "")
        zmienione = true
    }

    func usunKopie() {
        kopia = nil
        ostatniaKopia = [:]
        try? FileManager.default.removeItem(at: plik)
    }
}

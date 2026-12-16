// Natywne działy „do sprawdzenia”: Komentarze, Kontakt, Wydarzenia, Ogłoszenia (Karol 16.12.2026: cały panel natywnie).
// Jeden ekran i jeden model dla czterech działów; zapytania i uprawnienia te same co w panelu (serwer pilnuje ról).
import SwiftUI

struct BladPanelu: LocalizedError {
    let kod: Int
    let tresc: String
    /// Cała odpowiedź serwera (edytor czyta z niej braki i konflikt wersji).
    var dane: [String: Any]?
    var errorDescription: String? { tresc }
}

enum PanelApi {
    /// `adres` po https://tvml.pl/, np. „tvml-db.php?action=admin-comments”. Z `dane` idzie POST z JSON.
    static func zapytaj(_ adres: String, _ s: Sesja, _ dane: [String: Any]? = nil) async throws -> [String: Any] {
        var r = URLRequest(url: URL(string: "https://tvml.pl/" + adres)!)
        r.timeoutInterval = 60
        r.cachePolicy = .reloadIgnoringLocalCacheData
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue(s.token, forHTTPHeaderField: "X-TVML-Auth")
        r.setValue(s.id, forHTTPHeaderField: "X-TVML-User-ID")
        if let dane {
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: dane)
        }
        let (d, o) = try await URLSession.shared.data(for: r)
        let kod = (o as? HTTPURLResponse)?.statusCode ?? 0
        let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
        // Pojedynczy wpis (post-detail) przychodzi bez pola „success”.
        guard (200..<300).contains(kod), (j["success"] as? Bool) ?? (j["id"] != nil) else {
            throw BladPanelu(kod: kod, tresc: j["message"] as? String ?? "Panel nie odpowiada. Spróbuj za chwilę.", dane: j)
        }
        return j
    }

    /// Lista na najwyższym poziomie (autorzy, tagi); przy błędzie pusta.
    static func lista(_ adres: String, _ s: Sesja) async -> [[String: Any]] {
        var r = URLRequest(url: URL(string: "https://tvml.pl/" + adres)!)
        r.timeoutInterval = 30
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue(s.token, forHTTPHeaderField: "X-TVML-Auth")
        r.setValue(s.id, forHTTPHeaderField: "X-TVML-User-ID")
        guard let (d, _) = try? await URLSession.shared.data(for: r) else { return [] }
        return (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] ?? []
    }

    static func opis(_ e: Error) -> String {
        e is BladPanelu ? e.localizedDescription : "Brak połączenia. Sprawdź internet i spróbuj jeszcze raz."
    }

    static func przerwane(_ e: Error) -> Bool { e is CancellationError || (e as? URLError)?.code == .cancelled }
}

enum DzialSpraw: String, Identifiable {
    case comments, contact, events, classifieds
    var id: String { rawValue }

    var tytul: String {
        switch self {
        case .comments: return "Komentarze"
        case .contact: return "Kontakt"
        case .events: return "Wydarzenia"
        case .classifieds: return "Ogłoszenia"
        }
    }

    var adres: String {
        switch self {
        case .comments: return "tvml-db.php?action=admin-comments"
        case .contact: return "tvml-db.php?action=contact-get-messages"
        case .events: return "tvml-db.php?action=events-get"
        case .classifieds: return "tvml-portal.php?action=portal-classifieds-admin"
        }
    }

    /// Metoda jak w panelu: dwa działy czytają listę przez POST.
    var listaPostem: Bool { self == .contact || self == .events }

    var klucz: String {
        switch self {
        case .comments: return "comments"
        case .contact: return "messages"
        case .events: return "events"
        case .classifieds: return "classifieds"
        }
    }
}

struct PoleSprawy: Identifiable {
    let nazwa: String
    let wartosc: String
    var link: URL?
    var id: String { nazwa }
}

struct AkcjaSprawy: Identifiable {
    let nazwa: String
    let ikona: String
    var grozna = false
    /// Pytanie przed wykonaniem; nil = od razu.
    var pytanie: String?
    let adres: String
    let dane: [String: Any]
    var id: String { nazwa }
}

struct Sprawa: Identifiable {
    let id: String
    let dzial: DzialSpraw
    let j: [String: Any]
    let tytul: String
    let tresc: String
    let opis: String
    let status: String
    let obrazy: [URL]

    static func t(_ v: Any?) -> String {
        if let s = v as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }
    func t(_ k: String) -> String { Self.t(j[k]) }

    static func adresObrazu(_ s: String) -> URL? {
        let a = s.trimmingCharacters(in: .whitespaces)
        if a.isEmpty { return nil }
        if a.hasPrefix("http") { return URL(string: a) }
        return URL(string: "https://tvml.pl/" + a.drop { $0 == "/" })
    }

    private static func zlacz(_ l: [String]) -> String { l.filter { !$0.isEmpty }.joined(separator: " · ") }

    init?(_ j: [String: Any], _ d: DzialSpraw) {
        let id = Self.t(j["id"])
        guard !id.isEmpty else { return nil }
        self.id = id
        self.j = j
        dzial = d
        let s = Self.t(j["status"])
        status = s.isEmpty ? "pending" : s
        switch d {
        case .comments:
            tytul = Self.t(j["author_name"])
            tresc = Self.t(j["content"])
            opis = Self.zlacz([Self.t(j["post_title"]), Czas.ladnie(Self.t(j["created_at"]))])
            obrazy = []
        case .contact:
            let k = Self.t(j["category"])
            tytul = Self.t(j["name"])
            tresc = Self.t(j["message"])
            opis = Self.zlacz([Self.kategorie[k] ?? k, Czas.ladnie(Self.t(j["created_at"]))])
            obrazy = [Self.adresObrazu(Self.t(j["attachment_path"]))].compactMap { $0 }
        case .events:
            tytul = Self.t(j["title"])
            tresc = Self.t(j["description"])
            let g = Self.t(j["all_day"]) == "1" ? "" : String(Self.t(j["event_time"]).prefix(5))
            let od = Self.t(j["event_date"])
            let k = String(Self.t(j["event_end"]).prefix(10))
            var kiedy = Czas.dzien(od) + (g.isEmpty ? "" : ", " + g)
            if !k.isEmpty, k > od { kiedy += " – " + Czas.dzien(k) }
            opis = Self.zlacz([kiedy, Self.t(j["location"])])
            obrazy = Self.t(j["image_url"]).split(separator: ",").compactMap { Self.adresObrazu(String($0)) }
        case .classifieds:
            let n = Self.t(j["title"])
            let c = Self.t(j["price"])
            let sek = (j["createdAt"] as? NSNumber)?.doubleValue
            tytul = n.isEmpty ? "Bez tytułu" : n
            tresc = Self.t(j["content"])
            opis = Self.zlacz([Self.t(j["category"]).capitalized, c.isEmpty ? "" : c + " zł",
                               sek.map { Czas.pelny.string(from: Date(timeIntervalSince1970: $0)) } ?? ""])
            obrazy = (j["photos"] as? [String] ?? []).compactMap { Self.adresObrazu($0) }
        }
    }

    static let kategorie = ["tip": "Temat / interwencja", "alert": "Alert TVML", "ad": "Reklama i marketing",
                            "feedback": "Opinia / uwagi", "general": "Zapytanie ogólne"]

    var odLukasza: Bool { !t("ai_external_id").isEmpty }
    var czeka: Bool { dzial == .contact ? status == "new" || status == "in_progress" : status == "pending" }

    /// Dzień, do którego wydarzenie trwa; minione idą na koniec listy.
    var ostatniDzien: String { max(t("event_date"), String(t("event_end").prefix(10))) }
    var minione: Bool { dzial == .events && ostatniDzien < Czas.ymd.string(from: Date()) }

    var stan: (String, Color) {
        if dzial == .contact {
            switch status {
            case "new": return ("Nowe", Kolory.czerwony)
            case "in_progress": return ("W toku", Kolory.zloty)
            case "replied": return ("Odpowiedziane", Kolory.zielony)
            default: return ("Zamknięte", Kolory.tekst2)
            }
        }
        if status == "rejected" { return ("Odrzucone", Kolory.czerwony) }
        if status == "approved" { return minione ? ("Minione", Kolory.tekst2) : ("Zatwierdzone", Kolory.zielony) }
        return minione ? ("Minione, nie sprawdzone", Kolory.tekst2) : ("Do sprawdzenia", Kolory.zloty)
    }

    var pola: [PoleSprawy] {
        var p: [PoleSprawy] = []
        func dodaj(_ n: String, _ w: String, _ l: String = "") {
            if !w.isEmpty { p.append(PoleSprawy(nazwa: n, wartosc: w, link: l.isEmpty ? nil : URL(string: l))) }
        }
        switch dzial {
        case .comments: dodaj("Artykuł", t("post_title"), "https://tvml.pl/?p=" + t("post_id"))
        case .contact:
            dodaj("E-mail", t("email"), "mailto:" + t("email"))
            dodaj("Telefon", t("phone"), "tel:" + t("phone").filter { $0.isNumber || $0 == "+" })
        case .events:
            dodaj("Miejsce", t("location"))
            dodaj("Gmina", t("gmina"))
            dodaj("Organizator", t("organizer"))
            dodaj("Bilety", t("tickets"))
            dodaj("Źródło", t("source_url"), t("source_url"))
            dodaj("Zdjęcie", t("image_source"))
            if odLukasza { dodaj("Przygotował", "Łukasz AI") }
        case .classifieds: dodaj("Kontakt", t("contact"))
        }
        return p
    }

    var akcje: [AkcjaSprawy] {
        let nr = Int(id) ?? 0
        func usun(_ co: String, _ a: String, _ d: [String: Any]) -> AkcjaSprawy {
            AkcjaSprawy(nazwa: "Usuń", ikona: "trash", grozna: true, pytanie: "Usunąć \(co) na zawsze? Tego nie można cofnąć.", adres: a, dane: d)
        }
        var l: [AkcjaSprawy] = []
        switch dzial {
        case .comments:
            let a = "tvml-db.php?action=admin-moderate-comment"
            if status != "approved" { l.append(AkcjaSprawy(nazwa: "Zatwierdź", ikona: "checkmark", adres: a, dane: ["id": nr, "status": "approved"])) }
            if status != "rejected" { l.append(AkcjaSprawy(nazwa: "Odrzuć", ikona: "xmark", adres: a, dane: ["id": nr, "status": "rejected"])) }
            l.append(usun("ten komentarz", a, ["id": nr, "status": "delete"]))
        case .contact:
            let a = "tvml-db.php?action=contact-update-message"
            let stany = [("new", "Oznacz: nowe", "tray"), ("in_progress", "Oznacz: w toku", "clock"),
                         ("replied", "Oznacz: odpowiedziane", "checkmark"), ("closed", "Zamknij", "archivebox")]
            for (k, n, i) in stany where k != status { l.append(AkcjaSprawy(nazwa: n, ikona: i, adres: a, dane: ["id": nr, "status": k])) }
            l.append(usun("to zgłoszenie i jego zdjęcie", "tvml-db.php?action=contact-delete-message", ["id": nr]))
        case .events:
            let a = "tvml-db.php?action=events-approve"
            if status != "approved" {
                var d: [String: Any] = ["id": nr, "status": "approved"]
                // Serwer zatwierdza tylko tę wersję od Łukasza, którą widać na ekranie.
                if odLukasza {
                    let h = t("ai_hash")
                    d["ai_hash"] = h.isEmpty ? NSNull() as Any : h as Any
                }
                l.append(AkcjaSprawy(nazwa: "Zatwierdź", ikona: "checkmark", adres: a, dane: d))
            }
            if status != "rejected" { l.append(AkcjaSprawy(nazwa: "Odrzuć", ikona: "xmark", adres: a, dane: ["id": nr, "status": "rejected"])) }
            l.append(usun("to wydarzenie i jego zdjęcia", "tvml-db.php?action=events-delete", ["id": nr]))
        case .classifieds:
            let a = dzial.adres
            if status == "approved" {
                l.append(AkcjaSprawy(nazwa: "Cofnij zatwierdzenie", ikona: "arrow.uturn.backward", adres: a, dane: ["id": id, "subAction": "reject"]))
            } else {
                l.append(AkcjaSprawy(nazwa: "Zatwierdź", ikona: "checkmark", adres: a, dane: ["id": id, "subAction": "approve"]))
            }
            l.append(usun("to ogłoszenie", a, ["id": id, "subAction": "delete"]))
        }
        return l
    }
}

enum Czas {
    private static func f(_ w: String, _ l: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: l)
        f.dateFormat = w
        return f
    }
    static let ymd = f("yyyy-MM-dd", "en_US_POSIX")
    static let hm = f("HH:mm", "en_US_POSIX")
    static let serwer = f("yyyy-MM-dd HH:mm:ss", "en_US_POSIX")
    static let pelny = f("d MMM yyyy, HH:mm", "pl_PL")
    private static let dzienTyg = f("EEE d MMM yyyy", "pl_PL")
    static func ladnie(_ s: String) -> String { serwer.date(from: s).map { pelny.string(from: $0) } ?? s }
    static func dzien(_ s: String) -> String { ymd.date(from: s).map { dzienTyg.string(from: $0) } ?? s }
}

@MainActor
final class SprawyModel: ObservableObject {
    let dzial: DzialSpraw
    let sesja: Sesja
    @Published var lista: [Sprawa] = []
    @Published var laduje = false
    @Published var wczytane = false
    @Published var blad = ""
    @Published var zajety = false
    private var numer = 0

    init(_ d: DzialSpraw, _ s: Sesja) { dzial = d; sesja = s }

    func wczytaj() async {
        numer += 1
        let moj = numer
        laduje = true
        defer { if moj == numer { laduje = false } }
        do {
            let j = try await PanelApi.zapytaj(dzial.adres, sesja, dzial.listaPostem ? [:] : nil)
            guard moj == numer else { return }
            let l = (j[dzial.klucz] as? [[String: Any]] ?? []).compactMap { Sprawa($0, dzial) }
            lista = dzial == .events ? l.filter { !$0.minione } + Array(l.filter { $0.minione }.reversed()) : l
            blad = ""
            wczytane = true
        } catch {
            guard moj == numer, !PanelApi.przerwane(error) else { return }
            blad = PanelApi.opis(error)
            wczytane = true
        }
    }

    /// true = zapisane; przy błędzie opis jest w `blad`.
    @discardableResult
    func wyslij(_ adres: String, _ dane: [String: Any]) async -> Bool {
        guard !zajety else { return false }
        zajety = true
        defer { zajety = false }
        do { _ = try await PanelApi.zapytaj(adres, sesja, dane) } catch {
            if (error as? BladPanelu)?.kod == 409 { await wczytaj() } // Łukasz przysłał nowszą wersję: pokaż ją
            blad = PanelApi.opis(error)
            return false
        }
        await wczytaj()
        return true
    }
}

// Dane natywnego startu. Sesja i lista narzędzi przychodzą z panelu (most „panelSesja”), a liczby z tych samych
// zapytań, których używa Pulpit w przeglądarce: tvml-db.php?action=todo (Do zrobienia), get-analytics (odsłony)
// i tvml-portal.php?action=weather (pogoda). Nic nie zapisujemy poza wybranymi skrótami (UserDefaults, na tym telefonie).
import Foundation
import SwiftUI

struct WidokPanelu: Codable, Hashable, Identifiable {
    let v: String       // data-view
    let g: String       // data-group
    let n: String       // nazwa w menu panelu
    let l: Int          // licznik „do zrobienia” przy pozycji
    var id: String { v }
}

struct Sesja: Codable, Equatable {
    let token: String
    let imie: String
    let id: String
    let widoki: [WidokPanelu]

    var pierwszeImie: String { imie.split(separator: " ").first.map(String.init) ?? "" }
    var inicjaly: String {
        let c = imie.split(separator: " ").prefix(2).compactMap { $0.first }.map { String($0).uppercased() }.joined()
        return c.isEmpty ? "TV" : c
    }
    func widoki(dzialu g: String) -> [WidokPanelu] { widoki.filter { $0.g == g } }
    func licznik(dzialu g: String) -> Int { widoki(dzialu: g).reduce(0) { $0 + $1.l } }
    func widok(_ v: String) -> WidokPanelu? { widoki.first { $0.v == v } }
}

struct ZadanieTodo: Identifiable {
    let id: String
    let tytul: String
    let opis: String
    let go: [String: Any]
}

struct SekcjaTodo: Identifiable {
    let id: String
    let tytul: String
    let ile: Int
    let zadania: [ZadanieTodo]
    let wiecej: [String: Any]?
}

/// Dzwonek (Karol 18.12.2026): nowe wiadomości od jednej osoby albo w „Całej redakcji” (z = 0).
struct NoweOd: Identifiable, Equatable {
    let z: Int
    let kto: String
    let ile: Int
    var id: Int { z }
}

struct Pogoda {
    let temp: Double
    let opis: String
    let ikona: String
    let max: Double?
}

@MainActor
final class DaneStartu: ObservableObject {
    @Published var todo: [SekcjaTodo] = []
    @Published var todoRazem = 0
    /// Dzwonek: pole „dzwonek” z tej samej odpowiedzi action=todo — nowe wiadomości i nieprzeczytane „Uwagi dla redakcji”.
    @Published var dzWiadomosci: [NoweOd] = []
    @Published var dzUwagi = 0
    @Published var dzUwagiWazne = 0
    /// Napis przy „Cofnij” po „Sprawdzone wszystkie”; pusty = nie ma czego cofać.
    @Published var schowane = ""
    @Published var bladTodo = ""
    /// Kategoria, która właśnie się zapisuje („cofnij” = cofanie).
    @Published var zapisTodo = ""
    @Published var pogoda: Pogoda?
    @Published var odslonyDzis: Int?
    @Published var odslonyWczoraj: Int?
    @Published var wykres: [Int] = []
    @Published var skroty: [String] = []
    private var ostatnio = Date.distantPast
    private var kluczSkrotow = "skroty"

    func ustawSesje(_ s: Sesja) {
        kluczSkrotow = "skroty_" + s.id
        let zapisane = UserDefaults.standard.stringArray(forKey: kluczSkrotow)
        skroty = (zapisane ?? Katalog.domyslneSkroty).filter { s.widok($0) != nil }
    }

    func przelaczSkrot(_ v: String) {
        if let i = skroty.firstIndex(of: v) { skroty.remove(at: i) } else { skroty.append(v) }
        UserDefaults.standard.set(skroty, forKey: kluczSkrotow)
    }

    func przesunSkroty(_ z: IndexSet, _ na: Int) {
        skroty.move(fromOffsets: z, toOffset: na)
        UserDefaults.standard.set(skroty, forKey: kluczSkrotow)
    }

    func odswiez(_ s: Sesja, wymus: Bool = false) async {
        if !wymus && Date().timeIntervalSince(ostatnio) < 60 { return }
        ostatnio = Date()
        async let a: Void = wczytajTodo(s, wymus: wymus)
        async let b: Void = wczytajPogode()
        async let c: Void = wczytajOdslony(s)
        _ = await (a, b, c)
    }

    private func pobierz(_ adres: String, _ s: Sesja?, wyslij: [String: String]? = nil) async -> [String: Any]? {
        guard let url = URL(string: adres) else { return nil }
        var r = URLRequest(url: url)
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        if let s {
            r.setValue(s.token, forHTTPHeaderField: "X-TVML-Auth")
            r.setValue(s.id, forHTTPHeaderField: "X-TVML-User-ID")
        }
        r.timeoutInterval = 20
        if let wyslij {
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: wyslij)
        }
        guard let (data, resp) = try? await URLSession.shared.data(for: r),
              let kod = (resp as? HTTPURLResponse)?.statusCode, (200..<300).contains(kod),
              let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              (j["success"] as? Bool) != false else { return nil }
        return j
    }

    private func wczytajTodo(_ s: Sesja, wymus: Bool) async {
        guard let j = await pobierz("https://tvml.pl/tvml-db.php?action=todo&scope=mine" + (wymus ? "&fresh=1" : ""), s), zapisTodo.isEmpty else { return }
        przyjmijTodo(j)
    }

    /// „Sprawdzone wszystkie”: chowa całą kategorię z mojej listy. Niczego nie akceptuje ani nie publikuje; nil = „Cofnij”.
    func sprawdzone(_ sekcja: SekcjaTodo?, _ s: Sesja) async {
        guard zapisTodo.isEmpty else { return }
        zapisTodo = sekcja?.id ?? "cofnij"
        defer { zapisTodo = "" }
        let co = sekcja.map { ["op": "sprawdzone", "sekcja": $0.id] } ?? ["op": "cofnij"]
        guard let j = await pobierz("https://tvml.pl/tvml-db.php?action=todo", s, wyslij: co) else {
            bladTodo = "Nie udało się zapisać. Sprawdź internet i spróbuj jeszcze raz."
            return
        }
        bladTodo = ""
        schowane = sekcja.map { "Schowane: \($0.tytul) (\(j["ile"] as? Int ?? $0.ile))" } ?? ""
        przyjmijTodo(j)
    }

    private func przyjmijTodo(_ j: [String: Any]) {
        let sekcje = (j["sections"] as? [[String: Any]] ?? []).map { d -> SekcjaTodo in
            let zad = (d["items"] as? [[String: Any]] ?? []).map { z in
                ZadanieTodo(id: "\(z["id"] ?? UUID().uuidString)", tytul: z["title"] as? String ?? "",
                            opis: z["meta"] as? String ?? "", go: z["go"] as? [String: Any] ?? [:])
            }
            return SekcjaTodo(id: d["id"] as? String ?? UUID().uuidString, tytul: d["title"] as? String ?? "",
                              ile: d["count"] as? Int ?? zad.count, zadania: zad,
                              wiecej: (d["more"] as? [String: Any])?["go"] as? [String: Any])
        }.filter { $0.ile > 0 }
        todo = sekcje
        todoRazem = j["total"] as? Int ?? sekcje.reduce(0) { $0 + $1.ile }
        if let d = j["dzwonek"] as? [String: Any] {
            dzWiadomosci = (d["wiadomosci"] as? [[String: Any]] ?? []).map {
                NoweOd(z: $0["z"] as? Int ?? 0, kto: $0["kto"] as? String ?? "", ile: $0["ile"] as? Int ?? 0)
            }.filter { $0.ile > 0 }
            dzUwagi = d["uwagi"] as? Int ?? 0
            dzUwagiWazne = d["uwagiWazne"] as? Int ?? 0
        }
    }

    /// Nowe wiadomości do dzwonka: z Wiadomości, gdy już wczytane (licznik idzie za czytaniem), inaczej z action=todo.
    func noweOd(_ w: WiadomosciModel) -> [NoweOd] {
        guard w.wczytane else { return dzWiadomosci }
        return w.rozmowy.filter { $0.nowe > 0 }.map { NoweOd(z: $0.z, kto: $0.nazwa, ile: $0.nowe) }.sorted { $0.ile > $1.ile }
    }

    /// Liczba w dzwonku i na karcie „Powiadomienia”: zadania + nowe wiadomości + nieprzeczytane uwagi.
    func dzwonek(_ w: WiadomosciModel) -> Int { todoRazem + noweOd(w).reduce(0) { $0 + $1.ile } + dzUwagi }

    private func wczytajPogode() async {
        guard let j = await pobierz("https://tvml.pl/tvml-portal.php?action=weather", nil),
              let t = (j["temperature"] as? NSNumber)?.doubleValue ?? (j["temp"] as? NSNumber)?.doubleValue else { return }
        let prognoza = (j["forecast"] as? [[String: Any]])?.first
        pogoda = Pogoda(temp: t, opis: (j["description"] as? String ?? "").components(separatedBy: " - ").first ?? "",
                        ikona: j["icon"] as? String ?? "", max: (prognoza?["temp"] as? NSNumber)?.doubleValue)
    }

    private func wczytajOdslony(_ s: Sesja) async {
        guard s.widok("analytics") != nil,
              let j = await pobierz("https://tvml.pl/tvml-db.php?action=get-analytics&period=30d", s),
              let chart = j["chart"] as? [[String: Any]], !chart.isEmpty else { return }
        let w = chart.map { ($0["pageviews"] as? NSNumber)?.intValue ?? 0 }
        wykres = Array(w.suffix(7))
        odslonyDzis = w.last
        odslonyWczoraj = w.count > 1 ? w[w.count - 2] : nil
    }

    /// Najważniejsza rzecz na teraz: pierwsza pozycja pierwszej sekcji (serwer sortuje wg terminów i wagi).
    var naTeraz: (SekcjaTodo, ZadanieTodo)? {
        for s in todo { if let z = s.zadania.first { return (s, z) } }
        return nil
    }

    /// SF Symbol do ikony pogody z panelu (clear, cloudy, rain, snow, fog, storm…).
    static func symbol(_ ikona: String) -> String {
        let i = ikona.lowercased()
        if i.contains("thunder") || i.contains("storm") { return "cloud.bolt.rain.fill" }
        if i.contains("snow") || i.contains("sleet") { return "cloud.snow.fill" }
        if i.contains("rain") || i.contains("drizzle") || i.contains("shower") { return "cloud.rain.fill" }
        if i.contains("fog") || i.contains("mist") { return "cloud.fog.fill" }
        if i.contains("partly") || i.contains("few") { return "cloud.sun.fill" }
        if i.contains("cloud") || i.contains("overcast") { return "cloud.fill" }
        if i.contains("clear") || i.contains("sun") { return "sun.max.fill" }
        return "cloud.fill"
    }
}

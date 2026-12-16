// Natywne Studio Rolek — rozmowa z panelem (tvml-db.php?action=reels), tym samym tokenem sesji co panel w WKWebView
// (panel przekazuje go przy otwieraniu rolki). Nic nie zapisujemy na telefonie poza plikami tymczasowymi do wysłania.
import Foundation
import UIKit

struct BladAPI: LocalizedError {
    let opis: String
    var kod: Int = 0
    var errorDescription: String? { opis }
    /// Czy warto spróbować jeszcze raz (sieć, przeciążenie serwera) — nie przy złym pliku albo braku uprawnień.
    var ponowic: Bool { kod == 0 || kod == 429 || kod >= 500 }
    /// Pytanie przerwane przez samą aplikację (zamknięty ekran, odświeżenie listy) — to nie jest błąd dla użytkownika.
    static func przerwane(_ e: Error) -> Bool { e is CancellationError || (e as? URLError)?.code == .cancelled }
}

final class RolkiAPI {
    let token: String
    private let adres: URL   // akcja „reels” (Rolki) albo „montaz” (Lektor)
    static let kawalek = 8 * 1024 * 1024

    init(token: String, akcja: String = "reels") {
        self.token = token
        adres = URL(string: "https://tvml.pl/tvml-db.php?action=" + akcja)!
    }

    private func zadanie() -> URLRequest {
        var r = URLRequest(url: adres)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue(token, forHTTPHeaderField: "X-TVML-Auth")
        r.timeoutInterval = 120
        return r
    }

    private func odpowiedz(_ data: Data, _ resp: URLResponse) throws -> [String: Any] {
        let kod = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if kod == 401 { throw BladAPI(opis: "Sesja wygasła — zaloguj się ponownie w panelu.") }
        if !(200..<300).contains(kod) || (j["success"] as? Bool) == false {
            throw BladAPI(opis: (j["message"] as? String) ?? "Błąd serwera (\(kod)).", kod: kod)
        }
        return j
    }

    func wyslij(_ body: [String: Any]) async throws -> [String: Any] {
        var r = zadanie()
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: r)
        return try odpowiedz(data, resp)
    }

    func wczytaj(_ id: String) async throws -> Rolka {
        let j = try await wyslij(["op": "wczytaj", "id": id])
        guard let r = j["rolka"] else { throw BladAPI(opis: "Nie udało się otworzyć rolki.") }
        let data = try JSONSerialization.data(withJSONObject: r)
        return try JSONDecoder().decode(Rolka.self, from: data)
    }

    func stan(_ id: String) async throws -> Rolka {
        let j = try await wyslij(["op": "stan", "id": id])
        guard let r = j["rolka"] else { throw BladAPI(opis: "Brak odpowiedzi.") }
        return try JSONDecoder().decode(Rolka.self, from: JSONSerialization.data(withJSONObject: r))
    }

    /// Zapis projektu; zwraca ostrzeżenie serwera (np. rolka ponad 10 minut), jeśli jest.
    @discardableResult
    func zapisz(_ id: String, _ p: Projekt) async throws -> String? {
        let projekt = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p))
        let j = try await wyslij(["op": "zapisz", "id": id, "projekt": projekt])
        return j["ostrzezenie"] as? String
    }

    /// Fala dźwięku policzona na serwerze (20 szczytów/s, 0–100) — nil, gdy jeszcze jej nie ma.
    func fala(_ id: String, _ mid: String) async -> [Float]? {
        guard let j = try? await wyslij(["op": "fala", "id": id, "mid": mid]), let f = j["fala"] as? [NSNumber], !f.isEmpty else { return nil }
        return f.map { $0.floatValue / 100 }
    }

    /// Podgląd oprawy — ta sama grafika, którą serwer nałoży w filmie.
    func oprawa(_ id: String, styl: String, format: String) async -> UIImage? {
        guard let j = try? await wyslij(["op": "oprawa", "id": id, "styl": styl, "format": format]),
              let b = j["png"] as? String, let d = Data(base64Encoded: b) else { return nil }
        return UIImage(data: d)
    }

    func usunMedia(_ id: String, _ mid: String) async {
        _ = try? await wyslij(["op": "usun_media", "id": id, "mid": mid])
    }

    func renderuj(_ id: String) async throws -> String {
        let j = try await wyslij(["op": "renderuj", "id": id])
        return (j["message"] as? String) ?? "Render ruszy w ciągu minuty."
    }

    /// Wysyłka pliku kawałkami po 8 MB (jak panel). Zwraca opis gotowego pliku z serwera.
    func wgraj(id: String, mid: String, plik: URL, nazwa: String, typ: String, dlugosc: Double,
               dodatkowe: [String: String] = [:], postep: @escaping @MainActor (Double) -> Void) async throws -> Media? {
        let uchwyt = try FileHandle(forReadingFrom: plik)
        defer { try? uchwyt.close() }
        let rozmiar = (try FileManager.default.attributesOfItem(atPath: plik.path)[.size] as? NSNumber)?.intValue ?? 0
        var nr = 0
        var proby = 0
        while nr * Self.kawalek < rozmiar || (rozmiar == 0 && nr == 0) {
            try uchwyt.seek(toOffset: UInt64(nr * Self.kawalek))
            let dane = uchwyt.readData(ofLength: Self.kawalek)
            let koniec = (nr + 1) * Self.kawalek >= rozmiar
            var pola: [String: String] = [
                "op": "wgraj", "id": id, "mid": mid, "nr": String(nr), "koniec": koniec ? "1" : "0",
                "nazwa": nazwa, "rozmiar": String(rozmiar), "typ": typ, "dlugosc": String(dlugosc),
            ]
            pola.merge(dodatkowe) { a, _ in a }
            do {
                let j = try await multipart(pola, dane)
                nr += 1; proby = 0
                await postep(min(1, Double(nr * Self.kawalek) / Double(max(1, rozmiar))))
                if (j["gotowy"] as? Bool) == true, let m = j["media"] {
                    return try? JSONDecoder().decode(Media.self, from: JSONSerialization.data(withJSONObject: m))
                }
            } catch let b as BladAPI {
                if let r = b.opis.range(of: #"oczekiwano (\d+)"#, options: .regularExpression),
                   let n = Int(b.opis[r].filter(\.isNumber)) { nr = n; continue }
                proby += 1
                if !b.ponowic || proby > 4 { throw b }
                try await Task.sleep(nanoseconds: UInt64(1_500_000_000 * proby))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // zanik zasięgu, uśpienie aplikacji itp. — ponów jak panel w przeglądarce
                proby += 1
                if proby > 6 { throw error }
                try await Task.sleep(nanoseconds: UInt64(2_000_000_000 * proby))
            }
        }
        return nil
    }

    private func multipart(_ pola: [String: String], _ dane: Data) async throws -> [String: Any] {
        let granica = "tvml-\(UUID().uuidString)"
        var body = Data()
        for (k, v) in pola {
            body.append("--\(granica)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n".data(using: .utf8)!)
        }
        body.append("--\(granica)\r\nContent-Disposition: form-data; name=\"kawalek\"; filename=\"kawalek.bin\"\r\nContent-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
        body.append(dane)
        body.append("\r\n--\(granica)--\r\n".data(using: .utf8)!)
        var r = zadanie()
        r.setValue("multipart/form-data; boundary=\(granica)", forHTTPHeaderField: "Content-Type")
        let (data, resp) = try await URLSession.shared.upload(for: r, from: body)
        return try odpowiedz(data, resp)
    }

    static func nowyMid() -> String {
        "m" + (0..<8).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    }
}

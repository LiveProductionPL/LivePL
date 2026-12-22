import Foundation

/// Język LivePL na iPhonie: polski albo angielski, według języka telefonu
/// (albo języka wybranego dla LivePL w Ustawieniach iOS, gdy telefon ma kilka języków).
///
/// Teksty w kodzie są po polsku i przechodzą przez tr(), jak w LivePL na Windows i Androidzie:
/// kluczem słownika jest tekst po polsku, a {1}, {2} to wartości wstawiane przez kod.
/// Słownik angielski jest w JezykEn.swift. Telefon w innym języku niż polski dostaje angielski.
enum Jezyk {
    static var angielski: Bool {
        !(Locale.preferredLanguages.first ?? "pl").hasPrefix("pl")
    }

    /// „pl” albo „en”: na ten język tłumaczy też Apple Translation.
    static var kod: String { angielski ? "en" : "pl" }

    fileprivate static func przetlumacz(_ pl: String) -> String {
        guard angielski, !pl.isEmpty else { return pl }
        return znajdz(pl, glebokosc: 0) ?? pl
    }

    private struct Wzor {
        let wyrazenie: NSRegularExpression
        let numery: [Int]
        let wynik: String
        /// Im więcej stałego tekstu, tym wzór dokładniejszy, więc sprawdzany wcześniej.
        let waga: Int
    }

    private static let miejsce = try! NSRegularExpression(pattern: #"\{(\d)\}"#)

    private static let dane: (slownik: [String: String], wzory: [Wzor]) = {
        var slownik: [String: String] = [:]
        var wzory: [Wzor] = []
        for linia in SLOWNIK_EN.components(separatedBy: "\n") {
            if linia.hasPrefix("#") { continue }
            guard let tab = linia.firstIndex(of: "\t") else { continue }
            let pl = linia[..<tab].trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\n", with: "\n")
            let en = linia[linia.index(after: tab)...].trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: "\\n", with: "\n")
            if pl.isEmpty { continue }
            let caly = NSRange(pl.startIndex..., in: pl)
            let miejsca = miejsce.matches(in: pl, range: caly)
            if miejsca.isEmpty {
                slownik[pl] = en
                continue
            }
            var wzorzec = #"\A"#
            var numery: [Int] = []
            var od = pl.startIndex
            for m in miejsca {
                guard let r = Range(m.range, in: pl), let n = Range(m.range(at: 1), in: pl) else { continue }
                wzorzec += NSRegularExpression.escapedPattern(for: String(pl[od..<r.lowerBound])) + "(.+?)"
                numery.append(Int(pl[n]) ?? 0)
                od = r.upperBound
            }
            wzorzec += NSRegularExpression.escapedPattern(for: String(pl[od...])) + #"\z"#
            guard let wyrazenie = try? NSRegularExpression(pattern: wzorzec, options: [.dotMatchesLineSeparators]) else { continue }
            wzory.append(Wzor(wyrazenie: wyrazenie, numery: numery, wynik: en, waga: wzorzec.count))
        }
        wzory.sort { $0.waga > $1.waga }
        return (slownik, wzory)
    }()

    private static func znajdz(_ s: String, glebokosc: Int) -> String? {
        if let gotowe = dane.slownik[s] { return gotowe }
        if glebokosc > 2 { return nil }
        let caly = NSRange(s.startIndex..., in: s)
        for w in dane.wzory {
            guard let m = w.wyrazenie.firstMatch(in: s, range: caly) else { continue }
            var wynik = ""
            var od = w.wynik.startIndex
            for z in miejsce.matches(in: w.wynik, range: NSRange(w.wynik.startIndex..., in: w.wynik)) {
                guard let r = Range(z.range, in: w.wynik), let n = Range(z.range(at: 1), in: w.wynik) else { continue }
                wynik += w.wynik[od..<r.lowerBound]
                if let ktora = w.numery.firstIndex(of: Int(w.wynik[n]) ?? 0),
                   let g = Range(m.range(at: ktora + 1), in: s) {
                    let czesc = String(s[g])
                    wynik += znajdz(czesc, glebokosc: glebokosc + 1) ?? czesc
                } else {
                    wynik += w.wynik[r]
                }
                od = r.upperBound
            }
            wynik += w.wynik[od...]
            return wynik
        }
        return nil
    }
}

/// Tekst po polsku w języku telefonu (Jezyk.swift).
func tr(_ pl: String) -> String { Jezyk.przetlumacz(pl) }

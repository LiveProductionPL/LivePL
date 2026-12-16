// Tylko wersja Debug: przykładowa sesja do zrzutów z symulatora (PANEL_PODGLAD=1), bez logowania i bez rozmowy z panelem.
#if DEBUG
import Foundation

enum PrzykladDoZrzutow {
    static let wlaczony = ProcessInfo.processInfo.environment["PANEL_PODGLAD"] == "1"
    static let artykuly = ProcessInfo.processInfo.environment["PANEL_EKRAN"] == "artykuly"
    static let edytor = ProcessInfo.processInfo.environment["PANEL_EKRAN"] == "edytor"
    static let ekran = ProcessInfo.processInfo.environment["PANEL_EKRAN"] ?? ""
    static let artykul: [String: Any] = [
        "id": 1, "title": "Jarmark na Rynku w Lesznie potrwa do niedzieli", "status": "draft", "author": "redakcja", "authorDisplayName": "Redakcja",
        "tags": "Leszno, jarmark", "categories": ["Leszno"],
        "content": "<p><strong>Na leszczyńskim Rynku stanęło kilkadziesiąt stoisk.</strong> Jarmark potrwa do niedzieli.</p>\n<h2>Co w programie</h2><ul><li>występy szkół</li><li>warsztaty <a href=\"https://tvml.pl/\">dla dzieci</a></li></ul>\n<figure><img src=\"https://tvml.pl/assets/img/logo-dzien.png\" alt=\"Logo TVML\"></figure><p>1.&nbsp;stycznia stoiska znikną.<br>Wstęp jest <b>wolny <i>dla</i></b> wszystkich.</p><ol><li>parking</li><li>dojazd</li></ol>\n<p></p>",
    ]
    static let wpisy = (try? JSONSerialization.jsonObject(with: Data(#"[{"id":1,"title":"Jarmark na Rynku w Lesznie potrwa do niedzieli","status":"publish","categories":["Leszno"],"author":"Redakcja","date":"2026-12-16 09:30:00","views":1240,"link":"https://tvml.pl/","featured_image":"https://tvml.pl/assets/img/logo-dzien.png"},{"id":2,"title":"Skrót meczu Unii Leszno","status":"draft","categories":["Sport"],"author":"Redakcja","date":"2026-12-15 18:05:00","views":0,"link":"","featured_image":""},{"id":3,"title":"Nowy rozkład jazdy autobusów od stycznia. Sprawdzamy, co się zmieni dla pasażerów","status":"pending","categories":["Region"],"author":"Redakcja","date":"2026-12-15 12:00:00","views":0,"link":"","featured_image":""}]"#.utf8))) as? [[String: Any]] ?? []
    static let sesja = try? JSONDecoder().decode(Sesja.self, from: Data(#"{"token":"podglad","imie":"Redakcja TVML","id":"0","widoki":[{"v":"editor","g":"redakcja","n":"Edytor","l":0},{"v":"studio-rolek","g":"wideo","n":"Studio","l":0},{"v":"tydzien","g":"wideo","n":"Tydzień w regionie","l":0},{"v":"karuzela","g":"wideo","n":"Dziś w Lesznie","l":0}]}"#.utf8))
    static let rozmowy = (try? JSONSerialization.jsonObject(with: Data(#"{"nowe":3,"osoby":[{"id":4,"nazwa":"Ala Nowak","asystent":false}],"rozmowy":[{"z":4,"nazwa":"Ala Nowak","asystent":false,"ostatnia":"Masz zdjęcia z sesji?","kiedy":"2026-12-16 10:42:00","nowe":2},{"z":57,"nazwa":"Łukasz Nowak","asystent":true,"ostatnia":"Szkic o jarmarku jest gotowy do sprawdzenia.","kiedy":"2026-12-16 09:15:00","nowe":1},{"z":0,"nazwa":"Cała redakcja","asystent":false,"ostatnia":"Ty: Kolegium o 10","kiedy":"2026-12-15 18:02:00","nowe":0}]}"#.utf8))) as? [String: Any] ?? [:]
    static let rozmowa = (try? JSONSerialization.jsonObject(with: Data(#"{"nowe":0,"mozna":true,"asystent":false,"widziana":2,"wiecej":false,"wiadomosci":[{"id":1,"moja":false,"kto":"Ala Nowak","tresc":"Jadę na sesję rady. Kto robi zdjęcia?","kiedy":"2026-12-15 12:10:00"},{"id":2,"moja":true,"kto":"Ja","tresc":"Ja będę z aparatem, wyślę po 15.","kiedy":"2026-12-15 12:12:00"},{"id":3,"moja":false,"kto":"Ala Nowak","tresc":"Masz zdjęcia z sesji? Plan jest tu: https://tvml.pl/","kiedy":"2026-12-16 10:42:00"}]}"#.utf8))) as? [String: Any] ?? [:]
    static let rolki = [
        RolkaSkrot(id: "p1", tytul: "Jarmark na Rynku", autor: "", zmieniono: "2", stan: "gotowa", wersja: 1, dlugosc: 42, format: "9x16", plakat: "https://tvml.pl/assets/img/logo-dzien.png", podglad: nil),
        RolkaSkrot(id: "p2", tytul: "Skrót meczu Unii Leszno", autor: "", zmieniono: "1", stan: "robocza", wersja: 0, dlugosc: 190, format: "16x9", plakat: "", podglad: nil),
    ]
}
#endif

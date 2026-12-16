// Tylko wersja Debug: przykładowa sesja do zrzutów z symulatora (PANEL_PODGLAD=1), bez logowania i bez rozmowy z panelem.
#if DEBUG
import Foundation

enum PrzykladDoZrzutow {
    static let wlaczony = ProcessInfo.processInfo.environment["PANEL_PODGLAD"] == "1"
    static let sesja = try? JSONDecoder().decode(Sesja.self, from: Data(#"{"token":"podglad","imie":"Redakcja TVML","id":"0","widoki":[{"v":"editor","g":"redakcja","n":"Edytor","l":0},{"v":"studio-rolek","g":"wideo","n":"Studio","l":0},{"v":"tydzien","g":"wideo","n":"Tydzień w regionie","l":0},{"v":"karuzela","g":"wideo","n":"Dziś w Lesznie","l":0}]}"#.utf8))
    static let rolki = [
        RolkaSkrot(id: "p1", tytul: "Jarmark na Rynku", autor: "", zmieniono: "2", stan: "gotowa", wersja: 1, dlugosc: 42, format: "9x16", plakat: "https://tvml.pl/assets/img/logo-dzien.png", podglad: nil),
        RolkaSkrot(id: "p2", tytul: "Skrót meczu Unii Leszno", autor: "", zmieniono: "1", stan: "robocza", wersja: 0, dlugosc: 190, format: "16x9", plakat: "", podglad: nil),
    ]
}
#endif

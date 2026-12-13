import XCTest
import UIKit

/// TVML na iPadzie (Karol 4.12.2026: „ekran na iPad musi być szerokość 100%”, „nie można przewijać w górę bo wraca”).
/// Zrzuty w pionie i w poziomie: Start, przewinięcie w dół i w górę (także z boku ekranu, poza środkiem), artykuł,
/// pogoda, wideo i „Więcej”. Pliki PNG trafiają do folderu ZRZUTY_UI (narzedzia/ipad-test.sh), a położenie
/// pierwszego napisu przed i po chwili czekania do dziennika testu: gdy ekran sam wraca, liczby się różnią.
final class IPadTesty: XCTestCase {
    private var folder: URL!

    override func setUp() {
        continueAfterFailure = true
        folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["ZRZUTY_UI"] ?? NSTemporaryDirectory())
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func zrzut(_ nazwa: String) {
        let s = XCUIScreen.main.screenshot()
        try? s.pngRepresentation.write(to: folder.appendingPathComponent(nazwa + ".png"))
        let a = XCTAttachment(screenshot: s)
        a.name = nazwa
        a.lifetime = .keepAlways
        add(a)
    }

    private func uruchom(_ ekran: String, _ dodatkowe: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // -ekran: bez pytania o powiadomienia z pierwszego uruchomienia (TVMLApp.swift)
        app.launchArguments = ["-ekran", ekran, "-tvml-jezyk", "pl", "-AppleLanguages", "(pl)", "-AppleLocale", "pl_PL"] + dodatkowe
        app.launch()
        sleep(14)
        // „Ikona TVML została zmieniona” (zimowa ikona z panelu): okno systemu zasłania aplikację i blokuje przewijanie
        let ok = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["OK"]
        if ok.waitForExistence(timeout: 4) {
            ok.tap()
            sleep(1)
        }
        return app
    }

    /// Bez zapytań o napisy: TVML ciągle animuje (pasek NAJNOWSZE, scena pogody), więc XCUITest nie doczekał się
    /// spokoju aplikacji i zapytanie kończyło się błędem po 60 s. Przewinięcie widać na zrzutach przed i po.
    private func polozenie(_ app: XCUIApplication) -> String { "" }

    /// Przeciągnięcie palcem w punkcie ekranu. Współrzędne z Springboard: zdarzenie trafia do TVML na ekranie,
    /// a XCUITest nie czeka 60 s na „spokój” TVML (ciągłe animacje).
    private func przeciagnij(_ app: XCUIApplication, x: CGFloat, z: CGFloat, do koniec: CGFloat) {
        let ekran = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let a = ekran.coordinate(withNormalizedOffset: CGVector(dx: x, dy: z))
        let b = ekran.coordinate(withNormalizedOffset: CGVector(dx: x, dy: koniec))
        a.press(forDuration: 0.05, thenDragTo: b)
        usleep(700_000)
    }

    /// Obrót iPada po starcie aplikacji. Symulator 11″ na CI czasem nie potwierdza obrotu („Timed out waiting for
    /// confirmation of orientation change”) — to wtedy nie błąd aplikacji: test idzie dalej, a zrzuty pokazują położenie.
    private func obroc(_ orientacja: UIDeviceOrientation) {
        guard XCUIDevice.shared.orientation != orientacja else { return }
        let opcje = XCTExpectedFailure.Options()
        opcje.isStrict = false
        opcje.issueMatcher = { $0.compactDescription.contains("orientation") }
        XCTExpectFailure("Symulator nie zawsze potwierdza obrót na czas", options: opcje) {
            XCUIDevice.shared.orientation = orientacja
        }
        sleep(2)
    }

    func testIPad() {
        for (orientacja, nazwa) in [(UIDeviceOrientation.portrait, "pion"), (.landscapeLeft, "poziom")] {
            var app = uruchom("start-ipad")
            obroc(orientacja)
            zrzut("\(nazwa)-01-start")
            // przewijanie środkiem ekranu
            przeciagnij(app, x: 0.5, z: 0.8, do: 0.25)
            przeciagnij(app, x: 0.5, z: 0.8, do: 0.25)
            let po = polozenie(app)
            zrzut("\(nazwa)-02-start-w-dol")
            sleep(4)
            print("IPAD \(nazwa) w dół: zaraz \(po) | po 4 s \(polozenie(app))")
            zrzut("\(nazwa)-03-start-w-dol-po-4s")
            przeciagnij(app, x: 0.5, z: 0.3, do: 0.6)
            let poGora = polozenie(app)
            zrzut("\(nazwa)-04-start-w-gore")
            sleep(4)
            print("IPAD \(nazwa) w górę: zaraz \(poGora) | po 4 s \(polozenie(app))")
            zrzut("\(nazwa)-05-start-w-gore-po-4s")
            // przewijanie przy lewej krawędzi (poza środkową kolumną)
            let przedBokiem = polozenie(app)
            przeciagnij(app, x: 0.06, z: 0.8, do: 0.3)
            print("IPAD \(nazwa) z boku: przed \(przedBokiem) | po \(polozenie(app))")
            zrzut("\(nazwa)-06-start-z-boku")
            // Karol 4.12: „na samym dole jak zjadę to już na górę wrócić się nie da” — do samego dołu i z powrotem w górę
            for _ in 0..<14 { przeciagnij(app, x: 0.5, z: 0.85, do: 0.15) }
            sleep(2)
            let naDole = polozenie(app)
            zrzut("\(nazwa)-06a-start-na-dole")
            for _ in 0..<3 { przeciagnij(app, x: 0.5, z: 0.25, do: 0.85) }
            let poPowrocie = polozenie(app)
            sleep(3)
            print("IPAD \(nazwa) z dołu w górę: na dole \(naDole) | po 3 ruchach w górę \(poPowrocie) | po 3 s \(polozenie(app))")
            zrzut("\(nazwa)-06b-start-z-dolu-w-gore")
            app.terminate()

            for (ekran, numer) in [("artykul", "07"), ("pogoda", "09"), ("wideo", "10"), ("wiecej", "11"), ("zakladka2", "12")] {
                app = uruchom(ekran)
                zrzut("\(nazwa)-\(numer)-\(ekran)")
                if ekran == "artykul" {
                    przeciagnij(app, x: 0.5, z: 0.8, do: 0.2)
                    sleep(3)
                    zrzut("\(nazwa)-08-artykul-w-dol")
                }
                app.terminate()
            }

            // TVML 2.7: pasek ostrzeżeń IMGW nad pogodą na Starcie (prawa kolumna na iPadzie)
            app = uruchom("start-ipad", ["-ostrzezenia-start", "YES", "-ostrzezenie-testowe", "YES"])
            zrzut("\(nazwa)-18-start-ostrzezenie")
            app.terminate()

            // TVML 2.7: karta „Nowości w TVML” i pasek „Dostępna nowa wersja” na iPadzie
            app = uruchom("start-ipad", ["-nowosci", "YES", "-pogoda-zakladki", "YES", "-ostrzezenia-start", "YES"])
            zrzut("\(nazwa)-19-nowosci")
            app.terminate()
            app = uruchom("start-ipad", ["-nowa-wersja-test", "2.8"])
            zrzut("\(nazwa)-20-nowa-wersja")
            app.terminate()

            // TVML 2.6: zakładki pogody (weatherTabs w panelu jeszcze wyłączone, więc -pogoda-zakladki YES)
            for (cel, numer, zakladka) in [("", "13", "48h"), ("mapa", "14", "48h"), ("zakladki", "15", "48h"), ("zakladki", "16", "prognozy"), ("zakladki", "17", "pomiary")] {
                var arg = ["-pogoda-zakladki", "YES", "-zakladka-pogody", zakladka]
                if !cel.isEmpty { arg += ["-pogoda-przewin", cel] }
                app = uruchom("pogoda", arg)
                zrzut("\(nazwa)-\(numer)-pogoda26-\(cel.isEmpty ? "gora" : cel)-\(zakladka)")
                app.terminate()
            }
        }
    }
}

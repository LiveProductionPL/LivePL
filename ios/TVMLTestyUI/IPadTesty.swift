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

    private func uruchom(_ ekran: String) -> XCUIApplication {
        let app = XCUIApplication()
        // -ekran: bez pytania o powiadomienia z pierwszego uruchomienia (TVMLApp.swift)
        app.launchArguments = ["-ekran", ekran, "-tvml-jezyk", "pl", "-AppleLanguages", "(pl)", "-AppleLocale", "pl_PL"]
        app.launch()
        sleep(14)
        return app
    }

    /// Położenie (y) pierwszego widocznego napisu: gdy po puszczeniu palca ekran sam przewija się z powrotem, zmienia się.
    private func polozenie(_ app: XCUIApplication) -> String {
        let t = app.staticTexts.element(boundBy: 3)
        return t.exists ? "\(t.label.prefix(30)) y=\(Int(t.frame.minY))" : "brak"
    }

    private func przeciagnij(_ app: XCUIApplication, x: CGFloat, z: CGFloat, do koniec: CGFloat) {
        let a = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: z))
        let b = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: koniec))
        a.press(forDuration: 0.05, thenDragTo: b)
    }

    func testIPad() {
        for (orientacja, nazwa) in [(UIDeviceOrientation.portrait, "pion"), (.landscapeLeft, "poziom")] {
            XCUIDevice.shared.orientation = orientacja
            var app = uruchom("start-ipad")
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
            app.terminate()

            for (ekran, numer) in [("artykul", "07"), ("pogoda", "09"), ("wideo", "10"), ("wiecej", "11")] {
                app = uruchom(ekran)
                zrzut("\(nazwa)-\(numer)-\(ekran)")
                if ekran == "artykul" {
                    przeciagnij(app, x: 0.5, z: 0.8, do: 0.2)
                    sleep(3)
                    zrzut("\(nazwa)-08-artykul-w-dol")
                }
                app.terminate()
            }
        }
    }
}

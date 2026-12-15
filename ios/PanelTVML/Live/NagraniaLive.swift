// Surówka z telefonu (Karol 15.12.2026): iPhone nagrywa transmisję u siebie, a po jej końcu wysyła plik na tvml.pl
// (op nagranie). Grafiki i przełączenia kamer dokłada serwer. Plik znika z telefonu dopiero, gdy serwer potwierdzi całość;
// przerwana wysyłka rusza od miejsca, w którym stanęła, także po ponownym uruchomieniu aplikacji.
import AVFoundation
import SwiftUI

/// Jeden plik w trakcie nagrywania: kolejne segmenty fMP4 dopisywane na dysk (po awarii zostaje wszystko do ostatnich 2 s).
final class PlikSurowki: NSObject, AVAssetWriterDelegate, @unchecked Sendable {
    private let uchwyt: FileHandle
    private let roboczy: URL
    private let gotowy: URL
    private let blokada = NSLock()
    private var zamkniety = false

    /// Nazwa niesie wszystko, czego trzeba do wysyłki: <transmisja>_<kamera>_<początek w ms>.
    init?(id: String, kam: String, ms: Int) {
        guard let k = PlikSurowki.katalog() else { return nil }
        if let wolne = try? k.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
           wolne < 1_500_000_000 { return nil }
        roboczy = k.appendingPathComponent("\(id)_\(kam)_\(ms).part")
        gotowy = k.appendingPathComponent("\(id)_\(kam)_\(ms).mp4")
        guard FileManager.default.createFile(atPath: roboczy.path, contents: nil),
              let u = try? FileHandle(forWritingTo: roboczy) else { return nil }
        uchwyt = u
        super.init()
    }

    func assetWriter(_ writer: AVAssetWriter, didOutputSegmentData segmentData: Data, segmentType: AVAssetSegmentType, segmentReport: AVAssetSegmentReport?) {
        dopisz(segmentData)
    }

    func dopisz(_ d: Data) {
        blokada.lock(); defer { blokada.unlock() }
        guard !zamkniety else { return }
        do {
            try uchwyt.write(contentsOf: d)
            let n = d.count
            Task { @MainActor in WysylkaNagran.wspolna.nagrane += n }
        } catch { WysylkaNagran.zglos(error) }
    }

    func zamknij() {
        blokada.lock(); defer { blokada.unlock() }
        guard !zamkniety else { return }
        zamkniety = true
        try? uchwyt.close()
        try? FileManager.default.moveItem(at: roboczy, to: gotowy)
    }

    static func katalog() -> URL? {
        guard let b = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        var k = b.appendingPathComponent("live-nagrania", isDirectory: true)
        try? FileManager.default.createDirectory(at: k, withIntermediateDirectories: true)
        var w = URLResourceValues(); w.isExcludedFromBackup = true
        try? k.setResourceValues(w)
        return k
    }
}

/// Wysyłka nagrań na tvml.pl — jedna na całą aplikację, pasek postępu pokazuje PanelWidok.
@MainActor
final class WysylkaNagran: ObservableObject {
    static let wspolna = WysylkaNagran()
    @Published private(set) var napis = ""
    @Published private(set) var blad = ""
    /// Ile bajtów surówki telefon zapisał w tej transmisji — widać to na ekranie nadawania.
    @Published var nagrane = 0
    private var oczekiwane = false
    private var powod = ""
    /// W czasie transmisji łącze jest dla obrazu — wysyłka czeka.
    var wstrzymana = false { didSet { if !wstrzymana, oldValue { ruszaj() } } }
    var token = "" { didSet { if token != oldValue { ruszaj() } } }
    private var zadanie: Task<Void, Never>?
    private let czesc = 8 * 1024 * 1024

    private struct Nagranie { let url: URL; let id: String; let kam: String; let ms: String }

    private func lista() -> [Nagranie] {
        guard let k = PlikSurowki.katalog(), let p = try? FileManager.default.contentsOfDirectory(at: k, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
        return p.compactMap { u in
            var u = u
            if u.pathExtension == "part" {
                // Aplikacja zamknęła się w trakcie nagrywania — plik jest dobry do ostatniego zapisanego segmentu.
                let d = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
                guard Date().timeIntervalSince(d) > 30 else { return nil }
                let n = u.deletingPathExtension().appendingPathExtension("mp4")
                guard (try? FileManager.default.moveItem(at: u, to: n)) != nil else { return nil }
                u = n
            }
            let c = u.deletingPathExtension().lastPathComponent.split(separator: "_").map(String.init)
            return u.pathExtension == "mp4" && c.count == 3 ? Nagranie(url: u, id: c[0], kam: c[1], ms: c[2]) : nil
        }
        .sorted { $0.ms < $1.ms }
    }

    func zamknijBlad() { blad = "" }

    /// Początek nadawania: licznik od zera, wysyłka starszych nagrań czeka.
    func nowaTransmisja() { wstrzymana = true; nagrane = 0; oczekiwane = false; powod = ""; blad = "" }
    /// Serwer ruszył z transmisją — od tej chwili telefon ma nagrywać.
    func nagrywanieRuszylo() { if !oczekiwane { oczekiwane = true } }
    nonisolated static func zglos(_ e: Error?) {
        let o = e.map { ($0 as NSError).localizedDescription + " (\(($0 as NSError).code))" } ?? "nieznany błąd zapisu"
        Task { @MainActor in wspolna.powod = o }
    }
    /// Koniec nadawania. Brak nagrania nie może przejść po cichu (próba 15.12).
    func koniecTransmisji() {
        let brak = oczekiwane && nagrane == 0
        oczekiwane = false
        wstrzymana = false
        ruszaj()
        if brak { blad = "Telefon nie nagrał tej transmisji: " + (powod.isEmpty ? "kamera nie podała obrazu do zapisu." : powod) }
    }

    /// Plik z ostatnich sekund jeszcze się domyka — wysyłka na niego czeka.
    private func domykaSie() -> Bool {
        guard let k = PlikSurowki.katalog(), let p = try? FileManager.default.contentsOfDirectory(at: k, includingPropertiesForKeys: nil) else { return false }
        return p.contains { $0.pathExtension == "part" }
    }

    func ruszaj() {
        guard zadanie == nil, !token.isEmpty, !wstrzymana else { return }
        zadanie = Task { [weak self] in
            await self?.wyslijWszystko()
            self?.napis = ""
            self?.zadanie = nil
        }
    }

    private func wyslijWszystko() async {
        // Po wyjściu z aplikacji system daje jeszcze chwilę; reszta dokończy się po powrocie.
        let tlo = UIApplication.shared.beginBackgroundTask(withName: "nagranie-tvml")
        defer { if tlo != .invalid { UIApplication.shared.endBackgroundTask(tlo) } }
        let api = LiveAPI(token: token)
        var czekam = 0
        while domykaSie(), czekam < 20, !wstrzymana {
            _ = lista()   // porzucony plik (ponad 30 s bez zapisu) zmienia tu nazwę na gotowy
            if !domykaSie() { break }
            napis = "Kończę zapisywać nagranie…"
            czekam += 1
            try? await Task.sleep(for: .seconds(2))
        }
        let wsz = lista()
        for (i, n) in wsz.enumerated() {
            if wstrzymana { return }
            let zostalo = wsz[(i + 1)...].filter { $0.id == n.id && $0.kam == n.kam }.count
            do {
                napis = "Wysyłam nagranie na TVML…"
                try await wyslij(n, zostalo, api) { p in
                    self.napis = "Wysyłam nagranie na TVML: \(p)%" + (wsz.count > 1 ? " (\(i + 1) z \(wsz.count))" : "")
                }
                if blad.hasPrefix("Nagranie czeka") { blad = "" }
            } catch let b as BladAPI {
                // Transmisji już nie ma w panelu — nagranie nie ma dokąd iść.
                if b.kod == 404 {
                    try? FileManager.default.removeItem(at: n.url)
                    blad = "Nagranie usunięte z telefonu: tej transmisji nie ma już w panelu."
                    continue
                }
                blad = "Nagranie czeka w telefonie: " + b.opis
                if b.ponowic { return }
            } catch {
                blad = "Nagranie czeka w telefonie: brak połączenia."
                return
            }
        }
    }

    private func wyslij(_ n: Nagranie, _ zostalo: Int, _ api: LiveAPI, _ postep: (Int) -> Void) async throws {
        let u = try FileHandle(forReadingFrom: n.url)
        defer { try? u.close() }
        let rozmiar = Int(try u.seekToEnd())
        if rozmiar < 1000 {
            try? FileManager.default.removeItem(at: n.url)
            if blad.isEmpty { blad = "Jedna z części nagrania w telefonie była pusta." }
            return
        }
        var od = -1, proby = 0
        while true {
            if wstrzymana { return }
            var pola = ["op": "nagranie", "id": n.id, "kam": n.kam, "ms": n.ms, "zostalo": String(zostalo)]
            var dane: Data?
            if od >= 0 {
                try u.seek(toOffset: UInt64(od))
                dane = try u.read(upToCount: czesc) ?? Data()
                pola["od"] = String(od)
                pola["koniec"] = od + (dane?.count ?? 0) >= rozmiar ? "1" : "0"
            }
            do {
                let j = try await api.nagranie(pola, dane)
                if (j["gotowe"] as? Bool) == true { try? FileManager.default.removeItem(at: n.url); return }
                guard let nowe = j["od"] as? Int else { throw BladAPI(opis: "Nieznana odpowiedź serwera.", kod: 400) }
                guard nowe < rozmiar else { throw BladAPI(opis: "Nagranie na serwerze jest dłuższe niż w telefonie.", kod: 400) }
                od = nowe; proby = 0
                postep(Int(100 * Double(od) / Double(rozmiar)))
            } catch {
                proby += 1
                if let b = error as? BladAPI, !b.ponowic { throw b }
                if proby > 6 { throw error }
                od = -1   // po zerwaniu pytamy serwer, ile już ma
                try await Task.sleep(for: .seconds(2 * proby))
            }
        }
    }
}

/// Pasek na dole ekranu: postęp wysyłki nagrania albo powód, dla którego czeka.
struct PasekNagran: View {
    @ObservedObject var w = WysylkaNagran.wspolna
    var body: some View {
        if !w.napis.isEmpty || !w.blad.isEmpty {
            HStack(spacing: 10) {
                if !w.napis.isEmpty { ProgressView().tint(.white) }
                Text(w.napis.isEmpty ? w.blad : w.napis).font(.footnote.weight(.semibold)).foregroundStyle(.white)
                if w.napis.isEmpty {
                    Spacer(minLength: 0)
                    Button("Ponów") { w.ruszaj() }.font(.footnote.weight(.bold)).foregroundStyle(Kolory.zloty)
                    Button { w.zamknijBlad() } label: { Image(systemName: "xmark").font(.footnote) }.foregroundStyle(.white).accessibilityLabel("Zamknij")
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 12).padding(.bottom, 8)
        }
    }
}

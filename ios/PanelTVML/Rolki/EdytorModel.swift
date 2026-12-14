// Natywne Studio Rolek — stan edytora: projekt, zaznaczenie, historia (cofnij/ponów), zapis na serwer, odtwarzacz.
import AVFoundation
import Combine
import SwiftUI

enum Zaznaczenie: Equatable {
    case klip(Int)
    case napis(Int)
    case muzyka
}

@MainActor
final class EdytorModel: ObservableObject {
    let id: String
    let api: RolkiAPI
    @Published var tytul = "Rolka"
    @Published var projekt = Projekt()
    @Published var media: [String: Media] = [:]
    @Published var zaznaczenie: Zaznaczenie?
    @Published var czas: Double = 0
    @Published var gra = false
    @Published var px: CGFloat = 60          // punktów na sekundę osi
    @Published var zapis = "Zapisano"
    @Published var blad: String?
    @Published var laduje = true
    @Published var wysylanie: [String: Double] = [:]
    @Published var render: (stan: String, postep: Int, komunikat: String)?
    let gracz = AVPlayer()
    let miniatury = Miniatury()

    private var historia: [Projekt] = []
    private var przyszlosc: [Projekt] = []
    private var zapisTask: Task<Void, Never>?
    private var budowaTask: Task<Void, Never>?
    private var obserwator: Any?
    private var subskrypcje = Set<AnyCancellable>()
    /// Oś przewija się za odtwarzaniem; przy przewijaniu palcem odtwarzacz idzie za osią.
    @Published var przewijaPalec = false

    init(id: String, token: String) {
        self.id = id
        self.api = RolkiAPI(token: token)
        // nowe miniatury odświeżają oś czasu
        miniatury.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subskrypcje)
        obserwator = gracz.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, self.gra else { return }
                self.czas = min(self.projekt.calosc, t.seconds)
                if self.czas >= self.projekt.calosc - 0.03 { self.pauza() }
            }
        }
    }

    func wczytaj() async {
        laduje = true
        do {
            let r = try await api.wczytaj(id)
            tytul = r.tytul
            projekt = r.projekt ?? Projekt()
            media = Dictionary((r.media ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            if r.stan == "kolejka" || r.stan == "render" { render = (r.stan, r.postep, r.etap); sledzRender() }
            przebuduj()
        } catch {
            blad = error.localizedDescription
        }
        laduje = false
    }

    // MARK: zmiany i historia

    var mozeCofnac: Bool { !historia.isEmpty }
    var mozePonowic: Bool { !przyszlosc.isEmpty }

    /// Każda zmiana projektu przechodzi tędy: historia, przebudowa podglądu, zapis po chwili.
    func zmien(_ opis: String = "", _ f: (inout Projekt) -> Void) {
        let przed = projekt
        var p = projekt
        f(&p)
        guard p != przed else { return }
        historia.append(przed)
        if historia.count > 80 { historia.removeFirst() }
        przyszlosc.removeAll()
        projekt = p
        czas = min(czas, projekt.calosc)
        przebuduj()
        planujZapis()
    }

    func cofnij() {
        guard let p = historia.popLast() else { return }
        przyszlosc.append(projekt); projekt = p; zaznaczenie = nil; przebuduj(); planujZapis()
    }

    func ponow() {
        guard let p = przyszlosc.popLast() else { return }
        historia.append(projekt); projekt = p; zaznaczenie = nil; przebuduj(); planujZapis()
    }

    private func planujZapis() {
        zapis = "Zapisywanie…"
        zapisTask?.cancel()
        zapisTask = Task {
            try? await Task.sleep(nanoseconds: 900_000_000)
            if Task.isCancelled { return }
            await zapiszTeraz()
        }
    }

    func zapiszTeraz() async {
        do {
            try await api.zapisz(id, projekt)
            zapis = "Zapisano"
        } catch {
            zapis = "Nie zapisano"
            blad = error.localizedDescription
        }
    }

    // MARK: odtwarzacz

    func przebuduj() {
        budowaTask?.cancel()
        let p = projekt, m = media, t = czas
        budowaTask = Task {
            let el = await Podglad.zbuduj(p, media: m)
            if Task.isCancelled { return }
            gracz.replaceCurrentItem(with: el)
            _ = await gracz.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    func graj() {
        if gra { pauza(); return }
        if czas >= projekt.calosc - 0.05 { czas = 0; skocz(0) }
        gra = true
        gracz.play()
    }

    func pauza() {
        gra = false
        gracz.pause()
    }

    /// Przewinięcie osi palcem → klatka w podglądzie.
    func skocz(_ t: Double) {
        czas = max(0, min(projekt.calosc, t))
        gracz.seek(to: CMTime(seconds: czas, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    // MARK: operacje montażu

    var zaznaczonyKlip: Int? { if case .klip(let i) = zaznaczenie, projekt.klipy.indices.contains(i) { return i }; return nil }
    var zaznaczonyNapis: Int? { if case .napis(let i) = zaznaczenie, projekt.napisy.indices.contains(i) { return i }; return nil }

    func podziel() {
        guard let i = zaznaczonyKlip ?? projekt.klip(w: czas) else { return }
        let start = projekt.poczatki[i], k = projekt.klipy[i]
        let w = k.od + (czas - start) * max(0.25, k.tempo)
        guard w > k.od + 0.2, w < k.koniec - 0.2 else { return }
        zmien { p in
            var a = k, b = k
            a.koniec = w; a.przejscie = "brak"
            b.id = UUID(); b.od = w
            p.klipy[i] = a
            p.klipy.insert(b, at: i + 1)
        }
        zaznaczenie = .klip(i + 1)
    }

    func usun() {
        switch zaznaczenie {
        case .klip(let i)? where projekt.klipy.indices.contains(i): zmien { $0.klipy.remove(at: i) }
        case .napis(let i)? where projekt.napisy.indices.contains(i): zmien { $0.napisy.remove(at: i) }
        case .muzyka?: zmien { $0.muzyka.m = "" }
        default: break
        }
        zaznaczenie = nil
    }

    func duplikuj() {
        switch zaznaczenie {
        case .klip(let i)? where projekt.klipy.indices.contains(i):
            zmien { var k = $0.klipy[i]; k.id = UUID(); $0.klipy.insert(k, at: i + 1) }
            zaznaczenie = .klip(i + 1)
        case .napis(let i)? where projekt.napisy.indices.contains(i):
            zmien { var n = $0.napisy[i]; n.id = UUID(); let d = n.koniec - n.od; n.od = n.koniec; n.koniec = n.od + d; $0.napisy.append(n) }
            zaznaczenie = .napis(projekt.napisy.count - 1)
        default: break
        }
    }

    func przesun(_ o: Int) {
        guard let i = zaznaczonyKlip, projekt.klipy.indices.contains(i + o) else { return }
        zmien { $0.klipy.swapAt(i, i + o) }
        zaznaczenie = .klip(i + o)
        czas = projekt.poczatki[i + o] + 0.01
        skocz(czas)
    }

    func dodajNapis() {
        let od = projekt.calosc > 0 ? min(czas, max(0, projekt.calosc - 1)) : 0
        zmien { $0.napisy.append(Napis(t: "Twój napis", od: od, koniec: od + 3)) }
        zaznaczenie = .napis(projekt.napisy.count - 1)
    }

    // MARK: render

    func renderuj() async {
        pauza()
        zapisTask?.cancel()
        await zapiszTeraz()
        do {
            let msg = try await api.renderuj(id)
            render = ("kolejka", 0, msg)
            sledzRender()
        } catch {
            blad = error.localizedDescription
        }
    }

    private func sledzRender() {
        Task {
            while let r = render, r.stan == "kolejka" || r.stan == "render" {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let s = try? await api.stan(id) else { continue }
                render = (s.stan, s.postep, s.stan == "blad" ? s.komunikat : s.etap)
            }
        }
    }

    // MARK: dodawanie nagrań z telefonu

    func dodaj(plik: URL, typ: String, nazwa: String) async {
        var dl = 0.0
        if typ == "wideo" { dl = (try? await AVURLAsset(url: plik).load(.duration).seconds) ?? 0 }
        let mid = RolkiAPI.nowyMid()
        media[mid] = Media(id: mid, typ: typ, nazwa: nazwa, dlugosc: dl)
        wysylanie[mid] = 0
        let na = projekt.klipy.count
        zmien { $0.klipy.append(Klip(m: mid, od: 0, koniec: typ == "obraz" ? 4 : max(0.5, dl), ruch: typ == "obraz" ? "najazd" : "brak")) }
        zaznaczenie = .klip(na)
        do {
            let gotowe = try await api.wgraj(id: id, mid: mid, plik: plik, nazwa: nazwa, typ: typ, dlugosc: dl) { [weak self] p in
                self?.wysylanie[mid] = p
            }
            if var g = gotowe { if g.dlugosc == 0 { g.dlugosc = dl }; media[mid] = g }
            wysylanie[mid] = nil
            przebuduj()
            await zapiszTeraz()
        } catch {
            wysylanie[mid] = nil
            blad = "„\(nazwa)”: \(error.localizedDescription)"
        }
        try? FileManager.default.removeItem(at: plik)
    }
}

// Natywne Studio Rolek — stan edytora: projekt, zaznaczenie, historia (cofnij/ponów), zapis na serwer, odtwarzacz,
// kolejka wysyłki nagrań. Zasady bezpieczeństwa: zapisujemy TYLKO po udanym wczytaniu i tylko gdy coś się zmieniło
// (inaczej nieudane wczytanie nadpisałoby rolkę pustym projektem).
import AVFoundation
import Combine
import SwiftUI

enum Zaznaczenie: Equatable {
    case klip(Int)
    case napis(Int)
    case muzyka
    case dzwiek(Int)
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
    /// Krótka podpowiedź na dole ekranu (znika sama).
    @Published var komunikat: String?
    @Published var laduje = true
    @Published var wysylanie: [String: Double] = [:]
    @Published var render: (stan: String, postep: Int, komunikat: String)?
    /// Pliki, których wysyłka się nie dokończyła (np. przerwana) — blokują render, do usunięcia.
    @Published var niedokonczone: [String] = []
    let gracz = AVPlayer()
    let miniatury = Miniatury()
    let fale = Fale()
    /// Grafika oprawy do podglądu (z serwera) i pamięć podręczna wszystkich opraw w tym formacie.
    @Published var oprawaObraz: UIImage?
    @Published var oprawy: [String: UIImage] = [:]
    private var oprawyFormat = ""

    func odswiezOprawe() {
        let st = projekt.oprawa, f = projekt.format
        if oprawyFormat != f { oprawy = [:]; oprawyFormat = f }
        if st == "brak" { oprawaObraz = nil; return }
        if let o = oprawy[st] { oprawaObraz = o; return }
        Task {
            let o = await api.oprawa(id, styl: st, format: f)
            if let o { oprawy[st] = o }
            if projekt.oprawa == st, projekt.format == f { oprawaObraz = o }
        }
    }

    /// Wszystkie oprawy na kafle arkusza wyboru.
    func wczytajOprawy() {
        let f = projekt.format
        if oprawyFormat != f { oprawy = [:]; oprawyFormat = f }
        for st in Slowniki.oprawy.map(\.id) where st != "brak" && oprawy[st] == nil {
            Task { if let o = await api.oprawa(id, styl: st, format: f), projekt.format == f { oprawy[st] = o } }
        }
    }

    private(set) var wczytano = false
    private var zmiany = 0          // licznik zmian projektu
    private var zapisane = 0        // ile zmian już na serwerze
    private var historia: [Projekt] = []
    private var przyszlosc: [Projekt] = []
    private var ostatniaScalana: (klucz: String, kiedy: Date)?
    private var zapisTask: Task<Void, Never>?
    private var budowaTask: Task<Void, Never>?
    private var komunikatTask: Task<Void, Never>?
    private var obserwator: Any?
    private var subskrypcje = Set<AnyCancellable>()
    private var kolejka: [(mid: String, plik: URL, typ: String, nazwa: String, dlugosc: Double)] = []
    private var wysylkaTrwa = false

    init(id: String, token: String) {
        self.id = id
        self.api = RolkiAPI(token: token)
        // nowe miniatury odświeżają oś czasu
        miniatury.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subskrypcje)
        fale.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subskrypcje)
        fale.api = api; fale.rolka = id
        obserwator = gracz.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, self.gra else { return }
                self.czas = min(self.projekt.calosc, t.seconds)
                if self.czas >= self.projekt.calosc - 0.03 { self.pauza() }
                if let s = self.stopW, self.czas >= s { self.stopW = nil; self.pauza() }
            }
        }
    }

    func wczytaj() async {
        laduje = true
        do {
            let r = try await api.wczytaj(id)
            tytul = r.tytul
            projekt = r.projekt ?? Projekt()
            odswiezOprawe()
            media = Dictionary((r.media ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            niedokonczone = media.values.filter { !$0.gotowy }.map(\.id)
            if r.stan == "kolejka" || r.stan == "render" { render = (r.stan, r.postep, r.etap); sledzRender() }
            wczytano = true
            przebuduj()
        } catch {
            blad = error.localizedDescription
        }
        laduje = false
    }

    /// Klipy w naprawie (id mediów) — przycisk pokazuje postęp.
    @Published var naprawiane: Set<String> = []

    /// Naprawa uszkodzonego klipu: serwer przekodowuje plik na czysty MP4 (pomija zepsute fragmenty), potem podgląd gra nowy plik.
    func napraw(_ i: Int) async {
        guard projekt.klipy.indices.contains(i) else { return }
        let mid = projekt.klipy[i].m
        guard !naprawiane.contains(mid) else { return }
        pauza()
        do { _ = try await api.wyslij(["op": "napraw", "id": id, "mid": mid]) }
        catch { blad = error.localizedDescription; return }
        naprawiane.insert(mid)
        pokaz("Naprawiam klip na serwerze — zwykle do minuty.")
        defer { naprawiane.remove(mid) }
        for _ in 0..<300 {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let r = try? await api.wczytaj(id), let md = r.media?.first(where: { $0.id == mid }) else { continue }
            if md.naprawa == "gotowa" {
                media[mid] = md
                przebuduj()
                pokaz("Klip naprawiony.")
                return
            }
            if md.naprawa == "blad" {
                blad = md.naprawaBlad.isEmpty ? "Tego pliku nie da się naprawić — nagraj albo wgraj go jeszcze raz." : md.naprawaBlad
                return
            }
        }
    }

    func pokaz(_ tekst: String) {
        komunikat = tekst
        komunikatTask?.cancel()
        komunikatTask = Task { try? await Task.sleep(nanoseconds: 2_600_000_000); if !Task.isCancelled { komunikat = nil } }
    }

    // MARK: zmiany i historia

    var mozeCofnac: Bool { !historia.isEmpty }
    var mozePonowic: Bool { !przyszlosc.isEmpty }
    var saZmiany: Bool { zmiany != zapisane }

    /// Każda zmiana projektu przechodzi tędy: historia, przebudowa podglądu (tylko gdy trzeba), zapis po chwili.
    /// `scal`: kolejne zmiany z tym samym kluczem w ciągu 1,5 s to jeden krok cofania (suwak, kolor).
    func zmien(scal: String? = nil, _ f: (inout Projekt) -> Void) {
        guard wczytano else { return }
        let przed = projekt
        var p = projekt
        f(&p)
        guard p != przed else { return }
        if let k = scal, let o = ostatniaScalana, o.klucz == k, Date().timeIntervalSince(o.kiedy) < 1.5 {
            // ten sam ruch suwaka — bez nowego wpisu w historii
        } else {
            historia.append(przed)
            if historia.count > 80 { historia.removeFirst() }
        }
        ostatniaScalana = scal.map { ($0, Date()) }
        przyszlosc.removeAll()
        ustaw(p, przed: przed)
    }

    private func ustaw(_ p: Projekt, przed: Projekt) {
        projekt = p
        czas = min(czas, projekt.calosc)
        // napisy rysuje SwiftUI — podgląd składamy od nowa tylko przy zmianie klipów, muzyki albo formatu
        if p.klipy != przed.klipy || p.muzyka != przed.muzyka || p.dzwieki != przed.dzwieki || p.format != przed.format { przebuduj() }
        if p.oprawa != przed.oprawa || p.format != przed.format { odswiezOprawe() }
        zmiany += 1
        planujZapis()
    }

    func cofnij() {
        guard let p = historia.popLast() else { return }
        przyszlosc.append(projekt); zaznaczenie = nil; ostatniaScalana = nil; ustaw(p, przed: projekt)
    }

    func ponow() {
        guard let p = przyszlosc.popLast() else { return }
        historia.append(projekt); zaznaczenie = nil; ostatniaScalana = nil; ustaw(p, przed: projekt)
    }

    private func planujZapis() {
        zapis = "Zapisywanie…"
        zapisTask?.cancel()          // przesuwa tylko odliczanie — nie przerywa zapisu, który już leci
        zapisTask = Task {
            try? await Task.sleep(nanoseconds: 900_000_000)
            if Task.isCancelled { return }
            Task { await self.zapiszTeraz() }   // osobne zadanie: kolejna zmiana go nie anuluje
        }
    }

    private var zapisTrwa = false

    /// Zapis na serwer — tylko po udanym wczytaniu i gdy są niezapisane zmiany. Zapisy idą po kolei.
    func zapiszTeraz() async {
        zapisTask?.cancel()
        while zapisTrwa { try? await Task.sleep(nanoseconds: 100_000_000) }
        guard wczytano, saZmiany else { if wczytano { zapis = "Zapisano" }; return }
        zapisTrwa = true
        defer { zapisTrwa = false }
        let nr = zmiany, p = projekt
        do {
            let ostrzezenie = try await api.zapisz(id, p)
            zapisane = max(zapisane, nr)
            zapis = saZmiany ? "Zapisywanie…" : "Zapisano"
            if let o = ostrzezenie { pokaz(o) }
        } catch is CancellationError {
            zapis = "Nie zapisano"
        } catch let e as URLError where e.code == .cancelled {
            zapis = "Nie zapisano"
        } catch {
            zapis = "Nie zapisano"
            blad = error.localizedDescription
        }
        if saZmiany && zapis == "Zapisywanie…" { planujZapis() }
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
        guard projekt.calosc > 0 else { return }
        if czas >= projekt.calosc - 0.05 { skocz(0) }
        gra = true
        gracz.play()
    }

    /// Koniec krótkiego pokazu (np. przejścia po wybraniu).
    var stopW: Double?

    /// Pokaz fragmentu po przebudowie podglądu (np. świeżo wybrane przejście).
    func odtworzFragment(od: Double, do koniec: Double) async {
        await budowaTask?.value
        skocz(max(0, od))
        stopW = koniec
        graj()
    }

    /// Przejście za klipem i: chwila przed, przejście, chwila po.
    func pokazPrzejscie(_ i: Int) {
        guard i + 1 < projekt.klipy.count else { return }
        let t = projekt.poczatki[i + 1], d = projekt.przejscieDl(i + 1)
        Task { await odtworzFragment(od: t - 0.7, do: t + d + 0.7) }
    }

    func pauza() {
        stopW = nil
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

    func czyObraz(_ k: Klip) -> Bool { media[k.m]?.typ == "obraz" }

    /// Zaznaczenie klipu: głowica wskakuje w ten klip, jeśli stoi poza nim (jak w panelu).
    func zaznacz(klip i: Int) {
        guard projekt.klipy.indices.contains(i) else { return }
        if zaznaczenie == .klip(i) { zaznaczenie = nil; return }
        zaznaczenie = .klip(i)
        let s = projekt.poczatki[i], e = s + projekt.widoczne(i)
        if czas < s || czas >= e { pauza(); skocz(s + min(0.5, projekt.widoczne(i) / 2)) }
    }

    func podziel() {
        guard let i = zaznaczonyKlip ?? projekt.klip(w: czas) else { pokaz("Ustaw białą kreskę na klipie, który chcesz podzielić."); return }
        let start = projekt.poczatki[i], k = projekt.klipy[i]
        let lok = czas - start
        guard lok > 0.2, lok < k.dlugosc - 0.2 else { pokaz("Przesuń białą kreskę dalej od brzegu klipu."); return }
        zmien { p in
            var a = k, b = k
            b.id = UUID()
            a.przejscie = "brak"
            if czyObraz(k) {
                // zdjęcie: serwer liczy tylko długość (od zawsze 0)
                a.od = 0; a.koniec = lok
                b.od = 0; b.koniec = k.koniec - k.od - lok
            } else {
                let w = k.od + lok * max(0.25, k.tempo)
                a.koniec = w; b.od = w
            }
            p.klipy[i] = a
            p.klipy.insert(b, at: i + 1)
        }
        zaznaczenie = .klip(i + 1)
        pokaz("Podzielono klip.")
    }

    func usun() {
        switch zaznaczenie {
        case .klip(let i)? where projekt.klipy.indices.contains(i): zmien { $0.klipy.remove(at: i) }
        case .napis(let i)? where projekt.napisy.indices.contains(i): zmien { $0.napisy.remove(at: i) }
        case .muzyka?: zmien { $0.muzyka.m = "" }
        case .dzwiek(let i)? where projekt.dzwieki.indices.contains(i): zmien { $0.dzwieki.remove(at: i) }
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
        case .dzwiek(let i)? where projekt.dzwieki.indices.contains(i):
            zmien { var d = $0.dzwieki[i]; d.id = UUID(); d.at += d.dlugosc; $0.dzwieki.append(d) }
            zaznaczenie = .dzwiek(projekt.dzwieki.count - 1)
        default: break
        }
    }

    func przesun(_ o: Int) {
        guard let i = zaznaczonyKlip, projekt.klipy.indices.contains(i + o) else { return }
        zmien { $0.klipy.swapAt(i, i + o) }
        zaznaczenie = .klip(i + o)
        skocz(projekt.poczatki[i + o] + 0.01)
    }

    func dodajNapis() {
        let od = projekt.calosc > 0 ? min(czas, max(0, projekt.calosc - 1)) : 0
        zmien { $0.napisy.append(Napis(t: "Twój napis", od: od, koniec: od + 3)) }
        zaznaczenie = .napis(projekt.napisy.count - 1)
    }

    // MARK: render

    func renderuj() async {
        pauza()
        if !niedokonczone.isEmpty { blad = "Najpierw usuń pliki, których wysyłka się nie dokończyła."; return }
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

    // MARK: nagrania z telefonu — najpierw wszystkie klipy na oś, potem wysyłka po kolei

    func dodaj(plik: URL, typ: String, nazwa: String) async {
        guard wczytano else { return }
        var dl = 0.0
        if typ == "wideo" { dl = (try? await AVURLAsset(url: plik).load(.duration).seconds) ?? 0 }
        let mid = RolkiAPI.nowyMid()
        var md = Media(id: mid, typ: typ, nazwa: nazwa, dlugosc: dl)
        md.lokalny = plik
        media[mid] = md
        wysylanie[mid] = 0
        let na = projekt.klipy.count
        zmien { $0.klipy.append(Klip(m: mid, od: 0, koniec: typ == "obraz" ? 4 : max(0.5, dl), ruch: typ == "obraz" ? "najazd" : "brak")) }
        zaznaczenie = .klip(na)
        kolejka.append((mid, plik, typ, nazwa, dl))
        if !wysylkaTrwa { Task { await wysylaj() } }
    }

    /// Lektor nagrany w telefonie albo dźwięk z pliku: ścieżka od miejsca `at` na osi, wysyłka jak klipy.
    func dodajDzwiek(plik: URL, at: Double, typ: String, nazwa: String, czysc: String = "brak", dlugosc: Double? = nil) async {
        guard wczytano else { return }
        var dl = dlugosc ?? 0
        if dl <= 0 { dl = (try? await AVURLAsset(url: plik).load(.duration).seconds) ?? 0 }
        guard dl > 0.2 else { blad = "Nie da się odczytać tego dźwięku."; return }
        let mid = RolkiAPI.nowyMid()
        var md = Media(id: mid, typ: "audio", nazwa: nazwa, dlugosc: dl)
        md.lokalny = plik
        media[mid] = md
        wysylanie[mid] = 0
        var d = Dzwiek(m: mid, at: max(0, at), koniec: dl, typ: typ)
        d.czysc = czysc
        zmien { $0.dzwieki.append(d) }
        zaznaczenie = .dzwiek(projekt.dzwieki.count - 1)
        kolejka.append((mid, plik, "audio", nazwa, dl))
        if !wysylkaTrwa { Task { await wysylaj() } }
    }

    private func wysylaj() async {
        wysylkaTrwa = true
        defer { wysylkaTrwa = false }
        while !kolejka.isEmpty {
            let z = kolejka.removeFirst()
            do {
                let gotowe = try await api.wgraj(id: id, mid: z.mid, plik: z.plik, nazwa: z.nazwa, typ: z.typ, dlugosc: z.dlugosc) { [weak self] p in
                    self?.wysylanie[z.mid] = p
                }
                if var g = gotowe {
                    if g.dlugosc == 0 { g.dlugosc = z.dlugosc }
                    g.lokalny = media[z.mid]?.lokalny
                    media[z.mid] = g
                } else {
                    media[z.mid]?.gotowy = true
                }
                wysylanie[z.mid] = nil
                await zapiszTeraz()
            } catch {
                // nieudany plik znika z rolki (i z serwera), żeby nie blokował renderu
                wysylanie[z.mid] = nil
                usunKlipyPliku(z.mid)
                await api.usunMedia(id, z.mid)
                media[z.mid] = nil
                try? FileManager.default.removeItem(at: z.plik)
                blad = "„\(z.nazwa)” nie wysłał się: \(error.localizedDescription)"
            }
        }
    }

    private func usunKlipyPliku(_ mid: String) {
        guard projekt.klipy.contains(where: { $0.m == mid }) || projekt.dzwieki.contains(where: { $0.m == mid }) else { return }
        zmien { $0.klipy.removeAll { $0.m == mid }; $0.dzwieki.removeAll { $0.m == mid } }
        zaznaczenie = nil
    }

    /// Usuwa pliki po przerwanej wysyłce (z osi i z serwera).
    func usunNiedokonczone() async {
        for mid in niedokonczone {
            usunKlipyPliku(mid)
            await api.usunMedia(id, mid)
            media[mid] = nil
        }
        niedokonczone = []
        await zapiszTeraz()
    }

    /// Przed zamknięciem: zapis zmian i sprzątanie plików tymczasowych (wysyłki w toku przerywamy).
    func zamykam() async {
        pauza()
        await zapiszTeraz()
        for m in media.values { if let l = m.lokalny, wysylanie[m.id] == nil { try? FileManager.default.removeItem(at: l) } }
    }
}

// Studio — „Lektor”: dziennikarz czyta tekst materiału z Montażu i nagrywa go telefonem (Karol 16.12.2026: „sam dziennikarz
// poprzez swój telefon, musi być wtedy otoczenie wyciszone”). Przed nagraniem 2 sekundy ciszy sprawdzają tło.
// Dane i wysyłka: tvml-db.php?action=montaz, jak panel-studio-montaz-lektor.js. Serwer czyści dźwięk i wstawia go na oś czasu.
import AVFoundation
import SwiftUI

struct MaterialLektora: Decodable, Identifiable, Equatable {
    let id: String
    let tytul: String
    let autor: String
    let lektor: Int
}

struct FragmentLektora: Identifiable, Equatable {
    let id: String
    let tekst: String
    var nagrany: Bool
    /// Bez tekstu: dziennikarz mówi własnymi słowami, serwer sam wstawia nagranie na ścieżkę Lektor.
    var wolny = false

    static func wlasnymi() -> FragmentLektora {
        FragmentLektora(id: "b" + UUID().uuidString.lowercased().filter { $0 != "-" }.prefix(8), tekst: "", nagrany: false, wolny: true)
    }
}

@MainActor
final class SilnikLektora: NSObject, ObservableObject, AVAudioRecorderDelegate {
    enum Faza: Equatable { case start, tlo, glosno, odliczanie(Int), nagrywa, odsluch, wysyla, koniec, blad(String) }

    static let tloMax: Float = -45          // jak TLO_MAX w panelu
    static let ciszaWazna: TimeInterval = 600

    @Published var fragmenty: [FragmentLektora] = []
    @Published var nr = 0
    @Published var faza: Faza = .start
    @Published var poziom: Float = -90
    @Published var czas: TimeInterval = 0
    @Published var postep = 0.0
    @Published var uwaga = ""
    @Published var gra = false
    @Published var laduje = true
    @Published var bladWczytania: String?
    @Published var tytul = ""

    let id: String
    private var miejsce: Double?
    private let api: RolkiAPI
    private var nagrywarka: AVAudioRecorder?
    private var odtwarzacz: AVAudioPlayer?
    private var plik: URL?
    private var dlugosc: TimeInterval = 0
    private var cichoOd: Date?
    private var zadanie: Task<Void, Never>?
    private var wysylka: Task<Void, Never>?
    private var przerwa: NSObjectProtocol?

    init(id: String, token: String, miejsce: Double?) {
        self.id = id
        self.miejsce = miejsce
        api = RolkiAPI(token: token, akcja: "montaz")
        super.init()
        przerwa = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let typ = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            guard typ == .began else { return }
            Task { @MainActor in self?.przerwane() }
        }
    }

    deinit { if let przerwa { NotificationCenter.default.removeObserver(przerwa) } }

    var fragment: FragmentLektora? { fragmenty.indices.contains(nr) ? fragmenty[nr] : nil }
    var wolne: Bool {
        switch faza { case .start, .glosno, .odsluch, .blad: return true; default: return false }
    }
    var niezapisane: Bool { plik != nil || faza == .nagrywa || faza == .wysyla }

    func wczytaj() async {
        laduje = true; bladWczytania = nil
        defer { laduje = false }
        do {
            let j = try await api.wyslij(["op": "wczytaj", "id": id])
            let p = j["projekt"] as? [String: Any] ?? [:]
            let bloki = (p["tekst"] as? [String: Any])?["bloki"] as? [[String: Any]] ?? []
            let nagrane = Set((p["media"] as? [[String: Any]] ?? []).compactMap { $0["blok"] as? String })
            fragmenty = bloki.compactMap { b in
                guard b["typ"] as? String == "lektor", let i = b["id"] as? String,
                      let t = (b["t"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
                return FragmentLektora(id: i, tekst: t, nagrany: nagrane.contains(i))
            }
            fragmenty.append(.wlasnymi())
            tytul = p["tytul"] as? String ?? ""
            if miejsce == nil {   // otwarte z listy: za ostatnim lektorem na osi
                let a = (p["os"] as? [String: Any])?["a"] as? [[String: Any]] ?? []
                miejsce = a.filter { $0["tor"] as? String == "lektor" }.map { (k: [String: Any]) -> Double in
                    let l = { (n: String) in (k[n] as? NSNumber)?.doubleValue ?? 0 }
                    return l("at") + l("do") - l("od")
                }.max() ?? 0
            }
            nr = fragmenty.firstIndex { !$0.nagrany } ?? 0
        } catch where BladAPI.przerwane(error) {} catch { bladWczytania = error.localizedDescription }
    }

    func idz(_ o: Int) {
        porzuc()
        nr = max(0, min(fragmenty.count - 1, nr + o))
        faza = .start
    }

    /// Kolejne nagranie własnymi słowami, jedno po drugim.
    func jeszcze() {
        porzuc()
        fragmenty.removeAll { $0.wolny }
        fragmenty.append(.wlasnymi())
        nr = fragmenty.count - 1
        faza = .start
    }

    /// mimo = bez sprawdzania tła („Nagraj mimo to”, „Jeszcze raz”).
    func zacznij(mimo: Bool) {
        porzuc()
        zadanie = Task { [weak self] in
            do { try await self?.przebieg(mimo) } catch is CancellationError {} catch {
                self?.pusc()
                self?.faza = .blad((error as? BladAPI)?.opis ?? "Nie udało się włączyć mikrofonu. Zamknij inne programy, które go używają.")
            }
        }
    }

    private func przebieg(_ mimo: Bool) async throws {
        guard await AVAudioApplication.requestRecordPermission() else {
            throw BladAPI(opis: "Nie ma zgody na mikrofon. Włącz ją w Ustawieniach iPhone'a, w aplikacji Panel TVML.")
        }
        try Task.checkCancellation()
        // .measurement wyłącza podbijanie cichych dźwięków, więc pomiar tła jest prawdziwy, a głos bez „pompowania”.
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothA2DP])
        try s.setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
        if !mimo, cichoOd.map({ Date().timeIntervalSince($0) > Self.ciszaWazna }) ?? true {
            faza = .tlo
            let r = try nowa(nazwa: "tlo")
            r.record()
            nagrywarka = r
            try await Task.sleep(nanoseconds: 350_000_000)
            var w: [Float] = []
            for _ in 0..<40 {
                try await Task.sleep(nanoseconds: 50_000_000)
                r.updateMeters(); poziom = r.averagePower(forChannel: 0); w.append(poziom)
            }
            r.stop(); r.deleteRecording(); nagrywarka = nil
            w.sort()
            if w[Int(Double(w.count) * 0.6)] > Self.tloMax { pusc(); faza = .glosno; return }
            cichoOd = Date()
        }
        for i in stride(from: 3, to: 0, by: -1) {
            faza = .odliczanie(i)
            try await Task.sleep(nanoseconds: 800_000_000)
        }
        let r = try nowa(nazwa: "lektor-" + UUID().uuidString)
        r.delegate = self
        guard r.record() else { throw BladAPI(opis: "Mikrofon jest zajęty przez inny program.") }
        nagrywarka = r; plik = r.url; czas = 0; dlugosc = 0; faza = .nagrywa
        var maks: Float = -90, trzaski = 0
        while faza == .nagrywa, r.isRecording {
            try await Task.sleep(nanoseconds: 50_000_000)
            guard r.isRecording else { break }
            r.updateMeters()
            poziom = r.averagePower(forChannel: 0); maks = max(maks, poziom); czas = r.currentTime; dlugosc = czas
            if r.peakPower(forChannel: 0) > -0.15 { trzaski += 1 }
            uwaga = trzaski > 3 ? "Głos jest za głośny i trzeszczy. Odsuń telefon i nagraj jeszcze raz."
                : maks < -38 ? "Głos jest za cichy. Przysuń telefon i nagraj jeszcze raz." : ""
        }
    }

    private func nowa(nazwa: String) throws -> AVAudioRecorder {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(nazwa + ".m4a")
        try? FileManager.default.removeItem(at: u)
        let r = try AVAudioRecorder(url: u, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 160_000, AVEncoderAudioQualityKey: AVAudioQuality.max.rawValue,
        ])
        r.isMeteringEnabled = true
        guard r.prepareToRecord() else { throw BladAPI(opis: "Mikrofon jest zajęty przez inny program.") }
        return r
    }

    func gotowe() {
        guard faza == .nagrywa, let r = nagrywarka else { return }
        dlugosc = max(dlugosc, r.currentTime)   // po przerwaniu przez telefon currentTime wynosi 0
        r.stop(); nagrywarka = nil
        pusc()
        if dlugosc < 0.8 {
            if let plik { try? FileManager.default.removeItem(at: plik) }
            plik = nil
            faza = .blad("Nagranie jest puste. Spróbuj jeszcze raz.")
        } else { faza = .odsluch }
    }

    /// Telefon zadzwonił albo inny program wziął mikrofon: nagrane zostaje do odsłuchu.
    private func przerwane() {
        if faza == .nagrywa { gotowe(); uwaga = "Nagrywanie przerwał telefon. Posłuchaj, czy fragment jest cały." } else if faza == .tlo || czyOdlicza { porzuc(); faza = .start }
        zatrzymajOdsluch()
    }
    private var czyOdlicza: Bool { if case .odliczanie = faza { return true }; return false }

    func odsluchaj() {
        if gra { return zatrzymajOdsluch() }
        guard let plik else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        guard let o = try? AVAudioPlayer(contentsOf: plik), o.play() else { return }
        odtwarzacz = o; gra = true
        Task { [weak self] in
            while o.isPlaying { try? await Task.sleep(nanoseconds: 100_000_000) }
            if self?.odtwarzacz === o { self?.gra = false; self?.odtwarzacz = nil }
        }
    }
    private func zatrzymajOdsluch() { odtwarzacz?.stop(); odtwarzacz = nil; gra = false }

    var maPlik: Bool { plik != nil }

    func zapisz() {
        guard let plik, let f = fragment, faza != .wysyla else { return }
        zatrzymajOdsluch()
        faza = .wysyla; postep = 0
        wysylka = Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await api.wgraj(id: id, mid: RolkiAPI.nowyMid(), plik: plik, nazwa: f.wolny ? "Lektor własnymi słowami" : "Lektor: " + f.tekst.prefix(60), typ: "audio",
                                        dlugosc: dlugosc, dodatkowe: f.wolny ? ["blok": f.id, "miejsce": String(miejsce ?? 0)] : ["blok": f.id]) { [weak self] p in self?.postep = p }
                try? FileManager.default.removeItem(at: plik)
                self.plik = nil
                if let i = fragmenty.firstIndex(where: { $0.id == f.id }) { fragmenty[i].nagrany = true }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                if let n = fragmenty.indices.first(where: { $0 > nr && !fragmenty[$0].nagrany && !fragmenty[$0].wolny }) ?? fragmenty.firstIndex(where: { !$0.nagrany && !$0.wolny }) {
                    nr = n; faza = .start
                } else { faza = .koniec }
            } catch where BladAPI.przerwane(error) {} catch {
                faza = .blad("Nagranie nie zostało zapisane: " + error.localizedDescription)
            }
        }
    }

    /// Oddaje mikrofon i pozwala ekranowi zgasnąć.
    private func pusc() {
        nagrywarka?.stop(); nagrywarka = nil
        UIApplication.shared.isIdleTimerDisabled = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func porzuc() {
        zadanie?.cancel(); zadanie = nil
        wysylka?.cancel(); wysylka = nil
        zatrzymajOdsluch(); pusc()
        if let plik { try? FileManager.default.removeItem(at: plik) }
        plik = nil; uwaga = ""; poziom = -90
    }
}

// MARK: - Lista materiałów

struct LektorLista: View {
    let token: String
    let zamknij: () -> Void
    @State private var materialy: [MaterialLektora] = []
    @State private var laduje = true
    @State private var blad: String?
    @State private var wybrany: MaterialLektora?

    var body: some View {
        NavigationStack {
            List {
                if let blad { Text(blad).foregroundStyle(Kolory.czerwony) }
                if laduje && materialy.isEmpty {
                    HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
                } else if materialy.isEmpty && blad == nil {
                    Text("Nie ma jeszcze żadnego materiału. Utwórz go w Montażu na komputerze.")
                        .foregroundStyle(Kolory.tekst2)
                }
                ForEach(materialy) { m in
                    Button { wybrany = m } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "mic.fill").font(.title3).foregroundStyle(Kolory.zloty).frame(width: 32)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(m.tytul).font(.headline).foregroundStyle(.white)
                                Text(m.lektor > 0 ? "\(m.lektor) \(odmiana(m.lektor)), \(m.autor)" : "Własnymi słowami, \(m.autor)").font(.subheadline).foregroundStyle(Kolory.tekst2)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
            .navigationTitle("Lektor")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zamknij", action: zamknij) } }
            .refreshable { await Task { await wczytaj() }.value }
        }
        .preferredColorScheme(.dark)
        .task { await wczytaj() }
        .fullScreenCover(item: $wybrany) { m in
            LektorNagrywanie(id: m.id, tytul: m.tytul, token: token, zamknij: { wybrany = nil })
        }
    }

    private func odmiana(_ n: Int) -> String {
        n == 1 ? "fragment" : (2...4).contains(n % 10) && !(12...14).contains(n % 100) ? "fragmenty" : "fragmentów"
    }

    private func wczytaj() async {
        laduje = true; defer { laduje = false }
        do {
            let j = try await RolkiAPI(token: token, akcja: "montaz").wyslij(["op": "lista"])
            let l = try JSONDecoder().decode([MaterialLektora].self, from: JSONSerialization.data(withJSONObject: j["projekty"] ?? []))
            materialy = l.filter { $0.lektor > 0 } + l.filter { $0.lektor == 0 }; blad = nil
        } catch where BladAPI.przerwane(error) {} catch { blad = error.localizedDescription }
    }
}

// MARK: - Nagrywanie

struct LektorNagrywanie: View {
    let tytul: String
    let zamknij: () -> Void
    @StateObject private var m: SilnikLektora
    @State private var pytanie: (() -> Void)?

    init(id: String, tytul: String, token: String, miejsce: Double? = nil, zamknij: @escaping () -> Void) {
        self.tytul = tytul; self.zamknij = zamknij
        _m = StateObject(wrappedValue: SilnikLektora(id: id, token: token, miejsce: miejsce))
    }

    var body: some View {
        NavigationStack {
            GeometryReader { g in
                // Poziomo tekst i przyciski stoją obok siebie, żeby długi fragment był widoczny w całości.
                let uklad = g.size.width > g.size.height ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 14))
                uklad {
                    if m.laduje {
                        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let f = m.fragment {
                        ScrollView {
                            if f.wolny {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("Powiedz to, co ma być w materiale.").font(.system(size: 25, weight: .semibold))
                                    Text("Nie trzeba wpisywać tekstu. Możesz nagrać kilka fragmentów, jeden po drugim.").foregroundStyle(Kolory.tekst2)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).padding(20)
                            } else {
                                Text(f.tekst).font(.system(size: 25, weight: .semibold)).lineSpacing(8)
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(20)
                            }
                        }
                        .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        VStack(spacing: 14) { przejscie; sterowanie }
                            .frame(maxWidth: g.size.width > g.size.height ? g.size.width * 0.38 : .infinity)
                    } else {
                        Text(m.bladWczytania ?? "Nie ma tekstu do nagrania.").foregroundStyle(Kolory.tekst2)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .padding(16)
            }
            .background(Kolory.tlo.ignoresSafeArea())
            .navigationTitle(m.tytul.isEmpty ? tytul : m.tytul).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zamknij") { zPytaniem { m.porzuc(); zamknij() } } } }
        }
        .preferredColorScheme(.dark)
        .task { await m.wczytaj() }
        .confirmationDialog("Nagranie nie jest zapisane.", isPresented: Binding(get: { pytanie != nil }, set: { if !$0 { pytanie = nil } }), titleVisibility: .visible) {
            Button("Wyrzuć nagranie", role: .destructive) { let p = pytanie; pytanie = nil; p?() }
            Button("Zostań", role: .cancel) { pytanie = nil }
        }
    }

    private func zPytaniem(_ a: @escaping () -> Void) { if m.niezapisane { pytanie = a } else { a() } }

    private var przejscie: some View {
        HStack {
            Button { zPytaniem { m.idz(-1) } } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                .disabled(!m.wolne || m.nr == 0).accessibilityLabel("Poprzedni fragment")
            Spacer()
            Text(m.fragment?.wolny == true ? "Własnymi słowami" : "Fragment \(m.nr + 1) z \(m.fragmenty.filter { !$0.wolny }.count)").font(.subheadline).foregroundStyle(Kolory.tekst2)
            Spacer()
            Button { zPytaniem { m.idz(1) } } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                .disabled(!m.wolne || m.nr >= m.fragmenty.count - 1).accessibilityLabel("Następny fragment")
        }
        .font(.headline).tint(.white)
    }

    @ViewBuilder private var sterowanie: some View {
        switch m.faza {
        case .start:
            opis(m.fragment?.nagrany == true ? "Ten fragment jest już nagrany. Nowe nagranie go zastąpi." : "Wyłącz telewizor i radio, zamknij okno. Trzymaj telefon około 20 cm od ust.")
            duzy(m.fragment?.nagrany == true ? "Nagraj jeszcze raz" : "Nagraj", "mic.fill") { m.zacznij(mimo: false) }
        case .tlo:
            opis("Cisza przez 2 sekundy. Sprawdzam otoczenie.")
            miernik
        case .glosno:
            opis("Tu jest za głośno. Zamknij okno, wyłącz urządzenia albo przejdź do cichszego pokoju.", Kolory.czerwony)
            duzy("Sprawdź jeszcze raz", "ear") { m.zacznij(mimo: false) }
            drugi("Nagraj mimo to") { m.zacznij(mimo: true) }
        case .odliczanie(let n):
            Text("\(n)").font(.system(size: 64, weight: .bold)).monospacedDigit()
        case .nagrywa:
            HStack(spacing: 8) {
                Circle().fill(Kolory.czerwony).frame(width: 12, height: 12)
                Text(String(format: "Nagrywam %d:%02d", Int(m.czas) / 60, Int(m.czas) % 60)).monospacedDigit()
            }
            miernik
            duzy("Gotowe", "stop.fill") { m.gotowe() }
        case .odsluch:
            opis(m.uwaga.isEmpty ? "Nagranie brzmi dobrze. Posłuchaj i zapisz." : m.uwaga, m.uwaga.isEmpty ? .white : Kolory.czerwony)
            drugi(m.gra ? "Zatrzymaj" : "Posłuchaj", m.gra ? "stop.fill" : "play.fill") { m.odsluchaj() }
            duzy("Zapisz", "checkmark") { m.zapisz() }
            drugi("Jeszcze raz") { m.zacznij(mimo: true) }
        case .wysyla:
            opis("Zapisuję \(Int(m.postep * 100))%")
            ProgressView(value: m.postep).tint(Kolory.zloty)
        case .koniec:
            opis("Nagranie wysłane do montażu. Serwer oczyści głos i wstawi go na ścieżkę Lektor.", Kolory.zielony)
            drugi("Nagraj kolejny fragment", "mic.fill") { m.jeszcze() }
            duzy("Zamknij", "checkmark") { zamknij() }
        case .blad(let t):
            opis(t, Kolory.czerwony)
            if m.maPlik { duzy("Zapisz ponownie", "arrow.clockwise") { m.zapisz() } } else { duzy("Spróbuj ponownie", "arrow.clockwise") { m.zacznij(mimo: false) } }
        }
    }

    private var miernik: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Kolory.karta2)
                Capsule().fill(m.poziom > -6 ? Kolory.czerwony : Kolory.zielony)
                    .frame(width: g.size.width * CGFloat(max(0, min(1, (m.poziom + 60) / 55))))
            }
        }
        .frame(height: 8).accessibilityHidden(true)
    }

    private func opis(_ t: String, _ k: Color = .white) -> some View {
        Text(t).font(.subheadline).foregroundStyle(k).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
    private func duzy(_ t: String, _ i: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Label(t, systemImage: i).font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                .background(Kolory.zloty, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).foregroundStyle(Kolory.naZlotym)
        }.buttonStyle(.plain)
    }
    private func drugi(_ t: String, _ i: String = "", _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Group { if i.isEmpty { Text(t) } else { Label(t, systemImage: i) } }.font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                .background(Kolory.karta2, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).foregroundStyle(.white)
        }.buttonStyle(.plain)
    }
}

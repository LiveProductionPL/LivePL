// „Na żywo z telefonu” w pełnej wersji (Karol 15.12: „ma wszystko być”): prawdziwa grafika programu na obrazie, plansze
// (także na początek i koniec), muzyka w tle, napisy oraz przycisk „Stream” (dokąd nadaje, ustawia się w panelu na komputerze). Samo „Start” nigdy nic nie wysyła na portale.
import AVFoundation
import SwiftUI
import WebKit

struct LivePortal: Decodable, Identifiable, Equatable {
    let id: String
    let nazwa: String
    let st: String
    let blad: String?
}

struct LiveMuzyka: Decodable, Equatable {
    let id: String
    let tytul: String
    let gra: Bool?
    let petla: Bool?
    /// Plik, początek (ms) i przygotowana pętla: po `pb` wraca do `pa`.
    let src: String?
    let od: Double?
    let ps: String?
    let pa: Double?
    let pb: Double?
}

struct LivePlanszaWlasna: Identifiable, Equatable {
    let id: String
    let nazwa: String
    let obraz: URL?
    let pelna: Bool
}

extension Transmisja {
    var leci: Bool { fb_stan == "nadaje" || (portale ?? []).contains { $0.st == "nadaje" } }
    var laczy: Bool { fb_stan == "laczy" || (portale ?? []).contains { $0.st == "laczy" } }
    /// Pierwszy kłopot z nadawaniem, z nazwą portalu.
    var bladNadawania: String? {
        if let b = fb_blad, !b.isEmpty { return "Facebook: " + b }
        return (portale ?? []).first { $0.st != "nadaje" && !($0.blad ?? "").isEmpty }.map { $0.nazwa + ": " + ($0.blad ?? "") }
    }
    /// Plansza na cały ekran: widzowie nie widzą kamery.
    var pelnaPlansza: Bool { ["przerwa", "zachwile", "koniec"].contains(plansza ?? "") || (plansza ?? "").hasPrefix("w:") }
    var jestPlansza: Bool { pelnaPlansza || (plansza ?? "").hasPrefix("k:") }
}

extension LiveModel {
    static let koniecSekund = 8
    static let stalePlansze = [("zachwile", "Za chwilę"), ("przerwa", "Zaraz wracamy"), ("koniec", "Do zobaczenia")]

    /// „Stream”: jedno wciśnięcie i nadaje tam, gdzie wybrano w ustawieniach. Przed startem rusza też program.
    func stream(_ wlacz: Bool) async {
        guard let id = t?.id, !pracuje else { return }
        pracuje = true; defer { pracuje = false }
        do { t = try api.transmisja(try await api.wyslij(["op": "stream", "id": id, "wlacz": wlacz])) } catch { blad = error.localizedDescription }
    }

    func zakonczZ(_ plansza: String) async {
        if !plansza.isEmpty, t?.stan == "nadaje" {
            konczePlansza = true; defer { konczePlansza = false }
            await steruj(["plansza": plansza, "belka_na": NSNull()])
            try? await Task.sleep(for: .seconds(Self.koniecSekund))
        }
        await zakoncz()
    }

    func wczytajPlansze() async {
        guard plansze == nil else { return }
        guard let j = try? await api.wyslij(["op": "plansze_lista"]), let l = j["plansze"] as? [[String: Any]] else { return }
        let u = t?.format == "pionowy" ? "v" : "h"
        plansze = l.compactMap { p in
            guard let id = p["id"] as? String else { return nil }
            let zKamera = p["tlo"] as? String == "kamera"
            let plik = (p["img"] as? [String: Any])?[u] as? String
            return LivePlanszaWlasna(id: (zKamera ? "k:" : "w:") + id, nazwa: p["nazwa"] as? String ?? "Plansza",
                                     obraz: plik.flatMap { URL(string: "https://tvml.pl/assets/uploads/live-plansze/" + $0) }, pelna: !zKamera)
        }
    }

    func wczytajUtwory() async {
        guard utwory == nil else { return }
        if let l = try? await RolkiAPI(token: api.token).muzykaLista() { utwory = l.filter { !$0.src.isEmpty } }
    }
}

// MARK: - Odsłuch muzyki w telefonie

/// Poziom z wątku dźwięku dla wskaźnika na ekranie.
final class PoziomMuzyki: @unchecked Sendable {
    private let zamek = NSLock()
    private var v = -90.0
    var db: Double { zamek.lock(); defer { zamek.unlock() }; return v }
    func nowy(_ d: Double) { zamek.lock(); v = max(d, v - 2.5); zamek.unlock() }
    func zero() { zamek.lock(); v = -90; zamek.unlock() }

    /// Poza głównym wątkiem, bo system woła to z wątku dźwięku.
    func podepnij(_ g: AVAudioPlayerNode) {
        g.installTap(onBus: 0, bufferSize: 2048, format: nil) { [self] b, _ in
            guard let k = b.floatChannelData, b.frameLength > 0 else { return }
            var m: Float = 0
            for c in 0..<Int(b.format.channelCount) { for i in stride(from: 0, to: Int(b.frameLength), by: 2) { m = max(m, abs(k[c][i * b.stride])) } }
            nowy(20 * log10(Double(m) + 1e-5))
        }
    }
}

/// Gra operatorowi to samo, co słyszą widzowie, z tą samą pętlą bez słyszalnego przejścia. Do programu nic stąd nie idzie.
@MainActor
final class OdsluchMuzyki {
    private let silnik = AVAudioEngine()
    private var gracz: AVAudioPlayerNode?
    private var zadanie: Task<Void, Never>?
    private var klucz = ""
    private var glosnosc = 0.0
    private var slychac = false
    private let miernik = PoziomMuzyki()
    /// Poziom, z jakim muzyka idzie do widzów.
    var poziom: Double { gracz == nil || glosnosc <= 0 ? -90 : miernik.db + 20 * log10(glosnosc) }
    private var teraz: LiveMuzyka?
    private var pliki: [String: URL] = [:]
    private var nasluch: NSObjectProtocol?

    static var sluchawki: Bool {
        let s: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .usbAudio]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { s.contains($0.portType) }
    }

    /// nil = cisza.
    func ustaw(_ m: LiveMuzyka?, glosnosc g: Double, slychac s: Bool) {
        glosnosc = g; slychac = s; teraz = m
        gracz?.volume = s ? Float(g) : 0
        guard let m, let src = m.src, !src.isEmpty else { stop(); return }
        let petla = m.petla != false
        var plik = src, a = 0.0, b = 0.0
        if petla, let ps = m.ps, !ps.isEmpty, let pa = m.pa, let pb = m.pb, pb > pa + 1 { plik = ps; a = pa; b = pb }
        let k = "\(plik)|\(m.od ?? 0)|\(petla)"
        guard k != klucz else { return }
        stop(); klucz = k
        zadanie = Task { [weak self] in
            let u = await self?.pobierz(plik)
            guard let self, !Task.isCancelled, self.klucz == k else { return }
            guard let u else { self.klucz = ""; return }
            do { try self.zagraj(u, od: m.od ?? 0, petla: petla, a: a, b: b) } catch { self.stop() }
        }
    }

    private func stop() {
        zadanie?.cancel(); zadanie = nil; klucz = ""
        if let g = gracz { g.removeTap(onBus: 0); g.stop(); miernik.zero(); silnik.stop(); silnik.detach(g); gracz = nil }
    }

    private func pobierz(_ sciezka: String) async -> URL? {
        if let u = pliki[sciezka] { return u }
        guard sciezka.hasPrefix("/assets/uploads/rolki/muzyka/"), let adres = URL(string: "https://tvml.pl" + sciezka),
              let (tmp, odp) = try? await URLSession.shared.download(from: adres), (odp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let cel = FileManager.default.temporaryDirectory.appendingPathComponent("odsluch-" + adres.lastPathComponent)
        try? FileManager.default.removeItem(at: cel)
        guard (try? FileManager.default.moveItem(at: tmp, to: cel)) != nil else { return nil }
        pliki[sciezka] = cel
        return cel
    }

    private func zagraj(_ u: URL, od: Double, petla: Bool, a: Double, b: Double) throws {
        let f = try AVAudioFile(forReading: u), fs = f.processingFormat.sampleRate, dl = Double(f.length) / fs
        guard dl > 1 else { return }
        let kon = b > 0 ? min(b, dl) : dl, pocz = b > 0 ? a : 0
        var poz = od > 0 ? max(0, Date().timeIntervalSince1970 - od / 1000) : 0
        if poz >= kon {
            guard petla, kon > pocz else { return }
            poz = pocz + (poz - pocz).truncatingRemainder(dividingBy: kon - pocz)
        }
        let g = AVAudioPlayerNode()
        silnik.attach(g); gracz = g
        silnik.connect(g, to: silnik.mainMixerNode, format: f.processingFormat)
        let s = AVAudioFramePosition(poz * fs), k = AVAudioFramePosition(kon * fs), p = AVAudioFramePosition(pocz * fs)
        // Pętla siedzi w pamięci i wchodzi co do próbki zaraz za pierwszym przebiegiem.
        if petla, k > p, let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(k - p)) {
            f.framePosition = p
            try f.read(into: buf, frameCount: AVAudioFrameCount(k - p))
            if k > s { g.scheduleSegment(f, startingFrame: s, frameCount: AVAudioFrameCount(k - s), at: nil, completionHandler: nil) }
            g.scheduleBuffer(buf, at: nil, options: .loops, completionHandler: nil)
        } else if k > s {
            g.scheduleSegment(f, startingFrame: s, frameCount: AVAudioFrameCount(k - s), at: nil, completionHandler: nil)
        }
        if nasluch == nil {
            // Podłączenie słuchawek zatrzymuje silnik, więc ruszamy jeszcze raz w dobrym miejscu.
            nasluch = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: silnik, queue: .main) { [weak self] _ in
                Task { @MainActor in guard let self, let m = self.teraz else { return }; self.stop(); self.ustaw(m, glosnosc: self.glosnosc, slychac: self.slychac) }
            }
        }
        g.volume = slychac ? Float(glosnosc) : 0
        miernik.podepnij(g)
        silnik.prepare()
        try silnik.start()
        g.play()
    }

    deinit { if let n = nasluch { NotificationCenter.default.removeObserver(n) } }
}

// MARK: - Grafika programu na obrazie z kamery

/// Ta sama strona, z której serwer składa program dla widzów, tylko bez obrazu i dźwięku: belka z animacją, plansze, pasek, logo.
struct GrafikaProgramu: UIViewRepresentable {
    /// Metadane pokoju (JSON) prosto z serwera.
    let meta: String

    final class Nadzor: NSObject, WKNavigationDelegate {
        var meta = ""
        var wyslana = ""
        var gotowa = false
        static let adres = URL(string: "https://tvml.pl/public/live-program.html?podglad=1")!

        func laduj(_ w: WKWebView) { gotowa = false; wyslana = ""; w.load(URLRequest(url: Self.adres)) }
        func wyslij(_ w: WKWebView) {
            guard gotowa, !meta.isEmpty, meta != wyslana else { return }
            wyslana = meta
            w.evaluateJavaScript("window.postMessage({ tvmlProgram: \(meta) }, location.origin); 1")
        }
        func webView(_ w: WKWebView, didFinish navigation: WKNavigation!) { gotowa = true; wyslij(w) }
        func webView(_ w: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { ponow(w) }
        func webView(_ w: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { ponow(w) }
        func webViewWebContentProcessDidTerminate(_ w: WKWebView) { laduj(w) }
        private func ponow(_ w: WKWebView) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self, weak w] in if let self, let w { self.laduj(w) } }
        }
    }

    func makeCoordinator() -> Nadzor { Nadzor() }

    func makeUIView(context: Context) -> WKWebView {
        let k = WKWebViewConfiguration()
        k.websiteDataStore = .nonPersistent()
        k.userContentController.addUserScript(WKUserScript(source: "var m=document.createElement('meta');m.name='viewport';m.content='width=device-width,initial-scale=1';document.head.appendChild(m);", injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let w = WKWebView(frame: .zero, configuration: k)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.scrollView.backgroundColor = .clear
        w.scrollView.isScrollEnabled = false
        w.scrollView.contentInsetAdjustmentBehavior = .never
        w.isUserInteractionEnabled = false
        w.accessibilityElementsHidden = true
        w.navigationDelegate = context.coordinator
        context.coordinator.meta = meta
        context.coordinator.laduj(w)
        return w
    }

    func updateUIView(_ w: WKWebView, context: Context) {
        context.coordinator.meta = meta
        context.coordinator.wyslij(w)
    }
}

// MARK: - Panel „Na żywo z telefonu”

struct PanelLive: View {
    @ObservedObject var m: LiveModel
    let t: Transmisja
    let lacze: String
    @Binding var zakladka: String
    @Binding var nowaBelka: Bool
    @Binding var pytajKoniec: Bool
    @AppStorage("tvml_muz_odsluch") private var odsluchMuzyki = true
    @AppStorage("tvml_nd_koniec") private var naKoniec = ""
    @Environment(\.verticalSizeClass) private var wysokosc
    @State private var dzial = ""
    @State private var pasek = ""
    @State private var glMuz: Double?
    @State private var glMik: Double?

    private let zakladki = [("kamera", "Kamera", "camera.aperture"), ("belki", "Belki", "person.text.rectangle"), ("plansze", "Plansze", "rectangle.inset.filled"),
                            ("muzyka", "Muzyka", "music.note"), ("napisy", "Napisy", "textformat"), ("notatki", "Notatki", "note.text")]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Telefon poziomo ma mało miejsca w pionie, więc od razu widać zakładki i pokrętła.
            if wysokosc != .compact {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.tytul).font(.title3.weight(.bold))
                    Text(lacze).font(.footnote).foregroundStyle(.white.opacity(0.7))
                }
            }
            ScrollViewReader { p in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(zakladki, id: \.0) { z in
                            Button { zakladka = z.0 } label: { Label(z.1, systemImage: z.2).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 44) }
                                .buttonStyle(.plain).foregroundStyle(zakladka == z.0 ? .black : .white)
                                .background(zakladka == z.0 ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.14)), in: RoundedRectangle(cornerRadius: 13))
                                .accessibilityAddTraits(zakladka == z.0 ? .isSelected : []).id(z.0)
                        }
                    }
                }
                .onAppear { p.scrollTo(zakladka, anchor: .center) }
                .onChange(of: zakladka) { withAnimation { p.scrollTo(zakladka, anchor: .center) } }
            }
            switch zakladka {
            case "kamera": PanelAparatu(m: m, live: true)
            case "plansze": plansze
            case "muzyka": muzyka
            case "napisy": napisy
            case "notatki": PanelNotatek(m: m)
            default: belki
            }
            if t.stan == "gotowa" {
                Button("Anuluj transmisję") { pytajKoniec = true }.buttonStyle(PrzyciskDuzy(tlo: Kolory.czerwony.opacity(0.75), kolor: .white))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(.white)
    }

    private func podpis(_ s: String) -> some View { Text(s).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.75)) }
    private func opis(_ s: String) -> some View { Text(s).font(.footnote).foregroundStyle(.white.opacity(0.75)) }
    private func zmien(_ z: [String: Any]) { Task { await m.steruj(z) } }

    /// Wiersz z przyciskiem: belka, utwór, portal.
    private func wiersz(_ nazwa: String, _ pod: String, _ napis: String, na: Bool, wylaczony: Bool = false, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(nazwa).font(.headline).multilineTextAlignment(.leading)
                    if !pod.isEmpty { Text(pod).font(.footnote).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 8)
                Text(napis).font(.subheadline.weight(.bold)).padding(.horizontal, 14).padding(.vertical, 10)
                    .background(na ? Kolory.czerwony : Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
            }
            .padding(12).foregroundStyle(.white).szklo(16, na ? Kolory.czerwony.opacity(0.5) : nil)
            .overlay { if na { RoundedRectangle(cornerRadius: 16).strokeBorder(Kolory.czerwony, lineWidth: 2) } }
        }
        .buttonStyle(.plain).disabled(wylaczony).opacity(wylaczony ? 0.55 : 1)
    }

    // MARK: belki

    @ViewBuilder private var belki: some View {
        ForEach(t.belki ?? []) { x in
            let na = t.belka_na == x.id
            wiersz(x.kto, x.funkcja, na ? "Zdejmij" : "Pokaż", na: na) { zmien(["belka_na": na ? NSNull() as Any : x.id as Any]) }
        }
        Button { nowaBelka = true } label: { Label("Dodaj osobę", systemImage: "plus") }.buttonStyle(PrzyciskDuzy(tlo: nil, kolor: .white))
        if let k = t.komentarze?.suffix(5), !k.isEmpty, t.fb_stan == "nadaje" {
            podpis("Komentarze")
            ForEach(Array(k), id: \.self) { c in (Text(c.kto + " ").bold() + Text(c.t)).font(.subheadline) }
        }
    }

    // MARK: plansze

    private var pelneOpcje: [(String, String)] { LiveModel.stalePlansze + (m.plansze ?? []).filter(\.pelna).map { ($0.id, $0.nazwa) } }

    @ViewBuilder private var plansze: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
            ForEach(LiveModel.stalePlansze, id: \.0) { p in kafel(p.0, p.1, nil) }
            ForEach(m.plansze ?? []) { p in kafel(p.id, p.nazwa, p.obraz) }
        }
        .task { await m.wczytajPlansze() }
        podpis("Odliczanie na planszy")
        HStack(spacing: 8) {
            ForEach([0, 1, 3, 5, 10], id: \.self) { n in
                Button(n == 0 ? "Bez" : "\(n) min") { zmien(["odliczanie": n]) }
                    .buttonStyle(.plain).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44).szklo(12, dotyk: true)
            }
        }
        podpis("Początek i koniec")
        opis("Program rusza z tym, co widać na ekranie. Chcesz zacząć od planszy? Pokaż ją przed startem.")
        Toggle("Zakończ planszą", isOn: Binding(get: { !naKoniec.isEmpty }, set: { naKoniec = $0 ? "koniec" : "" })).tint(.green)
        if !naKoniec.isEmpty {
            wybor("Plansza na koniec", $naKoniec)
            opis("Pokazuje się \(LiveModel.koniecSekund) sekund, potem transmisja się kończy.")
        }
        opis("Nowe plansze robi się na komputerze, w reżyserce.")
    }

    private func wybor(_ nazwa: String, _ w: Binding<String>) -> some View {
        HStack {
            Text(nazwa).font(.subheadline)
            Spacer()
            Picker(nazwa, selection: w) {
                ForEach(pelneOpcje, id: \.0) { Text($0.1).tag($0.0) }
                // Wybrana wcześniej plansza zostaje na liście, zanim wczytają się własne plansze.
                if !pelneOpcje.contains(where: { $0.0 == w.wrappedValue }) { Text("Własna plansza").tag(w.wrappedValue) }
            }
            .pickerStyle(.menu).tint(.white)
        }
    }

    private func kafel(_ id: String, _ nazwa: String, _ obraz: URL?) -> some View {
        let na = t.plansza == id
        return Button { zmien(["plansza": na ? NSNull() as Any : id as Any]) } label: {
            VStack(alignment: .leading, spacing: 5) {
                Color.black.aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay {
                        if let obraz { AsyncImage(url: obraz) { $0.resizable().scaledToFill() } placeholder: { ProgressView() } }
                        else {
                            Image("LivePlansza").resizable().scaledToFill()
                            Text(nazwa.uppercased()).font(.caption.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 8).padding(.vertical, 4).background(Kolory.hex(0xC22021))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                Text(nazwa).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(na ? "Na ekranie. Zdejmij" : "Pokaż").font(.footnote).foregroundStyle(.white.opacity(0.8))
            }
            .padding(7).foregroundStyle(.white).szklo(16, na ? Kolory.czerwony.opacity(0.6) : nil)
            .overlay { if na { RoundedRectangle(cornerRadius: 16).strokeBorder(Kolory.czerwony, lineWidth: 2) } }
        }
        .buttonStyle(.plain).accessibilityAddTraits(na ? .isSelected : [])
    }

    // MARK: muzyka

    @ViewBuilder private var muzyka: some View {
        let mu = t.muzyka
        let gra = mu?.gra == true
        wiersz(mu?.tytul ?? "Wybierz utwór", mu == nil ? "Usłyszą go widzowie" : gra ? "Gra w programie" : "Zatrzymana", gra ? "Zatrzymaj" : "Graj", na: gra, wylaczony: mu == nil) { zmien(["muzyka": ["gra": !gra]]) }
        Toggle("Odsłuch w telefonie", isOn: $odsluchMuzyki).tint(.green)
        if odsluchMuzyki, gra, t.wycisz == true { opis("Dźwięk jest wyłączony, więc widzowie też nie słyszą muzyki.") }
        else if odsluchMuzyki, gra, t.stan != "gotowa", !t.pelnaPlansza, !OdsluchMuzyki.sluchawki { opis("Widzowie słyszą muzykę. Ty usłyszysz ją w słuchawkach, bo z głośnika trafiłaby do mikrofonu drugi raz.") }
        suwak("Głośność muzyki", "muzyka", 50, $glMuz)
        suwak("Głośność mikrofonu", m.kam, 100, $glMik)
        Toggle("Ciszej, gdy ktoś mówi", isOn: Binding(get: { t.muz_scisz ?? true }, set: { zmien(["muz_scisz": $0]) })).tint(.green)
        Toggle("W pętli", isOn: Binding(get: { mu?.petla ?? true }, set: { zmien(["muzyka": ["petla": $0]]) })).tint(.green).disabled(mu == nil)
        if let u = m.utwory {
            let dzialy = dzialyMuzyki.filter { d in u.contains { $0.kategoria == d.id } }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach([DzialMuzyki(id: "", nazwa: "Wszystkie")] + dzialy) { d in
                        Button(d.nazwa) { dzial = d.id }
                            .buttonStyle(.plain).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 44)
                            .foregroundStyle(dzial == d.id ? Kolory.naZlotym : .white).szklo(12, dzial == d.id ? Kolory.zloty : nil, dotyk: true)
                    }
                }
            }
            LazyVStack(spacing: 8) {
                ForEach(u.filter { dzial.isEmpty || $0.kategoria == dzial }) { x in
                    let on = gra && mu?.id == x.id
                    wiersz(x.tytul, dzialyMuzyki.first { $0.id == x.kategoria }?.nazwa ?? "", on ? "Stop" : "Graj", na: on) {
                        zmien(["muzyka": mu?.id == x.id ? ["gra": !gra] as [String: Any] : ["id": x.id] as [String: Any]])
                    }
                }
            }
            if u.isEmpty { opis("Galeria jest pusta. Utwory dodasz w Studiu, w zakładce Rolki.") }
        } else {
            ProgressView().frame(maxWidth: .infinity).task { await m.wczytajUtwory() }
        }
    }

    private func suwak(_ nazwa: String, _ klucz: String, _ dom: Double, _ ruch: Binding<Double?>) -> some View {
        let v = ruch.wrappedValue ?? t.glosnosc?[klucz] ?? dom
        return VStack(spacing: 2) {
            HStack { Text(nazwa); Spacer(); Text("\(Int(v))%").monospacedDigit().fontWeight(.semibold) }.font(.subheadline).accessibilityHidden(true)
            Slider(value: Binding(get: { v }, set: { ruch.wrappedValue = $0 }), in: 0...100, step: 1) { Text(nazwa) } onEditingChanged: { trzyma in
                guard !trzyma, let n = ruch.wrappedValue else { return }
                Task { await m.steruj(["glosnosc": [klucz: Int(n)]]); ruch.wrappedValue = nil }
            }
            .tint(Kolory.zloty)
        }
    }

    // MARK: napisy

    @ViewBuilder private var napisy: some View {
        let zeStrony = t.pasek_on == true && t.pasek_zrodlo == "strona"
        let wlasny = t.pasek_on == true && !zeStrony
        Toggle("Znacznik „Na żywo”", isOn: Binding(get: { t.na_zywo ?? false }, set: { zmien(["na_zywo": $0]) })).tint(.green)
        Toggle("Godzina", isOn: Binding(get: { t.zegar ?? false }, set: { zmien(["zegar": $0]) })).tint(.green)
        Toggle("Logo TVML w rogu", isOn: Binding(get: { t.logo ?? true }, set: { zmien(["logo": $0]) })).tint(.green)
        Toggle("Pasek z najnowszymi z tvml.pl", isOn: Binding(get: { zeStrony }, set: { zmien($0 ? ["pasek_zrodlo": "strona", "pasek_on": true] : ["pasek_on": false]) })).tint(.green)
        podpis("Własny tekst na pasku")
        TextField("Na przykład: Jarmark potrwa do 20:00", text: $pasek)
            .padding(.horizontal, 14).frame(minHeight: 50).szklo(14)
            .onAppear { if pasek.isEmpty { pasek = t.pasek ?? "" } }
        Button(wlasny ? "Zdejmij pasek" : "Pokaż na pasku") {
            zmien(wlasny ? ["pasek_on": false] : ["pasek": pasek, "pasek_on": true])
        }
        .buttonStyle(PrzyciskDuzy(tlo: wlasny ? Kolory.czerwony.opacity(0.75) : nil, kolor: .white))
        .disabled(!wlasny && pasek.trimmingCharacters(in: .whitespaces).isEmpty)
    }
}

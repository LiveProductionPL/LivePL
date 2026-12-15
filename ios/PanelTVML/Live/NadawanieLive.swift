// „Na żywo z telefonu” w pełnej wersji (Karol 15.12: „ma wszystko być”): prawdziwa grafika programu na obrazie, plansze
// (także na początek i koniec), muzyka w tle, napisy oraz wybór portali. Samo „Nadawaj” nigdy nic nie wysyła na portale.
import SwiftUI
import WebKit

struct LivePortal: Decodable, Identifiable, Equatable {
    let id: String
    let nazwa: String
    let st: String
    let blad: String?
    var wlaczony: Bool { st == "nadaje" || st == "laczy" }
}

struct LiveMuzyka: Decodable, Equatable {
    let id: String
    let tytul: String
    let gra: Bool?
    let petla: Bool?
}

struct LivePlanszaWlasna: Identifiable, Equatable {
    let id: String
    let nazwa: String
    let obraz: URL?
    let pelna: Bool
}

extension Transmisja {
    /// Facebook i portale z ustawień panelu jedną listą.
    func cele(fb polaczony: Bool) -> [LivePortal] {
        (fb_stan == nil ? [] : [LivePortal(id: "fb", nazwa: "Facebook", st: fb_stan ?? "", blad: (fb_blad ?? "").isEmpty ? (polaczony ? nil : "Strona nie jest połączona z panelem") : fb_blad)]) + (portale ?? [])
    }
    var leci: Bool { fb_stan == "nadaje" || (portale ?? []).contains { $0.st == "nadaje" } }
    /// Plansza na cały ekran: widzowie nie widzą kamery.
    var pelnaPlansza: Bool { ["przerwa", "zachwile", "koniec"].contains(plansza ?? "") || (plansza ?? "").hasPrefix("w:") }
    var jestPlansza: Bool { pelnaPlansza || (plansza ?? "").hasPrefix("k:") }
}

extension LiveModel {
    static let koniecSekund = 8
    static let stalePlansze = [("zachwile", "Za chwilę"), ("przerwa", "Zaraz wracamy"), ("koniec", "Do zobaczenia")]

    func portal(_ id: String, _ wlacz: Bool) async {
        if id == "fb" { await streamFB(wlacz); return }
        guard let tid = t?.id else { return }
        do { t = try api.transmisja(try await api.wyslij(["op": "stream_portal", "id": tid, "portal": id, "wlacz": wlacz])) } catch { blad = error.localizedDescription }
    }

    /// Plansza na początek wchodzi przed startem, więc widz nie zobaczy przygotowań.
    func rozpocznijZ(_ plansza: String) async {
        if !plansza.isEmpty { await steruj(["plansza": plansza]) }
        await rozpocznij()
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
    @AppStorage("tvml_nd_start") private var naStart = ""
    @AppStorage("tvml_nd_koniec") private var naKoniec = ""
    @Environment(\.verticalSizeClass) private var wysokosc
    @State private var dzial = ""
    @State private var pasek = ""
    @State private var pytaj: LivePortal?
    @State private var glMuz: Double?
    @State private var glMik: Double?

    private let zakladki = [("kamera", "Kamera", "camera.aperture"), ("belki", "Belki", "person.text.rectangle"), ("plansze", "Plansze", "rectangle.inset.filled"),
                            ("muzyka", "Muzyka", "music.note"), ("napisy", "Napisy", "textformat"), ("nadaj", "Portale", "dot.radiowaves.left.and.right")]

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
            case "nadaj": portale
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
        Toggle("Zacznij od planszy", isOn: Binding(get: { !naStart.isEmpty }, set: { naStart = $0 ? "zachwile" : "" })).tint(.green)
        if !naStart.isEmpty { wybor("Plansza na początek", $naStart) }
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
        wiersz(mu?.tytul ?? "Wybierz utwór", mu == nil ? "Usłyszą go widzowie, nie Ty" : gra ? "Gra w programie" : "Zatrzymana", gra ? "Zatrzymaj" : "Graj", na: gra, wylaczony: mu == nil) { zmien(["muzyka": ["gra": !gra]]) }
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

    // MARK: portale

    @ViewBuilder private var portale: some View {
        ForEach(t.cele(fb: m.fb)) { p in
            let stan = p.st == "nadaje" ? "Nadaje" : p.st == "laczy" ? "Łączę…" : p.st == "konczy" ? "Kończę…" : (p.blad ?? "").isEmpty ? "Wyłączony" : p.blad ?? ""
            let nieMoze = !p.wlaczony && (t.stan != "nadaje" || p.st == "konczy" || (p.id == "fb" && !m.fb))
            wiersz(p.nazwa, stan, p.wlaczony ? "Zatrzymaj" : "Nadawaj tutaj", na: p.wlaczony, wylaczony: nieMoze) { pytaj = p }
        }
        opis(t.stan == "nadaje" ? "Zatrzymanie portalu nie przerywa programu ani nagrania." : "Przyciski włączą się po rozpoczęciu. Bez nich program tylko się nagrywa.")
        opis("Portale dodaje administrator w panelu na komputerze.")
            .confirmationDialog(pytaj.map { ($0.wlaczony ? "Zatrzymać: " : "Nadawać na: ") + $0.nazwa + "?" } ?? "", isPresented: Binding(get: { pytaj != nil }, set: { if !$0 { pytaj = nil } }), titleVisibility: .visible, presenting: pytaj) { p in
                Button(p.wlaczony ? "Zatrzymaj" : "Nadawaj", role: p.wlaczony ? .destructive : nil) { Task { await m.portal(p.id, !p.wlaczony) } }
                Button("Anuluj", role: .cancel) {}
            } message: { p in
                Text(p.wlaczony ? "Program u nas trwa dalej." : "Program „\(t.tytul)” od razu zobaczą widzowie.")
            }
    }
}

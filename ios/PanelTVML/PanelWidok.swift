// Panel tvml.pl w WKWebView na cały ekran. Sesja logowania zostaje w pamięci WebKit (jak w Safari), więc po
// zalogowaniu panel pamięta redaktora. Linki do innych stron otwiera Safari, okienka panelu są systemowe (Okna.swift),
// pobrane pliki (np. film ze Studia Rolek) trafiają do arkusza „Udostępnij”: Zapisz wideo, Zachowaj w Plikach, AirDrop.
import SwiftUI
import WebKit

enum Panel {
    static let start = URL(string: "https://tvml.pl/app/panel/")!

    /// tvml.pl i jego subdomeny (pogoda.tvml.pl itd.) zostają w aplikacji, reszta idzie do Safari.
    static func nasz(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "tvml.pl" || host.hasSuffix(".tvml.pl")
    }

    /// mailto:, tel:, sms:, mapy, App Store… otwiera iOS.
    static func systemowy(_ url: URL) -> Bool {
        guard let s = url.scheme?.lowercased() else { return false }
        return !["http", "https", "about", "blob", "data", "file"].contains(s)
    }
}

struct BladPolaczenia: Equatable {
    let opis: String
}

/// Rolka do otwarcia w natywnym Studiu Rolek (panel podaje id i token sesji).
struct OtwartaRolka: Identifiable {
    let id: String
    let token: String
    var ai = false
}

/// Kod QR z Montażu: materiał i miejsce na osi, od którego ma wejść nagranie bez tekstu.
struct LektorZLinku: Identifiable, Equatable {
    let id: String
    let miejsce: Double
}

@MainActor
final class PanelModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler {
    let webView: WKWebView
    @Published var blad: BladPolaczenia?
    @Published var laduje = true
    @Published var pobieranie = false
    @Published var rolka: OtwartaRolka?
    /// Natywny ekran „Na żywo” (Live/NaZywo.swift).
    @Published var naZywo = false
    /// Transmisja z kodu QR / linku („tvmlpanel://live?id=…” albo https://tvml.pl/app/panel/?…&live=…): dołącz kamerą od razu.
    @Published var liveDolacz: String?
    /// Link przyszedł przed zalogowaniem — otworzy się po zalogowaniu.
    private var czekajacyLive: String?
    /// Kod QR z Montażu (tvmlpanel://lektor?mat=…&t=…): nagranie lektora do tego materiału.
    @Published var lektor: LektorZLinku?
    private var czekajacyLektor: LektorZLinku?
    /// Natywne Studio (Rolki/StudioStart.swift) — w aplikacji Studio nie otwiera się w panelu www.
    @Published var studio = false
    /// Natywna lista artykułów; po powrocie z edytora panelu otwiera się z powrotem w tym samym miejscu.
    @Published var artykuly = false
    /// Natywne Komentarze, Kontakt, Wydarzenia, Ogłoszenia (Sprawy/EkranSpraw.swift).
    @Published var sprawy: DzialSpraw?
    var sprawaNaPoczatek: String?
    let artykulyModel = ArtykulyModel()
    /// Natywny edytor otwarty spoza listy artykułów (skrót, „Do zrobienia”).
    @Published var edytor: EdytorArtykuluModel?
    private var wrocDoArtykulow = false

    func zArtykulow(_ co: () -> Void) {
        artykuly = false
        wrocDoArtykulow = true
        co()
    }
    /// Zalogowana osoba i jej narzędzia (z panelu, most „panelSesja”); nil = ekran logowania panelu.
    @Published var sesja: Sesja?
    /// Tytuł narzędzia otwartego z natywnego startu (panel na wierzchu z paskiem „‹ Panel”); nil = natywny start.
    @Published var otwarty: String?
    private var ostatniaSesja = ""
    private var pobierane: [WKDownload: URL] = [:]

    override init() {
        let k = WKWebViewConfiguration()
        k.websiteDataStore = .default()
        k.allowsInlineMediaPlayback = true
        k.allowsAirPlayForMediaPlayback = true
        k.allowsPictureInPictureMediaPlayback = true
        k.mediaTypesRequiringUserActionForPlayback = []
        // jak Safari na tym iPhonie, a na końcu „PanelTVML/…”, żeby panel wiedział, że jest w aplikacji
        let ios = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        let wersja = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        let budowa = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        // „PanelTVML/1.0 (166)” — panel pokazuje numer budowy przy logo
        k.applicationNameForUserAgent = "Version/\(ios).0 Mobile/15E148 Safari/604.1 PanelTVML/\(wersja) (\(budowa))"
        // Most do natywnych modułów: panel w aplikacji woła window.webkit.messageHandlers.studioRolek.postMessage({id, token})
        let most = WKUserContentController()
        k.userContentController = most
        webView = WKWebView(frame: .zero, configuration: k)
        super.init()
        most.add(self, name: "studioRolek")
        most.add(self, name: "panelSesja")
        most.addUserScript(WKUserScript(source: Self.mostSesji, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        // Ta wersja aplikacji ma natywne Studio — panel www oddaje mu zakładkę Studio (panel-studio-rolek.js, doAplikacji).
        most.addUserScript(WKUserScript(source: "window.TVML_NATYWNE_STUDIO = true;", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        webView.navigationDelegate = self
        webView.uiDelegate = self
        // Bez systemowych gestów wstecz/dalej i bez „pociągnij, aby odświeżyć”:
        // przejmowały przesuwanie palcem w panelu (oś czasu i pasek narzędzi Studia Rolek).
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsLinkPreview = false
        webView.isOpaque = false
        webView.backgroundColor = .clear
        #if DEBUG
        webView.isInspectable = true
        #endif
        #if DEBUG
        if PrzykladDoZrzutow.wlaczony { sesja = PrzykladDoZrzutow.sesja; artykuly = PrzykladDoZrzutow.artykuly
            if PrzykladDoZrzutow.ekran == "wersja" { StanAplikacji.wspolny.nowa = WersjaAplikacji(["build": 999, "wersja": "1.3", "opis": "Szybszy edytor.\nKomentarze akceptujesz jednym dotknięciem.\nPoprawiona ostrość kamery."]) }
            if ["wiadomosci", "rozmowa"].contains(PrzykladDoZrzutow.ekran) { Task { try? await Task.sleep(for: .seconds(4)); await WiadomosciModel.wspolny.odswiez(); WiadomosciModel.wspolny.pokaz(PrzykladDoZrzutow.ekran == "rozmowa" ? 4 : nil) } }
            if PrzykladDoZrzutow.ekran == "zglos" { Task { try? await Task.sleep(for: .seconds(4)); ZglosProblem.sesja = sesja; ZglosProblem.otworz() } }
            if PrzykladDoZrzutow.edytor, let s = sesja { edytor = EdytorArtykuluModel(id: 1, sesja: s) }
            return
        }
        #endif
        webView.load(URLRequest(url: Panel.start))
    }

    func sprobujPonownie() {
        blad = nil
        laduje = true
        if webView.url == nil {
            webView.load(URLRequest(url: Panel.start))
        } else {
            webView.reload()
        }
    }

    private func koniecOdswiezania() {}

    // MARK: - natywne Studio Rolek

    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "panelSesja" {
            guard let t = message.body as? String, t != ostatniaSesja else { return }
            ostatniaSesja = t
            let s = try? JSONDecoder().decode(Sesja.self, from: Data(t.utf8))
            sesja = (s?.token.isEmpty ?? true) ? nil : s
            if sesja == nil { otwarty = nil; artykuly = false; wrocDoArtykulow = false; sprawy = nil }
            return
        }
        if message.name == "studioRolek", let d = message.body as? [String: Any], (d["studio"] as? Bool) == true {
            if wolno("studio-rolek") { otwarty = nil; studio = true } else { studioWPanelu() }
            return
        }
        guard message.name == "studioRolek", let d = message.body as? [String: Any],
              let id = d["id"] as? String, let token = d["token"] as? String, !token.isEmpty else { return }
        guard wolno("studio-rolek") else { poRolce(id.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }, wPrzegladarce: true); return }
        rolka = OtwartaRolka(id: id, token: token, ai: (d["ai"] as? Bool) ?? false)
    }

    /// Po zamknięciu natywnego edytora lista rolek w panelu się odświeża.
    func poRolce(_ id: String, wPrzegladarce: Bool) {
        rolka = nil
        let js = wPrzegladarce
            ? "window.PanelStudioRolek && PanelStudioRolek.otworzWPrzegladarce && PanelStudioRolek.otworzWPrzegladarce('\(id)')"
            : "window.PanelStudioRolek && PanelStudioRolek.poNatywnym && PanelStudioRolek.poNatywnym('\(id)')"
        webView.evaluateJavaScript(js)
    }

    // MARK: - natywny start

    /// Panel (tylko tvml.pl) co 1,5 s podaje sesję i widoczne pozycje menu — wysyła tylko zmiany.
    static let mostSesji = """
    (function(){
      if (window.__panelTVMLMost || !/(^|\\.)tvml\\.pl$/.test(location.hostname)) return;
      window.__panelTVMLMost = 1;
      var ost = '';
      function zbierz(){
        var t = '', s = {};
        try { t = localStorage.getItem('tvml_auth_token') || ''; s = JSON.parse(localStorage.getItem('tvml_session') || '{}') || {}; } catch (e) {}
        var w = [];
        document.querySelectorAll('.sidebar-nav .nav-group[data-group]').forEach(function(g){
          g.querySelectorAll('.nav-item[data-view]').forEach(function(b){
            if (b.classList.contains('nav-dostosuj') || b.dataset.view === 'dashboard') return;
            var ok = window.PanelNav ? PanelNav.widoczna(b) : b.style.display !== 'none';
            if (!ok) return;
            w.push({ v: b.dataset.view, g: g.dataset.group, n: window.PanelNav ? PanelNav.nazwa(b) : (b.getAttribute('title') || b.dataset.view), l: +b.dataset.licz || 0 });
          });
        });
        if (t && !w.length) return;
        var d = { token: t, imie: String(s.displayName || s.login || ''), id: String(s.userId || ''), widoki: w };
        var j = JSON.stringify(d);
        if (j !== ost) { ost = j; window.webkit.messageHandlers.panelSesja.postMessage(j); }
      }
      setInterval(zbierz, 1500);
      zbierz();
    })();
    """

    /// Otwiera narzędzie panelu (klik w jego pozycję menu — te same uprawnienia i zachowanie co w przeglądarce).
    func otworz(_ widok: String, tytul: String) {
        let v = widok.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        if v == "studio-rolek" { if wolno(v) { studio = true } else { studioWPanelu() }; return }
        if v == "articles", wolno(v) { artykuly = true; return }
        if v == "wiadomosci", wolno(v) { WiadomosciModel.wspolny.pokaz(); return }
        if v == "editor", wolno(v), let s = sesja { edytor = EdytorArtykuluModel(id: 0, sesja: s); return }
        if wolno(v), let d = DzialSpraw(rawValue: v) { sprawaNaPoczatek = nil; sprawy = d; return }
        otworzWWW(v, tytul: tytul)
    }

    /// Wyłącznik z panelu („Aplikacja redakcji”): wyłączona funkcja otwiera się jako zwykły panel.
    func wolno(_ klucz: String) -> Bool { StanAplikacji.wspolny.wolno(klucz) }

    /// Studio z panelu www zamiast natywnego (gdy jest wyłączone w panelu).
    private func studioWPanelu() {
        otwarty = "Studio"
        webView.evaluateJavaScript("window.TVML_NATYWNE_STUDIO = false; window.Router && Router.go('studio-rolek');")
    }

    private func otworzWWW(_ v: String, tytul: String) {
        otwarty = tytul
        webView.evaluateJavaScript("""
        (function(){ var b = document.querySelector('.nav-item[data-view="\(v)"]');
          if (b) b.click(); else if (window.Router) Router.go('\(v)'); })();
        """)
    }

    /// Otwiera pozycję z „Do zrobienia” tak jak Pulpit (DashboardTodo.go: szkic w edytorze, zakładka Zleceń AI…).
    /// Kod QR z reżyserki otwiera aplikację (Karol 15.12): od razu ekran Na żywo i dołączenie kamerą.
    func otworzLink(_ url: URL) {
        let c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let q = c?.queryItems ?? []
        if let mat = q.first(where: { $0.name == "mat" || $0.name == "lektor" })?.value {
            guard mat.count == 13, mat.hasPrefix("p"), mat.dropFirst().allSatisfy({ $0.isHexDigit }) else { return }
            let t = Double(q.first(where: { $0.name == "t" })?.value ?? "") ?? 0
            otworzLektora(LektorZLinku(id: mat, miejsce: t.isFinite ? max(0, min(86_400, t)) : 0))
            return
        }
        let id = q.first(where: { $0.name == "live" || $0.name == "id" })?.value ?? ""
        guard !id.isEmpty, id.count < 64, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return }
        if sesja == nil { czekajacyLive = id; return }
        studio = false
        liveDolacz = id
        naZywo = true
    }

    private func otworzLektora(_ l: LektorZLinku) {
        if sesja == nil { czekajacyLektor = l; return }
        guard !naZywo else { return }   // trwa nadawanie: mikrofon jest zajęty
        let cosOtwarte = studio || artykuly || sprawy != nil || edytor != nil || rolka != nil
        studio = false
        // Dwa pełne ekrany naraz się nie otworzą: najpierw zamyka się poprzedni.
        DispatchQueue.main.asyncAfter(deadline: .now() + (cosOtwarte ? 0.7 : 0)) { [weak self] in self?.lektor = l }
    }

    /// Po zalogowaniu: otwórz transmisję albo lektora z linku, który przyszedł wcześniej.
    func linkPoZalogowaniu() {
        if sesja != nil, let l = czekajacyLektor { czekajacyLektor = nil; otworzLektora(l); return }
        guard sesja != nil, let id = czekajacyLive else { return }
        czekajacyLive = nil
        studio = false
        liveDolacz = id
        naZywo = true
    }

    func otworzGo(_ go: [String: Any], tytul: String) {
        if (go["view"] as? String) == "studio-rolek" { otworz("studio-rolek", tytul: tytul); return }
        if (go["view"] as? String) == "editor", go["web"] == nil, wolno("editor"), let s = sesja {
            edytor = EdytorArtykuluModel(id: Int(Sprawa.t(go["postId"])) ?? 0, sesja: s)
            return
        }
        if let d = DzialSpraw(rawValue: go["view"] as? String ?? ""), wolno(d.rawValue) {
            sprawaNaPoczatek = go["event"].map { Sprawa.t($0) }
            sprawy = d
            return
        }
        guard let d = try? JSONSerialization.data(withJSONObject: go), let j = String(data: d, encoding: .utf8) else { return }
        otwarty = tytul
        webView.evaluateJavaScript("""
        (function(g){ if (window.DashboardTodo && DashboardTodo.go) DashboardTodo.go(g);
          else if (window.Router && g.view) Router.go(g.view); })(\(j));
        """)
    }

    func wrocDoStartu() {
        otwarty = nil
        if wrocDoArtykulow { wrocDoArtykulow = false; artykuly = true }
        webView.evaluateJavaScript("window.TVML_REZYSERKA = false; document.activeElement && document.activeElement.blur && document.activeElement.blur()")
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .allow }
        if Panel.systemowy(url) {
            _ = await UIApplication.shared.open(url)
            return .cancel
        }
        // kliknięty link do innej strony (np. podgląd wpisu na Facebooku) otwiera Safari; przekierowania
        // i ramki (Turnstile, osadzone filmy) zostają w panelu
        if navigationAction.navigationType == .linkActivated,
           navigationAction.targetFrame?.isMainFrame ?? true,
           !Panel.nasz(url) {
            _ = await UIApplication.shared.open(url)
            return .cancel
        }
        return navigationAction.shouldPerformDownload ? .download : .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if navigationResponse.isForMainFrame && !navigationResponse.canShowMIMEType {
            return .download
        }
        if navigationResponse.isForMainFrame,
           let http = navigationResponse.response as? HTTPURLResponse,
           let opis = http.value(forHTTPHeaderField: "Content-Disposition")?.lowercased(),
           opis.trimmingCharacters(in: .whitespaces).hasPrefix("attachment") {
            return .download
        }
        return .allow
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        laduje = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        laduje = false
        blad = nil
        koniecOdswiezania()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        laduje = false
        koniecOdswiezania()
        pokazBlad(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        laduje = false
        koniecOdswiezania()
        pokazBlad(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    private func pokazBlad(_ error: Error) {
        let e = error as NSError
        // przerwane celowo: kolejne kliknięcie, pobieranie pliku, link do innej aplikacji
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
        if e.domain == "WebKitErrorDomain" && (e.code == 102 || e.code == 204) { return }
        let opis: String
        switch (e.domain, e.code) {
        case (NSURLErrorDomain, NSURLErrorNotConnectedToInternet), (NSURLErrorDomain, NSURLErrorNetworkConnectionLost):
            opis = "Brak połączenia z internetem. Sprawdź Wi-Fi albo dane komórkowe."
        case (NSURLErrorDomain, NSURLErrorTimedOut):
            opis = "Panel nie odpowiada. Spróbuj za chwilę."
        case (NSURLErrorDomain, NSURLErrorCannotFindHost), (NSURLErrorDomain, NSURLErrorDNSLookupFailed),
             (NSURLErrorDomain, NSURLErrorCannotConnectToHost):
            opis = "Nie udało się połączyć z tvml.pl. Spróbuj za chwilę."
        default:
            opis = e.localizedDescription
        }
        blad = BladPolaczenia(opis: opis)
    }

    // MARK: - WKUIDelegate

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = navigationAction.request.url else { return nil }
        if navigationAction.shouldPerformDownload {
            webView.startDownload(using: navigationAction.request) { [weak self] p in p.delegate = self }
        } else if Panel.nasz(url) {
            // „Otwórz w nowej karcie” w panelu: w aplikacji jest jedno okno, więc w tym samym
            webView.load(navigationAction.request)
        } else {
            UIApplication.shared.open(url)
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        await withCheckedContinuation { (dalej: CheckedContinuation<Void, Never>) in
            Okna.komunikat("Panel TVML", message) { dalej.resume() }
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await withCheckedContinuation { (dalej: CheckedContinuation<Bool, Never>) in
            Okna.potwierdzenie("Panel TVML", message) { dalej.resume(returning: $0) }
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
        await withCheckedContinuation { (dalej: CheckedContinuation<String?, Never>) in
            Okna.pytanie("Panel TVML", prompt, domyslnie: defaultText) { dalej.resume(returning: $0) }
        }
    }

    // Aparat i mikrofon dla stron tvml.pl bez drugiego pytania (iOS i tak pyta raz o zgodę dla aplikacji).
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        let host = origin.host.lowercased()
        return host == "tvml.pl" || host.hasSuffix(".tvml.pl") ? .grant : .prompt
    }

    // MARK: - WKDownloadDelegate

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String) async -> URL? {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Pobrane", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let cel = folder.appendingPathComponent(suggestedFilename.isEmpty ? "plik" : suggestedFilename)
        pobierane[download] = cel
        pobieranie = true
        return cel
    }

    func downloadDidFinish(_ download: WKDownload) {
        let plik = pobierane.removeValue(forKey: download)
        pobieranie = !pobierane.isEmpty
        if let plik { Okna.udostepnij([plik]) }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        pobierane.removeValue(forKey: download)
        pobieranie = !pobierane.isEmpty
        Okna.komunikat("Nie udało się pobrać pliku", error.localizedDescription) {}
    }
}

struct PanelWidok: View {
    @StateObject private var model = PanelModel()
    @Environment(\.scenePhase) private var faza

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                if model.sesja != nil, let t = model.otwarty {
                    PasekPanelu(tytul: t) { withAnimation(.easeOut(duration: 0.25)) { model.wrocDoStartu() } }
                }
                WidokStrony(webView: model.webView)
                    .ignoresSafeArea(edges: .bottom)
            }
            if let s = model.sesja, model.otwarty == nil, model.blad == nil {
                Powloka(sesja: s)
                    .environmentObject(model)
                    .transition(.move(edge: .leading))
            }
            if let blad = model.blad {
                EkranBledu(blad: blad) { model.sprobujPonownie() }
            } else if model.laduje && model.webView.url == nil {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }
            if model.pobieranie {
                VStack {
                    Spacer()
                    Label("Pobieranie pliku…", systemImage: "arrow.down.circle")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 24)
                }
            }
            if model.sesja != nil { OkienkaAplikacji() }
        }
        .task(id: model.sesja?.token) { await stanAplikacji() }
        .onChange(of: faza) { _, f in if f == .active { Task { await stanAplikacji() } } }
        .onOpenURL { model.otworzLink($0) }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { a in if let u = a.webpageURL { model.otworzLink(u) } }
        .overlay(alignment: .bottom) { PasekNagran() }
        .onChange(of: model.sesja?.token) { _, t in
            model.linkPoZalogowaniu()
            WysylkaNagran.wspolna.token = t ?? ""   // niewysłane nagrania z Na żywo ruszają po zalogowaniu
            if t == nil { Task { await WiadomosciModel.wspolny.ustaw(nil); await PowiadomieniaPanelu.wspolne.ustaw(nil) } }
        }
        .fullScreenCover(isPresented: $model.artykuly) {
            if let s = model.sesja { EkranArtykulow(m: model.artykulyModel, sesja: s).environmentObject(model) }
        }
        .fullScreenCover(item: $model.edytor) { e in
            EkranEdytora(m: e) { go in
                model.edytor = nil
                model.otworzGo(go, tytul: "Artykuł")
            }
            .environmentObject(model)
        }
        .fullScreenCover(item: $model.sprawy) { d in
            if let s = model.sesja { EkranSpraw(d, s, otworz: model.sprawaNaPoczatek).environmentObject(model) }
        }
        .fullScreenCover(item: $model.lektor) { l in
            LektorNagrywanie(id: l.id, tytul: "Lektor", token: model.sesja?.token ?? "", miejsce: l.miejsce, zamknij: { model.lektor = nil })
        }
        .fullScreenCover(isPresented: $model.studio) {
            StudioStart(token: model.sesja?.token ?? "", imie: model.sesja?.imie ?? "", zamknij: { model.studio = false })
        }
        .fullScreenCover(isPresented: $model.naZywo) {
            NaZywo(token: model.sesja?.token ?? "", imie: model.sesja?.imie ?? "", dolacz: model.liveDolacz, zamknij: { model.naZywo = false; model.liveDolacz = nil })
        }
        .fullScreenCover(item: $model.rolka) { r in
            EdytorRolki(id: r.id, token: r.token, odAI: r.ai,
                        zamknij: { model.poRolce(r.id, wPrzegladarce: false) },
                        wPrzegladarce: { model.poRolce(r.id, wPrzegladarce: true) })
        }
    }

    /// Nowa wersja, „Co nowego” i wyłączniki funkcji (StanAplikacji.swift); przy starcie i po powrocie do aplikacji.
    private func stanAplikacji() async {
        ZglosProblem.sesja = model.sesja
        guard let s = model.sesja, s.token != "podglad" else { return }
        ZglosProblem.nasluchuj()
        await StanAplikacji.wspolny.odswiez(s)
        await WiadomosciModel.wspolny.ustaw(s)
        PowiadomieniaPanelu.wspolne.otworzUwagi = { [weak model] in model?.otworz("uwagi", tytul: "Uwagi dla redakcji") }
        await PowiadomieniaPanelu.wspolne.ustaw(s)
    }
}

/// Pasek nad panelem otwartym z natywnego startu: „‹ Panel” wraca do kafli.
struct PasekPanelu: View {
    let tytul: String
    let wroc: () -> Void

    var body: some View {
        ZStack {
            Text(tytul).font(.headline).foregroundStyle(.white).lineLimit(1).padding(.horizontal, 90)
            HStack {
                Button(action: wroc) {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left").font(.system(size: 19, weight: .semibold))
                        Text("Panel")
                    }
                    .foregroundStyle(Kolory.zloty)
                }
                .accessibilityLabel("Wróć do startu")
                Spacer()
                Button { ZglosProblem.otworz() } label: {
                    Image(systemName: "exclamationmark.bubble").font(.system(size: 18)).foregroundStyle(Kolory.zloty).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Zgłoś problem")
            }
            .padding(.horizontal, 10)
        }
        .frame(height: 44)
        .background(Color.black)
    }
}

struct WidokStrony: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct EkranBledu: View {
    let blad: BladPolaczenia
    let ponow: () -> Void

    var body: some View {
        ZStack {
            Color("TloStartu").ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 52, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Przerwa w nadawaniu")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                Text(blad.opis)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 32)
                Button("Spróbuj ponownie", action: ponow)
                    .font(.headline)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 14)
                    .background(Color(red: 0x8B / 255, green: 0x5A / 255, blue: 0x2B / 255), in: Capsule())
                    .foregroundStyle(.white)
            }
        }
    }
}

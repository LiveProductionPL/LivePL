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
}

@MainActor
final class PanelModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler {
    let webView: WKWebView
    @Published var blad: BladPolaczenia?
    @Published var laduje = true
    @Published var pobieranie = false
    @Published var rolka: OtwartaRolka?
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
        guard message.name == "studioRolek", let d = message.body as? [String: Any],
              let id = d["id"] as? String, let token = d["token"] as? String, !token.isEmpty else { return }
        rolka = OtwartaRolka(id: id, token: token)
    }

    /// Po zamknięciu natywnego edytora lista rolek w panelu się odświeża.
    func poRolce(_ id: String, wPrzegladarce: Bool) {
        rolka = nil
        let js = wPrzegladarce
            ? "window.PanelStudioRolek && PanelStudioRolek.otworzWPrzegladarce && PanelStudioRolek.otworzWPrzegladarce('\(id)')"
            : "window.PanelStudioRolek && PanelStudioRolek.poNatywnym && PanelStudioRolek.poNatywnym('\(id)')"
        webView.evaluateJavaScript(js)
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

    var body: some View {
        ZStack {
            WidokStrony(webView: model.webView)
                .ignoresSafeArea(edges: .bottom)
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
        }
        .fullScreenCover(item: $model.rolka) { r in
            EdytorRolki(id: r.id, token: r.token,
                        zamknij: { model.poRolce(r.id, wPrzegladarce: false) },
                        wPrzegladarce: { model.poRolce(r.id, wPrzegladarce: true) })
        }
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

import SwiftUI
import WebKit

/// TVML 2.4: blok „Strona” na Starcie (config.home, type „web”, API 1.11.0). Podstrona tvml.pl w wersji do osadzenia
/// (?widok=app&osadzony=1, bez nagłówka strony) w motywie aplikacji. Strona sama podaje swoją wysokość wiadomością
/// {"type": "tvml-height", "height": N} przez handler „tvml” (app-wysokosc.js w Panel-TVML); do tego czasu wysokość z panelu.
/// Każde stuknięcie w link idzie przez trasę aplikacji (Trasa.swift), a nie do bloku. Bez internetu blok znika.
struct BlokStrony: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.colorScheme) private var schemat
    let strona: BlokStartu.Strona
    @State private var wysokosc: CGFloat?
    @State private var blad = false

    var body: some View {
        if !blad {
            WidokBlokuStrony(adres: Trasa.dopisz(strona.adres, ["motyw": schemat == .dark ? "ciemny" : "jasny"]),
                             auto: strona.auto, maks: strona.maks, wysokosc: $wysokosc, blad: $blad,
                             link: { m.otworzAdres($0) })
                .frame(height: wysokosc ?? strona.wysokosc)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .animation(.easeOut(duration: 0.2), value: wysokosc)
        }
    }
}

struct WidokBlokuStrony: UIViewRepresentable {
    let adres: URL
    let auto: Bool
    let maks: Double
    @Binding var wysokosc: CGFloat?
    @Binding var blad: Bool
    let link: (URL) -> Void

    func makeCoordinator() -> Koordynator { Koordynator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let k = WKWebViewConfiguration()
        k.websiteDataStore = .default()
        k.mediaTypesRequiringUserActionForPlayback = .all
        k.allowsInlineMediaPlayback = true
        k.applicationNameForUserAgent = Siec.agent
        k.userContentController.add(ScenaZeStrony.Posrednik(context.coordinator), name: "tvml")
        let w = WKWebView(frame: .zero, configuration: k)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.scrollView.backgroundColor = .clear
        // wysokość ze strony: przewija cały Start; stała wysokość z panelu: strona przewija się w bloku
        w.scrollView.isScrollEnabled = !auto
        w.scrollView.bounces = false
        w.scrollView.contentInsetAdjustmentBehavior = .never
        w.navigationDelegate = context.coordinator
        w.uiDelegate = context.coordinator
        context.coordinator.wczytaj(w, adres)
        return w
    }

    func updateUIView(_ w: WKWebView, context: Context) {
        context.coordinator.rodzic = self
        if context.coordinator.adres != adres { context.coordinator.wczytaj(w, adres) }
    }

    static func dismantleUIView(_ w: WKWebView, coordinator: Koordynator) {
        w.stopLoading()
        w.configuration.userContentController.removeScriptMessageHandler(forName: "tvml")
    }

    @MainActor final class Koordynator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var rodzic: WidokBlokuStrony
        var adres: URL?
        /// strona przysłała już wysokość (wtedy pomiar po wczytaniu jest zbędny)
        private var zeStrony = false
        /// pierwsze wczytanie skończone: od teraz każde przejście na inny adres idzie przez trasę aplikacji
        private var zaladowana = false

        init(_ rodzic: WidokBlokuStrony) { self.rodzic = rodzic }

        func wczytaj(_ w: WKWebView, _ a: URL) {
            adres = a
            zeStrony = false
            zaladowana = false
            w.load(URLRequest(url: a, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 20))
        }

        private func ustawWysokosc(_ h: Double) {
            guard rodzic.auto, h.isFinite, h > 0 else { return }
            // każda wysokość treści od 80 do maxHeight, także mniejsza niż startowa z panelu (PR #267 w Panel-TVML)
            let nowa = CGFloat(min(max(h, 80), rodzic.maks).rounded())
            if rodzic.wysokosc != nowa { rodzic.wysokosc = nowa }
        }

        private func zglosBlad() {
            if !rodzic.blad { rodzic.blad = true }
        }

        func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
            // {"type": "tvml-height", "height": N} w pikselach CSS (= punkty na iPhonie)
            let d = (m.body as? [String: Any]) ?? ((m.body as? String)?.data(using: .utf8)
                .flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
            guard d["type"] as? String == "tvml-height", let h = (d["height"] as? NSNumber)?.doubleValue else { return }
            zeStrony = true
            ustawWysokosc(h)
        }

        /// Starsza strona bez app-wysokosc.js: wysokość dokumentu po wczytaniu.
        func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
            zaladowana = true
            guard rodzic.auto, !zeStrony else { return }
            w.evaluateJavaScript("Math.ceil(document.documentElement.scrollHeight)") { [weak self] wynik, _ in
                guard let self, !self.zeStrony, let h = (wynik as? NSNumber)?.doubleValue else { return }
                self.ustawWysokosc(h)
            }
        }

        func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
            if (e as? URLError)?.code != .cancelled && (e as NSError).code != NSURLErrorCancelled { zglosBlad() }
        }

        func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse, decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
            if r.isForMainFrame, let http = r.response as? HTTPURLResponse, http.statusCode >= 400 {
                decisionHandler(.cancel)
                zglosBlad()
                return
            }
            decisionHandler(.allow)
        }

        /// W bloku zostaje tylko ta strona tvml.pl (i ramki w niej, np. film). Link, przejście na inny adres
        /// i okno _blank idą przez trasę aplikacji.
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            guard let u = a.request.url else { decisionHandler(.cancel); return }
            let glowna = a.targetFrame?.isMainFrame ?? true
            if !glowna && a.navigationType != .linkActivated { decisionHandler(.allow); return }
            if u.scheme == "about" || u.scheme == "blob" || u.scheme == "data" { decisionHandler(.allow); return }
            if a.navigationType == .linkActivated {
                // kotwica na tej samej stronie przewija w bloku
                if u.fragment != nil, let teraz = w.url, HtmlWidok.bezKotwicy(u) == HtmlWidok.bezKotwicy(teraz) {
                    decisionHandler(.allow)
                    return
                }
                decisionHandler(.cancel)
                rodzic.link(u)
                return
            }
            let host = u.host?.lowercased() ?? ""
            let tvml = host == "tvml.pl" || host == "www.tvml.pl"
            // wczytanie z przekierowaniami i odświeżenie tej samej strony zostają w bloku
            if tvml && (!zaladowana || HtmlWidok.bezKotwicy(u) == HtmlWidok.bezKotwicy(w.url ?? u)) {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            if zaladowana { rodzic.link(u) }
        }

        func webView(_ w: WKWebView, createWebViewWith k: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let u = a.request.url { rodzic.link(u) }
            return nil
        }

        func webViewWebContentProcessDidTerminate(_ w: WKWebView) {
            if let adres { wczytaj(w, adres) }
        }
    }
}

/// TVML 2.4: blok „Kafelki” na Starcie (type „cards”): 1–3 kolumny kafelków z obrazkiem, tytułem i plakietką z panelu.
/// Stuknięcie otwiera adres kafelka przez trasę aplikacji (Trasa.swift).
struct KafelkiStartu: View {
    @EnvironmentObject private var m: Magazyn
    let kafelki: BlokStartu.Kafelki

    var body: some View {
        let n = kafelki.kolumny
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: n), spacing: 12) {
            ForEach(kafelki.lista) { k in
                Button { m.otworzAdres(k.adres) } label: { kafelek(k, kolumny: n) }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isLink)
            }
        }
    }

    private func kafelek(_ k: BlokStartu.Kafelki.Kafelek, kolumny n: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let obraz = k.obraz {
                Color.clear
                    .aspectRatio(n == 1 ? 2.2 : (n == 2 ? 1.5 : 1.1), contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .overlay { Obraz(url: obraz) }
                    .clipped()
                    .overlay(alignment: .topLeading) {
                        if let p = k.plakietka { plakietka(p).padding(8) }
                    }
            }
            VStack(alignment: .leading, spacing: 6) {
                if k.obraz == nil, let p = k.plakietka { plakietka(p) }
                Text(k.tytul)
                    .czcionka(n == 3 ? 13 : 15, .bold)
                    .foregroundStyle(Barwy.tekst)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2, reservesSpace: n > 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(n == 3 ? 8 : 12)
        }
        .background(Barwy.karta)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
        .contentShape(RoundedRectangle(cornerRadius: 14))
    }

    private func plakietka(_ t: String) -> some View {
        Text(t.uppercased())
            .czcionka(11, .heavy)
            .foregroundStyle(m.motyw.napisNaAkcencie)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(m.motyw.akcent, in: Capsule())
            .lineLimit(1)
    }
}

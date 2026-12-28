import SwiftUI
import WebKit

/// Mostek między portalem Pracowni Gier a iPhone'em, jak MostConnect w LivePL Connect.
/// WKWebView na iPhonie nie ma blokady wygaszania ekranu (navigator.wakeLock) ani wibracji (navigator.vibrate),
/// a gry z portalu z nich korzystają. Skrypt podmienia je na wywołania aplikacji, więc ta sama strona działa
/// w Safari, w przeglądarce na komputerze, w aplikacji na Androidzie i tutaj, bez zmian na serwerze.
///
/// Do tego: dopisek „PracowniaGier/…” w nagłówku User-Agent (po nim portal liczy granie w aplikacji osobno),
/// pełny ekran elementów (przycisk pełnego ekranu gry) i bez zaznaczania tekstu przytrzymaniem palca,
/// tak jak w aplikacji na Androidzie.
@MainActor
final class MostGier: NSObject, ObservableObject, WKScriptMessageHandler {
    /// Adresy portalu, z których strona może prosić o blokadę ekranu i wibrację.
    nonisolated static let hostyPortalu: Set<String> = ["pracowniagier.eu", "www.pracowniagier.eu", "games.egzamin.info.pl"]

    private let wibracja = UIImpactFeedbackGenerator(style: .medium)
    private let kontrolery = NSHashTable<WKUserContentController>.weakObjects()

    /// Dokłada skrypty, odbiornik i dopisek User-Agent do konfiguracji nowej karty (Przegladarka.dostosujKonfiguracje).
    func podlacz(_ konfiguracja: WKWebViewConfiguration) {
        let wersja = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        let nazwa = konfiguracja.applicationNameForUserAgent ?? ""
        if !nazwa.contains("PracowniaGier/") {
            konfiguracja.applicationNameForUserAgent = nazwa + " PracowniaGier/\(wersja)"
        }
        konfiguracja.preferences.isElementFullscreenEnabled = true

        let kontroler = konfiguracja.userContentController
        guard !kontrolery.contains(kontroler) else { return }
        kontrolery.add(kontroler)
        kontroler.addUserScript(WKUserScript(source: Self.skrypt, injectionTime: .atDocumentStart,
                                             forMainFrameOnly: true, in: .page))
        // przytrzymanie palca w grze nie zaznacza tekstu i nie otwiera menu (także w ramkach gier);
        // pola do pisania (kod, opisy, czat z asystentem) działają jak zwykle; bez odnośników do Google Play
        kontroler.addUserScript(WKUserScript(source: Self.bezZaznaczania, injectionTime: .atDocumentEnd,
                                             forMainFrameOnly: false, in: .page))
        kontroler.add(self, contentWorld: .page, name: "pracowniaGier")
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        // tylko sam portal (główna ramka), nie ramki gier ani obce strony
        guard message.frameInfo.isMainFrame,
              Self.hostyPortalu.contains(message.frameInfo.securityOrigin.host.lowercased()),
              let dane = message.body as? [String: Any],
              let co = dane["co"] as? String
        else { return }
        switch co {
        case "ekran": UIApplication.shared.isIdleTimerDisabled = dane["wlaczony"] as? Bool ?? false
        case "wibracja": wibracja.impactOccurred()
        default: break
        }
    }

    /// Strona ładuje się od nowa: gra się skończyła, telefon znowu może gasnąć.
    func nowaStrona() {
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private static let skrypt = #"""
    (() => {
      const most = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.pracowniaGier;
      if (!most) return;
      const wyslij = (w) => { try { most.postMessage(w); } catch (e) { /* aplikacja zamknięta */ } };

      // ekran nie gaśnie, gdy portal o to prosi (gra w trakcie), i gaśnie normalnie po zwolnieniu blokady
      let biezaca = null;
      const wakeLock = {
        request() {
          if (biezaca) biezaca.released = true;
          const b = new EventTarget();
          Object.assign(b, { type: 'screen', released: false, onrelease: null });
          b.release = () => {
            if (!b.released) {
              b.released = true;
              if (biezaca === b) {
                biezaca = null;
                wyslij({ co: 'ekran', wlaczony: false });
              }
              const z = new Event('release');
              if (typeof b.onrelease === 'function') b.onrelease(z);
              b.dispatchEvent(z);
            }
            return Promise.resolve();
          };
          biezaca = b;
          wyslij({ co: 'ekran', wlaczony: true });
          return Promise.resolve(b);
        }
      };
      Object.defineProperty(Navigator.prototype, 'wakeLock', { configurable: true, get: () => wakeLock });

      // wibracja: Safari na iPhonie jej nie ma, aplikacja daje krótkie stuknięcie
      Object.defineProperty(Navigator.prototype, 'vibrate', {
        configurable: true, writable: true,
        value: function () { wyslij({ co: 'wibracja' }); return true; }
      });
    })();
    """#

    private static let bezZaznaczania = #"""
    (() => {
      const styl = document.createElement('style');
      styl.textContent = 'html { -webkit-user-select: none; -webkit-touch-callout: none; }' +
        ' input, textarea, select, [contenteditable], [contenteditable] * { -webkit-user-select: text; -webkit-touch-callout: default; }' +
        // portal zachęca do aplikacji na Androida (pas „Aplikacja na Androida”, link w stopce); w aplikacji na iPhonie
        // to zbędne, a App Store nie przyjmuje aplikacji z odnośnikami do innych sklepów (wytyczna 2.3.10)
        ' .pas-aplikacja, a[href*="play.google.com"] { display: none !important; }';
      (document.head || document.documentElement).appendChild(styl);
    })();
    """#
}

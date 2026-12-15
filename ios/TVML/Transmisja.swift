import SwiftUI

/// TVML 2.11: transmisja na żywo z /api/v1/live (TVML Connect, Panel-TVML#434). Karol 15.12.2026: „Gdy bedzie publikacja
/// live to w aplikacji tez powinna być informacja, że program jest na zywo czy cos”. Czerwony pasek na górze Startu,
/// osobny od paska NAJNOWSZE (config.ticker); wygląd 1:1 z Androidem.
struct Transmisja: Equatable {
    let id: String
    let tytul: String
    let adres: URL
    let start: Date?
    /// orientation z serwera ("portrait" / "landscape"); na razie nieużywane
    let pionowa: Bool

    /// nil bez poprawnego adresu http(s): wtedy paska nie ma
    init?(_ j: Slownik) {
        guard let adres = URL(string: j.s("url").trimmingCharacters(in: .whitespacesAndNewlines)),
              let schemat = adres.scheme?.lowercased(), schemat == "https" || schemat == "http", adres.host != nil else { return nil }
        self.adres = adres
        id = j.s("id")
        tytul = j.s("title").trimmingCharacters(in: .whitespacesAndNewlines)
        start = ISO8601DateFormatter().date(from: j.s("startedAt"))
        pionowa = j.s("orientation") == "portrait"
    }

    /// Zrzuty i podgląd wyglądu (-transmisja-test YES): serwer nie jest wtedy pytany. Dopóki Facebook jest wyłączony
    /// w panelu, /api/v1/live zawsze odpowiada {"live": null}.
    static let testowa = UserDefaults.standard.bool(forKey: "transmisja-test")
    static let przyklad = Transmisja(["id": "l-test", "title": "Jarmark świąteczny na Rynku",
                                      "url": "https://www.facebook.com/", "orientation": "landscape"])

    static var etykieta: String { NapisyPogody.t("app.liveStream.badge", "NA ŻYWO", "LIVE", "НАЖИВО") }
    static var ogladaj: String { NapisyPogody.t("app.liveStream.watch", "Oglądaj", "Watch", "Дивитися") }
    static var mowiona: String { NapisyPogody.t("app.liveStream.spoken", "Na żywo", "Live", "Наживо") }
}

extension Magazyn {
    /// Czy trwa transmisja: przy starcie, od razu po każdym powrocie aplikacji na wierzch i potem co 60 s (Glowny).
    /// Bez pamięci telefonu: błąd sieci, 404 (serwer jeszcze bez /live) i {"live": null} chowają pasek.
    func sprawdzTransmisje() async {
        if Transmisja.testowa {
            transmisja = Transmisja.przyklad
            return
        }
        let baza = Siec.dzialajacaBaza ?? Siec.bazyApi[0]
        let sciezka = baza + "live" + (baza.hasSuffix("route=") ? "&" : "?") + "lang=" + Jezyk.biezacy
        do {
            let j = try await Siec.json(sciezka)
            let nowa = ((j as? Slownik)?["live"] as? Slownik).flatMap { Transmisja($0) }
            if nowa != transmisja { transmisja = nowa }
        } catch {
            // przerwane sprawdzanie (aplikacja zeszła z wierzchu) nie chowa paska; następne sprawdzi od nowa
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            transmisja = nil
        }
    }
}

/// Pasek „NA ŻYWO • tytuł • Oglądaj ›” przypięty na górze Startu, dopóki trwa transmisja. Stuknięcie w całość otwiera
/// adres: tvml.pl i YouTube w aplikacji, inny (Facebook) przez system, czyli w aplikacji Facebook albo w przeglądarce.
struct PasekTransmisji: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.accessibilityReduceMotion) private var bezRuchu

    var body: some View {
        if let t = m.transmisja {
            Button { m.otworzAdres(t.adres) } label: {
                HStack(spacing: 0) {
                    kropka.padding(.trailing, 6)
                    Text(Transmisja.etykieta).czcionka(12, .heavy).kerning(1)
                        .fixedSize()
                    Text(t.tytul).czcionka(14, .semibold)
                        .lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                    HStack(spacing: 4) {
                        Text(Transmisja.ogladaj).czcionka(14, .bold)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold))
                    }
                    .fixedSize()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color(hex: "#c22021"))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(t.tytul.isEmpty ? "\(Transmisja.mowiona). \(Transmisja.ogladaj)"
                                                : "\(Transmisja.mowiona): \(t.tytul). \(Transmisja.ogladaj)")
            .accessibilityAddTraits(.isButton)
        }
    }

    /// Biała kropka pulsuje (1 s, jak na Androidzie); przy „Ogranicz ruch” stoi.
    @ViewBuilder private var kropka: some View {
        let k = Circle().fill(.white).frame(width: 8, height: 8)
        if bezRuchu {
            k
        } else {
            k.phaseAnimator([1.0, 0.35]) { widok, jasnosc in
                widok.opacity(jasnosc)
            } animation: { _ in .easeInOut(duration: 1) }
        }
    }
}

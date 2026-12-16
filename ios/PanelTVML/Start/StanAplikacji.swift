// Poprawki dla redakcji bez zachodu (Karol 16.12.2026): okienko „Jest nowa wersja”, „Co nowego”, wyłączniki funkcji z panelu
// i „Zgłoś problem”. Wszystkim steruje strona „Aplikacja redakcji” w panelu (tvml-db.php?action=aplikacja).
// Nic nie wysyła się samo: zgłoszenie idzie dopiero po „Wyślij”, zrzut ekranu widać przed wysłaniem i można go usunąć.
import PhotosUI
import SwiftUI

struct WersjaAplikacji: Equatable {
    let build: Int
    let wersja: String
    let opis: String
    let obowiazkowa: Bool

    init?(_ d: Any?) {
        guard let d = d as? [String: Any], let b = d["build"] as? Int else { return nil }
        build = b
        wersja = d["wersja"] as? String ?? ""
        opis = d["opis"] as? String ?? ""
        obowiazkowa = d["obowiazkowa"] as? Bool ?? false
    }
}

@MainActor
final class StanAplikacji: ObservableObject {
    static let wspolny = StanAplikacji()
    static let wersja = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    static let budowa = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0

    @Published var nowa: WersjaAplikacji?
    @Published var coNowego: WersjaAplikacji?
    private var funkcje: [String: Bool]
    private var ostatnio = Date.distantPast
    private let pamiec = UserDefaults.standard

    /// Ostatnia znana odpowiedź panelu, żeby wyłączona funkcja była wyłączona także przed pierwszą odpowiedzią.
    private init() { funkcje = UserDefaults.standard.dictionary(forKey: "funkcjeAplikacji") as? [String: Bool] ?? [:] }

    /// false = funkcję wyłączono w panelu; zamiast niej otwiera się zwykły panel.
    func wolno(_ klucz: String) -> Bool { funkcje[klucz] ?? true }

    func odswiez(_ s: Sesja) async {
        guard Date().timeIntervalSince(ostatnio) > 60 else { return }
        ostatnio = Date()
        guard let j = try? await PanelApi.zapytaj("tvml-db.php?action=aplikacja", s, ["op": "stan", "platforma": "ios", "build": Self.budowa]) else {
            ostatnio = .distantPast
            return
        }
        if let f = j["funkcje"] as? [String: Bool] {
            funkcje = f
            pamiec.set(f, forKey: "funkcjeAplikacji")
        }
        let n = WersjaAplikacji(j["nowa"])
        let odlozona = n.map { pamiec.integer(forKey: "wersjaPozniej") == $0.build && Date().timeIntervalSince1970 - pamiec.double(forKey: "wersjaPozniejKiedy") < 86_400 } ?? false
        nowa = n?.obowiazkowa == true || !odlozona ? n : nil
        if let c = WersjaAplikacji(j["coNowego"]), pamiec.integer(forKey: "coNowegoWidziane") < c.build { coNowego = c }
    }

    func pozniej() {
        guard let n = nowa, !n.obowiazkowa else { return }
        pamiec.set(n.build, forKey: "wersjaPozniej")
        pamiec.set(Date().timeIntervalSince1970, forKey: "wersjaPozniejKiedy")
        nowa = nil
    }

    func przeczytane() {
        if let c = coNowego { pamiec.set(c.build, forKey: "coNowegoWidziane") }
        coNowego = nil
    }

    func zaktualizuj() {
        UIApplication.shared.open(URL(string: "itms-beta://")!) { ok in
            if !ok { UIApplication.shared.open(URL(string: "https://apps.apple.com/app/testflight/id899247664")!) }
        }
    }
}

/// Okienka nad startem: nowa wersja (obowiązkowej nie da się odłożyć), a po aktualizacji „Co nowego”.
struct OkienkaAplikacji: View {
    @ObservedObject private var stan = StanAplikacji.wspolny

    var body: some View {
        if let n = stan.nowa {
            okno(ikona: "arrow.down.circle.fill", tytul: "Jest nowa wersja", podtytul: "Panel TVML \(n.wersja)",
                 tekst: n.obowiazkowa ? (n.opis.isEmpty ? "" : n.opis + "\n\n") + "Ta wersja jest potrzebna do dalszej pracy." : n.opis) {
                Button { stan.zaktualizuj() } label: { Text("Zaktualizuj") }
                    .buttonStyle(PrzyciskDuzy(tlo: Kolory.zloty, kolor: Kolory.naZlotym))
                if !n.obowiazkowa {
                    Button { stan.pozniej() } label: { Text("Później") }
                        .buttonStyle(PrzyciskDuzy(tlo: Kolory.karta2, kolor: .white))
                }
            }
        } else if let c = stan.coNowego {
            okno(ikona: "sparkles", tytul: "Co nowego", podtytul: "Panel TVML \(c.wersja)", tekst: c.opis) {
                Button { stan.przeczytane() } label: { Text("Dobrze") }
                    .buttonStyle(PrzyciskDuzy(tlo: Kolory.zloty, kolor: Kolory.naZlotym))
            }
        }
    }

    private func okno(ikona: String, tytul: String, podtytul: String, tekst: String, @ViewBuilder przyciski: () -> some View) -> some View {
        ZStack {
            Color.black.opacity(0.7).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: ikona).font(.system(size: 40)).foregroundStyle(Kolory.zloty).accessibilityHidden(true)
                VStack(spacing: 2) {
                    Text(tytul).font(.title2.weight(.bold)).foregroundStyle(.white)
                    Text(podtytul).font(.subheadline).foregroundStyle(Kolory.tekst2)
                }
                if !tekst.isEmpty {
                    ViewThatFits(in: .vertical) {
                        opis(tekst)
                        ScrollView { opis(tekst) }
                    }
                    .frame(maxHeight: 260)
                    .fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 8) { przyciski() }.padding(.top, 4)
            }
            .padding(22)
            .frame(maxWidth: 360)
            .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(24)
        }
        .accessibilityAddTraits(.isModal)
    }

    private func opis(_ t: String) -> some View {
        Text(t).font(.body).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Zgłoś problem

/// Otwiera zgłoszenie nad czymkolwiek, co jest na ekranie. Po zrobieniu zrzutu ekranu telefonem na chwilę pojawia się przycisk.
@MainActor
enum ZglosProblem {
    static var sesja: Sesja?
    private static var dymek: UIWindow?
    private static var nasluch: NSObjectProtocol?

    static func nasluchuj() {
        guard nasluch == nil else { return }
        nasluch = NotificationCenter.default.addObserver(forName: UIApplication.userDidTakeScreenshotNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { pokazDymek() }
        }
    }

    private static var scena: UIWindowScene? {
        let s = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return s.first { $0.activationState == .foregroundActive } ?? s.first
    }

    static var okno: UIWindow? {
        let o = scena?.windows.filter { $0 !== dymek && !$0.isHidden && $0.windowLevel < .alert } ?? []
        return o.first { $0.isKeyWindow && $0.rootViewController != nil } ?? o.first { $0.rootViewController != nil }
    }

    static func zrzut() -> UIImage? {
        guard let o = okno, o.bounds.width > 0 else { return nil }
        let f = UIGraphicsImageRendererFormat()
        f.scale = min(2, 1100 / max(o.bounds.width, o.bounds.height) * 1.2)
        return UIGraphicsImageRenderer(bounds: o.bounds, format: f).image { _ in o.drawHierarchy(in: o.bounds, afterScreenUpdates: false) }
    }

    static func otworz(_ obraz: UIImage? = nil) {
        schowajDymek()
        guard let s = sesja, var vc = okno?.rootViewController else { return }
        let z = obraz ?? zrzut()
        while let dalej = vc.presentedViewController, !dalej.isBeingDismissed { vc = dalej }
        guard !(vc is UIHostingController<EkranZgloszenia>) else { return }
        vc.present(UIHostingController(rootView: EkranZgloszenia(sesja: s, obraz: z)), animated: true)
    }

    private static func pokazDymek() {
        // W trakcie nadawania na żywo ekran nie gaśnie: wtedy niczym go nie zasłaniamy.
        guard sesja != nil, !UIApplication.shared.isIdleTimerDisabled, let sc = scena, let o = okno else { return }
        let z = zrzut()
        schowajDymek()
        let w = UIWindow(windowScene: sc)
        let h = UIHostingController(rootView: DymekZgloszenia { otworz(z) })
        h.view.backgroundColor = .clear
        w.rootViewController = h
        w.windowLevel = .statusBar + 1
        let szer: CGFloat = 230
        w.frame = CGRect(x: (o.bounds.width - szer) / 2, y: o.safeAreaInsets.top + 8, width: szer, height: 52)
        w.backgroundColor = .clear
        w.isHidden = false
        dymek = w
        Task {
            try? await Task.sleep(for: .seconds(8))
            if dymek === w { schowajDymek() }
        }
    }

    private static func schowajDymek() {
        dymek?.isHidden = true
        dymek = nil
    }
}

private struct DymekZgloszenia: View {
    let otworz: () -> Void

    var body: some View {
        Button(action: otworz) {
            Label("Zgłoś problem", systemImage: "exclamationmark.bubble.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Kolory.naZlotym)
                .padding(.horizontal, 18).frame(minHeight: 44)
                .background(Kolory.zloty, in: Capsule())
        }
        .ignoresSafeArea()
    }
}

struct EkranZgloszenia: View {
    let sesja: Sesja
    @State var obraz: UIImage?
    @State private var tekst = ""
    @State private var wysylam = false
    @State private var wyslane = false
    @State private var blad = ""
    @State private var wybrane: PhotosPickerItem?
    @FocusState private var pisze: Bool
    @Environment(\.dismiss) private var wroc

    private var pusty: Bool { tekst.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            Group { if wyslane { podziekowanie } else { formularz } }
                .background(Kolory.tlo)
                .navigationTitle("Zgłoś problem")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button(wyslane ? "Zamknij" : "Anuluj") { wroc() }.disabled(wysylam) }
                    if !wyslane {
                        ToolbarItem(placement: .topBarTrailing) { Button(wysylam ? "Wysyłam…" : "Wyślij") { Task { await wyslij() } }.disabled(pusty || wysylam) }
                    }
                }
        }
        .tint(Kolory.zloty)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(wysylam || (!pusty && !wyslane))
        .onAppear { pisze = true }
        .onChange(of: wybrane) { _, w in
            guard let w else { return }
            wybrane = nil
            Task { if let d = try? await w.loadTransferable(type: Data.self), let i = UIImage(data: d) { obraz = i } }
        }
    }

    private var formularz: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TextField("", text: $tekst, prompt: Text("Co nie działa? Wystarczy jedno zdanie.").foregroundStyle(Kolory.tekst2), axis: .vertical)
                    .lineLimit(3...8).focused($pisze).foregroundStyle(.white)
                    .padding(14)
                    .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onChange(of: tekst) { _, t in if t.count > 1000 { tekst = String(t.prefix(1000)) } }
                if !blad.isEmpty { Text(blad).font(.subheadline).foregroundStyle(Kolory.czerwony) }
                if let o = obraz {
                    HStack(alignment: .top, spacing: 14) {
                        Image(uiImage: o).resizable().scaledToFit().frame(maxWidth: 150, maxHeight: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityLabel("Zrzut ekranu, który zostanie wysłany")
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Ten zrzut ekranu zobaczy administrator.").font(.subheadline).foregroundStyle(Kolory.tekst2)
                            Button("Usuń zrzut") { obraz = nil }.frame(minHeight: 44)
                        }
                    }
                }
                PhotosPicker(selection: $wybrane, matching: .images) { Label(obraz == nil ? "Dodaj zrzut ekranu" : "Wybierz inny", systemImage: "photo") }
                    .frame(minHeight: 44)
                Text("Razem ze zgłoszeniem wyślemy model telefonu, wersję systemu i wersję aplikacji.")
                    .font(.footnote).foregroundStyle(Kolory.tekst2)
            }
            .padding(16)
        }
    }

    private var podziekowanie: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 52)).foregroundStyle(Kolory.zielony)
            Text("Dziękujemy").font(.title2.weight(.bold)).foregroundStyle(.white)
            Text("Zgłoszenie jest już w panelu.").foregroundStyle(Kolory.tekst2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func wyslij() async {
        guard !wysylam, !pusty else { return }
        wysylam = true
        blad = ""
        pisze = false
        defer { wysylam = false }
        var d: [String: Any] = ["op": "zglos", "tekst": tekst, "platforma": "ios", "build": StanAplikacji.budowa, "wersja": StanAplikacji.wersja,
                                "telefon": Self.model, "system": "iOS " + UIDevice.current.systemVersion]
        if let o = obraz, let j = Self.jpeg(o) { d["zrzut"] = "data:image/jpeg;base64," + j.base64EncodedString() }
        do {
            _ = try await PanelApi.zapytaj("tvml-db.php?action=aplikacja", sesja, d)
            withAnimation { wyslane = true }
        } catch { blad = PanelApi.opis(error) }
    }

    /// Najwyżej 1600 px, żeby zgłoszenie przeszło też w słabym zasięgu.
    private static func jpeg(_ o: UIImage) -> Data? {
        let wiekszy = max(o.size.width, o.size.height) * o.scale
        guard wiekszy > 0 else { return nil }
        let k = min(1, 1600 / wiekszy) * o.scale
        let r = CGSize(width: (o.size.width * k).rounded(), height: (o.size.height * k).rounded())
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: r, format: f).image { _ in o.draw(in: CGRect(origin: .zero, size: r)) }.jpegData(compressionQuality: 0.72)
    }

    /// Oznaczenie modelu od Apple, na przykład „iPhone17,1”.
    private static let model: String = {
        var u = utsname()
        uname(&u)
        let m = withUnsafeBytes(of: &u.machine) { b in String(decoding: b.prefix { $0 != 0 }, as: UTF8.self) }
        return m.isEmpty ? UIDevice.current.model : m
    }()
}

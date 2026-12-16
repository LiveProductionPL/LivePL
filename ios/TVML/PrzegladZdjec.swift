import SwiftUI
import UIKit
import CoreImage

/// Zdjęcia na pełnym ekranie (Karol 16.12.2026: „Po kliknięciu na zdjęcie może jakiś slider i duże zdjęcie?”).
/// Stuknięcie w zdjęcie artykułu, zdjęcie w treści albo w galerii otwiera wszystkie zdjęcia artykułu po kolei:
/// przesuwanie palcem w bok (albo strzałki, WCAG 2.5.1), powiększanie dwoma palcami i podwójnym stuknięciem (do 4×),
/// licznik „2 / 6”, podpis i źródło, zamykanie krzyżykiem albo przeciągnięciem w dół. Pojedyncze stuknięcie chowa paski.
struct ZdjeciePelne: Identifiable, Hashable {
    /// adres zdjęcia z treści (ten sam przy stuknięciu i na liście)
    let id: String
    /// duża wersja do oglądania
    let adres: URL?
    let podpis: String
    let opis: String

    static func bezPowtorzen(_ lista: [ZdjeciePelne]) -> [ZdjeciePelne] {
        var byly = Set<String>()
        return lista.filter { byly.insert($0.id).inserted }
    }
}

extension ObrazTresci {
    var pelne: ZdjeciePelne {
        ZdjeciePelne(id: adres.absoluteString, adres: Siec.obraz(adres.absoluteString, szerokosc: 2000), podpis: podpis, opis: opis)
    }
}

extension BlokTresci {
    /// Zdjęcia z bloków treści po kolei (obrazy i galerie).
    static func zdjecia(_ bloki: [BlokTresci]) -> [ZdjeciePelne] {
        var lista: [ZdjeciePelne] = []
        for b in bloki {
            switch b {
            case .obraz(let o): lista.append(o.pelne)
            case .galeria(let obrazy): lista += obrazy.map(\.pelne)
            default: break
            }
        }
        return ZdjeciePelne.bezPowtorzen(lista)
    }
}

extension Artykul {
    /// Adres zdjęcia artykułu jako id w przeglądarce (ten sam co w treści, więc to samo zdjęcie nie wejdzie dwa razy).
    var idZdjecia: String {
        obraz.isEmpty ? "glowne" : (URL(string: obraz, relativeTo: Siec.baza)?.absoluteString ?? obraz)
    }

    /// Zdjęcia do przeglądarki: zdjęcie artykułu, potem zdjęcia i galerie z treści po kolei (bloki albo contentHtml).
    func zdjeciaPrzegladarki(tresc z: Artykul?, bloki: Bool) -> [ZdjeciePelne] {
        var lista: [ZdjeciePelne] = []
        if miniatura(1200) != nil {
            let duze = obraz.isEmpty ? miniatura(1200) : Siec.obraz(idZdjecia, szerokosc: 2000)
            lista.append(ZdjeciePelne(id: idZdjecia, adres: duze, podpis: zrodloZdjecia, opis: ""))
        }
        if let z, bloki, !z.bloki.isEmpty {
            lista += BlokTresci.zdjecia(z.bloki)
        } else if let tresc = z?.tresc {
            for blok in Html.bloki(tresc) {
                if case .obraz(let u) = blok {
                    lista.append(ZdjeciePelne(id: u.absoluteString, adres: Siec.obraz(u.absoluteString, szerokosc: 2000), podpis: "", opis: ""))
                }
            }
        }
        return ZdjeciePelne.bezPowtorzen(lista)
    }
}

/// Otwarcie przeglądarki od stukniętego zdjęcia; ekran z przeglądarką (artykuł, podstrona) podaje ją w środowisku.
struct OtworzZdjecie {
    let akcja: (String) -> Void
    func callAsFunction(_ id: String) { akcja(id) }
}

struct WybraneZdjecie: Identifiable { let id: String }

/// Zrzut ekranu „zdjecia”: lista i stuknięte zdjęcie razem, żeby okno nie dostało listy sprzed chwili.
struct PrzegladDoZrzutu: Identifiable {
    let id = UUID()
    let zdjecia: [ZdjeciePelne]
    let start: String
}

private struct KluczOtworzZdjecie: EnvironmentKey { static let defaultValue: OtworzZdjecie? = nil }

extension EnvironmentValues {
    var otworzZdjecie: OtworzZdjecie? {
        get { self[KluczOtworzZdjecie.self] }
        set { self[KluczOtworzZdjecie.self] = newValue }
    }
}

/// Zdjęcie jako przycisk „powiększ”, gdy ekran ma przeglądarkę zdjęć. Przycisk ma zawsze nazwę dla VoiceOver
/// (opis zdjęcia albo „Zdjęcie”), także gdy samo zdjęcie bez opisu było dla VoiceOver ukryte.
struct StuknijZdjecie: ViewModifier {
    @Environment(\.otworzZdjecie) private var otworz
    let id: String
    var opis = ""

    func body(content: Content) -> some View {
        if let otworz {
            Button { otworz(id) } label: { content.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(opis.isEmpty ? NapisyPogody.t("app.photo.photo", "Zdjęcie", "Photo", "Фото") : opis)
                .accessibilityHint(NapisyPogody.t("app.photo.enlarge", "Otwiera zdjęcie na pełnym ekranie", "Opens the photo full screen", "Відкриває фото на весь екран"))
        } else {
            content
        }
    }
}

extension View {
    func powiekszaZdjecie(_ id: String, opis: String = "") -> some View { modifier(StuknijZdjecie(id: id, opis: opis)) }
}

// MARK: - Przeglądarka

struct PrzegladZdjec: View {
    @Environment(\.dismiss) private var zamknij
    @Environment(\.bezAnimacji) private var bezAnimacji
    let zdjecia: [ZdjeciePelne]
    /// stuknięte zdjęcie: przeglądarka zaczyna od niego, także gdy lista zdjęć dojdzie chwilę później
    let start: String
    @State private var biezace: Int
    @State private var paski = true

    init(zdjecia: [ZdjeciePelne], start: String) {
        self.zdjecia = zdjecia
        self.start = start
        _biezace = State(initialValue: zdjecia.firstIndex { $0.id == start } ?? 0)
    }

    /// Lista zdjęć się zmieniła (np. treść artykułu doczytała się przy otwartej przeglądarce):
    /// zostaje oglądane zdjęcie, a gdy jeszcze żadnego nie było, to stuknięte.
    private func zachowajZdjecie(_ stare: [String], _ nowe: [String]) {
        let ogladane = stare.indices.contains(biezace) ? stare[biezace] : start
        biezace = nowe.firstIndex(of: ogladane) ?? nowe.firstIndex(of: start) ?? 0
    }

    private var aktualne: ZdjeciePelne? { zdjecia.indices.contains(biezace) ? zdjecia[biezace] : nil }

    private func licznik(_ i: Int) -> String {
        NapisyPogody.t("app.photo.count", "Zdjęcie {n} z {z}", "Photo {n} of {z}", "Фото {n} з {z}", ["n": "\(i + 1)", "z": "\(zdjecia.count)"])
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TabView(selection: $biezace) {
                ForEach(Array(zdjecia.enumerated()), id: \.offset) { i, z in
                    StronaZdjecia(zdjecie: z, zamknij: { zamknij() }, stuknij: przelaczPaski)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(z.opis.isEmpty ? licznik(i) : z.opis + ". " + licznik(i))
                        .accessibilityAddTraits(.isImage)
                        .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
        }
        .overlay(alignment: .top) { if paski { gora.transition(.opacity) } }
        .overlay(alignment: .bottom) { if paski { dol.transition(.opacity) } }
        .statusBarHidden(true)
        .environment(\.colorScheme, .dark)
        .accessibilityAction(.escape) { zamknij() }
        .onChange(of: zdjecia.map(\.id)) { stare, nowe in zachowajZdjecie(stare, nowe) }
    }

    private func przelaczPaski() {
        if bezAnimacji { paski.toggle() } else { withAnimation(.easeInOut(duration: 0.2)) { paski.toggle() } }
    }

    private func idz(_ krok: Int) {
        let nowe = min(max(biezace + krok, 0), zdjecia.count - 1)
        if bezAnimacji { biezace = nowe } else { withAnimation(.easeInOut(duration: 0.3)) { biezace = nowe } }
    }

    private var gora: some View {
        HStack(spacing: 12) {
            if zdjecia.count > 1 {
                Text("\(biezace + 1) / \(zdjecia.count)")
                    .czcionka(15, .semibold).monospacedDigit()
                    .padding(.horizontal, 12).frame(minHeight: 36)
                    .background(Color.black.opacity(0.5), in: Capsule())
                    .accessibilityLabel(licznik(biezace))
            }
            Spacer()
            Button { zamknij() } label: {
                Image(systemName: "xmark").font(.system(size: 17, weight: .bold))
                    .frame(width: 44, height: 44)
                    .background(Color.black.opacity(0.5), in: Circle())
            }
            .accessibilityLabel(Napisy.t("app.close", "Zamknij"))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
        .background(LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

    @ViewBuilder private var dol: some View {
        let podpis = aktualne?.podpis ?? ""
        if !podpis.isEmpty || zdjecia.count > 1 {
            VStack(alignment: .leading, spacing: 10) {
                if !podpis.isEmpty {
                    Text(podpis).czcionka(14).foregroundStyle(.white).lineLimit(5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if zdjecia.count > 1 {
                    HStack {
                        strzalka("chevron.left", NapisyPogody.t("app.photo.previous", "Poprzednie zdjęcie", "Previous photo", "Попереднє фото"),
                                 nieczynna: biezace == 0) { idz(-1) }
                        Spacer()
                        strzalka("chevron.right", NapisyPogody.t("app.photo.next", "Następne zdjęcie", "Next photo", "Наступне фото"),
                                 nieczynna: biezace >= zdjecia.count - 1) { idz(1) }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 28).padding(.bottom, 10)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        }
    }

    private func strzalka(_ ikona: String, _ etykieta: String, nieczynna: Bool, akcja: @escaping () -> Void) -> some View {
        Button(action: akcja) {
            Image(systemName: ikona).font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Color.black.opacity(0.5), in: Circle())
        }
        .disabled(nieczynna)
        .opacity(nieczynna ? 0.35 : 1)
        .accessibilityLabel(etykieta)
    }
}

/// Jedno zdjęcie: wczytanie dużej wersji, potem powiększanie w UIScrollView.
private struct StronaZdjecia: View {
    @EnvironmentObject private var m: Magazyn
    let zdjecie: ZdjeciePelne
    let zamknij: () -> Void
    let stuknij: () -> Void
    @State private var obraz: UIImage?
    @State private var blad = false

    var body: some View {
        ZStack {
            if let obraz {
                PowiekszanyObrazWidok(obraz: obraz, zamknij: zamknij, stuknij: stuknij)
            } else if blad {
                VStack(spacing: 10) {
                    Image(systemName: "photo").font(.system(size: 44))
                    Text(NapisyPogody.t("app.photo.error", "Nie udało się wczytać zdjęcia.", "The photo could not be loaded.", "Не вдалося завантажити фото."))
                        .czcionka(14)
                }
                .foregroundStyle(.white.opacity(0.7))
                .contentShape(Rectangle())
                .onTapGesture { stuknij() }
            } else {
                ProgressView().tint(.white).controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: zdjecie.id) { await wczytaj() }
    }

    private func wczytaj() async {
        guard obraz == nil else { return }
        guard let adres = zdjecie.adres else { blad = true; return }
        do {
            let (dane, _) = try await URLSession.shared.data(from: adres)
            guard let o = UIImage(data: dane) else { blad = true; return }
            // żałoba (wygląd z panelu): zdjęcia w odcieniach szarości, jak w całej aplikacji
            obraz = m.motyw.szarosc ? PowiekszanyObraz.szary(o) : o
        } catch {
            if !Task.isCancelled { blad = true }
        }
    }
}

private struct PowiekszanyObrazWidok: UIViewRepresentable {
    let obraz: UIImage
    let zamknij: () -> Void
    let stuknij: () -> Void

    func makeUIView(context: Context) -> PowiekszanyObraz {
        let widok = PowiekszanyObraz()
        widok.ustaw(obraz)
        return widok
    }

    func updateUIView(_ widok: PowiekszanyObraz, context: Context) {
        widok.ustaw(obraz)
        widok.naZamkniecie = zamknij
        widok.naStukniecie = stuknij
    }
}

/// UIScrollView z obrazem dopasowanym do ekranu: powiększanie dwoma palcami i podwójnym stuknięciem,
/// obraz zawsze na środku, a bez powiększenia przeciągnięcie w dół lub w górę zamyka przeglądarkę.
final class PowiekszanyObraz: UIScrollView, UIScrollViewDelegate {
    private let obrazek = UIImageView()
    private let ciagniecie = UIPanGestureRecognizer()
    private let kierunek = TylkoPionowo()
    private var dopasowany: CGSize = .zero
    var naZamkniecie: (() -> Void)?
    var naStukniecie: (() -> Void)?

    var bezPowiekszenia: Bool { zoomScale <= minimumZoomScale + 0.01 }

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 4
        bouncesZoom = true
        alwaysBounceVertical = false
        alwaysBounceHorizontal = false
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        backgroundColor = .clear
        obrazek.contentMode = .scaleAspectFit
        obrazek.accessibilityIgnoresInvertColors = true
        addSubview(obrazek)

        let dwaRazy = UITapGestureRecognizer(target: self, action: #selector(podwojne(_:)))
        dwaRazy.numberOfTapsRequired = 2
        addGestureRecognizer(dwaRazy)
        let raz = UITapGestureRecognizer(target: self, action: #selector(pojedyncze))
        raz.require(toFail: dwaRazy)
        addGestureRecognizer(raz)

        kierunek.widok = self
        ciagniecie.addTarget(self, action: #selector(ciagnij(_:)))
        ciagniecie.maximumNumberOfTouches = 1
        ciagniecie.delegate = kierunek
        addGestureRecognizer(ciagniecie)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func ustaw(_ o: UIImage) {
        guard obrazek.image !== o else { return }
        obrazek.image = o
        setZoomScale(minimumZoomScale, animated: false)
        dopasowany = .zero
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let o = obrazek.image, bounds.width > 0, bounds.height > 0, o.size.width > 0, o.size.height > 0 else { return }
        if bezPowiekszenia {
            let skala = min(bounds.width / o.size.width, bounds.height / o.size.height)
            let r = CGSize(width: (o.size.width * skala).rounded(), height: (o.size.height * skala).rounded())
            if r != dopasowany {
                dopasowany = r
                obrazek.frame = CGRect(origin: .zero, size: r)
                contentSize = r
            }
        }
        wysrodkuj()
    }

    private func wysrodkuj() {
        let dx = max(0, (bounds.width - contentSize.width) / 2)
        let dy = max(0, (bounds.height - contentSize.height) / 2)
        let nowe = UIEdgeInsets(top: dy, left: dx, bottom: dy, right: dx)
        if contentInset != nowe { contentInset = nowe }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { obrazek }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { wysrodkuj() }

    @objc private func podwojne(_ g: UITapGestureRecognizer) {
        if bezPowiekszenia {
            let p = g.location(in: obrazek)
            let w = bounds.width / 2.5, h = bounds.height / 2.5
            zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: true)
        } else {
            setZoomScale(minimumZoomScale, animated: true)
        }
    }

    @objc private func pojedyncze() { naStukniecie?() }

    @objc private func ciagnij(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self).y
        switch g.state {
        case .changed:
            obrazek.transform = CGAffineTransform(translationX: 0, y: t)
            obrazek.alpha = 1 - min(abs(t) / 600, 0.5)
        case .ended:
            if abs(t) > 140 || abs(g.velocity(in: self).y) > 1000 {
                naZamkniecie?()
            } else {
                wroc()
            }
        case .cancelled, .failed:
            wroc()
        default:
            break
        }
    }

    private func wroc() {
        UIView.animate(withDuration: 0.25) {
            self.obrazek.transform = .identity
            self.obrazek.alpha = 1
        }
    }

    /// Żałoba: odcienie szarości.
    static func szary(_ o: UIImage) -> UIImage {
        guard let wejscie = CIImage(image: o), let filtr = CIFilter(name: "CIColorControls") else { return o }
        filtr.setValue(wejscie, forKey: kCIInputImageKey)
        filtr.setValue(0.0, forKey: kCIInputSaturationKey)
        guard let wynik = filtr.outputImage, let cg = CIContext().createCGImage(wynik, from: wynik.extent) else { return o }
        return UIImage(cgImage: cg, scale: o.scale, orientation: o.imageOrientation)
    }
}

/// Przeciąganie do zamknięcia rusza tylko w pionie i tylko bez powiększenia; w bok zostaje przewijanie zdjęć.
private final class TylkoPionowo: NSObject, UIGestureRecognizerDelegate {
    weak var widok: PowiekszanyObraz?

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let w = widok, w.bezPowiekszenia, let p = g as? UIPanGestureRecognizer else { return false }
        let v = p.velocity(in: w)
        return abs(v.y) > abs(v.x) * 1.4
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith inny: UIGestureRecognizer) -> Bool { true }
}

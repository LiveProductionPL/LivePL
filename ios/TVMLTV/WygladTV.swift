// TVML 2.15 na Apple TV: kolory, czcionka, przyciski z fokusem pilota, obrazy, kod QR, odtwarzacz i lektor.
// Wygląd jak w projekcie w Figmie („TV · Android TV i Apple TV”) i w wersji na Android TV (TvEkrany.kt):
// ciemne tło, Open Sans, złote wyróżnienia, biała ramka na elemencie z fokusem.
import AVFoundation
import AVKit
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText
import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

/// Barwy nocne aplikacji TVML (jak Barwy.noc na Androidzie).
enum BarwyTV {
    static let tlo = Color(hex: 0x0B1220)
    static let karta = Color(hex: 0x131C2E)
    static let tekst = Color(hex: 0xE8ECF4)
    static let slaby = Color(hex: 0xA8B3C8)
    static let ramka = Color(hex: 0x22304A)
    static let zloto = Color(hex: 0xF0B03A)
    static let ciemnyTekst = Color(hex: 0x0B1830)
    static let opad = Color(hex: 0x6FB4F0)
    static let czerwien = Color(hex: 0xE5232B)
    static let przycisk = Color(hex: 0x222B3D)
}

/// Odstęp od lewej i prawej krawędzi ekranu (pole bezpieczne telewizora).
let MARGINES_TV: CGFloat = 96

/// Open Sans (zmienna, jak na tvml.pl i w telefonie) w dokładnie tej wielkości i grubości.
enum CzcionkaTV {
    private static var pamiec: [String: Font] = [:]

    static func os(_ rozmiar: CGFloat, _ grubosc: CGFloat = 400) -> Font {
        let klucz = "\(rozmiar)-\(grubosc)"
        if let f = pamiec[klucz] { return f }
        let opis = UIFontDescriptor(fontAttributes: [
            .family: "Open Sans",
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [0x77676874: grubosc]
        ])
        let f = Font(UIFont(descriptor: opis, size: rozmiar))
        pamiec[klucz] = f
        return f
    }
}

// MARK: - Przyciski i fokus

/// Przycisk bez własnego wyglądu systemu: wygląd z fokusem rysuje treść (czyta isFocused).
struct StylGolyTV: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// Przycisk-pigułka: „Odtwórz”, „Na telefonie”, „Zamknij”. Z fokusem biały z ciemnym napisem.
struct PrzyciskTV: View {
    let napis: String
    var odtworz = false
    let akcja: () -> Void

    var body: some View {
        Button(action: akcja) { TrescPrzyciskuTV(napis: napis, odtworz: odtworz) }
            .buttonStyle(StylGolyTV())
    }
}

private struct TrescPrzyciskuTV: View {
    let napis: String
    let odtworz: Bool
    @Environment(\.isFocused) private var fokus

    var body: some View {
        HStack(spacing: 18) {
            if odtworz { TrojkatTV().fill(fokus ? BarwyTV.ciemnyTekst : Color.white).frame(width: 26, height: 30) }
            Text(napis).font(CzcionkaTV.os(34, 700))
        }
        .foregroundStyle(fokus ? BarwyTV.ciemnyTekst : Color.white)
        .padding(.horizontal, 48)
        .frame(height: 88)
        .background(Capsule().fill(fokus ? Color.white : BarwyTV.przycisk))
        .scaleEffect(fokus ? 1.06 : 1)
        .shadow(color: .black.opacity(fokus ? 0.45 : 0), radius: 16, y: 8)
        .animation(.easeOut(duration: 0.15), value: fokus)
    }
}

/// Trójkąt „odtwórz”.
struct TrojkatTV: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Okrągły znak „odtwórz” w rogu miniatury.
struct ZnakOdtworzTV: View {
    var rozmiar: CGFloat = 52
    var body: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.62))
            TrojkatTV().fill(Color.white).frame(width: rozmiar * 0.3, height: rozmiar * 0.36).offset(x: rozmiar * 0.04)
        }
        .frame(width: rozmiar, height: rozmiar)
    }
}

/// Karta w rzędzie: miniatura 16:9, pod nią tytuł i podpis. Z fokusem miniatura rośnie i dostaje białą ramkę.
struct KartaTV: View {
    let obraz: URL?
    var zapas: URL? = nil
    let tytul: String
    var podpis: String = ""
    var nadpis: String? = nil
    var znaczek: String? = nil
    var odtworz = false
    var szerokosc: CGFloat = 400
    var linie = 2
    let akcja: () -> Void

    var body: some View {
        Button(action: akcja) {
            TrescKartyTV(obraz: obraz, zapas: zapas, tytul: tytul, podpis: podpis, nadpis: nadpis, znaczek: znaczek,
                         odtworz: odtworz, szerokosc: szerokosc, linie: linie)
        }
        .buttonStyle(StylGolyTV())
    }
}

private struct TrescKartyTV: View {
    let obraz: URL?
    let zapas: URL?
    let tytul: String
    let podpis: String
    let nadpis: String?
    let znaczek: String?
    let odtworz: Bool
    let szerokosc: CGFloat
    let linie: Int
    @Environment(\.isFocused) private var fokus

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ObrazTV(adres: obraz, zapas: zapas)
                .frame(width: szerokosc, height: szerokosc * 9 / 16)
                .overlay(alignment: .bottomLeading) {
                    if odtworz { ZnakOdtworzTV().padding(16) }
                }
                .overlay(alignment: .topLeading) {
                    if let znaczek {
                        Text(znaczek.uppercased())
                            .font(CzcionkaTV.os(20, 700)).tracking(1.2)
                            .foregroundStyle(BarwyTV.ciemnyTekst)
                            .padding(.horizontal, 12).padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(BarwyTV.zloto))
                            .padding(16)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white, lineWidth: fokus ? 5 : 0))
                .scaleEffect(fokus ? 1.06 : 1)
                .shadow(color: .black.opacity(fokus ? 0.55 : 0), radius: 22, y: 12)
                .zIndex(1)
            if let nadpis, !nadpis.isEmpty {
                Text(nadpis.uppercased())
                    .font(CzcionkaTV.os(22, 700)).tracking(1.3)
                    .foregroundStyle(BarwyTV.zloto)
                    .lineLimit(1)
                    .padding(.top, fokus ? 26 : 18)
            }
            Text(tytul)
                .font(CzcionkaTV.os(28, 600))
                .foregroundStyle(fokus ? Color.white : BarwyTV.tekst)
                .lineLimit(linie)
                .lineSpacing(4)
                .multilineTextAlignment(.leading)
                .padding(.top, (nadpis ?? "").isEmpty ? (fokus ? 26 : 18) : 6)
            if !podpis.isEmpty {
                Text(podpis)
                    .font(CzcionkaTV.os(24))
                    .foregroundStyle(BarwyTV.slaby)
                    .lineLimit(1)
                    .padding(.top, 6)
            }
        }
        .frame(width: szerokosc, alignment: .leading)
        .animation(.easeOut(duration: 0.15), value: fokus)
    }
}

/// Karta z dowolną treścią (pogoda): ciemne tło, z fokusem biała ramka.
struct KartaTrescTV<Tresc: View>: View {
    var szerokosc: CGFloat? = nil
    var wysokosc: CGFloat? = 336
    var tlo: Color = BarwyTV.karta
    let akcja: () -> Void
    @ViewBuilder let tresc: () -> Tresc

    var body: some View {
        Button(action: akcja) {
            RamkaKartyTV(szerokosc: szerokosc, wysokosc: wysokosc, tlo: tlo, tresc: tresc)
        }
        .buttonStyle(StylGolyTV())
    }
}

private struct RamkaKartyTV<Tresc: View>: View {
    let szerokosc: CGFloat?
    let wysokosc: CGFloat?
    let tlo: Color
    let tresc: () -> Tresc
    @Environment(\.isFocused) private var fokus

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { tresc() }
            .padding(.horizontal, 36).padding(.vertical, 30)
            .frame(width: szerokosc, height: wysokosc, alignment: .topLeading)
            // bez podanej szerokości karta zajmuje całą kolumnę (zakładka Pogoda)
            .frame(maxWidth: szerokosc == nil ? .infinity : nil, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 22).fill(tlo))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(fokus ? Color.white : BarwyTV.ramka, lineWidth: fokus ? 5 : 2))
            .scaleEffect(fokus ? 1.03 : 1)
            .shadow(color: .black.opacity(fokus ? 0.5 : 0), radius: 20, y: 10)
            .animation(.easeOut(duration: 0.15), value: fokus)
    }
}

/// Rząd kart z tytułem: przewijany w poziomie, fokus wraca do ostatnio wybranej karty.
struct RzadTV<Tresc: View>: View {
    let tytul: String
    var podtytul: String? = nil
    @ViewBuilder let tresc: () -> Tresc

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                Text(tytul).font(CzcionkaTV.os(38, 700)).foregroundStyle(BarwyTV.tekst)
                if let podtytul { Text(podtytul).font(CzcionkaTV.os(28)).foregroundStyle(BarwyTV.slaby) }
            }
            .padding(.horizontal, MARGINES_TV)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 40) { tresc() }
                    .padding(.horizontal, MARGINES_TV)
                    .padding(.vertical, 26)
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }
}

// MARK: - Obrazy

/// Obrazy z tvml.pl i YouTube w pamięci na czas działania aplikacji.
@MainActor
final class PamiecObrazowTV {
    static let wspolna = PamiecObrazowTV()
    private let pamiec = NSCache<NSURL, UIImage>()
    init() { pamiec.countLimit = 160 }
    func obraz(_ u: URL) -> UIImage? { pamiec.object(forKey: u as NSURL) }
    func zapisz(_ o: UIImage, _ u: URL) { pamiec.setObject(o, forKey: u as NSURL) }
}

enum PobieranieObrazuTV {
    /// Tylko odpowiedź 200 (YouTube na brak maxresdefault zwraca 404 z szarym obrazkiem).
    static func pobierz(_ u: URL) async -> UIImage? {
        var z = URLRequest(url: u, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 20)
        z.setValue(SiecTV.agent, forHTTPHeaderField: "User-Agent")
        guard let (dane, odp) = try? await URLSession.shared.data(for: z),
              (odp as? HTTPURLResponse)?.statusCode == 200,
              let obraz = UIImage(data: dane) else { return nil }
        return obraz.preparingForDisplay() ?? obraz
    }
}

/// Obraz wypełniający ramkę (przycięty), a do czasu pobrania ciemne tło karty. Przy błędzie próbuje zapasowego adresu.
struct ObrazTV: View {
    let adres: URL?
    var zapas: URL? = nil
    @State private var obraz: UIImage?

    var body: some View {
        BarwyTV.karta
            .overlay {
                if let obraz {
                    Image(uiImage: obraz).resizable().scaledToFill()
                }
            }
            .clipped()
            .task(id: adres) { await wczytaj() }
    }

    private func wczytaj() async {
        for u in [adres, zapas].compactMap({ $0 }) {
            if let o = PamiecObrazowTV.wspolna.obraz(u) { obraz = o; return }
            if let o = await PobieranieObrazuTV.pobierz(u) {
                PamiecObrazowTV.wspolna.zapisz(o, u)
                obraz = o
                return
            }
            if Task.isCancelled { return }
        }
    }
}

/// Ikona pogody z zestawu strony tvml.pl (WeatherIcons, ten sam co w telefonie i widżetach).
struct IkonaPogodyTV: View {
    let stan: String
    let noc: Bool
    var rozmiar: CGFloat = 60

    var body: some View {
        Image(IkonyPogodyStrony.nazwa(stan.isEmpty ? "cloudy" : stan, noc: noc))
            .resizable()
            .scaledToFit()
            .frame(width: rozmiar, height: rozmiar)
            .accessibilityHidden(true)
    }
}

// MARK: - Kod QR

enum KodQrTV {
    static func obraz(_ tekst: String) -> CGImage? {
        let filtr = CIFilter.qrCodeGenerator()
        filtr.message = Data(tekst.utf8)
        filtr.correctionLevel = "M"
        guard let wynik = filtr.outputImage else { return nil }
        let duzy = wynik.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        return CIContext().createCGImage(duzy, from: duzy.extent)
    }
}

struct ObrazQrTV: View {
    let tekst: String
    var body: some View {
        if let cg = KodQrTV.obraz(tekst) {
            Image(decorative: cg, scale: 1)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .accessibilityLabel("Kod QR")
        } else {
            Color.white
        }
    }
}

// MARK: - Odtwarzacz i lektor

/// Pliki mp4 z tvml.pl („Tydzień w regionie”, prognozy Kasi) w systemowym odtwarzaczu Apple TV (pilot, napisy, Menu zamyka).
@MainActor
enum OdtwarzaczTV {
    static func odtworz(_ adres: URL, tytul: String) {
        let element = AVPlayerItem(url: adres)
        let t = AVMutableMetadataItem()
        t.identifier = .commonIdentifierTitle
        t.value = tytul as NSString
        t.extendedLanguageTag = "und"
        element.externalMetadata = [t]
        let gracz = AVPlayer(playerItem: element)
        let ekran = AVPlayerViewController()
        ekran.player = gracz
        guard let okno = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
              var gora = okno.rootViewController else { return }
        while let wyzej = gora.presentedViewController { gora = wyzej }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        gora.present(ekran, animated: true) { gracz.play() }
    }
}

/// „Posłuchaj”: artykuł czytany polskim głosem systemu.
@MainActor
final class LektorTV: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var mowi = false
    private let syntezator = AVSpeechSynthesizer()
    /// Bez polskiego głosu w systemie „Posłuchaj” się nie pokazuje (obcy głos czytałby polski tekst).
    static var dostepny: Bool { AVSpeechSynthesisVoice(language: "pl-PL") != nil }

    override init() {
        super.init()
        syntezator.delegate = self
    }

    func przelacz(_ tekst: String) {
        if mowi { zatrzymaj(); return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        let w = AVSpeechUtterance(string: tekst)
        w.voice = AVSpeechSynthesisVoice(language: "pl-PL")
        syntezator.speak(w)
        mowi = true
    }

    func zatrzymaj() {
        syntezator.stopSpeaking(at: .immediate)
        mowi = false
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.mowi = false }
    }
}

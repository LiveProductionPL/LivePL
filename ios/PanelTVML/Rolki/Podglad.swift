// Natywne Studio Rolek — podgląd montażu na żywo. Każdą klatkę składa własny kompozytor (Core Image), więc w podglądzie
// widać to samo co w gotowym filmie: kadr (z rozmytym tłem przy „dopasuj”), lustro, ruch kamery, filtr koloru,
// przejścia między klipami i zdjęcia. Klipy leżą na przemian na dwóch ścieżkach (A/B), żeby w czasie przejścia
// kompozytor miał obie klatki naraz. Napisy rysuje SwiftUI nad odtwarzaczem. Gotowy film i tak składa serwer (ffmpeg).
import AVFoundation
import CoreImage
import SwiftUI
import UIKit

/// Jak narysować jeden klip (wszystko policzone z góry — kompozytor działa w tle).
struct WarstwaKlipu {
    var trackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid
    var zdjecie: CIImage?
    var orientacja: CGImagePropertyOrientation = .up
    var start: Double
    var dl: Double
    var macierz: Filtry.Macierz?
    var dopasuj: Bool
    var lustro: Bool
    var ruch: String
    var zoom: Double = 1
    var kx: Double = 0
    var ky: Double = 0
}

final class InstrukcjaPodgladu: NSObject, AVVideoCompositionInstructionProtocol {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    /// a — klip, który się kończy (tylko w czasie przejścia), b — klip bieżący.
    let a: WarstwaKlipu?
    let b: WarstwaKlipu?
    let przejscie: String
    let przStart: Double
    let przDl: Double

    init(zakres: CMTimeRange, a: WarstwaKlipu?, b: WarstwaKlipu?, przejscie: String = "brak", przStart: Double = 0, przDl: Double = 0) {
        timeRange = zakres
        self.a = a; self.b = b
        self.przejscie = przejscie; self.przStart = przStart; self.przDl = przDl
        let ids = [a, b].compactMap { $0?.trackID }.filter { $0 != kCMPersistentTrackID_Invalid }
        requiredSourceTrackIDs = ids.isEmpty ? nil : Array(Set(ids)).map { NSNumber(value: $0) as NSValue }
        super.init()
    }
}

final class KompozytorPodgladu: NSObject, AVVideoCompositing {
    var sourcePixelBufferAttributes: [String: any Sendable]? {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    }
    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    }
    private let kontekst = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, .cacheIntermediates: false])
    private let kolejka = DispatchQueue(label: "pl.tvml.panel.podglad")
    private let srgb = CGColorSpace(name: CGColorSpace.sRGB)

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}
    func cancelAllPendingVideoCompositionRequests() {}

    func startRequest(_ r: AVAsynchronousVideoCompositionRequest) {
        kolejka.async { [self] in
            autoreleasepool {
                guard let ins = r.videoCompositionInstruction as? InstrukcjaPodgladu, let wyj = r.renderContext.newPixelBuffer() else {
                    r.finish(with: NSError(domain: "PodgladRolki", code: 1)); return
                }
                let R = r.renderContext.size
                let obraz = Klatka.zloz(ins, t: r.compositionTime.seconds, R: R) { r.sourceFrame(byTrackID: $0) }
                kontekst.render(obraz, to: wyj, bounds: CGRect(origin: .zero, size: R), colorSpace: srgb)
                r.finish(withComposedVideoFrame: wyj)
            }
        }
    }
}

/// Składanie jednej klatki (Core Image ma oś Y w górę — przesunięcia „w dół” z CSS są tu ujemne).
enum Klatka {
    static func zloz(_ ins: InstrukcjaPodgladu, t: Double, R: CGSize, zrodlo: (CMPersistentTrackID) -> CVPixelBuffer?) -> CIImage {
        let rama = CGRect(origin: .zero, size: R)
        let czern = CIImage(color: .black).cropped(to: rama)
        let B = ins.b.flatMap { warstwa($0, t: t, R: R, zrodlo: zrodlo) } ?? czern
        guard ins.przejscie != "brak", ins.przDl > 0, let wa = ins.a else { return B.composited(over: czern) }
        let A = warstwa(wa, t: t, R: R, zrodlo: zrodlo) ?? czern
        let q = max(0, min(1, (t - ins.przStart) / ins.przDl))
        let s = CGFloat(q < 0.5 ? 2 * q * q : 1 - pow(-2 * q + 2, 2) / 2)
        let W = R.width, H = R.height
        let wynik: CIImage
        switch ins.przejscie {
        case "przesun": wynik = przes(B, 0, -(1 - s) * H).composited(over: przes(A, 0, s * H))
        case "wjazd_g": wynik = przes(B, 0, (1 - s) * H).composited(over: przes(A, 0, -s * H))
        case "wygladz", "wjazd_p": wynik = przes(B, (1 - s) * W, 0).composited(over: przes(A, -s * W, 0))
        case "zoom": wynik = alfa(skaluj(A, 1 + s * 0.8, 1 + s * 0.8, R), 1 - Double(s)).composited(over: B)
        case "blysk", "ciemnosc":
            let blysk = CIImage(color: ins.przejscie == "blysk" ? .white : .black).cropped(to: rama)
            wynik = alfa(blysk, 1 - abs(2 * q - 1)).composited(over: q < 0.5 ? A : B)
        case "kolo": wynik = maskuj(B, na: A, kolo(R, s * 0.75))
        case "kolo_zam": wynik = maskuj(A, na: B, kolo(R, (1 - s) * 0.75))
        case "piksele", "rozmycie":
            wynik = alfa(rozmyj(B, (1 - q) * 0.045 * Double(W), rama), q).composited(over: rozmyj(A, q * 0.045 * Double(W), rama))
        case "zaslona_l": wynik = maskuj(B, na: A, prost(CGRect(x: (1 - s) * W, y: 0, width: s * W, height: H), R))
        case "zaslona_g": wynik = maskuj(B, na: A, prost(CGRect(x: 0, y: 0, width: W, height: s * H), R))
        case "okno": wynik = maskuj(B, na: A, prost(CGRect(x: (1 - s) * W / 2, y: (1 - s) * H / 2, width: s * W, height: s * H), R))
        case "drzwi": wynik = maskuj(B, na: A, prost(CGRect(x: (1 - s) * W / 2, y: 0, width: s * W, height: H), R))
        case "paski":
            var m = CIImage.empty()
            for j in 0..<10 { m = CIImage(color: .white).cropped(to: CGRect(x: CGFloat(j) * W / 10, y: 0, width: s * W / 10, height: H)).composited(over: m) }
            wynik = maskuj(B, na: A, m.composited(over: CIImage(color: .black).cropped(to: rama)))
        case "skos": wynik = maskuj(B, na: A, rysowana(R) { c, w, h in
            c.move(to: .zero); c.addLine(to: CGPoint(x: 2 * s * w, y: 0)); c.addLine(to: CGPoint(x: 0, y: 2 * s * h)); c.closePath(); c.fillPath() })
        case "radar": wynik = maskuj(B, na: A, rysowana(R) { c, w, h in
            let o = CGPoint(x: w / 2, y: h / 2), r = hypot(w, h)
            c.move(to: o); c.addArc(center: o, radius: r, startAngle: -.pi / 2, endAngle: -.pi / 2 + s * 2 * .pi, clockwise: false); c.closePath(); c.fillPath() })
        case "sciskanie": wynik = skaluj(A, 1 - s, 1, R).composited(over: B)
        default: wynik = alfa(B, q).composited(over: A)
        }
        return wynik.cropped(to: rama).composited(over: czern)
    }

    /// Jeden klip: źródło → kadr (wypełnij / dopasuj z rozmytym tłem) → ruch kamery → filtr.
    static func warstwa(_ w: WarstwaKlipu, t: Double, R: CGSize, zrodlo: (CMPersistentTrackID) -> CVPixelBuffer?) -> CIImage? {
        var src: CIImage
        if let z = w.zdjecie { src = z }
        else if w.trackID != kCMPersistentTrackID_Invalid, let pb = zrodlo(w.trackID) { src = CIImage(cvPixelBuffer: pb).oriented(w.orientacja) }
        else { return nil }
        src = src.transformed(by: CGAffineTransform(translationX: -src.extent.minX, y: -src.extent.minY))
        let sz = src.extent.size
        guard sz.width > 0, sz.height > 0 else { return nil }
        if w.lustro { src = src.transformed(by: CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -sz.width, y: 0)) }
        let rama = CGRect(origin: .zero, size: R)
        let wyp = max(R.width / sz.width, R.height / sz.height)
        func wysrodkuj(_ i: CIImage, _ k: CGFloat, w: CGFloat, h: CGFloat) -> CIImage {
            i.transformed(by: CGAffineTransform(scaleX: k, y: k)).transformed(by: CGAffineTransform(translationX: (w - sz.width * k) / 2, y: (h - sz.height * k) / 2))
        }
        var obraz: CIImage
        if w.dopasuj {
            let s = min(R.width / sz.width, R.height / sz.height)
            // tło jak na serwerze: wypełnienie w 1/8 rozdzielczości, rozmyte, przyciemnione
            let tlo = wysrodkuj(src, wyp / 8, w: R.width / 8, h: R.height / 8).clampedToExtent()
                .applyingGaussianBlur(sigma: 3).cropped(to: CGRect(x: 0, y: 0, width: R.width / 8, height: R.height / 8))
                .transformed(by: CGAffineTransform(scaleX: 8, y: 8))
                .applyingFilter("CIColorControls", parameters: ["inputBrightness": -0.09, "inputSaturation": 1.1])
            obraz = wysrodkuj(src, s, w: R.width, h: R.height).composited(over: tlo)
        } else {
            // Jak na serwerze: wypełnienie × powiększenie, wycinek przesunięty (kx, ky: -1…1; ky>0 — niżej).
            let k = wyp * CGFloat(max(1, w.zoom))
            let ox = sz.width * k - R.width, oy = sz.height * k - R.height
            obraz = src.transformed(by: CGAffineTransform(scaleX: k, y: k))
                .transformed(by: CGAffineTransform(translationX: -ox * (0.5 + CGFloat(w.kx) / 2), y: -oy * (0.5 - CGFloat(w.ky) / 2)))
        }
        obraz = obraz.cropped(to: rama)
        let p = CGFloat(max(0, min(1, (t - w.start) / max(0.1, w.dl))))
        switch w.ruch {
        case "najazd": obraz = skaluj(obraz, 1 + 0.12 * p, 1 + 0.12 * p, R)
        case "odjazd": obraz = skaluj(obraz, 1.12 - 0.12 * p, 1.12 - 0.12 * p, R)
        case "panorama":
            obraz = obraz.transformed(by: CGAffineTransform(scaleX: 1.16, y: 1.16))
                .transformed(by: CGAffineTransform(translationX: -0.16 * R.width * p, y: -0.08 * R.height))
        default: break
        }
        obraz = obraz.cropped(to: rama)
        if let m = w.macierz { obraz = Filtry.nalozMacierz(obraz, m) }
        return obraz
    }

    static func przes(_ i: CIImage, _ x: CGFloat, _ y: CGFloat) -> CIImage { i.transformed(by: CGAffineTransform(translationX: x, y: y)) }

    static func skaluj(_ i: CIImage, _ sx: CGFloat, _ sy: CGFloat, _ R: CGSize) -> CIImage {
        i.transformed(by: CGAffineTransform(translationX: -R.width / 2, y: -R.height / 2))
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .transformed(by: CGAffineTransform(translationX: R.width / 2, y: R.height / 2))
    }

    static func alfa(_ i: CIImage, _ a: Double) -> CIImage {
        i.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(max(0, min(1, a))))])
    }

    static func rozmyj(_ i: CIImage, _ r: Double, _ rama: CGRect) -> CIImage {
        r < 0.5 ? i : i.clampedToExtent().applyingGaussianBlur(sigma: r / 2).cropped(to: rama)
    }

    static func maskuj(_ gora: CIImage, na dol: CIImage, _ maska: CIImage) -> CIImage {
        gora.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: dol, kCIInputMaskImageKey: maska])
    }

    static func prost(_ r: CGRect, _ R: CGSize) -> CIImage {
        CIImage(color: .white).cropped(to: r).composited(over: CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: R)))
    }

    /// Koło na środku; promień jako ułamek przekątnej/√2 (jak circle(%) w CSS).
    static func kolo(_ R: CGSize, _ u: CGFloat) -> CIImage {
        let r = max(0.5, u * sqrt((R.width * R.width + R.height * R.height) / 2))
        return CIFilter(name: "CIRadialGradient", parameters: [
            "inputCenter": CIVector(x: R.width / 2, y: R.height / 2), "inputRadius0": r, "inputRadius1": r + 1.5,
            "inputColor0": CIColor.white, "inputColor1": CIColor.black,
        ])!.outputImage!.cropped(to: CGRect(origin: .zero, size: R))
    }

    /// Maska rysowana w małej rozdzielczości (współrzędne jak w CSS: (0,0) w lewym górnym rogu).
    static func rysowana(_ R: CGSize, _ rysuj: (CGContext, CGFloat, CGFloat) -> Void) -> CIImage {
        let w = 180, h = max(1, Int(180 * R.height / R.width))
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return CIImage(color: .white) }
        c.setFillColor(gray: 0, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1)
        c.setFillColor(gray: 1, alpha: 1)
        rysuj(c, CGFloat(w), CGFloat(h))
        guard let cg = c.makeImage() else { return CIImage(color: .white) }
        return CIImage(cgImage: cg).transformed(by: CGAffineTransform(scaleX: R.width / CGFloat(w), y: R.height / CGFloat(h)))
    }
}

enum Podglad {
    /// Raz wczytane nagrania (ścieżki, obrót, długość) — kolejne przebudowy podglądu nie ściągają ich od nowa.
    private static let zasoby = NSCache<NSURL, AVURLAsset>()
    private static let zdjecia = NSCache<NSString, CIImage>()

    static func asset(_ url: URL) -> AVURLAsset {
        if let a = zasoby.object(forKey: url as NSURL) { return a }
        let a = AVURLAsset(url: url)
        zasoby.setObject(a, forKey: url as NSURL)
        return a
    }

    /// Zdjęcie do podglądu: obrócone jak trzeba, najwyżej 1440 px.
    static func zdjecie(_ m: Media) async -> CIImage? {
        if let z = zdjecia.object(forKey: m.id as NSString) { return z }
        guard let url = m.url else { return nil }
        let dane: Data? = url.isFileURL ? try? Data(contentsOf: url) : (try? await URLSession.shared.data(from: url))?.0
        guard let d = dane, let ui = UIImage(data: d), ui.size.width > 0, ui.size.height > 0 else { return nil }
        let k = min(1, 1440 / max(ui.size.width, ui.size.height))
        let rozm = CGSize(width: (ui.size.width * k).rounded(), height: (ui.size.height * k).rounded())
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        let gotowe = UIGraphicsImageRenderer(size: rozm, format: f).image { _ in ui.draw(in: CGRect(origin: .zero, size: rozm)) }
        guard let cg = gotowe.cgImage else { return nil }
        let z = CIImage(cgImage: cg)
        zdjecia.setObject(z, forKey: m.id as NSString)
        return z
    }

    static func orientacja(_ t: CGAffineTransform) -> CGImagePropertyOrientation {
        if t.a == 0 && t.b == 1 && t.c == -1 && t.d == 0 { return .right }
        if t.a == 0 && t.b == -1 && t.c == 1 && t.d == 0 { return .left }
        if t.a == -1 && t.d == -1 { return .down }
        return .up
    }

    static func zbuduj(_ p: Projekt, media: [String: Media]) async -> AVPlayerItem? {
        guard !p.klipy.isEmpty else { return nil }
        let komp = AVMutableComposition()
        var sciezki: [(AVMutableCompositionTrack, AVMutableCompositionTrack)] = []
        for _ in 0..<2 {
            guard let v = komp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
                  let a = komp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
            sciezki.append((v, a))
        }
        let skala: CMTimeScale = 600
        func ct(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: skala) }
        /// Dosuwa ścieżkę pustym miejscem do chwili t (klipy wstawiamy z przerwami na drugiej ścieżce).
        func dosun(_ s: AVMutableCompositionTrack, _ t: CMTime) {
            let koniec = s.timeRange.end.isValid ? s.timeRange.end : .zero
            if t > koniec { s.insertEmptyTimeRange(CMTimeRange(start: koniec, end: t)) }
        }
        let starty = p.poczatki, calosc = p.calosc
        var glosy = sciezki.map { AVMutableAudioMixInputParameters(track: $0.1) }
        var warstwy: [WarstwaKlipu?] = []

        for (i, k) in p.klipy.enumerated() {
            let (tv, ta) = sciezki[i % 2]
            let start = starty[i], dl = k.dlugosc
            var w: WarstwaKlipu?
            let opis = WarstwaKlipu(start: start, dl: dl, macierz: Filtry.macierz(k.filtr),
                                    dopasuj: k.kadr == "dopasuj", lustro: k.lustro, ruch: k.ruch,
                                    zoom: k.zoom, kx: k.kx, ky: k.ky)
            if let m = media[k.m] {
                if m.typ == "wideo", let url = m.url {
                    let zasob = asset(url)
                    if let src = try? await zasob.loadTracks(withMediaType: .video).first {
                        let zrodlo = CMTimeRange(start: ct(k.od), duration: ct(dl * max(0.25, k.tempo)))
                        dosun(tv, ct(start)); dosun(ta, ct(start))
                        do {
                            try tv.insertTimeRange(zrodlo, of: src, at: ct(start))
                            var zDzwiekiem = false
                            if let sa = try? await zasob.loadTracks(withMediaType: .audio).first {
                                zDzwiekiem = (try? ta.insertTimeRange(zrodlo, of: sa, at: ct(start))) != nil
                            }
                            if abs(k.tempo - 1) > 0.01 {
                                tv.scaleTimeRange(CMTimeRange(start: ct(start), duration: zrodlo.duration), toDuration: ct(dl))
                                if zDzwiekiem { ta.scaleTimeRange(CMTimeRange(start: ct(start), duration: zrodlo.duration), toDuration: ct(dl)) }
                            }
                            var x = opis
                            x.trackID = tv.trackID
                            x.orientacja = orientacja((try? await src.load(.preferredTransform)) ?? .identity)
                            w = x
                            // Głośność na cały odcinek klipu (rampa o stałej wartości — pewniejsza niż sam punkt startu).
                            glosy[i % 2].setVolumeRamp(fromStartVolume: Float(k.glos), toEndVolume: Float(k.glos),
                                                       timeRange: CMTimeRange(start: ct(start), duration: ct(dl)))
                        } catch {}
                    }
                } else if m.typ == "obraz", let z = await zdjecie(m) {
                    var x = opis
                    x.zdjecie = z
                    w = x
                }
            }
            warstwy.append(w)
        }
        for (v, a) in sciezki { dosun(v, ct(calosc)); dosun(a, ct(calosc)) }
        let dlugosc = komp.duration
        guard dlugosc > .zero else { return nil }

        // Instrukcje: na zmianę „sam klip” i „przejście” (oba klipy) — ciągiem, bez dziur, do końca kompozycji.
        var instrukcje: [InstrukcjaPodgladu] = []
        var kursor = CMTime.zero
        func dodaj(_ do_: Double, _ a: WarstwaKlipu?, _ b: WarstwaKlipu?, _ prz: String = "brak", _ ps: Double = 0, _ pd: Double = 0) {
            let koniec = min(ct(do_), dlugosc)
            guard koniec > kursor else { return }
            instrukcje.append(InstrukcjaPodgladu(zakres: CMTimeRange(start: kursor, end: koniec), a: a, b: b, przejscie: prz, przStart: ps, przDl: pd))
            kursor = koniec
        }
        for i in p.klipy.indices {
            let tOut = i + 1 < p.klipy.count ? p.przejscieDl(i + 1) : 0
            dodaj(starty[i] + p.klipy[i].dlugosc - tOut, nil, warstwy[i])
            if tOut > 0 { dodaj(starty[i + 1] + tOut, warstwy[i], warstwy[i + 1], p.klipy[i].przejscie, starty[i + 1], tOut) }
        }
        if kursor < dlugosc, let ost = instrukcje.popLast() {
            instrukcje.append(InstrukcjaPodgladu(zakres: CMTimeRange(start: ost.timeRange.start, end: dlugosc), a: ost.a, b: ost.b,
                                                 przejscie: ost.przejscie, przStart: ost.przStart, przDl: ost.przDl))
        }

        // Muzyka pod całą rolką
        if !p.muzyka.m.isEmpty, let mm = media[p.muzyka.m], let url = mm.url,
           let ta = try? await Podglad.asset(url).loadTracks(withMediaType: .audio).first,
           let tm = komp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let cala = (try? await ta.load(.timeRange).duration) ?? .zero
            let od = ct(p.muzyka.od)
            let ile = CMTimeMinimum(dlugosc, cala - od)
            if ile > .zero {
                try? tm.insertTimeRange(CMTimeRange(start: od, duration: ile), of: ta, at: .zero)
                let pm = AVMutableAudioMixInputParameters(track: tm)
                pm.setVolume(Float(p.muzyka.glos), at: .zero)
                glosy.append(pm)
            }
        }

        // Dodatkowe dźwięki (lektor, druga muzyka) w swoich miejscach na osi.
        for d in p.dzwieki {
            guard let md = media[d.m], let url = md.url, d.at < dlugosc.seconds,
                  let sa = try? await Podglad.asset(url).loadTracks(withMediaType: .audio).first,
                  let td = komp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            let cala = (try? await sa.load(.timeRange).duration) ?? .zero
            let ile = CMTimeMinimum(CMTimeMinimum(ct(d.dlugosc), cala - ct(d.od)), dlugosc - ct(d.at))
            guard ile > .zero else { continue }
            try? td.insertTimeRange(CMTimeRange(start: ct(d.od), duration: ile), of: sa, at: ct(d.at))
            let pd = AVMutableAudioMixInputParameters(track: td)
            pd.setVolume(Float(d.glos), at: .zero)
            glosy.append(pd)
        }

        let R = p.rozmiar
        let vk = AVMutableVideoComposition()
        vk.customVideoCompositorClass = KompozytorPodgladu.self
        vk.renderSize = CGSize(width: (R.width * 2 / 3).rounded(), height: (R.height * 2 / 3).rounded())   // podgląd nie musi mieć pełnego 1080p
        vk.frameDuration = CMTime(value: 1, timescale: 30)
        vk.instructions = instrukcje
        let mix = AVMutableAudioMix()
        mix.inputParameters = glosy
        let el = AVPlayerItem(asset: komp)
        el.videoComposition = vk
        el.audioMix = mix
        return el
    }
}

/// Fala dźwięku na oś czasu: 20 szczytów na sekundę (0…1). Plik z telefonu — liczona na miejscu; z serwera — op „fala”.
@MainActor
final class Fale: ObservableObject {
    @Published private(set) var fale: [String: [Float]] = [:]
    private var trwa: Set<String> = []
    var api: RolkiAPI?
    var rolka = ""

    func fala(_ m: Media) -> [Float]? {
        if let f = fale[m.id] { return f }
        guard m.typ != "obraz", !trwa.contains(m.id) else { return nil }
        trwa.insert(m.id)
        let lokalny = m.lokalny, mid = m.id, api = api, rolka = rolka
        Task {
            var f: [Float]?
            if let l = lokalny { f = await Fale.czytaj(l) }
            if f == nil, let api { f = await api.fala(rolka, mid) }
            if let f, !f.isEmpty { fale[mid] = f; trwa.remove(mid); return }
            // serwer liczy falę w ciągu minuty po wgraniu — spróbujemy później
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            trwa.remove(mid)
            objectWillChange.send()
        }
        return nil
    }

    nonisolated static func czytaj(_ url: URL) async -> [Float]? {
        let asset = AVURLAsset(url: url)
        guard let tr = try? await asset.loadTracks(withMediaType: .audio).first, let r = try? AVAssetReader(asset: asset) else { return nil }
        let out = AVAssetReaderTrackOutput(track: tr, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 8000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        guard r.canAdd(out) else { return nil }
        r.add(out)
        guard r.startReading() else { return nil }
        var wynik: [Float] = []
        var szczyt: Int32 = 0, n = 0
        while let sb = out.copyNextSampleBuffer() {
            guard let bb = CMSampleBufferGetDataBuffer(sb) else { continue }
            let dl = CMBlockBufferGetDataLength(bb)
            var dane = Data(count: dl)
            dane.withUnsafeMutableBytes { b in _ = CMBlockBufferCopyDataBytes(bb, atOffset: 0, dataLength: dl, destination: b.baseAddress!) }
            dane.withUnsafeBytes { b in
                for s in b.bindMemory(to: Int16.self) {
                    let a = abs(Int32(s))
                    if a > szczyt { szczyt = a }
                    n += 1
                    if n == 400 { wynik.append(min(1, sqrtf(Float(szczyt) / 32768))); szczyt = 0; n = 0 }
                }
            }
        }
        return wynik.isEmpty ? nil : wynik
    }
}

/// Słupki fali dźwięku dla wycinka od–do (s) pliku.
struct FalaWidok: View {
    let szczyty: [Float]
    let od: Double
    let koniec: Double
    var kolor: Color = .white.opacity(0.8)

    var body: some View {
        Canvas { c, s in
            let a = max(0, Int(od * 20)), b = min(szczyty.count, Int((koniec * 20).rounded(.up)))
            guard b > a, s.width > 0 else { return }
            let n = b - a
            let krok = max(1, Int((Double(n) / Double(max(1, s.width / 2.5))).rounded(.up)))
            let dx = s.width / CGFloat(n) * CGFloat(krok)
            var p = Path()
            var x: CGFloat = 0, i = a
            while i < b {
                let v = szczyty[i..<min(b, i + krok)].max() ?? 0
                let h = max(1, CGFloat(v) * s.height)
                p.addRect(CGRect(x: x, y: (s.height - h) / 2, width: max(1, dx - 1), height: h))
                x += dx; i += krok
            }
            c.fill(p, with: .color(kolor))
        }
    }
}

/// Miniatury klatek na oś czasu (pamięć podręczna w RAM).
@MainActor
final class Miniatury: ObservableObject {
    @Published private(set) var obrazy: [String: UIImage] = [:]
    private var trwa: Set<String> = []

    func klucz(_ mid: String, _ t: Double) -> String { "\(mid)@\(Int(t * 2))" }

    /// Zdjęcie w jakości do podglądu (do 1080 px), nie miniatura z osi.
    func pelny(_ m: Media) -> UIImage? {
        let k = m.id + "@pelny"
        if let o = obrazy[k] { return o }
        guard !trwa.contains(k), let url = m.url else { return nil }
        trwa.insert(k)
        Task {
            let dane: Data? = url.isFileURL ? try? Data(contentsOf: url) : (try? await URLSession.shared.data(from: url))?.0
            if let d = dane, let o = UIImage(data: d) {
                obrazy[k] = o.preparingThumbnail(of: CGSize(width: 1080, height: 1080)) ?? o
            }
            trwa.remove(k)
        }
        return nil
    }

    func obraz(_ m: Media, _ t: Double) -> UIImage? {
        let k = klucz(m.id, t)
        if let o = obrazy[k] { return o }
        guard !trwa.contains(k), let url = m.url else { return nil }
        trwa.insert(k)
        Task {
            if m.typ == "obraz" {
                let dane: Data? = url.isFileURL ? try? Data(contentsOf: url) : (try? await URLSession.shared.data(from: url))?.0
                if let d = dane, let o = UIImage(data: d) {
                    obrazy[k] = o.preparingThumbnail(of: CGSize(width: 160, height: 160)) ?? o
                }
            } else {
                let g = AVAssetImageGenerator(asset: Podglad.asset(url))
                g.appliesPreferredTrackTransform = true
                g.maximumSize = CGSize(width: 160, height: 160)
                g.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
                g.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
                if let (cg, _) = try? await g.image(at: CMTime(seconds: Double(Int(t * 2)) / 2, preferredTimescale: 600)) {
                    obrazy[k] = UIImage(cgImage: cg)
                }
            }
            trwa.remove(k)
        }
        return nil
    }
}

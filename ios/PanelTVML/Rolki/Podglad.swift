// Natywne Studio Rolek — podgląd montażu na żywo (AVFoundation): klipy przycięte, z tempem i głośnością, w kadrze
// rolki (9:16 itd.), muzyka pod spodem. Zdjęcia i napisy rysuje SwiftUI nad odtwarzaczem. Gotowy film i tak składa
// serwer (ffmpeg) — tu chodzi o płynny podgląd przy montażu palcem.
import AVFoundation
import UIKit

enum Podglad {
    /// Raz wczytane nagrania (ścieżki, obrót, długość) — kolejne przebudowy podglądu nie ściągają ich od nowa.
    private static let zasoby = NSCache<NSURL, AVURLAsset>()
    static func asset(_ url: URL) -> AVURLAsset {
        if let a = zasoby.object(forKey: url as NSURL) { return a }
        let a = AVURLAsset(url: url)
        zasoby.setObject(a, forKey: url as NSURL)
        return a
    }

    static func zbuduj(_ p: Projekt, media: [String: Media]) async -> AVPlayerItem? {
        let komp = AVMutableComposition()
        guard let wideo = komp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let dzwiek = komp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
        let R = p.rozmiar
        var instrukcje: [AVMutableVideoCompositionInstruction] = []
        var parametry: [AVMutableAudioMixInputParameters] = []
        let glosNagran = AVMutableAudioMixInputParameters(track: dzwiek)
        var kursor = CMTime.zero
        let skala: CMTimeScale = 600

        for (i, k) in p.klipy.enumerated() {
            let dl = CMTime(seconds: max(0.05, p.widoczne(i)), preferredTimescale: skala)
            let zakres = CMTimeRange(start: kursor, duration: dl)
            let ins = AVMutableVideoCompositionInstruction()
            ins.timeRange = zakres
            ins.backgroundColor = UIColor.black.cgColor
            if let m = media[k.m], m.typ == "wideo", let url = m.url {
                let zasob = Podglad.asset(url)
                let zrodlo = CMTimeRange(start: CMTime(seconds: k.od, preferredTimescale: skala),
                                         duration: CMTime(seconds: p.widoczne(i) * max(0.25, k.tempo), preferredTimescale: skala))
                if let tv = try? await zasob.loadTracks(withMediaType: .video).first {
                    do {
                        try wideo.insertTimeRange(zrodlo, of: tv, at: kursor)
                        if let ta = try? await zasob.loadTracks(withMediaType: .audio).first {
                            try? dzwiek.insertTimeRange(zrodlo, of: ta, at: kursor)
                        }
                        if abs(k.tempo - 1) > 0.01 {
                            wideo.scaleTimeRange(CMTimeRange(start: kursor, duration: zrodlo.duration), toDuration: dl)
                            dzwiek.scaleTimeRange(CMTimeRange(start: kursor, duration: zrodlo.duration), toDuration: dl)
                        }
                        let li = AVMutableVideoCompositionLayerInstruction(assetTrack: wideo)
                        let pt = (try? await tv.load(.preferredTransform)) ?? .identity
                        let ns = (try? await tv.load(.naturalSize)) ?? R
                        li.setTransform(dopasuj(ns, pt, do: R, wypelnij: k.kadr != "dopasuj", lustro: k.lustro), at: kursor)
                        ins.layerInstructions = [li]
                        glosNagran.setVolume(Float(k.glos), at: kursor)
                    } catch {
                        wideo.insertEmptyTimeRange(zakres)
                        dzwiek.insertEmptyTimeRange(zakres)
                    }
                } else {
                    wideo.insertEmptyTimeRange(zakres)
                    dzwiek.insertEmptyTimeRange(zakres)
                }
            } else {
                // zdjęcie albo plik jeszcze niegotowy: pusta klatka, obraz rysuje SwiftUI
                wideo.insertEmptyTimeRange(zakres)
                dzwiek.insertEmptyTimeRange(zakres)
            }
            instrukcje.append(ins)
            kursor = kursor + dl
        }
        guard kursor > .zero else { return nil }
        parametry.append(glosNagran)

        // Muzyka pod całą rolką
        if !p.muzyka.m.isEmpty, let mm = media[p.muzyka.m], let url = mm.url,
           let ta = try? await Podglad.asset(url).loadTracks(withMediaType: .audio).first,
           let tm = komp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let calosc = (try? await ta.load(.timeRange).duration) ?? .zero
            let od = CMTime(seconds: p.muzyka.od, preferredTimescale: skala)
            let ile = CMTimeMinimum(kursor, calosc - od)
            if ile > .zero {
                try? tm.insertTimeRange(CMTimeRange(start: od, duration: ile), of: ta, at: .zero)
                let pm = AVMutableAudioMixInputParameters(track: tm)
                pm.setVolume(Float(p.muzyka.glos), at: .zero)
                parametry.append(pm)
            }
        }

        let vk = AVMutableVideoComposition()
        vk.renderSize = R
        vk.frameDuration = CMTime(value: 1, timescale: 30)
        vk.instructions = instrukcje
        let mix = AVMutableAudioMix()
        mix.inputParameters = parametry
        let el = AVPlayerItem(asset: komp)
        el.videoComposition = vk
        el.audioMix = mix
        return el
    }

    /// Obrót z telefonu + skala „wypełnij/dopasuj” do kadru rolki, wyśrodkowane.
    static func dopasuj(_ ns: CGSize, _ pt: CGAffineTransform, do R: CGSize, wypelnij: Bool, lustro: Bool) -> CGAffineTransform {
        let ramka = CGRect(origin: .zero, size: ns).applying(pt)
        let w = abs(ramka.width), h = abs(ramka.height)
        guard w > 0, h > 0 else { return pt }
        let s = wypelnij ? max(R.width / w, R.height / h) : min(R.width / w, R.height / h)
        var t = pt.concatenating(CGAffineTransform(translationX: -ramka.minX, y: -ramka.minY))
        if lustro { t = t.concatenating(CGAffineTransform(scaleX: -1, y: 1)).concatenating(CGAffineTransform(translationX: w, y: 0)) }
        return t.concatenating(CGAffineTransform(scaleX: s, y: s))
            .concatenating(CGAffineTransform(translationX: (R.width - w * s) / 2, y: (R.height - h * s) / 2))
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

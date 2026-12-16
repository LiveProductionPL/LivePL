// Zaawansowana kamera (Karol 15.12.2026): ostrość, jasność, obiektywy, kolory, dźwięk i podpowiedzi. Te same ustawienia zmienia
// operator na telefonie i reżyser na komputerze (panel-studio-aparat.js); serwer pilnuje granic (backend/lib/live_aparat.php).
// Kolory nakładamy na każdą klatkę, więc widać je na antenie, w nagraniu z telefonu i na podglądzie.
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreMotion
import SwiftUI

// MARK: - Ustawienia

enum Wartosc: Decodable, Equatable {
    case logika(Bool), liczba(Double), tekst(String), lista([Double]), inne

    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if let v = try? c.decode(Bool.self) { self = .logika(v) }
        else if let v = try? c.decode(Double.self) { self = .liczba(v) }
        else if let v = try? c.decode(String.self) { self = .tekst(v) }
        else if let v = try? c.decode([Double].self) { self = .lista(v) }
        else { self = .inne }
    }

    var json: Any {
        switch self {
        case .logika(let v): return v
        case .liczba(let v): return v
        case .tekst(let v): return v
        case .lista(let v): return v
        case .inne: return NSNull()
        }
    }
}

/// Czego chcemy od aparatu. Brak pola = telefon ustawia to sam.
struct UstAparatu: Decodable, Equatable {
    var w: [String: Wartosc] = [:]
    init() {}
    init(from d: Decoder) throws { w = (try? d.singleValueContainer().decode([String: Wartosc].self)) ?? [:] }

    func l(_ k: String) -> Double? { if case .liczba(let v)? = w[k] { return v }; return nil }
    func s(_ k: String) -> String? { if case .tekst(let v)? = w[k] { return v }; return nil }
    func b(_ k: String) -> Bool { if case .logika(let v)? = w[k] { return v }; return false }
    var pkt: CGPoint? { if case .lista(let v)? = w["pkt"], v.count == 2 { return CGPoint(x: v[0], y: v[1]) }; return nil }
    var n: Int { Int(l("n") ?? 0) }
    var pn: Int { Int(l("pn") ?? 0) }
    /// Czy operator albo reżyser coś zmienił (bez liczników i punktu ostrości).
    var zmienione: Bool { w.keys.contains { !["n", "pn", "rez", "pkt"].contains($0) } }
}

/// Co potrafi ten telefon przy wybranym obiektywie.
struct MozeAparat: Equatable {
    var ob: [String] = []
    var stab: [String] = []
    var roz: [String] = []
    var kl: [Int] = []
    var zoom: ClosedRange<Double> = 1...1
    var jasn: ClosedRange<Double> = 0...0
    var iso: ClosedRange<Double> = 0...0
    var mig: ClosedRange<Double> = 25...8000
    var ostr = false, pkt = false, reczna = false, kel = false, lampa = false, hdr = false

    var json: [String: Any] {
        var j: [String: Any] = ["ob": ob, "stab": stab, "roz": roz, "kl": kl, "stala": true, "kolory": true, "wzm": true, "szum": true, "jak": true]
        if zoom.upperBound > zoom.lowerBound { j["zoom"] = [zoom.lowerBound, zoom.upperBound] }
        if jasn.upperBound > jasn.lowerBound { j["jasn"] = [jasn.lowerBound, jasn.upperBound] }
        if reczna, iso.upperBound > iso.lowerBound { j["iso"] = [iso.lowerBound, iso.upperBound]; j["mig"] = [mig.lowerBound, mig.upperBound] }
        if kel { j["kel"] = [2500, 8500] }
        if ostr { j["ostr"] = true }
        if pkt { j["pkt"] = true }
        if lampa { j["lampa"] = true }
        if hdr { j["hdr"] = true }
        return j
    }
}

/// Co telefon mierzy w tej chwili.
struct MiaraAparatu: Equatable {
    var jasn: Double?
    var ostrosc: Double?
    var mik: Double?
    var nieostro = false
    /// Telefon sam szuka ostrości, więc jeszcze nie ma o co prosić operatora.
    var lapie = false
    /// Ten obiektyw potrafi szukać ostrości (starsze przednie aparaty mają ją stałą).
    var umieOstrzyc = false
    var goracy = false
    var iso: Double?
    var mig: Double?
    var kel: Double?
    var zoom: Double?
    var ostrV: Double?

    var json: [String: Any] {
        var j: [String: Any] = [:]
        for (k, v) in [("jasn", jasn), ("ostrosc", ostrosc), ("mik", mik), ("iso", iso), ("mig", mig), ("kel", kel), ("zoom", zoom), ("ostr_v", ostrV)] {
            if let v, v.isFinite { j[k] = v }
        }
        if nieostro, !lapie { j["nieostro"] = true }
        if goracy { j["temp"] = true }
        return j
    }
}

// MARK: - Sterowanie kamerą (wszystko poza blokadą na kolejce kamery)

final class SterAparatu: @unchecked Sendable {
    private let blokada = NSLock()
    private var _ust = UstAparatu()
    private var _moze = MozeAparat()
    private var _miara = MiaraAparatu()
    private var _zebra = false
    private var _kontury = false
    private var _ekran: AVSampleBufferDisplayLayer?
    private var _katPodgladu: CGFloat = 0

    private var kam: AVCaptureDevice?
    private var ostPn = 0
    private var wlasnyFormat = false
    private var ostFormat = ""
    private var ostStab = ""
    /// Kolejka kamery: tylko na niej zmieniamy ustawienia aparatu.
    var kolejka: DispatchQueue?
    private var _skanuje = false
    private var _skanOd = 0.0
    private var _proby = 0

    private func pod<T>(_ f: () -> T) -> T { blokada.lock(); defer { blokada.unlock() }; return f() }
    var ust: UstAparatu { pod { _ust } }
    var moze: MozeAparat { pod { _moze } }
    var miara: MiaraAparatu { pod { _miara } }
    func pomoce(zebra: Bool, kontury: Bool) { pod { _zebra = zebra; _kontury = kontury } }
    /// Warstwa podglądu na klatki z nałożonymi kolorami, zebrą albo konturami ostrości.
    func ekran(_ w: AVSampleBufferDisplayLayer?) { pod { _ekran = w } }
    /// Kąt zwykłego podglądu (zależy od ekranu) — własny podgląd obraca się tak samo.
    var katPodgladu: CGFloat { get { pod { _katPodgladu } } set { pod { _katPodgladu = newValue } } }
    /// Czy podgląd ma pokazywać klatki przetworzone zamiast czystego obrazu z aparatu.
    var wlasnyPodglad: Bool { pod { _zebra || _kontury || SterAparatu.kolory(_ust) } }

    private static func kolory(_ u: UstAparatu) -> Bool { ["ciep", "kontr", "nasyc"].contains { (u.l($0) ?? 0) != 0 } }

    /// Obiektyw wg ustawień: szeroki / główny / tele; przedni ma tylko jeden.
    static func urzadzenie(przod: Bool, ob: String?) -> AVCaptureDevice? {
        if przod { return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) }
        let typ: AVCaptureDevice.DeviceType = ob == "szeroki" ? .builtInUltraWideCamera : ob == "tele" ? .builtInTelephotoCamera : .builtInWideAngleCamera
        return AVCaptureDevice.default(typ, for: .video, position: .back) ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }

    /// Nowy obiektyw w sesji: ustawienia trzeba nałożyć od nowa.
    func podlacz(_ k: AVCaptureDevice) { pod { _skanuje = false; _proby = 0 }; kam = k; ostFormat = ""; ostStab = ""; wlasnyFormat = false }

    func wyzeruj() { pod { _ust = UstAparatu(); _miara = MiaraAparatu(); _skanuje = false; _proby = 0 }; ostPn = 0; najO = 0; zlych = 0; dobrych = 0 }

    /// Nakłada ustawienia na aparat. Wołać na kolejce kamery.
    func ustaw(_ u: UstAparatu, sesja: AVCaptureSession, polaczenie: AVCaptureConnection?) {
        pod { _ust = u }
        guard let kam else { return }
        ustawFormat(u, kam, sesja)
        ustawStab(u, polaczenie, kam)
        guard (try? kam.lockForConfiguration()) != nil else { return }
        defer { kam.unlockForConfiguration() }

        let z = CGFloat(u.l("zoom") ?? 1)
        let maks = min(kam.maxAvailableVideoZoomFactor, kam.activeFormat.videoMaxZoomFactor)
        let cel = max(kam.minAvailableVideoZoomFactor, min(maks, z))
        if abs(kam.videoZoomFactor - cel) > 0.01 { kam.ramp(toVideoZoomFactor: cel, withRate: 8) }

        // Ostrość i jasność na dotknięte miejsce.
        if u.pn != ostPn {
            ostPn = u.pn
            let p = u.pkt.map { SterAparatu.naMatryce($0, Int((polaczenie?.videoRotationAngle ?? 0).rounded())) } ?? CGPoint(x: 0.5, y: 0.5)
            pod { _proby = 0 }
            if (u.s("ostr") ?? "auto") == "auto" { szukajOstrosci(kam, p) }
            if kam.isExposurePointOfInterestSupported { kam.exposurePointOfInterest = p; if kam.isExposureModeSupported(.continuousAutoExposure) { kam.exposureMode = .continuousAutoExposure } }
        }

        switch u.s("ostr") ?? "auto" {
        case "reczna" where kam.isLockingFocusWithCustomLensPositionSupported:
            kam.setFocusModeLocked(lensPosition: Float(max(0, min(1, u.l("ostr_v") ?? 0.5))), completionHandler: nil)
        case "stala": if kam.focusMode != .locked, kam.isFocusModeSupported(.locked) { kam.focusMode = .locked }
        default: if !pod({ _skanuje }), kam.focusMode != .continuousAutoFocus, kam.isFocusModeSupported(.continuousAutoFocus) { kam.focusMode = .continuousAutoFocus }
        }

        switch u.s("eksp") ?? "auto" {
        case "reczna" where kam.isExposureModeSupported(.custom):
            let f = kam.activeFormat
            let najdl = min(f.maxExposureDuration.seconds, kam.activeVideoMinFrameDuration.seconds > 0 ? kam.activeVideoMinFrameDuration.seconds : 1.0 / 30)
            let t = max(f.minExposureDuration.seconds, min(najdl, 1 / max(1, u.l("mig") ?? 50)))
            let iso = max(f.minISO, min(f.maxISO, Float(u.l("iso") ?? Double(kam.iso))))
            kam.setExposureModeCustom(duration: CMTime(seconds: t, preferredTimescale: 1_000_000), iso: iso, completionHandler: nil)
        case "stala": if kam.exposureMode != .locked, kam.isExposureModeSupported(.locked) { kam.exposureMode = .locked }
        default:
            if kam.exposureMode != .continuousAutoExposure, kam.isExposureModeSupported(.continuousAutoExposure) { kam.exposureMode = .continuousAutoExposure }
        }
        if u.s("eksp") != "reczna" {
            let j = max(kam.minExposureTargetBias, min(kam.maxExposureTargetBias, Float(u.l("jasn") ?? 0)))
            if abs(kam.exposureTargetBias - j) > 0.01 { kam.setExposureTargetBias(j, completionHandler: nil) }
        }

        switch u.s("bal") ?? "auto" {
        case "reczna" where kam.isLockingWhiteBalanceWithCustomDeviceGainsSupported:
            var g = kam.deviceWhiteBalanceGains(for: AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: Float(max(2500, min(8500, u.l("kel") ?? 5000))), tint: 0))
            let m = kam.maxWhiteBalanceGain
            g.redGain = max(1, min(m, g.redGain)); g.greenGain = max(1, min(m, g.greenGain)); g.blueGain = max(1, min(m, g.blueGain))
            kam.setWhiteBalanceModeLocked(with: g, completionHandler: nil)
        case "stala": if kam.whiteBalanceMode != .locked, kam.isWhiteBalanceModeSupported(.locked) { kam.whiteBalanceMode = .locked }
        default: if kam.whiteBalanceMode != .continuousAutoWhiteBalance, kam.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { kam.whiteBalanceMode = .continuousAutoWhiteBalance }
        }

        if kam.hasTorch, kam.isTorchAvailable {
            let l = Float(u.l("lampa") ?? 0)
            if l > 0 { try? kam.setTorchModeOn(level: min(l, AVCaptureDevice.maxAvailableTorchLevel)) } else if kam.torchMode != .off { kam.torchMode = .off }
        }
        odswiezMoze()
    }

    /// Pełne szukanie ostrości od nowa; po chwili wraca zwykły autofokus. Na kolejce kamery, z aparatem zablokowanym do zmian.
    private func szukajOstrosci(_ kam: AVCaptureDevice, _ p: CGPoint?) {
        if let p, kam.isFocusPointOfInterestSupported { kam.focusPointOfInterest = p }
        guard kam.isFocusModeSupported(.autoFocus) else {
            if kam.isFocusModeSupported(.continuousAutoFocus) { kam.focusMode = .continuousAutoFocus }
            return
        }
        let od = ProcessInfo.processInfo.systemUptime
        pod { _skanuje = true; _skanOd = od }
        kam.focusMode = .autoFocus
        kolejka?.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.koniecSzukania(od) }
    }

    private func koniecSzukania(_ od: Double) {
        guard pod({ _skanuje && _skanOd == od }), let kam else { return }
        if kam.isAdjustingFocus, ProcessInfo.processInfo.systemUptime - od < 3 {
            kolejka?.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.koniecSzukania(od) }
            return
        }
        pod { _skanuje = false }
        guard (ust.s("ostr") ?? "auto") == "auto", kam.isFocusModeSupported(.continuousAutoFocus), (try? kam.lockForConfiguration()) != nil else { return }
        kam.focusMode = .continuousAutoFocus
        kam.unlockForConfiguration()
    }

    /// Nieostry obraz telefon poprawia sam (Karol 16.12). Najwyżej trzy próby, żeby obraz na antenie nie falował bez końca;
    /// licznik wraca do zera, gdy przez 3 sekundy jest ostro. Zwraca, czy telefon jeszcze próbuje.
    private func samOstrzy(umie: Bool) -> Bool {
        dobrych = zlych == 0 ? dobrych + 1 : 0
        let teraz = ProcessInfo.processInfo.systemUptime, dobrze = dobrych
        let (rusz, proba, lapie): (Bool, Int, Bool) = pod {
            guard umie, (_ust.s("ostr") ?? "auto") == "auto" else { return (false, 0, false) }
            if dobrze >= 6, !_skanuje { _proby = 0 }
            if _skanuje { return (false, 0, true) }
            guard zlych >= 2 else { return (false, 0, false) }
            if teraz - _skanOd < 2.5 { return (false, 0, true) }
            guard _proby < 3 else { return (false, 0, false) }
            _proby += 1
            return (true, _proby, true)
        }
        if rusz {
            kolejka?.async { [weak self] in
                guard let self, let kam = self.kam, !self.pod({ self._skanuje }), (self.ust.s("ostr") ?? "auto") == "auto",
                      (try? kam.lockForConfiguration()) != nil else { return }
                // Najpierw w miejscu wybranym przez operatora, potem na środku kadru.
                self.szukajOstrosci(kam, proba == 1 ? nil : CGPoint(x: 0.5, y: 0.5))
                kam.unlockForConfiguration()
            }
        }
        return lapie
    }

    /// Punkt z obrazu stojącego prosto na współrzędne matrycy (zawsze poziomej).
    static func naMatryce(_ p: CGPoint, _ kat: Int) -> CGPoint {
        switch ((kat % 360) + 360) % 360 {
        case 90: return CGPoint(x: p.y, y: 1 - p.x)
        case 180: return CGPoint(x: 1 - p.x, y: 1 - p.y)
        case 270: return CGPoint(x: 1 - p.y, y: p.x)
        default: return p
        }
    }

    private static func wymiary(_ r: String?) -> (Int32, Int32) { r == "720" ? (1280, 720) : r == "4k" ? (3840, 2160) : (1920, 1080) }

    /// Formaty 8-bitowe 16:9 o danej wielkości (10-bitowych nie przyjmie wysyłka na żywo).
    private static func formaty(_ kam: AVCaptureDevice, _ r: String?, _ kl: Double) -> [AVCaptureDevice.Format] {
        let (w, h) = wymiary(r)
        return kam.formats.filter { f in
            let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription), p = CMFormatDescriptionGetMediaSubType(f.formatDescription)
            return d.width == w && d.height == h && (p == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange || p == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
                && f.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= kl && $0.maxFrameRate >= kl }
        }
    }

    private func ustawFormat(_ u: UstAparatu, _ kam: AVCaptureDevice, _ sesja: AVCaptureSession) {
        let r = u.s("roz") ?? "1080", kl = u.l("kl") ?? 30, hdr = u.b("hdr"), klucz = "\(r)-\(Int(kl))-\(hdr)"
        guard klucz != ostFormat else { return }
        // Dopóki nikt nic nie zmienił, zostaje sprawdzony zestaw: 1080p i 30 klatek z sesji.
        if !wlasnyFormat, klucz == "1080-30-false" { ostFormat = klucz; return }
        let f = SterAparatu.formaty(kam, r, kl)
        guard let nowy = f.filter({ !hdr || $0.isVideoHDRSupported }).max(by: { SterAparatu.ocena($0) < SterAparatu.ocena($1) }) ?? f.max(by: { SterAparatu.ocena($0) < SterAparatu.ocena($1) }) else { ostFormat = klucz; return }
        sesja.beginConfiguration()
        if (try? kam.lockForConfiguration()) != nil {
            if kam.activeFormat != nowy { kam.activeFormat = nowy }
            let d = CMTime(value: 1, timescale: CMTimeScale(kl))
            kam.activeVideoMinFrameDuration = d
            kam.activeVideoMaxFrameDuration = d
            kam.automaticallyAdjustsVideoHDREnabled = false
            if nowy.isVideoHDRSupported { kam.isVideoHDREnabled = hdr }
            kam.unlockForConfiguration()
        }
        sesja.commitConfiguration()
        ostFormat = klucz; wlasnyFormat = true; ostStab = ""
    }

    private static func ocena(_ f: AVCaptureDevice.Format) -> Double { Double(f.videoFieldOfView) + (f.isVideoBinned ? 0 : 1000) }

    private func ustawStab(_ u: UstAparatu, _ c: AVCaptureConnection?, _ kam: AVCaptureDevice) {
        let s = u.s("stab") ?? "zwykla"
        guard s != ostStab, let c, c.isVideoStabilizationSupported else { return }
        let tryb: AVCaptureVideoStabilizationMode = s == "brak" ? .off : s == "kinowa" ? .cinematic : .standard
        c.preferredVideoStabilizationMode = kam.activeFormat.isVideoStabilizationModeSupported(tryb) ? tryb : .auto
        ostStab = s
    }

    func odswiezMoze() {
        guard let kam else { return }
        var m = MozeAparat()
        if kam.position == .back {
            m.ob = [("szeroki", AVCaptureDevice.DeviceType.builtInUltraWideCamera), ("glowny", .builtInWideAngleCamera), ("tele", .builtInTelephotoCamera)]
                .filter { AVCaptureDevice.default($0.1, for: .video, position: .back) != nil }.map(\.0)
        }
        let f = kam.activeFormat, r = ust.s("roz") ?? "1080"
        m.stab = [("brak", AVCaptureVideoStabilizationMode.off), ("zwykla", .standard), ("kinowa", .cinematic)].filter { $0.1 == .off || f.isVideoStabilizationModeSupported($0.1) }.map(\.0)
        m.roz = ["720", "1080", "4k"].filter { !SterAparatu.formaty(kam, $0, 30).isEmpty }
        m.kl = [25, 30, 50, 60].filter { !SterAparatu.formaty(kam, r, Double($0)).isEmpty }
        m.zoom = 1...max(1, min(10, Double(f.videoMaxZoomFactor)))
        m.jasn = Double(max(-3, kam.minExposureTargetBias))...Double(min(3, max(0, kam.maxExposureTargetBias)))
        m.iso = Double(f.minISO)...Double(max(f.minISO, f.maxISO))
        m.mig = (ust.l("kl") ?? 30)...8000
        m.reczna = kam.isExposureModeSupported(.custom)
        m.ostr = kam.isLockingFocusWithCustomLensPositionSupported
        m.pkt = kam.isFocusPointOfInterestSupported || kam.isExposurePointOfInterestSupported
        m.kel = kam.isLockingWhiteBalanceWithCustomDeviceGainsSupported
        m.lampa = kam.hasTorch
        m.hdr = SterAparatu.formaty(kam, r, ust.l("kl") ?? 30).contains { $0.isVideoHDRSupported }
        pod { _moze = m }
    }

    // MARK: obraz

    // Bez zarządzania barwą: filtry liczą na tych samych wartościach co ekran, więc kolory wychodzą przewidywalnie.
    private let ci = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])
    private var basen: CVPixelBufferPool?
    private var basenKlucz = ""
    private var basenE: CVPixelBufferPool?
    private var basenEKlucz = ""
    private var ostPomiar = 0.0
    private var ostEkran = 0.0
    private var najO = 0.0
    private var zlych = 0
    private var dobrych = 0

    private func bufor(_ p: inout CVPixelBufferPool?, _ klucz: inout String, _ w: Int, _ h: Int, _ typ: OSType) -> CVPixelBuffer? {
        let k = "\(w)x\(h)-\(typ)"
        if k != klucz || p == nil {
            var n: CVPixelBufferPool?
            CVPixelBufferPoolCreate(nil, nil, [kCVPixelBufferWidthKey: w, kCVPixelBufferHeightKey: h, kCVPixelBufferPixelFormatTypeKey: typ,
                                               kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true] as [CFString: Any] as CFDictionary, &n)
            p = n; klucz = k
        }
        guard let p else { return nil }
        var b: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, p, &b)
        return b
    }

    private static func probka(_ pb: CVPixelBuffer, jak sb: CMSampleBuffer) -> CMSampleBuffer? {
        var czas = CMSampleTimingInfo(duration: CMSampleBufferGetDuration(sb), presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(sb), decodeTimeStamp: .invalid)
        var fd: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pb, formatDescriptionOut: &fd) == noErr, let fd else { return nil }
        var n: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pb, formatDescription: fd, sampleTiming: &czas, sampleBufferOut: &n) == noErr else { return nil }
        return n
    }

    /// Klatka z nałożonymi kolorami (bez zmian wraca ta sama) i, gdy trzeba, podgląd z zebrą lub konturami.
    func obraz(_ sb: CMSampleBuffer, katKlatki: CGFloat) -> CMSampleBuffer {
        guard let pb = CMSampleBufferGetImageBuffer(sb) else { return sb }
        let s = CMSampleBufferGetPresentationTimeStamp(sb).seconds
        if s - ostPomiar >= 0.5 { ostPomiar = s; zmierz(pb) }
        let (u, zebra, kontury, ekran) = pod { (_ust, _zebra, _kontury, _ekran) }
        let kol = SterAparatu.kolory(u)
        guard kol || zebra || kontury else { return sb }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        var o = CIImage(cvPixelBuffer: pb), wynik = sb
        if kol {
            let k = CGFloat((u.l("ciep") ?? 0) / 100)
            if k != 0 {
                // Ciepło: więcej czerwieni, mniej niebieskiego, przy tej samej jasności.
                let f = CIFilter.colorMatrix()
                f.inputImage = o
                f.rVector = CIVector(x: 1 + 0.18 * k, y: 0, z: 0, w: 0)
                f.gVector = CIVector(x: 0, y: 1 - 0.02 * k, z: 0, w: 0)
                f.bVector = CIVector(x: 0, y: 0, z: 1 - 0.22 * k, w: 0)
                o = f.outputImage ?? o
            }
            let f = CIFilter.colorControls()
            f.inputImage = o
            f.contrast = Float(1 + 0.4 * (u.l("kontr") ?? 0) / 100)
            f.saturation = Float(1 + (u.l("nasyc") ?? 0) / 100)
            f.brightness = 0
            o = (f.outputImage ?? o).cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
            if let n = bufor(&basen, &basenKlucz, w, h, CVPixelBufferGetPixelFormatType(pb)) {
                CVBufferPropagateAttachments(pb, n)
                ci.render(o, to: n, bounds: o.extent, colorSpace: nil)
                if let p = SterAparatu.probka(n, jak: sb) { wynik = p }
            }
        }
        if let ekran, s - ostEkran >= 0.03 { ostEkran = s; naEkran(o, ekran, sb, zebra, kontury, katPodgladu - katKlatki) }
        return wynik
    }

    private func naEkran(_ o: CIImage, _ ekran: AVSampleBufferDisplayLayer, _ sb: CMSampleBuffer, _ zebra: Bool, _ kontury: Bool, _ kat: CGFloat) {
        let sk = 1280 / max(o.extent.width, o.extent.height)
        var p = o.transformed(by: CGAffineTransform(scaleX: sk, y: sk))
        let czysty = p
        let szary = CIFilter.colorControls()
        szary.inputImage = czysty; szary.saturation = 0; szary.contrast = 1
        if zebra, let g = szary.outputImage {
            let prog = CIFilter.colorThreshold(); prog.inputImage = g; prog.threshold = 0.95
            let paski = CIFilter.stripesGenerator()
            paski.color0 = CIColor(red: 0, green: 0, blue: 0); paski.color1 = CIColor(red: 1, green: 1, blue: 1); paski.width = 7; paski.sharpness = 1
            let m = CIFilter.blendWithMask()
            m.inputImage = paski.outputImage?.transformed(by: CGAffineTransform(rotationAngle: .pi / 4)).cropped(to: p.extent)
            m.backgroundImage = p; m.maskImage = prog.outputImage
            p = m.outputImage ?? p
        }
        if kontury, let g = szary.outputImage {
            let kr = CIFilter.edges(); kr.inputImage = g; kr.intensity = 3
            let prog = CIFilter.colorThreshold(); prog.inputImage = kr.outputImage; prog.threshold = 0.35
            let m = CIFilter.blendWithMask()
            m.inputImage = CIImage(color: CIColor(red: 1, green: 0.1, blue: 0.1)).cropped(to: p.extent)
            m.backgroundImage = p; m.maskImage = prog.outputImage
            p = m.outputImage ?? p
        }
        // Gdy ekran ma blokadę obrotu, obraz obracamy tak samo jak zwykły podgląd.
        let k = ((Int(kat.rounded()) % 360) + 360) % 360
        if k != 0 { p = p.oriented(k == 90 ? .right : k == 180 ? .down : .left) }
        p = p.transformed(by: CGAffineTransform(translationX: -p.extent.minX, y: -p.extent.minY))
        let w = Int(p.extent.width) / 2 * 2, h = Int(p.extent.height) / 2 * 2
        guard w > 0, h > 0, let n = bufor(&basenE, &basenEKlucz, w, h, kCVPixelFormatType_32BGRA) else { return }
        ci.render(p, to: n, bounds: CGRect(x: 0, y: 0, width: w, height: h), colorSpace: nil)
        guard let pr = SterAparatu.probka(n, jak: sb) else { return }
        if let a = CMSampleBufferGetSampleAttachmentsArray(pr, createIfNecessary: true), CFArrayGetCount(a) > 0 {
            let d = unsafeBitCast(CFArrayGetValueAtIndex(a, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(d, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        let r = ekran.sampleBufferRenderer
        if r.status == .failed { r.flush() }
        if r.isReadyForMoreMediaData { r.enqueue(pr) }
    }

    /// Na żywo idzie najwyżej 1080p, także gdy telefon nagrywa w 4K.
    private var basenL: CVPixelBufferPool?
    private var basenLKlucz = ""
    func naZywo(_ sb: CMSampleBuffer) -> CMSampleBuffer {
        guard let pb = CMSampleBufferGetImageBuffer(sb) else { return sb }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        guard max(w, h) > 1920, let n = bufor(&basenL, &basenLKlucz, w / 2, h / 2, CVPixelBufferGetPixelFormatType(pb)) else { return sb }
        CVBufferPropagateAttachments(pb, n)
        ci.render(CIImage(cvPixelBuffer: pb).transformed(by: CGAffineTransform(scaleX: 0.5, y: 0.5)), to: n, bounds: CGRect(x: 0, y: 0, width: w / 2, height: h / 2), colorSpace: nil)
        return SterAparatu.probka(n, jak: sb) ?? sb
    }

    /// Jasność ze środka skali i ostrość: ile jest drobnych krawędzi w stosunku do dużych.
    private func zmierz(_ pb: CVPixelBuffer) {
        guard CVPixelBufferIsPlanar(pb), CVPixelBufferLockBaseAddress(pb, .readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let b = CVPixelBufferGetBaseAddressOfPlane(pb, 0)?.assumingMemoryBound(to: UInt8.self) else { return }
        let w = CVPixelBufferGetWidthOfPlane(pb, 0), h = CVPixelBufferGetHeightOfPlane(pb, 0), rz = CVPixelBufferGetBytesPerRowOfPlane(pb, 0)
        let pelny = CVPixelBufferGetPixelFormatType(pb) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        let d = max(1, min(w, h) / 1080), duzy = 8 * d, krok = max(4, min(w, h) / 135)
        guard w > 4 * duzy, h > 4 * duzy else { return }
        var suma = 0, ile = 0, drobne = 0, duze = 0, ileO = 0
        func y(_ i: Int, _ j: Int) -> Int { Int(b[j * rz + i]) }
        for j in stride(from: duzy, to: h - duzy, by: krok) {
            for i in stride(from: duzy, to: w - duzy, by: krok) {
                let c = y(i, j)
                suma += c; ile += 1
                guard i > w / 6, i < w * 5 / 6, j > h / 6, j < h * 5 / 6 else { continue }
                drobne += abs(4 * c - y(i - d, j) - y(i + d, j) - y(i, j - d) - y(i, j + d))
                duze += abs(4 * c - y(i - duzy, j) - y(i + duzy, j) - y(i, j - duzy) - y(i, j + duzy))
                ileO += 1
            }
        }
        guard ile > 0, ileO > 0 else { return }
        let mgla = calkiemRozmyty(b, w, h, rz, d)
        var jasn = Double(suma) / Double(ile)
        jasn = pelny ? jasn / 255 : max(0, min(1, (jasn - 16) / 219))
        let dr = Double(drobne) / Double(ileO), du = Double(duze) / Double(ileO), o = du > 0 ? dr / du : 0
        najO = max(o, najO * 0.996)
        // Gładka ściana albo ciemność to nie nieostrość, więc porównujemy tylko kadry, w których coś widać.
        if jasn > 0.08, mgla || (du > 8 && o < 0.14 && o < najO * 0.5) { zlych += 1 } else { zlych = 0 }
        let k = kam, umie = k?.isFocusModeSupported(.autoFocus) ?? false
        let lapie = samOstrzy(umie: umie)
        pod {
            _miara.jasn = jasn; _miara.ostrosc = min(1, o); _miara.nieostro = zlych >= 4
            _miara.lapie = lapie; _miara.umieOstrzyc = umie
            _miara.goracy = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
            if let k {
                _miara.iso = Double(k.iso); _miara.zoom = Double(k.videoZoomFactor); _miara.ostrV = Double(k.lensPosition)
                _miara.mig = k.exposureDuration.seconds > 0 ? 1 / k.exposureDuration.seconds : nil
                let g = k.deviceWhiteBalanceGains, m = k.maxWhiteBalanceGain
                if g.redGain >= 1, g.greenGain >= 1, g.blueGain >= 1, g.redGain <= m, g.greenGain <= m, g.blueGain <= m { _miara.kel = Double(k.temperatureAndTintValues(for: g).temperature) }
            }
        }
    }

    /// Zupełnie rozmyty kadr: są jaśniejsze i ciemniejsze miejsca, ale żadnych krawędzi. Średnie z 25 punktów tłumią szum matrycy.
    private func calkiemRozmyty(_ b: UnsafeMutablePointer<UInt8>, _ w: Int, _ h: Int, _ rz: Int, _ d: Int) -> Bool {
        let r = 16 * d, brzeg = r + 4 * d, krok = max(8, min(w, h) / 60)
        guard w / 6 > brzeg, h / 6 > brzeg else { return false }
        func s(_ i: Int, _ j: Int) -> Double {
            var v = 0
            for dy in -2...2 { let wiersz = (j + 2 * d * dy) * rz + i; for dx in -2...2 { v += Int(b[wiersz + 2 * d * dx]) } }
            return Double(v) / 25
        }
        var n = 0.0, suma = 0.0, kwadraty = 0.0, kraw = 0.0
        for j in stride(from: h / 6, to: h * 5 / 6, by: krok) {
            for i in stride(from: w / 6, to: w * 5 / 6, by: krok) {
                let c = s(i, j)
                n += 1; suma += c; kwadraty += c * c
                kraw += abs(4 * c - s(i - r, j) - s(i + r, j) - s(i, j - r) - s(i, j + r))
            }
        }
        guard n > 0 else { return false }
        let sr = suma / n, rozrzut = sqrt(max(0, kwadraty / n - sr * sr))
        return rozrzut > 5 && kraw / n < 3.2
    }

    // MARK: dźwięk

    private var szczyt = 0.0
    private var ostMik = 0.0
    private var hx = 0.0, hy = 0.0, hx2 = 0.0, hy2 = 0.0
    private var obwiednia = 0.0
    private var bramka = 1.0

    /// Wzmocnienie, redukcja szumu i pomiar poziomu. Bez zmian wraca ta sama próbka.
    func dzwiek(_ sb: CMSampleBuffer) -> CMSampleBuffer {
        guard let fd = CMSampleBufferGetFormatDescription(sb), let a = CMAudioFormatDescriptionGetStreamBasicDescription(fd)?.pointee,
              a.mFormatID == kAudioFormatLinearPCM, a.mBitsPerChannel == 16, a.mFormatFlags & kAudioFormatFlagIsFloat == 0, let bb = CMSampleBufferGetDataBuffer(sb) else { return sb }
        let dl = CMBlockBufferGetDataLength(bb), n = dl / 2
        guard n > 0 else { return sb }
        var t = [Int16](repeating: 0, count: n)
        guard t.withUnsafeMutableBytes({ CMBlockBufferCopyDataBytes(bb, atOffset: 0, dataLength: n * 2, destination: $0.baseAddress!) }) == noErr else { return sb }
        let u = ust, wzm = u.l("wzm") ?? 0, szum = u.b("szum"), zmiana = wzm != 0 || szum
        let g = pow(10, wzm / 20), fs = a.mSampleRate > 0 ? a.mSampleRate : 44_100, kanaly = max(1, Int(a.mChannelsPerFrame))
        // Filtr dolnozaporowy 110 Hz (szum wiatru, buczenie) i łagodne ściszanie przerw między zdaniami.
        let al = exp(-2 * Double.pi * 110 / fs), opada = exp(-1 / (0.12 * fs)), wolno = 1 - exp(-1 / (0.05 * fs))
        var maks = 0.0
        for i in 0..<n {
            var x = Double(t[i]) / 32768
            if zmiana {
                if szum, kanaly == 1 {
                    let y1 = al * (hy + x - hx); hx = x; hy = y1
                    let y2 = al * (hy2 + y1 - hx2); hx2 = y1; hy2 = y2
                    x = y2
                    obwiednia = max(abs(x), obwiednia * opada)
                    let cel = obwiednia > 0.008 ? 1 : max(0.25, obwiednia / 0.008)
                    bramka += (cel - bramka) * (cel > bramka ? min(1, wolno * 10) : wolno)
                    x *= bramka
                }
                x *= g
                let m = abs(x)
                if m > 0.8 { x = (x < 0 ? -1 : 1) * (0.8 + 0.19 * tanh((m - 0.8) / 0.19)) } // miękki ogranicznik zamiast trzasków
                t[i] = Int16(max(-32767, min(32767, x * 32767)))
            }
            maks = max(maks, abs(x))
        }
        szczyt = max(szczyt, maks)
        let s = CMSampleBufferGetPresentationTimeStamp(sb).seconds
        if s - ostMik >= 0.1 {
            ostMik = s
            let db = 20 * log10(szczyt + 1e-5); szczyt = 0
            pod { _miara.mik = max(db, (_miara.mik ?? -90) - 2.5) }
        }
        guard zmiana else { return sb }
        var nowy: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: dl, blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
                                                 offsetToData: 0, dataLength: dl, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &nowy) == noErr, let nowy,
              t.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: nowy, offsetIntoDestination: 0, dataLength: n * 2) }) == noErr else { return sb }
        var wyn: CMSampleBuffer?
        guard CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: kCFAllocatorDefault, dataBuffer: nowy, formatDescription: fd, sampleCount: CMSampleBufferGetNumSamples(sb),
                                                                  presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(sb), packetDescriptions: nil, sampleBufferOut: &wyn) == noErr, let wyn else { return sb }
        return wyn
    }
}

// MARK: - Model: zmiany z telefonu i od reżysera

extension LiveModel {
    /// Zmiana na telefonie: od razu w aparacie, a do serwera zebrane zmiany najwyżej co 150 ms. nil = automat.
    func apUstaw(_ zm: [String: Wartosc?]) {
        for (k, v) in zm {
            if k == "pkt" { apUst.w["pn"] = .liczba(Double(apUst.pn + 1)) }
            if let v { apUst.w[k] = v } else { apUst.w.removeValue(forKey: k) }
            if let v { apCzeka[k] = v.json } else { apCzeka[k] = NSNull() }
        }
        kamera.ustawAparat(apUst)
        ltvJakosc()
        wyslijAparat()
    }

    func apReset() {
        apUst = UstAparatu(); apCzeka = [:]
        kamera.ustawAparat(apUst)
        ltvJakosc()
        guard let id = t?.id else { return }
        apLeci = true
        Task {
            if let j = try? await api.wyslij(["op": "steruj", "id": id, "kam": kam, "ust": NSNull()]), let n = try? api.transmisja(j) { t = n; apLeci = false; apPrzyjmij(n.kamery.first { $0.id == kam }?.ust) }
            apLeci = false
        }
    }

    private func wyslijAparat() {
        guard !apLeci, let id = t?.id, !kam.isEmpty else { return }
        apLeci = true
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            while !apCzeka.isEmpty {
                let co = apCzeka
                apCzeka = [:]
                do {
                    let n = try api.transmisja(try await api.wyslij(["op": "steruj", "id": id, "kam": kam, "ust": co]))
                    t = n
                    if apCzeka.isEmpty, let u = n.kamery.first(where: { $0.id == kam })?.ust { apLeci = false; apPrzyjmij(u, moje: true) }
                } catch { blad = error.localizedDescription }
            }
            apLeci = false
        }
    }

    /// Ustawienia z serwera (metadane pokoju, odpytanie, odpowiedź na zmianę). Starsze niż już nałożone pomijamy.
    func apPrzyjmij(_ u: UstAparatu?, moje: Bool = false) {
        guard let u, !apLeci, u.n > apN else { return }
        let pierwsze = apN < 0
        apN = u.n
        guard u != apUst else { return }
        apUst = u
        kamera.ustawAparat(u)
        ltvJakosc()
        if u.b("rez"), !pierwsze, !moje {
            apInfo = "Reżyser zmienia ustawienia Twojej kamery"
            apInfoZadanie?.cancel()
            apInfoZadanie = Task { try? await Task.sleep(for: .seconds(3.5)); if !Task.isCancelled { apInfo = "" } }
        }
    }

    /// Metadane pokoju LiveTVML: zmiana reżysera działa od razu, a nie po 2 s.
    func apMeta(_ s: String?) {
        struct Kam: Decodable { let ust: UstAparatu? }
        struct Meta: Decodable { let kamery: [String: Kam]? }
        guard let d = s?.data(using: .utf8), let m = try? JSONDecoder().decode(Meta.self, from: d) else { return }
        apPrzyjmij(m.kamery?[kam]?.ust)
    }

    /// Podpowiedzi z gotową poprawką (te same progi co w reżyserce).
    var apRady: [(String, [String: Wartosc?]?)] {
        let z = kamera.aparat.miara, m = kamera.aparat.moze
        var r: [(String, [String: Wartosc?]?)] = []
        let j = apUst.l("jasn") ?? 0, w = apUst.l("wzm") ?? 0
        func jasniej(_ d: Double) -> [String: Wartosc?] { ["eksp": nil, "iso": nil, "mig": nil, "jasn": .liczba(max(m.jasn.lowerBound, min(m.jasn.upperBound, j + d)))] }
        if let x = z.jasn, x < 0.17 { r.append(("Za ciemno", j < m.jasn.upperBound ? jasniej(1) : nil)) }
        else if let x = z.jasn, x > 0.84 { r.append(("Za jasno", j > m.jasn.lowerBound ? jasniej(-1) : nil)) }
        if z.nieostro {
            // Telefon najpierw poprawia sam; o pomoc prosi dopiero, gdy mu się nie uda.
            if z.lapie { r.append(("Łapię ostrość…", nil)) }
            else {
                let blisko = z.umieOstrzyc && (apUst.s("ostr") ?? "auto") == "auto" && (z.ostrV ?? 1) < 0.12
                r.append((blisko ? "Za blisko, odsuń telefon" : "Brak ostrości", z.umieOstrzyc ? ["ostr": nil, "ostr_v": nil, "pkt": .lista([0.5, 0.5])] : nil))
            }
        }
        if let x = z.mik, x < -42 { r.append(("Cicho", w < 24 ? ["wzm": .liczba(min(24, w + 6))] : nil)) }
        else if let x = z.mik, x > -1 { r.append(("Dźwięk za głośny", w > -24 ? ["wzm": .liczba(max(-24, w - 6))] : nil)) }
        if teren.mikrofonOdpadl { r.insert(("Mikrofon odłączony, nagrywa telefon", nil), at: 0) }
        if teren.slabeLacze { r.append(("Słaby internet", apUst.s("jak") == "oszcz" ? nil : ["jak": .tekst("oszcz")])) }
        if z.goracy { r.append(("Telefon jest gorący", (apUst.l("kl") ?? 30) > 30 ? ["kl": .liczba(30), "roz": .tekst("1080")] : nil)) }
        return r
    }

    func imie(_ k: LiveKamera) -> String {
        let domyslna = k.nazwa.range(of: #"^Kamera \d+$"#, options: .regularExpression) != nil
        return domyslna && !k.kto.isEmpty ? String(k.kto.split(separator: " ").first ?? "Kamera") : k.nazwa
    }

    /// Czat z ekipą, gdy nie można mówić.
    func czatWyslij(_ tekst: String, do doKogo: String) async -> Bool {
        let s = tekst.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, let id = t?.id else { return false }
        do {
            _ = try await api.wyslij(["op": "ik_wyslij", "id": id, "kam": kam, "do": doKogo, "tekst": String(s.prefix(300))])
            ikLog.insert(IkWiad(od: "ja", kto: "", doKogo: doKogo, typ: "tekst", tekst: s, at: Date(), dl: 0), at: 0)
            return true
        } catch { blad = error.localizedDescription; return false }
    }
}

// MARK: - Panel ustawień na telefonie

struct PanelAparatu: View {
    @ObservedObject var m: LiveModel
    let live: Bool
    @State private var zakladka = "obraz"
    /// Wybrane pokrętło: ostr, iso, mig, jasn, bal.
    @State private var pro = "ostr"
    @AppStorage("tvml_ap_siatka") private var siatka = false
    @AppStorage("tvml_ap_poziomica") private var poziomica = false
    @AppStorage("tvml_ap_zebra") private var zebra = false
    @AppStorage("tvml_ap_kontury") private var kontury = false
    @AppStorage("tvml_ap_zdalnie") private var zdalnie = true

    var body: some View {
        // Możliwości i pomiary zmieniają się same, więc panel odświeża się co pół sekundy.
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in tresc(m.kamera.aparat.moze, m.kamera.aparat.miara) }
            .frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(.white)
            .onChange(of: zebra) { m.kamera.aparat.pomoce(zebra: zebra, kontury: kontury) }
            .onChange(of: kontury) { m.kamera.aparat.pomoce(zebra: zebra, kontury: kontury) }
    }

    private func tresc(_ mo: MozeAparat, _ z: MiaraAparatu) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(m.apRady.enumerated()), id: \.offset) { _, r in
                HStack {
                    Text(r.0).font(.subheadline.weight(.semibold))
                    Spacer()
                    if let p = r.1 { Button("Popraw") { m.apUstaw(p) }.font(.subheadline.weight(.bold)).foregroundStyle(.black).padding(.horizontal, 16).frame(minHeight: 44).background(.white, in: RoundedRectangle(cornerRadius: 12)) }
                }
                .padding(.leading, 14).padding(5).frame(minHeight: 54).background(Kolory.hex(0x7A4B00), in: RoundedRectangle(cornerRadius: 16))
            }
            Picker("Ustawienia", selection: $zakladka) { Text("Obraz").tag("obraz"); Text("Kolory").tag("kolory"); Text("Dźwięk").tag("dzwiek"); Text("Pomoce").tag("pomoce") }.pickerStyle(.segmented)
            switch zakladka {
            case "kolory": kolory(mo, z)
            case "dzwiek": dzwiek(z)
            case "pomoce": pomoce
            default: obraz(mo, z)
            }
            if m.apUst.zmienione { Button("Przywróć ustawienia automatyczne") { m.apReset() }.buttonStyle(PrzyciskDuzy(tlo: nil, kolor: .white)) }
        }
    }

    // MARK: pasek jak w kamerze: AF/MF, ISO, migawka, EV, WB (Karol 15.12)

    private func tryb(_ p: String) -> String { m.apUst.s(p) ?? "auto" }
    private func napisTrybu(_ p: String) -> String { tryb(p) == "stala" ? "Blokada" : "Auto" }
    private func opisOstrosci(_ v: Double) -> String { v < 0.03 ? "blisko" : v > 0.97 ? "daleko" : "\(Int(v * 100))%" }
    private func opisEV(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false))) }

    private func kafelPro(_ p: String, _ nazwa: String, _ wartosc: String, reczne: Bool) -> some View {
        let on = pro == p
        return Button { pro = p } label: {
            VStack(spacing: 2) {
                Text(nazwa).font(.caption.weight(.bold))
                Text(wartosc).font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(on ? Color.black : reczne ? Kolory.zloty : Color.white)
            }
            .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 2).frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(on ? Color.black : Color.white)
            .background(on ? Color.white : Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private func pasekPro(_ mo: MozeAparat, _ z: MiaraAparatu) -> some View {
        let re = tryb("eksp") == "reczna"
        let mf = tryb("ostr") == "reczna"
        let iso = re ? (m.apUst.l("iso") ?? z.iso) : z.iso
        let mig = re ? (m.apUst.l("mig") ?? z.mig) : z.mig
        let kel = tryb("bal") == "reczna" ? m.apUst.l("kel") : z.kel
        HStack(spacing: 5) {
            kafelPro("ostr", mf ? "MF" : "AF", mf ? opisOstrosci(m.apUst.l("ostr_v") ?? 0.5) : napisTrybu("ostr"), reczne: tryb("ostr") != "auto")
            if mo.reczna {
                kafelPro("iso", "ISO", iso.map { "\(Int($0))" } ?? "Auto", reczne: tryb("eksp") != "auto")
                kafelPro("mig", "Migawka", mig.map { "1/\(Int($0.rounded()))" } ?? "Auto", reczne: tryb("eksp") != "auto")
            }
            kafelPro("jasn", "EV", re ? "–" : opisEV(m.apUst.l("jasn") ?? 0), reczne: !re && (m.apUst.l("jasn") ?? 0) != 0)
            kafelPro("bal", "WB", kel.map { "\(Int(($0 / 50).rounded()) * 50) K" } ?? "Auto", reczne: tryb("bal") != "auto")
        }
        switch pro {
        case "iso", "mig": ekspozycja(mo, z, re)
        case "jasn":
            if re { opis("EV działa przy automatycznej jasności. Teraz ISO i migawka są ręczne.") }
            else if mo.jasn.upperBound > mo.jasn.lowerBound { suwak("Jaśniej, ciemniej", "jasn", mo.jasn, 0.1, 0) { opisEV($0) } }
        case "bal": biel(mo, z)
        default:
            wybor("Ostrość", "ostr", [("auto", "AF"), ("stala", "Zablokuj")] + (mo.ostr ? [("reczna", "MF")] : []), "auto") { v in ["ostr_v": v == "reczna" ? .liczba(z.ostrV ?? 0.5) : nil] }
            if mo.ostr, mf {
                suwak("Odległość", "ostr_v", 0...1, 0.01, 0.5) { opisOstrosci($0) }
                Toggle("Zaznacz ostre krawędzie", isOn: $kontury).tint(.green)
            }
            if mo.pkt { opis("Dotknij obrazu, żeby ustawić ostrość na to miejsce.") }
        }
    }

    @ViewBuilder private func ekspozycja(_ mo: MozeAparat, _ z: MiaraAparatu, _ re: Bool) -> some View {
        wybor("ISO i migawka", "eksp", [("auto", "Auto"), ("stala", "Zablokuj")] + (mo.reczna ? [("reczna", "Ręcznie")] : []), "auto") { v in
            v == "reczna" ? ["iso": .liczba((z.iso ?? mo.iso.lowerBound).rounded()), "mig": .liczba((z.mig ?? 50).rounded())] : ["iso": nil, "mig": nil]
        }
        if re, pro == "iso" { suwak("Czułość", "iso", mo.iso, 1, mo.iso.lowerBound) { "ISO \(Int($0))" } }
        if re, pro == "mig" {
            let czasy = [25, 30, 50, 60, 100, 125, 200, 250, 500, 1000, 2000, 4000].filter { mo.mig.contains(Double($0)) }
            let teraz = m.apUst.l("mig") ?? 50
            let nr = czasy.indices.min { abs(Double(czasy[$0]) - teraz) < abs(Double(czasy[$1]) - teraz) } ?? 0
            if czasy.count > 1 {
                HStack { Text("Czas migawki"); Spacer(); Text("1/\(czasy[nr]) s").monospacedDigit().fontWeight(.semibold) }.font(.subheadline).accessibilityHidden(true)
                Slider(value: Binding(get: { Double(nr) }, set: { m.apUstaw(["mig": .liczba(Double(czasy[Int($0.rounded())]))]) }), in: 0...Double(czasy.count - 1), step: 1) { Text("Czas migawki") }
                    .tint(Kolory.zloty).accessibilityValue("1/\(czasy[nr]) s")
            }
        }
        opis(re ? "ISO i migawka są teraz ręczne. Przy lampach najlepiej 1/50 albo 1/100, wtedy obraz nie miga." : "Ręcznie ustawia się ISO i migawkę razem.")
    }

    @ViewBuilder private func biel(_ mo: MozeAparat, _ z: MiaraAparatu) -> some View {
        wybor("Balans bieli", "bal", [("auto", "Auto"), ("stala", "Zablokuj")] + (mo.kel ? [("reczna", "Ręcznie")] : []), "auto") { v in ["kel": v == "reczna" ? .liczba(max(2500, min(8500, (z.kel ?? 5000).rounded()))) : nil] }
        if mo.kel, m.apUst.s("bal") == "reczna" { suwak("Temperatura", "kel", 2500...8500, 50, 5000) { "\(Int($0)) K" } }
    }

    @ViewBuilder private func obraz(_ mo: MozeAparat, _ z: MiaraAparatu) -> some View {
        pasekPro(mo, z)
        podpis("Aparat")
        Picker("Aparat", selection: Binding(get: { m.przedni }, set: { p in m.przedni = p; Task { await m.steruj(["kam": m.kam, "obiektyw": p ? "przod" : "tyl"]) } })) {
            Text("Tylny").tag(false); Text("Przedni").tag(true)
        }.pickerStyle(.segmented)
        if mo.ob.count > 1 { wybor("Obiektyw", "ob", mo.ob.map { ($0, ["szeroki": "Szeroki", "glowny": "Główny", "tele": "Tele"][$0] ?? $0) }, "glowny") { _ in ["zoom": nil] } }
        if mo.zoom.upperBound > 1 { suwak("Zoom", "zoom", mo.zoom, 0.1, 1) { $0.formatted(.number.precision(.fractionLength(1))) + "×" } }
        if mo.lampa { suwak("Lampa", "lampa", 0...1, 0.1, 0) { $0 > 0 ? "\(Int($0 * 100))%" : "wyłączona" } }
        if mo.stab.count > 1 { wybor("Stabilizacja", "stab", mo.stab.map { ($0, ["brak": "Brak", "zwykla": "Zwykła", "kinowa": "Kinowa"][$0] ?? $0) }, "zwykla") }
        if mo.hdr { przelacznik("HDR", "hdr") }
        if mo.roz.count > 1 {
            wybor("Rozdzielczość", "roz", mo.roz.map { ($0, $0 == "4k" ? "4K" : $0 + "p") }, "1080")
            if m.apUst.s("roz") == "4k" { opis("4K zapisuje się w nagraniu z telefonu. Na żywo idzie 1080p.") }
        }
        if mo.kl.count > 1 {
            podpis("Klatki na sekundę")
            Picker("Klatki na sekundę", selection: Binding(get: { Int(m.apUst.l("kl") ?? 30) }, set: { m.apUstaw(["kl": .liczba(Double($0))]) })) { ForEach(mo.kl, id: \.self) { Text("\($0)").tag($0) } }.pickerStyle(.segmented)
            if (m.apUst.l("kl") ?? 30) > 30 { opis("Więcej niż 30 klatek zapisuje się w nagraniu z telefonu. Na żywo idzie 30.") }
        }
        wybor("Jakość wysyłania", "jak", [("oszcz", "Oszczędna"), ("norm", "Normalna"), ("wys", "Wysoka")], "norm")
    }

    @ViewBuilder private func kolory(_ mo: MozeAparat, _ z: MiaraAparatu) -> some View {
        suwak("Ciepło", "ciep", -100...100, 1, 0) { "\(Int($0))" }
        suwak("Kontrast", "kontr", -100...100, 1, 0) { "\(Int($0))" }
        suwak("Nasycenie", "nasyc", -100...100, 1, 0) { "\(Int($0))" }
    }

    @ViewBuilder private func dzwiek(_ z: MiaraAparatu) -> some View {
        podpis("Mikrofon")
        ForEach(m.teren.mikrofony) { x in
            let on = x.nazwa == m.teren.mikrofon
            Button { m.teren.wybierzMikrofon(x.id) } label: {
                HStack {
                    Text(x.nazwa).font(.headline)
                    Spacer()
                    if on { Label("Nagrywa", systemImage: "checkmark").font(.subheadline.weight(.bold)) }
                }
                .padding(.horizontal, 14).frame(minHeight: 50).foregroundStyle(on ? Kolory.naZlotym : .white).szklo(14, on ? Kolory.zloty : nil, dotyk: true)
            }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
        }
        if m.teren.mikrofony.count < 2 { opis("Podłącz mikrofon kablem albo odbiornik bezprzewodowy, a pojawi się tutaj.") }
        let p = max(0, min(1, ((z.mik ?? -60) + 60) / 60))
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill((z.mik ?? -60) > -3 ? Kolory.czerwony : Kolory.hex(0x3FA45B)).frame(width: g.size.width * p)
            }
        }
        .frame(height: 14).animation(.linear(duration: 0.3), value: p).accessibilityHidden(true)
        opis((z.mik ?? -60) < -42 ? "Cicho. Podejdź bliżej albo dodaj wzmocnienia." : (z.mik ?? -60) > -1 ? "Za głośno, dźwięk się przesterowuje." : "Poziom jest dobry.")
        suwak("Wzmocnienie", "wzm", -24...24, 1, 0) { "\(Int($0)) dB" }
        przelacznik("Redukcja szumu", "szum")
        opis("Wycina buczenie i wiatr oraz ścisza tło w przerwach między zdaniami.")
    }

    @ViewBuilder private var pomoce: some View {
        opis("Widać je tylko na Twoim telefonie.")
        Toggle("Siatka", isOn: $siatka).tint(.green)
        Toggle("Poziomica", isOn: $poziomica).tint(.green)
        Toggle("Pasy na prześwietleniach", isOn: $zebra).tint(.green)
        Toggle("Zaznacz ostre krawędzie", isOn: $kontury).tint(.green)
        if !live { Toggle("Reżyser może ustawiać mój aparat", isOn: $zdalnie).tint(.green) }
    }

    private func podpis(_ s: String) -> some View { Text(s).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.75)) }
    private func opis(_ s: String) -> some View { Text(s).font(.footnote).foregroundStyle(.white.opacity(0.75)) }

    @ViewBuilder private func wybor(_ nazwa: String, _ p: String, _ opcje: [(String, String)], _ dom: String, _ razem: @escaping (String) -> [String: Wartosc?] = { _ in [:] }) -> some View {
        podpis(nazwa)
        Picker(nazwa, selection: Binding(get: { m.apUst.s(p) ?? dom }, set: { v in
            var zm = razem(v)
            zm[p] = .some(v == "auto" ? nil : .tekst(v))
            m.apUstaw(zm)
        })) { ForEach(opcje, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.segmented)
    }

    private func suwak(_ nazwa: String, _ p: String, _ zakres: ClosedRange<Double>, _ krok: Double, _ dom: Double, _ opis: @escaping (Double) -> String) -> some View {
        let v = max(zakres.lowerBound, min(zakres.upperBound, m.apUst.l(p) ?? dom))
        return VStack(spacing: 2) {
            HStack { Text(nazwa); Spacer(); Text(opis(v)).monospacedDigit().fontWeight(.semibold) }.font(.subheadline).accessibilityHidden(true)
            Slider(value: Binding(get: { v }, set: { m.apUstaw([p: .liczba(($0 / krok).rounded() * krok)]) }), in: zakres) { Text(nazwa) }
                .tint(Kolory.zloty).accessibilityValue(opis(v))
        }
    }

    private func przelacznik(_ nazwa: String, _ p: String) -> some View {
        Toggle(nazwa, isOn: Binding(get: { m.apUst.b(p) }, set: { m.apUstaw([p: .logika($0)]) })).tint(.green)
    }
}

// MARK: - Dotknięcie, zoom palcami, siatka i poziomica na kadrze

/// Kąt telefonu względem poziomu (bez zapisywania czegokolwiek).
@MainActor
final class Poziomica: ObservableObject {
    @Published var kat = 0.0
    private let ruch = CMMotionManager()
    func start() {
        guard ruch.isDeviceMotionAvailable, !ruch.isDeviceMotionActive else { return }
        ruch.deviceMotionUpdateInterval = 0.1
        ruch.startDeviceMotionUpdates(to: .main) { [weak self] d, _ in
            guard let g = d?.gravity, abs(g.z) < 0.9 else { return }
            let a = atan2(g.x, -g.y) * 180 / .pi
            let odchylka = a - (a / 90).rounded() * 90
            MainActor.assumeIsolated { self?.kat = odchylka }
        }
    }
    func stop() { ruch.stopDeviceMotionUpdates() }
}

struct NakladkaAparatu: View {
    @ObservedObject var m: LiveModel
    @StateObject private var poz = Poziomica()
    @AppStorage("tvml_ap_siatka") private var siatka = false
    @AppStorage("tvml_ap_poziomica") private var poziomica = false
    @State private var cel: CGPoint?
    @State private var zoomOd: Double?
    @State private var gasnie: Task<Void, Never>?

    var body: some View {
        GeometryReader { g in
            let r = kadr(g.size)
            ZStack {
                Color.clear.contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { e in dotkniecie(e.location, r) })
                    .simultaneousGesture(MagnifyGesture()
                        .onChanged { e in
                            let od = zoomOd ?? (m.apUst.l("zoom") ?? 1), z = m.kamera.aparat.moze.zoom
                            zoomOd = od
                            m.apUstaw(["zoom": .liczba((max(z.lowerBound, min(z.upperBound, od * e.magnification)) * 10).rounded() / 10)])
                        }
                        .onEnded { _ in zoomOd = nil })
                if siatka {
                    Path { p in
                        for i in [1.0, 2.0] {
                            p.move(to: CGPoint(x: r.minX + r.width * i / 3, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + r.width * i / 3, y: r.maxY))
                            p.move(to: CGPoint(x: r.minX, y: r.minY + r.height * i / 3)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * i / 3))
                        }
                    }
                    .stroke(.white.opacity(0.55), lineWidth: 1).allowsHitTesting(false)
                }
                if poziomica {
                    Capsule().fill(abs(poz.kat) < 1 ? Color.green : .white).frame(width: r.width * 0.3, height: 3)
                        .rotationEffect(.degrees(-poz.kat)).position(x: r.midX, y: r.midY).allowsHitTesting(false)
                }
                if let c = cel {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(Kolory.zloty, lineWidth: 2).frame(width: 74, height: 74).position(c).allowsHitTesting(false).transition(.opacity)
                }
            }
        }
        .onAppear { if poziomica { poz.start() } }
        .onDisappear { poz.stop() }
        .onChange(of: poziomica) { if poziomica { poz.start() } else { poz.stop() } }
        .accessibilityHidden(true)
    }

    /// Gdzie w oknie leży obraz (telefon trzymany inaczej niż format ma czarne pasy po bokach).
    private func kadr(_ s: CGSize) -> CGRect {
        let a: CGFloat = (m.trzymanyPionowo ?? m.pionowo) ? 9.0 / 16 : 16.0 / 9
        let w = min(s.width, s.height * a), h = w / a
        return CGRect(x: (s.width - w) / 2, y: (s.height - h) / 2, width: w, height: h)
    }

    private func dotkniecie(_ p: CGPoint, _ r: CGRect) {
        guard r.contains(p), m.kamera.aparat.moze.pkt else { return }
        var x = (p.x - r.minX) / r.width
        // Zwykły podgląd przedniej kamery jest lustrzany, a obraz na antenie nie.
        if m.przedni, !m.kamera.aparat.wlasnyPodglad { x = 1 - x }
        m.apUstaw(["pkt": .lista([Double(x), Double((p.y - r.minY) / r.height)]), "ostr": nil, "ostr_v": nil])
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.easeOut(duration: 0.15)) { cel = p }
        gasnie?.cancel()
        gasnie = Task { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { withAnimation { cel = nil } } }
    }
}

/// Czat z ekipą na telefonie.
struct CzatEkipy: View {
    @ObservedObject var m: LiveModel
    let doKogo: String
    let nazwa: String
    @State private var tekst = ""
    @State private var wysylam = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(m.ikLog.filter { $0.typ == "tekst" }.prefix(6).reversed())) { w in
                (Text(w.od == "ja" ? "Ty: " : "\(w.kto.isEmpty ? m.ikNazwa(w.od) : String(w.kto.split(separator: " ").first ?? "")): ").bold().foregroundColor(Kolory.zloty) + Text(w.tekst))
                    .font(.subheadline)
            }
            HStack(spacing: 8) {
                TextField("Napisz: \(nazwa)", text: $tekst).submitLabel(.send).onSubmit(wyslij)
                    .padding(.horizontal, 14).frame(minHeight: 48).background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                Button("Wyślij", action: wyslij).font(.subheadline.weight(.bold)).foregroundStyle(Kolory.naZlotym)
                    .padding(.horizontal, 16).frame(minHeight: 48).background(Kolory.zloty.gradient, in: RoundedRectangle(cornerRadius: 14))
                    .disabled(wysylam || tekst.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func wyslij() {
        let s = tekst
        guard !wysylam else { return }
        wysylam = true
        Task { if await m.czatWyslij(s, do: doKogo), tekst == s { tekst = "" }; wysylam = false }
    }
}

/// Poziomy dźwięku pionowo przy krawędzi obrazu (Karol 15.12): mikrofon zawsze, obok muzyka, gdy gra. Szary = widzowie tego nie słyszą.
struct WskaznikiDzwieku: View {
    @ObservedObject var m: LiveModel
    let mikWylaczony: Bool
    let muzyka: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.12)) { _ in
            HStack(alignment: .bottom, spacing: 2) {
                slupek(m.kamera.aparat.miara.mik ?? -60, mikWylaczony ? "mic.slash.fill" : "mic.fill", szary: mikWylaczony)
                if muzyka { slupek(m.odsluch.poziom, "music.note", szary: false) }
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 1.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((mikWylaczony ? "Mikrofon, widzowie go teraz nie słyszą" : "Poziom mikrofonu") + (muzyka ? " i muzyki" : ""))
    }

    private func slupek(_ db: Double, _ ikona: String, szary: Bool) -> some View {
        let pali = Int((max(0, min(1, (db + 54) / 54)) * 10).rounded())
        return VStack(spacing: 2) {
            ForEach((0..<10).reversed(), id: \.self) { i in
                RoundedRectangle(cornerRadius: 1).fill(i < pali ? barwa(i, szary) : Color.white.opacity(0.35)).frame(width: 4, height: 4)
            }
            Image(systemName: ikona).font(.system(size: 10, weight: .bold)).frame(height: 14)
        }
        .frame(width: 14)
    }

    private func barwa(_ i: Int, _ szary: Bool) -> Color { szary ? .white.opacity(0.6) : i >= 9 ? Kolory.czerwony : i >= 7 ? Kolory.zloty : Kolory.hex(0x4CC26B) }
}

/// Ostrzeżenia na samym obrazie (Karol 15.12): brak ostrości, za ciemno, za jasno, dźwięk. Dotknięcie od razu poprawia.
struct WskazowkiObrazu: View {
    @ObservedObject var m: LiveModel
    let cisza: Bool
    /// Przy otwartym panelu obraz jest mniejszy, więc mieści się jedno ostrzeżenie.
    var ile = 2
    /// Od kiedy trwa dany problem, żeby chwilowy ruch ręki nie migał ostrzeżeniem.
    private final class Pamiec { var od: [String: Date] = [:] }
    @State private var pamiec = Pamiec()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { c in
            VStack(alignment: .leading, spacing: 6) {
                ForEach(trwale(c.date), id: \.self) { n in
                    let poprawka = m.apRady.first { $0.0 == n }?.1
                    Button { if let p = poprawka { m.apUstaw(p); pamiec.od[n] = nil } } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
                            Text(n)
                            if poprawka != nil { Text("Popraw").foregroundStyle(.black).padding(.horizontal, 10).padding(.vertical, 5).background(.white, in: RoundedRectangle(cornerRadius: 8)) }
                        }
                        .font(.subheadline.weight(.bold)).foregroundStyle(.white).padding(.horizontal, 12).frame(minHeight: 44)
                        .background(Kolory.hex(0x7A4B00).opacity(0.92), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain).disabled(poprawka == nil)
                }
            }
        }
    }

    private func trwale(_ teraz: Date) -> [String] {
        let dzwiek: Set<String> = ["Cicho", "Dźwięk za głośny"]
        let nazwy = m.apRady.map { $0.0 }.filter { !cisza || !dzwiek.contains($0) }
        pamiec.od = pamiec.od.filter { nazwy.contains($0.key) }
        for n in nazwy where pamiec.od[n] == nil { pamiec.od[n] = teraz }
        // Cisza między zdaniami to nie błąd, dlatego o cichym mikrofonie mówimy dopiero po 10 sekundach.
        return Array(nazwy.filter { teraz.timeIntervalSince(pamiec.od[$0] ?? teraz) >= ($0 == "Cicho" ? 10 : 1) }.prefix(ile))
    }
}

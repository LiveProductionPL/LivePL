// Studio — Na żywo na iPhonie (Karol 14.12.2026): reporter nadaje z telefonu na Facebook TVML, reżyser (opcjonalnie)
// steruje z panelu. Projekt: Figma „Panel TVML — aplikacja natywna” 7:3 (przygotowanie) i 7:48 (nadawanie).
//
// Obraz: AVCaptureSession (tylna kamera 1080p30 + mikrofon) → AVAssetWriter w trybie HLS (fMP4): raz segment
// inicjujący (op init), potem kawałki ~2 s (op kawalek) wysyłane po kolei przez HTTPS na tvml.pl (Cloudflare).
// Serwer (backend/lib/live.php + live_worker.php) skleja obraz z belkami TVML i wysyła na Facebooka w 1080p.
// W LiveTVML obraz idzie na żywo, a surówka zapisuje się na telefonie i po transmisji leci na tvml.pl (NagraniaLive.swift).
import AVFoundation
import CoreImage
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// MARK: - API (tvml-db.php?action=live)

struct LiveKamera: Decodable, Identifiable, Equatable {
    let id: String
    let nazwa: String
    let kto: String
    let moja: Bool
    let zywa: Bool
    /// Reżyser wstrzymał nadawanie z tego telefonu.
    let pauza: Bool?
    /// Reżyser wybrał obiektyw: „tyl” albo „przod”.
    let obiektyw: String?
}

struct LiveBelka: Codable, Identifiable, Equatable {
    var id: String
    var kto: String
    var funkcja: String
}

struct LiveKomentarz: Decodable, Equatable, Hashable {
    let kto: String
    let t: String
}

struct LiveFb: Decodable, Equatable { let link: String? }

struct Transmisja: Decodable, Identifiable, Equatable {
    let id: String
    let tytul: String
    let stan: String
    let format: String
    let autor: String
    let czas: Int
    let kamery: [LiveKamera]
    let wizja: String?
    /// Następne źródło (zielone tally).
    let podglad: String?
    /// Numer ostatniej wiadomości interkomu.
    let ik_n: Int?
    let logo: Bool?
    /// Program teraz nie idzie na Facebooka (tak zaczyna każda transmisja).
    let proba: Bool?
    /// Stream FB: "" | laczy | nadaje | konczy | blad. Brak pola = serwer bez przycisku.
    let fb_stan: String?
    let fb_blad: String?
    let wycisz: Bool?
    let belki: [LiveBelka]?
    let belka_na: String?
    let plansza: String?
    let napis: String?
    let rezyser: String?
    /// Reżyserka prowadzi transmisję — reporter może tylko odłączyć swój telefon.
    let rezyseria: Bool?
    /// Transmisja idzie przez LiveTVML (na żywo), a nie w kawałkach.
    let ltv: Bool?
    /// „live” = jeden telefon bez reżyserki, „rezyserka” = wiele telefonów i realizator.
    let tryb: String?
    let widzowie: Int?
    let komentarze: [LiveKomentarz]?
    let fb: LiveFb?
    let blad: String?

    var trwa: Bool { ["gotowa", "start", "nadaje", "konczy"].contains(stan) }
}

final class LiveAPI {
    let token: String
    private let adres = URL(string: "https://tvml.pl/tvml-db.php?action=live")!

    init(token: String) { self.token = token }

    func zadanie() -> URLRequest {
        var r = URLRequest(url: adres)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue(token, forHTTPHeaderField: "X-TVML-Auth")
        r.timeoutInterval = 20
        return r
    }

    func odpowiedz(_ data: Data, _ resp: URLResponse) throws -> [String: Any] {
        let kod = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if kod == 401 { throw BladAPI(opis: "Sesja wygasła — zaloguj się ponownie w panelu.", kod: kod) }
        if !(200..<300).contains(kod) || (j["success"] as? Bool) == false {
            throw BladAPI(opis: (j["message"] as? String) ?? "Błąd serwera (\(kod)).", kod: kod)
        }
        return j
    }

    func wyslij(_ body: [String: Any]) async throws -> [String: Any] {
        var r = zadanie()
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: r)
        return try odpowiedz(data, resp)
    }

    func transmisja(_ j: [String: Any]) throws -> Transmisja {
        guard let t = j["transmisja"] else { throw BladAPI(opis: "Brak odpowiedzi serwera.") }
        return try JSONDecoder().decode(Transmisja.self, from: JSONSerialization.data(withJSONObject: t))
    }

    func lista() async throws -> (fb: Bool, proba: Bool, transmisje: [Transmisja]) {
        let j = try await wyslij(["op": "lista"])
        let t = try JSONDecoder().decode([Transmisja].self, from: JSONSerialization.data(withJSONObject: j["transmisje"] ?? []))
        return ((j["fb"] as? Bool) ?? false, (j["proba"] as? Bool) ?? false, t)
    }

    /// Szybki podgląd dla reżyserki: mały JPEG z kamery (op klatka) co ~0,5 s.
    func klatka(id: String, kam: String, dane: Data) async {
        var r = zadanie()
        r.timeoutInterval = 4
        let granica = "tvml-" + UUID().uuidString
        r.setValue("multipart/form-data; boundary=\(granica)", forHTTPHeaderField: "Content-Type")
        var b = Data()
        for (n, v) in [("op", "klatka"), ("id", id), ("kam", kam)] {
            b.append("--\(granica)\r\nContent-Disposition: form-data; name=\"\(n)\"\r\n\r\n\(v)\r\n".data(using: .utf8)!)
        }
        b.append("--\(granica)\r\nContent-Disposition: form-data; name=\"plik\"; filename=\"p.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".data(using: .utf8)!)
        b.append(dane)
        b.append("\r\n--\(granica)--\r\n".data(using: .utf8)!)
        _ = try? await URLSession.shared.upload(for: r, from: b)
    }

    /// Wysyłka segmentu (op init / kawalek) jako multipart — pole „plik”, jak z panelu.
    func plik(op: String, id: String, kam: String, nr: Int, dl: Double, dane: Data) async throws -> [String: Any] {
        var r = zadanie()
        let granica = "tvml-" + UUID().uuidString
        r.setValue("multipart/form-data; boundary=\(granica)", forHTTPHeaderField: "Content-Type")
        var b = Data()
        func pole(_ n: String, _ v: String) {
            b.append("--\(granica)\r\nContent-Disposition: form-data; name=\"\(n)\"\r\n\r\n\(v)\r\n".data(using: .utf8)!)
        }
        pole("op", op); pole("id", id); pole("kam", kam); pole("nr", String(nr)); pole("dl", String(format: "%.2f", dl))
        b.append("--\(granica)\r\nContent-Disposition: form-data; name=\"plik\"; filename=\"k\(nr).mp4\"\r\nContent-Type: video/mp4\r\n\r\n".data(using: .utf8)!)
        b.append(dane)
        b.append("\r\n--\(granica)--\r\n".data(using: .utf8)!)
        let (data, resp) = try await URLSession.shared.upload(for: r, from: b)
        return try odpowiedz(data, resp)
    }
}

extension LiveAPI {
    /// Część surówki (op nagranie); bez danych = pytanie, ile serwer już ma. 409 z „od” = serwer mówi, skąd wysyłać dalej.
    func nagranie(_ pola: [String: String], _ dane: Data?) async throws -> [String: Any] {
        var r = zadanie()
        r.timeoutInterval = 120
        let granica = "tvml-" + UUID().uuidString
        r.setValue("multipart/form-data; boundary=\(granica)", forHTTPHeaderField: "Content-Type")
        var b = Data()
        for (n, v) in pola { b.append("--\(granica)\r\nContent-Disposition: form-data; name=\"\(n)\"\r\n\r\n\(v)\r\n".data(using: .utf8)!) }
        if let dane {
            b.append("--\(granica)\r\nContent-Disposition: form-data; name=\"plik\"; filename=\"nagranie.bin\"\r\nContent-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
            b.append(dane)
            b.append("\r\n".data(using: .utf8)!)
        }
        b.append("--\(granica)--\r\n".data(using: .utf8)!)
        let (data, resp) = try await URLSession.shared.upload(for: r, from: b)
        if (resp as? HTTPURLResponse)?.statusCode == 409,
           let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], j["od"] is Int { return j }
        return try odpowiedz(data, resp)
    }
}

// MARK: - Kamera i kawałki fMP4

final class Nagrywarka: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, AVAssetWriterDelegate {
    let sesja = AVCaptureSession()
    private let kolejka = DispatchQueue(label: "tvml.live.kamera")
    private let wideoWy = AVCaptureVideoDataOutput()
    private let audioWy = AVCaptureAudioDataOutput()
    private var pisarz: AVAssetWriter?
    private var wideoWe: AVAssetWriterInput?
    private var audioWe: AVAssetWriterInput?
    private var nagrywa = false
    private var pionowo = false
    private var poprzedniKoniec: CMTime = .invalid
    private var pauza = false
    private var przod = false
    /// Obraz zawsze prosto, jak w aparacie (Karol 15.12: „telefony mamy w pionie, a reżyserka pokazuje w poziomie”).
    private var koordynator: AVCaptureDevice.RotationCoordinator?
    private var kat: CGFloat = -1
    private var obrotKV: NSKeyValueObservation?
    /// Jak trzymany jest telefon (true = pionowo), wg czujnika — także przy włączonej blokadzie obrotu ekranu.
    var obrot: ((Bool) -> Void)?
    private func pilnujObrotu(_ kam: AVCaptureDevice) {
        let k = AVCaptureDevice.RotationCoordinator(device: kam, previewLayer: nil)
        koordynator = k
        kat = -1
        obrotKV = k.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.initial, .new]) { [weak self] k, _ in
            let a = Int(k.videoRotationAngleForHorizonLevelCapture.rounded())
            self?.obrot?(a % 180 != 0)
        }
    }
    private var ostKlatka: Double = 0
    private let ciKontekst = CIContext()
    /// Mały JPEG do szybkiego podglądu w reżyserce (co ~0,5 s).
    var klatka: ((Data) -> Void)?
    /// LiveTVML: obraz i dźwięk idą na żywo — wtedy bez kawałków i bez małych podglądów JPEG.
    private var ltv: LTVNadajnik?
    func ustawLtv(_ n: LTVNadajnik?) { kolejka.async { self.ltv = n } }
    /// Surówka na telefonie: (transmisja, kamera) w czasie programu, nil = nie nagrywamy.
    private var surowka: (id: String, kam: String)?
    private var plik: PlikSurowki?
    private var brakPliku = false
    /// Różnica zegara serwera i telefonu (ms) — przełączenia kamer w gotowym programie trafiają w punkt.
    private var roznica = 0.0
    var brakMiejsca: (() -> Void)?
    func ustawRoznice(_ ms: Double) { kolejka.async { self.roznica = ms } }
    func ustawSurowke(_ s: (id: String, kam: String)?) {
        kolejka.async {
            if s?.id != self.surowka?.id || s?.kam != self.surowka?.kam { self.zamknijPisarza(); self.brakPliku = false }
            self.surowka = s
        }
    }
    // interkom: osobny plik m4a z mikrofonu; w tym czasie na antenę idzie cisza
    private var ikW: AVAssetWriter?
    private var ikWe: AVAssetWriterInput?
    private var ikRuszyl = false

    /// Segment gotowy do wysłania: (czy inicjujący, dane, długość w sekundach).
    var segment: ((Bool, Data, Double) -> Void)?

    func przygotuj(pionowo: Bool) throws {
        self.pionowo = pionowo
        przod = false
        // Dźwięk: nagrywanie + interkom z głośnika (albo słuchawek Bluetooth), bez przełączania na słuchawkę rozmów.
        sesja.automaticallyConfiguresApplicationAudioSession = false
        let dzw = AVAudioSession.sharedInstance()
        try? dzw.setCategory(.playAndRecord, mode: .videoRecording, options: [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers])
        try? dzw.setActive(true)
        sesja.beginConfiguration()
        sesja.sessionPreset = .hd1920x1080
        sesja.inputs.forEach { sesja.removeInput($0) }
        sesja.outputs.forEach { sesja.removeOutput($0) }
        guard let kam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw BladAPI(opis: "Brak kamery.")
        }
        let we = try AVCaptureDeviceInput(device: kam)
        if sesja.canAddInput(we) { sesja.addInput(we) }
        if let mik = AVCaptureDevice.default(for: .audio), let m = try? AVCaptureDeviceInput(device: mik), sesja.canAddInput(m) {
            sesja.addInput(m)
        }
        try? kam.lockForConfiguration()
        kam.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
        kam.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
        kam.unlockForConfiguration()
        pilnujObrotu(kam)
        wideoWy.alwaysDiscardsLateVideoFrames = true
        wideoWy.setSampleBufferDelegate(self, queue: kolejka)
        audioWy.setSampleBufferDelegate(self, queue: kolejka)
        if sesja.canAddOutput(wideoWy) { sesja.addOutput(wideoWy) }
        if sesja.canAddOutput(audioWy) { sesja.addOutput(audioWy) }
        if let c = wideoWy.connection(with: .video) {
            // Obrót ustawia captureOutput wg poziomu (RotationCoordinator) — trzymany pionowo telefon daje pionowy obraz,
            // a serwer wpasowuje go w kadr transmisji (czarne pasy), zamiast kłaść bokiem.
            if c.isVideoStabilizationSupported { c.preferredVideoStabilizationMode = .standard }
        }
        sesja.commitConfiguration()
        kolejka.async { if !self.sesja.isRunning { self.sesja.startRunning() } }
    }

    func zacznij() { kolejka.async { self.nagrywa = true } }

    func zatrzymaj() {
        kolejka.async {
            self.nagrywa = false
            self.zamknijPisarza()
            if self.sesja.isRunning { self.sesja.stopRunning() }
        }
    }

    /// Zamyka bieżący zapis (np. po obrocie telefonu) — następna klatka zaczyna nowy z nowym segmentem inicjującym.
    private func zamknijPisarza() {
        guard let w = pisarz else { return }
        pisarz = nil; wideoWe = nil; audioWe = nil
        let f = plik; plik = nil
        // Ostatni segment przychodzi przed końcem finishWriting — dopiero wtedy zamykamy plik surówki.
        if w.status == .writing { w.finishWriting { f?.zamknij(); withExtendedLifetime(w) {} } } else { f?.zamknij() }
    }

    private func nowyPisarz(start: CMTime, w: Int, h: Int) {
        let p = AVAssetWriter(contentType: UTType(AVFileType.mp4.rawValue)!)
        p.outputFileTypeProfile = .mpeg4AppleHLS
        p.preferredOutputSegmentInterval = CMTime(seconds: 2, preferredTimescale: 1)
        p.initialSegmentStartTime = start
        // Surówka: segmenty idą prosto do pliku na telefonie, a nie do wysyłki na żywo.
        if let plik { p.delegate = plik } else { p.delegate = self }
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 6_000_000, AVVideoExpectedSourceFrameRateKey: 30,
                AVVideoMaxKeyFrameIntervalKey: 60, AVVideoMaxKeyFrameIntervalDurationKey: 2,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel, AVVideoAllowFrameReorderingKey: false,
            ],
        ])
        v.expectsMediaDataInRealTime = true
        let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128_000,
        ])
        a.expectsMediaDataInRealTime = true
        if p.canAdd(v) { p.add(v) }
        if p.canAdd(a) { p.add(a) }
        p.startWriting()
        p.startSession(atSourceTime: start)
        pisarz = p; wideoWe = v; audioWe = a
        poprzedniKoniec = start
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from connection: AVCaptureConnection) {
        let czas = CMSampleBufferGetPresentationTimeStamp(sb)
        if output === audioWy, let w = ikW, let a = ikWe {
            if !ikRuszyl { w.startWriting(); w.startSession(atSourceTime: czas); ikRuszyl = true }
            if a.isReadyForMoreMediaData { a.append(sb) }
        }
        guard nagrywa, !pauza else { return }
        if output === wideoWy {
            // Obrót wg poziomu: po zmianie kończymy zapis, żeby nowy segment miał właściwe wymiary.
            if let k = koordynator {
                let nowy = k.videoRotationAngleForHorizonLevelCapture
                if nowy != kat, let c = wideoWy.connection(with: .video), c.isVideoRotationAngleSupported(nowy) {
                    c.videoRotationAngle = nowy; kat = nowy
                    zamknijPisarza()
                    return
                }
            }
            guard let pb = CMSampleBufferGetImageBuffer(sb) else { return }
            if let n = ltv {
                n.klatka(sb)
                guard let s = surowka, !brakPliku else { return }
                if pisarz == nil {
                    let opoznienie = min(1, max(0, (CMClockGetTime(CMClockGetHostTimeClock()) - czas).seconds))
                    let ms = Int(Date().timeIntervalSince1970 * 1000 + roznica - opoznienie * 1000)
                    guard let f = PlikSurowki(id: s.id, kam: s.kam, ms: ms) else { brakPliku = true; brakMiejsca?(); return }
                    plik = f
                    nowyPisarz(start: czas, w: CVPixelBufferGetWidth(pb), h: CVPixelBufferGetHeight(pb))
                }
                if let v = wideoWe, v.isReadyForMoreMediaData { v.append(sb) }
                if pisarz?.status == .failed { WysylkaNagran.zglos(pisarz?.error); zamknijPisarza() }   // następna klatka zaczyna nową część
                return
            }
            if czas.seconds - ostKlatka >= 0.5, let kl = klatka {
                ostKlatka = czas.seconds
                let ci = CIImage(cvPixelBuffer: pb)
                let sk = 360 / max(1, ci.extent.width)
                if let d = ciKontekst.jpegRepresentation(of: ci.transformed(by: CGAffineTransform(scaleX: sk, y: sk)), colorSpace: CGColorSpaceCreateDeviceRGB(),
                                                         options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.6]) { kl(d) }
            }
            if pisarz == nil { nowyPisarz(start: czas, w: CVPixelBufferGetWidth(pb), h: CVPixelBufferGetHeight(pb)) }
            if let v = wideoWe, v.isReadyForMoreMediaData { v.append(sb) }
        } else if let n = ltv {
            // Reporter mówi do studia: na antenę cisza.
            let d = ikW != nil ? (Nagrywarka.cisza(sb) ?? sb) : sb
            n.dzwiek(d)
            if let a = audioWe, pisarz != nil, a.isReadyForMoreMediaData { a.append(d) }
        } else if let a = audioWe, pisarz != nil, a.isReadyForMoreMediaData {
            // Reporter mówi do studia: na antenę cisza (te same próbki, wyzerowane).
            if ikW != nil, let c = Nagrywarka.cisza(sb) { a.append(c) } else { a.append(sb) }
        }
    }

    /// Kopia próbek dźwięku z samymi zerami (cisza) — ten sam format i czas.
    static func cisza(_ sb: CMSampleBuffer) -> CMSampleBuffer? {
        guard let bb = CMSampleBufferGetDataBuffer(sb), let fd = CMSampleBufferGetFormatDescription(sb) else { return nil }
        let dl = CMBlockBufferGetDataLength(bb)
        var nowy: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: dl, blockAllocator: kCFAllocatorDefault,
                                                 customBlockSource: nil, offsetToData: 0, dataLength: dl, flags: kCMBlockBufferAssureMemoryNowFlag,
                                                 blockBufferOut: &nowy) == noErr, let nowy else { return nil }
        CMBlockBufferFillDataBytes(with: 0, blockBuffer: nowy, offsetIntoDestination: 0, dataLength: dl)
        var wyn: CMSampleBuffer?
        guard CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: kCFAllocatorDefault, dataBuffer: nowy, formatDescription: fd,
                                                                  sampleCount: CMSampleBufferGetNumSamples(sb),
                                                                  presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(sb),
                                                                  packetDescriptions: nil, sampleBufferOut: &wyn) == noErr else { return nil }
        return wyn
    }

    /// Reżyser wstrzymał telefon: kończymy bieżący zapis (po wznowieniu nowy segment inicjujący).
    func ustawPauze(_ p: Bool) {
        kolejka.async {
            guard p != self.pauza else { return }
            self.pauza = p
            if p { self.zamknijPisarza() }
        }
    }

    /// Reżyser przełącza aparat (tylny / przedni) — nadawanie trwa dalej.
    func ustawObiektyw(przod p: Bool) {
        kolejka.async {
            guard p != self.przod, self.sesja.isRunning else { return }
            guard let nowa = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: p ? .front : .back),
                  let we = try? AVCaptureDeviceInput(device: nowa) else { return }
            self.sesja.beginConfiguration()
            if let stara = self.sesja.inputs.compactMap({ $0 as? AVCaptureDeviceInput }).first(where: { $0.device.hasMediaType(.video) }) {
                self.sesja.removeInput(stara)
            }
            if self.sesja.canAddInput(we) { self.sesja.addInput(we) }
            try? nowa.lockForConfiguration()
            nowa.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
            nowa.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
            nowa.unlockForConfiguration()
            if let c = self.wideoWy.connection(with: .video) {
                let kat: CGFloat = self.pionowo ? 90 : 0
                if c.isVideoRotationAngleSupported(kat) { c.videoRotationAngle = kat }
                if c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = false }
            }
            self.sesja.commitConfiguration()
            self.pilnujObrotu(nowa)
            self.przod = p
        }
    }

    func ikStart(url: URL) {
        kolejka.async {
            try? FileManager.default.removeItem(at: url)
            guard let w = try? AVAssetWriter(outputURL: url, fileType: .m4a) else { return }
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000,
            ])
            a.expectsMediaDataInRealTime = true
            guard w.canAdd(a) else { return }
            w.add(a)
            self.ikW = w; self.ikWe = a; self.ikRuszyl = false
        }
    }

    func ikStop(_ gotowe: @escaping (URL?) -> Void) {
        kolejka.async {
            guard let w = self.ikW, let a = self.ikWe, self.ikRuszyl else { self.ikW = nil; self.ikWe = nil; gotowe(nil); return }
            self.ikW = nil; self.ikWe = nil
            a.markAsFinished()
            w.finishWriting { gotowe(w.status == .completed ? w.outputURL : nil) }
        }
    }

    func assetWriter(_ writer: AVAssetWriter, didOutputSegmentData segmentData: Data, segmentType: AVAssetSegmentType, segmentReport: AVAssetSegmentReport?) {
        if segmentType == .initialization { segment?(true, segmentData, 0); return }
        var dl = 2.0
        if let r = segmentReport?.trackReports.first(where: { $0.mediaType == .video }) {
            dl = max(0.3, min(6, r.duration.seconds))
        }
        segment?(false, segmentData, dl)
    }
}

/// Podgląd z kamery (AVCaptureVideoPreviewLayer).
struct PodgladKamery: UIViewRepresentable {
    let sesja: AVCaptureSession
    let pionowo: Bool

    final class Widok: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var warstwa: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var koordynator: AVCaptureDevice.RotationCoordinator?
        var obserwacja: NSKeyValueObservation?
        var urzadzenie: AVCaptureDevice?

        /// Podgląd zawsze prosto (jak w aparacie), także po zmianie obiektywu.
        func ustawObrot() {
            let kam = warstwa.session?.inputs.compactMap { ($0 as? AVCaptureDeviceInput)?.device }.first { $0.hasMediaType(.video) }
            guard let kam, kam != urzadzenie else { return }
            urzadzenie = kam
            let k = AVCaptureDevice.RotationCoordinator(device: kam, previewLayer: warstwa)
            koordynator = k
            let ustaw = { [weak self] in
                guard let c = self?.warstwa.connection else { return }
                let a = k.videoRotationAngleForHorizonLevelPreview
                if c.isVideoRotationAngleSupported(a) { c.videoRotationAngle = a }
            }
            ustaw()
            obserwacja = k.observe(\.videoRotationAngleForHorizonLevelPreview) { _, _ in DispatchQueue.main.async { ustaw() } }
        }
    }

    func makeUIView(context: Context) -> Widok {
        let v = Widok()
        v.warstwa.session = sesja
        v.warstwa.videoGravity = .resizeAspect
        v.backgroundColor = .black
        return v
    }

    func updateUIView(_ v: Widok, context: Context) {
        DispatchQueue.main.async { v.ustawObrot() }
    }
}

// MARK: - Model ekranu

@MainActor
final class LiveModel: ObservableObject {
    let api: LiveAPI
    @Published var fb = true
    @Published var trwajace: [Transmisja] = []
    @Published var t: Transmisja?
    @Published var kam = ""
    @Published var blad: String?
    @Published var pracuje = false
    @Published var wyslane = 0
    @Published var kolejka = 0
    @Published var polaczenie = true
    @Published var naWizji = true
    // przygotowanie
    @Published var tytul = ""
    @Published var kto = ""
    @Published var funkcja = ""
    /// Domyślnie poziomo (Karol 15.12); pion tylko z wyboru. Telefon trzymany inaczej = napis „Obróć telefon”.
    @Published var pionowo = false
    private var formatReczny = false
    @Published var trzymanyPionowo: Bool?

    /// Co napisać, gdy telefon jest trzymany inaczej niż format transmisji (nil = trzymany dobrze).
    var obrocTelefon: String? {
        guard let p = trzymanyPionowo else { return nil }
        let cel = t.map { $0.format == "pionowy" } ?? pionowo
        return p == cel ? nil : (cel ? "Obróć telefon pionowo" : "Obróć telefon poziomo")
    }
    /// Ekran startowy: „live”, „studio” albo „rezyserka”.
    @Published var tryb = "live"
    @Published var logo = true
    /// Ten telefon tylko reżyseruje (bez własnej kamery).
    @Published var bezKamery = false
    // tally i interkom (Interkom.swift)
    @Published var naPodgladzie = false
    @Published var wstrzymana = false
    @Published var ikLog: [IkWiad] = []
    @Published var kanal = "studio"
    @Published var mowie = false
    var ikN = -1
    var ikPyta = false
    var ikOd = Date()
    var ikDo = "studio"
    let odtwarzacz = IkOdtwarzacz()
    let mikrofon = IkMikrofon()
    /// Losowy znacznik tego telefonu (tylko lokalnie): kilka telefonów jednej osoby = osobne kamery.
    let urz: String = {
        if let u = UserDefaults.standard.string(forKey: "tvml_live_urz"), u.count >= 8 { return u }
        let u = String(UUID().uuidString.lowercased().filter { $0.isLetter || $0.isNumber }.prefix(16))
        UserDefaults.standard.set(u, forKey: "tvml_live_urz")
        return u
    }()

    let kamera = Nagrywarka()
    private var doWyslania: [(Bool, Data, Double)] = []
    private var nr = 0
    private var wysylam = false
    private var odswiezanie: Task<Void, Never>?

    init(token: String, imie: String) {
        api = LiveAPI(token: token)
        kto = imie
        funkcja = "Telewizja TVML · reporter"
        kamera.segment = { [weak self] ini, dane, dl in
            Task { @MainActor in self?.dodaj(ini, dane, dl) }
        }
        kamera.brakMiejsca = { [weak self] in
            Task { @MainActor in self?.blad = "W telefonie jest mało miejsca — transmisja działa, ale surówka z tej kamery się nie nagra." }
        }
        kamera.obrot = { [weak self] pion in
            Task { @MainActor in
                self?.trzymanyPionowo = pion
            }
        }
        kamera.klatka = { [weak self] d in
            Task { @MainActor in self?.wyslijKlatke(d) }
        }
    }

    func wczytaj() async {
        do {
            let l = try await api.lista()
            fb = l.fb
            trwajace = l.transmisje.filter(\.trwa)
        } catch where BladAPI.przerwane(error) {
        } catch { blad = error.localizedDescription }
    }

    func podglad() {
        AVCaptureDevice.requestAccess(for: .video) { _ in
            AVCaptureDevice.requestAccess(for: .audio) { _ in
                Task { @MainActor in
                    do { try self.kamera.przygotuj(pionowo: self.pionowo) } catch { self.blad = error.localizedDescription }
                }
            }
        }
    }

    func zmienFormat(_ pion: Bool) {
        formatReczny = true
        pionowo = pion
    }

    /// Przygotuj transmisję i od razu wysyłaj obraz (reżyser widzi kamerę, na Facebooka idzie dopiero po „Stream FB”).
    func przygotuj() async {
        guard !tytul.trimmingCharacters(in: .whitespaces).isEmpty else { blad = "Wpisz tytuł."; return }
        pracuje = true; defer { pracuje = false }
        bezKamery = false
        let body: [String: Any] = ["op": "nowa", "urz": urz, "tryb": "live", "tytul": tytul, "format": pionowo ? "pionowy" : "poziomy", "format_reczny": formatReczny, "logo": logo, "proba": true]
        do {
            let j = try await api.wyslij(body)
            t = try api.transmisja(j)
            kam = (j["kamera"] as? String) ?? ""
            if kam.isEmpty { sledz() } else { nadawaj() }
        } catch { blad = error.localizedDescription }
    }

    /// Reżyserka na telefonie, bez strony www: tytuł i format ustawia się już w środku.
    func nowaRezyserka() async {
        pracuje = true; defer { pracuje = false }
        do {
            let j = try await api.wyslij(["op": "nowa", "urz": urz, "tryb": "rezyserka", "kamera": false, "proba": true])
            t = try api.transmisja(j); kam = ""; bezKamery = true
            sledz()
        } catch { blad = error.localizedDescription }
    }

    func dolacz(_ x: Transmisja) async {
        pracuje = true; defer { pracuje = false }
        do {
            let j = try await api.wyslij(["op": "dolacz", "id": x.id, "urz": urz])
            t = try api.transmisja(j)
            kam = (j["kamera"] as? String) ?? ""
            pionowo = t?.format == "pionowy"
            try? kamera.przygotuj(pionowo: pionowo)
            nadawaj()
        } catch { blad = error.localizedDescription }
    }

    /// Podpięcie pod reżyserkę trwającej transmisji — bez kamery tego telefonu.
    func rezyseruj(_ x: Transmisja) async {
        t = x; kam = ""; bezKamery = true
        sledz()
        await steruj(["rezyseria": true])
    }

    /// Reżyserka bez kamery: tylko odświeżanie stanu, kamera telefonu wyłączona.
    private func sledz() {
        kamera.zatrzymaj()
        UIApplication.shared.isIdleTimerDisabled = true
        odswiezanie?.cancel()
        odswiezanie = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                await self?.odswiez()
            }
        }
    }

    private func nadawaj() {
        UIApplication.shared.isIdleTimerDisabled = true
        nr = 0; wyslane = 0; doWyslania = []
        WysylkaNagran.wspolna.nowaTransmisja()
        if t?.ltv == true { nadawajLtv() }
        kamera.zacznij()
        odswiezanie?.cancel()
        odswiezanie = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                await self?.odswiez()
            }
        }
    }

    private var ltvN: LTVNadajnik?
    private var ltvZadanie: Task<Void, Never>?

    /// LiveTVML: łączy i pilnuje połączenia; po zerwaniu bierze nowy bilet i łączy się sam, aż do końca transmisji.
    private func nadawajLtv() {
        guard let id = t?.id else { return }
        let n = LTVNadajnik()
        let k = kam
        ltvN = n
        kamera.ustawLtv(n)
        polaczenie = false
        ltvZadanie?.cancel()
        ltvZadanie = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                do {
                    let wyslano = Date().timeIntervalSince1970 * 1000
                    let j = try await self.api.wyslij(["op": "ltv_bilet", "id": id, "kam": k])
                    if let ms = j["ms"] as? Double { self.kamera.ustawRoznice(ms - (wyslano + Date().timeIntervalSince1970 * 1000) / 2) }
                    guard let url = j["url"] as? String, let bilet = j["bilet"] as? String else { throw BladAPI(opis: "Brak biletu LiveTVML.") }
                    try await n.polacz(url: url, bilet: bilet, pauza: self.wstrzymana)
                    self.wyslane = 1
                    while !Task.isCancelled, !n.rozlaczone {
                        self.polaczenie = n.polaczone
                        try? await Task.sleep(for: .milliseconds(500))
                    }
                } catch {
                    if let b = error as? BladAPI, !b.ponowic, !Task.isCancelled { self.blad = b.opis; break }
                }
                self.polaczenie = false
                await n.rozlacz()
                if !Task.isCancelled { try? await Task.sleep(for: .seconds(2)) }
            }
            await n.rozlacz()
        }
    }

    func odswiez() async {
        guard let id = t?.id else { return }
        var pyt: [String: Any] = ["op": "stan", "id": id, "rezyseria": kam.isEmpty]
        // Reżyserka widzi, jak trzymany jest telefon („Obróć telefon”); format transmisji się od tego nie zmienia.
        if !kam.isEmpty { pyt["kam"] = kam; if let p = trzymanyPionowo { pyt["pion"] = p } }
        if let j = try? await api.wyslij(pyt), let n = try? api.transmisja(j) {
            t = n
            if !kam.isEmpty, let k = n.kamery.first(where: { $0.id == kam }) {
                ustawPauze(k.pauza ?? false)
                kamera.ustawObiektyw(przod: k.obiektyw == "przod")
                naWizji = n.wizja == kam
                naPodgladzie = n.podglad == kam
            }
            // Surówka: od „Rozpocznij” do końca transmisji.
            if n.ltv == true, !kam.isEmpty, n.stan == "nadaje" { WysylkaNagran.wspolna.nagrywanieRuszylo() }
            if n.ltv == true, !kam.isEmpty { kamera.ustawSurowke(["start", "nadaje"].contains(n.stan) ? (n.id, kam) : nil) }
            if !n.trwa { zakonczLokalnie() }
            await ikSprawdz(n.ik_n)
        }
    }

    private func dodaj(_ ini: Bool, _ dane: Data, _ dl: Double) {
        if ini { doWyslania.removeAll(where: { $0.0 }); doWyslania.insert((true, dane, 0), at: 0) }
        else { doWyslania.append((false, dane, dl)) }
        // Płynność ważniejsza niż opóźnienie (Karol 15.12): kawałki odpadają dopiero przy ~1 min zaległości.
        let kaw = doWyslania.filter { !$0.0 }.count
        if kaw > 30, let i = doWyslania.firstIndex(where: { !$0.0 }) { doWyslania.remove(at: i) }
        kolejka = doWyslania.count
        Task { await wysylaj() }
    }

    private func wysylaj() async {
        guard !wysylam, let id = t?.id, !kam.isEmpty else { return }
        wysylam = true; defer { wysylam = false }
        while let s = doWyslania.first {
            do {
                let j = try await api.plik(op: s.0 ? "init" : "kawalek", id: id, kam: kam, nr: s.0 ? 0 : nr, dl: s.2, dane: s.1)
                if !doWyslania.isEmpty { doWyslania.removeFirst() }
                if !s.0 { nr += 1; wyslane += 1 }
                polaczenie = true
                if let w = j["wizja"] as? Bool { naWizji = w }
                if let p = j["podglad"] as? Bool { naPodgladzie = p }
                if let p = j["pauza"] as? Bool { ustawPauze(p) }
                if let n = j["ik_n"] as? Int, n > ikN { Task { await ikSprawdz(n) } }
                if let st = j["stan"] as? String, ["zakonczona", "blad"].contains(st) { zakonczLokalnie(); return }
            } catch {
                polaczenie = false
                if let b = error as? BladAPI, !b.ponowic {
                    blad = b.opis
                    if b.kod == 403 || b.kod == 400 { zakonczLokalnie(); return }
                    if !doWyslania.isEmpty { doWyslania.removeFirst() }
                } else {
                    try? await Task.sleep(for: .seconds(1))
                }
            }
            kolejka = doWyslania.count
        }
    }

    func steruj(_ zm: [String: Any]) async {
        guard let id = t?.id else { return }
        var b: [String: Any] = ["op": "steruj", "id": id]
        b.merge(zm) { $1 }
        do { t = try api.transmisja(try await api.wyslij(b)) }
        catch { blad = error.localizedDescription }
    }

    func rozpocznij() async {
        guard let id = t?.id else { return }
        pracuje = true; defer { pracuje = false }
        do { t = try api.transmisja(try await api.wyslij(["op": "start", "id": id])) } catch { blad = error.localizedDescription }
    }

    /// Przycisk „Stream FB”: włącza albo wyłącza wysyłanie trwającego programu na Facebooka.
    func streamFB(_ wlacz: Bool) async {
        guard let id = t?.id else { return }
        do { t = try api.transmisja(try await api.wyslij(["op": "stream_fb", "id": id, "wlacz": wlacz])) } catch { blad = error.localizedDescription }
    }

    func zakoncz() async {
        guard let id = t?.id else { return }
        do { t = try api.transmisja(try await api.wyslij(["op": "koniec", "id": id])) } catch { blad = error.localizedDescription }
        zakonczLokalnie()
    }

    /// Kamera tego telefonu odłącza się, transmisja trwa dalej (inne kamery / reżyser).
    func odlacz() async {
        guard let id = t?.id else { return }
        _ = try? await api.wyslij(["op": "odlacz", "id": id, "kam": kam])
        zakonczLokalnie()
        t = nil
    }

    private var klatkaLeci = false
    /// Szybki podgląd w reżyserce — najwyżej jedna klatka w drodze (wolne łącze: starsze odpadają).
    func wyslijKlatke(_ d: Data) {
        guard !klatkaLeci, !wstrzymana, let id = t?.id, !kam.isEmpty, t?.trwa == true else { return }
        klatkaLeci = true
        Task { await api.klatka(id: id, kam: kam, dane: d); klatkaLeci = false }
    }

    func ustawPauze(_ p: Bool) {
        if p != wstrzymana { wstrzymana = p; if let n = ltvN { Task { await n.pauza(p) } } }
        kamera.ustawPauze(p)
    }

    func zakonczLokalnie() {
        if mowie { ikPusc() }
        kamera.ustawSurowke(nil)
        kamera.zatrzymaj()
        // Chwila na domknięcie pliku, potem wysyłka na tvml.pl (pasek postępu w głównym ekranie panelu).
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            WysylkaNagran.wspolna.koniecTransmisji()
        }
        ltvZadanie?.cancel(); ltvZadanie = nil; ltvN = nil
        kamera.ustawLtv(nil)
        odswiezanie?.cancel()
        UIApplication.shared.isIdleTimerDisabled = false
    }
}

// MARK: - Ekran

struct NaZywo: View {
    @StateObject private var m: LiveModel
    @ObservedObject private var nagrania = WysylkaNagran.wspolna
    let rezyserka: () -> Void
    let zamknij: () -> Void
    @State private var pytajKoniec = false
    @State private var nowaBelka = false
    @State private var pokazRezyserke = false
    @State private var nbKto = ""
    @State private var nbFunkcja = ""
    /// Transmisja z kodu QR — dołącz kamerą od razu po otwarciu.
    let dolaczId: String?

    init(token: String, imie: String, dolacz: String? = nil, rezyserka: @escaping () -> Void, zamknij: @escaping () -> Void) {
        _m = StateObject(wrappedValue: LiveModel(token: token, imie: imie))
        dolaczId = dolacz
        self.rezyserka = rezyserka
        self.zamknij = zamknij
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PodgladKamery(sesja: m.kamera.sesja, pionowo: m.pionowo).ignoresSafeArea()
            if let t = m.t {
                if m.kam.isEmpty { Rezyserka(m: m, zamknij: { m.zakonczLokalnie(); zamknij() }) } else {
                    nadawanie(t)
                    Rectangle().strokeBorder(tally(t).0, lineWidth: 8).ignoresSafeArea().allowsHitTesting(false)
                }
            } else { przygotowanie }
        }
        // Ten ekran zasłania pasek z głównego ekranu, więc po transmisji wysyłka pokazuje się też tutaj.
        .overlay(alignment: .top) { if m.t?.trwa != true { PasekNagran().padding(.top, 56) } }
        .preferredColorScheme(.dark)
        .task {
            m.podglad(); await m.wczytaj()
            if let id = dolaczId, m.t == nil {
                if let x = m.trwajace.first(where: { $0.id == id }) { await m.dolacz(x) }
                else { m.blad = "Ta transmisja już się zakończyła albo nie masz do niej dostępu." }
            }
            // Ekran startowy: nowa reżyserka pojawia się w „Studio” sama.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                if m.t == nil, !m.pracuje { await m.wczytaj() }
            }
        }
        .onDisappear { m.zakonczLokalnie() }
        .alert("Błąd", isPresented: Binding(get: { m.blad != nil }, set: { if !$0 { m.blad = nil } })) {
            Button("OK") { m.blad = nil }
        } message: { Text(m.blad ?? "") }
    }

    // MARK: przygotowanie (Figma 7:3)

    private var przygotowanie: some View {
        VStack(spacing: 0) {
            HStack {
                Button { m.zakonczLokalnie(); zamknij() } label: {
                    Image(systemName: "xmark").font(.headline).frame(width: 40, height: 40).background(.ultraThinMaterial, in: Circle())
                }
                Spacer()
                Text("Na żywo").font(.headline)
                Spacer()
                Color.clear.frame(width: 40, height: 40)
            }
            .padding(.horizontal, 16)
            if m.tryb == "live" { obrocNapis.padding(.top, 8) }
            Spacer()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Karol 15.12: Live = sam z telefonu, Studio = kamera do reżyserki, Reżyserka = realizacja z telefonu.
                    HStack(spacing: 8) {
                        trybPrzycisk("live", "dot.radiowaves.left.and.right", "Live", "Nadaję sam z telefonu")
                        trybPrzycisk("studio", "video.fill", "Studio", "Nadaję do reżyserki")
                        trybPrzycisk("rezyserka", "rectangle.split.2x2", "Reżyserka", "Dla reżysera transmisji")
                    }
                    switch m.tryb {
                    case "studio": studioStart
                    case "rezyserka": rezyserkaStart
                    default: liveStart
                    }
                }
                .padding(16)
            }
            .frame(maxHeight: 380)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
            .padding(.horizontal, 8)
        }
    }

    private func stanLacza(_ t: Transmisja) -> String {
        var o: String
        if t.ltv == true {
            o = m.polaczenie ? "LiveTVML: połączono" : "LiveTVML: łączę…"
            if nagrania.nagrane > 0 {
                let mb: Int = nagrania.nagrane / 1_000_000
                o += " · nagrywam: \(mb) MB"
            }
        } else {
            o = "Wysłano \(m.wyslane) kaw."
            if m.kolejka > 1 { o += " · w kolejce \(m.kolejka)" }
        }
        if let b = t.blad, !b.isEmpty { o += " · " + b }
        return o
    }

    private func trybPrzycisk(_ id: String, _ ikona: String, _ nazwa: String, _ opis: String) -> some View {
        let on = m.tryb == id
        return Button { m.tryb = id } label: {
            VStack(spacing: 4) {
                Image(systemName: ikona).font(.title3)
                Text(nazwa).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
                Text(opis).font(.caption2).multilineTextAlignment(.center).lineLimit(2)
            }
            .frame(maxWidth: .infinity, minHeight: 84).padding(.horizontal, 4)
            .background(on ? Kolory.zloty : Kolory.karta2, in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(on ? Kolory.naZlotym : .white)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private var liveStart: some View {
        TextField("Tytuł", text: $m.tytul).textFieldStyle(.roundedBorder)
        HStack(spacing: 8) {
            formatPrzycisk("Pionowo 9:16", m.pionowo) { m.zmienFormat(true) }
            formatPrzycisk("Poziomo 16:9", !m.pionowo) { m.zmienFormat(false) }
        }
        Button { Task { await m.przygotuj() } } label: {
            HStack { if m.pracuje { ProgressView().tint(Kolory.naZlotym) }; Text("Przygotuj live") }.frame(maxWidth: .infinity)
        }
        .buttonStyle(Przycisk(tlo: Kolory.zloty, kolor: Kolory.naZlotym))
        .disabled(m.pracuje)
        Text("Najpierw sprawdzisz obraz. Na Facebooka idzie dopiero po „Stream FB”.")
            .font(.caption).foregroundStyle(Kolory.tekst2)
    }

    @ViewBuilder private var studioStart: some View {
        let otwarte = m.trwajace.filter { $0.tryb != "live" }
        if otwarte.isEmpty {
            Text("Żadna reżyserka nie jest teraz otwarta. Gdy realizator ją otworzy, pojawi się tu sama — albo zeskanuj jej kod QR.")
                .font(.footnote).foregroundStyle(Kolory.tekst2)
        }
        ForEach(otwarte) { x in wiersz(x, "Nadaję") { await m.dolacz(x) } }
    }

    @ViewBuilder private var rezyserkaStart: some View {
        ForEach(m.trwajace) { x in wiersz(x, "Realizuję") { await m.rezyseruj(x) } }
        Button { Task { await m.nowaRezyserka() } } label: {
            HStack { if m.pracuje { ProgressView().tint(Kolory.naZlotym) }; Text(m.trwajace.isEmpty ? "Otwórz reżyserkę" : "Nowa reżyserka") }.frame(maxWidth: .infinity)
        }
        .buttonStyle(Przycisk(tlo: Kolory.zloty, kolor: Kolory.naZlotym)).disabled(m.pracuje)
        Text("Przełączasz kamery, belki i plansze z tego telefonu. Obraz dają inne telefony — dołączają przez „Studio”.")
            .font(.caption).foregroundStyle(Kolory.tekst2)
    }

    private func wiersz(_ x: Transmisja, _ napis: String, _ a: @escaping () async -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(x.stan == "nadaje" ? "NA ŻYWO" : "Przygotowana").font(.caption2.weight(.heavy)).foregroundStyle(Kolory.czerwony)
                Text(x.tytul).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text("\(x.autor) · kamery: \(x.kamery.count)").font(.caption).foregroundStyle(Kolory.tekst2)
            }
            Spacer()
            Button(napis) { Task { await a() } }.buttonStyle(Przycisk(tlo: Kolory.zloty, kolor: Kolory.naZlotym)).disabled(m.pracuje)
        }
        .padding(12).background(Kolory.karta, in: RoundedRectangle(cornerRadius: 14))
    }

    private func formatPrzycisk(_ t: String, _ on: Bool, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Text(t).frame(maxWidth: .infinity) }
            .buttonStyle(Przycisk(tlo: on ? Kolory.zloty : Kolory.karta2, kolor: on ? Kolory.naZlotym : .white))
    }

    // MARK: nadawanie (Figma 7:48)

    @ViewBuilder private var obrocNapis: some View {
        if let o = m.obrocTelefon {
            Label(o, systemImage: "rotate.right.fill")
                .font(.title3.weight(.heavy)).foregroundStyle(.black)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(Color.orange, in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 12)
        }
    }

    private func nadawanie(_ t: Transmisja) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(t.stan == "nadaje" ? (t.proba == true ? "● TRWA · bez Facebooka · " : "● NA ŻYWO · ") + czas(t.czas) : (t.stan == "start" ? "Uruchamiam…" : t.stan == "gotowa" ? "Przygotowana" : "Kończę…"))
                    .font(.caption.weight(.heavy)).padding(.horizontal, 10).padding(.vertical, 6)
                    .background(t.stan == "nadaje" && t.proba != true ? Kolory.czerwony : Color.black.opacity(0.6), in: Capsule())
                if t.stan == "nadaje", t.proba != true {
                    Label("\(t.widzowie ?? 0)", systemImage: "eye").font(.caption.weight(.bold))
                        .padding(.horizontal, 10).padding(.vertical, 6).background(Color.black.opacity(0.6), in: Capsule())
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            Text(tally(t).1)
                .font(.title3.weight(.heavy)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(tally(t).0, in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 12)
            obrocNapis
            if let r = t.rezyser {
                Text("Reżyseruje: \(r)").font(.caption).padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color.black.opacity(0.6), in: Capsule())
            }
            Spacer()
            if let k = t.komentarze?.suffix(3), !k.isEmpty, t.stan == "nadaje" {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(k), id: \.self) { c in
                        (Text(c.kto + " ").bold() + Text(c.t)).font(.caption).lineLimit(2)
                    }
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal, 12)
            }
            VStack(spacing: 10) {
                if t.tryb != "live" { interkom(t) }
                if let b = t.belki {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(b) { x in
                                let na = t.belka_na == x.id
                                Button { Task { await m.steruj(["belka_na": na ? NSNull() as Any : x.id as Any]) } } label: {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(x.kto).font(.caption.weight(.bold)).lineLimit(1)
                                        Text(na ? "Na wizji — zdejmij" : "Pokaż belkę").font(.caption2)
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(na ? Kolory.zloty : Kolory.karta2, in: RoundedRectangle(cornerRadius: 12))
                                    .foregroundStyle(na ? Kolory.naZlotym : .white)
                                }
                            }
                            Button { nowaBelka = true } label: {
                                Label("Belka", systemImage: "plus").font(.caption.weight(.bold)).padding(12).background(Kolory.karta2, in: RoundedRectangle(cornerRadius: 12))
                            }
                        }
                        .padding(.horizontal, 12)
                    }
                }
                HStack(spacing: 8) {
                    okragly(t.wycisz == true ? "mic.slash.fill" : "mic.fill", t.wycisz == true) { Task { await m.steruj(["wycisz": !(t.wycisz ?? false)]) } }
                    okragly("pause.rectangle", t.plansza == "przerwa") { Task { await m.steruj(["plansza": t.plansza == "przerwa" ? NSNull() as Any : "przerwa" as Any]) } }
                    okragly("rectangle.split.2x2", false) { pokazRezyserke = true; Task { await m.steruj(["rezyseria": true]) } }
                    if t.stan == "gotowa" {
                        Button { Task { await m.rozpocznij() } } label: { Text("● Rozpocznij transmisję").frame(maxWidth: .infinity) }
                            .buttonStyle(Przycisk(tlo: Kolory.czerwony, kolor: .white)).disabled(m.pracuje || m.wyslane == 0)
                    } else {
                        Button { pytajKoniec = true } label: { Text("■ Zakończ").frame(maxWidth: .infinity) }
                            .buttonStyle(Przycisk(tlo: Kolory.czerwony, kolor: .white))
                    }
                }
                .padding(.horizontal, 12)
                if t.tryb == "live" { StreamFB(m: m, t: t).padding(.horizontal, 12) }
                Text(stanLacza(t))
                    .font(.caption2).foregroundStyle(Kolory.tekst2)
            }
            .padding(.vertical, 12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
            .padding(.horizontal, 8)
        }
        .sheet(isPresented: $pokazRezyserke) { Rezyserka(m: m, zamknij: { pokazRezyserke = false }) }
        .confirmationDialog("Zakończyć?", isPresented: $pytajKoniec, titleVisibility: .visible) {
            if t.rezyseria == true, t.tryb != "live" {
                Button("Odłącz mój telefon", role: .destructive) { Task { await m.odlacz(); zamknij() } }
            } else {
                Button("Zakończ transmisję", role: .destructive) { Task { await m.zakoncz(); zamknij() } }
                if t.kamery.count > 1 { Button("Tylko odłącz mój telefon") { Task { await m.odlacz(); zamknij() } } }
            }
            Button("Nadawaj dalej", role: .cancel) {}
        } message: { Text(t.rezyseria == true && t.tryb != "live" ? "Transmisję prowadzi reżyserka — Twój telefon się odłączy, a transmisja trwa dalej." : (t.proba == true ? "" : "Transmisja na Facebooku też się zakończy. ") + "Nagranie trafi do archiwum w Studiu.") }
        .alert("Nowa belka", isPresented: $nowaBelka) {
            TextField("Imię i nazwisko", text: $nbKto)
            TextField("Funkcja", text: $nbFunkcja)
            Button("Dodaj i pokaż") {
                let stare = (t.belki ?? []).map { ["id": $0.id, "kto": $0.kto, "funkcja": $0.funkcja] }
                let id = "b" + String(UUID().uuidString.lowercased().filter(\.isHexDigit).prefix(6))
                Task { await m.steruj(["belki": stare + [["id": id, "kto": nbKto, "funkcja": nbFunkcja]], "belka_na": id]); nbKto = ""; nbFunkcja = "" }
            }
            Button("Anuluj", role: .cancel) {}
        }
    }

    /// Tally jak w reżyserce: czerwony = NA ANTENIE, zielony = PODGLĄD (zaraz wchodzisz), ciemny = czekaj.
    private func tally(_ t: Transmisja) -> (Color, String) {
        if m.wstrzymana { return (Color(white: 0.4), "Ⅱ WSTRZYMANA PRZEZ REŻYSERA") }
        if !m.polaczenie { return (.orange, "BRAK ŁĄCZA — ponawiam") }
        if m.naWizji { return (Kolory.czerwony, t.stan == "nadaje" ? "● NA ANTENIE" : "NA ANTENIE po starcie") }
        if m.naPodgladzie { return (Color(red: 0.13, green: 0.70, blue: 0.35), "PODGLĄD · zaraz wchodzisz") }
        return (Color(white: 0.18), "CZEKAJ")
    }

    /// Interkom (Figma 12:37): wiadomość reżysera, kanał, „przytrzymaj i mów”, szybkie odpowiedzi.
    @ViewBuilder private func interkom(_ t: Transmisja) -> some View {
        let kanaly = [("studio", "Studio"), ("wszyscy", "Wszyscy")] + t.kamery.filter { $0.id != m.kam }.map { ($0.id, $0.nazwa) }
        VStack(alignment: .leading, spacing: 8) {
            if let w = m.ikLog.first(where: { $0.od == "studio" && Date().timeIntervalSince($0.at) < 25 }) {
                (Text("Reżyserka: ").bold().foregroundColor(Kolory.zloty) + Text(w.typ == "glos" ? "🎙 mówi (\(String(format: "%.1f", w.dl)) s)" : w.tekst))
                    .font(.subheadline).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(kanaly, id: \.0) { k in
                        Button(k.1) { m.kanal = k.0 }
                            .font(.caption.weight(.bold)).padding(.horizontal, 12).padding(.vertical, 7)
                            .background(m.kanal == k.0 ? Kolory.zloty : Kolory.karta2, in: Capsule())
                            .foregroundStyle(m.kanal == k.0 ? Kolory.naZlotym : .white)
                    }
                }
            }
            PrzyciskMow(tekst: "Przytrzymaj — mów do: " + (kanaly.first { $0.0 == m.kanal }?.1 ?? "Studio"), mowie: m.mowie,
                        start: { m.ikZacznij(kanaly.contains { $0.0 == m.kanal } ? m.kanal : "studio") }, stop: { m.ikPusc() })
            HStack(spacing: 6) {
                ForEach(["gotowy", "chwila", "mow"], id: \.self) { k in
                    Button { Task { await m.ikSzybka(k, do: "studio") } } label: { Text(ikTekstSzybki(k)).font(.caption.weight(.bold)).frame(maxWidth: .infinity) }
                        .buttonStyle(Przycisk(tlo: Kolory.karta2, kolor: .white))
                }
            }
        }
        .padding(.horizontal, 12)
    }

    private func okragly(_ ikona: String, _ on: Bool, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: ikona).font(.title3).frame(width: 48, height: 48)
                .background(on ? Kolory.zloty : Kolory.karta2, in: Circle())
                .foregroundStyle(on ? Kolory.naZlotym : .white)
        }
    }

    private func czas(_ s: Int) -> String {
        let h = s / 3600, mm = (s / 60) % 60, ss = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, mm, ss) : String(format: "%d:%02d", mm, ss)
    }
}

/// „Stream FB” (Karol 15.12): jedyna droga na Facebooka. Włącza i wyłącza wysyłanie trwającego programu; program i nagrania lecą dalej.
struct StreamFB: View {
    @ObservedObject var m: LiveModel
    let t: Transmisja
    @State private var pytaj = false
    @State private var pracuje = false

    private var stan: String { t.fb_stan ?? "" }
    private var wlaczony: Bool { stan == "nadaje" || stan == "laczy" }
    private var napis: String {
        switch stan {
        case "nadaje": return "● Na Facebooku — zatrzymaj"
        case "laczy": return "Łączę z Facebookiem… (anuluj)"
        case "konczy": return "Kończę Stream FB…"
        default: return "Stream FB"
        }
    }

    var body: some View {
        if t.stan == "nadaje", t.fb_stan != nil {
            VStack(spacing: 6) {
                Button { pytaj = true } label: { Text(napis).frame(maxWidth: .infinity) }
                    .buttonStyle(Przycisk(tlo: stan == "nadaje" ? Kolory.czerwony : Color(red: 0.09, green: 0.47, blue: 0.95), kolor: .white))
                    .disabled(pracuje || stan == "konczy" || (!m.fb && !wlaczony))
                    .opacity(stan == "konczy" || (!m.fb && !wlaczony) ? 0.6 : 1)
                if let b = t.fb_blad, !b.isEmpty {
                    Text(b).font(.caption).foregroundStyle(Kolory.czerwony)
                } else if !m.fb, !wlaczony {
                    Text("Strona TVML na Facebooku nie jest połączona z panelem.").font(.caption).foregroundStyle(Kolory.tekst2)
                }
            }
            .confirmationDialog(wlaczony ? "Zatrzymać Stream FB?" : "Włączyć Stream FB?", isPresented: $pytaj, titleVisibility: .visible) {
                let wl = !wlaczony
                Button(wl ? "Włącz Stream FB" : "Zatrzymaj Stream FB", role: wl ? nil : .destructive) {
                    Task { pracuje = true; await m.streamFB(wl); pracuje = false }
                }
                Button("Anuluj", role: .cancel) {}
            } message: {
                Text(wlaczony ? "Transmisja na Facebooku się zakończy, a program u nas trwa dalej." : "Program „\(t.tytul)” od razu zobaczą widzowie na Facebooku TVML.")
            }
        }
    }
}

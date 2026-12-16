// Studio — Na żywo na iPhonie (Karol 14.12.2026): reporter nadaje z telefonu na Facebook TVML, reżyser (opcjonalnie)
// steruje z panelu. Projekt: Figma „Panel TVML — aplikacja natywna” 7:3 (przygotowanie) i 7:48 (nadawanie).
//
// Obraz: AVCaptureSession (tylna kamera 1080p30 + mikrofon) → AVAssetWriter w trybie HLS (fMP4): raz segment
// inicjujący (op init), potem kawałki ~2 s (op kawalek) wysyłane po kolei przez HTTPS na tvml.pl (Cloudflare).
// Serwer (backend/lib/live.php + live_worker.php) skleja obraz z belkami TVML i wysyła na Facebooka w 1080p.
// W LiveTVML obraz idzie na żywo, a surówka zapisuje się na telefonie i po transmisji leci na tvml.pl (NagraniaLive.swift).
import AVFoundation
import Combine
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
    /// Ustawienia aparatu od operatora albo reżysera (Aparat.swift).
    let ust: UstAparatu?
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
    // „Na żywo z telefonu”: portale, muzyka, napisy (NadawanieLive.swift). Starszy serwer tych pól nie podaje.
    let portale: [LivePortal]?
    let muzyka: LiveMuzyka?
    let muz_scisz: Bool?
    let glosnosc: [String: Double]?
    let na_zywo: Bool?
    let zegar: Bool?
    let pasek: String?
    let pasek_on: Bool?
    let pasek_zrodlo: String?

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
    /// Zaawansowane ustawienia obrazu i dźwięku.
    let aparat = SterAparatu()
    private var obiektyw = "glowny"
    private var wymiary = (0, 0)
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
    /// Mała kopia obrazu na rozmyte tło pod szkłem (4 razy na sekundę, szerokość 64 px, więc nie obciąża nadawania).
    var tlo: ((CGImage) -> Void)?
    private var ostTlo: Double = 0
    private func wyslijTlo(_ sb: CMSampleBuffer, _ s: Double) {
        guard let tlo, s - ostTlo >= 0.25, let pb = CMSampleBufferGetImageBuffer(sb) else { return }
        ostTlo = s
        var ci = CIImage(cvPixelBuffer: pb)
        if let k = koordynator {
            let brak = (Int((k.videoRotationAngleForHorizonLevelCapture - (wideoWy.connection(with: .video)?.videoRotationAngle ?? 0)).rounded()) + 360) % 360
            ci = ci.oriented(brak == 90 ? .right : brak == 180 ? .down : brak == 270 ? .left : .up)
        }
        let skala = 64 / max(1, ci.extent.width)
        ci = ci.transformed(by: CGAffineTransform(scaleX: skala, y: skala))
        if let cg = ciKontekst.createCGImage(ci, from: ci.extent) { tlo(cg) }
    }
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

    // Rozmowa telefoniczna, inna aplikacja, zablokowany ekran (Karol 15.12): zapis się domyka, a kamera rusza sama po powrocie.
    private var maDzialac = false
    private var nasluch: [NSObjectProtocol] = []
    /// true = kamera stanęła, false = znowu działa.
    var przerwana: ((Bool) -> Void)?

    override init() {
        super.init()
        let c = NotificationCenter.default
        nasluch.append(c.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: sesja, queue: nil) { [weak self] _ in self?.stanela() })
        nasluch.append(c.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: sesja, queue: nil) { [weak self] _ in self?.wznow() })
        nasluch.append(c.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: sesja, queue: nil) { [weak self] _ in self?.stanela(); self?.wznow(po: 0.7) })
        nasluch.append(c.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: nil) { [weak self] _ in self?.wznow(po: 0.2) })
        nasluch.append(c.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { [weak self] n in
            if n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.ended.rawValue { self?.wznow() }
        })
    }

    deinit { nasluch.forEach { NotificationCenter.default.removeObserver($0) } }

    private func stanela() {
        kolejka.async {
            self.zamknijPisarza()
            if self.maDzialac { self.przerwana?(true) }
        }
    }

    private func wznow(po s: Double = 0) {
        kolejka.asyncAfter(deadline: .now() + s) {
            guard self.maDzialac, !self.sesja.isInterrupted else { return }
            try? AVAudioSession.sharedInstance().setActive(true)
            if !self.sesja.isRunning { self.sesja.startRunning() }
            if self.sesja.isRunning { self.przerwana?(false) }
        }
    }

    // Próba przed startem: osobny plik mp4 z 10 sekund, niezależny od nadawania i surówki.
    private struct Proba {
        let w: AVAssetWriter
        let v: AVAssetWriterInput
        let a: AVAssetWriterInput
        let od: CMTime
        let wym: (Int, Int)
    }
    private var proba: Proba?
    private var probaGotowa: ((URL?) -> Void)?
    func probaStart(_ gotowe: @escaping (URL?) -> Void) { kolejka.async { self.probaKoniec(false); self.probaGotowa = gotowe } }
    func probaPrzerwij() { kolejka.async { self.probaGotowa = nil; self.probaKoniec(false) } }

    private func probaKoniec(_ ok: Bool) {
        guard let p = proba else { return }
        let g = probaGotowa
        proba = nil; probaGotowa = nil
        guard ok, p.w.status == .writing else { p.w.cancelWriting(); g?(nil); return }
        p.v.markAsFinished(); p.a.markAsFinished()
        let w = p.w
        w.finishWriting { g?(w.status == .completed ? w.outputURL : nil) }
    }

    private func probaObraz(_ sb: CMSampleBuffer, _ pb: CVPixelBuffer, _ czas: CMTime) {
        guard probaGotowa != nil else { return }
        let szer = CVPixelBufferGetWidth(pb), wys = CVPixelBufferGetHeight(pb)
        if proba == nil {
            let u = FileManager.default.temporaryDirectory.appendingPathComponent("proba-" + UUID().uuidString + ".mp4")
            guard let w = try? AVAssetWriter(outputURL: u, fileType: .mp4) else { let g = probaGotowa; probaGotowa = nil; g?(nil); return }
            let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: szer, AVVideoHeightKey: wys])
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128_000,
            ])
            v.expectsMediaDataInRealTime = true
            a.expectsMediaDataInRealTime = true
            if w.canAdd(v) { w.add(v) }
            if w.canAdd(a) { w.add(a) }
            w.startWriting()
            w.startSession(atSourceTime: czas)
            proba = Proba(w: w, v: v, a: a, od: czas, wym: (szer, wys))
        }
        guard let p = proba else { return }
        if p.wym != (szer, wys) || CMTimeSubtract(czas, p.od).seconds >= 10 || p.w.status != .writing { probaKoniec(true); return }
        if p.v.isReadyForMoreMediaData { p.v.append(sb) }
    }

    private func probaDzwiek(_ sb: CMSampleBuffer) {
        if let p = proba, p.w.status == .writing, p.a.isReadyForMoreMediaData { p.a.append(sb) }
    }

    /// Inny mikrofon może podawać dźwięk w innym formacie, a zapis ma stały: wtedy zaczyna się nowa część nagrania.
    private var formatDzwieku: (Double, UInt32) = (0, 0)
    private func pilnujDzwieku(_ sb: CMSampleBuffer) {
        guard let fd = CMSampleBufferGetFormatDescription(sb), let o = CMAudioFormatDescriptionGetStreamBasicDescription(fd)?.pointee else { return }
        let f: (Double, UInt32) = (o.mSampleRate, o.mChannelsPerFrame)
        if formatDzwieku.0 > 0, f != formatDzwieku { zamknijPisarza() }
        formatDzwieku = f
    }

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
        aparat.kolejka = kolejka; aparat.wyzeruj(); aparat.podlacz(kam); obiektyw = "glowny"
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
        kolejka.async { self.maDzialac = true; if !self.sesja.isRunning { self.sesja.startRunning() } }
    }

    func zacznij() { kolejka.async { self.nagrywa = true } }

    func zatrzymaj() {
        kolejka.async {
            self.nagrywa = false
            self.maDzialac = false
            self.probaGotowa = nil; self.probaKoniec(false)
            self.zamknijPisarza()
            if self.sesja.isRunning { self.sesja.stopRunning() }
        }
    }

    /// Zamyka bieżący zapis (np. po obrocie telefonu) — następna klatka zaczyna nowy z nowym segmentem inicjującym.
    private func zamknijPisarza() {
        guard let w = pisarz else { return }
        pisarz = nil; wideoWe = nil; audioWe = nil; wymiary = (0, 0)
        let f = plik; plik = nil
        // Ostatni segment przychodzi przed końcem finishWriting — dopiero wtedy zamykamy plik surówki.
        if w.status == .writing { w.finishWriting { f?.zamknij(); withExtendedLifetime(w) {} } } else { f?.zamknij() }
    }

    private func nowyPisarz(start: CMTime, w: Int, h: Int) {
        wymiary = (w, h)
        let kl = Int(aparat.ust.l("kl") ?? 30)
        let p = AVAssetWriter(contentType: UTType(AVFileType.mp4.rawValue)!)
        p.outputFileTypeProfile = .mpeg4AppleHLS
        p.preferredOutputSegmentInterval = CMTime(seconds: 2, preferredTimescale: 1)
        p.initialSegmentStartTime = start
        // Surówka: segmenty idą prosto do pliku na telefonie, a nie do wysyłki na żywo.
        if let plik { p.delegate = plik } else { p.delegate = self }
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: (max(w, h) > 1920 ? 20_000_000 : 6_000_000) * (kl > 30 ? 3 : 2) / 2, AVVideoExpectedSourceFrameRateKey: kl,
                AVVideoMaxKeyFrameIntervalKey: kl * 2, AVVideoMaxKeyFrameIntervalDurationKey: 2,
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

    func captureOutput(_ output: AVCaptureOutput, didOutput surowa: CMSampleBuffer, from connection: AVCaptureConnection) {
        let sb = output === wideoWy ? aparat.obraz(surowa, katKlatki: connection.videoRotationAngle) : aparat.dzwiek(surowa)
        let czas = CMSampleBufferGetPresentationTimeStamp(sb)
        if output === audioWy, let w = ikW, let a = ikWe {
            if !ikRuszyl { w.startWriting(); w.startSession(atSourceTime: czas); ikRuszyl = true }
            if a.isReadyForMoreMediaData { a.append(sb) }
        }
        if output === wideoWy { wyslijTlo(sb, czas.seconds) } else { pilnujDzwieku(sb) }
        guard nagrywa, !pauza else { return }
        if output === audioWy { probaDzwiek(sb) }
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
            probaObraz(sb, pb, czas)
            // Zmiana rozdzielczości: nowa część nagrania, bo zapis ma stałe wymiary.
            if pisarz != nil, wymiary != (CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb)) { zamknijPisarza() }
            if let n = ltv {
                n.klatka(aparat.naZywo(sb))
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
            self.wymien(przod: p, ob: self.aparat.ust.s("ob") ?? "glowny")
            self.aparat.ustaw(self.aparat.ust, sesja: self.sesja, polaczenie: self.wideoWy.connection(with: .video))
        }
    }

    /// Ustawienia aparatu z telefonu albo od reżysera.
    func ustawAparat(_ u: UstAparatu) {
        kolejka.async {
            let ob = u.s("ob") ?? "glowny"
            if ob != self.obiektyw, !self.przod, self.sesja.isRunning { self.wymien(przod: false, ob: ob) }
            self.aparat.ustaw(u, sesja: self.sesja, polaczenie: self.wideoWy.connection(with: .video))
        }
    }

    private func wymien(przod p: Bool, ob: String) {
            obiektyw = ob
            guard let nowa = SterAparatu.urzadzenie(przod: p, ob: ob),
                  let we = try? AVCaptureDeviceInput(device: nowa) else { return }
            if self.przod == p, self.sesja.inputs.contains(where: { ($0 as? AVCaptureDeviceInput)?.device == nowa }) { return }
            self.sesja.beginConfiguration()
            if let stara = self.sesja.inputs.compactMap({ $0 as? AVCaptureDeviceInput }).first(where: { $0.device.hasMediaType(.video) }) {
                self.sesja.removeInput(stara)
            }
            if self.sesja.canAddInput(we) { self.sesja.addInput(we) }
            if self.sesja.canSetSessionPreset(.hd1920x1080) { self.sesja.sessionPreset = .hd1920x1080 }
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
            self.aparat.podlacz(nowa)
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
    let aparat: SterAparatu
    /// Na cały ekran (z przycięciem) albo cały kadr.
    var wypelnij = false
    /// Klatki z kolorami, pasami albo konturami zamiast czystego obrazu z aparatu.
    var wlasny = false

    final class Widok: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var warstwa: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var koordynator: AVCaptureDevice.RotationCoordinator?
        var obserwacja: NSKeyValueObservation?
        var urzadzenie: AVCaptureDevice?

        let ekran = AVSampleBufferDisplayLayer()
        weak var aparat: SterAparatu?

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            if ekran.superlayer == nil { ekran.isHidden = true; layer.addSublayer(ekran) }
            ekran.frame = bounds
            CATransaction.commit()
            ustawKat()
            // Pod koniec animacji obrotu ekran podaje już ostateczne położenie.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.ustawKat() }
        }

        override func didMoveToWindow() { super.didMoveToWindow(); urzadzenie = nil; ustawObrot() }

        /// Tylny aparat: kąt wprost z położenia ekranu (koordynator po obrocie potrafił zostać przy starym — zgłoszenie Karola 15.12).
        func ustawKat() {
            guard let c = warstwa.connection, let o = window?.windowScene?.interfaceOrientation, o != .unknown else { return }
            var a: CGFloat = o == .portrait ? 90 : o == .portraitUpsideDown ? 270 : o == .landscapeRight ? 0 : 180
            if urzadzenie?.position == .front, o.isLandscape { a = 180 - a }
            if c.isVideoRotationAngleSupported(a), c.videoRotationAngle != a { c.videoRotationAngle = a }
            aparat?.katPodgladu = a
        }

        /// Podgląd zawsze prosto (jak w aparacie), także po zmianie obiektywu.
        func ustawObrot() {
            let kam = warstwa.session?.inputs.compactMap { ($0 as? AVCaptureDeviceInput)?.device }.first { $0.hasMediaType(.video) }
            guard let kam, kam != urzadzenie else { return }
            urzadzenie = kam
            let k = AVCaptureDevice.RotationCoordinator(device: kam, previewLayer: warstwa)
            koordynator = k
            ustawKat()
            obserwacja = k.observe(\.videoRotationAngleForHorizonLevelPreview) { [weak self] _, _ in DispatchQueue.main.async { self?.ustawKat() } }
        }
    }

    func makeUIView(context: Context) -> Widok {
        let v = Widok()
        v.warstwa.session = sesja
        v.aparat = aparat
        aparat.ekran(v.ekran)
        return v
    }

    func updateUIView(_ v: Widok, context: Context) {
        v.warstwa.videoGravity = wypelnij ? .resizeAspectFill : .resizeAspect
        v.ekran.videoGravity = wypelnij ? .resizeAspectFill : .resizeAspect
        CATransaction.begin(); CATransaction.setDisableActions(true)
        v.ekran.isHidden = !wlasny
        CATransaction.commit()
        DispatchQueue.main.async { v.ustawObrot(); v.ustawKat() }
    }
}

// MARK: - Szkło (Karol 15.12: „zamiast ciemnego tła glass, szczególnie jak jest kamera”)

/// Osobny obiekt, żeby odświeżanie tła nie przerysowywało całego ekranu.
@MainActor
final class TloKamery: ObservableObject {
    @Published var obraz: CGImage?
}

struct TloSzkla: View {
    @ObservedObject var tlo: TloKamery
    @Environment(\.accessibilityReduceTransparency) private var bezPrzezroczystosci
    var body: some View {
        Color(white: 0.2)
            .overlay {
                if let o = tlo.obraz, !bezPrzezroczystosci {
                    Image(decorative: o, scale: 1).resizable().interpolation(.high).scaledToFill()
                        .blur(radius: 26, opaque: true).saturation(1.3).brightness(-0.08)
                        .animation(.linear(duration: 0.25), value: o)
                } else {
                    Image("LivePlansza").resizable().scaledToFill()
                }
            }
            .clipped().ignoresSafeArea().accessibilityHidden(true)
    }
}

extension View {
    /// Liquid Glass na iOS 26, a na starszych systemach rozmyty materiał z jasnym brzegiem.
    @ViewBuilder func szklo(_ r: CGFloat, _ kolor: Color? = nil, dotyk: Bool = false) -> some View {
        let k = RoundedRectangle(cornerRadius: r, style: .continuous)
        if #available(iOS 26.0, *) {
            glassEffect((kolor.map { Glass.regular.tint($0) } ?? Glass.regular).interactive(dotyk), in: k)
        } else {
            background { ZStack { k.fill(.ultraThinMaterial); if let kolor { k.fill(kolor.opacity(0.8).gradient) } } }
                .overlay { k.strokeBorder(.white.opacity(0.28), lineWidth: 1).allowsHitTesting(false) }
        }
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
    let tlo = TloKamery()

    /// Co napisać, gdy telefon jest trzymany inaczej niż format transmisji (nil = trzymany dobrze).
    var obrocTelefon: String? {
        guard let p = trzymanyPionowo else { return nil }
        let cel = t.map { $0.format == "pionowy" } ?? pionowo
        return p == cel ? nil : (cel ? "Obróć telefon pionowo" : "Obróć telefon poziomo")
    }
    /// Ekran startowy: „live” albo „studio” (reżyserka jest tylko na komputerze).
    @Published var tryb = "live"
    @Published var logo = true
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
    // goście, notatki, mikrofon, bateria, próba (Teren.swift)
    let teren = Teren()
    private var terenZm: AnyCancellable?
    var slabeLacze: Bool { ltvN?.slabe == true }
    // aparat (Aparat.swift)
    @Published var apUst = UstAparatu()
    @Published var apInfo = ""
    // grafika, plansze i muzyka (NadawanieLive.swift)
    @Published var metaTekst = ""
    @Published var plansze: [LivePlanszaWlasna]?
    @Published var utwory: [Utwor]?
    @Published var konczePlansza = false
    let odsluch = OdsluchMuzyki()
    @Published var przedni = false
    var apCzeka: [String: Any] = [:]
    var apLeci = false
    var apN = -1
    var apInfoZadanie: Task<Void, Never>?
    func ltvJakosc() {
        guard let n = ltvN else { return }
        let j = apUst.s("jak") ?? "norm", p = wstrzymana
        Task { await n.jakosc(j, pauza: p) }
    }
    private var doWyslania: [(Bool, Data, Double)] = []
    private var nr = 0
    private var wysylam = false
    private var odswiezanie: Task<Void, Never>?

    init(token: String, imie: String) {
        api = LiveAPI(token: token)
        kto = imie
        funkcja = "Telewizja TVML · reporter"
        terenZm = teren.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        kamera.przerwana = { [weak self] s in Task { @MainActor in self?.kameraStoi(s) } }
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
        kamera.tlo = { [weak self] o in Task { @MainActor in self?.tlo.obraz = o } }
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
        let body: [String: Any] = ["op": "nowa", "urz": urz, "tryb": "live", "tytul": tytul, "format": pionowo ? "pionowy" : "poziomy", "format_reczny": formatReczny, "logo": logo, "proba": true, "belki": teren.goscieJson]
        do {
            let j = try await api.wyslij(body)
            t = try api.transmisja(j)
            kam = (j["kamera"] as? String) ?? ""
            if kam.isEmpty { blad = "Serwer nie przydzielił kamery. Spróbuj jeszcze raz."; t = nil } else { nadawaj() }
        } catch { blad = error.localizedDescription }
    }

    func dolacz(_ x: Transmisja) async {
        pracuje = true; defer { pracuje = false }
        do {
            let j = try await api.wyslij(["op": "dolacz", "id": x.id, "urz": urz, "belki": teren.goscieJson] as [String: Any])
            t = try api.transmisja(j)
            kam = (j["kamera"] as? String) ?? ""
            pionowo = t?.format == "pionowy"
            try? kamera.przygotuj(pionowo: pionowo)
            nadawaj()
        } catch { blad = error.localizedDescription }
    }

    private func nadawaj() {
        UIApplication.shared.isIdleTimerDisabled = true
        nr = 0; wyslane = 0; doWyslania = []
        apUst = UstAparatu(); apCzeka = [:]; apN = -1; przedni = false; metaTekst = ""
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
        n.meta = { [weak self] s in Task { @MainActor in if let s, !s.isEmpty { self?.metaTekst = s }; self?.apMeta(s) } }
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
        if !kam.isEmpty { pyt["kam"] = kam; if let p = trzymanyPionowo { pyt["pion"] = p }
            let zdalnie = UserDefaults.standard.object(forKey: "tvml_ap_zdalnie") as? Bool ?? true
            pyt["aparat"] = ["zdalnie": zdalnie, "moze": kamera.aparat.moze.json, "miara": kamera.aparat.miara.json] as [String: Any]
        }
        if let j = try? await api.wyslij(pyt), let n = try? api.transmisja(j) {
            t = n
            if !kam.isEmpty, let k = n.kamery.first(where: { $0.id == kam }) {
                ustawPauze(k.pauza ?? false)
                przedni = k.obiektyw == "przod"
                kamera.ustawObiektyw(przod: przedni)
                apPrzyjmij(k.ust)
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
    let zamknij: () -> Void
    @State private var pytajKoniec = false
    @State private var pytajStream = false
    @State private var nowaBelka = false
    @State private var wiecejOtwarte = false
    /// Blokada przed przypadkowym dotknięciem (Teren.swift).
    @State private var zablokowany = false
    @AppStorage("tvml_live_notatki_obraz") private var notatkiNaObrazie = true
    /// Panel pokazuje ustawienia aparatu zamiast „Więcej”.
    @State private var panelKamery = false
    /// Zakładka panelu w „Na żywo z telefonu”.
    @State private var liveZakladka = "kamera"
    @AppStorage("tvml_muz_odsluch") private var odsluchMuzyki = true
    @State private var sluchawki = OdsluchMuzyki.sluchawki
    @AppStorage("tvml_nd_koniec") private var naKoniec = ""
    @AppStorage("tvml_ap_zebra") private var zebra = false
    @AppStorage("tvml_ap_kontury") private var kontury = false
    @State private var nbKto = ""
    @State private var nbFunkcja = ""
    /// Transmisja z kodu QR — dołącz kamerą od razu po otwarciu.
    let dolaczId: String?

    init(token: String, imie: String, dolacz: String? = nil, zamknij: @escaping () -> Void) {
        _m = StateObject(wrappedValue: LiveModel(token: token, imie: imie))
        dolaczId = dolacz
        self.zamknij = zamknij
    }

    var body: some View {
        ZStack {
            TloSzkla(tlo: m.tlo)
            // Przed startem obraz z aparatu jest na całym ekranie (Karol 15.12), a przyciski leżą na nim.
            if m.t == nil { PodgladKamery(sesja: m.kamera.sesja, pionowo: m.pionowo, aparat: m.kamera.aparat, wypelnij: true, wlasny: zebra || kontury).ignoresSafeArea() }
            if let t = m.t {
                nadawanie(t)
            } else { przygotowanie }
        }
        .modifier(OslonaTerenu(m: m, zablokowany: $zablokowany))
        // Ten ekran zasłania pasek z głównego ekranu, więc po transmisji wysyłka pokazuje się też tutaj.
        .overlay(alignment: .top) { if m.t?.trwa != true { PasekNagran().padding(.top, 56) } }
        .preferredColorScheme(.dark)
        .task {
            m.kamera.aparat.pomoce(zebra: zebra, kontury: kontury)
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
        .onDisappear { m.odsluch.ustaw(nil, glosnosc: 0, slychac: false); m.zakonczLokalnie() }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in sluchawki = OdsluchMuzyki.sluchawki }
        .task(id: doOdsluchu) { m.odsluch.ustaw(doOdsluchu.muzyka, glosnosc: doOdsluchu.glosnosc, slychac: doOdsluchu.slychac) }
        .alert("Błąd", isPresented: Binding(get: { m.blad != nil }, set: { if !$0 { m.blad = nil } })) {
            Button("OK") { m.blad = nil }
        } message: { Text(m.blad ?? "") }
    }

    private struct DoOdsluchu: Equatable { var muzyka: LiveMuzyka?; var glosnosc = 0.0; var slychac = false }
    /// Muzyka z programu: zawsze do wskaźnika, a do ucha operatora według przełącznika. Z głośnika tylko wtedy, gdy mikrofon nie idzie do widzów, inaczej mieliby muzykę podwójnie.
    private var doOdsluchu: DoOdsluchu {
        guard let t = m.t, t.trwa, t.tryb == "live", t.wycisz != true, let mu = t.muzyka, mu.gra == true else { return DoOdsluchu() }
        let g = (t.glosnosc?["muzyka"] ?? 50) / 100, c = (t.glosnosc?["calosc"] ?? 100) / 100
        return DoOdsluchu(muzyka: mu, glosnosc: g * g * c * c, slychac: odsluchMuzyki && (sluchawki || t.stan == "gotowa" || t.pelnaPlansza))
    }

    // MARK: przygotowanie (tylko dwie opcje: „Na żywo z telefonu” i „Do studia”, Karol 15.12)

    private var przygotowanie: some View {
        GeometryReader { g in
            let poziomo = g.size.width > g.size.height
            VStack(spacing: 10) {
                HStack {
                    Button { m.zakonczLokalnie(); zamknij() } label: {
                        Image(systemName: "xmark").font(.headline).foregroundStyle(.white)
                            .frame(width: 44, height: 44).szklo(22, dotyk: true)
                    }
                    .accessibilityLabel("Zamknij")
                    Spacer()
                    Image("LogoAntenowe").resizable().scaledToFit().frame(height: poziomo ? 30 : 42).accessibilityLabel("TVML")
                    Spacer()
                    Color.clear.frame(width: 44, height: 44)
                }
                HStack(alignment: .bottom, spacing: 12) {
                    if poziomo { obrocNapis.frame(maxWidth: .infinity).padding(.bottom, 10) }
                    VStack(spacing: 12) {
                    if !poziomo { Spacer(minLength: 0); obrocNapis }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 12) {
                                trybPrzycisk("live", "dot.radiowaves.left.and.right", "Na żywo z\u{00A0}telefonu", "Nadaję sam")
                                trybPrzycisk("studio", "video.fill", "Do studia", "Obraz idzie do reżyserki")
                            }
                            if m.tryb == "studio" { studioStart } else { liveStart }
                            PrzedWyjazdem(teren: m.teren)
                        }
                        .padding(14)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: poziomo ? .infinity : g.size.height * 0.56)
                    .fixedSize(horizontal: false, vertical: !poziomo && m.trwajace.count < 2)
                    .background(.black.opacity(0.38), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    }
                    .frame(width: poziomo ? min(400, g.size.width * 0.5) : nil)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: poziomo ? .trailing : .bottom)
            }
            .padding(.horizontal, 14).padding(.bottom, 8)
        }
    }

    private func stanLacza(_ t: Transmisja) -> String {
        var o: String
        if t.ltv == true {
            o = m.polaczenie ? "Łącze działa" : "Łączę ze studiem…"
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
            VStack(alignment: .leading, spacing: 3) {
                Image(systemName: ikona).font(.title3.weight(.semibold))
                    .frame(width: 46, height: 46)
                    .background(on ? AnyShapeStyle(Kolory.zloty.gradient) : AnyShapeStyle(Color.white.opacity(0.12)), in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(on ? Kolory.naZlotym : .white)
                Spacer(minLength: 10)
                Text(nazwa).font(.headline).multilineTextAlignment(.leading)
                Text(opis).font(.footnote).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, minHeight: 126, alignment: .leading).padding(14)
            .szklo(20)
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(on ? Kolory.zloty : Color.white.opacity(0.14), lineWidth: 2) }
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private var liveStart: some View {
        // Po zamknięciu aplikacji wraca się do swojego Live (serwer oddaje tę samą kamerę).
        ForEach(m.trwajace.filter { x in x.tryb == "live" && x.kamery.contains { $0.moja } }) { x in wiersz(x, "Wróć") { await m.dolacz(x) } }
        TextField("Tytuł transmisji", text: $m.tytul)
            .font(.body).padding(.horizontal, 16).frame(minHeight: 52)
            .szklo(14)
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.18)) }
        Picker("Format", selection: Binding(get: { m.pionowo }, set: { m.zmienFormat($0) })) {
            Text("Poziomo").tag(false)
            Text("Pionowo").tag(true)
        }
        .pickerStyle(.segmented)
        Button { Task { await m.przygotuj() } } label: {
            HStack(spacing: 10) { if m.pracuje { ProgressView().tint(Kolory.naZlotym) } else { Image(systemName: "video.fill") }; Text("Przygotuj transmisję") }
        }
        .buttonStyle(PrzyciskDuzy(tlo: Kolory.zloty, kolor: Kolory.naZlotym))
        .disabled(m.pracuje)
        Text("Najpierw zobaczysz swój obraz. „Start” tylko nagrywa, „Stream” od razu nadaje na portale.")
            .font(.footnote).foregroundStyle(.white.opacity(0.7))
    }

    @ViewBuilder private var studioStart: some View {
        let otwarte = m.trwajace.filter { $0.tryb != "live" }
        if otwarte.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "rectangle.split.2x2").font(.title).frame(width: 68, height: 68)
                    .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 20))
                Text("Czekam na reżyserkę").font(.headline)
                Text("Pojawi się tu sama, gdy reżyser otworzy ją na komputerze. Możesz też zeskanować jej kod QR.")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity).padding(22)
            .szklo(20)
        }
        ForEach(otwarte) { x in wiersz(x, "Nadaję") { await m.dolacz(x) } }
    }

    /// Cały wiersz jest jednym dużym przyciskiem.
    private func wiersz(_ x: Transmisja, _ napis: String, _ a: @escaping () async -> Void) -> some View {
        Button { Task { await a() } } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(x.stan == "nadaje" ? "Trwa " + czas(x.czas) : "Przygotowana").font(.caption.weight(.bold)).monospacedDigit()
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(x.stan == "nadaje" ? Kolory.czerwony : Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                    Text(x.tytul).font(.headline).multilineTextAlignment(.leading).lineLimit(2)
                    Text("\(x.autor), kamery: \(x.kamery.count)").font(.footnote).foregroundStyle(.white.opacity(0.7))
                }
                Spacer(minLength: 0)
                Text(napis).font(.subheadline.weight(.bold)).foregroundStyle(Kolory.naZlotym)
                    .padding(.horizontal, 16).padding(.vertical, 13).background(Kolory.zloty.gradient, in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(14).foregroundStyle(.white)
            .szklo(20)
        }
        .buttonStyle(.plain).disabled(m.pracuje)
    }

    // MARK: nadawanie: „człowiek musi widzieć, co nadaje”, także po obróceniu telefonu (Karol 15.12)

    @ViewBuilder private var obrocNapis: some View {
        if let o = m.obrocTelefon {
            Label(o, systemImage: "rotate.right.fill")
                .font(.subheadline.weight(.bold)).foregroundStyle(.black)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Color.orange, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    /// Cały kadr bez przycinania; w samodzielnym Live widać też to, co nakładamy widzom.
    private func kadr(_ t: Transmisja) -> some View {
        let stan = tally(t)
        let live = t.tryb == "live"
        let plansza = live && t.pelnaPlansza
        return GeometryReader { g in
            ZStack(alignment: .bottomTrailing) {
                Color.black
                // Przy planszy na całym ekranie operator widzi siebie w małym okienku nad nią.
                PodgladKamery(sesja: m.kamera.sesja, pionowo: m.pionowo, aparat: m.kamera.aparat, wlasny: m.kamera.aparat.wlasnyPodglad || zebra || kontury)
                    .frame(width: g.size.width * (plansza ? 0.27 : 1), height: g.size.height * (plansza ? 0.27 : 1))
                    .clipShape(RoundedRectangle(cornerRadius: plansza ? 10 : 0))
                    .overlay { if plansza { RoundedRectangle(cornerRadius: 10).strokeBorder(.white, lineWidth: 2) } }
                    .padding(plansza ? 12 : 0).zIndex(1)
                // To samo, co dostają widzowie: belka z animacją, plansze, pasek, logo.
                if live { GrafikaProgramu(meta: m.metaTekst).frame(width: g.size.width, height: g.size.height).allowsHitTesting(false).zIndex(plansza ? 0 : 2) }
            }
        }
            .overlay { NakladkaAparatu(m: m).opacity(plansza ? 0 : 1).allowsHitTesting(!plansza) }
            .overlay(alignment: .top) {
                HStack(spacing: 8) {
                    pigulka(stan.1, stan.0 == Color.white.opacity(0.35) ? nil : stan.0)
                    if !live { Spacer(minLength: 0) }
                    if t.fb_stan == "nadaje" {
                        Label("\(t.widzowie ?? 0)", systemImage: "eye").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 7).szklo(10)
                    } else if !live {
                        pigulka(t.kamery.first { $0.id == m.kam }.map { m.imie($0) } ?? "Kamera", nil)
                    }
                    StanTelefonu(teren: m.teren)
                }
                .frame(maxWidth: .infinity, alignment: live && !plansza ? .center : .leading).padding(10)
            }
            .overlay(alignment: .leading) { WskaznikiDzwieku(m: m, mikWylaczony: t.wycisz == true || plansza, muzyka: doOdsluchu.muzyka != nil).padding(.leading, 8).offset(y: -14).allowsHitTesting(false) }
            // Ostrzeżenia z boku: środek obrazu (twarz) i belka zostają odsłonięte.
            .overlay(alignment: .topLeading) {
                if !plansza, m.obrocTelefon == nil { WskazowkiObrazu(m: m, cisza: t.wycisz == true, ile: panelWidoczny ? 1 : 2).padding(.leading, doOdsluchu.muzyka != nil ? 46 : 32).padding(.top, 56) }
            }
            // W Live na dole leży belka, więc komunikaty są pośrodku.
            .overlay(alignment: live ? .center : .bottom) {
                VStack(spacing: 8) {
                    if !live, let w = m.ikLog.first(where: { $0.od == "studio" && Date().timeIntervalSince($0.at) < 25 }) {
                        Label(w.typ == "glos" ? "Reżyser mówi do Ciebie" : w.tekst, systemImage: w.typ == "glos" ? "speaker.wave.2.fill" : "text.bubble.fill")
                            .font(.headline).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 10)
                            .szklo(12)
                            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Kolory.zloty, lineWidth: 2) }
                    }
                    if live, let b = t.bladNadawania { pigulka(b, Kolory.hex(0x8A1715)) }
                    KomunikatyTerenu(teren: m.teren, naAntenie: t.stan == "nadaje" && (live || m.naWizji))
                    if !m.apInfo.isEmpty { Label(m.apInfo, systemImage: "camera.aperture").font(.subheadline.weight(.bold)).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 9).szklo(12) }
                    obrocNapis
                }
                .padding(10)
            }
            .overlay { przyciskiObrazu(t) }
            .aspectRatio(t.format == "pionowy" ? 9.0 / 16.0 : 16.0 / 9.0, contentMode: .fit)
            .clipped()
            // Kadr sięga krawędzi ekranu; ramka leży na obrazie.
            .overlay { Rectangle().strokeBorder(stan.0, lineWidth: 4).allowsHitTesting(false) }
    }

    /// Z prawej strony kadru: notatki, kamera, próba albo „Moment”, blokada.
    private func przyciskiObrazu(_ t: Transmisja) -> some View {
        GeometryReader { g in
            ZStack(alignment: .trailing) {
                if notatkiNaObrazie, !panelWidoczny, !m.teren.notatki.isEmpty { KartkaNotatek(tekst: m.teren.notatki) }
                PrzyciskiObrazu(m: m, t: t, wysokosc: g.size.height, kamera: otworzKamere, zablokuj: {
                    wiecejOtwarte = false
                    panelKamery = false
                    zablokowany = true
                })
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .trailing)
        }
    }

    private func otworzKamere() {
        if m.t?.tryb == "live" {
            let byla = wiecejOtwarte && liveZakladka == "kamera"
            liveZakladka = "kamera"
            wiecejOtwarte = !byla
        } else {
            panelKamery = !(panelKamery && panelWidoczny)
            wiecejOtwarte = panelKamery
        }
    }

    private var krawedzie: Edge.Set {
        let o = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.interfaceOrientation
        return o == .landscapeRight ? [.bottom, .trailing] : o == .landscapeLeft ? [.bottom, .leading] : []
    }

    private var panelWidoczny: Bool { wiecejOtwarte || panelKamery }

    private func pigulka(_ s: String, _ kolor: Color?) -> some View {
        Text(s).font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(.white).lineLimit(2)
            .padding(.horizontal, 12).padding(.vertical, 7).szklo(12, kolor)
    }

    /// Najważniejsze przyciski: obok kadru, gdy telefon leży poziomo, albo pod nim.
    @ViewBuilder private func pasek(_ t: Transmisja, _ zWiecej: Bool) -> some View {
        if t.tryb == "live" {
            let start = t.stan == "gotowa"
            Button { if start { Task { await m.rozpocznij() } } else { pytajKoniec = true } } label: {
                VStack(spacing: 5) {
                    ZStack {
                        Circle().strokeBorder(.white, lineWidth: 4)
                        if start { Circle().fill(Kolory.czerwony).padding(7) } else { RoundedRectangle(cornerRadius: 4).fill(Kolory.czerwony).frame(width: 20, height: 20) }
                    }
                    .frame(width: 48, height: 48)
                    Text(start ? (m.wyslane == 0 ? "Łączę…" : "Start") : m.konczePlansza ? "Kończę…" : "Zakończ").font(.footnote.weight(.bold)).foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled((start && (m.pracuje || m.wyslane == 0)) || m.konczePlansza).opacity(start && m.wyslane == 0 ? 0.5 : 1)
            kafelek("dot.radiowaves.left.and.right", t.leci ? "Nadaje" : t.laczy ? "Łączę…" : "Stream", t.leci ? Kolory.czerwony : Kolory.hex(0x1F62D0)) {
                if t.leci || t.laczy { pytajStream = true } else { Task { await m.stream(true) } }
            }
            .disabled(m.pracuje || m.konczePlansza || (start && m.wyslane == 0)).opacity(start && m.wyslane == 0 ? 0.5 : 1)
            kafelek(t.wycisz == true ? "mic.slash.fill" : "mic.fill", t.wycisz == true ? "Bez dźwięku" : "Dźwięk", t.wycisz == true ? Kolory.czerwony : nil) {
                Task { await m.steruj(["wycisz": !(t.wycisz ?? false)]) }
            }
            kafelek(t.jestPlansza ? "video.fill" : "pause.fill", t.jestPlansza ? "Pokaż kamerę" : "Przerwa", t.jestPlansza ? Kolory.zloty : nil) {
                Task { await m.steruj(["plansza": t.jestPlansza ? NSNull() as Any : "przerwa" as Any]) }
            }
        } else {
            let kanaly = kanalyRozmowy(t)
            PrzyciskMow(tekst: kanaly.first { $0.0 == m.kanal }?.1 ?? "Reżyser", mowie: m.mowie,
                        start: { m.ikZacznij(kanaly.contains { $0.0 == m.kanal } ? m.kanal : "studio") }, stop: { m.ikPusc() })
                .layoutPriority(1)
            kafelek("checkmark", "Gotowy", nil) { Task { await m.ikSzybka("gotowy", do: "studio") } }
            kafelek("clock", "Chwila", nil) { Task { await m.ikSzybka("chwila", do: "studio") } }
        }
        if zWiecej { kafelek(wiecejOtwarte ? "xmark" : "ellipsis", wiecejOtwarte ? "Zamknij" : t.tryb == "live" ? "Więcej" : "Czat", nil) { wiecejOtwarte.toggle(); panelKamery = false } }
    }

    private func kafelek(_ ikona: String, _ nazwa: String, _ kolor: Color?, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { KafelekPaska(ikona: ikona, nazwa: nazwa, kolor: kolor) }.buttonStyle(.plain)
    }

    private func kanalyRozmowy(_ t: Transmisja) -> [(String, String)] {
        [("studio", "Reżyser"), ("wszyscy", "Wszyscy")] + t.kamery.filter { $0.id != m.kam }.map { ($0.id, m.imie($0)) }
    }

    @ViewBuilder private func wiecej(_ t: Transmisja) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if t.tryb == "live" {
                PanelLive(m: m, t: t, lacze: stanLacza(t), zakladka: $liveZakladka, nowaBelka: $nowaBelka, pytajKoniec: $pytajKoniec)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.tytul).font(.title3.weight(.bold))
                    Text(stanLacza(t)).font(.footnote).foregroundStyle(.white.opacity(0.7))
                }
                if let r = t.rezyser { Text("Reżyseruje: \(r)").font(.subheadline) }
                Text("Do kogo mówisz i piszesz").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(kanalyRozmowy(t), id: \.0) { k in
                            Button(k.1) { m.kanal = k.0 }
                                .font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(minHeight: 44)
                                .szklo(12, m.kanal == k.0 ? Kolory.zloty : nil, dotyk: true)
                                .foregroundStyle(m.kanal == k.0 ? Kolory.naZlotym : .white)
                        }
                    }
                }
                CzatEkipy(m: m, doKogo: kanalyRozmowy(t).contains { $0.0 == m.kanal } ? m.kanal : "studio", nazwa: kanalyRozmowy(t).first { $0.0 == m.kanal }?.1 ?? "Reżyser")
                Text("Tej rozmowy nie słychać na antenie. Załóż słuchawki.").font(.footnote).foregroundStyle(.white.opacity(0.7))
                Button { Task { await m.ikSzybka("mow", do: "studio") } } label: { Label("Poproś: mów do mnie", systemImage: "text.bubble") }
                    .buttonStyle(PrzyciskDuzy(tlo: nil, kolor: .white))
                Text("Notatki").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                PanelNotatek(m: m)
                Button("Odłącz mój telefon") { pytajKoniec = true }.buttonStyle(PrzyciskDuzy(tlo: Kolory.czerwony.opacity(0.75), kolor: .white))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(.white)
    }

    @ViewBuilder private func panel(_ t: Transmisja) -> some View {
        if panelKamery, t.tryb != "live" {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Kamera").font(.title3.weight(.bold)).foregroundStyle(.white)
                    Spacer()
                    Button { panelKamery = false; wiecejOtwarte = false } label: { Image(systemName: "xmark").font(.headline).foregroundStyle(.white).frame(width: 44, height: 44) }.accessibilityLabel("Zamknij ustawienia kamery")
                }
                PanelAparatu(m: m, live: t.tryb == "live")
            }
        } else { wiecej(t) }
    }

    private func nadawanie(_ t: Transmisja) -> some View {
        GeometryReader { g in
            let poziomo = g.size.width > g.size.height
            // Poziomy kadr na telefonie trzymanym pionowo zostawia miejsce pod spodem: „Więcej” widać wtedy od razu.
            let odRazu = !poziomo && t.format != "pionowy"
            let uklad = poziomo ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
            let pas = poziomo ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
            ZStack(alignment: poziomo ? .trailing : .bottom) {
                uklad {
                    kadr(t).frame(maxWidth: .infinity, maxHeight: odRazu ? nil : .infinity)
                    // Poziomo panel staje obok obrazu i nigdy go nie zasłania (Karol 15.12).
                    if poziomo, wiecejOtwarte {
                        ScrollView { panel(t).padding(12) }
                            .frame(width: min(340, g.size.width * 0.42))
                            .clipShape(RoundedRectangle(cornerRadius: 22)).szklo(22).padding(.vertical, 8)
                    }
                    pas { pasek(t, !odRazu) }.frame(width: poziomo ? 92 : nil, height: poziomo ? nil : 88)
                        .padding(.vertical, poziomo ? 8 : 0).padding(.horizontal, poziomo ? 0 : 8)
                    if odRazu { ScrollView { panel(t).padding(14) } }
                }
                if wiecejOtwarte, !odRazu, !poziomo {
                    ScrollView { panel(t).padding(16) }
                        .frame(height: g.size.height * 0.5)
                        .clipShape(RoundedRectangle(cornerRadius: 22)).szklo(22)
                        .padding(.horizontal, 8).padding(.bottom, 98)
                }
            }
        }
        // Poziomo obraz ma całą wysokość ekranu, a odstęp zostaje tylko od strony wyspy aparatu.
        .ignoresSafeArea(.container, edges: krawedzie)
        .confirmationDialog(t.tryb == "live" ? "Zakończyć?" : "Odłączyć telefon?", isPresented: $pytajKoniec, titleVisibility: .visible) {
            if t.tryb != "live" {
                Button("Odłącz mój telefon", role: .destructive) { Task { await m.odlacz(); zamknij() } }
            } else {
                if t.stan == "nadaje", !naKoniec.isEmpty { Button("Plansza końcowa i koniec") { Task { await m.zakonczZ(naKoniec); zamknij() } } }
                Button(t.stan == "nadaje" && !naKoniec.isEmpty ? "Zakończ od razu" : "Zakończ transmisję", role: .destructive) { Task { await m.zakoncz(); zamknij() } }
                if t.kamery.count > 1 { Button("Tylko odłącz mój telefon") { Task { await m.odlacz(); zamknij() } } }
            }
            Button("Nadawaj dalej", role: .cancel) {}
        } message: { Text(t.tryb != "live" ? "Transmisję prowadzi reżyserka — Twój telefon się odłączy, a transmisja trwa dalej." : (t.proba == true ? "" : "Transmisja na portalach też się zakończy. ") + "Nagranie trafi do archiwum w Studiu.") }
        .confirmationDialog("Zatrzymać nadawanie na portalach?", isPresented: $pytajStream, titleVisibility: .visible) {
            Button("Zatrzymaj Stream", role: .destructive) { Task { await m.stream(false) } }
            Button("Nadawaj dalej", role: .cancel) {}
        } message: { Text("Program i nagranie trwają dalej.") }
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

    /// Ramka i napis na kadrze: czerwony = na antenie, zielony = zaraz wchodzisz, ciemny = czekaj.
    private func tally(_ t: Transmisja) -> (Color, String) {
        let spokoj = Color.white.opacity(0.35)
        if !m.polaczenie { return (.orange, "Brak łącza, ponawiam") }
        if t.tryb == "live" {
            if t.stan == "nadaje" { return t.leci ? (Kolory.hex(0xE5322D), "Na żywo " + czas(t.czas)) : (spokoj, "Trwa " + czas(t.czas)) }
            return (spokoj, t.stan == "gotowa" ? "Sprawdź obraz" : t.stan == "start" ? "Uruchamiam…" : "Kończę…")
        }
        if m.wstrzymana { return (Color(white: 0.4), "Wstrzymana przez reżysera") }
        if m.naWizji { return (Kolory.hex(0xE5322D), t.stan == "nadaje" ? "Na antenie " + czas(t.czas) : "Na antenie po starcie") }
        if m.naPodgladzie { return (Kolory.hex(0x22B35A), "Zaraz wchodzisz") }
        return (spokoj, "Czekaj na znak")
    }

    private func czas(_ s: Int) -> String {
        let h = s / 3600, mm = (s / 60) % 60, ss = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, mm, ss) : String(format: "%d:%02d", mm, ss)
    }
}

/// Przycisk paska obok kadru: ikona i krótka nazwa.
struct KafelekPaska: View {
    let ikona: String
    let nazwa: String
    let kolor: Color?
    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: ikona).font(.title3.weight(.semibold))
            Text(nazwa).font(.footnote.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
        }
        .padding(4).frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(kolor == Kolory.zloty ? Kolory.naZlotym : .white)
        .szklo(18, kolor, dotyk: true)
        .contentShape(Rectangle())
    }
}

struct PrzyciskDuzy: ButtonStyle {
    let tlo: Color?
    let kolor: Color
    @Environment(\.isEnabled) private var wlaczony
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline).foregroundStyle(kolor)
            .frame(maxWidth: .infinity, minHeight: 54)
            .szklo(18, tlo, dotyk: true)
            .opacity(wlaczony ? 1 : 0.5).scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

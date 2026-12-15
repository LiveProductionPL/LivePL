// LiveTVML (Karol 15.12.2026): obraz i dźwięk z telefonu idą na żywo (WebRTC) na nasz serwer, zamiast w kawałkach po 2 s.
// Kamera, obrót, obiektyw i interkom zostają w Nagrywarka — tu tylko wysyłka i odbiór podglądów dla reżyserki.
// Bilet (adres i token na 6 h) daje panel: op ltv_bilet; sekret serwera nigdy nie trafia do aplikacji.
// Biblioteka klienta: Apache 2.0, licencja w LiveTVML-LICENCJA.txt.
import AVFoundation
import LiveKit
import SwiftUI

/// Dźwięk podajemy sami (z AVCaptureSession), więc klient nie otwiera mikrofonu i nie rusza sesji audio aplikacji.
private func ltvDzwiekReczny() async throws {
    try await Task.detached(priority: .userInitiated) {
        if !AudioManager.shared.isManualRenderingMode { try AudioManager.shared.setManualRenderingMode(true) }
    }.value
}

/// Telefon-kamera: jeden tor wideo (trzy jakości) i jeden tor dźwięku.
final class LTVNadajnik: NSObject, RoomDelegate, @unchecked Sendable {
    private let blokada = NSLock()
    private var kapturer: BufferCapturer?
    private var pokoj: Room?
    private var wideo: LocalVideoTrack?
    private var publikacja: LocalTrackPublication?
    private var jakoscTeraz = "norm"
    /// Metadane pokoju (ustawienia kamer od reżysera) — przychodzą od razu po zmianie.
    var meta: ((String?) -> Void)?

    func room(_ room: Room, didUpdateMetadata metadata: String?) { meta?(metadata) }

    /// „Oszczędna”, „Normalna”, „Wysoka”: cały strumień razem z mniejszymi wersjami dla podglądów.
    private static func opcje(_ j: String) -> VideoPublishOptions {
        let m = j == "oszcz" ? 0.45 : j == "wys" ? 1.6 : 1.0
        return VideoPublishOptions(
            encoding: VideoEncoding(maxBitrate: Int(4_000_000 * m), maxFps: 30), simulcast: true,
            simulcastLayers: [VideoParameters(dimensions: .h360_169, encoding: VideoEncoding(maxBitrate: Int(450_000 * min(1, m)), maxFps: 20)),
                              VideoParameters(dimensions: .h720_169, encoding: VideoEncoding(maxBitrate: Int(1_700_000 * m), maxFps: 30))],
            degradationPreference: .maintainFramerate)
    }

    /// Zmiana jakości w trakcie: najpierw nowy tor, dopiero potem znika stary, więc obraz nie gaśnie.
    func jakosc(_ j: String, pauza: Bool) async {
        blokada.lock(); let zmiana = j != jakoscTeraz; jakoscTeraz = j; let r = pokoj, stara = publikacja; blokada.unlock()
        guard zmiana, let r, let stara else { return }
        let v = await LocalVideoTrack.createBufferTrack(name: "kamera", source: .camera, options: BufferCaptureOptions(dimensions: .h1080_169, fps: 30))
        dodatkowy(v)
        do {
            let n = try await r.localParticipant.publish(videoTrack: v, options: LTVNadajnik.opcje(j))
            if pauza { try? await v.mute() }
            try? await Task.sleep(for: .seconds(1.5))
            ustaw(r, v); zapisz(n)
            try? await r.localParticipant.unpublish(publication: stara)
        } catch { dodatkowy(nil) }
    }
    private var kapturer2: BufferCapturer?
    private func dodatkowy(_ v: LocalVideoTrack?) { blokada.lock(); kapturer2 = v?.capturer as? BufferCapturer; blokada.unlock() }
    private func zapisz(_ p: LocalTrackPublication?) { blokada.lock(); publikacja = p; blokada.unlock() }
    private var teraz: String { blokada.lock(); defer { blokada.unlock() }; return jakoscTeraz }

    /// Klatka z kamery (wołane z kolejki kamery).
    func klatka(_ sb: CMSampleBuffer) {
        blokada.lock(); let k = kapturer, k2 = kapturer2; blokada.unlock()
        k?.capture(sb)
        k2?.capture(sb)
    }

    /// Próbki z mikrofonu (wołane z kolejki kamery).
    func dzwiek(_ sb: CMSampleBuffer) {
        blokada.lock(); let gra = pokoj != nil; blokada.unlock()
        guard gra, let pcm = LTVNadajnik.pcm(sb) else { return }
        AudioManager.shared.mixer.capture(appAudio: pcm)
    }

    private static func pcm(_ sb: CMSampleBuffer) -> AVAudioPCMBuffer? {
        let n = CMSampleBufferGetNumSamples(sb)
        guard n > 0, let fd = CMSampleBufferGetFormatDescription(sb) else { return nil }
        let format = AVAudioFormat(cmAudioFormatDescription: fd)
        guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        b.frameLength = AVAudioFrameCount(n)
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sb, at: 0, frameCount: Int32(n), into: b.mutableAudioBufferList) == noErr else { return nil }
        return b
    }

    private func ustaw(_ r: Room?, _ v: LocalVideoTrack?) {
        blokada.lock(); pokoj = r; wideo = v; kapturer = v?.capturer as? BufferCapturer; kapturer2 = nil; if v == nil { publikacja = nil }; blokada.unlock()
    }

    private func stan() -> (Room?, LocalVideoTrack?) {
        blokada.lock(); defer { blokada.unlock() }
        return (pokoj, wideo)
    }

    func polacz(url: String, bilet: String, pauza: Bool) async throws {
        try await ltvDzwiekReczny()
        let r = Room(delegate: self, connectOptions: ConnectOptions(autoSubscribe: false),
                     roomOptions: RoomOptions(dynacast: true, suspendLocalVideoTracksInBackground: false))
        let v = await LocalVideoTrack.createBufferTrack(name: "kamera", source: .camera,
                                                        options: BufferCaptureOptions(dimensions: .h1080_169, fps: 30))
        // Klatki muszą płynąć już przed publikacją — z nich klient bierze wymiary (pion albo poziom).
        ustaw(r, v)
        do {
            try await r.connect(url: url, token: bilet)
            zapisz(try await r.localParticipant.publish(videoTrack: v, options: LTVNadajnik.opcje(teraz)))
            let a = await LocalAudioTrack.createTrack(options: AudioCaptureOptions(echoCancellation: false, autoGainControl: false, noiseSuppression: false))
            try await r.localParticipant.publish(audioTrack: a, options: AudioPublishOptions(encoding: AudioEncoding(maxBitrate: 128_000), dtx: false, red: true))
            if pauza { try? await v.mute() }
        } catch {
            ustaw(nil, nil)
            await r.disconnect()
            throw error
        }
    }

    /// Połączone / chwilowo przerywa / rozłączone na dobre.
    var polaczone: Bool { stan().0?.connectionState == .connected }
    var rozlaczone: Bool { (stan().0?.connectionState ?? .disconnected) == .disconnected }

    /// Serwer ocenia łącze telefonu jako słabe.
    var slabe: Bool {
        let q = stan().0?.localParticipant.connectionQuality
        return q == .poor || q == .lost
    }

    func pauza(_ p: Bool) async {
        guard let v = stan().1 else { return }
        if p { try? await v.mute() } else { try? await v.unmute() }
    }

    func rozlacz() async {
        let r = stan().0
        ustaw(nil, nil)
        await r?.disconnect()
    }
}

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
final class LTVNadajnik: @unchecked Sendable {
    private let blokada = NSLock()
    private var kapturer: BufferCapturer?
    private var pokoj: Room?
    private var wideo: LocalVideoTrack?

    /// Klatka z kamery (wołane z kolejki kamery).
    func klatka(_ sb: CMSampleBuffer) {
        blokada.lock(); let k = kapturer; blokada.unlock()
        k?.capture(sb)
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
        blokada.lock(); pokoj = r; wideo = v; kapturer = v?.capturer as? BufferCapturer; blokada.unlock()
    }

    private func stan() -> (Room?, LocalVideoTrack?) {
        blokada.lock(); defer { blokada.unlock() }
        return (pokoj, wideo)
    }

    func polacz(url: String, bilet: String, pauza: Bool) async throws {
        try await ltvDzwiekReczny()
        let r = Room(connectOptions: ConnectOptions(autoSubscribe: false),
                     roomOptions: RoomOptions(dynacast: true, suspendLocalVideoTracksInBackground: false))
        let v = await LocalVideoTrack.createBufferTrack(name: "kamera", source: .camera,
                                                        options: BufferCaptureOptions(dimensions: .h1080_169, fps: 30))
        // Klatki muszą płynąć już przed publikacją — z nich klient bierze wymiary (pion albo poziom).
        ustaw(r, v)
        do {
            try await r.connect(url: url, token: bilet)
            try await r.localParticipant.publish(videoTrack: v, options: VideoPublishOptions(
                encoding: VideoEncoding(maxBitrate: 4_000_000, maxFps: 30), simulcast: true,
                simulcastLayers: [VideoParameters(dimensions: .h360_169, encoding: VideoEncoding(maxBitrate: 450_000, maxFps: 20)),
                                  VideoParameters(dimensions: .h720_169, encoding: VideoEncoding(maxBitrate: 1_700_000, maxFps: 30))],
                degradationPreference: .maintainFramerate))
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

/// Obraz jednej kamery w reżyserce.
struct LTVTor: Identifiable {
    let id: String
    let tor: any VideoTrack
}

/// Reżyserka na telefonie: płynne podglądy wszystkich kamer na żywo.
@MainActor
final class LTVPodglady: ObservableObject {
    @Published private(set) var tory: [String: LTVTor] = [:]
    @Published private(set) var blad: String?

    /// Działa, dopóki ekran reżyserki jest otwarty (anulowanie zadania = rozłączenie).
    func ogladaj(api: LiveAPI, id: String) async {
        while !Task.isCancelled {
            let r = Room(roomOptions: RoomOptions(adaptiveStream: true))
            do {
                let j = try await api.wyslij(["op": "ltv_bilet", "id": id])
                guard let url = j["url"] as? String, let bilet = j["bilet"] as? String else { throw BladAPI(opis: "Brak biletu LiveTVML.") }
                try await ltvDzwiekReczny()
                try await r.connect(url: url, token: bilet)
                blad = nil
                while !Task.isCancelled, r.connectionState != .disconnected {
                    zbierz(r)
                    try? await Task.sleep(for: .seconds(1))
                }
            } catch {
                if !Task.isCancelled { blad = "Podglądy na żywo: " + error.localizedDescription }
            }
            await r.disconnect()
            tory = [:]
            if !Task.isCancelled { try? await Task.sleep(for: .seconds(2)) }
        }
    }

    private func zbierz(_ r: Room) {
        var nowe: [String: LTVTor] = [:]
        for (kto, u) in r.remoteParticipants {
            if let v = u.videoTracks.first(where: { !$0.isMuted })?.track as? any VideoTrack { nowe[kto.stringValue] = LTVTor(id: kto.stringValue, tor: v) }
        }
        let zmiana = nowe.count != tory.count || nowe.contains { k, v in tory[k].map { ObjectIdentifier($0.tor) != ObjectIdentifier(v.tor) } ?? true }
        if zmiana { tory = nowe }
    }
}

struct LTVObraz: View {
    let tor: LTVTor
    var body: some View {
        SwiftUIVideoView(tor.tor, layoutMode: .fit, mirrorMode: .off).id(ObjectIdentifier(tor.tor))
    }
}

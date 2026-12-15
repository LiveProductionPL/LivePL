// Interkom i tally w Studiu — Na żywo (Karol 15.12.2026, Figma 12:37 i 12:62): telefon reportera widzi, czy jest
// NA ANTENIE (czerwony), na PODGLĄDZIE (zielony) albo czeka; rozmawia z reżyserką „jak krótkofalówką”.
// Głos idzie przez nasz serwer (op ik_wyslij / ik_lista, 1–2 s opóźnienia) i nigdy nie trafia na antenę:
// gdy reporter mówi do studia, na antenę idzie w tym czasie cisza (Nagrywarka.cisza).
import AudioToolbox
import AVFoundation
import SwiftUI

struct IkWiad: Identifiable, Equatable {
    let id = UUID()
    let od: String
    let kto: String
    let doKogo: String
    let typ: String
    let tekst: String
    let at: Date
    let dl: Double
    var wyslane = true
}

/// Szybkie wiadomości (te same klucze co TVML_LIVE_IK_SZYBKIE na serwerze).
let ikSzybkie: [(String, String)] = [
    ("gotowy", "👍 Gotowy"), ("chwila", "✋ Chwila"), ("mow", "🎙 Mów"), ("wchodzisz", "● Wchodzisz za 3 s"),
    ("zejdz", "Zejdź z anteny"), ("blizej", "Podejdź bliżej"), ("glosniej", "Mów głośniej"), ("koniec", "Kończymy za minutę"),
]
func ikTekstSzybki(_ k: String) -> String { ikSzybkie.first { $0.0 == k }?.1 ?? k }

/// Odtwarza nagrania interkomu po kolei (nie nakładają się).
final class IkOdtwarzacz: NSObject, AVAudioPlayerDelegate {
    private var kolejka: [Data] = []
    private var gracz: AVAudioPlayer?

    func dodaj(_ d: Data) { kolejka.append(d); dalej() }

    private func dalej() {
        guard gracz == nil, !kolejka.isEmpty else { return }
        let d = kolejka.removeFirst()
        guard let g = try? AVAudioPlayer(data: d) else { dalej(); return }
        g.delegate = self
        gracz = g
        if !g.play() { gracz = nil; dalej() }
    }

    func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully flag: Bool) { gracz = nil; dalej() }
    func audioPlayerDecodeErrorDidOccur(_ p: AVAudioPlayer, error: Error?) { gracz = nil; dalej() }
}

/// Mikrofon dla interkomu, gdy telefon tylko reżyseruje (kamera wyłączona).
final class IkMikrofon {
    private var r: AVAudioRecorder?
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("interkom-mik.m4a")

    func start() -> Bool {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
        try? s.setActive(true)
        try? FileManager.default.removeItem(at: url)
        guard let r = try? AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000,
        ]) else { return false }
        self.r = r
        return r.record()
    }

    func stop() -> URL? {
        guard let r else { return nil }
        r.stop()
        self.r = nil
        return url
    }
}

extension LiveAPI {
    /// Głos do interkomu (multipart, pole „plik”, m4a AAC).
    func ikGlos(id: String, kam: String, doKogo: String, dl: Double, dane: Data) async throws {
        var r = zadanie()
        let granica = "tvml-" + UUID().uuidString
        r.setValue("multipart/form-data; boundary=\(granica)", forHTTPHeaderField: "Content-Type")
        var b = Data()
        func pole(_ n: String, _ v: String) {
            b.append("--\(granica)\r\nContent-Disposition: form-data; name=\"\(n)\"\r\n\r\n\(v)\r\n".data(using: .utf8)!)
        }
        pole("op", "ik_wyslij"); pole("id", id); pole("kam", kam); pole("do", doKogo); pole("ext", "mp4"); pole("dl", String(format: "%.1f", dl))
        b.append("--\(granica)\r\nContent-Disposition: form-data; name=\"plik\"; filename=\"interkom.m4a\"\r\nContent-Type: audio/mp4\r\n\r\n".data(using: .utf8)!)
        b.append(dane)
        b.append("\r\n--\(granica)--\r\n".data(using: .utf8)!)
        let (data, resp) = try await URLSession.shared.upload(for: r, from: b)
        _ = try odpowiedz(data, resp)
    }
}

extension LiveModel {
    /// Nowe wiadomości interkomu (tylko gdy serwer ma nowszy numer niż ostatnio widziany).
    func ikSprawdz(_ najnowszy: Int?) async {
        guard let id = t?.id, !ikPyta else { return }
        if ikN >= 0, let n = najnowszy, n <= ikN { return }
        ikPyta = true
        defer { ikPyta = false }
        guard let j = try? await api.wyslij(["op": "ik_lista", "id": id, "kam": kam, "od": ikN]) else { return }
        ikN = (j["ostatni"] as? Int) ?? ikN
        let nowe = (j["wiadomosci"] as? [[String: Any]]) ?? []
        for w in nowe {
            let typ = (w["typ"] as? String) ?? "tekst"
            if typ == "glos", let b = w["audio"] as? String, let d = Data(base64Encoded: b) { odtwarzacz.dodaj(d) }
            else { AudioServicesPlaySystemSound(1057) }
            ikLog.insert(IkWiad(od: (w["od"] as? String) ?? "", kto: (w["kto"] as? String) ?? "", doKogo: (w["do"] as? String) ?? "",
                                typ: typ, tekst: (w["tekst"] as? String) ?? "",
                                at: Date(timeIntervalSince1970: (w["at"] as? Double) ?? Date().timeIntervalSince1970), dl: (w["dl"] as? Double) ?? 0), at: 0)
        }
        if !nowe.isEmpty { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
        if ikLog.count > 30 { ikLog = Array(ikLog.prefix(30)) }
    }

    /// „Przytrzymaj i mów”: z kamerą — kopia mikrofonu (na antenę cisza), bez kamery — zwykły mikrofon.
    func ikZacznij(_ doKogo: String) {
        guard !mowie, let t, t.trwa else { return }
        mowie = true
        ikOd = Date()
        ikDo = doKogo
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if !kam.isEmpty { kamera.ikStart(url: FileManager.default.temporaryDirectory.appendingPathComponent("interkom.m4a")) }
        else if !mikrofon.start() { mowie = false; blad = "Brak dostępu do mikrofonu — zezwól w Ustawieniach." }
    }

    func ikPusc() {
        guard mowie else { return }
        mowie = false
        let dl = Date().timeIntervalSince(ikOd), doKogo = ikDo
        if !kam.isEmpty {
            kamera.ikStop { url in Task { @MainActor in await self.ikWyslijPlik(url, dl, doKogo) } }
        } else {
            let u = mikrofon.stop()
            Task { await ikWyslijPlik(u, dl, doKogo) }
        }
    }

    func ikWyslijPlik(_ url: URL?, _ dl: Double, _ doKogo: String) async {
        guard let url, let id = t?.id else { return }
        defer { try? FileManager.default.removeItem(at: url) }
        guard dl >= 0.4, let dane = try? Data(contentsOf: url), dane.count >= 200 else { return }
        var ok = true
        do { try await api.ikGlos(id: id, kam: kam, doKogo: doKogo, dl: dl, dane: dane) } catch { ok = false; blad = error.localizedDescription }
        ikLog.insert(IkWiad(od: "ja", kto: "", doKogo: doKogo, typ: "glos", tekst: "", at: Date(), dl: (dl * 10).rounded() / 10, wyslane: ok), at: 0)
    }

    func ikSzybka(_ k: String, do doKogo: String) async {
        guard let id = t?.id else { return }
        do {
            _ = try await api.wyslij(["op": "ik_wyslij", "id": id, "kam": kam, "do": doKogo, "szybka": k])
            ikLog.insert(IkWiad(od: "ja", kto: "", doKogo: doKogo, typ: "tekst", tekst: ikTekstSzybki(k), at: Date(), dl: 0), at: 0)
        } catch { blad = error.localizedDescription }
    }

    func ikNazwa(_ x: String) -> String {
        switch x {
        case "studio": return "Reżyserka"
        case "wszyscy": return "wszyscy"
        case "ja": return "Ty"
        default: return t?.kamery.first(where: { $0.id == x }).map { imie($0) } ?? x
        }
    }
}

/// Duży przycisk „przytrzymaj i mów” (puszczenie = wysłanie).
struct PrzyciskMow: View {
    let tekst: String
    let mowie: Bool
    let start: () -> Void
    let stop: () -> Void
    @State private var wcisniety = false

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "mic.fill").font(.title2)
            Text(mowie ? "Mówisz, puść" : "Trzymaj i mów").font(.footnote.weight(.bold)).multilineTextAlignment(.center)
            Text(tekst).font(.caption).lineLimit(1)
        }
            .padding(4).frame(maxWidth: .infinity, maxHeight: .infinity)
            .szklo(18, mowie ? Kolory.czerwony : Kolory.zloty, dotyk: true)
            .foregroundStyle(mowie ? Color.white : Kolory.naZlotym)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !wcisniety { wcisniety = true; start() } }
                .onEnded { _ in wcisniety = false; stop() })
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Przytrzymaj, mów, puść — wiadomość głosowa interkomu")
    }
}

/// Ostatnie wiadomości interkomu.
struct IkLista: View {
    @ObservedObject var m: LiveModel
    let ile: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if m.ikLog.isEmpty { Text("Na razie cisza.").font(.caption).foregroundStyle(Kolory.tekst2) }
            ForEach(Array(m.ikLog.prefix(ile))) { w in
                (Text(w.od == "ja" ? "Ty → \(m.ikNazwa(w.doKogo)) " : "\(m.ikNazwa(w.od))\(w.kto.isEmpty ? "" : " (\(w.kto))") ").bold().foregroundColor(Kolory.zloty)
                 + Text(w.typ == "glos" ? "🎙 głos \(String(format: "%.1f", w.dl)) s" + (w.wyslane ? "" : " — nie wysłano") : w.tekst))
                    .font(.caption).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

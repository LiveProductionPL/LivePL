// Studio — natywny start (Karol 14.12.2026: „w aplikacji Studio tylko natywnie, bez www”).
// Lista rolek z serwera (op list), nowa rolka, rolka z montażem AI, kopia, usuwanie i wejście w „Na żywo”.
// Rolkę otwiera natywny EdytorRolki; panel w przeglądarce służy tylko reżyserce transmisji.
import AVFoundation
import SwiftUI

struct RolkaSkrot: Decodable, Identifiable, Equatable {
    struct Podglad: Decodable, Equatable { let src: String; let typ: String; let t: Double? }
    let id: String
    let tytul: String
    let autor: String
    let zmieniono: String
    let stan: String
    let wersja: Int
    let dlugosc: Double
    let format: String
    let plakat: String
    let podglad: Podglad?

    var obrazek: URL? {
        let s = !plakat.isEmpty ? plakat : (podglad?.typ == "obraz" ? podglad?.src ?? "" : "")
        return s.isEmpty ? nil : URL(string: s, relativeTo: URL(string: "https://tvml.pl/"))?.absoluteURL
    }
    /// Klatka z pierwszego klipu wideo (robocza rolka bez okładki).
    var klatka: (URL, Double)? {
        guard plakat.isEmpty, let p = podglad, p.typ == "wideo", !p.src.isEmpty,
              let u = URL(string: p.src, relativeTo: URL(string: "https://tvml.pl/"))?.absoluteURL else { return nil }
        return (u, p.t ?? 0.1)
    }
    var skladaSie: Bool { stan == "kolejka" || stan == "render" }
    var nazwaStanu: String {
        switch stan {
        case "gotowa": return wersja > 1 ? "Gotowy film · wersja \(wersja)" : "Gotowy film"
        case "kolejka", "render": return "Składa się…"
        case "blad": return "Błąd składania"
        default: return "Robocza"
        }
    }
}

extension RolkiAPI {
    func lista() async throws -> [RolkaSkrot] {
        #if DEBUG
        if PrzykladDoZrzutow.wlaczony { return PrzykladDoZrzutow.rolki }
        #endif
        let j = try await wyslij(["op": "list"])
        return try JSONDecoder().decode([RolkaSkrot].self, from: JSONSerialization.data(withJSONObject: j["rolki"] ?? []))
    }

    func nowa(_ tytul: String) async throws -> String {
        let j = try await wyslij(["op": "nowa", "tytul": tytul])
        guard let r = j["rolka"] as? [String: Any], let id = r["id"] as? String else { throw BladAPI(opis: "Nie udało się założyć rolki.") }
        return id
    }
}

struct StudioStart: View {
    let token: String
    let imie: String
    let zamknij: () -> Void

    @State private var rolki: [RolkaSkrot] = []
    @State private var laduje = true
    @State private var blad: String?
    @State private var otwarta: OtwartaRolka?
    @State private var naZywo = false
    @State private var lektor = false
    @State private var doUsuniecia: RolkaSkrot?
    @State private var pracuje = false

    private var api: RolkiAPI { RolkiAPI(token: token) }
    private let kolumny = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 10) {
                        kafel("Nowa rolka", "plus", Kolory.zloty, Kolory.naZlotym) { Task { await nowa(ai: false) } }
                        kafel("Montaż AI", "sparkles", Kolory.hex(0x7C3AED), .white) { Task { await nowa(ai: true) } }
                        kafel("Na żywo", "dot.radiowaves.left.and.right", Kolory.czerwony, .white) { naZywo = true }
                        kafel("Lektor", "mic.fill", Kolory.karta2, .white) { lektor = true }
                    }
                    .disabled(pracuje)
                    Text("Rolki").font(.title3.weight(.bold))
                    if laduje && rolki.isEmpty {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    } else if rolki.isEmpty {
                        Text("Nie ma jeszcze rolek. Zacznij od „Nowa rolka” albo „Montaż AI”.")
                            .font(.subheadline).foregroundStyle(Kolory.tekst2)
                    } else {
                        LazyVGrid(columns: kolumny, spacing: 12) {
                            ForEach(rolki) { r in karta(r) }
                        }
                    }
                }
                .padding(16)
            }
            .refreshable { await Task { await wczytaj() }.value }
            .background(Kolory.tlo.ignoresSafeArea())
            .navigationTitle("Studio")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zamknij", action: zamknij) } }
        }
        .preferredColorScheme(.dark)
        .task { await wczytaj() }
        .fullScreenCover(item: $otwarta) { r in
            EdytorRolki(id: r.id, token: r.token, odAI: r.ai,
                        zamknij: { otwarta = nil; Task { await wczytaj() } },
                        wPrzegladarce: { otwarta = nil })
        }
        .fullScreenCover(isPresented: $naZywo) {
            NaZywo(token: token, imie: imie, zamknij: { naZywo = false })
        }
        .fullScreenCover(isPresented: $lektor) {
            LektorLista(token: token, zamknij: { lektor = false })
        }
        .confirmationDialog("Usunąć rolkę?", isPresented: Binding(get: { doUsuniecia != nil }, set: { if !$0 { doUsuniecia = nil } }), titleVisibility: .visible) {
            Button("Usuń „\(doUsuniecia?.tytul ?? "")”", role: .destructive) {
                if let r = doUsuniecia { Task { await usun(r) } }
            }
            Button("Anuluj", role: .cancel) {}
        } message: { Text("Rolka zniknie razem z klipami i gotowym filmem. Tego nie da się cofnąć.") }
        .alert("Studio", isPresented: Binding(get: { blad != nil }, set: { if !$0 { blad = nil } })) {
            Button("OK") { blad = nil }
        } message: { Text(blad ?? "") }
    }

    private func kafel(_ t: String, _ ikona: String, _ tlo: Color, _ kolor: Color, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            VStack(spacing: 8) {
                Image(systemName: ikona).font(.title2.weight(.semibold))
                Text(t).font(.footnote.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 16)
            .background(tlo, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .foregroundStyle(kolor)
        }
        .buttonStyle(.plain)
    }

    private func karta(_ r: RolkaSkrot) -> some View {
        Button { otwarta = OtwartaRolka(id: r.id, token: token) } label: {
            VStack(alignment: .leading, spacing: 6) {
                // Obraz jako nakładka: szerokie zdjęcie nie rozpycha kafelka poza kolumnę.
                Kolory.karta2.aspectRatio(9.0 / 16.0, contentMode: .fit).overlay {
                    if let u = r.obrazek {
                        AsyncImage(url: u) { i in i.resizable().scaledToFill() } placeholder: { Color.clear }
                    } else if let k = r.klatka {
                        KlatkaWideo(url: k.0, t: k.1)
                    } else {
                        Image(systemName: "film").font(.title).foregroundStyle(Kolory.tekst2)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
                Text(r.tytul).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                Text(r.nazwaStanu + (r.dlugosc > 0 ? String(format: " · %d:%02d", Int(r.dlugosc) / 60, Int(r.dlugosc) % 60) : ""))
                    .font(.caption).foregroundStyle(r.stan == "blad" ? Kolory.czerwony : Kolory.tekst2)
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Kopia rolki", systemImage: "plus.square.on.square") { Task { await kopia(r) } }
            Button("Usuń", systemImage: "trash", role: .destructive) { doUsuniecia = r }
        }
    }

    private func wczytaj() async {
        laduje = true; defer { laduje = false }
        do { rolki = try await api.lista() } catch where BladAPI.przerwane(error) {} catch { blad = error.localizedDescription }
    }

    private func nowa(ai: Bool) async {
        pracuje = true; defer { pracuje = false }
        let data = Date().formatted(.dateTime.day(.twoDigits).month(.twoDigits).year())
        do {
            let id = try await api.nowa((ai ? "Rolka AI " : "Rolka ") + data)
            otwarta = OtwartaRolka(id: id, token: token, ai: ai)
        } catch { blad = error.localizedDescription }
    }

    private func kopia(_ r: RolkaSkrot) async {
        do {
            let j = try await api.wyslij(["op": "duplikuj", "id": r.id])
            if let n = j["rolka"] as? [String: Any], let id = n["id"] as? String { otwarta = OtwartaRolka(id: id, token: token) }
            await wczytaj()
        } catch { blad = error.localizedDescription }
    }

    private func usun(_ r: RolkaSkrot) async {
        do { _ = try await api.wyslij(["op": "usun", "id": r.id]); rolki.removeAll { $0.id == r.id } }
        catch { blad = error.localizedDescription }
        doUsuniecia = nil
    }
}

/// Miniatura z klatki wideo na serwerze (AVAssetImageGenerator czyta tylko potrzebny fragment pliku); pamięć podręczna na czas działania aplikacji.
struct KlatkaWideo: View {
    let url: URL
    let t: Double
    @State private var obraz: UIImage?
    @MainActor static var pamiec: [String: UIImage] = [:]

    var body: some View {
        ZStack {
            if let obraz {
                Image(uiImage: obraz).resizable().scaledToFill()
            } else {
                Image(systemName: "film").font(.title).foregroundStyle(Kolory.tekst2)
            }
        }
        .task(id: url) {
            let klucz = url.absoluteString + "#\(t)"
            if let o = Self.pamiec[klucz] { obraz = o; return }
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            g.appliesPreferredTrackTransform = true
            g.maximumSize = CGSize(width: 400, height: 400)
            if let (cg, _) = try? await g.image(at: CMTime(seconds: t, preferredTimescale: 600)) {
                let o = UIImage(cgImage: cg)
                Self.pamiec[klucz] = o
                obraz = o
            }
        }
    }
}

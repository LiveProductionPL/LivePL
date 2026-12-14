// Natywne Studio Rolek — galeria muzyki redakcji (op muzyka_lista / muzyka_uzyj), bez wychodzenia z edytora.
// Odsłuch utworu przed wybraniem; „Użyj” kopiuje utwór do rolki i ustawia go jako muzykę pod całością.
import AVFoundation
import SwiftUI

struct Utwor: Decodable, Identifiable {
    var id: String
    var tytul: String
    var kategoria: String
    var dlugosc: Double
    var src: String
    var url: URL? { src.isEmpty ? nil : URL(string: src, relativeTo: URL(string: "https://tvml.pl/"))?.absoluteURL }
}

extension RolkiAPI {
    func muzykaLista() async throws -> [Utwor] {
        let j = try await wyslij(["op": "muzyka_lista"])
        guard let u = j["utwory"] else { return [] }
        return try JSONDecoder().decode([Utwor].self, from: JSONSerialization.data(withJSONObject: u))
    }

    func muzykaUzyj(_ id: String, _ mid: String) async throws -> Media {
        let j = try await wyslij(["op": "muzyka_uzyj", "id": id, "mid": mid])
        guard let m = j["media"] else { throw BladAPI(opis: "Nie udało się dodać utworu.") }
        return try JSONDecoder().decode(Media.self, from: JSONSerialization.data(withJSONObject: m))
    }
}

extension EdytorModel {
    func uzyjMuzyki(_ u: Utwor) async {
        pauza()
        await zapiszTeraz()
        do {
            let md = try await api.muzykaUzyj(id, u.id)
            media[md.id] = md
            zmien { $0.muzyka.m = md.id }
        } catch {
            blad = error.localizedDescription
        }
    }
}

struct GaleriaMuzyki: View {
    @ObservedObject var m: EdytorModel
    @Environment(\.dismiss) private var zamknij
    @State private var utwory: [Utwor] = []
    @State private var laduje = true
    @State private var gra: String?
    @State private var dodaje: String?
    @State private var odsluch = AVPlayer()

    var body: some View {
        NavigationStack {
            Group {
                if laduje {
                    ProgressView()
                } else if utwory.isEmpty {
                    ContentUnavailableView("Galeria jest pusta", systemImage: "music.note.list",
                                           description: Text("Utwory dodasz w panelu na komputerze (Studio Rolek → Muzyka)."))
                } else {
                    List(utwory) { u in
                        HStack(spacing: 12) {
                            Button {
                                if gra == u.id { odsluch.pause(); gra = nil }
                                else if let url = u.url { odsluch.replaceCurrentItem(with: AVPlayerItem(url: url)); odsluch.play(); gra = u.id }
                            } label: {
                                Image(systemName: gra == u.id ? "stop.circle.fill" : "play.circle.fill").font(.title)
                            }
                            .buttonStyle(.plain)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(u.tytul).font(.body.weight(.semibold)).lineLimit(1)
                                Text("\(Slowniki.nazwa(u.kategoria)) · \(String(format: "%d:%02d", Int(u.dlugosc) / 60, Int(u.dlugosc) % 60))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if dodaje == u.id {
                                ProgressView()
                            } else {
                                Button("Użyj") {
                                    dodaje = u.id
                                    odsluch.pause(); gra = nil
                                    Task { await m.uzyjMuzyki(u); dodaje = nil; zamknij() }
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(dodaje != nil)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Muzyka z galerii")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zamknij") { odsluch.pause(); zamknij() } } }
        }
        .task {
            do { utwory = try await m.api.muzykaLista() } catch { m.blad = error.localizedDescription }
            laduje = false
        }
        .onDisappear { odsluch.pause() }
    }
}

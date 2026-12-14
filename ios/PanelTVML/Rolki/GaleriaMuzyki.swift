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

/// Działy galerii — ta sama kolejność i nazwy co w panelu (backend/lib/rolki_muzyka.php, tvml_muzyka_kategorie).
struct DzialMuzyki: Identifiable { let id: String; let nazwa: String }

let dzialyMuzyki: [DzialMuzyki] = [
    .init(id: "informacyjna", nazwa: "Informacyjna"), .init(id: "spokojna", nazwa: "Spokojna"), .init(id: "energiczna", nazwa: "Energiczna"), .init(id: "sport", nazwa: "Sport"),
    .init(id: "uroczysta", nazwa: "Uroczysta"), .init(id: "refleksyjna", nazwa: "Refleksyjna"), .init(id: "swiateczna", nazwa: "Świąteczna"), .init(id: "napiecie", nazwa: "Napięcie"),
    .init(id: "rock", nazwa: "Rock"), .init(id: "elektroniczna", nazwa: "Elektroniczna"), .init(id: "hiphop", nazwa: "Hip-hop"), .init(id: "akustyczna", nazwa: "Akustyczna"),
    .init(id: "jazz", nazwa: "Jazz"), .init(id: "kinowa", nazwa: "Kinowa"), .init(id: "rodzinna", nazwa: "Rodzinna"), .init(id: "inne", nazwa: "Inne"),
]

struct GaleriaMuzyki: View {
    @ObservedObject var m: EdytorModel
    @Environment(\.dismiss) private var zamknij
    @State private var utwory: [Utwor] = []
    @State private var laduje = true
    @State private var gra: String?
    @State private var dodaje: String?
    @State private var odsluch = AVPlayer()
    @State private var dzial = ""

    /// Działy, w których są utwory (w kolejności panelu; nieznane na końcu).
    private var dzialy: [DzialMuzyki] {
        let maja = Set(utwory.map(\.kategoria))
        var w = dzialyMuzyki.filter { maja.contains($0.id) }
        for k in maja.sorted() where !w.contains(where: { $0.id == k }) { w.append(.init(id: k, nazwa: Slowniki.nazwa(k))) }
        return w
    }

    var body: some View {
        NavigationStack {
            Group {
                if laduje {
                    ProgressView()
                } else if utwory.isEmpty {
                    ContentUnavailableView("Galeria jest pusta", systemImage: "music.note.list",
                                           description: Text("Utwory dodasz w panelu na komputerze (Studio → Muzyka)."))
                } else {
                    VStack(spacing: 0) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                chip("", "Wszystkie (\(utwory.count))")
                                ForEach(dzialy) { d in chip(d.id, "\(d.nazwa) (\(utwory.filter { $0.kategoria == d.id }.count))") }
                            }
                            .padding(.horizontal, 16).padding(.vertical, 10)
                        }
                        List {
                            ForEach(dzialy.filter { dzial.isEmpty || $0.id == dzial }) { d in
                                Section(d.nazwa) {
                                    ForEach(utwory.filter { $0.kategoria == d.id }) { u in wiersz(u) }
                                }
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

    private func chip(_ k: String, _ nazwa: String) -> some View {
        Button { dzial = k } label: {
            Text(nazwa).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(dzial == k ? Color(red: 0.83, green: 0.69, blue: 0.22) : Color.white.opacity(0.1), in: Capsule())
                .foregroundStyle(dzial == k ? Color.black : Color.white)
        }
        .buttonStyle(.plain)
    }

    private func wiersz(_ u: Utwor) -> some View {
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
                Text(String(format: "%d:%02d", Int(u.dlugosc) / 60, Int(u.dlugosc) % 60)).font(.caption).foregroundStyle(.secondary)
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

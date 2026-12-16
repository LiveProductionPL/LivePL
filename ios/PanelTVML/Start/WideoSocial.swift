// „Wideo i social” według projektu z Figmy (37:3, zatwierdzony 16.12.2026): karta Studia ze zdjęciem kamery
// i ostatnie rolki. „Na żywo” jest w środku Studia, nie powielamy go na tej karcie.
import SwiftUI

struct KartaStudia: View {
    let licznik: Int
    let otworz: () -> Void

    var body: some View {
        Button(action: otworz) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text("Studio").font(.largeTitle.weight(.bold)).foregroundStyle(.white)
                    if licznik > 0 { Licznik(n: licznik) }
                }
                Text("Rolki, filmy\ni transmisje na żywo").font(.subheadline).foregroundStyle(.white.opacity(0.78))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 14)
                HStack(spacing: 6) {
                    Text("Otwórz").font(.subheadline.weight(.semibold))
                    Image(systemName: "chevron.right").font(.footnote.weight(.bold))
                }
                .foregroundStyle(Kolory.naZlotym)
                .padding(.leading, 18).padding(.trailing, 14)
                .frame(minHeight: 38)
                .background(Kolory.zloty, in: Capsule())
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 204, alignment: .leading)
            .background {
                // Obraz jako nakładka: nie rozpycha karty. Kamera jest po prawej, tekst na ciemnej lewej połowie.
                Color.black.overlay(alignment: .trailing) { Image("StudioKamera").resizable().scaledToFill() }
                    .overlay {
                        LinearGradient(stops: [.init(color: .black.opacity(0.72), location: 0), .init(color: .clear, location: 0.62)],
                                       startPoint: .leading, endPoint: .trailing)
                    }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 1) }
            .shadow(color: Kolory.hex(0xE5322D).opacity(0.22), radius: 15, y: 8)
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(StylKafla())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Studio. Rolki, filmy i transmisje na żywo. Otwórz")
        .accessibilityAddTraits(.isButton)
    }
}

/// Dwie ostatnio zmieniane rolki; stuknięcie otwiera od razu edytor. Pusta lista nie zajmuje miejsca na ekranie.
struct OstatnieRolki: View {
    let token: String
    /// Zmienia się po zamknięciu Studia i po pociągnięciu w dół — lista wczytuje się od nowa.
    let odswiezenie: String
    let wszystkie: () -> Void

    @State private var rolki: [RolkaSkrot] = []
    @State private var postep: [String: Int] = [:]
    @State private var blad = false
    @State private var otwarta: OtwartaRolka?
    @State private var poEdycji = 0

    private var api: RolkiAPI { RolkiAPI(token: token) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !rolki.isEmpty {
                NaglowekSekcji(tytul: "Ostatnie", akcja: "Wszystkie", wykonaj: wszystkie)
                HStack(alignment: .top, spacing: 13) {
                    ForEach(rolki) { r in
                        Button { otwarta = OtwartaRolka(id: r.id, token: token) } label: { KafelRolki(rolka: r, postep: postep[r.id]) }
                            .buttonStyle(StylKafla())
                    }
                    if rolki.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            } else if blad {
                Text("Nie udało się pobrać ostatnich rolek. Pociągnij w dół, żeby spróbować ponownie.")
                    .font(.footnote).foregroundStyle(Kolory.tekst2).padding(.horizontal, 4)
            }
        }
        .task(id: "\(token)|\(odswiezenie)|\(poEdycji)") { await pilnuj() }
        .fullScreenCover(item: $otwarta) { r in
            EdytorRolki(id: r.id, token: r.token, odAI: r.ai,
                        zamknij: { otwarta = nil; poEdycji += 1 },
                        wPrzegladarce: { otwarta = nil; poEdycji += 1 })
        }
    }

    /// Wczytuje listę, a gdy któraś rolka się składa — co 6 s odświeża jej postęp aż do końca.
    private func pilnuj() async {
        guard !token.isEmpty else { return }
        while !Task.isCancelled {
            do {
                let l = try await api.lista()
                rolki = Array(l.sorted { $0.zmieniono > $1.zmieniono }.prefix(2))
                blad = false
            } catch where BladAPI.przerwane(error) { return } catch { blad = true; return }
            let wToku = rolki.filter(\.skladaSie)
            guard !wToku.isEmpty else { return }
            for r in wToku {
                if let j = try? await api.wyslij(["op": "stan", "id": r.id]),
                   let p = ((j["rolka"] as? [String: Any]) ?? j)["postep"] as? Int { postep[r.id] = min(100, max(0, p)) }
            }
            try? await Task.sleep(for: .seconds(6))
        }
    }
}

private struct KafelRolki: View {
    let rolka: RolkaSkrot
    let postep: Int?

    private var czas: String? { rolka.dlugosc > 0 ? String(format: "%d:%02d", Int(rolka.dlugosc) / 60, Int(rolka.dlugosc) % 60) : nil }
    private var stan: (tekst: String, kolor: Color, pasek: Double) {
        if rolka.skladaSie { return (postep.map { "Składa się \($0)%" } ?? "Czeka na złożenie", Kolory.zloty, Double(postep ?? 0) / 100) }
        switch rolka.stan {
        case "gotowa": return ("Gotowy film", Kolory.zielony, 1)
        case "blad": return ("Błąd składania", Kolory.czerwony, 1)
        default: return ("Robocza", Kolory.tekst2, 0)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Kolory.karta2.frame(height: 104).overlay {
                if let u = rolka.obrazek {
                    AsyncImage(url: u) { i in i.resizable().scaledToFill() } placeholder: { Color.clear }
                } else if let k = rolka.klatka {
                    KlatkaWideo(url: k.0, t: k.1)
                } else {
                    Image(systemName: "film").font(.title).foregroundStyle(Kolory.tekst2)
                }
            }
            .clipped()
            .overlay(alignment: .bottomTrailing) {
                if let czas {
                    Text(czas).font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(.white)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 7, style: .continuous)).padding(8)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(rolka.tytul.isEmpty ? "Bez tytułu" : rolka.tytul).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .lineLimit(1)
                Text(rolka.format == "16x9" ? "Film" : "Rolka").font(.caption).foregroundStyle(Kolory.tekst2)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Kolory.karta2)
                        Capsule().fill(stan.kolor).frame(width: g.size.width * stan.pasek)
                    }
                }
                .frame(height: 4).padding(.top, 5)
                Text(stan.tekst).font(.caption2.weight(.medium)).foregroundStyle(rolka.skladaSie ? Kolory.tekst2 : stan.kolor).lineLimit(1)
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kolory.karta)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

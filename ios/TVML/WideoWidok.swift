import SwiftUI

/// Wideo z kanału YouTube TVML (dziś @TVMLlive; kanał i wyróżniony film przejdą do panelu).
struct WideoWidok: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.horizontalSizeClass) private var klasa
    @State private var odtwarzany: Film?
    /// iPad: wyróżniony film większy, reszta w siatce po 2–3 (UkladIPada.swift)
    @State private var szerokosc: CGFloat = 0
    private var szeroki: Bool { UkladIPada.szeroki(klasa, szerokosc) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(Napisy.t("app.video", "Wideo")).font(Czcionka.naglowek(26))
                    Spacer()
                    Label("YouTube @TVMLlive", systemImage: "play.rectangle").czcionka(12, .semibold).foregroundStyle(Color(hex: "#a8b3c8"))
                }
                .foregroundStyle(.white)
                if m.filmy.isEmpty { ProgressView().tint(.white).frame(maxWidth: .infinity, minHeight: 240) }
                if let pierwszy = m.filmy.first {
                    Button { odtwarzany = pierwszy } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            ZStack(alignment: .topLeading) {
                                AsyncImage(url: pierwszy.obraz) { $0.resizable().scaledToFill() } placeholder: { Color(hex: "#1c2840") }
                                    .frame(height: szeroki ? 440 : 200).frame(maxWidth: .infinity).clipped()
                                Text(Napisy.t("app.featured", "Wyróżnione").uppercased(with: Jezyk.locale())).czcionka(11, .heavy).kerning(1).foregroundStyle(.white)
                                    .padding(.horizontal, 8).padding(.vertical, 4).background(Color(hex: "#c8102e"), in: RoundedRectangle(cornerRadius: 6)).padding(12)
                                Image(systemName: "play.circle.fill").font(.system(size: 60)).foregroundStyle(Color(hex: "#1d1400"), Barwy.zloto)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            .frame(height: szeroki ? 440 : 200)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            Text(pierwszy.tytul).czcionka(18, .bold).foregroundStyle(.white).multilineTextAlignment(.leading)
                            Text(Film.data(pierwszy.data)).czcionka(12).foregroundStyle(Color(hex: "#a8b3c8"))
                        }
                    }
                    .buttonStyle(.plain)
                }
                if szeroki {
                    siatka
                } else {
                ForEach(m.filmy.dropFirst()) { f in
                    Button { odtwarzany = f } label: {
                        HStack(spacing: 12) {
                            KafelFilmu(film: f, szerokosc: 150, zPodpisem: false)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(f.tytul).czcionka(14, .bold).foregroundStyle(.white).multilineTextAlignment(.leading).lineLimit(3)
                                Text(Film.data(f.data)).czcionka(12).foregroundStyle(Color(hex: "#a8b3c8"))
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(.plain)
                }
                }
                // koniec listy: kolejne 15 filmów z archiwum dopiero po stuknięciu (jak na Androidzie)
                if m.filmyKursor != nil && !m.filmy.isEmpty {
                    Group {
                        if m.ladujeFilmy {
                            ProgressView().tint(.white)
                        } else {
                            Button { Task { await m.wiecejFilmow() } } label: {
                                Text(Napisy.t("app.videoMore", "Starsze filmy")).czcionka(15, .bold).foregroundStyle(.white)
                                    .padding(.horizontal, 20).frame(minHeight: 44)
                                    .background(Color(hex: "#1c2840"), in: Capsule())
                                    .overlay(Capsule().stroke(Color.white.opacity(0.2)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 60)
                }
            }
            .padding(UkladIPada.margines(szeroki))
        }
        .mierzSzerokosc($szerokosc)
        // własne zadanie: SwiftUI anulowało odświeżenie przy przerysowaniu (laduje), a to dawało „Bez internetu”
        .refreshable { await Task { await m.odswiez(wymus: true) }.value }
        .background(Color(hex: "#070d1a"))
        .fullScreenCover(item: $odtwarzany) { f in
            if let adres = f.osadzenie { Odtwarzacz(adres: adres) }
        }
    }

    /// iPad: filmy (bez wyróżnionego) w siatce po 2–3, z tytułem i datą pod miniaturą.
    @ViewBuilder private var siatka: some View {
        let reszta = Array(m.filmy.dropFirst())
        let dostepne = szerokosc - 2 * UkladIPada.margines(true)
        let n = max(UkladIPada.kolumny(dostepne), 2)
        let w = (dostepne - CGFloat(n - 1) * 16) / CGFloat(n)
        Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 20) {
            ForEach(0..<((reszta.count + n - 1) / n), id: \.self) { r in
                GridRow {
                    ForEach(0..<n, id: \.self) { c in
                        let i = r * n + c
                        if i < reszta.count {
                            let f = reszta[i]
                            Button { odtwarzany = f } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    KafelFilmu(film: f, szerokosc: w, zPodpisem: false)
                                    Text(f.tytul).czcionka(15, .bold).foregroundStyle(.white).multilineTextAlignment(.leading).lineLimit(2)
                                        .frame(width: w, alignment: .leading)
                                    Text(Film.data(f.data)).czcionka(12).foregroundStyle(Color(hex: "#a8b3c8"))
                                }
                            }
                            .buttonStyle(.plain)
                        } else {
                            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        }
                    }
                }
            }
        }
    }
}

struct KafelFilmu: View {
    let film: Film
    var szerokosc: CGFloat = 220
    var zPodpisem = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                AsyncImage(url: film.obraz) { $0.resizable().scaledToFill() } placeholder: { Color(hex: "#1c2840") }
                Image(systemName: "play.fill").font(.system(size: 18)).foregroundStyle(.white)
                    .frame(width: 40, height: 40).background(.black.opacity(0.55), in: Circle())
            }
            .frame(width: szerokosc, height: szerokosc * 9 / 16)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            if zPodpisem {
                Text(film.tytul).czcionka(13, .semibold).foregroundStyle(Barwy.tekst).lineLimit(2).frame(width: szerokosc, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Napisy.t("app.videoItem", "Film") + ": " + film.tytul)
    }
}

extension Film {
    static func data(_ iso: String) -> String {
        guard let d = ISO8601DateFormatter().date(from: iso) else { return "" }
        let f = RelativeDateTimeFormatter()
        f.locale = Jezyk.locale()
        return f.localizedString(for: d, relativeTo: .now)
    }
}

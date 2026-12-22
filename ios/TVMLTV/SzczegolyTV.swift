// TVML 2.15 na Apple TV: artykuł, film z YouTube i okno z kodem QR „na telefonie”.
// Apple TV nie ma przeglądarki, więc artykuł to sam tekst (akapity, śródtytuły, listy, cytaty), a komentarze, galerie
// i osadzenia są pod kodem QR w telefonie. Filmy YouTube otwiera aplikacja YouTube, a bez niej kod QR.
import SwiftUI
import UIKit

struct ArtykulEkranTV: View {
    @EnvironmentObject private var dane: DaneTV
    let poczatek: ArtykulTV
    @State private var pelny: ArtykulTV?
    @State private var wczytano = false
    @State private var qr: KodTV?
    @StateObject private var lektor = LektorTV()

    var body: some View {
        let a = pelny ?? poczatek
        ZStack {
            BarwyTV.tlo.ignoresSafeArea()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 64) {
                        VStack(alignment: .leading, spacing: 0) {
                            if !a.kategoria.isEmpty {
                                Text(a.kategoria.uppercased()).font(CzcionkaTV.os(26, 700)).tracking(2).foregroundStyle(BarwyTV.zloto)
                            }
                            Text(a.tytul)
                                .font(CzcionkaTV.os(60, 800)).foregroundStyle(Color.white)
                                .lineSpacing(6)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 18)
                            if !a.lead.isEmpty {
                                Text(a.lead)
                                    .font(CzcionkaTV.os(34)).foregroundStyle(BarwyTV.slaby)
                                    .lineSpacing(8).lineLimit(6)
                                    .padding(.top, 28)
                            }
                            Text([a.autor, a.kiedy].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(CzcionkaTV.os(28)).foregroundStyle(BarwyTV.slaby)
                                .padding(.top, 28)
                            HStack(spacing: 24) {
                                if LektorTV.dostepny {
                                    PrzyciskTV(napis: lektor.mowi ? "Zatrzymaj" : "Posłuchaj") { lektor.przelacz(doCzytania(a)) }
                                }
                                if let u = a.adres {
                                    PrzyciskTV(napis: "Na telefonie") {
                                        qr = KodTV(naglowek: "Czytaj na telefonie", tytul: a.tytul, adres: u.absoluteString,
                                                   opis: "Zeskanuj kod aparatem w telefonie. Artykuł ze zdjęciami i komentarzami otworzy się na tvml.pl.")
                                    }
                                }
                            }
                            .padding(.top, 40)
                            .focusSection()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if a.duzyObraz != nil {
                            VStack(alignment: .leading, spacing: 14) {
                                ObrazTV(adres: a.duzyObraz, zapas: a.obraz)
                                    .frame(width: 800, height: 450)
                                    .clipShape(RoundedRectangle(cornerRadius: 18))
                                if !a.zrodloZdjecia.isEmpty {
                                    Text(a.zrodloZdjecia).font(CzcionkaTV.os(24)).foregroundStyle(BarwyTV.slaby).lineLimit(1)
                                }
                            }
                        }
                    }
                    if !wczytano {
                        ProgressView().padding(.top, 60)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(a.bloki.enumerated()), id: \.offset) { _, b in BlokWidokTV(blok: b) }
                    }
                    .frame(maxWidth: 1400, alignment: .leading)
                    // akapit ma własny margines na tło fokusu: tekst równo z tytułem
                    .padding(.horizontal, -32)
                    .padding(.top, 48)
                    if wczytano && a.bloki.isEmpty {
                        Text("Pełny artykuł jest na tvml.pl: wybierz „Na telefonie”.")
                            .font(CzcionkaTV.os(30)).foregroundStyle(BarwyTV.slaby)
                            .padding(.top, 20)
                    }
                }
                .padding(.horizontal, MARGINES_TV)
                .padding(.vertical, 60)
            }
            .scrollClipDisabled()
        }
        .task {
            if let p = await dane.artykul(poczatek.id) { pelny = p }
            wczytano = true
        }
        .onDisappear { lektor.zatrzymaj() }
        .fullScreenCover(item: $qr) { k in OknoQrTV(kod: k) }
    }

    private func doCzytania(_ a: ArtykulTV) -> String {
        ([a.tytul, a.lead] + a.bloki.map(\.tekst)).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

/// Akapit artykułu. Każdy dostaje fokus, więc pilot przewija tekst w dół i w górę (złoty pasek pokazuje, gdzie jesteś).
private struct BlokWidokTV: View {
    let blok: BlokTV
    @FocusState private var fokus: Bool

    var body: some View {
        tresc
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 14)
            .padding(.horizontal, 32)
            .background(RoundedRectangle(cornerRadius: 14).fill(fokus ? BarwyTV.karta : Color.clear))
            .overlay(alignment: .leading) {
                Capsule().fill(BarwyTV.zloto).frame(width: 6).padding(.vertical, 14).opacity(fokus ? 1 : 0)
            }
            .focusable()
            .focused($fokus)
            .animation(.easeOut(duration: 0.15), value: fokus)
    }

    @ViewBuilder private var tresc: some View {
        switch blok {
        case .akapit(let t):
            Text(t).font(CzcionkaTV.os(34)).foregroundStyle(BarwyTV.tekst).lineSpacing(10)
        case .srodtytul(let t):
            Text(t).font(CzcionkaTV.os(40, 800)).foregroundStyle(Color.white).padding(.top, 12)
        case .lista(let pozycje):
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(pozycje.enumerated()), id: \.offset) { _, p in
                    Text("•  " + p).font(CzcionkaTV.os(34)).foregroundStyle(BarwyTV.tekst).lineSpacing(10)
                }
            }
        case .cytat(let t, let autor):
            VStack(alignment: .leading, spacing: 10) {
                Text("„" + t + "”").font(CzcionkaTV.os(36, 600)).foregroundStyle(Color.white).lineSpacing(10)
                if !autor.isEmpty {
                    Text(autor).font(CzcionkaTV.os(28)).foregroundStyle(BarwyTV.slaby)
                }
            }
            .padding(.leading, 24)
        }
    }
}

/// Film z kanału TVML na YouTube: aplikacja YouTube na telewizorze albo kod QR do telefonu.
struct FilmEkranTV: View {
    let film: FilmTV
    @State private var qr: KodTV?
    @State private var bezYouTube = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            ObrazTV(adres: film.miniatura, zapas: film.zapas)
                .ignoresSafeArea()
            LinearGradient(colors: [BarwyTV.tlo.opacity(0.96), BarwyTV.tlo.opacity(0.7), BarwyTV.tlo.opacity(0.05)],
                           startPoint: .leading, endPoint: .trailing)
                .ignoresSafeArea()
            LinearGradient(colors: [Color.clear, BarwyTV.tlo.opacity(0.92)], startPoint: .center, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                Text("FILM TVML").font(CzcionkaTV.os(26, 700)).tracking(2).foregroundStyle(BarwyTV.zloto)
                Text(film.tytul)
                    .font(CzcionkaTV.os(72, 800)).foregroundStyle(Color.white)
                    .lineLimit(3).lineSpacing(4)
                    .frame(maxWidth: 1250, alignment: .leading)
                    .padding(.top, 20)
                if !film.kiedy.isEmpty {
                    Text(film.kiedy).font(CzcionkaTV.os(30)).foregroundStyle(BarwyTV.slaby).padding(.top, 22)
                }
                HStack(spacing: 24) {
                    PrzyciskTV(napis: "Odtwórz w YouTube", odtworz: true) { otworzYouTube() }
                    PrzyciskTV(napis: "Na telefonie") { qr = kodTelefonu() }
                }
                .padding(.top, 48)
                .focusSection()
                Text(bezYouTube ? "Na tym telewizorze nie ma aplikacji YouTube. Obejrzyj film na telefonie."
                                : "Film otworzy się w aplikacji YouTube na telewizorze.")
                    .font(CzcionkaTV.os(26)).foregroundStyle(BarwyTV.slaby)
                    .padding(.top, 30)
            }
            .padding(.horizontal, MARGINES_TV)
            .padding(.bottom, 110)
        }
        .fullScreenCover(item: $qr) { k in OknoQrTV(kod: k) }
    }

    private func kodTelefonu() -> KodTV {
        KodTV(naglowek: "Obejrzyj na telefonie", tytul: film.tytul, adres: film.adres,
              opis: "Zeskanuj kod aparatem w telefonie. Film otworzy się w aplikacji YouTube albo w przeglądarce.")
    }

    private func otworzYouTube() {
        guard let u = URL(string: "youtube://watch/\(film.id)") else { qr = kodTelefonu(); return }
        UIApplication.shared.open(u, options: [:]) { otwarto in
            if !otwarto {
                bezYouTube = true
                qr = kodTelefonu()
            }
        }
    }
}

/// Kod QR do telefonu (transmisja na Facebooku, film na YouTube, artykuł na tvml.pl). Menu albo „Zamknij” zamyka.
struct OknoQrTV: View {
    let kod: KodTV
    @Environment(\.dismiss) private var zamknij

    var body: some View {
        ZStack {
            BarwyTV.tlo.ignoresSafeArea()
            HStack(alignment: .center, spacing: 80) {
                ObrazQrTV(tekst: kod.adres)
                    .frame(width: 540, height: 540)
                    .padding(32)
                    .background(RoundedRectangle(cornerRadius: 28).fill(Color.white))
                VStack(alignment: .leading, spacing: 0) {
                    Text(kod.naglowek).font(CzcionkaTV.os(64, 800)).foregroundStyle(Color.white)
                    if !kod.tytul.isEmpty {
                        Text(kod.tytul).font(CzcionkaTV.os(34)).foregroundStyle(BarwyTV.slaby).lineLimit(2).padding(.top, 16)
                    }
                    Text(kod.opis)
                        .font(CzcionkaTV.os(34)).foregroundStyle(BarwyTV.tekst)
                        .lineSpacing(8)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 32)
                    PrzyciskTV(napis: "Zamknij") { zamknij() }
                        .padding(.top, 48)
                }
                .frame(maxWidth: 900, alignment: .leading)
            }
            .padding(.horizontal, MARGINES_TV)
        }
    }
}

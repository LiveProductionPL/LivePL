// TVML 2.15 na Apple TV: ekran główny z belką (logo, zakładki, pogoda i zegar) i zakładki Start, Filmy, Wiadomości
// i Pogoda. Układ jak w projekcie w Figmie i w wersji na Android TV (TvEkrany.kt). Fokus prowadzi system tvOS;
// zakładka przełącza się, gdy dostaje fokus, a Menu z treści wraca do belki, z belki do Startu, ze Startu do ekranu
// głównego Apple TV.
import SwiftUI

/// Pełnoekranowe okna nad zakładkami.
enum NakladkaTV: Identifiable {
    case artykul(ArtykulTV)
    case film(FilmTV)
    case qr(KodTV)

    var id: String {
        switch self {
        case .artykul(let a): return "a\(a.id)"
        case .film(let f): return "f\(f.id)"
        case .qr(let k): return "q\(k.adres)"
        }
    }
}

/// Treść okna z kodem QR „na telefonie”.
struct KodTV: Identifiable, Hashable {
    var id: String { adres }
    let naglowek: String
    let tytul: String
    let adres: String
    let opis: String
}

private let NAZWY_ZAKLADEK = ["Start", "Filmy", "Wiadomości", "Pogoda"]

struct GlownyTV: View {
    @EnvironmentObject private var dane: DaneTV
    @Environment(\.scenePhase) private var faza
    @State private var zakladka = 0
    @State private var nakladka: NakladkaTV?
    @FocusState private var fokusZakladki: Int?

    var body: some View {
        ZStack(alignment: .top) {
            BarwyTV.tlo.ignoresSafeArea()
            VStack(spacing: 0) {
                BelkaTV(zakladka: zakladka, fokus: $fokusZakladki) { zakladka = $0 }
                    .padding(.horizontal, MARGINES_TV)
                    .padding(.top, 36)
                tresc
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .ignoresSafeArea(.container, edges: [.horizontal, .bottom])
        }
        .onChange(of: fokusZakladki) { _, nowa in
            if let nowa { zakladka = nowa }
        }
        .onExitCommand(perform: wyjscie)
        .fullScreenCover(item: $nakladka) { n in
            switch n {
            case .artykul(let a): ArtykulEkranTV(poczatek: a).environmentObject(dane)
            case .film(let f): FilmEkranTV(film: f)
            case .qr(let k): OknoQrTV(kod: k)
            }
        }
        .task {
            await dane.odswiez(wymus: true)
            otworzZArgumentow()
        }
        .task {
            // transmisja „Stream FB” sprawdzana co minutę, jak pasek „Na żywo” w telefonie
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await dane.sprawdzNaZywo()
            }
        }
        .onChange(of: faza) { _, nowa in
            if nowa == .active { Task { await dane.odswiez() } }
        }
    }

    @ViewBuilder private var tresc: some View {
        if dane.laduje && dane.artykuly.isEmpty {
            VStack(spacing: 28) {
                ProgressView()
                Text("Wczytywanie…").font(CzcionkaTV.os(30)).foregroundStyle(BarwyTV.slaby)
            }
        } else if dane.blad {
            VStack(spacing: 36) {
                Text("Nie udało się pobrać danych z tvml.pl. Sprawdź połączenie z internetem.")
                    .font(CzcionkaTV.os(32)).foregroundStyle(BarwyTV.tekst).multilineTextAlignment(.center)
                    .frame(maxWidth: 1100)
                PrzyciskTV(napis: "Spróbuj ponownie") { Task { await dane.odswiez(wymus: true) } }
            }
        } else {
            Group {
                switch zakladka {
                case 0: StartTV(otworz: otworz, doZakladki: doZakladki)
                case 1: FilmyTV(otworz: otworz)
                case 2: WiadomosciTV(otworz: otworz)
                default: PogodaEkranTV(otworz: otworz)
                }
            }
            .id(zakladka)
            .focusSection()
        }
    }

    private func otworz(_ n: NakladkaTV) { nakladka = n }

    private func doZakladki(_ i: Int) {
        zakladka = i
        fokusZakladki = i
    }

    /// Menu: z treści do belki, z innej zakładki do Startu, ze Startu (nil) system wraca do ekranu głównego Apple TV.
    private var wyjscie: (() -> Void)? {
        if fokusZakladki == nil { return { fokusZakladki = zakladka } }
        if zakladka != 0 { return { doZakladki(0) } }
        return nil
    }

    /// Zrzuty ekranu w CI (ios/narzedzia/zrzuty-tv.sh): -ekran filmy|wiadomosci|pogoda|artykul|film
    private func otworzZArgumentow() {
        // zakładka razem z fokusem pilota (inaczej fokus na „Start” od razu przełączyłby z powrotem)
        switch UserDefaults.standard.string(forKey: "ekran") ?? "" {
        case "filmy": doZakladki(1)
        case "wiadomosci": doZakladki(2)
        case "pogoda": doZakladki(3)
        case "artykul": if let a = dane.artykuly.first { nakladka = .artykul(a) }
        case "film": if let f = dane.filmy.first { nakladka = .film(f) }
        default: break
        }
    }
}

// MARK: - Belka

private struct BelkaTV: View {
    @EnvironmentObject private var dane: DaneTV
    let zakladka: Int
    var fokus: FocusState<Int?>.Binding
    let wybierz: (Int) -> Void

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                Image("LogoTV")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 74)
                    .accessibilityLabel("Telewizja TVML")
                Spacer()
                HStack(spacing: 0) {
                    if let p = dane.pogoda {
                        IkonaPogodyTV(stan: p.stan, noc: p.noc, rozmiar: 62)
                        Text(DatyTV.stopnie(p.temperatura))
                            .font(CzcionkaTV.os(34, 700)).foregroundStyle(Color.white)
                            .padding(.leading, 14)
                        Text("  ·  ").font(CzcionkaTV.os(34)).foregroundStyle(BarwyTV.slaby)
                    }
                    TimelineView(.everyMinute) { kontekst in
                        Text(DatyTV.godzina(kontekst.date))
                            .font(CzcionkaTV.os(34, 600)).monospacedDigit()
                            .foregroundStyle(Color.white)
                    }
                }
            }
            HStack(spacing: 12) {
                ForEach(NAZWY_ZAKLADEK.indices, id: \.self) { i in
                    Button { wybierz(i) } label: {
                        ZakladkaTV(nazwa: NAZWY_ZAKLADEK[i], wybrana: zakladka == i)
                    }
                    .buttonStyle(StylGolyTV())
                    .focused(fokus, equals: i)
                }
            }
        }
        .frame(height: 100)
        .focusSection()
    }
}

private struct ZakladkaTV: View {
    let nazwa: String
    let wybrana: Bool
    @Environment(\.isFocused) private var fokus

    var body: some View {
        VStack(spacing: 6) {
            Text(nazwa)
                .font(CzcionkaTV.os(34, 600))
                .foregroundStyle(fokus ? BarwyTV.ciemnyTekst : (wybrana ? Color.white : BarwyTV.slaby))
            Capsule()
                .fill(wybrana && !fokus ? BarwyTV.zloto : Color.clear)
                .frame(width: 44, height: 6)
        }
        .padding(.horizontal, 36)
        .padding(.top, 16).padding(.bottom, 10)
        .background(Capsule().fill(fokus ? Color.white : Color.clear))
        .scaleEffect(fokus ? 1.05 : 1)
        .animation(.easeOut(duration: 0.15), value: fokus)
    }
}

// MARK: - Start

private struct StartTV: View {
    @EnvironmentObject private var dane: DaneTV
    let otworz: (NakladkaTV) -> Void
    let doZakladki: (Int) -> Void

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 44) {
                if let l = dane.naZywo {
                    GoraNaZywoTV(l: l, otworz: otworz)
                } else if let o = dane.tydzien.first {
                    GoraTygodniaTV(o: o, doZakladki: doZakladki)
                } else if let f = dane.filmy.first {
                    GoraFilmuTV(f: f, otworz: otworz)
                }
                if dane.naZywo != nil && !dane.tydzien.isEmpty {
                    RzadTV(tytul: "Tydzień w regionie") { KartyTygodniaTV(lista: dane.tydzien) }
                }
                if !dane.prognozy.isEmpty {
                    RzadTV(tytul: "Prognoza pogody", podtytul: "Kasia, meteorolog TVML") { KartyPrognozTV(lista: dane.prognozy) }
                }
                if !dane.filmy.isEmpty {
                    RzadTV(tytul: "Najnowsze filmy") { KartyFilmowTV(lista: Array(dane.filmy.prefix(15)), otworz: otworz) }
                }
                if !dane.artykuly.isEmpty {
                    RzadTV(tytul: "Wiadomości") {
                        ForEach(dane.artykuly.prefix(15)) { a in
                            KartaTV(obraz: a.obraz, tytul: a.tytul, podpis: a.kiedy, nadpis: a.kategoria, linie: 3) { otworz(.artykul(a)) }
                        }
                    }
                }
                if let p = dane.pogoda {
                    RzadPogodyTV(p: p, otworz: otworz, doZakladki: doZakladki)
                }
            }
            .padding(.top, 24)
            .padding(.bottom, 96)
        }
    }
}

/// Najnowszy „Tydzień w regionie” (Karol 22.12: „prognozy pogody mamy filmy tez i podsumowanie tygodnia - mozna to wyroznic”).
private struct GoraTygodniaTV: View {
    let o: OdcinekTV
    let doZakladki: (Int) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 64) {
            VStack(alignment: .leading, spacing: 0) {
                Text("TYDZIEŃ W REGIONIE · NAJNOWSZY ODCINEK")
                    .font(CzcionkaTV.os(24, 700)).tracking(2).foregroundStyle(BarwyTV.zloto)
                Text(o.daty.isEmpty ? "Tydzień w regionie" : "Tydzień w regionie\n\(o.daty)")
                    .font(CzcionkaTV.os(60, 800)).foregroundStyle(Color.white)
                    .lineLimit(3).lineSpacing(6)
                    .padding(.top, 24)
                Text("Najważniejsze sprawy tygodnia z Leszna i powiatu w jednym filmie.")
                    .font(CzcionkaTV.os(30)).foregroundStyle(BarwyTV.slaby)
                    .lineSpacing(6)
                    .padding(.top, 24)
                HStack(spacing: 24) {
                    PrzyciskTV(napis: "Odtwórz", odtworz: true) { OdtwarzaczTV.odtworz(o.plik, tytul: o.tytulDoPokazania) }
                    PrzyciskTV(napis: "Poprzednie odcinki") { doZakladki(1) }
                }
                .padding(.top, 44)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ObrazTV(adres: o.plakat)
                .frame(width: 920, height: 518)
                .clipShape(RoundedRectangle(cornerRadius: 20))
        }
        .padding(.horizontal, MARGINES_TV)
        .focusSection()
    }
}

/// TVML 2.17: film z plikiem na tvml.pl od razu w odtwarzaczu Apple TV; bez pliku ekran filmu z „Odtwórz w YouTube”.
@MainActor
private func obejrzyj(_ f: FilmTV, _ otworz: (NakladkaTV) -> Void) {
    if let plik = f.plik { OdtwarzaczTV.odtworz(plik, tytul: f.tytul) } else { otworz(.film(f)) }
}

private struct GoraFilmuTV: View {
    let f: FilmTV
    let otworz: (NakladkaTV) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 64) {
            VStack(alignment: .leading, spacing: 0) {
                Text("NAJNOWSZY FILM").font(CzcionkaTV.os(24, 700)).tracking(2).foregroundStyle(BarwyTV.zloto)
                Text(f.tytul).font(CzcionkaTV.os(60, 800)).foregroundStyle(Color.white).lineLimit(3).padding(.top, 24)
                Text(f.kiedy).font(CzcionkaTV.os(30)).foregroundStyle(BarwyTV.slaby).padding(.top, 24)
                PrzyciskTV(napis: "Obejrzyj", odtworz: true) { obejrzyj(f, otworz) }.padding(.top, 44)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ObrazTV(adres: f.miniatura, zapas: f.zapas)
                .frame(width: 920, height: 518)
                .clipShape(RoundedRectangle(cornerRadius: 20))
        }
        .padding(.horizontal, MARGINES_TV)
        .focusSection()
    }
}

/// Transmisja „Stream FB” trwa: Apple TV nie odtwarza Facebooka, więc kod QR prowadzi do transmisji w telefonie.
/// Aplikacja niczego nie nadaje, tylko pokazuje, że TVML nadaje teraz na Facebooku.
private struct GoraNaZywoTV: View {
    let l: NaZywoTV
    let otworz: (NakladkaTV) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 64) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    Circle().fill(Color.white).frame(width: 16, height: 16)
                    Text("NA ŻYWO").font(CzcionkaTV.os(26, 800)).tracking(2).foregroundStyle(Color.white)
                }
                .padding(.horizontal, 20).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(BarwyTV.czerwien))
                Text(l.tytul.isEmpty ? "Transmisja TVML" : l.tytul)
                    .font(CzcionkaTV.os(64, 800)).foregroundStyle(Color.white).lineLimit(3)
                    .padding(.top, 28)
                Text("Transmisja trwa teraz na Facebooku TVML. Zeskanuj kod telefonem, żeby oglądać.")
                    .font(CzcionkaTV.os(30)).foregroundStyle(BarwyTV.slaby).lineSpacing(6)
                    .padding(.top, 24)
                PrzyciskTV(napis: "Na telefonie") {
                    otworz(.qr(KodTV(naglowek: "Oglądaj na telefonie", tytul: l.tytul, adres: l.adres,
                                     opis: "Zeskanuj kod aparatem w telefonie. Transmisja otworzy się na Facebooku TVML.")))
                }
                .padding(.top, 40)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 16) {
                ObrazQrTV(tekst: l.adres)
                    .frame(width: 330, height: 330)
                    .padding(22)
                    .background(RoundedRectangle(cornerRadius: 20).fill(Color.white))
                Text("Facebook · TVML").font(CzcionkaTV.os(26)).foregroundStyle(BarwyTV.slaby)
            }
        }
        .padding(.horizontal, 72).padding(.vertical, 56)
        .background(
            RoundedRectangle(cornerRadius: 28)
                .fill(LinearGradient(colors: [Color(hex: 0x3A0E12), BarwyTV.karta], startPoint: .leading, endPoint: .trailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 28).stroke(BarwyTV.czerwien.opacity(0.5), lineWidth: 2))
        .padding(.horizontal, MARGINES_TV)
        .focusSection()
    }
}

private struct KartyTygodniaTV: View {
    let lista: [OdcinekTV]
    var body: some View {
        ForEach(Array(lista.enumerated()), id: \.element.id) { i, o in
            // rząd nazywa się „Tydzień w regionie”, a tytuł odcinka zawiera już daty: na karcie same daty
            KartaTV(obraz: o.plakat, tytul: o.daty.isEmpty ? o.tytulDoPokazania : o.daty, znaczek: i == 0 ? "Najnowszy" : nil, odtworz: true) {
                OdtwarzaczTV.odtworz(o.plik, tytul: o.tytulDoPokazania)
            }
        }
    }
}

private struct KartyPrognozTV: View {
    let lista: [PrognozaTV]
    var body: some View {
        ForEach(lista) { p in
            KartaTV(obraz: p.miniatura, tytul: p.tytul, podpis: p.data, odtworz: true) {
                OdtwarzaczTV.odtworz(p.plik, tytul: p.tytul)
            }
        }
    }
}

private struct KartyFilmowTV: View {
    let lista: [FilmTV]
    let otworz: (NakladkaTV) -> Void
    var body: some View {
        ForEach(lista) { f in
            KartaTV(obraz: f.miniatura, zapas: f.zapas, tytul: f.tytul, podpis: f.kiedy, odtworz: true) { obejrzyj(f, otworz) }
        }
    }
}

private struct RzadPogodyTV: View {
    @EnvironmentObject private var dane: DaneTV
    let p: PogodaTV
    let otworz: (NakladkaTV) -> Void
    let doZakladki: (Int) -> Void

    var body: some View {
        RzadTV(tytul: "Pogoda w Lesznie") {
            KartaTrescTV(szerokosc: 500, akcja: { doZakladki(3) }) {
                HStack(spacing: 20) {
                    IkonaPogodyTV(stan: p.stan, noc: p.noc, rozmiar: 112)
                    Text(DatyTV.stopnie(p.temperatura)).font(CzcionkaTV.os(76, 800)).foregroundStyle(Color.white)
                }
                Text(p.opis).font(CzcionkaTV.os(34, 700)).foregroundStyle(BarwyTV.tekst).lineLimit(1).padding(.top, 16)
                Text(p.warunki).font(CzcionkaTV.os(26)).foregroundStyle(BarwyTV.slaby).lineLimit(2).padding(.top, 8)
            }
            if let k = dane.prognozy.first {
                KartaTV(obraz: k.miniatura, tytul: "Prognoza Kasi · wideo", podpis: k.tytul, odtworz: true) {
                    OdtwarzaczTV.odtworz(k.plik, tytul: k.tytul)
                }
            }
            if let o = dane.ostrzezenia.first {
                KartaOstrzezeniaTV(o: o, szerokosc: 500, wysokosc: 336) { doZakladki(3) }
            }
            let godziny = dane.godziny(6)
            if !godziny.isEmpty {
                KartaTrescTV(szerokosc: 780, akcja: { doZakladki(3) }) {
                    Text("Najbliższe godziny").font(CzcionkaTV.os(30, 700)).foregroundStyle(BarwyTV.tekst)
                    HStack(spacing: 28) { ForEach(godziny) { KolumnaGodzinyTV(g: $0) } }.padding(.top, 20)
                }
            }
        }
    }
}

// MARK: - Filmy

private struct FilmyTV: View {
    @EnvironmentObject private var dane: DaneTV
    let otworz: (NakladkaTV) -> Void

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 44) {
                if !dane.tydzien.isEmpty {
                    RzadTV(tytul: "Tydzień w regionie") { KartyTygodniaTV(lista: dane.tydzien) }
                }
                if !dane.prognozy.isEmpty {
                    RzadTV(tytul: "Prognozy pogody", podtytul: "Kasia, meteorolog TVML") { KartyPrognozTV(lista: dane.prognozy) }
                }
                if !dane.filmy.isEmpty {
                    RzadTV(tytul: "Filmy TVML", podtytul: "z kanału TVML na YouTube") { KartyFilmowTV(lista: dane.filmy, otworz: otworz) }
                }
            }
            .padding(.top, 24)
            .padding(.bottom, 96)
        }
    }
}

// MARK: - Wiadomości

private struct WiadomosciTV: View {
    @EnvironmentObject private var dane: DaneTV
    let otworz: (NakladkaTV) -> Void
    private let kolumny = Array(repeating: GridItem(.fixed(400), spacing: 40, alignment: .top), count: 4)

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: kolumny, alignment: .leading, spacing: 56) {
                ForEach(dane.artykuly) { a in
                    KartaTV(obraz: a.obraz, tytul: a.tytul, podpis: a.kiedy, nadpis: a.kategoria, linie: 3) { otworz(.artykul(a)) }
                }
            }
            .padding(.horizontal, MARGINES_TV)
            .padding(.top, 50)
            .padding(.bottom, 96)
        }
    }
}

// MARK: - Pogoda

private struct PogodaEkranTV: View {
    @EnvironmentObject private var dane: DaneTV
    let otworz: (NakladkaTV) -> Void

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            if let p = dane.pogoda {
                HStack(alignment: .top, spacing: 48) {
                    VStack(alignment: .leading, spacing: 40) {
                        KartaTrescTV(wysokosc: nil, akcja: {}) {
                            Text("Leszno · teraz").font(CzcionkaTV.os(30, 700)).foregroundStyle(BarwyTV.zloto)
                            HStack(alignment: .center, spacing: 36) {
                                IkonaPogodyTV(stan: p.stan, noc: p.noc, rozmiar: 190)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(DatyTV.stopnie(p.temperatura)).font(CzcionkaTV.os(120, 800)).foregroundStyle(Color.white)
                                    Text(p.opis).font(CzcionkaTV.os(40, 700)).foregroundStyle(BarwyTV.tekst).lineLimit(1)
                                }
                            }
                            .padding(.top, 16)
                            Text(p.warunki).font(CzcionkaTV.os(28)).foregroundStyle(BarwyTV.slaby).padding(.top, 16)
                            if !p.wschod.isEmpty {
                                Text("Wschód słońca \(p.wschod) · zachód \(p.zachod)")
                                    .font(CzcionkaTV.os(28)).foregroundStyle(BarwyTV.slaby).padding(.top, 10)
                            }
                        }
                        ForEach(dane.ostrzezenia.prefix(2)) { o in
                            KartaOstrzezeniaTV(o: o, szerokosc: nil, wysokosc: nil) {}
                        }
                        if let k = dane.prognozy.first {
                            KartaTrescTV(wysokosc: nil, akcja: { OdtwarzaczTV.odtworz(k.plik, tytul: k.tytul) }) {
                                HStack(alignment: .top, spacing: 32) {
                                    ObrazTV(adres: k.miniatura)
                                        .frame(width: 340, height: 191)
                                        .overlay { ZnakOdtworzTV(rozmiar: 72) }
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text("PROGNOZA KASI · WIDEO").font(CzcionkaTV.os(22, 700)).tracking(1.5).foregroundStyle(BarwyTV.zloto)
                                        Text(k.tytul).font(CzcionkaTV.os(32, 700)).foregroundStyle(Color.white).lineLimit(2)
                                        Text(k.opis).font(CzcionkaTV.os(24)).foregroundStyle(BarwyTV.slaby).lineLimit(3)
                                    }
                                }
                            }
                        }
                    }
                    .frame(width: 760)
                    VStack(alignment: .leading, spacing: 40) {
                        let godziny = dane.godziny(8)
                        if !godziny.isEmpty {
                            KartaTrescTV(wysokosc: nil, akcja: {}) {
                                Text("Najbliższe godziny").font(CzcionkaTV.os(32, 700)).foregroundStyle(BarwyTV.tekst)
                                HStack(spacing: 0) {
                                    ForEach(godziny) { g in KolumnaGodzinyTV(g: g).frame(maxWidth: .infinity) }
                                }
                                .padding(.top, 28)
                            }
                        }
                        if !p.dni.isEmpty {
                            KartaTrescTV(wysokosc: nil, akcja: {}) {
                                Text("Następne dni").font(CzcionkaTV.os(32, 700)).foregroundStyle(BarwyTV.tekst)
                                HStack(alignment: .top, spacing: 0) {
                                    ForEach(p.dni.prefix(7)) { d in KolumnaDniaTV(d: d).frame(maxWidth: .infinity) }
                                }
                                .padding(.top, 28)
                            }
                        }
                        Text("Dane: TVML Meteo i IMGW-PIB. Więcej (mapa gmin, stacje) na tvml.pl/pogoda i w aplikacji na telefon.")
                            .font(CzcionkaTV.os(24)).foregroundStyle(BarwyTV.slaby)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, MARGINES_TV)
                .padding(.top, 40)
                .padding(.bottom, 96)
            } else {
                Text("Pogoda chwilowo niedostępna.")
                    .font(CzcionkaTV.os(32)).foregroundStyle(BarwyTV.slaby)
                    .padding(.top, 200)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct KolumnaGodzinyTV: View {
    let g: GodzinaPogodyTV
    var body: some View {
        VStack(spacing: 12) {
            Text(g.etykieta).font(CzcionkaTV.os(26)).foregroundStyle(BarwyTV.slaby).lineLimit(1)
            IkonaPogodyTV(stan: g.stan, noc: g.noc, rozmiar: 64)
            Text(DatyTV.stopnie(g.temp)).font(CzcionkaTV.os(30, 700)).foregroundStyle(Color.white).lineLimit(1)
            Text(g.opad > 0 ? "\(g.opad)%" : " ").font(CzcionkaTV.os(24, 600)).foregroundStyle(BarwyTV.opad).lineLimit(1)
        }
        .frame(minWidth: 88)
    }
}

private struct KolumnaDniaTV: View {
    let d: PogodaTV.Dzien
    var body: some View {
        VStack(spacing: 12) {
            Text(d.nazwa).font(CzcionkaTV.os(30, 700)).foregroundStyle(BarwyTV.tekst).lineLimit(1)
            IkonaPogodyTV(stan: d.stan, noc: false, rozmiar: 72)
            Text(DatyTV.stopnieCale(d.max)).font(CzcionkaTV.os(32, 700)).foregroundStyle(Color.white)
            Text(DatyTV.stopnieCale(d.min)).font(CzcionkaTV.os(28)).foregroundStyle(BarwyTV.slaby)
            Text(d.opad > 0 ? "\(d.opad)%" : " ").font(CzcionkaTV.os(26, 600)).foregroundStyle(BarwyTV.opad)
        }
    }
}

/// Ostrzeżenie IMGW (kolor z serwera, na żółtym ciemny napis).
private struct KartaOstrzezeniaTV: View {
    let o: OstrzezenieTV
    let szerokosc: CGFloat?
    let wysokosc: CGFloat?
    let akcja: () -> Void

    var body: some View {
        let napis = o.jasne ? BarwyTV.ciemnyTekst : Color.white
        KartaTrescTV(szerokosc: szerokosc, wysokosc: wysokosc, tlo: o.kolor, akcja: akcja) {
            Text("⚠  IMGW · \(o.stopien). stopień").font(CzcionkaTV.os(28, 700)).foregroundStyle(napis)
            Text(o.zdarzenie).font(CzcionkaTV.os(44, 800)).foregroundStyle(napis).lineLimit(2).padding(.top, 14)
            Text([o.doKiedy.map { "do " + DatyTV.doKiedy($0) }, "Leszno i powiat leszczyński"].compactMap { $0 }.joined(separator: " · "))
                .font(CzcionkaTV.os(26)).foregroundStyle(napis).lineLimit(2).padding(.top, 10)
        }
    }
}

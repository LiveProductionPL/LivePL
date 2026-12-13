import SwiftUI
import AVKit

// TVML 2.10: blok Startu „Tydzień w regionie” (type „tydzien”, Panel-TVML#391, GET /api/v1/week).
// Karol 13.12: „Dojdzie też na stronie głównej nowy segment tydzień w regionie”, „daj tydzień w regionie przed wideo
// wyróżnione”, „Ale tylko w telefonach”, potem w czacie iOS „daj moze za aktualnosciami ok ?”. Miejsce bloku ustawia serwer
// (home[]), aplikacja pokazuje go tam, gdzie przyjdzie — przesunięcie w panelu nie wymaga nowej wersji.
// Na Starcie tylko najnowszy odcinek (duży, z plakietką „Najnowszy”), starsze po stuknięciu „Poprzednie odcinki”.
// Film (MP4 ok. 60 MB) rusza dopiero po stuknięciu, w odtwarzaczu systemu na pełnym ekranie w poziomie.

/// Jeden odcinek z /api/v1/week: {id, tytul, dzien, od, do, url, plakat, rozmiar}.
struct OdcinekTygodnia: Identifiable, Hashable {
    let id: String
    /// tylko po polsku (wpisuje redakcja), np. „Tydzień w regionie. 7–13 grudnia 2026”
    let tytul: String
    let od: String
    let koniec: String
    let url: URL
    /// kadr z 15. sekundy; nil, gdy serwer go jeszcze nie zrobił (wtedy klatka z filmu)
    let plakat: URL?
    /// bajty pliku (0, gdy brak)
    let rozmiar: Int64

    init?(_ j: Slownik) {
        guard let u = URL(string: j.s("url")), u.scheme == "https" else { return nil }
        url = u
        id = j.s("id").isEmpty ? u.absoluteString : j.s("id")
        tytul = Html.tekst(j.s("tytul")).trimmingCharacters(in: .whitespacesAndNewlines)
        od = j.s("od")
        koniec = j.s("do")
        plakat = URL(string: j.s("plakat")).flatMap { $0.scheme == "https" ? $0 : nil }
        rozmiar = (j["rozmiar"] as? NSNumber)?.int64Value ?? Int64(j.s("rozmiar")) ?? 0
    }

    /// Daty tygodnia w języku aplikacji: „7–13 grudnia 2026”, „30 listopada – 6 grudnia 2026”, „7–13 December 2026”.
    var daty: String {
        let wejscie = DateFormatter()
        wejscie.calendar = Calendar(identifier: .gregorian)
        wejscie.locale = Locale(identifier: "en_US_POSIX")
        wejscie.timeZone = TimeZone(identifier: "Europe/Warsaw")
        wejscie.dateFormat = "yyyy-MM-dd"
        guard let a = wejscie.date(from: od), let b = wejscie.date(from: koniec), a <= b else { return "" }
        let f = DateIntervalFormatter()
        f.locale = Jezyk.locale()
        f.timeZone = wejscie.timeZone
        f.dateTemplate = "dMMMMy"
        return f.string(from: a, to: b)
    }

    /// Wielkość pliku, żeby było widać, ile danych zużyje film: „57 MB”.
    var megabajty: String? {
        guard rozmiar > 0 else { return nil }
        let mb = max(1, Int((Double(rozmiar) / 1_000_000).rounded()))
        return "\(mb) " + NapisyPogody.t("app.week.mb", "MB", "MB", "МБ")
    }

    /// Tytuł do pokazania: po polsku z serwera; w en i uk nazwa bloku w tym języku (daty są wiersz wyżej).
    var tytulWJezyku: String {
        Jezyk.biezacy == "pl" && !tytul.isEmpty ? tytul : NapisyPogody.t("app.week.title", "Tydzień w regionie", "Week in the region", "Тиждень у регіоні")
    }
}

extension Magazyn {
    /// Odcinki do bloku „tydzien” (najnowszy pierwszy). Błąd sieci zostawia to, co już było.
    func wczytajTydzien(limit: Int) async {
        let n = min(max(limit > 0 ? limit : 7, 1), 30)
        guard let j = (try? await Siec.v1("week", ["limit": String(n)])) as? Slownik else { return }
        tydzien = j.lista("odcinki").compactMap(OdcinekTygodnia.init)
    }
}

/// Zawartość bloku: duży kafel najnowszego odcinka i przycisk „Poprzednie odcinki” (okno z resztą).
struct BlokTygodnia: View {
    @EnvironmentObject private var m: Magazyn
    let blok: BlokStartu
    /// iPad: szerokość kolumny Startu (0 na iPhonie)
    @Environment(\.szerokoscKolumny) private var kolumna
    @State private var odtwarzany: OdcinekTygodnia?
    @State private var poprzednie = false

    private var nazwa: String {
        // serwer nie tłumaczy tytułu bloku: domyślny polski zamieniamy na nazwę w języku aplikacji
        blok.tytul.isEmpty || blok.tytul == "Tydzień w regionie"
            ? NapisyPogody.t("app.week.title", "Tydzień w regionie", "Week in the region", "Тиждень у регіоні") : blok.tytul
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let pierwszy = lista.first {
                if !blok.ukryjTytul { Naglowek(tytul: nazwa) }
                Button { odtwarzany = pierwszy } label: {
                    KafelTygodnia(odcinek: pierwszy, szerokosc: kolumna > 0 ? kolumna : min(UIScreen.main.bounds.width, 760) - 32, najnowszy: true)
                }
                .buttonStyle(.plain)
                // Karol 13.12: „Tylko ostatni odcinek chce by byl na startowej stronie ale jak ktos kilknie na poprzednie
                // odcinki to pokaze reszte”: starsze odcinki w osobnym oknie, nie na Starcie
                let starsze = Array(lista.dropFirst())
                if !starsze.isEmpty {
                    Button { poprzednie = true } label: {
                        Text(NapisyPogody.t("app.week.previous", "Poprzednie odcinki", "Previous episodes", "Попередні випуски"))
                            .czcionka(14, .semibold)
                    }
                }
            }
        }
        .task { if m.tydzien.isEmpty { await m.wczytajTydzien(limit: blok.limit) } }
        // zrzut CI: -tydzien-lista YES otwiera od razu okno poprzednich odcinków
        .onAppear { if UserDefaults.standard.bool(forKey: "tydzien-lista") && m.tydzien.count > 1 { poprzednie = true } }
        .onChange(of: m.tydzien.count) { _, n in if UserDefaults.standard.bool(forKey: "tydzien-lista") && n > 1 { poprzednie = true } }
        .sheet(isPresented: $poprzednie) { PoprzednieOdcinki(odcinki: Array(lista.dropFirst())) }
        .fullScreenCover(item: $odtwarzany) { o in OdtwarzaczPliku(adres: o.url, poziomo: true) }
    }

    /// Odcinki bloku: tyle, ile ustawia panel (props.limit, domyślnie 7, najwyżej 30), najnowszy pierwszy.
    private var lista: [OdcinekTygodnia] { Array(m.tydzien.prefix(min(max(blok.limit > 0 ? blok.limit : 7, 1), 30))) }
}

/// Okno „Poprzednie odcinki”: starsze odcinki jeden pod drugim (jak na tvml.pl w telefonie), film po stuknięciu.
/// Ile ich jest, ustawia panel (props.limit bloku, domyślnie 7 razem z najnowszym).
struct PoprzednieOdcinki: View {
    @Environment(\.dismiss) private var zamknij
    let odcinki: [OdcinekTygodnia]
    @State private var odtwarzany: OdcinekTygodnia?

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(odcinki) { o in
                            Button { odtwarzany = o } label: { KafelTygodnia(odcinek: o, szerokosc: min(geo.size.width, 760) - 32) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                }
            }
            .background(Barwy.tlo)
            .navigationTitle(NapisyPogody.t("app.week.previous", "Poprzednie odcinki", "Previous episodes", "Попередні випуски"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(Napisy.t("app.done", "Gotowe")) { zamknij() } } }
        }
        .fullScreenCover(item: $odtwarzany) { o in OdtwarzaczPliku(adres: o.url, poziomo: true) }
    }
}

/// Kafel odcinka: kadr 16:9 z ▶ (plakietka „Najnowszy” w lewym górnym rogu, wielkość pliku w prawym dolnym),
/// pod nim daty tygodnia i tytuł.
struct KafelTygodnia: View {
    @EnvironmentObject private var m: Magazyn
    let odcinek: OdcinekTygodnia
    let szerokosc: CGFloat
    var najnowszy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topLeading) {
                PlakatTygodnia(odcinek: odcinek)
                    .frame(width: szerokosc, height: szerokosc * 9 / 16)
                    .clipShape(RoundedRectangle(cornerRadius: najnowszy ? 14 : 12))
                Image(systemName: "play.fill").font(.system(size: najnowszy ? 22 : 18)).foregroundStyle(.white)
                    .frame(width: najnowszy ? 52 : 40, height: najnowszy ? 52 : 40).background(.black.opacity(0.55), in: Circle())
                    .frame(width: szerokosc, height: szerokosc * 9 / 16)
                if najnowszy {
                    Text(NapisyPogody.t("app.week.latest", "Najnowszy", "Latest", "Найновіший").uppercased(with: Jezyk.locale()))
                        .czcionka(11, .heavy)
                        .foregroundStyle(m.motyw.napisNaAkcencie)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(m.motyw.akcent, in: Capsule())
                        .padding(10)
                }
                // wielkość pliku w rogu kadru (na małych kafelkach nie mieściła się obok dat)
                if let mb = odcinek.megabajty {
                    Text(mb)
                        .czcionka(11, .bold).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 5))
                        .padding(8)
                        .frame(width: szerokosc, height: szerokosc * 9 / 16, alignment: .bottomTrailing)
                }
            }
            if !odcinek.daty.isEmpty {
                Text(odcinek.daty)
                    .czcionka(12, .semibold).foregroundStyle(Barwy.slaby).lineLimit(1).minimumScaleFactor(0.85)
                    .padding(.top, 2)
            }
            Text(odcinek.tytulWJezyku)
                .czcionka(najnowszy ? 16 : 13, najnowszy ? .bold : .semibold)
                .foregroundStyle(Barwy.tekst).lineLimit(2).multilineTextAlignment(.leading)
        }
        .frame(width: szerokosc, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(opisDostepny)
        .accessibilityHint(NapisyPogody.t("app.week.playHint", "Odtwarza film", "Plays the video", "Відтворює відео"))
    }

    private var opisDostepny: String {
        var czesci: [String] = []
        if najnowszy { czesci.append(NapisyPogody.t("app.week.latest", "Najnowszy", "Latest", "Найновіший")) }
        czesci.append(odcinek.tytulWJezyku)
        if !odcinek.daty.isEmpty { czesci.append(odcinek.daty) }
        if let mb = odcinek.megabajty { czesci.append(mb) }
        return czesci.joined(separator: ", ")
    }
}

/// Plakat z serwera, a bez niego klatka z początku filmu (pobierana raz i pamiętana do końca działania aplikacji).
struct PlakatTygodnia: View {
    let odcinek: OdcinekTygodnia
    @State private var klatka: UIImage?

    var body: some View {
        if let p = odcinek.plakat {
            AsyncImage(url: p) { $0.resizable().scaledToFill() } placeholder: { Color(hex: "#1c2840") }
        } else {
            ZStack {
                Color(hex: "#1c2840")
                if let klatka { Image(uiImage: klatka).resizable().scaledToFill() }
            }
            .task(id: odcinek.id) { klatka = await KlatkaFilmu.obraz(odcinek.url) }
        }
    }
}

@MainActor
enum KlatkaFilmu {
    private static var pamiec: [URL: UIImage] = [:]

    static func obraz(_ adres: URL) async -> UIImage? {
        if let o = pamiec[adres] { return o }
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: adres))
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 960, height: 540)
        guard let wynik = try? await g.image(at: CMTime(seconds: 1, preferredTimescale: 600)) else { return nil }
        let o = UIImage(cgImage: wynik.image)
        pamiec[adres] = o
        return o
    }
}

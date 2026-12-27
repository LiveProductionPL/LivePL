import SwiftUI

/// TVML 2.0: serwis informacyjny tvml.pl na iPhone'a i iPada.
/// Baner (logo, pogoda, szukaj, pasek „NA ŻYWO”) jest nad wszystkimi ekranami, a jego wygląd zmienia się
/// razem z wersją ustawioną w panelu (zima, święta, Sylwester, 11 Listopada, żałoba).
@main
struct TVMLApp: App {
    /// token APNs i dotknięcia powiadomień (Powiadomienia.swift)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegat
    @StateObject private var magazyn = Magazyn()
    @AppStorage("tvml-wyglad") private var wyglad = "auto"

    var body: some Scene {
        WindowGroup {
            Glowny()
                .environmentObject(magazyn)
                // daty, liczby i systemowe napisy w języku aplikacji (pl, uk, en)
                .environment(\.locale, Jezyk.locale(magazyn.jezyk))
                // rozmiar tekstu z aplikacji albo „Większy tekst” do AX3, kontrast, pogrubienie, linki, odstępy i ruch
                // (Więcej → Wygląd i dostępność, Dostepnosc.swift)
                .modifier(UstawieniaDostepnosci())
                .preferredColorScheme(wyglad == "dzien" ? .light : (wyglad == "noc" ? .dark : nil))
        }
    }
}

struct Glowny: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.scenePhase) private var faza
    /// Do zrzutów ekranu: -ekran pogoda|artykul|wideo|wiecej|zakladka2 (druga zakładka z panelu)|powiadomienia|film|podglad|baner, -motyw zima|wigilia|…
    private let ekranStartowy = UserDefaults.standard.string(forKey: "ekran")
    private let motywTestowy = Motyw.zArgumentu(UserDefaults.standard.string(forKey: "motyw"))
    /// zrzut -ekran ikony: wszystkie ikony pogody z pliku testowego obok wbudowanych
    @State private var galeriaIkon = false
    /// TVML 2.8: zrzut -ekran widzety (wszystkie rozmiary widżetu) i -ekran jak-dodac (instrukcja)
    @State private var galeriaWidzetow = false
    @State private var instrukcjaWidzetu = false
    /// TVML 2.10: zrzut -ekran tydzien -start-przewin tydzien (blok „Tydzień w regionie” w swoim miejscu na Starcie)
    /// zrzut -ekran bloki25 / bloki25b: bloki treści z prawdziwych artykułów bez przewijania (TVML 2.5)
    @State private var blokiZrzutu: [BlokTresci]?
    /// zrzut -ekran zdjecia: przeglądarka zdjęć najnowszego artykułu z galerią, na trzecim zdjęciu
    @State private var przegladZrzutu: PrzegladDoZrzutu?
    /// okno „Włączyć powiadomienia?” przy pierwszym uruchomieniu
    @ObservedObject private var powiadomienia = Powiadomienia.shared
    /// Wybór języka z „Więcej” albo z flagi w nagłówku (ten sam zapis), zmiana obsłużona tutaj raz.
    @AppStorage(Jezyk.kluczWyboru) private var wyborJezyka = "system"
    /// iPad (Karol 7.12.2026: „kiepska organizacja przestrzenią na iPad”): na szerokim ekranie zakładki są w banerze,
    /// a systemowy pasek zakładek iPadOS (osobny rząd pośrodku pod banerem) jest ukryty. iPhone i Split View bez zmian.
    @Environment(\.horizontalSizeClass) private var klasa
    @State private var szerokoscEkranu: CGFloat = 0
    private var zakladkiWBanerze: Bool { UkladIPada.szeroki(klasa, szerokoscEkranu) && m.zakladki.count > 1 }

    var body: some View {
        VStack(spacing: 0) {
            Baner(zakladkiWBanerze: zakladkiWBanerze)
            if let p = m.podglad { PasekPodgladu(p: p) }
            TabView(selection: $m.zakladka) {
                ForEach(m.zakladki) { z in
                    NavigationStack(path: m.sciezka(z.id)) {
                        tresc(z)
                            .kolumna()
                            .toolbar(.hidden, for: .navigationBar)
                            .pasekZakladek(ukryty: zakladkiWBanerze)
                            .navigationDestination(for: Artykul.self) { ArtykulWidok(poczatkowy: $0).kolumna().pasekZakladek(ukryty: zakladkiWBanerze) }
                            .navigationDestination(for: Gmina.self) { ListaGminy(gmina: $0).kolumna().pasekZakladek(ukryty: zakladkiWBanerze) }
                            .navigationDestination(for: EkranWiecej.self) { EkranWiecejWidok(ekran: $0).pasekZakladek(ukryty: zakladkiWBanerze) }
                    }
                    // ikona z panelu (iconUrl, TVML 2.4), a do czasu jej pobrania albo bez niej ikona systemowa
                    .tabItem { Label { Text(z.tytul) } icon: { ikona(z) } }
                    .tag(z.id)
                }
            }
            .tint(m.motyw.akcent)
        }
        .mierzSzerokosc($szerokoscEkranu)
        // zmiana języka w „Więcej” buduje ekrany od nowa (bez restartu); otwarte ekrany zostają w Magazynie
        .id(m.jezyk)
        .background(Barwy.tlo)
        .overlay { if powiadomienia.pytanieStartowe && !m.wymaganaAktualizacja { PytanieOPowiadomienia() } }
        .overlay { if m.wymaganaAktualizacja { EkranAktualizacji() } }
        .overlay { if galeriaIkon { GaleriaIkonPogody() } }
        .overlay { if galeriaWidzetow { GaleriaWidzetow() } }
        .sheet(isPresented: $instrukcjaWidzetu) { JakDodacWidzet() }
        .background {
            Color.clear.fullScreenCover(item: $przegladZrzutu) { p in
                PrzegladZdjec(zdjecia: p.zdjecia, start: p.start).environmentObject(m)
            }
        }
        .overlay {
            if let blokiZrzutu {
                ScrollView {
                    BlokiTresciWidok(bloki: blokiZrzutu, wielkosc: 18)
                        .padding(18)
                }
                .background(Barwy.karta)
            }
        }
        .sheet(isPresented: $m.pokazNowosci) { KartaNowosci(ipad: UIDevice.current.userInterfaceIdiom == .pad) }
        .sheet(isPresented: $m.arkuszPogody) { NavigationStack { PogodaWidok().toolbar(.hidden, for: .navigationBar) } }
        .sheet(isPresented: $m.arkuszWideo) { NavigationStack { WideoWidok().toolbar(.hidden, for: .navigationBar) } }
        .sheet(isPresented: $m.arkuszPolozenia) { ZgodaPolozeniaWidok() }
        // film z adresu (Trasa.swift: /wideo/…, youtube.com) i zrzut odtwarzacza (-ekran film)
        .fullScreenCover(item: $m.filmDoOtwarcia) { f in
            FilmWOdtwarzaczu(id: f.id, plik: f.plik ?? m.plikFilmu(f.id))
        }
        // okno strony z adresu: formularz Alertu (tvml.pl/#alert)
        .sheet(item: $m.oknoStrony) { s in OknoStrony(strona: s) }
        .task {
            // CI: karta pogody we wszystkich scenach do Documents/galeria (sprawdzanie czytelności)
            if GaleriaPogody.wlaczona { await GaleriaPogody.zapisz() }
            await Powiadomienia.shared.przyStarcie()
            await m.odswiez(wymus: true)
            // push z adresem albo Universal Link sprzed pierwszego config (zakładki, gminy, subportale) otwiera się teraz
            m.konfigGotowa = true
            // TVML 2.7: „Nowości w TVML” raz po aktualizacji i sprawdzenie nowszej wersji w App Store (Nowosci.swift)
            m.sprawdzNowosci(ipad: UIDevice.current.userInterfaceIdiom == .pad)
            Task { await NowaWersja.shared.sprawdz(zSerwera: m.najnowszaWersjaSerwer) }
            if let u = m.odlozonyAdres {
                m.odlozonyAdres = nil
                m.otworzAdres(u)
            }
            if let motywTestowy { m.motyw = motywTestowy }
            // powiadomienia: przy pierwszym uruchomieniu nasze okno „Tak”/„Nie” (Powiadomienia.swift, PytanieOPowiadomienia)
            if ekranStartowy == nil { await Powiadomienia.shared.zapytajRaz(dostepne: m.tematyPush) }
            switch ekranStartowy {
            case "pogoda": m.pokaz(.pogoda)
            case "wideo": m.pokaz(.wideo)
            case "wiecej": m.pokaz(.wiecej)
            case "artykul": if let pierwszy = m.najnowsze.first { m.otworz(pierwszy) }
            case "zakladka2": if m.zakladki.count > 1 { m.zakladka = m.zakladki[1].id }
            case "powiadomienia": m.pokaz(.wiecej); m.otworz(EkranWiecej.powiadomienia)
            case "dostepnosc": m.pokaz(.wiecej); m.otworz(EkranWiecej.dostepnosc)
            case "zdjecia":
                // jak po stuknięciu w galerię artykułu: zdjęcie artykułu i galeria (licznik, strzałki, podpis)
                for kandydat in m.najnowsze.prefix(8) {
                    guard let a = await m.artykul(kandydat.id) else { continue }
                    let lista = a.zdjeciaPrzegladarki(tresc: a, bloki: true)
                    if lista.count > 2 {
                        przegladZrzutu = PrzegladDoZrzutu(zdjecia: lista, start: lista[2].id)
                        break
                    }
                }
            case "film": m.filmDoOtwarcia = m.filmy.first
            case "pytanie-push": powiadomienia.pytanieStartowe = true
            case "podglad":
                var p = Podglad(token: Podglad.tokenZrzutu)
                p.etykieta = "Podgląd: Karol, 14:05"
                m.podglad = p
            case "baner":
                // zrzut: przykładowy baner z panelu (blok banner) na górze Startu i belka motywu z adresem (strzałka „›”)
                var props: Slownik = ["title": "Andrzejki – noc wróżb ✦", "text": "Wosk, tarot, szklana kula… Zajrzyj na naszą andrzejkową stronę.",
                                      "button": "Wróż z nami", "url": "https://tvml.pl/strona/andrzejki", "imageRatio": 2.5]
                if let obraz = m.najnowsze.dropFirst(5).first?.miniatura(900) { props["image"] = obraz.absoluteString }
                if let b = BlokStartu(["id": "baner-zrzut", "type": "banner", "props": props]) {
                    m.bloki.insert(b, at: 0)
                }
                m.motyw = Motyw(rodzaj: .andrzejki,
                                pasek: Motyw.Pasek(etykieta: "ANDRZEJKI", tekst: "Andrzejkowe wróżby z TVML.PL – stuknij i sprawdź, co Cię czeka!",
                                                   adres: URL(string: "https://tvml.pl/strona/andrzejki")))
            case "ikony":
                await IkonyPogodySerwer.shared.wczytajTestowy()
                galeriaIkon = true
            case "polozenie":
                // TVML 2.14: okno ze zgodą na lokalizację dla widżetu „Moje położenie”
                if let w = await WzMagazyn.pobierz() { WzMagazyn.zapamietaj(w) }
                m.arkuszPolozenia = true
            case "widzety", "jak-dodac":
                // TVML 2.8: pogoda do podglądu widżetów (jak w rozszerzeniu), potem galeria albo instrukcja
                if let w = await WzMagazyn.pobierz() { WzMagazyn.zapamietaj(w) }
                if ekranStartowy == "widzety" { galeriaWidzetow = true } else { instrukcjaWidzetu = true }
            case "bloki25", "bloki25b":
                // zrzut TVML 2.5: akapit, śródtytuł, tabela i galeria (57535) albo osadzenie tvml, lista (73010) i cytat (78581)
                // (dla jednego zrzutu galeria i cytat na górze, reszta w kolejności z artykułu)
                var b: [BlokTresci] = []
                if ekranStartowy == "bloki25" {
                    if let a = await m.artykul(57535) {
                        let galeria = a.bloki.filter { x -> Bool in
                            if case .galeria = x { return true }
                            return false
                        }
                        b = galeria + a.bloki.dropFirst(4).filter { x -> Bool in
                            if case .galeria = x { return false }
                            return true
                        }
                    }
                } else {
                    if let a = await m.artykul(78581) {
                        b = Array(a.bloki.filter { x -> Bool in
                            if case .cytat = x { return true }
                            return false
                        }.prefix(1))
                    }
                    if let a = await m.artykul(73010) { b += a.bloki.dropFirst(4).prefix(4) }
                }
                blokiZrzutu = b
            case "tydzien":
                // zrzut TVML 2.10: blok „Tydzień w regionie” w miejscu z panelu (przed „Wideo wyróżnione”), Start przewinięty
                // do niego przez -start-przewin tydzien; gdyby panel go nie miał, wstawiany przed pierwsze wideo
                if !m.bloki.contains(where: { $0.typ == "tydzien" }),
                   let b = BlokStartu(["id": "tydzien-zrzut", "type": "tydzien", "title": "Tydzień w regionie", "props": ["limit": 7] as Slownik]) {
                    m.bloki.insert(b, at: m.bloki.firstIndex { $0.typ == "video" } ?? 0)
                }
                if m.tydzien.isEmpty { await m.wczytajTydzien(limit: 7) }
            case "spolecznosc":
                // zrzut TVML 2.5: blok „social” z linkami z panelu (config.social) na górze Startu
                if let s = BlokStartu(["id": "social-zrzut", "type": "social", "title": Napisy.t("app.followUs", "Obserwuj nas")]) {
                    m.bloki.insert(s, at: 0)
                }
            case "bloki24":
                // zrzut TVML 2.4: podstrona w bloku (blok web) i kafelki z panelu (blok cards) na górze Startu
                let obrazy = m.najnowsze.dropFirst(3).prefix(4).compactMap { $0.miniatura(600)?.absoluteString }
                func kafel(_ t: String, _ u: String, _ i: Int, _ p: String? = nil) -> Slownik {
                    var k: Slownik = ["title": t, "url": u]
                    if i < obrazy.count { k["image"] = obrazy[i] }
                    if let p { k["badge"] = p }
                    return k
                }
                let lista: [Slownik] = [
                    kafel("Andrzejkowe wróżby", "https://tvml.pl/strona/andrzejki", 0, "Nowe"),
                    kafel("Pogoda w Lesznie", "https://tvml.pl/pogoda", 1),
                    kafel("Kalendarz wydarzeń", "https://tvml.pl/wydarzenia", 2),
                    kafel("Najczęściej czytane", "https://tvml.pl/lista/czytane", 3)
                ]
                let propsKafelkow: Slownik = ["columns": 2, "items": lista]
                let kafelki: Slownik = ["id": "kafelki-zrzut", "type": "cards", "title": "Na skróty", "props": propsKafelkow]
                let propsStrony: Slownik = ["url": "https://tvml.pl/strona/andrzejki", "height": 320, "autoHeight": true, "maxHeight": 900]
                let strona: Slownik = ["id": "strona-zrzut", "type": "web", "title": "Andrzejki", "props": propsStrony]
                // blok strony na samej górze (wysokość z app-wysokosc.js na tvml.pl), kafelki pod nim
                for j in [kafelki, strona] { if let b = BlokStartu(j) { m.bloki.insert(b, at: 0) } }
            default: break
            }
        }
        // Universal Links (tvml.pl/artykul/…, tvml.pl/app/podglad) i tvml://preview: Linki.swift
        .onOpenURL { m.otworzLink($0) }
        .alert(Napisy.t("app.previewEnded", "Podgląd zakończony"), isPresented: $m.podgladWygasl) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(Napisy.t("app.previewEndedText", "Podgląd wygasł albo został zakończony w panelu. Aplikacja wraca do opublikowanych ustawień."))
        }
        // dotknięte powiadomienie push: artykuł z articleId (także gdy aplikacja dopiero się uruchamia)
        .onReceive(Powiadomienia.shared.$doOtwarcia) { id in
            guard let id else { return }
            Powiadomienia.shared.doOtwarcia = nil
            Task { if let a = await m.artykul(id) { m.otworz(a) } }
        }
        // push z adresem (pole url, TVML 2.4): ta sama trasa co linki z panelu
        .onReceive(Powiadomienia.shared.$adresDoOtwarcia) { u in
            guard let u else { return }
            Powiadomienia.shared.adresDoOtwarcia = nil
            m.otworzAdresPoStarcie(u)
        }
        // TVML 2.11: transmisja na żywo (Transmisja.swift) — od razu po starcie i po każdym powrocie na wierzch,
        // potem co 60 s; zejście z wierzchu przerywa sprawdzanie
        .task(id: faza == .active) {
            guard faza == .active else { return }
            while !Task.isCancelled {
                await m.sprawdzTransmisje()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .onChange(of: faza) { _, nowa in
            guard nowa == .active else { return }
            // TVML 2.8: widżet dodany albo usunięty, gdy aplikacja była w tle
            Task { await WidzetyPogody.sprawdz() }
            Task {
                await m.odswiez()
                if let motywTestowy { m.motyw = motywTestowy }
            }
        }
        .onChange(of: m.motyw) { _, nowy in
            // podgląd dnia (TestFlight) i zrzuty nie zmieniają ikony aplikacji
            guard motywTestowy == nil, m.podgladDnia == nil else { return }
            ustawIkone(nowy.ikona)
        }
        .onChange(of: wyborJezyka) { _, _ in
            Task {
                await m.zmienJezyk()
                // tytuł transmisji w nowym języku od razu, nie po minucie
                await m.sprawdzTransmisje()
            }
        }
    }

    private func ikona(_ z: ZakladkaApp) -> Image {
        if let u = z.ikonaUrl, let obraz = m.ikonyZakladek[u] { return Image(uiImage: obraz) }
        return Image(systemName: z.ikona)
    }

    @ViewBuilder private func tresc(_ z: ZakladkaApp) -> some View {
        switch z.cel {
        case .start: StartWidok()
        case .wideo: WideoWidok()
        case .pogoda: PogodaWidok()
        case .wiecej: WiecejWidok()
        case .kategoria(let slug): ListaKategorii(slug: slug, tytul: z.tytul)
        case .strona(let slug): PodstronaWidok(slug: slug, zPowrotem: false).kolumnaCzytania()
        case .www(let u): StronaWAplikacji(adres: Trasa.wWidokuApp(u), zPowrotem: false)
        }
    }

    /// Ikona zimowa i świąteczna są w aplikacji. Panel wybiera je przez wersję wyglądu, iOS pokazuje wtedy komunikat.
    private func ustawIkone(_ nazwa: String?) {
        let app = UIApplication.shared
        guard app.supportsAlternateIcons, app.applicationState == .active, app.alternateIconName != nazwa else { return }
        app.setAlternateIconName(nazwa) { _ in }
    }
}

extension Magazyn {
    func sciezka(_ z: String) -> Binding<NavigationPath> {
        Binding(get: { self.sciezki[z] ?? NavigationPath() }, set: { self.sciezki[z] = $0 })
    }

    func otworz(_ a: Artykul) {
        sciezki[zakladka, default: NavigationPath()].append(a)
    }

    func otworz(_ e: EkranWiecej) {
        sciezki[zakladka, default: NavigationPath()].append(e)
    }
}

extension View {
    /// Ukrywa systemowy pasek zakładek, gdy zakładki są w banerze (iPad); inaczej zostaje jak był.
    func pasekZakladek(ukryty: Bool) -> some View {
        toolbar(ukryty ? .hidden : .automatic, for: .tabBar)
    }
}

/// Zakładki aplikacji w banerze na szerokim iPadzie: ikona i nazwa, wybrana na białej „pigułce”.
/// Gdy brakuje miejsca (iPad 11" w pionie, dużo zakładek), same nazwy, a w ostateczności same ikony.
/// Ponowne dotknięcie wybranej zakładki wraca na jej pierwszy ekran, jak w systemowym pasku.
struct ZakladkiBanera: View {
    @EnvironmentObject private var m: Magazyn
    let kolorWybranej: Color

    var body: some View {
        ViewThatFits(in: .horizontal) {
            rzad(ikony: true, nazwy: true)
            rzad(ikony: false, nazwy: true)
            rzad(ikony: true, nazwy: false)
        }
    }

    private func rzad(ikony: Bool, nazwy: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(m.zakladki) { z in
                let wybrana = m.zakladka == z.id
                Button {
                    if wybrana { m.sciezki[z.id] = NavigationPath() } else { m.zakladka = z.id }
                } label: {
                    HStack(spacing: 6) {
                        if ikony { ikona(z).frame(width: 18, height: 18) }
                        if nazwy { Text(z.tytul).lineLimit(1).fixedSize() }
                    }
                    .font(.system(size: 15, weight: wybrana ? .bold : .semibold))
                    .foregroundStyle(wybrana ? kolorWybranej : .white)
                    .padding(.horizontal, nazwy ? 14 : 11).frame(height: 36)
                    .background(wybrana ? Color.white : Color.clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(z.tytul)
                .accessibilityAddTraits(wybrana ? [.isSelected, .isButton] : .isButton)
            }
        }
    }

    @ViewBuilder private func ikona(_ z: ZakladkaApp) -> some View {
        if let u = z.ikonaUrl, let obraz = m.ikonyZakladek[u] {
            Image(uiImage: obraz).renderingMode(.template).resizable().scaledToFit()
        } else {
            Image(systemName: z.ikona).resizable().scaledToFit()
        }
    }
}

/// Baner nad każdym ekranem: pasek życzeń z panelu, logo z ozdobą, pogoda, szukaj i pasek „NA ŻYWO”.
struct Baner: View {
    @EnvironmentObject private var m: Magazyn
    /// iPad na szerokim ekranie: zakładki aplikacji w banerze, między logo a pogodą
    var zakladkiWBanerze = false
    @State private var szukaj = false
    @AppStorage(Jezyk.kluczWyboru) private var wyborJezyka = "system"

    var body: some View {
        let motyw = m.motyw
        VStack(spacing: 0) {
            if let pasek = motyw.pasek {
                Group {
                    if let adres = pasek.adres {
                        // belka z adresem z panelu (theme.topbar.url) otwiera podstronę albo artykuł
                        Button { m.otworzAdres(adres) } label: { PasekZyczen(pasek: pasek, motyw: motyw).contentShape(Rectangle()) }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(.isLink)
                    } else {
                        PasekZyczen(pasek: pasek, motyw: motyw)
                    }
                }
                .background(LinearGradient(colors: motyw.tloPaska, startPoint: .top, endPoint: .bottom).ignoresSafeArea(edges: .top))
            }
            HStack(spacing: 8) {
                Button { m.naStart() } label: {
                    Image(motyw.logo)
                        .resizable().scaledToFit()
                        .frame(height: zakladkiWBanerze ? 46 : 40)
                        .overlay(alignment: .topTrailing) { OzdobaLogo(motyw: motyw) }
                }
                .accessibilityLabel(Napisy.t("app.homeLogo", "Telewizja TVML, strona główna"))
                Spacer(minLength: 12)
                if zakladkiWBanerze {
                    ZakladkiBanera(kolorWybranej: motyw.naglowek.first ?? .black)
                    Spacer(minLength: 12)
                }
                Button { m.pokaz(.pogoda) } label: {
                    HStack(spacing: 6) {
                        // ikony pogody wszędzie z jednego zestawu strony (Karol 25.11: „ikony pogody zawsze muszą być zjednolicone”)
                        IkonaRysowana(stan: m.pogoda?.ikona ?? "cloud", noc: !(m.pogoda?.dzien ?? true))
                            .frame(width: 22, height: 22).accessibilityHidden(true)
                        Text(m.pogoda.map { Pogoda.stopnie($0.temperatura) + "C" } ?? "–")
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 12).frame(height: 36)
                    .background(.white.opacity(0.12), in: Capsule())
                }
                .accessibilityLabel(Napisy.t("app.weather", "Pogoda"))
                // flaga bieżącego języka; menu z pozostałymi (tylko języki z config.languages), jak „Więcej → Język”
                if Jezyk.dostepne.count > 1 {
                    Menu {
                        ForEach(["pl", "en", "uk"].filter { $0 != m.jezyk && Jezyk.dostepne.contains($0) }, id: \.self) { j in
                            Button { wyborJezyka = j } label: {
                                Label { Text(Jezyk.nazwy[j] ?? j) } icon: { Image(uiImage: FlagaJezyka.obraz(j)) }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            FlagaJezyka(jezyk: m.jezyk)
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).frame(height: 36)
                        .background(.white.opacity(0.12), in: Capsule())
                    }
                    .menuIndicator(.hidden)
                    .accessibilityLabel(Napisy.t("app.language", "Język") + ": " + (Jezyk.nazwy[m.jezyk] ?? m.jezyk))
                }
                Button { szukaj = true } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.12), in: Circle())
                }
                .accessibilityLabel(Napisy.t("app.search", "Szukaj"))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 10)
            .background {
                ZStack {
                    LinearGradient(colors: motyw.naglowek, startPoint: .top, endPoint: .bottom)
                    if motyw.snieg || motyw.iskry { Platki(kolor: motyw.kolorPlatkow, iskry: motyw.iskry) }
                }
                .ignoresSafeArea(edges: motyw.pasek == nil ? .top : [])
            }
            .overlay(alignment: .bottom) {
                if motyw.paskiLinii.count >= 2 {
                    VStack(spacing: 0) { ForEach(Array(motyw.paskiLinii.enumerated()), id: \.offset) { $0.element.frame(height: 2) } }
                } else {
                    // kreska między banerem a paskiem „NAJNOWSZE” zawsze, w kolorze motywu albo złota
                    // (Karol 24.11: „nie zawsze ją widać i dziwnie to wygląda”; tak samo na Androidzie)
                    (motyw.linia ?? Barwy.zloto).frame(height: 2)
                }
            }
            NaZywo()
            if let k = m.komunikat, k.pilny || !m.zamknieteKomunikaty.contains(k.id) { BanerKomunikatu(komunikat: k) }
            if let n = m.nowaWersja, !m.wymaganaAktualizacja, !m.zamknieteKomunikaty.contains(n.id) { BanerKomunikatu(komunikat: n) }
        }
        .sheet(isPresented: $szukaj) { SzukajWidok() }
    }
}

/// Komunikat redakcji z panelu: informacja, ostrzeżenie albo pilny. Stuknięcie otwiera link, krzyżyk zamyka (poza pilnym).
struct BanerKomunikatu: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.openURL) private var otworz
    @Environment(\.colorScheme) private var schemat
    let komunikat: Komunikat

    var body: some View {
        let (tlo, napis, ikona) = wyglad
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: ikona).font(.system(size: 15, weight: .bold)).padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                if !komunikat.tytul.isEmpty { Text(komunikat.tytul).czcionka(14, .bold) }
                if !komunikat.tekst.isEmpty { Text(komunikat.tekst).czcionka(13).lineLimit(3) }
                if komunikat.link != nil { Text(komunikat.etykieta).czcionka(13, .semibold).underline() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !komunikat.pilny {
                Button { m.zamknieteKomunikaty.append(komunikat.id) } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).frame(width: 32, height: 32)
                }
                .accessibilityLabel(Napisy.t("app.close", "Zamknij komunikat"))
            }
        }
        .foregroundStyle(napis)
        .padding(.leading, 16).padding(.trailing, komunikat.pilny ? 16 : 6).padding(.vertical, 10)
        .background(tlo)
        .contentShape(Rectangle())
        // link komunikatu przez trasę aplikacji (TVML 2.4): ekran w aplikacji albo przeglądarka
        .onTapGesture { if let l = komunikat.link { m.otworzAdres(l) } }
    }

    private var wyglad: (Color, Color, String) {
        let ciemny = schemat == .dark
        switch komunikat.poziom {
        case "urgent": return (Color(hex: "#c8102e"), .white, "exclamationmark.octagon.fill")
        case "warning": return ciemny ? (Color(hex: "#3a2a0a"), Color(hex: "#f5c463"), "exclamationmark.triangle.fill")
                                      : (Color(hex: "#fdf1dc"), Color(hex: "#7a4a00"), "exclamationmark.triangle.fill")
        default: return ciemny ? (Color(hex: "#0f2140"), Color(hex: "#dbe4f3"), "info.circle.fill")
                               : (Color(hex: "#e8f0fe"), Color(hex: "#0a1f44"), "info.circle.fill")
        }
    }
}

/// Prośba o aktualizację, gdy panel ustawi wyższą minimalną wersję (config.minAppVersion.ios).
struct EkranAktualizacji: View {
    @Environment(\.openURL) private var otworz

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image("LogoNoc").resizable().scaledToFit().frame(height: 56)
            Text(Napisy.t("app.forceUpdateTitle", "Zaktualizuj aplikację TVML")).czcionka(22, .bold)
            Text(Napisy.t("app.forceUpdateText", "Ta wersja ({v}) jest już nieaktualna. Pobierz nową z App Store, żeby dalej czytać wiadomości.")
                    .replacingOccurrences(of: "{v}", with: Wersja.biezaca))
                .czcionka(15).multilineTextAlignment(.center).opacity(0.85)
            Button { otworz(URL(string: "https://apps.apple.com/app/id1468277905")!) } label: {
                Text(Napisy.t("app.openAppStore", "Otwórz App Store")).czcionka(16, .bold)
                    .frame(maxWidth: 320).frame(height: 50)
                    .background(Color(hex: "#e29818"), in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(Color(hex: "#1d1400"))
            }
            Spacer()
        }
        .padding(28)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: "#0a1f44").ignoresSafeArea())
    }
}

struct PasekZyczen: View {
    let pasek: Motyw.Pasek
    let motyw: Motyw

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Gwiazda().fill(motyw.zlotoPaska).frame(width: 12, height: 12)
                Text(pasek.etykieta).czcionka(11, .heavy).kerning(1.4)
                if pasek.adres != nil {
                    // znak, że belkę można stuknąć
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).accessibilityHidden(true)
                }
            }
            .foregroundStyle(motyw.zlotoPaska)
            Text(pasek.tekst).czcionka(13).foregroundStyle(Color(hex: "#f6efe3"))
            if let doKiedy = pasek.odliczanieDo {
                TimelineView(.periodic(from: .now, by: 1)) { kontekst in
                    Text("● " + Napisy.t("app.countdownTo", "Odliczanie do {year}")
                        .replacingOccurrences(of: "{year}", with: String(Calendar.current.component(.year, from: doKiedy)))
                        .uppercased(with: Jezyk.locale()) + " • " + Odliczanie.tekst(od: kontekst.date, do: doKiedy))
                        .czcionka(11, .bold).kerning(1)
                        .foregroundStyle(motyw.zlotoPaska)
                }
            } else if let stopka = pasek.stopka {
                Text(stopka).czcionka(11, .bold).kerning(1).foregroundStyle(motyw.zlotoPaska)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 12)
    }
}

enum Odliczanie {
    static func tekst(od: Date, do koniec: Date) -> String {
        let s = max(0, Int(koniec.timeIntervalSince(od)))
        return String(format: "%dD %02d:%02d:%02d", s / 86400, (s % 86400) / 3600, (s % 3600) / 60, s % 60)
    }
}

/// Pasek „NA ŻYWO”: najnowsze wiadomości przesuwają się jak na stronie. Stuknięcie otwiera pierwszą z nich.
struct NaZywo: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.bezAnimacji) private var bezRuchu
    // wysokość paska rośnie razem z tekstem (40 pt przy domyślnej wielkości)
    @ScaledMetric(relativeTo: .footnote) private var wysokosc: CGFloat = 40
    @State private var szerokosc: CGFloat = 1
    @State private var zegar = ZegarPaska()

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                // kropka i „NA ŻYWO” tylko przy transmisji (config.ticker.live), inaczej etykieta z panelu, np. „NAJNOWSZE”
                if m.pasekNaZywo { Circle().fill(.white).frame(width: 8, height: 8) }
                Text(m.pasekNaZywo ? Napisy.t("app.live", "NA ŻYWO") : m.etykietaPaska.uppercased(with: Jezyk.locale())).czcionka(11, .heavy).kerning(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12).frame(maxHeight: .infinity)
            .background(m.motyw.naZywo)
            // tekst w nakładce, żeby jego szerokość nie wypychała etykiety
            Color.clear
                .frame(maxWidth: .infinity)
                .overlay(alignment: .leading) {
                    // „Ogranicz ruch”: najnowsza wiadomość stoi w miejscu zamiast przesuwać się
                    if bezRuchu {
                        Text(m.pasek.first?.tytul ?? "")
                            .czcionka(13, .semibold)
                            .foregroundStyle(Barwy.tekst)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .contentShape(Rectangle())
                            .onTapGesture { if let pierwszy = m.pasek.first { m.otworz(pierwszy) } }
                    } else {
                    // Karol 13.12: „Pasek w najnowsze skacze nie rusza się płynnie”. Teraz krok w każdej klatce ekranu
                    // (wcześniej najwyżej 30 razy na sekundę), położenie rośnie o czas od poprzedniej klatki, więc nowa lista
                    // z serwera nie przestawia paska, a dwie kopie listy dają pętlę bez szwu (1:1 z Androidem).
                    TimelineView(.animation) { kontekst in
                        let przesuniecie = zegar.krok(kontekst.date, okres: szerokosc + 60)
                        HStack(spacing: 60) {
                            WiadomosciPaska(pasek: m.pasek)
                                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { szerokosc = max(1, $0) }
                            WiadomosciPaska(pasek: m.pasek).accessibilityHidden(true)
                        }
                        .fixedSize()
                        .offset(x: 10 - przesuniecie)
                    }
                    }
                }
                .clipped()
        }
        .frame(height: wysokosc)
        .background(Barwy.karta)
        .overlay(alignment: .bottom) { Barwy.ramka.frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(m.pasekNaZywo ? Napisy.t("app.live", "Na żywo") : m.etykietaPaska)
    }
}

/// Położenie paska NAJNOWSZE: rośnie o czas od poprzedniej klatki (40 pt/s). Klasa, bo zmiana nie ma przerysowywać widoku.
/// Przerwa dłuższa niż 0,1 s (aplikacja w tle) nie przeskakuje paska, tylko jedzie on dalej z tego samego miejsca.
final class ZegarPaska {
    private var polozenie: CGFloat = 0
    private var ostatnio: Date?

    func krok(_ teraz: Date, okres: CGFloat) -> CGFloat {
        let dt = ostatnio.map { min(max(teraz.timeIntervalSince($0), 0), 0.1) } ?? 0
        ostatnio = teraz
        polozenie = (polozenie + CGFloat(dt) * 40).truncatingRemainder(dividingBy: max(okres, 1))
        return polozenie
    }
}

/// Jedna kopia wiadomości paska. Osobny widok z równą listą, więc SwiftUI nie buduje go od nowa w każdej klatce.
/// Każda wiadomość to osobny przycisk z własnym artykułem.
struct WiadomosciPaska: View {
    @EnvironmentObject private var m: Magazyn
    let pasek: [Artykul]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(pasek.enumerated()), id: \.offset) { i, a in
                if i > 0 { Text("     •     ").czcionka(13, .semibold).foregroundStyle(Barwy.tekst) }
                Button { m.otworz(a) } label: {
                    Text(a.tytul).czcionka(13, .semibold).foregroundStyle(Barwy.tekst)
                }
                .buttonStyle(.plain)
            }
        }
        .fixedSize()
    }
}

/// Śnieg albo iskry w banerze, delikatnie opadające.
struct Platki: View {
    let kolor: Color
    let iskry: Bool
    @Environment(\.bezAnimacji) private var bezRuchu

    var body: some View {
        // „Ogranicz ruch”: płatki stoją (jedna klatka zamiast animacji)
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: bezRuchu)) { kontekst in
            Canvas { ctx, size in
                let t = kontekst.date.timeIntervalSinceReferenceDate
                for i in 0..<18 {
                    let x0 = Double((i * 73) % 390) / 390 * size.width
                    let szybkosc = 8 + Double(i % 5) * 3
                    let y = (Double(i * 37 % 60) + t * szybkosc).truncatingRemainder(dividingBy: size.height + 10) - 5
                    let x = x0 + sin(t * 0.8 + Double(i)) * 6
                    let r = iskry ? 1.4 : (i % 3 == 0 ? 2.2 : 1.6)
                    ctx.opacity = iskry ? 0.5 + 0.5 * sin(t * 3 + Double(i)) : 0.85
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)), with: .color(kolor))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

func ikonaPogody(_ ikona: String) -> String {
    let i = ikona.lowercased()
    if i.contains("storm") || i.contains("thunder") { return "cloud.bolt.rain.fill" }
    if i.contains("snow") { return "cloud.snow.fill" }
    if i.contains("rain") || i.contains("sleet") || i.contains("hail") || i.contains("shower") { return "cloud.rain.fill" }
    if i.contains("fog") { return "cloud.fog.fill" }
    if i.contains("wind") { return "wind" }
    if i.contains("night") { return "moon.stars.fill" }
    if i.contains("cloud-sun") || i.contains("partly") { return "cloud.sun.fill" }
    if i.contains("sun") || i.contains("clear") { return "sun.max.fill" }
    return "cloud.fill"
}

extension View {
    /// Ekran na całą szerokość. Do 2.5 na iPadzie kolumna do 760 pt, co wyglądało jak powiększony telefon
    /// (Karol 4.12.2026: „ekran na iPad musi być szerokość 100%”); teraz ekrany same układają się w kolumny
    /// (UkladIPada.swift). Tekst do czytania: kolumnaCzytania().
    func kolumna() -> some View {
        frame(maxWidth: .infinity).background(Barwy.tlo)
    }
}

/// Flaga języka narysowana w aplikacji (nie emoji), żeby wyglądała tak samo na każdym telefonie.
struct FlagaJezyka: View {
    let jezyk: String

    var body: some View {
        Canvas { ctx, s in
            let w = s.width, h = s.height
            switch jezyk {
            case "uk":
                ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h / 2)), with: .color(Color(hex: "#0057b7")))
                ctx.fill(Path(CGRect(x: 0, y: h / 2, width: w, height: h / 2)), with: .color(Color(hex: "#ffd700")))
            case "en":
                ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)), with: .color(Color(hex: "#012169")))
                var skosy = Path()
                skosy.move(to: .zero); skosy.addLine(to: CGPoint(x: w, y: h))
                skosy.move(to: CGPoint(x: w, y: 0)); skosy.addLine(to: CGPoint(x: 0, y: h))
                ctx.stroke(skosy, with: .color(.white), lineWidth: h * 0.2)
                ctx.stroke(skosy, with: .color(Color(hex: "#c8102e")), lineWidth: h * 0.07)
                var krzyz = Path()
                krzyz.move(to: CGPoint(x: w / 2, y: 0)); krzyz.addLine(to: CGPoint(x: w / 2, y: h))
                krzyz.move(to: CGPoint(x: 0, y: h / 2)); krzyz.addLine(to: CGPoint(x: w, y: h / 2))
                ctx.stroke(krzyz, with: .color(.white), lineWidth: h * 0.34)
                ctx.stroke(krzyz, with: .color(Color(hex: "#c8102e")), lineWidth: h * 0.2)
            default:
                ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h / 2)), with: .color(.white))
                ctx.fill(Path(CGRect(x: 0, y: h / 2, width: w, height: h / 2)), with: .color(Color(hex: "#dc143c")))
            }
        }
        .frame(width: 22, height: 15)
        .clipShape(RoundedRectangle(cornerRadius: 2.5))
        .overlay(RoundedRectangle(cornerRadius: 2.5).stroke(.black.opacity(0.2), lineWidth: 0.5))
        .accessibilityHidden(true)
    }

    @MainActor private static var obrazy: [String: UIImage] = [:]

    /// Ta sama flaga jako obrazek do menu (systemowe menu pokazuje tylko obrazy), w oryginalnych kolorach.
    @MainActor static func obraz(_ jezyk: String) -> UIImage {
        if let o = obrazy[jezyk] { return o }
        let r = ImageRenderer(content: FlagaJezyka(jezyk: jezyk))
        r.scale = 3
        let o = (r.uiImage ?? UIImage()).withRenderingMode(.alwaysOriginal)
        obrazy[jezyk] = o
        return o
    }
}

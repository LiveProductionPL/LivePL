import SwiftUI

/// TVML 2.7 (Karol 5.12.2026: „Tak zrób w 2.7”): użytkownik dowiaduje się o nowej wersji w samej aplikacji, bez powiadomień.
/// 1) „Nowości w TVML” — jedna karta raz po aktualizacji, tylko z funkcjami włączonymi w panelu (zakładki pogody, ostrzeżenia
///    na Starcie) i iPadem na iPadzie. Teksty wbudowane pl/en/uk; serwer może je podmienić w config.whatsNew.
/// 2) „Dostępna nowa wersja” — spokojny pasek na Starcie, gdy w App Store jest nowsza wersja (sprawdzane raz na dobę
///    w publicznym wyszukiwaniu App Store, bez danych o użytkowniku) albo config.latestVersion.ios jest wyższe.

// MARK: - Nowości po aktualizacji

struct PozycjaNowosci: Identifiable, Hashable {
    let id: String
    let tekst: String
}

extension Magazyn {
    /// Karta nowości dla bieżącej wersji: z config.whatsNew (gdy wersja się zgadza), inaczej wbudowana (2.7, od 2.8 widżety).
    func nowosciTejWersji(ipad: Bool) -> (tytul: String, pozycje: [PozycjaNowosci]) {
        let wersja = Magazyn.wersjaNowosci
        if let s = nowosciZSerwera, s.s("version") == wersja {
            let j = Jezyk.biezacy
            let tytul = (s.slownik("title")[j] as? String) ?? (s.slownik("title")["pl"] as? String) ?? ""
            let lista = (s.slownik("items")[j] as? [String]) ?? (s.slownik("items")["pl"] as? [String]) ?? []
            let pozycje = lista.enumerated().map { PozycjaNowosci(id: "s\($0.offset)", tekst: $0.element) }
            if !pozycje.isEmpty {
                return (tytul.isEmpty ? NapisyPogody.t("app.whatsNew.title", "Nowości w TVML {v}", "What's new in TVML {v}", "Що нового в TVML {v}", ["v": wersja]) : tytul, pozycje)
            }
        }
        var p: [PozycjaNowosci] = []
        // TVML 2.10: „Tydzień w regionie” na Starcie, gdy panel ma ten blok w układzie
        if !Wersja.starsza(wersja, niz: "2.10") && bloki.contains(where: { $0.typ == "tydzien" }) {
            p.append(PozycjaNowosci(id: "tydzien", tekst: NapisyPogody.t("app.whatsNew.week",
                "„Tydzień w regionie” na ekranie Start: cotygodniowe wydanie wideo. Film rusza dopiero po stuknięciu.",
                "“Week in the region” on the Home screen: a weekly video edition. The video starts only when you tap it.",
                "«Тиждень у регіоні» на головному екрані: щотижневий відеовипуск. Відео запускається лише після натискання.")))
        }
        // TVML 2.9: pogoda w zakładkach z żywą mapą (wyłącznik weatherTabs jak w 2.6); od 2.10 tylko dla tych, którzy karty 2.9 nie widzieli
        let przed29 = Magazyn.poprzednieNowosci.map { Wersja.starsza($0, niz: "2.9") } ?? true
        if !Wersja.starsza(wersja, niz: "2.9") && (wersja == "2.9" || przed29) && zakladkiPogody {
            p.append(PozycjaNowosci(id: "pogoda29", tekst: NapisyPogody.t("app.whatsNew.weather29",
                "Pogoda w zakładkach: Teraz, Mapa, Godziny, 14 dni i Wideo. Ruchome ikony i żywa mapa gmin, która płynnie przechodzi w noc.",
                "Weather in tabs: Now, Map, Hours, 14 days and Video. Animated icons and a live municipality map that fades smoothly into night.",
                "Погода у вкладках: Зараз, Мапа, Години, 14 днів і Відео. Анімовані іконки та жива мапа гмін, що плавно переходить у ніч.")))
        }
        // TVML 2.8: widżety pogody są w każdej aplikacji (nie zależą od panelu); w 2.9 tylko dla tych, którzy karty 2.8 nie widzieli
        let przed28 = Magazyn.poprzednieNowosci.map { Wersja.starsza($0, niz: "2.8") } ?? true
        if !Wersja.starsza(wersja, niz: "2.8") && (wersja == "2.8" || przed28) {
            p.append(PozycjaNowosci(id: "widzety", tekst: NapisyPogody.t("app.whatsNew.widgets",
                "Widżety pogody na ekranie głównym i ekranie blokady: temperatura, kolejne godziny i ostrzeżenia IMGW dla Leszna albo Twojej gminy.",
                "Weather widgets for the Home Screen and Lock Screen: temperature, the next hours and IMGW warnings for Leszno or your municipality.",
                "Віджети погоди на головному екрані та екрані блокування: температура, найближчі години та попередження IMGW для Лешна або вашої гміни.")))
        }
        // nowości z 2.7 tylko dla tych, którzy karty 2.7 nie widzieli (aktualizacja np. z 2.5 prosto do 2.8)
        let stare = Magazyn.poprzednieNowosci.map { Wersja.starsza($0, niz: "2.7") } ?? true
        if zakladkiPogody && stare {
            p.append(PozycjaNowosci(id: "pogoda", tekst: NapisyPogody.t("app.whatsNew.weather",
                "Nowa pogoda: mapa Leszna i gmin powiatu, prognoza na 48 godzin, pomiary ze stacji, prognozy Kasi i ostrzeżenia IMGW.",
                "New weather: map of Leszno and the county, 48-hour forecast, live station data, Kasia's forecasts and IMGW warnings.",
                "Нова погода: мапа Лешна та гмін повіту, прогноз на 48 годин, дані зі станцій, прогнози Касі та попередження IMGW.")))
        }
        if ostrzezeniaNaStarcie && stare {
            p.append(PozycjaNowosci(id: "imgw", tekst: NapisyPogody.t("app.whatsNew.homeWarnings",
                "Ostrzeżenia IMGW na ekranie Start, nad pogodą.",
                "IMGW warnings on the Home screen, above the weather.",
                "Попередження IMGW на головному екрані, над погодою.")))
        }
        if ipad && stare {
            p.append(PozycjaNowosci(id: "ipad", tekst: NapisyPogody.t("app.whatsNew.ipad",
                "Na iPadzie aplikacja zajmuje cały ekran.",
                "On iPad the app now uses the whole screen.",
                "На iPad застосунок займає весь екран.")))
        }
        return (NapisyPogody.t("app.whatsNew.title", "Nowości w TVML {v}", "What's new in TVML {v}", "Що нового в TVML {v}", ["v": wersja]), p)
    }

    /// Po pierwszym wczytaniu ustawień: karta raz na wersję i tylko po aktualizacji (nie przy pierwszej instalacji).
    /// Bez pozycji (funkcje jeszcze wyłączone w panelu) karta czeka, aż redakcja je włączy.
    /// Wersja karty nowości bez poprawek (2.7.1 → 2.7): poprawka nie pokazuje drugi raz tych samych nowości.
    static var wersjaNowosci: String { Wersja.biezaca.split(separator: ".").prefix(2).joined(separator: ".") }

    /// Wersja, której nowości użytkownik widział przed tym uruchomieniem (zapamiętana raz, przed zapisaniem bieżącej).
    static var poprzednieNowosci: String?
    private static var poprzednieZapamietane = false

    func sprawdzNowosci(ipad: Bool) {
        let d = UserDefaults.standard
        if !Magazyn.poprzednieZapamietane {
            Magazyn.poprzednieZapamietane = true
            Magazyn.poprzednieNowosci = d.string(forKey: "nowosci-widziane")
        }
        let wersja = Magazyn.wersjaNowosci
        let test = d.bool(forKey: "nowosci")
        if !test {
            // zrzuty i testy (-ekran …) bez karty; pierwsza instalacja: tylko zapamiętanie wersji
            guard d.string(forKey: "ekran") == nil else { return }
            guard uzywanaWczesniej else { d.set(wersja, forKey: "nowosci-widziane"); return }
            guard d.string(forKey: "nowosci-widziane") != wersja else { return }
        }
        guard !nowosciTejWersji(ipad: ipad).pozycje.isEmpty else { return }
        d.set(wersja, forKey: "nowosci-widziane")
        pokazNowosci = true
    }
}

/// Karta „Nowości w TVML 2.7”: krótka lista i przycisk do pogody. Wygląd jak reszta aplikacji, bez ozdobników.
struct KartaNowosci: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.dismiss) private var zamknij
    let ipad: Bool

    var body: some View {
        let n = m.nowosciTejWersji(ipad: ipad)
        VStack(alignment: .leading, spacing: 16) {
            Text(n.tytul).font(Czcionka.naglowek(24)).foregroundStyle(Barwy.tekst).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(n.pozycje) { p in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Circle().fill(m.motyw.akcent).frame(width: 7, height: 7).offset(y: -2).accessibilityHidden(true)
                        Text(p.tekst).czcionka(16).foregroundStyle(Barwy.tekst).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Spacer(minLength: 0)
            VStack(spacing: 10) {
                if m.zakladkiPogody || m.ostrzezeniaNaStarcie {
                    Button {
                        zamknij()
                        m.pokaz(.pogoda)
                    } label: {
                        Text(NapisyPogody.t("app.whatsNew.seeWeather", "Zobacz pogodę", "See the weather", "Переглянути погоду"))
                            .czcionka(16, .bold).foregroundStyle(m.motyw.napisNaAkcencie)
                            .frame(maxWidth: .infinity).frame(minHeight: 50)
                            .background(m.motyw.akcent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Button { zamknij() } label: {
                    Text(Napisy.t("app.done", "Gotowe")).czcionka(16, .semibold).foregroundStyle(Barwy.tekst)
                        .frame(maxWidth: .infinity).frame(minHeight: 50)
                        .overlay(Capsule().stroke(Barwy.ramka))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(24)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Barwy.karta)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Dostępna nowa wersja

@MainActor
final class NowaWersja: ObservableObject {
    static let shared = NowaWersja()
    /// Nowsza wersja w App Store (albo z config.latestVersion), której użytkownik jeszcze nie zamknął; nil = brak paska.
    @Published private(set) var dostepna: String?

    /// Raz na dobę: publiczne wyszukiwanie App Store (itunes.apple.com/lookup), bez ciasteczek i bez danych o użytkowniku.
    func sprawdz(zSerwera: String?) async {
        let d = UserDefaults.standard
        if let t = d.string(forKey: "nowa-wersja-test"), !t.isEmpty { ustaw(t); return }
        if let s = zSerwera, !s.isEmpty, Wersja.starsza(Wersja.biezaca, niz: s) { ustaw(s); return }
        let ostatnio = d.double(forKey: "nowa-wersja-sprawdzono")
        if Date().timeIntervalSince1970 - ostatnio < 24 * 3600, let zapamietana = d.string(forKey: "nowa-wersja-sklep") {
            ustaw(zapamietana)
            return
        }
        guard let url = URL(string: "https://itunes.apple.com/lookup?bundleId=com.LiveProduction.TVML&country=pl") else { return }
        let sesja = URLSession(configuration: .ephemeral)
        guard let wynik = try? await sesja.data(from: url), (wynik.1 as? HTTPURLResponse)?.statusCode == 200,
              let j = (try? JSONSerialization.jsonObject(with: wynik.0)) as? Slownik,
              let v = j.lista("results").first?.s("version"), !v.isEmpty else { return }
        d.set(Date().timeIntervalSince1970, forKey: "nowa-wersja-sprawdzono")
        d.set(v, forKey: "nowa-wersja-sklep")
        ustaw(v)
    }

    func zamknij() {
        if let v = dostepna { UserDefaults.standard.set(v, forKey: "nowa-wersja-zamknieta") }
        dostepna = nil
    }

    private func ustaw(_ v: String) {
        let zamknieta = UserDefaults.standard.string(forKey: "nowa-wersja-zamknieta")
        dostepna = Wersja.starsza(Wersja.biezaca, niz: v) && zamknieta != v ? v : nil
    }
}

/// Pasek na górze Startu: „Dostępna nowa wersja TVML (2.8)”, „Aktualizuj” (App Store) i zamknięcie do kolejnej wersji.
struct PasekNowejWersji: View {
    @EnvironmentObject private var m: Magazyn
    @ObservedObject private var nowa = NowaWersja.shared

    var body: some View {
        if let v = nowa.dostepna {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.app").font(.system(size: 22, weight: .semibold)).foregroundStyle(m.motyw.akcent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(NapisyPogody.t("app.update.title", "Dostępna nowa wersja TVML", "A new version of TVML is available", "Доступна нова версія TVML"))
                        .czcionka(14, .bold).foregroundStyle(Barwy.tekst)
                    Text(NapisyPogody.t("app.update.version", "Wersja {v} w App Store", "Version {v} on the App Store", "Версія {v} в App Store", ["v": v]))
                        .czcionka(12).foregroundStyle(Barwy.slaby)
                }
                Spacer(minLength: 0)
                Link(destination: URL(string: "itms-apps://apps.apple.com/app/id1468277905")!) {
                    Text(NapisyPogody.t("app.update.button", "Aktualizuj", "Update", "Оновити"))
                        .czcionka(14, .bold).foregroundStyle(m.motyw.napisNaAkcencie)
                        .padding(.horizontal, 14).frame(minHeight: 36)
                        .background(m.motyw.akcent, in: Capsule())
                }
                Button { nowa.zamknij() } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Barwy.slaby)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NapisyPogody.t("app.update.close", "Zamknij", "Close", "Закрити"))
            }
            .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 10)
            .background(Barwy.karta, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Barwy.ramka))
        }
    }
}

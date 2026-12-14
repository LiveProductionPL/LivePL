import SwiftUI

/// TVML na iPadzie (Karol 4.12.2026: „ekran na iPad musi być szerokość 100% a nie jak na tel w powiększeniu”).
/// iPhone i wąskie okno iPada (Split View, klasa compact) zostają jak dotąd. Na szerokim ekranie treść zajmuje całą
/// szerokość: Start w dwóch kolumnach jak tvml.pl na komputerze, wpisy i filmy w siatce, artykuł z panelem najnowszych.
enum UkladIPada {
    /// Szeroki ekran: iPad na całym ekranie albo szerokie okno (klasa regular i co najmniej 700 pt). Nigdy iPhone:
    /// duży iPhone (Plus, Pro Max) w poziomie też ma klasę regular, a TVML na iPhonie obraca się tylko przy filmie.
    /// Przełączenie Startu i artykułu na układ iPada budowało bloki od nowa i zamykało otwarty film
    /// (Karol 14.12.2026: „Nie można włączyć tydzień w regionie od razu się wyłącza”).
    static func szeroki(_ klasa: UserInterfaceSizeClass?, _ szerokosc: CGFloat) -> Bool {
        UIDevice.current.userInterfaceIdiom != .phone && klasa == .regular && szerokosc >= 700
    }

    /// Kolumny siatki wpisów i filmów dla danej szerokości: 3 od 1000 pt, 2 od 600 pt, inaczej 1.
    static func kolumny(_ szerokosc: CGFloat) -> Int {
        szerokosc >= 1000 ? 3 : (szerokosc >= 600 ? 2 : 1)
    }

    /// Margines z boków ekranu: 24 pt na iPadzie, 16 pt na iPhonie.
    static func margines(_ szeroki: Bool) -> CGFloat { szeroki ? 24 : 16 }

    /// Szerokość prawej kolumny (Start, artykuł): 32% ekranu, od 320 do 400 pt.
    static func boczna(_ szerokosc: CGFloat) -> CGFloat { min(400, max(320, szerokosc * 0.32)) }

    /// Bloki Startu w prawej kolumnie na iPadzie (krótkie i „boczne” jak na tvml.pl); reszta w lewej, szerszej.
    static let blokiBoczne: Set<String> = ["weather", "alert", "poll", "events", "mostread", "social", "counties", "classifieds"]
}

private struct SzerokoscKolumnyKlucz: EnvironmentKey { static let defaultValue: CGFloat = 0 }

extension EnvironmentValues {
    /// Szerokość kolumny, w której leży blok (bez marginesów ekranu). 0 = nieznana: blok rysuje się jak na iPhonie.
    var szerokoscKolumny: CGFloat {
        get { self[SzerokoscKolumnyKlucz.self] }
        set { self[SzerokoscKolumnyKlucz.self] = newValue }
    }
}

extension View {
    /// Szerokość widoku do @State (iPad: ile jest miejsca na kolumny).
    func mierzSzerokosc(_ szerokosc: Binding<CGFloat>) -> some View {
        onGeometryChange(for: CGFloat.self) { $0.size.width } action: { szerokosc.wrappedValue = $0 }
    }

    /// Tekst do czytania (podstrona, wydarzenie, sonda): na iPadzie wygodna szerokość wiersza pośrodku ekranu,
    /// tło na całą szerokość. Na iPhonie bez zmian.
    func kolumnaCzytania() -> some View {
        frame(maxWidth: 820).frame(maxWidth: .infinity).background(Barwy.tlo)
    }
}

/// Wpisy jako wiersze: na iPhonie jeden pod drugim, w szerokiej kolumnie w siatce po 2 albo 3, równej wysokości w rzędzie.
struct SiatkaWpisow: View {
    let lista: [Artykul]
    /// dostępna szerokość (0 = jak na iPhonie)
    let szerokosc: CGFloat

    var body: some View {
        let n = UkladIPada.kolumny(szerokosc)
        if n <= 1 {
            ForEach(lista) { a in
                NavigationLink(value: a) { WierszArtykulu(artykul: a) }.buttonStyle(.plain)
            }
        } else {
            Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 12) {
                ForEach(0..<((lista.count + n - 1) / n), id: \.self) { r in
                    GridRow {
                        ForEach(0..<n, id: \.self) { c in
                            let i = r * n + c
                            if i < lista.count {
                                NavigationLink(value: lista[i]) { WierszArtykulu(artykul: lista[i], minWysokosc: 96) }.buttonStyle(.plain)
                            } else {
                                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Prawa kolumna artykułu na iPadzie: najnowsze wiadomości (bez tej, którą czytasz), jak boczna kolumna tvml.pl.
struct PanelNajnowszych: View {
    @EnvironmentObject private var m: Magazyn
    let biezacy: Int

    var body: some View {
        let lista = Array(m.najnowsze.filter { $0.id != biezacy }.prefix(8))
        if !lista.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Naglowek(tytul: Napisy.t("app.latest", "Najnowsze"))
                ForEach(lista) { a in
                    NavigationLink(value: a) { WierszArtykulu(artykul: a) }.buttonStyle(.plain)
                }
            }
        }
    }
}

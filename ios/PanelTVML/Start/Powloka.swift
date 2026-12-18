// Natywna powłoka Panelu TVML: pasek kart (Start, Artykuły, Studio, Powiadomienia, Skróty), ekran startowy z kartą
// „Na teraz”, widżetami i kaflami działów oraz poddziały z kaflami narzędzi. Narzędzie otwiera panel (ten sam
// WKWebView i ta sama sesja) z natywnym paskiem „‹ Panel”; moduły przepisane natywnie (Studio) otwierają się same.
import SwiftUI

enum Karta: Hashable { case start, artykuly, studio, powiadomienia, skroty }

struct Powloka: View {
    @EnvironmentObject var panel: PanelModel
    @StateObject private var dane = DaneStartu()
    @ObservedObject private var wiadomosci = WiadomosciModel.wspolny
    @State private var karta: Karta = .start
    let sesja: Sesja

    var body: some View {
        TabView(selection: $karta) {
            NavigationStack { EkranStart(sesja: sesja, karta: $karta) }
                .tabItem { Label("Start", systemImage: "house.fill") }.tag(Karta.start)
            if let d = Katalog.dzial("redakcja"), !sesja.widoki(dzialu: d.id).isEmpty {
                NavigationStack { EkranDzialu(dzial: d, sesja: sesja) }
                    .tabItem { Label("Artykuły", systemImage: "doc.text") }.tag(Karta.artykuly)
            }
            if let d = Katalog.dzial("wideo"), !sesja.widoki(dzialu: d.id).isEmpty {
                NavigationStack { EkranDzialu(dzial: d, sesja: sesja) }
                    .tabItem { Label("Studio", systemImage: "video") }.tag(Karta.studio)
            }
            NavigationStack { EkranPowiadomien(sesja: sesja) }
                .tabItem { Label("Powiadomienia", systemImage: "bell") }.tag(Karta.powiadomienia)
                .badge(dane.dzwonek(wiadomosci))
            NavigationStack { EkranSkrotow(sesja: sesja) }
                .tabItem { Label("Skróty", systemImage: "square.grid.2x2") }.tag(Karta.skroty)
        }
        .tint(Kolory.zloty)
        .environmentObject(dane)
        .preferredColorScheme(.dark)
        .onAppear {
            dane.ustawSesje(sesja)
            #if DEBUG
            if PrzykladDoZrzutow.wlaczony { karta = .studio }
            #endif
        }
        .onChange(of: sesja.id) { _, _ in dane.ustawSesje(sesja) }
        .task(id: sesja.token) {
            await dane.odswiez(sesja, wymus: true)
            // dzwonek: zadania i uwagi co minutę, póki aplikacja jest otwarta (odswiez sam pilnuje minuty)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await dane.odswiez(sesja)
            }
        }
    }
}

/// Dzwonek na ekranie startowym (Karol 18.12.2026): co czeka na Ciebie — prowadzi do karty „Powiadomienia”.
struct PrzyciskDzwonka: View {
    @EnvironmentObject var dane: DaneStartu
    @ObservedObject private var w = WiadomosciModel.wspolny
    let otworz: () -> Void
    var body: some View {
        let n = dane.dzwonek(w)
        Button(action: otworz) {
            Image(systemName: "bell.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(Kolory.zloty)
                .frame(width: 40, height: 40)
                .background(Kolory.karta2, in: Circle())
                .overlay(alignment: .topTrailing) {
                    if n > 0 {
                        Text(n > 99 ? "99+" : "\(n)").font(.caption2.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18).background(Kolory.czerwony, in: Capsule()).offset(x: 5, y: -4)
                    }
                }
        }
        .accessibilityLabel(n > 0 ? "Do zrobienia i do przeczytania: \(n)" : "Do zrobienia i do przeczytania")
    }
}

// MARK: - Start

struct EkranStart: View {
    @EnvironmentObject var panel: PanelModel
    @EnvironmentObject var dane: DaneStartu
    let sesja: Sesja
    @Binding var karta: Karta
    @State private var szukaj = ""
    @State private var ustawieniaPowiadomien = false
    @Environment(\.scenePhase) private var faza

    private var wyniki: [WidokPanelu] {
        let q = Self.norm(szukaj)
        guard !q.isEmpty else { return [] }
        return sesja.widoki.filter { Self.norm(Katalog.nazwa($0)).contains(q) || Self.norm($0.n).contains(q) }
    }

    static func norm(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "ł", with: "l").folding(options: .diacriticInsensitive, locale: nil)
            .trimmingCharacters(in: .whitespaces)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                naglowek
                pole
                if !szukaj.isEmpty {
                    listaWynikow
                } else {
                    kartaNaTeraz
                    widzety
                    NaglowekSekcji(tytul: "Działy")
                    SiatkaDzialow(sesja: sesja)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Kolory.tlo)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await dane.odswiez(sesja, wymus: true) }
        .onChange(of: faza) { _, f in if f == .active { Task { await dane.odswiez(sesja) } } }
        .navigationDestination(for: Dzial.self) { EkranDzialu(dzial: $0, sesja: sesja) }
        .navigationDestination(isPresented: $ustawieniaPowiadomien) { EkranUstawienPowiadomien().toolbar(.visible, for: .navigationBar) }
    }

    private var naglowek: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(sesja.pierwszeImie.isEmpty ? "Dzień dobry" : "Dzień dobry, \(sesja.pierwszeImie)")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Kolory.tekst2)
                Text("Panel").font(.largeTitle.weight(.bold)).foregroundStyle(.white)
            }
            Spacer()
            PrzyciskDzwonka { karta = .powiadomienia }
            if sesja.widok("wiadomosci") != nil { PrzyciskWiadomosci { panel.otworz("wiadomosci", tytul: "Wiadomości") } }
            Menu {
                Button { panel.otworz("dashboard", tytul: "Pulpit") } label: { Label("Pulpit w pełnej wersji", systemImage: "rectangle.on.rectangle") }
                if sesja.widok("settings") != nil {
                    Button { panel.otworz("settings", tytul: "Ustawienia") } label: { Label("Ustawienia", systemImage: "gearshape") }
                }
                if sesja.widok("wiadomosci") != nil {
                    Button { ustawieniaPowiadomien = true } label: { Label("Ustawienia powiadomień", systemImage: "bell") }
                }
                Button { Task { await dane.odswiez(sesja, wymus: true) } } label: { Label("Odśwież", systemImage: "arrow.clockwise") }
                Button { Task { try? await Task.sleep(for: .milliseconds(400)); ZglosProblem.otworz() } } label: { Label("Zgłoś problem", systemImage: "exclamationmark.bubble") }
            } label: {
                Text(sesja.inicjaly)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Kolory.zloty)
                    .frame(width: 40, height: 40)
                    .background(Kolory.karta2, in: Circle())
            }
            .accessibilityLabel("Konto: \(sesja.imie)")
        }
        .padding(.top, 8)
    }

    private var pole: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Kolory.tekst2)
            TextField("", text: $szukaj, prompt: Text("Szukaj w panelu").foregroundStyle(Kolory.tekst2))
                .foregroundStyle(.white)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !szukaj.isEmpty {
                Button { szukaj = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Kolory.tekst2) }
                    .accessibilityLabel("Wyczyść")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var listaWynikow: some View {
        VStack(spacing: 0) {
            if wyniki.isEmpty {
                Text("Nic nie znaleziono").foregroundStyle(Kolory.tekst2).padding(20)
            }
            ForEach(Array(wyniki.enumerated()), id: \.element.v) { i, w in
                Button { panel.otworz(w.v, tytul: Katalog.nazwa(w)) } label: {
                    WierszNarzedzia(widok: w)
                }
                .buttonStyle(StylKafla())
                if i < wyniki.count - 1 { Divider().padding(.leading, 56) }
            }
        }
        .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder private var kartaNaTeraz: some View {
        if case let (s, z)? = dane.naTeraz {
            VStack(alignment: .leading, spacing: 12) {
                Text("NA TERAZ").font(.caption2.weight(.semibold)).kerning(1).foregroundStyle(Kolory.zloty)
                HStack(alignment: .top, spacing: 12) {
                    IkonaKwadrat(ikona: Katalog.ikona(z.go["view"] as? String ?? ""), kolor: Katalog.kolor(z.go["view"] as? String ?? ""), rozmiar: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(z.tytul).font(.headline).foregroundStyle(.white).lineLimit(2)
                        Text([s.tytul, z.opis].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(Kolory.tekst2).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    Button { karta = .powiadomienia } label: {
                        Text(dane.todoRazem > 1 ? "Wszystkie (\(dane.todoRazem))" : "Lista").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(Przycisk(tlo: Kolory.karta2, kolor: .white))
                    Button { panel.otworzGo(z.go, tytul: s.tytul) } label: { Text("Otwórz").frame(maxWidth: .infinity) }
                        .buttonStyle(Przycisk(tlo: Kolory.zloty, kolor: Kolory.naZlotym))
                }
            }
            .padding(16)
            .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else {
            HStack(spacing: 12) {
                IkonaKwadrat(ikona: "checkmark", kolor: Kolory.zielony, rozmiar: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Wszystko zrobione").font(.headline).foregroundStyle(.white)
                    Text("Nic nie czeka na Twoją decyzję.").font(.subheadline).foregroundStyle(Kolory.tekst2)
                }
                Spacer()
            }
            .padding(16)
            .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var widzety: some View {
        HStack(spacing: 13) {
            Button { if sesja.widok("pogoda-kasia") != nil { panel.otworz("pogoda-kasia", tytul: "Prognozy Kasi") } } label: {
                WidzetPogody(pogoda: dane.pogoda)
            }
            .buttonStyle(StylKafla())
            if let dzis = dane.odslonyDzis {
                Button { panel.otworz("analytics", tytul: "Analityka") } label: {
                    WidzetOdslon(dzis: dzis, wczoraj: dane.odslonyWczoraj, wykres: dane.wykres)
                }
                .buttonStyle(StylKafla())
            } else {
                Button { karta = .powiadomienia } label: {
                    WidzetKarta {
                        Text("Do zrobienia").font(.footnote.weight(.semibold)).foregroundStyle(Kolory.tekst2)
                        Text("\(dane.todoRazem)").font(.system(size: 34, weight: .semibold)).foregroundStyle(.white)
                        Text(dane.todoRazem == 0 ? "wszystko gotowe" : "spraw czeka").font(.caption).foregroundStyle(Kolory.tekst2)
                    }
                }
                .buttonStyle(StylKafla())
            }
        }
    }
}

struct Przycisk: ButtonStyle {
    let tlo: Color
    let kolor: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(kolor)
            .frame(height: 34)
            .background(tlo, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct WidzetKarta<T: View>: View {
    let tresc: T
    init(@ViewBuilder _ t: () -> T) { tresc = t() }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) { tresc }
            .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
            .padding(14)
            .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct WidzetPogody: View {
    let pogoda: Pogoda?
    var body: some View {
        WidzetKarta {
            HStack {
                Text("Leszno").font(.footnote.weight(.semibold)).foregroundStyle(Kolory.tekst2)
                Spacer()
                Image(systemName: DaneStartu.symbol(pogoda?.ikona ?? ""))
                    .symbolRenderingMode(.multicolor).font(.title2)
            }
            Text(pogoda.map { Self.st($0.temp) } ?? "—")
                .font(.system(size: 38, weight: .light)).foregroundStyle(.white)
            Text(opis).font(.caption).foregroundStyle(Kolory.tekst2).lineLimit(1)
        }
    }
    private var opis: String {
        guard let p = pogoda else { return "Wczytuję…" }
        if let m = p.max { return "\(p.opis) · max \(Self.st(m))" }
        return p.opis
    }
    static func st(_ t: Double) -> String {
        let r = Int(t.rounded())
        return (r < 0 ? "−\(-r)" : "\(r)") + "°"
    }
}

struct WidzetOdslon: View {
    let dzis: Int
    let wczoraj: Int?
    let wykres: [Int]
    var body: some View {
        WidzetKarta {
            Text("Dziś na tvml.pl").font(.footnote.weight(.semibold)).foregroundStyle(Kolory.tekst2)
            HStack(alignment: .center) {
                Text(dzis.formatted(.number.locale(Locale(identifier: "pl_PL"))))
                    .font(.system(size: 30, weight: .semibold)).foregroundStyle(.white)
                    .minimumScaleFactor(0.6).lineLimit(1)
                Spacer(minLength: 4)
                Wykresik(punkty: wykres).frame(width: 54, height: 24)
            }
            Text(zmiana).font(.caption).foregroundStyle(Kolory.zielony).lineLimit(1)
        }
    }
    private var zmiana: String {
        guard let w = wczoraj, w > 0 else { return "odsłon" }
        let p = Int((Double(dzis - w) / Double(w) * 100).rounded())
        return "odsłon · " + (p >= 0 ? "+\(p)%" : "−\(-p)%")
    }
}

struct Wykresik: View {
    let punkty: [Int]
    var body: some View {
        GeometryReader { g in
            Path { p in
                guard punkty.count > 1, let mn = punkty.min(), let mx = punkty.max() else { return }
                let d = max(1, Double(mx - mn))
                for (i, v) in punkty.enumerated() {
                    let x = g.size.width * Double(i) / Double(punkty.count - 1)
                    let y = g.size.height * (1 - Double(v - mn) / d)
                    if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(Kolory.zielony, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
}

struct SiatkaDzialow: View {
    let sesja: Sesja
    private let kol = [GridItem(.flexible(), spacing: 13), GridItem(.flexible(), spacing: 13)]

    var body: some View {
        LazyVGrid(columns: kol, spacing: 8) {
            ForEach(Katalog.dzialy.filter { !sesja.widoki(dzialu: $0.id).isEmpty }) { d in
                NavigationLink(value: d) {
                    HStack(spacing: 10) {
                        IkonaKwadrat(ikona: d.ikona, kolor: d.kolor)
                        Text(d.nazwa).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 2)
                        let n = sesja.licznik(dzialu: d.id)
                        if n > 0 { Licznik(n: n, pilny: d.id == "kontakt") }
                        else { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.white.opacity(0.25)) }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 60)
                    .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(StylKafla())
            }
        }
    }
}

// MARK: - Poddział

struct EkranDzialu: View {
    @EnvironmentObject var panel: PanelModel
    @EnvironmentObject var dane: DaneStartu
    let dzial: Dzial
    let sesja: Sesja
    @State private var odswiezenia = 0
    private let kol = [GridItem(.flexible(), spacing: 13), GridItem(.flexible(), spacing: 13)]

    private var widoki: [WidokPanelu] { sesja.widoki(dzialu: dzial.id) }
    private var wyrozniony: WidokPanelu? {
        switch dzial.id {
        case "redakcja": return sesja.widok("editor")
        case "wideo": return sesja.widok("studio-rolek")
        default: return nil
        }
    }
    private var narzedzia: [WidokPanelu] { widoki.filter { $0.v != wyrozniony?.v } }
    private var zadania: [(SekcjaTodo, ZadanieTodo)] {
        let moje = Set(widoki.map(\.v))
        return dane.todo.flatMap { s in s.zadania.map { (s, $0) } }
            .filter { moje.contains($0.1.go["view"] as? String ?? "") || (dzial.id == "redakcja" && ($0.1.go["view"] as? String) == "editor") }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let w = wyrozniony {
                    if dzial.id == "wideo" {
                        KartaStudia(licznik: w.l) { panel.otworz(w.v, tytul: "Studio") }
                        OstatnieRolki(token: sesja.token, odswiezenie: "\(panel.studio)-\(odswiezenia)") { panel.otworz(w.v, tytul: "Studio") }
                    } else {
                        przyciskGlowny(w)
                    }
                }
                if !zadania.isEmpty {
                    NaglowekSekcji(tytul: "Do zrobienia")
                    ListaZadan(zadania: Array(zadania.prefix(5)))
                }
                if !narzedzia.isEmpty {
                    NaglowekSekcji(tytul: "Narzędzia")
                    LazyVGrid(columns: kol, spacing: 8) {
                        ForEach(narzedzia) { w in
                            Button { panel.otworz(w.v, tytul: Katalog.nazwa(w)) } label: { KafelNarzedzia(widok: w) }
                                .buttonStyle(StylKafla())
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Kolory.tlo)
        .navigationTitle(dzial.tytul)
        .navigationBarTitleDisplayMode(.large)
        .refreshable { odswiezenia += 1; await dane.odswiez(sesja, wymus: true) }
    }

    private func przyciskGlowny(_ w: WidokPanelu) -> some View {
        Button { panel.otworz(w.v, tytul: Katalog.nazwa(w)) } label: {
            Label(Katalog.nazwa(w), systemImage: Katalog.ikona(w.v))
                .font(.headline)
                .foregroundStyle(Kolory.naZlotym)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(Kolory.zloty, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(StylKafla())
    }

}

struct KafelNarzedzia: View {
    let widok: WidokPanelu
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                IkonaKwadrat(ikona: Katalog.ikona(widok.v), kolor: Katalog.kolor(widok.v))
                Spacer()
                if widok.l > 0 { Licznik(n: widok.l) }
            }
            Spacer(minLength: 10)
            Text(Katalog.nazwa(widok)).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .multilineTextAlignment(.leading).lineLimit(2).minimumScaleFactor(0.85)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
        .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct WierszNarzedzia: View {
    let widok: WidokPanelu
    var body: some View {
        HStack(spacing: 12) {
            IkonaKwadrat(ikona: Katalog.ikona(widok.v), kolor: Katalog.kolor(widok.v))
            VStack(alignment: .leading, spacing: 1) {
                Text(Katalog.nazwa(widok)).font(.body).foregroundStyle(.white)
                Text(Katalog.dzial(widok.g)?.tytul ?? "").font(.caption).foregroundStyle(Kolory.tekst2)
            }
            Spacer()
            if widok.l > 0 { Licznik(n: widok.l) }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.white.opacity(0.25))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

struct ListaZadan: View {
    @EnvironmentObject var panel: PanelModel
    let zadania: [(SekcjaTodo, ZadanieTodo)]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(zadania.enumerated()), id: \.offset) { i, p in
                Button { panel.otworzGo(p.1.go, tytul: p.0.tytul) } label: {
                    HStack(spacing: 12) {
                        IkonaKwadrat(ikona: Katalog.ikona(p.1.go["view"] as? String ?? ""), kolor: Katalog.kolor(p.1.go["view"] as? String ?? ""), rozmiar: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.1.tytul).font(.subheadline.weight(.medium)).foregroundStyle(.white).lineLimit(2)
                            Text([p.0.tytul, p.1.opis].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(Kolory.tekst2).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.white.opacity(0.25))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(StylKafla())
                if i < zadania.count - 1 { Divider().padding(.leading, 58) }
            }
        }
        .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Powiadomienia („Do zrobienia” z Pulpitu)

struct EkranPowiadomien: View {
    @EnvironmentObject var dane: DaneStartu
    @EnvironmentObject var panel: PanelModel
    @ObservedObject private var wiadomosci = WiadomosciModel.wspolny
    let sesja: Sesja

    /// „1 nieprzeczytana uwaga”, „3 nieprzeczytane uwagi”, „5 nieprzeczytanych uwag”.
    static func odmiana(_ n: Int, _ jeden: String, _ kilka: String, _ wiele: String) -> String {
        let j = n % 10, d = n % 100
        return "\(n) " + (n == 1 ? jeden : (2...4).contains(j) && !(12...14).contains(d) ? kilka : wiele)
    }

    private func wiersz(ikona: String, kolor: Color, tytul: String, opis: String?, ile: Int, pilne: Bool, akcja: @escaping () -> Void) -> some View {
        Button(action: akcja) {
            HStack(spacing: 12) {
                IkonaKwadrat(ikona: ikona, kolor: kolor, rozmiar: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tytul).font(.subheadline.weight(.medium)).foregroundStyle(.white).lineLimit(1)
                    if let opis { Text(opis).font(.caption).foregroundStyle(Kolory.tekst2).lineLimit(1) }
                }
                Spacer(minLength: 4)
                Text(ile > 99 ? "99+" : "\(ile)").font(.footnote.weight(.semibold)).foregroundStyle(pilne ? .white : Kolory.tekst2)
                    .padding(.horizontal, 8).frame(minWidth: 24, minHeight: 22)
                    .background(pilne ? Kolory.czerwony : Kolory.karta2, in: Capsule())
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(StylKafla())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !dane.bladTodo.isEmpty { Text(dane.bladTodo).font(.subheadline).foregroundStyle(Kolory.czerwony) }
                if !dane.schowane.isEmpty {
                    HStack(spacing: 12) {
                        Text(dane.schowane).font(.subheadline).foregroundStyle(.white)
                        Spacer(minLength: 0)
                        Button("Cofnij") { Task { await dane.sprawdzone(nil, sesja) } }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Kolory.zloty).frame(minHeight: 44)
                    }
                    .padding(.horizontal, 14)
                    .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                let noweOd = dane.noweOd(wiadomosci)
                if !noweOd.isEmpty {
                    NaglowekSekcji(tytul: "Wiadomości")
                    VStack(spacing: 0) {
                        ForEach(Array(noweOd.enumerated()), id: \.offset) { i, w in
                            wiersz(ikona: Katalog.ikona("wiadomosci"), kolor: Katalog.kolor("wiadomosci"), tytul: w.kto, opis: nil, ile: w.ile, pilne: true) {
                                if panel.wolno("wiadomosci") { WiadomosciModel.wspolny.pokaz(w.z) } else { panel.otworz("wiadomosci", tytul: "Wiadomości") }
                            }
                            .accessibilityLabel("\(w.kto), nowe wiadomości: \(w.ile)")
                            if i < noweOd.count - 1 { Divider().padding(.leading, 58) }
                        }
                    }
                    .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                if dane.dzUwagi > 0 {
                    NaglowekSekcji(tytul: "Uwagi dla redakcji")
                    wiersz(ikona: Katalog.ikona("uwagi"), kolor: Katalog.kolor("uwagi"),
                           tytul: Self.odmiana(dane.dzUwagi, "nieprzeczytana uwaga", "nieprzeczytane uwagi", "nieprzeczytanych uwag"),
                           opis: dane.dzUwagiWazne > 0 ? "w tym ważne: \(dane.dzUwagiWazne) · na Pulpicie" : "na Pulpicie",
                           ile: dane.dzUwagi, pilne: dane.dzUwagiWazne > 0) { panel.otworz("dashboard", tytul: "Pulpit") }
                    .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                if dane.todo.isEmpty && noweOd.isEmpty && dane.dzUwagi == 0 {
                    VStack(spacing: 10) {
                        Image(systemName: "checkmark.circle").font(.system(size: 44)).foregroundStyle(Kolory.zielony)
                        Text("Wszystko zrobione").font(.headline).foregroundStyle(.white)
                        Text("Gdy coś będzie czekało na Ciebie, pojawi się tutaj.")
                            .font(.subheadline).foregroundStyle(Kolory.tekst2).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
                }
                ForEach(dane.todo) { s in
                    NaglowekSekcji(tytul: s.tytul + (s.ile > s.zadania.count ? " (\(s.ile))" : ""))
                    ListaZadan(zadania: s.zadania.map { (s, $0) })
                    Button { Task { await dane.sprawdzone(s, sesja) } } label: {
                        Label(dane.zapisTodo == s.id ? "Zapisuję…" : "Sprawdzone wszystkie", systemImage: "checkmark").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(Przycisk(tlo: Kolory.karta2, kolor: .white))
                    .disabled(!dane.zapisTodo.isEmpty)
                    .accessibilityHint("Chowa tę kategorię z Twojej listy. Niczego nie akceptuje ani nie publikuje.")
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Kolory.tlo)
        .navigationTitle("Powiadomienia")
        .navigationBarTitleDisplayMode(.large)
        .refreshable { await dane.odswiez(sesja, wymus: true) }
    }
}

// MARK: - Skróty

struct EkranSkrotow: View {
    @EnvironmentObject var panel: PanelModel
    @EnvironmentObject var dane: DaneStartu
    let sesja: Sesja
    @State private var edycja = false
    private let kol = [GridItem(.flexible(), spacing: 13), GridItem(.flexible(), spacing: 13)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                let skroty = dane.skroty.compactMap { sesja.widok($0) }
                if skroty.isEmpty {
                    Text("Dodaj narzędzia, których używasz najczęściej — stukniesz je tu jednym palcem.")
                        .font(.subheadline).foregroundStyle(Kolory.tekst2).padding(.top, 8)
                }
                LazyVGrid(columns: kol, spacing: 8) {
                    ForEach(skroty) { w in
                        Button { panel.otworz(w.v, tytul: Katalog.nazwa(w)) } label: { KafelNarzedzia(widok: w) }
                            .buttonStyle(StylKafla())
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Kolory.tlo)
        .navigationTitle("Skróty")
        .navigationBarTitleDisplayMode(.large)
        .toolbar { Button("Edytuj") { edycja = true }.foregroundStyle(Kolory.zloty) }
        .sheet(isPresented: $edycja) { EdycjaSkrotow(sesja: sesja) }
    }
}

struct EdycjaSkrotow: View {
    @EnvironmentObject var dane: DaneStartu
    @Environment(\.dismiss) private var zamknij
    let sesja: Sesja

    var body: some View {
        NavigationStack {
            List {
                Section("Twoje skróty — przeciągnij, by zmienić kolejność") {
                    ForEach(dane.skroty, id: \.self) { v in
                        if let w = sesja.widok(v) { wiersz(w, wlaczony: true) }
                    }
                    .onMove { dane.przesunSkroty($0, $1) }
                }
                ForEach(Katalog.dzialy.filter { !sesja.widoki(dzialu: $0.id).isEmpty }) { d in
                    Section(d.tytul) {
                        ForEach(sesja.widoki(dzialu: d.id).filter { !dane.skroty.contains($0.v) }) { w in
                            wiersz(w, wlaczony: false)
                        }
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Edytuj skróty")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Gotowe") { zamknij() }.fontWeight(.semibold) }
        }
        .preferredColorScheme(.dark)
        .tint(Kolory.zloty)
    }

    private func wiersz(_ w: WidokPanelu, wlaczony: Bool) -> some View {
        HStack(spacing: 12) {
            Button { withAnimation { dane.przelaczSkrot(w.v) } } label: {
                Image(systemName: wlaczony ? "minus.circle.fill" : "plus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(wlaczony ? Kolory.czerwony : Kolory.zielony)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(wlaczony ? "Usuń ze skrótów" : "Dodaj do skrótów")
            IkonaKwadrat(ikona: Katalog.ikona(w.v), kolor: Katalog.kolor(w.v), rozmiar: 28)
            Text(Katalog.nazwa(w))
        }
    }
}

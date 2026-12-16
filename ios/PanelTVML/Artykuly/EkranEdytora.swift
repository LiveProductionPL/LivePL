// Ekran natywnego edytora (jak Edytor.kt). Pisanie: EdytorWidok.swift, dane i zapis: EdytorArtykuluModel.swift.
import PhotosUI
import SwiftUI

struct EkranEdytora: View {
    @EnvironmentObject var panel: PanelModel
    @ObservedObject var m: EdytorArtykuluModel
    /// Otwiera ten sam artykuł w edytorze panelu (AI, social media, tłumaczenia, uwagi).
    let doPanelu: ([String: Any]) -> Void
    @Environment(\.dismiss) private var wroc
    @Environment(\.scenePhase) private var faza
    @StateObject private var uchwyt = UchwytEdytora()
    @State private var szczegoly = false
    @State private var historia = false
    @State private var blok: BlokStaly?
    @State private var link = false
    @State private var adresLinku = ""
    @State private var jestLink = false
    @State private var publikacja = false
    @State private var pytajOWyjscie = false
    @State private var zamknijPo = false
    @State private var wskazowka = ""
    @State private var zdjecie: PhotosPickerItem?

    static let stany = ["draft": "Szkic", "pending": "Do akceptacji", "publish": "Na stronie", "future": "Zaplanowany", "private": "Prywatny"]

    // W trzech częściach, bo jednego tak długiego łańcucha kompilator Swifta nie rozgryza na czas.
    private var ekran: some View {
        NavigationStack {
            VStack(spacing: 0) {
                paski
                if m.gotowe {
                    TrescEdytora(m: m, uchwyt: uchwyt) { blok = $0 }
                    if !m.tylkoPodglad { pasekPisania }
                } else if m.blad.isEmpty { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) } else { Spacer() }
            }
            .background(Kolory.tlo)
            .navigationTitle(m.zajety ? "Zapisuję…" : m.zmienione ? "Niezapisane" : Self.stany[m.statusNaSerwerze] ?? "Artykuł")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { przyciski }
        }
        .tint(Kolory.zloty)
        .preferredColorScheme(.dark)
        .task {
            await m.wczytaj()
            #if DEBUG
            if PrzykladDoZrzutow.edytor {
                try? await Task.sleep(for: .seconds(4))
                var z = TrescProba.bledy()
                let bylo = PrzykladDoZrzutow.artykul["content"] as? String ?? ""
                if !Tresc.takieSame(m.html(), bylo) { z.append("pole tekstu zmienia artykuł: " + m.html()) }
                try? (z.isEmpty ? "TRESC-BEZ-ZMIAN" : z.joined(separator: "\n")).write(to: URL.documentsDirectory.appending(path: "edytor.txt"), atomically: true, encoding: .utf8)
            }
            #endif
        }
        .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(30)); await m.odswiezBlokade() } }
        .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(5)); m.zapiszKopie() } }
        .onChange(of: faza) { _, f in if f != .active { m.zapiszKopie() } }
        .onChange(of: panel.sesja?.token) { _, _ in if let s = panel.sesja { m.sesja = s } }
        .onChange(of: zdjecie) { _, p in if let p { zdjecie = nil; Task { await wstaw(p) } } }
        .onDisappear { Task { await m.zwolnij() } }
    }

    private var zArkuszami: some View {
        ekran
        .sheet(isPresented: $szczegoly) { SzczegolyArtykulu(m: m) }
        .sheet(isPresented: $historia) { HistoriaArtykulu(m: m) }
        .sheet(item: $blok) { b in OknoBloku(b: b, uchwyt: uchwyt) }
        .sheet(isPresented: $publikacja, onDismiss: poPublikacji) { OknoPublikacji(m: m) { publikacja = false; potwierdzona = true } }
        .sheet(isPresented: Binding(get: { !m.wymogi.isEmpty }, set: { if !$0 { m.wymogi = [] } })) {
            OknoWymogow(m: m, wymogi: m.wymogi) { a, r in zapisz(adnotacja: a, rodo: r) }
        }
    }

    var body: some View {
        zArkuszami
        .alert("Link", isPresented: $link) {
            TextField("Adres, na przykład tvml.pl", text: $adresLinku).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Wstaw") {
                if let t = Tresc.link(adresLinku) { uchwyt.widok?.aktywne?.ustawLink(t) } else { wskazowka = "To nie jest adres strony" }
            }
            if jestLink { Button("Usuń link", role: .destructive) { uchwyt.widok?.aktywne?.ustawLink(nil) } }
            Button("Anuluj", role: .cancel) {}
        }
        .alert("Zapisać zmiany?", isPresented: $pytajOWyjscie) {
            Button("Zapisz") { zamknijPo = true; chceZapisac() }.disabled(!m.moznaZapisac)
            Button("Odrzuć zmiany", role: .destructive) { m.zmienione = false; m.usunKopie(); wroc() }
            Button("Wróć", role: .cancel) {}
        } message: { Text("Masz niezapisane zmiany w tym artykule.") }
        .alert("Ktoś zapisał zmiany", isPresented: Binding(get: { !m.konflikt.isEmpty }, set: { if !$0 { m.konflikt = "" } })) {
            Button("Nadpisz") { zapisz(nadpisz: true) }
            Button("Anuluj", role: .cancel) { zamknijPo = false }
        } message: {
            Text("W międzyczasie artykuł zapisał(a): \(m.konflikt). Możesz nadpisać tamte zmiany swoimi. Poprzednia wersja zostanie w historii.")
        }
        .alert("Niezapisany tekst", isPresented: Binding(get: { m.kopia != nil }, set: { _ in })) {
            Button("Przywróć") { m.uzyjKopii() }
            Button("Usuń ją", role: .destructive) { m.usunKopie() }
        } message: { Text("Na tym telefonie została wersja, która nie trafiła do panelu. Przywrócić ją?") }
    }

    // MARK: - Góra

    @ToolbarContentBuilder private var przyciski: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Zamknij") { schowajKlawiature(); if m.zmienione { pytajOWyjscie = true } else { wroc() } }.disabled(m.zajety)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Zapisz") { chceZapisac() }.disabled(!m.moznaZapisac)
            Menu {
                if m.statusNaSerwerze != "publish" {
                    if m.mozePublikowac {
                        Button { m.status = "publish"; chceZapisac() } label: { Label("Opublikuj", systemImage: "paperplane") }.disabled(!m.moznaZapisac)
                    } else if m.statusNaSerwerze != "pending" {
                        Button { m.status = "pending"; chceZapisac() } label: { Label("Wyślij do akceptacji", systemImage: "paperplane") }.disabled(!m.moznaZapisac)
                    }
                }
                Button { szczegoly = true } label: { Label("Szczegóły artykułu", systemImage: "slider.horizontal.3") }
                if m.postId > 0 {
                    Button { historia = true } label: { Label("Wcześniejsze wersje", systemImage: "clock.arrow.circlepath") }
                    if m.statusNaSerwerze == "publish", m.adres.hasPrefix("https://"), let u = URL(string: m.adres) {
                        Link(destination: u) { Label("Zobacz na stronie", systemImage: "safari") }
                    }
                    Button {
                        if m.zmienione { wskazowka = "Najpierw zapisz zmiany" }
                        else { doPanelu(["view": "editor", "postId": m.postId, "status": m.statusNaSerwerze, "web": true]) }
                    } label: { Label("Więcej w panelu (AI, social)", systemImage: "ellipsis.rectangle") }
                }
            } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("Więcej").disabled(!m.gotowe)
        }
    }

    @ViewBuilder private var paski: some View {
        if m.tylkoPodglad {
            pasek(m.przejete ? "\(m.edytujeInny): edycja przejęta. Twój tekst jest nadal tutaj." : "\(m.edytujeInny) edytuje teraz ten artykuł.", "Przejmij") { Task { await m.przejmij() } }
        }
        if !m.blad.isEmpty {
            pasek(m.blad, m.gotowe ? "OK" : "Ponów") { m.blad = ""; if !m.gotowe { Task { await m.wczytaj() } } }
        }
        if !m.komunikat.isEmpty { pasek(m.komunikat, "OK") { m.komunikat = "" } }
        if !wskazowka.isEmpty {
            pasek(wskazowka, "") {}
                .task(id: wskazowka) { try? await Task.sleep(for: .seconds(3)); if !Task.isCancelled, wskazowka != Self.wgrywam { wskazowka = "" } }
        }
    }

    private func pasek(_ t: String, _ akcja: String, _ co: @escaping () -> Void) -> some View {
        HStack {
            Text(t).font(.subheadline).foregroundStyle(.white)
            Spacer()
            if !akcja.isEmpty { Button(akcja, action: co).font(.subheadline.weight(.semibold)).frame(minHeight: 32) }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 16).padding(.vertical, 4)
    }

    // MARK: - Pasek pisania

    private var pasekPisania: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                guzik("Pogrubienie", "bold") { naPolu { $0.przelacz("<strong>", ["strong", "b"]) } }
                guzik("Kursywa", "italic") { naPolu { $0.przelacz("<em>", ["em", "i"]) } }
                guzik("Link", "link") {
                    naPolu { p in
                        let l = p.link()
                        guard l != nil || p.selectedRange.length > 0 else { wskazowka = "Najpierw zaznacz tekst"; return }
                        jestLink = l != nil
                        adresLinku = l.map { Tresc.adresLinku($0.0) } ?? ""
                        link = true
                    }
                }
                PhotosPicker(selection: $zdjecie, matching: .images) { Image(systemName: "photo").frame(width: 46, height: 48) }.accessibilityLabel("Wstaw zdjęcie")
                guzik("Śródtytuł", "textformat.size") { rodzaj("<h2>") }
                guzik("Lista z punktami", "list.bullet") { rodzaj("<ul><li>") }
                guzik("Lista numerowana", "list.number") { rodzaj("<ol><li>") }
                guzik("Cytat", "text.quote") { rodzaj("<blockquote>") }
                guzik("Szczegóły artykułu", "slider.horizontal.3") { szczegoly = true }
                guzik("Schowaj klawiaturę", "keyboard.chevron.compact.down") { schowajKlawiature() }
            }
            .padding(.horizontal, 8)
        }
        .foregroundStyle(.white)
        .background(Kolory.karta)
    }

    private func guzik(_ nazwa: String, _ ikona: String, _ co: @escaping () -> Void) -> some View {
        Button(action: co) { Image(systemName: ikona).frame(width: 46, height: 48).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(nazwa)
    }

    private func naPolu(_ co: (PoleTresci) -> Void) {
        if let p = uchwyt.widok?.aktywne { co(p) } else { wskazowka = "Najpierw stuknij w tekst" }
    }

    private func rodzaj(_ o: String) {
        naPolu { if !$0.ustawRodzaj(o) { wskazowka = "Najpierw napisz ten wiersz, potem zmień jego wygląd" } }
    }

    private func schowajKlawiature() { uchwyt.widok?.endEditing(true) }

    // MARK: - Zapis i zdjęcie

    @State private var potwierdzona = false

    private func chceZapisac() {
        schowajKlawiature()
        if m.pierwszaPublikacja { potwierdzona = false; publikacja = true } else { zapisz() }
    }

    /// Zapis dopiero po schowaniu arkusza, żeby okno z brakami miało gdzie się pokazać.
    private func poPublikacji() {
        if potwierdzona { potwierdzona = false; zapisz() } else { m.status = m.statusNaSerwerze; zamknijPo = false }
    }

    private func zapisz(nadpisz: Bool = false, adnotacja: String = "", rodo: Bool = false) {
        Task {
            if await m.zapisz(nadpisz: nadpisz, adnotacja: adnotacja, rodo: rodo), zamknijPo, !m.zmienione { wroc() }
            if !m.blad.isEmpty { zamknijPo = false }
        }
    }

    private static let wgrywam = "Wgrywam zdjęcie…"

    private func wstaw(_ p: PhotosPickerItem) async {
        wskazowka = Self.wgrywam
        defer { wskazowka = "" }
        guard let d = try? await p.loadTransferable(type: Data.self), let z = UIImage(data: d) else { m.blad = "Nie udało się wczytać zdjęcia."; return }
        guard let a = await m.wgraj(z) else { return }
        m.dodajZdjecie(a)
        uchwyt.widok?.wstawZdjecie(a)
    }
}

// MARK: - Okna

private struct OknoBloku: View {
    let b: BlokStaly
    let uchwyt: UchwytEdytora
    @Environment(\.dismiss) private var wroc
    @State private var opis = ""

    var body: some View {
        let zdjecie = Tresc.zdjecia(b.raw).count == 1
        NavigationStack {
            Form {
                if zdjecie { Section("Opis zdjęcia dla osób niewidomych") { TextField("Co widać na zdjęciu", text: $opis, axis: .vertical) } }
                else { Text(Tresc.opisStalego(b.raw)).foregroundStyle(Kolory.tekst2) }
                Section {
                    Button("Przesuń wyżej") { uchwyt.widok?.przesun(b, wGore: true) }
                    Button("Przesuń niżej") { uchwyt.widok?.przesun(b, wGore: false) }
                    Button("Usuń z artykułu", role: .destructive) { wroc(); uchwyt.widok?.usun(b) }
                }
            }
            .navigationTitle(zdjecie ? "Zdjęcie" : "Element artykułu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Gotowe") { if zdjecie, opis != Tresc.opisZdjecia(b.raw) { uchwyt.widok?.opisZdjecia(b, opis) }; wroc() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .tint(Kolory.zloty).preferredColorScheme(.dark)
        .onAppear { opis = Tresc.opisZdjecia(b.raw) }
    }
}

private struct OknoPublikacji: View {
    @ObservedObject var m: EdytorArtykuluModel
    let opublikuj: () -> Void
    @Environment(\.dismiss) private var wroc

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(m.tytul).font(.headline)
                    Text((m.kategoria.isEmpty ? "Bez kategorii" : m.kategoria) + (m.glowne.isEmpty ? " · bez zdjęcia głównego" : "")).foregroundStyle(Kolory.tekst2)
                }
                Section {
                    Toggle("Wyślij powiadomienie do aplikacji", isOn: $m.push)
                    if m.push, m.administrator { Toggle("Jako pilne", isOn: $m.pilne) }
                    Toggle("Bez automatycznych postów w social mediach", isOn: $m.bezSocial)
                }
            }
            .navigationTitle("Opublikować na tvml.pl?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { wroc() } }
                ToolbarItem(placement: .confirmationAction) { Button("Opublikuj", action: opublikuj) }
            }
        }
        .presentationDetents([.medium, .large])
        .tint(Kolory.zloty).preferredColorScheme(.dark)
    }
}

private struct OknoWymogow: View {
    @ObservedObject var m: EdytorArtykuluModel
    let wymogi: [WymogArtykulu]
    let zapisz: (String, Bool) -> Void
    @Environment(\.dismiss) private var wroc
    @State private var potwierdzone: Set<Int> = []
    @State private var adnotacja = ""

    /// Te same cztery punkty co w panelu (wymogi.php, rodoItems).
    private static let punkty = ["Bez pełnych nazwisk osób prywatnych (np. Jan K.)", "Bez numerów rejestracyjnych, tablice na zdjęciach zamazane",
                                 "Bez wizerunku i danych osób nieletnich", "Bez adresów prywatnych i innych danych pozwalających wskazać osobę"]
    private var rodo: Bool { wymogi.contains { $0.id == "rodo" } }
    private var inne: [WymogArtykulu] { wymogi.filter { $0.id != "rodo" } }
    private var rodoOk: Bool { !rodo || potwierdzone.count == Self.punkty.count }
    /// Bez spełnienia wymogów dalej idzie tylko kierownik, z adnotacją.
    private var mozna: Bool { (rodoOk && inne.isEmpty) || (m.moznaPominac && adnotacja.trimmingCharacters(in: .whitespaces).count >= 5) }

    var body: some View {
        NavigationStack {
            Form {
                if !inne.isEmpty {
                    Section {
                        ForEach(inne) { w in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(w.nazwa).font(.subheadline.weight(.semibold))
                                if !w.opis.isEmpty { Text(w.opis).font(.footnote).foregroundStyle(Kolory.tekst2) }
                            }
                        }
                    }
                }
                if rodo {
                    Section("Potwierdź ochronę danych") {
                        ForEach(Self.punkty.indices, id: \.self) { i in
                            Toggle(Self.punkty[i], isOn: Binding(get: { potwierdzone.contains(i) }, set: { if $0 { potwierdzone.insert(i) } else { potwierdzone.remove(i) } }))
                        }
                    }
                }
                if m.moznaPominac, !inne.isEmpty { Section("Adnotacja, dlaczego mimo to zapisać") { TextField("Krótkie uzasadnienie", text: $adnotacja, axis: .vertical) } }
            }
            .navigationTitle("Czego jeszcze brakuje")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Popraw tekst") { wroc() } }
                ToolbarItem(placement: .confirmationAction) { Button("Zapisz") { let r = rodo && rodoOk; wroc(); zapisz(adnotacja, r) }.disabled(!mozna) }
            }
        }
        .tint(Kolory.zloty).preferredColorScheme(.dark)
    }
}

// MARK: - Szczegóły

private struct SzczegolyArtykulu: View {
    @ObservedObject var m: EdytorArtykuluModel
    @Environment(\.dismiss) private var wroc
    @State private var tag = ""
    @State private var podpowiedzi: [String] = []
    @State private var wybrane: PhotosPickerItem?
    @State private var wgrywa = false

    private var stany: [PozycjaListy] {
        var s = ["draft", "pending"]
        if m.mozePublikowac || m.statusNaSerwerze == "publish" { s.append("publish") }
        for x in [m.statusNaSerwerze, m.status] where !s.contains(x) { s.append(x) }
        return s.map { PozycjaListy(id: $0, nazwa: EkranEdytora.stany[$0] ?? $0) }
    }

    /// Zmiana przez redaktora (a nie wczytanie) oznacza artykuł jako niezapisany.
    private func pole(_ k: ReferenceWritableKeyPath<EdytorArtykuluModel, String>) -> Binding<String> {
        Binding(get: { m[keyPath: k] }, set: { if $0 != m[keyPath: k] { m[keyPath: k] = $0; m.zmienione = true } })
    }

    var body: some View {
        NavigationStack {
            Form {
                if !m.blad.isEmpty { Text(m.blad).foregroundStyle(Kolory.czerwony) }
                Section("Zdjęcie główne") {
                    if let u = Sprawa.adresObrazu(m.glowne) {
                        Color.clear.frame(height: 190)
                            .overlay { AsyncImage(url: u) { $0.resizable().scaledToFill() } placeholder: { Kolory.karta2 } }
                            .clipped().listRowInsets(EdgeInsets()).accessibilityLabel("Zdjęcie główne")
                    }
                    if wgrywa { HStack { ProgressView(); Text("Wgrywam zdjęcie…") } } else {
                        PhotosPicker(m.glowne.isEmpty ? "Dodaj zdjęcie główne" : "Zmień zdjęcie główne", selection: $wybrane, matching: .images)
                        if !m.glowne.isEmpty { Button("Usuń zdjęcie główne", role: .destructive) { m.glowne = ""; m.zmienione = true } }
                    }
                    TextField("Źródło zdjęcia", text: pole(\.zrodloZdjecia))
                }
                Section {
                    Picker("Kategoria", selection: pole(\.kategoria)) {
                        if !m.kategorie.contains(where: { $0.id == m.kategoria }) { Text(m.kategoria.isEmpty ? "Wybierz" : m.kategoria).tag(m.kategoria) }
                        ForEach(m.kategorie) { Text($0.nazwa).tag($0.id) }
                    }
                    // Autora zmienia kierownik; serwer i tak to sprawdza.
                    if m.kierownik || m.administrator {
                        Picker("Autor", selection: pole(\.autor)) {
                            if !m.autorzy.contains(where: { $0.id == m.autor }) { Text(nazwaAutora).tag(m.autor) }
                            ForEach(m.autorzy) { Text($0.nazwa).tag($0.id) }
                        }
                    } else { LabeledContent("Autor", value: nazwaAutora) }
                    Picker("Stan", selection: pole(\.status)) { ForEach(stany) { Text($0.nazwa).tag($0.id) } }
                }
                .pickerStyle(.menu)
                Section("Tagi") {
                    ForEach(m.tagi, id: \.self) { t in
                        HStack { Text(t); Spacer(); Button("Usuń") { m.tagi.removeAll { $0 == t }; m.zmienione = true }.buttonStyle(.borderless) }
                    }
                    HStack {
                        TextField("Nowy tag", text: $tag).onSubmit { dodaj(tag) }
                        Button("Dodaj") { dodaj(tag) }.buttonStyle(.borderless).disabled(tag.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    ForEach(podpowiedzi, id: \.self) { t in Button(t) { dodaj(t) } }
                }
                Section { Text("Zmiany trafią do panelu po stuknięciu „Zapisz”.").font(.footnote).foregroundStyle(Kolory.tekst2) }.listRowBackground(Color.clear)
            }
            .disabled(m.tylkoPodglad)
            .navigationTitle("Szczegóły artykułu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gotowe") { wroc() } } }
        }
        .tint(Kolory.zloty).preferredColorScheme(.dark)
        .task(id: tag) {
            let q = tag.trimmingCharacters(in: .whitespaces)
            guard q.count > 1 else { podpowiedzi = []; return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let p = await m.podpowiedzi(q)
            if !Task.isCancelled { podpowiedzi = p }
        }
        .onChange(of: wybrane) { _, p in
            guard let p else { return }
            wybrane = nil
            Task {
                wgrywa = true
                defer { wgrywa = false }
                guard let d = try? await p.loadTransferable(type: Data.self), let z = UIImage(data: d) else { m.blad = "Nie udało się wczytać zdjęcia."; return }
                if let a = await m.wgraj(z) { m.glowne = a; m.zmienione = true }
            }
        }
    }

    private var nazwaAutora: String { !m.autorNazwa.isEmpty ? m.autorNazwa : m.autor.isEmpty ? m.sesja.imie : m.autor }

    private func dodaj(_ t: String) {
        for n in t.components(separatedBy: ",").map({ $0.trimmingCharacters(in: .whitespaces) })
        where !n.isEmpty && !m.tagi.contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) {
            m.tagi.append(n)
            m.zmienione = true
        }
        tag = ""
    }
}

private struct HistoriaArtykulu: View {
    @ObservedObject var m: EdytorArtykuluModel
    @Environment(\.dismiss) private var wroc
    @State private var lista: [WersjaArtykulu]?
    @State private var blad = ""
    @State private var wybrana: WersjaArtykulu?

    var body: some View {
        NavigationStack {
            List {
                if let lista {
                    if lista.isEmpty { Text("Nie ma wcześniejszych wersji").foregroundStyle(Kolory.tekst2) }
                    ForEach(lista) { w in
                        Button { wybrana = w } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(w.kiedy).foregroundStyle(.white)
                                Text([w.kto, w.rodzaj].filter { !$0.isEmpty }.joined(separator: " · ")).font(.footnote).foregroundStyle(Kolory.tekst2)
                            }
                        }
                        .disabled(m.tylkoPodglad)
                    }
                } else if blad.isEmpty { ProgressView() } else { Text(blad) }
            }
            .navigationTitle("Wcześniejsze wersje")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gotowe") { wroc() } } }
        }
        .tint(Kolory.zloty).preferredColorScheme(.dark)
        .task { do { lista = try await m.wersje() } catch { if !PanelApi.przerwane(error) { blad = PanelApi.opis(error) } } }
        .alert("Wczytać tę wersję?", isPresented: Binding(get: { wybrana != nil }, set: { if !$0 { wybrana = nil } }), presenting: wybrana) { w in
            Button("Wczytaj") { Task { await m.przywroc(w); wroc() } }
            Button("Anuluj", role: .cancel) {}
        } message: { w in
            Text("Tekst w edytorze zmieni się na wersję: \(w.kiedy). Na stronie nic się nie zmieni, dopóki nie zapiszesz.")
        }
    }
}

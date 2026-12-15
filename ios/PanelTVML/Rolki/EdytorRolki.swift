// Natywne Studio Rolek — ekran montażu: podgląd na górze, oś czasu przewijana palcem (głowica na środku, jak w
// aplikacjach do rolek), pasek narzędzi na dole zależny od zaznaczenia. Szczypnięcie osi = przybliżenie.
import AVKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct EdytorRolki: View {
    @StateObject private var m: EdytorModel
    let zamknij: () -> Void
    let wPrzegladarce: () -> Void
    @State private var edytujNapis = false
    @State private var wybor: [PhotosPickerItem] = []
    @State private var pokazWybor = false
    @State private var suwak: Suwak?
    @State private var galeria = false
    @State private var arkusz: Arkusz?
    @State private var lektor = false
    @State private var plikDzwieku = false
    @State private var poprawa: Zaznaczenie?

    enum Suwak: String, Identifiable { case tempo, glos, muzyka, glosWszystkie, dzwiek; var id: String { rawValue } }

    /// Nowa rolka AI z panelu — od razu montaż AI.
    var odAI = false

    init(id: String, token: String, odAI: Bool = false, zamknij: @escaping () -> Void, wPrzegladarce: @escaping () -> Void) {
        _m = StateObject(wrappedValue: EdytorModel(id: id, token: token))
        self.odAI = odAI
        self.zamknij = zamknij
        self.wPrzegladarce = wPrzegladarce
    }

    var body: some View {
        VStack(spacing: 0) {
            gora
            ekran
            sterowanie
            OsCzasu(m: m)
                .frame(height: min(250, m.ukladOsi.wysokosc))
            pasek
        }
        .background(Color(red: 0.05, green: 0.06, blue: 0.08).ignoresSafeArea())
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .task { await m.wczytaj(); if odAI { arkusz = .ai } }
        .photosPicker(isPresented: $pokazWybor, selection: $wybor, maxSelectionCount: 10, matching: .any(of: [.videos, .images]))
        .onChange(of: wybor) { _, nowe in
            let lista = nowe
            wybor = []
            Task { for el in lista { await dodaj(el) } }
        }
        .sheet(isPresented: $edytujNapis) { EdycjaNapisu(m: m).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $galeria) { GaleriaMuzyki(m: m).presentationDetents([.medium, .large]) }
        .sheet(item: $arkusz) { a in
            switch a {
            case .filtr(let i): ArkuszFiltra(m: m, i: i).presentationDetents([.medium, .large])
            case .przejscie(let i): ArkuszPrzejscia(m: m, i: i).presentationDetents([.medium, .large])
            case .kadr(let i): ArkuszKadru(m: m, i: i).presentationDetents([.height(330), .medium])
            case .ai: MontazAI(m: m).presentationDetents([.large])
            case .szablony: ArkuszSzablonow(m: m).presentationDetents([.medium, .large])
            case .oprawa: ArkuszOprawy(m: m).presentationDetents([.medium, .large])
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .pokazPrzejscie)) { n in
            if let i = n.object as? Int { arkusz = .przejscie(i) }
        }
        .sheet(item: $suwak) { s in ArkuszSuwaka(m: m, rodzaj: s).presentationDetents([.height(s == .glos ? 270 : 220)]) }
        .sheet(isPresented: $lektor) { NagrywanieLektora(m: m).presentationDetents([.height(380)]).interactiveDismissDisabled() }
        .fileImporter(isPresented: $plikDzwieku, allowedContentTypes: [.audio]) { wynik in
            guard case .success(let url) = wynik else { return }
            let dostep = url.startAccessingSecurityScopedResource()
            defer { if dostep { url.stopAccessingSecurityScopedResource() } }
            let cel = FileManager.default.temporaryDirectory.appendingPathComponent("dzwiek-\(UUID().uuidString).\(url.pathExtension.isEmpty ? "m4a" : url.pathExtension)")
            guard (try? FileManager.default.copyItem(at: url, to: cel)) != nil else { m.blad = "Nie udało się otworzyć pliku."; return }
            let t = m.czas
            Task { await m.dodajDzwiek(plik: cel, at: t, typ: "muzyka", nazwa: url.deletingPathExtension().lastPathComponent) }
        }
        .confirmationDialog("Popraw dźwięk", isPresented: Binding(get: { poprawa != nil }, set: { if !$0 { poprawa = nil } }), titleVisibility: .visible) {
            ForEach([("ai", "Mowa AI — usuń wszystko poza głosem"), ("wiatr", "Wiatr i podmuchy"), ("szum", "Szum i buczenie"), ("brak", "Bez poprawy")], id: \.0) { c in
                Button(c.1) {
                    switch poprawa {
                    case .klip(let i)?: m.zmien { $0.klipy[i].czysc = c.0 }
                    case .dzwiek(let i)?: m.zmien { $0.dzwieki[i].czysc = c.0 }
                    default: break
                    }
                    if c.0 != "brak" { m.pokaz("Poprawa dźwięku będzie słychać w gotowym filmie.") }
                    poprawa = nil
                }
            }
        } message: { Text("Serwer oczyści dźwięk przy tworzeniu filmu.") }
        .alert("Studio", isPresented: Binding(get: { m.blad != nil }, set: { if !$0 { m.blad = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(m.blad ?? "") }
        .alert("Niedokończone pliki", isPresented: Binding(get: { !m.niedokonczone.isEmpty && m.blad == nil && !m.laduje },
                                                          set: { _ in })) {
            Button("Usuń je", role: .destructive) { Task { await m.usunNiedokonczone() } }
            Button("Zostaw") { m.niedokonczone = [] }
        } message: {
            Text("Wysyłka \(m.niedokonczone.count == 1 ? "jednego pliku" : "\(m.niedokonczone.count) plików") się nie dokończyła. Dopóki są w rolce, film się nie złoży. Usunąć je? Potem dodaj je jeszcze raz.")
        }
        .overlay(alignment: .bottom) {
            if let k = m.komunikat {
                Text(k).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.black.opacity(0.85), in: Capsule())
                    .padding(.bottom, 84).padding(.horizontal, 20)
                    .transition(.opacity).allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: m.komunikat)
        .statusBarHidden(false)
    }

    // MARK: górny pasek

    private var gora: some View {
        HStack(spacing: 12) {
            Button {
                Task { await m.zamykam(); zamknij() }
            } label: { Image(systemName: "xmark").font(.title3.weight(.semibold)) }
            VStack(alignment: .leading, spacing: 1) {
                Text(m.tytul).font(.headline).lineLimit(1)
                Text(m.zapis).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                Picker("Format", selection: Binding(get: { m.projekt.format }, set: { f in m.zmien { $0.format = f } })) {
                    ForEach(Slowniki.format, id: \.self) { Text($0.replacingOccurrences(of: "x", with: ":")) }
                }
                Toggle("Logo TVML", isOn: Binding(get: { m.projekt.logo }, set: { v in m.zmien { $0.logo = v } }))
                Toggle("Plansza końcowa", isOn: Binding(get: { m.projekt.koniec.on }, set: { v in m.zmien { $0.koniec.on = v } }))
            } label: { Image(systemName: "ellipsis.circle").font(.title3) }
            Button {
                Task { await m.renderuj() }
            } label: {
                Label("Utwórz film", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color(red: 0.96, green: 0.65, blue: 0.14), in: Capsule())
                    .foregroundStyle(.black)
            }
            .disabled(m.projekt.klipy.isEmpty || !m.wysylanie.isEmpty || m.render?.stan == "kolejka" || m.render?.stan == "render")
        }
        .padding(.horizontal, 14)
        .frame(height: 54)
    }

    // MARK: podgląd

    private var ekran: some View {
        GeometryReader { g in
            let R = m.projekt.rozmiar
            let s = min(g.size.width / R.width, g.size.height / R.height)
            ZStack {
                Color.black
                VideoPlayerView(gracz: m.gracz)
                // Oprawa — ta sama grafika co w filmie, na czas klipów (bez planszy końcowej).
                if let o = m.oprawaObraz, let ost = m.projekt.klipy.indices.last,
                   m.czas < m.projekt.poczatki[ost] + m.projekt.klipy[ost].dlugosc {
                    Image(uiImage: o).resizable().frame(width: R.width * s, height: R.height * s).allowsHitTesting(false)
                }
                // Plansza tytułowa na początku (jak w gotowym filmie: przyciemnienie, tytuł na 44% wysokości, tabliczka pod nim).
                if m.projekt.intro.on, m.czas < 3.0, !(m.projekt.intro.tytul.isEmpty && m.projekt.intro.pod.isEmpty) {
                    let fr = CGSize(width: R.width * s, height: R.height * s)
                    let ak = Szablony.szablony.first { $0.id == m.projekt.szablon }?.akcent ?? "#d4af37"
                    ZStack {
                        Color.black.opacity(0.44)
                        if !m.projekt.intro.tytul.isEmpty {
                            NapisPodglad(n: Napis(styl: "tytul", t: m.projekt.intro.tytul, x: 0.5, y: 0.44), skala: s, ramka: fr, czas: 0, akcent: ak)
                                .allowsHitTesting(false)
                        }
                        if !m.projekt.intro.pod.isEmpty {
                            NapisPodglad(n: Napis(styl: "tabliczka", t: m.projekt.intro.pod, x: 0.5, y: 0.44 + 150 * s / max(1, fr.height)), skala: s, ramka: fr, czas: 0, akcent: ak)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(width: fr.width, height: fr.height)
                    .allowsHitTesting(false)
                }
                ForEach(Array(m.projekt.napisy.enumerated()), id: \.element.id) { i, n in
                    if m.czas >= n.od && m.czas <= n.koniec {
                        // Stuknięcie: zaznacz napis, drugie stuknięcie — edycja. Palcem: przesuń w dowolne miejsce.
                        NapisPodglad(n: n, skala: s, ramka: CGSize(width: R.width * s, height: R.height * s), czas: m.czas,
                                     akcent: Szablony.szablony.first { $0.id == m.projekt.szablon }?.akcent ?? "#d4af37", zaznaczony: m.zaznaczenie == .napis(i),
                                     dotknij: {
                                         m.pauza()
                                         if m.zaznaczenie == .napis(i) { edytujNapis = true } else { m.zaznaczenie = .napis(i) }
                                     },
                                     przeciagnij: { p in
                                         m.pauza()
                                         m.zaznaczenie = .napis(i)
                                         guard m.projekt.napisy.indices.contains(i) else { return }
                                         let belka = m.projekt.napisy[i].styl == "belka"
                                         var x = min(0.98, max(0.02, p.x)), y = min(0.96, max(0.04, p.y))
                                         if !belka && abs(x - 0.5) < 0.025 { x = 0.5 }   // przyciąga do środka
                                         x = (x * 1000).rounded() / 1000; y = (y * 1000).rounded() / 1000
                                         m.zmien(scal: "xy\(i)") { $0.napisy[i].x = x; $0.napisy[i].y = y }
                                     })
                    }
                }
                if m.projekt.klipy.isEmpty && !m.laduje {
                    VStack(spacing: 10) {
                        Image(systemName: "film.stack").font(.largeTitle)
                        Text("Dodaj nagrania z telefonu").font(.headline)
                        Button("Dodaj nagrania") { pokazWybor = true }.buttonStyle(.borderedProminent)
                    }
                }
                if let r = m.render { RenderNakladka(r: r) { m.render = nil } }
                if m.laduje { ProgressView().controlSize(.large) }
            }
            .frame(width: R.width * s, height: R.height * s)
            .coordinateSpace(name: "ekran")
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { m.graj() }
        }
        .padding(.vertical, 6)
    }

    private var sterowanie: some View {
        HStack {
            Text("\(czas(m.czas)) / \(czas(m.projekt.calosc))")
                .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            Spacer()
            Button { m.graj() } label: {
                Image(systemName: m.gra ? "pause.fill" : "play.fill")
                    .font(.title3).frame(width: 46, height: 46)
                    .background(.white, in: Circle()).foregroundStyle(.black)
            }
            Spacer()
            Button { m.cofnij() } label: { Image(systemName: "arrow.uturn.backward") }.disabled(!m.mozeCofnac)
            Button { m.ponow() } label: { Image(systemName: "arrow.uturn.forward") }.disabled(!m.mozePonowic).padding(.leading, 14)
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
    }

    // MARK: pasek narzędzi

    private var pasek: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                if m.zaznaczenie != nil {
                    Narzedzie("Wróć", "chevron.left") { m.zaznaczenie = nil }
                    Divider().frame(height: 36)
                }
                switch m.zaznaczenie {
                case .klip(let i)?:
                    let obraz = m.projekt.klipy.indices.contains(i) && m.czyObraz(m.projekt.klipy[i])
                    Narzedzie("Podziel", "scissors") { m.podziel() }
                    if !obraz {
                        Narzedzie("Prędkość", "speedometer") { suwak = .tempo }
                        Narzedzie("Głośność", "speaker.wave.2") { suwak = .glos }
                        let cz = m.projekt.klipy.indices.contains(i) ? m.projekt.klipy[i].czysc : "brak"
                        Narzedzie(cz == "brak" ? "Popraw dźwięk" : "Dźwięk ✓", "waveform.badge.magnifyingglass") { poprawa = .klip(i) }
                    }
                    Narzedzie("Filtr", "camera.filters") { arkusz = .filtr(i) }
                    if i + 1 < m.projekt.klipy.count { Narzedzie("Przejście", "square.on.square") { arkusz = .przejscie(i) } }
                    Narzedzie("Kadr", "crop") { arkusz = .kadr(i) }
                    Narzedzie("Lustro", "arrow.left.and.right.righttriangle.left.righttriangle.right") { m.zmien { $0.klipy[i].lustro.toggle() } }
                    Narzedzie("W lewo", "arrow.left") { m.przesun(-1) }
                    Narzedzie("W prawo", "arrow.right") { m.przesun(1) }
                    Narzedzie("Duplikuj", "plus.square.on.square") { m.duplikuj() }
                    if !obraz, m.projekt.klipy.indices.contains(i) {
                        let mid = m.projekt.klipy[i].m
                        Narzedzie(m.naprawiane.contains(mid) ? "Naprawiam…" : "Napraw", "bandage") { Task { await m.napraw(i) } }
                    }
                    Narzedzie("Usuń", "trash", kolor: .red) { m.usun() }
                case .napis?:
                    Narzedzie("Edytuj", "character.cursor.ibeam") { edytujNapis = true }
                    Narzedzie("Duplikuj", "plus.square.on.square") { m.duplikuj() }
                    Narzedzie("Usuń", "trash", kolor: .red) { m.usun() }
                case .muzyka?:
                    Narzedzie("Głośność", "speaker.wave.2") { suwak = .muzyka }
                    Narzedzie("Usuń", "trash", kolor: .red) { m.usun() }
                case .dzwiek(let i)?:
                    Narzedzie("Głośność", "speaker.wave.2") { suwak = .dzwiek }
                    let cz = m.projekt.dzwieki.indices.contains(i) ? m.projekt.dzwieki[i].czysc : "brak"
                    Narzedzie(cz == "brak" ? "Popraw dźwięk" : "Dźwięk ✓", "waveform.badge.magnifyingglass") { poprawa = .dzwiek(i) }
                    Narzedzie("Do głowicy", "arrow.right.to.line") { let t = m.czas; m.zmien { $0.dzwieki[i].at = t } }
                    Narzedzie("Duplikuj", "plus.square.on.square") { m.duplikuj() }
                    Narzedzie("Usuń", "trash", kolor: .red) { m.usun() }
                case nil:
                    Narzedzie("Montaż AI", "sparkles", kolor: .purple) { m.pauza(); arkusz = .ai }
                    Narzedzie("Dodaj", "plus.rectangle.on.rectangle") { pokazWybor = true }
                    Narzedzie("Tekst", "textformat") { m.dodajNapis(); edytujNapis = true }
                    Narzedzie("Belka", "person.text.rectangle") {
                        m.dodajNapis()
                        if let i = m.zaznaczonyNapis {
                            m.zmien { $0.napisy[i].styl = "belka"; $0.napisy[i].anim = "wjazd"; $0.napisy[i].poz = "dol"; $0.napisy[i].t = "Imię Nazwisko\nfunkcja" }
                        }
                        edytujNapis = true
                    }
                    Narzedzie("Belka TVML", "rectangle.bottomhalf.inset.filled") {
                        m.dodajNapis()
                        if let i = m.zaznaczonyNapis {
                            m.zmien { $0.napisy[i].styl = "belka_tvml"; $0.napisy[i].anim = "zanik"; $0.napisy[i].poz = "dol"; $0.napisy[i].t = "Imię Nazwisko\nTelewizja TVML · reporter" }
                        }
                        edytujNapis = true
                    }
                    Narzedzie("Szablony", "square.grid.2x2") { m.pauza(); arkusz = .szablony }
                    Narzedzie("Oprawa", "rectangle.inset.filled.and.person.filled") { m.pauza(); arkusz = .oprawa }
                    Narzedzie("Podziel", "scissors") { m.podziel() }
                    if !m.projekt.muzyka.m.isEmpty { Narzedzie("Muzyka", "music.note") { suwak = .muzyka } }
                    Narzedzie("Muzyka z galerii", "music.note.list") { m.pauza(); galeria = true }
                    Narzedzie("Nagraj głos", "mic.fill", kolor: .orange) { m.pauza(); lektor = true }
                    Narzedzie("Dźwięk z pliku", "waveform.badge.plus") { m.pauza(); plikDzwieku = true }
                    if !m.projekt.klipy.isEmpty { Narzedzie("Głośność klipów", "speaker.wave.2.circle") { suwak = .glosWszystkie } }
                    if !m.projekt.klipy.isEmpty || !m.projekt.dzwieki.isEmpty {
                        Narzedzie("Oczyść dźwięk", "sparkles", kolor: .cyan) {
                            m.zmien { p in
                                for j in p.klipy.indices { p.klipy[j].czysc = "ai" }
                                for j in p.dzwieki.indices where p.dzwieki[j].typ == "lektor" { p.dzwieki[j].czysc = "ai" }
                            }
                            m.pokaz("Głos we wszystkich klipach i lektorze będzie oczyszczony w gotowym filmie.")
                        }
                    }
                }
            }
            .padding(.horizontal, 6)
        }
        .frame(height: 68)
        .background(Color(red: 0.05, green: 0.06, blue: 0.08))
        .overlay(alignment: .top) { Divider() }
    }

    private func dodaj(_ el: PhotosPickerItem) async {
        let wideo = el.supportedContentTypes.contains { $0.conforms(to: .movie) }
        if wideo {
            if let f = try? await el.loadTransferable(type: PlikWideo.self) {
                await m.dodaj(plik: f.url, typ: "wideo", nazwa: f.url.lastPathComponent)
            }
        } else if let d = try? await el.loadTransferable(type: Data.self) {
            let u = FileManager.default.temporaryDirectory.appendingPathComponent("zdjecie-\(UUID().uuidString).jpg")
            let jpg = UIImage(data: d)?.jpegData(compressionQuality: 0.9) ?? d
            try? jpg.write(to: u)
            await m.dodaj(plik: u, typ: "obraz", nazwa: u.lastPathComponent)
        }
    }

    private func czas(_ t: Double) -> String {
        let s = max(0, t)
        return String(format: "%d:%04.1f", Int(s) / 60, s.truncatingRemainder(dividingBy: 60))
    }
}

/// Film z galerii kopiowany do katalogu tymczasowego (do wysłania kawałkami).
struct PlikWideo: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { SentTransferredFile($0.url) } importing: { r in
            let cel = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)-\(r.file.lastPathComponent)")
            try FileManager.default.copyItem(at: r.file, to: cel)
            return PlikWideo(url: cel)
        }
    }
}

// MARK: oś czasu

struct OsCzasu: View {
    @ObservedObject var m: EdytorModel
    @State private var pozycja = ScrollPosition(edge: .leading)
    @State private var palcem = false
    @State private var pxStart: CGFloat?

    var body: some View {
        GeometryReader { g in
            let pol = g.size.width / 2
            let szer = max(1, CGFloat(m.projekt.calosc) * m.px)
            ZStack(alignment: .topLeading) {
                ScrollView(.horizontal, showsIndicators: false) {
                    ZStack(alignment: .topLeading) {
                        Skala(px: m.px, calosc: m.projekt.calosc).frame(width: szer, height: 18, alignment: .topLeading).offset(y: 4)
                        SciezkaKlipow(m: m).frame(width: szer, height: 62, alignment: .topLeading).offset(y: 26)
                        let u = m.ukladOsi
                        SciezkaNapisow(m: m).frame(width: szer, height: max(30, u.muzyka - 96), alignment: .topLeading).offset(y: 96)
                        SciezkaMuzyki(m: m, szer: szer).frame(width: szer, height: 30, alignment: .topLeading).offset(y: u.muzyka)
                        SciezkaDzwiekow(m: m).frame(width: szer, height: max(30, u.wysokosc - u.dzwieki), alignment: .topLeading).offset(y: u.dzwieki)
                    }
                    .frame(width: szer, height: g.size.height, alignment: .topLeading)
                    .padding(.horizontal, pol)
                    .contentShape(Rectangle())
                    // stuknięcie w oś przestawia głowicę w to miejsce (i zdejmuje zaznaczenie)
                    .onTapGesture { p in
                        m.zaznaczenie = nil
                        m.pauza()
                        m.skocz(Double(max(0, p.x - pol) / m.px))
                    }
                }
                .scrollPosition($pozycja)
                .onScrollPhaseChange { _, faza in
                    palcem = faza == .interacting || faza == .decelerating || faza == .tracking
                    if palcem && m.gra { m.pauza() }
                }
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { _, x in
                    if palcem { m.skocz(Double(max(0, x) / m.px)) }
                }
                .onChange(of: m.czas) { _, t in
                    if !palcem { pozycja.scrollTo(x: CGFloat(t) * m.px) }
                }
                .onChange(of: m.px) { _, px in pozycja.scrollTo(x: CGFloat(m.czas) * px) }
                .simultaneousGesture(MagnifyGesture()
                    .onChanged { v in
                        if pxStart == nil { pxStart = m.px }
                        m.px = min(320, max(12, (pxStart ?? m.px) * v.magnification))
                    }
                    .onEnded { _ in pxStart = nil })

                // głowica na środku
                Rectangle().fill(.white).frame(width: 2).frame(maxHeight: .infinity)
                    .offset(x: pol - 1).allowsHitTesting(false)
                Circle().fill(.white).frame(width: 10, height: 10).offset(x: pol - 5, y: 0).allowsHitTesting(false)
            }
        }
        .background(Color(red: 0.04, green: 0.05, blue: 0.07))
        .overlay(alignment: .top) { Divider() }
    }
}

struct Skala: View {
    let px: CGFloat
    let calosc: Double
    var body: some View {
        let krok: Double = px > 120 ? 1 : px > 40 ? 5 : 10
        ZStack(alignment: .topLeading) {
            ForEach(Array(stride(from: 0.0, through: calosc, by: krok)), id: \.self) { t in
                Text(String(format: "%d:%02d", Int(t) / 60, Int(t) % 60))
                    .font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
                    .fixedSize()
                    .offset(x: CGFloat(t) * px - 12)
            }
        }
    }
}

struct SciezkaKlipow: View {
    @ObservedObject var m: EdytorModel
    var body: some View {
        let p = m.projekt, starty = p.poczatki
        ZStack(alignment: .topLeading) {
            ForEach(Array(p.klipy.enumerated()), id: \.element.id) { i, k in
                BlokKlipu(m: m, i: i, k: k)
                    .frame(width: max(8, CGFloat(p.widoczne(i)) * m.px - 2), height: 62)
                    .offset(x: CGFloat(starty[i]) * m.px)
            }
            // Przycisk między klipami: stuknięcie otwiera wybór przejścia (jak w panelu).
            ForEach(Array(p.klipy.indices.dropLast()), id: \.self) { i in
                let jest = p.klipy[i].przejscie != "brak"
                Button {
                    m.pauza(); m.zaznaczenie = .klip(i)
                    NotificationCenter.default.post(name: .pokazPrzejscie, object: i)
                } label: {
                    Image(systemName: jest ? "square.on.square.fill" : "plus")
                        .font(.system(size: 11, weight: .heavy))
                        .frame(width: 24, height: 24)
                        .background(jest ? Color.yellow : Color.white, in: RoundedRectangle(cornerRadius: 6))
                        .foregroundStyle(.black)
                        .shadow(radius: 2)
                }
                .buttonStyle(.plain)
                .offset(x: CGFloat(starty[i + 1] + p.przejscieDl(i + 1) / 2) * m.px - 13, y: 19)
            }
        }
    }
}

struct BlokKlipu: View {
    @ObservedObject var m: EdytorModel
    let i: Int
    let k: Klip
    @State private var start: (od: Double, koniec: Double)?

    var body: some View {
        let zazn = m.zaznaczenie == .klip(i)
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    miniatury(g.size.width, wysokosc: m.media[k.m]?.typ == "obraz" ? 62 : 42)
                    if m.media[k.m]?.typ != "obraz" {
                        ZStack {
                            Color(red: 0.07, green: 0.2, blue: 0.3)
                            if let md = m.media[k.m], let f = m.fale.fala(md) {
                                FalaWidok(szczyty: f, od: k.od, koniec: k.koniec,
                                          kolor: k.glos <= 0.01 ? .gray.opacity(0.4) : Color(red: 0.45, green: 0.8, blue: 1).opacity(0.9))
                                    .padding(.vertical, 2)
                            }
                            if k.glos <= 0.01 { Image(systemName: "speaker.slash.fill").font(.system(size: 10)).foregroundStyle(.white) }
                        }
                        .frame(height: 20)
                    }
                }
                if let w = m.wysylanie[k.m] {
                    Color.black.opacity(0.5)
                    ProgressView(value: w).tint(.yellow).padding(.horizontal, 8).frame(maxHeight: .infinity)
                }
                Text(String(format: "%.1f s", k.dlugosc))
                    .font(.system(size: 10, weight: .bold)).padding(.horizontal, 4).padding(.vertical, 1)
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4)).padding(4)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(zazn ? .white : .clear, lineWidth: 2))
            .overlay(alignment: .leading) { if zazn { uchwyt(lewy: true) } }
            .overlay(alignment: .trailing) { if zazn { uchwyt(lewy: false) } }
            .contentShape(Rectangle())
            .onTapGesture { m.zaznacz(klip: i) }
        }
    }

    private func miniatury(_ w: CGFloat, wysokosc: CGFloat) -> some View {
        let n = max(1, Int(w / 46))
        return HStack(spacing: 0) {
            ForEach(0..<n, id: \.self) { j in
                Group {
                    if let md = m.media[k.m], let o = m.miniatury.obraz(md, k.od + (k.koniec - k.od) * Double(j) / Double(n)) {
                        Image(uiImage: o).resizable().scaledToFill()
                    } else {
                        Color(white: 0.15)
                    }
                }
                .frame(width: w / CGFloat(n), height: wysokosc).clipped()
            }
        }
    }

    /// Przycinanie: lewy uchwyt zmienia początek, prawy koniec (w sekundach nagrania, z tempem).
    private func uchwyt(lewy: Bool) -> some View {
        RoundedRectangle(cornerRadius: 4).fill(.white)
            .frame(width: 18)
            .overlay(Capsule().fill(.black).frame(width: 2, height: 18))
            .offset(x: lewy ? -9 : 9)
            .highPriorityGesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { v in
                    guard m.projekt.klipy.indices.contains(i) else { return }
                    if start == nil { start = (m.projekt.klipy[i].od, m.projekt.klipy[i].koniec); m.pauza() }
                    let dt = Double(v.translation.width / m.px) * max(0.25, k.tempo)
                    let dl = m.media[k.m]?.typ == "obraz" ? 30 : max(m.media[k.m]?.dlugosc ?? 0, start!.koniec)
                    var kk = m.projekt.klipy[i]
                    if lewy {
                        kk.od = m.media[k.m]?.typ == "obraz" ? 0 : min(max(0, start!.od + dt), start!.koniec - 0.3)
                        if m.media[k.m]?.typ == "obraz" { kk.koniec = min(30, max(0.5, start!.koniec - dt)) }
                    } else {
                        kk.koniec = max(start!.od + 0.3, min(dl, start!.koniec + dt))
                    }
                    m.projekt.klipy[i] = kk
                }
                .onEnded { _ in
                    guard let s = start, m.projekt.klipy.indices.contains(i) else { start = nil; return }
                    let nowy = m.projekt.klipy[i]
                    m.projekt.klipy[i].od = s.od; m.projekt.klipy[i].koniec = s.koniec
                    m.zmien { $0.klipy[i] = nowy }
                    start = nil
                })
    }
}

struct SciezkaNapisow: View {
    @ObservedObject var m: EdytorModel
    @State private var przesuniecie: CGFloat = 0
    var body: some View {
        let rz = m.rzedyNapisow
        ZStack(alignment: .topLeading) {
            ForEach(Array(m.projekt.napisy.enumerated()), id: \.element.id) { i, n in
                let zazn = m.zaznaczenie == .napis(i)
                Text("T  " + n.t).font(.system(size: 11, weight: .bold)).lineLimit(1)
                    .padding(.horizontal, 8)
                    .frame(width: max(16, CGFloat(n.koniec - n.od) * m.px - 2), height: 26, alignment: .leading)
                    .background(Color(red: 0.43, green: 0.16, blue: 0.85), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(zazn ? .white : .clear, lineWidth: 2))
                    .offset(x: CGFloat(n.od) * m.px + (zazn ? przesuniecie : 0), y: CGFloat(rz.indices.contains(i) ? rz[i] : 0) * 30)
                    .onTapGesture { m.zaznaczenie = zazn ? nil : .napis(i) }
                    .highPriorityGesture(zazn ? przesuwanie(i) : nil)
            }
        }
    }

    /// Zaznaczony napis przesuwa się palcem po osi.
    private func przesuwanie(_ i: Int) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { v in przesuniecie = v.translation.width }
            .onEnded { v in
                przesuniecie = 0
                let dt = Double(v.translation.width / m.px)
                m.zmien { p in
                    let d = p.napisy[i].koniec - p.napisy[i].od
                    p.napisy[i].od = max(0, min(max(0, p.calosc - 0.2), p.napisy[i].od + dt))
                    p.napisy[i].koniec = p.napisy[i].od + d
                }
            }
    }
}

/// Rzędy na osi: elementy nachodzące na siebie w czasie idą do kolejnych rzędów.
func rzedyOsi(_ z: [(Double, Double)]) -> [Int] {
    var konce: [Double] = []
    return z.map { t in
        let (a, b) = t
        if let r = konce.firstIndex(where: { $0 <= a + 0.01 }) { konce[r] = b; return r }
        konce.append(b); return konce.count - 1
    }
}

extension EdytorModel {
    var rzedyNapisow: [Int] { rzedyOsi(projekt.napisy.map { ($0.od, $0.koniec) }) }
    var rzedyDzwiekow: [Int] { rzedyOsi(projekt.dzwieki.map { ($0.at, $0.at + $0.dlugosc) }) }
    /// Położenie ścieżek: napisy od 96 (rzędy po 30), muzyka, dodatkowe dźwięki; całkowita wysokość osi.
    var ukladOsi: (muzyka: CGFloat, dzwieki: CGFloat, wysokosc: CGFloat) {
        let nr = CGFloat(max(1, (rzedyNapisow.max() ?? -1) + 1))
        let muz: CGFloat = 96 + 30 * nr + 4
        let dz = muz + (projekt.muzyka.m.isEmpty ? 0 : 34)
        let dr = CGFloat((rzedyDzwiekow.max() ?? -1) + 1)
        return (muz, dz, max(176, dz + 30 * dr + 8))
    }
}

/// Lektor i dodatkowe dźwięki: bloki z falą; zaznaczony przesuwa się palcem.
struct SciezkaDzwiekow: View {
    @ObservedObject var m: EdytorModel
    @State private var przesuniecie: CGFloat = 0
    var body: some View {
        let rz = m.rzedyDzwiekow
        ZStack(alignment: .topLeading) {
            ForEach(Array(m.projekt.dzwieki.enumerated()), id: \.element.id) { i, d in
                let zazn = m.zaznaczenie == .dzwiek(i)
                let lektor = d.typ == "lektor"
                ZStack(alignment: .leading) {
                    if let md = m.media[d.m], let f = m.fale.fala(md) {
                        FalaWidok(szczyty: f, od: d.od, koniec: d.koniec, kolor: .white.opacity(0.35)).padding(.vertical, 3)
                    }
                    HStack(spacing: 4) {
                        Image(systemName: lektor ? "mic.fill" : "music.note")
                        Text(lektor ? "Lektor" : (m.media[d.m]?.nazwa ?? "Dźwięk")).lineLimit(1)
                        if d.czysc != "brak" { Image(systemName: "sparkles") }
                        if let w = m.wysylanie[d.m] { ProgressView(value: w).tint(.white).frame(width: 30) }
                    }
                    .font(.system(size: 11, weight: .bold)).padding(.horizontal, 6)
                }
                .frame(width: max(16, CGFloat(d.dlugosc) * m.px - 2), height: 26, alignment: .leading)
                .background(lektor ? Color(red: 0.8, green: 0.42, blue: 0.1) : Color(red: 0.05, green: 0.45, blue: 0.5), in: RoundedRectangle(cornerRadius: 7))
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(zazn ? .white : .clear, lineWidth: 2))
                .offset(x: CGFloat(d.at) * m.px + (zazn ? przesuniecie : 0), y: CGFloat(rz.indices.contains(i) ? rz[i] : 0) * 30)
                .onTapGesture { m.zaznaczenie = zazn ? nil : .dzwiek(i) }
                .highPriorityGesture(zazn ? przesuwanie(i) : nil)
            }
        }
    }

    private func przesuwanie(_ i: Int) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { v in przesuniecie = v.translation.width }
            .onEnded { v in
                przesuniecie = 0
                let dt = Double(v.translation.width / m.px)
                m.zmien { p in p.dzwieki[i].at = max(0, min(max(0, p.calosc - 0.2), p.dzwieki[i].at + dt)) }
            }
    }
}

struct SciezkaMuzyki: View {
    @ObservedObject var m: EdytorModel
    let szer: CGFloat
    var body: some View {
        if !m.projekt.muzyka.m.isEmpty {
            let zazn = m.zaznaczenie == .muzyka
            HStack(spacing: 6) {
                Image(systemName: "music.note")
                Text(m.media[m.projekt.muzyka.m]?.nazwa ?? "Muzyka").lineLimit(1)
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 8)
            .frame(width: szer, height: 28, alignment: .leading)
            .background(Color(red: 0.08, green: 0.33, blue: 0.18), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(zazn ? .white : .clear, lineWidth: 2))
            .onTapGesture { m.zaznaczenie = zazn ? nil : .muzyka }
        }
    }
}

// MARK: drobne widoki

struct Narzedzie: View {
    let tytul: String, ikona: String
    var kolor: Color = .white
    let akcja: () -> Void
    init(_ tytul: String, _ ikona: String, kolor: Color = .white, akcja: @escaping () -> Void) {
        self.tytul = tytul; self.ikona = ikona; self.kolor = kolor; self.akcja = akcja
    }
    var body: some View { Button(action: akcja) { NarzedzieEtykieta(tytul, ikona, kolor: kolor) } }
}

struct NarzedzieEtykieta: View {
    let tytul: String, ikona: String
    var kolor: Color = .white
    init(_ tytul: String, _ ikona: String, kolor: Color = .white) { self.tytul = tytul; self.ikona = ikona; self.kolor = kolor }
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: ikona).font(.system(size: 20))
            Text(tytul).font(.system(size: 11, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(kolor)
        .frame(minWidth: 64, minHeight: 56)
        .contentShape(Rectangle())
    }
}

struct NapisPodglad: View {
    let n: Napis
    let skala: CGFloat
    var ramka: CGSize = .zero
    var czas: Double = 0
    var akcent = "#d4af37"
    var zaznaczony = false
    var dotknij: () -> Void = {}
    /// Nowy punkt zaczepienia (ułamki kadru) podczas przeciągania palcem.
    var przeciagnij: (CGPoint) -> Void = { _ in }
    @State private var start: CGPoint?

    var body: some View {
        let belka = n.styl == "belka" || n.styl == "belka_tvml"
        let z = n.zaczep
        ZStack(alignment: .topLeading) {
            Color.clear
            let we = wejscie, wy = wyjscie
            tresc
                .scaleEffect(x: we.sx * wy.skala, y: we.sy * wy.skala)
                .blur(radius: wy.rozmycie)
                .opacity(we.krycie * wy.krycie)
                .offset(x: (we.dx + wy.dx) * ramka.width, y: we.dy * ramka.height)
                .overlay {
                    if zaznaczony {
                        RoundedRectangle(cornerRadius: 8).stroke(Color.white, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                            .padding(-4)
                    }
                }
                .frame(maxWidth: ramka.width * (n.styl == "belka_tvml" ? 1 : belka ? 0.9 : 0.84))
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(Rectangle())
                .onTapGesture { dotknij() }
                .highPriorityGesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("ekran"))
                    .onChanged { v in
                        let s0 = start ?? z
                        if start == nil { start = z }
                        guard ramka.width > 0, ramka.height > 0 else { return }
                        przeciagnij(CGPoint(x: s0.x + v.translation.width / ramka.width, y: s0.y + v.translation.height / ramka.height))
                    }
                    .onEnded { _ in start = nil })
                // Jak w filmie (ASS \an5 / \an4): środek napisu w punkcie zaczepienia, belka — lewa krawędź.
                // Napis zawsze w szerokości kadru (0,84 W), więc środek ograniczamy tak, by nie wyjechał za brzeg.
                .frame(width: belka ? ramka.width * (n.styl == "belka_tvml" ? 1 : 0.9) : nil, alignment: .leading)
                .position(x: belka ? z.x * ramka.width + ramka.width * (n.styl == "belka_tvml" ? 0.5 : 0.45)
                                   : min(max(z.x, 0.42), 0.58) * ramka.width,
                          y: z.y * ramka.height)
        }
        .frame(width: ramka.width, height: ramka.height)
        .animation(start == nil ? .spring(duration: 0.25) : nil, value: n.poz)
    }

    @ViewBuilder private var tresc: some View {
        if n.styl == "belka_tvml" {
            BelkaTVML(t: n.t, u: min(ramka.width, ramka.height) / 1080, szerokosc: ramka.width)
        } else if n.styl == "belka" {
            // Belka: pierwsza linia — kto (pasek w kolorze szablonu), reszta — funkcja.
            let linie = n.t.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            VStack(alignment: .leading, spacing: 4 * skala) {
                Text(linie.first ?? "")
                    .font(.system(size: 58 * 0.8 * skala * n.rozmiar, weight: .heavy))
                    .foregroundStyle(n.kolor.lowercased() == "#ffffff" ? naAkcencie : Color(hex: n.kolor) ?? .black)
                    .padding(.horizontal, 22 * skala).padding(.vertical, 10 * skala)
                    .background(Color(hex: akcent) ?? .yellow)
                if linie.count > 1 {
                    Text(linie.dropFirst().joined(separator: " "))
                        .font(.system(size: 40 * 0.8 * skala * n.rozmiar, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20 * skala).padding(.vertical, 8 * skala)
                        .background(Color.black.opacity(0.8))
                }
            }
        } else {
            Text(maszyna(dwieLinie(tekstStylu)))
                .font(.system(size: rozmiarStylu * skala * n.rozmiar, weight: wagaStylu))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color(hex: n.kolor) ?? .white)
                .shadow(color: .black.opacity(0.8), radius: 3, y: 1)
                .padding(.horizontal, 20 * skala)
                .padding(.vertical, 8 * skala)
                .background(tlo, in: RoundedRectangle(cornerRadius: 6))
        }
    }

    /// Wielkość jak w gotowym filmie (style ASS w backend/lib/rolki_render.php, px przy krótszym boku 1080).
    /// Rozmiar ASS to wysokość wiersza; litery Inter są ok. 0,8 tej wysokości — stąd mnożnik.
    private var rozmiarStylu: CGFloat {
        let ass: [String: CGFloat] = ["napis": 66, "tabliczka": 60, "tytul": 106, "neon": 88, "kinowy": 56, "pilne": 64, "cytat": 64,
                                      "cien": 66, "kontur": 84, "zolty": 66, "bialy_pasek": 60, "czarny_pasek": 60, "podpis": 44,
                                      "wielki": 140, "retro": 84]
        return (ass[n.styl] ?? 66) * 0.8
    }
    private var wagaStylu: Font.Weight {
        switch n.styl {
        case "tytul", "pilne", "wielki", "kontur", "retro": return .black
        case "kinowy", "cytat", "podpis": return .semibold
        default: return .heavy
        }
    }
    /// Tak jak serwer: tytuł, pilne i wielki wersalikami, cytat w cudzysłowie.
    private var tekstStylu: String {
        switch n.styl {
        case "tytul", "pilne", "wielki": return n.t.uppercased(with: Locale(identifier: "pl_PL"))
        case "cytat": return "„" + n.t + "”"
        default: return n.t
        }
    }

    /// Ciemny tekst na jasnym pasku, biały na ciemnym (jak naAkcencie w szablonach serwera).
    private var naAkcencie: Color {
        let h = akcent.dropFirst()
        guard h.count == 6, let v = Int(h, radix: 16) else { return .black }
        let r = Double((v >> 16) & 255), g = Double((v >> 8) & 255), b = Double(v & 255)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b > 140 ? Color(red: 0.07, green: 0.07, blue: 0.07) : .white
    }

    private var jestBelka: Bool { n.styl == "belka" || n.styl == "belka_tvml" }

    /// Wejście — te same czasy co w gotowym filmie (backend/lib/rolki_render.php): przesunięcia w ułamkach kadru.
    private var wejscie: (krycie: Double, sx: Double, sy: Double, dx: Double, dy: Double) {
        let t = czas - n.od
        let wyjsc = { (x: Double) in 1 - pow(1 - max(0, min(1, x)), 3) }      // ease-out
        if n.anim == "brak" || t >= 0.6 || t < 0 { return (1, 1, 1, 0, 0) }
        if jestBelka {
            // Belka wjeżdża z lewej (TVML — cały pas zza krawędzi), „Pojawienie” = sam zanik.
            if n.anim == "zanik" { return (min(1, t / 0.3), 1, 1, 0, 0) }
            let q = wyjsc(t / (n.styl == "belka_tvml" ? 0.4 : 0.32))
            return (min(1, t / 0.16), 1, 1, -(1 - q) * (n.styl == "belka_tvml" ? 1 : 0.4), 0)
        }
        switch n.anim {
        case "zanik": return (min(1, t / 0.26), 1, 1, 0, 0)
        case "wjazd": return (min(1, t / 0.2), 1, 1, 0, 0.06 * (1 - wyjsc(t / 0.34)))
        case "pop":
            let sk = t < 0.2 ? 0.4 + 0.72 * (t / 0.2) : 1.12 - 0.12 * min(1, (t - 0.2) / 0.12)
            return (1, sk, sk, 0, 0)
        case "odbicie":
            if t < 0.26 { return (min(1, t / 0.12), 1, 1, 0, -0.08 * (1 - wyjsc(t / 0.26))) }
            if t < 0.34 { let q = (t - 0.26) / 0.08; return (1, 1 + 0.08 * q, 1 - 0.08 * q, 0, 0) }
            let q = min(1, (t - 0.34) / 0.1); return (1, 1.08 - 0.08 * q, 0.92 + 0.08 * q, 0, 0)
        default: return (1, 1, 1, 0, 0)
        }
    }

    /// Dłuższy napis → dwie równe linie przy spacji najbliżej środka (jak tvml_rolki_dwie_linie na serwerze).
    private func dwieLinie(_ t: String) -> String {
        guard !t.contains("\n"), skala > 0, ramka.width > 0 else { return t }
        let W = Double(ramka.width / skala), H = Double(ramka.height / skala)
        let z = Array(t), f = ["tytul", "pilne", "wielki"].contains(n.styl) ? 0.62 : 0.55
        let szer = Double(z.count) * Double(rozmiarStylu / 0.8) * min(W, H) / 1080 * f * max(0.3, Double(n.rozmiar))
        if szer <= W * 0.8 { return t }
        let pol = Double(z.count) / 2
        var naj = -1
        for (i, c) in z.enumerated() where c == " " { if naj < 0 || abs(Double(i) - pol) < abs(Double(naj) - pol) { naj = i } }
        if naj <= 0 { return t }
        return String(z[..<naj]) + "\n" + String(z[(naj + 1)...])
    }

    /// „Maszyna do pisania”: litery pojawiają się po kolei (krok jak na serwerze).
    private func maszyna(_ t: String) -> String {
        guard n.anim == "maszyna" else { return t }
        let znaki = Array(t), D = max(0.1, n.koniec - n.od)
        let krok = max(0.018, min(0.07, floor(D * 1000 * 0.55 / Double(max(1, znaki.count))) / 1000))
        let ile = Int(max(0, czas - n.od) / krok) + 1
        return ile >= znaki.count ? t : String(znaki.prefix(ile))
    }

    /// Wyjście w ostatnich 0,32 s — tak jak w gotowym filmie. Belka przy „Zmniejszeniu”/„Powiększeniu” odjeżdża w lewo.
    private var wyjscie: (krycie: Double, skala: Double, rozmycie: Double, dx: Double) {
        let zost = n.koniec - czas
        if n.wyj == "brak" || (n.wyj == "auto" && n.anim == "brak") { return (1, 1, 0, 0) }
        let q = max(0, min(1, zost / (n.wyj == "auto" ? 0.18 : 0.32)))
        if q >= 1 { return (1, 1, 0, 0) }
        if jestBelka && (n.wyj == "zmniejsz" || n.wyj == "powieksz") {
            return (min(1, q * 3), 1, 0, -(1 - q) * (1 - q) * (n.styl == "belka_tvml" ? 1 : 0.4))
        }
        switch n.wyj {
        case "zmniejsz": return (q, 0.3 + 0.7 * q, 0, 0)
        case "powieksz": return (q, 1.5 - 0.5 * q, 0, 0)
        case "rozmycie": return (q, 1, (1 - q) * 14 * skala * 3, 0)
        default: return (q, 1, 0, 0)
        }
    }
    private var tlo: Color {
        switch n.styl {
        case "tabliczka", "pilne", "czarny_pasek": return .black.opacity(0.75)
        case "bialy_pasek": return .white.opacity(0.9)
        case "zolty": return .yellow.opacity(0.9)
        default: return .clear
        }
    }
}

struct RenderNakladka: View {
    let r: (stan: String, postep: Int, komunikat: String)
    let zamknij: () -> Void
    var body: some View {
        ZStack {
            Color.black.opacity(0.7)
            VStack(spacing: 12) {
                switch r.stan {
                case "gotowa":
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(.green)
                    Text("Film gotowy").font(.headline)
                    Text("Pobierz go albo opublikuj na FB/IG w panelu.").font(.footnote).multilineTextAlignment(.center)
                    Button("OK", action: zamknij).buttonStyle(.borderedProminent)
                case "blad":
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 40)).foregroundStyle(.orange)
                    Text(r.komunikat.isEmpty ? "Nie udało się złożyć filmu." : r.komunikat).font(.footnote).multilineTextAlignment(.center)
                    Button("OK", action: zamknij).buttonStyle(.borderedProminent)
                default:
                    ProgressView(value: Double(r.postep), total: 100).tint(.yellow).frame(width: 180)
                    Text(r.stan == "kolejka" ? "Czeka w kolejce…" : "Serwer składa film… \(r.postep)%").font(.headline)
                    if !r.komunikat.isEmpty { Text(r.komunikat).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                }
            }
            .padding(24)
        }
    }
}

struct EdycjaNapisu: View {
    @ObservedObject var m: EdytorModel
    @Environment(\.dismiss) private var zamknij
    @State private var tekst = ""

    var body: some View {
        NavigationStack {
            Form {
                if let i = m.zaznaczonyNapis {
                    Section("Tekst") {
                        TextField(["belka", "belka_tvml"].contains(m.projekt.napisy[i].styl) ? "Imię i nazwisko ⏎ funkcja" : "Napis", text: $tekst, axis: .vertical).lineLimit(1...4)
                            .onAppear { tekst = m.projekt.napisy[i].t }
                            .onChange(of: tekst) { _, t in
                                // od razu w podglądzie, także gdy arkusz zamknie się gestem
                                let t = t.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !t.isEmpty, m.projekt.napisy.indices.contains(i), m.projekt.napisy[i].t != t {
                                    m.zmien(scal: "tekst\(i)") { $0.napisy[i].t = t }
                                }
                            }
                    }
                    Section {
                        Kafelki(opcje: Slowniki.poz.map { ($0, Slowniki.nazwa($0)) },
                                wybrana: Binding(get: { m.projekt.napisy.indices.contains(i) && m.projekt.napisy[i].x == nil ? m.projekt.napisy[i].poz : "" },
                                                 set: { v in m.zmien { if $0.napisy.indices.contains(i) { $0.napisy[i].poz = v; $0.napisy[i].x = nil; $0.napisy[i].y = nil } } }))
                    } header: { Text("Miejsce") } footer: { Text("Napis możesz też przeciągnąć palcem w dowolne miejsce podglądu.") }
                    Section("Wielkość") {
                        HStack {
                            Image(systemName: "textformat.size.smaller")
                            Slider(value: Binding(get: { m.projekt.napisy[i].rozmiar },
                                                  set: { v in m.zmien(scal: "rozmiar\(i)") { $0.napisy[i].rozmiar = (v * 20).rounded() / 20 } }), in: 0.6...1.8)
                            Image(systemName: "textformat.size.larger")
                            Text("\(Int((m.projekt.napisy[i].rozmiar * 100).rounded()))%").monospacedDigit().frame(width: 48, alignment: .trailing)
                        }
                    }
                    Section("Kolor") {
                        HStack(spacing: 12) {
                            ForEach(["#ffffff", "#ffd400", "#d4a537", "#ff4d4d", "#4dd2ff", "#000000"], id: \.self) { h in
                                let tak = m.projekt.napisy[i].kolor.lowercased() == h
                                Circle().fill(Color(hex: h) ?? .white).frame(width: 30, height: 30)
                                    .overlay(Circle().stroke(tak ? Color.yellow : Color.gray.opacity(0.5), lineWidth: tak ? 3 : 1))
                                    .onTapGesture { m.zmien { $0.napisy[i].kolor = h } }
                            }
                            Spacer()
                            ColorPicker("", selection: Binding(
                                get: { Color(hex: m.projekt.napisy[i].kolor) ?? .white },
                                set: { c in let h = c.hex; m.zmien(scal: "kolor\(i)") { $0.napisy[i].kolor = h } }), supportsOpacity: false)
                                .labelsHidden()
                        }
                    }
                    Section("Styl") {
                        Kafelki(opcje: Slowniki.styl.map { ($0, Slowniki.nazwa($0)) }, wybrana: wiaz(i, \.styl))
                    }
                    Section("Wejście") {
                        Kafelki(opcje: Slowniki.anim.map { ($0, Slowniki.nazwa($0)) }, wybrana: wiaz(i, \.anim))
                    }
                    Section("Wyjście") {
                        Kafelki(opcje: Slowniki.wyj.map { ($0, Slowniki.nazwyWyj[$0] ?? $0) }, wybrana: wiaz(i, \.wyj))
                    }
                }
            }
            .navigationTitle("Napis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Gotowe") {
                        if let i = m.zaznaczonyNapis {
                            let t = tekst.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !t.isEmpty { m.zmien { $0.napisy[i].t = t } }
                        }
                        zamknij()
                    }
                }
            }
        }
    }

    private func wiaz(_ i: Int, _ kp: WritableKeyPath<Napis, String>) -> Binding<String> {
        Binding(get: { m.projekt.napisy.indices.contains(i) ? m.projekt.napisy[i][keyPath: kp] : "" },
                set: { v in m.zmien { if $0.napisy.indices.contains(i) { $0.napisy[i][keyPath: kp] = v } } })
    }
}

struct ArkuszSuwaka: View {
    @ObservedObject var m: EdytorModel
    let rodzaj: EdytorRolki.Suwak
    @State private var w: Double = 1

    var body: some View {
        VStack(spacing: 14) {
            Text(tytul).font(.headline)
            Text(String(format: rodzaj == .tempo ? "%.2f×" : "%.0f%%", rodzaj == .tempo ? w : w * 100)).font(.title2.monospacedDigit().bold())
            Slider(value: $w, in: zakres, onEditingChanged: { edycja in if !edycja { zatwierdz() } })
            if rodzaj == .glos || rodzaj == .glosWszystkie {
                HStack {
                    Button("Wycisz") { w = 0; zatwierdz() }.buttonStyle(.bordered)
                    Button("100%") { w = 1; zatwierdz() }.buttonStyle(.bordered)
                    if rodzaj == .glos {
                        Button("Dla wszystkich klipów") {
                            let v = (w * 100).rounded() / 100
                            m.zmien { p in for j in p.klipy.indices { p.klipy[j].glos = v } }
                            m.pokaz("Głośność \(Int(v * 100))% we wszystkich klipach.")
                        }.buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .padding(24)
        .onAppear { w = biezaca }
    }

    private var tytul: String {
        switch rodzaj {
        case .tempo: return "Prędkość klipu"
        case .glos: return "Głośność nagrania"
        case .glosWszystkie: return "Głośność wszystkich klipów"
        case .dzwiek: return "Głośność ścieżki"
        case .muzyka: return "Głośność muzyki"
        }
    }
    private var zakres: ClosedRange<Double> { rodzaj == .tempo ? 0.25...4 : rodzaj == .muzyka ? 0...1.5 : 0...2 }
    private var biezaca: Double {
        switch rodzaj {
        case .tempo: return m.zaznaczonyKlip.map { m.projekt.klipy[$0].tempo } ?? 1
        case .glos: return m.zaznaczonyKlip.map { m.projekt.klipy[$0].glos } ?? 1
        case .muzyka: return m.projekt.muzyka.glos
        case .glosWszystkie: return m.projekt.klipy.first?.glos ?? 1
        case .dzwiek: if case .dzwiek(let i)? = m.zaznaczenie, m.projekt.dzwieki.indices.contains(i) { return m.projekt.dzwieki[i].glos }; return 1
        }
    }
    private func zatwierdz() {
        let v = (w * 100).rounded() / 100
        switch rodzaj {
        case .tempo: if let i = m.zaznaczonyKlip { m.zmien { $0.klipy[i].tempo = v } }
        case .glos: if let i = m.zaznaczonyKlip { m.zmien { $0.klipy[i].glos = v } }
        case .muzyka: m.zmien { $0.muzyka.glos = v }
        case .glosWszystkie: m.zmien { p in for j in p.klipy.indices { p.klipy[j].glos = v } }
        case .dzwiek: if case .dzwiek(let i)? = m.zaznaczenie, m.projekt.dzwieki.indices.contains(i) { m.zmien { $0.dzwieki[i].glos = v } }
        }
    }
}

/// Warstwa AVPlayer bez systemowych przycisków (sterujemy sami).
struct VideoPlayerView: UIViewRepresentable {
    let gracz: AVPlayer
    func makeUIView(context: Context) -> Warstwa { let v = Warstwa(); v.gracz.player = gracz; v.gracz.videoGravity = .resizeAspect; return v }
    func updateUIView(_ uiView: Warstwa, context: Context) {}
    final class Warstwa: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var gracz: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

extension Color {
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
    var hex: String {
        let c = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02x%02x%02x", Int(max(0, min(1, r)) * 255), Int(max(0, min(1, g)) * 255), Int(max(0, min(1, b)) * 255))
    }
}


extension Notification.Name {
    static let pokazPrzejscie = Notification.Name("tvml.rolki.pokazPrzejscie")
}

enum Arkusz: Identifiable {
    case filtr(Int), przejscie(Int), kadr(Int), ai, szablony, oprawa
    var id: String {
        switch self {
        case .oprawa: return "op"
        case .kadr(let i): return "k\(i)"
        case .szablony: return "sz"
        case .filtr(let i): return "f\(i)"
        case .przejscie(let i): return "p\(i)"
        case .ai: return "ai"
        }
    }
}

/// Filtry jako kafle z podglądem na klatce tego klipu (jak w panelu).
struct ArkuszFiltra: View {
    @ObservedObject var m: EdytorModel
    let i: Int
    @Environment(\.dismiss) private var zamknij
    @State private var podglady: [String: UIImage] = [:]

    var body: some View {
        NavigationStack {
            ScrollView {
                if m.projekt.klipy.indices.contains(i) {
                    let k = m.projekt.klipy[i]
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 10)], spacing: 12) {
                        ForEach(Filtry.filtry, id: \.id) { f in
                            Button { m.zmien { $0.klipy[i].filtr = f.id } } label: {
                                VStack(spacing: 4) {
                                    Group {
                                        if let o = podglady[f.id] { Image(uiImage: o).resizable().scaledToFill() }
                                        else { Color.gray.opacity(0.3) }
                                    }
                                    .frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(k.filtr == f.id ? Color.yellow : .clear, lineWidth: 3))
                                    Text(f.nazwa).font(.caption.weight(k.filtr == f.id ? .bold : .regular)).lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding()
                    Button("Ten filtr na wszystkie klipy") {
                        let f = k.filtr
                        m.zmien { p in for j in p.klipy.indices { p.klipy[j].filtr = f } }
                        m.pokaz("Filtr „\(Filtry.nazwaFiltra(f))” na wszystkich klipach.")
                    }
                    .buttonStyle(.bordered).padding(.bottom)
                }
            }
            .navigationTitle("Filtr").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gotowe") { zamknij() } } }
        }
        .task {
            // Własna klatka klipu (300 px) — nie czekamy na pamięć miniatur z osi, która potrafi jej nie mieć.
            guard m.projekt.klipy.indices.contains(i), let md = m.media[m.projekt.klipy[i].m], let url = md.url else { return }
            let od = m.projekt.klipy[i].od
            var o: UIImage?
            for _ in 0..<3 where o == nil {
                if md.typ == "obraz" {
                    let dane: Data? = url.isFileURL ? try? Data(contentsOf: url) : (try? await URLSession.shared.data(from: url))?.0
                    if let d = dane, let pelny = UIImage(data: d) {
                        o = pelny.preparingThumbnail(of: CGSize(width: 300, height: 300)) ?? pelny
                    }
                } else {
                    let g = AVAssetImageGenerator(asset: Podglad.asset(url))
                    g.appliesPreferredTrackTransform = true
                    g.maximumSize = CGSize(width: 300, height: 300)
                    g.requestedTimeToleranceBefore = CMTime(seconds: 1, preferredTimescale: 600)
                    g.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
                    if let (cg, _) = try? await g.image(at: CMTime(seconds: od + 0.2, preferredTimescale: 600)) {
                        o = UIImage(cgImage: cg)
                    }
                }
                if o == nil { o = m.miniatury.obraz(md, md.typ == "obraz" ? 0 : od) }
                if o == nil { try? await Task.sleep(nanoseconds: 700_000_000) }
            }
            guard let o else { return }
            for f in Filtry.filtry { podglady[f.id] = Filtry.podglad(o, f.id) }
        }
    }
}

/// Nagrywarka lektora na AVAudioEngine z przetwarzaniem głosu iPhone'a (wyciszanie otoczenia i echa, jak „Izolacja głosu”):
/// głos jest czysty już w pliku. Mikser zamienia wejście na mono 48 kHz (mikrofon z przetwarzaniem bywa wielokanałowy).
final class NagrywarkaGlosu: @unchecked Sendable {
    private let silnik = AVAudioEngine()
    private let mikser = AVAudioMixerNode()
    private var plik: AVAudioFile?
    private let zamek = NSLock()
    private var ramki: AVAudioFramePosition = 0
    private var _poziom: Float = 0
    let url: URL
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!

    init(url: URL) { self.url = url }

    var sekundy: Double { zamek.lock(); defer { zamek.unlock() }; return Double(ramki) / 48000 }
    var poziom: Float { zamek.lock(); defer { zamek.unlock() }; return _poziom }

    func start(czysty: Bool) throws {
        let we = silnik.inputNode
        if czysty {
            try we.setVoiceProcessingEnabled(true)
            we.voiceProcessingOtherAudioDuckingConfiguration = AVAudioVoiceProcessingOtherAudioDuckingConfiguration(enableAdvancedDucking: false, duckingLevel: .min)
        }
        plik = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000,
                                                           AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128000],
                               commonFormat: .pcmFormatFloat32, interleaved: false)
        silnik.attach(mikser)
        silnik.connect(we, to: mikser, format: we.outputFormat(forBus: 0))
        silnik.connect(mikser, to: silnik.mainMixerNode, format: format)
        mikser.outputVolume = 0   // bez odsłuchu w głośniku (nie wraca do mikrofonu)
        mikser.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buf, _ in
            guard let self else { return }
            try? self.plik?.write(from: buf)
            var szczyt: Float = 0
            if let d = buf.floatChannelData?[0] { for k in 0..<Int(buf.frameLength) { szczyt = max(szczyt, abs(d[k])) } }
            self.zamek.lock(); self.ramki += AVAudioFramePosition(buf.frameLength); self._poziom = szczyt; self.zamek.unlock()
        }
        silnik.prepare()
        try silnik.start()
    }

    func stop() {
        mikser.removeTap(onBus: 0)
        silnik.stop()
        plik = nil   // zamyka plik
    }
}

/// Nagrywanie lektora: podgląd gra bez dźwięku, głos trafia na oś od miejsca głowicy. „Czysty głos” = przetwarzanie iPhone'a + czyszczenie na serwerze.
struct NagrywanieLektora: View {
    @ObservedObject var m: EdytorModel
    @Environment(\.dismiss) private var zamknij
    @State private var nagrywarka: NagrywarkaGlosu?
    @State private var start: Double = 0
    @State private var czasNagr: Double = 0
    @State private var poziom: CGFloat = 0
    @State private var czysty = true
    @State private var blad: String?
    private let zegar = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    var body: some View {
        let nagrywa = nagrywarka != nil
        VStack(spacing: 16) {
            HStack {
                Button("Anuluj") { zamknij() }.disabled(nagrywa)
                Spacer()
                Text("Nagraj głos").font(.headline)
                Spacer()
                Text("Anuluj").hidden()
            }
            Text(nagrywa ? "Nagrywam — od \(String(format: "%.1f", start)) s rolki" : "Głos zacznie się w miejscu głowicy (\(String(format: "%.1f", m.czas)) s).")
                .font(.footnote).foregroundStyle(.secondary)
            Text(String(format: "%.1f s", czasNagr)).font(.system(size: 40, weight: .bold).monospacedDigit())
            GeometryReader { g in
                Capsule().fill(.white.opacity(0.12))
                    .overlay(alignment: .leading) { Capsule().fill(poziom > 0.9 ? .red : .green).frame(width: g.size.width * poziom) }
            }
            .frame(height: 8)
            Toggle(isOn: $czysty) {
                Label("Czysty głos — bez wiatru i szumów", systemImage: "sparkles")
            }
            .disabled(nagrywa)
            Button { if nagrywa { zakoncz() } else { Task { await zacznij() } } } label: {
                ZStack {
                    Circle().stroke(.white, lineWidth: 4).frame(width: 76, height: 76)
                    if nagrywa { RoundedRectangle(cornerRadius: 6).fill(.red).frame(width: 30, height: 30) }
                    else { Circle().fill(.red).frame(width: 62, height: 62) }
                }
            }
            .buttonStyle(.plain)
            if let blad { Text(blad).font(.footnote).foregroundStyle(.red) }
        }
        .padding(20)
        .onReceive(zegar) { _ in
            guard let n = nagrywarka else { return }
            czasNagr = n.sekundy
            poziom = CGFloat(min(1, sqrt(n.poziom)))
        }
        .onDisappear { if nagrywarka != nil { zakoncz() } }
    }

    private func zacznij() async {
        guard await AVAudioApplication.requestRecordPermission() else {
            blad = "Brak zgody na mikrofon — włącz ją w Ustawieniach → Panel TVML."; return
        }
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: czysty ? .voiceChat : .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try s.setActive(true)
        } catch { blad = "Mikrofon jest zajęty."; return }
        let n = NagrywarkaGlosu(url: FileManager.default.temporaryDirectory.appendingPathComponent("lektor-\(UUID().uuidString).m4a"))
        start = m.czas
        m.gracz.isMuted = true
        do { try n.start(czysty: czysty) } catch {
            // bez przetwarzania głosu (np. starszy telefon) — zwykłe nagranie, czyści serwer
            do { try n.start(czysty: false) } catch { blad = "Nie udało się włączyć nagrywania."; m.gracz.isMuted = false; return }
        }
        nagrywarka = n
        if !m.gra { m.graj() }
    }

    private func zakoncz() {
        guard let n = nagrywarka else { return }
        n.stop()
        let dl = n.sekundy
        nagrywarka = nil
        m.pauza()
        m.gracz.isMuted = false
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        if dl > 0.3 {
            let url = n.url, t = start, c = czysty ? "ai" : "brak"
            Task { await m.dodajDzwiek(plik: url, at: t, typ: "lektor", nazwa: "Lektor", czysc: c, dlugosc: dl) }
        }
        zamknij()
    }
}

/// Oprawa rolki: kafle z podglądem na klatce bieżącego klipu (grafika z serwera — ta sama co w filmie).
struct ArkuszOprawy: View {
    @ObservedObject var m: EdytorModel
    @Environment(\.dismiss) private var zamknij

    var body: some View {
        NavigationStack {
            ScrollView {
                Text("Ramka i oznaczenie materiału na całą rolkę. Plakietki są w lewym górnym rogu, logo zostaje w prawym.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal).padding(.top, 8)
                let tlo = klatka()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 12) {
                    ForEach(Slowniki.oprawy, id: \.id) { o in
                        let wyb = m.projekt.oprawa == o.id
                        Button { m.zmien { $0.oprawa = o.id } } label: {
                            VStack(spacing: 4) {
                                ZStack {
                                    if let tlo { Image(uiImage: tlo).resizable().scaledToFill() } else { Color(red: 0.23, green: 0.31, blue: 0.41) }
                                    if let g = m.oprawy[o.id] { Image(uiImage: g).resizable() }
                                    else if o.id != "brak" { ProgressView() }
                                }
                                .aspectRatio(m.projekt.rozmiar.width / m.projekt.rozmiar.height, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(wyb ? Color.yellow : .clear, lineWidth: 3))
                                Text(o.nazwa).font(.caption.weight(.semibold)).lineLimit(1)
                                    .foregroundStyle(wyb ? Color.yellow : Color.primary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .navigationTitle("Oprawa").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gotowe") { zamknij() } } }
        }
        .onAppear { m.wczytajOprawy() }
    }

    private func klatka() -> UIImage? {
        let p = m.projekt
        guard let i = p.klipy.indices.last(where: { p.poczatki[$0] <= m.czas }) ?? p.klipy.indices.first,
              let md = m.media[p.klipy[i].m] else { return nil }
        return m.miniatury.obraz(md, md.typ == "obraz" ? 0 : p.klipy[i].od)
    }
}

/// Kadr klipu: wypełnij (z powiększeniem i przesunięciem) albo dopasuj (cały obraz na rozmytym tle). Podgląd zmienia się na żywo.
struct ArkuszKadru: View {
    @ObservedObject var m: EdytorModel
    let i: Int
    @Environment(\.dismiss) private var zamknij

    private func wiazanie(_ kp: WritableKeyPath<Klip, Double>) -> Binding<Double> {
        Binding(get: { m.projekt.klipy.indices.contains(i) ? m.projekt.klipy[i][keyPath: kp] : 0 },
                set: { v in m.zmien(scal: "kadr\(i)") { $0.klipy[i][keyPath: kp] = v } })
    }

    var body: some View {
        NavigationStack {
            if m.projekt.klipy.indices.contains(i) {
                let k = m.projekt.klipy[i]
                VStack(spacing: 14) {
                    Picker("Kadr", selection: Binding(get: { k.kadr }, set: { v in m.zmien { $0.klipy[i].kadr = v } })) {
                        Text("Wypełnij kadr").tag("wypelnij")
                        Text("Cały obraz").tag("dopasuj")
                    }
                    .pickerStyle(.segmented)
                    if k.kadr == "dopasuj" {
                        Text("Cały obraz na rozmytym tle — nic nie jest ucinane.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        suwak("Powiększenie", "plus.magnifyingglass", wiazanie(\.zoom), 1...3)
                        suwak("W bok", "arrow.left.and.right", wiazanie(\.kx), -1...1)
                        suwak("W pionie", "arrow.up.and.down", wiazanie(\.ky), -1...1)
                        Button("Wyśrodkuj") { m.zmien { $0.klipy[i].zoom = 1; $0.klipy[i].kx = 0; $0.klipy[i].ky = 0 } }
                            .buttonStyle(.bordered)
                    }
                }
                .padding()
                .navigationTitle("Kadr").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gotowe") { zamknij() } } }
            }
        }
    }

    private func suwak(_ t: String, _ ikona: String, _ b: Binding<Double>, _ z: ClosedRange<Double>) -> some View {
        HStack {
            Label(t, systemImage: ikona).font(.subheadline).frame(width: 130, alignment: .leading)
            Slider(value: b, in: z)
        }
    }
}

/// Przejścia jako kafle; po wyborze podgląd od razu pokazuje to przejście.
struct ArkuszPrzejscia: View {
    @ObservedObject var m: EdytorModel
    let i: Int
    @Environment(\.dismiss) private var zamknij

    var body: some View {
        NavigationStack {
            ScrollView {
                if m.projekt.klipy.indices.contains(i) {
                    Text("Między klipem \(i + 1) a \(i + 2). Każdy kafelek pokazuje przejście na Twoich klipach — stuknij, żeby wybrać.")
                        .font(.footnote).foregroundStyle(.secondary).padding(.horizontal).padding(.top, 8)
                    let wybrana = m.projekt.klipy[i].przejscie
                    let a = klatka(i, koniec: true), b = klatka(i + 1, koniec: false)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 10) {
                        ForEach(Filtry.przejscia, id: \.id) { p in
                            Button {
                                m.zmien { $0.klipy[i].przejscie = p.id }
                                if p.id != "brak" { m.pokazPrzejscie(i) }
                            } label: {
                                VStack(spacing: 4) {
                                    PodgladPrzejscia(id: p.id, a: a, b: b)
                                        .aspectRatio(3.0 / 4.0, contentMode: .fit)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(wybrana == p.id ? Color.yellow : Color.clear, lineWidth: 3))
                                    Text(p.nazwa).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                                        .foregroundStyle(wybrana == p.id ? Color.yellow : Color.primary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding()
                    Button("To przejście między wszystkimi klipami") {
                        let v = m.projekt.klipy[i].przejscie
                        m.zmien { p in for j in p.klipy.indices.dropLast() { p.klipy[j].przejscie = v } }
                        m.pokaz("„\(Filtry.nazwaPrzejscia(v))” między wszystkimi klipami.")
                    }
                    .buttonStyle(.bordered).padding(.bottom)
                }
            }
            .navigationTitle("Przejście").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gotowe") { zamknij() } } }
        }
    }

    /// Ostatnia klatka klipu (koniec) albo pierwsza (początek) — z pamięci miniatur osi czasu.
    private func klatka(_ j: Int, koniec: Bool) -> UIImage? {
        guard m.projekt.klipy.indices.contains(j) else { return nil }
        let k = m.projekt.klipy[j]
        guard let md = m.media[k.m] else { return nil }
        return m.miniatury.obraz(md, md.typ == "obraz" ? 0 : (koniec ? max(k.od, k.koniec - 0.3) : k.od + 0.2))
    }
}

/// Zapętlony podgląd przejścia na dwóch klatkach (A → B): 0,5 s A, 0,8 s przejście, 0,5 s B. Przybliża efekty z serwera (xfade).
struct PodgladPrzejscia: View {
    let id: String
    let a: UIImage?
    let b: UIImage?

    var body: some View {
        TimelineView(.animation) { tl in
            let c = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8)
            let p = CGFloat(min(1, max(0, (c - 0.5) / 0.8)))
            let e = p * p * (3 - 2 * p)   // łagodne wejście i wyjście
            GeometryReader { g in
                efekt(e, g.size)
            }
        }
    }

    private func obraz(_ o: UIImage?, _ zapas: Color) -> some View {
        ZStack {
            zapas
            if let o { Image(uiImage: o).resizable().scaledToFill() }
        }
        .clipped()
    }

    private var A: some View { obraz(a, Color(red: 0.25, green: 0.35, blue: 0.55)) }
    private var B: some View { obraz(b, Color(red: 0.75, green: 0.55, blue: 0.2)) }

    @ViewBuilder private func efekt(_ e: CGFloat, _ r: CGSize) -> some View {
        let w = r.width, h = r.height
        switch id {
        case "brak":
            if e < 0.5 { A } else { B }
        case "przenikanie", "rozplyw":
            ZStack { A; B.opacity(e) }
        case "przesun", "wygladz":
            ZStack { A.offset(x: -w * e); B.offset(x: w * (1 - e)) }.clipped()
        case "wjazd_p":
            ZStack { A; B.offset(x: w * (1 - e)) }.clipped()
        case "wjazd_g":
            ZStack { A; B.offset(y: -h * (1 - e)) }.clipped()
        case "zoom":
            ZStack { B; A.scaleEffect(1 + e * 1.2).opacity(1 - e) }.clipped()
        case "blysk":
            ZStack { if e < 0.5 { A } else { B }; Color.white.opacity(1 - abs(e - 0.5) * 2) }
        case "ciemnosc":
            ZStack { if e < 0.5 { A } else { B }; Color.black.opacity(1 - abs(e - 0.5) * 2) }
        case "rozmycie", "piksele":
            ZStack { A.blur(radius: e * 12); B.blur(radius: (1 - e) * 12).opacity(e) }.clipped()
        case "kolo":
            ZStack { A; B.mask(Circle().frame(width: hypot(w, h) * e, height: hypot(w, h) * e)) }
        case "kolo_zam":
            ZStack { B; A.mask(Circle().frame(width: hypot(w, h) * (1 - e), height: hypot(w, h) * (1 - e))) }
        case "okno":
            ZStack { A; B.mask(Rectangle().frame(width: w * e, height: h * e)) }
        case "drzwi":
            ZStack { A; B.mask(Rectangle().frame(width: w * e, height: h)) }
        case "zaslona_l":
            ZStack(alignment: .leading) { A; B.mask(alignment: .leading) { Rectangle().frame(width: w * e) } }
        case "zaslona_g":
            ZStack(alignment: .bottom) { A; B.mask(alignment: .bottom) { Rectangle().frame(height: h * e) } }
        case "skos":
            ZStack { A; B.mask(Rectangle().frame(width: w * 3, height: h * 3).rotationEffect(.degrees(35)).offset(x: -w * 2.2 + w * 3.2 * e)) }
        case "radar":
            ZStack { A; B.mask(Wycinek(kat: e)) }
        case "sciskanie":
            ZStack { if e < 0.5 { A.scaleEffect(x: 1, y: 1 - e * 2) } else { B.scaleEffect(x: 1, y: (e - 0.5) * 2) } }.clipped()
        case "paski":
            ZStack { A; B.mask(VStack(spacing: 0) { ForEach(0..<6, id: \.self) { _ in Rectangle().frame(height: h / 6 * e).frame(height: h / 6) } }) }
        default:
            ZStack { A; B.opacity(e) }
        }
    }
}

/// Wycinek koła od godziny 12 zgodnie z ruchem wskazówek (przejście „Radar”).
struct Wycinek: Shape {
    var kat: CGFloat
    func path(in r: CGRect) -> Path {
        Path { p in
            let c = CGPoint(x: r.midX, y: r.midY), R = hypot(r.width, r.height)
            p.move(to: c)
            p.addArc(center: c, radius: R, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * Double(kat)), clockwise: false)
            p.closeSubpath()
        }
    }
}

/// Belka TVML jak w transmisjach i w gotowej rolce (tvml_live_belka_png): czerwony klin z białym logo i białą kreską,
/// czerwony pas — kto, biały pas — funkcja. Wymiary w px filmu (krótszy bok 1080) × u.
struct BelkaTVML: View {
    let t: String
    let u: CGFloat
    let szerokosc: CGFloat
    private let czerwony = Color(red: 0xc2 / 255, green: 0x20 / 255, blue: 0x21 / 255)

    var body: some View {
        let linie = t.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        let kto = linie.first ?? "", fun = linie.dropFirst().joined(separator: " ")
        ZStack(alignment: .topLeading) {
            // Pas 1: kto (od x=150, y=26–126), skos 57 px
            Text(kto).font(.system(size: 50 * u, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                .padding(.leading, 170 * u).padding(.trailing, 70 * u)
                .frame(height: 100 * u)
                .background(Skos(skos: 57 * u).fill(czerwony))
                .offset(x: 150 * u, y: 26 * u)
            // Pas 2: funkcja (y=126–214), biały na czerwonym brzegu
            if !fun.isEmpty {
                Text(fun).font(.system(size: 42 * u)).foregroundStyle(Color(white: 0.18)).lineLimit(1)
                    .padding(.leading, 214 * u).padding(.trailing, 81 * u)
                    .frame(height: 88 * u)
                    .background(ZStack(alignment: .leading) {
                        Skos(skos: 50 * u).fill(czerwony)
                        Skos(skos: 50 * u).fill(Color.white).padding(.trailing, 11 * u)
                    })
                    .offset(x: 150 * u, y: 126 * u)
            }
            // Klin z logo
            Path { p in
                p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: 225 * u, y: 0))
                p.addLine(to: CGPoint(x: 347 * u, y: 214 * u)); p.addLine(to: CGPoint(x: 0, y: 214 * u)); p.closeSubpath()
            }.fill(czerwony)
            Path { p in
                p.move(to: CGPoint(x: 225 * u, y: 0)); p.addLine(to: CGPoint(x: 236 * u, y: 0))
                p.addLine(to: CGPoint(x: 358 * u, y: 214 * u)); p.addLine(to: CGPoint(x: 347 * u, y: 214 * u)); p.closeSubpath()
            }.fill(Color.white)
            Image("LogoAntenowe").resizable().scaledToFit().frame(width: 228 * u).offset(x: 14 * u, y: 54 * u)
        }
        .frame(width: szerokosc, height: 214 * u, alignment: .topLeading)
        .clipped()
    }
}

/// Prostokąt ze skośnym prawym bokiem (góra krótsza o `skos`).
struct Skos: Shape {
    let skos: CGFloat
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX - skos, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath()
        }
    }
}

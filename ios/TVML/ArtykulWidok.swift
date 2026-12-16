import SwiftUI
import AVFoundation
import MediaPlayer
import WebKit

/// Artykuł: baner zostaje u góry, pod nim „Wróć”, rozmiar tekstu i udostępnianie.
/// „Odsłuchaj” po lewej, ikony „Zapisz” i „Komentarze” po prawej, tagi na samym końcu.
struct ArtykulWidok: View {
    @EnvironmentObject private var m: Magazyn
    @Environment(\.dismiss) private var wroc
    @Environment(\.scenePhase) private var faza
    @Environment(\.horizontalSizeClass) private var klasa
    /// iPad: tekst w wygodnej szerokości, duże zdjęcie, obok najnowsze wiadomości (UkladIPada.swift)
    @State private var szerokosc: CGFloat = 0
    private var szeroki: Bool { UkladIPada.szeroki(klasa, szerokosc) }
    let poczatkowy: Artykul
    @State private var pelny: Artykul?
    @StateObject private var lektor = Lektor()
    @Environment(\.wiekszeOdstepy) private var odstepy
    /// „Aa”: rozmiar tekstu całej aplikacji (Dostepnosc.swift); wcześniej trzy rozmiary tylko dla artykułów
    @State private var panelTekstu = false
    /// przeglądarka zdjęć: wszystkie zdjęcia artykułu, od stukniętego (PrzegladZdjec.swift)
    @State private var zdjecie: WybraneZdjecie?
    @State private var postep: CGFloat = 0
    @State private var komentarze = false
    @State private var film: String?
    /// Polski oryginał przetłumaczonego artykułu, gdy czytelnik o niego poprosi (app.originalPolish).
    @State private var oryginal: Artykul?

    private var a: Artykul { oryginal ?? pelny ?? poczatkowy }
    private var zrodlo: Artykul? { oryginal ?? pelny }
    /// Tekst po polsku przy wybranym innym języku: tłumaczenie w przygotowaniu albo oryginał na życzenie.
    private var poPolsku: Bool { !Jezyk.polski && (oryginal != nil || zrodlo?.tlumaczenieWToku == true) }
    /// Serwer tłumaczy artykuł teraz (translationEta "now"): pobieramy go ponownie, póki ekran jest widoczny.
    private var czekaNaTlumaczenie: Bool { oryginal == nil && pelny?.tlumaczenieZaChwile == true }
    /// tekst artykułu przy 100%; rośnie z rozmiarem tekstu aplikacji albo telefonu
    private var wielkosc: CGFloat { 18 }

    /// Adres zdjęcia artykułu (ten sam, co w treści, więc to samo zdjęcie nie pojawi się dwa razy).
    private var idGlownego: String {
        a.obraz.isEmpty ? "glowne" : (URL(string: a.obraz, relativeTo: Siec.baza)?.absoluteString ?? a.obraz)
    }

    /// Zdjęcia do przeglądarki: zdjęcie artykułu, potem zdjęcia i galerie z treści po kolei.
    private var zdjeciaArtykulu: [ZdjeciePelne] {
        var lista: [ZdjeciePelne] = []
        if a.miniatura(1200) != nil {
            let duze = a.obraz.isEmpty ? a.miniatura(1200) : Siec.obraz(idGlownego, szerokosc: 2000)
            lista.append(ZdjeciePelne(id: idGlownego, adres: duze, podpis: a.zrodloZdjecia, opis: ""))
        }
        if let z = zrodlo, m.wlaczonaJawnie("articleBlocks"), !z.bloki.isEmpty {
            lista += BlokTresci.zdjecia(z.bloki)
        } else if let tresc = zrodlo?.tresc {
            for blok in Html.bloki(tresc) {
                if case .obraz(let u) = blok {
                    lista.append(ZdjeciePelne(id: u.absoluteString, adres: Siec.obraz(u.absoluteString, szerokosc: 2000), podpis: "", opis: ""))
                }
            }
        }
        return ZdjeciePelne.bezPowtorzen(lista)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button { wroc() } label: {
                    HStack(spacing: 2) { Image(systemName: "chevron.left"); Text(Napisy.t("app.back", "Wróć")) }
                        .font(.system(size: 15, weight: .bold))
                        .padding(.horizontal, 10).frame(height: 44)
                }
                Spacer()
                Button { panelTekstu = true } label: {
                    Text("Aa").font(.system(size: 15, weight: .bold)).frame(width: 44, height: 44)
                }
                .accessibilityLabel(Napisy.t("app.textSize", "Rozmiar tekstu"))
                .accessibilityValue(Dostepnosc.opisRozmiaru(Dostepnosc.stopien))
                ShareLink(item: a.link, subject: Text(a.tytul)) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                }
                .accessibilityLabel(Napisy.t("app.share", "Udostępnij"))
            }
            .foregroundStyle(Barwy.tekst)
            .padding(.horizontal, 4)
            .background(Barwy.karta)
            .overlay(alignment: .bottomLeading) {
                GeometryReader { g in Barwy.zloto.frame(width: g.size.width * postep, height: 3) }
                    .frame(height: 3).offset(y: 1)
            }

            ScrollView {
                HStack(alignment: .top, spacing: 32) {
                VStack(alignment: .leading, spacing: 14) {
                    EtykietaKategorii(artykul: a)
                    Text(a.tytul)
                        .czcionkaNaglowka(wielkosc + 10)
                        .foregroundStyle(Barwy.tekst)
                        .environment(\.locale, poPolsku ? Locale(identifier: "pl_PL") : Jezyk.locale())
                    HStack(spacing: 10) {
                        Text(inicjaly(a.autor))
                            .czcionka(13, .bold).foregroundStyle(.white)
                            .frame(width: 36, height: 36).background(Barwy.granat, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.autor.isEmpty ? Napisy.t("app.newsroom", "Redakcja TVML") : a.autor).czcionka(14, .bold).foregroundStyle(Barwy.tekst)
                            Text(opisDaty).czcionka(12).foregroundStyle(Barwy.slaby)
                        }
                    }
                    if oryginal != nil || pelny?.przetlumaczony == true {
                        Button {
                            if oryginal != nil { oryginal = nil } else { Task { oryginal = await m.artykul(poczatkowy.id, jezyk: "pl") } }
                        } label: {
                            Label(oryginal == nil ? Napisy.t("app.originalPolish", "Pokaż oryginał po polsku") : Napisy.t("app.showTranslation", "Pokaż tłumaczenie"),
                                  systemImage: "globe")
                                .czcionka(13, .semibold).foregroundStyle(Barwy.link)
                        }
                    }
                    HStack(spacing: 8) {
                        // lektor czyta w języku pokazanego tekstu: oryginał po polsku, tłumaczenie po ukraińsku albo angielsku
                        // lektor wyłączony w panelu (config.features.tts, TVML 2.4): bez przycisku
                        if m.wlaczona("tts") {
                        Button { lektor.przelacz(tekstDoCzytania, jezyk: a.przetlumaczony ? Jezyk.biezacy : "pl", tytul: a.tytul) } label: {
                            Label(lektor.mowi ? Napisy.t("app.stopListening", "Zatrzymaj") : Napisy.t("app.listen", "Odsłuchaj"),
                                  systemImage: lektor.mowi ? "stop.fill" : "speaker.wave.2")
                                .czcionka(13, .semibold)
                                .padding(.horizontal, 14).frame(minHeight: 40)
                                // jak „Zapisz” i „Komentarze” obok, w kolorach dnia i nocy (Karol 24.11: „Przycisk jest
                                // niepasujący”, „I musi być na tryb dzień noc”); w czasie czytania w kolorze odnośnika
                                .foregroundStyle(lektor.mowi ? Barwy.link : Barwy.tekst)
                                .background(lektor.mowi ? Barwy.link.opacity(0.1) : Color.clear, in: Capsule())
                                .overlay(Capsule().stroke(lektor.mowi ? Barwy.link : Barwy.ramka))
                        }
                        }
                        Spacer()
                        Button { m.przelaczZapis(a) } label: {
                            Image(systemName: m.zapisane.contains(a.id) ? "bookmark.fill" : "bookmark")
                                .frame(width: 44, height: 40)
                                .overlay(Capsule().stroke(Barwy.ramka))
                        }
                        .accessibilityLabel(m.zapisane.contains(a.id) ? Napisy.t("app.unsave", "Usuń z zapisanych") : Napisy.t("app.save", "Zapisz"))
                        Button { komentarze = true } label: {
                            Image(systemName: "bubble.left")
                                .frame(width: 44, height: 40)
                                .overlay(Capsule().stroke(Barwy.ramka))
                        }
                        .accessibilityLabel(Napisy.t("app.comments", "Komentarze") + ": \(a.komentarze)")
                    }
                    .foregroundStyle(Barwy.tekst)

                    VStack(alignment: .leading, spacing: 6) {
                        Color.clear.frame(height: szeroki ? 420 : 220).frame(maxWidth: .infinity)
                            .overlay { Obraz(url: a.miniatura(1200)) }
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .powiekszaZdjecie(idGlownego, opis: NapisyPogody.t("app.photo.article", "Zdjęcie artykułu", "Article photo", "Фото статті"))
                        if !a.zrodloZdjecia.isEmpty {
                            Text(a.zrodloZdjecia).czcionka(12).foregroundStyle(Barwy.slaby)
                        }
                    }

                    if zrodlo?.tlumaczenieWToku == true && !Jezyk.polski {
                        // jedno zdanie zwykłym tekstem, bez paska i ikony ostrzeżenia
                        Text(zrodlo?.tlumaczenieZaChwile == true
                             ? Napisy.t("app.translationPendingNow", "Tłumaczenie w przygotowaniu, za chwilę. Poniżej oryginalna wersja po polsku.")
                             : zrodlo?.tlumaczenieRano == true
                             ? Napisy.t("app.translationPendingNight", "Tłumaczenie w przygotowaniu, będzie rano. Poniżej oryginalna wersja po polsku.")
                             : Napisy.t("app.translationPending", "Tłumaczenie w przygotowaniu. Poniżej oryginalna wersja po polsku."))
                            .czcionka(13).foregroundStyle(Barwy.slaby)
                    }
                    if let z = zrodlo, m.wlaczonaJawnie("articleBlocks"), !z.bloki.isEmpty {
                        // TVML 2.5: treść w blokach (pogrubienia, linki, tabele, galerie, cytaty); nieznany blok z html
                        BlokiTresciWidok(bloki: z.bloki, wielkosc: wielkosc, pogrubPierwszy: true)
                            .environment(\.locale, poPolsku ? Locale(identifier: "pl_PL") : Jezyk.locale())
                    } else if let tresc = zrodlo?.tresc {
                        ForEach(Array(Html.bloki(tresc).enumerated()), id: \.offset) { i, blok in
                            switch blok {
                            case .akapit(let t):
                                Text(t)
                                    .czcionka(wielkosc, i == 0 ? .semibold : .regular)
                                    .lineSpacing(wielkosc * (odstepy ? 0.8 : 0.4))
                                    .tracking(odstepy ? wielkosc * 0.04 : 0)
                                    .foregroundStyle(Barwy.tekst)
                                    .textSelection(.enabled)
                                    .environment(\.locale, poPolsku ? Locale(identifier: "pl_PL") : Jezyk.locale())
                            case .srodtytul(let t):
                                Text(t).czcionkaNaglowka(wielkosc + 4).foregroundStyle(Barwy.tekst)
                                    .environment(\.locale, poPolsku ? Locale(identifier: "pl_PL") : Jezyk.locale())
                            case .obraz(let u):
                                Color.clear.frame(height: 220).frame(maxWidth: .infinity)
                                    .overlay { Obraz(url: Siec.obraz(u.absoluteString, szerokosc: 1200)) }
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                    .powiekszaZdjecie(u.absoluteString)
                            case .film(let id):
                                Button { film = id } label: {
                                    ZStack {
                                        Obraz(url: URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg"))
                                        Image(systemName: "play.circle.fill").font(.system(size: 54)).foregroundStyle(.white, Barwy.zloto)
                                    }
                                    .frame(height: 200).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 14))
                                }
                                .accessibilityLabel(Napisy.t("app.playVideo", "Odtwórz film"))
                            }
                        }
                    } else {
                        Text(a.lead).czcionka(wielkosc, .semibold).foregroundStyle(Barwy.tekst)
                        ProgressView().frame(maxWidth: .infinity)
                    }

                    if !a.tagi.isEmpty {
                        FlowTagi(tagi: a.tagi)
                            .padding(.top, 12)
                            .overlay(alignment: .top) { Barwy.ramka.frame(height: 1) }
                    }
                }
                .frame(maxWidth: szeroki ? 760 : .infinity, alignment: .leading)
                // iPad na całym ekranie: obok tekstu najnowsze wiadomości, jak boczna kolumna tvml.pl
                if szeroki && szerokosc >= 900 {
                    PanelNajnowszych(biezacy: a.id)
                        .frame(width: UkladIPada.boczna(szerokosc))
                }
                }
                .padding(szeroki ? 24 : 18)
                .frame(maxWidth: .infinity)
            }
            // zdjęcia artykułu i treści otwierają jedną przeglądarkę ze wszystkimi zdjęciami
            .environment(\.otworzZdjecie, OtworzZdjecie { zdjecie = WybraneZdjecie(id: $0) })
            .background {
                ZStack {
                    Color.clear
                        .fullScreenCover(item: $zdjecie) { w in PrzegladZdjec(zdjecia: zdjeciaArtykulu, start: w.id).environmentObject(m) }
                    Color.clear
                        .sheet(isPresented: $panelTekstu) { PanelTekstu() }
                }
            }
            .mierzSzerokosc($szerokosc)
            .onScrollGeometryChange(for: CGFloat.self) { g in
                let zakres = g.contentSize.height - g.containerSize.height
                return zakres > 0 ? min(1, max(0, g.contentOffset.y / zakres)) : 0
            } action: { _, nowy in postep = nowy }
        }
        .background(Barwy.karta)
        .toolbar(.hidden, for: .navigationBar)
        .task { if pelny == nil { pelny = await m.artykul(poczatkowy.id) } }
        .onDisappear { lektor.zatrzymaj() }
        // tłumaczenie od razu (API 1.8.1): co 4,5 s, najwyżej ok. 90 s; po zamknięciu ekranu .task się kończy
        .task(id: czekaNaTlumaczenie) {
            guard czekaNaTlumaczenie else { return }
            for _ in 0..<20 {
                try? await Task.sleep(for: .seconds(4.5))
                if Task.isCancelled { return }
                // gotowe albo serwer zmienił termin (hour, morning): podmiana tytułu i treści bez przeładowania ekranu
                if let a = await m.artykul(poczatkowy.id), !a.tlumaczenieZaChwile { pelny = a; return }
            }
        }
        // tłumaczenie mogło być gotowe, gdy aplikacja była w tle
        .onChange(of: faza) { _, nowa in
            guard nowa == .active, oryginal == nil, pelny?.tlumaczenieWToku == true else { return }
            Task { if let a = await m.artykul(poczatkowy.id) { pelny = a } }
        }
        .sheet(isPresented: $komentarze) { KomentarzeWidok(artykul: a) }
        .fullScreenCover(item: Binding(get: { film.map { FilmId(id: $0) } }, set: { film = $0?.id })) { f in
            Odtwarzacz(adres: URL(string: "https://www.youtube-nocookie.com/embed/\(f.id)?playsinline=1&rel=0")!)
        }
    }

    private var opisDaty: String {
        var czesci: [String] = []
        if let d = a.data { czesci.append(d.formatted(.dateTime.day().month(.wide).year().locale(Jezyk.locale()))) }
        let slowa = (zrodlo?.tresc.map { Html.tekst($0) } ?? a.lead).split(separator: " ").count
        czesci.append(Napisy.t("app.readingMinutes", "czytanie ok. {n} min", n: max(1, slowa / 200)))
        if a.odslony > 0 { czesci.append(Napisy.liczba("app.views", a.odslony, ["one": "{n} odsłona", "few": "{n} odsłony", "many": "{n} odsłon"])) }
        return czesci.joined(separator: " · ")
    }

    private var tekstDoCzytania: String {
        let tresc = zrodlo?.tresc.map { Html.akapity($0).joined(separator: "\n") } ?? a.lead
        return a.tytul + ".\n" + tresc
    }

    private func inicjaly(_ s: String) -> String {
        let litery = s.split(separator: " ").compactMap(\.first).prefix(2)
        return litery.isEmpty ? "TV" : String(litery).uppercased()
    }
}

struct FilmId: Identifiable { let id: String }

struct FlowTagi: View {
    let tagi: [String]
    var body: some View {
        FlowUklad(odstep: 6) {
            ForEach(tagi, id: \.self) { t in
                Text("#" + t)
                    .czcionka(12, .semibold)
                    .foregroundStyle(Barwy.link)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Barwy.link.opacity(0.1), in: Capsule())
            }
        }
    }
}

/// Prosty układ, który zawija elementy do następnej linii.
struct FlowUklad: Layout {
    var odstep: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let szer = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, wiersz: CGFloat = 0
        for s in subviews {
            let r = s.sizeThatFits(.unspecified)
            if x + r.width > szer, x > 0 { x = 0; y += wiersz + odstep; wiersz = 0 }
            x += r.width + odstep; wiersz = max(wiersz, r.height)
        }
        return CGSize(width: szer == .infinity ? x : szer, height: y + wiersz)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, wiersz: CGFloat = 0
        for s in subviews {
            let r = s.sizeThatFits(.unspecified)
            if x + r.width > b.maxX, x > b.minX { x = b.minX; y += wiersz + odstep; wiersz = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(r))
            x += r.width + odstep; wiersz = max(wiersz, r.height)
        }
    }
}

/// „Odsłuchaj”: czyta artykuł głosem telefonu w języku tekstu (pl, uk, en), także w tle i przy zablokowanym ekranie
/// (UIBackgroundModes: audio). Na ekranie blokady i w Centrum sterowania jest tytuł z „TVML” oraz pauza, wznowienie i stop.
@MainActor
final class Lektor: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var mowi = false
    private let syntezator = AVSpeechSynthesizer()
    private var tytul = ""

    override init() {
        super.init()
        syntezator.delegate = self
    }

    /// Głos dla języka tekstu (na telefonie są głosy pl-PL, uk-UA i en-GB).
    static func glos(_ jezyk: String) -> AVSpeechSynthesisVoice? {
        switch jezyk {
        case "uk": return AVSpeechSynthesisVoice(language: "uk-UA")
        case "en": return AVSpeechSynthesisVoice(language: "en-GB") ?? AVSpeechSynthesisVoice(language: "en-US")
        default: return AVSpeechSynthesisVoice(language: "pl-PL")
        }
    }

    func przelacz(_ tekst: String, jezyk: String, tytul: String) {
        if syntezator.isSpeaking { zatrzymaj(); return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        let wypowiedz = AVSpeechUtterance(string: tekst)
        wypowiedz.voice = Lektor.glos(jezyk)
        syntezator.speak(wypowiedz)
        mowi = true
        self.tytul = tytul
        pokazNaEkranieBlokady(gra: true)
        wlaczSterowanie()
    }

    func zatrzymaj() {
        syntezator.stopSpeaking(at: .immediate)
        mowi = false
        zakoncz()
    }

    private func pauza() {
        guard syntezator.isSpeaking, !syntezator.isPaused else { return }
        syntezator.pauseSpeaking(at: .word)
        pokazNaEkranieBlokady(gra: false)
    }

    private func wznow() {
        guard syntezator.isPaused else { return }
        syntezator.continueSpeaking()
        pokazNaEkranieBlokady(gra: true)
    }

    /// Tytuł artykułu na ekranie blokady i w Centrum sterowania.
    private func pokazNaEkranieBlokady(gra: Bool) {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: tytul,
            MPMediaItemPropertyArtist: "TVML",
            MPNowPlayingInfoPropertyPlaybackRate: gra ? 1.0 : 0.0
        ]
    }

    /// Pauza, wznowienie i stop z ekranu blokady, słuchawek i Centrum sterowania.
    private var sterowanie = false
    private func wlaczSterowanie() {
        guard !sterowanie else { return }
        sterowanie = true
        let c = MPRemoteCommandCenter.shared()
        c.pauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.pauza() }
            return .success
        }
        c.playCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.wznow() }
            return .success
        }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.syntezator.isPaused { self.wznow() } else { self.pauza() }
            }
            return .success
        }
        c.stopCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.zatrzymaj() }
            return .success
        }
    }

    private func zakoncz() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in
            self.mowi = false
            self.zakoncz()
        }
    }
}

/// Komentarze czytelników (zatwierdzone przez redakcję). Dodawanie z aplikacji przyjdzie z nowym API.
struct KomentarzeWidok: View {
    @Environment(\.dismiss) private var zamknij
    @Environment(\.openURL) private var otworzAdres
    let artykul: Artykul
    @State private var lista: [Slownik] = []
    @State private var laduje = true
    @State private var bezPoczty = false

    var body: some View {
        NavigationStack {
            List {
                if laduje { ProgressView() }
                else if lista.isEmpty { Text(Napisy.t("app.noComments", "Nie ma jeszcze komentarzy.")).foregroundStyle(Barwy.slaby) }
                ForEach(Array(lista.enumerated()), id: \.offset) { _, k in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(autor(k)).czcionka(14, .bold)
                            Spacer()
                            // zgłoszenie nieodpowiedniego komentarza trafia do redakcji, która moderuje komentarze w panelu
                            Button { zglos(k) } label: { Image(systemName: "flag").font(.system(size: 13)) }
                                .buttonStyle(.borderless)
                                .foregroundStyle(Barwy.slaby)
                                .accessibilityLabel(Napisy.t("app.reportComment", "Zgłoś komentarz"))
                        }
                        Text(tresc(k)).czcionka(15)
                        Text(k.s("created_at").isEmpty ? k.s("date") : k.s("created_at")).czcionka(12).foregroundStyle(Barwy.slaby)
                    }
                    .padding(.vertical, 4)
                }
                Section {
                    Link(Napisy.t("app.addComment", "Dodaj komentarz na tvml.pl"), destination: artykul.link)
                } footer: {
                    if !lista.isEmpty { Text(Napisy.t("app.reportCommentHint", "Komentarz łamie zasady? Stuknij chorągiewkę, a zgłoszenie trafi do redakcji TVML.")) }
                }
            }
            .alert(Napisy.t("app.reportComment", "Zgłoś komentarz"), isPresented: $bezPoczty) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(Napisy.t("app.reportCommentMail", "Napisz do redakcji: redakcja@tvml.pl"))
            }
            .navigationTitle(Napisy.t("app.comments", "Komentarze"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(Napisy.t("app.done", "Gotowe")) { zamknij() } } }
            .task {
                let j = try? await Siec.json("tvml-db.php?action=get-comments&post_id=\(artykul.id)")
                if let l = j as? [Slownik] { lista = l }
                else if let d = j as? Slownik { lista = d.lista("comments").isEmpty ? d.lista("items") : d.lista("comments") }
                laduje = false
            }
        }
    }

    private func autor(_ k: Slownik) -> String { k.s("author_name").isEmpty ? k.s("author") : k.s("author_name") }
    private func tresc(_ k: Slownik) -> String { Html.tekst(k.s("content").isEmpty ? k.s("text") : k.s("content")) }

    private func zglos(_ k: Slownik) {
        let id = k.s("id")
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = "redakcja@tvml.pl"
        c.queryItems = [
            URLQueryItem(name: "subject", value: "Zgłoszenie komentarza" + (id.isEmpty ? "" : " nr \(id)")),
            URLQueryItem(name: "body", value: "Artykuł: \(artykul.tytul)\n\(artykul.link.absoluteString)\n\nKomentarz (\(autor(k))):\n\(tresc(k))\n\nDlaczego zgłaszam:\n")
        ]
        guard let adres = c.url else { bezPoczty = true; return }
        otworzAdres(adres) { otwarte in if !otwarte { bezPoczty = true } }
    }
}

// Odtwarzacz filmów z YouTube: OdtwarzaczFilmu.swift (pełny ekran w poziomie, nasz pasek).

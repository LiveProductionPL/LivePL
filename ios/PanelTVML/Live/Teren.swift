// Praca w terenie (Karol 15.12: „wszystko z telefonu na tym etapie”): goście i notatki przygotowane wcześniej, wybór mikrofonu,
// bateria i miejsce, ważne momenty, blokada ekranu i próba przed startem. Tak samo w „Na żywo z telefonu” i w „Do studia”.
// Wszystko zostaje w telefonie; na serwer idą tylko belki gości i znaczniki ważnych momentów.
import AVFoundation
import AVKit
import SwiftUI

struct WynikProby: Identifiable {
    let id = UUID()
    let plik: URL
    /// Puste = wszystko w porządku.
    let uwagi: [String]
}

struct Mikrofon: Identifiable, Equatable {
    let id: String
    let nazwa: String
}

@MainActor
final class Teren: ObservableObject {
    @Published var bateria: Int?
    @Published var laduje = false
    /// Na ile minut nagrania starczy miejsca.
    @Published var minutMiejsca: Int?
    @Published var slabeLacze = false
    @Published var mikrofon = ""
    @Published var mikrofony: [Mikrofon] = []
    /// Zewnętrzny mikrofon wypadł w trakcie.
    @Published var mikrofonOdpadl = false
    /// Od kiedy kamera stoi (rozmowa telefoniczna, inna aplikacja).
    @Published var przerwaOd: Date?
    @Published var info = ""
    @Published var probaZostalo: Int?
    @Published var wynikProby: WynikProby?
    @Published var goscie: [LiveBelka] {
        didSet { if let d = try? JSONEncoder().encode(goscie) { UserDefaults.standard.set(d, forKey: "tvml_live_goscie") } }
    }
    @Published var notatki: String { didSet { UserDefaults.standard.set(notatki, forKey: "tvml_live_notatki") } }
    private var zewnetrzny = false
    private var infoNr = 0

    init() {
        goscie = UserDefaults.standard.data(forKey: "tvml_live_goscie").flatMap { try? JSONDecoder().decode([LiveBelka].self, from: $0) } ?? []
        notatki = UserDefaults.standard.string(forKey: "tvml_live_notatki") ?? ""
    }

    var gotowiGoscie: [LiveBelka] { goscie.filter { !($0.kto + $0.funkcja).trimmingCharacters(in: .whitespaces).isEmpty } }
    var goscieJson: [[String: String]] { gotowiGoscie.map { ["id": $0.id, "kto": $0.kto, "funkcja": $0.funkcja] } }
    static func nowyId() -> String { "b" + String(UUID().uuidString.lowercased().filter(\.isHexDigit).prefix(6)) }

    /// Krótka wiadomość na środku obrazu.
    func powiedz(_ s: String, sekund: Double = 2.5) {
        infoNr += 1
        let n = infoNr
        info = s
        Task { try? await Task.sleep(for: .seconds(sekund)); if n == infoNr { info = "" } }
    }

    /// Bateria, miejsce i łącze, co kilka sekund.
    func sprawdz(slabe: Bool) {
        let u = UIDevice.current
        if !u.isBatteryMonitoringEnabled { u.isBatteryMonitoringEnabled = true }
        let b: Int? = u.batteryLevel < 0 ? nil : Int((u.batteryLevel * 100).rounded())
        if b != bateria { bateria = b }
        let l = u.batteryState == .charging || u.batteryState == .full
        if l != laduje { laduje = l }
        if slabe != slabeLacze { slabeLacze = slabe }
        if let k = PlikSurowki.katalog(),
           let w = try? k.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage {
            // Nagrywanie staje przy 1,5 GB wolnego, a minuta zajmuje około 46 MB.
            let minut = max(0, Int((w - 1_500_000_000) / 46_000_000))
            if minut != minutMiejsca { minutMiejsca = minut }
        }
    }

    // MARK: mikrofon

    private static func nazwa(_ p: AVAudioSessionPortDescription) -> String { p.portType == .builtInMic ? "Mikrofon telefonu" : p.portName }

    func odswiezMikrofon(_ powod: AVAudioSession.RouteChangeReason? = nil) {
        let s = AVAudioSession.sharedInstance()
        let lista = (s.availableInputs ?? []).map { Mikrofon(id: $0.uid, nazwa: Teren.nazwa($0)) }
        if lista != mikrofony { mikrofony = lista }
        guard let teraz = s.currentRoute.inputs.first else { return }
        let n = Teren.nazwa(teraz), zew = teraz.portType != .builtInMic, byl = mikrofon
        if n != byl { mikrofon = n }
        if zewnetrzny, !zew, powod == .oldDeviceUnavailable {
            mikrofonOdpadl = true
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            Task { try? await Task.sleep(for: .seconds(60)); mikrofonOdpadl = false }
        } else if zew {
            mikrofonOdpadl = false
            if !byl.isEmpty, n != byl { powiedz("Mikrofon: " + n) }
        }
        zewnetrzny = zew
    }

    func wybierzMikrofon(_ id: String) {
        let s = AVAudioSession.sharedInstance()
        guard let p = s.availableInputs?.first(where: { $0.uid == id }) else { return }
        try? s.setPreferredInput(p)
        mikrofonOdpadl = false
        Task { try? await Task.sleep(for: .milliseconds(400)); odswiezMikrofon() }
    }
}

@MainActor
private final class StanProby {
    var jest = false
    var uwagi: [String] = []
}

extension LiveModel {
    /// Kamera stanęła albo wróciła (rozmowa, inna aplikacja). Widzowie w tym czasie widzą planszę „Zaraz wracamy”.
    func kameraStoi(_ stoi: Bool) {
        if stoi { if teren.przerwaOd == nil { teren.przerwaOd = Date() }; return }
        guard let od = teren.przerwaOd else { return }
        teren.przerwaOd = nil
        let s = Int(Date().timeIntervalSince(od))
        if t?.trwa == true, s >= 3 { teren.powiedz("Obraz wrócił. Przerwa trwała " + String(format: "%d:%02d", s / 60, s % 60), sekund: 6) }
    }

    /// Goście dopisani w trakcie trafiają na listę belek (serwer pomija powtórki).
    func wyslijGosci() async {
        guard let id = t?.id, t?.trwa == true, !kam.isEmpty, !teren.gotowiGoscie.isEmpty else { return }
        if let j = try? await api.wyslij(["op": "dolacz", "id": id, "urz": urz, "belki": teren.goscieJson]), let n = try? api.transmisja(j) { t = n }
    }

    func waznyMoment() async {
        guard let id = t?.id else { return }
        do {
            t = try api.transmisja(try await api.wyslij(["op": "znacznik", "id": id]))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            teren.powiedz("Ważny moment zaznaczony")
        } catch { blad = error.localizedDescription }
    }

    /// Próba: 10 sekund z kamery i mikrofonu, do obejrzenia na miejscu. Nigdzie nie wychodzi.
    func proba() {
        guard teren.probaZostalo == nil else { return }
        teren.wynikProby = nil
        teren.probaZostalo = 10
        let stan = StanProby()
        kamera.probaStart { [weak self] u in
            Task { @MainActor in
                stan.jest = true
                guard let self, self.teren.probaZostalo != nil else { return }
                self.teren.probaZostalo = nil
                guard let u else { self.blad = "Próba się nie nagrała. Spróbuj jeszcze raz."; return }
                self.teren.wynikProby = WynikProby(plik: u, uwagi: stan.uwagi)
            }
        }
        Task { [weak self] in await self?.pilnujProby(stan) }
    }

    private func pilnujProby(_ stan: StanProby) async {
        var glos = -90.0, ostatni = 0, nieostre = 0, ciemne = 0, pomiary = 0
        let od = Date()
        while !stan.jest, teren.probaZostalo != nil {
            let z = kamera.aparat.miara
            glos = max(glos, z.mik ?? -90)
            pomiary += 1
            if z.nieostro { nieostre += 1 }
            if let j = z.jasn, j < 0.17 { ciemne += 1 }
            var u: [String] = []
            if glos < -42 { u.append("Prawie nie słychać głosu. Podejdź bliżej mikrofonu albo wybierz inny.") }
            else if glos > -1 { u.append("Dźwięk jest za głośny i się przesterowuje.") }
            if nieostre * 2 > pomiary { u.append("Obraz jest nieostry.") }
            if ciemne * 2 > pomiary { u.append("Jest za ciemno.") }
            stan.uwagi = u
            let s = Int(Date().timeIntervalSince(od))
            if s != ostatni { ostatni = s; teren.probaZostalo = max(0, 10 - s) }
            if s > 15 {
                kamera.probaPrzerwij()
                teren.probaZostalo = nil
                blad = "Próba się nie nagrała. Spróbuj jeszcze raz."
                return
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }
}

// MARK: - Podpięcie do ekranu „Na żywo”

struct OslonaTerenu: ViewModifier {
    @ObservedObject var m: LiveModel
    @Binding var zablokowany: Bool

    private var trwa: Bool { m.t?.trwa == true }

    func body(content: Content) -> some View {
        content
            .overlay { if zablokowany { BlokadaEkranu { zablokowany = false } } }
            // Pierwszy ruch od krawędzi nie wyprowadza z transmisji, dopiero drugi (Karol 15.12: „zablokuj możliwość wyjścia z live”).
            .defersSystemGestures(on: trwa ? .all : [])
            .persistentSystemOverlays(trwa ? .hidden : .automatic)
            .onChange(of: trwa) { _, t in if !t { zablokowany = false } }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { n in
                let p = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap { AVAudioSession.RouteChangeReason(rawValue: $0) }
                m.teren.odswiezMikrofon(p)
            }
            .task {
                m.teren.odswiezMikrofon()
                while !Task.isCancelled {
                    m.teren.sprawdz(slabe: m.slabeLacze)
                    try? await Task.sleep(for: .seconds(3))
                }
            }
            .fullScreenCover(item: Binding(get: { m.teren.wynikProby }, set: { m.teren.wynikProby = $0 })) { w in
                OgladanieProby(wynik: w, meta: m.t?.tryb == "live" ? m.metaTekst : nil, proporcje: m.t?.format == "pionowy" ? 9.0 / 16.0 : 16.0 / 9.0,
                               jeszczeRaz: { m.teren.wynikProby = nil; m.proba() }, zamknij: { m.teren.wynikProby = nil })
            }
    }
}

/// Komunikaty na środku obrazu.
struct KomunikatyTerenu: View {
    @ObservedObject var teren: Teren
    let naAntenie: Bool
    var body: some View {
        if teren.przerwaOd != nil { napis(naAntenie ? "Kamera stoi. Widzowie widzą „Zaraz wracamy”" : "Kamera stoi. Obraz wróci sam", Kolory.hex(0x8A1715)) }
        if let s = teren.probaZostalo { napis("Próba, mów coś: \(s)", Kolory.hex(0x1F62D0)) }
        if !teren.info.isEmpty { napis(teren.info, nil) }
    }
    private func napis(_ s: String, _ kolor: Color?) -> some View {
        Text(s).font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(.white).multilineTextAlignment(.center)
            .padding(.horizontal, 14).padding(.vertical, 9).szklo(12, kolor)
    }
}

// MARK: - Przyciski na obrazie

struct PrzyciskiObrazu: View {
    @ObservedObject var m: LiveModel
    let t: Transmisja
    let wysokosc: CGFloat
    let kamera: () -> Void
    let zablokuj: () -> Void

    private var niski: Bool { wysokosc < 280 }

    var body: some View {
        VStack(spacing: niski ? 5 : 8) {
            przycisk("camera.aperture", "Kamera", "Ustawienia kamery", kamera)
            if t.stan == "nadaje" {
                przycisk("star.fill", "Moment", "Zaznacz ważny moment") { Task { await m.waznyMoment() } }
            } else if t.stan == "gotowa" {
                przycisk("record.circle", "Próba", "Próba, 10 sekund nagrania") { m.proba() }.disabled(m.teren.probaZostalo != nil)
            }
            przycisk("lock.fill", "Blokada", "Zablokuj ekran przed dotknięciem", zablokuj)
        }
        .padding(10)
    }

    private func przycisk(_ ikona: String, _ nazwa: String, _ opis: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            VStack(spacing: 2) {
                Image(systemName: ikona).font(niski ? .body.weight(.semibold) : .title3.weight(.semibold))
                if !niski { Text(nazwa).font(.system(size: 11, weight: .semibold)).lineLimit(1) }
            }
            .foregroundStyle(.white).frame(width: niski ? 44 : 60, height: niski ? 44 : 52).szklo(niski ? 22 : 16, dotyk: true)
        }
        .buttonStyle(.plain).accessibilityLabel(opis)
    }
}

/// Bateria i miejsce: widać je dopiero, gdy zaczyna ich brakować.
struct StanTelefonu: View {
    @ObservedObject var teren: Teren
    var body: some View {
        if let b = teren.bateria, b <= 20, !teren.laduje { znak("battery.25percent", "\(b)%", pilne: b <= 10, opis: "Bateria \(b) procent") }
        if let x = teren.minutMiejsca, x < 20 {
            znak("internaldrive", x == 0 ? "Brak miejsca" : "\(x) min", pilne: x < 5, opis: x == 0 ? "Brak miejsca na nagranie" : "Miejsca na nagranie starczy na \(x) minut")
        }
    }
    private func znak(_ i: String, _ s: String, pilne: Bool, opis: String) -> some View {
        Label(s, systemImage: i).font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(.white).lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(pilne ? Kolory.hex(0xB3201B) : Kolory.hex(0x7A4B00), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .ignore).accessibilityLabel(opis)
    }
}

/// Notatki na obrazie: widzi je tylko operator.
struct KartkaNotatek: View {
    let tekst: String
    var body: some View {
        GeometryReader { g in
            ViewThatFits(in: .vertical) {
                napis
                ScrollView { napis }
            }
            .frame(width: g.size.width * 0.36)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
            .frame(maxHeight: g.size.height * 0.5, alignment: .top)
            .padding(.trailing, 80).padding(.top, 52)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Notatki, widzisz je tylko Ty")
    }
    private var napis: some View {
        Text(tekst).font(.callout.weight(.semibold)).foregroundStyle(.white).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
    }
}

// MARK: - Blokada przed przypadkowym dotknięciem

struct BlokadaEkranu: View {
    let odblokuj: () -> Void
    @State private var trzyma = false
    @State private var jasno = true
    @State private var dotyk = 0

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.black.opacity(0.001).ignoresSafeArea().contentShape(Rectangle()).onTapGesture { dotyk += 1 }.accessibilityHidden(true)
            klodka
        }
        .task(id: dotyk) {
            jasno = true
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { jasno = false }
        }
    }

    private var klodka: some View {
        Label(trzyma ? "Trzymaj…" : "Przytrzymaj, żeby odblokować", systemImage: trzyma ? "lock.open.fill" : "lock.fill")
            .font(.subheadline.weight(.bold)).foregroundStyle(trzyma ? Kolory.naZlotym : .white)
            .padding(.horizontal, 18).frame(minHeight: 60)
            .background(trzyma ? Kolory.zloty : Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 18))
            .scaleEffect(trzyma ? 1.05 : 1).opacity(jasno || trzyma ? 1 : 0.5)
            .animation(.easeOut(duration: 0.2), value: trzyma).animation(.easeOut(duration: 0.4), value: jasno)
            .onLongPressGesture(minimumDuration: 1, maximumDistance: 80, perform: {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                odblokuj()
            }, onPressingChanged: { trzyma = $0 })
            .padding(12)
            .accessibilityElement(children: .ignore).accessibilityLabel("Odblokuj ekran").accessibilityAddTraits(.isButton)
            .accessibilityAction { odblokuj() }
    }
}

// MARK: - Goście i notatki

/// Dwa małe przyciski na ekranie startowym, wspólne dla obu trybów.
struct PrzedWyjazdem: View {
    @ObservedObject var teren: Teren
    @AppStorage("tvml_live_cisza_ok") private var ciszaOk = false
    @State private var goscie = false
    @State private var cisza = false

    private var opisGosci: String {
        let n = teren.gotowiGoscie.count
        if n == 0 { return teren.notatki.isEmpty ? "Przygotuj wcześniej" : "Notatki gotowe" }
        return "Goście: \(n)" + (teren.notatki.isEmpty ? "" : ", są notatki")
    }

    var body: some View {
        HStack(spacing: 10) {
            przycisk("person.text.rectangle", "Goście i\u{00A0}notatki", opisGosci, uwaga: false) { goscie = true }
                .sheet(isPresented: $goscie) { GoscieINotatki(teren: teren) }
            przycisk("bell.slash.fill", "Cisza w\u{00A0}telefonie", ciszaOk ? "Ustawiona" : "Ustaw raz", uwaga: !ciszaOk) { cisza = true }
                .sheet(isPresented: $cisza) { CiszaWTelefonie() }
        }
    }

    private func przycisk(_ ikona: String, _ nazwa: String, _ opis: String, uwaga: Bool, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            VStack(alignment: .leading, spacing: 3) {
                Label(nazwa, systemImage: ikona).font(.subheadline.weight(.bold)).multilineTextAlignment(.leading)
                Text(opis).font(.footnote).foregroundStyle(uwaga ? Color.orange : Color.white.opacity(0.75)).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(12).foregroundStyle(.white).szklo(16, dotyk: true)
        }
        .buttonStyle(.plain)
    }
}

struct GoscieINotatki: View {
    @ObservedObject var teren: Teren
    var poZamknieciu: () -> Void = {}
    @Environment(\.dismiss) private var zamknij

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach($teren.goscie) { $g in
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("Imię i nazwisko", text: $g.kto).font(.headline)
                            TextField("Funkcja, na przykład: radna miasta", text: $g.funkcja).font(.subheadline)
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { teren.goscie.remove(atOffsets: $0) }
                    if teren.goscie.count < 20 {
                        Button { teren.goscie.append(LiveBelka(id: Teren.nowyId(), kto: "", funkcja: "")) } label: { Label("Dodaj gościa", systemImage: "plus") }
                    }
                } header: { Text("Goście") } footer: {
                    Text("W czasie transmisji wystarczy dotknąć nazwiska w zakładce Belki. W trybie „Do studia” lista trafia do reżysera. Wiersz usuniesz przesunięciem w lewo.")
                }
                Section {
                    TextField("Pytania, nazwiska, daty…", text: $teren.notatki, axis: .vertical).lineLimit(5...14)
                } header: { Text("Notatki") } footer: { Text("Widzisz je tylko Ty. Widzowie i reżyser ich nie zobaczą.") }
                if !teren.goscie.isEmpty || !teren.notatki.isEmpty {
                    Button("Wyczyść wszystko", role: .destructive) { teren.goscie = []; teren.notatki = "" }
                }
            }
            .navigationTitle("Goście i notatki").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gotowe") { zamknij() } } }
        }
        .preferredColorScheme(.dark)
        .onDisappear(perform: poZamknieciu)
    }
}

/// Notatki w trakcie: zakładka w „Na żywo z telefonu” i część panelu w „Do studia”.
struct PanelNotatek: View {
    @ObservedObject var m: LiveModel
    @AppStorage("tvml_live_notatki_obraz") private var naObrazie = true
    @State private var edycja = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Pokaż notatki na obrazie", isOn: $naObrazie).tint(.green)
            Text("Widzisz je tylko Ty. Widzowie ich nie zobaczą.").font(.footnote).foregroundStyle(.white.opacity(0.75))
            if !m.teren.notatki.isEmpty { Text(m.teren.notatki).font(.body).frame(maxWidth: .infinity, alignment: .leading).padding(12).szklo(14) }
            Button { edycja = true } label: { Label(m.teren.notatki.isEmpty ? "Dodaj notatki i gości" : "Zmień notatki i gości", systemImage: "square.and.pencil") }
                .buttonStyle(PrzyciskDuzy(tlo: nil, kolor: .white))
        }
        .sheet(isPresented: $edycja) { GoscieINotatki(teren: m.teren) { Task { await m.wyslijGosci() } } }
    }
}

// MARK: - Cisza: telefony, SMS-y i powiadomienia

/// iPhone nie pozwala aplikacji samej odciąć rozmów. Automatyzacja w Skrótach robi to za każdym razem, gdy otworzy się Panel.
struct CiszaWTelefonie: View {
    @AppStorage("tvml_live_cisza_ok") private var ciszaOk = false
    @Environment(\.dismiss) private var zamknij
    @Environment(\.openURL) private var otworz

    private let wlacz = ["Otwórz aplikację Skróty, wybierz na dole Automatyzacja i stuknij plus.", "Wybierz Aplikacja, wskaż Panel TVML i zostaw zaznaczone „Jest otwarta”.",
                         "Zaznacz uruchamianie od razu, bez pytania, i przejdź dalej.", "Dodaj czynność ustawiania skupienia: włącz Nie przeszkadzać."]
    private let wylacz = ["Zrób drugą automatyzację tak samo, ale zaznacz „Jest zamknięta”.", "W czynności wybierz wyłączenie Nie przeszkadzać."]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Rozmowy, SMS-y i powiadomienia ucichną same, gdy otworzysz Panel TVML. Na iPhonie trzeba to raz ustawić, bo system nie pozwala aplikacji zrobić tego za Ciebie.")
                    Button { otworz(URL(string: "shortcuts://")!) } label: { Label("Otwórz Skróty", systemImage: "arrow.up.forward.app") }
                }
                Section("Cisza po otwarciu Panelu") { kroki(wlacz, od: 1) }
                Section("Powrót dźwięków po zamknięciu") { kroki(wylacz, od: 5) }
                Section {
                    Toggle("Mam to ustawione", isOn: $ciszaOk).tint(.green)
                } footer: {
                    Text("W Ustawieniach, w części Skupienie, Nie przeszkadzać, wyłącz jeszcze powtarzające się połączenia i osoby z wyjątków. Gdyby mimo to ktoś się dodzwonił, widzowie zobaczą planszę „Zaraz wracamy”, a obraz wróci sam.")
                }
            }
            .navigationTitle("Cisza w telefonie").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gotowe") { zamknij() } } }
        }
        .preferredColorScheme(.dark)
    }

    private func kroki(_ k: [String], od: Int) -> some View {
        ForEach(Array(k.enumerated()), id: \.offset) { i, s in
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(i + od)").font(.headline).monospacedDigit().foregroundStyle(Kolory.zloty)
                Text(s)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Próba

struct OgladanieProby: View {
    let wynik: WynikProby
    /// Grafika programu (belka, logo) tylko w „Na żywo z telefonu”.
    let meta: String?
    let proporcje: CGFloat
    let jeszczeRaz: () -> Void
    let zamknij: () -> Void
    @State private var gracz = AVPlayer()

    var body: some View {
        GeometryReader { g in
            let poziomo = g.size.width > g.size.height
            let uklad = poziomo ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
            uklad {
                film.frame(maxWidth: .infinity, maxHeight: .infinity)
                ocena.frame(width: poziomo ? 250 : nil).frame(maxHeight: poziomo ? .infinity : 330)
            }
            .padding(14)
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear { gracz.replaceCurrentItem(with: AVPlayerItem(url: wynik.plik)); gracz.play() }
        .onDisappear { gracz.pause(); gracz.replaceCurrentItem(with: nil); try? FileManager.default.removeItem(at: wynik.plik) }
    }

    private var film: some View {
        VideoPlayer(player: gracz)
            .overlay { if let meta { GrafikaProgramu(meta: meta).allowsHitTesting(false) } }
            .aspectRatio(proporcje, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var ocena: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Próba").font(.title3.weight(.bold))
            if wynik.uwagi.isEmpty { Label("Obraz i dźwięk są w porządku.", systemImage: "checkmark.circle.fill").foregroundStyle(Kolory.zielony) }
            ForEach(wynik.uwagi, id: \.self) { u in Label(u, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            Text("To nagranie zostaje w telefonie i zaraz zniknie.").font(.footnote).foregroundStyle(.white.opacity(0.75))
            Spacer(minLength: 0)
            Button("Odtwórz") { gracz.seek(to: .zero); gracz.play() }.buttonStyle(PrzyciskDuzy(tlo: nil, kolor: .white))
            Button("Nagraj jeszcze raz", action: jeszczeRaz).buttonStyle(PrzyciskDuzy(tlo: nil, kolor: .white))
            Button("Gotowe", action: zamknij).buttonStyle(PrzyciskDuzy(tlo: Kolory.zloty, kolor: Kolory.naZlotym))
        }
        .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
    }
}

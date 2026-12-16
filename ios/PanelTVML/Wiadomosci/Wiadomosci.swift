// Natywne „Wiadomości” (Karol 16.12.2026): rozmowy w redakcji, każdy z każdym, cała redakcja i asystenci AI.
// Serwer: tvml-db.php?action=wiadomosci (backend/lib/wiadomosci.php). Każdy widzi tylko swoje rozmowy.
import SwiftUI
import UIKit
import UserNotifications

struct RozmowaSkrot: Identifiable, Equatable {
    let z: Int
    let nazwa: String
    let asystent: Bool
    let ostatnia: String
    let kiedy: String
    let nowe: Int
    var id: Int { z }

    init(_ j: [String: Any]) {
        z = j["z"] as? Int ?? 0
        nazwa = j["nazwa"] as? String ?? ""
        asystent = j["asystent"] as? Bool ?? false
        ostatnia = j["ostatnia"] as? String ?? ""
        kiedy = j["kiedy"] as? String ?? ""
        nowe = j["nowe"] as? Int ?? 0
    }
}

struct OsobaRedakcji: Identifiable, Equatable {
    let id: Int
    let nazwa: String
    let asystent: Bool
}

struct Wiadomosc: Identifiable, Equatable {
    let id: Int
    let moja: Bool
    let kto: String
    let tresc: String
    let kiedy: String

    init(_ j: [String: Any]) {
        id = j["id"] as? Int ?? 0
        moja = j["moja"] as? Bool ?? false
        kto = j["kto"] as? String ?? ""
        tresc = j["tresc"] as? String ?? ""
        kiedy = j["kiedy"] as? String ?? ""
    }

    var godzina: String { String(kiedy.dropFirst(11).prefix(5)) }
    var dzien: String { CzasWiadomosci.dzien(kiedy) }
    /// Linki w treści da się stuknąć.
    var zLinkami: AttributedString {
        var a = AttributedString(tresc)
        guard let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return a }
        for m in d.matches(in: tresc, range: NSRange(tresc.startIndex..., in: tresc)) {
            guard let u = m.url, ["http", "https"].contains(u.scheme?.lowercased() ?? ""), let r = Range(m.range, in: tresc),
                  let od = AttributedString.Index(r.lowerBound, within: a), let dO = AttributedString.Index(r.upperBound, within: a) else { continue }
            a[od..<dO].link = u
            a[od..<dO].underlineStyle = .single
        }
        return a
    }
}

enum CzasWiadomosci {
    private static var dzis: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/Warsaw")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
    static func dzien(_ k: String) -> String {
        let d = k.prefix(10).split(separator: "-")
        guard d.count == 3 else { return "" }
        return k.hasPrefix(dzis) ? "Dzisiaj" : "\(d[2]).\(d[1]).\(d[0])"
    }
    static func krotko(_ k: String) -> String {
        if k.isEmpty { return "" }
        return k.hasPrefix(dzis) ? String(k.dropFirst(11).prefix(5)) : String(dzien(k).prefix(5))
    }
}

@MainActor
final class WiadomosciModel: ObservableObject {
    static let wspolny = WiadomosciModel()
    static let adres = "tvml-db.php?action=wiadomosci"

    @Published private(set) var rozmowy: [RozmowaSkrot] = []
    @Published private(set) var osoby: [OsobaRedakcji] = []
    @Published private(set) var nowe = 0
    @Published private(set) var blad = ""
    @Published private(set) var wczytane = false
    @Published var sciezka: [Int] = []
    /// Rozmowa, która jest teraz na ekranie.
    var otwarta: Int?
    private(set) var sesja: Sesja?

    func ustaw(_ s: Sesja?) async {
        if s?.id != sesja?.id { rozmowy = []; osoby = []; wczytane = false; sciezka = []; ustawNowe(0) }
        sesja = s
        if s != nil { await odswiez() }
    }

    func ustawNowe(_ n: Int) {
        nowe = n
        Task { try? await UNUserNotificationCenter.current().setBadgeCount(n) }
    }

    func odswiez() async {
        #if DEBUG
        if PrzykladDoZrzutow.wlaczony { przyjmij(PrzykladDoZrzutow.rozmowy); return }
        #endif
        guard let s = sesja else { return }
        do {
            let j = try await PanelApi.zapytaj(Self.adres, s, ["op": "rozmowy"])
            guard sesja?.id == s.id else { return }
            przyjmij(j)
        } catch { if !PanelApi.przerwane(error) { blad = PanelApi.opis(error) } }
    }

    private func przyjmij(_ j: [String: Any]) {
        rozmowy = (j["rozmowy"] as? [[String: Any]] ?? []).map(RozmowaSkrot.init)
        osoby = (j["osoby"] as? [[String: Any]] ?? []).map {
            OsobaRedakcji(id: $0["id"] as? Int ?? 0, nazwa: $0["nazwa"] as? String ?? "", asystent: $0["asystent"] as? Bool ?? false)
        }
        blad = ""
        wczytane = true
        ustawNowe(j["nowe"] as? Int ?? 0)
    }

    func nazwa(_ z: Int) -> String {
        z == 0 ? "Cała redakcja" : rozmowy.first { $0.z == z }?.nazwa ?? osoby.first { $0.id == z }?.nazwa ?? "Rozmowa"
    }

    /// Otwiera wiadomości nad tym, co jest na ekranie (z powiadomienia także od razu rozmowę).
    func pokaz(_ z: Int? = nil) {
        if let z { sciezka = [z] }
        guard var vc = ZglosProblem.okno?.rootViewController else { return }
        while let dalej = vc.presentedViewController, !dalej.isBeingDismissed {
            if dalej is KontrolerWiadomosci { return }
            vc = dalej
        }
        if z == nil { sciezka = [] }
        let k = KontrolerWiadomosci(rootView: EkranWiadomosci())
        k.modalPresentationStyle = .fullScreen
        vc.present(k, animated: true)
    }
}

final class KontrolerWiadomosci: UIHostingController<EkranWiadomosci> {}

struct EkranWiadomosci: View {
    @ObservedObject private var m = WiadomosciModel.wspolny
    @Environment(\.dismiss) private var zamknij
    @State private var nowa = false
    @State private var ustawienia = false

    var body: some View {
        NavigationStack(path: $m.sciezka) {
            List {
                if !m.blad.isEmpty { PasekBledu(tekst: m.blad) { Task { await m.odswiez() } }.listRowBackground(Color.clear).listRowSeparator(.hidden) }
                ForEach(m.rozmowy) { r in
                    Button { m.sciezka = [r.z] } label: { WierszRozmowy(r: r) }.listRowBackground(Kolory.tlo)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Kolory.tlo)
            .overlay { if !m.wczytane && m.blad.isEmpty { ProgressView().tint(.white) } }
            .refreshable { await m.odswiez() }
            .navigationTitle("Wiadomości")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Int.self) { EkranRozmowy(z: $0).id($0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Zamknij") { zamknij() } }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { ustawienia = true } label: { Image(systemName: "bell") }.accessibilityLabel("Ustawienia powiadomień")
                    Button { nowa = true } label: { Image(systemName: "square.and.pencil") }.accessibilityLabel("Napisz do")
                }
            }
        }
        .tint(Kolory.zloty)
        .preferredColorScheme(.dark)
        .task {
            while !Task.isCancelled {
                if UIApplication.shared.applicationState != .background { await m.odswiez() }
                try? await Task.sleep(for: .seconds(20))
            }
        }
        .sheet(isPresented: $nowa) { wybor }
        .sheet(isPresented: $ustawienia) {
            NavigationStack {
                EkranUstawienPowiadomien().toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Gotowe") { ustawienia = false } } }
            }
            .tint(Kolory.zloty)
        }
    }

    private var wybor: some View {
        NavigationStack {
            List {
                Section { osoba(0, "Cała redakcja") }.listRowBackground(Kolory.karta)
                Section("Redakcja") { ForEach(m.osoby.filter { !$0.asystent }) { osoba($0.id, $0.nazwa) } }.listRowBackground(Kolory.karta)
                Section("Asystenci AI") { ForEach(m.osoby.filter(\.asystent)) { osoba($0.id, $0.nazwa) } }.listRowBackground(Kolory.karta)
            }
            .scrollContentBackground(.hidden)
            .background(Kolory.tlo)
            .navigationTitle("Napisz do")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Anuluj") { nowa = false } } }
        }
        .tint(Kolory.zloty)
        .preferredColorScheme(.dark)
    }

    private func osoba(_ id: Int, _ nazwa: String) -> some View {
        Button { nowa = false; m.sciezka = [id] } label: {
            HStack(spacing: 12) { KoloOsoby(nazwa: nazwa, redakcja: id == 0, rozmiar: 34); Text(nazwa).foregroundStyle(.white); Spacer() }
                .contentShape(Rectangle())
        }
    }
}

struct KoloOsoby: View {
    let nazwa: String
    let redakcja: Bool
    var rozmiar: CGFloat = 44
    var body: some View {
        Circle().fill(Kolory.karta2).frame(width: rozmiar, height: rozmiar).overlay {
            if redakcja { Image(systemName: "person.3.fill").font(.system(size: rozmiar * 0.32)).foregroundStyle(Kolory.zloty) }
            else {
                Text(nazwa.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased())
                    .font(.system(size: rozmiar * 0.36, weight: .semibold)).foregroundStyle(Kolory.zloty)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct WierszRozmowy: View {
    let r: RozmowaSkrot
    var body: some View {
        HStack(spacing: 12) {
            KoloOsoby(nazwa: r.nazwa, redakcja: r.z == 0)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(r.nazwa + (r.asystent ? " (AI)" : "")).font(.body.weight(r.nowe > 0 ? .bold : .semibold)).foregroundStyle(.white).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(CzasWiadomosci.krotko(r.kiedy)).font(.caption).foregroundStyle(Kolory.tekst2)
                }
                HStack {
                    Text(r.ostatnia.isEmpty ? "Nikt jeszcze nie napisał" : r.ostatnia).font(.subheadline)
                        .foregroundStyle(r.nowe > 0 ? .white : Kolory.tekst2).lineLimit(1)
                    Spacer(minLength: 8)
                    if r.nowe > 0 { Licznik(n: r.nowe, pilny: true) }
                }
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

@MainActor
final class RozmowaModel: ObservableObject {
    let z: Int
    @Published var lista: [Wiadomosc] = []
    @Published var wiecej = false
    @Published var widziana = 0
    @Published var mozna = true
    @Published var asystent = false
    @Published var blad = ""
    @Published var wysyla = false
    @Published var gotowe = false
    private var m: WiadomosciModel { .wspolny }

    init(_ z: Int) { self.z = z }

    /// Najpierw cała pierwsza strona, potem tylko nowsze.
    func odswiez() async {
        #if DEBUG
        if PrzykladDoZrzutow.wlaczony { przyjmij(PrzykladDoZrzutow.rozmowa, calosc: true); return }
        #endif
        guard let s = m.sesja else { return }
        let calosc = !gotowe
        var d: [String: Any] = ["op": "rozmowa", "z": z]
        if !calosc { d["po"] = lista.last?.id ?? 0 }
        do {
            let j = try await PanelApi.zapytaj(WiadomosciModel.adres, s, d)
            przyjmij(j, calosc: calosc)
        } catch { if !PanelApi.przerwane(error) && !gotowe { blad = PanelApi.opis(error) } }
    }

    private func przyjmij(_ j: [String: Any], calosc: Bool) {
        let nowe = (j["wiadomosci"] as? [[String: Any]] ?? []).map(Wiadomosc.init)
        if calosc { lista = nowe; wiecej = j["wiecej"] as? Bool ?? false } else { dolacz(nowe) }
        widziana = j["widziana"] as? Int ?? 0
        mozna = j["mozna"] as? Bool ?? true
        asystent = j["asystent"] as? Bool ?? false
        blad = ""
        gotowe = true
        m.ustawNowe(j["nowe"] as? Int ?? 0)
    }

    private func dolacz(_ nowe: [Wiadomosc]) {
        let sa = Set(lista.map(\.id))
        let d = nowe.filter { !sa.contains($0.id) }
        if !d.isEmpty { lista = (lista + d).sorted { $0.id < $1.id } }
    }

    func starsze() async {
        guard let s = m.sesja, let p = lista.first?.id else { return }
        do {
            let j = try await PanelApi.zapytaj(WiadomosciModel.adres, s, ["op": "rozmowa", "z": z, "przed": p])
            dolacz((j["wiadomosci"] as? [[String: Any]] ?? []).map(Wiadomosc.init))
            wiecej = j["wiecej"] as? Bool ?? false
        } catch { blad = PanelApi.opis(error) }
    }

    func wyslij(_ t: String) async -> Bool {
        guard let s = m.sesja, !wysyla else { return false }
        wysyla = true
        defer { wysyla = false }
        do {
            let j = try await PanelApi.zapytaj(WiadomosciModel.adres, s, ["op": "wyslij", "do": z, "tresc": t])
            if let w = j["wiadomosc"] as? [String: Any] { dolacz([Wiadomosc(w)]) }
            blad = ""
            Task { await m.odswiez() }
            return true
        } catch { blad = PanelApi.opis(error); return false }
    }

    func usun(_ w: Wiadomosc) async {
        guard let s = m.sesja else { return }
        do {
            _ = try await PanelApi.zapytaj(WiadomosciModel.adres, s, ["op": "usun", "id": w.id])
            lista.removeAll { $0.id == w.id }
            await m.odswiez()
        } catch { blad = PanelApi.opis(error) }
    }
}

struct EkranRozmowy: View {
    @StateObject private var r: RozmowaModel
    @ObservedObject private var m = WiadomosciModel.wspolny
    @State private var tekst: String
    @State private var doUsuniecia: Wiadomosc?
    private static var szkice: [String: String] = [:]
    private let kluczSzkicu: String

    init(z: Int) {
        _r = StateObject(wrappedValue: RozmowaModel(z))
        kluczSzkicu = "\(WiadomosciModel.wspolny.sesja?.id ?? "")-\(z)"
        _tekst = State(initialValue: Self.szkice[kluczSzkicu] ?? "")
    }

    private var ostatniaWidziana: Int { r.lista.last { $0.moja && $0.id <= r.widziana }?.id ?? 0 }
    private var doWyslania: String { tekst.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollViewReader { p in
            ScrollView {
                LazyVStack(spacing: 6) {
                    if r.wiecej { Button("Pokaż starsze") { Task { await r.starsze() } }.font(.subheadline.weight(.semibold)).padding(8) }
                    ForEach(Array(r.lista.enumerated()), id: \.element.id) { i, w in
                        if i == 0 || r.lista[i - 1].dzien != w.dzien {
                            Text(w.dzien).font(.caption).foregroundStyle(Kolory.tekst2).padding(.vertical, 6)
                        }
                        dymek(w)
                    }
                    if r.gotowe && r.lista.isEmpty { Text("Nikt jeszcze nie napisał.").foregroundStyle(Kolory.tekst2).padding(.top, 80) }
                    if r.asystent {
                        Text("To asystent AI. Odpisze, gdy zacznie następną pracę.").font(.caption).foregroundStyle(Kolory.tekst2)
                            .multilineTextAlignment(.center).padding(.vertical, 6)
                    }
                    Color.clear.frame(height: 1).id("dol")
                }
                .padding(.horizontal, 12)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: r.lista.last?.id) { _, _ in withAnimation { p.scrollTo("dol", anchor: .bottom) } }
        }
        .background(Kolory.tlo)
        .overlay { if !r.gotowe && r.blad.isEmpty { ProgressView().tint(.white) } }
        .safeAreaInset(edge: .bottom) { pisz }
        .navigationTitle(m.nazwa(r.z))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            while !Task.isCancelled {
                // Okno otwiera UIKit, więc scenePhase tu nie działa; w tle nie pytamy i nie oznaczamy jako przeczytane.
                if UIApplication.shared.applicationState == .active { await r.odswiez() }
                try? await Task.sleep(for: .seconds(6))
            }
        }
        .onAppear { m.otwarta = r.z }
        .onDisappear { if m.otwarta == r.z { m.otwarta = nil }; Task { await m.odswiez() } }
        .onChange(of: tekst) { _, t in Self.szkice[kluczSzkicu] = t }
        .confirmationDialog("Usunąć tę wiadomość u wszystkich?", isPresented: Binding(get: { doUsuniecia != nil }, set: { if !$0 { doUsuniecia = nil } }),
                            titleVisibility: .visible, presenting: doUsuniecia) { w in
            Button("Usuń", role: .destructive) { Task { await r.usun(w) } }
            Button("Anuluj", role: .cancel) {}
        }
    }

    private func dymek(_ w: Wiadomosc) -> some View {
        HStack {
            if w.moja { Spacer(minLength: 48) }
            VStack(alignment: .leading, spacing: 3) {
                if r.z == 0 && !w.moja { Text(w.kto).font(.caption.weight(.bold)).foregroundStyle(Kolory.zloty) }
                Text(w.zLinkami).foregroundStyle(.white).tint(.white)
                Text(w.godzina + (w.id == ostatniaWidziana ? ", przeczytane" : "")).font(.caption2).foregroundStyle(.white.opacity(0.65))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(w.moja ? Kolory.hex(0x5A4A17) : Kolory.karta2, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contextMenu {
                Button { UIPasteboard.general.string = w.tresc } label: { Label("Kopiuj", systemImage: "doc.on.doc") }
                if w.moja { Button(role: .destructive) { doUsuniecia = w } label: { Label("Usuń", systemImage: "trash") } }
            }
            if !w.moja { Spacer(minLength: 48) }
        }
    }

    private var pisz: some View {
        VStack(spacing: 6) {
            if !r.blad.isEmpty { PasekBledu(tekst: r.blad) { Task { await r.odswiez() } } }
            if r.mozna {
                HStack(alignment: .bottom, spacing: 8) {
                    TextField("Napisz wiadomość", text: $tekst, axis: .vertical).lineLimit(1...6).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Kolory.karta2, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    Button {
                        let t = doWyslania
                        Task { if await r.wyslij(t), doWyslania == t { tekst = "" } }
                    } label: {
                        Image(systemName: "arrow.up").font(.system(size: 18, weight: .bold)).foregroundStyle(Kolory.naZlotym)
                            .frame(width: 42, height: 42).background(Kolory.zloty, in: Circle())
                            .opacity(doWyslania.isEmpty || r.wysyla ? 0.4 : 1)
                    }
                    .disabled(doWyslania.isEmpty || r.wysyla)
                    .accessibilityLabel("Wyślij")
                }
            } else {
                Text("To konto jest wyłączone.").font(.subheadline).foregroundStyle(Kolory.tekst2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

/// Dzwonek wiadomości w nagłówku startu.
struct PrzyciskWiadomosci: View {
    @ObservedObject private var m = WiadomosciModel.wspolny
    let otworz: () -> Void
    var body: some View {
        Button(action: otworz) {
            Image(systemName: "bubble.left.and.bubble.right.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(Kolory.zloty)
                .frame(width: 40, height: 40)
                .background(Kolory.karta2, in: Circle())
                .overlay(alignment: .topTrailing) {
                    if m.nowe > 0 {
                        Text(m.nowe > 99 ? "99+" : "\(m.nowe)").font(.caption2.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18).background(Kolory.czerwony, in: Capsule()).offset(x: 5, y: -4)
                    }
                }
        }
        .accessibilityLabel(m.nowe > 0 ? "Wiadomości, nowe: \(m.nowe)" : "Wiadomości")
    }
}

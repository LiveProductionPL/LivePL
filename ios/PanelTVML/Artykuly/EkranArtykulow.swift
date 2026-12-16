// Artykuły natywnie (Karol 16.12.2026: cała aplikacja, nie tylko Studio). Te same zapytania co zakładka Artykuły w panelu:
// user-posts (lista i „Usunięte”), post-detail DELETE (do kosza na 30 dni) i post-restore. Uprawnienia sprawdza serwer.
// Pisanie i publikacja: EkranEdytora.swift.
import SwiftUI

struct Artykul: Identifiable, Hashable {
    let id: Int
    let tytul: String
    let status: String
    let kategoria: String
    let autor: String
    let data: Date?
    let obraz: URL?
    let adres: URL?
    let odslony: Int
    let usunal: String

    init?(_ j: [String: Any]) {
        guard let id = (j["id"] as? NSNumber)?.intValue, id > 0 else { return nil }
        self.id = id
        let t = (j["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        tytul = t.isEmpty ? "Bez tytułu" : t
        status = j["status"] as? String ?? "draft"
        kategoria = (j["categories"] as? [String])?.first ?? ""
        autor = j["author"] as? String ?? ""
        data = Self.czas.date(from: j["date"] as? String ?? "")
        let o = j["featured_image"] as? String ?? ""
        obraz = o.hasPrefix("https://") ? URL(string: o) : o.hasPrefix("/") ? URL(string: "https://tvml.pl" + o) : nil
        adres = (j["link"] as? String).flatMap { URL(string: $0) }
        odslony = (j["views"] as? NSNumber)?.intValue ?? 0
        usunal = j["deleted_by"] as? String ?? ""
    }

    private static let czas: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/Warsaw")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    private static let napis: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pl_PL")
        f.timeZone = TimeZone(identifier: "Europe/Warsaw")
        f.dateFormat = "d MMM yyyy, HH:mm"
        return f
    }()

    var opis: String {
        ([kategoria, autor, data.map { Self.napis.string(from: $0) } ?? ""]).filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var stan: (String, Color) {
        switch status {
        case "publish": return ("Opublikowany", Kolory.zielony)
        case "pending": return ("Do akceptacji", Kolory.zloty)
        case "ready": return ("Gotowy", Kolory.zloty)
        case "future": return ("Zaplanowany", Kolory.hex(0x64D2FF))
        case "private": return ("Prywatny", Kolory.tekst2)
        case "trash": return ("Usunięty", Kolory.czerwony)
        default: return ("Szkic", Kolory.tekst2)
        }
    }
}

enum FiltrArtykulow: String, CaseIterable, Identifiable {
    case wszystkie = "Wszystkie", szkice = "Szkice", opublikowane = "Na stronie", usuniete = "Usunięte"
    var id: String { rawValue }
}

@MainActor
final class ArtykulyModel: ObservableObject {
    @Published var lista: [Artykul] = []
    @Published var kosz: [Artykul] = []
    @Published var filtr = FiltrArtykulow.wszystkie
    @Published var szukaj = ""
    @Published var laduje = false
    @Published var wczytane = false
    @Published var blad = ""
    @Published var usuniety: Artykul?
    @Published var zajety = false
    /// Tyle najnowszych pobieramy; szukanie i „Pokaż starsze” biorą wszystkie.
    @Published private(set) var limit = 60
    private let wszystkich = 2500
    private var tylkoMoje = false
    private var numer = 0

    var moznaStarsze: Bool { limit < wszystkich && lista.count >= limit }

    var widoczne: [Artykul] {
        let q = EkranStart.norm(szukaj)
        let z: [Artykul]
        switch filtr {
        case .wszystkie: z = lista
        case .szkice: z = lista.filter { $0.status != "publish" }
        case .opublikowane: z = lista.filter { $0.status == "publish" }
        case .usuniete: z = kosz
        }
        return q.isEmpty ? z : z.filter { EkranStart.norm($0.tytul + " " + $0.kategoria + " " + $0.autor).contains(q) }
    }

    private struct Odmowa: LocalizedError {
        let kod: Int
        let tresc: String
        var errorDescription: String? { tresc }
    }

    private func zapytaj(_ q: String, _ s: Sesja, metoda: String = "GET") async throws -> [String: Any] {
        var r = URLRequest(url: URL(string: "https://tvml.pl/tvml-db.php?action=" + q)!)
        r.httpMethod = metoda
        r.timeoutInterval = 40
        r.cachePolicy = .reloadIgnoringLocalCacheData
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue(s.token, forHTTPHeaderField: "X-TVML-Auth")
        r.setValue(s.id, forHTTPHeaderField: "X-TVML-User-ID")
        let (d, o) = try await URLSession.shared.data(for: r)
        let kod = (o as? HTTPURLResponse)?.statusCode ?? 0
        let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
        guard (200..<300).contains(kod), !j.isEmpty, (j["success"] as? Bool) != false else {
            throw Odmowa(kod: kod, tresc: j["message"] as? String ?? "Panel nie odpowiada. Spróbuj za chwilę.")
        }
        return j
    }

    func wczytaj(_ s: Sesja) async {
        #if DEBUG
        if PrzykladDoZrzutow.wlaczony { lista = PrzykladDoZrzutow.wpisy.compactMap(Artykul.init); wczytane = true; return }
        #endif
        numer += 1
        let moj = numer
        laduje = true
        defer { if moj == numer { laduje = false } }
        do {
            let nowe: [Artykul]
            if filtr == .usuniete {
                nowe = wpisy(try await zapytaj("user-posts&status=trash", s))
                guard moj == numer else { return }
                kosz = nowe
            } else {
                do {
                    nowe = wpisy(try await zapytaj("user-posts&limit=\(limit)" + (tylkoMoje ? "" : "&all_users=1"), s))
                } catch let e as Odmowa where e.kod == 403 && !tylkoMoje {
                    tylkoMoje = true // redaktor widzi swoje artykuły, administrator wszystkie
                    nowe = wpisy(try await zapytaj("user-posts&limit=\(limit)", s))
                }
                guard moj == numer else { return }
                lista = nowe
            }
            blad = ""
            wczytane = true
        } catch {
            guard moj == numer, !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
            blad = error is Odmowa ? error.localizedDescription : "Brak połączenia. Sprawdź internet i spróbuj jeszcze raz."
            wczytane = true
        }
    }

    private func wpisy(_ j: [String: Any]) -> [Artykul] { (j["posts"] as? [[String: Any]] ?? []).compactMap(Artykul.init) }

    func wszystkie(_ s: Sesja) async {
        guard limit < wszystkich else { return }
        limit = wszystkich
        await wczytaj(s)
    }

    func usun(_ a: Artykul, _ s: Sesja) async {
        await zmien(s) {
            _ = try await self.zapytaj("post-detail&id=\(a.id)", s, metoda: "DELETE")
            self.usuniety = a
        }
    }

    func przywroc(_ a: Artykul, _ s: Sesja, cofnij: Bool) async {
        await zmien(s) {
            _ = try await self.zapytaj("post-restore&id=\(a.id)" + (cofnij ? "&undo=1" : ""), s, metoda: "POST")
            self.usuniety = nil
        }
    }

    private func zmien(_ s: Sesja, _ co: () async throws -> Void) async {
        guard !zajety else { return }
        zajety = true
        defer { zajety = false }
        do { try await co() } catch {
            blad = error is Odmowa ? error.localizedDescription : "Brak połączenia. Nic nie zostało zmienione."
            return
        }
        await wczytaj(s)
    }
}

struct EkranArtykulow: View {
    @EnvironmentObject var panel: PanelModel
    @ObservedObject var m: ArtykulyModel
    let sesja: Sesja
    @State private var doUsuniecia: Artykul?
    @State private var edytor: EdytorArtykuluModel?

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Picker("Które artykuły", selection: $m.filtr) { ForEach(FiltrArtykulow.allCases) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented)
                    if !m.blad.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(m.blad).font(.subheadline).foregroundStyle(.white)
                            Button { Task { await m.wczytaj(sesja) } } label: { Text("Spróbuj ponownie").padding(.horizontal, 16) }
                                .buttonStyle(Przycisk(tlo: Kolory.karta2, kolor: .white))
                        }
                    }
                    if let u = m.usuniety {
                        HStack {
                            Text("Przeniesiono do Usuniętych").font(.subheadline).foregroundStyle(.white)
                            Spacer()
                            Button("Cofnij") { Task { await m.przywroc(u, sesja, cofnij: true) } }
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Kolory.zloty).buttonStyle(.plain)
                        }
                    }
                }
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
                if m.widoczne.isEmpty {
                    pusto.frame(maxWidth: .infinity).padding(.top, 50).listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                ForEach(m.widoczne) { a in wiersz(a) }
                if m.filtr != .usuniete, m.moznaStarsze {
                    Button { Task { await m.wszystkie(sesja) } } label: {
                        Text(m.laduje ? "Wczytuję…" : "Pokaż starsze").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(Przycisk(tlo: Kolory.karta2, kolor: .white)).disabled(m.laduje)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Kolory.tlo)
            .navigationTitle("Artykuły")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $m.szukaj, placement: .navigationBarDrawer(displayMode: .always), prompt: "Tytuł, kategoria albo autor")
            .refreshable { await m.wczytaj(sesja) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Zamknij") { panel.artykuly = false } }
                if sesja.widok("editor") != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { if panel.wolno("editor") { edytor = EdytorArtykuluModel(id: 0, sesja: sesja) } else { panel.zArtykulow { panel.otworz("editor", tytul: "Edytor") } } } label: { Image(systemName: "square.and.pencil") }
                            .accessibilityLabel("Nowy artykuł")
                    }
                }
            }
        }
        .tint(Kolory.zloty)
        .preferredColorScheme(.dark)
        .task { await m.wczytaj(sesja) }
        .fullScreenCover(item: $edytor, onDismiss: { Task { await m.wczytaj(sesja) } }) { e in
            EkranEdytora(m: e) { go in
                edytor = nil
                panel.zArtykulow { panel.otworzGo(go, tytul: "Artykuł") }
            }
            .environmentObject(panel)
        }
        .onChange(of: m.filtr) { _, _ in m.usuniety = nil; Task { await m.wczytaj(sesja) } }
        .onChange(of: m.szukaj) { _, t in if t.count > 1, m.filtr != .usuniete { Task { await m.wszystkie(sesja) } } }
        .confirmationDialog("Przenieść do Usuniętych?", isPresented: Binding(get: { doUsuniecia != nil }, set: { if !$0 { doUsuniecia = nil } }),
                            titleVisibility: .visible, presenting: doUsuniecia) { a in
            Button("Przenieś do Usuniętych", role: .destructive) { Task { await m.usun(a, sesja) } }
            Button("Anuluj", role: .cancel) {}
        } message: { a in
            Text("„\(a.tytul)” zniknie ze strony. Przez 30 dni możesz go przywrócić.")
        }
    }

    @ViewBuilder private var pusto: some View {
        if m.laduje || !m.wczytane { ProgressView() }
        else if m.blad.isEmpty {
            Text(!m.szukaj.isEmpty ? "Nic nie znaleziono" : m.filtr == .usuniete ? "Kosz jest pusty" : "Nie ma tu artykułów")
                .font(.headline).foregroundStyle(Kolory.tekst2)
        }
    }

    private func edytuj(_ a: Artykul) {
        guard panel.wolno("editor") else {
            panel.zArtykulow { panel.otworzGo(["view": "editor", "postId": a.id, "status": a.status, "web": true], tytul: "Artykuł") }
            return
        }
        edytor = EdytorArtykuluModel(id: a.id, sesja: sesja)
    }

    @ViewBuilder private func wiersz(_ a: Artykul) -> some View {
        let kosz = a.status == "trash"
        Button { if !kosz { edytuj(a) } } label: {
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Kolory.karta2).frame(width: 92, height: 68)
                    .overlay {
                        if let u = a.obraz {
                            AsyncImage(url: u) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
                        } else { Image(systemName: "doc.text").foregroundStyle(Kolory.tekst2) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(a.tytul).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(3)
                    Text(a.opis).font(.caption).foregroundStyle(Kolory.tekst2).lineLimit(2)
                    HStack(spacing: 8) {
                        Text(a.stan.0).foregroundStyle(a.stan.1)
                        if a.odslony > 0 {
                            Label(a.odslony.formatted(.number.locale(Locale(identifier: "pl_PL"))), systemImage: "eye").foregroundStyle(Kolory.tekst2)
                        }
                        if kosz, !a.usunal.isEmpty { Text("Usunięcie: \(a.usunal)").foregroundStyle(Kolory.tekst2).lineLimit(1) }
                    }
                    .font(.caption.weight(.semibold))
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Kolory.tlo)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if kosz { Button("Przywróć") { Task { await m.przywroc(a, sesja, cofnij: false) } }.tint(Kolory.zielony) }
            else { Button("Usuń") { doUsuniecia = a }.tint(Kolory.czerwony) }
        }
        .contextMenu {
            if kosz {
                Button { Task { await m.przywroc(a, sesja, cofnij: false) } } label: { Label("Przywróć", systemImage: "arrow.uturn.backward") }
            } else {
                Button { edytuj(a) } label: { Label("Edytuj", systemImage: "square.and.pencil") }
                if a.status == "publish", let u = a.adres {
                    Link(destination: u) { Label("Zobacz na stronie", systemImage: "safari") }
                    ShareLink(item: u) { Label("Udostępnij", systemImage: "square.and.arrow.up") }
                }
                Button(role: .destructive) { doUsuniecia = a } label: { Label("Usuń", systemImage: "trash") }
            }
        }
    }
}

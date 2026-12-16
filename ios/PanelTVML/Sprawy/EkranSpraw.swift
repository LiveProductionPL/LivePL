// Lista i szczegóły dla Komentarzy, Kontaktu, Wydarzeń i Ogłoszeń. Dane i zapytania: SprawyDane.swift.
import SwiftUI

struct EkranSpraw: View {
    @EnvironmentObject var panel: PanelModel
    @StateObject private var m: SprawyModel
    private let naPoczatek: String?
    @State private var sciezka: [String] = []
    @State private var filtr = 0
    @State private var szukaj = ""
    @State private var pytanie: AkcjaSprawy?
    @State private var nowe = false

    init(_ d: DzialSpraw, _ s: Sesja, otworz: String? = nil) {
        _m = StateObject(wrappedValue: SprawyModel(d, s))
        naPoczatek = otworz
    }

    private var widoczne: [Sprawa] {
        let q = EkranStart.norm(szukaj)
        return m.lista.filter { s in
            guard filtr == 2 || (filtr == 0) == s.czeka else { return false }
            if q.isEmpty { return true }
            return EkranStart.norm([s.tytul, s.tresc, s.opis, s.t("email"), s.t("contact")].joined(separator: " ")).contains(q)
        }
    }

    var body: some View {
        NavigationStack(path: $sciezka) {
            lista
                .navigationTitle(m.dzial.tytul)
                .navigationBarTitleDisplayMode(.inline)
                .searchable(text: $szukaj, placement: .navigationBarDrawer(displayMode: .always), prompt: "Szukaj")
                .refreshable { await m.wczytaj() }
                .navigationDestination(for: String.self) { EkranSprawy(m: m, id: $0) }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("Zamknij") { panel.sprawy = nil } }
                    if m.dzial == .events {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { nowe = true } label: { Image(systemName: "plus") }.accessibilityLabel("Nowe wydarzenie")
                        }
                    }
                }
        }
        .tint(Kolory.zloty)
        .preferredColorScheme(.dark)
        .task {
            await m.wczytaj()
            if let n = naPoczatek, sciezka.isEmpty, m.lista.contains(where: { $0.id == n }) { sciezka = [n] }
        }
        .sheet(isPresented: $nowe) { FormularzWydarzenia(m: m, s: nil) }
        .pytanieAkcji($pytanie) { a in await m.wyslij(a.adres, a.dane) }
    }

    private var lista: some View {
        List {
            Group {
                Picker("Które", selection: $filtr) {
                    Text("Czekają (\(m.lista.filter { $0.czeka }.count))").tag(0)
                    Text("Załatwione").tag(1)
                    Text("Wszystkie").tag(2)
                }
                .pickerStyle(.segmented)
                if !m.blad.isEmpty { PasekBledu(tekst: m.blad) { Task { await m.wczytaj() } } }
                if widoczne.isEmpty { pusto.frame(maxWidth: .infinity).padding(.top, 60) }
            }
            .listRowBackground(Color.clear).listRowSeparator(.hidden)
            ForEach(widoczne) { s in
                NavigationLink(value: s.id) { WierszSprawy(s: s) }
                    .listRowBackground(Kolory.tlo)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) { przesuniecie(s) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Kolory.tlo)
    }

    @ViewBuilder private func przesuniecie(_ s: Sprawa) -> some View {
        if let a = s.akcje.last { Button(a.nazwa) { pytanie = a }.tint(Kolory.czerwony) }
        if s.dzial != .contact, let a = s.akcje.first, !a.grozna {
            Button(a.nazwa) { Task { await m.wyslij(a.adres, a.dane) } }.tint(Kolory.zielony)
        }
    }

    @ViewBuilder private var pusto: some View {
        if m.laduje || !m.wczytane { ProgressView() }
        else if m.blad.isEmpty {
            Text(!szukaj.isEmpty ? "Nic nie znaleziono" : filtr == 0 ? "Wszystko sprawdzone" : "Pusto")
                .font(.headline).foregroundStyle(Kolory.tekst2)
        }
    }
}

struct PasekBledu: View {
    let tekst: String
    let ponow: () -> Void
    var body: some View {
        HStack {
            Text(tekst).font(.subheadline).foregroundStyle(.white)
            Spacer()
            Button("Odśwież", action: ponow).font(.subheadline.weight(.semibold)).foregroundStyle(Kolory.zloty).buttonStyle(.plain)
        }
        .padding(12)
        .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

extension View {
    func pytanieAkcji(_ a: Binding<AkcjaSprawy?>, _ wykonaj: @escaping (AkcjaSprawy) async -> Void) -> some View {
        confirmationDialog(a.wrappedValue?.pytanie ?? "",
                           isPresented: Binding(get: { a.wrappedValue != nil }, set: { if !$0 { a.wrappedValue = nil } }),
                           titleVisibility: .visible, presenting: a.wrappedValue) { x in
            Button(x.nazwa, role: x.grozna ? .destructive : nil) { Task { await wykonaj(x) } }
            Button("Anuluj", role: .cancel) {}
        }
    }
}

private struct WierszSprawy: View {
    let s: Sprawa
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(s.tytul).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(2)
                Text(s.opis).font(.caption).foregroundStyle(Kolory.tekst2).lineLimit(2)
                if s.dzial != .events { Text(s.tresc).font(.subheadline).foregroundStyle(Color.white.opacity(0.8)).lineLimit(3) }
                Text(s.stan.0 + (s.odLukasza ? " · Łukasz AI" : "")).font(.caption.weight(.semibold)).foregroundStyle(s.stan.1)
            }
            Spacer(minLength: 0)
            if let u = s.obrazy.first {
                AsyncImage(url: u) { $0.resizable().scaledToFill() } placeholder: { Kolory.karta2 }
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct EkranSprawy: View {
    @ObservedObject var m: SprawyModel
    let id: String
    @Environment(\.dismiss) private var wroc
    @State private var pytanie: AkcjaSprawy?
    @State private var edycja = false
    @State private var notatka = ""
    @State private var odpowiedz = ""
    @State private var komunikat = ""

    var body: some View {
        Group {
            if let s = m.lista.first(where: { $0.id == id }) { tresc(s) }
            else { Text("Tej pozycji już nie ma").foregroundStyle(Kolory.tekst2).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .background(Kolory.tlo)
        .navigationBarTitleDisplayMode(.inline)
        .pytanieAkcji($pytanie) { a in
            guard await m.wyslij(a.adres, a.dane) else { return }
            if a.nazwa == "Usuń" { wroc() }
            if a.nazwa == "Wyślij" { odpowiedz = ""; komunikat = "Odpowiedź wysłana" }
        }
    }

    private func tresc(_ s: Sprawa) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !m.blad.isEmpty { PasekBledu(tekst: m.blad) { Task { await m.wczytaj() } } }
                Text(s.tytul).font(.title2.weight(.bold)).foregroundStyle(.white)
                VStack(alignment: .leading, spacing: 3) {
                    Text(s.stan.0).fontWeight(.semibold).foregroundStyle(s.stan.1)
                    Text(s.opis).foregroundStyle(Kolory.tekst2)
                }
                .font(.footnote)
                ForEach(s.obrazy, id: \.self) { u in
                    AsyncImage(url: u) { $0.resizable().scaledToFit() } placeholder: { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if !s.tresc.isEmpty { Text(s.tresc).foregroundStyle(.white).textSelection(.enabled) }
                if !s.pola.isEmpty { pola(s) }
                if s.dzial == .contact { kontakt(s) }
                VStack(spacing: 10) {
                    if s.dzial == .events { guzik("Edytuj", "pencil", .white) { edycja = true } }
                    ForEach(s.akcje) { a in
                        guzik(a.nazwa, a.ikona, a.grozna ? Kolory.czerwony : .white) {
                            if a.pytanie != nil { pytanie = a } else { Task { await m.wyslij(a.adres, a.dane) } }
                        }
                    }
                }
                .disabled(m.zajety)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { notatka = s.t("internal_notes") }
        .sheet(isPresented: $edycja) { FormularzWydarzenia(m: m, s: s) }
    }

    private func pola(_ s: Sprawa) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(s.pola) { p in
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.nazwa).font(.caption).foregroundStyle(Kolory.tekst2)
                    if let l = p.link { Link(p.wartosc, destination: l).foregroundStyle(Kolory.zloty) }
                    else { Text(p.wartosc).foregroundStyle(.white).textSelection(.enabled) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func guzik(_ n: String, _ i: String, _ k: Color, _ co: @escaping () -> Void) -> some View {
        Button(action: co) { Label(n, systemImage: i).frame(maxWidth: .infinity) }
            .buttonStyle(Przycisk(tlo: Kolory.karta2, kolor: k))
    }

    @ViewBuilder private func kontakt(_ s: Sprawa) -> some View {
        ForEach(Array((s.j["replies_log"] as? [[String: Any]] ?? []).enumerated()), id: \.offset) { _, o in
            VStack(alignment: .leading, spacing: 4) {
                Text("Wysłano: " + Czas.ladnie(Sprawa.t(o["sent_at"]))).font(.caption).foregroundStyle(Kolory.tekst2)
                Text(Sprawa.t(o["message"])).foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        pole("Odpowiedź e-mailem do \(s.t("email"))", $odpowiedz)
        if !komunikat.isEmpty { Text(komunikat).font(.footnote).foregroundStyle(Kolory.zielony) }
        guzik("Wyślij odpowiedź", "paperplane", Kolory.zloty) {
            komunikat = ""
            pytanie = AkcjaSprawy(nazwa: "Wyślij", ikona: "paperplane", pytanie: "Wysłać odpowiedź na adres \(s.t("email"))?",
                                  adres: "tvml-db.php?action=contact-send-reply", dane: ["id": Int(s.id) ?? 0, "message": odpowiedz])
        }
        .disabled(m.zajety || odpowiedz.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        pole("Notatka dla redakcji", $notatka)
        if notatka.trimmingCharacters(in: .whitespacesAndNewlines) != s.t("internal_notes") {
            guzik("Zapisz notatkę", "square.and.arrow.down", .white) {
                let d: [String: Any] = ["id": Int(s.id) ?? 0, "status": s.status, "internal_notes": notatka]
                Task { await m.wyslij("tvml-db.php?action=contact-update-message", d) }
            }
            .disabled(m.zajety)
        }
    }

    private func pole(_ n: String, _ t: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(n).font(.caption).foregroundStyle(Kolory.tekst2)
            TextField("", text: t, axis: .vertical).lineLimit(3...10).foregroundStyle(.white)
                .padding(12)
                .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityLabel(n)
        }
    }
}

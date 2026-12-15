// Reżyserka natywnie (Karol 15.12.2026): multikamera — podgląd programu i wszystkich kamer, przełączanie wizji,
// belki, plansze, napis, logo, wyciszenie, start i koniec. Wchodzi się z telefonu, który nadaje, albo bez kamery
// („Reżyseruj” przy trwającej transmisji / „Tylko reżyseruję” przy nowej). Podglądy kamer: na żywo przez LiveTVML, a bez niego co ~2 s (op klatki).
import SwiftUI

extension LiveAPI {
    func klatki(_ id: String) async throws -> [String: UIImage] {
        let j = try await wyslij(["op": "klatki", "id": id])
        var out: [String: UIImage] = [:]
        for (k, v) in (j["klatki"] as? [String: Any]) ?? [:] {
            if let d = v as? [String: Any], let b = d["jpg"] as? String, let dane = Data(base64Encoded: b), let o = UIImage(data: dane) { out[k] = o }
        }
        return out
    }
}

struct Rezyserka: View {
    @ObservedObject var m: LiveModel
    let zamknij: () -> Void
    @State private var klatki: [String: UIImage] = [:]
    @StateObject private var podglady = LTVPodglady()
    @State private var tytul = ""
    @State private var napis = ""
    @State private var nowaBelka = false
    @State private var nbKto = ""
    @State private var nbFunkcja = ""
    @State private var pytajKoniec = false

    private let kolumny = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        NavigationStack {
            if let t = m.t {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        program(t)
                        Text("Kamery").font(.headline)
                        if t.kamery.isEmpty {
                            Text("Czekam na kamery — telefony dołączają w aplikacji: Studio → Na żywo → „Studio”, albo kodem QR z panelu.")
                                .font(.footnote).foregroundStyle(Kolory.tekst2)
                        }
                        LazyVGrid(columns: kolumny, spacing: 8) {
                            ForEach(t.kamery) { k in kamera(k, t) }
                        }
                        if t.trwa && !t.kamery.isEmpty {
                            Text("Interkom").font(.headline)
                            PrzyciskMow(tekst: "Przytrzymaj — mów do wszystkich", mowie: m.mowie, start: { m.ikZacznij("wszyscy") }, stop: { m.ikPusc() })
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(["wchodzisz", "zejdz", "koniec"], id: \.self) { k in
                                        Button(ikTekstSzybki(k)) { Task { await m.ikSzybka(k, do: "wszyscy") } }.buttonStyle(.bordered)
                                    }
                                }
                            }
                            IkLista(m: m, ile: 5)
                        }
                        if t.stan == "gotowa" { przedStartem(t) }
                        grafiki(t)
                        sterowanie(t)
                    }
                    .padding(14)
                }
                .background(Kolory.tlo.ignoresSafeArea())
                .navigationTitle(t.tytul)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zamknij", action: zamknij) } }
                .task(id: t.id + (t.ltv == true ? "-ltv" : "")) {
                    if t.ltv == true { await podglady.ogladaj(api: m.api, id: t.id) } else { await odswiezajKlatki(t.id) }
                }
                .confirmationDialog("Zakończyć?", isPresented: $pytajKoniec, titleVisibility: .visible) {
                    Button(t.proba == true ? "Zakończ próbę" : "Zakończ transmisję", role: .destructive) { Task { await m.zakoncz(); zamknij() } }
                    Button("Reżyseruj dalej", role: .cancel) {}
                } message: { Text(t.proba == true ? "Nagranie trafi do archiwum w Studiu." : "Transmisja na Facebooku się zakończy. Nagranie trafi do archiwum w Studiu.") }
                .alert("Nowa belka", isPresented: $nowaBelka) {
                    TextField("Imię i nazwisko", text: $nbKto)
                    TextField("Funkcja", text: $nbFunkcja)
                    Button("Dodaj i pokaż") {
                        let stare = (t.belki ?? []).map { ["id": $0.id, "kto": $0.kto, "funkcja": $0.funkcja] }
                        let id = "b" + String(UUID().uuidString.lowercased().filter(\.isHexDigit).prefix(6))
                        Task { await m.steruj(["belki": stare + [["id": id, "kto": nbKto, "funkcja": nbFunkcja]], "belka_na": id]); nbKto = ""; nbFunkcja = "" }
                    }
                    Button("Anuluj", role: .cancel) {}
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).background(Kolory.tlo)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { napis = m.t?.napis ?? ""; tytul = m.t?.tytul ?? "" }
    }

    // MARK: przed startem — tytuł, cel i format (Karol 15.12: ustawiane w reżyserce, nie na ekranie startowym)

    private func przedStartem(_ t: Transmisja) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Przed startem").font(.headline)
            HStack {
                TextField("Tytuł na Facebooku", text: $tytul).textFieldStyle(.roundedBorder)
                Button("Zapisz") { Task { await m.steruj(["tytul": tytul]) } }.buttonStyle(.bordered).disabled(tytul.isEmpty || tytul == t.tytul)
            }
            HStack(spacing: 8) {
                wybor("Facebook TVML", t.proba != true) { await m.steruj(["cel": "fb"]) }
                wybor("Próba", t.proba == true) { await m.steruj(["cel": "proba"]) }
            }
            HStack(spacing: 8) {
                wybor("Poziomo 16:9", t.format != "pionowy") { await m.steruj(["format": "poziomy"]) }
                wybor("Pionowo 9:16", t.format == "pionowy") { await m.steruj(["format": "pionowy"]) }
            }
        }
    }

    private func wybor(_ nazwa: String, _ on: Bool, _ a: @escaping () async -> Void) -> some View {
        Button { Task { await a() } } label: { Text(nazwa).frame(maxWidth: .infinity) }
            .buttonStyle(Przycisk(tlo: on ? Kolory.zloty : Kolory.karta2, kolor: on ? Kolory.naZlotym : .white))
    }

    // MARK: program

    private func program(_ t: Transmisja) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                Kolory.karta2
                if t.ltv == true, let w = t.wizja, let o = podglady.tory[w] {
                    LTVObraz(tor: o)
                } else if let o = klatki["prog"], t.stan == "nadaje" {
                    Image(uiImage: o).resizable().scaledToFit()
                } else {
                    Text(t.stan == "gotowa" ? "Program pojawi się po rozpoczęciu. Wybierz kamerę na wizję poniżej."
                         : t.stan == "start" ? (t.proba == true ? "Uruchamiam próbę…" : "Łączę z Facebookiem…") : "Kończę…")
                        .font(.footnote).foregroundStyle(Kolory.tekst2).multilineTextAlignment(.center).padding()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                HStack(spacing: 6) {
                    Text(t.stan == "nadaje" ? (t.proba == true ? "● PRÓBA · " : "● PROGRAM · ") + czas(t.czas) : (t.stan == "gotowa" ? "Przygotowana" : "…"))
                        .font(.caption.weight(.heavy)).padding(.horizontal, 8).padding(.vertical, 4)
                        .background(t.stan == "nadaje" ? Kolory.czerwony : Color.black.opacity(0.6), in: Capsule())
                    if t.stan == "nadaje", t.proba != true {
                        Label("\(t.widzowie ?? 0)", systemImage: "eye").font(.caption.weight(.bold))
                            .padding(.horizontal, 8).padding(.vertical, 4).background(Color.black.opacity(0.6), in: Capsule())
                    }
                }
                .padding(8)
            }
            .aspectRatio(t.format == "pionowy" ? 9.0 / 16.0 : 16.0 / 9.0, contentMode: .fit)
            .frame(maxHeight: t.format == "pionowy" ? 360 : nil)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            if t.ltv == true, let b = podglady.blad { Text(b).font(.caption).foregroundStyle(Kolory.czerwony) }
            if let b = t.blad, !b.isEmpty { Text(b).font(.caption).foregroundStyle(Kolory.czerwony) }
        }
    }

    // MARK: kamery

    private func kamera(_ k: LiveKamera, _ t: Transmisja) -> some View {
        let naWizji = t.wizja == k.id
        return Button {
            if !naWizji { Task { await m.steruj(["wizja": k.id]) } }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                ZStack {
                    Kolory.karta2
                    if let o = podglady.tory[k.id] {
                        LTVObraz(tor: o).allowsHitTesting(false)
                    } else if let o = klatki[k.id] {
                        Image(uiImage: o).resizable().scaledToFill()
                    } else {
                        Image(systemName: k.zywa ? "video.fill" : "video.slash").font(.title2).foregroundStyle(Kolory.tekst2)
                    }
                    VStack {
                        HStack {
                            if naWizji {
                                Text("WIZJA").font(.caption2.weight(.heavy)).padding(.horizontal, 6).padding(.vertical, 3)
                                    .background(Kolory.czerwony, in: Capsule())
                            }
                            Spacer()
                        }
                        Spacer()
                    }
                    .padding(6)
                }
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(naWizji ? Kolory.czerwony : Color.clear, lineWidth: 3))
                HStack(spacing: 5) {
                    Circle().fill(k.zywa ? Color.green : Kolory.tekst2).frame(width: 7, height: 7)
                    Text(k.nazwa + (k.kto.isEmpty ? "" : " · " + k.kto)).font(.caption.weight(.semibold)).lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: grafiki

    private func grafiki(_ t: Transmisja) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Belki").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(t.belki ?? []) { x in
                        let na = t.belka_na == x.id
                        Button { Task { await m.steruj(["belka_na": na ? NSNull() as Any : x.id as Any]) } } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(x.kto).font(.caption.weight(.bold)).lineLimit(1)
                                Text(na ? "Na wizji — zdejmij" : (x.funkcja.isEmpty ? "Pokaż" : x.funkcja)).font(.caption2).lineLimit(1)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(na ? Kolory.zloty : Kolory.karta2, in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(na ? Kolory.naZlotym : .white)
                        }
                    }
                    Button { nowaBelka = true } label: {
                        Label("Belka", systemImage: "plus").font(.caption.weight(.bold)).padding(.horizontal, 12).padding(.vertical, 12)
                            .background(Kolory.karta2, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            Text("Plansze").font(.headline)
            HStack(spacing: 8) {
                plansza("Przerwa", "przerwa", t)
                plansza("Tytuł", "tytul", t)
                plansza("Napis", "napis", t)
            }
            HStack {
                TextField("Napis na planszy / pasku", text: $napis).textFieldStyle(.roundedBorder)
                Button("Ustaw") { Task { await m.steruj(["napis": napis]) } }.buttonStyle(.bordered)
            }
        }
    }

    private func plansza(_ nazwa: String, _ id: String, _ t: Transmisja) -> some View {
        let na = t.plansza == id
        return Button { Task { await m.steruj(["plansza": na ? NSNull() as Any : id as Any]) } } label: {
            Text(nazwa).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(na ? Kolory.zloty : Kolory.karta2, in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(na ? Kolory.naZlotym : .white)
        }
        .buttonStyle(.plain)
    }

    // MARK: sterowanie

    private func sterowanie(_ t: Transmisja) -> some View {
        VStack(spacing: 10) {
            Toggle("Logo TVML w rogu", isOn: Binding(get: { t.logo ?? true }, set: { v in Task { await m.steruj(["logo": v]) } }))
            Toggle("Wycisz dźwięk", isOn: Binding(get: { t.wycisz ?? false }, set: { v in Task { await m.steruj(["wycisz": v]) } }))
            if t.stan == "gotowa" {
                Button { Task { if !tytul.isEmpty, tytul != t.tytul { await m.steruj(["tytul": tytul]) }; await m.rozpocznij() } } label: {
                    Text(t.proba == true ? "● Rozpocznij próbę" : "● Rozpocznij transmisję").frame(maxWidth: .infinity)
                }
                .buttonStyle(Przycisk(tlo: Kolory.czerwony, kolor: .white))
                .disabled(m.pracuje || !t.kamery.contains(where: \.zywa))
                if !t.kamery.contains(where: \.zywa) {
                    Text("Rozpoczniesz, gdy co najmniej jedna kamera wyśle obraz.").font(.caption).foregroundStyle(Kolory.tekst2)
                }
            } else if t.stan != "konczy" {
                Button { pytajKoniec = true } label: { Text("■ Zakończ").frame(maxWidth: .infinity) }
                    .buttonStyle(Przycisk(tlo: Kolory.czerwony, kolor: .white))
            }
        }
        .padding(12)
        .background(Kolory.karta, in: RoundedRectangle(cornerRadius: 14))
    }

    private func odswiezajKlatki(_ id: String) async {
        while !Task.isCancelled {
            if let k = try? await m.api.klatki(id) { klatki = k }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func czas(_ s: Int) -> String {
        let h = s / 3600, mm = (s / 60) % 60, ss = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, mm, ss) : String(format: "%d:%02d", mm, ss)
    }
}

// Natywne Studio Rolek — „Szablony i plansze” jak w edytorze panelu (panel-studio-rolek.js, zakładka szablony):
// kolory szablonu, ramka rolki, logo, plansza tytułowa i końcowa. Wszystko to składa serwer w gotowym filmie.
import SwiftUI

enum Szablony {
    /// id, nazwa, kolor akcentu, tło planszy — jak SZABLONY w panelu.
    static let szablony: [(id: String, nazwa: String, akcent: String, tlo: String)] = [
        ("tvml", "TVML", "#d4af37", "#0b1124"), ("na-sygnale", "Na sygnale", "#e11d2e", "#120708"),
        ("sport", "Sport", "#22c55e", "#06170d"), ("pogoda", "Pogoda", "#38bdf8", "#071a2b"),
        ("kultura", "Kultura", "#a78bfa", "#140d27"), ("czysty", "Czysty", "#ffffff", "#000000"),
    ]
    static let ramki: [(String, String)] = [
        ("brak", "Bez ramki"), ("biala", "Biała"), ("czarna", "Czarna"), ("kolor", "W kolorze szablonu"),
        ("polaroid", "Polaroid"), ("kino", "Kinowe pasy"), ("okno", "Okno na rozmytym tle"), ("tvml", "TVML z paskiem"),
    ]
}

struct ArkuszSzablonow: View {
    @ObservedObject var m: EdytorModel
    @Environment(\.dismiss) private var zamknij

    var body: some View {
        NavigationStack {
            Form {
                Section("Szablon (kolory napisów, belek i planszy)") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                        ForEach(Szablony.szablony, id: \.id) { s in
                            let tak = m.projekt.szablon == s.id
                            Button { m.zmien { $0.szablon = s.id } } label: {
                                VStack(spacing: 6) {
                                    RoundedRectangle(cornerRadius: 8).fill(Color(hex: s.tlo) ?? .black)
                                        .frame(height: 44)
                                        .overlay(Text("Aa").font(.headline.weight(.heavy)).foregroundStyle(Color(hex: s.akcent) ?? .yellow))
                                    Text(s.nazwa).font(.caption.weight(tak ? .bold : .regular)).lineLimit(1)
                                }
                                .padding(6)
                                .background(tak ? Color.yellow.opacity(0.18) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(tak ? Color.yellow : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Section("Ramka rolki") {
                    Kafelki(opcje: Szablony.ramki, wybrana: Binding(get: { m.projekt.ramka }, set: { v in m.zmien { $0.ramka = v } }))
                }
                Section("Logo") {
                    Toggle("Logo TVML w rogu (białe)", isOn: Binding(get: { m.projekt.logo }, set: { v in m.zmien { $0.logo = v } }))
                }
                Section {
                    Toggle("Pokaż", isOn: Binding(get: { m.projekt.intro.on }, set: { v in m.zmien { $0.intro.on = v } }))
                    TextField("Tytuł", text: Binding(get: { m.projekt.intro.tytul },
                                                     set: { v in m.zmien(scal: "intro.tytul") { $0.intro.tytul = String(v.prefix(90)) } }))
                    TextField("Podtytuł (np. miejsce i dzień)", text: Binding(get: { m.projekt.intro.pod },
                                                                             set: { v in m.zmien(scal: "intro.pod") { $0.intro.pod = String(v.prefix(90)) } }))
                } header: { Text("Plansza tytułowa (pierwsze 3 s)") }
                Section {
                    Toggle("Pokaż", isOn: Binding(get: { m.projekt.koniec.on }, set: { v in m.zmien { $0.koniec.on = v } }))
                    TextField("Napis", text: Binding(get: { m.projekt.koniec.tekst },
                                                     set: { v in m.zmien(scal: "koniec.tekst") { $0.koniec.tekst = String(v.prefix(60)) } }))
                } header: { Text("Plansza końcowa z logo (2,5 s)") }
                footer: { Text("Szablon, ramkę i plansze składa serwer — zobaczysz je w gotowym filmie.") }
            }
            .navigationTitle("Szablony i plansze").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gotowe") { zamknij() } } }
        }
    }
}

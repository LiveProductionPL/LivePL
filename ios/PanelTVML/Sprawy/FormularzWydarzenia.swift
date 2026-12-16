// Nowe wydarzenie i poprawki; te same pola co w formularzu panelu, do trzech zdjęć.
import PhotosUI
import SwiftUI

struct FormularzWydarzenia: View {
    @ObservedObject var m: SprawyModel
    let s: Sprawa?
    @Environment(\.dismiss) private var wroc
    @State private var tytul = ""
    @State private var opis = ""
    @State private var miejsce = ""
    @State private var gmina = ""
    @State private var organizator = ""
    @State private var bilety = ""
    @State private var zrodlo = ""
    @State private var podpis = ""
    @State private var dzien = Date()
    @State private var godzina = Date()
    @State private var koniec = Date()
    @State private var maGodzine = false
    @State private var maKoniec = false
    @State private var status = "pending"
    @State private var stare: [String] = []
    @State private var nowe: [UIImage] = []
    @State private var wybrane: [PhotosPickerItem] = []
    @State private var blad = ""
    @State private var zapis = false
    @State private var gotowe = false

    var body: some View {
        NavigationStack {
            Form {
                if !blad.isEmpty { Text(blad).foregroundStyle(Kolory.czerwony) }
                Section("Wydarzenie") {
                    TextField("Tytuł", text: $tytul, axis: .vertical)
                    TextField("Opis", text: $opis, axis: .vertical).lineLimit(4...12)
                }
                Section("Kiedy") {
                    DatePicker("Dzień", selection: $dzien, displayedComponents: .date)
                    Toggle("Godzina", isOn: $maGodzine)
                    if maGodzine { DatePicker("Początek", selection: $godzina, displayedComponents: .hourAndMinute) }
                    Toggle("Koniec", isOn: $maKoniec)
                    if maKoniec { DatePicker("Do", selection: $koniec) }
                }
                Section("Gdzie i kto") {
                    TextField("Miejsce", text: $miejsce)
                    TextField("Gmina", text: $gmina)
                    TextField("Organizator", text: $organizator)
                    TextField("Bilety", text: $bilety)
                    TextField("Link do źródła", text: $zrodlo)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                zdjecia
                Picker("Stan", selection: $status) {
                    Text("Do sprawdzenia").tag("pending")
                    Text("Zatwierdzone").tag("approved")
                    Text("Odrzucone").tag("rejected")
                }
            }
            .navigationTitle(s == nil ? "Nowe wydarzenie" : "Wydarzenie")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { wroc() }.disabled(zapis) }
                ToolbarItem(placement: .confirmationAction) {
                    if zapis { ProgressView() }
                    else { Button("Zapisz") { Task { await zapisz() } }.disabled(tytul.trimmingCharacters(in: .whitespaces).isEmpty) }
                }
            }
        }
        .interactiveDismissDisabled()
        .tint(Kolory.zloty)
        .preferredColorScheme(.dark)
        .onAppear(perform: wypelnij)
        .onChange(of: wybrane) { _, w in
            guard !w.isEmpty else { return }
            wybrane = []
            Task {
                for p in w {
                    if let d = try? await p.loadTransferable(type: Data.self), let z = UIImage(data: d) { nowe.append(z) }
                    else { blad = "Nie udało się wczytać zdjęcia." }
                }
            }
        }
    }

    private var zdjecia: some View {
        Section("Zdjęcia (do 3)") {
            ForEach(stare, id: \.self) { a in
                HStack {
                    AsyncImage(url: Sprawa.adresObrazu(a)) { $0.resizable().scaledToFill() } placeholder: { Kolory.karta2 }
                        .frame(width: 72, height: 54).clipShape(RoundedRectangle(cornerRadius: 8))
                    Spacer()
                    Button("Usuń", role: .destructive) { stare.removeAll { $0 == a } }.buttonStyle(.borderless)
                }
            }
            ForEach(Array(nowe.enumerated()), id: \.offset) { i, z in
                HStack {
                    Image(uiImage: z).resizable().scaledToFill()
                        .frame(width: 72, height: 54).clipShape(RoundedRectangle(cornerRadius: 8))
                    Spacer()
                    Button("Usuń", role: .destructive) { nowe.remove(at: i) }.buttonStyle(.borderless)
                }
            }
            if stare.count + nowe.count < 3 {
                PhotosPicker("Dodaj zdjęcie", selection: $wybrane, maxSelectionCount: 3 - stare.count - nowe.count, matching: .images)
            }
            TextField("Podpis zdjęcia (źródło)", text: $podpis)
        }
    }

    private func wypelnij() {
        guard !gotowe else { return }
        gotowe = true
        guard let s else { return }
        tytul = s.tytul
        opis = s.tresc
        miejsce = s.t("location")
        gmina = s.t("gmina")
        organizator = s.t("organizer")
        bilety = s.t("tickets")
        zrodlo = s.t("source_url")
        podpis = s.t("image_source")
        status = s.status
        stare = s.t("image_url").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        dzien = Czas.ymd.date(from: s.t("event_date")) ?? Date()
        if let g = Czas.hm.date(from: String(s.t("event_time").prefix(5))) { godzina = g; maGodzine = true }
        if let k = Czas.serwer.date(from: s.t("event_end")) { koniec = k; maKoniec = true }
    }

    private func zapisz() async {
        zapis = true
        defer { zapis = false }
        blad = ""
        do {
            while let z = nowe.first {
                let dane = "data:image/jpeg;base64," + Self.jpeg(z).base64EncodedString()
                let j = try await PanelApi.zapytaj("tvml-db.php?action=media-upload", m.sesja,
                                                   ["dataUrl": dane, "name": "wydarzenie.jpg", "folder": "wydarzenia"])
                guard let u = (j["media"] as? [String: Any])?["url"] as? String, !u.isEmpty else {
                    throw BladPanelu(kod: 0, tresc: "Nie udało się wgrać zdjęcia.")
                }
                stare.append(u)
                nowe.removeFirst() // przy ponownej próbie nie wgrywamy go drugi raz
            }
        } catch {
            blad = PanelApi.opis(error)
            return
        }
        var d: [String: Any] = [
            "title": tytul, "description": opis, "status": status, "location": miejsce, "gmina": gmina, "organizer": organizator,
            "tickets": bilety, "source_url": zrodlo, "image_source": podpis, "image_url": stare.joined(separator: ","),
        ]
        d["event_date"] = Czas.ymd.string(from: dzien)
        d["event_time"] = maGodzine ? Czas.hm.string(from: godzina) : ""
        d["event_end"] = maKoniec ? Czas.ymd.string(from: koniec) + " " + Czas.hm.string(from: koniec) : ""
        if let s { d["id"] = Int(s.id) ?? 0 }
        if await m.wyslij("tvml-db.php?action=events-save", d) { wroc() } else { blad = m.blad }
    }

    private static func jpeg(_ z: UIImage) -> Data {
        let k = min(1, 2000 / max(z.size.width, z.size.height))
        let r = CGSize(width: z.size.width * k, height: z.size.height * k)
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: r, format: f).jpegData(withCompressionQuality: 0.85) { _ in z.draw(in: CGRect(origin: .zero, size: r)) }
    }
}

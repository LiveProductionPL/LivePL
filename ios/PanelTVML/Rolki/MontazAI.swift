// Natywne Studio Rolek — „Rolka z AI” (op ai_montaz, jak w panelu): redaktor wybiera nagrania, pisze jednym zdaniem,
// o czym jest rolka, wybiera styl i długość. Telefon wycina po kilka kadrów z nagrań (JPEG ~384 px), AI na serwerze
// wybiera ujęcia, układa je z przejściami, dopisuje napisy i planszę. Wynik zastępuje oś czasu (da się cofnąć ↶).
// Limit serwera: 20 próśb na godzinę na redakcję (jak w panelu).
import AVFoundation
import SwiftUI

extension EdytorModel {
    /// Kadry do AI: po kilka z każdego nagrania, razem najwyżej 48 (jak panel).
    func kadryAI(_ mids: [String], postep: @escaping (Double) -> Void) async -> [String: [[String: Any]]] {
        let lista = mids.compactMap { media[$0] }
        let budzet = max(1, 48 / max(1, lista.count))
        let ile: (Media) -> Int = { m in m.typ == "obraz" ? 1 : min(budzet, max(2, min(8, Int(((m.dlugosc > 0 ? m.dlugosc : 4) / 3).rounded())))) }
        let razem = max(1, lista.reduce(0) { $0 + ile($1) })
        var wynik: [String: [[String: Any]]] = [:]
        var n = 0
        func jpg(_ cg: CGImage) -> String? {
            let ui = UIImage(cgImage: cg)
            let k = 384 / max(ui.size.width, ui.size.height, 1)
            let rozm = CGSize(width: max(16, (ui.size.width * k).rounded()), height: max(16, (ui.size.height * k).rounded()))
            let f = UIGraphicsImageRendererFormat(); f.scale = 1
            let maly = UIGraphicsImageRenderer(size: rozm, format: f).image { _ in ui.draw(in: CGRect(origin: .zero, size: rozm)) }
            return maly.jpegData(compressionQuality: 0.62).map { "data:image/jpeg;base64," + $0.base64EncodedString() }
        }
        for m in lista {
            guard let url = m.url else { continue }
            var kadry: [[String: Any]] = []
            if m.typ == "obraz" {
                let dane: Data? = url.isFileURL ? try? Data(contentsOf: url) : (try? await URLSession.shared.data(from: url))?.0
                if let d = dane, let ui = UIImage(data: d) {
                    let f = UIGraphicsImageRendererFormat(); f.scale = 1
                    let pion = UIGraphicsImageRenderer(size: ui.size, format: f).image { _ in ui.draw(at: .zero) }
                    if let cg = pion.cgImage, let s = jpg(cg) { kadry.append(["t": 0, "img": s]) }
                }
                n += 1; postep(Double(n) / Double(razem))
            } else {
                let g = AVAssetImageGenerator(asset: Podglad.asset(url))
                g.appliesPreferredTrackTransform = true
                g.maximumSize = CGSize(width: 640, height: 640)
                g.requestedTimeToleranceBefore = CMTime(seconds: 0.3, preferredTimescale: 600)
                g.requestedTimeToleranceAfter = CMTime(seconds: 0.3, preferredTimescale: 600)
                let dl = m.dlugosc > 0 ? m.dlugosc : 4, q = ile(m)
                for j in 0..<q {
                    let t = (dl * (Double(j) + 0.5) / Double(q) * 100).rounded() / 100
                    if let (cg, _) = try? await g.image(at: CMTime(seconds: t, preferredTimescale: 600)), let s = jpg(cg) {
                        kadry.append(["t": t, "img": s])
                    }
                    n += 1; postep(min(0.99, Double(n) / Double(razem)))
                }
            }
            wynik[m.id] = kadry
        }
        return wynik
    }

    /// Wysyła prośbę do AI i podmienia projekt (jedna zmiana w historii — da się cofnąć).
    func montazAI(mids: [String], opis: String, styl: String, dlugosc: Int, opcje: [String: Bool],
                  etap: @escaping (String) -> Void) async -> Bool {
        pauza()
        await zapiszTeraz()
        etap("Oglądam nagrania…")
        let kadry = await kadryAI(mids) { p in etap("Oglądam nagrania… \(Int(p * 100))%") }
        etap("AI układa rolkę… (do minuty)")
        do {
            let j = try await api.wyslij(["op": "ai_montaz", "id": id, "opis": opis, "styl": styl, "dlugosc": dlugosc,
                                          "mids": mids, "kadry": kadry, "opcje": opcje])
            guard let pj = j["projekt"] else { blad = "AI nie ułożyło rolki — spróbuj jeszcze raz."; return false }
            let nowy = try JSONDecoder().decode(Projekt.self, from: JSONSerialization.data(withJSONObject: pj))
            if let md = j["media"], let m = try? JSONDecoder().decode(Media.self, from: JSONSerialization.data(withJSONObject: md)) {
                media[m.id] = m
            }
            if let t = j["tytul"] as? String, !t.isEmpty { tytul = t }
            zaznaczenie = nil
            zmien { $0 = nowy }
            skocz(0)
            pokaz("Gotowe — AI ułożyło rolkę: \(nowy.klipy.count) ujęć. Obejrzyj ▶ i popraw, co chcesz.")
            return true
        } catch {
            blad = error.localizedDescription
            return false
        }
    }
}

struct MontazAI: View {
    @ObservedObject var m: EdytorModel
    @Environment(\.dismiss) private var zamknij
    @State private var wybrane: Set<String> = []
    @State private var opis = ""
    @State private var styl = "auto"
    @State private var dl = 30
    @State private var ujecia = true
    @State private var tytul = true
    @State private var muzyka = true
    @State private var post = true
    @State private var trwa = false
    @State private var etap = ""
    @State private var start = false

    private let style: [(String, String)] = [("auto", "Sam dobierz"), ("na-sygnale", "Na sygnale"), ("sport", "Sport"),
                                             ("pogoda", "Pogoda"), ("kultura", "Kultura"), ("wydarzenie", "Wydarzenie")]

    private var nagrania: [Media] {
        m.media.values.filter { $0.typ != "audio" }.sorted { $0.id < $1.id }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Wybierz nagrania i napisz jednym zdaniem, o czym jest rolka. AI obejrzy nagrania, wybierze najlepsze ujęcia, ułoży je, doda napisy i planszę. Potem wszystko poprawisz.")
                        .font(.subheadline).foregroundStyle(.secondary)

                    Text("1. Nagrania (\(wybrane.count) z \(nagrania.count))").font(.headline)
                    if nagrania.isEmpty {
                        Text("Najpierw dodaj nagrania do rolki (przycisk „Dodaj”).").font(.footnote).foregroundStyle(.secondary)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 8) {
                        ForEach(nagrania) { md in
                            let wyb = wybrane.contains(md.id)
                            Button {
                                if wyb { wybrane.remove(md.id) } else { wybrane.insert(md.id) }
                            } label: {
                                ZStack(alignment: .topTrailing) {
                                    Group {
                                        if let o = m.miniatury.obraz(md, 0) { Image(uiImage: o).resizable().scaledToFill() }
                                        else { Color.gray.opacity(0.3) }
                                    }
                                    .frame(width: 76, height: 100).clipped()
                                    .opacity(md.gotowy ? 1 : 0.4)
                                    Image(systemName: wyb ? "checkmark.circle.fill" : "circle")
                                        .font(.title3).foregroundStyle(wyb ? Color.yellow : Color.white).padding(4)
                                    Text(md.typ == "obraz" ? "Zdjęcie" : String(format: "%.0f s", md.dlugosc))
                                        .font(.caption2.weight(.bold)).padding(3)
                                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4))
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(4)
                                }
                                .frame(width: 76, height: 100)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(wyb ? Color.yellow : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                            .disabled(!md.gotowy)
                        }
                    }

                    Text("2. O czym jest rolka?").font(.headline)
                    TextField("np. Pożar stodoły w Wilkowicach, gasiło 6 zastępów straży, nikt nie ucierpiał", text: $opis, axis: .vertical)
                        .lineLimit(3...6).textFieldStyle(.roundedBorder)
                    Text("AI pisze napisy tylko z Twojego opisu i z tego, co widać — nie zmyśla nazwisk ani liczb. Możesz podyktować opis mikrofonem na klawiaturze.")
                        .font(.caption).foregroundStyle(.secondary)

                    Text("3. Styl").font(.headline)
                    Kafelki(opcje: style, wybrana: $styl)
                    Text("Długość").font(.headline)
                    Kafelki(opcje: [15, 30, 45, 60].map { ("\($0)", "\($0) s") },
                            wybrana: Binding(get: { "\(dl)" }, set: { dl = Int($0) ?? 30 }))

                    Text("AI ma też").font(.headline)
                    Toggle("Wybrać najlepsze ujęcia", isOn: $ujecia)
                    Toggle("Dodać planszę tytułową", isOn: $tytul)
                    Toggle("Podłożyć muzykę", isOn: $muzyka)
                    Toggle("Napisać tekst posta FB/IG", isOn: $post)

                    if !m.projekt.klipy.isEmpty {
                        Text("Ułożona rolka zastąpi obecną oś czasu (możesz to cofnąć przyciskiem ↶).")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button {
                        Task {
                            trwa = true
                            let ok = await m.montazAI(mids: Array(wybrane), opis: opis, styl: styl, dlugosc: dl,
                                                      opcje: ["ujecia": ujecia, "tytul": tytul, "muzyka": muzyka, "post": post]) { e in etap = e }
                            trwa = false
                            if ok { zamknij() }
                        }
                    } label: {
                        HStack {
                            if trwa { ProgressView().tint(.white) } else { Image(systemName: "sparkles") }
                            Text(trwa ? etap : "Zrób rolkę").fontWeight(.bold)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Color.purple, in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.white)
                    }
                    .disabled(trwa || wybrane.isEmpty)
                }
                .padding()
            }
            .navigationTitle("Rolka z AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zamknij") { zamknij() }.disabled(trwa) } }
            .interactiveDismissDisabled(trwa)
        }
        .onAppear {
            guard !start else { return }
            start = true
            wybrane = Set(nagrania.filter(\.gotowy).map(\.id))
        }
    }
}

/// Kafelki wyboru jednej opcji (styl, długość, przejście).
struct Kafelki: View {
    let opcje: [(String, String)]
    @Binding var wybrana: String
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
            ForEach(opcje, id: \.0) { o in
                Button { wybrana = o.0 } label: {
                    Text(o.1).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(wybrana == o.0 ? Color.yellow : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(wybrana == o.0 ? Color.black : Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

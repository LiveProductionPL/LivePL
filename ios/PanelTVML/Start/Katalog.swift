// Natywny ekran startowy Panelu TVML (projekt: Figma „Panel TVML — aplikacja natywna”, ekrany v4, Karol 14.12.2026).
// Katalog działów i narzędzi: nazwy, ikony SF Symbols i kolory ikon. Które narzędzia widzi dana osoba, mówi panel
// (most „panelSesja” w PanelWidok.swift — te same uprawnienia i „Dostosuj menu” co w przeglądarce).
import SwiftUI

enum Kolory {
    static let tlo = Color.black
    static let karta = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
    static let karta2 = Color(red: 0x2C / 255, green: 0x2C / 255, blue: 0x2E / 255)
    static let zloty = Color(red: 0xD4 / 255, green: 0xAF / 255, blue: 0x37 / 255)
    static let naZlotym = Color(red: 0x1C / 255, green: 0x16 / 255, blue: 0x06 / 255)
    static let tekst2 = Color(red: 0x8E / 255, green: 0x8E / 255, blue: 0x93 / 255)
    static let czerwony = Color(red: 1, green: 0x45 / 255, blue: 0x3A / 255)
    static let zielony = Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255)

    static func hex(_ h: UInt32) -> Color {
        Color(red: Double((h >> 16) & 0xFF) / 255, green: Double((h >> 8) & 0xFF) / 255, blue: Double(h & 0xFF) / 255)
    }
}

struct Dzial: Identifiable, Hashable {
    let id: String          // data-group w panelu
    let nazwa: String       // nazwa kafla na starcie
    let tytul: String       // tytuł ekranu poddziału
    let ikona: String
    let kolor: Color
}

struct NarzedziePanelu: Hashable {
    let ikona: String
    let kolor: Color
    let nazwa: String?      // nazwa zamiast tej z panelu (np. „Studio” zamiast „Studio Rolek”)
}

enum Katalog {
    static let dzialy: [Dzial] = [
        Dzial(id: "redakcja", nazwa: "Redakcja", tytul: "Redakcja", ikona: "doc.text.fill", kolor: Kolory.hex(0xFF9F0A)),
        Dzial(id: "wideo", nazwa: "Studio", tytul: "Wideo i social", ikona: "video.fill", kolor: Kolory.hex(0xFF375F)),
        Dzial(id: "pogoda", nazwa: "Pogoda", tytul: "Pogoda", ikona: "cloud.sun.fill", kolor: Kolory.hex(0x0A84FF)),
        Dzial(id: "kontakt", nazwa: "Kontakt", tytul: "Kontakt", ikona: "envelope.fill", kolor: Kolory.hex(0x30D158)),
        Dzial(id: "strona", nazwa: "Strona", tytul: "Strona", ikona: "globe", kolor: Kolory.hex(0x5E5CE6)),
        Dzial(id: "ai", nazwa: "Łukasz AI", tytul: "Łukasz AI", ikona: "sparkles", kolor: Kolory.hex(0xBF5AF2)),
        Dzial(id: "statystyki", nazwa: "Statystyki", tytul: "Statystyki", ikona: "chart.xyaxis.line", kolor: Kolory.hex(0x64D2FF)),
        Dzial(id: "system", nazwa: "System", tytul: "System", ikona: "gearshape.fill", kolor: Kolory.hex(0x8E8E93)),
    ]

    static func dzial(_ id: String) -> Dzial? { dzialy.first { $0.id == id } }

    static let narzedzia: [String: NarzedziePanelu] = [
        "editor": NarzedziePanelu(ikona: "square.and.pencil", kolor: Kolory.hex(0xD4AF37), nazwa: "Nowy artykuł"),
        "articles": NarzedziePanelu(ikona: "doc.on.doc.fill", kolor: Kolory.hex(0xFF9F0A), nazwa: nil),
        "categories": NarzedziePanelu(ikona: "square.grid.2x2.fill", kolor: Kolory.hex(0x5E5CE6), nazwa: nil),
        "tags": NarzedziePanelu(ikona: "tag.fill", kolor: Kolory.hex(0x30D158), nazwa: nil),
        "images": NarzedziePanelu(ikona: "photo.fill", kolor: Kolory.hex(0x0A84FF), nazwa: nil),
        "zrodla": NarzedziePanelu(ikona: "books.vertical.fill", kolor: Kolory.hex(0xAC8E68), nazwa: nil),
        "wiadomosci": NarzedziePanelu(ikona: "bubble.left.and.text.bubble.right.fill", kolor: Kolory.hex(0x30D158), nazwa: nil),
        "uwagi": NarzedziePanelu(ikona: "text.bubble.fill", kolor: Kolory.hex(0xFF453A), nazwa: nil),
        "zlecenia-ai": NarzedziePanelu(ikona: "sparkles", kolor: Kolory.hex(0xBF5AF2), nazwa: nil),
        "pogoda": NarzedziePanelu(ikona: "photo.on.rectangle.angled", kolor: Kolory.hex(0x0A84FF), nazwa: nil),
        "pogoda-kasia": NarzedziePanelu(ikona: "doc.richtext.fill", kolor: Kolory.hex(0x64D2FF), nazwa: nil),
        "pogoda-nagrania": NarzedziePanelu(ikona: "video.fill", kolor: Kolory.hex(0x5E5CE6), nazwa: nil),
        "studio-rolek": NarzedziePanelu(ikona: "video.fill", kolor: Kolory.hex(0xFF375F), nazwa: "Studio"),
        "tydzien": NarzedziePanelu(ikona: "calendar", kolor: Kolory.hex(0x5E5CE6), nazwa: nil),
        "karuzela": NarzedziePanelu(ikona: "rectangle.stack.fill", kolor: Kolory.hex(0x0A84FF), nazwa: nil),
        "classifieds": NarzedziePanelu(ikona: "megaphone.fill", kolor: Kolory.hex(0xFF9F0A), nazwa: nil),
        "polls": NarzedziePanelu(ikona: "chart.bar.fill", kolor: Kolory.hex(0x30D158), nazwa: nil),
        "comments": NarzedziePanelu(ikona: "bubble.left.and.bubble.right.fill", kolor: Kolory.hex(0x0A84FF), nazwa: nil),
        "events": NarzedziePanelu(ikona: "calendar.badge.clock", kolor: Kolory.hex(0xFF375F), nazwa: nil),
        "ads": NarzedziePanelu(ikona: "rectangle.on.rectangle", kolor: Kolory.hex(0xAC8E68), nazwa: nil),
        "alerts": NarzedziePanelu(ikona: "exclamationmark.triangle.fill", kolor: Kolory.hex(0xFF453A), nazwa: nil),
        "contact": NarzedziePanelu(ikona: "tray.fill", kolor: Kolory.hex(0x30D158), nazwa: nil),
        "sms": NarzedziePanelu(ikona: "message.fill", kolor: Kolory.hex(0x30D158), nazwa: nil),
        "heatmap": NarzedziePanelu(ikona: "hand.tap.fill", kolor: Kolory.hex(0xFF9F0A), nazwa: nil),
        "analytics": NarzedziePanelu(ikona: "chart.line.uptrend.xyaxis", kolor: Kolory.hex(0x64D2FF), nazwa: nil),
        "mobile-app": NarzedziePanelu(ikona: "iphone", kolor: Kolory.hex(0x8E8E93), nazwa: nil),
        "serwery-prognoz": NarzedziePanelu(ikona: "server.rack", kolor: Kolory.hex(0x0A84FF), nazwa: nil),
        "help": NarzedziePanelu(ikona: "book.fill", kolor: Kolory.hex(0xAC8E68), nazwa: nil),
        "settings": NarzedziePanelu(ikona: "gearshape.fill", kolor: Kolory.hex(0x8E8E93), nazwa: nil),
    ]

    static func ikona(_ v: String) -> String { narzedzia[v]?.ikona ?? "square.fill" }
    static func kolor(_ v: String) -> Color { narzedzia[v]?.kolor ?? Kolory.karta2 }
    static func nazwa(_ w: WidokPanelu) -> String { narzedzia[w.v]?.nazwa ?? w.n }

    /// Skróty na start, zanim ktoś ustawi własne.
    static let domyslneSkroty = ["editor", "studio-rolek", "pogoda-kasia", "contact", "zlecenia-ai", "articles"]
}

// MARK: - wspólne klocki wyglądu

struct IkonaKwadrat: View {
    let ikona: String
    let kolor: Color
    var rozmiar: CGFloat = 32

    var body: some View {
        RoundedRectangle(cornerRadius: rozmiar * 0.27, style: .continuous)
            .fill(kolor)
            .frame(width: rozmiar, height: rozmiar)
            .overlay(
                Image(systemName: ikona)
                    .font(.system(size: rozmiar * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
            )
    }
}

struct Licznik: View {
    let n: Int
    var pilny = false

    var body: some View {
        Text(n > 99 ? "99+" : "\(n)")
            .font(.footnote.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(pilny ? .white : Kolory.tekst2)
            .padding(.horizontal, 8)
            .frame(minWidth: 24, minHeight: 22)
            .background(pilny ? Kolory.czerwony : Kolory.karta2, in: Capsule())
    }
}

struct NaglowekSekcji: View {
    let tytul: String
    var akcja: String?
    var wykonaj: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(tytul).font(.title2.weight(.bold)).foregroundStyle(.white)
            Spacer()
            if let akcja, let wykonaj {
                Button(akcja, action: wykonaj).font(.body).foregroundStyle(Kolory.zloty)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
    }
}

/// Lekkie wciśnięcie kafla, jak w systemie.
struct StylKafla: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

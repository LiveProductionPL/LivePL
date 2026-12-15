// Natywne Studio Rolek — model rolki taki sam jak w panelu (backend/lib/rolki.php, tvml_rolki_projekt).
// Serwer i tak poprawia każdy zapis (zakresy, listy), więc tu trzymamy się tych samych pól i domyślnych wartości.
import Foundation
import CoreGraphics

struct Klip: Codable, Identifiable, Equatable {
    var id = UUID()
    var m: String
    var od: Double
    var koniec: Double
    var tempo: Double = 1
    var glos: Double = 1
    var filtr = "brak"
    var kadr = "wypelnij"
    var ruch = "brak"
    var przejscie = "brak"
    var lustro = false
    /// Kadrowanie (tylko „wypełnij”): powiększenie 1–3, przesunięcie -1…1 (lewo/góra … prawo/dół).
    var zoom: Double = 1
    var kx: Double = 0
    var ky: Double = 0
    /// Poprawa dźwięku na serwerze: brak | wiatr | szum | ai.
    var czysc = "brak"

    enum CodingKeys: String, CodingKey { case m, od, koniec = "do", tempo, glos, filtr, kadr, ruch, przejscie, lustro, zoom, kx, ky, czysc }

    init(m: String, od: Double, koniec: Double, ruch: String = "brak") {
        self.m = m; self.od = od; self.koniec = koniec; self.ruch = ruch
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        m = try c.decodeIfPresent(String.self, forKey: .m) ?? ""
        od = try c.decodeIfPresent(Double.self, forKey: .od) ?? 0
        koniec = try c.decodeIfPresent(Double.self, forKey: .koniec) ?? od + 4
        tempo = try c.decodeIfPresent(Double.self, forKey: .tempo) ?? 1
        glos = try c.decodeIfPresent(Double.self, forKey: .glos) ?? 1
        filtr = try c.decodeIfPresent(String.self, forKey: .filtr) ?? "brak"
        kadr = try c.decodeIfPresent(String.self, forKey: .kadr) ?? "wypelnij"
        ruch = try c.decodeIfPresent(String.self, forKey: .ruch) ?? "brak"
        przejscie = try c.decodeIfPresent(String.self, forKey: .przejscie) ?? "brak"
        lustro = try c.decodeIfPresent(Bool.self, forKey: .lustro) ?? false
        zoom = try c.decodeIfPresent(Double.self, forKey: .zoom) ?? 1
        kx = try c.decodeIfPresent(Double.self, forKey: .kx) ?? 0
        ky = try c.decodeIfPresent(Double.self, forKey: .ky) ?? 0
        czysc = try c.decodeIfPresent(String.self, forKey: .czysc) ?? "brak"
    }

    /// Długość na osi (z tempem).
    var dlugosc: Double { (koniec - od) / max(0.25, tempo) }
}

struct Napis: Codable, Identifiable, Equatable {
    var id = UUID()
    var t: String
    var od: Double
    var koniec: Double
    var styl = "napis"
    var anim = "pop"
    var wyj = "auto"
    var poz = "dol"
    var kolor = "#ffffff"
    var rozmiar: Double = 1
    /// Miejsce wybrane palcem (ułamki kadru: środek napisu, dla belki lewa krawędź); nil = góra/środek/dół.
    var x: Double? = nil
    var y: Double? = nil

    enum CodingKeys: String, CodingKey { case t, od, koniec = "do", styl, anim, wyj, poz, kolor, rozmiar, x, y }

    /// Punkt zaczepienia w ułamkach kadru — tak samo jak przy składaniu filmu na serwerze.
    var zaczep: CGPoint {
        // Belka TVML zawsze od lewej krawędzi kadru (klin z logo), y — środek belki (jak tvml_rolki_belki_tvml).
        if styl == "belka_tvml" { return CGPoint(x: 0, y: y ?? (poz == "gora" ? 0.14 : poz == "srodek" ? 0.48 : 0.78)) }
        if let x, let y { return CGPoint(x: x, y: y) }
        if styl == "belka" { return CGPoint(x: 0.06, y: poz == "gora" ? 0.14 : poz == "srodek" ? 0.48 : 0.78) }
        return CGPoint(x: 0.5, y: poz == "gora" ? 0.17 : poz == "srodek" ? 0.5 : 0.74)
    }

    init(t: String, od: Double, koniec: Double) { self.t = t; self.od = od; self.koniec = koniec }
    /// Napis tylko do podglądu (plansza tytułowa).
    init(styl: String, t: String, x: Double, y: Double) { self.t = t; od = 0; koniec = 99; self.styl = styl; anim = "brak"; wyj = "brak"; self.x = x; self.y = y }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        t = try c.decodeIfPresent(String.self, forKey: .t) ?? ""
        od = try c.decodeIfPresent(Double.self, forKey: .od) ?? 0
        koniec = try c.decodeIfPresent(Double.self, forKey: .koniec) ?? od + 3
        styl = try c.decodeIfPresent(String.self, forKey: .styl) ?? "napis"
        anim = try c.decodeIfPresent(String.self, forKey: .anim) ?? "pop"
        wyj = try c.decodeIfPresent(String.self, forKey: .wyj) ?? "auto"
        poz = try c.decodeIfPresent(String.self, forKey: .poz) ?? "dol"
        kolor = try c.decodeIfPresent(String.self, forKey: .kolor) ?? "#ffffff"
        rozmiar = try c.decodeIfPresent(Double.self, forKey: .rozmiar) ?? 1
        x = try c.decodeIfPresent(Double.self, forKey: .x)
        y = try c.decodeIfPresent(Double.self, forKey: .y)
    }
}

/// Dodatkowa ścieżka dźwięku: lektor nagrany w aplikacji albo druga muzyka / efekt z pliku.
struct Dzwiek: Codable, Identifiable, Equatable {
    var id = UUID()
    var m: String
    /// Miejsce na osi rolki (s).
    var at: Double
    var od: Double = 0
    var koniec: Double
    var glos: Double = 1
    var typ = "lektor"
    var czysc = "brak"

    enum CodingKeys: String, CodingKey { case m, at, od, koniec = "do", glos, typ, czysc }

    init(m: String, at: Double, koniec: Double, typ: String) {
        self.m = m; self.at = at; self.koniec = koniec; self.typ = typ
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        m = try c.decodeIfPresent(String.self, forKey: .m) ?? ""
        at = try c.decodeIfPresent(Double.self, forKey: .at) ?? 0
        od = try c.decodeIfPresent(Double.self, forKey: .od) ?? 0
        koniec = try c.decodeIfPresent(Double.self, forKey: .koniec) ?? od + 5
        glos = try c.decodeIfPresent(Double.self, forKey: .glos) ?? 1
        typ = try c.decodeIfPresent(String.self, forKey: .typ) ?? "lektor"
        czysc = try c.decodeIfPresent(String.self, forKey: .czysc) ?? "brak"
    }

    var dlugosc: Double { max(0.1, koniec - od) }
}

struct Muzyka: Codable, Equatable {
    var m = ""
    var glos: Double = 0.35
    var od: Double = 0
    var wycisz = true

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        m = try c.decodeIfPresent(String.self, forKey: .m) ?? ""
        glos = try c.decodeIfPresent(Double.self, forKey: .glos) ?? 0.35
        od = try c.decodeIfPresent(Double.self, forKey: .od) ?? 0
        wycisz = try c.decodeIfPresent(Bool.self, forKey: .wycisz) ?? true
    }
}

struct Intro: Codable, Equatable {
    var on = false
    var tytul = ""
    var pod = ""
}

struct Plansza: Codable, Equatable {
    var on = true
    var tekst = "Więcej na tvml.pl"
}

struct Projekt: Codable, Equatable {
    var format = "9x16"
    var szablon = "tvml"
    var logo = true
    var ramka = "brak"
    /// Oprawa rolki (serwer rysuje PNG na cały kadr): brak, zimowa, swiateczna, alert, wypadek, pilne, zlota.
    var oprawa = "brak"
    var klipy: [Klip] = []
    var napisy: [Napis] = []
    var muzyka = Muzyka()
    var dzwieki: [Dzwiek] = []
    var intro = Intro()
    var koniec = Plansza()

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        format = try c.decodeIfPresent(String.self, forKey: .format) ?? "9x16"
        szablon = try c.decodeIfPresent(String.self, forKey: .szablon) ?? "tvml"
        logo = try c.decodeIfPresent(Bool.self, forKey: .logo) ?? true
        ramka = try c.decodeIfPresent(String.self, forKey: .ramka) ?? "brak"
        oprawa = try c.decodeIfPresent(String.self, forKey: .oprawa) ?? "brak"
        klipy = try c.decodeIfPresent([Klip].self, forKey: .klipy) ?? []
        napisy = try c.decodeIfPresent([Napis].self, forKey: .napisy) ?? []
        muzyka = try c.decodeIfPresent(Muzyka.self, forKey: .muzyka) ?? Muzyka()
        dzwieki = try c.decodeIfPresent([Dzwiek].self, forKey: .dzwieki) ?? []
        intro = try c.decodeIfPresent(Intro.self, forKey: .intro) ?? Intro()
        koniec = try c.decodeIfPresent(Plansza.self, forKey: .koniec) ?? Plansza()
    }

    /// Rozmiar gotowego filmu (słowniki serwera).
    var rozmiar: CGSize {
        switch format {
        case "4x5": return CGSize(width: 1080, height: 1350)
        case "1x1": return CGSize(width: 1080, height: 1080)
        case "16x9": return CGSize(width: 1920, height: 1080)
        default: return CGSize(width: 1080, height: 1920)
        }
    }

    /// Przejście między klipem i-1 a i (te same zasady co serwer: 0,5 s, najwyżej 40% krótszego klipu).
    func przejscieDl(_ i: Int) -> Double {
        guard i > 0, i < klipy.count, klipy[i - 1].przejscie != "brak" else { return 0 }
        return max(0.1, min(0.5, 0.4 * min(klipy[i - 1].dlugosc, klipy[i].dlugosc)))
    }

    /// Początki klipów na osi czasu.
    var poczatki: [Double] {
        var s: [Double] = []
        var t = 0.0
        for i in klipy.indices {
            if i > 0 { t += klipy[i - 1].dlugosc - przejscieDl(i) }
            s.append(t)
        }
        return s
    }

    var calosc: Double {
        guard let ost = klipy.indices.last else { return 0 }
        return poczatki[ost] + klipy[ost].dlugosc
    }

    /// Ile klipu i widać zanim zacznie się następny.
    func widoczne(_ i: Int) -> Double {
        i + 1 < klipy.count ? klipy[i].dlugosc - przejscieDl(i + 1) : klipy[i].dlugosc
    }

    func klip(w t: Double) -> Int? {
        let p = poczatki
        var wynik: Int?
        for i in klipy.indices where p[i] <= t + 1e-6 { wynik = i }
        return wynik
    }
}

struct Media: Codable, Identifiable, Equatable {
    var id: String
    var typ: String
    var nazwa: String
    var gotowy: Bool
    var dlugosc: Double
    var src: String
    /// Plik z telefonu przed wysłaniem — podgląd gra go od razu (nie wysyłany na serwer).
    var lokalny: URL?
    /// Naprawa uszkodzonego klipu na serwerze: "" | kolejka | trwa | gotowa | blad.
    var naprawa = ""
    var naprawaBlad = ""

    enum CodingKeys: String, CodingKey { case id, typ, nazwa, gotowy, dlugosc, src, naprawa, naprawaBlad = "naprawa_blad" }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        typ = try c.decodeIfPresent(String.self, forKey: .typ) ?? "wideo"
        nazwa = try c.decodeIfPresent(String.self, forKey: .nazwa) ?? ""
        gotowy = try c.decodeIfPresent(Bool.self, forKey: .gotowy) ?? false
        dlugosc = try c.decodeIfPresent(Double.self, forKey: .dlugosc) ?? 0
        src = try c.decodeIfPresent(String.self, forKey: .src) ?? ""
        naprawa = try c.decodeIfPresent(String.self, forKey: .naprawa) ?? ""
        naprawaBlad = try c.decodeIfPresent(String.self, forKey: .naprawaBlad) ?? ""
    }

    init(id: String, typ: String, nazwa: String, dlugosc: Double) {
        self.id = id; self.typ = typ; self.nazwa = nazwa; self.gotowy = false; self.dlugosc = dlugosc; self.src = ""
    }

    var url: URL? { lokalny ?? (src.isEmpty ? nil : URL(string: src, relativeTo: URL(string: "https://tvml.pl/"))?.absoluteURL) }
}

struct Rolka: Decodable {
    var id: String
    var tytul: String
    var stan: String
    var komunikat: String
    var wynik: String
    var postep: Int
    var etap: String
    var projekt: Projekt?
    var media: [Media]?

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        tytul = try c.decodeIfPresent(String.self, forKey: .tytul) ?? "Rolka"
        stan = try c.decodeIfPresent(String.self, forKey: .stan) ?? "robocza"
        komunikat = try c.decodeIfPresent(String.self, forKey: .komunikat) ?? ""
        wynik = try c.decodeIfPresent(String.self, forKey: .wynik) ?? ""
        postep = try c.decodeIfPresent(Int.self, forKey: .postep) ?? 0
        etap = try c.decodeIfPresent(String.self, forKey: .etap) ?? ""
        projekt = try c.decodeIfPresent(Projekt.self, forKey: .projekt)
        media = try c.decodeIfPresent([Media].self, forKey: .media)
    }

    enum CodingKeys: String, CodingKey { case id, tytul, stan, komunikat, wynik, postep, etap, projekt, media }
}

/// Listy wartości do menu (jak tvml_rolki_slowniki()).
enum Slowniki {
    static let oprawy: [(id: String, nazwa: String)] = [
        ("brak", "Bez oprawy"), ("zimowa", "Zimowa"), ("swiateczna", "Świąteczna"), ("alert", "Alert"),
        ("wypadek", "Wypadek"), ("pilne", "Pilne"), ("zlota", "Złota ramka"),
    ]
    static let filtr = ["brak", "cieply", "zimny", "czb", "kontrast", "kino", "retro", "noc", "jasny", "zywy", "pastel", "zloty", "zimowy", "sepia", "wyblakly", "mroczny", "dramat", "noir", "teal"]
    static let przejscie = ["brak", "przenikanie", "przesun", "wygladz", "zoom", "blysk", "kolo", "piksele", "rozmycie", "ciemnosc",
                            "rozplyw", "zaslona_l", "zaslona_g", "wjazd_p", "wjazd_g", "kolo_zam", "skos", "radar", "sciskanie", "paski", "okno", "drzwi"]
    static let styl = ["napis", "tabliczka", "tytul", "neon", "kinowy", "pilne", "cytat", "cien", "kontur", "zolty", "bialy_pasek", "czarny_pasek", "podpis", "wielki", "retro", "belka", "belka_tvml"]
    static let anim = ["zanik", "wjazd", "pop", "odbicie", "maszyna", "slowa", "brak"]
    static let poz = ["gora", "srodek", "dol"]
    static let wyj = ["auto", "zanik", "zmniejsz", "powieksz", "rozmycie", "brak"]
    static let nazwyWyj = ["auto": "Krótki zanik", "zanik": "Powolny zanik", "zmniejsz": "Zmniejszenie",
                           "powieksz": "Powiększenie", "rozmycie": "Rozmycie", "brak": "Cięcie"]
    static let format = ["9x16", "4x5", "1x1", "16x9"]

    /// Nazwa do pokazania („zaslona_l” → „Zasłona l”).
    static func nazwa(_ s: String) -> String {
        let znane: [String: String] = [
            "brak": "Brak", "cieply": "Ciepły", "zimny": "Zimny", "czb": "Czarno-biały", "jasny": "Jasny", "zywy": "Żywy",
            "zloty": "Złoty", "zimowy": "Zimowy", "wyblakly": "Wyblakły", "przesun": "Przesuń", "wygladz": "Wygładź",
            "blysk": "Błysk", "kolo": "Koło", "ciemnosc": "Ciemność", "rozplyw": "Rozpływ", "zaslona_l": "Zasłona w lewo",
            "zaslona_g": "Zasłona w górę", "wjazd_p": "Wjazd z prawej", "wjazd_g": "Wjazd z góry", "kolo_zam": "Koło zamykane",
            "sciskanie": "Ściskanie", "bialy_pasek": "Biały pasek", "czarny_pasek": "Czarny pasek", "zolty": "Żółty",
            "cien": "Cień", "belka": "Belka (kto i funkcja)", "belka_tvml": "Belka TVML", "gora": "Góra", "srodek": "Środek", "dol": "Dół", "slowa": "Słowa", "maszyna": "Maszyna do pisania",
        ]
        if let n = znane[s] { return n }
        let t = s.replacingOccurrences(of: "_", with: " ")
        return t.prefix(1).uppercased() + t.dropFirst()
    }
}

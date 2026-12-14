// Natywne Studio Rolek — filtry kolorów i przejścia w podglądzie, tak jak w edytorze panelu (panel-studio-rolek.js:
// FILTRY i efektPrz). Filtr to łańcuch funkcji CSS (sepia, saturate, hue-rotate, brightness, contrast, grayscale) —
// wszystkie są liniowe, więc składamy je w jedną macierz koloru 3×4 i nakładamy jednym CIColorMatrix.
import CoreImage
import UIKit

enum Filtry {
    /// Nazwa do pokazania i łańcuch jak w panelu.
    static let filtry: [(id: String, nazwa: String, css: [(String, Double)])] = [
        ("brak", "Oryginał", []),
        ("cieply", "Ciepły", [("sepia", 0.15), ("saturate", 1.1)]),
        ("zimny", "Zimny", [("hue", -12), ("saturate", 0.95), ("brightness", 1.03)]),
        ("czb", "Czarno-biały", [("grayscale", 1), ("contrast", 1.12)]),
        ("kontrast", "Mocny", [("contrast", 1.16), ("saturate", 1.22)]),
        ("kino", "Kino", [("contrast", 1.08), ("saturate", 0.86), ("sepia", 0.06)]),
        ("retro", "Retro", [("sepia", 0.35), ("contrast", 0.95), ("saturate", 1.05)]),
        ("noc", "Noc", [("brightness", 0.93), ("saturate", 0.72), ("hue", 12)]),
        ("jasny", "Jasny", [("brightness", 1.1), ("saturate", 1.05)]),
        ("zywy", "Żywy", [("saturate", 1.5), ("contrast", 1.05)]),
        ("pastel", "Pastel", [("saturate", 0.75), ("brightness", 1.08), ("contrast", 0.92)]),
        ("zloty", "Złota godzina", [("sepia", 0.3), ("saturate", 1.3), ("hue", -8), ("brightness", 1.04)]),
        ("zimowy", "Zimowy", [("hue", -20), ("saturate", 0.85), ("brightness", 1.06)]),
        ("sepia", "Sepia", [("sepia", 0.85)]),
        ("wyblakly", "Wyblakły", [("contrast", 0.85), ("saturate", 0.7), ("brightness", 1.06)]),
        ("mroczny", "Mroczny", [("brightness", 0.85), ("contrast", 1.2), ("saturate", 0.8)]),
        ("dramat", "Dramat", [("contrast", 1.3), ("saturate", 1.15), ("brightness", 0.95)]),
        ("noir", "Noir", [("grayscale", 1), ("contrast", 1.45), ("brightness", 0.92)]),
        ("teal", "Kino turkus", [("saturate", 1.1), ("hue", -6), ("contrast", 1.08)]),
    ]

    static let przejscia: [(id: String, nazwa: String)] = [
        ("brak", "Cięcie"), ("przenikanie", "Przenikanie"), ("przesun", "Przesunięcie"), ("wygladz", "Płynnie w bok"),
        ("zoom", "Zoom"), ("blysk", "Błysk"), ("kolo", "Koło"), ("piksele", "Piksele"), ("rozmycie", "Rozmycie"),
        ("ciemnosc", "Przez czerń"), ("rozplyw", "Rozpływ"), ("zaslona_l", "Zasłona w bok"), ("zaslona_g", "Zasłona w górę"),
        ("wjazd_p", "Wjazd z prawej"), ("wjazd_g", "Wjazd z góry"), ("kolo_zam", "Koło do środka"), ("skos", "Po skosie"),
        ("radar", "Radar"), ("sciskanie", "Ściśnięcie"), ("paski", "Paski"), ("okno", "Okno"), ("drzwi", "Drzwi"),
    ]

    static func nazwaFiltra(_ id: String) -> String { filtry.first { $0.id == id }?.nazwa ?? id }
    static func nazwaPrzejscia(_ id: String) -> String { przejscia.first { $0.id == id }?.nazwa ?? id }

    // MARK: macierz koloru

    /// Wiersze R, G, B: [r, g, b, przesunięcie] (wartości 0…1).
    typealias Macierz = [[Double]]
    static let jednostkowa: Macierz = [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0]]

    static func macierz(_ id: String) -> Macierz? {
        guard let f = filtry.first(where: { $0.id == id }), !f.css.isEmpty else { return nil }
        return f.css.reduce(jednostkowa) { zloz(krok($1.0, $1.1), $0) }
    }

    /// Macierz jednej funkcji CSS (wzory ze specyfikacji Filter Effects).
    static func krok(_ f: String, _ a: Double) -> Macierz {
        switch f {
        case "grayscale":
            let b = 1 - a
            return [[0.2126 + 0.7874 * b, 0.7152 - 0.7152 * b, 0.0722 - 0.0722 * b, 0],
                    [0.2126 - 0.2126 * b, 0.7152 + 0.2848 * b, 0.0722 - 0.0722 * b, 0],
                    [0.2126 - 0.2126 * b, 0.7152 - 0.7152 * b, 0.0722 + 0.9278 * b, 0]]
        case "sepia":
            let b = 1 - a
            return [[0.393 + 0.607 * b, 0.769 - 0.769 * b, 0.189 - 0.189 * b, 0],
                    [0.349 - 0.349 * b, 0.686 + 0.314 * b, 0.168 - 0.168 * b, 0],
                    [0.272 - 0.272 * b, 0.534 - 0.534 * b, 0.131 + 0.869 * b, 0]]
        case "saturate":
            let s = a
            return [[0.213 + 0.787 * s, 0.715 - 0.715 * s, 0.072 - 0.072 * s, 0],
                    [0.213 - 0.213 * s, 0.715 + 0.285 * s, 0.072 - 0.072 * s, 0],
                    [0.213 - 0.213 * s, 0.715 - 0.715 * s, 0.072 + 0.928 * s, 0]]
        case "hue":
            let r = a * .pi / 180, c = cos(r), s = sin(r)
            return [[0.213 + c * 0.787 - s * 0.213, 0.715 - c * 0.715 - s * 0.715, 0.072 - c * 0.072 + s * 0.928, 0],
                    [0.213 - c * 0.213 + s * 0.143, 0.715 + c * 0.285 + s * 0.140, 0.072 - c * 0.072 - s * 0.283, 0],
                    [0.213 - c * 0.213 - s * 0.787, 0.715 - c * 0.715 + s * 0.715, 0.072 + c * 0.928 + s * 0.072, 0]]
        case "brightness":
            return [[a, 0, 0, 0], [0, a, 0, 0], [0, 0, a, 0]]
        case "contrast":
            let p = 0.5 - 0.5 * a
            return [[a, 0, 0, p], [0, a, 0, p], [0, 0, a, p]]
        default:
            return jednostkowa
        }
    }

    /// Najpierw m1, potem m2.
    static func zloz(_ m2: Macierz, _ m1: Macierz) -> Macierz {
        (0..<3).map { r in
            var w = [0.0, 0, 0, 0]
            for c in 0..<3 { w[c] = (0..<3).reduce(0) { $0 + m2[r][$1] * m1[$1][c] } }
            w[3] = (0..<3).reduce(m2[r][3]) { $0 + m2[r][$1] * m1[$1][3] }
            return w
        }
    }

    static func nalozMacierz(_ obraz: CIImage, _ m: Macierz) -> CIImage {
        let w = { (r: Int) in CIVector(x: CGFloat(m[r][0]), y: CGFloat(m[r][1]), z: CGFloat(m[r][2]), w: 0) }
        return obraz.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": w(0), "inputGVector": w(1), "inputBVector": w(2),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: CGFloat(m[0][3]), y: CGFloat(m[1][3]), z: CGFloat(m[2][3]), w: 0),
        ]).applyingFilter("CIColorClamp")
    }

    // MARK: miniatury filtrów (arkusz wyboru)

    static let kontekst = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])

    static func podglad(_ ui: UIImage, _ id: String) -> UIImage {
        guard let m = macierz(id), let ci = CIImage(image: ui) else { return ui }
        let wynik = nalozMacierz(ci, m)
        guard let cg = kontekst.createCGImage(wynik, from: ci.extent) else { return ui }
        return UIImage(cgImage: cg, scale: ui.scale, orientation: ui.imageOrientation)
    }
}

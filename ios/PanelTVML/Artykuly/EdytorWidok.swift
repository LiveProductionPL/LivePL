// Pisanie: pola UITextView, bo tylko one trzymają pogrubienia i linki przy wpisywaniu, poprawianiu i dyktowaniu (jak EdytorWidok.kt).
// Ciąg akapitów = jedno pole; między polami stoją stałe bloki (zdjęcia, filmy, tabele).
import SwiftUI
import UIKit

private extension NSAttributedString.Key {
    /// Rodzaj akapitu: "<p>", "<h2>", "<ul><li>"… na wszystkich jego znakach razem z końcem wiersza.
    static let rodzaj = NSAttributedString.Key("pl.tvml.rodzaj")
    /// Znaczniki w tekście, od zewnętrznego.
    static let znaczniki = NSAttributedString.Key("pl.tvml.znaczniki")
}

private let zlotyUI = UIColor(red: 0xD4 / 255, green: 0xAF / 255, blue: 0x37 / 255, alpha: 1)
private let szaryUI = UIColor(red: 0x8E / 255, green: 0x8E / 255, blue: 0x93 / 255, alpha: 1)

final class PoleTresci: UITextView, UITextViewDelegate {
    let blok: BlokTekstu
    private weak var edytor: WidokEdytora?
    private var enter = -1
    private var skasowano = -1

    init(_ blok: BlokTekstu, _ edytor: WidokEdytora) {
        self.blok = blok
        self.edytor = edytor
        super.init(frame: .zero, textContainer: nil)
        backgroundColor = .clear
        isScrollEnabled = false
        textContainerInset = UIEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        textContainer.lineFragmentPadding = 0
        tintColor = zlotyUI
        keyboardAppearance = .dark
        allowsEditingTextAttributes = false
        delegate = self
        attributedText = tekst(blok.nowe)
        typingAttributes = atrybuty("<p>", [])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    // MARK: - Wygląd

    private func atrybuty(_ o: String, _ g: [String]) -> [NSAttributedString.Key: Any] {
        let n = Tresc.nazwa(o)
        let nazwy = g.map(Tresc.nazwa)
        let naglowek = n.count == 2 && n.hasPrefix("h")
        let rozmiar: CGFloat = n == "h1" ? 25 : n == "h2" ? 22 : naglowek ? 19.5 : 17
        var cechy: UIFontDescriptor.SymbolicTraits = []
        if naglowek || nazwy.contains("strong") || nazwy.contains("b") { cechy.insert(.traitBold) }
        if nazwy.contains("em") || nazwy.contains("i") || nazwy.contains("cite") { cechy.insert(.traitItalic) }
        let opis = UIFont.systemFont(ofSize: rozmiar).fontDescriptor
        let odstep = NSMutableParagraphStyle()
        odstep.lineSpacing = 3
        odstep.paragraphSpacing = 9
        let link = nazwy.contains("a")
        var a: [NSAttributedString.Key: Any] = [
            .rodzaj: o, .znaczniki: g, .paragraphStyle: odstep,
            .font: UIFont(descriptor: opis.withSymbolicTraits(cechy) ?? opis, size: rozmiar),
            .foregroundColor: link ? zlotyUI : n == "blockquote" ? szaryUI : UIColor.white,
        ]
        if link || nazwy.contains("u") || nazwy.contains("ins") { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if nazwy.contains("s") || nazwy.contains("del") { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return a
    }

    private func tekst(_ l: [Akapit]) -> NSAttributedString {
        let w = NSMutableAttributedString()
        var numer = 0
        for (i, a) in l.enumerated() {
            if a.lista {
                numer = i > 0 && l[i - 1].lista ? numer + 1 : 1
                w.append(NSAttributedString(string: Tresc.nazwa(a.o) == "ol" ? "\(numer).\u{A0}" : "•\u{A0}", attributes: atrybuty(a.o, [])))
            }
            for x in a.k { w.append(NSAttributedString(string: x.t, attributes: atrybuty(a.o, x.g))) }
            if i < l.count - 1 { w.append(NSAttributedString(string: "\n", attributes: atrybuty(a.o, []))) }
        }
        return w
    }

    private func pokaz(_ l: [Akapit], kursor: Int? = nil) {
        attributedText = tekst(l)
        undoManager?.removeAllActions(withTarget: self)
        if let kursor { selectedRange = NSRange(location: min(max(0, kursor), textStorage.length), length: 0) }
    }

    // MARK: - Odczyt

    private func zakresy() -> [NSRange] {
        let s = textStorage.string as NSString
        var o: [NSRange] = []
        var od = 0
        for i in 0..<s.length where [10, 13, 0x2029].contains(s.character(at: i)) {
            o.append(NSRange(location: od, length: i - od))
            od = i + 1
        }
        o.append(NSRange(location: od, length: s.length - od))
        return o
    }

    private func numer(_ poz: Int) -> Int { max(0, zakresy().firstIndex { poz <= $0.location + $0.length } ?? 0) }

    private func rodzaj(_ z: NSRange) -> String {
        z.location < textStorage.length ? textStorage.attribute(.rodzaj, at: z.location, effectiveRange: nil) as? String ?? "<p>" : "<p>"
    }

    /// Długość punktu „• ” albo „3. ” na początku wiersza listy; nil = punktu nie ma.
    private func punkt(_ z: NSRange) -> Int? {
        let s = (textStorage.string as NSString).substring(with: z) as NSString
        let r = s.range(of: "^(•|[0-9]{1,3}\\.)\u{A0}", options: .regularExpression)
        return r.location == NSNotFound ? nil : r.length
    }

    func odczytaj() -> [Akapit] {
        let s = textStorage.string as NSString
        return zakresy().map { z in
            var o = rodzaj(z)
            var p = z.location
            let koniec = z.location + z.length
            // Punkt na początku znaczy coś tylko w liście: „1. maja” w zwykłym akapicie to tekst.
            if Tresc.lista(o) {
                if let d = punkt(z) { p += d } else {
                    o = "<p>"
                    let r = s.range(of: "^(•|[0-9]{1,3}\\.|\u{A0})", options: .regularExpression, range: z)
                    if r.location != NSNotFound { p += r.length }
                }
            }
            var k: [Kawalek] = []
            while p < koniec {
                var zasieg = NSRange()
                let g = textStorage.attribute(.znaczniki, at: p, longestEffectiveRange: &zasieg, in: NSRange(location: p, length: koniec - p)) as? [String] ?? []
                let t = s.substring(with: zasieg)
                if let l = k.last, l.g == g { k[k.count - 1].t += t } else { k.append(Kawalek(t: t, g: g)) }
                p = zasieg.location + zasieg.length
            }
            // spacje na końcu akapitu nie mają znaczenia w HTML
            if var l = k.last, l.t.hasSuffix(" ") {
                while l.t.hasSuffix(" ") { l.t.removeLast() }
                k.removeLast()
                if !l.t.isEmpty { k.append(l) }
            }
            return Akapit(o, k)
        }
    }

    // MARK: - Pisanie

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        let s = textStorage.string as NSString
        enter = text == "\n" ? range.location : -1
        skasowano = range.length > 0 ? range.location : -1
        // Dopisany tekst należy do akapitu, w którym stoi kursor, także na samym początku nagłówka.
        var g = typingAttributes[.znaczniki] as? [String] ?? []
        let dalejLink = range.location < s.length
            && (textStorage.attribute(.znaczniki, at: range.location, effectiveRange: nil) as? [String] ?? []).contains { Tresc.nazwa($0) == "a" }
        if !dalejLink { g.removeAll { Tresc.nazwa($0) == "a" } } // pisanie za linkiem nie wydłuża linku
        typingAttributes = atrybuty(rodzaj(zakresy()[numer(range.location)]), g)
        return true
    }

    func textViewDidChange(_ textView: UITextView) {
        let e = enter
        let d = skasowano
        enter = -1
        skasowano = -1
        if markedTextRange == nil {
            if e >= 0 { poEnterze(e) } else if d >= 0 { poKasowaniu(d) }
        }
        edytor?.zmiana()
    }

    func textViewDidBeginEditing(_ textView: UITextView) { edytor?.aktywne = self }
    func textViewDidChangeSelection(_ textView: UITextView) { if isFirstResponder { edytor?.pokazKursor(self) } }

    /// Wklejanie bez obcego formatowania (z Worda czy strony).
    override func paste(_ sender: Any?) {
        guard let t = UIPasteboard.general.string, !t.isEmpty else { return }
        let czysty = t.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\u{2029}", with: "\n")
        insertText(czysty)
    }

    /// Lista dostaje kolejny punkt, pusty punkt kończy listę, po nagłówku zaczyna się zwykły akapit.
    private func poEnterze(_ x: Int) {
        let i = numer(x)
        var l = odczytaj()
        guard i + 1 < l.count else { return }
        let ten = l[i]
        if ten.lista {
            if ten.k.isEmpty { l.remove(at: i + 1); l[i] = Akapit("<p>", []); zmien(l, i) }
            else { l[i + 1] = Akapit(ten.o, l[i + 1].k); zmien(l, i + 1) }
        } else if Tresc.nazwa(ten.o).range(of: "^h[1-6]$", options: .regularExpression) != nil, l[i + 1].k.isEmpty {
            l[i + 1] = Akapit("<p>", [])
            zmien(l, i + 1)
        }
    }

    /// Skasowany punkt listy albo złączone dwa różne akapity: wygląd od nowa.
    private func poKasowaniu(_ x: Int) {
        let i = numer(x)
        let z = zakresy()[i]
        guard z.length > 0 else { return }
        if Tresc.lista(rodzaj(z)), punkt(z) == nil { zmien(odczytaj(), i); return }
        var rozne = false
        let pierwszy = rodzaj(z)
        textStorage.enumerateAttribute(.rodzaj, in: z) { v, _, stop in if (v as? String) != pierwszy { rozne = true; stop.pointee = true } }
        if rozne { pokaz(odczytaj(), kursor: selectedRange.location) }
    }

    /// Nowa zawartość z kursorem na początku akapitu `i` (za punktem listy).
    private func zmien(_ l: [Akapit], _ i: Int, przesun: Int = 0) {
        pokaz(l)
        let z = zakresy()
        guard i < z.count else { return }
        let p = Tresc.lista(rodzaj(z[i])) ? punkt(z[i]) ?? 0 : 0
        selectedRange = NSRange(location: min(z[i].location + p + przesun, z[i].location + z[i].length), length: 0)
        edytor?.zmiana()
    }

    /// false = w pustym wierszu nie ma czego zmienić.
    func ustawRodzaj(_ o: String) -> Bool {
        let r = selectedRange
        let a = numer(r.location)
        let b = numer(r.location + r.length)
        let z = zakresy()[a]
        let przed = Tresc.lista(rodzaj(z)) ? punkt(z) ?? 0 : 0
        var l = odczytaj()
        let juz = l[a...b].allSatisfy { Tresc.nazwa($0.o) == Tresc.nazwa(o) }
        for i in a...b { l[i] = Akapit(juz ? "<p>" : o, l[i].k) }
        if l[a].k.isEmpty, !l[a].lista, !juz { return false }
        zmien(l, a, przesun: max(0, r.location - z.location - przed))
        return true
    }

    private func przerob(_ r: NSRange, _ co: ([String]) -> [String]) {
        let zaznaczone = selectedRange
        textStorage.beginEditing()
        var kawalki: [(NSRange, String, [String])] = []
        textStorage.enumerateAttributes(in: r) { a, z, _ in kawalki.append((z, a[.rodzaj] as? String ?? "<p>", a[.znaczniki] as? [String] ?? [])) }
        for (z, o, g) in kawalki { textStorage.setAttributes(atrybuty(o, co(g)), range: z) }
        textStorage.endEditing()
        selectedRange = zaznaczone
        edytor?.zmiana()
    }

    /// Pogrubienie i kursywa: w zaznaczeniu albo od tego miejsca dla dalszego pisania.
    func przelacz(_ tag: String, _ nazwy: Set<String>) {
        let r = selectedRange
        func ma(_ g: [String]) -> Bool { g.contains { nazwy.contains(Tresc.nazwa($0)) } }
        func bez(_ g: [String]) -> [String] { g.filter { !nazwy.contains(Tresc.nazwa($0)) } }
        if r.length == 0 {
            let g = typingAttributes[.znaczniki] as? [String] ?? []
            typingAttributes = atrybuty(typingAttributes[.rodzaj] as? String ?? "<p>", ma(g) ? bez(g) : g + [tag])
            return
        }
        var wszedzie = true
        textStorage.enumerateAttribute(.znaczniki, in: r) { v, _, _ in if !ma(v as? [String] ?? []) { wszedzie = false } }
        przerob(r) { wszedzie ? bez($0) : bez($0) + [tag] }
    }

    /// Link pod kursorem albo w zaznaczeniu: znacznik i jego zasięg.
    func link() -> (String, NSRange)? {
        let d = textStorage.length
        guard d > 0 else { return nil }
        for p in [selectedRange.location, selectedRange.location - 1] where p >= 0 && p < d {
            guard let t = (textStorage.attribute(.znaczniki, at: p, effectiveRange: nil) as? [String])?.first(where: { Tresc.nazwa($0) == "a" }) else { continue }
            var od = p
            var koniec = p + 1
            func ten(_ i: Int) -> Bool { (textStorage.attribute(.znaczniki, at: i, effectiveRange: nil) as? [String] ?? []).contains(t) }
            while od > 0, ten(od - 1) { od -= 1 }
            while koniec < d, ten(koniec) { koniec += 1 }
            return (t, NSRange(location: od, length: koniec - od))
        }
        return nil
    }

    /// nil usuwa link.
    func ustawLink(_ tag: String?) {
        let r = link()?.1 ?? selectedRange
        guard r.length > 0 else { return }
        przerob(r) { g in (tag.map { [$0] } ?? []) + g.filter { Tresc.nazwa($0) != "a" } } // link na zewnątrz pogrubień
    }

    /// Akapity do kursora i po nim, żeby wstawić między nie zdjęcie.
    func podziel() -> ([Akapit], [Akapit]) {
        let l = odczytaj()
        let i = numer(selectedRange.location)
        return (Array(l[...i]), Array(l[(i + 1)...]))
    }
}

/// Cała treść artykułu: przewijana kolumna pól i stałych bloków.
final class WidokEdytora: UIScrollView, UITextViewDelegate {
    weak var aktywne: PoleTresci?
    private let stan: EdytorArtykuluModel
    private let naBlok: (BlokStaly) -> Void
    private let kolumna = UIStackView()
    private let tytul = UITextView()
    private let podpowiedzTytulu = UILabel()
    private var pokazane = -1
    private var wysokosc: CGFloat = 0

    init(_ stan: EdytorArtykuluModel, naBlok: @escaping (BlokStaly) -> Void) {
        self.stan = stan
        self.naBlok = naBlok
        super.init(frame: .zero)
        backgroundColor = .black
        keyboardDismissMode = .interactive
        alwaysBounceVertical = true
        kolumna.axis = .vertical
        kolumna.spacing = 6
        kolumna.translatesAutoresizingMaskIntoConstraints = false
        addSubview(kolumna)
        NSLayoutConstraint.activate([
            kolumna.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor, constant: 8),
            kolumna.bottomAnchor.constraint(equalTo: contentLayoutGuide.bottomAnchor, constant: -60),
            kolumna.leadingAnchor.constraint(equalTo: frameLayoutGuide.leadingAnchor, constant: 16),
            kolumna.trailingAnchor.constraint(equalTo: frameLayoutGuide.trailingAnchor, constant: -16),
            contentLayoutGuide.widthAnchor.constraint(equalTo: frameLayoutGuide.widthAnchor),
        ])
        tytul.backgroundColor = .clear
        tytul.isScrollEnabled = false
        tytul.font = .systemFont(ofSize: 25, weight: .bold)
        tytul.textColor = .white
        tytul.tintColor = zlotyUI
        tytul.keyboardAppearance = .dark
        tytul.textContainerInset = UIEdgeInsets(top: 6, left: 0, bottom: 8, right: 0)
        tytul.textContainer.lineFragmentPadding = 0
        tytul.accessibilityLabel = "Tytuł artykułu"
        tytul.delegate = self
        podpowiedzTytulu.text = "Tytuł"
        podpowiedzTytulu.font = tytul.font
        podpowiedzTytulu.textColor = szaryUI
        podpowiedzTytulu.isAccessibilityElement = false
        podpowiedzTytulu.translatesAutoresizingMaskIntoConstraints = false
        tytul.addSubview(podpowiedzTytulu)
        NSLayoutConstraint.activate([
            podpowiedzTytulu.topAnchor.constraint(equalTo: tytul.topAnchor, constant: 6),
            podpowiedzTytulu.leadingAnchor.constraint(equalTo: tytul.leadingAnchor),
        ])
        let d = UITapGestureRecognizer(target: self, action: #selector(pisz))
        d.cancelsTouchesInView = false
        d.delegate = dotykPustego
        addGestureRecognizer(d)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Stuknięcie w puste miejsce pod tekstem zaczyna pisanie na końcu.
    private final class DotykPustego: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { touch.view is WidokEdytora }
    }
    private let dotykPustego = DotykPustego()

    @objc private func pisz() {
        guard !stan.tylkoPodglad, let p = kolumna.arrangedSubviews.last as? PoleTresci else { return }
        p.becomeFirstResponder()
        p.selectedRange = NSRange(location: p.textStorage.length, length: 0)
    }

    func odswiez() {
        if pokazane != stan.wczytanie { pokazane = stan.wczytanie; zbuduj() }
        let wolno = !stan.tylkoPodglad
        if tytul.isEditable != wolno { tytul.isEditable = wolno }
        for case let p as PoleTresci in kolumna.arrangedSubviews where p.isEditable != wolno { p.isEditable = wolno }
    }

    private func zbuduj() {
        aktywne = nil
        for w in kolumna.arrangedSubviews { w.removeFromSuperview() }
        tytul.text = stan.tytul
        podpowiedzTytulu.isHidden = !stan.tytul.isEmpty
        kolumna.addArrangedSubview(tytul)
        // Zawsze jest gdzie pisać: na końcu pole z pustym akapitem.
        if !(stan.bloki.last { ($0 as? BlokStaly)?.widoczny != false } is BlokTekstu) { stan.bloki.append(BlokTekstu([], nowe: [Akapit("<p>", [])])) }
        for b in stan.bloki {
            if let t = b as? BlokTekstu {
                let p = PoleTresci(t, self)
                p.accessibilityLabel = "Treść artykułu"
                p.isEditable = !stan.tylkoPodglad
                kolumna.addArrangedSubview(p)
            } else if let x = b as? BlokStaly, x.widoczny { kolumna.addArrangedSubview(staly(x)) }
        }
        stan.html = { [weak self, weak stan] in
            self?.odczytaj()
            return Tresc.zloz(stan?.bloki ?? [])
        }
    }

    private func staly(_ x: BlokStaly) -> UIView {
        let w = UIStackView()
        w.axis = .vertical
        w.backgroundColor = UIColor(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255, alpha: 1)
        w.layer.cornerRadius = 14
        w.clipsToBounds = true
        if let a = Tresc.zdjecia(x.raw).first, let u = Sprawa.adresObrazu(a) {
            let z = UIImageView()
            z.contentMode = .scaleAspectFill
            z.clipsToBounds = true
            z.heightAnchor.constraint(equalToConstant: 190).isActive = true
            w.addArrangedSubview(z)
            Task { [weak z] in
                guard let (d, _) = try? await URLSession.shared.data(from: u), let i = UIImage(data: d) else { return }
                let s = min(1, 1200 / max(i.size.width, i.size.height, 1))
                z?.image = await i.byPreparingThumbnail(ofSize: CGSize(width: i.size.width * s, height: i.size.height * s)) ?? i
            }
        }
        let n = UILabel()
        n.numberOfLines = 4
        n.font = .preferredFont(forTextStyle: .footnote)
        n.textColor = szaryUI
        n.text = Tresc.opisStalego(x.raw) + "\nStuknij, żeby przesunąć albo usunąć"
        let o = UIStackView(arrangedSubviews: [n])
        o.isLayoutMarginsRelativeArrangement = true
        o.layoutMargins = UIEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        w.addArrangedSubview(o)
        w.isAccessibilityElement = true
        w.accessibilityTraits = .button
        w.accessibilityLabel = Tresc.opisStalego(x.raw)
        w.addGestureRecognizer(DotykBloku { [weak self] in if self?.stan.tylkoPodglad == false { self?.naBlok(x) } })
        return w
    }

    private final class DotykBloku: UITapGestureRecognizer {
        private let co: () -> Void
        init(_ co: @escaping () -> Void) {
            self.co = co
            super.init(target: nil, action: nil)
            addTarget(self, action: #selector(rob))
        }
        @objc private func rob() { co() }
    }

    private func odczytaj() {
        for case let p as PoleTresci in kolumna.arrangedSubviews { p.blok.nowe = p.odczytaj() }
    }

    func zmiana() { if !stan.zmienione { stan.zmienione = true } }

    func pokazKursor(_ p: UITextView) {
        guard let k = p.selectedTextRange else { return }
        let r = convert(p.caretRect(for: k.end), from: p)
        guard !r.isNull, !r.isInfinite, r.origin.y.isFinite else { return }
        scrollRectToVisible(r.insetBy(dx: 0, dy: -24), animated: false)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Klawiatura zmniejsza widok: kursor ma zostać widoczny.
        guard bounds.height != wysokosc else { return }
        wysokosc = bounds.height
        if let p = aktywne, p.isFirstResponder { DispatchQueue.main.async { [weak self] in self?.pokazKursor(p) } }
    }

    // MARK: - Tytuł

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard text == "\n" else { return true }
        (kolumna.arrangedSubviews.lazy.compactMap { $0 as? PoleTresci }.first)?.becomeFirstResponder()
        return false
    }

    func textViewDidBeginEditing(_ textView: UITextView) { aktywne = nil }

    func textViewDidChange(_ textView: UITextView) {
        podpowiedzTytulu.isHidden = !tytul.text.isEmpty
        stan.tytul = tytul.text.replacingOccurrences(of: "\n", with: " ")
        zmiana()
    }

    // MARK: - Stałe bloki

    private func przebuduj(_ b: [BlokTresci]) {
        let y = contentOffset
        stan.bloki = b
        stan.zmienione = true
        zbuduj()
        layoutIfNeeded()
        contentOffset = CGPoint(x: 0, y: min(y.y, max(0, contentSize.height - bounds.height)))
    }

    func wstawZdjecie(_ adres: String) {
        odczytaj()
        var b = stan.bloki
        let nowy = BlokStaly(Tresc.htmlZdjecia(adres), widoczny: true)
        if let p = aktywne, let i = b.firstIndex(where: { $0 === p.blok }) {
            let (przed, po) = p.podziel()
            // obie połowy znają oryginał, więc nietknięte akapity wrócą bez zmian
            var w: [BlokTresci] = [BlokTekstu(p.blok.stare, nowe: przed), nowy]
            if !po.isEmpty { w.append(BlokTekstu(p.blok.stare, nowe: po)) }
            b.replaceSubrange(i...i, with: w)
        } else { b.append(nowy) }
        przebuduj(b)
    }

    func usun(_ x: BlokStaly) { odczytaj(); przebuduj(stan.bloki.filter { $0 !== x }) }

    /// Przesuwa blok o jeden akapit albo o jeden stały blok.
    func przesun(_ x: BlokStaly, wGore: Bool) {
        odczytaj()
        var b = stan.bloki
        guard let i = b.firstIndex(where: { $0 === x }) else { return }
        let j = wGore ? i - 1 : i + 1
        guard b.indices.contains(j) else { return }
        if let s = b[j] as? BlokStaly {
            // niewidocznych znaczników (np. <div>) nie przeskakujemy, żeby nie zmienić układu strony
            guard s.widoczny else { return }
            b.swapAt(i, j)
        } else if let t = b[j] as? BlokTekstu {
            let l = t.nowe
            let przed = wGore ? Array(l.dropLast()) : Array(l.prefix(1))
            let po = wGore ? Array(l.suffix(1)) : Array(l.dropFirst())
            var w: [BlokTresci] = []
            if !przed.isEmpty { w.append(BlokTekstu(t.stare, nowe: przed)) }
            w.append(x)
            if !po.isEmpty { w.append(BlokTekstu(t.stare, nowe: po)) }
            b.replaceSubrange(min(i, j)...max(i, j), with: w)
        }
        // sąsiednie pola tekstu z powrotem w jedno
        var o: [BlokTresci] = []
        for y in b {
            if let t = y as? BlokTekstu, let l = o.last as? BlokTekstu {
                let te = l.stare.count == t.stare.count && zip(l.stare, t.stare).allSatisfy { $0 === $1 }
                o[o.count - 1] = BlokTekstu(te ? l.stare : l.stare + t.stare, nowe: l.nowe + t.nowe)
            } else { o.append(y) }
        }
        przebuduj(o)
    }

    func opisZdjecia(_ x: BlokStaly, _ opis: String) {
        x.raw = Tresc.zOpisem(x.raw, opis)
        odczytaj()
        przebuduj(stan.bloki)
    }
}

/// Uchwyt, przez który pasek pisania w SwiftUI steruje widokiem.
@MainActor
final class UchwytEdytora: ObservableObject {
    weak var widok: WidokEdytora?
}

struct TrescEdytora: UIViewRepresentable {
    @ObservedObject var m: EdytorArtykuluModel
    let uchwyt: UchwytEdytora
    let naBlok: (BlokStaly) -> Void

    func makeUIView(context: Context) -> WidokEdytora {
        let w = WidokEdytora(m, naBlok: naBlok)
        uchwyt.widok = w
        return w
    }

    func updateUIView(_ w: WidokEdytora, context: Context) { w.odswiez() }
}
